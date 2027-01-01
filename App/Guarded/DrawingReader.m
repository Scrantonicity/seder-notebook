#import "DrawingReader.h"

PKDrawing *SNReadDrawing(NSData *data) {
    @try {
        return [[PKDrawing alloc] initWithData:data error:nil];
    } @catch (NSException *exception) {
        return nil;
    }
}
