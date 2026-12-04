extern dispatch_block_t artistEditReadAdmitted;
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static UIButton *logoButton(UIView *parent, NSString *title) {
    if ([parent isKindOfClass:UIButton.class] && [[(UIButton *)parent configuration].title isEqual:title]) return (UIButton *)parent;
    for (UIView *v in parent.subviews) { UIButton *button = logoButton(v, title); if (button) return button; }
    return nil;
}
static NSData *logoRegion(UIView *view, CGRect rect) {
    size_t w = ceil(rect.size.width), h = ceil(rect.size.height);
    NSMutableData *pixels = [NSMutableData dataWithLength:w*h*4];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(pixels.mutableBytes,w,h,8,w*4,space,kCGBitmapByteOrder32Big | (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    HARNESS_CHECK(ctx);
    CGContextTranslateCTM(ctx,0,h); CGContextScaleCTM(ctx,1,-1);
    CGContextTranslateCTM(ctx,-rect.origin.x,-rect.origin.y);
    [view.layer renderInContext:ctx];
    CGContextRelease(ctx); CGColorSpaceRelease(space);
    return pixels;
}
static NSData *logoDrawing(UIView *view) { return logoRegion(view,view.bounds); }
static BOOL hasPaint(NSData *rgba) {
    const uint8_t *p = rgba.bytes;
    for (NSUInteger i = 3; i < rgba.length; i += 4) if (p[i]) return YES;
    return NO;
}
static void verifyLogoHero(UIView *header, SGRHeaderInfo *info, UIScrollView *scroll) {
    UIView *container = info.superview;
    CGFloat width = container.bounds.size.width;
    CGFloat base = SGRHeaderInfoBottom + [info contentHeightForWidth:width] - SGRHeaderInfoTitleRise;
    void (^place)(CGFloat,CGFloat) = ^(CGFloat w, CGFloat h){
        container.frame = CGRectMake(0,0,w,h);
        [header setNeedsLayout]; [header layoutIfNeeded];
    };
    HARNESS_CHECK(!veilFind(container,@"SGRArtistHero"));
    place(0,568); HARNESS_CHECK(!veilFind(container,@"SGRArtistHero"));
    scroll.contentOffset = CGPointMake(0,-40);
    place(width,568); HARNESS_CHECK(!veilFind(container,@"SGRArtistHero"));
    place(width,base+113);
    scroll.contentOffset = CGPointZero;
    // At rest the photo starts under the status bar, at most 36pt above the container, and ends where the text needs it.
    CGFloat overhang = MIN(36, MAX(0, container.window.safeAreaInsets.top));
    for (NSNumber *raw in @[@113,@145,@113,@145]) {
        place(width,base+raw.doubleValue);
        UIView *hero = veilFind(container,@"SGRArtistHero");
        CGFloat expected = raw.intValue == 113 ? 120 : 145;
        if (CGRectGetMaxY(hero.frame) != expected || CGRectGetMinY(hero.frame) != -overhang)
            HARNESS_FAIL(@"resting hero missed %.0f for raw %@",expected,raw);
    }
    scroll.contentOffset = CGPointMake(0,-40);
    place(width,base+250);
    HARNESS_CHECK(CGRectGetMaxY(veilFind(container,@"SGRArtistHero").frame) == 145);
    scroll.contentOffset = CGPointZero; place(width,568);
}

typedef NS_ENUM(NSUInteger, LogoFixture) { TopStrip, SparseStrips, FaintPixel };
static UIImage *faintLogo(void) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL,1200,400,8,4800,rgb,kCGBitmapByteOrder32Big|(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    HARNESS_CHECK(ctx);
    CGContextClearRect(ctx,CGRectMake(0,0,1200,400));
    ((uint8_t *)CGBitmapContextGetData(ctx))[4*(200*1200+600)+3] = 1;
    CGImageRef cg = CGBitmapContextCreateImage(ctx);
    UIImage *image = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg); CGContextRelease(ctx); CGColorSpaceRelease(rgb);
    return image;
}
static void verifyInvisibleDraft(UIViewController *root, SGRHeaderInfo *info, NSString *uri, LogoFixture fixture) {
    UILabel *title = [info valueForKey:@"title"];
    [info layoutIfNeeded];
    CGRect ordinary = title.frame;
    NSData *namePixels = logoRegion(info,ordinary);
    HARNESS_CHECK(hasPaint(namePixels));
    UIImage *edge = fixture == FaintPixel ? faintLogo() : [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(200,100)] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.redColor setFill]; UIRectFill(CGRectMake(0,0,200,10));
        if (fixture == SparseStrips) UIRectFill(CGRectMake(0,90,200,10));
    }];
    NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    HARNESS_CHECK([UIImagePNGRepresentation(edge) writeToURL:file atomically:YES]);
    __block BOOL saved = NO;
    SGArtistLogoAdjustments draft = {NO,fixture == FaintPixel ? 0.5 : 2,0,SGArtistLogoTintOriginal};
    [[SGArtistLogoEdit beginForArtist:uri error:nil] importFile:file adjustments:draft progress:nil done:^(NSError *error){ HARNESS_CHECK(!error); saved = YES; }];
    HARNESS_AWAIT(saved && [info valueForKey:@"titleImage"]);
    HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:file error:nil]);
    [info layoutIfNeeded];
    if (![logoRegion(info,ordinary) isEqual:namePixels]) {
        if (fixture == FaintPixel) HARNESS_FAIL(@"subpixel alpha replaced the visible artist name");
        HARNESS_FAIL(@"clipped artwork replaced visible artist name");
    }
    UIView *slot = [info valueForKey:@"logo"], *play = [info valueForKey:@"play"];
    HARNESS_CHECK(CGRectEqualToRect(title.frame,ordinary) && title.isAccessibilityElement && !slot.isAccessibilityElement &&
        [title.text isEqual:(NSProcessInfo.processInfo.environment[@"HARNESS_ARTIST"] ?: @"Shawn Mendes")] && title.accessibilityCustomActions.count == 1);
    CGRect wide = info.bounds;
    info.bounds = CGRectMake(0,0,100,wide.size.height);
    [info layoutIfNeeded];
    if (fixture == FaintPixel) HARNESS_CHECK(slot.hidden && title.isAccessibilityElement);
    else HARNESS_CHECK(!slot.hidden && hasPaint(logoDrawing(slot)));
    info.bounds = wide; [info layoutIfNeeded]; HARNESS_CHECK([logoRegion(info,ordinary) isEqual:namePixels]);
    UIView *top = [info hitTest:CGPointMake(CGRectGetMidX(play.frame),CGRectGetMinY(play.frame)+1) withEvent:nil];
    HARNESS_CHECK(top == play || [top isDescendantOfView:play]);
    UILongPressGestureRecognizer *hold = (id)[info hitTest:title.center withEvent:nil].gestureRecognizers.firstObject;
    HARNESS_CHECK([hold isKindOfClass:UILongPressGestureRecognizer.class]);
    hold.state = UIGestureRecognizerStateBegan;
    HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    hold.state = UIGestureRecognizerStateEnded;
    UIViewController *sheet = [(UINavigationController *)root.presentedViewController topViewController];
    [logoButton(sheet.view,@"Edit Logo") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(sheet.navigationItem.rightBarButtonItem.enabled);
    SGRHeaderInfo *preview = (id)veilFind(sheet.view,@"SGRHeaderInfo");
    [sheet.view layoutIfNeeded]; [preview.superview layoutIfNeeded]; [preview layoutIfNeeded];
    UILabel *previewTitle = [preview valueForKey:@"title"];
    HARNESS_CHECK([logoRegion(preview,previewTitle.frame) isEqual:namePixels]);
    [sheet.view layoutIfNeeded];
    CGRect shown = [previewTitle convertRect:previewTitle.bounds toView:preview.superview];
    HARNESS_CHECK(CGRectGetMinY(shown) >= 0 && CGRectGetMaxY(shown) <= preview.superview.bounds.size.height);
    if (fixture == FaintPixel) {
        SGArtistLogoEdit *stored = [SGArtistLogoEdit beginForArtist:uri error:nil];
        HARNESS_CHECK(stored.adjustments.scale == 0.5 && fabs(stored.trimRect.size.width * 1200 - 1) < 0.001);
        [root dismissViewControllerAnimated:NO completion:nil];
        HARNESS_AWAIT(!root.presentedViewController);
        HARNESS_CHECK([stored remove:nil]);
        HARNESS_AWAIT(![info valueForKey:@"titleImage"]);
        return;
    }
    UISlider *slider = [sheet valueForKey:@"scale"];
    UIImage *master = [info valueForKey:@"titleImage"];
    CGRect ink = [SGArtistLogoEdit beginForArtist:uri error:nil].trimRect;
    slider.value = draft.scale = 0.5; [slider sendActionsForControlEvents:UIControlEventValueChanged];
    [info showTitleImage:master trimRect:ink adjustments:draft];
    [info layoutIfNeeded]; [preview.superview layoutIfNeeded]; [preview layoutIfNeeded];
    UIView *previewSlot = [preview valueForKey:@"logo"];
    HARNESS_CHECK(!slot.hidden && !previewSlot.hidden && !CGRectIsEmpty(slot.bounds) && hasPaint(logoDrawing(slot)) &&
        CGSizeEqualToSize(slot.bounds.size,previewSlot.bounds.size) && [logoDrawing(slot) isEqual:logoDrawing(previewSlot)]);
    slider.value = 2; [slider sendActionsForControlEvents:UIControlEventValueChanged];
    UIBarButtonItem *save = sheet.navigationItem.rightBarButtonItem;
    [UIApplication.sharedApplication sendAction:save.action to:save.target from:save forEvent:nil];
    HARNESS_AWAIT(!root.presentedViewController && title.isAccessibilityElement);
    SGArtistLogoEdit *stored = [SGArtistLogoEdit beginForArtist:uri error:nil];
    HARNESS_CHECK(stored.revisionID && stored.adjustments.scale == 2 && [stored remove:nil]);
    HARNESS_AWAIT(![info valueForKey:@"titleImage"]);
}
static void verifyLogos(MockArtistPageController *root, UIView *header, UIScrollView *scroll) {
    SGRHeaderInfo *info = (id)veilFind(root.view, @"SGRHeaderInfo");
    UILabel *title = [info valueForKey:@"title"];
    verifyLogoHero(header,info,scroll);
    static char key;
    UIView *more = SGRFindByIdentifier(header, @"Components.UI.ContextMenuButton*", &key);
    NSString *identifier = more.accessibilityIdentifier;
    HARNESS_CHECK(more && info.chooseLogo);
    HARNESS_CHECK((info.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft) ==
        [NSProcessInfo.processInfo.arguments containsObject:@"rtl"]);
    root.fixtureURI = [NSURL URLWithString:@"spotify:home"];
    HARNESS_CHECK([SGRArtistURI(info, identifier) isEqual:@"spotify:artist:7n2wHs1TKAczGzO7Dd2rGr"]);
    for (NSString *bad in @[@"spotify:artist:", @"spotify:artist:7n2wHs1TKAczGzO7Dd2rGé", @"spotify:artist:0000000000000000000001"]) {
        root.fixtureURI = [NSURL URLWithString:bad];
        [header setNeedsLayout]; [header layoutIfNeeded];
        HARNESS_CHECK(!info.chooseLogo);
    }
    root.fixtureURI = nil;
    for (NSString *bad in @[@"Components.UI.ContextMenuButton-", @"Components.UI.ContextMenuButton-7n2wHs1TKAczGzO7Dd2rGé"]) {
        more.accessibilityIdentifier = bad;
        [header setNeedsLayout]; [header layoutIfNeeded];
        HARNESS_CHECK(!info.chooseLogo);
    }
    more.accessibilityIdentifier = identifier;
    [header setNeedsLayout]; [header layoutIfNeeded]; [info layoutIfNeeded];
    CGPoint middle = title.center;
    UIView *hit = [info hitTest:middle withEvent:nil];
    HARNESS_CHECK(hit && ![info hitTest:CGPointMake(3,middle.y) withEvent:nil]);
    HARNESS_CHECK([hit isDescendantOfView:scroll]);
    HARNESS_CHECK(title.isAccessibilityElement);
    HARNESS_CHECK(title.accessibilityCustomActions.count == 1);
    UIGestureRecognizer *hold = hit.gestureRecognizers.firstObject;
    HARNESS_CHECK([hold isKindOfClass:UILongPressGestureRecognizer.class] &&
        [hold.delegate gestureRecognizer:hold shouldRecognizeSimultaneouslyWithGestureRecognizer:scroll.panGestureRecognizer]);
    SGRHeaderInfo *plain = [[SGRHeaderInfo alloc] initWithFrame:info.bounds];
    [plain showTitle:@"Record" creator:nil length:@"12 songs" about:nil]; [plain layoutIfNeeded];
    UILabel *plainTitle = [plain valueForKey:@"title"];
    HARNESS_CHECK(![plain hitTest:plainTitle.center withEvent:nil] && !plainTitle.accessibilityCustomActions.count);
    [UIView performWithoutAnimation:^{
        UIImage *thin = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(200,1)] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [UIColor.whiteColor setFill]; UIRectFill(CGRectMake(0,0,200,1));
        }];
        [info showTitle:title.text creator:nil length:nil about:nil];
        [info showTitleImage:thin];
        [info layoutIfNeeded];
        UIView *play = [info valueForKey:@"play"];
        UIView *top = [info hitTest:CGPointMake(CGRectGetMidX(play.frame), CGRectGetMinY(play.frame)+0.5) withEvent:nil];
        HARNESS_CHECK(top == play || [top isDescendantOfView:play]);
        [info showTitleImage:nil];
        [header setNeedsLayout]; [header layoutIfNeeded];
    }];
    NSString *uri = SGRArtistURI(info, identifier);
    [UIView setAnimationsEnabled:NO];
    verifyInvisibleDraft(root,info,uri,TopStrip);
    verifyInvisibleDraft(root,info,uri,SparseStrips);
    verifyInvisibleDraft(root,info,uri,FaintPixel);
    UIImage *red = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(200,100)] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.redColor setFill]; UIRectFill(CGRectMake(50,25,100,50));
    }];
    NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    HARNESS_CHECK([UIImagePNGRepresentation(red) writeToURL:file atomically:YES]);
    SGArtistLogoEdit *edit = [SGArtistLogoEdit beginForArtist:uri error:nil];
    __block BOOL imported = NO;
    [edit importFile:file progress:nil done:^(NSError *error) { HARNESS_CHECK(!error); imported = YES; }];
    HARNESS_AWAIT(imported && [info valueForKey:@"titleImage"]);
    HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:file error:nil]);
    UIView *picture = [info valueForKey:@"logo"];
    HARNESS_CHECK(picture.isAccessibilityElement && !title.isAccessibilityElement && [picture.accessibilityLabel isEqual:title.text] &&
        [picture.accessibilityCustomActions.firstObject.name isEqual:@"Choose Logo"] && !title.accessibilityCustomActions.count);
    [UIView setAnimationsEnabled:NO];
    UIAccessibilityCustomAction *choose = picture.accessibilityCustomActions.firstObject;
    HARNESS_CHECK([UIApplication.sharedApplication sendAction:choose.selector to:choose.target from:choose forEvent:nil]);
    HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    UINavigationController *nav = (id)root.presentedViewController;
    UIViewController *sheet = nav.topViewController;
    HARNESS_CHECK(logoButton(sheet.view, @"Edit Logo"));
    HARNESS_CHECK(!(logoButton(sheet.view, @"Use Automatic").accessibilityTraits & UIAccessibilityTraitSelected));
    [logoButton(sheet.view, @"Edit Logo") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(sheet.navigationItem.rightBarButtonItem.enabled);
    SGRHeaderInfo *preview = (id)veilFind(sheet.view, @"SGRHeaderInfo");
    UIImage *master = [info valueForKey:@"titleImage"];
    SGArtistLogoEdit *saved = [SGArtistLogoEdit beginForArtist:uri error:nil];
    UISwitch *trim = [sheet valueForKey:@"trim"];
    UISlider *scale = [sheet valueForKey:@"scale"], *offset = [sheet valueForKey:@"offset"];
    UISegmentedControl *tint = [sheet valueForKey:@"tint"];
    [sheet.view layoutIfNeeded];
    for (NSNumber *crop in @[@NO,@YES]) for (NSNumber *zoom in @[@0.5,@2]) for (NSNumber *y in @[@-32,@32]) {
        for (NSInteger color = 0; color < 3; color++) {
            trim.on = crop.boolValue; scale.value = zoom.floatValue; offset.value = y.floatValue; tint.selectedSegmentIndex = color;
            [tint sendActionsForControlEvents:UIControlEventValueChanged];
            [info showTitleImage:master trimRect:saved.trimRect adjustments:(SGArtistLogoAdjustments){trim.on,scale.value,offset.value,color}];
            [info layoutIfNeeded]; [preview.superview layoutIfNeeded]; [preview layoutIfNeeded];
            UIView *drawing = [preview valueForKey:@"logo"];
            if (!CGSizeEqualToSize(picture.bounds.size,drawing.bounds.size))
                HARNESS_FAIL(@"header %@ preview %@ stage %@ header widths %.1f/%.1f", NSStringFromCGRect(picture.frame),
                    NSStringFromCGRect(drawing.frame), NSStringFromCGRect(preview.superview.frame), info.bounds.size.width, preview.bounds.size.width);
            HARNESS_CHECK(picture.frame.size.height <= 64);
            HARNESS_CHECK(CGRectGetMaxY(picture.frame) <= CGRectGetMinY([[info valueForKey:@"length"] frame]));
            NSData *pixels = logoDrawing(drawing);
            NSData *live = logoDrawing(picture);
            size_t w = drawing.bounds.size.width, h = drawing.bounds.size.height;
            HARNESS_CHECK(w == (zoom.floatValue < 1 ? 64 : 256) && h == 64);
            NSUInteger row = y.floatValue < 0 ? 1 : h-2;
            CGPoint marked = CGPointMake(CGRectGetMidX(picture.frame), CGRectGetMinY(picture.frame) + row);
            HARNESS_CHECK([info hitTest:marked withEvent:nil]);
            if (zoom.intValue == 2 && !crop.boolValue) {
                HARNESS_CHECK(![info hitTest:CGPointMake(CGRectGetMinX(picture.frame)+2,marked.y) withEvent:nil]);
            }
            const uint8_t *px = pixels.bytes, *paint = px + 4*(w*row + w/2);
            if (![pixels isEqual:live]) {
                const uint8_t *other = (const uint8_t *)live.bytes + 4*(w*row + w/2);
                HARNESS_FAIL(@"trim %@ zoom %@ y %@ tint %ld preview %d/%d/%d/%d header %d/%d/%d/%d", crop,zoom,y,(long)color,
                    paint[0],paint[1],paint[2],paint[3],other[0],other[1],other[2],other[3]);
            }
            HARNESS_CHECK(paint[3] == 255 && px[4*(w*row+w/8)+3] == (crop.boolValue ? 255 : 0));
            if (color == SGArtistLogoTintOriginal) HARNESS_CHECK(paint[0] == 255 && !paint[1] && !paint[2]);
            if (color == SGArtistLogoTintWhite) HARNESS_CHECK(paint[0] == 255 && paint[1] == 255 && paint[2] == 255);
            if (color == SGArtistLogoTintAccent) HARNESS_CHECK(paint[1] > paint[0] && paint[1] > paint[2]);
        }
    }
    UIView *hero = veilFind(root.view, @"SGRArtistHero");
    [info showTitleImage:master trimRect:saved.trimRect adjustments:(SGArtistLogoAdjustments){YES,0.5,0,0}];
    [header layoutIfNeeded];
    CGFloat shortHero = [[hero valueForKey:@"restHeight"] doubleValue];
    [info showTitleImage:master trimRect:saved.trimRect adjustments:(SGArtistLogoAdjustments){YES,2,0,0}];
    [header layoutIfNeeded];
    HARNESS_CHECK(shortHero - [[hero valueForKey:@"restHeight"] doubleValue] == 32);
    UIView *container = info.superview;
    CGRect rest = container.frame;
    CGFloat oldBottom = [[hero valueForKey:@"restHeight"] doubleValue];
    container.frame = CGRectMake(rest.origin.x,rest.origin.y,rest.size.width,rest.size.height-60);
    [header setNeedsLayout]; [header layoutIfNeeded];
    HARNESS_CHECK(oldBottom - [[hero valueForKey:@"restHeight"] doubleValue] == 60);
    container.frame = rest;
    [header setNeedsLayout]; [header layoutIfNeeded];
    NSData *chosenPixels = logoDrawing([preview valueForKey:@"logo"]);
    HARNESS_CHECK(![logoDrawing(picture) isEqual:chosenPixels]);
    UIBarButtonItem *save = sheet.navigationItem.rightBarButtonItem;
    [UIApplication.sharedApplication sendAction:save.action to:save.target from:save forEvent:nil];
    HARNESS_AWAIT(!root.presentedViewController);
    SGArtistLogoEdit *committed = [SGArtistLogoEdit beginForArtist:uri error:nil];
    HARNESS_CHECK([saved.revisionID isEqual:committed.revisionID] && committed.adjustments.trim &&
        committed.adjustments.scale == 2 && committed.adjustments.offsetY == 32 && committed.adjustments.tint == SGArtistLogoTintAccent);
    HARNESS_AWAIT(([info layoutIfNeeded], !picture.hidden && [logoDrawing(picture) isEqual:chosenPixels]));
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    [logoButton(sheet.view, @"Edit Logo") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(sheet.navigationItem.rightBarButtonItem.enabled);
    [logoButton(sheet.view, @"Reset") sendActionsForControlEvents:UIControlEventTouchUpInside];
    UIBarButtonItem *cancel = sheet.navigationItem.leftBarButtonItem;
    [UIApplication.sharedApplication sendAction:cancel.action to:cancel.target from:cancel forEvent:nil];
    HARNESS_AWAIT(!root.presentedViewController);
    HARNESS_CHECK([SGArtistLogoEdit beginForArtist:uri error:nil].adjustments.tint == SGArtistLogoTintAccent);
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    UIView *parent = header.superview;
    [header removeFromSuperview];
    HARNESS_CHECK(!info.chooseLogo);
    [parent addSubview:header]; [header layoutIfNeeded];
    HARNESS_CHECK(info.chooseLogo);
    [logoButton(sheet.view, @"Edit Logo") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(!root.presentedViewController || sheet.navigationItem.rightBarButtonItem.enabled);
    HARNESS_CHECK(!root.presentedViewController);
    NSString *other = @"spotify:artist:0000000000000000000001";
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    artistEditReadAdmitted = ^{ HARNESS_CHECK([[SGArtistLogoEdit beginForArtist:other error:nil] remove:nil]); };
    [logoButton(sheet.view, @"Edit Logo") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(sheet.presentedViewController || sheet.navigationItem.rightBarButtonItem.enabled);
    if (!sheet.navigationItem.rightBarButtonItem.enabled) HARNESS_FAIL(@"unrelated edit blocked the draft");
    [root dismissViewControllerAnimated:NO completion:nil]; HARNESS_AWAIT(!root.presentedViewController);
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    artistEditReadAdmitted = ^{
        SGArtistLogoAdjustments replacement = {NO,1,0,SGArtistLogoTintWhite};
        HARNESS_CHECK([committed saveAdjustments:replacement error:nil]);
    };
    [logoButton(sheet.view, @"Edit Logo") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(sheet.presentedViewController.viewIfLoaded.window || sheet.navigationItem.rightBarButtonItem.enabled);
    if (sheet.navigationItem.rightBarButtonItem.enabled) HARNESS_FAIL(@"metadata-retired draft opened");
    HARNESS_CHECK(!sheet.navigationItem.rightBarButtonItem.enabled &&
        [((UIAlertController *)sheet.presentedViewController).message hasPrefix:@"The saved choice has changed."]);
    [root dismissViewControllerAnimated:NO completion:nil]; HARNESS_AWAIT(!root.presentedViewController);
    for (NSNumber *beforeRead in @[@YES,@NO]) {
        info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
        nav = (id)root.presentedViewController; sheet = nav.topViewController;
        if (beforeRead.boolValue) {
            SGArtistLogoEdit *latest = [SGArtistLogoEdit beginForArtist:uri error:nil];
            HARNESS_CHECK([latest saveAdjustments:latest.adjustments error:nil]);
        } else artistEditReadAdmitted = ^{ HARNESS_CHECK(SGArtistLogosRemoveAll(nil) == SGArtistLogoClearComplete); };
        [logoButton(sheet.view, @"Edit Logo") sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_AWAIT(sheet.presentedViewController || sheet.navigationItem.rightBarButtonItem.enabled);
        HARNESS_CHECK(!sheet.navigationItem.rightBarButtonItem.enabled &&
            [((UIAlertController *)sheet.presentedViewController).message hasPrefix:@"The saved choice has changed."]);
        [root dismissViewControllerAnimated:NO completion:nil]; HARNESS_AWAIT(!root.presentedViewController);
    }
    HARNESS_CHECK([UIImagePNGRepresentation(red) writeToURL:file atomically:YES]);
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeImage]];
    [(id<UIDocumentPickerDelegate>)sheet documentPicker:picker didPickDocumentsAtURLs:@[file]];
    HARNESS_CHECK([[SGArtistLogoEdit beginForArtist:uri error:nil] remove:nil]);
    HARNESS_AWAIT(sheet.presentedViewController || sheet.navigationItem.rightBarButtonItem.enabled);
    HARNESS_CHECK(!sheet.navigationItem.rightBarButtonItem.enabled &&
        [((UIAlertController *)sheet.presentedViewController).message hasPrefix:@"The saved choice has changed."]);
    [root dismissViewControllerAnimated:NO completion:nil]; HARNESS_AWAIT(!root.presentedViewController);
    imported = NO;
    [[SGArtistLogoEdit beginForArtist:uri error:nil] importFile:file progress:nil done:^(NSError *e){ HARNESS_CHECK(!e); imported = YES; }];
    HARNESS_AWAIT(imported && [info valueForKey:@"titleImage"]);
    __block NSUInteger changes = 0;
    id observed = [NSNotificationCenter.defaultCenter addObserverForName:SGArtistLogosDidChangeNotification object:nil queue:nil
        usingBlock:^(NSNotification *note){ changes++; }];
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    uint64_t clock = SGArtistLogoChoiceGeneration(nil);
    [logoButton(sheet.view, @"Use Automatic") sendActionsForControlEvents:UIControlEventTouchUpInside];
    [logoButton(sheet.view, @"Use Automatic") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(!root.presentedViewController && title.isAccessibilityElement && !picture.isAccessibilityElement && ![info valueForKey:@"titleImage"]);
    HARNESS_CHECK(changes == 1 && SGArtistLogoChoiceGeneration(nil) == clock+1);
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    HARNESS_CHECK([[SGArtistLogoEdit beginForArtist:other error:nil] remove:nil]);
    HARNESS_AWAIT(changes == 2);
    clock = SGArtistLogoChoiceGeneration(nil);
    [logoButton(sheet.view, @"Use Automatic") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(!root.presentedViewController || sheet.presentedViewController);
    HARNESS_CHECK(!root.presentedViewController);
    if (changes != 2 || SGArtistLogoChoiceGeneration(nil) != clock) HARNESS_FAIL(@"current Automatic wrote a new choice");
    [NSNotificationCenter.defaultCenter removeObserver:observed];
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    HARNESS_CHECK(logoButton(sheet.view, @"Use Automatic").accessibilityTraits & UIAccessibilityTraitSelected);
    HARNESS_CHECK([UIImagePNGRepresentation(red) writeToURL:file atomically:YES]);
    imported = NO;
    [[SGArtistLogoEdit beginForArtist:uri error:nil] importFile:file progress:nil done:^(NSError *error) {
        HARNESS_CHECK(!error); imported = YES;
    }];
    HARNESS_AWAIT(imported);
    HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:file error:nil]);
    [logoButton(sheet.view, @"Use Automatic") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(sheet.presentedViewController.viewIfLoaded.window || !root.presentedViewController);
    if (!root.presentedViewController) HARNESS_FAIL(@"stale Automatic silently closed");
    HARNESS_CHECK([((UIAlertController *)sheet.presentedViewController).message hasPrefix:@"The saved choice has changed."] &&
        [SGArtistLogoEdit beginForArtist:uri error:nil].revisionID);
    [root dismissViewControllerAnimated:NO completion:nil];
    HARNESS_AWAIT(!root.presentedViewController);
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    NSURL *manifest = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"ArtistLogos/choices.plist"];
    HARNESS_CHECK([@"damaged" writeToURL:manifest atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    [logoButton(sheet.view, @"Use Automatic") sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(sheet.presentedViewController.viewIfLoaded.window);
    HARNESS_CHECK([((UIAlertController *)sheet.presentedViewController).message hasPrefix:@"Couldn’t update the saved logo choice."]);
    [root dismissViewControllerAnimated:NO completion:nil]; HARNESS_AWAIT(!root.presentedViewController);
    info.chooseLogo(); HARNESS_AWAIT(root.presentedViewController.viewIfLoaded.window);
    nav = (id)root.presentedViewController; sheet = nav.topViewController;
    UIButton *automatic = logoButton(sheet.view, @"Use Automatic");
    HARNESS_CHECK(automatic && !(automatic.accessibilityTraits & UIAccessibilityTraitSelected));
    [automatic sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_AWAIT(sheet.presentedViewController.viewIfLoaded.window);
    HARNESS_CHECK([((UIAlertController *)sheet.presentedViewController).message isEqual:@"Custom logo storage is unavailable."]);
    NSLog(@"[harness] PASS artist logos");
    exit(0);
}
