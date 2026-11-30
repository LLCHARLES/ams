// Screenshots of the album cover's menu (Redesigned/Album/AlbumCoverMenu.m) and what it opens, in a simulator, against a
// double of SGAlbumCovers.h whose answers the launch line's state picks. One state a launch; shots.sh runs them all.
#import <objc/message.h>
#import <PhotosUI/PhotosUI.h>
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Redesigned/Album/Album.h"
#import "../harness-wait.h"

static NSString *const kAlbum = @"spotify:album:0000000000000000000001";
// After the event a shot waits on, the system's own transition is let finish before the screen is taken.
static const NSTimeInterval kSettleSeconds = 0.8;
static NSString *sg_state;

#pragma mark - doubles

NSString *SGL(NSString *key, NSString *english) { return english; }
UIColor *SGRPrimary(void) { return UIColor.whiteColor; }
UIColor *SGRSecondary(void) { return [UIColor colorWithWhite:1 alpha:0.65]; }
UIColor *SGRTertiary(void) { return [UIColor colorWithWhite:1 alpha:0.4]; }
UIColor *SGRAccent(void) { return [UIColor colorWithRed:0x1E / 255.0 green:0xD7 / 255.0 blue:0x60 / 255.0 alpha:1]; }
const CGFloat SGRRadiusThumb = 6;
UIViewController *SGTopController(void) {
    UIWindowScene *scene = (UIWindowScene *)UIApplication.sharedApplication.connectedScenes.anyObject;
    UIViewController *top = scene.windows.firstObject.rootViewController;
    while (top.presentedViewController) top = top.presentedViewController;
    return top;
}

static UIImage *cover(CGFloat side, UIColor *from, UIColor *to) {
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGGradientRef gradient = CGGradientCreateWithColors(NULL, (__bridge CFArrayRef)@[(id)from.CGColor, (id)to.CGColor], NULL);
        CGContextDrawLinearGradient(context.CGContext, gradient, CGPointZero, CGPointMake(side, side), 0);
        CGGradientRelease(gradient);
    }];
}
static NSString *artworkFile(NSString *name, UIColor *from, UIColor *to) {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[name stringByAppendingString:@".png"]];
    [UIImagePNGRepresentation(cover(168, from, to)) writeToFile:path atomically:YES];
    return [NSURL fileURLWithPath:path].absoluteString;
}

NSDictionary *SGAlbumCoverChoice(NSString *uri, NSError **error) {
    return [sg_state isEqualToString:@"menu-chosen"] ? @{@"kind": @"edition", @"storefront": @"us", @"id": @"2"} : nil;
}
BOOL SGAlbumCoverRemove(NSString *uri, NSError **error) { return YES; }
void SGAlbumCoverEditions(NSString *artist, NSString *album, void (^done)(NSArray<NSDictionary *> *rows)) {
    if ([sg_state isEqualToString:@"editions-loading"]) return;
    if ([sg_state isEqualToString:@"editions-failed"]) { done(nil); return; }
    if ([sg_state isEqualToString:@"editions-empty"]) { done(@[]); return; }
    done(@[
        @{@"id": @"1", @"storefront": @"us", @"title": album, @"year": @"2020", @"trackCount": @14,
          @"artwork": artworkFile(@"standard", UIColor.systemPurpleColor, UIColor.systemOrangeColor)},
        @{@"id": @"2", @"storefront": @"us", @"title": [album stringByAppendingString:@" (Deluxe Edition)"], @"year": @"2021",
          @"trackCount": @19, @"artwork": artworkFile(@"deluxe", UIColor.systemTealColor, UIColor.systemIndigoColor)},
        @{@"id": @"3", @"storefront": @"us", @"title": [album stringByAppendingString:@" (Live)"], @"year": @"2022", @"trackCount": @1},
    ]);
}

@implementation SGAlbumCoverEdit
+ (instancetype)beginForAlbum:(NSString *)albumURI {
    SGAlbumCoverEdit *edit = [self new];
    edit->_progress = [NSProgress progressWithTotalUnitCount:100];
    return edit;
}
- (void)cancel {}
- (void)importProvider:(NSItemProvider *)provider typeIdentifier:(NSString *)type done:(void (^)(NSError *))done {
    _progress.completedUnitCount = 40;
}
- (void)selectEdition:(NSDictionary *)row done:(void (^)(NSError *))done {
    if (![sg_state isEqualToString:@"failure"]) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        done([NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorResourceUnavailable userInfo:nil]);
    });
}
@end

#pragma mark - the page

