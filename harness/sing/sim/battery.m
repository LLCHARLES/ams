// build-sim.sh battery: real player-state handler, worker, ring and motion registration;
// no download, model prediction, hardware, or instrumentation on the render thread.
#import <unistd.h>
#import <stdatomic.h>
#import <pthread.h>
#import "../../harness-fail.h"
enum { indefinite = 1, timed };
static _Atomic(pthread_cond_t *) observed;
static atomic_uint awaitedEntry, timedReturns, timedSignals, indefiniteReturns;
static dispatch_semaphore_t entered;
static void entering(pthread_cond_t *cond, unsigned kind) {
    if (cond == atomic_load(&observed) && atomic_compare_exchange_strong(&awaitedEntry, &kind, 0))
        dispatch_semaphore_signal(entered);
}
static int workerWait(pthread_cond_t *cond, pthread_mutex_t *lock) {
    entering(cond, indefinite);
    int result = pthread_cond_wait(cond, lock);
    if (cond == atomic_load(&observed)) atomic_fetch_add(&indefiniteReturns, 1);
    return result;
}
static int workerTimedWait(pthread_cond_t *cond, pthread_mutex_t *lock, const struct timespec *delay) {
    entering(cond, timed);
    int result = pthread_cond_timedwait_relative_np(cond, lock, delay);
    if (cond == atomic_load(&observed)) {
        atomic_fetch_add(&timedReturns, 1);
        if (!result) atomic_fetch_add(&timedSignals, 1);
    }
    return result;
}
#define pthread_cond_timedwait_relative_np workerTimedWait
#define pthread_cond_wait workerWait
#import "SGSingEngine.m"
#undef pthread_cond_wait
#undef pthread_cond_timedwait_relative_np

static unsigned ticks;
@interface NSTimer (BatteryDelivery)
+ (NSTimer *)batteryTimerWithTimeInterval:(NSTimeInterval)interval repeats:(BOOL)repeats block:(void (^)(NSTimer *))block;
@end
@implementation NSTimer (BatteryDelivery)
+ (NSTimer *)batteryTimerWithTimeInterval:(NSTimeInterval)interval repeats:(BOOL)repeats block:(void (^)(NSTimer *))block {
    HARNESS_CHECK(interval == 0.5 && repeats);
    return [NSTimer scheduledTimerWithTimeInterval:interval repeats:repeats block:^(NSTimer *timer) {
        ++ticks;
        block(timer);
    }];
}
@end

#import "Sing.h"
#import "SGSingLoader.h"
#import "Shared/Player/SpeedPitch.h"
static SGSingSeparator *loaded;
static SGSingSeparator *harnessSeparator(void) { return loaded ?: SGSingLoaderSeparator(); }
static AudioStreamBasicDescription clientFormat;
static BOOL readClientFormat(AudioStreamBasicDescription *format) {
    *format = clientFormat;
    return YES;
}

static _Thread_local BOOL deliverBeforeReturn;
static void submit(dispatch_queue_t queue, dispatch_block_t block) {
    if (!deliverBeforeReturn || queue != dispatch_get_main_queue()) {
        dispatch_async(queue, block);
        return;
    }
    // Main can finish the enqueued callback before the audio thread executes its next statement.
    dispatch_semaphore_t delivered = dispatch_semaphore_create(0);
    dispatch_async(queue, ^{ block(); dispatch_semaphore_signal(delivered); });
    HARNESS_CHECK(!dispatch_semaphore_wait(delivered, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)));
}

// Stand in for the Neural Engine absent from the simulator's compute device list.
#define MLAllComputeDevices() @[NSNull.null]
#define MLNeuralEngineComputeDevice NSNull
#define SGPlayerMusicClientFormat readClientFormat
#define dispatch_async submit
#define SGSingModelURL() (SGSingChosenModel() == SGSingModelLight ? [NSURL fileURLWithPath:@"/mock/separator-light.mlmodelc"] : nil)
#define SGSingModelCurrentState() (SGSingModelURL() ? SGSingModelReady : SGSingModelMissing)
#define SGSingLoaderSeparator() harnessSeparator()
#define scheduledTimerWithTimeInterval batteryTimerWithTimeInterval
#import "Sing.m"
#undef scheduledTimerWithTimeInterval
#undef dispatch_async
#undef SGPlayerMusicClientFormat
#undef MLNeuralEngineComputeDevice
#undef MLAllComputeDevices

