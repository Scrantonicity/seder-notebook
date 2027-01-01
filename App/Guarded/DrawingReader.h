#import <PencilKit/PencilKit.h>

/// The drawing in these bytes; nil when PencilKit cannot read them. From damaged bytes it may throw an
/// Objective-C exception, which Swift cannot catch and which closes the app. It is caught here.
/// Called from one place: `PKDrawing.read`.
PKDrawing *_Nullable SNReadDrawing(NSData *_Nonnull data);
