// @contract
// Owned state:    LindoBridgeHost, LindoCfScriptHandler implementations
// Inputs/Events:  WKNavigationDelegate, WKUIDelegate, NSWindowDelegate, WKScriptMessageHandler
// Forbidden:      mutating Rust verify/session policy directly
// Log tag:        [macos.nav_delegate]
// Targeted test:  cargo check --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked --tests

@interface LindoBridgeHost : NSObject <WKNavigationDelegate, WKUIDelegate, NSWindowDelegate>
@property WKWebView *web;
@property NSPanel *panel;
@property NSView *panelRoot;
@property NSView *headerBar;
@property NSView *webClipView;
@property NSImageView *shieldIconView;
@property NSTextField *headerTitleLabel;
@property NSButton *reloadBtn;
@property NSButton *closeBtn;
@property LindoVerifyMaskView *maskView;
@property NSProgressIndicator *maskSpinner;
@property NSTextField *maskLabel;
@property BOOL maskVisibleState;
@property BOOL maskDarkState;
@property NSString *maskMessageState;
@property BOOL loginModeState;
@property BOOL showingForumConnection;
@property BOOL challengeOriginReached;
@property BOOL challengeInteractiveRequired;
@property BOOL forceStatusMask;
@property NSInteger lastMainFrameHttpStatus;
@property BOOL lastMainFrameWasCfChallenge;
@property BOOL lastMainFrameOriginCommitted;
@property BOOL documentPending;
@property BOOL userReloading;
@property NSUInteger reloadEpoch;
@property NSUInteger postChallengeNavs;
@property NSUInteger mainFrameChallengeCount;
@property NSTimeInterval lastPostChallengeNavAt;
@property NSProgressIndicator *progress;
@property NSButton *browserAuthBtn;
@property NSButton *forceDirectBtn;
@property BOOL rescueBtnVisible;
@property NSString *rescueTargetMode;
@property NSMutableArray *oauthPopups;
@property BOOL cancelled;
@property BOOL processTerminated;
@property BOOL pendingHiddenRecoveryNeutralize;
@property NSString *navigationError;
@property WKNavigation *activeMainNavigation;
@property NSURL *lastMainTargetUrl;
@property BOOL retriedHstsSslOnce;
@property BOOL observedMainFrameChallenge;
// Navigation decisions only. Never collect frame URLs, query strings or page contents.
@property NSUInteger subframeAllowed;
@property NSUInteger subframeBlocked;
@property id<NSObject> activityToken;
@property NSMutableSet<NSNumber *> *activeBridgeRequests;
@property NSUInteger activityLeaseGen;
- (void)beginBridgeActivityForRequest:(long long)request;
- (void)endBridgeActivityForRequest:(long long)request;
- (void)scheduleBridgeActivityIdleRelease;
- (void)handleCfScriptEvent:(NSString *)eventName;
- (void)parkHiddenFrame;
- (void)neutralizeHiddenBridgeDocument:(WKWebView *)webView;
@end

@implementation LindoCfScriptHandler
- (void)userContentController:(WKUserContentController *)userContentController didReceiveScriptMessage:(WKScriptMessage *)message {
    if ([message.body isKindOfClass:NSString.class]) {
        [self.host handleCfScriptEvent:(NSString *)message.body];
    }
}
@end

@implementation LindoBridgeHost
- (instancetype)init {
    self = [super init];
    if (self) {
        // Scope App Nap suppression strictly to active bridge requests and visible verification/login panels
        // (with a 5s grace window) so backgrounded idle sessions allow macOS timer coalescing & App Nap.
        _activeBridgeRequests = [NSMutableSet new];
        _oauthPopups = [NSMutableArray new];
        _rescueTargetMode = @"ech_force_direct";
        _activityLeaseGen = 0;
        _activityToken = nil;
        WKWebsiteDataStore *store = WKWebsiteDataStore.defaultDataStore;
        WKWebViewConfiguration *config = [WKWebViewConfiguration new];
        config.websiteDataStore = store;
        config.applicationNameForUserAgent = lindoSafariAppNameForUserAgent();

        WKUserContentController *ucc = [WKUserContentController new];
        LindoCfScriptHandler *cfHandler = [LindoCfScriptHandler new];
        cfHandler.host = self;
        // Register message handler & passive lifecycle observer strictly inside isolated `defaultClientWorld`
        // so `window.webkit` is never exposed to page scripts and zero DOM/CSS tampering ever touches `/challenge`.
        [ucc addScriptMessageHandler:cfHandler contentWorld:WKContentWorld.defaultClientWorld name:@"lindoCf"];

        NSString *cfLifecycleJs =
            @"(function(){"
             "  var sentInteractive=false;"
             "  function post(ev){try{window.webkit.messageHandlers.lindoCf.postMessage(ev);}catch(_){}}"
             "  function postInteractiveOnce(){if(!sentInteractive){sentInteractive=true;post('interactive');}}"
             "  window.addEventListener('message',function(e){"
             "    try{"
             "      var d=e&&e.data;"
             "      if(typeof d==='string'){"
             "        var t=d.trim();"
             "        if(t==='interactiveBegin'||t==='interactive-begin'||t==='interactiveTimeout'){postInteractiveOnce();return;}"
             "        if(t.charAt(0)==='{'){d=JSON.parse(t);}"
             "      }"
             "      if(d&&d.source==='cloudflare-challenge'&&(d.event==='interactiveBegin'||d.event==='interactiveTimeout')){"
             "        postInteractiveOnce();"
             "      }"
             "    }catch(_){}"
             "  },false);"
             "  function onLeave(){"
             "    if(location.origin==='https://linux.do'&&location.pathname.indexOf('/challenge')===0){"
             "      post('unloading');"
             "    }"
             "  }"
             "  window.addEventListener('beforeunload',onLeave,true);"
             "  window.addEventListener('pagehide',onLeave,true);"
             "})();";
        WKUserScript *lifecycleScript = [[WKUserScript alloc] initWithSource:cfLifecycleJs
                                                               injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                                            forMainFrameOnly:YES
                                                              inContentWorld:WKContentWorld.defaultClientWorld];
        [ucc addUserScript:lifecycleScript];
        config.userContentController = ucc;

        // Keep `_web` unparented at a real desktop viewport during initial hidden navigation so
        // Cloudflare's invisible JS challenge never fingerprints a 1x1 viewport; `parkHiddenFrame`
        // shrinks `_web` to 1x1 once `origin_ready` settles & neutralizes or when `hide` runs.
        _web = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 1024, 700) configuration:config];
        if ([_web respondsToSelector:NSSelectorFromString(@"_setDrawsBackground:")]) {
            @try {
                [_web setValue:@NO forKey:@"drawsBackground"];
            } @catch (NSException *ignored) {}
        }
        if (@available(macOS 12.0, *)) {
            if ([_web respondsToSelector:@selector(setUnderPageBackgroundColor:)]) {
                [_web setUnderPageBackgroundColor:[NSColor colorWithRed:0.094 green:0.114 blue:0.153 alpha:1.0]];
            }
        }
        _web.navigationDelegate = self;
        _web.UIDelegate = self;
        _maskVisibleState = NO;
        _maskDarkState = YES;
        _maskMessageState = @"校验连接中…";
        _loginModeState = NO;
        _challengeOriginReached = NO;
        _challengeInteractiveRequired = NO;
        _forceStatusMask = NO;
        _lastMainFrameHttpStatus = 0;
        _lastMainFrameWasCfChallenge = NO;
        _lastMainFrameOriginCommitted = NO;
        _documentPending = NO;
        _userReloading = NO;
        _reloadEpoch = 0;
        _postChallengeNavs = 0;
        _mainFrameChallengeCount = 0;
        _lastPostChallengeNavAt = 0.0;
        _pendingHiddenRecoveryNeutralize = NO;
    }
    return self;
}

