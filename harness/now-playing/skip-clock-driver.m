#import <Foundation/Foundation.h>
extern NSTimeInterval harnessSkipUptime;
@interface SkipClock : NSObject
+ (SkipClock *)processInfo;
- (NSTimeInterval)systemUptime;
@end
@implementation SkipClock
+ (SkipClock *)processInfo { return [self new]; }
- (NSTimeInterval)systemUptime { return harnessSkipUptime; }
@end
#define NSProcessInfo SkipClock
#include "ArtistSkip.m"
