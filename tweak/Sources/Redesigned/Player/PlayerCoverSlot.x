#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "PlayerCoverSlot.h"

@interface SGStoredField : NSObject
+ (id)field:(NSString *)name on:(id)object ofClass:(Class)expected;
@end

@interface SGRCoverBranchMask : CALayer
@property (nonatomic, strong) CALayer *prior;
@end
@implementation SGRCoverBranchMask
@end

@interface SGRCoverSlotImage : UIImageView <SGAlbumCoverPresentation>
@property (nonatomic, weak) UIView *holder;
@property (nonatomic, weak) UIImageView *bitmap;
- (void)coverBranchesIn:(UIView *)slot departing:(UIView *)departing;
@end
@implementation SGRCoverSlotImage {
    NSMapTable<UIView *, SGRCoverBranchMask *> *_branches;
}
- (void)reveal:(UIView *)proxy {
    SGRCoverBranchMask *mask = [_branches objectForKey:proxy];
    if (mask && proxy.layer.mask == mask) proxy.layer.mask = mask.prior;
}
- (void)coverBranchesIn:(UIView *)slot departing:(UIView *)departing {
    if (!_branches) _branches = [NSMapTable weakToStrongObjectsMapTable];
    // A transparent crop must reveal the field, even while two native proxies overlap.
    // Masks preserve hit testing and never travel with the bitmap.
    for (UIView *proxy in slot.subviews) {
        if (SGRPlayerEncoreSlot(proxy, NULL) != slot) continue;
        if (proxy == departing) {
            [self reveal:proxy];
            [_branches removeObjectForKey:proxy];
        } else if (![_branches objectForKey:proxy]) {
            SGRCoverBranchMask *mask = [SGRCoverBranchMask layer];
            mask.prior = proxy.layer.mask;
            [_branches setObject:mask forKey:proxy];
            proxy.layer.mask = mask;
        }
    }
}
- (void)removeFromSuperview {
    for (UIView *proxy in _branches) [self reveal:proxy];
    [super removeFromSuperview];
}
@end

static char slotImageKey;
static Class encore;

// During replacement the outgoing holder can still be attached behind its successor.
static UIImageView *slotBitmap(UIView *slot, UIView *departing) {
    if (slot == departing) return nil;
    for (UIView *proxy in slot.subviews.reverseObjectEnumerator) {
        if (proxy == departing || SGRPlayerEncoreSlot(proxy, NULL) != slot) continue;
        for (UIView *holder in proxy.subviews.reverseObjectEnumerator) {
            if (holder == departing || ![holder isKindOfClass:encore]) continue;
            for (UIView *part in holder.subviews.reverseObjectEnumerator)
                if (part != departing && [part isKindOfClass:UIImageView.class]) return (UIImageView *)part;
            return nil;
        }
        return nil;
    }
    return nil;
}

UIImageView *SGRPlayerSlotBitmap(UIView *slot) { return slotBitmap(slot, nil); }

static void reconcile(UIView *slot, UIImageView *sender, UIView *departing) {
    if (!slot) return;
    UIImageView *current = slotBitmap(slot, departing);
    if (sender && sender != current) return;
    UIImageView *bitmap = sender ?: current;
    UIView *holder = bitmap.superview, *proxy = holder.superview;
    BOOL ordinary = NO;
    SGRPlayerEncoreSlot(proxy, &ordinary);
    for (UIView *child in bitmap.subviews) {
        if (child != departing && [child conformsToProtocol:@protocol(SGAlbumCoverPresentation)]) ordinary = NO;
    }
    UIImage *source = ordinary ? [SGStoredField field:@"image" on:holder ofClass:UIImage.class] : nil;
    CGSize size = source.size;
    BOOL show = size.width > 0 && size.height > 0 && size.width != size.height && !source.images.count;
    SGRCoverSlotImage *crop = objc_getAssociatedObject(slot, &slotImageKey);
    if (crop && (!show || crop.bitmap != bitmap || crop.holder != holder)) {
        [crop removeFromSuperview];
        objc_setAssociatedObject(slot, &slotImageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        crop = nil;
    }
    if (!show) return;
    if (!crop) {
        crop = [[SGRCoverSlotImage alloc] initWithFrame:slot.bounds];
        SGAlbumCoverMarkOwnedImageView(crop);
        crop.userInteractionEnabled = NO;
        crop.isAccessibilityElement = NO;
        crop.accessibilityElementsHidden = YES;
        crop.contentMode = UIViewContentModeScaleAspectFill;
        crop.clipsToBounds = YES;
        crop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        crop.bitmap = bitmap;
        crop.holder = holder;
        objc_setAssociatedObject(slot, &slotImageKey, crop, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [slot insertSubview:crop aboveSubview:proxy];
    }
    [crop coverBranchesIn:slot departing:departing];
    if (crop.image != source) crop.image = source;
}

void SGRPlayerRefreshCoverSlot(UIView *slot, UIView *departing) { reconcile(slot, nil, departing); }

void SGRPlayerCoverSourceDelivered(UIImageView *bitmap) {
    UIView *holder = bitmap.superview;
    if ([holder isKindOfClass:encore]) reconcile(SGRPlayerEncoreSlot(holder.superview, NULL), bitmap, nil);
}

%hook _TtCE15Encore_MediaKitO16EncoreFoundation6Encore9ImageView
- (void)willMoveToSuperview:(UIView *)parent {
    UIView *holder = (UIView *)self;
    if (parent != holder.superview) SGRPlayerRefreshCoverSlot(SGRPlayerEncoreSlot(holder.superview, NULL), holder);
    %orig;
}
- (void)didMoveToSuperview {
    %orig;
    SGRPlayerRefreshCoverSlot(SGRPlayerEncoreSlot(((UIView *)self).superview, NULL), nil);
}
- (void)setNeedsLayout {
    %orig;
    SGRPlayerRefreshCoverSlot(SGRPlayerEncoreSlot(((UIView *)self).superview, NULL), nil);
}
- (void)layoutSubviews {
    %orig;
    UIView *holder = (UIView *)self;
    if (SGRPlayerEncoreSlot(holder.superview, NULL)) {
        for (UIView *part in holder.subviews)
            if (!CGRectEqualToRect(part.frame, holder.bounds)) part.frame = holder.bounds;
    }
}
%end

static void imageMoved(UIImageView *image, UIView *departing) {
    UIView *parent = image.superview;
    UIImageView *bitmap = image;
    if ([parent isKindOfClass:UIImageView.class] && [image conformsToProtocol:@protocol(SGAlbumCoverPresentation)])
        bitmap = (UIImageView *)parent;
    UIView *holder = bitmap.superview;
    if ([holder isKindOfClass:encore])
        reconcile(SGRPlayerEncoreSlot(holder.superview, NULL), departing == bitmap ? nil : bitmap, departing);
}

%hook UIImageView
- (void)willMoveToSuperview:(UIView *)parent {
    if (parent != self.superview) imageMoved(self, self);
    %orig;
}
- (void)didMoveToSuperview {
    %orig;
    imageMoved(self, nil);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    encore = NSClassFromString(@"_TtCE15Encore_MediaKitO16EncoreFoundation6Encore9ImageView");
    %init;
}
