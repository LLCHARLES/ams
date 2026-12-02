#import "storage-fixture.h"
#import "../harness-wait.h"
#import "Core/SGGlass.h"
#import "Settings/SGPageStyle.h"

@implementation SGPage
@end
@implementation SGModPage
- (instancetype)initWithTitle:(NSString *)title intro:(NSString *)intro sections:(NSArray *)sections footer:(NSString *)footer {
    if ((self = [super init])) _sections = [sections copy];
    return self;
}
- (void)refreshVisibility {}
- (void)revealRowTitled:(NSString *)title { HARNESS_FAIL(@"unexpected navigation: %@", title); }
@end
@implementation SGModRow
@end
@implementation SGModSection
@end

SGModRow *SGStatActionRow(NSString *title, NSString *subtitle, NSString *(^value)(void), dispatch_block_t action) {
    SGModRow *row = [SGModRow new];
    row.title = title; row.value = value; row.action = action;
    return row;
}
SGModRow *SGActionRow(NSString *title, NSString *subtitle, dispatch_block_t action) {
    return SGStatActionRow(title,subtitle,nil,action);
}
SGModSection *SGSection(NSString *title, NSArray *rows) {
    SGModSection *s = [SGModSection new]; s.rows = rows; return s;
}
SGModSection *SGNotedSection(NSString *title, NSArray *rows, NSString *footer) { return SGSection(title,rows); }
SGModRow *SGSearchIdentified(SGModRow *row, NSString *identifier) { row.searchIdentifier = identifier; return row; }
SGModRow *SGSwitchRow(NSString *title, NSString *subtitle, NSString *key) { return SGActionRow(title,subtitle,nil); }
SGModRow *SGDeleteSavedLyricsRow(dispatch_block_t open) { return [SGModRow new]; }
SGModRow *SGSavedTranslationsRow(void) { return [SGModRow new]; }
SGModRow *SGArtworkCacheRow(void) { return [SGModRow new]; }
NSString *SGRestartNoteText(void) { return nil; }
NSString *SGL(NSString *key, NSString *english) { return english; }
void SGAlbumCoverUsage(void (^done)(NSUInteger,uint64_t,NSError *)) { HARNESS_FAIL(@"measured album covers instead of artist logos"); }
BOOL SGAlbumCoverRemoveAll(NSError **error) { HARNESS_FAIL(@"cleared album covers instead of artist logos"); }
BOOL SGOpenSpotifyURI(NSURL *uri) { HARNESS_FAIL(@"unexpected URI %@",uri); }
UIViewController *SGLyricsSettingsPage(void) { HARNESS_FAIL(@"unexpected lyrics page"); }
UIViewController *SGListeningStatsPage(void) { HARNESS_FAIL(@"unexpected listening history"); }
void SGShowPage(UIViewController *source, UIViewController *target) { HARNESS_FAIL(@"unexpected navigation"); }

@interface LogoStoragePresenter : UIViewController
@property (nonatomic,strong) UIAlertController *alert;
@end
@implementation LogoStoragePresenter
- (void)presentViewController:(UIViewController *)vc animated:(BOOL)animated completion:(dispatch_block_t)completion {
    self.alert = (UIAlertController *)vc;
}
@end
static LogoStoragePresenter *presenter;
static NSString *message;
UIViewController *SGTopController(void) { return presenter; }
void SGPresentDark(UIViewController *vc) {}
void SGPresentInformation(UIViewController *over, NSString *title, NSString *value) { message = value; }

SGModRow *storageLogoRow(void) {
    for (SGModSection *section in SGStoragePage().sections) for (SGModRow *row in section.rows)
        if ([row.title isEqual:@"Custom artist logos"]) return row;
    HARNESS_FAIL(@"Storage page does not offer Custom artist logos");
}
NSString *storageUsage(SGModRow *row) {
    HARNESS_CHECK(row.value);
    HARNESS_AWAIT(![row.value() isEqual:@"Calculating…"]);
    return row.value();
}
NSString *confirmClear(SGModRow *row) {
    presenter = [LogoStoragePresenter new];
    message = nil;
    HARNESS_CHECK(row.action);
    row.action();
    for (UIAlertAction *action in presenter.alert.actions) if (action.style == UIAlertActionStyleDestructive) {
        HARNESS_CHECK([action.title isEqual:@"Remove all"]);
        void (^confirm)(UIAlertAction *) = [action valueForKey:@"handler"];
        HARNESS_CHECK(confirm);
        confirm(action);
        HARNESS_AWAIT(message != nil);
        return message;
    }
    HARNESS_FAIL(@"Storage did not offer a destructive confirmation");
}
