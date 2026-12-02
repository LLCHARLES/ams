// MotionSources.m's cancellable walk, for sources whose animated artwork store hands out tickets (SGMotionTicket.m);
// build.sh compiles this only where that file exists. Its delayed lookup uses the production ticket's cancellation
// contract; a cancelled consumer is not called when the shared lookup finishes.
#import "Shared/AnimatedArtwork/SGMotionTicket.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "../motion/no-recording-lookup.h"
#import "../album-covers/automatic-stills.h"
NSDictionary *SGAlbumCoverChoice(NSString *uri, NSError **error) {
    return [uri isEqual:@"spotify:album:0000000000000000000099"] ? @{@"kind":@"edition", @"storefront":@"us", @"id":@"42"} : nil;
}
SGMotionTicket *SGAlbumCoverResolve(NSString *uri, CGFloat pixels, void (^done)(NSURL *)) {
    if (!SGAlbumCoverChoice(uri, nil)) return nil;
    SGMotionTicket *ticket = [SGMotionTicket new];
    dispatch_async(dispatch_get_main_queue(), ^{ if (!ticket.cancelled) done(nil); });
    return ticket;
}

dispatch_block_t SGSpotifyMetadataRequestAllowConstrained(NSString *path, NSData *body, BOOL allow, SGSpotifyMetadataReply done) {
    HARNESS_FAIL(@"unexpected Spotify album metadata request: %@", path);
}

static NSMutableArray<SGMotionTicket *> *sg_backgroundTickets;
NSArray<SGMotionTicket *> *SGRHarnessMotionTickets(void) { return sg_backgroundTickets ?: @[]; }

SGMotionTicket *SGMotionRequestClip(NSString *uri, NSURL *canvas, NSString *artist, NSString *album, CGFloat pixels,
                                   void (^done)(NSURL *file, NSString *source)) {
    return SGMotionRequestSongClip(uri, canvas, artist, album, nil, pixels, done);
}
SGMotionTicket *SGMotionRequestSongClip(NSString *uri, NSURL *canvas, NSString *artist, NSString *album, NSString *song, CGFloat pixels,
                                       void (^done)(NSURL *file, NSString *source)) {
    SGMotionTicket *ticket = [SGMotionTicket new];
    NSString *scenario = NSProcessInfo.processInfo.environment[@"HARNESS_SCENARIO"];
    if ([scenario isEqual:@"background"] || [scenario hasPrefix:@"cold-"]) {
        if (!sg_backgroundTickets) sg_backgroundTickets = [NSMutableArray array];
        [sg_backgroundTickets addObject:ticket];
        if ([scenario isEqual:@"background"]) return ticket;
    }
    SGMotionClipFor(uri, canvas, artist, album, pixels, ^(NSURL *file, NSString *source) {
        if (!ticket.cancelled) done(file, source);
    });
    return ticket;
}

SGMotionTicket *SGMotionRequestAlbumSongClip(NSString *uri, NSURL *canvas, NSString *artist, NSString *album, NSString *song,
                                           NSString *albumURI, CGFloat pixels, void (^done)(NSURL *, NSString *)) {
    SGMotionTicket *choice = SGAlbumCoverResolve(albumURI, pixels, ^(NSURL *file) { done(file, SGAlbumCoverSource); });
    if (choice) { choice.selectedCover = YES; return choice; }
    return SGMotionRequestSongClip(uri, canvas, artist, album, song, pixels, done);
}
