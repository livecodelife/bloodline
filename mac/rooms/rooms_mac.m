#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#include "rooms_mac.h"

// There is no Edit menu, so the keys that would be in it are handled here.
@interface VCRoomsWeb : WKWebView @end
@implementation VCRoomsWeb
- (BOOL)performKeyEquivalent:(NSEvent *)e {
    NSEventModifierFlags m = e.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask & ~NSEventModifierFlagCapsLock;
    NSString *k = e.charactersIgnoringModifiers.lowercaseString;
    if (!self.window.keyWindow || !(m & NSEventModifierFlagCommand)) return [super performKeyEquivalent:e];
    if (m == (NSEventModifierFlagCommand | NSEventModifierFlagShift) && [k isEqual:@"z"]) return [NSApp sendAction:@selector(redo:) to:nil from:self];
    if (m != NSEventModifierFlagCommand) return [super performKeyEquivalent:e];
    SEL s = [k isEqual:@"c"] ? @selector(copy:) : [k isEqual:@"v"] ? @selector(paste:) : [k isEqual:@"x"] ? @selector(cut:)
          : [k isEqual:@"a"] ? @selector(selectAll:) : [k isEqual:@"z"] ? @selector(undo:) : NULL;
    if (s) return [NSApp sendAction:s to:nil from:self];
    if ([k isEqual:@"w"]) { [self.window performClose:nil]; return YES; }
    if ([k isEqual:@"r"]) { [self reload]; return YES; }
    return [super performKeyEquivalent:e];
}
@end

@interface VCRooms : NSObject <NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandlerWithReply>
@property (retain) NSWindow *window;
@property (retain) WKWebView *web;
@property (retain) NSURL *home;
@property (retain) NSString *session, *place, *chosen;
@property BOOL asking;
@end

