#import "SGAlbumCovers.h"
#import "SGCoverMedia.h"
#import "SGMotionCatalog.h"
#import "SGMotionClip.h"
#import "SGMotionTicket.h"
#import "Core/SGDataRoot.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#import <sys/stat.h>
#import <unistd.h>

static NSURL *root, *manifest;
static NSDictionary *choices;
static NSMutableDictionary<NSString *, SGAlbumCoverEdit *> *edits;
static NSMapTable<NSString *, NSURL *> *leases;
static char leaseKey;
static NSString *const masterSuffix = @".mp4";
static NSArray *suffixes(void) { return @[@".mp4", @".square.mp4", @".tall.mp4", @".square.mp4.partial", @".tall.mp4.partial"]; }
static BOOL movieExtension(NSString *extension) {
    return extension.length && [[UTType typeWithFilenameExtension:extension] conformsToType:UTTypeMovie];
}
static NSError *failure(NSInteger code) { return [NSError errorWithDomain:NSCocoaErrorDomain code:code userInfo:nil]; }
static BOOL fail(NSError **error, NSError *reason) { if (error) *error = reason; return NO; }
static NSError *posix(void) { return [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil]; }
static BOOL uuid(id text) {
    return [text isKindOfClass:NSString.class] && [[[[NSUUID alloc] initWithUUIDString:text] UUIDString] isEqual:text];
}
static NSURL *part(NSString *rev, NSString *suffix) { return [root URLByAppendingPathComponent:[rev stringByAppendingString:suffix]]; }
static BOOL regular(NSURL *url, struct stat *st) {
    return lstat(url.fileSystemRepresentation, st) == 0 && S_ISREG(st->st_mode);
}
static void unlinkRegular(NSURL *url) {
    struct stat st;
    if (regular(url, &st) && unlink(url.fileSystemRepresentation)) NSLog(@"[Retrine] cover cleanup: %@", posix());
}
static BOOL validRecord(id entry) {
    if (![entry isKindOfClass:NSDictionary.class]) return NO;
    if ([entry[@"kind"] isEqual:@"photo"]) return [entry count] == 2 && uuid(entry[@"revision"]);
    return [entry count] == 3 && [entry[@"kind"] isEqual:@"edition"] && SGMotionValidEdition(entry[@"storefront"], entry[@"id"]);
}

static BOOL load(NSError **error) {
    if (choices) return YES;
    NSFileManager *fm = NSFileManager.defaultManager;
    root = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"Covers" isDirectory:YES];
    if (!root) return fail(error, failure(NSFileReadUnknownError));
    if (![fm createDirectoryAtURL:root withIntermediateDirectories:YES attributes:nil error:error]) return NO;
    struct stat st;
    if (lstat(root.fileSystemRepresentation, &st) || !S_ISDIR(st.st_mode)) return fail(error, failure(NSFileReadInvalidFileNameError));
    if (![root setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:error]) return NO;
    NSArray *files = [fm contentsOfDirectoryAtURL:root includingPropertiesForKeys:nil options:0 error:error];
    if (!files) return NO;
    manifest = [root URLByAppendingPathComponent:@"choices.plist"];
    NSDictionary *snapshot = @{};
    if (!lstat(manifest.fileSystemRepresentation, &st)) {
        if (!S_ISREG(st.st_mode)) return fail(error, failure(NSFileReadCorruptFileError));
        snapshot = [NSDictionary dictionaryWithContentsOfURL:manifest error:error];
        if (!snapshot) return NO;
    } else if (errno != ENOENT) return fail(error, posix());
    NSMutableSet *live = [NSMutableSet set];
    for (NSString *key in snapshot) {
        NSDictionary *row = snapshot[key];
        if (!SGSpotifyValidURI(key, @"album") || !validRecord(row)) return fail(error, failure(NSFileReadCorruptFileError));
        if (row[@"revision"]) [live addObject:row[@"revision"]];
    }
    for (NSURL *url in files) {
        NSString *name = url.lastPathComponent;
        NSArray *parts = [name componentsSeparatedByString:@"."];
        NSString *revision = parts.firstObject;
        if ([name isEqual:@"choices.pending"]) unlinkRegular(url);
        if (!uuid(revision) || parts.count < 2) continue;
        NSString *suffix = [name substringFromIndex:revision.length];
        BOOL input = [suffix isEqual:@".input"] || (parts.count == 3 && [parts[1] isEqual:@"input"] && movieExtension(parts[2]));
        if (input || ([suffixes() containsObject:suffix] && (![live containsObject:revision] || [suffix hasSuffix:@".partial"])))
            unlinkRegular(url);
    }
    choices = snapshot;
    leases = [NSMapTable strongToWeakObjectsMapTable];
    return YES;
}

__attribute__((constructor)) static void recoverCovers(void) {
    dispatch_async(dispatch_get_main_queue(), ^{ NSError *error; if (!load(&error)) NSLog(@"[Retrine] cover recovery: %@", error); });
}

