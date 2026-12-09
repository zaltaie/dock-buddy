// A recording aid for the sandboxed test copy only: it draws its windows as the front ones
// while another app keeps the keyboard. Loaded with DYLD_INSERT_LIBRARIES; never part of the app.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
static BOOL yes(id self, SEL _cmd) { return YES; }
static void force(Class c, NSString *name) {
    SEL s = NSSelectorFromString(name);
    Method m = class_getInstanceMethod(c, s);
    if (m) method_setImplementation(m, (IMP)yes);
}
static void announce(void) {
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc postNotificationName:NSApplicationDidBecomeActiveNotification object:NSApp];
    for (NSWindow *w in NSApp.windows) {
        [nc postNotificationName:NSWindowDidBecomeKeyNotification object:w];
        [nc postNotificationName:NSWindowDidBecomeMainNotification object:w];
        [w.contentView.superview setNeedsDisplay:YES];
        [w displayIfNeeded];
    }
}
__attribute__((constructor)) static void stage(void) {
    if (!getenv("DOCKBUDDY_SANDBOX")) return;
    for (NSString *n in @[@"isKeyWindow", @"isMainWindow", @"hasKeyAppearance", @"hasMainAppearance", @"_hasKeyAppearance", @"_hasMainAppearance", @"_isKeyWindow", @"_hasActiveAppearance", @"hasActiveAppearance"]) force(NSWindow.class, n);
    force(NSApplication.class, @"isActive");
    for (int i = 1; i <= 8; i++)
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * 0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ announce(); });
    // And whenever a window is added or loses its place.
    [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidResignKeyNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { announce(); }];
    [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { announce(); }];
}
