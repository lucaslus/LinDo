// @contract
// Owned state:    gHost, gBrowser, high-refresh feature refs
// Inputs/Events:  LindoBrowseHost, cookie store ops, exported lindo_bridge_* C-ABI entry points
// Forbidden:      bypassing main-thread AppKit/WebKit dispatch requirements
// Log tag:        [macos.bridge]
// Targeted test:  cargo check --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked --tests

static LindoBridgeHost *gHost = nil;

__attribute__((visibility("default"))) int lindo_macos_process_memory(
    uint64_t *rss_bytes,
    uint64_t *peak_rss_bytes,
    uint64_t *footprint_bytes
) {
    if (rss_bytes) *rss_bytes = 0;
    if (peak_rss_bytes) *peak_rss_bytes = 0;
    if (footprint_bytes) *footprint_bytes = 0;

    mach_task_basic_info_data_t basic_info;
    mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
    kern_return_t kr = task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&basic_info, &count);
    if (kr == KERN_SUCCESS) {
        if (rss_bytes) *rss_bytes = (uint64_t)basic_info.resident_size;
        if (peak_rss_bytes) *peak_rss_bytes = (uint64_t)basic_info.resident_size_max;
    }

    struct rusage ru;
    if (getrusage(RUSAGE_SELF, &ru) == 0 && ru.ru_maxrss > 0) {
        uint64_t ru_peak = (uint64_t)ru.ru_maxrss;
        if (peak_rss_bytes && ru_peak > *peak_rss_bytes) {
            *peak_rss_bytes = ru_peak;
        }
    }

    task_vm_info_data_t vm_info;
    mach_msg_type_number_t vm_count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&vm_info, &vm_count) == KERN_SUCCESS) {
        if (footprint_bytes) *footprint_bytes = (uint64_t)vm_info.phys_footprint;
    }

    return (kr == KERN_SUCCESS) ? 0 : -1;
}

__attribute__((visibility("default"))) int lindo_macos_process_cpu_ms(
    uint64_t *user_ms,
    uint64_t *sys_ms
) {
    if (user_ms) *user_ms = 0;
    if (sys_ms) *sys_ms = 0;
    struct rusage ru;
    if (getrusage(RUSAGE_SELF, &ru) != 0) return -1;
    if (user_ms) {
        *user_ms = (uint64_t)ru.ru_utime.tv_sec * 1000ULL + (uint64_t)(ru.ru_utime.tv_usec / 1000);
    }
    if (sys_ms) {
        *sys_ms = (uint64_t)ru.ru_stime.tv_sec * 1000ULL + (uint64_t)(ru.ru_stime.tv_usec / 1000);
    }
    return 0;
}

static void lindoNotifyBridgeRequestCompleted(long long request) {
    if (request <= 0) return;
    if ([NSThread isMainThread]) {
        if (gHost) [gHost endBridgeActivityForRequest:request];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (gHost) [gHost endBridgeActivityForRequest:request];
        });
    }
}

@interface LindoBrowseWindow : NSWindow
@property (weak) WKWebView *webRef;
@end
@implementation LindoBrowseWindow
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    NSEventModifierFlags flags = event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask;
    NSString *key = event.charactersIgnoringModifiers.lowercaseString;
    if (flags == NSEventModifierFlagCommand) {
        if ([key isEqualToString:@"w"]) { [self performClose:nil]; return YES; }
        if ([key isEqualToString:@"r"]) { [self.webRef reload]; return YES; }
        if ([key isEqualToString:@"["]) { if (self.webRef.canGoBack) [self.webRef goBack]; return YES; }
        if ([key isEqualToString:@"]"]) { if (self.webRef.canGoForward) [self.webRef goForward]; return YES; }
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
- (void)cancelOperation:(id)sender {
    [self performClose:sender];
}
@end

@interface LindoAttachmentSave : NSObject
@property NSSavePanel *panel;
@property NSURL *destination;
@property NSURL *stagedFile;
@property BOOL replacingFile;
@end

@implementation LindoAttachmentSave
@end

@interface LindoBrowseHost : NSObject <WKNavigationDelegate, WKUIDelegate, NSWindowDelegate, WKDownloadDelegate>
@property WKWebView *web;
@property LindoBrowseWindow *window;
@property NSProgressIndicator *progress;
@property NSTextField *titleLabel;
@property NSButton *backBtn;
@property NSButton *fwdBtn;
@property WKNavigation *pendingOpen;
@property BOOL pendingCompact;
@property BOOL currentCompact;
@property NSMapTable<WKDownload *, LindoAttachmentSave *> *downloads API_AVAILABLE(macos(11.3));
@property BOOL invalidated;
- (void)invalidate;
@end

@implementation LindoBrowseHost
- (instancetype)init {
    return [self initWithDataStore:WKWebsiteDataStore.defaultDataStore];
}
- (instancetype)initWithDataStore:(WKWebsiteDataStore *)store {
    self = [super init];
    if (self) {
        if (@available(macOS 11.3, *)) {
            _downloads = NSMapTable.strongToStrongObjectsMapTable;
        }
        WKWebViewConfiguration *config = [WKWebViewConfiguration new];
        config.processPool = lindoSharedForumProcessPool();
        config.websiteDataStore = store;
        config.applicationNameForUserAgent = lindoSafariAppNameForUserAgent();

        NSRect initRect = NSMakeRect(0, 0, 1120, 780);
        _web = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 1120, 736) configuration:config];
        _web.navigationDelegate = self;
        _web.UIDelegate = self;
        _web.allowsBackForwardNavigationGestures = YES;
        _web.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;

        _window = [[LindoBrowseWindow alloc]
            initWithContentRect:initRect
                      styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView
                        backing:NSBackingStoreBuffered
                          defer:NO];
        _window.webRef = _web;
        _window.releasedWhenClosed = NO;
        _window.delegate = self;
        _window.titleVisibility = NSWindowTitleHidden;
        _window.titlebarAppearsTransparent = YES;
        _window.minSize = NSMakeSize(720, 520);

        NSView *root = [[NSView alloc] initWithFrame:initRect];
        root.wantsLayer = YES;
        root.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [_web setFrame:NSMakeRect(0, 0, 1120, 736)];
        [root addSubview:_web];

        NSView *bar = [[NSView alloc] initWithFrame:NSMakeRect(0, 736, 1120, 44)];
        bar.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;

        _backBtn = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"chevron.left" accessibilityDescription:@"后退"]
                                      target:self
                                      action:@selector(goBack:)];
        _backBtn.bordered = NO;
        _backBtn.frame = NSMakeRect(84, 8, 28, 28);
        _backBtn.enabled = NO;
        [bar addSubview:_backBtn];

        _fwdBtn = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"chevron.right" accessibilityDescription:@"前进"]
                                     target:self
                                     action:@selector(goForward:)];
        _fwdBtn.bordered = NO;
        _fwdBtn.frame = NSMakeRect(114, 8, 28, 28);
        _fwdBtn.enabled = NO;
        [bar addSubview:_fwdBtn];

        _titleLabel = [NSTextField labelWithString:@"LINUX DO"];
        _titleLabel.textColor = NSColor.secondaryLabelColor;
        _titleLabel.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium];
        _titleLabel.alignment = NSTextAlignmentCenter;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _titleLabel.frame = NSMakeRect(160, 13, 800, 18);
        _titleLabel.autoresizingMask = NSViewWidthSizable;
        [bar addSubview:_titleLabel];

        _progress = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(1016, 13, 16, 16)];
        _progress.style = NSProgressIndicatorStyleSpinning;
        _progress.controlSize = NSControlSizeSmall;
        _progress.displayedWhenStopped = NO;
        _progress.autoresizingMask = NSViewMinXMargin;
        [bar addSubview:_progress];

        NSButton *reload = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"arrow.clockwise" accessibilityDescription:@"刷新"]
                                              target:self
                                              action:@selector(reloadPage:)];
        reload.bordered = NO;
        reload.frame = NSMakeRect(1042, 8, 28, 28);
        reload.autoresizingMask = NSViewMinXMargin;
        [bar addSubview:reload];

        NSButton *openExt = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"safari" accessibilityDescription:@"在默认浏览器中打开"]
                                               target:self
                                               action:@selector(openExternal:)];
        openExt.bordered = NO;
        openExt.toolTip = @"在系统默认浏览器中打开";
        openExt.frame = NSMakeRect(1078, 8, 28, 28);
        openExt.autoresizingMask = NSViewMinXMargin;
        [bar addSubview:openExt];

        [root addSubview:bar];
        _window.contentView = root;
    }
    return self;
}

- (void)syncNavState {
    _backBtn.enabled = _web.canGoBack;
    _fwdBtn.enabled = _web.canGoForward;
    NSString *pageTitle = _web.title;
    NSString *host = _web.URL.host ?: @"linux.do";
    if (pageTitle.length > 0) {
        _titleLabel.stringValue = [NSString stringWithFormat:@"%@ · %@", pageTitle, host];
    } else {
        _titleLabel.stringValue = host;
    }
}

- (void)goBack:(id)sender { if (_web.canGoBack) [_web goBack]; }
- (void)goForward:(id)sender { if (_web.canGoForward) [_web goForward]; }
- (void)reloadPage:(id)sender { [_web reload]; }
- (void)openExternal:(id)sender {
    NSURL *u = _web.URL;
    if (u) [[NSWorkspace sharedWorkspace] openURL:u];
}

