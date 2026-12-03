//
//  TrollStoreBridge.m
//  FeatherTS
//
//  Direct bridge to embedded trollstorehelper (RootHelper) and TrollStore app management.
//

#import "TrollStoreBridge.h"
#if __has_include("LSApplicationWorkspace.h")
#import "LSApplicationWorkspace.h"
#else
@interface LSApplicationWorkspace : NSObject
+ (instancetype)defaultWorkspace;
- (bool)openApplicationWithBundleID:(NSString *)bundleID;
@end
#endif
#import <spawn.h>
#import <sys/wait.h>
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>
#import <string.h>

#define POSIX_SPAWN_PERSONA_FLAGS_OVERRIDE 1
extern int posix_spawnattr_set_persona_np(const posix_spawnattr_t * __restrict, uid_t, uint32_t);
extern int posix_spawnattr_set_persona_uid_np(const posix_spawnattr_t * __restrict, uid_t);
extern int posix_spawnattr_set_persona_gid_np(const posix_spawnattr_t * __restrict, gid_t);

NSNotificationName const TSTrollStoreApplicationsChangedNotification = @"TSTrollStoreApplicationsChangedNotification";

static NSString *const kTSActiveMarker = @"_TrollStore";
static NSString *const kTSAppContainersRoot = @"/var/containers/Bundle/Application";
static NSString *const kTSLdidDownloadURL = @"https://github.com/opa334/ldid/releases/latest/download/ldid";

@interface TSPrivateLSProxy : NSObject
+ (nullable instancetype)applicationProxyForIdentifier:(NSString *)identifier;
@property (nonatomic, readonly, nullable) NSString *applicationType;
@property (nonatomic, readonly, nullable) NSURL *bundleURL;
@end

#pragma mark - TSInstalledAppInfo

@interface TSInstalledAppInfo ()
@property (nonatomic, copy, readwrite) NSString *bundleId;
@property (nonatomic, copy, readwrite) NSString *name;
@property (nonatomic, copy, readwrite) NSString *version;
@property (nonatomic, copy, readwrite) NSString *appPath;
@property (nonatomic, copy, readwrite) NSString *containerPath;
@property (nonatomic, copy, readwrite) NSString *registrationState;
@property (nonatomic, assign, readwrite) BOOL isSystemRegistered;
@property (nonatomic, copy, readwrite, nullable) NSString *iconPath;
@end

@implementation TSInstalledAppInfo
@end

#pragma mark - TSBridgeResult

@interface TSBridgeResult ()
@property (nonatomic, assign, readwrite) int exitCode;
@property (nonatomic, copy, readwrite) NSString *stdoutLog;
@property (nonatomic, copy, readwrite) NSString *stderrLog;
@property (nonatomic, copy, readwrite) NSString *errorMessage;
@end

@implementation TSBridgeResult

- (BOOL)isSuccess {
    return self.exitCode == 0 || self.exitCode == 182 || self.exitCode == 184;
}

- (BOOL)isNonFatalWarning {
    return self.exitCode == 182 || self.exitCode == 184;
}

- (BOOL)canForceInstall {
    return self.exitCode == 171;
}

- (NSString *)combinedLog {
    NSMutableString *buf = [NSMutableString string];
    [buf appendFormat:@"Exit Code: %d\n", self.exitCode];
    if (self.errorMessage.length > 0) {
        [buf appendFormat:@"Message: %@\n", self.errorMessage];
    }
    if (self.stdoutLog.length > 0) {
        [buf appendFormat:@"\n--- STDOUT ---\n%@\n", self.stdoutLog];
    }
    if (self.stderrLog.length > 0) {
        [buf appendFormat:@"\n--- STDERR ---\n%@\n", self.stderrLog];
    }
    return [buf copy];
}

@end

#pragma mark - Helpers

static NSString *ts_readAllFromFD(int fd) {
    if (fd < 0) return @"";
    NSMutableData *data = [NSMutableData data];
    uint8_t buffer[4096];
    ssize_t bytesRead = 0;
    while ((bytesRead = read(fd, buffer, sizeof(buffer))) > 0) {
        [data appendBytes:buffer length:(NSUInteger)bytesRead];
    }
    if (data.length == 0) return @"";
    NSString *str = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return str ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding] ?: @"";
}

