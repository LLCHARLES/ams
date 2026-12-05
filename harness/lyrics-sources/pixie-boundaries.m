// Production worker with only the optional dylib, filesystem root and network/power policy replaced.
#import "Shared/Lyrics/PixieLyricsQueue.h"
#import "Core/SGDataRoot.h"
#import "Core/SGOptionalWork.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import <dlfcn.h>
#import "../dispatch-clock.h"
static NSURL *root;
static BOOL installed;
static NSUInteger metadataReads;
static void (^onPinCheck)(void);
static void (^onValidation)(NSString *);
void fixtureLedgerValidation(void (^check)(NSString *)) { onValidation=check; }
static BOOL validateTrack(NSString *track) {
    if (onValidation) onValidation(track);
    return SGLyricsIsSpotifyTrackID(track);
}
void fixturePins(dispatch_block_t checked) { onPinCheck=checked; }
static NSNumber *pinned(NSString *track) {
    if (onPinCheck) { onPinCheck(); return @1; }
    return SGLyricsPinnedID(track);
}
NSUInteger fixtureMetadataReads(void) { return metadataReads; }
void fixtureStorage(NSURL *dir) { root=dir; }
static void (^library)(NSArray *,NSString *);
static void listen(BOOL on) {}
static dispatch_block_t libraryRead(void (^done)(NSArray *,NSString *)) { library=done; return ^{}; }
static dispatch_block_t names(NSString *uri,void (^done)(NSDictionary *)) {
    ++metadataReads;
    dispatch_async(dispatch_get_main_queue(),^{done(@{@"uri":uri,@"name":@"Named song",@"artist_name":@"Artist"});});
    return ^{};
}
void fixtureCompanion(NSURL *dir) { installed=YES; root=dir; }
void (^fixtureLibrary(void))(NSArray *,NSString *) { return library; }
void (^fixtureTakeLibrary(void))(NSArray *,NSString *) {
    void (^done)(NSArray *,NSString *)=library;library=nil;return done;
}
void fixtureAnswerLibrary(NSArray *ids,NSString *error) {
    fixtureTakeLibrary()(ids,error);
}
static void *lookup(void *handle,const char *name) {
    if(!installed)return NULL;
    if(!strcmp(name,"SAPNativeDownloadCompletionSetActive"))return (void *)listen;
    if(!strcmp(name,"SAPFetchDownloadedTrackURIs"))return (void *)libraryRead;
    if(!strcmp(name,"SAPFetchDownloadedTrackMetadata"))return (void *)names;
    return NULL;
}
#define SGDataRoot(directory) root
#define SGLyricsPinnedID pinned
#define SGLyricsIsSpotifyTrackID validateTrack
static BOOL policyBlocked;
static NSUInteger blockedChecks;
void fixtureBlockPolicy(void) { policyBlocked=YES; HarnessStartClock(); }
NSUInteger fixtureAdvanceBlocked(void) {
    HarnessAdvanceClock(15*NSEC_PER_SEC);
    return blockedChecks;
}
void fixtureAllowPolicy(void) {
    policyBlocked=NO;
    HarnessStopClock();
    [NSNotificationCenter.defaultCenter postNotificationName:SGOptionalWorkPathChanged object:nil];
}
static BOOL policy(void) { if (policyBlocked) blockedChecks++; return !policyBlocked; }
static NSUInteger playbackChecks;
NSUInteger fixturePlaybackChecks(void) { return playbackChecks; }
static BOOL playbackActive(void) { playbackChecks++; return SGLyricsPlaybackRequestsActive(); }
#define SGLyricsPlaybackRequestsActive playbackActive
#define SGOptionalWorkMayRun(expensive) policy()
#define dispatch_time HarnessTime
#define dispatch_after HarnessAfter
#define dlsym lookup
#import "Shared/Lyrics/PixieLyricsQueue.m"
