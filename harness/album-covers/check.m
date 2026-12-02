#import "../harness-wait.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/AnimatedArtwork/SGCoverMedia.h"
#import "Shared/AnimatedArtwork/SGMotionTicket.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import <ImageIO/ImageIO.h>
#import "Shared/Player/SGLastTrack.h"
#import "Shared/Player/PlayerState.h"
#import "Redesigned/Kit/SGRPlayingBarsView.h"
#import <objc/runtime.h>
#import <AVFoundation/AVFoundation.h>
#import <signal.h>
#import <unistd.h>

static NSString *const uri = @"spotify:album:0000000000000000000001";
static NSURL *home, *fixture;
static NSString *boundary;
static dispatch_semaphore_t encoded;
static BOOL hold, editionAvailable;
static void (^heldEdition)(NSURL *);
static BOOL downloadCancelled;
BOOL SGRedesignedUI(void) { return getenv("SG_NATIVE_FIXTURE") == NULL; }
static _Thread_local CFMutableDataRef encodedJPEG;
static SGSpotifyMetadataReply metadataReply;
static NSString *const imageID = @"ab67616d0000b2730123456789abcdef01234567";
static NSString *const otherAlbum = @"spotify:album:0000000000000000000002";
SPTPlayerState *SGPlayerState(void) { return nil; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {}
NSString *SGURIString(id uriValue) { return nil; }
NSString *SGLocalFileCoverInURL(NSString *url) { return nil; }
NSURL *SGMotionCanvasIn(NSDictionary *metadata) { return nil; }
static BOOL red(UIImage *image) {
    uint8_t rgba[4] = {};
    HARNESS_CHECK(image.CGImage);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(rgba, 1, 1, 8, 4, rgb, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(ctx, CGRectMake(0,0,1,1), image.CGImage);
    CGContextRelease(ctx); CGColorSpaceRelease(rgb);
    return rgba[0] > 200 && rgba[2] < 30;
}
static BOOL listBars;
BOOL SGFlag(NSString *key, BOOL fallback) { return [key isEqual:SGRKeyPlayingBars] ? listBars : fallback; }
CGRect SGRSettledPlayerRect(UIWindow *window) { return CGRectNull; }
NSNotificationName const SGRPlayerVisibilityDidChangeNotification = @"FixturePlayerVisibility";
NSNotificationName const SGRAccentDidChangeNotification = @"FixtureAccentChange";
UIColor *SGRAccent(void) { return UIColor.greenColor; }
BOOL SGRReduceMotion(void) { return NO; }
dispatch_block_t SGSpotifyMetadataRequestAllowConstrained(NSString *path, NSData *body, BOOL allow, SGSpotifyMetadataReply done) {
    HARNESS_CHECK([path isEqual:@"/metadata/4/album/00000000000000000000000000000001?market=from_token"] && !body && !allow);
    metadataReply = [done copy];
    return ^{};
}

static dispatch_semaphore_t decodeGate;
static dispatch_semaphore_t readingFrame, readerStopped;
@implementation AVAssetReaderTrackOutput (CoverFrameFixture)
- (CMSampleBufferRef)fixtureNextFrame CF_RETURNS_RETAINED {
    if (!readingFrame) return [self copyNextSampleBuffer];
    dispatch_semaphore_signal(readingFrame);
    if (dispatch_semaphore_wait(readerStopped, dispatch_time(DISPATCH_TIME_NOW, 10*NSEC_PER_SEC)))
        HARNESS_FAIL(@"validation reader was not cancelled during its frame read");
    return NULL;
}
@end
@implementation AVAssetReader (CoverCancelFixture)
- (void)fixtureStopReading {
    if (readingFrame) HARNESS_CHECK(!NSThread.isMainThread && self.status == AVAssetReaderStatusReading);
    [self cancelReading];
    if (readingFrame) {
        HARNESS_CHECK(self.status == AVAssetReaderStatusCancelled);
        dispatch_semaphore_signal(readerStopped);
    }
}
@end
CGImageSourceRef fixtureSource(CFURLRef url, CFDictionaryRef options) {
    HARNESS_CHECK(!NSThread.isMainThread);
    if (decodeGate) HARNESS_CHECK(!dispatch_semaphore_wait(decodeGate, dispatch_time(DISPATCH_TIME_NOW, 10*NSEC_PER_SEC)));
    return CGImageSourceCreateWithURL(url, options);
}
@interface SPTImageLoaderImplementation : NSObject
@property (strong) id delegate;
@property (strong) UIImage *delivered;
- (void)dispatchSuccessCallbackWithImage:(UIImage *)image forURL:(NSURL *)url startTime:(id)start context:(id)context;
@end
@implementation SPTImageLoaderImplementation
- (void)dispatchSuccessCallbackWithImage:(UIImage *)image forURL:(NSURL *)url startTime:(id)start context:(id)context { self.delivered = image; }
@end
@interface SPTImageLoaderPersistentOperation : NSObject @end
@implementation SPTImageLoaderPersistentOperation @end
@interface SPTSpotlightItemsImageLoader : NSObject @end
@implementation SPTSpotlightItemsImageLoader @end
@interface SPTBMWLoggedInSession : NSObject @end
@implementation SPTBMWLoggedInSession @end
static NSData *blueOriginal;
@interface SpotifyCoverProtocol : NSURLProtocol @end
@implementation SpotifyCoverProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return [request.URL.host isEqual:@"i.scdn.co"]; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    [self.client URLProtocol:self didReceiveResponse:[[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:200
        HTTPVersion:@"HTTP/1.1" headerFields:nil] cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocol:self didLoadData:blueOriginal];
    [self.client URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {}
@end
static UIWindow *tree;
@interface AttachmentView : UIImageView
@property (nonatomic) BOOL attached;
@end
@implementation AttachmentView
- (void)setAttached:(BOOL)attached {
    _attached = attached;
    if (attached) [tree addSubview:self]; else [self removeFromSuperview];
}
@end
static void interruptAt(NSString *stage) {
    if ([boundary isEqual:stage]) kill(getpid(), SIGKILL);
}
CGImageDestinationRef fixtureDestination(CFMutableDataRef data, CFStringRef type, size_t count, CFDictionaryRef options) {
    encodedJPEG = data;
    return CGImageDestinationCreateWithData(data, type, count, options);
}
bool fixtureFinalize(CGImageDestinationRef destination) {
    bool ok = CGImageDestinationFinalize(destination);
    if (ok && [boundary isEqual:@"bad-jpeg"]) CFDataSetLength(encodedJPEG, 2);
    return ok;
}
CGImageSourceRef fixtureReadPartial(CFURLRef url, CFDictionaryRef options) {
    if ([[(__bridge NSURL *)url lastPathComponent] hasSuffix:@".still.jpg.partial"]) interruptAt(@"still-ready");
    return CGImageSourceCreateWithURL(url, options);
}
@interface CoverDownload : NSObject
@property (copy) dispatch_block_t transfer;
@end
@implementation CoverDownload
- (void)resume { if (![boundary isEqual:@"cancel-download"]) dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), self.transfer); }
- (void)cancel { downloadCancelled = YES; }
@end
@interface ArtworkSession : NSObject @end
@implementation ArtworkSession
- (id)downloadTaskWithRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURL *, NSURLResponse *, NSError *))done {
    HARNESS_CHECK([request.URL.absoluteString isEqual:@"https://fixture.invalid/640x640.png"] && !request.allowsConstrainedNetworkAccess);
    CoverDownload *task = [CoverDownload new];
    task.transfer = ^{
        NSURL *art = [fixture.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"edition.png"];
        done(art, [[NSHTTPURLResponse alloc] initWithURL:request.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:nil], nil);
    };
    return task;
}
@end
@implementation NSURLSession (CoverFixture)
+ (id)fixtureSession { return [ArtworkSession new]; }
@end
NSURL *SGDataRoot(NSSearchPathDirectory dir) { HARNESS_CHECK(dir == NSApplicationSupportDirectory); return home; }
CGFloat SGMotionPixels(void) { return 64; }
BOOL SGMotionValidEdition(id store, id identifier) { return [store isEqual:@"gb"] && [identifier isEqual:@"123"]; }
NSURL *SGMotionCachedAlbumAddress(NSString *album, NSDictionary *edition, CGFloat pixels) {
    HARNESS_CHECK([album isEqual:uri]);
    if (!edition) return nil;
    HARNESS_CHECK([edition[@"id"] isEqual:@"123"] && [edition[@"storefront"] isEqual:@"gb"]);
    return [NSURL URLWithString:@"https://fixture.invalid/evicted"];
}
SGMotionTicket *SGMotionPeekFile(NSURL *remote, void (^done)(NSURL *)) {
    HARNESS_CHECK([remote.lastPathComponent isEqual:@"evicted"]);
    dispatch_async(dispatch_get_main_queue(), ^{ done(nil); });
    return [SGMotionTicket new];
}
SGMotionTicket *SGMotionExactEdition(NSString *store, NSString *identifier, CGFloat pixels, void (^done)(NSURL *)) {
    HARNESS_CHECK(![boundary hasPrefix:@"peek-"]);
    HARNESS_CHECK(SGMotionValidEdition(store, identifier));
    if ([boundary isEqual:@"legacy-serial"]) {
        HARNESS_CHECK(!heldEdition);
        heldEdition = [done copy];
        return [SGMotionTicket new];
    }
    done(editionAvailable ? fixture : nil);
    return [SGMotionTicket new];
}
int fixtureRename(const char *from, const char *to) {
    interruptAt(@"manifest-pending");
    int status = rename(from, to);
    if (!status) interruptAt(@"manifest-published");
    return status;
}
@interface WriterBoundary : NSObject
@end
@implementation WriterBoundary
- (void)observeValueForKeyPath:(NSString *)key ofObject:(NSProgress *)progress change:(NSDictionary *)change context:(void *)context {
    if (progress.completedUnitCount > 0) interruptAt(@"encoding");
}
@end
int fixtureLink(const char *source, const char *target) {
    if ([fixture.lastPathComponent isEqual:@"rotated.mp4"]) { errno = EXDEV; return -1; }
    return link(source, target);
}
BOOL fixtureEncode(NSURL *input, UTType *type, NSURL *output, CGFloat pixels, NSProgress *progress, NSError **error) {
    HARNESS_CHECK(!NSThread.isMainThread);
    if ([fixture.lastPathComponent isEqual:@"rotated.mp4"]) HARNESS_CHECK([input.lastPathComponent isEqual:@"provider.tmp"]);
    interruptAt(@"input-secured");
    WriterBoundary *observer = [WriterBoundary new];
    [progress addObserver:observer forKeyPath:@"completedUnitCount" options:0 context:NULL];
    BOOL ok = SGCoverEncode(input, type, output, pixels, progress, error);
    [progress removeObserver:observer forKeyPath:@"completedUnitCount"];
    if (ok) interruptAt(@"master-ready");
    if (hold) dispatch_semaphore_signal(encoded);
    return ok;
}