static OSStatus tone(void *unused, UInt32 frames, float *l, float *r, UInt32 *sounding) {
    for (UInt32 i = 0; i < frames; ++i) l[i] = r[i] = unused ? *(float *)unused : 0.25f;
    if (sounding) *sounding = frames;
    return noErr;
}

@interface HalfVocal : SGSingSeparator
@property dispatch_semaphore_t started, releasePrediction;
@end
@implementation HalfVocal
- (BOOL)separateLeft:(const float *)left right:(const float *)right vocalsLeft:(float *)vl vocalsRight:(float *)vr error:(NSError **)error {
    if (self.started) {
        dispatch_semaphore_signal(self.started);
        HARNESS_CHECK(!dispatch_semaphore_wait(self.releasePrediction, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)));
    }
    for (unsigned i = 0; i < kSGSingWindowFrames; ++i) {
        vl[i] = 0.5f * left[i];
        vr[i] = 0.5f * right[i];
    }
    return YES;
}
@end

static bool mixed(const float *l, const float *r) {
    for (unsigned i = 0; i < 1024; ++i)
        if (!(fabsf(l[i] - 0.125f) < 1e-6f && fabsf(r[i] - 0.125f) < 1e-6f)) return false;
    return true;
}

static void advance(double seconds) {
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static void until(BOOL (^done)(void), double seconds, NSString *event) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!done()) {
        if (deadline.timeIntervalSinceNow <= 0) HARNESS_FAIL(@"waiting for %@", event);
        advance(0.01);
    }
}

static void atWait(unsigned kind, void (^change)(void)) {
    atomic_store(&awaitedEntry, kind);
    change();
    HARNESS_CHECK(!dispatch_semaphore_wait(entered, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)));
}

static double stallRate(void) {
    atWait(timed, ^{});
    unsigned before = atomic_load(&timedReturns);
    CFTimeInterval start = CACurrentMediaTime();
    advance(1.25);
    return (atomic_load(&timedReturns) - before) / (CACurrentMediaTime() - start);
}

