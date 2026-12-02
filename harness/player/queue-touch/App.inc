@interface TouchPlayer : QueuePlayer
@property UILabel *header;
@end

@implementation TouchPlayer
- (id)skipToNextTrackWithOptions:(id)options track:(SPTPlayerTrack *)track {
    id result = [super skipToNextTrackWithOptions:options track:track];
    self.header.text = self.currentQueue.track.trackTitle;
    return result;
}
- (id)setQueue:(QueueSnapshot *)queue options:(SPTCommandOptions *)options {
    if (![NSProcessInfo.processInfo.arguments containsObject:@"-holdQueueAcknowledgement"]) self.currentQueue = queue;
    NSUInteger slot = [queue.nextTracks indexOfObjectPassingTest:^BOOL(SPTPlayerTrack *track, NSUInteger idx, BOOL *stop) {
        return [track.trackTitle isEqual:@"Song 2"];
    }];
    self.header.text = [NSString stringWithFormat:@"Song 2 at %tu", slot];
    return nil;
}
@end

@interface PullReadout : UILabel
@property (weak) UITableView *table;
@property CGFloat minimumDuringDrag;
@end
@implementation PullReadout
- (NSString *)accessibilityValue {
    CGFloat pixels = self.window.screen.scale;
    return [NSString stringWithFormat:@"%.2f %.2f", self.minimumDuringDrag * pixels,
            (self.table.contentOffset.y + self.table.adjustedContentInset.top) * pixels];
}
@end

@interface QueueReportWindow : UIWindow
@property PullReadout *readout;
@end
@implementation QueueReportWindow
- (void)sendEvent:(UIEvent *)event {
    UITouch *touch = event.allTouches.anyObject;
    [super sendEvent:event];
    UITableView *table = self.readout.table;
    if (table.isDragging && touch.phase == UITouchPhaseMoved)
        self.readout.minimumDuringDrag = MIN(self.readout.minimumDuringDrag, table.contentOffset.y + table.adjustedContentInset.top);
    if (touch && touch.phase == UITouchPhaseBegan && [state.queueRevision isEqual:@"1"] &&
        [NSProcessInfo.processInfo.arguments containsObject:@"-updateOnTouch"]) {
        NSArray *upcoming = player.currentQueue.nextTracks;
        NSArray *next = [upcoming subarrayWithRange:NSMakeRange(1, upcoming.count - 1)];
        player.currentQueue.nextTracks = next;
        [state setValue:next forKey:@"future"];
        state.queueRevision = @"2";
        for (id<SGPlayerStateObserver> observer in observers.allObjects)
            if ([observer respondsToSelector:@selector(playerStateDidReport:)]) [observer playerStateDidReport:state];
    }
}
@end
// Compact's overlay dismiss pan waits for the NPV collection view's scroll pan. The
// queue overlay is a sibling of that collection, not content inside it.
@interface _TtC19MainUI_TabBarUIImpl25CompactGestureCoordinator : NSObject <UIGestureRecognizerDelegate> {
    UIPanGestureRecognizer *$__lazy_storage_$_dismissPanGesture;
}
- (void)attachTo:(UIView *)host list:(UIScrollView *)list;
@end
@implementation _TtC19MainUI_TabBarUIImpl25CompactGestureCoordinator
- (void)attachTo:(UIView *)host list:(UIScrollView *)list {
    $__lazy_storage_$_dismissPanGesture = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleDismissPan:)];
    $__lazy_storage_$_dismissPanGesture.delegate = self;
    [host addGestureRecognizer:$__lazy_storage_$_dismissPanGesture];
    [$__lazy_storage_$_dismissPanGesture requireGestureRecognizerToFail:list.panGestureRecognizer];
}
- (BOOL)gestureRecognizerShouldBegin:(UIPanGestureRecognizer *)pan {
    return [pan velocityInView:window].y > 0;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)pan shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    // Exercise an eligible overlay pan even on UIKit versions whose default arbitration favors the nested table.
    return [other.view isKindOfClass:UITableView.class] && other == ((UITableView *)other.view).panGestureRecognizer;
}
- (void)handleDismissPan:(UIPanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateBegan) ((TouchPlayer *)player).header.text = @"Overlay dismiss began";
}
@end

