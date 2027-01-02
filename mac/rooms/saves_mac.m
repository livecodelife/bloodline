#import "saves_mac.h"

@implementation VCSaves
- (void)download:(WKDownload *)d decideDestinationUsingResponse:(NSURLResponse *)r suggestedFilename:(NSString *)name completionHandler:(void (^)(NSURL *))to {
    if (self.chosen) { to([NSURL fileURLWithPath:[self.chosen stringByAppendingPathComponent:name.lastPathComponent]]); return; }
    NSSavePanel *p = [NSSavePanel savePanel];
    p.nameFieldStringValue = name;
    p.directoryURL = [NSFileManager.defaultManager URLsForDirectory:NSDownloadsDirectory inDomains:NSUserDomainMask].firstObject;
    [p beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse m) {
        // The panel has already asked about replacing a file; WebKit will not write over one.
        if (m == NSModalResponseOK && [NSFileManager.defaultManager fileExistsAtPath:p.URL.path]) [NSFileManager.defaultManager trashItemAtURL:p.URL resultingItemURL:nil error:nil];
        to(m == NSModalResponseOK ? p.URL : nil);
    }];
}
- (void)download:(WKDownload *)d didFailWithError:(NSError *)e resumeData:(NSData *)more {
    if (e.code == NSURLErrorCancelled) return;
    NSAlert *a = [[NSAlert new] autorelease];
    a.messageText = @"Could not save the file";
    a.informativeText = e.localizedDescription ?: @"";
    [a beginSheetModalForWindow:self.window completionHandler:nil];
}
- (void)choose:(WKOpenPanelParameters *)o then:(void (^)(NSArray<NSURL *> *))done {
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.canChooseFiles = YES; p.canChooseDirectories = NO; p.allowsMultipleSelection = o.allowsMultipleSelection;
    [p beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) { done(r == NSModalResponseOK ? p.URLs : nil); }];
}
@end
