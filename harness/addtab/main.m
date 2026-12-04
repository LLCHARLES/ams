// Add a Tab harness: Shared/Navigation/AddTabSheet.m and TabIcons.m run for real in the simulator, over a
// stand-in for Spotify's Encore classes (a few glyphs drawn as SF Symbols), with Links.x compiled as it
// is (no dispatcher, so every link is "unknown" and let through, as before Spotify has set it up).
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import "Shared/Navigation/AddTabSheet.h"
#import "Shared/Navigation/TabIcons.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Core/SGViewTree.h"
#import "Core/SGLocalize.h"
#import "../harness-fail.h"
#import "../tabbar/touch.h"

#pragma mark - Spotify's classes, by the names TabIcons.m looks for

@interface SGHarnessGlyph : NSObject
@property (nonatomic, copy) NSString *name;
@end
@implementation SGHarnessGlyph
@end

@interface SPTEncoreIcon : NSObject
@end
@implementation SPTEncoreIcon
static id glyph(NSString *name) { SGHarnessGlyph *g = [SGHarnessGlyph new]; g.name = name; return g; }
+ (id)home { return glyph(@"home"); }
+ (id)search { return glyph(@"search"); }
+ (id)heart { return glyph(@"heart"); }
+ (id)podcasts { return glyph(@"podcasts"); }
+ (id)star { return glyph(@"star"); }
+ (id)playlist { return glyph(@"playlist"); }
+ (id)plus { return glyph(@"plus"); }
+ (id)queue { return glyph(@"queue"); }
+ (id)collection { return glyph(@"collection"); }
// Not glyphs: one takes an argument, one returns no object, one has no name.
+ (id)iconNamed:(NSString *)name { return glyph(name); }
+ (NSInteger)count { return 8; }
+ (id)helper { return [NSObject new]; }
@end

@interface SPTEncoreIconView : UIImageView
- (instancetype)initWithIcon:(id)icon;
- (void)setForegroundColor:(UIColor *)color;
@end
@implementation SPTEncoreIconView
- (instancetype)initWithIcon:(id)icon {
    NSDictionary *symbols = @{@"home": @"house", @"search": @"magnifyingglass", @"heart": @"heart", @"podcasts": @"mic",
                              @"star": @"star", @"playlist": @"music.note.list", @"plus": @"plus", @"queue": @"list.bullet",
                              @"collection": @"books.vertical"};
    if (!(self = [super initWithImage:[UIImage systemImageNamed:symbols[[icon name]] ?: @"questionmark"]])) return nil;
    self.contentMode = UIViewContentModeScaleAspectFit;
    return self;
}
- (void)setForegroundColor:(UIColor *)color { self.tintColor = color; }
@end

#pragma mark - the app

@interface SGHarnessRoot : UIViewController
@property (nonatomic, copy) void (^onAppearance)(UIViewController *);
@end
@implementation SGHarnessRoot
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    void (^open)(UIViewController *) = self.onAppearance;
    self.onAppearance = nil;
    if (open) dispatch_async(dispatch_get_main_queue(), ^{ open(self); });
}
@end

@interface SGHarnessScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

static void after(double seconds, dispatch_block_t block) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

static UITableViewController *topPage(UIViewController *root) {
    UINavigationController *nav = (id)(root.navigationController ?: root).presentedViewController;
    return (UITableViewController *)nav.topViewController;
}

static void tap(UITableViewController *page, NSInteger section, NSInteger row) {
    NSLog(@"[harness] tap %ld.%ld on %@", (long)section, (long)row, page.title);
    [page.tableView.delegate tableView:page.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]];
}

static NSIndexPath *findRow(UITableViewController *page, NSString *title) {
    UITableView *table = page.tableView;
    for (NSInteger section = 0; section < table.numberOfSections; section++) {
        for (NSInteger row = 0; row < [table numberOfRowsInSection:section]; row++) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:row inSection:section];
            UITableViewCell *cell = [table cellForRowAtIndexPath:path] ?: [table.dataSource tableView:table cellForRowAtIndexPath:path];
            if ([((UIListContentConfiguration *)cell.contentConfiguration).text isEqual:title]) return path;
        }
    }
    return nil;
}

