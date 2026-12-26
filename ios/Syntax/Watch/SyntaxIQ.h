#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@interface SyntaxIQ : NSObject
@property(nonatomic, copy, nullable) void (^onMessage)(id message);
@property(nonatomic, copy, nullable) void (^onReady)(void);
@property(class, nonatomic, readonly, nullable) NSString *urlScheme;
@property(nonatomic, readonly, nullable) NSString *deviceName;
- (void)chooseWatch;
- (NSArray<NSString *> *)choices:(NSURL *)url NS_SWIFT_NAME(choices(_:));
- (void)selectIndex:(NSInteger)index NS_SWIFT_NAME(selectIndex(_:));
- (void)disconnect;
- (void)transmit:(NSString *)text reply:(void (^)(BOOL))reply NS_SWIFT_NAME(transmit(_:reply:));
@end
NS_ASSUME_NONNULL_END
