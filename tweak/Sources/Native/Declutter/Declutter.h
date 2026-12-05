// Classification shared by the native pages; each page keeps its rules and view treatment.
#import <UIKit/UIKit.h>

typedef struct {
    __unsafe_unretained NSString *title, *key;
    BOOL prefix;
    BOOL suffix;
} SGNativeSectionRule;

typedef struct {
    __unsafe_unretained NSString *marker, *key;
} SGNativeMarkerRule;

unsigned SGNativeSectionMask(const SGNativeSectionRule *rules, size_t count);
BOOL SGNativeSectionHidden(NSString *title, const SGNativeSectionRule *rules, size_t count, unsigned mask);
void SGNativeForgetList(UICollectionView *list);
void SGNativeForgetItems(UICollectionView *list, NSArray<NSIndexPath *> *paths, BOOL shiftsFollowingItems);
void SGNativeForgetItemRange(UICollectionView *list, NSInteger section, NSRange range);
void SGNativeForgetSections(UICollectionView *list, NSIndexSet *sections);
void SGNativeForgetSectionsFrom(UICollectionView *list, NSUInteger first);
typedef NS_ENUM(unsigned, SGNativeListPage) { SGNativeOther, SGNativeAlbum, SGNativeArtist };
NSString *SGNativeRecordHeading(UICollectionView *list, SGNativeListPage page, NSIndexPath *path, NSString *title);
#define SGNativeAlbumIdentifier @"CreativeWorkPlatform.CreativeWorkTemplateView"
#define SGNativeArtistIdentifier @"creator-page"
UICollectionView *SGNativeOuterList(UIView *cell, BOOL *nested, SGNativeListPage *page);
unsigned SGNativeMarkerMask(const SGNativeMarkerRule *rules, size_t count);
NSString *SGNativeHiddenMarkerIn(UIView *cell, const SGNativeMarkerRule *rules, size_t count, unsigned mask);