static NSIndexPath *rowNamed(UITableViewController *page, NSString *title) {
    NSIndexPath *path = findRow(page, title);
    if (!path) HARNESS_FAIL(@"%@ has no row named %@", page.title, title);
    return path;
}

static UITableViewCell *reveal(UITableViewController *page, NSIndexPath *path) {
    [page.tableView scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
    [page.tableView layoutIfNeeded];
    UITableViewCell *cell = [page.tableView cellForRowAtIndexPath:path];
    HARNESS_CHECK(cell);
    return cell;
}

static void until(BOOL (^ready)(void), NSString *event) {
    NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + 5;
    while (!ready() && NSProcessInfo.processInfo.systemUptime < deadline) CFRunLoopRunInMode(kCFRunLoopDefaultMode, .01, false);
    if (!ready()) HARNESS_FAIL(@"did not reach %@", event);
}

static void tapName(UITableViewController *page, NSString *title) {
    until(^BOOL { return page.view.window && !page.navigationController.transitionCoordinator; }, page.title);
    [page.view layoutIfNeeded];
    NSIndexPath *path = rowNamed(page, title);
    reveal(page, path);
    tap(page, path.section, path.row);
}

static void finishDraft(UITableViewController *page, BOOL save) {
    until(^BOOL {
        UIViewController *top = topPage(page);
        return [top.title isEqual:@"Edit Tab"] && !top.navigationController.transitionCoordinator && top.navigationItem.rightBarButtonItem.enabled;
    }, @"editable draft after picker");
    UIViewController *sheet = topPage(page);
    UIBarButtonItem *action = save ? sheet.navigationItem.rightBarButtonItem : sheet.navigationItem.leftBarButtonItem;
    HARNESS_CHECK(action.enabled);
    [UIApplication.sharedApplication sendAction:action.action to:action.target from:action forEvent:nil];
    until(^BOOL { return !topPage(page); }, @"sheet dismissal");
}

static UITableViewController *openDraft(UITableViewController *page, NSString *name) {
    tapName(page, name);
    until(^BOOL { return [topPage(page).title isEqual:@"Edit Tab"] && !topPage(page).navigationController.isBeingPresented; }, @"Edit Tab");
    return topPage(page);
}

static UITextField *nameField(UITableViewController *page) {
    UITableViewCell *cell = reveal(page, [NSIndexPath indexPathForRow:0 inSection:0]);
    __block UITextField *field;
    SGForEachView(cell, ^(UIView *v) { if ([v isKindOfClass:UITextField.class]) field = (id)v; });
    HARNESS_CHECK(field);
    return field;
}

static void checkCustomDraft(UITableViewController *page) {
    UITableViewController *sheet = openDraft(page, @"Liked Songs");
    tapName(sheet, @"Link");
    tapName(topPage(page), @"Queue");
    until(^BOOL { return topPage(page) == sheet && !sheet.navigationController.transitionCoordinator; }, @"destination picker dismissal");
    tapName(sheet, @"Apart, on the right");
    finishDraft(page, YES);
    HARNESS_CHECK([SGRNavbarSplit().lastObject[@"id"] isEqual:@"liked"] && [SGRNavbarSplit().lastObject[@"uri"] isEqual:@"spotify:now-playing:queue"]);
    sheet = openDraft(page, @"Liked Songs");
    tapName(sheet, @"Remove Tab");
    UIAlertController *alert = (id)sheet.presentedViewController;
    HARNESS_CHECK(alert.actions.count == 2 && SGRNavbarSplit().count == 2);
    if (sheet.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPad) HARNESS_CHECK(alert.popoverPresentationController.sourceView.window);
    UIAlertAction *remove = alert.actions.firstObject;
    HARNESS_CHECK(remove.style == UIAlertActionStyleDestructive);
    void (^handler)(UIAlertAction *) = [remove valueForKey:@"handler"];
    [alert dismissViewControllerAnimated:NO completion:^{ handler(remove); }];
    until(^BOOL { return !topPage(page); }, @"confirmed removal");
    HARNESS_CHECK(([[SGRNavbarSplit() valueForKey:@"id"] isEqual:@[@"검색하기"]]));
    puts("[harness] PASS organizer drafts and empty-group drag");
    exit(0);
}

static void checkStockShrink(UITableViewController *page) {
    NSIndexPath *from = rowNamed(page, @"Songs"), *last = rowNamed(page, @"Stale");
    SGRSetNavbarStock(@[@"Home"]);
    @try {
        [page.tableView.dataSource tableView:page.tableView moveRowAtIndexPath:from toIndexPath:last];
    } @catch (NSException *exception) {
        HARNESS_FAIL(@"drag after stock shrink: %@", exception.reason);
    }
    HARNESS_CHECK(([[SGRNavbarLayout() valueForKey:@"id"] isEqual:@[@"Home", @"songs"]] && [SGRNavbarLayout().lastObject[@"uri"] isEqual:@"spotify:collection:tracks"]));
    puts("[harness] PASS drag after stock shrink");
    exit(0);
}

static void checkOrganizer(UITableViewController *page) {
    [UIView setAnimationsEnabled:NO];
    NSArray *before = SGRNavbarLayout();
    UITableViewController *sheet = openDraft(page, @"검색");
    UITextField *field = nameField(sheet);
    HARNESS_CHECK(!field.text.length && [field.placeholder isEqual:@"검색"]);
    [field becomeFirstResponder];
    HARNESS_CHECK(field.isFirstResponder && sheet.navigationItem.rightBarButtonItem.enabled);
    field.text = @"Discard me";
    [field sendActionsForControlEvents:UIControlEventEditingChanged];
    tapName(sheet, @"Main bar");
    finishDraft(page, NO);
    HARNESS_CHECK([before isEqual:SGRNavbarLayout()] && SGRNavbarSplit().count == 1);
    sheet = openDraft(page, @"검색");
    tapName(sheet, @"Icon");
    tapName(topPage(page), @"heart");
    finishDraft(page, YES);
    NSDictionary *stock = SGRNavbarSplit().firstObject;
    HARNESS_CHECK([stock[@"id"] isEqual:@"검색하기"] && [stock[@"title"] isEqual:@"검색하기"] && !stock[@"uri"] && [stock[@"icon"] isEqual:@"heart"] && !stock[@"iconSet"]);
    HARNESS_CHECK(![[SGRNavbarLayout() valueForKey:@"id"] containsObject:@"검색하기"]);
    sheet = openDraft(page, @"검색");
    field = nameField(sheet);
    field.text = @"검색 \n";
    [field sendActionsForControlEvents:UIControlEventEditingChanged];
    tapName(sheet, @"Use automatic icon");
    tapName(sheet, @"Main bar");
    UISwitch *visible = (id)reveal(sheet, rowNamed(sheet, @"Show on bar")).accessoryView;
    visible.on = NO;
    [visible sendActionsForControlEvents:UIControlEventValueChanged];
    finishDraft(page, YES);
    stock = SGRNavbarLayout().lastObject;
    HARNESS_CHECK([stock[@"id"] isEqual:@"검색하기"] && [stock[@"title"] isEqual:@"검색"] && !stock[@"icon"] && !stock[@"iconSet"] && [stock[@"hidden"] boolValue] && !SGRNavbarSplit().count);
    UITableViewCell *cell = reveal(page, rowNamed(page, @"검색"));
    HARNESS_CHECK([cell.accessibilityValue isEqual:@"Hidden"]);
    __block UIButton *check;
    SGForEachView(cell.contentView, ^(UIView *v) { if ([v isKindOfClass:UIButton.class]) check = (id)v; });
    [check sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(!page.presentedViewController && ![SGRNavbarLayout().lastObject[@"hidden"] boolValue]);
    sheet = openDraft(page, @"검색");
    HARNESS_CHECK(((UISwitch *)reveal(sheet, rowNamed(sheet, @"Show on bar")).accessoryView).on);
    field = nameField(sheet);
    field.text = @" \n";
    [field sendActionsForControlEvents:UIControlEventEditingChanged];
    finishDraft(page, YES);
    HARNESS_CHECK([SGRNavbarLayout().lastObject[@"title"] isEqual:@"검색하기"]);

    UITableView *table = page.tableView;
    NSIndexPath *from = rowNamed(page, @"검색");
    cell = reveal(page, from);
    __block UIView *handle;
    SGForEachView(cell, ^(UIView *v) { if ([NSStringFromClass(v.class) containsString:@"ReorderControl"]) handle = v; });
    HARNESS_CHECK(handle.window);
    CGPoint start = [handle convertPoint:CGPointMake(CGRectGetMidX(handle.bounds), CGRectGetMidY(handle.bounds)) toView:table.window];
    NSIndexPath *apart = [NSIndexPath indexPathForRow:0 inSection:from.section + 1];
    CGRect target = [table rectForRowAtIndexPath:apart];
    CGPoint end = [table convertPoint:CGPointMake(CGRectGetMidX(target), CGRectGetMidY(target)) toView:table.window];
    HARNESS_CHECK([[table.window hitTest:start withEvent:nil] isDescendantOfView:handle]);
    HARNESS_CHECK([[table indexPathForRowAtPoint:[table convertPoint:end fromView:table.window]] isEqual:apart]);
    HARNESS_CHECK([[table.window hitTest:end withEvent:nil] isDescendantOfView:[table cellForRowAtIndexPath:apart]]);
    [UIView setAnimationsEnabled:YES];
    UITouch *finger = SGHarnessTouchDown(table.window, start);
    NSTimeInterval pressed = NSProcessInfo.processInfo.systemUptime;
    NSTimeInterval hold = [UILongPressGestureRecognizer new].minimumPressDuration;
    NSInteger displayed = [table.dataSource tableView:table numberOfRowsInSection:from.section];
    __block NSTimeInterval publishedAt = 0, liftedAt = 0;
    __block BOOL atDestination = NO, observed = NO;
    NSTimer *drag = [NSTimer timerWithTimeInterval:1.0 / 60 repeats:YES block:^(NSTimer *timer) {
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        NSTimeInterval elapsed = now - pressed;
        if (elapsed < hold) return;
        if (liftedAt) {
            NSIndexPath *arrived = findRow(page, @"Browse");
            if ([SGRNavbarSplit().firstObject[@"id"] isEqual:@"검색하기"] && arrived) {
                [timer invalidate];
                [UIView setAnimationsEnabled:NO];
                HARNESS_CHECK(arrived.section == from.section);
                checkCustomDraft(page);
            } else if (now - liftedAt > 5) HARNESS_FAIL(@"drop did not settle: Browse row %@, Apart %@", arrived, SGRNavbarSplit());
            return;
        }
        CGFloat t = MIN(1, (elapsed - hold) / .6);
        if (!publishedAt && t >= .5 && [[page valueForKey:@"reordering"] boolValue]) {
            publishedAt = now;
            SGRObserveNavbarStock([SGRNavbarStock() arrayByAddingObject:@"Browse"], YES);
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK([table.dataSource tableView:table numberOfRowsInSection:from.section] == displayed);
                observed = YES;
            });
        }
        CGPoint point = CGPointMake(start.x + t * (end.x - start.x), start.y + t * (end.y - start.y));
        if (!atDestination) {
            SGHarnessTouchMove(finger, point);
            atDestination = t == 1;
        }
        else if (observed) {
            SGHarnessTouchUp(finger, end);
            liftedAt = NSProcessInfo.processInfo.systemUptime;
        } else if (!publishedAt && elapsed > 5) HARNESS_FAIL(@"UIKit did not begin reordering");
        else if (publishedAt && now - publishedAt > 5) HARNESS_FAIL(@"stock observation not delivered during drag");
    }];
    [NSRunLoop.mainRunLoop addTimer:drag forMode:NSRunLoopCommonModes];
}

