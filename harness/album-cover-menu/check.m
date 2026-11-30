// Mac Catalyst check of Redesigned/Album/AlbumCoverMenu.m against a recording double of SGAlbumCovers.h: which items
// the cover's menu shows for each choice state, and that every item, the editions sheet and the photo picker act on
// the album the menu was made for after another album's menu was made and the choices changed; and that an import
// failing while the picker is still up is told once the picker is gone.
#import <objc/message.h>
#import <objc/runtime.h>
#import <PhotosUI/PhotosUI.h>
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Redesigned/Album/Album.h"
#import "Core/SGPrefs.h"
#import "../harness-wait.h"

static NSString *const kAlbumA = @"spotify:album:0000000000000000000001";
static NSString *const kAlbumB = @"spotify:album:0000000000000000000002";

#pragma mark - doubles

NSString *SGL(NSString *key, NSString *english) { return english; }
void SGPresentDark(UIViewController *controller) {}
UIColor *SGRPrimary(void) { return UIColor.whiteColor; }
UIColor *SGRSecondary(void) { return UIColor.lightGrayColor; }
UIColor *SGRTertiary(void) { return UIColor.grayColor; }
UIColor *SGRAccent(void) { return UIColor.greenColor; }
const CGFloat SGRRadiusThumb = 6;

static NSMutableDictionary<NSString *, NSDictionary *> *sg_choices;
static NSMutableSet<NSString *> *sg_unreadable;
static NSMutableArray<NSString *> *sg_calls;
static void (^sg_editionsDone)(NSArray<NSDictionary *> *);
// What the next import answers at once, before importProvider: returns; nil leaves it for sg_importDone.
static NSError *sg_importError;
static void (^sg_importDone)(NSError *);

NSDictionary *SGAlbumCoverChoice(NSString *uri, NSError **error) {
    if ([sg_unreadable containsObject:uri]) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError userInfo:nil];
        return nil;
    }
    return sg_choices[uri];
}
BOOL SGAlbumCoverRemove(NSString *uri, NSError **error) {
    [sg_calls addObject:[@"remove " stringByAppendingString:uri]];
    return YES;
}
void SGAlbumCoverEditions(NSString *artist, NSString *album, void (^done)(NSArray<NSDictionary *> *rows)) {
    [sg_calls addObject:[NSString stringWithFormat:@"editions %@ / %@", artist, album]];
    sg_editionsDone = done;
}

@implementation SGAlbumCoverEdit {
    NSString *_uri;
}
+ (instancetype)beginForAlbum:(NSString *)uri {
    [sg_calls addObject:[@"begin " stringByAppendingString:uri]];
    SGAlbumCoverEdit *edit = [self new];
    edit->_uri = uri;
    edit->_progress = [NSProgress progressWithTotalUnitCount:100];
    return edit;
}
- (void)cancel {
    [sg_calls addObject:[@"cancel " stringByAppendingString:_uri]];
}
- (void)importProvider:(NSItemProvider *)provider typeIdentifier:(NSString *)type done:(void (^)(NSError *))done {
    [sg_calls addObject:[NSString stringWithFormat:@"import %@ %@", _uri, type]];
    if (sg_importError) done(sg_importError);
    else sg_importDone = done;
}
- (void)selectEdition:(NSDictionary *)row done:(void (^)(NSError *))done {
    [sg_calls addObject:[NSString stringWithFormat:@"select %@ %@", _uri, row[@"id"]]];
}
@end

// The screen: the root records what is presented on it, which is then on top until it is dismissed. What is presented
// on anything else (a picker on its way out) is never seen, as UIKit drops it.
@interface SGRRecordingTop : UIViewController
@property (nonatomic, strong) NSMutableArray<UIViewController *> *presented;
@end
static SGRRecordingTop *sg_top;
static UIViewController *sg_shown;
@implementation SGRRecordingTop
- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
    [self.presented addObject:controller];
    sg_shown = controller;
}
@end
UIViewController *SGTopController(void) { return sg_shown ?: sg_top; }
static NSMutableArray<UIViewController *> *sg_lost;
static void recordDismissals(void) {
    sg_lost = [NSMutableArray array];
    Method present = class_getInstanceMethod(UIViewController.class, @selector(presentViewController:animated:completion:));
    method_setImplementation(present, imp_implementationWithBlock(^(UIViewController *on, UIViewController *controller, BOOL animated, void (^completion)(void)) {
        [sg_lost addObject:controller];
    }));
    Method dismiss = class_getInstanceMethod(UIViewController.class, @selector(dismissViewControllerAnimated:completion:));
    method_setImplementation(dismiss, imp_implementationWithBlock(^(UIViewController *controller, BOOL animated, void (^completion)(void)) {
        if (controller == sg_shown) sg_shown = nil;
        if (completion) completion();
    }));
}