@interface SGRShotsPage : UIViewController
@property (nonatomic, strong) UIImageView *art;
@end
@implementation SGRShotsPage
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    _art = [[UIImageView alloc] initWithImage:cover(402, UIColor.systemPinkColor, UIColor.systemBlueColor)];
    _art.contentMode = UIViewContentModeScaleAspectFill;
    _art.clipsToBounds = YES;
    _art.userInteractionEnabled = YES;
    [self.view addSubview:_art];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = self.view.bounds.size.width;
    _art.frame = CGRectMake(0, 0, width, width);
}
@end

static BOOL menuShown(void) {
    for (UIWindow *window in ((UIWindowScene *)UIApplication.sharedApplication.connectedScenes.anyObject).windows) {
        NSMutableArray<UIView *> *views = [NSMutableArray arrayWithObject:window];
        while (views.count) {
            UIView *view = views.lastObject;
            [views removeLastObject];
            if ([NSStringFromClass(view.class) containsString:@"ContextMenu"]) return YES;
            [views addObjectsFromArray:view.subviews];
        }
    }
    return NO;
}

static void capture(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSettleSeconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSString *ack = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        [CATransaction flush];
        NSLog(@"[harness] CAPTURE album-cover-%@ %@", sg_state, ack);
        HarnessWhen(@"the screenshot", ^BOOL { return [NSFileManager.defaultManager fileExistsAtPath:ack]; }, ^{
            NSLog(@"[harness] PASS shot %@", sg_state);
            exit(0);
        });
    });
}

static void pick(UIMenu *menu, NSString *title) {
    for (UIMenuElement *section in menu.children)
        for (UIAction *action in ((UIMenu *)section).children)
            if ([action.title isEqualToString:title]) {
                ((void (^)(UIAction *))[action valueForKey:@"handler"])(action);
                return;
            }
    HARNESS_FAIL(@"no item %@", title);
}

static BOOL settled(Class presented) {
    UIViewController *top = SGTopController();
    return [top isKindOfClass:presented] && !top.isBeingPresented && !top.transitionCoordinator;
}

static void shoot(SGRShotsPage *page) {
    UIView *art = page.art;
    if ([sg_state hasPrefix:@"menu-"]) {
        HARNESS_CHECK(SGRAlbumCoverShowMenu(art, CGPointMake(CGRectGetMidX(art.bounds), CGRectGetMidY(art.bounds) * 0.8), kAlbum,
                                            @"Artist A", @"Album A"));
        HarnessWhen(@"the menu", ^BOOL { return menuShown(); }, ^{ capture(); });
        return;
    }
    UIMenu *menu = SGRAlbumCoverMenu(kAlbum, @"Artist A", @"Album A");
    if ([sg_state isEqualToString:@"progress"]) {
        pick(menu, @"Choose from Photos…");
        HarnessWhen(@"the picker", ^BOOL { return settled(PHPickerViewController.class); }, ^{
            PHPickerViewController *picker = (PHPickerViewController *)SGTopController();
            NSItemProvider *provider = [[NSItemProvider alloc] initWithItem:UIImagePNGRepresentation(cover(8, UIColor.redColor, UIColor.blueColor))
                                                            typeIdentifier:@"public.png"];
            PHPickerResult *result = ((id (*)(id, SEL, id, id))objc_msgSend)([PHPickerResult alloc],
                NSSelectorFromString(@"_initWithItemProvider:itemIdentifier:"), provider, @"item");
            [picker.delegate picker:picker didFinishPicking:@[result]];
            HarnessWhen(@"the progress", ^BOOL {
                UIViewController *top = SGTopController();
                return top != page && ![top isKindOfClass:PHPickerViewController.class] && !top.isBeingPresented && !top.transitionCoordinator;
            }, ^{ capture(); });
        });
        return;
    }
    pick(menu, @"Other editions…");
    HarnessWhen(@"the editions", ^BOOL { return settled(UINavigationController.class); }, ^{
        UITableViewController *sheet = (UITableViewController *)((UINavigationController *)SGTopController()).viewControllers.firstObject;
        if (![sg_state isEqualToString:@"editions-picking"] && ![sg_state isEqualToString:@"failure"]) {
            capture();
            return;
        }
        [sheet tableView:sheet.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
        if ([sg_state isEqualToString:@"failure"])
            HarnessWhen(@"the alert", ^BOOL { return settled(UIAlertController.class); }, ^{ capture(); });
        else capture();
    });
}

@interface SGRShotsApp : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation SGRShotsApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    sg_state = NSProcessInfo.processInfo.arguments.lastObject;
    SGRShotsPage *page = [SGRShotsPage new];
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = page;
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    HarnessWhen(@"the page", ^BOOL { return page.view.window != nil && page.art.bounds.size.width > 0; }, ^{ shoot(page); });
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(SGRShotsApp.class));
    }
}
