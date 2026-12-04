// A double tap on the player, read against the grid Settings draws: the recognizer, what each cell does
// and the controller (or, without one, the core player) that can perform it. The host view is each look's own
// hookup (Native/Player/PlayerGestures.x, Redesigned/Player/PlayerGestures.x), which call SGGestureAttach.
//
// The player already answers a sideways swipe with the next track and a vertical drag with the
// cards below, which leaves the double tap as the one gesture free to take.
#import "Core/SGCore.h"
#import "Gestures.h"
#import "Headers/SPTNowPlayingPlaybackController.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/WireGuard/SGWGABI.h"
#import <UIKit/UIGestureRecognizerSubclass.h>

static __weak SPTNowPlayingPlaybackControllerImplementation *sg_player;
static void (^sg_observer)(SGGestureAction action);

void SGGestureSetObserver(void (^observer)(SGGestureAction action)) {
    sg_observer = [observer copy];
}

#pragma mark - what a cell does

static BOOL matches(id obj, SEL sel, const char *result, NSArray *args) {
    return SGWGMethodMatches(class_getInstanceMethod(object_getClass(obj), sel), result, args);
}

static dispatch_block_t commandFor(SGGestureAction action) {
    if (action <= SGGestureNothing || action > SGGestureRepeat) return nil;
    SPTNowPlayingPlaybackControllerImplementation *player = sg_player;
    if (!player) {
        id<SPTPlayer> core = SGPlayer();
        if (action == SGGestureNextTrack) {
            if (!matches(core, @selector(skipToNextTrackWithOptions:), "@", @[@"@"])) return nil;
            return ^{ [core skipToNextTrackWithOptions:nil]; };
        }
        if (action == SGGesturePreviousTrack) {
            if (!matches(core, @selector(skipToPreviousTrackWithOptions:), "@", @[@"@"])) return nil;
            return ^{ [core skipToPreviousTrackWithOptions:nil]; };
        }
        if (!matches(core, @selector(state), "@", @[])) return nil;
        SPTPlayerState *state = core.state;
        switch (action) {
            case SGGestureSeekBack:
            case SGGestureSeekForward: {
                if (!matches(core, @selector(seekTo:), "v", @[@"d"]) || !matches(state, @selector(isPaused), @encode(BOOL), @[])
                    || !matches(state, @selector(duration), "d", @[])) return nil;
                BOOL paused = state.isPaused;
                if (!matches(state, paused ? @selector(positionAsOfTimestamp) : @selector(position), "d", @[])) return nil;
                double position = paused ? state.positionAsOfTimestamp : state.position;
                double to = position + (action == SGGestureSeekBack ? -SGGestureStep() : SGGestureStep());
                if (state.duration > 0) to = MIN(state.duration, to);
                return ^{ [core seekTo:MAX(0, to)]; };
            }
            case SGGesturePlayPause: {
                if (!matches(state, @selector(isPaused), @encode(BOOL), @[])) return nil;
                BOOL paused = state.isPaused;
                if (!matches(core, paused ? @selector(resume:) : @selector(pause:), "@", @[@"@"])) return nil;
                return ^{ if (paused) [core resume:nil]; else [core pause:nil]; };
            }
            case SGGestureShuffle:
            case SGGestureRepeat: {
                if (!matches(state, @selector(options), "@", @[])) return nil;
                SPTPlayerOptions *options = state.options;
                if (action == SGGestureShuffle) {
                    if (!matches(options, @selector(shufflingContext), @encode(BOOL), @[])
                        || !matches(core, @selector(setShufflingContext:), "@", @[@(@encode(BOOL))])) return nil;
                    return ^{ [core setShufflingContext:!options.shufflingContext]; };
                }
                if (!matches(options, @selector(repeatingContext), @encode(BOOL), @[])
                    || !matches(options, @selector(repeatingTrack), @encode(BOOL), @[])
                    || !matches(core, @selector(setRepeatingTrack:), "@", @[@(@encode(BOOL))])
                    || !matches(core, @selector(setRepeatingContext:), "@", @[@(@encode(BOOL))])) return nil;
                return ^{ SGPlayerAdvanceRepeat(core, options); };
            }
            default: return nil;
        }
    }
    switch (action) {
        case SGGestureNothing: return nil;
        case SGGestureSeekBack:
        case SGGestureSeekForward:
            if (!matches(player, @selector(seekingAllowed), @encode(BOOL), @[]) || !player.seekingAllowed
                || !matches(player, action == SGGestureSeekBack ? @selector(seekBackwardBySeconds:) : @selector(seekForwardBySeconds:), "v", @[@"d"])) return nil;
            return ^{
                if (action == SGGestureSeekBack) [player seekBackwardBySeconds:SGGestureStep()];
                else [player seekForwardBySeconds:SGGestureStep()];
            };
        case SGGesturePlayPause: {
            if (!matches(player, @selector(isPaused), @encode(BOOL), @[])) return nil;
            BOOL paused = player.isPaused;
            if (!matches(player, paused ? @selector(disallowResuming) : @selector(disallowPausing), @encode(BOOL), @[])
                || (paused ? player.disallowResuming : player.disallowPausing)
                || !matches(player, @selector(setPaused:), "v", @[@(@encode(BOOL))])) return nil;
            return ^{ [player setPaused:!paused]; };
        }
        case SGGestureNextTrack:
            if (!matches(player, @selector(canSkipNext), @encode(BOOL), @[]) || !player.canSkipNext
                || !matches(player, @selector(skipToNextWhileDragging:), "v", @[@(@encode(BOOL))])) return nil;
            return ^{ [player skipToNextWhileDragging:NO]; };
        case SGGesturePreviousTrack:
            if (!matches(player, @selector(skipToPreviousWhileDragging:), "v", @[@(@encode(BOOL))])) return nil;
            return ^{ [player skipToPreviousWhileDragging:NO]; };
        case SGGestureShuffle:
            if (!matches(player, @selector(isShuffling), @encode(BOOL), @[])
                || !matches(player, @selector(setGlobalShuffleMode:), "v", @[@(@encode(BOOL))])) return nil;
            return ^{ [player setGlobalShuffleMode:!player.isShuffling]; };
        case SGGestureRepeat:
            if (!matches(player, @selector(toggleRepeatMode), "v", @[])) return nil;
            return ^{ [player toggleRepeatMode]; };
    }
    return nil;
}