// The edition artwork requests, answered with a failure instead of the network: whether each may use a Low Data
// Mode network.
static NSMutableArray<NSNumber *> *sg_artworkConstrained;
@interface SGRArtworkRequests : NSURLProtocol
@end
@implementation SGRArtworkRequests
+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    if (![request.URL.host isEqualToString:@"artwork.invalid"]) return NO;
    @synchronized (sg_artworkConstrained) { [sg_artworkConstrained addObject:@(request.allowsConstrainedNetworkAccess)]; }
    return YES;
}
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading { [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]]; }
- (void)stopLoading {}
@end
static NSArray<NSNumber *> *artworkRequests(void) {
    @synchronized (sg_artworkConstrained) { return [sg_artworkConstrained copy]; }
}
static void setLowData(BOOL on) {
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGKeyMotionLowData: @(on)} forName:NSArgumentDomain];
    SGPrefsChanged();
}

#pragma mark - reading the menu

static NSArray<UIAction *> *itemsOf(UIMenu *menu) {
    NSMutableArray<UIAction *> *items = [NSMutableArray array];
    for (UIMenuElement *element in menu.children) {
        if ([element isKindOfClass:UIMenu.class]) [items addObjectsFromArray:itemsOf((UIMenu *)element)];
        else [items addObject:(UIAction *)element];
    }
    return items;
}
static UIAction *item(UIMenu *menu, NSString *title) {
    for (UIAction *action in itemsOf(menu)) if ([action.title isEqualToString:title]) return action;
    return nil;
}
static NSArray<NSString *> *titles(UIMenu *menu) { return [itemsOf(menu) valueForKey:@"title"]; }
static NSArray<NSString *> *checked(UIMenu *menu) {
    NSMutableArray<NSString *> *on = [NSMutableArray array];
    for (UIAction *action in itemsOf(menu)) if (action.state == UIMenuElementStateOn) [on addObject:action.title];
    return on;
}
// A pick of the item, as the menu runs it.
static void pick(UIMenu *menu, NSString *title) {
    UIAction *action = item(menu, title);
    if (!action) HARNESS_FAIL(@"no item %@ in %@", title, titles(menu));
    void (^handler)(UIAction *) = [action valueForKey:@"handler"];
    handler(action);
}
static void expectCalls(NSArray<NSString *> *expected) {
    if (![sg_calls isEqualToArray:expected]) HARNESS_FAIL(@"calls %@, expected %@", sg_calls, expected);
    [sg_calls removeAllObjects];
}

static NSArray<NSString *> *kChoices(void) { return @[@"Automatic", @"Other editions…", @"Choose from Photos…"]; }

