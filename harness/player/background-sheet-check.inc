extern NSArray *SGRHarnessMotionTickets(void);
static void moveVolumeFinger(UITouch *finger, CGPoint to, dispatch_block_t arrived);
- (void)runColdBackground {
    BOOL colors = [scenario() isEqual:@"cold-colors"];
    SGRPlayerBackgroundKind initial = colors ? SGRPlayerBackgroundColours : SGRPlayerBackgroundStill;
    __block SGRArtworkField *field;
    __block UIViewController *replacement;
    NSArray *originalUnits = _units;
    __block UIView *planeHost, *preview;
    SGRDeferredPhoto *photo = [SGRDeferredPhoto new];
    __block BOOL imported = NO;
    id video = [NSClassFromString(@"_TtC22NowPlaying_ElementsKit14VideoElementUI") new];
    void (^pick)(SGRPlayerBackgroundKind) = ^(SGRPlayerBackgroundKind kind) { SGRSelectPlayerBackground(kind, nil, nil); };
    seedWallpaper();
    __block BOOL photoReady = NO;
    __block void (^latePoster)(CGImageRef, CMTime, NSError *);
    Method generator = class_getInstanceMethod(AVAssetImageGenerator.class, @selector(generateCGImageAsynchronouslyForTime:completionHandler:));
    __block IMP generate;
    SGRPlayerLoadPhoto(^(BOOL available) { HARNESS_CHECK(available); photoReady = YES; });
    runScript(@[
        @[PLAYER_GATE(photoReady && SGRPlayerIsVisible() && self.window.isKeyWindow && UIApplication.sharedApplication.applicationState == UIApplicationStateActive), ^{
            field = SGRPlayerField();
            HARNESS_CHECK(field.flows == colors && !field.fluid && !sg_canvasServed);
            pick(SGRPlayerBackgroundBlack);
            HARNESS_CHECK(SGRPlayerArtworkBackground() == initial);
            [video videoSurfaceDidAttachVideo:nil];
            pick(SGRPlayerBackgroundAnimated);
            HARNESS_CHECK(SGRHarnessMotionTickets().count == 0);
        }],
        @[@0, ^{
            [video videoSurfaceDidDetachVideo:nil];
            HARNESS_CHECK(SGRHarnessMotionTickets().count == 0);
        }],
        @[@0, ^{
            HARNESS_CHECK(SGRHarnessMotionTickets().count > 0);
        }],
        @[PLAYER_GATE(fieldCovered() && [(AVPlayer *)[motionView() valueForKey:@"_player"] rate] > 0), ^{
            AVPlayer *playing = [motionView() valueForKey:@"_player"];
            pick(SGRPlayerBackgroundAnimated);
            HARNESS_CHECK(playing == [motionView() valueForKey:@"_player"] && playing.rate > 0);
            pick(initial);
            HARNESS_CHECK(!field.fluid && field.flows == colors && !SGRPlayerMotionShowing());
            pick(SGRPlayerBackgroundVisualiser);
        }],
        @[PLAYER_GATE(SGRHarnessReading() && visualiserView().superview == field), ^{
            pick(SGRPlayerBackgroundPhoto);
            UIView *wall = field.subviews.lastObject;
            HARNESS_CHECK(SGRPlayerBackdropShowing() && field.backdropCovered && fieldCovered());
            HARNESS_CHECK([colorName([(UIImageView *)firstOfClass(wall, @"UIImageView") image]) isEqual:@"green"]);
            HARNESS_CHECK(!SGRHarnessReading() && !self->_covers.layer.mask);
            pick(SGRPlayerBackgroundVisualiser);
            pick(SGRPlayerBackgroundBlack);
            pick(SGRPlayerBackgroundAnimated);
        }],
        @[PLAYER_GATE(fieldCovered() && motionView().superview == field && self->_covers.layer.mask), ^{
            pick(SGRPlayerBackgroundBlack);
            HARNESS_CHECK(field.backdropCovered && fieldCovered() && SGRPlayerBackdropShowing());
            HARNESS_CHECK(!self->_covers.layer.mask && !SGRPlayerMotionShowing());
            HARNESS_CHECK([field.subviews.lastObject.backgroundColor isEqual:UIColor.blackColor]);
            pick(SGRPlayerBackgroundAnimated);
        }],
        @[PLAYER_GATE(fieldCovered() && !field.backdropCovered && self->_covers.layer.mask), ^{
            pick(SGRPlayerBackgroundPhoto);
            HARNESS_CHECK(field.backdropCovered && !self->_covers.layer.mask);
            replacement = [_TtC21NowPlaying_ScrollImpl27NPVBackgroundViewController new];
            replacement.view.frame = self.window.bounds;
            NSMutableArray *units = [originalUnits mutableCopy];
            NSUInteger backgroundIndex = [units indexOfObjectIdenticalTo:self->_background];
            HARNESS_CHECK(backgroundIndex != NSNotFound);
            units[backgroundIndex] = replacement;
            self->_units = units;
            [self.window.rootViewController.view addSubview:replacement.view];
            [self layOut];
            HARNESS_CHECK(SGRPlayerField() != field && SGRPlayerField().backdropCovered);
            pick(initial);
            HARNESS_CHECK(!SGRPlayerField().covered && !SGRPlayerBackdropShowing() && SGRPlayerField().flows == colors);
            generate = method_setImplementation(generator, imp_implementationWithBlock(
                ^(id receiver, CMTime time, void (^done)(CGImageRef, CMTime, NSError *)) { latePoster = done; }));
            pick(SGRPlayerBackgroundAnimated);
        }],
        @[PLAYER_GATE(latePoster != nil), ^{
            imp_removeBlock(method_setImplementation(generator, generate));
            pick(SGRPlayerBackgroundBlack);
            latePoster(solid(UIColor.redColor).CGImage, kCMTimeZero, nil);
        }],
        @[@0, ^{
            HARNESS_CHECK(SGRPlayerBackdropShowing() && !SGRPlayerMotionShowing() && !self->_covers.layer.mask);
            SGRArtworkField *retained = SGRPlayerField();
            HARNESS_CHECK(retained.superview == replacement.view);
            [replacement.view removeFromSuperview];
            HARNESS_CHECK(retained && !retained.window);
            pick(SGRPlayerBackgroundVisualiser);
            SGRHarnessSetTrack(@"spotify:track:detached", imageURI(@"bbbb"), NO);
            HARNESS_CHECK(!visualiserView() && !SGRHarnessReading());
            [self.window.rootViewController.view addSubview:replacement.view];
            [self layOut];
            HARNESS_CHECK(visualiserView().superview == retained && visualiserView().window);

            [replacement.view removeFromSuperview];
            self->_units = originalUnits;
            [self layOut];
            HARNESS_CHECK(SGRPlayerField() == field && !field.backdropCovered);
            planeHost = self->_background.view.superview;
            [self->_background.view removeFromSuperview];
            pick(SGRPlayerBackgroundPhoto);
            HARNESS_CHECK(!field.window && !firstOfClass(field, @"SGRPlayerBackdropView"));
            preview = SGRPlayerBackdropPreview();
            HARNESS_CHECK([colorName([(UIImageView *)firstOfClass(preview, @"UIImageView") image]) isEqual:@"green"]);
            SGRPlayerPickPhoto(self.window.rootViewController, ^(BOOL stored) { HARNESS_CHECK(stored); imported = YES; });
        }],
        @[PLAYER_GATE([self.window.rootViewController.presentedViewController isKindOfClass:PHPickerViewController.class] &&
                      !self.window.rootViewController.presentedViewController.transitionCoordinator), ^{
            PHPickerViewController *picker = (id)self.window.rootViewController.presentedViewController;
            [picker.delegate picker:picker didFinishPicking:@[(id)photo]];
            photo.complete(solid(UIColor.blueColor), nil);
        }],
        @[PLAYER_GATE(imported), ^{
            HARNESS_CHECK([colorName([(UIImageView *)firstOfClass(preview, @"UIImageView") image]) isEqual:@"blue"]);
            HARNESS_CHECK(SGRPlayerField() == field && !field.window);
            HARNESS_CHECK(!firstOfClass(field, @"SGRPlayerBackdropView") && !field.backdropCovered);
            [planeHost addSubview:self->_background.view];
            [self->_background viewDidLayoutSubviews];
            UIView *wall = firstOfClass(field, @"SGRPlayerBackdropView");
            HARNESS_CHECK(wall.window && field.backdropCovered &&
                [colorName([(UIImageView *)firstOfClass(wall, @"UIImageView") image]) isEqual:@"blue"]);
            NSLog(@"[harness] %@ checks: 1 of 1 right -- PASS", scenario());
            exit(0);
        }],
    ], 0);
}

