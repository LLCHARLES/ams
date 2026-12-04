#import <UIKit/UIKit.h>
#import "../harness-fail.h"

BOOL SGRedesignedUI(void) { return YES; }
void SGRequireClasses(NSArray *classes) {}

@interface HarnessNowPlaying_ScrollAPI : UIView
@end
@implementation HarnessNowPlaying_ScrollAPI
@end

@interface _TtC12Element_List18CollectionViewCell : UICollectionViewCell
@property UIUserInterfaceIdiom idiom;
@property (copy) void (^onReuse)(void);
@end
@implementation _TtC12Element_List18CollectionViewCell
- (UITraitCollection *)traitCollection {
    return [UITraitCollection traitCollectionWithUserInterfaceIdiom:self.idiom];
}
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)input {
    UICollectionViewLayoutAttributes *result = [input copy];
    result.size = CGSizeMake(48, 32);
    return result;
}
- (void)prepareForReuse {
    if (self.onReuse) self.onReuse();
    [super prepareForReuse];
}
@end

static void styleCell(_TtC12Element_List18CollectionViewCell *cell, UIUserInterfaceIdiom idiom) {
    cell.idiom = idiom;
    cell.clipsToBounds = NO;
    cell.contentView.userInteractionEnabled = NO;
    cell.backgroundColor = UIColor.magentaColor;
}

static _TtC12Element_List18CollectionViewCell *newCell(UIView *host, UIUserInterfaceIdiom idiom) {
    _TtC12Element_List18CollectionViewCell *cell = [[_TtC12Element_List18CollectionViewCell alloc] initWithFrame:host.bounds];
    styleCell(cell, idiom);
    [host addSubview:cell];
    return cell;
}

static UIView *installContent(UICollectionViewCell *cell, BOOL card, UIButton *button) {
    UIView *content = [(card ? [HarnessNowPlaying_ScrollAPI alloc] : [UIView alloc]) initWithFrame:CGRectInset(cell.bounds, 4, 4)];
    content.backgroundColor = UIColor.magentaColor;
    [cell insertSubview:content atIndex:0];
    button.frame = content.bounds;
    [content addSubview:button];
    return content;
}

static UIView *configure(UICollectionViewCell *cell, UIView *old, BOOL card, UIButton *button) {
    [old removeFromSuperview];
    UIView *content = installContent(cell, card, button);
    [cell setNeedsLayout];
    [cell layoutIfNeeded];
    return content;
}