static void checkWorker(void) {
    SGSingEngine *e = SGSingEngineCreate();
    entered = dispatch_semaphore_create(0);
    observed = &e->wake;
    HalfVocal *half = [[HalfVocal alloc] initWithModel:nil];
    atWait(indefinite, ^{ SGSingEngineSetSeparator(e, half); });
    atWait(timed, ^{ SGSingEngineSetOn(e, true); });
    double far = stallRate();
    HARNESS_CHECK(far > 6 && far < 10);
    unsigned signals = timedSignals;
    atWait(indefinite, ^{ SGSingEngineSetPlaybackPaused(e, true); });
    HARNESS_CHECK(timedSignals == signals + 1);
    unsigned returns = indefiniteReturns;
    SGSingEngineSetPlaybackPaused(e, true);
    SGSingEngineSetPaused(e, false);
    SGSingEngineSetOn(e, true);
    SGSingEngineSetSeparator(e, half);
    advance(0.25);
    HARNESS_CHECK(indefiniteReturns == returns);
    atWait(timed, ^{ SGSingEngineSetPlaybackPaused(e, false); });
    HalfVocal *gate = [[HalfVocal alloc] initWithModel:nil];
    gate.started = dispatch_semaphore_create(0);
    gate.releasePrediction = dispatch_semaphore_create(0);
    signals = timedSignals;
    atWait(timed, ^{ SGSingEngineSetSeparator(e, gate); });
    HARNESS_CHECK(timedSignals == signals + 1);
    atWait(indefinite, ^{ SGSingEngineSetSeparator(e, nil); });
    atWait(timed, ^{ SGSingEngineSetSeparator(e, gate); });
    atWait(indefinite, ^{ SGSingEngineSetOn(e, false); });
    atWait(timed, ^{ SGSingEngineSetOn(e, true); });
    atWait(indefinite, ^{ SGSingEngineSetPaused(e, true); });
    float l[1024], r[1024];
    SGSingEngineSetLevel(e, 0);
    SGSingEngineSetPlaybackPaused(e, true);
    SGSingEngineSetPaused(e, false);
    SGSingEngineSetSeparator(e, half);
    for (int n = kSGSingWindowFrames - 1; n > 0; n -= 1024)
        SGSingEngineRender(e, MIN(n, 1024), l, r, tone, NULL);
    SGSingEngineStats stats = SGSingEngineReadStats(e);
    HARNESS_CHECK(stats.played > 0 && stats.written - stats.played == kSGSingWindowFrames - 1 && !stats.windows);
    atWait(timed, ^{ SGSingEngineSetPlaybackPaused(e, false); });
    double near = stallRate();
    HARNESS_CHECK(near > 13 && near <= 17);
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:6];
    do {
        SGSingEngineRender(e, 1024, l, r, tone, NULL);
        if (mixed(l, r)) break;
        advance(1024.0 / kSGSingRate);
    } while (deadline.timeIntervalSinceNow > 0);
    HARNESS_CHECK(mixed(l, r));
    SGSingEngineSetSeparator(e, gate);
    for (int n = 0; n < kSGSingEngineHop + kSGSingWindowFrames; n += 1024)
        SGSingEngineRender(e, 1024, l, r, tone, NULL);
    HARNESS_CHECK(!dispatch_semaphore_wait(gate.started, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)));
    SGSingEngineSetSeparator(e, half);
    SGSingEngineFlush(e);
    float silence = 0;
    SGSingEngineRender(e, 1024, l, r, tone, &silence);
    atWait(timed, ^{ dispatch_semaphore_signal(gate.releasePrediction); });
    for (int n = 0; n < 12; ++n) {
        SGSingEngineRender(e, 1024, l, r, tone, &silence);
        for (int i = 0; i < 1024; ++i) HARNESS_CHECK(l[i] == 0 && r[i] == 0);
    }
    atWait(timed, ^{});
    signals = timedSignals;
    SGSingEngineDestroy(e);
    HARNESS_CHECK(timedSignals == signals + 1);
    e = SGSingEngineCreate();
    observed = &e->wake;
    SGSingEngine *parked = e;
    atWait(indefinite, ^{ SGSingEngineSetSeparator(parked, half); });
    returns = indefiniteReturns;
    dispatch_group_t join = dispatch_group_create();
    dispatch_group_async(join, dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{ SGSingEngineDestroy(parked); });
    HARNESS_CHECK(!dispatch_group_wait(join, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)));
    HARNESS_CHECK(indefiniteReturns == returns + 1);
    observed = NULL;
    NSLog(@"PASS worker far %.1f Hz, corrected one-frame-short %.1f Hz; audible return, generation and control wakes", far, near);
}

// Identity prediction with a switchable ANE error. Only the Core ML file reader is replaced;
// tick(), apply(), the loader and the separator all see the actual failed prediction.
@interface TickModel : MLModel
@property BOOL fails;
@end
@implementation TickModel
- (id<MLFeatureProvider>)predictionFromFeatures:(id<MLFeatureProvider>)input error:(NSError **)error {
    if (self.fails) {
        if (error) *error = [NSError errorWithDomain:@"TickHarness" code:1 userInfo:nil];
        return nil;
    }
    return [[MLDictionaryFeatureProvider alloc] initWithDictionary:@{@"vocals_spectrum":[input featureValueForName:@"spectrum"]} error:error];
}
@end

static void waitUntil(CFAbsoluteTime deadline, BOOL (^done)(void), void (^next)(void)) {
    if (done()) { next(); return; }
    if (CFAbsoluteTimeGetCurrent() >= deadline)
        HARNESS_FAIL(@"loader state %ld, fast %ld, error %@", (long)SGSingLoaderCurrentState(), (long)SGSingLoaderFastState(), SGSingLoaderError());
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 50), dispatch_get_main_queue(), ^{ waitUntil(deadline, done, next); });
}

