#import "SyntaxIQ.h"
#import <ConnectIQ/ConnectIQ.h>
#import <os/log.h>

static NSString *const savedDevice = @"garmin.selectedDevice";
static NSString *const urlSchemeInfoKey = @"SyntaxCIQURLScheme";
static NSString *const appUUIDInfoKey = @"SyntaxCIQAppUUID";

static os_log_t syntaxIQLog(void) {
    static os_log_t log;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        log = os_log_create("com.yuanjiasu.syntax", "SyntaxIQ");
    });
    return log;
}

static NSString *configuredInfoString(NSString *key) {
    id raw = [NSBundle.mainBundle objectForInfoDictionaryKey:key];
    if (![raw isKindOfClass:NSString.class]) return nil;
    NSString *trimmed = [(NSString *)raw stringByTrimmingCharactersInSet:
                         NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return trimmed.length > 0 ? trimmed : nil;
}

@interface SyntaxIQ () <IQDeviceEventDelegate, IQAppMessageDelegate>
@property(nonatomic, strong) ConnectIQ *sdk;
@property(nonatomic, strong) IQApp *app;
@property(nonatomic, copy) NSArray<IQDevice *> *candidates;
@property(nonatomic) BOOL awaitingSelection;
@end

@implementation SyntaxIQ
+ (NSString *)urlScheme {
    return configuredInfoString(urlSchemeInfoKey);
}

+ (NSUUID *)appUUID {
    NSString *raw = configuredInfoString(appUUIDInfoKey);
    if (!raw) {
        os_log_error(syntaxIQLog(), "Missing %{public}@ in Info.plist", appUUIDInfoKey);
        return nil;
    }
    NSUUID *uuid = [[NSUUID alloc] initWithUUIDString:raw];
    if (!uuid) {
        os_log_error(syntaxIQLog(), "Invalid %{public}@ in Info.plist: %{public}@", appUUIDInfoKey, raw);
    }
    return uuid;
}

- (instancetype)init {
    if ((self = [super init])) {
        NSData *data = [NSUserDefaults.standardUserDefaults dataForKey:savedDevice];
        if (data) {
            NSError *error = nil;
            IQDevice *device = [NSKeyedUnarchiver unarchivedObjectOfClass:IQDevice.class
                                                                 fromData:data error:&error];
            if (error) {
                os_log_error(syntaxIQLog(), "Failed to unarchive saved Garmin device: %{public}@", error);
            }
            if (device) [self attach:device];
        }
    }
    return self;
}

- (void)start {
    if (self.sdk) return;
    NSString *scheme = SyntaxIQ.urlScheme;
    if (!scheme) {
        os_log_error(syntaxIQLog(), "Missing %{public}@ in Info.plist; skipping Connect IQ init", urlSchemeInfoKey);
        return;
    }
    self.sdk = [ConnectIQ sharedInstance];
    [self.sdk initializeWithUrlScheme:scheme uiOverrideDelegate:nil];
}

- (void)chooseWatch {
    [self start];
    if (!self.sdk) return;
    self.awaitingSelection = YES;
    [self.sdk showConnectIQDeviceSelection];
}

- (NSArray<NSString *> *)choices:(NSURL *)url {
    NSString *scheme = SyntaxIQ.urlScheme;
    if (!self.awaitingSelection || !scheme || ![url.scheme isEqual:scheme]) return @[];
    self.awaitingSelection = NO;
    NSMutableArray *names = [NSMutableArray array];
    NSMutableArray *devices = [NSMutableArray array];
    for (IQDevice *device in [self.sdk parseDeviceSelectionResponseFromURL:url]) {
        if (![device isKindOfClass:IQDevice.class] || !device.uuid) continue;
        [devices addObject:device];
        [names addObject:device.friendlyName ?: device.modelName ?: @"Garmin"];
    }
    self.candidates = devices;
    return names;
}

- (void)selectIndex:(NSInteger)index {
    if (index < 0 || index >= self.candidates.count) return;
    IQDevice *device = self.candidates[index];
    NSError *error = nil;
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:device
                                        requiringSecureCoding:YES error:&error];
    if (!data) {
        os_log_error(syntaxIQLog(), "Failed to archive Garmin device: %{public}@", error);
        return;
    }
    [self disconnect];
    [NSUserDefaults.standardUserDefaults setObject:data forKey:savedDevice];
    [self attach:device];
}

- (void)attach:(IQDevice *)device {
    [self start];
    NSUUID *uuid = SyntaxIQ.appUUID;
    if (!self.sdk || !uuid) return;
    self.app = [IQApp appWithUUID:uuid storeUuid:uuid device:device];
    [self.sdk registerForDeviceEvents:device delegate:self];
    [self.sdk registerForAppMessages:self.app delegate:self];
}

- (NSString *)deviceName {
    return self.app.device.friendlyName ?: self.app.device.modelName;
}

- (void)disconnect {
    [self.sdk unregisterForAllAppMessages:self];
    [self.sdk unregisterForAllDeviceEvents:self];
    self.app = nil;
    self.candidates = nil;
    self.awaitingSelection = NO;
    [NSUserDefaults.standardUserDefaults removeObjectForKey:savedDevice];
}

- (void)deviceCharacteristicsDiscovered:(IQDevice *)device {
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([device.uuid isEqual:self.app.device.uuid] && self.onReady) self.onReady();
    });
}

- (void)receivedMessage:(id)message fromApp:(IQApp *)app {
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([app.uuid isEqual:self.app.uuid] && [app.device.uuid isEqual:self.app.device.uuid]
            && self.onMessage) self.onMessage(message);
    });
}

- (void)transmit:(NSString *)text reply:(void (^)(BOOL))reply {
    if (!self.app) { reply(NO); return; }
    [self.sdk sendMessage:text toApp:self.app progress:nil completion:^(IQSendMessageResult result) {
        reply(result == IQSendMessageResult_Success);
    }];
}
@end