static NSString * _Nullable ts_findIconPathInApp(NSString *appPath, NSDictionary *infoDict) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray<NSString *> *candidates = [NSMutableArray array];

    NSDictionary *icons = infoDict[@"CFBundleIcons"];
    NSDictionary *primary = [icons isKindOfClass:[NSDictionary class]] ? icons[@"CFBundlePrimaryIcon"] : nil;
    NSArray *iconFiles = [primary isKindOfClass:[NSDictionary class]] ? primary[@"CFBundleIconFiles"] : nil;
    if ([iconFiles isKindOfClass:[NSArray class]]) {
        for (id item in [iconFiles reverseObjectEnumerator]) {
            if ([item isKindOfClass:[NSString class]]) {
                [candidates addObject:item];
            }
        }
    }
    NSString *iconName = [primary isKindOfClass:[NSDictionary class]] ? primary[@"CFBundleIconName"] : nil;
    if ([iconName isKindOfClass:[NSString class]]) {
        [candidates addObject:iconName];
    }
    NSString *legacyIcon = infoDict[@"CFBundleIconFile"];
    if ([legacyIcon isKindOfClass:[NSString class]]) {
        [candidates addObject:legacyIcon];
    }

    NSArray<NSString *> *suffixes = @[@"@3x.png", @"@2x.png", @".png", @""];
    for (NSString *base in candidates) {
        for (NSString *suffix in suffixes) {
            NSString *name = [base hasSuffix:@".png"] ? base : [base stringByAppendingString:suffix];
            NSString *full = [appPath stringByAppendingPathComponent:name];
            if ([fm fileExistsAtPath:full]) {
                return full;
            }
        }
    }

    // Fallback: look for AppIcon*.png in app bundle root
    NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:appPath error:nil];
    for (NSString *item in items) {
        if ([item.lowercaseString hasPrefix:@"appicon"] && [item.lowercaseString hasSuffix:@".png"]) {
            return [appPath stringByAppendingPathComponent:item];
        }
    }
    return nil;
}

#pragma mark - TrollStoreBridge

@implementation TrollStoreBridge

+ (instancetype)shared {
    static TrollStoreBridge *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[TrollStoreBridge alloc] init];
    });
    return instance;
}

- (NSString *)rootHelperPath {
    return [[NSBundle mainBundle].bundlePath stringByAppendingPathComponent:@"trollstorehelper"];
}

- (NSString *)ldidPath {
    return [[NSBundle mainBundle].bundlePath stringByAppendingPathComponent:@"ldid"];
}

- (BOOL)isRootHelperAvailable {
    return [[NSFileManager defaultManager] isExecutableFileAtPath:[self rootHelperPath]];
}

- (BOOL)isLdidInstalled {
    return [[NSFileManager defaultManager] fileExistsAtPath:[self ldidPath]];
}

- (NSString *)errorDescriptionForCode:(int)code {
    switch (code) {
        case 0:
            return @"Success.";
        case 166:
            return @"The IPA/TIPA file does not exist or is not accessible.";
        case 167:
            return @"The IPA/TIPA archive does not contain a valid .app bundle inside Payload/.";
        case 168:
            return @"Failed to extract the IPA/TIPA archive.";
        case 169:
            return @"Failed to extract update tar archive.";
        case 170:
            return @"Failed to create application container.";
        case 171:
            return @"A non-TrollStore app with the same bundle identifier is already installed. You can tap Force Install to overwrite it.";
        case 172:
            return @"The app bundle does not contain an Info.plist file.";
        case 173:
            return @"The app is not signed with a CoreTrust fake certificate and ldid is missing or failed to run.";
        case 174:
            return @"The app's main executable does not exist.";
        case 175:
            return @"Failed to sign the app: ldid returned a non-zero exit status.";
        case 176:
            return @"The app's Info.plist is missing required values (e.g. CFBundleIdentifier).";
        case 177:
            return @"Failed to mark app container as TrollStore-managed.";
        case 178:
            return @"Failed to copy app bundle into its container.";
        case 179:
            return @"This app has the same bundle identifier as an immutable system app. Installation was blocked to prevent bootloops.";
        case 180:
            return @"The app's main binary is encrypted (FairPlay). Only decrypted IPAs can be installed with CoreTrust.";
        case 181:
            return @"Failed to register the app in LaunchServices icon cache.";
        case 182:
            return @"Installed successfully, but Developer Mode must be enabled after reboot to launch this app.";
        case 183:
            return @"Failed to arm Developer Mode.";
        case 184:
            return @"Installed successfully, but some embedded binaries (plugins/extensions) are encrypted and may not work.";
        case 185:
            return @"Failed to sign the app: CoreTrust fastPathSign returned a non-zero exit status.";
        case -1:
            return @"trollstorehelper failed to run as root (uid != 0) or received invalid arguments. Ensure FeatherTS was installed with TrollStore entitlements.";
        case -3:
            return @"Invalid or missing arguments passed to trollstorehelper.";
        case -200:
            return @"trollstorehelper binary not found in app bundle or invalid parameter.";
        case -222:
            return @"waitpid failed while waiting for trollstorehelper.";
        default:
            return [NSString stringWithFormat:@"trollstorehelper exited with code %d.", code];
    }
}