- (void)openUrl:(NSURL *)url dark:(BOOL)dark compact:(BOOL)compact {
    NSColor *bg = dark
        ? [NSColor colorWithRed:0.063 green:0.071 blue:0.090 alpha:1.0]
        : [NSColor colorWithRed:0.97 green:0.975 blue:0.985 alpha:1.0];
    _window.appearance = [NSAppearance appearanceNamed:dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    _window.contentView.layer.backgroundColor = bg.CGColor;
    if (@available(macOS 12.0, *)) {
        if ([_web respondsToSelector:@selector(setUnderPageBackgroundColor:)]) {
            [_web setUnderPageBackgroundColor:bg];
        }
    }
    _pendingCompact = compact;
    _titleLabel.stringValue = url.host ?: @"linux.do";
    // Attachment responses never commit a document. Keep the previous page in the
    // background until the requested navigation actually has a page to present.
    __weak LindoBrowseHost *weakSelf = self;
    lindoLoadBrowseRequest(_web, [NSURLRequest requestWithURL:url], ^(WKNavigation *navigation, NSError *error) {
        LindoBrowseHost *browser = weakSelf;
        if (!browser) return;
        if (error) {
            if (error.code != NSURLErrorCancelled) {
                [browser reportError:@"页面暂时无法打开" detail:error.localizedDescription];
            }
            return;
        }
        browser.pendingOpen = navigation;
    });
}
- (void)presentPage {
    BOOL modeChanged = (_currentCompact != _pendingCompact);
    _currentCompact = _pendingCompact;
    _window.minSize = _currentCompact ? NSMakeSize(380, 520) : NSMakeSize(720, 520);
    if (!_window.isVisible || modeChanged) {
        NSScreen *screen = NSScreen.mainScreen;
        if (screen) {
            NSRect vis = screen.visibleFrame;
            CGFloat w = _currentCompact
                ? MIN(460.0, MAX(380.0, vis.size.width * 0.92))
                : MIN(1160.0, MAX(820.0, vis.size.width * 0.80));
            CGFloat h = _currentCompact
                ? MIN(680.0, MAX(520.0, vis.size.height * 0.86))
                : MIN(820.0, MAX(580.0, vis.size.height * 0.84));
            [_window setFrame:NSMakeRect(
                vis.origin.x + (vis.size.width - w) * 0.5,
                vis.origin.y + (vis.size.height - h) * 0.5,
                w,
                h
            ) display:YES];
        } else {
            [_window center];
        }
    }
    [NSApp activateIgnoringOtherApps:YES];
    [_window makeKeyAndOrderFront:nil];
    [_window makeFirstResponder:_web];
}

- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(WKNavigation *)nav {
    [_progress startAnimation:nil];
    [self syncNavState];
}
- (void)parkWebViewToBlankIfNoDownloads {
    lindoCancelProtectedRequest(_web);
    BOOL hasActiveDownloads = NO;
    if (@available(macOS 11.3, *)) {
        hasActiveDownloads = (_downloads.count > 0);
    }
    if (hasActiveDownloads) return;
    [_progress stopAnimation:nil];
    [_web stopLoading];
    NSString *cur = _web.URL.absoluteString ?: @"";
    if (![cur isEqualToString:@"about:blank"]) {
        [_web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"about:blank"]]];
    }
}
- (void)windowWillClose:(NSNotification *)notification {
    _pendingOpen = nil;
    // Unload closed in-app Chat / Red Envelope / Connect SPAs so hidden Discourse pages do not burn CPU.
    [self parkWebViewToBlankIfNoDownloads];
}
- (void)webView:(WKWebView *)webView didCommitNavigation:(WKNavigation *)nav {
    if (!_invalidated && nav == _pendingOpen) {
        _pendingOpen = nil;
        [self presentPage];
    }
    [self syncNavState];
}
- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)nav {
    [_progress stopAnimation:nil];
    [self syncNavState];
}
- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)nav withError:(NSError *)error {
    [_progress stopAnimation:nil];
    [self syncNavState];
}
- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)nav withError:(NSError *)error {
    [_progress stopAnimation:nil];
    if (nav == _pendingOpen) {
        _pendingOpen = nil;
        BOOL cancelled = [error.domain isEqual:NSURLErrorDomain] && error.code == NSURLErrorCancelled;
        BOOL handledByPolicy = error.code == 102 &&
            ([error.domain isEqual:@"WebKitErrorDomain"] || [error.domain isEqual:WKErrorDomain]);
        if (!cancelled && !handledByPolicy) [self reportError:@"链接未能打开" detail:error.localizedDescription];
    }
    [self syncNavState];
}
- (void)reportError:(NSString *)title detail:(NSString *)detail {
    if (_invalidated) return;
    NSAlert *alert = [NSAlert new];
    alert.messageText = title;
    alert.informativeText = detail ?: @"请稍后重试。";
    [alert addButtonWithTitle:@"好"];
    if (NSApp.keyWindow) [alert beginSheetModalForWindow:NSApp.keyWindow completionHandler:nil];
    else [alert runModal];
}
- (void)presentSavePanel:(NSSavePanel *)panel completion:(void (^)(NSURL *))completion {
    void (^finish)(NSModalResponse) = ^(NSModalResponse result) {
        completion(result == NSModalResponseOK ? panel.URL : nil);
    };
    NSWindow *parent = NSApp.mainWindow;
    if (parent.isVisible) [panel beginSheetModalForWindow:parent completionHandler:finish];
    else [panel beginWithCompletionHandler:finish];
}
- (void)revealFile:(NSURL *)url {
    [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[url]];
}
- (void)invalidate {
    _invalidated = YES;
    _pendingOpen = nil;
    [_web stopLoading];
    if (@available(macOS 11.3, *)) {
        for (WKDownload *download in _downloads.keyEnumerator.allObjects) {
            download.delegate = nil;
            LindoAttachmentSave *save = [_downloads objectForKey:download];
            if (save.panel) {
                [save.panel cancel:nil];
            } else {
                NSURL *stage = save.stagedFile;
                [download cancel:^(__unused NSData *resumeData) {
                    if (stage) [NSFileManager.defaultManager removeItemAtURL:stage.URLByDeletingLastPathComponent error:nil];
                }];
            }
        }
        [_downloads removeAllObjects];
    }
    [_window close];
}
- (void)webView:(WKWebView *)webView decidePolicyForNavigationResponse:(WKNavigationResponse *)nav
    decisionHandler:(void (^)(WKNavigationResponsePolicy))decision {
    NSHTTPURLResponse *http = [nav.response isKindOfClass:NSHTTPURLResponse.class] ? (id)nav.response : nil;
    NSString *disposition = [[[[http valueForHTTPHeaderField:@"Content-Disposition"] componentsSeparatedByString:@";"] firstObject]
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSString *mime = nav.response.MIMEType.lowercaseString;
    BOOL attachment = [disposition.lowercaseString isEqual:@"attachment"] || !nav.canShowMIMEType ||
        [mime isEqual:@"application/zip"] || [mime isEqual:@"application/x-zip-compressed"] ||
        [mime isEqual:@"application/octet-stream"];
    if (!nav.isForMainFrame || !http || !attachment) {
        decision(WKNavigationResponsePolicyAllow);
        return;
    }
    if (_invalidated || http.statusCode < 200 || http.statusCode >= 300) {
        decision(WKNavigationResponsePolicyCancel);
        if (!_invalidated) [self reportError:@"文件未能下载" detail:[NSString stringWithFormat:@"站点返回 HTTP %ld。请检查链接是否仍然有效。", (long)http.statusCode]];
        return;
    }
    if (@available(macOS 11.3, *)) {
        decision(WKNavigationResponsePolicyDownload);
    } else {
        decision(WKNavigationResponsePolicyCancel);
        NSAlert *alert = [NSAlert new];
        alert.messageText = @"请使用默认浏览器下载文件";
        alert.informativeText = @"当前 macOS 版本的内置网页窗口不支持附件下载。";
        [alert addButtonWithTitle:@"在浏览器打开"];
        [alert addButtonWithTitle:@"取消"];
        if ([alert runModal] == NSAlertFirstButtonReturn) [NSWorkspace.sharedWorkspace openURL:http.URL];
    }
}
- (void)webView:(WKWebView *)webView navigationResponse:(WKNavigationResponse *)response
    didBecomeDownload:(WKDownload *)download API_AVAILABLE(macos(11.3)) {
    if (_invalidated) { [download cancel:nil]; return; }
    download.delegate = self;
}
- (void)download:(WKDownload *)download decideDestinationUsingResponse:(NSURLResponse *)response
    suggestedFilename:(NSString *)suggestedFilename completionHandler:(void (^)(NSURL *))completion API_AVAILABLE(macos(11.3)) {
    if (_invalidated) { completion(nil); return; }
    NSString *name = [[suggestedFilename.lastPathComponent componentsSeparatedByCharactersInSet:
        [NSCharacterSet characterSetWithCharactersInString:@":\\/"]] componentsJoinedByString:@"_"];
    name = [[name componentsSeparatedByCharactersInSet:NSCharacterSet.controlCharacterSet] componentsJoinedByString:@"_"];
    if (!name.length || [name hasPrefix:@"."] || [name lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 240) name = @"download";
    LindoAttachmentSave *save = [LindoAttachmentSave new];
    save.panel = [NSSavePanel savePanel];
    save.panel.nameFieldStringValue = name;
    save.panel.canCreateDirectories = YES;
    [_downloads setObject:save forKey:download];
    [self presentSavePanel:save.panel completion:^(NSURL *destination) {
        save.panel = nil;
        if (!destination || self.invalidated || [self.downloads objectForKey:download] != save) {
            [self.downloads removeObjectForKey:download];
            completion(nil);
            return;
        }
        NSFileManager *fm = NSFileManager.defaultManager;
        save.destination = destination;
        // The save panel handles the user's overwrite confirmation. Keep the existing
        // file intact until WebKit has finished downloading on the same volume.
        BOOL isDirectory = NO;
        save.replacingFile = [fm fileExistsAtPath:destination.path isDirectory:&isDirectory] && !isDirectory;
        NSError *error = nil;
        NSURL *temp = [fm URLForDirectory:NSItemReplacementDirectory inDomain:NSUserDomainMask
                        appropriateForURL:destination.URLByDeletingLastPathComponent create:YES error:&error];
        if (!temp) {
            [self.downloads removeObjectForKey:download];
            completion(nil);
            [self reportError:@"无法准备保存位置" detail:error.localizedDescription];
            return;
        }
        save.stagedFile = [temp URLByAppendingPathComponent:name isDirectory:NO];
        completion(save.stagedFile);
    }];
}
- (void)downloadDidFinish:(WKDownload *)download API_AVAILABLE(macos(11.3)) {
    LindoAttachmentSave *save = [_downloads objectForKey:download];
    if (!save.stagedFile) return;
    [_downloads removeObjectForKey:download];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSError *error = nil;
    BOOL saved;
    BOOL isDirectory = NO;
    if (save.replacingFile && [fm fileExistsAtPath:save.destination.path isDirectory:&isDirectory] && !isDirectory) {
        saved = [fm replaceItemAtURL:save.destination withItemAtURL:save.stagedFile backupItemName:nil
                             options:NSFileManagerItemReplacementUsingNewMetadataOnly resultingItemURL:NULL error:&error];
    } else {
        saved = [fm moveItemAtURL:save.stagedFile toURL:save.destination error:&error];
    }
    [fm removeItemAtURL:save.stagedFile.URLByDeletingLastPathComponent error:nil];
    if (saved) [self revealFile:save.destination];
    else [self reportError:@"文件未能保存" detail:error.localizedDescription];
    if (!_window.isVisible) {
        [self parkWebViewToBlankIfNoDownloads];
    }
}
- (void)download:(WKDownload *)download didFailWithError:(NSError *)error resumeData:(NSData *)resumeData API_AVAILABLE(macos(11.3)) {
    LindoAttachmentSave *save = [_downloads objectForKey:download];
    if (!save) return;
    [_downloads removeObjectForKey:download];
    [save.panel cancel:nil];
    if (save.stagedFile) [NSFileManager.defaultManager removeItemAtURL:save.stagedFile.URLByDeletingLastPathComponent error:nil];
    if (![error.domain isEqual:NSURLErrorDomain] || error.code != NSURLErrorCancelled)
        [self reportError:@"下载未完成" detail:error.localizedDescription];
    if (!_window.isVisible) {
        [self parkWebViewToBlankIfNoDownloads];
    }
}
- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decision {
    if (action.targetFrame && !action.targetFrame.isMainFrame) {
        decision(lindoIsBrowseSubframeNavigation(action.request.URL) ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
        return;
    }
    NSURL *url = action.request.URL;
    NSString *scheme = url.scheme.lowercaseString;
    if ([scheme isEqualToString:@"discourse"] || [scheme isEqualToString:@"lindo"]) {
        if (gEventReply) sendReply(gEventReply, 0, @{@"redirect": url.absoluteString}, nil);
        _pendingOpen = nil;
        [_window orderOut:nil];
        [self parkWebViewToBlankIfNoDownloads];
        decision(WKNavigationActionPolicyCancel);
        return;
    }
    decision(lindoIsBrowseNavigation(url) ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
- (WKWebView *)webView:(WKWebView *)webView createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)features {
    if (!action.targetFrame && action.request.URL) {
        [webView loadRequest:action.request];
    }
    return nil;
}
- (void)webView:(WKWebView *)webView didReceiveAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential * _Nullable))completionHandler {
    lindoHandleWebKitAuthChallenge(challenge, completionHandler);
}
@end

static LindoBrowseHost *gBrowser = nil;

static id gFeatNear60Fps = nil;
static id gFeatCustomFrameRate = nil;
static BOOL gHighRefreshFeaturesResolved = NO;

static void resolveHighRefreshFeatureRefs(void) {
    if (gHighRefreshFeaturesResolved) return;
    gHighRefreshFeaturesResolved = YES;
    SEL featSel = NSSelectorFromString(@"_features");
    if (![WKPreferences respondsToSelector:featSel]) return;
    #pragma clang diagnostic push
    #pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    NSArray *features = [WKPreferences performSelector:featSel];
    for (id feat in features) {
        NSString *key = [feat valueForKey:@"key"];
        if ([key isEqualToString:@"PreferPageRenderingUpdatesNear60FPSEnabled"]) {
            gFeatNear60Fps = feat;
        } else if ([key isEqualToString:@"WebAnimationsCustomFrameRateEnabled"]) {
            gFeatCustomFrameRate = feat;
        }
    }
    #pragma clang diagnostic pop
}

static BOOL isWebKitFeatureEnabled(WKPreferences *prefs, id feat, BOOL fallback) {
    if (!prefs || !feat) return fallback;
    SEL getSel = NSSelectorFromString(@"_isEnabledForFeature:");
    if (![prefs respondsToSelector:getSel]) return fallback;
    NSMethodSignature *sig = [prefs methodSignatureForSelector:getSel];
    if (!sig) return fallback;
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    inv.target = prefs;
    inv.selector = getSel;
    id featVar = feat;
    [inv setArgument:&featVar atIndex:2];
    [inv invoke];
    BOOL enabled = fallback;
    [inv getReturnValue:&enabled];
    return enabled;
}

static void setWebKitFeatureEnabled(WKPreferences *prefs, id feat, BOOL enable) {
    if (!prefs || !feat) return;
    SEL setSel = NSSelectorFromString(@"_setEnabled:forFeature:");
    if (![prefs respondsToSelector:setSel]) return;
    NSMethodSignature *sig = [prefs methodSignatureForSelector:setSel];
    if (!sig) return;
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    inv.target = prefs;
    inv.selector = setSel;
    id featVar = feat;
    [inv setArgument:&enable atIndex:2];
    [inv setArgument:&featVar atIndex:3];
    [inv invoke];
}

static void unlockHighRefreshRateForWebView(WKWebView *wv) {
    if (!wv) return;
    WKPreferences *prefs = wv.configuration.preferences;
    if (!prefs) return;
    resolveHighRefreshFeatureRefs();
    if (gFeatNear60Fps && isWebKitFeatureEnabled(prefs, gFeatNear60Fps, YES)) {
        setWebKitFeatureEnabled(prefs, gFeatNear60Fps, NO);
    }
    if (gFeatCustomFrameRate && !isWebKitFeatureEnabled(prefs, gFeatCustomFrameRate, NO)) {
        setWebKitFeatureEnabled(prefs, gFeatCustomFrameRate, YES);
    }
}

static WKWebView *findFirstWKWebView(NSView *view) {
    if (!view) return nil;
    if ([view isKindOfClass:[WKWebView class]]) {
        return (WKWebView *)view;
    }
    for (NSView *sub in view.subviews) {
        WKWebView *found = findFirstWKWebView(sub);
        if (found) return found;
    }
    return nil;
}

static void unlockAllAppWebViews(void) {
    for (NSWindow *win in [NSApp windows]) {
        // Never unlock 144Hz/240Hz display updates on the hidden background network bridge panel (`gHost.panel`)!
        if (gHost && win == gHost.panel) continue;
        // Guarantee background clicks/drags never initiate AppKit window moves during screenshot selection!
        win.movableByWindowBackground = NO;
        WKWebView *wv = findFirstWKWebView(win.contentView);
        if (wv) {
            unlockHighRefreshRateForWebView(wv);
        }
    }
    if (gBrowser && gBrowser.web) unlockHighRefreshRateForWebView(gBrowser.web);
}

static void registerDefaultUrlSchemesForCurrentBundle(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSBundle *mainBundle = [NSBundle mainBundle];
        NSURL *bundleUrl = mainBundle.bundleURL;
        if (bundleUrl && [bundleUrl.path hasSuffix:@".app"]) {
            LSRegisterURL((__bridge CFURLRef)bundleUrl, true);
        }
        NSString *bundleId = mainBundle.bundleIdentifier;
        if (bundleId.length > 0) {
            #pragma clang diagnostic push
            #pragma clang diagnostic ignored "-Wdeprecated-declarations"
            LSSetDefaultHandlerForURLScheme(CFSTR("discourse"), (__bridge CFStringRef)bundleId);
            LSSetDefaultHandlerForURLScheme(CFSTR("lindo"), (__bridge CFStringRef)bundleId);
            #pragma clang diagnostic pop
        }
    });
}

