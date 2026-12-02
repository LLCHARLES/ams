#import <UIKit/UIKit.h>
#import "../harness-fail.h"

@interface _TtCE15Encore_MediaKitO16EncoreFoundation6Encore9ImageView : UIView {
@public UIImage *image;
    BOOL awaitingPreparedImage;
}
@end
@implementation _TtCE15Encore_MediaKitO16EncoreFoundation6Encore9ImageView
- (void)layoutSubviews {
    [super layoutSubviews];
    if (!image || awaitingPreparedImage) return;
    UIImageView *bitmap = (id)self.subviews.firstObject;
    bitmap.frame = self.bounds;
    CGFloat side = self.bounds.size.width, height = side * image.size.height / image.size.width;
    bitmap.image = [[[UIGraphicsImageRenderer alloc] initWithSize:self.bounds.size] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [image drawInRect:CGRectMake(0,(side-height)/2,side,height)];
    }];
}
@end

static UIImage *markedCover(void) {
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = 1;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(640,573) format:fmt] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.redColor setFill]; [ctx fillRect:CGRectMake(0,0,640,573)];
        [UIColor.greenColor setFill]; [ctx fillRect:CGRectMake(34,0,572,573)];
        [UIColor.blueColor setFill]; [ctx fillRect:CGRectMake(52,0,536,573)];
    }];
}

static UIImage *replacementCover(void) {
    UIImage *a = markedCover();
    return [[[UIGraphicsImageRenderer alloc] initWithSize:a.size] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [a drawAtPoint:CGPointZero];
        [UIColor.magentaColor setFill]; [ctx fillRect:CGRectMake(52,0,536,573)];
        CGContextClearRect(ctx.CGContext, CGRectMake(52,0,12,573));
    }];
}

static void checkCoverPixel(CALayer *scene, CGPoint point, int r, int g, int b, NSString *phase) {
    uint8_t rgba[4] = {};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(rgba,1,1,8,4,space,kCGBitmapByteOrder32Big|(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextTranslateCTM(ctx,-floor(point.x),-floor(point.y));
    [scene renderInContext:ctx];
    CGContextRelease(ctx);
    if (abs(rgba[0]-r) > 8 || abs(rgba[1]-g) > 8 || abs(rgba[2]-b) > 8)
        HARNESS_FAIL(@"%@ %@ expected %d,%d,%d; got %u,%u,%u",phase,NSStringFromCGPoint(point),r,g,b,rgba[0],rgba[1],rgba[2]);
}

static void checkCoverPixels(CALayer *scene, CGRect cover, NSString *phase) {
    CGFloat xs[] = {.018, .5, .982}, ys[] = {.5, .02, .5};
    for (int i = 0; i < 3; i++) {
        CGPoint point = CGPointMake(cover.origin.x + xs[i]*cover.size.width, cover.origin.y + ys[i]*cover.size.height);
        checkCoverPixel(scene, point, 0, i == 1 ? 0 : 255, i == 1 ? 255 : 0, phase);
    }
}