- (int)spawnRootWithArguments:(NSArray<NSString *> *)arguments
                       stdOut:(NSString * _Nullable * _Nullable)stdOut
                       stdErr:(NSString * _Nullable * _Nullable)stdErr {
    NSString *path = [self rootHelperPath];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        if (stdErr) {
            *stdErr = [NSString stringWithFormat:@"trollstorehelper not found at %@", path];
        }
        return -200;
    }

    NSMutableArray<NSString *> *argsM = [NSMutableArray arrayWithObject:path];
    if (arguments.count > 0) {
        [argsM addObjectsFromArray:arguments];
    }

    NSUInteger argCount = argsM.count;
    char **argsC = (char **)calloc(argCount + 1, sizeof(char *));
    if (!argsC) return -200;
    for (NSUInteger i = 0; i < argCount; i++) {
        argsC[i] = strdup(argsM[i].UTF8String ?: "");
    }
    argsC[argCount] = NULL;

    posix_spawnattr_t attr;
    posix_spawnattr_init(&attr);
    posix_spawnattr_set_persona_np(&attr, 99, POSIX_SPAWN_PERSONA_FLAGS_OVERRIDE);
    posix_spawnattr_set_persona_uid_np(&attr, 0);
    posix_spawnattr_set_persona_gid_np(&attr, 0);

    posix_spawn_file_actions_t action;
    posix_spawn_file_actions_init(&action);

    int outPipe[2] = { -1, -1 };
    int errPipe[2] = { -1, -1 };

    if (stdOut && pipe(outPipe) == 0) {
        posix_spawn_file_actions_adddup2(&action, outPipe[1], STDOUT_FILENO);
        posix_spawn_file_actions_addclose(&action, outPipe[0]);
        posix_spawn_file_actions_addclose(&action, outPipe[1]);
    }
    if (stdErr && pipe(errPipe) == 0) {
        posix_spawn_file_actions_adddup2(&action, errPipe[1], STDERR_FILENO);
        posix_spawn_file_actions_addclose(&action, errPipe[0]);
        posix_spawn_file_actions_addclose(&action, errPipe[1]);
    }

    pid_t pid = 0;
    int spawnError = posix_spawn(&pid, path.fileSystemRepresentation, &action, &attr, (char *const *)argsC, NULL);

    posix_spawnattr_destroy(&attr);
    posix_spawn_file_actions_destroy(&action);
    for (NSUInteger i = 0; i < argCount; i++) {
        free(argsC[i]);
    }
    free(argsC);

    // Close write ends in parent so read loops reach EOF when child exits
    if (outPipe[1] >= 0) close(outPipe[1]);
    if (errPipe[1] >= 0) close(errPipe[1]);

    if (spawnError != 0) {
        if (outPipe[0] >= 0) close(outPipe[0]);
        if (errPipe[0] >= 0) close(errPipe[0]);
        if (stdErr) {
            *stdErr = [NSString stringWithFormat:@"posix_spawn failed: %d (%s)", spawnError, strerror(spawnError)];
        }
        return spawnError;
    }

    dispatch_group_t group = dispatch_group_create();
    __block NSString *capturedOut = @"";
    __block NSString *capturedErr = @"";

    if (outPipe[0] >= 0) {
        int fd = outPipe[0];
        dispatch_group_async(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            capturedOut = ts_readAllFromFD(fd);
            close(fd);
        });
    }
    if (errPipe[0] >= 0) {
        int fd = errPipe[0];
        dispatch_group_async(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            capturedErr = ts_readAllFromFD(fd);
            close(fd);
        });
    }

    int status = 0;
    pid_t waited = -1;
    do {
        waited = waitpid(pid, &status, 0);
    } while (waited == -1 && errno == EINTR);

    dispatch_group_wait(group, DISPATCH_TIME_FOREVER);

    if (stdOut) *stdOut = capturedOut ?: @"";
    if (stdErr) *stdErr = capturedErr ?: @"";

    if (waited == -1) {
        return -222;
    }
    if (WIFEXITED(status)) {
        return WEXITSTATUS(status);
    }
    if (WIFSIGNALED(status)) {
        return 128 + WTERMSIG(status);
    }
    return -200;
}

