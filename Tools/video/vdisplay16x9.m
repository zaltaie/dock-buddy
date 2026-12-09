// A temporary Retina display for App Store captures on a Mac whose screen isn't Retina.
// It adds a 1440 x 900 pt HiDPI display (3840 x 2160 px) beside the main one, prints its id and
// bounds, and removes it when this process ends (Ctrl-C, kill, or after the given minutes).
// Uses CoreGraphics' CGVirtualDisplay, a private class (as DeskPad and BetterDisplay do), so it's
// a capture tool only and never part of the app.
//
//   clang -fobjc-arc -framework Foundation -framework CoreGraphics vdisplay.m -o vdisplay
//   ./vdisplay 20 &
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

@interface CGVirtualDisplayDescriptor : NSObject
@property (retain) dispatch_queue_t queue;
@property (retain) NSString *name;
@property unsigned int maxPixelsWide;
@property unsigned int maxPixelsHigh;
@property CGSize sizeInMillimeters;
@property unsigned int productID;
@property unsigned int vendorID;
@property unsigned int serialNum;
@property (copy) void (^terminationHandler)(id, id);
@end

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned int)width height:(unsigned int)height refreshRate:(double)refreshRate;
@end

@interface CGVirtualDisplaySettings : NSObject
@property unsigned int hiDPI;
@property (retain) NSArray *modes;
@end

@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@property (readonly) CGDirectDisplayID displayID;
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        double minutes = argc > 1 ? atof(argv[1]) : 20;
        CGVirtualDisplayDescriptor *descriptor = [CGVirtualDisplayDescriptor new];
        descriptor.queue = dispatch_get_main_queue();
        descriptor.name = @"Video Capture";
        descriptor.maxPixelsWide = 3840;
        descriptor.maxPixelsHigh = 2160;
        descriptor.sizeInMillimeters = CGSizeMake(597, 336);   // about a 14-inch Retina panel
        descriptor.productID = 0x5344;
        descriptor.vendorID = 0x5344;
        descriptor.serialNum = 1;
        CGVirtualDisplay *display = [[CGVirtualDisplay alloc] initWithDescriptor:descriptor];
        if (!display) { fprintf(stderr, "Couldn't make a virtual display\n"); return 1; }

        CGVirtualDisplaySettings *settings = [CGVirtualDisplaySettings new];
        settings.hiDPI = 1;
        settings.modes = @[[[CGVirtualDisplayMode alloc] initWithWidth:1920 height:1080 refreshRate:60]];
        if (![display applySettings:settings]) { fprintf(stderr, "Couldn't set the HiDPI mode\n"); return 1; }

        // The display takes a moment to come online.
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
        CGRect bounds = CGDisplayBounds(display.displayID);
        size_t pixels = CGDisplayModeGetPixelWidth(CGDisplayCopyDisplayMode(display.displayID));
        printf("display %u bounds %.0f %.0f %.0f %.0f pixelsWide %zu\n", display.displayID,
               bounds.origin.x, bounds.origin.y, bounds.size.width, bounds.size.height, pixels);
        fflush(stdout);
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:minutes * 60]];
    }
    return 0;
}
