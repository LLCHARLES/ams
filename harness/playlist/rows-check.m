// The hairline under a playlist's track row (applyRow in Redesigned/Playlist/PlaylistRows.x): a 402x64 Encore.ListRow
// with its 48pt artwork 16pt in from the leading edge (trees/clean/playlist/02.txt). Left to right the line runs from
// 12pt after the artwork to 16pt short of the right edge; right to left the artwork is on the right and the line runs
// from 16pt in from the left edge to 12pt before the artwork. This file includes the generated rows source to reach the
// static function. Exits nonzero on the first failed check.
#import <UIKit/UIKit.h>
#import "../harness-fail.h"
#ifdef SGR_PLAYLIST_APP
#import "../shared/bars-check.h"
#import "../shared/bars-player.h"
#import "Redesigned/Kit/SGRRestyle.h"

static id coldAllocation(id cls, SEL cmd) { HARNESS_FAIL(@"cold OFF allocated playing bars"); }
static IMP savedAlloc;
@interface BarsCoverController : UIViewController <UIPopoverPresentationControllerDelegate>
@end
@implementation BarsCoverController
- (UIModalPresentationStyle)adaptivePresentationStyleForPresentationController:(UIPresentationController *)controller
                                                              traitCollection:(UITraitCollection *)traits { return UIModalPresentationNone; }
@end

static void checkCoveredRow(UIView *bars, dispatch_block_t then) {
    UIWindow *window = bars.window;
    CALayer *bar = bars.layer.sublayers.firstObject;
    HARNESS_CHECK(window.isKeyWindow && bar.animationKeys.count);
    BarsCoverController *cover = [BarsCoverController new];
    cover.modalPresentationStyle = UIModalPresentationOverFullScreen;
    [window.rootViewController presentViewController:cover animated:NO completion:^{
        UIViewController *tip = [UIViewController new];
        tip.modalPresentationStyle = UIModalPresentationPopover;
        tip.preferredContentSize = CGSizeMake(80, 44);
        tip.popoverPresentationController.delegate = cover;
        tip.popoverPresentationController.sourceView = cover.view;
        tip.popoverPresentationController.sourceRect = CGRectMake(100,60,1,1);
        tip.popoverPresentationController.permittedArrowDirections = UIPopoverArrowDirectionUp;
        [cover presentViewController:tip animated:NO completion:^{
            CGRect mark = [bars convertRect:bars.bounds toView:window];
            HARNESS_CHECK(window.isKeyWindow && bars.window == window && cover.view.window == window);
            HARNESS_CHECK(CGRectContainsRect([cover.view convertRect:cover.view.bounds toView:window], mark));
            HARNESS_CHECK(!CGRectIntersectsRect([tip.view convertRect:tip.view.bounds toView:window], mark));
            SGRPlayingBarsVisibilityChanged();
            HARNESS_CHECK(!bar.animationKeys.count);
            [window.rootViewController dismissViewControllerAnimated:NO completion:^{
                SGRPlayingBarsVisibilityChanged();
                HARNESS_CHECK(bar.animationKeys.count);
                then();
            }];
        }];
    }];
}
void playlistBarsCold(void) {
    HARNESS_CHECK(![NSUserDefaults.standardUserDefaults objectForKey:SGRKeyPlayingBars]);
    Class cls = object_getClass(SGRPlayingBarsView.class);
    savedAlloc = class_getMethodImplementation(cls, @selector(alloc));
    class_addMethod(cls, @selector(alloc), (IMP)coldAllocation, "@@:");
}
void playlistBarsCheck(UIView *cell, UIView *neighbor, UIView *art, UIImageView *host) {
    SGRFixturePlayingTrack(@"spotify:track:5673WA8EEUSPx1ir26lhGW");
    UIView *stack = [[UIView alloc] initWithFrame:art.superview.bounds];
    [art.superview addSubview:stack];
    UIView *wrapper = barsSignal(stack, YES);
    UIView *inactive = barsSignal(SGRFindByIdentifier(neighbor, @"Encore.ListRow", NULL), NO);
    BarsFixtureStatefulAnimationView *paint = (id)wrapper.subviews.firstObject;
    for (UIView *v in @[cell,neighbor]) { [v setNeedsLayout]; [v layoutIfNeeded]; }
    HARNESS_CHECK(!barsIn(cell) && !paint.alphaWrites);
    class_replaceMethod(object_getClass(SGRPlayingBarsView.class), @selector(alloc), savedAlloc, "@@:");
    barsToggle(YES);
    SGRPlayingBarsView *bars = barsIn(cell);
    HARNESS_CHECK(bars && bars.superview == art.superview && CGRectEqualToRect(bars.frame, art.frame));
    HARNESS_CHECK(!barsIn(neighbor) && inactive.alpha == 0 && inactive.subviews.firstObject.alpha == .625);
    UIImageView *latest = nil;
    for (UIColor *color in @[UIColor.redColor, UIColor.orangeColor]) {
        [latest removeFromSuperview];
        latest = [[UIImageView alloc] initWithFrame:host.bounds];
        latest.backgroundColor = color;
        [host addSubview:latest];
        [cell setNeedsLayout]; [cell layoutIfNeeded];
        HARNESS_CHECK(barsIn(cell) == bars && paint.alpha == 0 && wrapper.alpha == .75);
        HARNESS_CHECK([art.superview.subviews indexOfObject:art] < [art.superview.subviews indexOfObject:bars]);
    }
    dispatch_block_t transfer = ^{
        barsToggle(NO);
        HARNESS_CHECK(!barsIn(cell) && paint.alpha == .625 && host.subviews.lastObject == latest);
        stack.hidden = YES;
        wrapper.alpha = 1;
        barsToggle(YES);
        HARNESS_CHECK(!barsIn(cell) && paint.alpha == .625);
        stack.hidden = NO;
        stack.alpha = 0;
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(!barsIn(cell) && wrapper.alpha == 1 && paint.alpha == .625);
            stack.alpha = 1;
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK(barsIn(cell) && paint.alpha == 0);
                SGRFixturePlayingTrack(@"spotify:track:0000000000000000000001");
                wrapper.alpha = 0;
                inactive.bounds = CGRectMake(0,0,12,12);
                inactive.alpha = .75;
                dispatch_async(dispatch_get_main_queue(), ^{
                    HARNESS_CHECK(!barsIn(cell) && paint.alpha == .625);
                    HARNESS_CHECK(barsIn(neighbor) && inactive.subviews.firstObject.alpha == 0);
                    wrapper.alpha = 1;
                    inactive.bounds = CGRectZero;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        HARNESS_CHECK(barsIn(cell) && paint.alpha == 0 && !barsIn(neighbor) && inactive.subviews.firstObject.alpha == .625);
                        wrapper.alpha = 0;
                        [(UICollectionViewCell *)cell prepareForReuse];
                        cell.accessibilityIdentifier = @"Playlist.NonTrack";
                        dispatch_async(dispatch_get_main_queue(), ^{
                            HARNESS_CHECK(!barsIn(cell) && paint.alpha == .625);
                            barsToggle(NO);
                            NSLog(@"[harness] PASS playlist playing bars");
                            exit(0);
                        });
                    });
                });
            });
        });
    };
    checkAccentDelivery(bars, NO, ^{ checkCoveredRow(bars, transfer); });
}
#else
#include "gen/PlaylistRows.m"

