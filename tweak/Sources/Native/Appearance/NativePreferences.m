#import "NativePreferences.h"
#import "Core/SGPrefs.h"

void SGObserveNativePreferences(void (^refresh)(void)) {
    static NSMutableArray<void (^)(void)> *readers;
    if (!readers) {
        readers = [NSMutableArray array];
        void (^update)(void) = ^{
            SGPrefsChanged();
            for (void (^reader)(void) in readers) reader();
        };
        [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil
            usingBlock:^(NSNotification *note) {
                if (NSThread.isMainThread) update();
                else dispatch_async(dispatch_get_main_queue(), update);
            }];
    }
    [readers addObject:[refresh copy]];
    refresh();
}
