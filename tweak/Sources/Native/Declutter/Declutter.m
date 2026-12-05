#import "Declutter.h"
#import "Core/SGPrefs.h"
#import "Core/SGViewTree.h"
#import <objc/runtime.h>

BOOL SGNativeSectionHidden(NSString *title, const SGNativeSectionRule *rules, size_t count, unsigned mask) {
    for (size_t i = 0; i < count; i++) {
        NSString *wanted = rules[i].title;
        BOOL match = rules[i].prefix
            ? [title.lowercaseString hasPrefix:wanted.lowercaseString]
            : rules[i].suffix ? [title hasSuffix:wanted]
            : [title caseInsensitiveCompare:wanted] == NSOrderedSame;
        if (match) return (mask & (1u << i)) != 0;
    }
    return NO;
}

unsigned SGNativeSectionMask(const SGNativeSectionRule *rules, size_t count) {
    unsigned mask = 0;
    for (size_t i = 0; i < count; i++) if (SGHidden(rules[i].key)) mask |= 1u << i;
    return mask;
}

@interface SGHeadingIndex : NSObject {
@public
    NSMutableIndexSet *sized, *starts;
    NSMutableDictionary<NSNumber *, NSString *> *titles;
}
- (void)forgetRange:(NSRange)range;
@end
@implementation SGHeadingIndex
- (instancetype)init {
    if ((self = [super init])) {
        sized = [NSMutableIndexSet indexSet];
        starts = [NSMutableIndexSet indexSet];
        titles = [NSMutableDictionary dictionary];
    }
    return self;
}
- (void)forgetRange:(NSRange)range {
    [starts enumerateIndexesInRange:range options:0 usingBlock:^(NSUInteger item, BOOL *stop) {
        [self->titles removeObjectForKey:@(item)];
    }];
    [starts removeIndexesInRange:range];
    [sized removeIndexesInRange:range];
}
@end

static char kSections[SGNativeArtist + 1], kOwner;