// The redesign's Tab bar page (Redesigned/Navbar/NavbarSettings.m) over a sample bar: Spotify's four tabs,
// Liked Songs added after Search, Create hidden and Search split apart. `navbar` the page;
// `links` scrolled to its end; `edit` Liked Songs
// tapped, which opens its sheet; `remove` Remove Tab on that sheet. Each step logs the preview and the list.
static void inspectNavbar(UITableViewController *page, NSString *mode);

// Each tab whose own glyph is not to be had is drawn with the glyph of the preset for its page, which the stand-in
// Encore views draw as these SF Symbols.
static void checkPresetGlyphs(UITableViewController *page, NSArray<NSArray<NSString *> *> *tabs, NSString *pass) {
    for (NSArray<NSString *> *tab in tabs) {
        UIImage *shown = ((UIListContentConfiguration *)reveal(page, rowNamed(page, tab[0])).contentConfiguration).image;
        NSData *wanted = UIImagePNGRepresentation([UIImage systemImageNamed:tab[1]]);
        if (!shown || ![UIImagePNGRepresentation(shown) isEqual:wanted]) HARNESS_FAIL(@"%@ drawn as %@, not its preset's %@", tab[0], shown, tab[1]);
    }
    NSLog(@"[harness] PASS %@", pass);
    exit(0);
}