static void checkBackgroundTick(int windows) {
    loaded = nil;
    SGSingLoaderPurge(@"start tick case");
    __block TickModel *ane;
    __block atomic_uint cpuLoads = 0;
    Method reader = class_getClassMethod(MLModel.class, @selector(modelWithContentsOfURL:configuration:error:));
    IMP stub = imp_implementationWithBlock(^MLModel *(id cls, NSURL *url, MLModelConfiguration *config, NSError **error) {
        TickModel *model = [TickModel alloc];
        if (config.computeUnits != MLComputeUnitsCPUOnly) ane = model;
        else atomic_fetch_add(&cpuLoads, 1);
        return model;
    });
    IMP original = method_setImplementation(reader, stub);
    NSURL *url = SGSingModelURL();
    float *silence = calloc(kSGSingWindowFrames, sizeof(float)), *out = calloc(kSGSingWindowFrames, sizeof(float));
    BOOL (^window)(void) = ^BOOL {
        @autoreleasepool { return [SGSingLoaderSeparator() separateLeft:silence right:silence vocalsLeft:out vocalsRight:out error:nil]; }
    };
    SGSingLoaderSetForeground(YES);
    SGSingLoaderWant(url, YES);
    waitUntil(CFAbsoluteTimeGetCurrent() + 60, ^BOOL { return SGSingLoaderFastState() == SGSingFastReady; }, ^{
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
        HARNESS_CHECK(!sg_active && SGPlayerState().isPlaying && !SGPlayerState().isPaused);
        for (int i = 0; i < windows; i++) HARNESS_CHECK(window());
        ane.fails = YES;
        HARNESS_CHECK(window() == (windows == 0));
        unsigned before = ticks;
        waitUntil(CFAbsoluteTimeGetCurrent() + 10, ^BOOL {
            return sg_neuralFailed && SGSingLoaderFastState() == SGSingFastNone && SGSingLoaderCurrentState() == SGSingLoaderReady;
        }, ^{
            HARNESS_CHECK(ticks > before);
            SGSingLoaderSetForeground(YES);
            HARNESS_CHECK(cpuLoads == 1 + (windows != 0) && window() && !SGSingLoaderSeparator().stats.fast);
            SGSingLoaderPurge(@"end tick case");
            sg_neuralFailed = nil;
            method_setImplementation(reader, original);
            imp_removeBlock(stub);
            free(silence); free(out);
            if (!windows) checkBackgroundTick(20);
            else {
                puts("PASS scheduled background fallback: zero extra CPU loads on probation, one after 20 windows");
                exit(0);
            }
        });
    });
}

extern void HarnessThermal(NSProcessInfoThermalState state);
extern OSStatus HarnessPositionPull(void *, UInt32, float *, float *, UInt32 *);
static SGSingTrackWatcher *watcher;
static SPTPlayerState *player;
static SGSingEngine *engine;
static void report(BOOL paused, double decoded) {
    [player setValue:@(paused) forKey:@"isPaused"];
    [player setValue:@(decoded) forKey:@"positionAsOfTimestamp"];
    [player setValue:NSDate.date forKey:@"timestamp"];
    [watcher playerStateDidChange:player];
}

static void noTicks(void) {
    unsigned before = ticks;
    advance(1.6);
    HARNESS_CHECK(ticks == before);
}

static void nextTick(void) {
    unsigned before = ticks;
    until(^BOOL { return ticks > before; }, 1.5, @"scheduled controller callback");
}

static void checkPrepareBeforeEngine(void) {
    HARNESS_CHECK(!SGSingOn() && !atomic_load(&sg_engine));
    [SGPlayerState() setValue:@YES forKey:@"isPaused"];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:kNeuralReadyOn];
    SGSetEnabled(SGKeySingPrepareAhead, YES);
    dispatch_semaphore_t finish = dispatch_semaphore_create(0);
    Method reader = class_getClassMethod(MLModel.class, @selector(modelWithContentsOfURL:configuration:error:));
    IMP stub = imp_implementationWithBlock(^MLModel *(id cls, NSURL *url, MLModelConfiguration *config, NSError **error) {
        HARNESS_CHECK(!dispatch_semaphore_wait(finish, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)));
        return [TickModel alloc];
    });
    IMP original = method_setImplementation(reader, stub);
    __block NSString *published;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:SGSingChangedNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) { published = SGSingStatusText(); }];
    prepareAhead();
    NSString *preparing = SGL(@"settings.karaoke.status.off_preparing", @"Off · preparing for the Neural Engine");
    until(^BOOL { return [published isEqualToString:preparing]; }, 2, @"published prepare-ahead");
    dispatch_semaphore_signal(finish);
    until(^BOOL { return SGSingLoaderPreparingSeconds() < 0; }, 3, @"prepare-ahead completion");
    HARNESS_CHECK([published isEqualToString:SGL(@"common.off", @"Off")] && !atomic_load(&sg_engine));
    noTicks();
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    method_setImplementation(reader, original);
    imp_removeBlock(stub);
    SGSetEnabled(SGKeySingPrepareAhead, NO);
    puts("PASS prepare-ahead publishes final Off without an engine, then parks");
}

