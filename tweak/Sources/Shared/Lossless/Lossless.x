// Anchors the playing track's lossless file again whenever the anchor stops holding: a new track, a seek, a resume.
// Only at normal speed with Karaoke off; anything else leaves Spotify's own sound.
#import "Core/SGCore.h"
#import <objc/runtime.h>
#import "Shared/Player/PlayerState.h"
#import "Shared/Sing/Sing.h"
#import "Shared/Player/SpeedPitch.h"
#import "SGLossless.h"
#import "SGLosslessFileGeneration.h"
#import "SGLosslessStore.h"
#import "LosslessQuality.h"

static const int kTries = 3;
static const double kRetrySeconds = 2;
static dispatch_queue_t sg_storeQueue;

static BOOL same(id a, id b) { return a == b || [a isEqual:b]; }
static NSString *resolveCurrent(NSArray *request) {
    return request.count ? SGLosslessStoreFile(request[0], request[1], [request[2] doubleValue]) : nil;
}

@interface SGLosslessCoordinator : NSObject <SGPlayerStateObserver>
- (void)start;
@end

@implementation SGLosslessCoordinator {
    NSArray *_current, *_next;
    NSArray *_storeCurrent; // Store queue only.
    NSString *_path;
    NSArray *_generation;
    uint64_t _epoch, _token, _revision;
    int _failures;
    double _retryAt;
    BOOL _eligible, _storeUnavailable, _confirmed;
    NSNumber *_lower;
    NSTimer *_epochCheck;
}

- (void)lower:(BOOL)lower {
    if ([_lower isEqual:@(lower)]) return;
    _lower = @(lower);
    SGLosslessLowerQuality(lower);
}

- (void)reset:(BOOL)release {
    if (_token || release) SGLosslessCancel(_token, release);
    _token = 0;
    _failures = 0;
    _retryAt = 0;
}

- (void)failed:(uint64_t)token {
    if (_token != token || _epoch != SGPlayerSourceEpoch()) return;
    SGLosslessCancel(token, YES);
    _token = 0;
    ++_failures;
    _retryAt = NSProcessInfo.processInfo.systemUptime + kRetrySeconds;
}

- (void)play:(SPTPlayerState *)state {
    uint64_t epoch = SGPlayerSourceEpoch();
    BOOL eligible = _path && state.isPlaying && !state.isPaused && fabs(state.playbackSpeed - 1) <= 0.001 && !SGSingOn();
    if (_eligible != eligible || _epoch != epoch) {
        [self reset:NO];
        _eligible = eligible;
        _epoch = epoch;
    }
    if (!eligible) { [_epochCheck invalidate]; _epochCheck = nil; return; }
    if (!_epochCheck) {
        _epochCheck = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) { [self play:SGPlayerState()]; }];
    }
    if (!_confirmed || _token || _failures >= kTries || NSProcessInfo.processInfo.systemUptime < _retryAt) return;
    uint64_t token = SGLosslessReserve(&epoch);
    if (_epoch != epoch) [self reset:NO];
    _token = token;
    _epoch = epoch;
    NSString *path = _path;
    NSArray *generation = _generation;
    NSString *track = _current[0];
    double hint = state.position;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *error;
        NSDictionary *anchored = SGLosslessAnchorReserved(token, epoch, path, hint, &error);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_token != token || !SGLosslessCurrent(token, epoch)) return;
            if (anchored) {
                double fileSeconds = [anchored[@"file_seconds"] doubleValue];
                dispatch_async(sg_storeQueue, ^{
                    NSArray *request = self->_storeCurrent;
                    if (!SGLosslessCurrent(token, epoch) || ![track isEqual:request.firstObject]) return;
                    NSString *resolved = resolveCurrent(request);
                    if (![resolved isEqualToString:path] || ![generation isEqual:SGLosslessFileGeneration(path)]) return;
                    if (SGLosslessCurrent(token, epoch) && SGLosslessStoreRemember(track, path))
                        SGLog(@"lossless: playing %@ from %.2f s", path.lastPathComponent, fileSeconds);
                });
            } else {
                [self failed:token];
                SGLog(@"lossless: no anchor (%@)", error);
            }
        });
    });
}

