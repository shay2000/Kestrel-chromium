// Standalone test driver. Sparkle updates a sibling disposable app, never this process.
#import <AppKit/AppKit.h>
#import <Sparkle/Sparkle.h>

@interface ArchiveDriver : NSObject <SPUUpdaterDelegate, SPUUserDriver>
@property(nonatomic, copy) NSString *enclosure;
@property(nonatomic, copy) NSString *version;
@end

@implementation ArchiveDriver
- (void)showUpdatePermissionRequest:(SPUUpdatePermissionRequest *)request reply:(void (^)(SUUpdatePermissionResponse *))reply { exit(2); }
- (void)showUserInitiatedUpdateCheckWithCancellation:(void (^)(void))cancel {}
- (void)showUpdateFoundWithAppcastItem:(SUAppcastItem *)item state:(SPUUserUpdateState *)state reply:(void (^)(SPUUserUpdateChoice))reply {
    if (![item.fileURL.absoluteString isEqual:self.enclosure] || ![item.versionString isEqual:self.version]) exit(2);
    reply(SPUUserUpdateChoiceInstall);
}
- (void)showUpdateReleaseNotesWithDownloadData:(SPUDownloadData *)data {}
- (void)showUpdateReleaseNotesFailedToDownloadWithError:(NSError *)error {}
- (void)showUpdateNotFoundWithError:(NSError *)error acknowledgement:(void (^)(void))done {
    NSNumber *reason = error.userInfo[SPUNoUpdateFoundReasonKey];
    if (error.code == SUNoUpdateError && reason && reason.integerValue == SPUNoUpdateFoundReasonOnLatestVersion) {
        fprintf(stderr, "Already on latest version\n");
        exit(3);
    }
    exit(2);
}
- (void)showUpdaterError:(NSError *)error acknowledgement:(void (^)(void))done {
    for (NSError *cause = error; cause; cause = cause.userInfo[NSUnderlyingErrorKey]) {
        fprintf(stderr, "%s %ld %s\n", cause.domain.UTF8String, (long)cause.code, cause.localizedDescription.UTF8String);
    }
    done();
    exit(1);
}
- (void)showDownloadInitiatedWithCancellation:(void (^)(void))cancel {}
- (void)showDownloadDidReceiveExpectedContentLength:(uint64_t)length {}
- (void)showDownloadDidReceiveDataOfLength:(uint64_t)length {}
- (void)showDownloadDidStartExtractingUpdate {
    fprintf(stderr, "Extracting archive\n");
    // A stopped external host skips the ready-to-relaunch prompt. Interrupt
    // the disposable driver at extraction, after the download has completed.
    if ([NSProcessInfo.processInfo.environment[@"KESTREL_INTERRUPT_STAGING"] isEqual:@"1"]) {
        fprintf(stderr, "Interrupted at extraction\n");
        fflush(stderr);
        _Exit(5);
    }
}
- (void)showExtractionReceivedProgress:(double)progress {}
- (void)showReadyToInstallAndRelaunch:(void (^)(SPUUserUpdateChoice))reply { reply(SPUUserUpdateChoiceInstall); }
- (void)showInstallingUpdateWithApplicationTerminated:(BOOL)terminated retryTerminatingApplication:(void (^)(void))retry {}
- (void)showUpdateInstalledAndRelaunched:(BOOL)relaunched acknowledgement:(void (^)(void))done {
    done();
    exit(0);
}
- (void)dismissUpdateInstallation {}
@end

int main(void) {
    @autoreleasepool {
        NSDictionary *env = NSProcessInfo.processInfo.environment;
        if (![env[@"RUNNER_ENVIRONMENT"] isEqual:@"github-hosted"]) return 2;
        NSString *home = env[@"CFFIXED_USER_HOME"];
        NSString *path = [home stringByAppendingPathComponent:@"ArchiveProbe.app"];
        NSBundle *bundle = [NSBundle bundleWithPath:path];
        NSURL *feed = [NSURL URLWithString:[bundle objectForInfoDictionaryKey:@"SUFeedURL"]];
        NSString *expected = [NSString stringWithFormat:@"http://127.0.0.1:%@/appcast.xml", feed.port];
        if (![bundle.bundleIdentifier hasPrefix:@"com.shayprasad.Kestrel.ArchiveProbe."] ||
            ![feed.absoluteString isEqual:expected] || feed.port.intValue <= 0 ||
            ![[bundle objectForInfoDictionaryKey:@"SURequireSignedFeed"] boolValue] ||
            ![bundle.bundlePath.stringByResolvingSymlinksInPath isEqual:path.stringByStandardizingPath.stringByResolvingSymlinksInPath]) return 2;
        ArchiveDriver *driver = [ArchiveDriver new];
        driver.version = [env[@"KESTREL_STAGE_ORDERING"] isEqual:@"1"] ? @"1.3.1" : @"2.0.0";
        driver.enclosure = [[feed.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"payload.zip"] absoluteString];
        SPUUpdater *updater = [[SPUUpdater alloc] initWithHostBundle:bundle applicationBundle:bundle userDriver:driver delegate:driver];
        NSError *error = nil;
        if (![updater startUpdater:&error]) {
            NSLog(@"Startup failed: %@", error);
            return 2;
        }
        [updater checkForUpdates];
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:60]];
        NSLog(@"Timed out waiting for %@", updater);
        return 4;
    }
}