static OSStatus chainTone(void *context, UInt32 frames, AudioBufferList *data, UInt32 *sounding) {
    return tone(context, frames, data->mBuffers[0].mData, data->mBuffers[1].mData, sounding);
}

static void localRender(void) {
    float l[32], r[32];
    struct { AudioBufferList list; AudioBuffer second; } buffers = {{2, {{1, sizeof l, l}}}, {1, sizeof r, r}};
    stage(32, &buffers.list, chainTone, NULL);
}

static void checkPausedReconnect(void) {
    HARNESS_CHECK(player.isPaused && !SGSingHeldLead());
    unsigned before = ticks;
    __block SGSingState published = -1;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:SGSingChangedNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) { published = SGSingCurrentState(); }];
    AudioUnit output = (AudioUnit)&clientFormat;
    clientFormat = (AudioStreamBasicDescription){.mSampleRate = 48000, .mFormatID = kAudioFormatLinearPCM,
        .mChannelsPerFrame = 2, .mBitsPerChannel = 32, .mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsNonInterleaved};
    musicOutputChanged(output);
    localRender();
    until(^BOOL { return published == SGSingStateFailed; }, 2, @"published refused format");
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        clientFormat.mSampleRate = kSGSingRate;
        deliverBeforeReturn = YES;
        musicOutputChanged(output);
        deliverBeforeReturn = NO;
    });
    until(^BOOL { return published == SGSingStateWaiting; }, 2, @"paused supported-format publication");
    HARNESS_CHECK(ticks == before);
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    puts("PASS paused format reconnect publishes Ready without a watch tick");
}

static void checkModelReselection(void) {
    Method reader = class_getClassMethod(MLModel.class, @selector(modelWithContentsOfURL:configuration:error:));
    IMP stub = imp_implementationWithBlock(^MLModel *(id cls, NSURL *url, MLModelConfiguration *config, NSError **error) {
        return [TickModel alloc];
    });
    IMP original = method_setImplementation(reader, stub);
    watcher = [SGSingTrackWatcher new];
    player = SGPlayerState();
    report(NO, 0);
    SGSetSingLevel(0);
    SGSetSingSpatial(NO);
    SGSetSingOn(YES);
    engine = atomic_load(&sg_engine);
    atomic_store(&sg_formatTaken, true);
    until(^BOOL { return sg_refused == kElsewhere && !SGSingEngineOn(engine); }, 5, @"remote before model selection");
    HARNESS_CHECK(SGSingHeldLead() == 0);
    SGSetSingChosenModel(SGSingModelFull);
    HARNESS_CHECK(SGSingOn() && SGSingCurrentState() == SGSingStateNoModel);
    noTicks();
    localRender();
    SGSetSingChosenModel(SGSingModelLight);
    HARNESS_CHECK(!sg_refused && SGSingEngineOn(engine));
    until(^BOOL { return SGSingEngineSeparating(engine); }, 3, @"separation on the reselected model");
    SGSetSingOn(NO);
    SGSingLoaderPurge(@"end model reselection case");
    until(^BOOL { return SGSingLoaderOutstanding() == 0; }, 3, @"model loads finished before restoring Core ML");
    method_setImplementation(reader, original);
    imp_removeBlock(stub);
    puts("PASS reselecting the installed model after local return enables separation without another player report or mic toggle");
}