- (BOOL)isHoldingPostChallengeMask {
    if (self.postChallengeNavs < 1 || self.lastPostChallengeNavAt <= 0.0) return NO;
    NSTimeInterval elapsed = NSDate.date.timeIntervalSince1970 - self.lastPostChallengeNavAt;
    return elapsed >= 0.0 && elapsed < 4.5;
}

- (void)handleCfScriptEvent:(NSString *)eventName {
    if ([eventName isEqualToString:@"interactive"]) {
        self.challengeInteractiveRequired = YES;
        self.userReloading = NO;
        // M4: Restore v1.1.76 4.5s smooth post-challenge mask hold so Turnstile auto-redirects
        // never flash white/404; the 4.55s hold timer unveils any persistent 2nd Turnstile.
        if (!self.loginModeState && _panel && _panel.isVisible && !self.challengeOriginReached && ![self isHoldingPostChallengeMask]) {
            [self setVerifyMask:NO dark:self.maskDarkState message:@""];
        }
        if (gEventReply) {
            sendReply(gEventReply, 0, @{ @"cfVerifyEvent": @"interactive" }, nil);
        }
    } else if ([eventName isEqualToString:@"unloading"]) {
        if (!self.loginModeState && !self.userReloading) {
            // Instant 0ms mask cover BEFORE the post-challenge 404 navigation even starts!
            self.forceStatusMask = YES;
            [self setVerifyMask:YES dark:self.maskDarkState message:@"正在确认验证结果…"];
        }
    }
}

