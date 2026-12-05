// Drive the real display link, timer and renderer. Only Spotify's reports/position are scripted.
#import "Shared/Player/SpeedPitch.h"
#import "Redesigned/Lyrics/LyricsTools.h"
#import "Settings/SGModPage.h"
@interface SGRKaraokeView (TimedIdleCheck)
- (void)tick;
- (void)playerStateDidReport:(id)state;
@end
@interface SGTimedIdleView : SGRKaraokeView
@property (nonatomic) NSUInteger ticks;
@property (nonatomic) double collapseClock;
@end
@implementation SGTimedIdleView
- (void)tick {
    self.ticks++;
    BOOL open = [[self valueForKey:@"openBreak"] integerValue] == 1;
    [super tick];
    if (open && [[self valueForKey:@"openBreak"] integerValue] < 0)
        self.collapseClock = [[self valueForKey:@"clock"] doubleValue];
}
@end

static void timedIdleChecks(UIWindow *window) {
    extern id SGPlayerState(void);
    extern void SGHarnessPause(BOOL);
    SGHarnessPlayingTrack = @"timed-idle";
    SGKaraokeLine *line = sungLine(0, @"whole line");
    line.timing = SGKaraokeTimingLine;
    line.end = 20000;
    SGKaraokeLine *words = sungLine(30000, @"moving word");
    words.timing = SGKaraokeTimingWords;
    words.words.lastObject.end = words.end = 35000;
    SGKaraokeKeepLines(SGHarnessPlayingTrack, @[line, words]);
    SGHarnessStartClock(12000, 1, -1, 0);
    UIViewController *root = [UIViewController new];
    window.rootViewController = root;
    [window makeKeyAndVisible];
    SGTimedIdleView *view = [[SGTimedIdleView alloc] initWithFrame:CGRectMake(0, 0, 360, 540)];
    [root.view addSubview:view];
    autoTick(view);
    // Connecting the scene can replace the link installed when the view entered its window.
    BOOL settled = extrasWait(^BOOL { return !view.hidden && ((CADisplayLink *)[view valueForKey:@"link"]).paused; });
    CADisplayLink *link = [view valueForKey:@"link"];
    check(settled, [NSString stringWithFormat:@"advancing whole line parks after settlement (link %@, %lu ticks, clock %@, visible %d)",
                    link ? @"installed" : @"absent", (unsigned long)view.ticks, [view valueForKey:@"clock"], !view.hidden]);
    if (!settled) { [view removeFromSuperview]; return; }
    NSUInteger ticks = view.ticks;
    for (int i = 0; i < 4; i++) {
        [view playerStateDidReport:SGPlayerState()];
        extern void LyricsAfterDisplayFrames(dispatch_block_t);
        __block BOOL frames = NO;
        LyricsAfterDisplayFrames(^{ frames = YES; });
        check(extrasWait(^BOOL { return frames; }), @"display opportunities arrived while the lyrics were parked");
    }
    check(view.ticks == ticks, @"zero display callbacks across four advancing reports inside the same static line");

    // Land on the settled line, then switch speed as a cover hold does, without a report.
    SGHarnessStartClock(16500, 1, -1, 0);
    [view playerStateDidReport:SGPlayerState()];
    check(extrasWait(^BOOL { return link.paused && [[view valueForKey:@"clock"] doubleValue] >= 16500; }),
          @"1x deadline armed before the cover hold");
    SGHarnessStartClock(SGKaraokePositionMs(), 2, -1, 0);
    [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerSpeedDidChangeNotification object:nil];
    check(extrasWait(^BOOL { return [[view valueForKey:@"openBreak"] integerValue] == 1; }),
          @"2x cover hold shows the break before the old 1x deadline");

    // Sing can retain lead even with its switch off. The output flush below changes only the
    // position read from the same state: its six seconds of held audio are no longer subtracted.
    extern double SGHarnessHeldLead;
    SGHarnessHeldLead = 6;
    SGHarnessStartClock(21000, 1, -1, 0);
    [view playerStateDidReport:SGPlayerState()];
    check(extrasWait(^BOOL { return SGKaraokePositionMs() >= 17200 && [[view valueForKey:@"openBreak"] integerValue] < 0; }),
          @"held audio leaves the line lit before the flush");
    SGHarnessHeldLead = 0;
    check(extrasWait(^BOOL { return [[view valueForKey:@"openBreak"] integerValue] == 1; }) && SGKaraokePositionMs() < 26000,
          @"Sing flush shows the break without a report, before the held clock would reach it");

    // External scrub into the instrumental. No more reports: CA runs the dots, the page must
    // wake itself for their half-second collapse and then start the next line's word sweep.
    SGHarnessStartClock(27000, 1, -1, 0);
    [view playerStateDidReport:SGPlayerState()];
    check(extrasWait(^BOOL { return [[view valueForKey:@"openBreak"] integerValue] == 1 && link.paused; }),
          @"seek into the break installs the dots and parks the link");
    view.collapseClock = -1;
    check(extrasWait(^BOOL { return view.collapseClock >= 0; }),
          @"break collapses before the next line without another player report");
    double clock = view.collapseClock;
    check(clock >= 29500 && clock < 30000, @"break collapse is on its own displayed timestamp");
    UIView *(^row)(void) = ^UIView *{ return [view valueForKey:@"shown"][@1]; };
    check(extrasWait(^BOOL { return (row().accessibilityTraits & UIAccessibilityTraitSelected) != 0; }),
          @"word line selected at the end of the break");
    ticks = view.ticks;
    check(extrasWait(^BOOL { return view.ticks >= ticks + 4; }) && !link.paused && link.preferredFrameRateRange.maximum == 120,
          @"word sweep receives successive frames at the full-rate preference");
    BOOL keepAwake = SGRLyricsKeepAwakeOn();
    SGModRow *awake = SGRLyricsKeepAwakeRow();
    awake.changed(YES);
    extern BOOL SGHarnessAwake;
    check(SGHarnessAwake, @"timed sheet holds the screen before pause");
    SGHarnessPause(YES);
    check(extrasWait(^BOOL { return link.paused; }), @"stationary word sweep calms down on pause");
    NSUInteger pausedTicks = view.ticks;
    check(extrasWait(^BOOL { return !SGHarnessAwake; }) && pausedTicks == view.ticks,
          @"paused timed sheet releases its screen hold without ticking");
    SGKaraokeLine *lead = sungLine(0, @"lead");
    lead.end = 1000;
    lead.backing = sungLine(500, @"harmony");
    lead.backing.end = 5000;
    SGKaraokeLine *response = sungLine(2000, @"response");
    response.end = 6000;
    SGKaraokeKeepLines(SGHarnessPlayingTrack, @[lead, response]);
    [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:SGHarnessPlayingTrack];
    for (NSNumber *position in @[@3000, @5500, @3000]) {
        SGHarnessStartClock(position.doubleValue, 0, -1, 0);
        [SGPlayerState() setValue:@(position.doubleValue / 1000) forKey:@"positionAsOfTimestamp"];
        [view playerStateDidReport:SGPlayerState()];
        BOOL overlap = position.integerValue == 3000;
        check(extrasWait(^BOOL {
            NSDictionary *shown = [view valueForKey:@"shown"];
            return [view valueForKey:@"lines"] == SGKaraokeLinesForTrack(SGHarnessPlayingTrack) &&
                (([shown[@0] accessibilityTraits] & UIAccessibilityTraitSelected) != 0) == overlap &&
                ([shown[@1] accessibilityTraits] & UIAccessibilityTraitSelected) && link.paused;
        }), @"paused seek preserves overlapping backing and lead selection on the replacement sheet");
    }
    UIScrollView *scroll = [view valueForKey:@"scroll"];
    [scroll.delegate scrollViewWillBeginDragging:scroll];
    check(!link.paused, @"dragging wakes the lyrics link");
    SGHarnessPause(NO);
    [view tick];
    SGHarnessPause(YES);
    check(extrasWait(^BOOL { return link.paused && SGHarnessAwake && [[view valueForKey:@"plainRelease"] isValid]; }),
          @"outgoing timed sheet is paused within its awake grace period");
    NSDate *deadline = [[view valueForKey:@"plainRelease"] fireDate];
    extern BOOL SGHarnessLoadFailed;
    SGHarnessLoadFailed = YES;
    SGHarnessPlayingTrack = @"failed-during-grace";
    SGKaraokeKeepLines(SGHarnessPlayingTrack, nil);
    SGHarnessPause(YES);
    check(extrasWait(^BOOL { return ![[view valueForKey:@"loadFailure"] isHidden] && !SGHarnessAwake; }),
          @"replacement track shows Retry without holding the screen");
    if (deadline) {
        __block BOOL elapsed = NO;
        NSTimer *witness = [[NSTimer alloc] initWithFireDate:deadline interval:0 repeats:NO block:^(NSTimer *timer) {
            extern void LyricsAfterDisplayFrames(dispatch_block_t);
            LyricsAfterDisplayFrames(^{ elapsed = YES; });
        }];
        [NSRunLoop.mainRunLoop addTimer:witness forMode:NSRunLoopCommonModes];
        check(extrasWait(^BOOL { return elapsed; }) && !SGHarnessAwake,
              @"the outgoing timed pause deadline cannot reacquire the failed page's screen hold");
    }
    SGHarnessLoadFailed = NO;
    [view removeFromSuperview];
    awake.changed(keepAwake);
    SGHarnessPause(NO);
}