- (TSBridgeResult *)runHelperWithArguments:(NSArray<NSString *> *)arguments notifyChange:(BOOL)notifyChange {
    NSString *outLog = nil;
    NSString *errLog = nil;
    int code = [self spawnRootWithArguments:arguments stdOut:&outLog stdErr:&errLog];

    TSBridgeResult *result = [[TSBridgeResult alloc] init];
    result.exitCode = code;
    result.stdoutLog = outLog ?: @"";
    result.stderrLog = errLog ?: @"";
    result.errorMessage = [self errorDescriptionForCode:code];

    if (notifyChange) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:TSTrollStoreApplicationsChangedNotification object:nil];
        });
    }
    return result;
}

- (TSBridgeResult *)installIPAAtPath:(NSString *)ipaPath
                               force:(BOOL)force
                              method:(TSInstallMethod)method {
    NSMutableArray<NSString *> *args = [NSMutableArray arrayWithObject:@"install"];
    if (force) {
        [args addObject:@"force"];
    }
    [args addObject:(method == TSInstallMethodCustom ? @"custom" : @"installd")];
    [args addObject:ipaPath];
    return [self runHelperWithArguments:args notifyChange:YES];
}

- (TSBridgeResult *)installAppBundleAtPath:(NSString *)appPath
                                     force:(BOOL)force
                                    method:(TSInstallMethod)method {
    NSMutableArray<NSString *> *args = [NSMutableArray arrayWithObject:@"install-app"];
    if (force) {
        [args addObject:@"force"];
    }
    [args addObject:(method == TSInstallMethodCustom ? @"custom" : @"installd")];
    [args addObject:appPath];
    return [self runHelperWithArguments:args notifyChange:YES];
}

- (TSBridgeResult *)extractArchiveAtPath:(NSString *)archivePath
                             toDirectory:(NSString *)destDir {
    return [self runHelperWithArguments:@[@"extract", archivePath, destDir] notifyChange:NO];
}