static void checkWatch(NSSet *listeners) {
    loaded = [[HalfVocal alloc] initWithModel:nil];
    watcher = [SGSingTrackWatcher new];
    player = SGPlayerState();
    report(NO, 0);
    SGSetSingSpatialSound(1, 0, 5, 100);
    SGSetSingSpatial(YES);
    SGSetSingLevel(0);
    SGSetSingOn(YES);
    engine = atomic_load(&sg_engine);
    atomic_store(&sg_formatTaken, true);
    NSSet *both = [NSSet setWithArray:@[@"gestures", @"sing"]], *gestures = [NSSet setWithObject:@"gestures"];
    HARNESS_CHECK([listeners isEqual:both]);
    float l[1024], r[1024];
    CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + 6;
    do {
        SGSingEngineRender(engine, 1024, l, r, tone, NULL);
        if (mixed(l, r)) break;
        localRender();
        advance(1024.0 / kSGSingRate);
    } while (CFAbsoluteTimeGetCurrent() < deadline);
    HARNESS_CHECK(mixed(l, r));
    double lead = SGSingHeldLead();
    HARNESS_CHECK(lead > 0.05);
    observed = &engine->wake;
    atWait(timed, ^{});
    atWait(indefinite, ^{ report(YES, 10); });
    HARNESS_CHECK(SGSingHeldLead() == lead);
    HARNESS_CHECK([listeners isEqual:gestures]);
    atWait(timed, ^{ report(NO, 10); });
    HARNESS_CHECK(SGSingHeldLead() == lead);
    SGSingEngineRender(engine, 1024, l, r, tone, NULL);
    HARNESS_CHECK(mixed(l, r));
    HARNESS_CHECK([listeners isEqual:both]);
    HarnessThermal(NSProcessInfoThermalStateSerious);
    until(^BOOL { return SGSingCurrentState() == SGSingStateHot; }, 2, @"thermal hold");
    HARNESS_CHECK([listeners isEqual:gestures]);
    HarnessThermal(NSProcessInfoThermalStateNominal);
    until(^BOOL { return SGSingCurrentState() != SGSingStateHot; }, 2, @"cooling");
    HARNESS_CHECK([listeners isEqual:both]);
    observed = NULL;
    SGKaraokeSeek(0);
    report(YES, 0);
    __block SGSingState announced = -1;
    __block NSString *publishedText;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:SGSingChangedNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) { announced = SGSingCurrentState(); publishedText = SGSingStatusText(); }];
    SGSetSingOn(NO);
    SGSetSingOn(YES);
    HARNESS_CHECK(announced == SGSingStateWaiting && !SGSingHeldLead());
    noTicks();
    SGSetSingSpatial(NO);
    SGSetSingLevel(1);
    HARNESS_CHECK([publishedText isEqualToString:SGL(@"settings.karaoke.status.as_sung", @"As sung")]);
    noTicks();
    float v, a;
    SGSingReadLevels(&v, &a, 1);
    nextTick();
    until(^BOOL { return sg_resting; }, 2, @"lines viewer expiry");
    noTicks();
    HarnessThermal(NSProcessInfoThermalStateSerious);
    until(^BOOL { return announced == SGSingStateHot; }, 2, @"published thermal hold");
    noTicks();
    SGSingReadLevels(&v, &a, 1);
    HarnessThermal(NSProcessInfoThermalStateNominal);
    nextTick();
    until(^BOOL { return sg_resting; }, 2, @"viewer expiry after cooling");
    noTicks();
    report(NO, 0);
    nextTick();
    advance(1.6);
    report(YES, 0);
    noTicks();
    noTicks();
    report(NO, 0);
    advance(2.6);
    HARNESS_CHECK(!sg_elsewhere && sg_resting && SGSingHeldLead() == 0);
    until(^BOOL { return sg_refused == kElsewhere; }, 2, @"remote output");
    HARNESS_CHECK([listeners isEqual:gestures] && announced == SGSingStateFailed);
    localRender();
    until(^BOOL { return !sg_elsewhere && sg_resting; }, 1.5, @"local output returning without a report");
    until(^BOOL { return sg_refused == kElsewhere; }, 5, @"remote output again before switching off");
    HARNESS_CHECK(!SGSingHeldLead());
    SGSetSingOn(NO);
    noTicks();
    localRender();
    SGSetSingLevel(0);
    SGSetSingOn(YES);
    HARNESS_CHECK(announced != SGSingStateFailed && SGSingEngineSeparating(engine));
    puts("PASS local playback while parked separates immediately on re-arm");
    SGSetSingLevel(1);
    report(YES, 0);
    interrupted(YES, @"battery test");
    localRender();
    noTicks();
    report(NO, 0);
    advance(1.5);
    HARNESS_CHECK(sg_interrupted);
    interrupted(YES, @"new interruption");
    localRender();
    nextTick();
    HARNESS_CHECK(sg_interrupted);
    advance(1);
    localRender();
    until(^BOOL { return !sg_interrupted; }, 1.5, @"render-only interruption end");
    report(YES, 0);
    noTicks();
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    puts("PASS engaged pause, final parked statuses, viewer expiry, thermal re-arm, interruption and As sung remote return");
}