__attribute__((visibility("default"))) void lindo_bridge_enable_high_refresh(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        registerDefaultUrlSchemesForCurrentBundle();
        unlockAllAppWebViews();
    });
}

static void purgeSharedStorageAuthCookies(BOOL includePendingOAuth) {
    NSHTTPCookieStorage *shared = [NSHTTPCookieStorage sharedHTTPCookieStorage];
    NSArray<NSHTTPCookie *> *all = [shared.cookies copy];
    NSSet<NSString *> *authNames = includePendingOAuth
        ? [NSSet setWithObjects:@"_t", @"_forum_session", @"authentication_data", @"_rt", nil]
        : [NSSet setWithObjects:@"_t", @"_forum_session", nil];
    for (NSHTTPCookie *c in all) {
        NSString *dom = [c.domain hasPrefix:@"."] ? [c.domain substringFromIndex:1] : c.domain;
        if ([ dom.lowercaseString isEqualToString:@"linux.do"] && [authNames containsObject:c.name]) {
            [shared deleteCookie:c];
        }
    }
}



static NSHTTPCookie *makeHostOnlyForumCookie(NSString *name, NSString *value, BOOL persistent) {
    if (!name.length || !value.length) return nil;
    NSURL *originUrl = [NSURL URLWithString:@"https://linux.do/"];
    NSString *maxAgePart = persistent ? @"; Max-Age=5184000" : @"";
    NSString *header = [NSString stringWithFormat:@"%@=%@; Path=/%@; Secure; HttpOnly; SameSite=Lax", name, value, maxAgePart];
    NSArray<NSHTTPCookie *> *parsed = [NSHTTPCookie cookiesWithResponseHeaderFields:@{@"Set-Cookie": header} forURL:originUrl];
    if (parsed.count > 0) {
        return parsed.firstObject;
    }
    // Fallback without NSHTTPCookieDomain so Foundation infers host-only from OriginURL
    NSMutableDictionary *props = [NSMutableDictionary dictionaryWithDictionary:@{
        NSHTTPCookieName: name,
        NSHTTPCookieValue: value,
        NSHTTPCookieOriginURL: originUrl,
        NSHTTPCookiePath: @"/",
        NSHTTPCookieSecure: @"TRUE",
        @"HttpOnly": @"TRUE"
    }];
    if (persistent) {
        props[NSHTTPCookieExpires] = [NSDate dateWithTimeIntervalSinceNow:86400 * 60];
    }
    return [NSHTTPCookie cookieWithProperties:props];
}

__attribute__((visibility("default"))) void lindo_bridge_set_event_callback(LindoBridgeReply callback) {
    gEventReply = callback;
}

// Tauri preview builds can override both fields without changing Cargo.toml.
// Copy once so the pointer exported to Rust remains valid for the process lifetime.
__attribute__((visibility("default"))) const char *lindo_network_build_id(void) {
    static const char *buildId;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSDictionary *info = NSBundle.mainBundle.infoDictionary;
        NSString *version = info[@"CFBundleShortVersionString"];
        NSString *build = info[@"CFBundleVersion"];
        if (version.length && build.length) {
            buildId = strdup([NSString stringWithFormat:@"%@|%@", version, build].UTF8String);
        }
    });
    return buildId;
}

// On a cold persistent profile getAllCookies can return an empty array until WebKit
// opens its on-disk store. Wait for a local cookie query before either sweeping
// clearance or falling back to a saved _t. No document or network request is needed.
static void prepareBridgeCookieStore(WKWebsiteDataStore *dataStore, dispatch_block_t ready) {
    static __weak WKWebsiteDataStore *prepared;
    if (prepared == dataStore) {
        ready();
        return;
    }
    [dataStore fetchDataRecordsOfTypes:[NSSet setWithObject:WKWebsiteDataTypeCookies]
                     completionHandler:^(NSArray<WKWebsiteDataRecord *> *records) {
        (void)records;
        prepared = dataStore;
        ready();
    }];
}

// Account changes and cookie reads may run before the background "init" command.
static void readBridgeCookies(WKWebsiteDataStore *data, void (^done)(NSArray<NSHTTPCookie *> *)) {
    prepareBridgeCookieStore(data, ^{
        [data.httpCookieStore getAllCookies:done];
    });
}

