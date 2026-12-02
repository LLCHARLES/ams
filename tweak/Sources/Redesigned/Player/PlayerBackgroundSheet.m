#import "PlayerBackgroundSheet.h"
#import "Player.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"

@interface SGRBackgroundPage : SGModPage
@end

static UISlider *trackingSlider(UIView *view) {
    if ([view isKindOfClass:UISlider.class] && ((UISlider *)view).tracking) return (UISlider *)view;
    for (UIView *child in view.subviews) {
        UISlider *slider = trackingSlider(child);
        if (slider) return slider;
    }
    return nil;
}

@implementation SGRBackgroundPage
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [NSNotificationCenter.defaultCenter removeObserver:self name:SGRVisualiserStyleDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(tick) name:SGRVisualiserStyleDidChangeNotification object:nil];
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [NSNotificationCenter.defaultCenter removeObserver:self name:SGRVisualiserStyleDidChangeNotification object:nil];
}
- (void)tick {
    if (!trackingSlider(self.tableView)) [super tick];
}
- (BOOL)accessibilityPerformEscape {
    [self.navigationController dismissViewControllerAnimated:YES completion:nil];
    return YES;
}
@end

static __weak UINavigationController *sg_sheet;

@interface SGRBackgroundNavigation : UINavigationController <UISheetPresentationControllerDelegate>
@end
@implementation SGRBackgroundNavigation
- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    if (sg_sheet == self) sg_sheet = nil;
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed && sg_sheet == self) sg_sheet = nil;
}
@end

static UIViewController *owner(UIView *source) {
    UIResponder *responder = source;
    while (responder && ![responder isKindOfClass:UIViewController.class]) responder = responder.nextResponder;
    return (UIViewController *)responder;
}

static UIViewController *presenter(UIView *source) {
    UIViewController *host = nil;
    for (UIViewController *candidate = source.window.rootViewController; candidate; candidate = candidate.presentedViewController)
        if ([source isDescendantOfView:candidate.viewIfLoaded]) host = candidate;
    return host;
}

dispatch_block_t SGRPlayerBackgroundPresentation(UIView *anchor, BOOL (^isCurrent)(UIView *)) {
    __weak UIView *source = anchor;
    __weak UIWindow *window = anchor.window;
    __weak UIViewController *player = owner(anchor), *original = presenter(anchor);
    return ^{
        if (sg_sheet || !window || !player || !original) return;
        __block __weak SGModPage *weakPage;
        SGRBackgroundPage *page = [[SGRBackgroundPage alloc] initWithTitle:SGL(@"settings.player.background.sheet", @"Background & Visualizer")
            intro:nil sections:SGRPlayerSheetSections(^SGModPage *{ return weakPage; }) footer:nil];
        weakPage = page;
        SGRBackgroundNavigation *nav = [[SGRBackgroundNavigation alloc] initWithRootViewController:page];
        __weak SGRBackgroundNavigation *weakNav = nav;
        page.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
            primaryAction:[UIAction actionWithHandler:^(UIAction *action) { [weakNav dismissViewControllerAnimated:YES completion:nil]; }]];
        nav.modalPresentationStyle = UIModalPresentationPageSheet;
        SGPresentDark(nav);
        UISheetPresentationController *sheet = nav.sheetPresentationController;
        sheet.delegate = nav;
        sheet.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
        sheet.selectedDetentIdentifier = UISheetPresentationControllerDetentIdentifierMedium;
        sheet.prefersGrabberVisible = YES;
        sheet.prefersEdgeAttachedInCompactHeight = YES;
        sg_sheet = nav;
        __block NSUInteger attempts = 0;
        __block dispatch_block_t present;
        present = ^{
            UIViewController *from = original;
            BOOL valid = from && source.window && source.window == window && isCurrent(source) && owner(source) == player &&
                player && presenter(source) == from && !player.isBeingDismissed && !from.isBeingDismissed &&
                !SGRPlayerClosePending() && (!SGRPlayerField() || SGRPlayerIsVisible());
            if (valid && (!from.presentedViewController || from.presentedViewController.isBeingDismissed)) {
                if (!from.isBeingPresented && !from.transitionCoordinator && !from.presentedViewController) {
                    [from presentViewController:nav animated:YES completion:nil];
                    present = nil;
                    return;
                }
                // The same one-second settling window as the sound panel.
                if (++attempts < 20) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC), dispatch_get_main_queue(), present);
                    return;
                }
            }
            sg_sheet = nil;
            present = nil;
        };
        dispatch_async(dispatch_get_main_queue(), present);
    };
}