- (void)reconcile:(SPTPlayerState *)state refresh:(BOOL)refresh {
    NSString *uri = SGURIString(state.track.URI);
    NSArray *current = uri ? @[uri, state.track.trackTitle ?: @"", @(state.duration)] : @[];
    id future = [state respondsToSelector:@selector(future)] ? state.future : nil;
    id first = [future isKindOfClass:NSArray.class] ? [future firstObject] : nil;
    SPTPlayerTrack *item = [first isKindOfClass:objc_getClass("SPTPlayerTrack")] ? first : nil;
    NSString *nextURI = SGURIString(item.URI);
    NSArray *next = nextURI ? @[nextURI, item.trackTitle ?: @""] : @[];
    uint64_t revision = SGLosslessStoreRevision();
    BOOL c = ![current isEqual:_current], n = ![next isEqual:_next];
    refresh |= _revision != revision || (_storeUnavailable && (c || n));
    _revision = revision;
    if (!same(uri, _current.firstObject)) { [self reset:YES]; _path = nil; _generation = nil; }
    if (!_next || !same(nextURI, _next.firstObject)) [self lower:NO];
    if (refresh || c || n) {
        _storeUnavailable = NO;
        if (refresh || c) { _current = current; _confirmed = NO; }
        if (refresh || n) _next = next;
        dispatch_async(sg_storeQueue, ^{
            if (refresh || c) self->_storeCurrent = current;
            BOOL ready = SGLosslessStoreObserve(sg_storeQueue, ^{ [self reconcile:SGPlayerState() refresh:NO]; });
            NSString *path = (refresh || c) ? resolveCurrent(self->_storeCurrent) : nil;
            NSArray *generation = path ? SGLosslessFileGeneration(path) : nil;
            if (!generation) path = nil;
            BOOL has = (refresh || n) && nextURI && SGLosslessStoreHas(nextURI, next[1]);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (revision != SGLosslessStoreRevision()) return;
                self->_storeUnavailable = !ready;
                if ((refresh || c) && self->_current == current) {
                    self->_confirmed = YES;
                    if (!same(self->_path, path) || !same(self->_generation, generation)) {
                        [self reset:YES]; self->_path = path; self->_generation = generation;
                    }
                    [self play:SGPlayerState()];
                }
                if ((refresh || n) && self->_next == next) [self lower:has];
            });
        });
    }
    [self play:state];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (_storeUnavailable) [self reconcile:state refresh:YES];
}
- (void)playerStateDidReport:(SPTPlayerState *)state { [self reconcile:state refresh:NO]; }

- (void)start {
    SGAddPlayerStateObserver(self);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[SGLosslessSourceDidChange, SGPlayerSpeedDidChangeNotification, UIApplicationWillEnterForegroundNotification]) {
        [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self reconcile:SGPlayerState() refresh:self->_storeUnavailable || [name isEqual:UIApplicationWillEnterForegroundNotification]];
            });
        }];
    }
    [center addObserverForName:SGLosslessWriterFailed object:nil queue:nil usingBlock:^(NSNotification *note) {
        [self failed:[note.object unsignedLongLongValue]];
    }];
    [self reconcile:SGPlayerState() refresh:YES];
}
@end

%ctor {
    if (!SGHidden(SGKeyLossless)) return;
    sg_storeQueue = dispatch_queue_create("spotifyglass.lossless.store", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    dispatch_async(dispatch_get_main_queue(), ^{
        static SGLosslessCoordinator *coordinator;
        coordinator = [SGLosslessCoordinator new];
        [coordinator start];
    });
}