static void deleteBridgeCookies(WKWebsiteDataStore *data, BOOL (^matches)(NSHTTPCookie *), dispatch_block_t done) {
    readBridgeCookies(data, ^(NSArray<NSHTTPCookie *> *cookies) {
        dispatch_group_t group = dispatch_group_create();
        for (NSHTTPCookie *cookie in cookies) {
            if (!matches(cookie)) continue;
            dispatch_group_enter(group);
            [data.httpCookieStore deleteCookie:cookie completionHandler:^{ dispatch_group_leave(group); }];
        }
        dispatch_group_notify(group, dispatch_get_main_queue(), done);
    });
}

static void clearForumClearanceKeeping(WKWebsiteDataStore *data, NSString *keepValue, dispatch_block_t done) {
    NSString *trimmedKeep = [keepValue isKindOfClass:NSString.class]
        ? [keepValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
        : @"";
    if (trimmedKeep.length == 0) {
        deleteBridgeCookies(data, ^BOOL(NSHTTPCookie *cookie) {
            NSString *domain = cookie.domain.lowercaseString;
            return [cookie.name isEqualToString:@"cf_clearance"] &&
                ([domain isEqualToString:@"linux.do"] || [domain isEqualToString:@".linux.do"]);
        }, done);
        return;
    }
    readBridgeCookies(data, ^(NSArray<NSHTTPCookie *> *cookies) {
        BOOL hasDomainWinner = NO;
        for (NSHTTPCookie *cookie in cookies) {
            NSString *domain = cookie.domain.lowercaseString;
            if ([cookie.name isEqualToString:@"cf_clearance"] &&
                [domain isEqualToString:@".linux.do"] &&
                [cookie.value isEqualToString:trimmedKeep]) {
                hasDomainWinner = YES;
                break;
            }
        }
        WKHTTPCookieStore *store = data.httpCookieStore;
        dispatch_group_t group = dispatch_group_create();
        for (NSHTTPCookie *cookie in cookies) {
            NSString *domain = cookie.domain.lowercaseString;
            if (![cookie.name isEqualToString:@"cf_clearance"] ||
                !([domain isEqualToString:@"linux.do"] || [domain isEqualToString:@".linux.do"])) {
                continue;
            }
            BOOL shouldKeep = [cookie.value isEqualToString:trimmedKeep] &&
                (!hasDomainWinner || [domain isEqualToString:@".linux.do"]);
            if (!shouldKeep) {
                dispatch_group_enter(group);
                [store deleteCookie:cookie completionHandler:^{ dispatch_group_leave(group); }];
            }
        }
        dispatch_group_notify(group, dispatch_get_main_queue(), done);
    });
}

static void clearAccountSubdomains(WKWebsiteDataStore *data, dispatch_block_t done) {
    deleteBridgeCookies(data, ^BOOL(NSHTTPCookie *cookie) {
        return isEcosystemSubdomain(cookie.domain);
    }, done);
}

static void lindo_macos_clear_delivered_notifications_on_main(NSArray<NSString *> * _Nullable slots);

__attribute__((visibility("default"))) void lindo_bridge_command(long long request, const char *raw, LindoBridgeReply callback) {
    NSString *input = raw ? [NSString stringWithUTF8String:raw] : @"{}";
    dispatch_async(dispatch_get_main_queue(), ^{
        NSDictionary *c = [NSJSONSerialization JSONObjectWithData:[input dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        NSString *method = c[@"method"] ?: @"";
        NSDictionary *p = c[@"params"] ?: @{};

        if ([method isEqualToString:@"setDockBadge"]) {
            NSString *label = [p[@"label"] isKindOfClass:NSString.class] ? p[@"label"] : @"";
            [NSApp.dockTile setBadgeLabel:label.length > 0 ? label : nil];
            [NSApp.dockTile display];
            if (label.length == 0) {
                lindo_macos_clear_delivered_notifications_on_main(nil);
            }
            sendReply(callback, request, @{}, nil);
            return;
        }

        if (!gHost) gHost = [LindoBridgeHost new];
        [gHost beginBridgeActivityForRequest:request];
        WKWebsiteDataStore *dataStore = gHost.web.configuration.websiteDataStore;
        WKHTTPCookieStore *store = dataStore.httpCookieStore;

        if ([method isEqualToString:@"init"]) {
            gHost.cancelled = NO;
            registerDefaultUrlSchemesForCurrentBundle();
            purgeSharedStorageAuthCookies(NO);
            unlockAllAppWebViews();
            installNetworkPathMonitorOnce();
            lindoRunWhenWebKitProxyReady(^{
                prepareBridgeCookieStore(dataStore, ^{
                    sendReply(callback, request, @{}, nil);
                });
            });
        } else if ([method isEqualToString:@"resetAccountBrowser"]) {
            [gBrowser invalidate];
            gBrowser = nil;
            clearAccountSubdomains(dataStore, ^{ sendReply(callback, request, @{}, nil); });
        } else if ([method isEqualToString:@"openBrowser"]) {
            NSURL *url = [NSURL URLWithString:p[@"url"] ?: @""];
            NSString *scheme = url.scheme.lowercaseString;
            BOOL valid = ([scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"]) && url.host.length > 0;
            if (!valid) {
                sendReply(callback, request, nil, @"Invalid browser URL");
                return;
            }
            if (!gBrowser) gBrowser = [LindoBrowseHost new];
            [gBrowser openUrl:url dark:[p[@"dark"] boolValue] compact:[p[@"compact"] boolValue]];
            sendReply(callback, request, @{}, nil);
        } else if ([method isEqualToString:@"show"]) {
            gHost.showingForumConnection = [p[@"forumConnection"] boolValue];
            [gHost show:[p[@"dark"] boolValue] loginMode:[p[@"login"] boolValue]];
            sendReply(callback, request, @{}, nil);
        } else if ([method isEqualToString:@"hide"]) {
            [gHost hide];
            sendReply(callback, request, @{}, nil);
        } else if ([method isEqualToString:@"parkHiddenFrame"]) {
            [gHost parkHiddenFrame];
            sendReply(callback, request, @{}, nil);
        } else if ([method isEqualToString:@"setRescueButton"]) {
            BOOL visible = [p[@"visible"] boolValue];
            NSString *targetMode = [p[@"targetMode"] isKindOfClass:NSString.class] ? p[@"targetMode"] : nil;
            NSString *label = [p[@"label"] isKindOfClass:NSString.class] ? p[@"label"] : nil;
            [gHost setRescueButtonVisible:visible targetMode:targetMode label:label];
            sendReply(callback, request, @{}, nil);
        } else if ([method isEqualToString:@"setVerifyMask"]) {
            BOOL visible = [p[@"visible"] boolValue];
            BOOL dark = p[@"dark"] ? [p[@"dark"] boolValue] : YES;
            NSString *msg = [p[@"message"] isKindOfClass:NSString.class] ? p[@"message"] : @"校验连接中…";
            if (p[@"originReached"] != nil) {
                gHost.challengeOriginReached = [p[@"originReached"] boolValue];
            }
            [gHost setVerifyMask:visible dark:dark message:msg];
            sendReply(callback, request, @{}, nil);
        } else if ([method isEqualToString:@"status"]) {
            sendReply(callback, request, @{
                @"cancelled": @(gHost.cancelled),
                @"loading": @(gHost.web.loading),
                @"url": gHost.web.URL.absoluteString ?: @"",
                @"documentPending": @(gHost.documentPending),
                @"processTerminated": @(gHost.processTerminated),
                @"origin404": @(gHost.challengeOriginReached),
                @"interactiveRequired": @(gHost.challengeInteractiveRequired),
                @"mainFrameStatus": @(gHost.lastMainFrameHttpStatus),
                @"mainFrameChallenge": @(gHost.lastMainFrameWasCfChallenge),
                @"mainFrameChallengeCount": @(gHost.mainFrameChallengeCount),
                @"observedMainFrameChallenge": @(gHost.observedMainFrameChallenge),
                @"subframeAllowed": @(gHost.subframeAllowed),
                @"subframeBlocked": @(gHost.subframeBlocked),
                @"originCommitted": @(gHost.lastMainFrameOriginCommitted),
                @"userReloading": @(gHost.userReloading),
                @"reloadEpoch": @(gHost.reloadEpoch),
                @"postChallengeNavs": @(gHost.postChallengeNavs),
                @"maskVisible": @(gHost.maskVisibleState),
                @"maskMessage": gHost.maskMessageState ?: @"",
                @"bridgeUa": lindoFullSafariUserAgent(),
                @"error": gHost.navigationError ?: @""
            }, nil);
        } else if ([method isEqualToString:@"navigate"]) {
            NSURL *url = [NSURL URLWithString:p[@"url"] ?: @""];
            BOOL valid = ([url.scheme isEqualToString:@"https"] && isForumHost(url.host)) ||
                         [url.absoluteString isEqualToString:@"about:blank"];
            if (!valid) {
                sendReply(callback, request, nil, @"Invalid navigation target");
                return;
            }
            gHost.cancelled = NO;
            gHost.pendingHiddenRecoveryNeutralize = NO;
            gHost.navigationError = nil;
            gHost.activeMainNavigation = nil;
            gHost.lastMainTargetUrl = url;
            gHost.retriedHstsSslOnce = NO;
            gHost.observedMainFrameChallenge = NO;
            gHost.subframeAllowed = 0;
            gHost.subframeBlocked = 0;
            gHost.processTerminated = NO;
            gHost.challengeOriginReached = NO;
            gHost.challengeInteractiveRequired = NO;
            gHost.forceStatusMask = NO;
            gHost.lastMainFrameHttpStatus = 0;
            gHost.lastMainFrameWasCfChallenge = NO;
            gHost.lastMainFrameOriginCommitted = NO;
            gHost.documentPending = NO;
            gHost.postChallengeNavs = 0;
            gHost.mainFrameChallengeCount = 0;
            gHost.lastPostChallengeNavAt = 0.0;
            gHost.userReloading = [url.path hasPrefix:@"/challenge"];
            if ([url.path hasPrefix:@"/login"] || [url.path hasPrefix:@"/session/otp/"]) {
                gHost.loginModeState = YES;
            } else if ([url.path hasPrefix:@"/challenge"]) {
                gHost.loginModeState = NO;
            }
            if (!gHost.panel || !gHost.panel.isVisible) {
                if ([url.absoluteString isEqualToString:@"about:blank"]) {
                    [gHost parkHiddenFrame];
                } else {
                    if (gHost.web.superview) {
                        [gHost.web removeFromSuperview];
                    }
                    [gHost.web setFrame:NSMakeRect(0, 0, 1024, 700)];
                }
            }
            lindoLoadProtectedRequest(gHost.web, [NSURLRequest requestWithURL:url],
                ^(WKNavigation *navigation, NSError *error) {
                if (navigation && !error) {
                    gHost.activeMainNavigation = navigation;
                    gHost.documentPending = ![url.absoluteString isEqualToString:@"about:blank"];
                } else {
                    gHost.documentPending = NO;
                }
                if (error && error.code != NSURLErrorCancelled) [gHost failNavigation:error];
                sendReply(callback, request, error ? nil : @{}, error.localizedDescription);
            });
        } else if ([method isEqualToString:@"evaluate"]) {
            NSString *body = [NSString stringWithFormat:@"return await (%@);", p[@"script"] ?: @"null"];
            BOOL isolated = [p[@"isolated"] boolValue];
            WKContentWorld *world = isolated ? WKContentWorld.defaultClientWorld : WKContentWorld.pageWorld;
            lindoRunWhenWebKitProxyReady(^{
                [gHost.web callAsyncJavaScript:body
                                     arguments:@{}
                                       inFrame:nil
                                inContentWorld:world
                             completionHandler:^(id result, NSError *error) {
                    NSString *failure = nil;
                    if (error) {
                        NSString *jsMsg = error.userInfo[@"WKJavaScriptExceptionMessage"];
                        failure = jsMsg.length > 0
                            ? [NSString stringWithFormat:@"WebKit JS exception (%@:%ld): %@", error.domain, (long)error.code, jsMsg]
                            : [NSString stringWithFormat:@"WebKit operation failed (%@:%ld)", error.domain, (long)error.code];
                    }
                    sendReply(callback, request, result, failure);
                }];
            });
        } else if ([method isEqualToString:@"cookies"]) {
            purgeSharedStorageAuthCookies(NO);
            readBridgeCookies(dataStore, ^(NSArray<NSHTTPCookie *> *cookies) {
                NSMutableArray *result = [NSMutableArray new];
                for (NSHTTPCookie *cookie in cookies) {
                    NSString *domain = [cookie.domain hasPrefix:@"."] ? [cookie.domain substringFromIndex:1] : cookie.domain;
                    if (isForumHost(domain)) {
                        BOOL hostOnly = ![cookie.domain hasPrefix:@"."];
                        [result addObject:@{
                            @"name": cookie.name,
                            @"value": cookie.value,
                            @"domain": cookie.domain,
                            @"path": cookie.path,
                            @"hostOnly": @(hostOnly)
                        }];
                    }
                }
                sendReply(callback, request, @{@"cookies": result}, nil);
            });
        } else if ([method isEqualToString:@"setCookies"]) {
            purgeSharedStorageAuthCookies(NO);
            NSArray<NSDictionary *> *incoming = [p[@"cookies"] isKindOfClass:NSArray.class] ? p[@"cookies"] : @[];
            NSMutableSet<NSString *> *targetAuthNames = [NSMutableSet new];
            NSMutableArray<NSHTTPCookie *> *canonicalCookies = [NSMutableArray new];
            for (NSDictionary *item in incoming) {
                NSString *name = item[@"name"];
                NSString *val = item[@"value"];
                if (![val isKindOfClass:NSString.class] || !val.length) continue;
                // Never synthesize or overwrite `cf_clearance` via `setCookies`: only Discourse `_t` and `_forum_session` are allowed.
                if (![name isEqual:@"_t"] && ![name isEqual:@"_forum_session"]) continue;
                BOOL persistent = [name isEqualToString:@"_t"];
                NSHTTPCookie *cookie = makeHostOnlyForumCookie(name, val, persistent);
                if (cookie) {
                    [targetAuthNames addObject:name];
                    [canonicalCookies addObject:cookie];
                }
            }
            if (!canonicalCookies.count) {
                sendReply(callback, request, @{}, nil);
                return;
            }
            // 1. Insert canonical cookies FIRST (atomic in-place replacement; ZERO empty-_t window for concurrent fetch!).
            dispatch_group_t setGroup = dispatch_group_create();
            for (NSHTTPCookie *cookie in canonicalCookies) {
                dispatch_group_enter(setGroup);
                [store setCookie:cookie completionHandler:^{ dispatch_group_leave(setGroup); }];
            }
            dispatch_group_notify(setGroup, dispatch_get_main_queue(), ^{
                // 2. Prune ONLY non-canonical auth variants while leaving `cf_clearance` 100% untouched.
                readBridgeCookies(dataStore, ^(NSArray<NSHTTPCookie *> *existing) {
                    dispatch_group_t delGroup = dispatch_group_create();
                    BOOL deletedAny = NO;
                    for (NSHTTPCookie *c in existing) {
                        NSString *dom = [c.domain hasPrefix:@"."] ? [c.domain substringFromIndex:1] : c.domain;
                        if (![dom.lowercaseString isEqualToString:@"linux.do"]) continue;
                        BOOL isNonCanonicalAuth = [targetAuthNames containsObject:c.name] && ([c.domain hasPrefix:@"."] || ![c.path isEqualToString:@"/"]);
                        if (isNonCanonicalAuth) {
                            deletedAny = YES;
                            dispatch_group_enter(delGroup);
                            [store deleteCookie:c completionHandler:^{ dispatch_group_leave(delGroup); }];
                        }
                    }
                    dispatch_group_notify(delGroup, dispatch_get_main_queue(), ^{
                        purgeSharedStorageAuthCookies(NO);
                        (void)deletedAny;
                        // ALWAYS run a read-back barrier after setCookies so WebKit Networking XPC flushes
                        // newly inserted `_t` / `_forum_session` cookies before any navigation or fetch() starts.
                        [store getAllCookies:^(NSArray<NSHTTPCookie *> *after) {
                            (void)after;
                            sendReply(callback, request, @{}, nil);
                        }];
                    });
                });
            });
        } else if ([method isEqualToString:@"sweepAuthCookies"]) {
            NSString *mode = [p[@"mode"] isKindOfClass:NSString.class] ? p[@"mode"] : @"dedupe";
            BOOL isClearMode = [mode isEqualToString:@"clear"];
            purgeSharedStorageAuthCookies(isClearMode);
            NSString *preferredT = [p[@"preferredT"] isKindOfClass:NSString.class] ? p[@"preferredT"] : @"";
            NSSet<NSString *> *authNames = [NSSet setWithObjects:@"_t", @"_forum_session", @"authentication_data", @"_rt", nil];
            readBridgeCookies(dataStore, ^(NSArray<NSHTTPCookie *> *cookies) {
                if (isClearMode) {
                    dispatch_group_t grp = dispatch_group_create();
                    for (NSHTTPCookie *c in cookies) {
                        NSString *dom = [c.domain hasPrefix:@"."] ? [c.domain substringFromIndex:1] : c.domain;
                        if ([dom.lowercaseString isEqualToString:@"linux.do"] && [authNames containsObject:c.name]) {
                            dispatch_group_enter(grp);
                            [store deleteCookie:c completionHandler:^{ dispatch_group_leave(grp); }];
                        }
                    }
                    dispatch_group_notify(grp, dispatch_get_main_queue(), ^{
                        purgeSharedStorageAuthCookies(YES);
                        sendReply(callback, request, @{@"cleared": @YES}, nil);
                    });
                    return;
                }

                // mode == "dedupe":
                // Strictly deduplicate Discourse `_t` / `_forum_session` to a single host-only (`linux.do`) entry when needed.
                // Never delete, rewrite, or synthesize `cf_clearance` / `__cf_bm` / `_cfuvid` in WKHTTPCookieStore!
                NSMutableArray<NSHTTPCookie *> *tVariants = [NSMutableArray new];
                NSMutableArray<NSHTTPCookie *> *fsVariants = [NSMutableArray new];
                for (NSHTTPCookie *c in cookies) {
                    NSString *dom = [c.domain hasPrefix:@"."] ? [c.domain substringFromIndex:1] : c.domain;
                    if ([dom.lowercaseString isEqualToString:@"linux.do"]) {
                        if ([c.name isEqualToString:@"_t"] && c.value.length > 0) [tVariants addObject:c];
                        else if ([c.name isEqualToString:@"_forum_session"] && c.value.length > 0) [fsVariants addObject:c];
                    }
                }
                BOOL tNeedsRewrite = tVariants.count > 1 || (tVariants.count == 1 && ([tVariants.firstObject.domain hasPrefix:@"."] || ![tVariants.firstObject.path isEqualToString:@"/"]));
                BOOL fsNeedsRewrite = fsVariants.count > 1 || (fsVariants.count == 1 && ([fsVariants.firstObject.domain hasPrefix:@"."] || ![fsVariants.firstObject.path isEqualToString:@"/"]));
                if (!tNeedsRewrite && !fsNeedsRewrite) {
                    sendReply(callback, request, @{@"swept": @NO}, nil);
                    return;
                }

                // Prefer the freshest host-only cookie (latest expiresDate, since Discourse sets Max-Age=60d on every `_t` rotation)
                // so dedupe NEVER downgrades a live rotated `_t` to a stale disk `preferredT`!
                NSString *winnerT = nil;
                if (tNeedsRewrite && tVariants.count > 0) {
                    NSHTTPCookie *bestHostOnly = nil;
                    for (NSHTTPCookie *c in tVariants) {
                        if (![c.domain hasPrefix:@"."]) {
                            if (!bestHostOnly) {
                                bestHostOnly = c;
                            } else if (c.expiresDate && (!bestHostOnly.expiresDate || [c.expiresDate compare:bestHostOnly.expiresDate] == NSOrderedDescending)) {
                                bestHostOnly = c;
                            } else if (!c.expiresDate && !bestHostOnly.expiresDate) {
                                bestHostOnly = c;
                            }
                        }
                    }
                    if (bestHostOnly) {
                        winnerT = bestHostOnly.value;
                    }
                    if (!winnerT && preferredT.length > 0) {
                        for (NSHTTPCookie *c in tVariants) {
                            if ([c.value isEqualToString:preferredT]) { winnerT = c.value; break; }
                        }
                    }
                    if (!winnerT) {
                        NSHTTPCookie *bestAny = tVariants.lastObject;
                        for (NSHTTPCookie *c in tVariants) {
                            if (c.expiresDate && (!bestAny.expiresDate || [c.expiresDate compare:bestAny.expiresDate] == NSOrderedDescending)) {
                                bestAny = c;
                            }
                        }
                        winnerT = bestAny.value;
                    }
                }
                NSString *winnerFs = nil;
                if (fsNeedsRewrite && fsVariants.count > 0) {
                    for (NSHTTPCookie *c in [fsVariants reverseObjectEnumerator]) {
                        if (![c.domain hasPrefix:@"."]) { winnerFs = c.value; break; }
                    }
                    if (!winnerFs) winnerFs = fsVariants.lastObject.value;
                }

                // 1. Write canonical host-only winner FIRST (zero empty-cookie gap for concurrent fetch()!)
                dispatch_group_t writeGrp = dispatch_group_create();
                if (tNeedsRewrite && winnerT.length > 0) {
                    NSHTTPCookie *tc = makeHostOnlyForumCookie(@"_t", winnerT, YES);
                    if (tc) {
                        dispatch_group_enter(writeGrp);
                        [store setCookie:tc completionHandler:^{ dispatch_group_leave(writeGrp); }];
                    }
                }
                if (fsNeedsRewrite && winnerFs.length > 0) {
                    NSHTTPCookie *fc = makeHostOnlyForumCookie(@"_forum_session", winnerFs, NO);
                    if (fc) {
                        dispatch_group_enter(writeGrp);
                        [store setCookie:fc completionHandler:^{ dispatch_group_leave(writeGrp); }];
                    }
                }
                dispatch_group_notify(writeGrp, dispatch_get_main_queue(), ^{
                    // 2. Delete ONLY non-canonical duplicate variants (`.linux.do` or non-`/` path), never the winning host-only entry.
                    NSMutableArray<NSHTTPCookie *> *toDelete = [NSMutableArray new];
                    if (tNeedsRewrite) {
                        for (NSHTTPCookie *c in tVariants) {
                            if ([c.domain hasPrefix:@"."] || ![c.path isEqualToString:@"/"]) {
                                [toDelete addObject:c];
                            }
                        }
                    }
                    if (fsNeedsRewrite) {
                        for (NSHTTPCookie *c in fsVariants) {
                            if ([c.domain hasPrefix:@"."] || ![c.path isEqualToString:@"/"]) {
                                [toDelete addObject:c];
                            }
                        }
                    }
                    dispatch_group_t delGrp = dispatch_group_create();
                    for (NSHTTPCookie *c in toDelete) {
                        dispatch_group_enter(delGrp);
                        [store deleteCookie:c completionHandler:^{ dispatch_group_leave(delGrp); }];
                    }
                    dispatch_group_notify(delGrp, dispatch_get_main_queue(), ^{
                        purgeSharedStorageAuthCookies(NO);
                        [store getAllCookies:^(NSArray<NSHTTPCookie *> *after) {
                            (void)after;
                            sendReply(callback, request, @{@"swept": @YES}, nil);
                        }];
                    });
                });
            });
        } else if ([method isEqualToString:@"clearForumClearance"]) {
            NSString *keepValue = [p[@"keepValue"] isKindOfClass:NSString.class] ? p[@"keepValue"] : nil;
            clearForumClearanceKeeping(dataStore, keepValue, ^{ sendReply(callback, request, @{}, nil); });
        } else if ([method isEqualToString:@"clearCookies"] || [method isEqualToString:@"deleteCookie"]) {
            readBridgeCookies(dataStore, ^(NSArray<NSHTTPCookie *> *cookies) {
                dispatch_group_t group = dispatch_group_create();
                for (NSHTTPCookie *cookie in cookies) {
                    NSString *domain = [cookie.domain hasPrefix:@"."] ? [cookie.domain substringFromIndex:1] : cookie.domain;
                    BOOL matches = [method isEqualToString:@"clearCookies"] ||
                        ([cookie.name isEqualToString:p[@"name"]] && [cookie.domain isEqualToString:p[@"domain"]] && [cookie.path isEqualToString:p[@"path"]]);
                    if (isForumHost(domain) && matches) {
                        dispatch_group_enter(group);
                        [store deleteCookie:cookie completionHandler:^{ dispatch_group_leave(group); }];
                    }
                }
                dispatch_group_notify(group, dispatch_get_main_queue(), ^{
                    sendReply(callback, request, @{}, nil);
                });
            });
        } else if ([method isEqualToString:@"rsaGenerate"]) {
            NSDictionary *attrs = @{
                (id)kSecAttrKeyType: (id)kSecAttrKeyTypeRSA,
                (id)kSecAttrKeySizeInBits: @2048
            };
            CFErrorRef err = NULL;
            SecKeyRef privKey = SecKeyCreateRandomKey((__bridge CFDictionaryRef)attrs, &err);
            if (!privKey) {
                NSString *msg = err ? [(__bridge NSError *)err localizedDescription] : @"RSA keygen failed";
                if (err) CFRelease(err);
                sendReply(callback, request, nil, msg);
                return;
            }
            SecKeyRef pubKey = SecKeyCopyPublicKey(privKey);
            NSData *privData = (__bridge_transfer NSData *)SecKeyCopyExternalRepresentation(privKey, &err);
            NSData *pubPkcs1 = pubKey ? (__bridge_transfer NSData *)SecKeyCopyExternalRepresentation(pubKey, &err) : nil;
            if (pubKey) CFRelease(pubKey);
            CFRelease(privKey);
            if (!privData || !pubPkcs1) {
                if (err) CFRelease(err);
                sendReply(callback, request, nil, @"RSA key export failed");
                return;
            }
            NSData *spki = wrapPkcs1PublicKeyInSpki(pubPkcs1);
            NSString *b64Pub = [spki base64EncodedStringWithOptions:NSDataBase64Encoding64CharacterLineLength | NSDataBase64EncodingEndLineWithLineFeed];
            NSString *pem = [NSString stringWithFormat:@"-----BEGIN PUBLIC KEY-----\n%@\n-----END PUBLIC KEY-----", b64Pub];
            NSString *privB64 = [privData base64EncodedStringWithOptions:0];
            sendReply(callback, request, @{@"publicPem": pem, @"privateBase64": privB64}, nil);
        } else if ([method isEqualToString:@"rsaDecrypt"]) {
            NSString *privB64 = p[@"privateBase64"] ?: @"";
            NSString *cipherB64 = p[@"cipherBase64"] ?: @"";
            NSData *privData = [[NSData alloc] initWithBase64EncodedString:privB64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
            NSData *cipherData = [[NSData alloc] initWithBase64EncodedString:cipherB64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
            if (!privData.length || !cipherData.length) {
                sendReply(callback, request, nil, @"Invalid RSA base64 input");
                return;
            }
            NSDictionary *attrs = @{
                (id)kSecAttrKeyType: (id)kSecAttrKeyTypeRSA,
                (id)kSecAttrKeyClass: (id)kSecAttrKeyClassPrivate,
                (id)kSecAttrKeySizeInBits: @2048
            };
            CFErrorRef err = NULL;
            SecKeyRef privKey = SecKeyCreateWithData((__bridge CFDataRef)privData, (__bridge CFDictionaryRef)attrs, &err);
            if (!privKey) {
                if (err) CFRelease(err);
                sendReply(callback, request, nil, @"Invalid RSA private key");
                return;
            }
            NSData *plain = (__bridge_transfer NSData *)SecKeyCreateDecryptedData(
                privKey,
                kSecKeyAlgorithmRSAEncryptionPKCS1,
                (__bridge CFDataRef)cipherData,
                &err
            );
            CFRelease(privKey);
            if (!plain) {
                if (err) CFRelease(err);
                sendReply(callback, request, nil, @"RSA decrypt failed");
                return;
            }
            NSString *text = [[NSString alloc] initWithData:plain encoding:NSUTF8StringEncoding] ?: @"";
            sendReply(callback, request, @{@"plain": text}, nil);
        } else if ([method isEqualToString:@"readClipboardMedia"]) {
            BOOL onlyFileUrls = [p[@"onlyFileUrls"] boolValue];
            NSPasteboard *pb = [NSPasteboard generalPasteboard];
            NSMutableArray<NSDictionary *> *items = [NSMutableArray array];
            NSMutableSet<NSString *> *seenPaths = [NSMutableSet set];
            NSString *source = @"none";
            const NSUInteger kMaxBytes = 20 * 1024 * 1024;
            const NSUInteger kMaxFiles = 10;

            void (^tryAddPath)(NSString *) = ^(NSString *path) {
                if (!path.length || items.count >= kMaxFiles || [seenPaths containsObject:path]) return;
                NSDictionary *entry = lindoReadLocalMediaFile(path, kMaxBytes);
                if (entry) {
                    [seenPaths addObject:path];
                    [items addObject:entry];
                }
            };

            NSDictionary *readOpts = @{ NSPasteboardURLReadingFileURLsOnlyKey: @YES };
            NSArray<NSURL *> *fileUrls = [pb readObjectsForClasses:@[NSURL.class] options:readOpts];
            if (fileUrls.count > 0) {
                for (NSURL *u in fileUrls) {
                    if (items.count >= kMaxFiles) break;
                    if (!u.isFileURL) continue;
                    tryAddPath(u.path);
                }
                if (items.count > 0) {
                    source = @"file-url";
                }
            }

            // Legacy Electron / Chromium apps (including Feishu/Lark) may expose paths via `NSFilenamesPboardType`.
            if (items.count == 0) {
                #pragma clang diagnostic push
                #pragma clang diagnostic ignored "-Wdeprecated-declarations"
                id legacyPaths = [pb propertyListForType:NSFilenamesPboardType];
                #pragma clang diagnostic pop
                if ([legacyPaths isKindOfClass:NSArray.class]) {
                    for (id pObj in (NSArray *)legacyPaths) {
                        if (items.count >= kMaxFiles) break;
                        if ([pObj isKindOfClass:NSString.class]) {
                            tryAddPath((NSString *)pObj);
                        }
                    }
                    if (items.count > 0) {
                        source = @"file-url";
                    }
                }
            }

            if (items.count == 0 && !onlyFileUrls) {
                NSArray<NSPasteboardType> *types = pb.types ?: @[];
                NSData *imgData = nil;
                NSString *mime = nil;
                NSString *ext = nil;

                // Try every advertised image UTI in priority order, falling through if an app advertised a UTI lazily with empty data.
                NSArray<NSArray<NSString *> *> *directFormats = @[
                    @[NSPasteboardTypePNG, @"image/png", @"png"],
                    @[@"com.compuserve.gif", @"image/gif", @"gif"],
                    @[@"public.jpeg", @"image/jpeg", @"jpg"],
                    @[@"org.webmproject.webp", @"image/webp", @"webp"],
                    @[@"public.webp", @"image/webp", @"webp"],
                ];
                for (NSArray<NSString *> *spec in directFormats) {
                    if ([types containsObject:spec[0]]) {
                        NSData *candidate = [pb dataForType:spec[0]];
                        if (candidate.length > 0 && candidate.length <= kMaxBytes) {
                            imgData = candidate;
                            mime = spec[1];
                            ext = spec[2];
                            break;
                        }
                    }
                }

                if (!imgData.length) {
                    NSArray<NSString *> *convertibleTypes = @[
                        @"public.heic",
                        @"public.heif",
                        @"com.microsoft.bmp",
                        NSPasteboardTypeTIFF,
                    ];
                    for (NSString *uti in convertibleTypes) {
                        if (![types containsObject:uti]) continue;
                        NSData *rawImg = [pb dataForType:uti];
                        if (rawImg.length > 0 && rawImg.length <= kMaxBytes * 2) {
                            NSData *png = lindoConvertImageDataToPng(rawImg);
                            if (png.length > 0 && png.length <= kMaxBytes) {
                                imgData = png;
                                mime = @"image/png";
                                ext = @"png";
                                break;
                            }
                        }
                    }
                }

                // Fallback via NSImage pasteboard reader (catches promised / custom-UTI screenshots from Feishu, Preview, macOS Screenshot).
                if (!imgData.length && [NSImage canInitWithPasteboard:pb]) {
                    NSImage *pbImage = [[NSImage alloc] initWithPasteboard:pb];
                    if (pbImage) {
                        CGImageRef cgImg = [pbImage CGImageForProposedRect:NULL context:nil hints:nil];
                        if (cgImg) {
                            NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:cgImg];
                            NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
                            if (png.length > 0 && png.length <= kMaxBytes) {
                                imgData = png;
                                mime = @"image/png";
                                ext = @"png";
                            }
                        } else if (pbImage.TIFFRepresentation.length > 0) {
                            NSData *png = lindoConvertImageDataToPng(pbImage.TIFFRepresentation);
                            if (png.length > 0 && png.length <= kMaxBytes) {
                                imgData = png;
                                mime = @"image/png";
                                ext = @"png";
                            }
                        }
                    }
                }

                if (imgData.length > 0 && imgData.length <= kMaxBytes && mime && ext) {
                    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
                    fmt.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
                    fmt.dateFormat = @"yyyyMMdd-HHmmss";
                    NSString *stamp = [fmt stringFromDate:[NSDate date]] ?: @"image";
                    NSString *fname = [NSString stringWithFormat:@"paste-%@.%@", stamp, ext];
                    [items addObject:@{
                        @"filename": fname,
                        @"mime": mime,
                        @"dataBase64": [imgData base64EncodedStringWithOptions:0]
                    }];
                    source = @"image-data";
                }
            }

            // Last-resort HTML `<img src="file://...">` fallback (Feishu rich image copy sometimes only embeds local cache path in HTML).
            if (items.count == 0 && !onlyFileUrls) {
                NSString *html = [pb stringForType:NSPasteboardTypeHTML];
                if (html.length > 0) {
                    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"<img[^>]+src=[\"'](file://[^\"']+)[\"']"
                                                                                        options:NSRegularExpressionCaseInsensitive
                                                                                          error:nil];
                    NSArray<NSTextCheckingResult *> *matches = [re matchesInString:html options:0 range:NSMakeRange(0, html.length)];
                    for (NSTextCheckingResult *m in matches) {
                        if (items.count >= kMaxFiles) break;
                        if (m.numberOfRanges < 2) continue;
                        NSString *rawUrl = [html substringWithRange:[m rangeAtIndex:1]];
                        NSURL *fileUrl = [NSURL URLWithString:rawUrl];
                        if (!fileUrl) {
                            NSString *encoded = [rawUrl stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLFragmentAllowedCharacterSet];
                            if (encoded) fileUrl = [NSURL URLWithString:encoded];
                        }
                        if (fileUrl.isFileURL) {
                            tryAddPath(fileUrl.path);
                        }
                    }
                    if (items.count > 0) {
                        source = @"html-file-url";
                    }
                }
            }

            sendReply(callback, request, @{ @"source": source, @"items": items }, nil);
        } else if ([method isEqualToString:@"convertLocalImageToPng"]) {
            NSString *path = [p[@"path"] isKindOfClass:NSString.class] ? p[@"path"] : @"";
            if (!path.length) {
                sendReply(callback, request, nil, @"Empty image path");
                return;
            }
            NSData *raw = [NSData dataWithContentsOfFile:path];
            if (!raw.length || raw.length > 30 * 1024 * 1024) {
                sendReply(callback, request, nil, @"Image file unreadable or too large");
                return;
            }
            NSData *png = lindoConvertImageDataToPng(raw);
            if (!png.length || png.length > 20 * 1024 * 1024) {
                sendReply(callback, request, nil, @"Failed to convert image to PNG");
                return;
            }
            sendReply(callback, request, @{
                @"dataBase64": [png base64EncodedStringWithOptions:0]
            }, nil);
        } else {
            sendReply(callback, request, nil, @"Unknown native bridge command");
        }
    });
}

typedef void (*LindoSavePanelCallback)(void *ctx, const char *path);

__attribute__((visibility("default"))) void lindo_macos_pick_save_path(
    const char *suggested_name,
    const char *initial_dir,
    LindoSavePanelCallback callback,
    void *ctx
) {
    if (!callback) return;
    NSString *name = suggested_name ? [NSString stringWithUTF8String:suggested_name] : @"download";
    NSString *dir = initial_dir ? [NSString stringWithUTF8String:initial_dir] : nil;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSSavePanel *panel = [NSSavePanel savePanel];
        panel.canCreateDirectories = YES;
        panel.nameFieldStringValue = name.length ? name : @"download";
        if (dir.length) {
            panel.directoryURL = [NSURL fileURLWithPath:dir isDirectory:YES];
        }
        void (^finish)(NSModalResponse) = ^(NSModalResponse result) {
            if (result == NSModalResponseOK && panel.URL.isFileURL && panel.URL.path.length) {
                callback(ctx, panel.URL.path.UTF8String);
            } else {
                callback(ctx, NULL);
            }
        };
        NSWindow *parent = NSApp.keyWindow ?: NSApp.mainWindow;
        if (parent && parent.isVisible) {
            [panel beginSheetModalForWindow:parent completionHandler:finish];
        } else {
            [panel beginWithCompletionHandler:finish];
        }
    });
}

static uint64_t gAppIconApplySeq = 0;

__attribute__((visibility("default"))) bool lindo_macos_set_application_icon_png(
    const unsigned char *bytes,
    size_t len
) {
    if (!bytes || len == 0 || len > 10 * 1024 * 1024) {
        return false;
    }
    NSData *data = [NSData dataWithBytes:bytes length:len];
    NSImage *img = data.length ? [[NSImage alloc] initWithData:data] : nil;
    if (!img) {
        return false;
    }
    dispatch_block_t applyBlock = ^{
        ++gAppIconApplySeq;
        [NSApp setApplicationIconImage:img];
        [[NSApp dockTile] display];
    };
    if ([NSThread isMainThread]) {
        applyBlock();
    } else {
        dispatch_async(dispatch_get_main_queue(), applyBlock);
    }
    return true;
}

__attribute__((visibility("default"))) void lindo_macos_reset_application_icon(void) {
    dispatch_block_t resetBlock = ^{
        uint64_t seq = ++gAppIconApplySeq;
        NSBundle *bundle = [NSBundle mainBundle];
        NSString *iconPath = [bundle pathForResource:@"icon" ofType:@"icns"];
        // Load `Resources/icon.icns` directly from the running bundle so macOS Dock renders the
        // upgraded Brand v5 icon immediately instead of falling back to iconservicesd's stale
        // per-path cached thumbnail from an older `/Applications/Lindo.app`.
        NSImage *bundledIcon = iconPath.length ? [[NSImage alloc] initWithContentsOfFile:iconPath] : nil;
        [NSApp setApplicationIconImage:bundledIcon];
        [[NSApp dockTile] display];

        if (bundledIcon != nil) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(500 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                if (gAppIconApplySeq == seq) {
                    [NSApp setApplicationIconImage:bundledIcon];
                    [[NSApp dockTile] display];
                }
            });
        }

        static dispatch_once_t lsRefreshOnce;
        dispatch_once(&lsRefreshOnce, ^{
            NSString *bundlePath = bundle.bundlePath;
            if (bundlePath.length > 0 && [bundlePath hasSuffix:@".app"]) {
                [[NSWorkspace sharedWorkspace] noteFileSystemChanged:bundlePath];
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                    NSString *lsregister = @"/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister";
                    if ([[NSFileManager defaultManager] isExecutableFileAtPath:lsregister]) {
                        NSTask *task = [[NSTask alloc] init];
                        task.executableURL = [NSURL fileURLWithPath:lsregister];
                        task.arguments = @[@"-f", bundlePath];
                        NSFileHandle *devNull = [NSFileHandle fileHandleWithNullDevice];
                        task.standardOutput = devNull;
                        task.standardError = devNull;
                        NSError *err = nil;
                        if ([task launchAndReturnError:&err]) {
                            [task waitUntilExit];
                        }
                    }
                });
            }
        });
    };
    if ([NSThread isMainThread]) {
        resetBlock();
    } else {
        dispatch_async(dispatch_get_main_queue(), resetBlock);
    }
}

