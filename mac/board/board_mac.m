#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#include "board_mac.h"

static const CGFloat WIDTH = 420;

@interface VCBoardPanel : NSPanel @end
@implementation VCBoardPanel
- (BOOL)canBecomeKeyWindow { return YES; }
@end

// A click on the board does its work at once, rather than only focusing the board.
@interface VCBoardWeb : WKWebView @end
@implementation VCBoardWeb
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
@end

@interface VCBoard : NSObject <WKNavigationDelegate, WKScriptMessageHandler>
@property (retain) VCBoardPanel *panel;
@property (retain) WKWebView *web;
@property (retain) NSString *state;
@property (retain) NSMutableArray<NSString *> *removed, *said;
@property (assign) NSWindow *parent;
@property BOOL loaded, hide, placing, wide;            // wide: one card fills the screen
@property NSRect before, made;                         // the call window, before and after making room
@end

@implementation VCBoard
- (instancetype)init {
    if (!(self = [super init])) return nil;
    self.removed = [NSMutableArray array];
    self.said = [NSMutableArray array];
    WKWebViewConfiguration *c = [[WKWebViewConfiguration new] autorelease];
    c.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    // Only the page itself can reach this; cards run in sandboxed frames of their own.
    [c.userContentController addScriptMessageHandler:self name:@"board"];
    NSRect r = NSMakeRect(0, 0, WIDTH, 620);
    self.web = [[[VCBoardWeb alloc] initWithFrame:r configuration:c] autorelease];
    self.web.navigationDelegate = self;
    self.web.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.panel = [[[VCBoardPanel alloc] initWithContentRect:r styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                                   backing:NSBackingStoreBuffered defer:NO] autorelease];
    self.panel.releasedWhenClosed = NO;
    self.panel.hidesOnDeactivate = NO;
    self.panel.title = @"Bloodline board";
    self.panel.backgroundColor = [NSColor colorWithSRGBRed:0.102 green:0.094 blue:0.090 alpha:1];
    self.panel.contentView = self.web;
    // The same going back: after using the board, one click in the call window is enough.
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown handler:^NSEvent *(NSEvent *e) {
        if (self.panel.keyWindow && self.parent && e.window == self.parent) [self.parent makeKeyWindow];
        return e;
    }];
    NSString *page = [NSBundle.mainBundle pathForResource:@"board" ofType:@"html"];
    NSString *html = page ? [NSString stringWithContentsOfFile:page encoding:NSUTF8StringEncoding error:nil] : nil;
    [self.web loadHTMLString:html ?: @"The board's page is missing." baseURL:nil];
    return self;
}
- (void)webView:(WKWebView *)w didFinishNavigation:(WKNavigation *)n { self.loaded = YES; [self push]; }
// The page and its cards' own text load; nothing may go anywhere else.
- (void)webView:(WKWebView *)w decidePolicyForNavigationAction:(WKNavigationAction *)a decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    NSString *u = a.request.URL.absoluteString;
    BOOL own = a.targetFrame && ([u isEqual:@"about:blank"] || [u isEqual:@"about:srcdoc"]);
    decide(own ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)w {
    self.loaded = self.wide = NO;
    if (self.panel.visible) [self place];
    [w reload];
}
- (void)userContentController:(WKUserContentController *)u didReceiveScriptMessage:(WKScriptMessage *)m {
    if (m.frameInfo.isMainFrame && m.body == NSNull.null) self.hide = YES;
    if (m.frameInfo.isMainFrame && [m.body isKindOfClass:NSString.class] && self.removed.count < 100) [self.removed addObject:[@"r" stringByAppendingString:m.body]];
    if (!m.frameInfo.isMainFrame || ![m.body isKindOfClass:NSDictionary.class]) return;
    id wide = m.body[@"wide"], send = m.body[@"send"], pages = m.body[@"pages"];
    if ([pages isKindOfClass:NSDictionary.class] && [NSJSONSerialization isValidJSONObject:pages] && self.removed.count < 100) {
        NSData *d = [NSJSONSerialization dataWithJSONObject:pages options:0 error:nil];
        [self.removed addObject:[@"p" stringByAppendingString:[[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] autorelease]]];
    }
    if ([wide isKindOfClass:NSNumber.class] && [wide boolValue] != self.wide) { self.wide = [wide boolValue]; if (self.panel.visible) [self place]; }
    if ([send isKindOfClass:NSString.class] && self.said.count < 20) [self.said addObject:send];
}
- (void)push {
    if (!self.loaded || !self.state) return;
    [self.web callAsyncJavaScript:@"board.set(JSON.parse(state))" arguments:@{@"state": self.state} inFrame:nil
                   inContentWorld:WKContentWorld.pageWorld completionHandler:nil];
}
- (void)place {
    if (!self.parent) return;
    NSRect p = self.parent.frame, s = (self.parent.screen ?: NSScreen.mainScreen).visibleFrame;
    if (self.wide) { [self.panel setFrame:s display:YES]; return; }
    // Make room by moving the call window over, then narrowing it. In full screen the board covers its
    // edge instead.
    CGFloat over = NSMaxX(p) + WIDTH - NSMaxX(s);
    if (over > 0 && !(self.parent.styleMask & NSWindowStyleMaskFullScreen)) {
        CGFloat move = MIN(over, MAX(0, NSMinX(p) - NSMinX(s)));
        p.origin.x -= move;
        p.size.width = MAX(620, NSWidth(p) - (over - move));
        self.placing = YES;
        [self.parent setFrame:p display:YES];
        self.placing = NO;
        p = self.parent.frame;
    }
    [self.panel setFrame:NSMakeRect(MIN(NSMaxX(p), NSMaxX(s) - WIDTH), NSMinY(p), WIDTH, NSHeight(p)) display:YES];
}
- (void)show:(BOOL)on {
    if (!on) {
        BOOL focused = self.panel.keyWindow;
        if (self.parent) [self.parent removeChildWindow:self.panel];
        [self.panel orderOut:nil];
        if (focused) [self.parent makeKeyWindow];      // so the next click or key goes straight to the call
        // Put the call window back, unless you have moved or resized it since.
        if (self.parent && NSEqualRects(self.parent.frame, self.made)) [self.parent setFrame:self.before display:YES];
        return;
    }
    if (!self.parent) {
        for (NSWindow *w in NSApp.windows) if (w != self.panel && w.visible && [w.title hasPrefix:@"Bloodline"]) self.parent = w;
        if (!self.parent) return;
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(resized:) name:NSWindowDidResizeNotification object:self.parent];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(closing:) name:NSWindowWillCloseNotification object:self.parent];
    }
    self.before = self.parent.frame;
    [self place];
    self.made = self.parent.frame;
    [self.parent addChildWindow:self.panel ordered:NSWindowAbove];
}
- (void)resized:(NSNotification *)n { if (self.panel.visible && !self.placing) [self place]; }
- (void)closing:(NSNotification *)n {
    [self show:NO];
    [NSNotificationCenter.defaultCenter removeObserver:self];
    self.parent = nil;
}
@end

