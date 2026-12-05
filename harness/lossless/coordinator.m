#import "../harness-fail.h"
#import "Core/SGCore.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Sing/Sing.h"
#import "Shared/SpotifyPrefs/SpotifyPrefs.h"
#import "SGLossless.h"
#import "SGLosslessStore.h"

@interface SPTPlayerTrack ()
@property (nonatomic, readwrite, strong) id URI;
@property (nonatomic, readwrite, strong) NSString *trackTitle;
@end
@implementation SPTPlayerTrack
@end
@interface SPTPlayerState ()
@property (nonatomic, readwrite, strong) SPTPlayerTrack *track;
@property (nonatomic, readwrite, strong) NSArray *future;
@property (nonatomic, readwrite) double position, duration, playbackSpeed;
@property (nonatomic, readwrite) BOOL isPaused, isPlaying;
@end
@implementation SPTPlayerState
@end

static BOOL loaded, sing, anchorOK, watchArmed = YES, storeWritable = YES;
static NSInteger cell = 3, wifi = 5;
static NSUInteger writes, remembered, admissions, playingLogs;
static SPTPlayerState *state;
static id<SGPlayerStateObserver> observer;
static SPTPreferences *preferences;
static NSString *file, *indexed, *title = @"Match";
static uint64_t serial, currentToken, epoch = 1, revision;
static dispatch_block_t storeChanged;

@implementation _TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation
- (NSInteger)playbackSpeed { return loaded ? 100 : 0; }
- (NSInteger)audioPlayBitrate { return cell; }
- (NSInteger)audioPlayBitrateNonMetered { return wifi; }
- (void)setAudioPlayBitrate:(NSInteger)x { cell = x; ++writes; }
- (void)setAudioPlayBitrateNonMetered:(NSInteger)x { wifi = x; ++writes; }
@end
SPTPreferences *SGSpotifyPreferences(void) { return preferences.playbackSpeed ? preferences : nil; }
@interface WithoutBitrate : NSObject
- (NSInteger)playbackSpeed;
@end
@implementation WithoutBitrate
- (NSInteger)playbackSpeed { return 100; }
@end
BOOL SGHidden(NSString *key) { return [key isEqual:SGKeyLossless]; }
BOOL SGSingOn(void) { return sing; }
NSString *SGURIString(id uri) { return uri; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> o) { observer = o; }
SPTPlayerState *SGPlayerState(void) { return state; }
NSNotificationName const SGPlayerSpeedDidChangeNotification = @"speed";
NSNotificationName const SGLosslessWriterFailed = @"failure";
NSNotificationName const SGLosslessSourceDidChange = @"source";
uint64_t SGPlayerSourceEpoch(void) { return epoch; }
uint64_t SGLosslessReserve(uint64_t *e) {
    *e = epoch; ++admissions; return currentToken = ++serial;
}
BOOL SGLosslessCurrent(uint64_t t, uint64_t e) { return currentToken == t && epoch == e; }
void SGLosslessCancel(uint64_t t, BOOL release) { if (currentToken == t) currentToken = 0; }
NSDictionary *SGLosslessAnchorReserved(uint64_t t, uint64_t e, NSString *path, double hint, NSString **error) {
    if (anchorOK && SGLosslessCurrent(t,e)) return @{@"file_seconds":@4};
    *error = @"no match"; return nil;
}
BOOL SGLosslessStoreObserve(dispatch_queue_t q, dispatch_block_t b) { storeChanged = [b copy]; return watchArmed; }
uint64_t SGLosslessStoreRevision(void) { return revision; }
NSString *SGLosslessStoreFile(NSString *uri, NSString *name, double duration) {
    HARNESS_CHECK(storeChanged);
    return ([indexed isEqual:uri] || ([title isEqual:name] && duration == 32)) ? file : nil;
}
BOOL SGLosslessStoreHas(NSString *uri, NSString *name) {
    return file && ([indexed isEqual:uri] || [title isEqual:name]);
}
static void schedule(dispatch_queue_t q, dispatch_block_t b);
BOOL SGLosslessStoreRemember(NSString *uri, NSString *path) {
    HARNESS_CHECK([path isEqual:file]); ++remembered;
    if ([indexed isEqual:uri]) return YES;
    if (!storeWritable) return NO;
    indexed = uri; ++revision; schedule(dispatch_get_main_queue(), storeChanged);
    return YES;
}