- (int)spawnBinaryAtPath:(NSString *)binaryPath
               arguments:(NSArray<NSString *> *)arguments
                  asRoot:(BOOL)asRoot
                  stdOut:(NSString * _Nullable * _Nullable)stdOut
                  stdErr:(NSString * _Nullable * _Nullable)stdErr {
    if (![[NSFileManager defaultManager] fileExistsAtPath:binaryPath]) {
        if (stdErr) {
            *stdErr = [NSString stringWithFormat:@"Binary not found at %@", binaryPath];
        }
        return -200;
    }

    NSMutableArray<NSString *> *argsM = [NSMutableArray arrayWithObject:binaryPath];
    if (arguments.count > 0) {
        [argsM addObjectsFromArray:arguments];
    }

    NSUInteger argCount = argsM.count;
    char **argsC = (char **)calloc(argCount + 1, sizeof(char *));
    if (!argsC) return -200;
    for (NSUInteger i = 0; i < argCount; i++) {
        argsC[i] = strdup(argsM[i].UTF8String ?: "");
    }
    argsC[argCount] = NULL;

    posix_spawnattr_t attr;
    posix_spawnattr_init(&attr);
    if (asRoot) {
        posix_spawnattr_set_persona_np(&attr, 99, POSIX_SPAWN_PERSONA_FLAGS_OVERRIDE);
        posix_spawnattr_set_persona_uid_np(&attr, 0);
        posix_spawnattr_set_persona_gid_np(&attr, 0);
    }

    posix_spawn_file_actions_t action;
    posix_spawn_file_actions_init(&action);

    int outPipe[2] = { -1, -1 };
    int errPipe[2] = { -1, -1 };

    if (stdOut && pipe(outPipe) == 0) {
        posix_spawn_file_actions_adddup2(&action, outPipe[1], STDOUT_FILENO);
        posix_spawn_file_actions_addclose(&action, outPipe[0]);
        posix_spawn_file_actions_addclose(&action, outPipe[1]);
    }
    if (stdErr && pipe(errPipe) == 0) {
        posix_spawn_file_actions_adddup2(&action, errPipe[1], STDERR_FILENO);
        posix_spawn_file_actions_addclose(&action, errPipe[0]);
        posix_spawn_file_actions_addclose(&action, errPipe[1]);
    }

    pid_t pid = 0;
    int spawnError = posix_spawn(&pid, binaryPath.fileSystemRepresentation, &action, &attr, (char *const *)argsC, NULL);

    posix_spawnattr_destroy(&attr);
    posix_spawn_file_actions_destroy(&action);
    for (NSUInteger i = 0; i < argCount; i++) {
        free(argsC[i]);
    }
    free(argsC);

    if (outPipe[1] >= 0) close(outPipe[1]);
    if (errPipe[1] >= 0) close(errPipe[1]);

    if (spawnError != 0) {
        if (outPipe[0] >= 0) close(outPipe[0]);
        if (errPipe[0] >= 0) close(errPipe[0]);
        if (stdErr) {
            *stdErr = [NSString stringWithFormat:@"posix_spawn failed: %d (%s)", spawnError, strerror(spawnError)];
        }
        return spawnError;
    }

    dispatch_group_t group = dispatch_group_create();
    __block NSString *capturedOut = @"";
    __block NSString *capturedErr = @"";

    if (outPipe[0] >= 0) {
        int fd = outPipe[0];
        dispatch_group_async(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            capturedOut = ts_readAllFromFD(fd);
            close(fd);
        });
    }
    if (errPipe[0] >= 0) {
        int fd = errPipe[0];
        dispatch_group_async(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            capturedErr = ts_readAllFromFD(fd);
            close(fd);
        });
    }

    int status = 0;
    pid_t waited = -1;
    do {
        waited = waitpid(pid, &status, 0);
    } while (waited == -1 && errno == EINTR);

    dispatch_group_wait(group, DISPATCH_TIME_FOREVER);

    if (stdOut) *stdOut = capturedOut ?: @"";
    if (stdErr) *stdErr = capturedErr ?: @"";

    if (waited == -1) return -222;
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    if (WIFSIGNALED(status)) return 128 + WTERMSIG(status);
    return -200;
}

static NSString * _Nullable ts_extractFirstPlistXML(NSString *rawOutput) {
    if (rawOutput.length == 0) return nil;
    NSRange plistStart = [rawOutput rangeOfString:@"<plist"];
    if (plistStart.location == NSNotFound) return nil;
    NSRange searchAfter = NSMakeRange(plistStart.location, rawOutput.length - plistStart.location);
    NSRange plistEnd = [rawOutput rangeOfString:@"</plist>" options:0 range:searchAfter];
    if (plistEnd.location == NSNotFound) return nil;

    NSUInteger startIdx = plistStart.location;
    NSRange prefixRange = NSMakeRange(0, plistStart.location);
    NSRange xmlDecl = [rawOutput rangeOfString:@"<?xml" options:NSBackwardsSearch range:prefixRange];
    if (xmlDecl.location != NSNotFound) {
        startIdx = xmlDecl.location;
    }
    NSUInteger endIdx = NSMaxRange(plistEnd);
    return [rawOutput substringWithRange:NSMakeRange(startIdx, endIdx - startIdx)];
}

