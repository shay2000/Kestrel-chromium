// Disposable GitHub-hosted desktops only. Never linked into the app.
// These virtual-display SPI are optional and can change between macOS releases.
#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>

@interface CGVirtualDisplayDescriptor : NSObject
@property(nonatomic, strong) NSString *name;
@property(nonatomic) unsigned maxPixelsWide, maxPixelsHigh, vendorID, productID, serialNum;
@property(nonatomic) CGSize sizeInMillimeters;
- (void)setDispatchQueue:(dispatch_queue_t)queue;
@end
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned)width height:(unsigned)height refreshRate:(double)hz;
@end
@interface CGVirtualDisplaySettings : NSObject
@property(nonatomic) unsigned hiDPI;
@property(nonatomic, strong) NSArray *modes;
@end
@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@property(nonatomic, readonly) CGDirectDisplayID displayID;
@end

int main(void) {
    @autoreleasepool {
        if (![NSProcessInfo.processInfo.environment[@"RUNNER_ENVIRONMENT"] isEqual:@"github-hosted"]) return 2;
        CGDirectDisplayID original = CGMainDisplayID();
        CGVirtualDisplayDescriptor *d = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
        if (!d) return 3;
        [d setDispatchQueue:dispatch_get_main_queue()];
        d.name = @"Kestrel scaling check";
        d.maxPixelsWide = 3840;
        d.maxPixelsHigh = 2560;
        d.vendorID = 505;
        d.productID = 22;
        d.serialNum = 42;
        d.sizeInMillimeters = CGSizeMake(345,230);
        __attribute__((objc_precise_lifetime)) CGVirtualDisplay *screen =
            [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:d];
        CGVirtualDisplaySettings *settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
        settings.hiDPI = 1;
        settings.modes = @[[[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:1920 height:1280 refreshRate:60]];
        if (![screen applySettings:settings]) return 4;
        [NSThread sleepForTimeInterval:2];
        CGDisplayConfigRef config;
        if (CGBeginDisplayConfiguration(&config) != kCGErrorSuccess) return 5;
        CGConfigureDisplayOrigin(config, original, 1920, 0);
        CGConfigureDisplayOrigin(config, screen.displayID, 0, 0);
        if (CGCompleteDisplayConfiguration(config, kCGConfigureForSession) != kCGErrorSuccess) return 6;
        [NSThread sleepForTimeInterval:2];
        NSLog(@"Temporary display %u, main %u", screen.displayID, CGMainDisplayID());
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:600]];
    }
    return 0;
}