static NSMutableArray<dispatch_block_t> *mainQ, *storeQ, *workers;
static dispatch_queue_t storeQueue;
static void schedule(dispatch_queue_t q, dispatch_block_t b) {
    [(q == dispatch_get_main_queue() ? mainQ : q == storeQueue ? storeQ : workers) addObject:[b copy]];
}
static void step(NSMutableArray *q) {
    HARNESS_CHECK(q.count); dispatch_block_t b = q.firstObject; [q removeObjectAtIndex:0]; b();
}
static void drain(void) {
    while (mainQ.count || storeQ.count) step(mainQ.count ? mainQ : storeQ);
}
static double now;
@interface Clock : NSObject
@property(readonly) double systemUptime;
+ (Clock *)processInfo;
@end
@implementation Clock
+ (Clock *)processInfo { static Clock *c; if (!c) c = [Clock new]; return c; }
- (double)systemUptime { return now; }
@end
@interface Timer : NSObject
+ (Timer *)scheduledTimerWithTimeInterval:(double)t repeats:(BOOL)repeat block:(void (^)(Timer *))b;
- (void)invalidate;
@end
static dispatch_block_t tick;
@implementation Timer
+ (Timer *)scheduledTimerWithTimeInterval:(double)t repeats:(BOOL)repeat block:(void (^)(Timer *))b {
    HARNESS_CHECK(!tick); Timer *timer = [Timer new]; tick = ^{ b(timer); }; return timer;
}
- (void)invalidate { tick = nil; }
@end
@interface NSUserDefaults (FixtureDomain)
+ (NSUserDefaults *)fixtureDefaults;
@end
@implementation NSUserDefaults (FixtureDomain)
+ (NSUserDefaults *)fixtureDefaults {
    static NSUserDefaults *d;
    if (!d) d = [[NSUserDefaults alloc] initWithSuiteName:NSUUID.UUID.UUIDString];
    return d;
}
@end

#define dispatch_async schedule
#define NSTimer Timer
#define NSProcessInfo Clock
#undef SGLog
#define SGLog(fmt, ...) do { if ([(fmt) hasPrefix:@"lossless: playing "]) ++playingLogs; } while (0)
#import "Lossless.inc"
#undef NSTimer
#undef NSProcessInfo
#define standardUserDefaults fixtureDefaults
#import "LosslessQuality.inc"
#undef standardUserDefaults
#undef dispatch_async

static void report(void) { [observer playerStateDidReport:state]; }
static void notify(NSString *name) { [NSNotificationCenter.defaultCenter postNotificationName:name object:nil]; drain(); }
static void member(void) { ++revision; storeChanged(); drain(); }
static void succeed(void) { anchorOK = YES; step(workers); drain(); }
static void fail(void) { anchorOK = NO; step(workers); drain(); }
static void advance(void) { now += 3; HARNESS_CHECK(tick); tick(); drain(); }

static void metadataAndMembership(SPTPlayerTrack *next) {
    state.track.URI = next.URI = indexed = @"B";
    state.track.trackTitle = next.trackTitle = nil;
    state.duration = 0;
    file = @(__FILE__);
    report(); drain(); succeed();
    HARNESS_CHECK(cell == 1 && wifi == 1);
    NSUInteger originalWrites = writes;
    cell = 4;
    next.trackTitle = @"Late title";
    report(); drain();
    HARNESS_CHECK(cell == 4 && writes == originalWrites);

    uint64_t active = currentToken;
    state.track.trackTitle = @"Late title"; state.duration = 32;
    report();
    HARNESS_CHECK(active && currentToken == active);
    drain(); HARNESS_CHECK(currentToken == active && !workers.count);

    state.isPaused = YES; report(); state.isPaused = NO; report();
    NSUInteger saved = remembered, logged = playingLogs;
    step(workers);
    file = nil; ++revision; storeChanged();
    step(mainQ);
    HARNESS_CHECK(playingLogs == logged);
    drain(); HARNESS_CHECK(remembered == saved);

    file = @(__FILE__); member();
    step(workers); step(mainQ);
    HARNESS_CHECK(playingLogs == logged);
    file = nil; ++revision; storeChanged();
    drain(); HARNESS_CHECK(remembered == saved && playingLogs == logged);

    for (int armed = 1; armed >= 0; --armed) {
        watchArmed = armed; notify(UIApplicationWillEnterForegroundNotification);
        for (int i = 0; i < 3; ++i) { ++state.position; report(); HARNESS_CHECK(!storeQ.count); }
    }
    watchArmed = YES; file = @(__FILE__);
    [observer playerStateDidChange:state]; drain();
    HARNESS_CHECK(workers.count == 1);
    file = nil; member(); fail();
    watchArmed = NO; notify(UIApplicationWillEnterForegroundNotification);
    watchArmed = YES; file = @(__FILE__); notify(UIApplicationWillEnterForegroundNotification);
    HARNESS_CHECK(workers.count == 1);
    file = nil; member(); fail();
}

