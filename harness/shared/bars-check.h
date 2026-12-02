#import "Redesigned/Kit/SGRPlayingBarsView.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Core/SGPrefs.h"
#import "../harness-fail.h"
#import <objc/runtime.h>

@interface BarsFixtureStatefulAnimationView : UIView
@property NSUInteger alphaWrites;
@end
@implementation BarsFixtureStatefulAnimationView
- (void)setAlpha:(CGFloat)value { self.alphaWrites++; [super setAlpha:value]; }
@end

static UIView *barsSignal(UIView *row, BOOL active) {
    UIView *wrapper = [[UIView alloc] initWithFrame:CGRectMake(18, 12, active ? 12 : 0, 12)];
    wrapper.accessibilityIdentifier = @"Components.UI.PlayIndicator";
    wrapper.alpha = active ? .75 : 0;
    BarsFixtureStatefulAnimationView *paint = [[BarsFixtureStatefulAnimationView alloc] initWithFrame:CGRectMake(0,0,12,12)];
    paint.alpha = .625;
    paint.alphaWrites = 0;
    [wrapper addSubview:paint]; [row addSubview:wrapper];
    return wrapper;
}

static SGRPlayingBarsView *barsIn(UIView *view) {
    if ([view isKindOfClass:SGRPlayingBarsView.class]) return (id)view;
    for (UIView *child in view.subviews) {
        SGRPlayingBarsView *bars = barsIn(child);
        if (bars) return bars;
    }
    return nil;
}

static void barsToggle(BOOL on) {
    SGSetEnabled(SGRKeyPlayingBars, on);
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayingBarsDidChangeNotification object:nil];
}

static void checkAccentDelivery(SGRPlayingBarsView *bars, BOOL inlineStyle, dispatch_block_t then) {
    extern UIColor *harnessPageAccent;
    CALayer *layer = bars.layer.sublayers.firstObject;
    CFTimeInterval phase = [layer animationForKey:@"transform.scale.y"].beginTime;
    harnessPageAccent = UIColor.magentaColor;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRAccentDidChangeNotification object:nil];
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(CGColorEqualToColor(layer.backgroundColor, (inlineStyle ? UIColor.magentaColor : UIColor.whiteColor).CGColor));
        HARNESS_CHECK([layer animationForKey:@"transform.scale.y"].beginTime == phase);
        then();
    });
}