typedef void (*LindoNotificationClickCallback)(const char * _Nullable route_tab);
static LindoNotificationClickCallback gNotificationClickCb = NULL;

@interface LindoMacNotificationDelegate : NSObject <UNUserNotificationCenterDelegate>
@end

@implementation LindoMacNotificationDelegate
- (void)userNotificationCenter:(UNUserNotificationCenter *)center
       willPresentNotification:(UNNotification *)notification
         withCompletionHandler:(void (^)(UNNotificationPresentationOptions options))completionHandler {
    (void)center;
    (void)notification;
    if (@available(macOS 11.0, *)) {
        completionHandler(UNNotificationPresentationOptionBanner | UNNotificationPresentationOptionList | UNNotificationPresentationOptionSound);
    } else {
        completionHandler(UNNotificationPresentationOptionAlert | UNNotificationPresentationOptionSound);
    }
}

- (void)userNotificationCenter:(UNUserNotificationCenter *)center
didReceiveNotificationResponse:(UNNotificationResponse *)response
         withCompletionHandler:(void (^)(void))completionHandler {
    (void)center;
    if (![response.actionIdentifier isEqualToString:UNNotificationDefaultActionIdentifier]) {
        completionHandler();
        return;
    }
    NSString *routeTab = @"notifications";
    id rawRoute = response.notification.request.content.userInfo[@"routeTab"];
    if ([rawRoute isKindOfClass:[NSString class]] && ((NSString *)rawRoute).length > 0) {
        routeTab = (NSString *)rawRoute;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        // Never call makeKeyAndOrderFront on NSApp.windows.firstObject (which can surface hidden
        // LindoBridgePanel / NSPanel when the main window is hidden in tray). Activate the app and
        // delegate exact "main" window restoration to Rust's focus_main_window callback.
        [NSApp activateIgnoringOtherApps:YES];
        LindoNotificationClickCallback cb = gNotificationClickCb;
        if (cb != NULL) {
            cb(routeTab.UTF8String);
        }
        completionHandler();
    });
}
@end