int main(void) {
    @autoreleasepool {
        sg_choices = [NSMutableDictionary dictionary];
        sg_unreadable = [NSMutableSet set];
        sg_calls = [NSMutableArray array];
        sg_top = [SGRRecordingTop new];
        sg_top.presented = [NSMutableArray array];
        recordDismissals();
        sg_artworkConstrained = [NSMutableArray array];
        [NSURLProtocol registerClass:SGRArtworkRequests.class];
        setLowData(NO);

        // No album URI, or something else than one: no menu.
        HARNESS_CHECK(!SGRAlbumCoverMenu(nil, @"Artist", @"Album"));
        HARNESS_CHECK(!SGRAlbumCoverMenu(@"spotify:playlist:0000000000000000000001", @"Artist", @"Album"));
        HARNESS_CHECK(!SGRAlbumCoverShowMenu([UIView new], CGPointZero, nil, @"Artist", @"Album"));

        // Nothing chosen: Automatic checked, no Remove.
        UIMenu *none = SGRAlbumCoverMenu(kAlbumA, @"Artist A", @"Album A");
        HARNESS_CHECK([titles(none) isEqualToArray:kChoices()]);
        HARNESS_CHECK([checked(none) isEqualToArray:@[@"Automatic"]]);
        pick(none, @"Automatic");
        expectCalls(@[]);

        // A choice of each kind: its item checked, Automatic not, and Remove my choice after them.
        sg_choices[kAlbumA] = @{@"kind": @"photo", @"revision": @"R"};
        UIMenu *photo = SGRAlbumCoverMenu(kAlbumA, @"Artist A", @"Album A");
        HARNESS_CHECK([titles(photo) isEqualToArray:[kChoices() arrayByAddingObject:@"Remove my choice"]]);
        HARNESS_CHECK([checked(photo) isEqualToArray:@[@"Choose from Photos…"]]);
        HARNESS_CHECK(item(photo, @"Remove my choice").attributes & UIMenuElementAttributesDestructive);

        // An unreadable choice is no Automatic: nothing checked and no Remove, and Automatic asks for the removal.
        [sg_unreadable addObject:kAlbumB];
        UIMenu *unreadable = SGRAlbumCoverMenu(kAlbumB, @"Artist B", @"Album B");
        HARNESS_CHECK([titles(unreadable) isEqualToArray:kChoices()]);
        HARNESS_CHECK(checked(unreadable).count == 0);
        pick(unreadable, @"Automatic");
        expectCalls(@[[@"remove " stringByAppendingString:kAlbumB]]);
        [sg_unreadable removeAllObjects];

        // The menu A opened with an edition chosen, then B's made and A's choice gone before A's items are picked:
        // every one of them still acts on A, with A's names.
        sg_choices[kAlbumA] = @{@"kind": @"edition", @"storefront": @"us", @"id": @"1"};
        UIMenu *menuA = SGRAlbumCoverMenu(kAlbumA, @"Artist A", @"Album A");
        HARNESS_CHECK([checked(menuA) isEqualToArray:@[@"Other editions…"]]);
        UIMenu *menuB = SGRAlbumCoverMenu(kAlbumB, @"Artist B", @"Album B");
        HARNESS_CHECK([titles(menuB) isEqualToArray:kChoices()]);
        [sg_choices removeAllObjects];

        pick(menuA, @"Remove my choice");
        expectCalls(@[[@"remove " stringByAppendingString:kAlbumA]]);
        pick(menuA, @"Automatic");
        expectCalls(@[[@"remove " stringByAppendingString:kAlbumA]]);

        NSIndexPath *first = [NSIndexPath indexPathForRow:0 inSection:0], *second = [NSIndexPath indexPathForRow:1 inSection:0];
        UITableViewController *(^openEditions)(void) = ^{
            pick(menuA, @"Other editions…");
            UINavigationController *navigation = (UINavigationController *)sg_top.presented.lastObject;
            HARNESS_CHECK([navigation isKindOfClass:UINavigationController.class]);
            UITableViewController *sheet = (UITableViewController *)navigation.viewControllers.firstObject;
            (void)sheet.view;
            expectCalls(@[[@"begin " stringByAppendingString:kAlbumA], @"editions Artist A / Album A"]);
            return sheet;
        };
        UIListContentConfiguration *(^row)(UITableViewController *, NSIndexPath *) = ^(UITableViewController *sheet, NSIndexPath *path) {
            return (UIListContentConfiguration *)[sheet tableView:sheet.tableView cellForRowAtIndexPath:path].contentConfiguration;
        };
        // A swipe down closes the sheet, which gives its edit up.
        void (^swipeAway)(UITableViewController *) = ^(UITableViewController *sheet) {
            [(id<UIAdaptivePresentationControllerDelegate>)sheet presentationControllerDidDismiss:sheet.navigationController.presentationController];
            sg_shown = nil;
            expectCalls(@[[@"cancel " stringByAppendingString:kAlbumA]]);
        };

        // Loading, then failed with Try again, which looks again; the rows it brings, and a pick of one.
        UITableViewController *sheet = openEditions();
        NSString *loading = row(sheet, first).text;
        sg_editionsDone(nil);
        HARNESS_CHECK([sheet tableView:sheet.tableView numberOfRowsInSection:0] == 2);
        NSString *failed = row(sheet, first).text;
        [sheet tableView:sheet.tableView didSelectRowAtIndexPath:second];
        expectCalls(@[@"editions Artist A / Album A"]);
        HARNESS_CHECK([row(sheet, first).text isEqualToString:loading]);
        NSDictionary *deluxe = @{@"id": @"2", @"storefront": @"us", @"title": @"Album A (Deluxe)", @"year": @"2020", @"trackCount": @14,
                                 @"artwork": @"https://artwork.invalid/{w}x{h}bb.jpg"};
        sg_editionsDone(@[deluxe]);
        HARNESS_CHECK([row(sheet, first).text isEqualToString:@"Album A (Deluxe)"]);
        HARNESS_CHECK([row(sheet, first).secondaryText isEqualToString:@"2020 · 14 songs"]);
        // Its artwork stays off a Low Data Mode network while animated artwork's downloads are held off one.
        HARNESS_AWAIT(artworkRequests().count == 1);
        HARNESS_CHECK([artworkRequests() isEqualToArray:@[@NO]]);
        [sheet tableView:sheet.tableView didSelectRowAtIndexPath:first];
        expectCalls(@[[NSString stringWithFormat:@"select %@ 2", kAlbumA]]);
        swipeAway(sheet);

        // Empty: its own words, nothing to pick.
        sheet = openEditions();
        sg_editionsDone(@[]);
        HARNESS_CHECK([sheet tableView:sheet.tableView numberOfRowsInSection:0] == 1);
        NSString *empty = row(sheet, first).text;
        [sheet tableView:sheet.tableView didSelectRowAtIndexPath:first];
        expectCalls(@[]);
        NSSet *stateTexts = [NSSet setWithArray:@[loading, failed, empty]];
        HARNESS_CHECK(stateTexts.count == 3);
        swipeAway(sheet);

        // With Download in Low Data Mode on, the artwork may use one too.
        setLowData(YES);
        sheet = openEditions();
        sg_editionsDone(@[deluxe]);
        (void)row(sheet, first);
        HARNESS_AWAIT(artworkRequests().count == 2);
        HARNESS_CHECK([artworkRequests() isEqualToArray:(@[@NO, @YES])]);
        swipeAway(sheet);

        pick(menuA, @"Choose from Photos…");
        PHPickerViewController *picker = (PHPickerViewController *)sg_top.presented.lastObject;
        HARNESS_CHECK([picker isKindOfClass:PHPickerViewController.class]);
        expectCalls(@[[@"begin " stringByAppendingString:kAlbumA]]);
        [picker.delegate picker:picker didFinishPicking:@[]];
        expectCalls(@[[@"cancel " stringByAppendingString:kAlbumA]]);
        // A picked picture goes into the edit begun for A, by the type it was picked as.
        pick(menuA, @"Choose from Photos…");
        picker = (PHPickerViewController *)sg_top.presented.lastObject;
        expectCalls(@[[@"begin " stringByAppendingString:kAlbumA]]);
        NSItemProvider *provider = [[NSItemProvider alloc] initWithItem:[NSData dataWithBytes:"x" length:1] typeIdentifier:@"public.png"];
        PHPickerResult *result = ((id (*)(id, SEL, id, id))objc_msgSend)([PHPickerResult alloc],
            NSSelectorFromString(@"_initWithItemProvider:itemIdentifier:"), provider, @"item");
        [picker.delegate picker:picker didFinishPicking:@[result]];
        expectCalls(@[[NSString stringWithFormat:@"import %@ public.png", kAlbumA]]);
        // Its progress comes up once the picker is gone; a success says nothing more.
        HARNESS_CHECK(sg_shown && sg_shown == sg_top.presented.lastObject && ![sg_shown isKindOfClass:PHPickerViewController.class]);
        NSUInteger shownBefore = sg_top.presented.count;
        sg_importDone(nil);
        HARNESS_CHECK(sg_top.presented.count == shownBefore);
        sg_shown = nil;

        // An import that fails before the picker has gone, as a store error does at once: the failure is shown, over
        // the page the picker leaves, with no progress before it.
        sg_importError = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteOutOfSpaceError userInfo:nil];
        pick(menuA, @"Choose from Photos…");
        picker = (PHPickerViewController *)sg_top.presented.lastObject;
        HARNESS_CHECK([picker isKindOfClass:PHPickerViewController.class]);
        [picker.delegate picker:picker didFinishPicking:@[result]];
        expectCalls(@[[@"begin " stringByAppendingString:kAlbumA], [NSString stringWithFormat:@"import %@ public.png", kAlbumA]]);
        UIAlertController *alert = (UIAlertController *)sg_top.presented.lastObject;
        HARNESS_CHECK([alert isKindOfClass:UIAlertController.class]);
        HARNESS_CHECK(sg_top.presented[sg_top.presented.count - 2] == picker);
        HARNESS_CHECK([alert.title isEqualToString:@"Cover not changed"]);
        HARNESS_CHECK([alert.message isEqualToString:sg_importError.localizedDescription]);
        if (sg_lost.count) HARNESS_FAIL(@"presented where it is never seen: %@", sg_lost);

        printf("album-cover-menu: items by choice state, the opening album's URI held through every action, edition artwork "
               "under the Low Data switch, and an import failing under the picker told once it is gone passed\n");
    }
    return 0;
}
