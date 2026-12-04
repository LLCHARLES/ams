#define SG_PLAYER_REPORT_FIXTURE
#import "Shared/Player/PlayerState.x"
#import "artwork.h"

extern void harnessAcceptState(SPTPlayerState *snapshot);
static dispatch_block_t onRaw;
static void publish(SPTPlayerState *snapshot) { harnessAcceptState(snapshot); if (onRaw) onRaw(); }

void harnessReportState(id source, SPTPlayerState *snapshot) {
    report(source, snapshot, YES);
}

static void barrier(dispatch_semaphore_t semaphore) {
    HARNESS_CHECK(!dispatch_semaphore_wait(semaphore,dispatch_time(DISPATCH_TIME_NOW,HarnessWaitSeconds*(int64_t)NSEC_PER_SEC)));
}
@interface ConflictPlayer : NSObject
@property SPTPlayerState *state;
@end
@implementation ConflictPlayer
@end
static SPTPlayerState *projected;
static SPTPlayerState *fixtureLens(id player,SPTPlayerState *raw) { return projected; }

void platformChecks(void) {
    id sink = [NSObject new], otherSink = [NSObject new];
    ConflictPlayer *p = [ConflictPlayer new]; id other = [NSObject new];
    SPTPlayerState *ordinary = harnessState(@"spotify:track:ordinary",@"Ordinary");
    __block NSUInteger calls = 0;
    __block id last;
    SGPlatformPresentation display = ^(id receiver,id player,id shown){ calls++; last = shown; };
    platformCallback(sink,p,ordinary,display); drainMain();
    check(calls == 1 && last == ordinary,@"one real presentation without a DJ lens");
    projected = harnessState(@"spotify:track:projected",@"Projected");
    SGSetPlayerStateLens(fixtureLens);
    __block BOOL originalReturned = NO, rawAfterOriginal = NO;
    onRaw = ^{ rawAfterOriginal = originalReturned; };
    platformCallback(sink,p,ordinary,^(id r,id player,id shown){ display(r,player,shown); originalReturned = YES; }); drainMain();
    onRaw = nil;
    check(rawAfterOriginal,@"raw observers run after Spotify's original handler even with the lens installed");
    check(calls == 2 && last == projected,@"real main writer presents the projection inline exactly once");
    SGSetPlayerStateLens(NULL);
    dispatch_semaphore_t returned = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        platformCallback(otherSink,other,ordinary,^(id r,id source,id raw){});
        dispatch_semaphore_signal(returned);
    });
    barrier(returned); drainMain(); SGRetellPlayerState(); drainMain();
    check(calls == 2 && SGPublishedPlayer() == other,@"off-main replacement cannot borrow the former player's main sink");
    SPTPlayerState *bLater = harnessState(@"spotify:track:b-later",@"Later");
    SPTPlayerState *cEarlier = harnessState(@"spotify:track:c-earlier",@"Earlier");
    p.state = harnessState(@"spotify:track:live",@"Live reconciliation");
    [bLater setValue:[NSDate dateWithTimeIntervalSince1970:20] forKey:@"timestamp"];
    [cEarlier setValue:[NSDate dateWithTimeIntervalSince1970:10] forKey:@"timestamp"];
    dispatch_semaphore_t enteredB = dispatch_semaphore_create(0), releaseB = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        platformCallback(otherSink,p,bLater,^(id r,id source,id raw){ dispatch_semaphore_signal(enteredB); barrier(releaseB); });
        dispatch_semaphore_signal(returned);
    });
    barrier(enteredB); platformCallback(sink,p,cEarlier,display);
    dispatch_semaphore_signal(releaseB); barrier(returned); drainMain(); drainMain();
    check(SGPlayerState() == p.state && last == p.state,@"earlier ticket with later timestamp reconciles through the live player");
    for (NSUInteger mode=0;mode<3;mode++) {
        id mainSink = [NSObject new], coreSink = [NSObject new], player = [NSObject new];
        id cPlayer = mode == 2 ? [NSObject new] : player;
        id a = harnessState(@"spotify:track:a",@"A"), b = harnessState(@"spotify:track:b",@"B"), c = harnessState(@"spotify:track:c",@"C");
        dispatch_semaphore_t entered = dispatch_semaphore_create(0), release = dispatch_semaphore_create(0), returned = dispatch_semaphore_create(0);
        __block id displayed;
        __block NSUInteger coreOnMain = 0;
        __block BOOL interpose = NO;
        SGPlatformPresentation core = ^(id receiver,id source,id shown) {
            if (NSThread.isMainThread) { coreOnMain++; return; }
            dispatch_semaphore_signal(entered); barrier(release); displayed = shown;
        };
        SGPlatformPresentation store = ^(id receiver,id source,id shown) { displayed = shown; };
        SGPlatformPresentation main = ^(id receiver,id source,id shown) {
            if (interpose) {
                interpose = NO;
                SGRetellPlayerState();
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
                    platformCallback(coreSink,player,b,core); dispatch_semaphore_signal(returned);
                });
                barrier(entered);
                platformCallback(mainSink,cPlayer,c,store);
                if (mode == 1) { dispatch_semaphore_signal(release); barrier(returned); }
            }
            displayed = shown;
        };
        platformCallback(mainSink,player,a,main);
        drainMain();
        uint64_t serial = SGPlayerPublicationSerial();
        interpose = YES;
        SGRetellPlayerState();
        if (mode != 1) { dispatch_semaphore_signal(release); barrier(returned); }
        drainMain(); drainMain();
        check(displayed == c && SGPlayerState() == c && SGPlayerPublicationSerial() == serial+1 && !coreOnMain,
              @"overlapping writers reconcile to C without re-publishing B or moving its receiver to main");
    }
}