static LindoMacNotificationDelegate * _Nullable gNotifDelegate = nil;

static bool lindo_macos_is_bundled_app(void) {
    NSString *bundleId = NSBundle.mainBundle.bundleIdentifier;
    NSString *bundlePath = NSBundle.mainBundle.bundleURL.path;
    return bundleId != nil && bundleId.length > 0 && bundlePath != nil && [bundlePath hasSuffix:@".app"];
}

static void lindo_macos_ensure_notification_delegate_on_main(void) {
    if (!lindo_macos_is_bundled_app()) {
        return;
    }
    @try {
        UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
        if (!gNotifDelegate) {
            gNotifDelegate = [[LindoMacNotificationDelegate alloc] init];
        }
        if (center.delegate == nil) {
            center.delegate = gNotifDelegate;
        }
    } @catch (NSException * _Nullable ex) {
        (void)ex;
    }
}

__attribute__((visibility("default"))) void lindo_macos_set_notification_click_callback(
    LindoNotificationClickCallback _Nullable callback
) {
    dispatch_async(dispatch_get_main_queue(), ^{
        gNotificationClickCb = callback;
        if (callback != NULL) {
            lindo_macos_ensure_notification_delegate_on_main();
        }
    });
}

static bool gNotifPermissionRequested = false;
static bool gNotifDeniedLogged = false;
static unsigned long long gNotifSeq = 0;