static void checkAliases(UITableViewController *page) {
    checkPresetGlyphs(page, @[@[@"Find", @"magnifyingglass"], @[@"Make", @"plus"]], @"preset glyphs by page alias");
}

// Spotify's tabs saved under their English labels, read back with Spotify and the mod both in Korean: no item on the
// bar and no preset has those labels any more.
static void checkStaleTitles(UITableViewController *page) {
    if (![SGLanguage() isEqual:@"ko"]) HARNESS_FAIL(@"the mod reads %@, not Korean", SGLanguage());
    checkPresetGlyphs(page, @[@[@"Home", @"house"], @[@"Search", @"magnifyingglass"], @[@"Your Library", @"books.vertical"],
                              @[@"Create", @"plus"]], @"preset glyphs by stale stock titles");
}

static void runNavbar(UIViewController *root, NSString *mode) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    [store setBool:NO forKey:SGRKeyNavbarHideLabels];
    [store removeObjectForKey:SGRKeyNavbar];
    SGRSetNavbarStock(@[@"Home", @"Search", @"Your Library", @"Create"]);
    SGRSetNavbarLayout(@[
        @{SGRNavbarID: @"Home", SGRNavbarTitle: @"Home"},
        @{SGRNavbarID: @"Search", SGRNavbarTitle: @"Search"},
        @{SGRNavbarID: @"liked", SGRNavbarTitle: @"Liked Songs", SGRNavbarURI: @"spotify:collection:tracks", SGRNavbarIcon: @"heart"},
        @{SGRNavbarID: @"Your Library", SGRNavbarTitle: @"Your Library"},
        @{SGRNavbarID: @"Create", SGRNavbarTitle: @"Create", SGRNavbarHidden: @YES},
    ]);
    SGRSetNavbarSplit(@[@{SGRNavbarID: @"Search", SGRNavbarTitle: @"Search"}]);
    [store setBool:NO forKey:SGRKeyNavbarFade];
    BOOL shrink = [mode isEqual:@"stock-shrink"];
    if (shrink) {
        SGRSetNavbarLayout(@[@{@"id":@"songs", @"title":@"Songs", @"uri":@"spotify:collection:tracks"}]);
        SGRSetNavbarSplit(@[]);
        SGRSetNavbarStock(@[@"Home", @"Stale"]);
    }
    if ([mode isEqual:@"organizer"]) {
        SGRSetNavbarStockURIs(@{@"검색하기":@"spotify:find"});
        SGRSetNavbarStock(@[@"Home", @"검색하기", @"Your Library", @"Create"]);
        NSMutableArray *layout = [SGRNavbarLayout() mutableCopy];
        layout[1] = @{@"id":@"검색하기"};
        SGRSetNavbarLayout(layout);
        SGRSetNavbarSplit(@[layout[1]]);
    }
    // Spotify's Search and Create under names no preset has, opening their pages by the URIs 9.1.90 uses for them.
    if ([mode isEqual:@"aliases"]) {
        SGRSetNavbarStockURIs(@{@"Find": @"spotify:find", @"Make": @"spotify:internal:playlist-creation-container"});
        SGRSetNavbarStock(@[@"Home", @"Find", @"Your Library", @"Make"]);
        SGRSetNavbarLayout(@[@{SGRNavbarID: @"Home", SGRNavbarTitle: @"Home"}, @{SGRNavbarID: @"Find", SGRNavbarTitle: @"Find"},
                             @{SGRNavbarID: @"Your Library", SGRNavbarTitle: @"Your Library"}, @{SGRNavbarID: @"Make", SGRNavbarTitle: @"Make"}]);
        SGRSetNavbarSplit(@[]);
    }
    if ([mode isEqual:@"stale-titles"]) {
        SGRSetNavbarStockURIs(@{@"홈": @"spotify:home", @"검색하기": @"spotify:find", @"내 라이브러리": @"spotify:collection",
                                @"만들기": @"spotify:internal:playlist-creation-container"});
        SGRSetNavbarStock(@[@"홈", @"검색하기", @"내 라이브러리", @"만들기"]);
        SGRSetNavbarLayout(@[@{SGRNavbarID: @"Home", SGRNavbarTitle: @"Home"}, @{SGRNavbarID: @"Search", SGRNavbarTitle: @"Search"},
                             @{SGRNavbarID: @"Your Library", SGRNavbarTitle: @"Your Library"}, @{SGRNavbarID: @"Create", SGRNavbarTitle: @"Create"}]);
        SGRSetNavbarSplit(@[]);
    }
    if ([mode isEqualToString:@"audit"]) {
        NSMutableArray *hidden = [NSMutableArray array];
        for (NSString *name in SGRNavbarStock()) {
            [hidden addObject:@{SGRNavbarID: name, SGRNavbarTitle: name, SGRNavbarHidden: @YES}];
        }
        SGRSetNavbarLayout(hidden);
        SGRSetNavbarSplit(@[@{SGRNavbarID: @"podcasts", SGRNavbarTitle: @"Podcasts",
                             SGRNavbarURI: @"spotify:collection:podcasts", SGRNavbarIcon: @"podcasts"}]);
    }
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:SGRNavbarSettingsPage()];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    nav.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UITableViewController *page = (UITableViewController *)nav.topViewController;
    [root presentViewController:nav animated:NO completion:^{
        [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) {
            [page.view layoutIfNeeded];
            if (shrink) checkStockShrink(page);
            else if ([mode isEqual:@"organizer"]) checkOrganizer(page);
            else if ([mode isEqual:@"aliases"]) checkAliases(page);
            else if ([mode isEqual:@"stale-titles"]) checkStaleTitles(page);
            else inspectNavbar(page, mode);
        }];
    }];
}