void SGNativeForgetList(UICollectionView *list) {
    for (SGNativeListPage page = SGNativeAlbum; page <= SGNativeArtist; page++)
        objc_setAssociatedObject(list, &kSections[page], nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(list, &kOwner, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void SGNativeForgetItems(UICollectionView *list, NSArray<NSIndexPath *> *paths, BOOL shiftsFollowingItems) {
    for (SGNativeListPage page = SGNativeAlbum; page <= SGNativeArtist; page++) {
        NSDictionary *sections = objc_getAssociatedObject(list, &kSections[page]);
        if (!sections) continue;
        for (NSIndexPath *path in paths) {
            SGHeadingIndex *index = sections[@(path.section)];
            if (!index) continue;
            NSUInteger first = path.item, last = shiftsFollowingItems ? index->sized.lastIndex : first;
            if (last == NSNotFound || last < first) continue;
            [index forgetRange:NSMakeRange(first, last - first + 1)];
        }
    }
}

void SGNativeForgetItemRange(UICollectionView *list, NSInteger section, NSRange range) {
    for (SGNativeListPage page = SGNativeAlbum; page <= SGNativeArtist; page++) {
        NSDictionary *sections = objc_getAssociatedObject(list, &kSections[page]);
        [sections[@(section)] forgetRange:range];
    }
}

void SGNativeForgetSections(UICollectionView *list, NSIndexSet *sections) {
    for (SGNativeListPage page = SGNativeAlbum; page <= SGNativeArtist; page++) {
        NSMutableDictionary *history = objc_getAssociatedObject(list, &kSections[page]);
        if (history) [sections enumerateIndexesUsingBlock:^(NSUInteger section, BOOL *stop) {
            [history removeObjectForKey:@(section)];
        }];
    }
}

void SGNativeForgetSectionsFrom(UICollectionView *list, NSUInteger first) {
    for (SGNativeListPage page = SGNativeAlbum; page <= SGNativeArtist; page++) {
        NSMutableDictionary *history = objc_getAssociatedObject(list, &kSections[page]);
        for (NSNumber *section in history.allKeys)
            if (section.unsignedIntegerValue >= first) [history removeObjectForKey:section];
    }
}

@interface SGListOwner : NSObject
@property (nonatomic) Class cellClass;
@property (nonatomic) BOOL nested;
@property (nonatomic) BOOL classifiedPage;
@property (nonatomic) SGNativeListPage page;
@property (nonatomic, weak) UIView *pageRoot;
- (BOOL)knowsPageOf:(UIView *)list;
@end
@implementation SGListOwner
- (BOOL)knowsPageOf:(UIView *)list {
    if (_nested) return YES;
    if (_page == SGNativeOther) return _classifiedPage;
    NSString *expected = _page == SGNativeAlbum ? SGNativeAlbumIdentifier : SGNativeArtistIdentifier;
    UIView *root = _pageRoot;
    return [root.accessibilityIdentifier isEqual:expected] && [list isDescendantOfView:root];
}
@end

UICollectionView *SGNativeOuterList(UIView *cell, BOOL *nested, SGNativeListPage *page) {
    *nested = NO;
    if (page) *page = SGNativeOther;
    for (UIView *v = cell.superview; v; v = v.superview) {
        if ([v isKindOfClass:cell.class]) { *nested = YES; return nil; }
        if (![v isKindOfClass:UICollectionView.class]) continue;
        SGListOwner *owner = objc_getAssociatedObject(v, &kOwner);
        if (!owner || owner.cellClass != cell.class || (page && ![owner knowsPageOf:v])) {
            owner = [SGListOwner new];
            owner.cellClass = cell.class;
            owner.classifiedPage = page != NULL;
            for (UIView *p = v.superview; p; p = p.superview) {
                if ([p isKindOfClass:cell.class]) { owner.nested = YES; break; }
                if (!page || owner.pageRoot) continue;
                NSString *ident = p.accessibilityIdentifier;
                if ([ident isEqual:SGNativeAlbumIdentifier]) owner.page = SGNativeAlbum;
                else if ([ident isEqual:SGNativeArtistIdentifier]) owner.page = SGNativeArtist;
                if (owner.page != SGNativeOther) owner.pageRoot = p;
            }
            if (v.window) objc_setAssociatedObject(v, &kOwner, owner, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        *nested = owner.nested;
        if (page) *page = owner.page;
        return owner.nested ? nil : (UICollectionView *)v;
    }
    return nil;
}

NSString *SGNativeRecordHeading(UICollectionView *list, SGNativeListPage page, NSIndexPath *path, NSString *title) {
    char *key = &kSections[page];
    NSMutableDictionary *sections = objc_getAssociatedObject(list, key);
    if (!sections) {
        sections = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(list, key, sections, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGHeadingIndex *index = sections[@(path.section)];
    if (!index) sections[@(path.section)] = index = [SGHeadingIndex new];
    NSUInteger item = path.item;
    [index->sized addIndex:item];
    if (title.length) {
        [index->starts addIndex:item];
        index->titles[@(item)] = title;
        return title;
    }
    if ([index->starts containsIndex:item]) {
        [index->starts removeIndex:item];
        [index->titles removeObjectForKey:@(item)];
    }
    NSUInteger start = [index->starts indexLessThanIndex:item];
    return start != NSNotFound && [index->sized containsIndexesInRange:NSMakeRange(start, item - start + 1)]
        ? index->titles[@(start)] : nil;
}

unsigned SGNativeMarkerMask(const SGNativeMarkerRule *rules, size_t count) {
    unsigned hidden = 0;
    for (size_t i = 0; i < count; i++) if (SGHidden(rules[i].key)) hidden |= 1u << i;
    return hidden;
}

NSString *SGNativeHiddenMarkerIn(UIView *cell, const SGNativeMarkerRule *rules, size_t count, unsigned hidden) {
    if (!hidden) return nil;
    __block size_t first = count;
    SGForEachView(cell, ^(UIView *v) {
        if (v != cell && [v isKindOfClass:UICollectionView.class]) [v layoutIfNeeded];
        for (size_t i = 0; i < first; i++) {
            if ((hidden & 1u << i) && SGClassNamed(v.class, rules[i].marker)) first = i;
        }
    });
    return first < count ? rules[first].key : nil;
}