@interface Provider : NSItemProvider
@property (strong) NSURL *source;
@end
@implementation Provider
- (NSProgress *)loadFileRepresentationForTypeIdentifier:(NSString *)type completionHandler:(void (^)(NSURL *, NSError *))done {
    NSURL *temporary = [home URLByAppendingPathComponent:@"provider.tmp"];
    HARNESS_CHECK([NSFileManager.defaultManager copyItemAtURL:self.source toURL:temporary error:nil]);
    done(temporary, nil);
    HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:temporary error:nil]);
    return [NSProgress progressWithTotalUnitCount:1];
}
@end
static void waitFor(BOOL (^condition)(void)) {
    HARNESS_CHECK(HarnessRunUntil(condition));
}
static void import(NSURL *source, NSString *type, void (^done)(NSError *)) {
    Provider *provider = [Provider new];
    provider.source = source;
    [[SGAlbumCoverEdit beginForAlbum:uri] importProvider:provider typeIdentifier:type done:done];
}
static void chooseMedia(BOOL success) {
    __block BOOL finished = NO;
    import(fixture, [fixture.pathExtension isEqual:@"mp4"] ? @"public.movie" : @"public.png", ^(NSError *error) {
        if ((error == nil) != success) HARNESS_FAIL(@"import: %@", error);
        finished = YES;
    });
    waitFor(^BOOL { return finished; });
}
static NSURL *resolve(BOOL selected) {
    __block BOOL finished = NO;
    __block NSURL *result = nil;
    SGMotionTicket *ticket = SGAlbumCoverResolve(uri, 64, ^(NSURL *file) { result = file; finished = YES; });
    HARNESS_CHECK(!!ticket == selected);
    if (ticket) waitFor(^BOOL { return finished; });
    return result;
}
static void pick(void) {
    __block BOOL finished = NO;
    NSMutableDictionary *row = [@{@"storefront":@"gb", @"id":@"123"} mutableCopy];
    if ([boundary isEqual:@"edition-art"]) row[@"artwork"] = @"https://fixture.invalid/{w}x{h}.png";
    [[SGAlbumCoverEdit beginForAlbum:uri] selectEdition:row done:^(NSError *error) {
        if (error) HARNESS_FAIL(@"edition: %@", error);
        finished = YES;
    }];
    waitFor(^BOOL { return finished; });
}
static void leaseTest(void) {
    NSURL *oldPath, *cropPath, *stillPath;
    @autoreleasepool {
        chooseMedia(YES);
        NSURL *old = resolve(YES);
        NSURL *still = SGAlbumCoverStillURL(uri);
        stillPath = [NSURL fileURLWithPath:still.path];
        __block BOOL refused = NO;
        [[SGAlbumCoverEdit beginForAlbum:uri] selectEdition:@{@"storefront":@"gb", @"id":@"123"} done:^(NSError *error) {
            HARNESS_CHECK([error.domain isEqual:NSURLErrorDomain] && error.code == NSURLErrorResourceUnavailable);
            refused = YES;
        }];
        waitFor(^BOOL { return refused; });
        HARNESS_CHECK([resolve(YES) isEqual:old]);
        oldPath = [NSURL fileURLWithPath:old.path];
        NSURL *crop = SGAlbumCoverCropURL(old, 1);
        cropPath = [NSURL fileURLWithPath:crop.path];
        chooseMedia(YES);
        HARNESS_CHECK(![resolve(YES) isEqual:oldPath]);
        HARNESS_CHECK(SGAlbumCoverRemove(uri, nil));
        HARNESS_CHECK(SGCoverPlayable(old));
        dispatch_semaphore_t cropped = dispatch_semaphore_create(0);
        SGAlbumCoverMakeCrop(old, crop, 1, ^(NSURL *result) {
            HARNESS_CHECK(SGCoverPlayable(result));
            dispatch_semaphore_signal(cropped);
        });
        HARNESS_CHECK(dispatch_semaphore_wait(cropped, dispatch_time(DISPATCH_TIME_NOW, 10*NSEC_PER_SEC)) == 0);
        HARNESS_CHECK(SGCoverPlayable(crop));
        HARNESS_CHECK([UIImage imageWithContentsOfFile:still.path].CGImage);
    }
    waitFor(^BOOL { return ![NSFileManager.defaultManager fileExistsAtPath:oldPath.path] &&
                           ![NSFileManager.defaultManager fileExistsAtPath:cropPath.path] &&
                           ![NSFileManager.defaultManager fileExistsAtPath:stillPath.path]; });
}
static void stale(NSString *mode) {
    encoded = dispatch_semaphore_create(0);
    Provider *provider = [Provider new]; provider.source = fixture;
    SGAlbumCoverEdit *edit = [SGAlbumCoverEdit beginForAlbum:uri];
    __block NSUInteger callbacks = 0;
    hold = YES;
    [edit importProvider:provider typeIdentifier:@"public.png" done:^(NSError *error) {
        HARNESS_CHECK(error.code == NSUserCancelledError); callbacks++;
    }];
    HARNESS_CHECK(!dispatch_semaphore_wait(encoded, dispatch_time(DISPATCH_TIME_NOW, 10*NSEC_PER_SEC)));
    hold = NO;
    if ([mode isEqual:@"cancel"]) [edit cancel];
    else if ([mode isEqual:@"replace"]) {
        editionAvailable = YES;
        fixture = [home.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"movie.mp4"];
        pick();
    } else HARNESS_CHECK(SGAlbumCoverRemoveAll(nil));
    waitFor(^BOOL {
        NSArray *paths = [NSFileManager.defaultManager contentsOfDirectoryAtPath:[home URLByAppendingPathComponent:@"Covers"].path error:nil];
        return paths && ![paths pathsMatchingExtensions:@[@"mp4"]].count;
    });
    HARNESS_CHECK(callbacks == 1);
    if ([mode isEqual:@"replace"]) {
        editionAvailable = NO;
        HARNESS_CHECK(resolve(YES) == nil);
        editionAvailable = YES;
        HARNESS_CHECK([resolve(YES) isEqual:fixture]);
    } else HARNESS_CHECK(!resolve(NO));
}
static void lists(BOOL all) {
    tree = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 240, 240)];
    SPTImageLoaderImplementation *loader = [SPTImageLoaderImplementation new];
    NSString *url = [@"https://i.scdn.co/image/" stringByAppendingString:imageID];
    UIImage *(^deliver)(UIImage *, NSString *) = ^UIImage *(UIImage *image, NSString *address) {
        loader.delivered = nil;
        [loader dispatchSuccessCallbackWithImage:image forURL:[NSURL URLWithString:address] startTime:nil context:nil];
        return loader.delivered;
    };
    UIImage *(^blue)(int) = ^UIImage *(int side) {
        return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)] imageWithActions:^(UIGraphicsImageRendererContext *c) {
            [UIColor.blueColor setFill]; UIRectFill(CGRectMake(0, 0, side, side));
        }];
    };
    UIImage *first = blue(32), *large = blue(128), *newCell = blue(64);
    AttachmentView *a = [[AttachmentView alloc] initWithImage:deliver(first, url)];
    AttachmentView *b = [[AttachmentView alloc] initWithImage:deliver(large, [@"spotify:image:" stringByAppendingString:imageID])];
    AttachmentView *owned = [[AttachmentView alloc] initWithImage:first];
    SGAlbumCoverMarkOwnedImageView(owned);
    AttachmentView *reused = [[AttachmentView alloc] initWithImage:first];
    AttachmentView *detached = [[AttachmentView alloc] initWithImage:first];
    for (AttachmentView *view in @[a,b,owned,reused]) view.attached = YES;
    UIView *trackRow = [[UIView alloc] initWithFrame:b.bounds];
    [tree addSubview:trackRow];
    [trackRow addSubview:b];
    UIView *signal = [[UIView alloc] initWithFrame:CGRectMake(0,0,12,12)];
    [trackRow addSubview:signal];
    listBars = YES;
    SGRArtworkBars(trackRow, trackRow, b, signal);
    UIView *bars = trackRow.subviews.lastObject;
    HARNESS_CHECK([bars isKindOfClass:SGRPlayingBarsView.class]);
    UIImage *(^shown)(UIImageView *) = ^UIImage *(UIImageView *host) {
        for (UIImageView *child in host.subviews) if ([child isKindOfClass:UIImageView.class]) return child.image;
        return host.image;
    };
    SGAlbumCoverObserveMetadata(uri, @{@"image_small_url":url});
    SGAlbumCoverObserveMetadata(otherAlbum, @{@"image_large_url":url});
    HARNESS_CHECK(!metadataReply && a.image == first && b.image == large);
    decodeGate = dispatch_semaphore_create(0);
    AttachmentView *rebound = [[AttachmentView alloc] initWithImage:first];
    rebound.attached = YES;
    SGAlbumCoverBindHost(rebound, @"A", uri);
    chooseMedia(YES);
    SGAlbumCoverBindHost(rebound, @"B", otherAlbum);
    HARNESS_CHECK(deliver(first, url) == first);
    dispatch_semaphore_signal(decodeGate);
    HARNESS_AWAIT(shown(a) != first && shown(b) != large && shown(reused) != first);
    decodeGate = nil;
    HARNESS_CHECK(shown(owned) == first && !SGAlbumCoverStillURL(otherAlbum));
    HARNESS_CHECK(a.image == first && b.image == large && red(shown(a)) && red(shown(b)));
    a.contentMode = UIViewContentModeScaleAspectFit;
    for (NSNumber *width in @[@96, @128]) {
        a.bounds = CGRectMake(0, 0, width.doubleValue, 32);
        [a setNeedsLayout];
        [a layoutIfNeeded];
        BOOL (^redAt)(CGFloat) = ^BOOL(CGFloat x) {
            UIImage *pixel = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(1, 1)] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
                CGContextTranslateCTM(ctx.CGContext, -x, -16);
                [a.layer renderInContext:ctx.CGContext];
            }];
            return red(pixel);
        };
        HARNESS_CHECK(!redAt(2) && redAt(width.doubleValue / 2));
    }
    HARNESS_CHECK(shown(rebound) == first);
    UIImage *warm = deliver(first, url);
    HARNESS_CHECK(detached.image == first && !detached.window);
    detached.attached = YES;
    HARNESS_CHECK(detached.window && red(shown(detached)) && detached.image == first);
    detached.attached = NO;
    HARNESS_CHECK(shown(detached) == first && warm == first);
    AttachmentView *empty = [[AttachmentView alloc] initWithFrame:CGRectMake(0, 0, 30, 30)];
    __block UIImage *heroOverlay;
    __block NSUInteger withdrawals = 0;
    SGAlbumCoverObserveOverlay(empty, ^(UIImage *image) {
        heroOverlay = image;
        if (!image) withdrawals++;
    });
    empty.attached = YES;
    SGAlbumCoverBindHost(empty, @"chosen", uri);
    HARNESS_CHECK(!empty.image && red(shown(empty)));
    UIImage *native = blue(30);
    empty.image = native;
    HARNESS_CHECK(empty.image == native && red(shown(empty)));
    empty.attached = NO;
    HARNESS_CHECK(heroOverlay && !withdrawals && shown(empty) == native);
    empty.attached = YES;
    HARNESS_CHECK(red(shown(empty)) && !withdrawals);
    empty.attached = NO;
    CGSize size = CGSizeMake(32, 33);
    UIImage *nearlySquare = [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *c) {}];
    UIImage *sized = deliver(nearlySquare, url);
    AttachmentView *proportions = [[AttachmentView alloc] initWithImage:sized];
    proportions.attached = YES;
    HARNESS_CHECK(sized == nearlySquare && red(shown(proportions)));
    UIImage *banner = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(60, 20)] imageWithActions:^(UIGraphicsImageRendererContext *c) {}];
    proportions.image = deliver(banner, url);
    HARNESS_CHECK(shown(proportions) == banner);
    CGSize expected = [[UIImageView alloc] initWithImage:nearlySquare].intrinsicContentSize;
    CGSize actual = [[UIImageView alloc] initWithImage:sized].intrinsicContentSize;
    if (!CGSizeEqualToSize(actual, expected)) HARNESS_FAIL(@"intrinsic size %@ became %@", NSStringFromCGSize(expected), NSStringFromCGSize(actual));
    SGAlbumCoverBindHost(b, @"other", otherAlbum);
    HARNESS_CHECK(shown(b) == large);
    SGAlbumCoverBindHost(b, @"chosen", uri);
    HARNESS_CHECK(red(shown(b)));
    HARNESS_CHECK(trackRow.subviews.lastObject == bars && b.subviews.lastObject.superview == b);
    listBars = NO;
    SGRWithdrawBars(trackRow);
    HARNESS_CHECK(!bars.superview && red(shown(b)) && b.image == large);
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *last = [@{@"uri":@"spotify:track:0000000000000000000001", @"albumURI":uri, @"title":@"Stopped"} mutableCopy];
    [defaults setVolatileDomain:@{SGKeyLastTrack:last} forName:NSArgumentDomain];
    SGShownTrack *stopped = SGShownTrackNow();
    HARNESS_CHECK(!stopped.current && !stopped.artworkURL);
    __block UIImage *custom = nil;
    SGShownTrackArtwork(stopped, ^(UIImage *image) { custom = image; });
    HARNESS_AWAIT(custom != nil);
    HARNESS_CHECK(red(custom));
    last[@"artwork"] = url;
    [defaults setVolatileDomain:@{SGKeyLastTrack:last} forName:NSArgumentDomain];
    HARNESS_CHECK([SGShownTrackNow().artworkURL.absoluteString isEqual:url]);
    blueOriginal = UIImagePNGRepresentation(large);
    [NSURLProtocol registerClass:SpotifyCoverProtocol.class];
    last[@"albumURI"] = otherAlbum;
    [defaults setVolatileDomain:@{SGKeyLastTrack:last} forName:NSArgumentDomain];
    __block UIImage *spotify = nil;
    SGShownTrackArtwork(SGShownTrackNow(), ^(UIImage *image) { spotify = image; });
    HARNESS_AWAIT(spotify != nil);
    HARNESS_CHECK(!red(spotify) && CGImageGetWidth(spotify.CGImage) == CGImageGetWidth(large.CGImage));
    [NSURLProtocol unregisterClass:SpotifyCoverProtocol.class];
    for (id excluded in @[[SPTImageLoaderPersistentOperation new], [SPTSpotlightItemsImageLoader new], [SPTBMWLoggedInSession new]]) {
        loader.delegate = excluded;
        UIImage *untracked = blue(32);
        HARNESS_CHECK(deliver(untracked, url) == untracked && !SGAlbumCoverDigest(untracked));
    }
    loader.delegate = nil;
    for (NSString *invalid in @[[@"spotify:mosaic:" stringByAppendingString:imageID], [@"https://mosaic.scdn.co/image/" stringByAppendingString:imageID],
            [url stringByReplacingOccurrencesOfString:@"ab67616d" withString:@"ab676161"], [url stringByAppendingString:@"f"]]) {
        UIImage *untagged = blue(32);
        HARNESS_CHECK(deliver(untagged, invalid) == untagged && !SGAlbumCoverDigest(untagged));
    }
    reused.image = newCell;
    HARNESS_CHECK(shown(reused) == newCell);
    __block NSUInteger notes = 0;
    [NSNotificationCenter.defaultCenter addObserverForName:SGAlbumCoverChanged object:nil queue:nil usingBlock:^(NSNotification *note) {
        HARNESS_CHECK(all ? !note.object : [note.object isEqual:uri]);
        HARNESS_CHECK([note.userInfo[SGAlbumCoverChangedURIsKey] containsObject:uri]);
        notes++;
    }];
    HARNESS_CHECK(all ? SGAlbumCoverRemoveAll(nil) : SGAlbumCoverRemove(uri, nil));
    HARNESS_CHECK(notes == 1);
    HARNESS_CHECK(!heroOverlay && withdrawals == 1);
    empty.attached = YES;
    HARNESS_AWAIT(shown(a) == first && shown(b) == large);
    HARNESS_CHECK(shown(empty) == native && empty.image == native);
    UIImageView *inFlight = [UIImageView new];
    inFlight.image = warm;
    HARNESS_CHECK(inFlight.image == first);
    detached.attached = YES;
    HARNESS_CHECK(shown(detached) == first);
    detached.attached = NO;
}
static void replyEdition(NSURL *file) {
    void (^done)(NSURL *) = heldEdition;
    heldEdition = nil;
    done(file);
}
@interface OverlayApp : UIResponder <UIApplicationDelegate>
@end
@implementation OverlayApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) {
        lists([NSProcessInfo.processInfo.arguments[2] isEqual:@"lists-all"]);
        exit(0);
    }];
    return YES;
}
@end
static void race(void) {
    editionAvailable = YES;
    pick();
    SGSpotifyMetadataReply old = metadataReply;
    HARNESS_CHECK(old && SGAlbumCoverRemoveAll(nil));
    pick();
    NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"cover_group":@{@"image":@[@{@"file_id":imageID}]}} options:0 error:nil];
    __block NSUInteger changes = 0;
    [NSNotificationCenter.defaultCenter addObserverForName:SGAlbumCoverChanged object:nil queue:nil usingBlock:^(NSNotification *note) {
        HARNESS_CHECK([note.userInfo[SGAlbumCoverChangeKindKey] isEqual:SGAlbumCoverChangeKeys]);
        changes++;
    }];
    old(data, 200, nil);
    __block BOOL drained = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
    HARNESS_AWAIT(drained);
    HARNESS_CHECK(changes == 0);
    metadataReply(data, 200, nil);
    HARNESS_AWAIT(changes == 1);
}
int main(int argc, char **argv) {
    @autoreleasepool {
        home = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        NSString *mode = @(argv[2]);
        fixture = [NSURL fileURLWithPath:@(argv[3])];
        if ([mode isEqual:@"encode"]) {
            NSURL *out = [NSURL fileURLWithPath:@(argv[4])];
            chooseMedia(YES);
            NSURL *master = resolve(YES);
            HARNESS_CHECK(master && [NSFileManager.defaultManager copyItemAtURL:master toURL:out error:nil]);
            NSNumber *fileSize;
            HARNESS_CHECK([out getResourceValue:&fileSize forKey:NSURLFileSizeKey error:nil]);
            NSNumber *stillSize;
            HARNESS_CHECK([SGAlbumCoverStillURL(uri) getResourceValue:&stillSize forKey:NSURLFileSizeKey error:nil]);
            __block BOOL measured = NO;
            SGAlbumCoverUsage(^(NSUInteger count, uint64_t bytes, NSError *error) {
                HARNESS_CHECK(!error && count == 1 && bytes == fileSize.unsignedLongLongValue + stillSize.unsignedLongLongValue);
                measured = YES;
            });
            waitFor(^BOOL { return measured; });
        } else if ([mode isEqual:@"unique"] || [mode isEqual:@"ambiguous"]) {
            __block BOOL recovered = NO;
            dispatch_async(dispatch_get_main_queue(), ^{ recovered = YES; });
            HARNESS_AWAIT(recovered);
            NSString *owner = SGAlbumCoverUniqueAlbum(@"0123456789abcdef01234567");
            HARNESS_CHECK([mode isEqual:@"unique"] ? [uri isEqual:owner] : owner == nil);
        } else if ([mode isEqual:@"cancel-frame"]) {
            NSString *path;
            __attribute__((objc_precise_lifetime)) SGMotionTicket *ticket;
            @autoreleasepool {
                chooseMedia(YES);
                NSString *revision = SGAlbumCoverPeekRecord(uri)[@"revision"];
                path = [[home.path stringByAppendingPathComponent:@"Covers"] stringByAppendingPathComponent:[revision stringByAppendingPathExtension:@"mp4"]];
                readingFrame = dispatch_semaphore_create(0);
                readerStopped = dispatch_semaphore_create(0);
                ticket = SGAlbumCoverPeek(uri, nil, ^(SGLocalCoverResult result, NSURL *file) {
                    HARNESS_FAIL(@"cancelled validation delivered a result");
                });
                HARNESS_AWAIT(dispatch_semaphore_wait(readingFrame, DISPATCH_TIME_NOW) == 0);
                HARNESS_CHECK(SGAlbumCoverRemove(uri, nil) && [NSFileManager.defaultManager fileExistsAtPath:path]);
                [ticket cancel];
            }
            HARNESS_AWAIT(![NSFileManager.defaultManager fileExistsAtPath:path]);
        } else if ([mode hasPrefix:@"peek-"]) {
            BOOL old = [mode hasPrefix:@"peek-old"];
            boundary = mode;
            if (!old) chooseMedia(YES);
            else {
                __block BOOL recovered = NO;
                dispatch_async(dispatch_get_main_queue(), ^{ recovered = YES; });
                HARNESS_AWAIT(recovered);
            }
            metadataReply = nil;
            __block BOOL answered = NO;
            __block NSURL *lease;
            NSURL *path;
            @autoreleasepool {
                SGAlbumCoverPeek(uri, nil, ^(SGLocalCoverResult result, NSURL *file) {
                    BOOL moving = [mode isEqual:@"peek-import"] || [mode isEqual:@"peek-old-movie"];
                    HARNESS_CHECK(result == (moving ? SGLocalCoverPlayable : SGLocalCoverSelectedUnavailable));
                    HARNESS_CHECK(!!file == moving);
                    lease = file;
                    answered = YES;
                });
                HARNESS_AWAIT(answered);
                if (lease) {
                    path = [NSURL fileURLWithPath:lease.path];
                    HARNESS_CHECK(SGAlbumCoverRemove(uri, nil));
                }
            }
            if (lease) {
                HARNESS_CHECK([NSData dataWithContentsOfURL:lease].length > 0);
                lease = nil;
                HARNESS_AWAIT(![NSFileManager.defaultManager fileExistsAtPath:path.path]);
            }
            HARNESS_CHECK(!metadataReply);
        } else if ([mode isEqual:@"recover"]) {
            BOOL selected = argc == 5;
            HARNESS_CHECK((SGAlbumCoverStillURL(uri) != nil) == selected);
            NSURL *file = resolve(selected);
            if (selected) HARNESS_CHECK([file.lastPathComponent isEqual:@(argv[4])] && SGCoverPlayable(file));
        } else if ([mode isEqual:@"broken"]) {
            NSError *error = nil;
            HARNESS_CHECK(!SGAlbumCoverRemoveAll(&error) && error);
            HARNESS_CHECK(resolve(YES) == nil);
        } else if ([mode isEqual:@"upgrade"]) {
            editionAvailable = YES;
            HARNESS_CHECK(SGAlbumCoverChoice(uri, nil));
            HARNESS_AWAIT(SGAlbumCoverStillURL(uri) && metadataReply);
        } else if ([mode isEqual:@"legacy-serial"]) {
            boundary = mode;
            __block NSUInteger migrated = 0;
            [NSNotificationCenter.defaultCenter addObserverForName:SGAlbumCoverChanged object:nil queue:nil usingBlock:^(NSNotification *note) {
                if ([note.userInfo[SGAlbumCoverChangeKindKey] isEqual:SGAlbumCoverChangeStill]) migrated++;
            }];
            SGAlbumCoverListRequested();
            HARNESS_AWAIT(heldEdition != nil);
            replyEdition(nil);
            HARNESS_AWAIT(heldEdition != nil);
            replyEdition(fixture);
            HARNESS_AWAIT(migrated == 1);
            HARNESS_CHECK(!heldEdition);
            [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
            HARNESS_AWAIT(heldEdition != nil);
            replyEdition(fixture);
            HARNESS_AWAIT(migrated == 2);
        } else if ([mode isEqual:@"native"]) {
            chooseMedia(YES);
            UIImageView *iv = [UIImageView new];
            UIImage *image = [UIImage imageWithContentsOfFile:fixture.path];
            SPTImageLoaderImplementation *loader = [SPTImageLoaderImplementation new];
            [loader dispatchSuccessCallbackWithImage:image forURL:[NSURL URLWithString:[@"spotify:image:" stringByAppendingString:imageID]] startTime:nil context:nil];
            iv.image = loader.delivered;
            HARNESS_CHECK(iv.image == image && !SGRedesignedUI());
        } else if ([mode isEqual:@"cancel-download"]) {
            boundary = mode;
            editionAvailable = YES;
            SGAlbumCoverEdit *edit = [SGAlbumCoverEdit beginForAlbum:uri];
            __block NSError *result = nil;
            [edit selectEdition:@{@"storefront":@"gb", @"id":@"123", @"artwork":@"https://fixture.invalid/{w}x{h}.png"}
                done:^(NSError *error) { result = error; }];
            [edit cancel];
            HARNESS_CHECK(downloadCancelled && result.code == NSUserCancelledError && !SGAlbumCoverChoice(uri, nil));
        } else if ([mode isEqual:@"edition-art"]) {
            boundary = mode;
            editionAvailable = YES;
            pick();
        } else if ([mode isEqual:@"invalid-still"]) {
            boundary = @"bad-jpeg";
            chooseMedia(NO);
        } else if ([mode isEqual:@"lists"] || [mode isEqual:@"lists-all"]) return UIApplicationMain(argc, argv, nil, NSStringFromClass(OverlayApp.class));
        else if ([mode isEqual:@"race"]) race();
        else if ([mode isEqual:@"lease"]) leaseTest();
        else if ([@[@"cancel", @"replace", @"clear"] containsObject:mode]) stale(mode);
        else if ([mode isEqual:@"invalid"]) chooseMedia(NO);
        else {
            boundary = argc == 5 ? @(argv[4]) : nil;
            if ([mode isEqual:@"remove"]) HARNESS_CHECK(SGAlbumCoverRemoveAll(nil));
            else chooseMedia(YES);
        }
    }
    return 0;
}
