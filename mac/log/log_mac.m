#import <Cocoa/Cocoa.h>
#include <dlfcn.h>
#include "log_mac.h"

enum { YOU, AGENT, ACTION, PROBLEM };

// Selecting is done here because NSTextView's own way holds up the whole app, and so the call, until
// the mouse is let go.
@interface VCLogText : NSTextView
@property NSRange from;
@property NSSelectionGranularity by;
@property (retain) NSPasteboard *board;
@end
@implementation VCLogText
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
- (NSUInteger)under:(NSEvent *)e { return [self characterIndexForInsertionAtPoint:[self convertPoint:e.locationInWindow fromView:nil]]; }
- (void)mouseDown:(NSEvent *)e {
    [self.window makeFirstResponder:self];
    NSUInteger at = [self under:e];
    if (e.modifierFlags & NSEventModifierFlagShift) {
        NSRange s = self.selectedRange;
        self.by = NSSelectByCharacter;
        self.from = NSMakeRange(at < s.location ? NSMaxRange(s) : s.location, 0);
        [self reach:at];
        return;
    }
    self.by = e.clickCount == 2 ? NSSelectByWord : e.clickCount > 2 ? NSSelectByParagraph : NSSelectByCharacter;
    self.from = [self selectionRangeForProposedRange:NSMakeRange(at, 0) granularity:self.by];
    self.selectedRange = self.from;
}
- (void)mouseDragged:(NSEvent *)e { [self autoscroll:e]; [self reach:[self under:e]]; }
- (void)mouseUp:(NSEvent *)e {}
- (void)reach:(NSUInteger)at {
    self.selectedRange = NSUnionRange(self.from, [self selectionRangeForProposedRange:NSMakeRange(at, 0) granularity:self.by]);
}
// Words only: pasting should not bring this window's colors along.
- (NSArray<NSPasteboardType> *)writablePasteboardTypes { return @[NSPasteboardTypeString]; }
- (void)copy:(id)sender {
    if (!self.selectedRange.length) return;
    NSPasteboard *p = self.board ?: NSPasteboard.generalPasteboard;
    [p clearContents];
    [p setString:[self.string substringWithRange:self.selectedRange] forType:NSPasteboardTypeString];
}
@end

@interface VCLog : NSScrollView
@property (retain) VCLogText *text;
@property (retain) NSMutableArray<NSString *> *lines;
@property (retain) NSMutableArray<NSNumber *> *starts;
@property (assign) NSWindow *host;
@property (assign) NSView *back;                        // what had the keyboard before
@property BOOL owed;                                    // was at the end when a drag began
@end