static VCBoard *board(void) {
    static VCBoard *b;
    if (!b) b = [VCBoard new];
    return b;
}
static void on_main(void (^f)(void)) { if (NSThread.isMainThread) { @autoreleasepool { f(); } } else dispatch_async(dispatch_get_main_queue(), f); }

void vc_board_show(int32_t on) { on_main(^{ [board() show:on != 0]; }); }
void vc_board_set(const uint8_t *json, size_t n) {
    NSString *s = [[NSString alloc] initWithBytes:json length:n encoding:NSUTF8StringEncoding];
    on_main(^{ board().state = s; [board() push]; [s release]; });
}
int32_t vc_board_event(uint8_t *out, size_t cap) {
    __block int32_t got = -1;
    if (!NSThread.isMainThread) return got;
    @autoreleasepool {
        if (board().hide) { board().hide = NO; return -2; }
        NSMutableArray *r = board().removed;
        if (!r.count) return got;
        NSData *d = [r[0] dataUsingEncoding:NSUTF8StringEncoding];
        if (d.length <= cap) { memcpy(out, d.bytes, d.length); got = (int32_t)d.length; }
        [r removeObjectAtIndex:0];
    }
    return got;
}
int32_t vc_board_said(uint8_t *out, size_t cap) {
    if (!NSThread.isMainThread) return -1;
    int32_t got = -1;
    @autoreleasepool {
        NSMutableArray *r = board().said;
        if (!r.count) return -1;
        NSData *d = [r[0] dataUsingEncoding:NSUTF8StringEncoding];
        if (d.length <= cap) { memcpy(out, d.bytes, d.length); got = (int32_t)d.length; }
        [r removeObjectAtIndex:0];
    }
    return got;
}
int32_t vc_board_width(void) { return (int32_t)NSWidth(board().panel.frame); }
void vc_board_picture(const uint8_t *path, size_t n) {
    NSString *p = [[NSString alloc] initWithBytes:path length:n encoding:NSUTF8StringEncoding];
    on_main(^{
        [board().web takeSnapshotWithConfiguration:nil completionHandler:^(NSImage *i, NSError *e) {
            NSBitmapImageRep *b = i ? [NSBitmapImageRep imageRepWithData:i.TIFFRepresentation] : nil;
            [[b representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:p atomically:YES];
            [p release];
        }];
        // What the cards came out as, for the test to read.
        [board().web evaluateJavaScript:@"JSON.stringify([...document.querySelectorAll('.card')].map(c => [c.querySelector('span').textContent, c.querySelector('iframe').offsetHeight]))"
                      completionHandler:^(id r, NSError *e) {
            [[r ?: e description] writeToFile:[p stringByAppendingString:@".txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        }];
    });
}
void vc_board_wait(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    @autoreleasepool {
        while (end.timeIntervalSinceNow > 0) {
            NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end inMode:NSDefaultRunLoopMode dequeue:YES];
            if (e) [NSApp sendEvent:e];
        }
    }
}
// One real click, with the call window focused as it is just after its toggle was clicked.
void vc_board_press(const uint8_t *js, size_t n) {
    NSString *where = [[NSString alloc] initWithBytes:js length:n encoding:NSUTF8StringEncoding];
    on_main(^{
        VCBoard *b = board();
        [b.parent makeKeyAndOrderFront:nil];
        [b.web evaluateJavaScript:where
                completionHandler:^(id r, NSError *e) {
            if (![r isKindOfClass:NSArray.class]) return;
            NSPoint at = NSMakePoint([r[0] doubleValue], [r[1] doubleValue]);
            if (!b.web.flipped) at.y = NSHeight(b.web.bounds) - at.y;
            at = [b.web convertPoint:at toView:nil];
            fprintf(stderr, "click: call window focused %d, board focused %d\n", b.parent.keyWindow, b.panel.keyWindow);
            for (int up = 0; up < 2; up++)
                [NSApp postEvent:[NSEvent mouseEventWithType:up ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDown location:at modifierFlags:0
                                                   timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:b.panel.windowNumber context:nil
                                                 eventNumber:7001 clickCount:1 pressure:up ? 0 : 1] atStart:NO];
        }];
        [where release];
    });
}