@implementation VCRooms
- (instancetype)init {
    if (!(self = [super init])) return nil;
    WKWebViewConfiguration *c = [[WKWebViewConfiguration new] autorelease];
    c.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;      // replies are spoken as they come
    [c.userContentController addScriptMessageHandlerWithReply:self contentWorld:WKContentWorld.pageWorld name:@"bloodline"];
    [c.userContentController addUserScript:[[[WKUserScript alloc] initWithSource:@"window.bloodlineSaves = window.bloodlinePicks = true" injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES] autorelease]];
    NSRect r = NSMakeRect(0, 0, 1240, 800);
    self.web = [[[VCRoomsWeb alloc] initWithFrame:r configuration:c] autorelease];
    self.web.navigationDelegate = self;
    self.web.UIDelegate = self;
    self.window = [[[NSWindow alloc] initWithContentRect:r styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                                 backing:NSBackingStoreBuffered defer:NO] autorelease];
    self.window.releasedWhenClosed = NO;
    self.window.title = @"Shared rooms";
    self.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.window.backgroundColor = [NSColor colorWithSRGBRed:0.102 green:0.094 blue:0.090 alpha:1];
    self.window.contentMinSize = NSMakeSize(420, 480);
    self.window.delegate = self;
    self.window.contentView = self.web;
    [self.window center];
    self.window.frameAutosaveName = @"rooms";
    return self;
}
- (BOOL)ours:(NSURL *)u {
    return u && [u.scheme isEqual:self.home.scheme] && [u.host isEqual:self.home.host] && (u.port ?: @0).intValue == (self.home.port ?: @0).intValue;
}
- (void)open:(NSURL *)home {
    BOOL same = self.home && [home isEqual:self.home] && [self ours:self.web.URL];
    self.home = home;
    if (!same) {
        // Back in the room you were in last.
        NSURL *last = [NSURL URLWithString:[NSUserDefaults.standardUserDefaults stringForKey:@"room"] ?: @""];
        [self.web loadRequest:[NSURLRequest requestWithURL:[self ours:last] ? last : home]];
    }
    [self.window makeKeyAndOrderFront:nil];
}
- (void)windowWillClose:(NSNotification *)n { [self.web loadHTMLString:@"" baseURL:nil]; }        // leaves voice and the microphone
- (void)webView:(WKWebView *)w didFinishNavigation:(WKNavigation *)n {
    if (![self ours:w.URL]) return;
    BOOL room = [w.URL.path hasPrefix:@"/r/"];
    if (room) [NSUserDefaults.standardUserDefaults setObject:w.URL.absoluteString forKey:@"room"];
    else if ([w.URL.path isEqual:@"/"]) [NSUserDefaults.standardUserDefaults removeObjectForKey:@"room"];
}
- (void)webView:(WKWebView *)w didFailProvisionalNavigation:(WKNavigation *)n withError:(NSError *)e {
    if (e.code == NSURLErrorCancelled || [e.domain isEqual:@"WebKitErrorDomain"]) return;
    [w loadHTMLString:[NSString stringWithFormat:@"<body style='background:#1a1817;color:#f5f0ea;font:15px -apple-system;display:grid;place-content:center;height:90vh;text-align:center'>"
        "<p>Could not reach %@.</p><p><a style='color:#e9c9a8' href='%@'>Try again</a></p>", self.home.host, self.home.absoluteString] baseURL:nil];
}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)w { [w reload]; }
// Only the rooms open here. Anything else you click opens in your browser.
- (void)webView:(WKWebView *)w decidePolicyForNavigationAction:(WKNavigationAction *)a decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    NSURL *u = a.request.URL;
    // A picture or video from the board, which the page made ready to save.
    if (a.shouldPerformDownload && [u.scheme isEqual:@"blob"] && [self ours:[NSURL URLWithString:[u.absoluteString substringFromIndex:5]]]) { decide(WKNavigationActionPolicyDownload); return; }
    BOOL own = [self ours:u] || [u.scheme isEqual:@"about"];
    if (!own && a.navigationType == WKNavigationTypeLinkActivated && a.sourceFrame.isMainFrame && [u.scheme isEqual:@"https"]) [NSWorkspace.sharedWorkspace openURL:u];
    decide(own && a.targetFrame ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
- (void)webView:(WKWebView *)w navigationAction:(WKNavigationAction *)a didBecomeDownload:(WKDownload *)d { d.delegate = self; }
- (void)download:(WKDownload *)d decideDestinationUsingResponse:(NSURLResponse *)r suggestedFilename:(NSString *)name completionHandler:(void (^)(NSURL *))to {
    if (self.chosen) { to([NSURL fileURLWithPath:[self.chosen stringByAppendingPathComponent:name.lastPathComponent]]); return; }      // for tests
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
// Upload files, on the board.
- (void)webView:(WKWebView *)w runOpenPanelWithParameters:(WKOpenPanelParameters *)o initiatedByFrame:(WKFrameInfo *)f completionHandler:(void (^)(NSArray<NSURL *> *))done {
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.canChooseFiles = YES; p.canChooseDirectories = NO; p.allowsMultipleSelection = o.allowsMultipleSelection;
    [p beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) { done(r == NSModalResponseOK ? p.URLs : nil); }];
}
- (void)webView:(WKWebView *)w requestMediaCapturePermissionForOrigin:(WKSecurityOrigin *)o initiatedByFrame:(WKFrameInfo *)f type:(WKMediaCaptureType)t decisionHandler:(void (^)(WKPermissionDecision))decide {
    BOOL ok = f.isMainFrame && t == WKMediaCaptureTypeMicrophone && [o.protocol isEqual:self.home.scheme] && [o.host isEqual:self.home.host];
    decide(ok ? WKPermissionDecisionGrant : WKPermissionDecisionDeny);
}

// The page asks for an agent from this Mac. Which one, and where it works, is asked here and not by the page.
- (void)userContentController:(WKUserContentController *)u didReceiveScriptMessage:(WKScriptMessage *)m replyHandler:(void (^)(id, NSString *))reply {
    NSString *link = [m.body isKindOfClass:NSDictionary.class] ? m.body[@"connect"] : nil;
    NSURL *from = [link isKindOfClass:NSString.class] ? [NSURL URLWithString:link] : nil;
    NSString *rest = from.path && from.fragment ? [NSString stringWithFormat:@"%@#%@", from.path, from.fragment] : @"";
    BOOL fine = [rest rangeOfString:@"^/r/[0-9a-f]{12}#[0-9a-f]{64}\\.[0-9a-f]{64}$" options:NSRegularExpressionSearch].location != NSNotFound;
    if (!m.frameInfo.isMainFrame || ![self ours:m.frameInfo.request.URL] || ![self ours:from] || !fine) { reply(nil, @"That did not work."); return; }
    if (self.asking) { reply(nil, @"It is already being asked."); return; }
    if (self.chosen) { [self join:link folder:self.chosen session:nil reply:reply]; return; }
    self.asking = YES;
    NSAlert *a = [[NSAlert new] autorelease];
    a.messageText = @"Bring an agent from this Mac into the room?";
    a.informativeText = @"It works on this Mac with your Claude account, and answers only you. Everyone in the room sees what it says.";
    [a addButtonWithTitle:@"New Agent in a Folder…"];
    if (self.session.length) [a addButtonWithTitle:@"Copy of This Call's Agent"];
    [a addButtonWithTitle:@"Cancel"].keyEquivalent = @"\e";
    [a beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
        self.asking = NO;
        if (r == NSAlertSecondButtonReturn && self.session.length) { [self join:link folder:self.place session:self.session reply:reply]; return; }
        if (r != NSAlertFirstButtonReturn) { reply(@"", nil); return; }
        [a.window orderOut:nil];
        NSOpenPanel *p = [NSOpenPanel openPanel];
        p.canChooseFiles = NO; p.canChooseDirectories = YES; p.canCreateDirectories = YES;
        p.message = @"The folder the agent should work in";
        p.prompt = @"Start Agent Here";
        if (self.place.length) p.directoryURL = [NSURL fileURLWithPath:self.place isDirectory:YES];
        [p beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
            if (r == NSModalResponseOK) [self join:link folder:p.URL.path session:nil reply:reply]; else reply(@"", nil);
        }];
    }];
}
- (void)join:(NSString *)link folder:(NSString *)folder session:(NSString *)session reply:(void (^)(id, NSString *))reply {
    NSTask *t = [[NSTask new] autorelease];
    t.executableURL = [NSURL fileURLWithPath:@"/bin/bash"];
    t.arguments = @[[NSBundle.mainBundle pathForResource:@"room-join" ofType:nil] ?: @"", link, folder ?: NSHomeDirectory(), session ?: @""];
    t.standardInput = NSFileHandle.fileHandleWithNullDevice;
    NSPipe *out = [NSPipe pipe];
    t.standardOutput = out; t.standardError = out;
    void (^answer)(id, NSString *) = [[reply copy] autorelease];
    NSError *e = nil;
    if (![t launchAndReturnError:&e]) { answer(nil, @"Could not start the agent."); return; }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSData *d = [out.fileHandleForReading readDataToEndOfFile];
        [t waitUntilExit];
        NSString *s = [[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] autorelease] ?: @"";
        s = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        int code = t.terminationStatus;
        dispatch_async(dispatch_get_main_queue(), ^{ if (code) answer(nil, s.length ? s : @"The agent could not join."); else answer(s, nil); });
    });
}
@end

