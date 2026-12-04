// What the harness does not compile: Mod Settings' opener, which SGPage.h declares, and for the Tab bar page
// the glass bar's refresh, the titles' shrink as TabBar.x has it, and the glyphs TabBar.x
// reads off Spotify's bar, which are drawn here the way the stand-in Encore views draw them (main.m).
#import <UIKit/UIKit.h>
#import "Redesigned/Navbar/Navbar.h"
#import "Shared/Navigation/TabIcons.h"

void SGOpenModSettings(UIView *source) {}
void SGRRefreshTabBar(void) {}
void SGRShrinkTabTitles(UIView *bar) {
    for (UIView *sub in bar.subviews) {
        SGRShrinkTabTitles(sub);
        if (![sub isKindOfClass:UILabel.class]) continue;
        ((UILabel *)sub).adjustsFontSizeToFitWidth = YES;
        ((UILabel *)sub).minimumScaleFactor = 0.8;
    }
}
// The fade under the bars (TabBar.x): the page's preview reads its height and style; the switch asks a real bar.
const CGFloat SGRBarFadeAbovePt = 88;
void SGRStyleBarFade(CAGradientLayer *layer) {}
void SGRRefreshBarFade(void) {}
// The page's preview: the Kit's accent color, and the placeholder art Shared/Player/SGLastTrack.m draws.
UIColor *SGRAccentColor(void) { return nil; }
#import "../shared/placeholder-artwork.m"

// Spotify's own tabs by the English label under them while an item on the bar has that label; a tab of the mod's own,
// or any entry with an icon, by its icon, as on the bar.
UIImage *SGRNavbarGlyph(NSDictionary *entry, BOOL active) {
    if (!entry[SGRNavbarURI] && ![entry[SGRNavbarIcon] length]) {
        if (![SGRNavbarStock() containsObject:entry[SGRNavbarID]]) return nil;
        NSDictionary *stock = @{@"Home": @"house", @"Search": @"magnifyingglass", @"Your Library": @"books.vertical", @"Create": @"plus"};
        NSString *name = stock[entry[SGRNavbarID]];
        if (!name) return nil;
        return [UIImage systemImageNamed:active && ![name isEqualToString:@"plus"] ? [name stringByAppendingString:@".fill"] : name];
    }
    UIView *icon = SGTabIconView(entry[SGRNavbarIcon], [entry[SGRNavbarIconSet] isEqual:SGTabIconSetSymbols], UIColor.whiteColor);
    return [icon isKindOfClass:UIImageView.class] ? ((UIImageView *)icon).image : nil;
}