static void inspectNavbar(UITableViewController *page, NSString *mode) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    if ([mode isEqualToString:@"audit"]) {
        UIView *preview = page.tableView.tableHeaderView.subviews.firstObject;
        NSMutableArray *titles = [NSMutableArray array];
        for (UIView *view in preview.subviews) {
            if ([view isKindOfClass:UITabBar.class] && !view.hidden) {
                [titles addObjectsFromArray:[((UITabBar *)view).items valueForKey:@"title"]];
            }
        }
        if (![titles isEqual:@[@"Podcasts"]]) {
            NSLog(@"[harness] FAIL split-only preview shows %@", titles);
            exit(1);
        }
        for (NSUInteger i = 0; i < 20; i++) {
            [page.tableView reloadData];
            [page.tableView layoutIfNeeded];
            UITableViewCell *labels = [page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
            if (!labels || labels.contentView.subviews.count != 1) {
                NSLog(@"[harness] FAIL labels cell accumulated rows after reload %lu", (unsigned long)i);
                exit(1);
            }
        }
        NSLog(@"[harness] PASS split-only preview and repeated labels-cell reuse");
        exit(0);
    }
    void (^log)(NSString *) = ^(NSString *step) {
        UIView *preview = page.tableView.tableHeaderView.subviews.firstObject;
        NSMutableArray<NSString *> *rows = [NSMutableArray array];
        for (UITableViewCell *cell in page.tableView.visibleCells) {
            if (!cell.accessibilityValue) continue;
            [rows addObject:[NSString stringWithFormat:@"%@ (%@)", [(UIListContentConfiguration *)cell.contentConfiguration text], cell.accessibilityValue]];
        }
        NSLog(@"[harness] %@: preview \"%@\", tabs %@, labels hidden %d, custom %d", step, preview.accessibilityValue,
              [rows componentsJoinedByString:@", "], [store boolForKey:SGRKeyNavbarHideLabels], [store objectForKey:SGRKeyNavbar] ? [store boolForKey:SGRKeyNavbar] : 1);
    };
    log(@"opened");
    if ([mode isEqualToString:@"navbar"] && [NSProcessInfo.processInfo.arguments containsObject:@"verify"]) {
        UIView *preview = page.tableView.tableHeaderView.subviews.firstObject;
        NSMutableArray<UITabBar *> *bars = [NSMutableArray array];
        for (UIView *view in preview.subviews) if ([view isKindOfClass:UITabBar.class] && !view.hidden) [bars addObject:(UITabBar *)view];
        [bars sortUsingComparator:^NSComparisonResult(UITabBar *a, UITabBar *b) {
            return [@(a.frame.origin.x) compare:@(b.frame.origin.x)];
        }];
        if (![preview.accessibilityValue isEqualToString:@"Home, Liked Songs, Your Library, Search"]
            || bars.count != 2 || bars[1].frame.size.width != 104
            || CGRectGetMaxX(bars[0].frame) - CGRectGetMinX(bars[1].frame) != 30
            || CGRectGetMaxX(bars[1].frame) != preview.bounds.size.width) {
            NSLog(@"[harness] FAIL navbar preview: %@ %@", preview.accessibilityValue, [bars valueForKey:@"frame"]);
            exit(1);
        }
        NSLog(@"[harness] PASS navbar preview split geometry");
        exit(0);
    }
    if ([mode isEqualToString:@"links"]) {
        after(1.5, ^{
            UITableView *table = page.tableView;
            [table setContentOffset:CGPointMake(0, table.contentSize.height - table.bounds.size.height + table.adjustedContentInset.bottom) animated:NO];
        });
    } else if ([mode isEqualToString:@"edit"] || [mode isEqualToString:@"remove"]) {
        after(1.5, ^{ tapName(page, @"Liked Songs"); });
        if ([mode isEqualToString:@"remove"]) {
            after(3.0, ^{ tapName(topPage(page), @"Remove Tab"); });
            after(4.0, ^{
                UIAlertController *alert = (UIAlertController *)topPage(page).presentedViewController;
                UIAlertAction *remove = alert.actions.firstObject;
                NSLog(@"[harness] asked: %@ -> %@", alert.message, remove.title);
                // UIAlertAction keeps its handler under a private key; a finger on the button runs the same block.
                void (^handler)(UIAlertAction *) = [remove valueForKey:@"handler"];
                NSLog(@"[harness] the action's handler %@", handler ? @"found" : @"missing");
                [alert dismissViewControllerAnimated:NO completion:^{ if (handler) handler(remove); }];
            });
            after(5.5, ^{ log(@"Liked Songs removed"); });
        }
    }
}