static void retire(NSString *revision) {
    if (!revision || [leases objectForKey:revision]) return;
    for (NSDictionary *row in choices.allValues) if ([row[@"revision"] isEqual:revision]) return;
    for (NSString *suffix in suffixes()) unlinkRegular(part(revision, suffix));
}
@interface SGCoverLease : NSObject
@property (copy) NSString *revision;
@end
@implementation SGCoverLease
- (void)dealloc {
    NSString *rev = _revision;
    dispatch_async(dispatch_get_main_queue(), ^{ retire(rev); });
}
@end

static BOOL commit(NSDictionary *next, NSArray *changed, NSError **error) {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:next format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    NSURL *pending = [root URLByAppendingPathComponent:@"choices.pending"];
    if (!data) return NO;
    NSError *writeError = nil;
    if (![data writeToURL:pending options:NSDataWritingWithoutOverwriting error:&writeError]) {
        if (![writeError.domain isEqual:NSCocoaErrorDomain] || writeError.code != NSFileWriteFileExistsError) unlinkRegular(pending);
        return fail(error, writeError);
    }
    if (rename(pending.fileSystemRepresentation, manifest.fileSystemRepresentation)) {
        NSError *reason = posix(); unlinkRegular(pending); return fail(error, reason);
    }
    NSDictionary *previous = choices;
    choices = [next copy];
    for (NSString *key in changed) retire(previous[key][@"revision"]);
    for (NSString *key in changed) [NSNotificationCenter.defaultCenter postNotificationName:SGAlbumCoverChanged object:key];
    return YES;
}

NSDictionary *SGAlbumCoverChoice(NSString *uri, NSError **error) {
    return SGSpotifyValidURI(uri, @"album") && load(error) ? choices[uri] : nil;
}
SGMotionTicket *SGAlbumCoverResolve(NSString *uri, CGFloat pixels, void (^done)(NSURL *)) {
    NSError *error = nil;
    NSDictionary *row = SGAlbumCoverChoice(uri, &error);
    if (!row && !error) return nil;
    if ([row[@"kind"] isEqual:@"edition"]) return SGMotionExactEdition(row[@"storefront"], row[@"id"], pixels, done);
    NSString *rev = row[@"revision"];
    NSURL *file = rev ? [leases objectForKey:rev] : nil;
    if (rev && !file) {
        NSURL *url = part(rev, masterSuffix);
        struct stat st;
        if (regular(url, &st)) {
            SGCoverLease *lease = [SGCoverLease new]; lease.revision = rev;
            objc_setAssociatedObject(url, &leaseKey, lease, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [leases setObject:url forKey:rev];
            file = url;
        }
    }
    SGMotionTicket *ticket = [SGMotionTicket new];
    dispatch_async(dispatch_get_main_queue(), ^{ if (!ticket.cancelled) done(file); });
    return ticket;
}
NSURL *SGAlbumCoverCropURL(NSURL *master, CGFloat ratio) {
    SGCoverLease *lease = objc_getAssociatedObject(master, &leaseKey);
    if (!lease) return nil;
    NSURL *url = part(lease.revision, ratio == 1 ? @".square.mp4" : @".tall.mp4");
    objc_setAssociatedObject(url, &leaseKey, master, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return url;
}
void SGAlbumCoverMakeCrop(NSURL *master, NSURL *crop, CGFloat ratio, void (^done)(NSURL *)) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("app.retrine.cover.crop", DISPATCH_QUEUE_SERIAL); });
    dispatch_async(queue, ^{
        struct stat st;
        done(regular(crop, &st) || SGMotionClipShape(master, ratio, crop) ? crop : nil);
    });
}

BOOL SGAlbumCoverRemove(NSString *uri, NSError **error) {
    if (!SGSpotifyValidURI(uri, @"album")) return fail(error, failure(NSFileReadInvalidFileNameError));
    [edits[uri] cancel];
    if (!load(error)) return NO;
    if (!choices[uri]) return YES;
    NSMutableDictionary *next = choices.mutableCopy;
    [next removeObjectForKey:uri];
    return commit(next, @[uri], error);
}
BOOL SGAlbumCoverRemoveAll(NSError **error) {
    for (SGAlbumCoverEdit *edit in edits.allValues) [edit cancel];
    return load(error) && (!choices.count || commit(@{}, choices.allKeys, error));
}
void SGAlbumCoverUsage(void (^done)(NSUInteger, uint64_t, NSError *)) {
    NSError *error;
    if (!load(&error)) { done(0, 0, error); return; }
    NSDictionary *snapshot = choices;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        uint64_t bytes = 0;
        NSError *problem = nil;
        for (NSDictionary *row in snapshot.allValues) {
            NSString *rev = row[@"revision"];
            if (!rev) continue;
            for (NSString *suffix in @[masterSuffix, @".square.mp4", @".tall.mp4"]) {
                struct stat st;
                if (lstat(part(rev, suffix).fileSystemRepresentation, &st)) {
                    if (errno == ENOENT && ![suffix isEqual:masterSuffix]) continue;
                    problem = posix(); break;
                }
                if (!S_ISREG(st.st_mode)) { problem = failure(NSFileReadCorruptFileError); break; }
                bytes += st.st_size;
            }
            if (problem) break;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(snapshot.count, bytes, problem); });
    });
}

