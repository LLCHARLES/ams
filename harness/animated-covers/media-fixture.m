#import "../harness-fail.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/AnimatedArtwork/SGMotionCatalog.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import <CommonCrypto/CommonDigest.h>

NSString *const fixtureDigest = @"0123456789abcdef01234567";
NSURL *fixtureAddress(BOOL moving) {
    return [NSURL URLWithString:moving ? @"https://fixture.invalid/track" : @"https://fixture.invalid/audio"];
}

NSURL *SGDataRoot(NSSearchPathDirectory directory) {
    static NSURL *base;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        base = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
        NSURL *covers = [base URLByAppendingPathComponent:@"Covers"];
        NSURL *motion = [base URLByAppendingPathComponent:@"Motion"];
        for (NSURL *dir in @[covers,motion]) HARNESS_CHECK([fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil]);
        NSString *rev = NSUUID.UUID.UUIDString;
        NSURL *movie = [NSBundle.mainBundle URLForResource:@"cover" withExtension:@"mp4"];
        HARNESS_CHECK([fm copyItemAtURL:movie toURL:[covers URLByAppendingPathComponent:[rev stringByAppendingString:@".mp4"]] error:nil]);
        HARNESS_CHECK([fm copyItemAtURL:[NSBundle.mainBundle URLForResource:@"poster" withExtension:@"jpg"]
                                 toURL:[covers URLByAppendingPathComponent:[rev stringByAppendingString:@".still.jpg"]] error:nil]);
        NSDictionary *record = @{@"kind":@"photo", @"revision":rev, @"spotifyImages":@[fixtureDigest]};
        HARNESS_CHECK([@{@"spotify:album:0000000000000000000001":record} writeToURL:[covers URLByAppendingPathComponent:@"choices.plist"] error:nil]);
        for (NSString *resource in @[@"cover",@"audio",@"damaged"]) {
            NSURL *address = [resource isEqual:@"damaged"] ? [NSURL URLWithString:@"https://fixture.invalid/damaged"] : fixtureAddress([resource isEqual:@"cover"]);
            NSData *key = [address.absoluteString dataUsingEncoding:NSUTF8StringEncoding];
            unsigned char digest[CC_SHA1_DIGEST_LENGTH];
            CC_SHA1(key.bytes, (CC_LONG)key.length, digest);
            NSMutableString *name = [NSMutableString string];
            for (NSUInteger i = 0; i < sizeof digest; ++i) [name appendFormat:@"%02x", digest[i]];
            NSURL *source = [NSBundle.mainBundle URLForResource:resource withExtension:@"mp4"];
            HARNESS_CHECK([fm copyItemAtURL:source toURL:[motion URLByAppendingPathComponent:[name stringByAppendingString:@".mp4"]] error:nil]);
        }
    });
    return base;
}

@interface SPTImageLoaderImplementation : NSObject
@property(nonatomic, weak) id delegate;
- (void)dispatchSuccessCallbackWithImage:(UIImage *)original forURL:(NSURL *)url startTime:(id)start context:(id)context;
@end
@implementation SPTImageLoaderImplementation
- (void)dispatchSuccessCallbackWithImage:(UIImage *)original forURL:(NSURL *)url startTime:(id)start context:(id)context {}
@end
void SGFixtureTag(UIImage *image, NSString *key) {
    [[SPTImageLoaderImplementation new] dispatchSuccessCallbackWithImage:image
        forURL:[NSURL URLWithString:[@"spotify:image:ab67616d0000b273" stringByAppendingString:key]] startTime:nil context:nil];
}

NSURL *SGMotionCachedAlbumAddress(NSString *uri, NSDictionary *edition, CGFloat pixels) {
    if ([uri hasSuffix:@"4"]) return [NSURL URLWithString:@"https://fixture.invalid/damaged"];
    if ([uri hasSuffix:@"3"]) return [NSURL URLWithString:@"https://fixture.invalid/evicted"];
    return [uri hasSuffix:@"2"] ? fixtureAddress(NO) : nil;
}
BOOL SGMotionValidEdition(id store, id identifier) { return NO; }
SGMotionTicket *SGMotionExactEdition(NSString *store, NSString *identifier, CGFloat pixels, void (^done)(NSURL *)) {
    HARNESS_FAIL(@"active edition lookup");
}
dispatch_block_t SGSpotifyMetadataRequestAllowConstrained(NSString *path, NSData *body, BOOL allow, SGSpotifyMetadataReply done) {
    HARNESS_FAIL(@"unexpected metadata lookup");
}
@implementation NSURLSession (CoverCacheOnly)
- (NSURLSessionDataTask *)fixtureCoverTask:(NSURLRequest *)request { HARNESS_FAIL(@"unexpected download"); }
@end
