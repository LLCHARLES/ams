// A zero-height card closes the list on iPhone but makes iPad realize a pile of cells during expand.
// On iPad keep Spotify's sizes and suppress the cells themselves; PlayerScroll.x owns the scroll range.
//
// Tree (trees/clean/player/01.txt:385, lyrics/01.txt:996-999): every card is an Element_List.CollectionViewCell
// whose first subview is an ElementContentView naming NowPlaying_ScrollAPI, then an ElementView, then
// the card's own root: CreatorBiographyCardLayout, song-dna-npv-card, Lyrics_CardElementImpl.CardView
// id=lyrics-card-view and so on (all ten player snapshots). The cells of lists inside a card
// (WatchFeed's) name WatchFeed_ComponentAPI instead, so they are left to their card.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Player.h"

@interface SGRCardSuppression : NSObject
@property (nonatomic, strong) CALayer *ownedMask, *priorMask;
@property (nonatomic) BOOL disabledInteraction, hidAccessibility;
@end
@implementation SGRCardSuppression
@end

static char suppressionKey;

static BOOL playerCard(UIView *content) {
    return SGClassNamed(object_getClass(content), @"NowPlaying_ScrollAPI");
}

static void restoreCell(UIView *cell, SGRCardSuppression *state) {
    if (!state) return;
    if (cell.layer.mask == state.ownedMask) cell.layer.mask = state.priorMask;
    if (state.disabledInteraction && !cell.userInteractionEnabled) cell.userInteractionEnabled = YES;
    if (state.hidAccessibility && cell.accessibilityElementsHidden) cell.accessibilityElementsHidden = NO;
    objc_setAssociatedObject(cell, &suppressionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

%hook _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionViewLayoutAttributes *result = %orig;
    UIView *cell = (UIView *)self;
    UIView *content = cell.subviews.firstObject;
    if (!playerCard(content)) return result;
    BOOL pad = cell.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPad;
    if (!pad) {
        result.size = CGSizeMake(result.size.width, 0);
        cell.clipsToBounds = YES;
    }

    static NSMutableSet<NSString *> *logged;
    if (!logged) logged = [NSMutableSet set];
    UIView *root = content.subviews.firstObject.subviews.firstObject;
    NSString *name = root ? NSStringFromClass(root.class) : @"nothing yet";
    if (![logged containsObject:name]) {
        [logged addObject:name];
        SGLog(@"redesign player: %@ card root %@ (%lu kinds so far)", pad ? @"masked" : @"collapsed", name, (unsigned long)logged.count);
    }
    return result;
}

- (void)layoutSubviews {
    %orig;
    UIView *cell = (UIView *)self;
    SGRCardSuppression *state = objc_getAssociatedObject(cell, &suppressionKey);
    if (cell.traitCollection.userInterfaceIdiom != UIUserInterfaceIdiomPad || !playerCard(cell.subviews.firstObject)) {
        restoreCell(cell, state);
        return;
    }
    if (!state) {
        state = [SGRCardSuppression new];
        state.ownedMask = [CALayer layer];
        objc_setAssociatedObject(cell, &suppressionKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (cell.layer.mask != state.ownedMask) {
        state.priorMask = cell.layer.mask;
        cell.layer.mask = state.ownedMask;
    }
    if (cell.userInteractionEnabled) {
        state.disabledInteraction = YES;
        cell.userInteractionEnabled = NO;
    }
    if (!cell.accessibilityElementsHidden) {
        state.hidAccessibility = YES;
        cell.accessibilityElementsHidden = YES;
    }
}

- (void)prepareForReuse {
    UIView *cell = (UIView *)self;
    SGRCardSuppression *state = objc_getAssociatedObject(cell, &suppressionKey);
    restoreCell(cell, state);
    %orig;
    if (state) [cell setNeedsLayout];
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    SGRequireClasses(@[@"_TtC12Element_List18CollectionViewCell"]);
}