@interface TouchApp : UIResponder <UIApplicationDelegate>
@property _TtC19MainUI_TabBarUIImpl25CompactGestureCoordinator *coordinator;
@end

@implementation TouchApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    window = [[QueueReportWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UIViewController *host = [UIViewController new];
    window.rootViewController = host;
    host.view.backgroundColor = UIColor.blackColor;
    [window makeKeyAndVisible];

    TouchPlayer *service = [TouchPlayer new];
    player = service;
    player.currentQueue = [QueueSnapshot new];
    NSMutableArray *next = [NSMutableArray array];
    NSUInteger count = [NSProcessInfo.processInfo.arguments containsObject:@"-shortQueue"] ? 1 : 50;
    for (NSUInteger i = 0; i < count; i++) {
        NSString *title = [NSString stringWithFormat:@"Song %tu", i];
        QueueTrack *track = song(title, title);
        [track setValue:[NSString stringWithFormat:@"spotify:track:%tu", i] forKey:@"URI"];
        [next addObject:track];
    }
    player.currentQueue.nextTracks = next;
    if ([NSProcessInfo.processInfo.arguments containsObject:@"-history"]) {
        QueueTrack *prior = song(@"before", @"Earlier song");
        [prior setValue:@"spotify:track:before" forKey:@"URI"];
        player.currentQueue.prevTracks = @[prior];
    }
    player.currentQueue.track = song(@"current", @"Current");
    state = [QueueState new];
    state.queueRevision = @"1";
    state.playbackId = @"session";
    [state setValue:player.currentQueue.track forKey:@"track"];
    [state setValue:next forKey:@"future"];

    UIScrollView *outer = [[UICollectionView alloc] initWithFrame:host.view.bounds collectionViewLayout:[UICollectionViewFlowLayout new]];
    outer.accessibilityIdentifier = @"scrolling_npv_collection_view_accessibility_identifier";
    outer.alwaysBounceVertical = YES;
    outer.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [host.view addSubview:outer];
    [outer.panGestureRecognizer addTarget:self action:@selector(pulled:)];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"-updateOnTouch"]) {
        // Let the report arrive after hit-testing but before UIKit delivers the grip's touch.
        UITapGestureRecognizer *tap = [UITapGestureRecognizer new];
        tap.delaysTouchesBegan = YES;
        [host.view addGestureRecognizer:tap];
    }
    PullReadout *readout = [[PullReadout alloc] initWithFrame:CGRectMake(24, 64, 240, 48)];
    service.header = readout;
    service.header.accessibilityIdentifier = @"player-header";
    service.header.text = @"Player";
    [outer addSubview:service.header];
    UIViewController *page = SGRPlayerQueuePage();
    [host addChildViewController:page];
    page.view.frame = CGRectInset(outer.bounds, 0, 120);
    [outer addSubview:page.view];
    [page didMoveToParentViewController:host];
    SGRPlayerQueuePageConfigure(page, 66, nil);
    UITableViewController *list = (UITableViewController *)page.childViewControllers.firstObject;
    readout.table = list.tableView;
    ((QueueReportWindow *)window).readout = readout;
    if ([NSProcessInfo.processInfo.arguments containsObject:@"-overlay"]) {
        [host.view addSubview:page.view];
        [host.view addSubview:service.header];
        service.header.userInteractionEnabled = YES;
        self.coordinator = [_TtC19MainUI_TabBarUIImpl25CompactGestureCoordinator new];
        [self.coordinator attachTo:host.view list:outer];
    }
    if ([NSProcessInfo.processInfo.arguments containsObject:@"-delayForQueuePan"]) {
        // Exercise a pending scroll before UIKit delivers touches to the control.
        list.tableView.panGestureRecognizer.delaysTouchesBegan = YES;
    }
    return YES;
}

- (void)pulled:(UIPanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateBegan && [pan velocityInView:window].y > 0) {
        ((TouchPlayer *)player).header.text = @"Dismissed";
        window.rootViewController.childViewControllers.firstObject.view.hidden = YES;
    }
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(TouchApp.class)); }
}
