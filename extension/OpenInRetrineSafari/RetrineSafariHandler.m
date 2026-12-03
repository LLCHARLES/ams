#import <Foundation/Foundation.h>

@interface RetrineSafariHandler : NSObject <NSExtensionRequestHandling>
@end

@implementation RetrineSafariHandler
- (void)beginRequestWithExtensionContext:(NSExtensionContext *)context {
    [context completeRequestReturningItems:@[] completionHandler:nil];
}
@end
