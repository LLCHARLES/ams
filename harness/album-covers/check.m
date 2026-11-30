#import "../harness-wait.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/AnimatedArtwork/SGCoverMedia.h"
#import "Shared/AnimatedArtwork/SGMotionTicket.h"
#import <AVFoundation/AVFoundation.h>
#import <signal.h>
#import <unistd.h>

static NSString *const uri = @"spotify:album:0000000000000000000001";
static NSURL *home, *fixture;
static NSString *boundary;
static dispatch_semaphore_t encoded;
static BOOL hold, editionAvailable;
static void interruptAt(NSString *stage) {
    if ([boundary isEqual:stage]) kill(getpid(), SIGKILL);
}
NSURL *SGDataRoot(NSSearchPathDirectory dir) { HARNESS_CHECK(dir == NSApplicationSupportDirectory); return home; }
CGFloat SGMotionPixels(void) { return 64; }
BOOL SGMotionValidEdition(id store, id identifier) { return [store isEqual:@"gb"] && [identifier isEqual:@"123"]; }
SGMotionTicket *SGMotionExactEdition(NSString *store, NSString *identifier, CGFloat pixels, void (^done)(NSURL *)) {
    HARNESS_CHECK(SGMotionValidEdition(store, identifier));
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
    [[SGAlbumCoverEdit beginForAlbum:uri] selectEdition:@{@"storefront":@"gb", @"id":@"123"} done:^(NSError *error) {
        if (error) HARNESS_FAIL(@"edition: %@", error);
        finished = YES;
    }];
    waitFor(^BOOL { return finished; });
}
static void leaseTest(void) {
    NSURL *oldPath, *cropPath;
    @autoreleasepool {
        chooseMedia(YES);
        NSURL *old = resolve(YES);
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
    }
    waitFor(^BOOL { return ![NSFileManager.defaultManager fileExistsAtPath:oldPath.path] &&
                           ![NSFileManager.defaultManager fileExistsAtPath:cropPath.path]; });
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
            __block BOOL measured = NO;
            SGAlbumCoverUsage(^(NSUInteger count, uint64_t bytes, NSError *error) {
                HARNESS_CHECK(!error && count == 1 && bytes == fileSize.unsignedLongLongValue);
                measured = YES;
            });
            waitFor(^BOOL { return measured; });
        } else if ([mode isEqual:@"recover"]) {
            BOOL selected = argc == 5;
            NSURL *file = resolve(selected);
            if (selected) HARNESS_CHECK([file.lastPathComponent isEqual:@(argv[4])] && SGCoverPlayable(file));
        } else if ([mode isEqual:@"broken"]) {
            NSError *error = nil;
            HARNESS_CHECK(!SGAlbumCoverRemoveAll(&error) && error);
            HARNESS_CHECK(resolve(YES) == nil);
        } else if ([mode isEqual:@"lease"]) leaseTest();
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