@implementation SGAlbumCoverEdit {
    NSString *_uri;
    SGMotionTicket *_ticket;
    NSProgress *_provider;
    void (^_completion)(NSError *);
}
+ (instancetype)beginForAlbum:(NSString *)uri {
    if (!SGSpotifyValidURI(uri, @"album")) return nil;
    if (!edits) edits = [NSMutableDictionary dictionary];
    [edits[uri] cancel];
    SGAlbumCoverEdit *edit = [self new];
    edit->_uri = uri.copy;
    edit->_progress = [NSProgress progressWithTotalUnitCount:100];
    edits[uri] = edit;
    return edit;
}
- (void)cancel {
    [_progress cancel]; [_provider cancel]; [_ticket cancel];
    if (edits[_uri] == self) [edits removeObjectForKey:_uri];
    if (_completion) [self finish:nil error:failure(NSUserCancelledError)];
}
- (void)finish:(NSDictionary *)row error:(NSError *)error {
    void (^done)(NSError *) = _completion;
    _completion = nil; _ticket = nil; _provider = nil;
    if (!done) return;
    if (edits[_uri] != self || _progress.cancelled) error = failure(NSUserCancelledError);
    if (edits[_uri] == self) [edits removeObjectForKey:_uri];
    if (!error && load(&error)) {
        NSMutableDictionary *next = choices.mutableCopy;
        next[_uri] = row;
        if (commit(next, @[_uri], &error)) _progress.completedUnitCount = 100;
    }
    done(error);
}
- (BOOL)start:(void (^)(NSError *))done {
    _completion = [done copy];
    NSError *error = nil;
    if (edits[_uri] == self && !_progress.cancelled && load(&error)) return YES;
    [self finish:nil error:error ?: failure(NSUserCancelledError)];
    return NO;
}
- (void)selectEdition:(NSDictionary *)row done:(void (^)(NSError *))done {
    if (![self start:done]) return;
    NSString *store = [row[@"storefront"] copy], *identifier = [row[@"id"] copy];
    if (!SGMotionValidEdition(store, identifier)) { [self finish:nil error:failure(NSFileReadCorruptFileError)]; return; }
    _ticket = SGMotionExactEdition(store, identifier, SGMotionPixels(), ^(NSURL *file) {
        if (!file) {
            [self finish:nil error:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorResourceUnavailable userInfo:nil]];
            return;
        }
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            BOOL ok = SGCoverPlayable(file);
            dispatch_async(dispatch_get_main_queue(), ^{
                [self finish:@{@"kind":@"edition", @"storefront":store, @"id":identifier} error:ok ? nil : failure(NSFileReadCorruptFileError)];
            });
        });
    });
}
- (void)importProvider:(NSItemProvider *)provider typeIdentifier:(NSString *)type done:(void (^)(NSError *))done {
    if (![self start:done]) return;
    UTType *ut = [UTType typeWithIdentifier:type];
    BOOL image = [ut conformsToType:UTTypeImage];
    if (!image && ![ut conformsToType:UTTypeMovie]) { [self finish:nil error:failure(NSFeatureUnsupportedError)]; return; }
    NSString *rev = NSUUID.UUID.UUIDString;
    NSURL *output = part(rev, masterSuffix);
    CGFloat pixels = SGMotionPixels();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSProgress *loading = [provider loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url, NSError *providerError) {
            NSError *reason = providerError;
            struct stat st;
            BOOL readable = !reason && url.isFileURL && !self.progress.cancelled && regular(url, &st);
            NSURL *alias = nil;
            if (readable && !image && !movieExtension(url.pathExtension)) {
                // AVURLAsset uses the suffix to pick a demuxer. A link costs no source bytes.
                NSString *ext = ut.preferredFilenameExtension;
                NSURL *named = part(rev, [@".input." stringByAppendingString:movieExtension(ext) ? ext : @"mov"]);
                if (!link(url.fileSystemRepresentation, named.fileSystemRepresentation)) alias = named;
            }
            BOOL ok = readable && SGCoverEncode(alias ?: url, ut, output, pixels, self.progress, &reason);
            if (alias) unlinkRegular(alias);
            dispatch_async(dispatch_get_main_queue(), ^{
                [self finish:@{@"kind":@"photo", @"revision":rev} error:ok ? nil : reason ?: failure(NSFileReadCorruptFileError)];
                retire(rev);
            });
        }];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.progress.cancelled) [loading cancel];
            else if (self->_completion) self->_provider = loading;
        });
    });
}
@end