static void checkHandback(void) {
    float l[1024], r[1024];
    for (int mode = 0; mode < 3; ++mode) {
        SGSetSingOn(YES);
        SGSetSingSpatial(YES);
        SGKaraokeSeek(20000);
        report(NO, 20);
        SGSingEngineRender(engine, 441, l, r, HarnessPositionPull, NULL);
        double small = SGSingHeldLead();
        HARNESS_CHECK(small > 0 && small < 0.05);
        if (!mode) SGSetSingOn(NO);
        if (mode == 1) SGSetSingSpatial(NO);
        if (mode == 2) {
            HarnessThermal(NSProcessInfoThermalStateSerious);
            until(^BOOL { return sg_hot; }, 2, @"heat with lead");
        }
        report(YES, 20.02);
        nextTick();
        HARNESS_CHECK(SGSingHeldLead() == small && !SGSingCommandRead().at);
        if (mode == 2) {
            HarnessThermal(NSProcessInfoThermalStateNominal);
            until(^BOOL { return !sg_hot; }, 2, @"cool for handback");
        }
    }
    for (int route = 0; route <= 1; ++route) {
        SGSetSingOn(YES);
        SGSetSingSpatial(YES);
        SGKaraokeSeek(20000);
        report(NO, 20);
        for (int i = 0; i < 10; ++i) SGSingEngineRender(engine, 441, l, r, HarnessPositionPull, NULL);
        HARNESS_CHECK(fabs(SGSingHeldLead() - 0.1) < 1e-9);
        SGSetSingOn(NO);
        if (route) {
            report(NO, 20.2);
            routeChanged(AVAudioSessionRouteChangeReasonOldDeviceUnavailable);
        } else report(YES, 20.2);
        double landed = SGSingCommandRead().target;
        HARNESS_CHECK(fabs(landed - 20.1) < (route ? 0.005 : 0.0001) && !SGSingHeldLead());
        report(NO, landed);
        SGSingEngineRender(engine, 441, l, r, HarnessPositionPull, NULL);
        HARNESS_CHECK(fabs(l[0] * 0x1p23 - landed * kSGSingRate) <= 1 && r[0] == l[0]);
    }
    puts("PASS retained sub-threshold lead off/rest/hot; pause and route seek and resume at the heard frame");
}

static void checkLandings(void) {
    SGSetSingOn(YES);
    SGSetSingSpatial(YES);
    report(YES, 0);
    noTicks();
    for (int timeout = 0; timeout <= 1; ++timeout) {
        SGKaraokeSeek(10000);
        // The first main-queue reconciliation cannot run before B supersedes A.
        dispatch_semaphore_t issued = dispatch_semaphore_create(0);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
            SGKaraokeSeek(30000);
            dispatch_semaphore_signal(issued);
        });
        HARNESS_CHECK(!dispatch_semaphore_wait(issued, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)));
        if (!timeout) report(YES, 10);
        unsigned before = ticks;
        advance(4.3);
        float l[441], r[441];
        SGSingEngineRender(engine, 441, l, r, tone, NULL);
        HARNESS_CHECK(ticks > before && !SGSingHeldLead() && SGSingCommandRead().target == 30 && SGSingCommandRead().at);
        if (!timeout) report(YES, 30);
        else until(^BOOL { return !SGSingCommandRead().at; }, 2, @"B's timeout, without a report");
        SGSingEngineRender(engine, 441, l, r, tone, NULL);
        HARNESS_CHECK(SGSingHeldLead() > 0);
        SGKaraokeSeek(0);
        report(YES, 0);
        noTicks();
    }
    puts("PASS superseding parked seeks keep cap until current landing or its own scheduled timeout");
}

void HarnessSingBattery(NSSet *listeners) {
    SGSetSingOn(NO);
    SGSetSingChosenModel(SGSingModelLight);
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) {
            [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) {
                checkPrepareBeforeEngine();
                checkModelReselection();
                [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
                checkWorker();
                checkWatch(listeners);
                checkHandback();
                checkLandings();
                checkPausedReconnect();
                report(NO, 0);
                checkBackgroundTick(0);
            }];
        }];
}
