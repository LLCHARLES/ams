// Mod Settings' search field on the root as each look opens it, driven by touches made the way a finger's arrive
// (harness/tabbar/touch.m). The redesign's root opens with the field scrolled up out of sight and the first row at
// the top; a drag down brings the field out without opening the keyboard, and a tap on it then opens the search.
// The native root shows the field at once. Launch with `search-pull`, with `redesign` for the redesign's root.
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <objc/message.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGSettingsSearch.h"
#import "Settings/SGSettingsIndex.h"
#import "../tabbar/touch.h"
#import "../harness-wait.h"

// The element the last layout change told VoiceOver to move to. Defined here, the binary's own calls come here first.
static id sgLayoutFocus;
static BOOL sgDidDismiss, sgDismissedAtFocus;
void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, id argument) {
    static void (*post)(UIAccessibilityNotifications, id);
    if (!post) post = (void (*)(UIAccessibilityNotifications, id))dlsym(RTLD_NEXT, "UIAccessibilityPostNotification");
    if (notification == UIAccessibilityLayoutChangedNotification) {
        sgLayoutFocus = argument;
        sgDismissedAtFocus = sgDidDismiss;
    }
    post(notification, argument);
}

// UIKit's accessibility, which VoiceOver reads through, loads at launch only for an assistive technology or for UI
// automation: turned on here before UIApplicationMain, as XCTest does, and back off as the check exits.
static void (*sgSetAutomation)(int);
static int sgAutomationWas;
static void restoreAutomation(void) { sgSetAutomation(sgAutomationWas); }
__attribute__((constructor)) static void enableAccessibility(void) {
    if (![NSProcessInfo.processInfo.arguments containsObject:@"search-pull"]) return;
    void *ax = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW);
    int (*automation)(void) = (int (*)(void))dlsym(ax, "_AXSAutomationEnabled");
    sgSetAutomation = (void (*)(int))dlsym(ax, "_AXSSetAutomationEnabled");
    HARNESS_CHECK(automation && sgSetAutomation);
    sgAutomationWas = automation();
    sgSetAutomation(1);
    atexit(restoreAutomation);
}

static UINavigationController *sgNav;
static UIWindow *sgWindow;

static UISearchController *searchOf(SGModPage *page) { return SGSettingsSearchField(page); }
static UISearchTextField *fieldOf(SGModPage *page) { return searchOf(page).searchBar.searchTextField; }
static UITableView *resultsOf(SGModPage *page) { return ((UITableViewController *)searchOf(page).searchResultsController).tableView; }

// The part of the table no bar covers, in the table's content coordinates.
static CGRect viewport(UITableView *table) { return UIEdgeInsetsInsetRect(table.bounds, table.adjustedContentInset); }
static CGRect fieldInTable(SGModPage *page) { UIView *field = fieldOf(page); return [field convertRect:field.bounds toView:page.tableView]; }
static CGRect inWindow(UIView *view) { return [view convertRect:view.bounds toView:nil]; }
static BOOL inside(CGRect outer, CGRect inner) { return CGRectContainsRect(CGRectInset(outer, -0.5, -0.5), inner); }

static void logPlace(NSString *what, SGModPage *page) {
    UITableView *table = page.tableView;
    NSLog(@"[harness] %@: offset %.1f inset top %.1f header %.1f field %@ viewport %@", what, table.contentOffset.y,
          table.adjustedContentInset.top, CGRectGetHeight(table.tableHeaderView.frame), NSStringFromCGRect(fieldInTable(page)),
          NSStringFromCGRect(viewport(table)));
}

// The window as drawn, into the app's Documents; the keyboard's window is not in it.
static void shot(NSString *name) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithBounds:sgWindow.bounds];
    NSData *data = [renderer PNGDataWithActions:^(UIGraphicsImageRendererContext *context) {
        [sgWindow drawViewHierarchyInRect:sgWindow.bounds afterScreenUpdates:YES];
    }];
    NSURL *directory = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    HARNESS_CHECK([data writeToURL:[directory URLByAppendingPathComponent:name] atomically:YES]);
}

