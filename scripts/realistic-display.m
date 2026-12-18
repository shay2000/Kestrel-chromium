// Disposable GitHub-hosted desktops only. Never linked into the app.
// Creates a real CoreGraphics desktop at a Mac-sized resolution because the
// runner's physical framebuffer stays 1024x768 even after a mode change.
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
        NSProcessInfo *process = NSProcessInfo.processInfo;
        if (![process.environment[@"RUNNER_ENVIRONMENT"] isEqual:@"github-hosted"]) return 2;
        NSString *reportPath = process.environment[@"KESTREL_DISPLAY_REPORT"];
        if (reportPath.length == 0) return 3;
        unsigned width = 1920;
        unsigned height = 1200;
        NSTimeInterval seconds = process.environment[@"KESTREL_DISPLAY_SECONDS"]
            ? [process.environment[@"KESTREL_DISPLAY_SECONDS"] doubleValue] : 3600;

        CGDirectDisplayID original = CGMainDisplayID();
        CGVirtualDisplayDescriptor *descriptor = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
        if (!descriptor) return 4;
        [descriptor setDispatchQueue:dispatch_get_main_queue()];
        descriptor.name = @"Kestrel realistic desktop";
        descriptor.maxPixelsWide = 3840;
        descriptor.maxPixelsHigh = 2560;
        descriptor.vendorID = 505;
        descriptor.productID = 23;
        descriptor.serialNum = 43;
        descriptor.sizeInMillimeters = CGSizeMake(520, 325);
        __attribute__((objc_precise_lifetime)) CGVirtualDisplay *screen =
            [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:descriptor];
        CGVirtualDisplaySettings *settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
        // Keep the capture pixel grid equal to CoreGraphics points so Vision
        // bounding boxes map directly to AX window coordinates.
        settings.hiDPI = 0;
        settings.modes = @[[[NSClassFromString(@"CGVirtualDisplayMode") alloc]
                            initWithWidth:width height:height refreshRate:60]];
        if (![screen applySettings:settings]) return 5;
        [NSThread sleepForTimeInterval:2];

        CGDisplayConfigRef config;
        if (CGBeginDisplayConfiguration(&config) != kCGErrorSuccess) return 6;
        CGConfigureDisplayOrigin(config, original, width, 0);
        CGConfigureDisplayOrigin(config, screen.displayID, 0, 0);
        if (CGCompleteDisplayConfiguration(config, kCGConfigureForSession) != kCGErrorSuccess) return 7;
        [NSThread sleepForTimeInterval:3];

        NSDictionary *report = @{
            @"displayID": @(screen.displayID),
            @"index": @(CGMainDisplayID() == screen.displayID ? 1 : 2),
            @"width": @(width),
            @"height": @(height),
            @"mainDisplayID": @(CGMainDisplayID()),
        };
        NSData *data = [NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingSortedKeys error:nil];
        [data writeToFile:reportPath atomically:YES];
        fwrite(data.bytes, 1, data.length, stdout);
        fflush(stdout);
        [NSThread sleepForTimeInterval:seconds];
    }
    return 0;
}