static void lindo_macos_deliver_osascript_fallback(NSString * _Nonnull title, NSString * _Nonnull body) {
    NSString *safeTitle = title ?: @"Lindo";
    NSString *safeBody = body ?: @"";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @try {
            NSTask *task = [[NSTask alloc] init];
            task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/osascript"];
            task.arguments = @[
                @"-e",
                @"on run argv\ndisplay notification (item 2 of argv) with title (item 1 of argv)\nend run",
                @"--",
                safeTitle,
                safeBody
            ];
            NSFileHandle *devNull = [NSFileHandle fileHandleWithNullDevice];
            task.standardInput = devNull;
            task.standardOutput = devNull;
            task.standardError = devNull;
            NSError *launchErr = nil;
            if ([task launchAndReturnError:&launchErr]) {
                [task waitUntilExit];
            }
        } @catch (NSException * _Nullable ex) {
            (void)ex;
        }
    });
}

static void lindo_macos_clear_delivered_notifications_on_main(NSArray<NSString *> * _Nullable slots) {
    if (!lindo_macos_is_bundled_app()) {
        return;
    }
    @try {
        UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
        BOOL clearAll = (slots == nil || slots.count == 0);
        if (!clearAll) {
            for (NSString *slot in slots) {
                if ([slot isEqualToString:@"*"]) {
                    clearAll = YES;
                    break;
                }
            }
        }
        [center getDeliveredNotificationsWithCompletionHandler:^(NSArray<UNNotification *> * _Nonnull delivered) {
            if (delivered.count == 0) {
                return;
            }
            NSMutableArray<NSString *> *toRemove = [NSMutableArray array];
            for (UNNotification *notif in delivered) {
                NSString *ident = notif.request.identifier ?: @"";
                if (![ident hasPrefix:@"lindo.msg."]) {
                    continue;
                }
                if (clearAll) {
                    [toRemove addObject:ident];
                    continue;
                }
                for (NSString *slot in slots) {
                    NSString *exactId = [NSString stringWithFormat:@"lindo.msg.%@", slot];
                    NSString *prefixId = [NSString stringWithFormat:@"lindo.msg.%@.", slot];
                    if ([ident isEqualToString:exactId] || [ident hasPrefix:prefixId]) {
                        [toRemove addObject:ident];
                        break;
                    }
                }
            }
            if (toRemove.count > 0) {
                [center removeDeliveredNotificationsWithIdentifiers:toRemove];
            }
        }];
    } @catch (NSException * _Nullable ex) {
        (void)ex;
    }
}