static void beginMatch(NSString *uri, NSString *path) {
    file = path; indexed = nil; anchorOK = YES;
    state.track.URI = uri; state.track.trackTitle = title; state.duration = 32;
    report(); drain();
    HARNESS_CHECK(currentToken && workers.count == 1);
}

static void rememberDuringCapture(NSString *directory) {
    NSString *original = [directory stringByAppendingPathComponent:@"original.flac"];
    NSString *other = [directory stringByAppendingPathComponent:@"other.flac"];
    NSData *sample = [@"recording" dataUsingEncoding:NSUTF8StringEncoding];
    HARNESS_CHECK([sample writeToFile:original atomically:YES]);
    HARNESS_CHECK([sample writeToFile:other atomically:YES]);
    NSUInteger saved = remembered, logged = playingLogs;

    beginMatch(@"unindexed", original);
    uint64_t token = currentToken;
    NSUInteger admitted = admissions;
    member(); succeed();
    HARNESS_CHECK(remembered == saved + 1 && [indexed isEqual:@"unindexed"] && playingLogs == logged + 1);
    HARNESS_CHECK(currentToken == token && admissions == admitted);

    beginMatch(@"metadata", original);
    token = currentToken; admitted = admissions;
    step(workers);
    state.track.trackTitle = title = @"Corrected title"; report();
    step(mainQ); // Success while the new metadata lookup is still queued.
    HARNESS_CHECK(playingLogs == logged + 1);
    drain();
    HARNESS_CHECK(remembered == saved + 2 && [indexed isEqual:@"metadata"] && playingLogs == logged + 2);
    HARNESS_CHECK(currentToken == token && admissions == admitted);

    saved = remembered; logged = playingLogs;
    beginMatch(@"superseded", original);
    step(workers); step(mainQ);
    file = other; // A different winner; the original recording still exists, unchanged.
    drain(); HARNESS_CHECK(remembered == saved && playingLogs == logged);

    beginMatch(@"replaced", original);
    token = currentToken;
    step(workers); step(mainQ);
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:original];
    HARNESS_CHECK(handle);
    [handle seekToEndOfFile]; [handle writeData:sample]; [handle closeFile];
    drain(); HARNESS_CHECK(remembered == saved && playingLogs == logged);
    member(); HARNESS_CHECK(currentToken != token && workers.count == 1);
    step(workers); step(mainQ);
    HARNESS_CHECK([NSFileManager.defaultManager removeItemAtPath:original error:NULL]);
    file = nil;
    drain(); HARNESS_CHECK(remembered == saved && playingLogs == logged);

    beginMatch(@"write failure", other);
    storeWritable = NO; succeed(); storeWritable = YES;
    HARNESS_CHECK(remembered == saved + 1 && !indexed && playingLogs == logged);
    file = nil; member();
}

