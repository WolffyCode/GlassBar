#import <Foundation/Foundation.h>
#import <ApplicationServices/ApplicationServices.h>

NS_ASSUME_NONNULL_BEGIN

/// Called on the observer thread when a registered notification fires.
typedef void (^AXObserverHandler)(AXUIElementRef element, NSString *notification);

CF_RETURNS_NOT_RETAINED AXObserverRef __nullable AXObserverBridgeCreate(pid_t pid, AXObserverHandler handler);
BOOL AXObserverBridgeAddNotification(AXObserverRef observer, AXUIElementRef element, NSString *notification);

NS_ASSUME_NONNULL_END
