#import <AppKit/AppKit.h>
@interface DropFixture : NSObject <NSDraggingInfo>
- (instancetype)initWithBoard:(NSPasteboard *)board;
@end
