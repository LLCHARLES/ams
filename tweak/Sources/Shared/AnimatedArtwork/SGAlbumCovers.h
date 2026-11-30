#import "AnimatedArtwork.h"

// Main-thread API. Capture the Spotify album URI when opening the menu, not when the
// picker or sheet returns. Never pass a page title in place of a missing identity.
#define SGAlbumCoverChanged @"app.retrine.albumCover.changed" // object: affected URI, after commit
#define SGAlbumCoverSource @"choice"
NSDictionary *SGAlbumCoverChoice(NSString *albumURI, NSError **error);
// nil ticket: Automatic (no callback). Otherwise done receives a leased playable URL
// or nil (selected but unavailable); retain that URL, not just its path, while reading.
SGMotionTicket *SGAlbumCoverResolve(NSString *albumURI, CGFloat pixels, void (^done)(NSURL *file));
// Rows: id, storefront, title; year, trackCount, artwork (URL template) when known.
// nil means query failed; an empty array means no matching animated releases.
void SGAlbumCoverEditions(NSString *artist, NSString *album, void (^done)(NSArray<NSDictionary *> *rows));

// Begin before requesting any asynchronous picker/edition work. One edit per URI;
// starting its replacement, removing, or clearing invalidates outstanding work.
// Use one terminal action per edit. Observe progress.fractionCompleted; cancel on
// dismissal. Completion runs on main, including cancellation, with nil on success.
// Cancellation: NSUserCancelledError. An unavailable edition: NSURLErrorResourceUnavailable.
// Provider, filesystem and AVFoundation errors preserve their domains for the sheet.
@interface SGAlbumCoverEdit : NSObject
+ (instancetype)beginForAlbum:(NSString *)albumURI;
@property (nonatomic, readonly) NSProgress *progress;
- (void)cancel;
- (void)importProvider:(NSItemProvider *)provider typeIdentifier:(NSString *)type done:(void (^)(NSError *))done;
- (void)selectEdition:(NSDictionary *)row done:(void (^)(NSError *))done;
@end
BOOL SGAlbumCoverRemove(NSString *albumURI, NSError **error);
BOOL SGAlbumCoverRemoveAll(NSError **error);
void SGAlbumCoverUsage(void (^done)(NSUInteger count, uint64_t bytes, NSError *error));

// A Photos crop shares the lifetime of its immutable master. nil for download-store files.
NSURL *SGAlbumCoverCropURL(NSURL *master, CGFloat ratio);
void SGAlbumCoverMakeCrop(NSURL *master, NSURL *crop, CGFloat ratio, void (^done)(NSURL *file));