@implementation VCLog
- (instancetype)initWithFrame:(NSRect)r {
    if (!(self = [super initWithFrame:r])) return nil;
    self.lines = [NSMutableArray array];
    self.starts = [NSMutableArray array];
    NSTextStorage *s = [NSTextStorage new];             // kept for good, like the view
    NSLayoutManager *m = [[NSLayoutManager new] autorelease];
    NSTextContainer *c = [[[NSTextContainer alloc] initWithSize:NSMakeSize(100, 1e7)] autorelease];
    c.widthTracksTextView = YES;
    c.lineFragmentPadding = 0;
    [s addLayoutManager:m];
    [m addTextContainer:c];
    self.text = [[[VCLogText alloc] initWithFrame:NSMakeRect(0, 0, 100, 10) textContainer:c] autorelease];
    self.text.editable = NO;
    self.text.selectable = YES;
    self.text.richText = NO;
    self.text.drawsBackground = NO;
    self.text.verticallyResizable = YES;
    self.text.horizontallyResizable = NO;
    self.text.autoresizingMask = NSViewWidthSizable;
    self.text.maxSize = NSMakeSize(1e7, 1e7);
    self.text.textContainerInset = NSZeroSize;
    self.text.selectedTextAttributes = @{NSBackgroundColorAttributeName: [NSColor colorWithSRGBRed:0.353 green:0.290 blue:0.235 alpha:1]};
    [self.text setAccessibilityLabel:@"Transcript"];
    self.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.drawsBackground = NO;
    self.hasVerticalScroller = YES;
    self.autohidesScrollers = YES;
    self.scrollerStyle = NSScrollerStyleOverlay;
    self.documentView = self.text;
    self.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    // Copying works while the transcript has the keyboard. Typing goes back to the message box.
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *e) {
        if (e.window != self.host || self.host.firstResponder != self.text) return e;
        NSEventModifierFlags f = e.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption);
        NSString *k = e.charactersIgnoringModifiers.lowercaseString;
        if (f == NSEventModifierFlagCommand && [k isEqual:@"c"]) { [self.text copy:nil]; return nil; }
        if (f == NSEventModifierFlagCommand && [k isEqual:@"a"]) { [self.text selectAll:nil]; return nil; }
        unichar c = k.length ? [k characterAtIndex:0] : 0;
        if (c >= NSUpArrowFunctionKey && c <= NSModeSwitchFunctionKey) return e;     // arrows, Page Up and so on
        [self.host makeFirstResponder:self.back];
        return e;
    }];
    return self;
}
// Make the text as tall as what is in it.
- (void)fit {
    [self.text.layoutManager ensureLayoutForTextContainer:self.text.textContainer];
    CGFloat h = ceil(NSMaxY([self.text.layoutManager usedRectForTextContainer:self.text.textContainer]));
    [self.text setFrameSize:NSMakeSize(NSWidth(self.contentView.bounds), MAX(h, NSHeight(self.contentView.bounds)))];
}
- (CGFloat)behind {
    [self fit];
    return MAX(0, NSHeight(self.text.frame) - NSMaxY(self.contentView.bounds));
}
- (void)toEnd {
    [self fit];
    [self.contentView scrollToPoint:NSMakePoint(0, MAX(0, NSHeight(self.text.frame) - NSHeight(self.contentView.bounds)))];
    [self reflectScrolledClipView:self.contentView];
}
- (void)setFrameSize:(NSSize)s {
    BOOL end = self.text && self.behind < 4;
    [super setFrameSize:s];
    if (end) [self toEnd];
}
- (NSAttributedString *)styled:(NSString *)s who:(int)who label:(BOOL)label first:(BOOL)first {
    NSColor *muted = [NSColor colorWithSRGBRed:0.647 green:0.616 blue:0.584 alpha:1];
    NSColor *color = label || who == ACTION ? muted : who == PROBLEM ? [NSColor colorWithSRGBRed:0.941 green:0.502 blue:0.416 alpha:1]
                                                                    : [NSColor colorWithSRGBRed:0.961 green:0.941 blue:0.918 alpha:1];
    NSFont *font = label ? [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold]
                         : who == ACTION ? [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular] : [NSFont systemFontOfSize:15];
    NSMutableParagraphStyle *p = [[NSMutableParagraphStyle new] autorelease];
    p.paragraphSpacingBefore = first ? 12 : label ? 0 : 2;
    return [[[NSAttributedString alloc] initWithString:s attributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: color, NSParagraphStyleAttributeName: p}] autorelease];
}
- (void)line:(NSUInteger)i who:(int)who text:(NSString *)t {
    BOOL end = self.owed || self.behind < 4;
    NSTextStorage *s = self.text.textStorage;
    BOOL named = who == YOU || who == AGENT;
    if (i + 1 == self.lines.count && self.lines[i].length && [t hasPrefix:self.lines[i]]) {
        // A reply being written: only the new words are added, so a selection stays as it is.
        [s appendAttributedString:[self styled:[t substringFromIndex:self.lines[i].length] who:who label:NO first:!named && i > 0]];
        self.lines[i] = t;
    } else {
        if (i < self.lines.count) {
            NSUInteger at = self.starts[i].unsignedIntegerValue;
            [s deleteCharactersInRange:NSMakeRange(at, s.length - at)];
            [self.lines removeObjectsInRange:NSMakeRange(i, self.lines.count - i)];
            [self.starts removeObjectsInRange:NSMakeRange(i, self.starts.count - i)];
        }
        [self.starts addObject:@(s.length)];
        [self.lines addObject:t];
        if (s.length) [s appendAttributedString:[self styled:@"\n" who:who label:named first:NO]];
        if (named) [s appendAttributedString:[self styled:who == YOU ? @"You\n" : @"Agent\n" who:who label:YES first:i > 0]];
        [s appendAttributedString:[self styled:t who:who label:NO first:!named && i > 0]];
    }
    // Text does not move under the mouse while you are selecting.
    self.owed = end && (NSEvent.pressedMouseButtons & 1) && self.host.firstResponder == self.text;
    if (end && !self.owed) [self toEnd];
}
- (void)place:(NSRect)r {
    if (!self.host) {
        for (NSWindow *w in NSApp.windows) if (w.visible && !w.parentWindow && [w.title hasPrefix:@"Bloodline"] && ![w isKindOfClass:NSPanel.class]) self.host = w;
        if (!self.host) return;
        self.back = [self.host.firstResponder isKindOfClass:NSView.class] ? (NSView *)self.host.firstResponder : self.host.contentView;
        [self.host.contentView addSubview:self];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(closing:) name:NSWindowWillCloseNotification object:self.host];
    }
    BOOL hide = r.size.width < 1 || r.size.height < 1;
    if (hide && !self.hidden && self.host.firstResponder == self.text) [self.host makeFirstResponder:self.back];
    if (self.hidden != hide) self.hidden = hide;
    if (hide) return;
    NSView *v = self.host.contentView;
    if (!v.flipped) r.origin.y = NSHeight(v.bounds) - NSMaxY(r);
    if (!NSEqualRects(self.frame, r)) self.frame = r;
}
- (void)closing:(NSNotification *)n {
    [NSNotificationCenter.defaultCenter removeObserver:self name:NSWindowWillCloseNotification object:self.host];
    [self removeFromSuperview];
    self.host = nil;
    self.back = nil;
}
@end

