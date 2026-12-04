#import "Shared/Gestures/Gestures.h"
#import "Shared/Player/PlayerState.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import "../harness-fail.h"
#import <objc/runtime.h>
#import <objc/message.h>

extern BOOL SGGestureHandlesTap(UIView *);
static id core;
id SGPlayer(void) { return core; }
SPTPlayerState *SGPlayerState(void) { return nil; }
id SGPlayerAdvanceRepeat(id<SPTPlayer> player, SPTPlayerOptions *options) { return nil; }
static SGGestureAction left = SGGestureSeekForward;
static BOOL enabled = YES;
BOOL SGFlag(NSString *key, BOOL fallback) { return enabled; }
NSArray *SGGestureZones(void) { return @[@(left), @(SGGestureNothing)]; }
NSInteger SGGestureCellAt(CGPoint point, CGSize size) { return point.x < size.width / 2 ? 0 : 1; }
double SGGestureStep(void) { return 10; }
void SGRequireClasses(NSArray *names) {}

@interface Playback : NSObject
@property double sought;
@property NSUInteger seeks;
@property id snapshot;
@end
@implementation Playback
- (id)state { return self.snapshot ?: self; }
- (BOOL)isPaused { return YES; }
- (double)position { return 100; }
- (double)positionAsOfTimestamp { return 7; }
- (double)duration { return 20; }
- (void)seekTo:(double)seconds { self.sought = seconds; self.seeks++; }
@end
@interface WrongSeek : NSObject @end
@implementation WrongSeek
- (id)state { return [Playback new]; }
- (void)seekTo:(id)value {}
@end
@interface WrongDuration : NSObject @end
@implementation WrongDuration
- (BOOL)isPaused { return YES; }
- (double)positionAsOfTimestamp { return 7; }
- (id)duration { return @20; }
@end
@interface SPTNowPlayingPlaybackControllerImplementation : NSObject
- (id)initWithPlayer:(id)p testManager:(id)m inStreamClient:(id)c;
@end
@implementation SPTNowPlayingPlaybackControllerImplementation
- (id)initWithPlayer:(id)p testManager:(id)m inStreamClient:(id)c { return [super init]; }
- (BOOL)seekingAllowed { return NO; }
- (void)seekForwardBySeconds:(double)s {}
@end
@interface Touch : NSObject
@property UIView *view;
@property CGFloat x;
@end
@implementation Touch
- (CGPoint)locationInView:(UIView *)view { return CGPointMake(_x, 0); }
@end

static __weak id recipient;
static SEL action;
@interface UITapGestureRecognizer (TestInput)
- (instancetype)initRecordingTarget:(id)t action:(SEL)a;
@end
@implementation UITapGestureRecognizer (TestInput)
- (instancetype)initRecordingTarget:(id)t action:(SEL)a {
    recipient = t;
    action = a;
    return [self initRecordingTarget:t action:a];
}
@end

static NSUInteger input(UIView *host, CGFloat x, BOOL fire) {
    Touch *touch = [Touch new];
    touch.view = host;
    touch.x = x;
    NSUInteger admitted = 0;
    for (UITapGestureRecognizer *tap in host.gestureRecognizers)
        if (tap.enabled && [tap.delegate gestureRecognizer:tap shouldReceiveTouch:(id)touch]) {
            admitted++;
            if (fire) ((void (*)(id, SEL, id))objc_msgSend)(recipient, action, tap);
        }
    return admitted;
}

int main(void) { @autoreleasepool {
    Method init = class_getInstanceMethod(UITapGestureRecognizer.class, @selector(initWithTarget:action:));
    class_addMethod(UITapGestureRecognizer.class, @selector(initWithTarget:action:), method_getImplementation(init), method_getTypeEncoding(init));
    method_exchangeImplementations(class_getInstanceMethod(UITapGestureRecognizer.class, @selector(initWithTarget:action:)),
        class_getInstanceMethod(UITapGestureRecognizer.class, @selector(initRecordingTarget:action:)));
    UIView *host = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 100, 100)];
    Playback *player = [Playback new];
    core = [WrongSeek new];
    SGGestureAttach(host);
    HARNESS_CHECK(!input(host, 0, YES) && !SGGestureHandlesTap(host));
    core = player;
    SGGestureAttach(host);
    HARNESS_CHECK(!SGGestureHandlesTap(host));
    HARNESS_CHECK(!input(host, 99, NO) && !SGGestureHandlesTap(host));
    HARNESS_CHECK(input(host, 1, NO) == 1 && SGGestureHandlesTap(host));
    player.snapshot = [WrongDuration new];
    HARNESS_CHECK(!SGGestureHandlesTap(host) && !input(host, 1, YES));
    player.snapshot = nil;
    HARNESS_CHECK(input(host, 1, NO) == 1);
    left = SGGestureSeekBack;
    HARNESS_CHECK(!SGGestureHandlesTap(host));
    HARNESS_CHECK(input(host, 1, NO) == 1 && SGGestureHandlesTap(host));
    [host.gestureRecognizers.firstObject reset];
    HARNESS_CHECK(!SGGestureHandlesTap(host));
    left = SGGestureSeekForward;
    HARNESS_CHECK(input(host, 1, YES) == 1 && player.seeks == 1 && player.sought == 17);
    UIView *reopened = [[UIView alloc] initWithFrame:host.frame];
    SGGestureAttach(reopened);
    SGGestureAttach(reopened);
    left = SGGestureSeekBack;
    HARNESS_CHECK(input(reopened, 1, YES) == 1 && player.seeks == 2 && player.sought == 0);
    left = SGGestureSeekForward;
    HARNESS_CHECK(input(reopened, 1, NO) == 1);
    @autoreleasepool {
        __attribute__((objc_precise_lifetime)) id controller = [[SPTNowPlayingPlaybackControllerImplementation alloc] initWithPlayer:nil testManager:nil inStreamClient:nil];
        HARNESS_CHECK(controller && !SGGestureHandlesTap(reopened));
        HARNESS_CHECK(!input(reopened, 1, YES) && player.seeks == 2);
    }
    HARNESS_CHECK(input(reopened, 1, NO) == 1 && SGGestureHandlesTap(reopened));
    enabled = NO;
    HARNESS_CHECK(!SGGestureHandlesTap(reopened) && !input(reopened, 1, YES) && player.seeks == 2);
    puts("gesture routing: PASS");
    return 0;
} }
