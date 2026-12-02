#import <AVFoundation/AVFoundation.h>

@interface MeasuredCoverPlayer : AVQueuePlayer
@end
@interface MeasuredCoverLooper : AVPlayerLooper
@end
#ifdef COVER_EXTRA_GRAPH
#define AVPlayerLooper MeasuredCoverLooper
#endif
#define AVQueuePlayer MeasuredCoverPlayer
