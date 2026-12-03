#import <Flutter/Flutter.h>

NS_ASSUME_NONNULL_BEGIN
@interface MioHereTmapBridge : NSObject
+ (void)installWithMessenger:(NSObject<FlutterBinaryMessenger> *)messenger
             bundledMapPath:(nullable NSString *)path
    NS_SWIFT_NAME(install(messenger:bundledMapPath:));
@end
NS_ASSUME_NONNULL_END
