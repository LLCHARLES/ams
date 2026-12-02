#import <UIKit/UIKit.h>
#import "../harness-wait.h"
#if TARGET_OS_MACCATALYST
#import <AVFoundation/AVFoundation.h>
#else
#import <sys/stat.h>
#import <poll.h>
#import <fcntl.h>
#import <unistd.h>
#endif

unsigned CoverFixtureGreen(UIView *art) {
    [CATransaction flush];
    UIWindow *window = art.window;
    CGPoint point = [art convertPoint:CGPointMake(8,24) toView:window];
    uint8_t rgb[4] = {};
#if TARGET_OS_MACCATALYST
    AVPlayerLayer *video = nil;
    for (CALayer *layer in art.layer.sublayers) if ([layer isKindOfClass:AVPlayerLayer.class]) video = (id)layer;
    HARNESS_CHECK(video.readyForDisplay);
    // renderInContext omits the decoder surface. Draw its frame inside that same layer for the host capture.
    @autoreleasepool {
    AVAssetImageGenerator *reader = [AVAssetImageGenerator assetImageGeneratorWithAsset:video.player.currentItem.asset];
    CGImageRef sample = [reader copyCGImageAtTime:video.player.currentTime actualTime:NULL error:nil];
    HARNESS_CHECK(sample);
    CALayer *frame = [CALayer layer];
    frame.frame = video.bounds; frame.contents = (__bridge id)sample;
    [video addSublayer:frame];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(rgb,1,1,8,4,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    point = [art convertPoint:CGPointMake(8,24) toView:art.superview];
    CGContextTranslateCTM(ctx,-point.x,-point.y);
    [art.superview.layer renderInContext:ctx];
    CGContextRelease(ctx); CGColorSpaceRelease(space); CGImageRelease(sample);
    [frame removeFromSuperlayer];
    }
#else
    NSString *pipe = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    HARNESS_CHECK(!mkfifo(pipe.fileSystemRepresentation,0600));
    struct pollfd fd = {open(pipe.fileSystemRepresentation,O_RDWR|O_NONBLOCK),POLLIN,0};
    HARNESS_CHECK(fd.fd >= 0);
    CGFloat scale = window.screen.scale;
    NSLog(@"[harness] COVER_PIXEL %.0f %.0f %@",point.x*scale,point.y*scale,pipe);
    HARNESS_CHECK(poll(&fd,1,HarnessWaitSeconds*1000) > 0 && read(fd.fd,rgb,3) == 3);
    close(fd.fd); unlink(pipe.fileSystemRepresentation);
#endif
    if (rgb[1] < 32 || rgb[1] <= 3*rgb[0] || rgb[1] <= 3*rgb[2])
        HARNESS_FAIL(@"expected a moving green cover above its red poster, got %u %u %u",rgb[0],rgb[1],rgb[2]);
    return rgb[1];
}
