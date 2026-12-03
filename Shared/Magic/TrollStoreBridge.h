//
//  TrollStoreBridge.h
//  FeatherTS
//
//  Direct bridge to embedded trollstorehelper (RootHelper) and TrollStore app management.
//

#ifndef TrollStoreBridge_h
#define TrollStoreBridge_h

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const TSTrollStoreApplicationsChangedNotification;

typedef NS_ENUM(NSInteger, TSInstallMethod) {
    TSInstallMethodInstalld = 0,
    TSInstallMethodCustom = 1,
};

@interface TSInstalledAppInfo : NSObject
@property (nonatomic, copy, readonly) NSString *bundleId;
@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, copy, readonly) NSString *version;
@property (nonatomic, copy, readonly) NSString *appPath;
@property (nonatomic, copy, readonly) NSString *containerPath;
@property (nonatomic, copy, readonly) NSString *registrationState; // @"System" or @"User"
@property (nonatomic, assign, readonly) BOOL isSystemRegistered;
@property (nonatomic, copy, readonly, nullable) NSString *iconPath;
@end

@interface TSBridgeResult : NSObject
@property (nonatomic, assign, readonly) int exitCode;
@property (nonatomic, copy, readonly) NSString *stdoutLog;
@property (nonatomic, copy, readonly) NSString *stderrLog;
@property (nonatomic, copy, readonly) NSString *errorMessage;
@property (nonatomic, copy, readonly) NSString *combinedLog;
@property (nonatomic, assign, readonly) BOOL isSuccess;
@property (nonatomic, assign, readonly) BOOL isNonFatalWarning;
@property (nonatomic, assign, readonly) BOOL canForceInstall;
@end

@interface TrollStoreBridge : NSObject

+ (instancetype)shared;

- (NSString *)rootHelperPath;
- (NSString *)ldidPath;
- (BOOL)isRootHelperAvailable;
- (BOOL)isLdidInstalled;

- (NSString *)errorDescriptionForCode:(int)code;

- (int)spawnRootWithArguments:(NSArray<NSString *> *)arguments
                       stdOut:(NSString * _Nullable * _Nullable)stdOut
                       stdErr:(NSString * _Nullable * _Nullable)stdErr;

- (TSBridgeResult *)installIPAAtPath:(NSString *)ipaPath
                               force:(BOOL)force
                              method:(TSInstallMethod)method;

- (TSBridgeResult *)installAppBundleAtPath:(NSString *)appPath
                                     force:(BOOL)force
                                    method:(TSInstallMethod)method;

- (TSBridgeResult *)extractArchiveAtPath:(NSString *)archivePath
                             toDirectory:(NSString *)destDir;

- (nullable NSDictionary<NSString *, id> *)dumpEntitlementsFromBinaryAtPath:(NSString *)binaryPath;

- (TSBridgeResult *)presignBinaryAtPath:(NSString *)binaryPath
              withEntitlementsPlistPath:(NSString *)plistPath;

- (TSBridgeResult *)uninstallAppWithBundleID:(NSString *)bundleId
                                customMethod:(BOOL)customMethod;

- (TSBridgeResult *)uninstallAppAtPath:(NSString *)appPath
                          customMethod:(BOOL)customMethod;

- (TSBridgeResult *)enableJITForBundleID:(NSString *)bundleId;

- (TSBridgeResult *)modifyRegistrationAtAppPath:(NSString *)appPath
                                          state:(NSString *)state;

- (TSBridgeResult *)refreshAppRegistrations;

- (BOOL)openAppWithBundleID:(NSString *)bundleId;

- (NSArray<TSInstalledAppInfo *> *)listInstalledApps;

- (void)ensureLdidInstalledWithCompletion:(void (^)(BOOL success, NSString * _Nullable message))completion;

@end

NS_ASSUME_NONNULL_END

#endif /* TrollStoreBridge_h */