static VCLog *view(void) {
    static VCLog *v;
    if (!v) v = [[VCLog alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    return v;
}
static void on_main(void (^f)(void)) { if (NSThread.isMainThread) { @autoreleasepool { f(); } } else dispatch_async(dispatch_get_main_queue(), f); }

void vc_log_place(float x, float y, float w, float h) { on_main(^{ [view() place:NSMakeRect(x, y, w, h)]; }); }
void vc_log_line(uint64_t i, int32_t who, const uint8_t *text, size_t n) {
    NSString *s = [[NSString alloc] initWithBytes:text length:n encoding:NSUTF8StringEncoding] ?: @"";
    on_main(^{ [view() line:i who:who text:s]; [s release]; });
}
void vc_log_clear(void) {
    on_main(^{
        [view().lines removeAllObjects];
        [view().starts removeAllObjects];
        [view().text.textStorage deleteCharactersInRange:NSMakeRange(0, view().text.textStorage.length)];
        [view() toEnd];
    });
}
float vc_log_behind(void) { __block float b = 0; if (NSThread.isMainThread) @autoreleasepool { b = view().behind; } return b; }
void vc_log_scroll(float dy) {
    on_main(^{
        CGEventRef c = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 1, (int32_t)dy);
        [view() scrollWheel:[NSEvent eventWithCGEvent:c]];
        CFRelease(c);
    });
}
static NSEvent *mouse(NSEventType t, NSUInteger at) {
    VCLogText *v = view().text;
    NSRange g = [v.layoutManager glyphRangeForCharacterRange:NSMakeRange(at, 1) actualCharacterRange:NULL];
    NSRect r = [v.layoutManager boundingRectForGlyphRange:g inTextContainer:v.textContainer];
    return [NSEvent mouseEventWithType:t location:[v convertPoint:NSMakePoint(NSMinX(r) + 1, NSMidY(r)) toView:nil] modifierFlags:0
                             timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:v.window.windowNumber context:nil
                           eventNumber:7002 clickCount:1 pressure:t == NSEventTypeLeftMouseUp ? 0 : 1];
}
static NSEvent *key(NSString *k, NSEventModifierFlags f, unsigned short code) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:f timestamp:NSProcessInfo.processInfo.systemUptime
                        windowNumber:view().window.windowNumber context:nil characters:k charactersIgnoringModifiers:k isARepeat:NO keyCode:code];
}
// From the last "Question" to the third word of the reply under it.
void vc_log_drag_copy(void) {
    on_main(^{
        VCLogText *v = view().text;
        v.board = [NSPasteboard pasteboardWithName:@"local.bloodline.test"];
        [v.board clearContents];
        NSUInteger a = [v.string rangeOfString:@"Question" options:NSBackwardsSearch].location;
        if (a == NSNotFound) return;
        NSRange b = [v.string rangeOfString:@"Some more words" options:0 range:NSMakeRange(a, v.string.length - a)];
        if (b.location == NSNotFound) return;
        [v scrollRangeToVisible:NSMakeRange(a, NSMaxRange(b) - a)];
        [NSApp postEvent:mouse(NSEventTypeLeftMouseDown, a) atStart:NO];
        [NSApp postEvent:mouse(NSEventTypeLeftMouseDragged, a + 20) atStart:NO];
        [NSApp postEvent:mouse(NSEventTypeLeftMouseDragged, NSMaxRange(b)) atStart:NO];
        [NSApp postEvent:mouse(NSEventTypeLeftMouseUp, NSMaxRange(b)) atStart:NO];
        [NSApp postEvent:key(@"c", NSEventModifierFlagCommand, 8) atStart:NO];
    });
}
int32_t vc_log_copied(uint8_t *out, size_t cap) {
    __block int32_t n = -1;
    @autoreleasepool {
        NSData *d = [[view().text.board stringForType:NSPasteboardTypeString] dataUsingEncoding:NSUTF8StringEncoding];
        if (d && d.length <= cap) { memcpy(out, d.bytes, d.length); n = (int32_t)d.length; }
        [NSApp postEvent:key(@"x", 0, 7) atStart:NO];      // typing now should leave the transcript
    }
    return n;
}
void vc_log_put(const uint8_t *text, size_t n) {
    @autoreleasepool {
        if (getenv("BLOODLINE_CLIP")) view().text.board = [NSPasteboard pasteboardWithName:@"local.bloodline.test"];      // for tests
        NSString *s = [[[NSString alloc] initWithBytes:text length:n encoding:NSUTF8StringEncoding] autorelease];
        NSPasteboard *p = view().text.board ?: NSPasteboard.generalPasteboard;
        [p clearContents];
        [p setString:s ?: @"" forType:NSPasteboardTypeString];
    }
}
int32_t vc_log_focused(void) { return view().host && view().host.firstResponder == view().text; }
void vc_log_picture(const uint8_t *path, size_t n) {
    NSString *p = [[[NSString alloc] initWithBytes:path length:n encoding:NSUTF8StringEncoding] autorelease];
    NSBitmapImageRep *b = [view() bitmapImageRepForCachingDisplayInRect:view().bounds];
    view().drawsBackground = YES;
    view().backgroundColor = [NSColor colorWithSRGBRed:0.071 green:0.063 blue:0.059 alpha:1];
    [view() cacheDisplayInRect:view().bounds toBitmapImageRep:b];
    view().drawsBackground = NO;
    [[b representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:p atomically:YES];
    // And the whole window as it is on screen. An app may always picture its own window.
    CGImageRef (*shot)(CGRect, uint32_t, uint32_t, uint32_t) = dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    CGImageRef i = shot ? shot(CGRectNull, kCGWindowListOptionIncludingWindow, (uint32_t)view().window.windowNumber, kCGWindowImageBoundsIgnoreFraming) : NULL;
    if (!i) return;
    b = [[[NSBitmapImageRep alloc] initWithCGImage:i] autorelease];
    [[b representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[p stringByAppendingString:@".window.png"] atomically:YES];
    CGImageRelease(i);
}
