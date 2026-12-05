// SGLosslessEngine.m's capture against a recording that changes under it: a render call that saw the last
// recording armed must not carry its fill into a shorter one, nor write past the buffer. The engine file is
// included whole so its static capture state can be set up exactly; run under AddressSanitizer by capture-race.sh.
#ifndef ONLY_GUARD
#import <AudioToolbox/AudioToolbox.h>
#import <UIKit/UIKit.h>
#import "../harness-fail.h"
static int captureClock(useconds_t delay);
static OSStatus testOpen(CFURLRef url, ExtAudioFileRef *file);
static OSStatus testSeek(ExtAudioFileRef file, SInt64 at);
static OSStatus testRead(ExtAudioFileRef file, UInt32 *frames, AudioBufferList *buffers);
static long testPark(dispatch_semaphore_t wake, dispatch_time_t delay);
static void testAsync(dispatch_queue_t q, dispatch_block_t b);
static void interleaveSkip(void);
#define SG_RING_READ_INTERLEAVE interleaveSkip
#define usleep captureClock
#define ExtAudioFileOpenURL testOpen
#define ExtAudioFileSeek testSeek
#define ExtAudioFileRead testRead
#define dispatch_time(now, ns) ((uint64_t)(ns))
#define dispatch_semaphore_wait testPark
#define dispatch_async testAsync
#endif
#import "../../tweak/Sources/Shared/Lossless/SGLosslessEngine.m"
#undef usleep
#undef ExtAudioFileOpenURL
#undef ExtAudioFileSeek
#undef ExtAudioFileRead
#undef dispatch_time
#undef dispatch_semaphore_wait
#undef dispatch_async

static _Atomic uint64_t sourceEpoch = 1;
static SGPlayerSourceSelector installedSelector;
void SGPlayerSetSourceSelector(SGPlayerSourceSelector select) { atomic_fetch_add(&sourceEpoch, 1); installedSelector = select; }
uint64_t SGPlayerSourceEpoch(void) { return atomic_load(&sourceEpoch); }

static int failures;
#define CHECK(ok, ...) do { BOOL _ok = (ok); printf("%s ", _ok ? "  ok  " : "  FAIL"); printf(__VA_ARGS__); printf("\n"); if (!_ok) failures++; } while (0)

static AudioUnit const kUnit = (AudioUnit)0x1;
static float left[512], right[512];

static void renderOnce(double sourceFrame) {
    struct { AudioBufferList list; AudioBuffer second; } buffers = {{2, {{1, sizeof left, left}}}, {1, sizeof right, right}};
    selector(kUnit, 1, sourceFrame, 44100, 512, &buffers.list);
}

#ifndef ONLY_GUARD
#include "engine-checks.inc"
#endif

int main(int argc, char **argv) {
    @autoreleasepool {
        // A render call left a fill from a 4 s recording behind a 1 s one: the next call must not write on.
        uint32_t length = 44100;
        sg_cap = malloc(length * sizeof(float));
        sg_capLength = length;
        atomic_store(&sg_capFill, length + 1000);
        sg_capNext = 1000; sg_capEpoch = 1; sg_capUnit = kUnit;
        atomic_store(&sg_capState, kArmed);
        renderOnce(1000);
        CHECK(atomic_load(&sg_capFill) == length + 1000, "a fill past the length writes nothing and stays put");
        free(sg_cap);
        sg_cap = NULL;
#ifndef ONLY_GUARD
        NSString *directory = @(argv[1]);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            @autoreleasepool { runEngineChecks(directory); }
            puts("PASS capture, token/epoch races, decoder faults, handoff, EOF, cancellation and batch refill");
            exit(failures ? 1 : 0);
        });
        dispatch_main();
#endif
        printf("\n%s: %d failed\n", failures ? "FAILED" : "all passed", failures);
        return failures ? 1 : 0;
    }
}
