// Private window server calls GlassBar uses for itself; they are not public API and may change with macOS.
#import <CoreGraphics/CoreGraphics.h>

typedef int CGSConnectionID;

/// The connection of this process to the window server.
extern CGSConnectionID CGSMainConnectionID(void);

/// Sets a property of a window server connection. With "SetsCursorInBackground" set to true, an app that is
/// not frontmost may hide the pointer.
extern CGError CGSSetConnectionProperty(CGSConnectionID connection, CGSConnectionID target, CFStringRef key, CFTypeRef value);
