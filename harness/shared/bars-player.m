#import "bars-player.h"

@implementation SPTPlayerTrack
@end
@implementation SPTPlayerState
@end
static SPTPlayerState *state;
static NSHashTable *observers;
SPTPlayerState *SGPlayerState(void) { return state; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {
    if (!observers) observers = [NSHashTable weakObjectsHashTable];
    [observers addObject:observer];
}
NSString *SGURIString(id value) { return [value isKindOfClass:NSURL.class] ? [value absoluteString] : value; }
void SGRFixturePlayingTrack(NSString *uri) {
    SPTPlayerTrack *track = [SPTPlayerTrack new];
    [track setValue:uri forKey:@"URI"];
    state = [SPTPlayerState new];
    [state setValue:track forKey:@"track"];
    [state setValue:@YES forKey:@"isPlaying"];
    for (id observer in observers.allObjects) [observer playerStateDidChange:state];
}
NSNotificationName const SGRAccentDidChangeNotification = @"FixtureAccentChange";