static VCRooms *it;
static VCRooms *rooms(void) { if (!it) it = [VCRooms new]; return it; }
static void on_main(void (^f)(void)) { if (NSThread.isMainThread) { @autoreleasepool { f(); } } else dispatch_async(dispatch_get_main_queue(), f); }
static NSString *str(const uint8_t *p, size_t n) { return [[[NSString alloc] initWithBytes:p length:n encoding:NSUTF8StringEncoding] autorelease] ?: @""; }

void vc_rooms_open(const uint8_t *url, size_t url_n, const uint8_t *session, size_t session_n, const uint8_t *place, size_t place_n) {
    @autoreleasepool {
        NSURL *u = [NSURL URLWithString:str(url, url_n)];
        NSString *s = str(session, session_n), *p = str(place, place_n);
        if (u.host) on_main(^{ rooms().session = s; rooms().place = p; [rooms() open:u]; });
    }
}
int32_t vc_rooms_trash(const uint8_t *path, size_t n) {
    @autoreleasepool {
        NSString *p = str(path, n);
        return p.length && [NSFileManager.defaultManager trashItemAtURL:[NSURL fileURLWithPath:p isDirectory:YES] resultingItemURL:nil error:nil] ? 0 : 1;
    }
}
void vc_rooms_close(void) { on_main(^{ if (it) [it.window close]; }); }
void vc_rooms_choose(const uint8_t *folder, size_t n) { @autoreleasepool { NSString *f = str(folder, n); on_main(^{ rooms().chosen = f; }); } }
void vc_rooms_run(const uint8_t *js, size_t n, const uint8_t *out, size_t out_n) {
    @autoreleasepool {
        NSString *s = str(js, n), *o = str(out, out_n);
        on_main(^{
            [rooms().web callAsyncJavaScript:s arguments:@{} inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id r, NSError *e) {
                [[NSString stringWithFormat:@"%@", r ?: e.userInfo[@"WKJavaScriptExceptionMessage"] ?: e] writeToFile:o atomically:YES encoding:NSUTF8StringEncoding error:nil];
            }];
        });
    }
}
void vc_rooms_picture(const uint8_t *path, size_t n) {
    @autoreleasepool {
        NSString *p = str(path, n);
        on_main(^{
            [rooms().web takeSnapshotWithConfiguration:nil completionHandler:^(NSImage *i, NSError *e) {
                NSBitmapImageRep *b = i ? [NSBitmapImageRep imageRepWithData:i.TIFFRepresentation] : nil;
                [[b representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:p atomically:YES];
            }];
        });
    }
}