@implementation SGHarnessScene

// Launch words: `sheet` the sheet as it opens; `preset` Liked Songs picked from Choose a Link; `glyphs`
// Choose an Icon on Encore; `symbols` Choose an Icon searching SF Symbols for "heart"; `pick` one of its results
// tapped mid-search; `added` Liked Songs with
// the SF Symbol music.mic added, the tab logged. The glyph enumeration and the symbol list's size and time are logged.
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    SGHarnessRoot *root = [SGHarnessRoot new];
    self.window.rootViewController = root;
    NSArray<NSString *> *args = NSProcessInfo.processInfo.arguments;
    NSString *mode = args.count > 1 ? args[1] : @"sheet";
    if ([@[@"navbar", @"edit", @"remove", @"links", @"audit", @"organizer", @"stock-shrink", @"aliases", @"stale-titles"] containsObject:mode]) {
        root.onAppearance = ^(UIViewController *owner) { runNavbar(owner, mode); };
        [self.window makeKeyAndVisible];
        return;
    }
    [self.window makeKeyAndVisible];

    NSLog(@"[harness] glyphs %@", SGEncoreGlyphNames());
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    SGLoadSymbolNames(^(NSArray<NSString *> *names) {
        NSLog(@"[harness] %lu symbols in %.2f s, first %@, has heart.circle %d, has a .ar %d", (unsigned long)names.count,
              CFAbsoluteTimeGetCurrent() - start, names.firstObject, [names containsObject:@"heart.circle"],
              [names containsObject:@"0.circle.ar"]);
    });

    NSArray *presets = @[
        @{SGTabTitle: @"Liked Songs", SGTabURI: @"spotify:collection:tracks", SGTabIcon: @"heart"},
        @{SGTabTitle: @"Podcasts", SGTabURI: @"spotify:collection:podcasts", SGTabIcon: @"podcasts"},
        @{SGTabTitle: @"Queue", SGTabURI: @"spotify:now-playing:queue", SGTabIcon: @"queue"},
    ];
    after(0.5, ^{
        SGPresentAddTabSheet(root, presets, ^(NSDictionary *tab) {
            NSLog(@"[harness] added %@", tab);
            if ([args containsObject:@"check-run"]) {
                HARNESS_CHECK([tab[SGTabTitle] isEqual:@"Liked Songs"] &&
                    [tab[SGTabURI] isEqual:@"spotify:collection:tracks"] && [tab[SGTabIcon] isEqual:@"music.mic"] &&
                    [tab[SGTabIconSet] isEqual:@"symbols"]);
                puts("[harness] PASS Add a Tab with the selected SF Symbol");
                exit(0);
            }
        });
    });
    if ([mode isEqualToString:@"sheet"]) return;
    after(2.5, ^{ tap(topPage(root), 1, 0); });
    after(3.5, ^{
        if ([mode isEqualToString:@"preset"] || [mode isEqualToString:@"added"]) tap(topPage(root), 0, 0);
        else [topPage(root).navigationController popViewControllerAnimated:NO];
    });
    if ([mode isEqualToString:@"preset"]) return;
    after(4.5, ^{ tap(topPage(root), 1, 1); });
    if ([mode isEqualToString:@"glyphs"]) return;
    after(5.5, ^{
        UITableViewController *page = topPage(root);
        UISegmentedControl *sets = (UISegmentedControl *)page.navigationItem.titleView;
        sets.selectedSegmentIndex = 1;
        [sets sendActionsForControlEvents:UIControlEventValueChanged];
        if (![mode isEqualToString:@"symbols"] && ![mode isEqualToString:@"pick"]) return;
        page.navigationItem.searchController.active = YES;
        page.navigationItem.searchController.searchBar.text = @"heart";
        [page.navigationItem.searchController.searchResultsUpdater updateSearchResultsForSearchController:page.navigationItem.searchController];
    });
    if ([mode isEqualToString:@"symbols"]) return;
    // `pick`: a result tapped while the search is still up, as a finger would.
    if ([mode isEqualToString:@"pick"]) {
        after(7.0, ^{
            UITableViewController *page = topPage(root);
            NSLog(@"[harness] before pick: active %d, page presents %@, nav presents %@, search bar in window %d, rows %ld", page.navigationItem.searchController.active,
                  page.presentedViewController, page.navigationController.presentedViewController,
                  page.navigationItem.searchController.searchBar.window != nil, (long)[page.tableView numberOfRowsInSection:0]);
            tap(page, 0, 0);
        });
        after(9.5, ^{ NSLog(@"[harness] after pick: %@", topPage(root).title); });
        return;
    }
    after(7.0, ^{
        tap(topPage(root), 0, 6);
    });
    after(8.5, ^{
        UIBarButtonItem *add = topPage(root).navigationItem.rightBarButtonItem;
        NSLog(@"[harness] add enabled %d", add.enabled);
        ((void (*)(id, SEL))objc_msgSend)(add.target, add.action);
    });
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        // The mod's translations are in the app, so the simulator's language would pick the mod's; each check reads it
        // in the language it was written for.
        BOOL korean = argc > 1 && !strcmp(argv[1], "stale-titles");
        [NSUserDefaults.standardUserDefaults setInteger:korean ? 2 : 1 forKey:SGKeyLanguage];
        return UIApplicationMain(argc, argv, nil, nil);
    }
}