#pragma mark - the recognizer

static BOOL hasCommands(void) {
    if (!SGFlag(SGKeyGestures, NO)) return NO;
    for (NSNumber *zone in SGGestureZones()) if (commandFor(zone.integerValue)) return YES;
    return NO;
}

@interface SGZoneTap : UITapGestureRecognizer
@property NSInteger cell;
@property SGGestureAction admitted;
@property (weak) UIView *touchedView;
@end

@implementation SGZoneTap
- (void)reset {
    self.admitted = SGGestureNothing;
    self.touchedView = nil;
    [super reset];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    self.admitted = SGGestureNothing;
    [super touchesCancelled:touches withEvent:event];
}
@end

@interface SGGestureTarget : NSObject <UIGestureRecognizerDelegate>
@end

@implementation SGGestureTarget

static NSInteger cellAt(UIView *host, CGPoint point) {
    // The host is the queue scrolled sideways, so a tap lands in content coordinates a few million
    // points out; its bounds origin is that scroll, and taking it off gives the point on screen.
    CGRect visible = host.bounds;
    point.x -= visible.origin.x;
    point.y -= visible.origin.y;
    return SGGestureCellAt(point, visible.size);
}

static SGGestureAction actionIn(NSInteger cell) {
    NSArray<NSNumber *> *zones = SGGestureZones();
    if (cell < 0 || cell >= (NSInteger)zones.count) return SGGestureNothing;
    return (SGGestureAction)zones[(NSUInteger)cell].integerValue;
}

