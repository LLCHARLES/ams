#import <UIKit/UIKit.h>

@interface SGCardPaint : NSObject
- (void)restore;
@end

void SGStripPlayerSurface(UIView *view, SGCardPaint *original);