static void checkCell(UIView *host, UICollectionViewCell *cell, UIButton *button, BOOL visible, BOOL interactive, BOOL accessible) {
    size_t w = host.bounds.size.width, h = host.bounds.size.height;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w * 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    HARNESS_CHECK(ctx);
    [host.layer renderInContext:ctx];
    const uint8_t *pixels = CGBitmapContextGetData(ctx);
    NSUInteger bright = 0;
    for (size_t i = 0; i < w * h; i++, pixels += 4) {
        if (pixels[0] > 200 && pixels[2] > 200 && pixels[1] < 32) bright++;
    }
    CGContextRelease(ctx);
    if (bright != (visible ? w * h : 0)) HARNESS_FAIL(@"expected %@ cell, saw %lu magenta pixels", visible ? @"visible" : @"masked", (unsigned long)bright);
    UIView *hit = [host hitTest:CGPointMake(w / 2, h / 2) withEvent:nil];
    HARNESS_CHECK(interactive ? hit == button : ![hit isDescendantOfView:cell]);
    __block BOOL fired = NO;
    UIAction *action = [UIAction actionWithHandler:^(UIAction *a) { fired = YES; }];
    [button addAction:action forControlEvents:UIControlEventTouchUpInside];
    if ([hit isKindOfClass:UIControl.class]) [(UIControl *)hit sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(fired == interactive);
    [button removeAction:action forControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(button.isAccessibilityElement && cell.accessibilityElementsHidden == !accessible);
}

@interface CachedCardSource : NSObject <UICollectionViewDataSource>
@property (nonatomic, strong) UIButton *button;
@end
@implementation CachedCardSource
- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section { return 1; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    _TtC12Element_List18CollectionViewCell *cell = [view dequeueReusableCellWithReuseIdentifier:@"card" forIndexPath:path];
    if (!self.button) {
        self.button = [UIButton buttonWithType:UIButtonTypeCustom];
        self.button.isAccessibilityElement = YES;
        self.button.accessibilityLabel = @"Cached card action";
        styleCell(cell, UIUserInterfaceIdiomPad);
        installContent(cell, YES, self.button);
    }
    return cell;
}
@end

static void checkCachedReload(void) {
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.itemSize = CGSizeMake(48, 32);
    layout.estimatedItemSize = CGSizeZero;
    UICollectionView *cv = [[UICollectionView alloc] initWithFrame:(CGRect){CGPointZero, layout.itemSize} collectionViewLayout:layout];
    CachedCardSource *source = [CachedCardSource new];
    [cv registerClass:_TtC12Element_List18CollectionViewCell.class forCellWithReuseIdentifier:@"card"];
    cv.dataSource = source;
    NSIndexPath *path = [NSIndexPath indexPathForItem:0 inSection:0];
    [cv layoutIfNeeded];
    [CATransaction flush];
    UICollectionViewCell *cell = [cv cellForItemAtIndexPath:path];
    HARNESS_CHECK(cell);
    UIView *content = cell.subviews.firstObject;
    CALayer *mask = cell.layer.mask;
    HARNESS_CHECK(mask);
    checkCell(cv, cell, source.button, NO, NO, NO);

    [cv reloadData];
    [cv layoutIfNeeded];
    [CATransaction flush];
    HARNESS_CHECK([cv cellForItemAtIndexPath:path] == cell && cell.subviews.firstObject == content);
    HARNESS_CHECK(CGSizeEqualToSize(cell.bounds.size, layout.itemSize));
    checkCell(cv, cell, source.button, NO, NO, NO);
    HARNESS_CHECK(cell.layer.mask && cell.layer.mask != mask);
}

int main(void) {
    @autoreleasepool {
        UIView *host = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 48, 32)];
        host.backgroundColor = UIColor.blackColor;
        _TtC12Element_List18CollectionViewCell *cell = newCell(host, UIUserInterfaceIdiomPad);
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.isAccessibilityElement = YES;
        button.accessibilityLabel = @"Card action";
        CALayer *original = [CALayer layer];
        original.frame = cell.bounds;
        original.backgroundColor = UIColor.whiteColor.CGColor;
        cell.layer.mask = original;
        UIView *content = configure(cell, nil, NO, button);
        checkCell(host, cell, button, YES, YES, YES);

        content = configure(cell, content, YES, button);
        UICollectionViewLayoutAttributes *input = [UICollectionViewLayoutAttributes layoutAttributesForCellWithIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
        input.size = CGSizeMake(20, 20);
        HARNESS_CHECK(CGSizeEqualToSize([cell preferredLayoutAttributesFittingAttributes:input].size, CGSizeMake(48, 32)));
        HARNESS_CHECK(!cell.clipsToBounds);
        CALayer *owned = cell.layer.mask;
        [cell setNeedsLayout];
        [cell layoutIfNeeded];
        HARNESS_CHECK(owned && owned != original && cell.layer.mask == owned);
        checkCell(host, cell, button, NO, NO, NO);

        __weak UICollectionViewCell *weakCell = cell;
        cell.onReuse = ^{
            HARNESS_CHECK(weakCell.layer.mask == original && weakCell.userInteractionEnabled && !weakCell.accessibilityElementsHidden);
        };
        [cell prepareForReuse];
        content = configure(cell, content, YES, button);
        checkCell(host, cell, button, NO, NO, NO);
        [cell prepareForReuse];
        content = configure(cell, content, NO, button);
        HARNESS_CHECK(cell.layer.mask == original);
        checkCell(host, cell, button, YES, YES, YES);

        content = configure(cell, content, YES, button);
        checkCell(host, cell, button, NO, NO, NO);
        content = configure(cell, content, NO, button);
        checkCell(host, cell, button, YES, YES, YES);

        cell.userInteractionEnabled = NO;
        cell.accessibilityElementsHidden = YES;
        content = configure(cell, content, YES, button);
        checkCell(host, cell, button, NO, NO, NO);
        content = configure(cell, content, NO, button);
        HARNESS_CHECK(cell.layer.mask == original);
        checkCell(host, cell, button, YES, NO, NO);

        content = configure(cell, content, YES, button);
        CALayer *replacement = [CALayer layer];
        replacement.frame = cell.bounds;
        replacement.backgroundColor = UIColor.whiteColor.CGColor;
        cell.layer.mask = replacement;
        cell.userInteractionEnabled = YES;
        cell.accessibilityElementsHidden = NO;
        content = configure(cell, content, NO, button);
        HARNESS_CHECK(cell.layer.mask == replacement);
        checkCell(host, cell, button, YES, YES, YES);

        [cell removeFromSuperview];
        _TtC12Element_List18CollectionViewCell *phone = newCell(host, UIUserInterfaceIdiomPhone);
        configure(phone, nil, YES, button);
        HARNESS_CHECK(!phone.layer.mask);
        checkCell(host, phone, button, YES, YES, YES);
        HARNESS_CHECK(CGSizeEqualToSize([phone preferredLayoutAttributesFittingAttributes:input].size, CGSizeMake(48, 0)));
        HARNESS_CHECK(phone.clipsToBounds);
        checkCachedReload();
        puts("PASS: card size, pixels, hit/action, accessibility, cached reuse, reconfiguration and mask ownership");
    }
    return 0;
}
