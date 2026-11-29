#import "DropFixture.h"
@implementation DropFixture {
    NSPasteboard *board_;
}
@synthesize draggingFormation, animatesToDestination, numberOfValidItemsForDrop;
-(instancetype)initWithBoard:(NSPasteboard *)board { if((self=[super init])) board_=board; return self; }
-(NSPasteboard *)draggingPasteboard { return board_; }
-(id)draggingSource { return nil; }
-(NSWindow *)draggingDestinationWindow { return nil; }
-(NSDragOperation)draggingSourceOperationMask { return NSDragOperationCopy; }
-(NSPoint)draggingLocation { return NSMakePoint(40,60); }
-(NSPoint)draggedImageLocation { return NSZeroPoint; }
-(NSImage *)draggedImage { return nil; }
-(NSInteger)draggingSequenceNumber { return 1; }
-(void)slideDraggedImageTo:(NSPoint)screenPoint {}
-(NSArray *)namesOfPromisedFilesDroppedAtDestination:(NSURL *)dropDestination { return nil; }
-(void)enumerateDraggingItemsWithOptions:(NSDraggingItemEnumerationOptions)opts forView:(NSView *)view classes:(NSArray<Class> *)cls searchOptions:(NSDictionary *)opts2 usingBlock:(void (^)(NSDraggingItem *, NSInteger, BOOL *))block {}
-(NSSpringLoadingHighlight)springLoadingHighlight { return NSSpringLoadingHighlightNone; }
-(void)resetSpringLoading {}
@end