static dispatch_block_t claimedCommand(SGZoneTap *tap) {
    if (!tap.enabled || !tap.admitted || !SGFlag(SGKeyGestures, NO) || actionIn(tap.cell) != tap.admitted) return nil;
    return commandFor(tap.admitted);
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    SGZoneTap *tap = (SGZoneTap *)recognizer;
    tap.cell = cellAt(tap.view, [touch locationInView:tap.view]);
    tap.admitted = actionIn(tap.cell);
    tap.touchedView = touch.view;
    if (claimedCommand(tap)) return YES;
    tap.admitted = SGGestureNothing;
    return NO;
}

- (void)doubleTapped:(SGZoneTap *)tap {
    SGGestureAction action = tap.admitted;
    dispatch_block_t command = claimedCommand(tap);
    tap.admitted = SGGestureNothing;
    if (!command) return;
    if (sg_observer) sg_observer(action);
    command();
}

@end

static SGGestureTarget *target(void) {
    static SGGestureTarget *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [SGGestureTarget new]; });
    return shared;
}

// Spotify's own single tap on the player scrolls it to the cards below, and would fire on the first
// of a pair as well; every one above the artwork is asked to wait for the double tap to miss.
static void yieldSingleTaps(UIView *host, UITapGestureRecognizer *tap) {
    for (UIView *view = host; view; view = view.superview) {
        for (UIGestureRecognizer *other in view.gestureRecognizers) {
            if (other == tap || ![other isKindOfClass:UITapGestureRecognizer.class]) continue;
            if (((UITapGestureRecognizer *)other).numberOfTapsRequired != 1) continue;
            [other requireGestureRecognizerToFail:tap];
        }
    }
}

static char kTapKey, kSeenKey;

BOOL SGGestureHandlesTap(UIView *cover) {
    for (UIView *host = cover; host; host = host.superview) {
        SGZoneTap *tap = objc_getAssociatedObject(host, &kTapKey);
        if (tap.view == host && [tap.touchedView isDescendantOfView:cover] && claimedCommand(tap)) return YES;
    }
    return NO;
}

// Spotify adds its own recognizers as the player's controllers load, which is not ordered against
// this hook: the count of what stands above the artwork is watched so a later one still yields.
static NSUInteger tapsAbove(UIView *host) {
    NSUInteger count = 0;
    for (UIView *view = host; view; view = view.superview) count += view.gestureRecognizers.count;
    return count;
}

void SGGestureAttach(UIView *host) {
    if (!host) return;
    UITapGestureRecognizer *tap = objc_getAssociatedObject(host, &kTapKey);
    if (!hasCommands()) {
        tap.enabled = NO;
        return;
    }
    if (tap.view != host) {
        tap = [[SGZoneTap alloc] initWithTarget:target() action:@selector(doubleTapped:)];
        tap.numberOfTapsRequired = 2;
        tap.delegate = target();
        [host addGestureRecognizer:tap];
        objc_setAssociatedObject(host, &kTapKey, tap, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    tap.enabled = YES;
    NSNumber *seen = objc_getAssociatedObject(host, &kSeenKey);
    NSUInteger now = tapsAbove(host);
    if (seen.unsignedIntegerValue == now) return;
    objc_setAssociatedObject(host, &kSeenKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    yieldSingleTaps(host, tap);
}

#pragma mark - hooks

%hook SPTNowPlayingPlaybackControllerImplementation
- (id)initWithPlayer:(id)player testManager:(id)manager inStreamClient:(id)client {
    id controller = %orig;
    sg_player = [controller isKindOfClass:NSClassFromString(@"SPTNowPlayingPlaybackControllerImplementation")] ? controller : nil;
    return controller;
}
%end

%ctor {
    Class cls = NSClassFromString(@"SPTNowPlayingPlaybackControllerImplementation");
    // Validate the capture hook as well: Logos can otherwise install an absent method.
    if (!SGWGMethodMatches(class_getInstanceMethod(cls, @selector(initWithPlayer:testManager:inStreamClient:)), "@", @[@"@", @"@", @"@"])) return;
    %init;
    SGRequireClasses(@[@"SPTNowPlayingPlaybackControllerImplementation"]);
}
