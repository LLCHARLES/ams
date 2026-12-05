#import "SGLosslessStore.h"
#import "SGLosslessFileGeneration.h"
#import <AudioToolbox/AudioToolbox.h>
#import <fcntl.h>
#import <stdatomic.h>
#import <unistd.h>

static NSString *const kIndex = @".index.plist";   // track URI -> file name

static BOOL sg_created;
static NSString *directoryPath(void) {
    static NSString *directory;
    if (!directory) {
        NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        directory = [documents stringByAppendingPathComponent:@"Lossless"];
    }
    return directory;
}

NSString *SGLosslessStoreDirectory(void) {
    NSString *path = directoryPath();
    if (!sg_created) sg_created = [NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:NULL];
    return path;
}

static dispatch_source_t sg_watch;
static BOOL sg_parent;
static _Atomic uint64_t sg_revision;
uint64_t SGLosslessStoreRevision(void) { return atomic_load(&sg_revision); }

BOOL SGLosslessStoreObserve(dispatch_queue_t queue, dispatch_block_t changed) {
    NSString *path = SGLosslessStoreDirectory();
    BOOL parent = !sg_created;
    if (sg_watch && sg_parent == parent) return YES;
    if (sg_watch) { dispatch_source_cancel(sg_watch); sg_watch = nil; }
    NSString *watched = parent ? path.stringByDeletingLastPathComponent : path;
    int fd = open(watched.fileSystemRepresentation, O_EVTONLY | O_DIRECTORY);
    if (fd < 0 && !parent) {
        sg_created = NO;
        parent = YES;
        fd = open(path.stringByDeletingLastPathComponent.fileSystemRepresentation, O_EVTONLY | O_DIRECTORY);
    }
    if (fd < 0) return NO;
    sg_parent = parent;
    dispatch_source_t watch = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE, fd,
        DISPATCH_VNODE_WRITE | DISPATCH_VNODE_RENAME | DISPATCH_VNODE_DELETE | DISPATCH_VNODE_REVOKE, queue);
    sg_watch = watch;
    dispatch_source_set_cancel_handler(watch, ^{ close(fd); });
    dispatch_source_set_event_handler(watch, ^{
        if (sg_watch != watch) return;
        if (parent || dispatch_source_get_data(watch) & (DISPATCH_VNODE_RENAME | DISPATCH_VNODE_DELETE | DISPATCH_VNODE_REVOKE)) {
            dispatch_source_cancel(watch);
            sg_watch = nil;
            sg_created = NO;
            SGLosslessStoreObserve(queue, changed);
        }
        atomic_fetch_add(&sg_revision, 1);
        dispatch_async(dispatch_get_main_queue(), changed);
    });
    dispatch_resume(watch);
    return YES;
}

static NSString *indexPath(void) {
    return [directoryPath() stringByAppendingPathComponent:kIndex];
}

static NSString *folded(NSString *text) {
    return [[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]
        stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSWidthInsensitiveSearch locale:nil];
}

// A file's title tag and length, read once per file and kept by name and modification date. Lossless.x
// looks things up on one serial queue, which is all that touches the cache.
static NSDictionary *tags(NSString *path) {
    static NSMutableDictionary<NSString *, NSDictionary *> *cache;
    if (!cache) cache = [NSMutableDictionary dictionary];
    NSArray *generation = SGLosslessFileGeneration(path);
    if (!generation) { [cache removeObjectForKey:path]; return nil; }
    NSDictionary *entry = cache[path];
    if ([entry[@"generation"] isEqual:generation]) return entry[@"tags"];
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    AudioFileID file;
    if (AudioFileOpenURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], kAudioFileReadPermission, 0, &file) == noErr) {
        CFDictionaryRef info = NULL;
        UInt32 size = sizeof info;
        if (AudioFileGetProperty(file, kAudioFilePropertyInfoDictionary, &size, &info) == noErr && info) {
            NSDictionary *read = CFBridgingRelease(info);
            if (read[@kAFInfoDictionary_Title]) found[@"title"] = read[@kAFInfoDictionary_Title];
            if (read[@kAFInfoDictionary_ApproximateDurationInSeconds]) found[@"duration"] = @([read[@kAFInfoDictionary_ApproximateDurationInSeconds] doubleValue]);
        }
        AudioFileClose(file);
    }
    if (!entry && cache.count >= 256) [cache removeObjectForKey:cache.keyEnumerator.nextObject];
    cache[path] = @{@"generation":generation, @"tags":found};
    return found;
}

static NSString *find(NSString *uri, NSString *title, double duration) {
    NSString *directory = directoryPath();
    NSDictionary *index = [NSDictionary dictionaryWithContentsOfFile:indexPath()];
    NSString *known = index[uri];
    if (known) {
        NSString *path = [directory stringByAppendingPathComponent:known];
        if ([NSFileManager.defaultManager fileExistsAtPath:path]) return path;
    }
    if (!title.length) return nil;
    NSString *wanted = folded(title);
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:NULL]) {
        NSString *extension = name.pathExtension.lowercaseString;
        if (![@[@"flac", @"m4a", @"caf"] containsObject:extension]) continue;
        NSString *path = [directory stringByAppendingPathComponent:name];
        NSDictionary *tag = tags(path);
        NSString *fileTitle = tag[@"title"];
        BOOL titled = fileTitle ? [folded(fileTitle) isEqualToString:wanted]
                                : [folded(name.stringByDeletingPathExtension) containsString:wanted];
        if (titled && (duration < 0 || fabs([tag[@"duration"] doubleValue] - duration) <= 2)) return path;
    }
    return nil;
}

NSString *SGLosslessStoreFile(NSString *uri, NSString *title, double duration) {
    return duration > 0 ? find(uri, title, duration) : find(uri, @"", 0);
}

BOOL SGLosslessStoreHas(NSString *uri, NSString *title) {
    return find(uri, title, -1) != nil;
}

BOOL SGLosslessStoreRemember(NSString *uri, NSString *path) {
    NSMutableDictionary *index = [NSMutableDictionary dictionaryWithContentsOfFile:indexPath()] ?: [NSMutableDictionary dictionary];
    if ([index[uri] isEqualToString:path.lastPathComponent]) return YES;
    index[uri] = path.lastPathComponent;
    return [index writeToFile:indexPath() atomically:YES];
}