static BOOL settled(SGModPage *page) {
    UITableView *table = page.tableView;
    return sgNav.topViewController == page && !sgNav.transitionCoordinator && !sgNav.presentedViewController && page.view.window
        && !table.isTracking && !table.isDragging && !table.isDecelerating;
}

// The page at rest for 30 polls running, its offset unchanged through them.
static void whenStill(NSString *what, SGModPage *page, dispatch_block_t then) {
    __block NSUInteger still = 0;
    __block CGFloat last = NAN;
    HarnessWhen(what, ^BOOL {
        CGFloat y = page.tableView.contentOffset.y;
        still = settled(page) && y == last ? still + 1 : 0;
        last = y;
        return still >= 30;
    }, then);
}

// A named heading stays above its rows; an untitled first row sits flush with the viewport.
static void checkHidden(NSString *what, SGModPage *page) {
    logPlace(what, page);
    UITableView *table = page.tableView;
    CGRect shown = viewport(table), header = table.tableHeaderView.frame;
    HARNESS_CHECK(CGRectGetHeight(header) > 0);
    HARNESS_CHECK(CGRectGetMaxY(fieldInTable(page)) <= CGRectGetMinY(shown) + 0.5);
    BOOL hasRows = table.numberOfSections && [table numberOfRowsInSection:0] > 0;
    CGRect first = hasRows ? [table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]] : CGRectNull;
    if (hasRows && !page.sections.firstObject.title) {
        NSLog(@"[harness] untitled section: row 0 top %.1f, viewport top %.1f", CGRectGetMinY(first), CGRectGetMinY(shown));
        HARNESS_CHECK(fabs(CGRectGetMinY(shown) - CGRectGetMinY(first)) <= 0.5);
    } else {
        HARNESS_CHECK(fabs(CGRectGetMinY(shown) - CGRectGetMaxY(header)) <= 0.5);
    }
    if (hasRows) HARNESS_CHECK(inside(shown, first));
}

static void checkShown(NSString *what, SGModPage *page) {
    logPlace(what, page);
    HARNESS_CHECK(inside(viewport(page.tableView), fieldInTable(page)));
}

static NSIndexPath *pathTitled(UITableView *table, NSString *title) {
    for (NSInteger section = 0; section < table.numberOfSections; section++) {
        for (NSInteger row = 0; row < [table numberOfRowsInSection:section]; row++) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:row inSection:section];
            UITableViewCell *cell = [table.dataSource tableView:table cellForRowAtIndexPath:path];
            if ([((UIListContentConfiguration *)cell.contentConfiguration).text isEqualToString:title]) return path;
        }
    }
    return nil;
}

static UIControl *switchIn(UIView *view) {
    if ([view isKindOfClass:UIControl.class] && [view respondsToSelector:@selector(setOn:animated:)]) return (UIControl *)view;
    for (UIView *sub in view.subviews) {
        UIControl *found = switchIn(sub);
        if (found) return found;
    }
    return nil;
}

static UIViewController *topPresented(void) {
    UIViewController *shown = sgWindow.rootViewController;
    while (shown.presentedViewController) shown = shown.presentedViewController;
    return shown;
}

// The Redesigned UI switch flipped the way a tap does and the restart put off with Later: the page stays where it was.
static void flipLook(SGModPage *page, BOOL hidden, dispatch_block_t then) {
    NSString *title = SGL(@"settings.redesign.title", @"Redesigned UI");
    NSIndexPath *path = pathTitled(page.tableView, title);
    HARNESS_CHECK(path);
    UIControl *toggle = switchIn([page.tableView cellForRowAtIndexPath:path].accessoryView);
    HARNESS_CHECK(toggle);
    CGFloat before = page.tableView.contentOffset.y;
    BOOL stored = SGRedesignedUIStored();
    [(id)toggle setOn:![(id)toggle isOn] animated:YES];
    [toggle sendActionsForControlEvents:UIControlEventValueChanged];
    HARNESS_CHECK(SGRedesignedUIStored() != stored);
    HarnessWhen(@"the restart alert", ^BOOL { return [topPresented() isKindOfClass:UIAlertController.class]; }, ^{
        [topPresented() dismissViewControllerAnimated:YES completion:nil];
        whenStill(@"the page after Later", page, ^{
            NSLog(@"[harness] look flipped to %@: offset %.1f, was %.1f", SGRedesignedUIStored() ? @"redesigned" : @"native",
                  page.tableView.contentOffset.y, before);
            HARNESS_CHECK(fabs(page.tableView.contentOffset.y - before) <= 0.5);
            if (hidden) checkHidden(@"after the flip", page);
            else checkShown(@"after the flip", page);
            then();
        });
    });
}