static NSString * _Nullable ts_createSystemLdidStageDir(void) {
    NSString *dir = [NSString stringWithFormat:@"/private/tmp/valkyrie-ldid-%@", [NSUUID UUID].UUIDString];
    NSError *err = nil;
    if (![[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:&err]) {
        return nil;
    }
    chmod(dir.fileSystemRepresentation, 0755);
    return dir;
}

- (nullable NSDictionary<NSString *, id> *)dumpEntitlementsFromBinaryAtPath:(NSString *)binaryPath {
    NSString *ldid = [self ldidPath];
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:ldid] || ![fm fileExistsAtPath:binaryPath]) return nil;

    NSString *stageDir = ts_createSystemLdidStageDir();
    if (!stageDir) return nil;

    @try {
        NSString *stagedBin = [stageDir stringByAppendingPathComponent:binaryPath.lastPathComponent];
        if (![fm copyItemAtPath:binaryPath toPath:stagedBin error:nil]) {
            return nil;
        }
        chmod(stagedBin.fileSystemRepresentation, 0755);

        NSString *outLog = nil;
        NSString *errLog = nil;
        int code = [self spawnBinaryAtPath:ldid arguments:@[@"-e", stagedBin] asRoot:NO stdOut:&outLog stdErr:&errLog];
        if (code != 0 || outLog.length == 0) {
            NSString *rootOut = nil;
            NSString *rootErr = nil;
            int rootCode = [self spawnBinaryAtPath:ldid arguments:@[@"-e", stagedBin] asRoot:YES stdOut:&rootOut stdErr:&rootErr];
            if (rootCode == 0 && rootOut.length > 0) {
                code = rootCode;
                outLog = rootOut;
                errLog = rootErr;
            }
        }
        if (code != 0 || outLog.length == 0) return nil;

        // FAT binaries emit multiple concatenated XML plists; extract the first valid <plist>...</plist> block.
        NSString *firstPlist = ts_extractFirstPlistXML(outLog) ?: outLog;
        NSData *xmlData = [firstPlist dataUsingEncoding:NSUTF8StringEncoding];
        if (!xmlData) return nil;
        id plist = [NSPropertyListSerialization propertyListWithData:xmlData options:NSPropertyListImmutable format:NULL error:nil];
        return [plist isKindOfClass:[NSDictionary class]] ? (NSDictionary<NSString *, id> *)plist : nil;
    } @finally {
        [fm removeItemAtPath:stageDir error:nil];
    }
}