- (void)layoutCardForMode:(BOOL)loginMode dark:(BOOL)dark owner:(NSWindow *)owner {
    CGFloat cardW = loginMode ? 540.0 : 480.0;
    CGFloat cardH = loginMode ? 620.0 : 380.0;
    if (owner) {
        if (loginMode) {
            cardW = MAX(440.0, MIN(580.0, owner.frame.size.width - 64.0));
            cardH = MAX(480.0, MIN(640.0, owner.frame.size.height - 72.0));
        } else {
            cardW = MAX(420.0, MIN(500.0, owner.frame.size.width - 80.0));
            cardH = MAX(340.0, MIN(420.0, owner.frame.size.height - 96.0));
        }
    }
    CGFloat headerH = 40.0;
    CGFloat bodyH = MAX(260.0, cardH - headerH);

    _panel.minSize = loginMode ? NSMakeSize(420, 460) : NSMakeSize(400, 320);
    _panel.maxSize = NSMakeSize(900, 900);
    [_panel setContentSize:NSMakeSize(cardW, cardH)];

    NSColor *cardBg = dark
        ? [NSColor colorWithRed:0.094 green:0.114 blue:0.153 alpha:1.0] // #181D27
        : [NSColor colorWithRed:0.976 green:0.980 blue:0.988 alpha:1.0]; // #F9FAFC
    NSColor *titleFg = dark
        ? [NSColor colorWithRed:0.933 green:0.945 blue:0.969 alpha:1.0]
        : [NSColor colorWithRed:0.090 green:0.110 blue:0.149 alpha:1.0];
    NSColor *mutedFg = dark
        ? [NSColor colorWithRed:0.545 green:0.584 blue:0.659 alpha:1.0]
        : [NSColor colorWithRed:0.420 green:0.455 blue:0.522 alpha:1.0];

    _panelRoot.frame = NSMakeRect(0, 0, cardW, cardH);
    _panelRoot.layer.backgroundColor = cardBg.CGColor;
    _web.appearance = [NSAppearance appearanceNamed:dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    if (@available(macOS 12.0, *)) {
        if ([_web respondsToSelector:@selector(setUnderPageBackgroundColor:)]) {
            [_web setUnderPageBackgroundColor:cardBg];
        }
    }

    // Seamless borderless header (ZERO horizontal divider line between header & content!)
    _headerBar.frame = NSMakeRect(0, bodyH, cardW, headerH);
    _shieldIconView.contentTintColor = dark
        ? [NSColor colorWithRed:0.835 green:0.863 blue:0.910 alpha:1.0]
        : [NSColor colorWithRed:0.250 green:0.290 blue:0.360 alpha:1.0];
    _shieldIconView.frame = NSMakeRect(15, 12, 15, 15);

    _headerTitleLabel.stringValue = loginMode && !self.showingForumConnection ? @"登录 LINUX DO" : @"安全确认";
    _headerTitleLabel.textColor = titleFg;
    _headerTitleLabel.frame = NSMakeRect(36, 11, loginMode ? 180 : 240, 18);

    _closeBtn.contentTintColor = mutedFg;
    _closeBtn.frame = NSMakeRect(cardW - 34, 8, 24, 24);
    _reloadBtn.contentTintColor = mutedFg;
    _reloadBtn.frame = NSMakeRect(cardW - 60, 8, 24, 24);
    _progress.frame = NSMakeRect(cardW - 82, 12, 16, 16);

    NSColor *accentActionFg = dark
        ? [NSColor colorWithRed:0.988 green:0.827 blue:0.302 alpha:1.0] // #FCD34D
        : [NSColor colorWithRed:0.576 green:0.376 blue:0.000 alpha:1.0]; // #936000 (>5:1 on #F9FAFC)

    _browserAuthBtn.contentTintColor = accentActionFg;
    _browserAuthBtn.hidden = !loginMode || self.showingForumConnection || self.rescueBtnVisible;
    if (loginMode) {
        _browserAuthBtn.frame = NSMakeRect(cardW - 246, 6, 160, 28);
    }
    _forceDirectBtn.contentTintColor = accentActionFg;
    _forceDirectBtn.hidden = !self.rescueBtnVisible;
    _forceDirectBtn.frame = NSMakeRect(cardW - 216, 6, 130, 28);

    _webClipView.frame = NSMakeRect(0, 0, cardW, bodyH);
    _maskView.frame = NSMakeRect(0, 0, cardW, bodyH);
    _maskSpinner.frame = NSMakeRect(round((cardW - 18.0) * 0.5), round(bodyH * 0.5 + 6.0), 18, 18);
    _maskLabel.frame = NSMakeRect(16, round(bodyH * 0.5 - 20.0), cardW - 32.0, 18);

    if (_web.superview != _webClipView) {
        [_webClipView addSubview:_web];
    }
    // Always fill the card body naturally so Cloudflare's challenge page is never clipped or shifted off-screen.
    _web.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [_web setFrame:NSMakeRect(0, 0, cardW, bodyH)];
}

- (void)ensurePanelCreated {
    if (_panel) return;
    _panel = [[LindoBridgePanel alloc]
        initWithContentRect:NSMakeRect(0, 0, 480, 380)
                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView
                    backing:NSBackingStoreBuffered
                      defer:YES];
    _panel.title = @"安全确认";
    _panel.titleVisibility = NSWindowTitleHidden;
    _panel.titlebarAppearsTransparent = YES;
    _panel.movableByWindowBackground = YES;
    _panel.releasedWhenClosed = NO;
    _panel.delegate = self;
    _panel.hidesOnDeactivate = NO;
    [_panel standardWindowButton:NSWindowCloseButton].hidden = YES;
    [_panel standardWindowButton:NSWindowMiniaturizeButton].hidden = YES;
    [_panel standardWindowButton:NSWindowZoomButton].hidden = YES;

    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 480, 380)];
    root.wantsLayer = YES;
    root.layer.backgroundColor = [NSColor colorWithRed:0.094 green:0.114 blue:0.153 alpha:1.0].CGColor;
    _panelRoot = root;

    _webClipView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 480, 340)];
    _webClipView.wantsLayer = YES;
    _webClipView.layer.masksToBounds = YES;
    _webClipView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [root addSubview:_webClipView];

    _maskView = [[LindoVerifyMaskView alloc] initWithFrame:NSMakeRect(0, 0, 480, 340)];
    _maskView.wantsLayer = YES;
    _maskView.layer.backgroundColor = [NSColor colorWithRed:0.094 green:0.114 blue:0.153 alpha:1.0].CGColor;
    _maskView.layer.zPosition = 100.0;
    _maskView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _maskView.hidden = YES;

    _maskSpinner = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(231, 176, 18, 18)];
    _maskSpinner.style = NSProgressIndicatorStyleSpinning;
    _maskSpinner.controlSize = NSControlSizeSmall;
    _maskSpinner.displayedWhenStopped = NO;
    _maskSpinner.autoresizingMask = NSViewMinXMargin | NSViewMaxXMargin | NSViewMinYMargin | NSViewMaxYMargin;
    [_maskView addSubview:_maskSpinner];

    _maskLabel = [NSTextField labelWithString:@"校验连接中…"];
    _maskLabel.textColor = NSColor.secondaryLabelColor;
    _maskLabel.font = [NSFont systemFontOfSize:12.2 weight:NSFontWeightMedium];
    _maskLabel.alignment = NSTextAlignmentCenter;
    _maskLabel.frame = NSMakeRect(16, 150, 448, 18);
    _maskLabel.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin | NSViewMaxYMargin;
    [_maskView addSubview:_maskLabel];

    [root addSubview:_maskView];

    // Borderless top header bar (zero hairline between header & content!)
    NSView *bar = [[NSView alloc] initWithFrame:NSMakeRect(0, 340, 480, 40)];
    bar.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    _headerBar = bar;

    NSImage *shieldImg = [NSImage imageWithSystemSymbolName:@"checkmark.shield" accessibilityDescription:@"安全确认"];
    if (!shieldImg) {
        shieldImg = [NSImage imageWithSystemSymbolName:@"lock.shield" accessibilityDescription:@"安全确认"];
    }
    _shieldIconView = [NSImageView imageViewWithImage:shieldImg];
    _shieldIconView.imageScaling = NSImageScaleProportionallyUpOrDown;
    [bar addSubview:_shieldIconView];

    _headerTitleLabel = [NSTextField labelWithString:@"安全确认"];
    _headerTitleLabel.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    _headerTitleLabel.alignment = NSTextAlignmentLeft;
    [bar addSubview:_headerTitleLabel];

    _browserAuthBtn = [NSButton buttonWithTitle:@"切换默认浏览器一键授权 ↗"
                                         target:self
                                         action:@selector(switchToBrowserAuth:)];
    _browserAuthBtn.bordered = NO;
    _browserAuthBtn.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightMedium];
    _browserAuthBtn.contentTintColor = [NSColor colorWithRed:0.988 green:0.827 blue:0.302 alpha:1.0];
    _browserAuthBtn.hidden = YES;
    _browserAuthBtn.autoresizingMask = NSViewMinXMargin;
    [bar addSubview:_browserAuthBtn];

    _forceDirectBtn = [NSButton buttonWithTitle:@"切换内置直连重试"
                                         target:self
                                         action:@selector(forceDirectRetry:)];
    _forceDirectBtn.bordered = NO;
    _forceDirectBtn.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightSemibold];
    _forceDirectBtn.contentTintColor = [NSColor colorWithRed:0.988 green:0.827 blue:0.302 alpha:1.0];
    _forceDirectBtn.hidden = YES;
    _forceDirectBtn.autoresizingMask = NSViewMinXMargin;
    [bar addSubview:_forceDirectBtn];

    _progress = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(398, 12, 16, 16)];
    _progress.style = NSProgressIndicatorStyleSpinning;
    _progress.controlSize = NSControlSizeSmall;
    _progress.displayedWhenStopped = NO;
    _progress.autoresizingMask = NSViewMinXMargin;
    [bar addSubview:_progress];

    NSImageSymbolConfiguration *btnSymCfg = [NSImageSymbolConfiguration configurationWithPointSize:11.5 weight:NSFontWeightMedium];
    NSImage *reloadImg = [[NSImage imageWithSystemSymbolName:@"arrow.clockwise" accessibilityDescription:@"重新加载"] imageWithSymbolConfiguration:btnSymCfg];
    _reloadBtn = [NSButton buttonWithImage:reloadImg target:self action:@selector(reloadPage:)];
    _reloadBtn.bordered = NO;
    _reloadBtn.autoresizingMask = NSViewMinXMargin;
    [bar addSubview:_reloadBtn];

    NSImage *closeImg = [[NSImage imageWithSystemSymbolName:@"xmark" accessibilityDescription:@"关闭"] imageWithSymbolConfiguration:btnSymCfg];
    _closeBtn = [NSButton buttonWithImage:closeImg target:self action:@selector(closePanel:)];
    _closeBtn.bordered = NO;
    _closeBtn.autoresizingMask = NSViewMinXMargin;
    [bar addSubview:_closeBtn];

    [root addSubview:bar];
    _panel.contentView = root;
}

- (void)handleGetURLEvent:(NSAppleEventDescriptor *)event withReplyEvent:(NSAppleEventDescriptor *)replyEvent {
    NSString *urlStr = [[event paramDescriptorForKeyword:keyDirectObject] stringValue];
    if (urlStr.length > 0 && gEventReply != NULL) {
        [NSApp activateIgnoringOtherApps:YES];
        sendReply(gEventReply, 0, @{@"redirect": urlStr}, nil);
    }
}