// The table's own pan recognizer, as the drag's touches drive it.
@interface SGPanSeen : NSObject
@property (nonatomic) NSUInteger moves;
@property (nonatomic) BOOL ended;
@end
@implementation SGPanSeen
- (void)panned:(UIPanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateChanged) self.moves++;
    if (pan.state == UIGestureRecognizerStateEnded) self.ended = YES;
}
@end

static SGModPage *childPage(void) {
    return [[SGModPage alloc] initWithTitle:@"Child" intro:nil sections:@[SGSection(nil, @[SGStatRow(@"Child row", ^NSString *{ return @"-"; })])] footer:nil];
}

// A page pushed over the root and popped again leaves the root where it was.
static void pushAndPop(SGModPage *page, dispatch_block_t then) {
    CGFloat before = page.tableView.contentOffset.y;
    SGModPage *child = childPage();
    [sgNav pushViewController:child animated:YES];
    whenStill(@"the child page", child, ^{
        [sgNav popToViewController:page animated:YES];
        whenStill(@"the root after the pop", page, ^{
            NSLog(@"[harness] after push and pop: offset %.1f, was %.1f", page.tableView.contentOffset.y, before);
            HARNESS_CHECK(fabs(page.tableView.contentOffset.y - before) <= 0.5);
            then();
        });
    });
}

static void typeText(UISearchTextField *field, NSString *text) {
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByComposedCharacterSequences
                          usingBlock:^(NSString *character, NSRange range, NSRange enclosing, BOOL *stop) { [field insertText:character]; }];
}

static BOOL resultsShow(SGModPage *page, NSString *title) {
    UITableView *results = resultsOf(page);
    if (!searchOf(page).active || !results.window || [results numberOfRowsInSection:1] == 0) return NO;
    UITableViewCell *cell = [results.dataSource tableView:results cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
    return [((UIListContentConfiguration *)cell.contentConfiguration).text isEqualToString:title];
}

// Each indexing pass reloads the table, even when it added no match for this query.
static void whenResults(SGModPage *page, NSString *title, dispatch_block_t then) {
    HarnessWhen([@"results for " stringByAppendingString:title], ^BOOL {
        SGSettingsIndex *index = [searchOf(page).searchResultsController valueForKey:@"index"];
        return index && !index.running && resultsShow(page, title);
    }, then);
}

// The first result, tapped where it shows.
static void tapFirstResult(SGModPage *page) {
    UITableView *results = resultsOf(page);
    NSIndexPath *first = [NSIndexPath indexPathForRow:0 inSection:1];
    [results scrollToRowAtIndexPath:first atScrollPosition:UITableViewScrollPositionNone animated:NO];
    [results layoutIfNeeded];
    UITableViewCell *cell = [results cellForRowAtIndexPath:first];
    HARNESS_CHECK(cell);
    CGRect frame = inWindow(cell);
    SGHarnessTap(sgWindow, CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame)));
}