- (TSBridgeResult *)presignBinaryAtPath:(NSString *)binaryPath
              withEntitlementsPlistPath:(NSString *)plistPath {
    NSString *ldid = [self ldidPath];
    NSFileManager *fm = [NSFileManager defaultManager];
    TSBridgeResult *result = [[TSBridgeResult alloc] init];

    NSString *stageDir = ts_createSystemLdidStageDir();
    if (!stageDir) {
        result.exitCode = 175;
        result.stdoutLog = @"";
        result.stderrLog = @"Failed to create /private/tmp staging directory for ldid.";
        result.errorMessage = result.stderrLog;
        return result;
    }

    @try {
        NSString *stagedBin = [stageDir stringByAppendingPathComponent:binaryPath.lastPathComponent];
        NSString *stagedPlist = [stageDir stringByAppendingPathComponent:@"entitlements.plist"];

        NSError *stageErr = nil;
        if (![fm copyItemAtPath:binaryPath toPath:stagedBin error:&stageErr]) {
            result.exitCode = 175;
            result.stdoutLog = @"";
            result.stderrLog = stageErr.localizedDescription ?: @"Failed to stage binary into /private/tmp.";
            result.errorMessage = result.stderrLog;
            return result;
        }
        if (![fm copyItemAtPath:plistPath toPath:stagedPlist error:&stageErr]) {
            result.exitCode = 175;
            result.stdoutLog = @"";
            result.stderrLog = stageErr.localizedDescription ?: @"Failed to stage entitlements.plist into /private/tmp.";
            result.errorMessage = result.stderrLog;
            return result;
        }
        chmod(stagedBin.fileSystemRepresentation, 0755);
        chmod(stagedPlist.fileSystemRepresentation, 0644);

        NSString *signArg = [@"-S" stringByAppendingString:stagedPlist];
        NSString *outLog = nil;
        NSString *errLog = nil;
        int code = [self spawnBinaryAtPath:ldid arguments:@[signArg, stagedBin] asRoot:NO stdOut:&outLog stdErr:&errLog];
        if (code != 0) {
            NSString *rootOut = nil;
            NSString *rootErr = nil;
            int rootCode = [self spawnBinaryAtPath:ldid arguments:@[signArg, stagedBin] asRoot:YES stdOut:&rootOut stdErr:&rootErr];
            if (rootCode == 0 || rootErr.length > 0) {
                code = rootCode;
                outLog = rootOut;
                errLog = rootErr;
            }
        }

        if (code == 0) {
            NSError *replaceErr = nil;
            [fm removeItemAtPath:binaryPath error:nil];
            BOOL replaced = [fm moveItemAtPath:stagedBin toPath:binaryPath error:&replaceErr];
            if (!replaced) {
                replaced = [fm copyItemAtPath:stagedBin toPath:binaryPath error:&replaceErr];
            }
            if (!replaced) {
                result.exitCode = 178;
                result.stdoutLog = outLog ?: @"";
                result.stderrLog = replaceErr.localizedDescription ?: @"Failed to move pre-signed binary back into app bundle.";
                result.errorMessage = result.stderrLog;
                return result;
            }
            chmod(binaryPath.fileSystemRepresentation, 0755);
        }

        result.exitCode = code;
        result.stdoutLog = outLog ?: @"";
        result.stderrLog = errLog ?: @"";
        result.errorMessage = (code == 0) ? @"Pre-signed binary with merged entitlements." : (errLog.length > 0 ? errLog : [self errorDescriptionForCode:175]);
        return result;
    } @finally {
        [fm removeItemAtPath:stageDir error:nil];
    }
}

- (TSBridgeResult *)uninstallAppWithBundleID:(NSString *)bundleId
                                customMethod:(BOOL)customMethod {
    NSMutableArray<NSString *> *args = [NSMutableArray arrayWithObject:@"uninstall"];
    [args addObject:(customMethod ? @"custom" : @"installd")];
    [args addObject:bundleId];
    return [self runHelperWithArguments:args notifyChange:YES];
}

- (TSBridgeResult *)uninstallAppAtPath:(NSString *)appPath
                          customMethod:(BOOL)customMethod {
    NSMutableArray<NSString *> *args = [NSMutableArray arrayWithObject:@"uninstall-path"];
    [args addObject:(customMethod ? @"custom" : @"installd")];
    [args addObject:appPath];
    return [self runHelperWithArguments:args notifyChange:YES];
}

- (TSBridgeResult *)enableJITForBundleID:(NSString *)bundleId {
    return [self runHelperWithArguments:@[@"enable-jit", bundleId] notifyChange:NO];
}

- (TSBridgeResult *)modifyRegistrationAtAppPath:(NSString *)appPath
                                          state:(NSString *)state {
    NSString *normalized = [state.lowercaseString isEqualToString:@"system"] ? @"System" : @"User";
    return [self runHelperWithArguments:@[@"modify-registration", appPath, normalized] notifyChange:YES];
}

- (TSBridgeResult *)refreshAppRegistrations {
    return [self runHelperWithArguments:@[@"refresh"] notifyChange:YES];
}

- (BOOL)openAppWithBundleID:(NSString *)bundleId {
    if (bundleId.length == 0) return NO;
    return [[LSApplicationWorkspace defaultWorkspace] openApplicationWithBundleID:bundleId];
}

