// Saving a file from a page, and choosing files for it: the same for the board and the shared rooms.
#pragma once
#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
@interface VCSaves : NSObject <WKDownloadDelegate>
@property (assign) NSWindow *window;
@property (retain) NSString *chosen;      // for tests: the folder to save in without asking
- (void)choose:(WKOpenPanelParameters *)o then:(void (^)(NSArray<NSURL *> *))done;
@end