// While the field is being typed in, the results start under it and the field keeps the keyboard.
static void checkEditing(NSString *what, SGModPage *page) {
    UISearchTextField *field = fieldOf(page);
    UITableView *results = resultsOf(page);
    [results layoutIfNeeded];
    UITableViewCell *cell = [results cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
    NSLog(@"[harness] %@: window %@ field %@ first result %@", what, NSStringFromCGRect(sgWindow.frame),
          NSStringFromCGRect(inWindow(field)), cell ? NSStringFromCGRect(inWindow(cell)) : @"none");
    HARNESS_CHECK(searchOf(page).active && field.isFirstResponder);
    HARNESS_CHECK(cell && CGRectGetMinY(inWindow(cell)) >= CGRectGetMaxY(inWindow(field)) - 0.5);
}

static void resize(CGRect frame, SGModPage *page, NSString *what, dispatch_block_t then) {
    sgWindow.frame = frame;
    [sgWindow layoutIfNeeded];
    __block NSUInteger still = 0;
    __block CGRect last = CGRectNull;
    HarnessWhen(what, ^BOOL {
        UITableView *results = resultsOf(page);
        CGRect now = results.window ? inWindow(results) : CGRectNull;
        still = CGRectEqualToRect(now, last) && CGRectEqualToRect(sgWindow.bounds, (CGRect){CGPointZero, frame.size}) ? still + 1 : 0;
        last = now;
        return still >= 30;
    }, ^{
        checkEditing(what, page);
        then();
    });
}

#pragma mark - Accessibility components

@interface SGDismissObserver : NSObject <UISearchControllerDelegate>
@property (nonatomic, strong) id<UISearchControllerDelegate> downstream;
@end
@implementation SGDismissObserver
- (BOOL)respondsToSelector:(SEL)selector {
    return [super respondsToSelector:selector] || [self.downstream respondsToSelector:selector];
}
- (id)forwardingTargetForSelector:(SEL)selector {
    return self.downstream;
}
- (void)didDismissSearchController:(UISearchController *)search {
    sgDidDismiss = YES;
    [self.downstream didDismissSearchController:search];
}
@end

#pragma mark - the run

static void finish(void) {
    SGSearchForgetRecents();
    NSLog(@"[harness] search pull PASS");
    exit(0);
}

static void accessibilityAndSelection(void) {
    UIViewController *previous = sgNav.topViewController;
    SGOpenModSettings(previous.view);
    __block SGModPage *page = nil;
    HarnessWhen(@"a fresh root", ^BOOL {
        UIViewController *top = sgNav.topViewController;
        page = top != previous && [top isKindOfClass:SGModPage.class] && ((SGModPage *)top).searchable ? (SGModPage *)top : nil;
        return page != nil;
    }, ^{
        whenStill(@"the fresh root", page, ^{
            checkHidden(@"root for accessibility component check", page);
            UISearchTextField *field = fieldOf(page);
            UITableViewCell *first = [page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
            NSString *search = SGL(@"settings.search.placeholder", @"Search");
            HARNESS_CHECK(field.isAccessibilityElement && first);
            for (UIView *view = field; view; view = view.superview)
                HARNESS_CHECK(!view.hidden && view.alpha > 0 && !view.accessibilityElementsHidden);
            HARNESS_CHECK(CGRectGetMaxY(field.accessibilityFrame) <= CGRectGetMinY(first.accessibilityFrame));
            HARNESS_CHECK([field.accessibilityLabel isEqualToString:search]);
            SEL scrollToVisible = NSSelectorFromString(@"_accessibilityScrollToVisible");
            HARNESS_CHECK([field respondsToSelector:scrollToVisible]);
            ((void (*)(id, SEL))objc_msgSend)(field, scrollToVisible);
            [page.tableView layoutIfNeeded];
            checkShown(@"field after accessibility scroll-to-visible", page);
            SGDismissObserver *observer = [SGDismissObserver new];
            observer.downstream = searchOf(page).delegate;
            searchOf(page).delegate = observer;
            BOOL activated = [field accessibilityActivate];
            NSLog(@"[harness] accessibility component: accessibilityActivate returned %@; VoiceOver navigation not driven",
                  activated ? @"YES" : @"NO");
            if (!activated) HARNESS_CHECK(CGRectContainsPoint(field.accessibilityFrame, field.accessibilityActivationPoint));

            // Most root rows open pages. Give the real root an offscreen row that belongs to the root itself.
            NSString *title = @"Offscreen root setting";
            SGModSection *section = page.sections.lastObject;
            section.rows = [section.rows arrayByAddingObject:SGStatRow(title, ^NSString *{ return @"-"; })];
            [page tick];
            NSIndexPath *path = pathTitled(page.tableView, title);
            HARNESS_CHECK(path && CGRectGetMinY([page.tableView rectForRowAtIndexPath:path]) > CGRectGetMaxY(viewport(page.tableView)));
            if (!activated) [field becomeFirstResponder];
            HarnessWhen(@"editing for same-page selection", ^BOOL { return searchOf(page).active && field.isFirstResponder; }, ^{
                typeText(field, title);
                whenResults(page, title, ^{
                    sgDidDismiss = NO;
                    sgDismissedAtFocus = NO;
                    sgLayoutFocus = nil;
                    UITableView *results = resultsOf(page);
                    [results.delegate tableView:results didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
                    HarnessWhen(@"same-page dismissal", ^BOOL { return sgDidDismiss && !searchOf(page).active; }, ^{
                        whenStill(@"the root after the result", page, ^{
                            HARNESS_CHECK(sgDismissedAtFocus);
                            HARNESS_CHECK(sgLayoutFocus && sgLayoutFocus == [page.tableView cellForRowAtIndexPath:path]);
                            HARNESS_CHECK(inside(viewport(page.tableView), [page.tableView rectForRowAtIndexPath:path]));
                            searchOf(page).delegate = observer.downstream;
                            finish();
                        });
                    });
                });
            });
        });
    });
}

@interface SGAppearanceFixture : SGModPage
@property (nonatomic, copy) void (^beforeAppearance)(SGModPage *);
@property (nonatomic, copy) void (^afterAppearance)(SGModPage *);
@property (nonatomic) BOOL holdAppearance;
- (void)deliverAppearance:(BOOL)animated;
@end
@implementation SGAppearanceFixture
- (void)viewIsAppearing:(BOOL)animated {
    if (!self.holdAppearance) [self deliverAppearance:animated];
}
- (void)deliverAppearance:(BOOL)animated {
    if (self.beforeAppearance) self.beforeAppearance(self);
    [super viewIsAppearing:animated];
    if (self.afterAppearance) self.afterAppearance(self);
}
@end

static SGAppearanceFixture *fixturePage(void) {
    NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
    for (int i = 1; i <= 40; i++) [rows addObject:SGStatRow([NSString stringWithFormat:@"Row %d", i], ^NSString *{ return @"-"; })];
    SGAppearanceFixture *page = [[SGAppearanceFixture alloc] initWithTitle:@"Fixture" intro:nil sections:@[SGSection(@"Rows", rows)] footer:nil];
    page.searchable = YES;
    page.searchStartsHidden = YES;
    return page;
}

static void firstAppearanceFixtures(void) {
    SGAppearanceFixture *pending = fixturePage();
    pending.beforeAppearance = ^(SGModPage *page) { [page revealRowTitled:@"Row 1"]; };
    pending.afterAppearance = ^(SGModPage *page) {
        logPlace(@"pending reveal at first appearance", page);
        HARNESS_CHECK(fabs(CGRectGetMinY(viewport(page.tableView))) <= 0.5);
    };
    [sgNav pushViewController:pending animated:NO];
    whenStill(@"the pending reveal fixture", pending, ^{
        SGAppearanceFixture *editing = fixturePage();
        editing.holdAppearance = YES;
        [sgNav pushViewController:editing animated:NO];
        whenStill(@"the editing fixture", editing, ^{
            searchOf(editing).active = YES;
            HarnessWhen(@"the editing fixture presented", ^BOOL { return resultsOf(editing).window && !searchOf(editing).transitionCoordinator; }, ^{
                HARNESS_CHECK([fieldOf(editing) becomeFirstResponder]);
                CGPoint before = editing.tableView.contentOffset;
                editing.holdAppearance = NO;
                [editing deliverAppearance:NO];
                HARNESS_CHECK(CGPointEqualToPoint(editing.tableView.contentOffset, before));
                HARNESS_CHECK(searchOf(editing).active && fieldOf(editing).isFirstResponder);
                HARNESS_CHECK(inside(sgWindow.bounds, inWindow(fieldOf(editing))));
                searchOf(editing).active = NO;
                whenStill(@"the editing fixture dismissed", editing, ^{ accessibilityAndSelection(); });
            });
        });
    });
}

// A page that hides its field hides it only when it opens at its top and no row is being revealed.
static void fixtures(SGModPage *root, dispatch_block_t then) {
    SGModPage *fresh = fixturePage();
    SGModSection *warnings = fresh.sections.firstObject;
    warnings.title = nil;
    warnings.rows = [@[SGWarningRow(@"Warning", @"Signing fixture", ^{})] arrayByAddingObjectsFromArray:warnings.rows];
    [sgNav pushViewController:fresh animated:YES];
    whenStill(@"the fixture", fresh, ^{
        logPlace(@"warning-first fixture", fresh);
        CGRect warning = [fresh.tableView rectForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
        NSLog(@"[harness] first warning row starts at %.1f", CGRectGetMinY(warning));
        HARNESS_CHECK(fabs(CGRectGetMinY(warning) - CGRectGetMinY(viewport(fresh.tableView))) <= 0.5);
        SGModPage *scrolled = fixturePage();
        [scrolled loadViewIfNeeded];
        scrolled.tableView.contentOffset = CGPointMake(0, 300);
        [sgNav pushViewController:scrolled animated:YES];
        whenStill(@"the scrolled fixture", scrolled, ^{
            logPlace(@"scrolled fixture", scrolled);
            // Set before the bars' inset was known: UIKit keeps the same content under the bars as the inset arrives.
            HARNESS_CHECK(fabs(CGRectGetMinY(viewport(scrolled.tableView)) - 300) <= 0.5);
            SGModPage *revealing = fixturePage();
            [revealing revealRowTitled:@"Row 1"];
            [sgNav pushViewController:revealing animated:YES];
            whenStill(@"the revealing fixture", revealing, ^{
                checkShown(@"revealing fixture", revealing);
                HARNESS_CHECK(fabs(revealing.tableView.contentOffset.y + revealing.tableView.adjustedContentInset.top) <= 0.5);
                [sgNav popToViewController:root animated:YES];
                whenStill(@"the root after the fixtures", root, then);
            });
        });
    });
}

static void redesignedRoot(SGModPage *page) {
    UITableView *table = page.tableView;
    checkHidden(@"fresh root", page);
    shot(@"search-hidden.png");
    CGFloat tucked = table.contentOffset.y;
    [table setNeedsLayout];
    [page.view setNeedsLayout];
    [sgWindow layoutIfNeeded];
    [table reloadData];
    [table layoutIfNeeded];
    HARNESS_CHECK(fabs(table.contentOffset.y - tucked) <= 0.5);
    flipLook(page, YES, ^{ flipLook(page, YES, ^{
        // A drag down from the first row, released, as a finger would.
        CGRect row = inWindow([table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]]);
        CGPoint from = CGPointMake(CGRectGetMidX(row), CGRectGetMidY(row));
        SGPanSeen *pan = [SGPanSeen new];
        [table.panGestureRecognizer addTarget:pan action:@selector(panned:)];
        SGHarnessDrag(sgWindow, from, CGPointMake(from.x, from.y + 240), 0.4);
        HarnessWhen(@"the drag", ^BOOL { return pan.ended && settled(page); }, ^{
            [table.panGestureRecognizer removeTarget:pan action:@selector(panned:)];
            NSLog(@"[harness] the table's pan moved %lu times", (unsigned long)pan.moves);
            HARNESS_CHECK(pan.moves > 0);
            whenStill(@"the root after the drag", page, ^{
                UISearchTextField *field = fieldOf(page);
                checkShown(@"after the drag", page);
                shot(@"search-pulled.png");
                HARNESS_CHECK(!searchOf(page).active && !field.isFirstResponder);
                CGRect frame = inWindow(field);
                CGPoint middle = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
                HARNESS_CHECK([[sgWindow hitTest:middle withEvent:nil] isDescendantOfView:field]);
                pushAndPop(page, ^{
                    checkShown(@"revealed field after push and pop", page);
                    [table setNeedsLayout];
                    [table layoutIfNeeded];
                    checkShown(@"revealed field after relayout", page);
                    SGHarnessTap(sgWindow, middle);
                    HarnessWhen(@"the field tapped open", ^BOOL { return searchOf(page).active && field.isFirstResponder; }, ^{
                        NSString *flags = SGL(@"settings.main.all_flags.title", @"All flags");
                        typeText(field, flags);
                        HarnessWhen(@"All flags in the results", ^BOOL { return resultsShow(page, flags); }, ^{
                            CGRect full = sgWindow.frame;
                            resize(CGRectMake(0, 0, round(full.size.width * 0.6), round(full.size.height * 0.75)), page, @"narrowed while editing", ^{
                                resize(full, page, @"restored while editing", ^{
                                    shot(@"search-editing.png");
                                    while (field.text.length) [field deleteBackward];
                                    HarnessWhen(@"the recents on the cleared field", ^BOOL {
                                        return searchOf(page).active && [resultsOf(page) numberOfRowsInSection:0] > 0;
                                    }, ^{
                                        typeText(field, flags);
                                        whenResults(page, flags, ^{
                                            tapFirstResult(page);
                                            HarnessWhen(@"All flags opened", ^BOOL {
                                                return [sgNav.topViewController.title isEqualToString:@"All flags"] && !sgNav.transitionCoordinator;
                                            }, ^{
                                                HARNESS_CHECK(!searchOf(page).active);
                                                [sgNav popToViewController:page animated:YES];
                                                whenStill(@"the root after All flags", page, ^{
                                                    // Well short of the end, which self-sized rows move as they are measured.
                                                    CGFloat scrolledTo = 200 - table.adjustedContentInset.top;
                                                    table.contentOffset = CGPointMake(0, scrolledTo);
                                                    [table layoutIfNeeded];
                                                    HARNESS_CHECK(table.contentOffset.y == scrolledTo);
                                                    pushAndPop(page, ^{
                                                        [table setNeedsLayout];
                                                        [table layoutIfNeeded];
                                                        HARNESS_CHECK(fabs(table.contentOffset.y - scrolledTo) <= 0.5);
                                                        fixtures(page, ^{ firstAppearanceFixtures(); });
                                                    });
                                                });
                                            });
                                        });
                                    });
                                });
                            });
                        });
                    });
                });
            });
        });
    }); });
}

static void nativeRoot(SGModPage *page) {
    checkShown(@"native root", page);
    HARNESS_CHECK(fabs(page.tableView.contentOffset.y + page.tableView.adjustedContentInset.top) <= 0.5);
    // Flipped to the redesign and left so: the page shows again over a pushed page with the field where it was.
    flipLook(page, NO, ^{
        pushAndPop(page, ^{
            checkShown(@"native root after push and pop", page);
            flipLook(page, NO, ^{ finish(); });
        });
    });
}

void SGCheckSearchPull(UINavigationController *nav) {
    sgNav = nav;
    sgWindow = nav.view.window;
    SGSearchForgetRecents();
    [[SGSettingsIndex new] rememberPlace:@[@"page.allflags"]];
    BOOL redesigned = SGRedesignedUIStored();
    __block SGModPage *page = nil;
    HarnessWhen(@"Mod Settings", ^BOOL {
        page = [nav.topViewController isKindOfClass:SGModPage.class] ? (SGModPage *)nav.topViewController : nil;
        return page.searchable;
    }, ^{
        whenStill(@"Mod Settings at rest", page, ^{
            if (redesigned) redesignedRoot(page);
            else nativeRoot(page);
        });
    });
}
