#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import "../harness-fail.h"

static NSUInteger loads, unloads;
static void loadService(id self, SEL cmd) { loads++; }
static void unloadService(id self, SEL cmd) { unloads++; }
static BOOL active(id self, SEL cmd, id state, id product) { return YES; }
BOOL SGRedesignedUI(void) { return getenv("NATIVE") == NULL; }

static Class mode, service;
__attribute__((constructor(101))) static void spotify(void) {
    mode = objc_allocateClassPair(NSObject.class, "_TtC32ReinventFree_ReinventFreeNpvImpl26NowPlayingReinventFreeMode", 0);
    if (getenv("MODE")) class_addMethod(mode, @selector(isActiveFor:productState:), (IMP)active,
        [NSString stringWithFormat:@"%s@:@@", @encode(BOOL)].UTF8String);
    objc_registerClassPair(mode);
    service = objc_allocateClassPair(NSObject.class, "_TtC32ReinventFree_ReinventFreeNpvImpl22ReinventFreeNpvService", 0);
    class_addMethod(service, @selector(load), (IMP)loadService, "v@:");
    if (!getenv("INCOMPLETE")) class_addMethod(service, @selector(unload), (IMP)unloadService, "v@:");
    objc_registerClassPair(service);
}

@protocol FreeMode <NSObject>
- (BOOL)isActiveFor:(id)state productState:(id)product;
@end
@protocol Service <NSObject>
- (void)load;
- (void)unload;
@end

int main(void) { @autoreleasepool {
    id<Service> a = [service new], b = [service new];
    BOOL native = getenv("NATIVE") != NULL;
    BOOL old = getenv("MODE") != NULL;
    if (old) HARNESS_CHECK([(id<FreeMode>)[mode new] isActiveFor:nil productState:nil] == native);
    [a load];
    if (getenv("INCOMPLETE")) {
        HARNESS_CHECK(loads == 1 && ![a respondsToSelector:@selector(unload)]);
    } else {
        [b unload];
        HARNESS_CHECK(unloads == 1);
        [a load];
        [a unload];
        [a unload];
        HARNESS_CHECK(loads == (native || old ? 2u : 0u));
        HARNESS_CHECK(unloads == (native || old ? 3u : 1u));
        [a unload];
        HARNESS_CHECK(unloads == (native || old ? 4u : 2u));
    }
    puts("Free player mode selection and service lifecycle: PASS");
    return 0;
} }