- (void)reloadPage:(id)sender {
    self.pendingHiddenRecoveryNeutralize = NO;
    if (!self.loginModeState) {
        self.userReloading = YES;
        self.reloadEpoch += 1;
        self.challengeOriginReached = NO;
        self.challengeInteractiveRequired = NO;
        self.forceStatusMask = YES;
        self.lastMainFrameHttpStatus = 0;
        self.lastMainFrameWasCfChallenge = NO;
        self.lastMainFrameOriginCommitted = NO;
        self.postChallengeNavs = 0;
        self.lastPostChallengeNavAt = 0.0;
        self.navigationError = nil;
        [self setVerifyMask:YES dark:self.maskDarkState message:@"正在重新加载验证…"];
        NSURL *challengeUrl = [NSURL URLWithString:@"https://linux.do/challenge"];
        if (challengeUrl) {
            [_web stopLoading];
            NSURLRequest *req = [NSURLRequest requestWithURL:challengeUrl
                                                 cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                             timeoutInterval:20.0];
            self.documentPending = YES;
            __weak typeof(self) weakSelf = self;
            lindoLoadProtectedRequest(_web, req, ^(WKNavigation *navigation, NSError *error) {
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) return;
                if (navigation && !error) {
                    strongSelf.activeMainNavigation = navigation;
                    strongSelf.documentPending = YES;
                } else {
                    strongSelf.documentPending = NO;
                    if (error && error.code != NSURLErrorCancelled) [strongSelf failNavigation:error];
                }
            });
            return;
        }
    }
    self.reloadEpoch += 1;
    self.userReloading = YES;
    self.challengeOriginReached = NO;
    self.challengeInteractiveRequired = NO;
    self.forceStatusMask = NO;
    self.navigationError = nil;
    self.documentPending = YES;
    self.activeMainNavigation = [_web reload];
}
- (void)switchToBrowserAuth:(id)sender {
    self.cancelled = YES;
    [self hide];
    if (gEventReply != NULL) {
        sendReply(gEventReply, 0, @{@"browserAuth": @YES}, nil);
    }
}
- (void)forceDirectRetry:(id)sender {
    self.rescueBtnVisible = NO;
    _forceDirectBtn.hidden = YES;
    NSString *target = (self.rescueTargetMode.length > 0) ? self.rescueTargetMode : @"ech_force_direct";
    if (gEventReply != NULL) {
        if ([target isEqualToString:@"ech_force_direct"]) {
            sendReply(gEventReply, 0, @{@"forceEchDirect": @YES}, nil);
        } else {
            sendReply(gEventReply, 0, @{@"switchNetworkMode": target}, nil);
        }
    }
}
- (void)setRescueButtonVisible:(BOOL)visible targetMode:(NSString *)targetMode label:(NSString *)label {
    self.rescueBtnVisible = visible;
    self.rescueTargetMode = (targetMode.length > 0) ? [targetMode copy] : @"ech_force_direct";
    if (_forceDirectBtn) {
        NSString *btnTitle = (label.length > 0) ? label : (
            [self.rescueTargetMode isEqualToString:@"smart_auto"] ? @"切换代理优先重试" :
            [self.rescueTargetMode isEqualToString:@"system_default"] ? @"跟随系统网络重试" :
            @"切换内置直连重试"
        );
        _forceDirectBtn.title = btnTitle;
        _forceDirectBtn.hidden = !visible;
    }
    if (_browserAuthBtn) {
        BOOL showBrowser = self.loginModeState && !self.showingForumConnection && !visible;
        _browserAuthBtn.hidden = !showBrowser;
    }
}
- (void)setRescueButtonVisible:(BOOL)visible {
    [self setRescueButtonVisible:visible targetMode:@"ech_force_direct" label:nil];
}
- (void)closePanel:(id)sender { [self windowShouldClose:_panel]; }
- (void)applyMaskVisuals {
    NSColor *bg = _maskDarkState
        ? [NSColor colorWithRed:0.094 green:0.114 blue:0.153 alpha:1.0]
        : [NSColor colorWithRed:0.976 green:0.980 blue:0.988 alpha:1.0];
    _web.appearance = [NSAppearance appearanceNamed:_maskDarkState ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    if (@available(macOS 12.0, *)) {
        if ([_web respondsToSelector:@selector(setUnderPageBackgroundColor:)]) {
            [_web setUnderPageBackgroundColor:bg];
        }
    }
    if (!_maskView) return;
    _maskView.layer.backgroundColor = bg.CGColor;
    _maskLabel.textColor = _maskDarkState
        ? [NSColor colorWithRed:0.640 green:0.675 blue:0.740 alpha:1.0]
        : [NSColor colorWithRed:0.322 green:0.345 blue:0.400 alpha:1.0];
    if (_maskMessageState.length > 0) {
        _maskLabel.stringValue = _maskMessageState;
    }
    if (_maskVisibleState) {
        _maskView.hidden = NO;
        // Keep WKWebView at full alpha while loading Turnstile behind the opaque mask so WebKit never throttles
        // timers/rendering/IntersectionObserver; only drop alpha to 0 once origin is reached (post-verification).
        _web.alphaValue = self.challengeOriginReached ? 0.0 : 1.0;
        if (_panel && _panel.isVisible) {
            [_maskSpinner startAnimation:nil];
        }
    } else {
        [_maskSpinner stopAnimation:nil];
        _web.alphaValue = 1.0;
        _maskView.hidden = YES;
    }
}
- (void)setVerifyMask:(BOOL)visible dark:(BOOL)dark message:(NSString *)msg {
    _maskVisibleState = visible && self.panel.isVisible && !self.loginModeState &&
        (!self.showingForumConnection || self.challengeOriginReached || self.forceStatusMask || self.postChallengeNavs > 0);
    _maskDarkState = dark;
    if (!visible) {
        _lastPostChallengeNavAt = 0.0;
        _forceStatusMask = NO;
    }
    if (msg.length > 0) {
        _maskMessageState = [msg copy];
    }
    [self applyMaskVisuals];
}
- (void)parkHiddenFrame {
    if (_panel && _panel.isVisible) return;
    lindoCancelProtectedRequest(_web);
    _documentPending = NO;
    if (_web.superview) {
        [_web removeFromSuperview];
    }
    [_web setFrame:NSMakeRect(0, 0, 1, 1)];
}
- (void)hide {
    _maskVisibleState = NO;
    _documentPending = NO;
    _loginModeState = NO;
    _showingForumConnection = NO;
    _challengeOriginReached = NO;
    _challengeInteractiveRequired = NO;
    _forceStatusMask = NO;
    _rescueBtnVisible = NO;
    if (_forceDirectBtn) _forceDirectBtn.hidden = YES;
    [self closeAllOAuthPopups];
    _postChallengeNavs = 0;
    _lastPostChallengeNavAt = 0.0;
    _web.alphaValue = 1.0;
    if (_maskSpinner) [_maskSpinner stopAnimation:nil];
    if (_progress) [_progress stopAnimation:nil];
    if (_maskView) _maskView.hidden = YES;
    if (_panel) {
        if (_panel.sheetParent) [_panel.sheetParent endSheet:_panel];
        [_panel orderOut:nil];
    }
    [self parkHiddenFrame];
    [self scheduleBridgeActivityIdleRelease];
}
- (void)beginBridgeActivityForRequest:(long long)request {
    if (request > 0) {
        [_activeBridgeRequests addObject:@(request)];
    }
    _activityLeaseGen += 1;
    if (!_activityToken) {
        _activityToken = [[NSProcessInfo processInfo]
            beginActivityWithOptions:NSActivityUserInitiatedAllowingIdleSystemSleep
                              reason:@"Lindo active network bridge"];
    }
}
- (void)endBridgeActivityForRequest:(long long)request {
    if (request > 0) {
        [_activeBridgeRequests removeObject:@(request)];
    }
    [self scheduleBridgeActivityIdleRelease];
}
- (void)scheduleBridgeActivityIdleRelease {
    if (_activeBridgeRequests.count > 0 || (_panel && _panel.isVisible)) {
        return;
    }
    NSUInteger gen = ++_activityLeaseGen;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        LindoBridgeHost *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (strongSelf.activityLeaseGen != gen) return;
        if (strongSelf.activeBridgeRequests.count > 0) return;
        if (strongSelf.panel && strongSelf.panel.isVisible) return;
        if (strongSelf.activityToken) {
            [[NSProcessInfo processInfo] endActivity:strongSelf.activityToken];
            strongSelf.activityToken = nil;
        }
    });
}
- (BOOL)windowShouldClose:(NSWindow *)sender {
    self.cancelled = YES;
    [self hide];
    if (gEventReply) {
        sendReply(gEventReply, 0, @{ @"cfVerifyEvent": @"cancelled" }, nil);
    }
    return NO;
}
- (void)show:(BOOL)dark loginMode:(BOOL)loginMode {
    [self beginBridgeActivityForRequest:0];
    self.pendingHiddenRecoveryNeutralize = NO;
    self.cancelled = NO;
    self.rescueBtnVisible = NO;
    if (_forceDirectBtn) _forceDirectBtn.hidden = YES;
    // Keep `loginModeState` strictly for genuine login/OTP flows so showing the interactive
    // verification sheet (`showingForumConnection == YES`) never disables challenge response tracking!
    self.loginModeState = loginMode;
    self.forceStatusMask = NO;
    BOOL useInteractiveSheet = loginMode || self.showingForumConnection;
    // Both /login, OTP confirmation, and interactive forum verification need direct WebView input.
    if (useInteractiveSheet) self.maskVisibleState = NO;
    self.maskDarkState = dark;
    [self ensurePanelCreated];
    _panel.appearance = [NSAppearance appearanceNamed:dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];

    NSWindow *owner = NSApp.keyWindow;
    if (!owner || owner == _panel || [owner isKindOfClass:NSPanel.class]) {
        owner = nil;
        for (NSWindow *candidate in NSApp.orderedWindows) {
            if (candidate != _panel && candidate.isVisible && ![candidate isKindOfClass:NSPanel.class]) {
                owner = candidate;
                break;
            }
        }
    }

    [self layoutCardForMode:useInteractiveSheet dark:dark owner:owner];
    [self applyMaskVisuals];
    [NSApp activateIgnoringOtherApps:YES];

    if (_panel.isVisible) {
        [_panel makeKeyAndOrderFront:nil];
        [_panel makeFirstResponder:_web];
        if (_maskVisibleState) [_maskSpinner startAnimation:nil];
        return;
    }
    if (owner && owner != _panel && !owner.attachedSheet) {
        [owner beginSheet:_panel completionHandler:nil];
        [_panel makeFirstResponder:_web];
    } else {
        [_panel center];
        [_panel makeKeyAndOrderFront:nil];
        [_panel makeFirstResponder:_web];
    }
    if (_maskVisibleState) [_maskSpinner startAnimation:nil];
}

- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(WKNavigation *)nav {
    self.activeMainNavigation = nav;
    self.documentPending = YES;
    self.navigationError = nil;
    self.processTerminated = NO;
    self.lastMainFrameHttpStatus = 0;
    self.lastMainFrameWasCfChallenge = NO;
    self.lastMainFrameOriginCommitted = NO;
    self.challengeOriginReached = NO;
    self.challengeInteractiveRequired = NO;
    if (_panel && _panel.isVisible) {
        [_progress startAnimation:nil];
    }
}
- (void)webView:(WKWebView *)webView didCommitNavigation:(WKNavigation *)nav {
    if (nav != self.activeMainNavigation) return;
    self.documentPending = NO;
    self.userReloading = NO;
    NSString *host = webView.URL.host ?: @"";
    if (isForumHost(host) && !self.lastMainFrameWasCfChallenge &&
        (self.lastMainFrameHttpStatus == 0 || (self.lastMainFrameHttpStatus >= 200 && self.lastMainFrameHttpStatus < 400))) {
        self.lastMainFrameOriginCommitted = YES;
    }
    if (gEventReply) {
        sendReply(gEventReply, 0, @{ @"cfVerifyEvent": @"committed" }, nil);
    }
    if (_panel && _panel.isVisible) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(450 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
            if (!self.panel || !self.panel.isVisible) return;
            [webView evaluateJavaScript:@"Boolean(document.querySelector('meta[name=\"csrf-token\"]') || document.getElementById('data-preloaded'))"
                      completionHandler:^(id res, NSError *err) {
                if (!err && [res respondsToSelector:@selector(boolValue)] && [res boolValue]) {
                    [self.progress stopAnimation:nil];
                }
            }];
        });
    }
}
- (void)neutralizeHiddenBridgeDocument:(WKWebView *)webView {
    static NSString *const kNeutralizeJs =
        @"(function(){"
         "  try{"
         "    if(location.origin!=='https://linux.do'||location.hostname!=='linux.do')return;"
         "    var p=(location.pathname||'').toLowerCase();"
         "    if(/^\\/(?:challenge|login|session\\/otp)(?:\\/|$)/.test(p))return;"
         "    if(document.querySelector('#challenge-running,#challenge-stage,#challenge-form,.cf-turnstile,iframe[src^=\"https://challenges.cloudflare.com/\"]'))return;"
         "    if(/^(Just a moment|请稍候|Attention Required!?|Security Check)(?:\\.{3}|…|\\s*\\|\\s*Cloudflare)?$/i.test((document.title||'').trim()))return;"
         "    try{var cm=document.querySelector('meta[name=\"csrf-token\"]');var cv=cm&&cm.content||'';if(cv&&!window.__lindoIgnoreDomCsrf&&!window.__lindoCsrf){window.__lindoCsrf=cv;}}catch(_){}"
         "    try{window.stop();}catch(_){}"
         "    try{if(window.MessageBus&&typeof window.MessageBus.stop==='function'){window.MessageBus.stop();if(Array.isArray(window.MessageBus.callbacks))window.MessageBus.callbacks.length=0;}}catch(_){}"
         "    try{if(typeof document.getAnimations==='function'){document.getAnimations().forEach(function(a){try{a.cancel();}catch(_){}});}}catch(_){}"
         "    try{document.querySelectorAll('video,audio').forEach(function(m){try{if(typeof m.pause==='function')m.pause();if(m.srcObject&&typeof m.srcObject.getTracks==='function'){m.srcObject.getTracks().forEach(function(t){try{t.stop();}catch(_){}});}m.srcObject=null;m.removeAttribute('src');if(typeof m.load==='function')m.load();}catch(_){}});}catch(_){}"
         "    try{document.querySelectorAll('style:not(#__lindo_bridge_quiet),link[rel=\"stylesheet\"],link[rel=\"preload\"],link[rel=\"modulepreload\"],img,picture,video,audio,iframe,svg,script,canvas').forEach(function(el){try{if(el.tagName==='IMG'){el.removeAttribute('src');el.removeAttribute('srcset');}else if(el.tagName==='IFRAME'){el.src='about:blank';}else if(el.tagName==='LINK'){el.disabled=true;}el.remove();}catch(_){}});}catch(_){}"
         "    try{if(document.body){document.body.replaceChildren();document.body.removeAttribute('style');}if(document.documentElement){document.documentElement.removeAttribute('style');}}catch(_){}"
         "    try{var h=document.head||document.documentElement;if(h){if(!document.querySelector('meta[name=\"lindo-bridge-document\"]')){var mm=document.createElement('meta');mm.setAttribute('name','lindo-bridge-document');mm.setAttribute('content','1');h.appendChild(mm);}if(!document.getElementById('__lindo_bridge_quiet')){var ss=document.createElement('style');ss.id='__lindo_bridge_quiet';ss.textContent='*{animation:none!important;transition:none!important;}';h.appendChild(ss);}}}catch(_){}"
         "  }catch(_){}"
         "})();";
    [webView evaluateJavaScript:kNeutralizeJs completionHandler:nil];
}
- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)nav {
    if (nav != self.activeMainNavigation) return;
    self.documentPending = NO;
    if (_progress) [_progress stopAnimation:nil];
    if (atomic_load(&gWebKitEchProxyPort) > 0) {
        // Clear any HSTS/Alt-Svc entry that an inherited pre-switch keep-alive socket may have written.
        lindoPurgeWebKitHstsAndAltSvc(webView.configuration.websiteDataStore, nil);
    }
    if (gEventReply) {
        sendReply(gEventReply, 0, @{ @"cfVerifyEvent": @"finished" }, nil);
    }
    if (self.pendingHiddenRecoveryNeutralize) {
        if (_panel && _panel.isVisible) {
            self.pendingHiddenRecoveryNeutralize = NO;
        } else if (!self.lastMainFrameWasCfChallenge) {
            self.pendingHiddenRecoveryNeutralize = NO;
            NSString *host = webView.URL.host.lowercaseString ?: @"";
            NSString *path = webView.URL.path.lowercaseString ?: @"";
            BOOL protectedPath = [path isEqualToString:@"/challenge"] || [path hasPrefix:@"/challenge/"] ||
                                 [path isEqualToString:@"/login"] || [path hasPrefix:@"/login/"] ||
                                 [path isEqualToString:@"/session/otp"] || [path hasPrefix:@"/session/otp/"];
            if ([host isEqualToString:@"linux.do"] && !protectedPath) {
                [self parkHiddenFrame];
                [self neutralizeHiddenBridgeDocument:webView];
            }
        }
    }
}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    if (_progress) [_progress stopAnimation:nil];
    self.processTerminated = YES;
    self.documentPending = NO;
    BOOL isHidden = (!_panel || !_panel.isVisible);
    self.pendingHiddenRecoveryNeutralize = isHidden;
    if (gEventReply) {
        NSString *host = webView.URL.host ?: @"";
        NSString *path = webView.URL.path ?: @"";
        if ([path hasPrefix:@"/session/otp/"]) {
            path = @"/session/otp/<REDACTED>";
        }
        sendReply(gEventReply, 0, @{
            @"bridgeDiag": @{
                @"level": @"WARN",
                @"category": @"BRIDGE",
                @"tag": @"WebKitTerminate",
                @"summary": @"macOS WebKit 内容进程异常终止，正在后台恢复",
                @"detail": [NSString stringWithFormat:@"hidden=%@ host=%@ path=%@",
                    isHidden ? @"true" : @"false", host, path]
            }
        }, nil);
    }
    if (isHidden) {
        if (_web.superview) {
            [_web removeFromSuperview];
        }
        // Keep desktop viewport during hidden `/about` recovery so an invisible CF challenge can auto-pass;
        // `didFinishNavigation:` parks `_web` back to 1x1 once the recovered document neutralizes.
        [_web setFrame:NSMakeRect(0, 0, 1024, 700)];
    }
    NSString *recoverUrlStr = @"https://linux.do/about";
    if (!isHidden) {
        NSString *liveHost = webView.URL.host.lowercaseString ?: @"";
        NSString *livePath = webView.URL.path ?: @"";
        self.challengeOriginReached = NO;
        self.forceStatusMask = NO;
        if (isForumHost(liveHost) && [livePath hasPrefix:@"/session/otp/"]) {
            recoverUrlStr = webView.URL.absoluteString;
        } else {
            recoverUrlStr = self.loginModeState ? @"https://linux.do/login" : @"https://linux.do/challenge";
        }
        [self setVerifyMask:NO dark:self.maskDarkState message:@""];
    }
    NSURL *recoverUrl = [NSURL URLWithString:recoverUrlStr];
    if (recoverUrl) {
        self.lastMainTargetUrl = recoverUrl;
        self.retriedHstsSslOnce = NO;
        __weak typeof(self) weakSelf = self;
        lindoLoadProtectedRequest(webView, [NSURLRequest requestWithURL:recoverUrl], ^(WKNavigation *navigation, NSError *error) {
            if (navigation && !error) {
                weakSelf.activeMainNavigation = navigation;
                weakSelf.documentPending = YES;
            } else {
                weakSelf.documentPending = NO;
            }
            if (error && error.code != NSURLErrorCancelled) [weakSelf failNavigation:error];
        });
    }
}
- (BOOL)tryRecoverFromHstsSslError:(NSError *)error forNavigation:(WKNavigation *)nav webView:(WKWebView *)webView {
    if (nav != self.activeMainNavigation || atomic_load(&gWebKitEchProxyPort) == 0 || self.retriedHstsSslOnce) {
        return NO;
    }
    if (![error.domain isEqualToString:NSURLErrorDomain] || error.code != NSURLErrorSecureConnectionFailed) {
        return NO;
    }
    NSURL *targetUrl = self.lastMainTargetUrl;
    if (!targetUrl || !lindoIsProtectedNavigation(targetUrl) ||
        [targetUrl.absoluteString isEqualToString:@"about:blank"]) {
        return NO;
    }
    self.retriedHstsSslOnce = YES;
    __weak typeof(self) weakSelf = self;
    __weak WKWebView *weakWeb = webView;
    lindoPurgeWebKitHstsAndAltSvc(webView.configuration.websiteDataStore, ^{
        LindoBridgeHost *strongSelf = weakSelf;
        WKWebView *strongWeb = weakWeb;
        if (!strongSelf) return;
        if (!strongWeb || atomic_load(&gWebKitEchProxyPort) == 0) {
            strongSelf.documentPending = NO;
            return;
        }
        lindoLoadProtectedRequest(strongWeb, [NSURLRequest requestWithURL:targetUrl], ^(WKNavigation *navigation, NSError *loadErr) {
            if (navigation && !loadErr) {
                strongSelf.activeMainNavigation = navigation;
                strongSelf.documentPending = YES;
            } else {
                strongSelf.documentPending = NO;
                if (loadErr && loadErr.code != NSURLErrorCancelled) [strongSelf failNavigation:loadErr];
            }
        });
    });
    return YES;
}
- (void)failNavigation:(NSError *)error {
    self.documentPending = NO;
    if (_progress) [_progress stopAnimation:nil];
    self.pendingHiddenRecoveryNeutralize = NO;
    if ([error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorCancelled) return;
    if ([error.domain isEqualToString:@"WebKitErrorDomain"] && error.code == 102) return;
    self.userReloading = NO;
    self.navigationError = error.localizedDescription ?: @"Navigation failed";
    if (!self.loginModeState && _panel && _panel.isVisible) {
        self.forceStatusMask = YES;
        [self setVerifyMask:YES dark:self.maskDarkState message:@"连接中断，请点右上角刷新重试"];
    }
    if (gEventReply) {
        NSString *domain = error.domain ?: @"unknown";
        NSString *host = _web.URL.host ?: @"";
        BOOL visible = (_panel && _panel.isVisible);
        sendReply(gEventReply, 0, @{
            @"cfVerifyEvent": @"failed",
            @"bridgeDiag": @{
                @"level": @"WARN",
                @"category": @"BRIDGE",
                @"tag": @"WebKitNavFail",
                @"summary": [NSString stringWithFormat:@"macOS WebKit 导航失败 (%@ code=%ld)", domain, (long)error.code],
                @"detail": [NSString stringWithFormat:@"domain=%@ code=%ld host=%@ visible=%@",
                    domain, (long)error.code, host, visible ? @"true" : @"false"]
            }
        }, nil);
    }
}
- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)nav withError:(NSError *)error {
    if ([self tryRecoverFromHstsSslError:error forNavigation:nav webView:webView]) return;
    if (nav == self.activeMainNavigation) [self failNavigation:error];
}
- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)nav withError:(NSError *)error {
    if ([self tryRecoverFromHstsSslError:error forNavigation:nav webView:webView]) return;
    if (nav == self.activeMainNavigation) [self failNavigation:error];
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decision {
    if (action.targetFrame && !action.targetFrame.isMainFrame) {
        BOOL allowed = lindoIsProtectedSubframeNavigation(action.request.URL);
        if (allowed) self.subframeAllowed += 1;
        else self.subframeBlocked += 1;
        decision(allowed ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
        return;
    }
    NSURL *url = action.request.URL;
    NSString *scheme = url.scheme.lowercaseString;
    if ([scheme isEqualToString:@"discourse"] || [scheme isEqualToString:@"lindo"]) {
        self.cancelled = YES;
        [self hide];
        if (gEventReply) sendReply(gEventReply, 0, @{@"redirect": url.absoluteString, @"leftSiteWindow": @YES}, nil);
        decision(WKNavigationActionPolicyCancel);
        return;
    }
    BOOL allowed = lindoIsProtectedNavigation(url);
    // If we already displayed Turnstile and main frame is navigating back to `/challenge` (or `/` main-site fallback), cover immediately before request!
    NSString *navHost = url.host.lowercaseString ?: @"";
    NSString *navPath = url.path ?: @"";
    BOOL isPostTurnstileOriginPath = [navPath hasPrefix:@"/challenge"] || [navPath isEqualToString:@"/"] || navPath.length == 0;
    if (allowed && !self.loginModeState && !self.userReloading && self.challengeInteractiveRequired && isForumHost(navHost) && isPostTurnstileOriginPath) {
        self.postChallengeNavs += 1;
        self.lastPostChallengeNavAt = NSDate.date.timeIntervalSince1970;
        [self setVerifyMask:YES dark:self.maskDarkState message:@"正在确认验证结果…"];
    }
    decision(allowed ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationResponse:(WKNavigationResponse *)navigationResponse decisionHandler:(void (^)(WKNavigationResponsePolicy))decisionHandler {
    if (navigationResponse.isForMainFrame && [navigationResponse.response isKindOfClass:NSHTTPURLResponse.class]) {
        NSHTTPURLResponse *http = (NSHTTPURLResponse *)navigationResponse.response;
        NSString *host = http.URL.host.lowercaseString ?: @"";
        NSString *path = http.URL.path ?: @"";
        NSString *cfRaw = nil;
        for (NSString *k in http.allHeaderFields) {
            if ([k.lowercaseString isEqualToString:@"cf-mitigated"]) {
                id v = http.allHeaderFields[k];
                if ([v isKindOfClass:NSString.class]) cfRaw = [(NSString *)v lowercaseString];
                break;
            }
        }
        BOOL isCfChallenge = (cfRaw != nil && [cfRaw rangeOfString:@"challenge"].location != NSNotFound);
        self.lastMainFrameHttpStatus = http.statusCode;
        self.lastMainFrameWasCfChallenge = isCfChallenge;
        if (isForumHost(host) && isCfChallenge && (http.statusCode == 403 || http.statusCode == 429)) {
            self.mainFrameChallengeCount += 1;
        }
        if (!self.loginModeState && isForumHost(host)) {
            NSString *cleanPath = path.lowercaseString;
            BOOL isChallengeRoutePath = [cleanPath isEqualToString:@"/challenge"] || [cleanPath isEqualToString:@"/challenge/"];
            if (isCfChallenge) {
                self.observedMainFrameChallenge = YES;
                self.challengeOriginReached = NO;
                self.forceStatusMask = NO;
                self.lastMainFrameOriginCommitted = NO;
                BOOL holdingPostChallenge = [self isHoldingPostChallengeMask];
                if (!holdingPostChallenge) {
                    self.postChallengeNavs = 0;
                    self.lastPostChallengeNavAt = 0.0;
                    if (_maskVisibleState) {
                        if (self.showingForumConnection) {
                            _maskVisibleState = NO;
                            [self applyMaskVisuals];
                        } else if ([_maskMessageState isEqualToString:@"正在确认验证结果…"]) {
                            [self setVerifyMask:YES dark:self.maskDarkState message:@"校验连接中…"];
                        } else {
                            [self applyMaskVisuals];
                        }
                    } else {
                        [self applyMaskVisuals];
                    }
                } else {
                    [self applyMaskVisuals];
                    NSTimeInterval elapsed = NSDate.date.timeIntervalSince1970 - self.lastPostChallengeNavAt;
                    NSTimeInterval remaining = 4.55 - MAX(0.0, elapsed);
                    if (remaining < 0.15) remaining = 0.15;
                    if (remaining > 4.55) remaining = 4.55;
                    NSUInteger capturedEpoch = self.reloadEpoch;
                    NSTimeInterval capturedPostAt = self.lastPostChallengeNavAt;
                    __weak typeof(self) weakSelf = self;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(remaining * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        __strong typeof(weakSelf) strongSelf = weakSelf;
                        if (!strongSelf) return;
                        if (strongSelf.reloadEpoch != capturedEpoch || strongSelf.lastPostChallengeNavAt != capturedPostAt) return;
                        strongSelf.postChallengeNavs = 0;
                        strongSelf.lastPostChallengeNavAt = 0.0;
                        if (!strongSelf.panel || !strongSelf.panel.isVisible || strongSelf.loginModeState) return;
                        if (!strongSelf.lastMainFrameWasCfChallenge || strongSelf.challengeOriginReached || strongSelf.forceStatusMask) return;
                        if (strongSelf.maskVisibleState) {
                            if (strongSelf.showingForumConnection || strongSelf.challengeInteractiveRequired) {
                                strongSelf.maskVisibleState = NO;
                                [strongSelf applyMaskVisuals];
                            } else if ([strongSelf.maskMessageState isEqualToString:@"正在确认验证结果…"]) {
                                [strongSelf setVerifyMask:YES dark:strongSelf.maskDarkState message:@"校验连接中…"];
                            } else {
                                [strongSelf applyMaskVisuals];
                            }
                        }
                    });
                }
            } else {
                self.challengeInteractiveRequired = NO;
                if (isChallengeRoutePath && http.statusCode == 404) {
                    self.challengeOriginReached = YES;
                    self.forceStatusMask = YES;
                    [self setVerifyMask:YES dark:self.maskDarkState message:@"正在确认验证结果…"];
                    if (gEventReply) {
                        sendReply(gEventReply, 0, @{ @"cfVerifyEvent": @"origin404" }, nil);
                    }
                } else if (http.statusCode >= 200 && http.statusCode < 400) {
                    self.challengeOriginReached = NO;
                    self.forceStatusMask = YES;
                    [self setVerifyMask:YES dark:self.maskDarkState message:@"正在确认验证结果…"];
                    if (gEventReply) {
                        sendReply(gEventReply, 0, @{ @"cfVerifyEvent": @"forumResponse" }, nil);
                    }
                } else if (http.statusCode == 404) {
                    self.challengeOriginReached = NO;
                    self.forceStatusMask = YES;
                    [self setVerifyMask:YES dark:self.maskDarkState message:@"正在确认验证结果…"];
                } else if (http.statusCode >= 500) {
                    self.challengeOriginReached = NO;
                    self.forceStatusMask = YES;
                    [self setVerifyMask:YES dark:self.maskDarkState message:@"站点临时繁忙，请点右上角刷新重试"];
                } else {
                    self.challengeOriginReached = NO;
                    self.forceStatusMask = NO;
                    _maskVisibleState = NO;
                    [self applyMaskVisuals];
                }
            }
        }
    }
    decisionHandler(WKNavigationResponsePolicyAllow);
}

- (void)closeAllOAuthPopups {
    NSArray *popups = [_oauthPopups copy];
    [_oauthPopups removeAllObjects];
    for (id popupObj in popups) {
        if ([popupObj isKindOfClass:NSWindow.class]) {
            NSWindow *w = (NSWindow *)popupObj;
            w.delegate = nil;
            if ([w.contentView isKindOfClass:WKWebView.class]) {
                WKWebView *pw = (WKWebView *)w.contentView;
                pw.UIDelegate = nil;
                pw.navigationDelegate = nil;
                [pw stopLoading];
            }
            [w orderOut:nil];
            [w close];
        }
    }
}

- (void)windowWillClose:(NSNotification *)notification {
    NSWindow *closing = notification.object;
    if (closing && closing != _panel && [_oauthPopups containsObject:closing]) {
        closing.delegate = nil;
        if ([closing.contentView isKindOfClass:WKWebView.class]) {
            WKWebView *pw = (WKWebView *)closing.contentView;
            pw.UIDelegate = nil;
            pw.navigationDelegate = nil;
            [pw stopLoading];
        }
        [_oauthPopups removeObject:closing];
        if (gEventReply) {
            sendReply(gEventReply, 0, @{
                @"bridgeDiag": @{
                    @"level": @"INFO",
                    @"category": @"AUTH",
                    @"tag": @"OAuthPopupClose",
                    @"summary": @"macOS 登录/验证子弹窗已关闭",
                    @"detail": [NSString stringWithFormat:@"remaining=%lu", (unsigned long)_oauthPopups.count]
                }
            }, nil);
        }
    }
}

- (void)webViewDidClose:(WKWebView *)webView {
    if (webView == _web) return;
    NSWindow *w = webView.window;
    if (w && [_oauthPopups containsObject:w]) {
        [w close];
    }
}

- (WKWebView *)webView:(WKWebView *)webView createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)features {
    NSURL *reqUrl = action.request.URL;
    NSString *scheme = reqUrl.scheme.lowercaseString ?: @"";
    NSString *host = reqUrl.host.lowercaseString ?: @"";
    BOOL isBlankPopup = (reqUrl == nil || reqUrl.absoluteString.length == 0 ||
        [reqUrl.absoluteString.lowercaseString hasPrefix:@"about:blank"]);
    BOOL isHttpsPopup = [scheme isEqualToString:@"https"];

    if (gEventReply) {
        sendReply(gEventReply, 0, @{
            @"bridgeDiag": @{
                @"level": @"INFO",
                @"category": @"AUTH",
                @"tag": @"OAuthPopupOpen",
                @"summary": @"macOS 登录/验证窗口请求打开弹窗",
                @"detail": [NSString stringWithFormat:@"login=%@ scheme=%@ host=%@ blank=%@ hasTargetFrame=%@",
                    self.loginModeState ? @"true" : @"false",
                    scheme.length > 0 ? scheme : @"none",
                    host.length > 0 ? host : @"none",
                    isBlankPopup ? @"true" : @"false",
                    action.targetFrame ? @"true" : @"false"]
            }
        }, nil);
    }

    // LD-214: Google One Tap (GIS), GitHub/Passkey OAuth, and Discourse external auth popups rely on
    // `window.open('about:blank')` + `window.opener.postMessage(...)`. Returning `nil` breaks
    // `window.opener` and produces a permanent blank page. Spawn a real child WKWebView bound to
    // the caller-provided `configuration` so `window.opener` and session cookies stay intact!
    if (!action.targetFrame && (isBlankPopup || isHttpsPopup)) {
        // Guard against unbounded popup spam
        if (_oauthPopups.count >= 3) {
            [self closeAllOAuthPopups];
        }
        CGFloat w = (features.width && features.width.doubleValue >= 320.0) ? MIN(features.width.doubleValue, 920.0) : 500.0;
        CGFloat h = (features.height && features.height.doubleValue >= 360.0) ? MIN(features.height.doubleValue, 820.0) : 640.0;
        NSRect frame = NSMakeRect(0, 0, w, h);
        WKWebView *popupWeb = [[WKWebView alloc] initWithFrame:frame configuration:configuration];
        popupWeb.UIDelegate = self;
        popupWeb.navigationDelegate = self;
        if (self.maskDarkState) {
            popupWeb.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        }
        NSWindow *popupWin = [[NSWindow alloc]
            initWithContentRect:frame
                      styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable)
                        backing:NSBackingStoreBuffered
                          defer:NO];
        popupWin.title = host.length > 0 ? host : @"第三方授权登录";
        popupWin.releasedWhenClosed = NO;
        popupWin.delegate = self;
        popupWin.contentView = popupWeb;
        if (self.panel && self.panel.isVisible) {
            popupWin.level = self.panel.level + 1;
            NSRect pf = self.panel.frame;
            CGFloat px = pf.origin.x + (pf.size.width - w) * 0.5;
            CGFloat py = pf.origin.y + (pf.size.height - h) * 0.5;
            [popupWin setFrameOrigin:NSMakePoint(px, py)];
        } else {
            [popupWin center];
        }
        [_oauthPopups addObject:popupWin];
        [popupWin makeKeyAndOrderFront:nil];
        return popupWeb;
    }
    return nil;
}
- (void)webView:(WKWebView *)webView didReceiveAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential * _Nullable))completionHandler {
    lindoHandleWebKitAuthChallenge(challenge, completionHandler);
}
@end