int main(int argc, char **argv) {
    @autoreleasepool {
        mainQ = [NSMutableArray new]; storeQ = [NSMutableArray new]; workers = [NSMutableArray new];
        sg_storeQueue = storeQueue = dispatch_queue_create("fixture.store", 0);
        preferences = [SPTPreferences new];
        state = [SPTPlayerState new]; state.track = [SPTPlayerTrack new]; state.track.URI = @"A";
        file = @(__FILE__); indexed = @"A"; state.isPlaying = YES; state.playbackSpeed = 1;
        SPTPlayerTrack *next = [SPTPlayerTrack new]; next.URI = @"A"; state.future = @[next];
        SGLosslessCoordinator *c = [SGLosslessCoordinator new]; [c start]; drain();
        HARNESS_CHECK(admissions == 1 && workers.count == 1 && writes == 0);
        state.future = @[]; report(); drain();
        state.future = @[next]; report(); drain();
        loaded = YES; (void)SGSpotifyPreferences(); drain();
        HARNESS_CHECK(cell == 1 && wifi == 1 && writes == 2);
        loaded = NO; state.future = @[]; report(); drain();
        loaded = YES; (void)SGSpotifyPreferences(); drain();
        HARNESS_CHECK(cell == 3 && wifi == 5 && writes == 4);
        state.future = @[next]; report(); drain();
        HARNESS_CHECK(cell == 1 && wifi == 1 && writes == 6);
        state.position += 0.2; report();
        HARNESS_CHECK(!storeQ.count && !mainQ.count && writes == 6);
        notify(SGPlayerSpeedDidChangeNotification);
        HARNESS_CHECK(currentToken && admissions == 1);
        anchorOK = YES; step(workers); // Committed, success not yet delivered to main.
        state.playbackSpeed = 1.5;
        [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerSpeedDidChangeNotification object:nil];
        dispatch_block_t speed = mainQ.lastObject; [mainQ removeLastObject]; speed(); drain();
        HARNESS_CHECK(!currentToken && !remembered && !playingLogs && !tick);
        state.playbackSpeed = 1; notify(SGPlayerSpeedDidChangeNotification);
        HARNESS_CHECK(admissions == 2 && tick);
        state.playbackSpeed = 2; notify(SGPlayerSpeedDidChangeNotification);
        state.playbackSpeed = 1; notify(SGPlayerSpeedDidChangeNotification);
        uint64_t b = currentToken;
        fail(); HARNESS_CHECK(currentToken == b && !remembered && !playingLogs);
        succeed(); HARNESS_CHECK(remembered == 1 && playingLogs == 1);
        state.isPaused = YES; report(); HARNESS_CHECK(!tick && !currentToken);
        state.isPaused = NO; report(); HARNESS_CHECK(tick && workers.count == 1);
        sing = YES; notify(SGLosslessSourceDidChange); HARNESS_CHECK(!tick && !currentToken);
        sing = NO; notify(SGLosslessSourceDidChange); HARNESS_CHECK(tick);
        fail(); succeed();
        state.playbackSpeed = 1.3; notify(SGPlayerSpeedDidChangeNotification);
        HARNESS_CHECK(!currentToken && !tick);
        indexed = nil; state.playbackSpeed = 1; member();
        HARNESS_CHECK(!workers.count);
        HARNESS_CHECK(!tick);
        HARNESS_CHECK(cell == 3 && wifi == 5);
        next.trackTitle = @"Match"; report(); drain();
        HARNESS_CHECK(cell == 1 && wifi == 1);
        cell = 4; next.trackTitle = @"Other"; report(); drain();
        HARNESS_CHECK(cell == 4 && wifi == 1);
        // Held hits with unchanged URI: metadata first, then a newer store generation.
        state.track.trackTitle = next.trackTitle = @"Match"; state.duration = 32;
        report(); step(storeQ);
        state.track.trackTitle = next.trackTitle = @"Other"; report();
        NSUInteger prior = admissions;
        drain(); HARNESS_CHECK(admissions == prior && cell == 4 && !tick);
        state.track.trackTitle = next.trackTitle = @"Match"; report(); step(storeQ);
        file = nil; ++revision; storeChanged(); drain();
        HARNESS_CHECK(admissions == prior && !tick && cell == 4);
        file = @(__FILE__); notify(UIApplicationWillEnterForegroundNotification);
        HARNESS_CHECK(currentToken && workers.count == 1 && cell == 1);
        b = currentToken; succeed();
        HARNESS_CHECK(currentToken == b && admissions == prior + 1 && !workers.count);
        file = nil; member();
        HARNESS_CHECK(!tick && !currentToken && cell == 4 && wifi == 1);
        state.position += 1; report(); HARNESS_CHECK(!storeQ.count);
        file = @(__FILE__); member();
        // A fails after the epoch changed. B starts immediately and still has all three tries.
        ++epoch; fail(); HARNESS_CHECK(!workers.count); tick();
        prior = admissions;
        for (int i = 0; i < 3; i++) { HARNESS_CHECK(workers.count == 1); fail(); advance(); }
        HARNESS_CHECK(admissions == prior + 2 && !workers.count);
        ++epoch; tick(); HARNESS_CHECK(workers.count == 1);
        ++epoch; notify(SGLosslessSourceDidChange); fail(); succeed();
        b = currentToken; currentToken = 0;
        [NSNotificationCenter.defaultCenter postNotificationName:SGLosslessWriterFailed object:@(b)];
        advance(); HARNESS_CHECK(currentToken && currentToken != b);
        file = nil; member(); HARNESS_CHECK(!tick);
        fail();
        metadataAndMembership(next);
        rememberDuringCapture([@(argv[0]) stringByDeletingLastPathComponent]);
        preferences = (id)[WithoutBitrate new];
        NSUInteger previousWrites = writes;
        SGLosslessLowerQuality(YES); report(); drain();
        HARNESS_CHECK(writes == previousWrites && !tick);
        puts("PASS registration, raw repeat, readiness, quality override, eligibility, stale lookups/results, membership, foreground and retry budgets");
    }
    return 0;
}
