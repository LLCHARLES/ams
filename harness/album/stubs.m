#import "../shared/redesigned-page-stubs.m"

#import "motion-player-double.h"
#import "../motion/automatic-covers.h"
#if __has_include("Shared/AnimatedArtwork/SGAlbumCovers.h")
// The cover's menu (AlbumCoverMenu.m) is checked by harness/album-cover-menu/; nothing here edits a choice.
@implementation SGAlbumCoverEdit
+ (instancetype)beginForAlbum:(NSString *)albumURI { return nil; }
- (void)cancel {}
- (void)importProvider:(NSItemProvider *)provider typeIdentifier:(NSString *)type done:(void (^)(NSError *))done {}
- (void)selectEdition:(NSDictionary *)row done:(void (^)(NSError *))done {}
@end
BOOL SGAlbumCoverRemove(NSString *albumURI, NSError **error) { return NO; }
#endif

#import "../shared/no-music-spectrum.h"

// Shared/Fonts/FontImport.m: no font of the user's own in the harness.
NSString *SGRegisterCustomFont(void) { return nil; }

// MotionSources.m: Apple Music is on, as it is by default.
BOOL SGMotionAppleMusicOn(void) { return YES; }

// ListeningStats.x: the album's play counts read a log of the harness's own, in its temporary folder.
#import "Shared/ListeningStats/SGPlayLog.h"
SGPlayLog *SGListeningLog(void) {
    static SGPlayLog *log;
    if (!log) {
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"plays.tsv"];
        if ([NSProcessInfo.processInfo.arguments containsObject:@"ordinal-count"]) {
            path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ordinal-plays.tsv"];
            [@"1700000000\t60000\tspotify:track:5673WA8EEUSPx1ir26lhGW\tI Can't Fucking Sing\tThe Weeknd\tHurry Up Tomorrow\n"
                writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        }
        log = [[SGPlayLog alloc] initWithPath:path];
    }
    return log;
}

// Shared/AlbumQueue/AlbumQueueMenu.x: the ⋯ menu's album queue is a part of a native menu, not of the page.
void SGAlbumQueueMarkSource(UIView *view) {}

// Redesigned/Album/AlbumPlaysMenu.x: a track's plays in its ⋯ menu belong to the native menu, not to the page.
void SGRAlbumPlaysMarkMenu(NSString *album, NSString *title) {}
#import "Redesigned/Album/AlbumSpotifyCounts.h"
#import "Core/SGPrefs.h"
#import "../harness-fail.h"
#import "../motion/no-recording-lookup.h"
void SGRAlbumPlaysMarkSpotifyMenu(NSString *trackURI, SGRAlbumCountPage *page) {}
dispatch_block_t barsIndexReply;
dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
    if ([NSProcessInfo.processInfo.arguments containsObject:@"ordinal-layout"] && !body) {
        BOOL bars = [NSProcessInfo.processInfo.arguments containsObject:@"playing-bars"];
        if (bars && !SGFlag(@"spotifyglass.redesign.album.trackNumbers", NO)) HARNESS_FAIL(@"bars requested album metadata with numbers off");
        NSMutableArray *tracks = [NSMutableArray array];
        if ([NSProcessInfo.processInfo.arguments containsObject:@"two-digits"]) for (int i = 1; i <= 9; i++)
            [tracks addObject:@{@"uri": [NSString stringWithFormat:@"spotify:track:%022d", i]}];
        [tracks addObject:@{@"uri": @"spotify:track:5673WA8EEUSPx1ir26lhGW"}];
        if ([NSProcessInfo.processInfo.arguments containsObject:@"duplicate-uri"]) [tracks addObject:tracks.lastObject];
        if (bars) [tracks addObject:@{@"uri": @"spotify:track:000000000000000000000x"}];
        NSData *json = [NSJSONSerialization dataWithJSONObject:@{@"disc": @[@{@"track": tracks}]} options:0 error:nil];
        if (bars) dispatch_async(dispatch_get_main_queue(), ^{ barsIndexReply = ^{ done(json, 200, nil); }; });
        else dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{ done(json, 200, nil); });
        return ^{};
    }
    NSLog(@"[harness] unexpected Spotify network request");
    exit(1);
}
dispatch_block_t SGSpotifyMetadataRequestAllowConstrained(NSString *path, NSData *body, BOOL allow, SGSpotifyMetadataReply done) {
    return SGSpotifyMetadataRequest(path, body, done);
}

// SGPageStyle.m: the cover viewer is presented over whatever is on top of the harness's window.
UIViewController *SGTopController(void) {
    UIWindowScene *scene = (UIWindowScene *)UIApplication.sharedApplication.connectedScenes.anyObject;
    UIViewController *top = scene.windows.firstObject.rootViewController;
    while (top.presentedViewController) top = top.presentedViewController;
    return top;
}
