#if __has_include("Shared/AnimatedArtwork/SGAlbumCovers.h")
#import "../album-covers/automatic-stills.h"

NSDictionary *SGAlbumCoverChoice(NSString *uri, NSError **error) { return nil; }
SGMotionTicket *SGAlbumCoverResolve(NSString *uri, CGFloat pixels, void (^done)(NSURL *)) { return nil; }
#endif