__attribute__((visibility("default"))) void lindo_macos_clear_delivered_notifications(
    const char * _Nullable slots_csv_utf8
) {
    NSString *raw = slots_csv_utf8 ? [NSString stringWithUTF8String:slots_csv_utf8] : @"*";
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *trimmed = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (trimmed.length == 0 || [trimmed isEqualToString:@"*"]) {
            lindo_macos_clear_delivered_notifications_on_main(nil);
            return;
        }
        NSMutableArray<NSString *> *slots = [NSMutableArray array];
        for (NSString *part in [trimmed componentsSeparatedByString:@","]) {
            NSString *clean = [part stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (clean.length > 0) {
                [slots addObject:clean];
            }
        }
        if (slots.count > 0) {
            lindo_macos_clear_delivered_notifications_on_main(slots);
        }
    });
}

static bool lindo_macos_notification_status_allows_delivery(UNAuthorizationStatus status) {
    if (status == UNAuthorizationStatusAuthorized) {
        return true;
    }
    if (@available(macOS 11.0, *)) {
        if (status == UNAuthorizationStatusProvisional) {
            return true;
        }
    }
    return false;
}

__attribute__((visibility("default"))) void lindo_macos_request_notification_permission(void) {
    if (!lindo_macos_is_bundled_app()) {
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (gNotifPermissionRequested) {
            return;
        }
        @try {
            lindo_macos_ensure_notification_delegate_on_main();
            UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
            [center getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings * _Nonnull settings) {
                UNAuthorizationStatus status = settings.authorizationStatus;
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (gNotifPermissionRequested) {
                        return;
                    }
                    gNotifPermissionRequested = true;
                    if (status == UNAuthorizationStatusNotDetermined) {
                        [center requestAuthorizationWithOptions:(UNAuthorizationOptionAlert | UNAuthorizationOptionSound | UNAuthorizationOptionBadge)
                                              completionHandler:^(BOOL granted, NSError * _Nullable err) {
                            if (err != nil) {
                                NSLog(@"[LindoMacBridge] notification authorization request failed: %@", err.localizedDescription);
                            } else if (!granted) {
                                NSLog(@"[LindoMacBridge] user declined macOS notification authorization");
                            }
                        }];
                    }
                });
            }];
        } @catch (NSException * _Nullable ex) {
            (void)ex;
        }
    });
}

__attribute__((visibility("default"))) bool lindo_macos_show_local_notification(
    const char * _Nullable title_utf8,
    const char * _Nullable body_utf8,
    const char * _Nullable route_tab_utf8
) {
    if (!lindo_macos_is_bundled_app()) {
        return false;
    }
    NSString *title = title_utf8 ? [NSString stringWithUTF8String:title_utf8] : @"Lindo";
    NSString *body = body_utf8 ? [NSString stringWithUTF8String:body_utf8] : @"";
    NSString *routeTab = route_tab_utf8 ? [NSString stringWithUTF8String:route_tab_utf8] : @"notifications";
    if (!title || title.length == 0) title = @"Lindo";
    if (!body) body = @"";
    if (!routeTab || routeTab.length == 0) routeTab = @"notifications";

    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            lindo_macos_ensure_notification_delegate_on_main();
            UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
            void (^deliver)(void) = ^{
                gNotifSeq += 1;
                NSString *reqId = [NSString stringWithFormat:@"lindo.msg.%@.%llu", routeTab, gNotifSeq];
                NSString *legacyId = [NSString stringWithFormat:@"lindo.msg.%@", routeTab];
                NSString *slotPrefix = [NSString stringWithFormat:@"lindo.msg.%@.", routeTab];

                // Remove older delivered banners for the same slot while using a fresh unique reqId
                // so async removal inside macOS usernoted NEVER races with and drops the new banner.
                [center getDeliveredNotificationsWithCompletionHandler:^(NSArray<UNNotification *> * _Nonnull delivered) {
                    NSMutableArray<NSString *> *stale = [NSMutableArray array];
                    for (UNNotification *notif in delivered) {
                        NSString *ident = notif.request.identifier ?: @"";
                        if (([ident isEqualToString:legacyId] || [ident hasPrefix:slotPrefix]) && ![ident isEqualToString:reqId]) {
                            [stale addObject:ident];
                        }
                    }
                    if (stale.count > 0) {
                        [center removeDeliveredNotificationsWithIdentifiers:stale];
                    }
                }];

                UNMutableNotificationContent *content = [[UNMutableNotificationContent alloc] init];
                content.title = title;
                content.body = body;
                content.sound = [UNNotificationSound defaultSound];
                content.threadIdentifier = legacyId;
                content.userInfo = @{ @"routeTab": routeTab };
                if (@available(macOS 12.0, *)) {
                    content.interruptionLevel = UNNotificationInterruptionLevelActive;
                }
                UNNotificationRequest *req = [UNNotificationRequest requestWithIdentifier:reqId content:content trigger:nil];
                [center addNotificationRequest:req withCompletionHandler:^(NSError * _Nullable error) {
                    if (error != nil) {
                        NSLog(@"[LindoMacBridge] addNotificationRequest failed (%@): %@; using osascript fallback", reqId, error.localizedDescription);
                        lindo_macos_deliver_osascript_fallback(title, body);
                    }
                }];
            };
            [center getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings * _Nonnull settings) {
                UNAuthorizationStatus status = settings.authorizationStatus;
                dispatch_async(dispatch_get_main_queue(), ^{
                    gNotifPermissionRequested = true;
                    if (lindo_macos_notification_status_allows_delivery(status)) {
                        gNotifDeniedLogged = false;
                        deliver();
                    } else if (status == UNAuthorizationStatusNotDetermined) {
                        [center requestAuthorizationWithOptions:(UNAuthorizationOptionAlert | UNAuthorizationOptionSound | UNAuthorizationOptionBadge)
                                              completionHandler:^(BOOL granted, NSError * _Nullable err) {
                            if (granted) {
                                dispatch_async(dispatch_get_main_queue(), deliver);
                            } else if (err != nil) {
                                NSLog(@"[LindoMacBridge] notification authorization error: %@", err.localizedDescription);
                            }
                        }];
                    } else if (status == UNAuthorizationStatusDenied && !gNotifDeniedLogged) {
                        gNotifDeniedLogged = true;
                        NSLog(@"[LindoMacBridge] macOS notification permission is denied in System Settings");
                    }
                });
            }];
        } @catch (NSException * _Nullable ex) {
            NSLog(@"[LindoMacBridge] notification exception: %@", ex.reason);
            lindo_macos_deliver_osascript_fallback(title, body);
        }
    });
    return true;
}
