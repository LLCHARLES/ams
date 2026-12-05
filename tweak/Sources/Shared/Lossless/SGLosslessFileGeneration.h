#import <Foundation/Foundation.h>
#import <sys/stat.h>

static inline NSArray<NSNumber *> *SGLosslessFileGeneration(NSString *path) {
    struct stat info;
    if (stat(path.fileSystemRepresentation, &info)) return nil;
    return @[@(info.st_ino), @(info.st_size), @(info.st_mtimespec.tv_sec), @(info.st_mtimespec.tv_nsec),
             @(info.st_ctimespec.tv_sec), @(info.st_ctimespec.tv_nsec)];
}