static SGModRow *shownRow(SGModPage *page, NSString *title) {
    for (NSArray<SGModRow *> *rows in [page valueForKey:@"shown"])
        for (SGModRow *row in rows) if ([row.title isEqual:title]) return row;
    return nil;
}

- (void)runPhotoOrdering {
    UIViewController *root = self.window.rootViewController;
    NSURL *file = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"PlayerPhoto.jpg"];
    // Only the initial disk read is empty. Keep and inspect the real atomic file written by the provider.
    Method read = class_getClassMethod(UIImage.class, @selector(imageWithContentsOfFile:));
    IMP original = method_getImplementation(read);
    IMP missing = imp_implementationWithBlock(^UIImage *(Class type, NSString *path) {
        if ([path isEqual:file.path]) return nil;
        return ((UIImage *(*)(id, SEL, id))original)(type, @selector(imageWithContentsOfFile:), path);
    });
    method_setImplementation(read, missing);
    __block BOOL diskDone = NO, olderDone = NO;
    __block SGModPage *page;
    __block NSUInteger published = 0;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:SGRPlayerPhotoDidChangeNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) { published++; }];
    SGRDeferredPhoto *older = [SGRDeferredPhoto new], *newer = [SGRDeferredPhoto new], *replace = [SGRDeferredPhoto new];
    SGRDeferredPhoto *last = [SGRDeferredPhoto new];
    SGRDeferredPhoto *written = [SGRDeferredPhoto new], *failed = [SGRDeferredPhoto new];
    __block BOOL writeDelivered = NO, failureDelivered = NO;
    __block IMP observedWrite;
    UIButton *anchor = [UIButton new];
    [root.view addSubview:anchor];
    dispatch_block_t open = SGRPlayerBackgroundPresentation(anchor, ^BOOL(UIView *source) { return source == anchor; });
    PHPickerViewController *(^picker)(void) = ^{ return (PHPickerViewController *)page.navigationController.presentedViewController; };
    BOOL (^pickerUp)(void) = ^BOOL { return [picker() isKindOfClass:PHPickerViewController.class] && !picker().transitionCoordinator; };
    void (^finish)(SGRDeferredPhoto *) = ^(SGRDeferredPhoto *result) {
        [picker().delegate picker:picker() didFinishPicking:result ? @[(id)result] : @[]];
    };
    if ([scenario() isEqual:@"sheet-photo-sound"]) {
        __block AVPlayer *playing;
        runScript(@[
            @[PLAYER_GATE(self.window.isKeyWindow && SGRPlayerIsVisible()), ^{
                SGRSelectPlayerBackground(SGRPlayerBackgroundAnimated, nil, nil);
                open();
            }],
            @[PLAYER_GATE(fieldCovered() && [(AVPlayer *)[motionView() valueForKey:@"_player"] rate] > 0 &&
                          root.presentedViewController && !root.presentedViewController.transitionCoordinator), ^{
                page = (id)((UINavigationController *)root.presentedViewController).topViewController;
                playing = [motionView() valueForKey:@"_player"];
                shownRow(page, @"Background").chosen(SGRPlayerBackgroundPhoto);
            }],
            @[PLAYER_GATE(pickerUp()), ^{ finish(newer); }],
            @[PLAYER_GATE(!picker() && newer.complete), ^{
                method_setImplementation(read, original);
                imp_removeBlock(missing);
                SGPlayerMenuSetAnimatedArtwork(YES);
            }],
            @[PLAYER_GATE(playing == [motionView() valueForKey:@"_player"] && playing.rate > 0), ^{
                published = 0;
                newer.complete(solid(UIColor.blueColor), nil);
            }],
            @[PLAYER_GATE(published == 1), ^{
                SGRPlayerBackgroundKind kind = SGRPlayerBackground();
                if (kind != SGRPlayerBackgroundAnimated)
                    HARNESS_FAIL(@"photo publication replaced Animated with %@", kind == SGRPlayerBackgroundPhoto ? @"Photo" : @(kind));
                HARNESS_CHECK(playing == [motionView() valueForKey:@"_player"]);
                HARNESS_CHECK([colorName([UIImage imageWithContentsOfFile:file.path]) isEqual:@"blue"]);
            }],
            @[PLAYER_GATE(playing.rate > 0), ^{
                HARNESS_CHECK(SGRPlayerBackground() == SGRPlayerBackgroundAnimated);
                HARNESS_CHECK(playing == [motionView() valueForKey:@"_player"]);
                [NSNotificationCenter.defaultCenter removeObserver:observer];
                NSLog(@"[harness] sheet-photo-sound checks: 1 of 1 right -- PASS");
                exit(0);
            }],
        ], 0);
        return;
    }
    runScript(@[
        @[PLAYER_GATE(self.window.isKeyWindow && SGRPlayerIsVisible()), ^{ open(); }],
        @[PLAYER_GATE(root.presentedViewController && !root.presentedViewController.transitionCoordinator), ^{
            page = (id)((UINavigationController *)root.presentedViewController).topViewController;
            SGRSelectPlayerBackground(SGRPlayerBackgroundPhoto, page, nil);
            SGRSelectPlayerBackground(SGRPlayerBackgroundBlack, page, nil);
            SGRSelectPlayerBackground(SGRPlayerBackgroundPhoto, page, nil);
            SGRSelectPlayerBackground(SGRPlayerBackgroundBlack, page, nil);
            UIViewController *leaving = [UIViewController new];
            [page addChildViewController:leaving];
            [page.view addSubview:leaving.view];
            SGRSelectPlayerBackground(SGRPlayerBackgroundPhoto, leaving, nil);
            [leaving.view removeFromSuperview];
            [leaving removeFromParentViewController];
            SGRPlayerLoadPhoto(^(BOOL available) { HARNESS_CHECK(!available); diskDone = YES; });
        }],
        @[PLAYER_GATE(diskDone), ^{
            method_setImplementation(read, original);
            imp_removeBlock(missing);
            HARNESS_CHECK(SGRPlayerBackground() == SGRPlayerBackgroundBlack && !picker());
            shownRow(page, @"Background").chosen(SGRPlayerBackgroundPhoto);
        }],
        @[PLAYER_GATE(pickerUp()), ^{
            open();
            HARNESS_CHECK(root.presentedViewController == page.navigationController && !picker().presentedViewController);
            finish(nil);
        }],
        @[PLAYER_GATE(!picker()), ^{
            HARNESS_CHECK(SGRPlayerBackground() == SGRPlayerBackgroundBlack);
            SGRPlayerPickPhoto(page, ^(BOOL stored) { HARNESS_CHECK(!stored); olderDone = YES; });
        }],
        @[PLAYER_GATE(pickerUp()), ^{ finish(older); }],
        @[PLAYER_GATE(!picker() && older.complete), ^{ shownRow(page, @"Background").chosen(SGRPlayerBackgroundPhoto); }],
        @[PLAYER_GATE(pickerUp()), ^{ finish(newer); }],
        @[PLAYER_GATE(!picker() && newer.complete), ^{
            SGRSelectPlayerBackground(SGRPlayerBackgroundBlack, page, nil);
            published = 0;
            newer.complete(solid(UIColor.blueColor), nil);
        }],
        @[PLAYER_GATE(published == 1), ^{
            HARNESS_CHECK(SGRPlayerBackground() == SGRPlayerBackgroundBlack);
            older.complete(solid(UIColor.redColor), nil);
        }],
        @[PLAYER_GATE(olderDone), ^{
            HARNESS_CHECK(published == 1 && [colorName([UIImage imageWithContentsOfFile:file.path]) isEqual:@"blue"]);
            shownRow(page, @"Background").chosen(SGRPlayerBackgroundPhoto);
            UIImageView *wall = (id)firstOfClass(SGRPlayerField().subviews.lastObject, @"UIImageView");
            HARNESS_CHECK(SGRPlayerField().backdropCovered && [colorName(wall.image) isEqual:@"blue"]);
            shownRow(page, @"Choose Photo").action();
        }],
        @[PLAYER_GATE(pickerUp()), ^{ finish(replace); }],
        @[PLAYER_GATE(!picker() && replace.complete), ^{ replace.complete(solid(UIColor.greenColor), nil); }],
        @[PLAYER_GATE(published == 2), ^{
            UIImageView *wall = (id)firstOfClass(SGRPlayerField().subviews.lastObject, @"UIImageView");
            HARNESS_CHECK(SGRPlayerField().backdropCovered && [colorName(wall.image) isEqual:@"green"]);
            HARNESS_CHECK([colorName([UIImage imageWithContentsOfFile:file.path]) isEqual:@"green"]);
            shownRow(page, @"Choose Photo").action();
        }],
        @[PLAYER_GATE(pickerUp()), ^{ finish(last); }],
        @[PLAYER_GATE(!picker() && last.complete), ^{
            shownRow(page, @"Background").chosen(SGRPlayerBackgroundBlack);
            last.complete(solid(UIColor.yellowColor), nil);
        }],
        @[PLAYER_GATE(published == 3), ^{
            HARNESS_CHECK(SGRPlayerBackground() == SGRPlayerBackgroundBlack && [colorName([UIImage imageWithContentsOfFile:file.path]) isEqual:@"yellow"]);
            shownRow(page, @"Background").chosen(SGRPlayerBackgroundPhoto);
            SGRPlayerPickPhoto(page, ^(BOOL stored) { HARNESS_CHECK(stored); writeDelivered = YES; });
        }],
        @[PLAYER_GATE(pickerUp()), ^{ finish(written); }],
        @[PLAYER_GATE(written.complete && !picker()), ^{
            SGRPlayerPickPhoto(page, ^(BOOL stored) { HARNESS_CHECK(!stored); failureDelivered = YES; });
        }],
        @[PLAYER_GATE(pickerUp()), ^{
            dispatch_semaphore_t committed = dispatch_semaphore_create(0);
            SEL save = @selector(writeToURL:options:error:);
            Method writer = class_getInstanceMethod(NSData.class, save);
            IMP write = method_getImplementation(writer);
            observedWrite = imp_implementationWithBlock(^BOOL(NSData *data, NSURL *url, NSDataWritingOptions options, NSError **error) {
                BOOL ok = ((BOOL (*)(id, SEL, id, NSDataWritingOptions, NSError **))write)(data, save, url, options, error);
                if (ok && [url isEqual:file]) dispatch_semaphore_signal(committed);
                return ok;
            });
            method_setImplementation(writer, observedWrite);
            written.complete(solid(UIColor.magentaColor), nil);
            HARNESS_CHECK(dispatch_semaphore_wait(committed, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
            // The earlier JPEG is committed, but its main-thread publication cannot have run in this turn.
            finish(failed);
            method_setImplementation(writer, write);
            failed.complete(nil, [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError userInfo:nil]);
        }],
        @[PLAYER_GATE(failureDelivered && writeDelivered), ^{
            imp_removeBlock(observedWrite);
            UIView *wall = SGRPlayerField().subviews.lastObject;
            HARNESS_CHECK(published == 4 && [colorName([(UIImageView *)firstOfClass(wall, @"UIImageView") image]) isEqual:@"magenta"]);
            HARNESS_CHECK([colorName([UIImage imageWithContentsOfFile:file.path]) isEqual:@"magenta"]);
            [NSNotificationCenter.defaultCenter removeObserver:observer];
            NSLog(@"[harness] sheet-photo checks: 1 of 1 right -- PASS");
            exit(0);
        }],
    ], 0);
}

- (void)runBackgroundSheet {
    UIViewController *root = self.window.rootViewController;
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [root.view addSubview:button];
    __block BOOL current = YES;
    dispatch_block_t open = SGRPlayerBackgroundPresentation(button, ^BOOL(UIView *view) { return current && view == button; });
    __block SGModPage *page;
    __block __weak UIViewController *dismissed;
    __block CGPoint grab;
    __block UITouch *swipe;
    __block UIViewController *reopened;
    __block BOOL moved, returned;
    __block CGPoint thumbPoint;
    __block UISlider *trackedSlider;
    __block UITouch *sliderFinger;
    UISlider *(^touchableSlider)(void) = ^UISlider *{
        for (UITableViewCell *cell in page.tableView.visibleCells) {
            UISlider *slider = (id)firstOfClass(cell, @"SGModSlider");
            if (!slider) continue;
            CGRect thumb = [slider thumbRectForBounds:slider.bounds trackRect:[slider trackRectForBounds:slider.bounds] value:slider.value];
            thumbPoint = [slider convertPoint:CGPointMake(CGRectGetMidX(thumb), CGRectGetMidY(thumb)) toView:self.window];
            if ([[self.window hitTest:thumbPoint withEvent:nil] isDescendantOfView:slider]) return slider;
        }
        return nil;
    };
    void (^pick)(NSString *, NSString *) = ^(NSString *title, NSString *choice) {
        SGModRow *row = shownRow(page, title);
        HARNESS_CHECK(row && [row.menu containsObject:choice]);
        row.chosen([row.menu indexOfObject:choice]);
    };
    runScript(@[
        @[PLAYER_GATE(SGRPlayerIsVisible() && self.window.isKeyWindow), ^{ open(); [button removeFromSuperview]; }],
        @[@0, ^{ HARNESS_CHECK(!root.presentedViewController); [root.view addSubview:button]; open(); current = NO; }],
        @[@0, ^{ HARNESS_CHECK(!root.presentedViewController); current = YES; open(); open(); }],
        @[PLAYER_GATE(root.presentedViewController && !root.presentedViewController.transitionCoordinator), ^{
            UINavigationController *nav = (id)root.presentedViewController;
            page = (id)nav.topViewController;
            HARNESS_CHECK([page.title isEqual:@"Background & Visualizer"] && page.view.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
            HARNESS_CHECK(nav.sheetPresentationController.prefersGrabberVisible && !nav.sheetPresentationController.largestUndimmedDetentIdentifier);
            HARNESS_CHECK([nav.sheetPresentationController.selectedDetentIdentifier isEqual:UISheetPresentationControllerDetentIdentifierMedium]);
            HARNESS_CHECK(shownRow(page, @"Background").menu.count == 7 && !shownRow(page, @"Speed"));
            pick(@"Background", @"Animated");
            pick(@"Song without a clip", @"Fluid");
            HARNESS_CHECK(shownRow(page, @"Keep background still") && shownRow(page, @"Speed") && !shownRow(page, @"Shuffle styles"));
            if (shownRow(page, @"Style")) {
                pick(@"Style", @"Smooth");
                HARNESS_CHECK(shownRow(page, @"Grain"));
                pick(@"Style", @"Light");
                HARNESS_CHECK(!shownRow(page, @"Grain"));
            }
            pick(@"Song without a clip", @"Visualizer");
            HARNESS_CHECK(shownRow(page, @"Shuffle styles") && !shownRow(page, @"Keep background still") && !SGRPlayerVisualiserShowing());
            pick(@"Visualizer style", @"Poster");
            HARNESS_CHECK(shownRow(page, @"Halftone") && !shownRow(page, @"Whole line"));
            [nav.sheetPresentationController animateChanges:^{ nav.sheetPresentationController.selectedDetentIdentifier = UISheetPresentationControllerDetentIdentifierLarge; }];
            [page revealRowTitled:@"Print strength"];
            open();
            HARNESS_CHECK(!nav.presentedViewController);
        }],
        @[PLAYER_GATE(!page.tableView.hasUncommittedUpdates && touchableSlider()), ^{
            trackedSlider = touchableSlider();
            sliderFinger = SGHarnessTouchDown(self.window, thumbPoint);
        }],
        @[PLAYER_GATE(trackedSlider.tracking), ^{
            thumbPoint.x += trackedSlider.value < (trackedSlider.maximumValue + trackedSlider.minimumValue) / 2 ? 20 : -20;
            SGHarnessTouchMove(sliderFinger, thumbPoint);
            SGRSetVisualiserStyle(@"builtin:cut");
            HARNESS_CHECK(trackedSlider.tracking && shownRow(page, @"Halftone") && !shownRow(page, @"Whole line"));
            SGHarnessTouchUp(sliderFinger, thumbPoint);
            trackedSlider = nil;
            sliderFinger = nil;
        }],
        @[PLAYER_GATE(shownRow(page, @"Whole line") && !shownRow(page, @"Halftone")), ^{
            dismissed = page;
            HARNESS_CHECK([page accessibilityPerformEscape]);
            page = nil;
        }],
        @[PLAYER_GATE(!root.presentedViewController && !dismissed), ^{ open(); }],
        @[PLAYER_GATE(root.presentedViewController.viewIfLoaded.window && !root.presentedViewController.transitionCoordinator), ^{
            reopened = root.presentedViewController;
            UINavigationBar *bar = ((UINavigationController *)reopened).navigationBar;
            grab = [bar convertPoint:CGPointMake(CGRectGetMidX(bar.bounds), CGRectGetMidY(bar.bounds)) toView:self.window];
            swipe = SGHarnessTouchDown(self.window, grab);
            moveVolumeFinger(swipe, CGPointMake(grab.x, grab.y + 75), ^{ moved = YES; });
        }],
        @[PLAYER_GATE(moved), ^{
            UINavigationBar *bar = ((UINavigationController *)reopened).navigationBar;
            HARNESS_CHECK([bar convertPoint:CGPointMake(CGRectGetMidX(bar.bounds), CGRectGetMidY(bar.bounds)) toView:self.window].y > grab.y);
            open();
            moveVolumeFinger(swipe, grab, ^{ SGHarnessTouchUp(swipe, grab); returned = YES; });
        }],
        @[PLAYER_GATE(returned && !reopened.transitionCoordinator), ^{
            HARNESS_CHECK(root.presentedViewController == reopened && !reopened.presentedViewController);
            SGHarnessDrag(self.window, grab, CGPointMake(grab.x, CGRectGetMaxY(self.window.bounds) - 2), 0.25);
        }],
        @[PLAYER_GATE(!root.presentedViewController), ^{ open(); }],
        @[PLAYER_GATE(root.presentedViewController && !root.presentedViewController.transitionCoordinator), ^{
            HARNESS_CHECK(root.presentedViewController != reopened);
            HARNESS_CHECK(SGRPlayerIsVisible());
            NSLog(@"[harness] background-sheet checks: 1 of 1 right -- PASS");
            exit(0);
        }],
    ], 0);
}
