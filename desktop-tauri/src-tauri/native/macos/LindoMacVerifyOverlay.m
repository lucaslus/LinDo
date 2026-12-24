// @contract
// Owned state:    none (LindoBridgePanel, LindoVerifyMaskView, LindoCfScriptHandler decls)
// Inputs/Events:  panel appearance, verify mask view hit-testing
// Forbidden:      owning session or cookie state inside panel/mask views
// Log tag:        [macos.verify_overlay]
// Targeted test:  cargo check --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked --tests

@interface LindoBridgePanel : NSPanel
@end
@implementation LindoBridgePanel
- (BOOL)canBecomeKeyWindow { return self.isVisible; }
- (void)cancelOperation:(id)sender {
    if ([self.delegate respondsToSelector:@selector(windowShouldClose:)]) {
        [self.delegate windowShouldClose:self];
    }
}
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    NSEventModifierFlags flags = event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask;
    NSString *key = event.charactersIgnoringModifiers.lowercaseString;
    if (flags == NSEventModifierFlagCommand) {
        if ([key isEqualToString:@"w"]) {
            if ([self.delegate respondsToSelector:@selector(windowShouldClose:)]) {
                [self.delegate windowShouldClose:self];
            }
            return YES;
        }
        if ([key isEqualToString:@"x"]) return [NSApp sendAction:@selector(cut:) to:nil from:self];
        if ([key isEqualToString:@"c"]) return [NSApp sendAction:@selector(copy:) to:nil from:self];
        if ([key isEqualToString:@"v"]) return [NSApp sendAction:@selector(paste:) to:nil from:self];
        if ([key isEqualToString:@"a"]) return [NSApp sendAction:@selector(selectAll:) to:nil from:self];
        if ([key isEqualToString:@"z"]) return [NSApp sendAction:NSSelectorFromString(@"undo:") to:nil from:self];
    } else if (flags == (NSEventModifierFlagCommand | NSEventModifierFlagShift)) {
        if ([key isEqualToString:@"z"]) return [NSApp sendAction:NSSelectorFromString(@"redo:") to:nil from:self];
    }
    return [super performKeyEquivalent:event];
}
@end

@interface LindoVerifyMaskView : NSView
@end
@implementation LindoVerifyMaskView
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)mouseDown:(NSEvent *)event {}
- (void)mouseUp:(NSEvent *)event {}
- (void)rightMouseDown:(NSEvent *)event {}
- (void)scrollWheel:(NSEvent *)event {}
@end

@class LindoBridgeHost;

@interface LindoCfScriptHandler : NSObject <WKScriptMessageHandler>
@property (weak) LindoBridgeHost *host;
@end

