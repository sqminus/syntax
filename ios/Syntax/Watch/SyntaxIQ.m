#import "SyntaxIQ.h"
#import <ConnectIQ/ConnectIQ.h>

static NSString *const savedDevice = @"garmin.selectedDevice";

@interface SyntaxIQ () <IQDeviceEventDelegate, IQAppMessageDelegate>
@property(nonatomic, strong) ConnectIQ *sdk;
@property(nonatomic, strong) IQApp *app;
@property(nonatomic, copy) NSArray<IQDevice *> *candidates;
@property(nonatomic) BOOL awaitingSelection;
@end

@implementation SyntaxIQ
- (instancetype)init {
    if ((self = [super init])) {
        NSData *data = [NSUserDefaults.standardUserDefaults dataForKey:savedDevice];
        if (data) {
            IQDevice *device = [NSKeyedUnarchiver unarchivedObjectOfClass:IQDevice.class
                                                                 fromData:data error:nil];
            if (device) [self attach:device];
        }
    }
    return self;
}

- (void)start {
    if (self.sdk) return;
    self.sdk = [ConnectIQ sharedInstance];
    [self.sdk initializeWithUrlScheme:@"syntax-fitness-ciq" uiOverrideDelegate:nil];
}

- (void)chooseWatch {
    [self start];
    self.awaitingSelection = YES;
    [self.sdk showConnectIQDeviceSelection];
}

- (NSArray<NSString *> *)choices:(NSURL *)url {
    if (!self.awaitingSelection || ![url.scheme isEqual:@"syntax-fitness-ciq"]) return @[];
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
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:device
                                        requiringSecureCoding:YES error:nil];
    if (!data) return;
    [self disconnect];
    [NSUserDefaults.standardUserDefaults setObject:data forKey:savedDevice];
    [self attach:device];
}

- (void)attach:(IQDevice *)device {
    [self start];
    NSUUID *uuid = [[NSUUID alloc] initWithUUIDString:@"7c2f4a91-6e08-4b3d-9a17-5d8c0e2f1b64"];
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
