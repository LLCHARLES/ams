#import "Native/Declutter/Declutter.h"
#import "Core/SGPrefs.h"
#import "Core/SGViewTree.h"
#import "../harness-fail.h"

@implementation UICollectionView
- (void)layoutIfNeeded { if (self.layout) self.layout(); }
@end
@implementation NSIndexPath (NativeDeclutterUIKit)
- (NSInteger)item { return [self indexAtPosition:1]; }
- (NSInteger)section { return [self indexAtPosition:0]; }
+ (instancetype)indexPathForItem:(NSInteger)item inSection:(NSInteger)section {
    NSUInteger indexes[] = {(NSUInteger)section, (NSUInteger)item};
    return [self indexPathWithIndexes:indexes length:2];
}
@end

@interface FirstMarker : UIView @end
@implementation FirstMarker @end
@interface SecondMarker : UIView @end
@implementation SecondMarker @end

static NSDictionary<NSString *, NSNumber *> *switches;
#include "album-rules.inc"
BOOL SGHidden(NSString *key) { return [switches[key] boolValue]; }
BOOL SGClassNamed(Class cls, NSString *marker) {
    return [NSStringFromClass(cls) containsString:marker];
}
void SGForEachView(UIView *view, void (^visit)(UIView *)) {
    visit(view);
    for (UIView *child in view.subviews) SGForEachView(child, visit);
}

static NSUInteger checks;
static void check(BOOL ok, NSString *name) {
    if (!ok) HARNESS_FAIL(@"%@", name);
    checks++;
}

static NSIndexPath *path(NSInteger item, NSInteger section) {
    return [NSIndexPath indexPathForItem:item inSection:section];
}

#define sectionHidden(title, rules) SGNativeSectionHidden(title, rules, sizeof(rules)/sizeof(*rules), \
    SGNativeSectionMask(rules, sizeof(rules)/sizeof(*rules)))
#define hiddenMarker(cell, rules) SGNativeHiddenMarkerIn(cell, rules, sizeof(rules)/sizeof(*rules), \
    SGNativeMarkerMask(rules, sizeof(rules)/sizeof(*rules)))

static void checkAlbumHeadings(void) {
    for (NSArray *row in @[
        @[@"The Weeknd의 곡 더 보기", SGHideAlbumMoreBy, SGRKeyAlbumHideMoreBy],
        @[@"콘서트", SGHideAlbumConcerts, SGRKeyAlbumHideConcerts],
        @[@"굿즈", SGHideAlbumMerch, SGRKeyAlbumHideMerch],
        @[@"이건 어떠세요", SGHideAlbumYouMightLike, SGRKeyAlbumHideYouMightLike],
        @[@"MORE BY The Weeknd", SGHideAlbumMoreBy, SGRKeyAlbumHideMoreBy],
        @[@"의 곡 더 보기 extra", @"", SGRKeyAlbumHideOther],
        @[@"굿즈 extra", @"", SGRKeyAlbumHideOther],
        @[@"unknown", @"", SGRKeyAlbumHideOther],
    ]) {
        NSString *title = row[0];
        NSInteger i = sectionTitled(title);
        check([(i == kOther ? SGRKeyAlbumHideOther : kSections[i].key) isEqual:row[2]], title);
        for (NSString *key in @[SGHideAlbumMoreBy, SGHideAlbumMerch, SGHideAlbumYouMightLike,
                                SGHideAlbumVideos, SGHideAlbumConcerts]) {
            switches = @{key: @YES};
            check(sectionHidden(title, sections) == [key isEqual:row[1]], title);
        }
    }
}