- (NSArray<TSInstalledAppInfo *> *)listInstalledApps {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *containers = [fm contentsOfDirectoryAtPath:kTSAppContainersRoot error:nil];
    if (!containers) return @[];

    NSString *selfBundleId = [NSBundle mainBundle].bundleIdentifier.lowercaseString ?: @"";
    Class lsProxyClass = NSClassFromString(@"LSApplicationProxy");

    NSMutableArray<TSInstalledAppInfo *> *apps = [NSMutableArray array];
    for (NSString *container in containers) {
        NSString *containerPath = [kTSAppContainersRoot stringByAppendingPathComponent:container];
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:containerPath isDirectory:&isDir] || !isDir) continue;

        NSString *markerPath = [containerPath stringByAppendingPathComponent:kTSActiveMarker];
        if (![fm fileExistsAtPath:markerPath]) continue;

        NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:containerPath error:nil];
        for (NSString *item in items) {
            if (![item.pathExtension.lowercaseString isEqualToString:@"app"]) continue;
            if ([item isEqualToString:@"TrollStore.app"] || [item isEqualToString:@"TrollStoreLite.app"]) continue;

            NSString *appPath = [containerPath stringByAppendingPathComponent:item];
            NSString *infoPath = [appPath stringByAppendingPathComponent:@"Info.plist"];
            NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:infoPath];
            if (![info isKindOfClass:[NSDictionary class]]) continue;

            NSString *bundleId = info[@"CFBundleIdentifier"];
            if (![bundleId isKindOfClass:[NSString class]] || bundleId.length == 0) continue;
            if ([bundleId.lowercaseString isEqualToString:selfBundleId]) continue;

            NSString *name = info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: item.stringByDeletingPathExtension;
            NSString *version = info[@"CFBundleShortVersionString"] ?: info[@"CFBundleVersion"] ?: @"1.0";

            NSString *regState = @"System";
            if (lsProxyClass && [lsProxyClass respondsToSelector:@selector(applicationProxyForIdentifier:)]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
                id proxy = [lsProxyClass performSelector:@selector(applicationProxyForIdentifier:) withObject:bundleId];
#pragma clang diagnostic pop
                if (proxy && [proxy respondsToSelector:@selector(applicationType)]) {
                    NSString *appType = [proxy valueForKey:@"applicationType"];
                    if ([appType isKindOfClass:[NSString class]] && appType.length > 0) {
                        regState = appType;
                    }
                }
            }

            TSInstalledAppInfo *model = [[TSInstalledAppInfo alloc] init];
            model.bundleId = bundleId;
            model.name = name;
            model.version = version;
            model.appPath = appPath;
            model.containerPath = containerPath;
            model.registrationState = regState;
            model.isSystemRegistered = [regState.lowercaseString isEqualToString:@"system"];
            model.iconPath = ts_findIconPathInApp(appPath, info);
            [apps addObject:model];
            break;
        }
    }

    [apps sortUsingComparator:^NSComparisonResult(TSInstalledAppInfo *a, TSInstalledAppInfo *b) {
        return [a.name localizedCaseInsensitiveCompare:b.name];
    }];
    return [apps copy];
}

- (void)ensureLdidInstalledWithCompletion:(void (^)(BOOL success, NSString * _Nullable message))completion {
    if ([self isLdidInstalled]) {
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(YES, @"ldid is bundled and ready.");
            });
        }
        return;
    }

    NSURL *url = [NSURL URLWithString:kTSLdidDownloadURL];
    NSURLSessionDownloadTask *task = [[NSURLSession sharedSession] downloadTaskWithURL:url completionHandler:^(NSURL * _Nullable location, NSURLResponse * _Nullable response, NSError * _Nullable error) {
        if (error || !location) {
            if (completion) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    completion(NO, error.localizedDescription ?: @"Failed to download ldid.");
                });
            }
            return;
        }

        NSString *tmpPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ldid_downloaded"];
        [[NSFileManager defaultManager] removeItemAtPath:tmpPath error:nil];
        NSError *moveErr = nil;
        if (![[NSFileManager defaultManager] moveItemAtPath:location.path toPath:tmpPath error:&moveErr]) {
            if (completion) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    completion(NO, moveErr.localizedDescription ?: @"Failed to stage downloaded ldid.");
                });
            }
            return;
        }

        chmod(tmpPath.fileSystemRepresentation, 0755);
        TSBridgeResult *res = [self runHelperWithArguments:@[@"install-ldid", tmpPath, @"latest"] notifyChange:NO];
        [[NSFileManager defaultManager] removeItemAtPath:tmpPath error:nil];

        BOOL ok = (res.exitCode == 0) && [self isLdidInstalled];
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(ok, ok ? @"Installed ldid successfully." : res.errorMessage);
            });
        }
    }];
    [task resume];
}

@end