__attribute__((constructor(101))) static void sgr_rowsDefaults(void) {
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"spotifyglass.redesign"];
}

static CGRect hairlineOf(BOOL rtl) {
    UISemanticContentAttribute direction = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    UIView *cell = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 402, 64)];
    UIView *row = [[UIView alloc] initWithFrame:cell.bounds];
    row.accessibilityIdentifier = @"Encore.ListRow";
    cell.semanticContentAttribute = row.semanticContentAttribute = direction;
    [cell addSubview:row];
    UIView *art = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 402 - 16 - 48 : 16, 8, 48, 48)];
    art.accessibilityIdentifier = @"Encore.ImageView";
    [row addSubview:art];
    HARNESS_CHECK(applyRow(cell));
    CALayer *line = nil;
    for (CALayer *layer in row.layer.sublayers) if (CGRectGetHeight(layer.frame) < 1) line = layer;
    if (!line || line.hidden || CGRectGetWidth(line.frame) < 1)
        HARNESS_FAIL(@"%@: the row has no hairline (%@)", rtl ? @"right to left" : @"left to right", line ? NSStringFromCGRect(line.frame) : @"none");
    return line.frame;
}

static void expect(NSString *what, CGRect line, CGFloat from, CGFloat to) {
    if (fabs(CGRectGetMinX(line) - from) > 0.01 || fabs(CGRectGetMaxX(line) - to) > 0.01) {
        HARNESS_FAIL(@"%@: the hairline spans %.1f..%.1f, expected %.1f..%.1f", what, CGRectGetMinX(line), CGRectGetMaxX(line), from, to);
    }
    NSLog(@"[harness] %@: hairline %.1f..%.1f", what, CGRectGetMinX(line), CGRectGetMaxX(line));
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        expect(@"left to right", hairlineOf(NO), 76, 386);
        expect(@"right to left", hairlineOf(YES), 16, 326);
        NSLog(@"[harness] PASS rows");
        fprintf(stderr, "[harness] PASS rows\n");
    }
    return 0;
}
#endif