int main(void) {
    @autoreleasepool {
        checkAlbumHeadings();
        const SGNativeSectionRule sections[] = {
            {@"Popular", @"popular", NO},
            {@"Featuring ", @"featuring", YES},
            {@"Popular", @"duplicate", NO},
        };
        switches = @{@"popular": @NO, @"featuring": @YES, @"duplicate": @YES};
        check(!sectionHidden(@"POPULAR", sections), @"first matching rule owns the switch even when off");
        check(sectionHidden(@"FEATURING Artist", sections), @"prefix matching ignores case");
        check(!sectionHidden(@"Popular releases", sections), @"exact headings do not match a longer title");
        check(!sectionHidden(@"Merch", sections), @"unlisted heading stays visible");
        check(SGNativeSectionMask(sections, 3), @"a later section switch can enable classification");
        switches = @{};
        check(!SGNativeSectionMask(sections, 3), @"unset section switches are off");
        switches = @{@"popular": @YES};
        check(sectionHidden(@"POPULAR", sections), @"exact heading matching ignores case");

        UICollectionView *list = [UICollectionView new];
        SGNativeRecordHeading(list, SGNativeAlbum, path(0, 0), @"Popular");
        check([SGNativeRecordHeading(list, SGNativeAlbum, path(1, 0), @"") isEqual:@"Popular"], @"sized nonheading inherits the preceding heading");
        check(SGNativeRecordHeading(list, SGNativeAlbum, path(3, 0), @"") == nil, @"an unsized gap stops heading inheritance");
        check(SGNativeRecordHeading(list, SGNativeAlbum, path(0, 1), @"") == nil, @"headings never cross collection sections");
        SGNativeRecordHeading(list, SGNativeAlbum, path(2, 0), @"Merch");
        check([SGNativeRecordHeading(list, SGNativeAlbum, path(3, 0), @"") isEqual:@"Merch"], @"a new heading supersedes the earlier heading");
        check([SGNativeRecordHeading(list, SGNativeAlbum, path(1, 0), @"") isEqual:@"Popular"], @"history persists on the same list");
        check(SGNativeRecordHeading(list, SGNativeArtist, path(1, 0), @"") == nil, @"page histories stay separate");
        check(SGNativeRecordHeading([UICollectionView new], SGNativeAlbum, path(1, 0), @"") == nil, @"different lists have separate history");
        SGNativeRecordHeading(list, SGNativeAlbum, path(2, 0), @"");
        check([SGNativeRecordHeading(list, SGNativeAlbum, path(3, 0), @"") isEqual:@"Popular"], @"a removed heading no longer owns later cells");

        const SGNativeMarkerRule markers[] = {
            {@"FirstMarker", @"first"}, {@"SecondMarker", @"second"},
        };
        UIView *cell = [UIView new];
        cell.subviews = @[[SecondMarker new], [FirstMarker new]];
        switches = @{@"first": @YES, @"second": @YES};
        check([hiddenMarker(cell, markers) isEqual:@"first"], @"rule priority wins over view traversal order");
        switches = @{@"second": @YES};
        check([hiddenMarker(cell, markers) isEqual:@"second"], @"disabled higher-priority rule is ignored");
        check(SGNativeMarkerMask(markers, 2), @"later marker switch enables scanning");
        switches = @{};
        check(!SGNativeMarkerMask(markers, 2), @"unset marker switches are off");
        check(hiddenMarker(cell, markers) == nil, @"no enabled matching marker returns nil");
        switches = @{@"first": @YES};
        check([hiddenMarker([FirstMarker new], markers) isEqual:@"first"], @"the root itself can name a marker");

        UICollectionView *nested = [UICollectionView new];
        __weak UICollectionView *weakNested = nested;
        nested.layout = ^{ weakNested.subviews = @[[FirstMarker new]]; };
        cell.subviews = @[nested];
        check([hiddenMarker(cell, markers) isEqual:@"first"], @"nested layout publishes children before they are classified");
        nested.layout = ^{
            switches = @{@"first": @NO, @"second": @YES};
            weakNested.subviews = @[[FirstMarker new], [SecondMarker new]];
        };
        check([hiddenMarker(cell, markers) isEqual:@"first"], @"switch snapshot survives changes during nested layout");

        __block BOOL laidOut = NO;
        nested.layout = ^{ laidOut = YES; };
        cell.subviews = @[[FirstMarker new], nested];
        switches = @{@"first": @YES};
        hiddenMarker(cell, markers);
        check(laidOut, @"nested layout still runs after the highest-priority match");
        laidOut = NO;
        hiddenMarker(nested, markers);
        check(!laidOut, @"the root collection is not laid out by classification");
        NSLog(@"PASS native declutter: %lu checks", (unsigned long)checks);
    }
    return 0;
}
