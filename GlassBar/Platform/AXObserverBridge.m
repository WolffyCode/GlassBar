#import "AXObserverBridge.h"

// Swift cannot call AXObserverCreate directly with this SDK (the call fails to type-check),
// so the callback is wrapped in a block here.

static void AXObserverBridgeTrampoline(AXObserverRef observer, AXUIElementRef element, CFStringRef notification, void *refcon) {
    AXObserverHandler handler = (__bridge AXObserverHandler)refcon;
    if (handler) handler(element, (__bridge NSString *)notification);
}

AXObserverRef AXObserverBridgeCreate(pid_t pid, AXObserverHandler handler) {
    AXObserverRef observer = NULL;
    if (AXObserverCreate(pid, AXObserverBridgeTrampoline, &observer) != kAXErrorSuccess || observer == NULL) return NULL;
    return (AXObserverRef)CFAutorelease(observer);
}

BOOL AXObserverBridgeAddNotification(AXObserverRef observer, AXUIElementRef element, NSString *notification) {
    return AXObserverAddNotification(observer, element, (__bridge CFStringRef)notification, NULL) == kAXErrorSuccess;
}
