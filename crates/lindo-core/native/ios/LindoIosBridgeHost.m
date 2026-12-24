// @contract
// Owned state:    LindoIosBridgeHost, LindoIosBrowseHost instances & WKWebView delegates
// Inputs/Events:  WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler
// Forbidden:      duplicating Rust verify/session policy engines
// Log tag:        [ios.bridge_host]
// Targeted test:  cargo check --manifest-path crates/lindo-core/Cargo.toml --locked --target aarch64-apple-ios-sim

@interface LindoIosBridgeHost : NSObject <WKNavigationDelegate, WKUIDelegate>
@property (strong) WKWebView *web;
@property (strong) UIView *hiddenParkingHost;
@property (strong) LindoIosSheetController *sheetVC;
@property (strong) UIView *headerBar;
@property (strong) UILabel *headerTitleLabel;
@property (strong) UIButton *reloadBtn;
@property (strong) UIButton *closeBtn;
@property (strong) UIButton *browserAuthBtn;
@property (strong) UIButton *rescueBtn;
@property (strong) UIStackView *trailingBtnStack;
@property (strong) UIView *webContainer;
@property (strong) UIView *maskView;
@property (strong) UIActivityIndicatorView *maskSpinner;
@property (strong) UILabel *maskLabel;
@property BOOL sheetVisible;
@property BOOL maskVisibleState;
@property BOOL maskDarkState;
@property (copy) NSString *maskMessageState;
@property BOOL loginModeState;
@property BOOL showingForumConnection;
@property BOOL challengeOriginReached;
@property BOOL challengeInteractiveRequired;
@property BOOL forceStatusMask;
@property BOOL documentPending;
@property NSInteger lastMainFrameHttpStatus;
@property BOOL lastMainFrameWasCfChallenge;
@property BOOL lastMainFrameOriginCommitted;
@property BOOL userReloading;
@property NSUInteger reloadEpoch;
@property NSUInteger postChallengeNavs;
@property NSUInteger mainFrameChallengeCount;
@property BOOL rescueBtnVisible;
@property NSTimeInterval lastPostChallengeNavAt;
@property NSUInteger subframeAllowed;
@property NSUInteger subframeBlocked;
@property BOOL cancelled;
@property BOOL processTerminated;
@property BOOL pendingHiddenRecoveryNeutralize;
@property (copy) NSString *navigationError;
@property (strong) WKNavigation *activeMainNavigation;
@property BOOL observedMainFrameChallenge;
- (void)handleCfScriptEvent:(NSString *)eventName;
- (void)parkHiddenFrame;
- (BOOL)show:(BOOL)dark loginMode:(BOOL)loginMode;
- (void)hide;
- (void)setVerifyMask:(BOOL)visible dark:(BOOL)dark message:(NSString *)message;
- (void)failNavigation:(NSError *)error;
@end

@implementation LindoIosCfScriptHandler
- (void)userContentController:(WKUserContentController *)userContentController didReceiveScriptMessage:(WKScriptMessage *)message {
    (void)userContentController;
    if ([message.body isKindOfClass:NSString.class]) {
        [self.host handleCfScriptEvent:(NSString *)message.body];
    }
}
@end

@implementation LindoIosBridgeHost

- (instancetype)init {
    self = [super init];
    if (self) {
        WKWebsiteDataStore *store = WKWebsiteDataStore.defaultDataStore;
        WKWebViewConfiguration *config = [WKWebViewConfiguration new];
        config.websiteDataStore = store;
        config.allowsInlineMediaPlayback = YES;
        config.applicationNameForUserAgent = lindoSafariAppNameForUserAgent();

        WKUserContentController *ucc = [WKUserContentController new];
        LindoIosCfScriptHandler *cfHandler = [LindoIosCfScriptHandler new];
        cfHandler.host = self;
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

        _web = [[WKWebView alloc] initWithFrame:CGRectMake(0, 0, 390, 720) configuration:config];
        _web.customUserAgent = lindoFullMobileSafariUserAgent();
        _web.navigationDelegate = self;
        _web.UIDelegate = self;
        _maskDarkState = YES;
        _maskMessageState = @"校验连接中…";
        _forceStatusMask = NO;
        _documentPending = NO;
        [self parkHiddenFrame];
    }
    return self;
}

- (BOOL)isHoldingPostChallengeMask {
    if (self.postChallengeNavs == 0 || self.lastPostChallengeNavAt <= 0.0) return NO;
    return (NSDate.date.timeIntervalSince1970 - self.lastPostChallengeNavAt) < 4.5;
}

- (void)handleCfScriptEvent:(NSString *)eventName {
    if ([eventName isEqualToString:@"interactive"]) {
        self.challengeInteractiveRequired = YES;
        self.userReloading = NO;
        // M4: Restore v1.1.76 4.5s smooth post-challenge mask hold so Turnstile auto-redirects
        // never flash white/404; the 4.55s hold timer unveils any persistent 2nd Turnstile.
        if (!self.loginModeState && self.sheetVisible && !self.challengeOriginReached && ![self isHoldingPostChallengeMask]) {
            [self setVerifyMask:NO dark:self.maskDarkState message:self.maskMessageState];
        }
        if (gEventReply) {
            sendReply(gEventReply, 0, @{ @"cfVerifyEvent": @"interactive" }, nil);
        }
    } else if ([eventName isEqualToString:@"unloading"]) {
        if (!self.loginModeState && !self.userReloading) {
            self.postChallengeNavs += 1;
            self.lastPostChallengeNavAt = NSDate.date.timeIntervalSince1970;
            self.forceStatusMask = YES;
            [self setVerifyMask:YES dark:self.maskDarkState message:@"正在确认验证结果…"];
        }
    }
}

- (void)attachHiddenWebViewAtSize:(CGSize)size {
    if (self.sheetVisible) return;
    UIWindow *win = lindoActiveForegroundWindow();
    if (!win) {
        [_web setFrame:CGRectMake(0, 0, size.width, size.height)];
        return;
    }
    if (!_hiddenParkingHost) {
        _hiddenParkingHost = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 1, 1)];
        _hiddenParkingHost.userInteractionEnabled = NO;
        _hiddenParkingHost.alpha = 0.01;
        _hiddenParkingHost.clipsToBounds = YES;
    }
    if (_hiddenParkingHost.superview != win) {
        [_hiddenParkingHost removeFromSuperview];
        [win insertSubview:_hiddenParkingHost atIndex:0];
    }
    if (_web.superview != _hiddenParkingHost) {
        [_web removeFromSuperview];
        [_hiddenParkingHost addSubview:_web];
    }
    _web.frame = CGRectMake(0, 0, size.width, size.height);
}

- (void)parkHiddenFrame {
    if (self.sheetVisible) return;
    lindoCancelProtectedRequest(_web);
    self.documentPending = NO;
    [self attachHiddenWebViewAtSize:CGSizeMake(1, 1)];
}

- (void)ensureSheetCreated {
    if (_sheetVC) return;
    _sheetVC = [LindoIosSheetController new];
    _sheetVC.modalPresentationStyle = UIModalPresentationPageSheet;
    if (_sheetVC.sheetPresentationController) {
        _sheetVC.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.largeDetent];
        _sheetVC.sheetPresentationController.prefersGrabberVisible = YES;
    }
    __weak typeof(self) weakSelf = self;
    _sheetVC.onDismissedByUser = ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.sheetVisible = NO;
        strongSelf.cancelled = YES;
        strongSelf.maskVisibleState = NO;
        strongSelf.documentPending = NO;
        strongSelf.loginModeState = NO;
        strongSelf.showingForumConnection = NO;
        strongSelf.challengeOriginReached = NO;
        strongSelf.challengeInteractiveRequired = NO;
        strongSelf.forceStatusMask = NO;
        strongSelf.rescueBtnVisible = NO;
        strongSelf.postChallengeNavs = 0;
        strongSelf.lastPostChallengeNavAt = 0.0;
        strongSelf.web.alpha = 1.0;
        if (strongSelf.maskSpinner) [strongSelf.maskSpinner stopAnimating];
        if (strongSelf.maskView) strongSelf.maskView.hidden = YES;
        [strongSelf parkHiddenFrame];
        if (gEventReply) {
            sendReply(gEventReply, 0, @{ @"cfVerifyEvent": @"cancelled" }, nil);
        }
    };
    _sheetVC.onDismissAnimationFinished = ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        // Defer to the next main RunLoop turn so interactive swipe-to-dismiss finishes clearing
        // `vc.isBeingDismissed` and `vc.presentingViewController` after `viewDidDisappear:`.
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) innerSelf = weakSelf;
            if (!innerSelf || !innerSelf.sheetVisible) return;
            LindoIosSheetController *vc = innerSelf.sheetVC;
            if (vc && !vc.presentingViewController && !vc.isBeingDismissed && !vc.programmaticDismissInFlight) {
                UIViewController *presenter = lindoTopMostViewController(vc);
                if (presenter) {
                    [presenter presentViewController:vc animated:YES completion:nil];
                }
            }
        });
    };

    UIView *root = _sheetVC.view;
    _headerBar = [[UIView alloc] initWithFrame:CGRectZero];
    _headerBar.translatesAutoresizingMaskIntoConstraints = NO;
    [root addSubview:_headerBar];

    _headerTitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _headerTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _headerTitleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [_headerBar addSubview:_headerTitleLabel];

    _reloadBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _reloadBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [_reloadBtn setTitle:@"刷新" forState:UIControlStateNormal];
    _reloadBtn.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    [_reloadBtn addTarget:self action:@selector(onTapReload) forControlEvents:UIControlEventTouchUpInside];

    _closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _closeBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [_closeBtn setTitle:@"关闭" forState:UIControlStateNormal];
    _closeBtn.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    [_closeBtn addTarget:self action:@selector(onTapClose) forControlEvents:UIControlEventTouchUpInside];
    [_headerBar addSubview:_closeBtn];

    _browserAuthBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _browserAuthBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [_browserAuthBtn setTitle:@"Safari 一键授权" forState:UIControlStateNormal];
    _browserAuthBtn.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    [_browserAuthBtn addTarget:self action:@selector(onTapBrowserAuth) forControlEvents:UIControlEventTouchUpInside];

    _rescueBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _rescueBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [_rescueBtn setTitle:@"切换直连" forState:UIControlStateNormal];
    _rescueBtn.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    _rescueBtn.hidden = YES;
    [_rescueBtn addTarget:self action:@selector(onTapRescueDirect) forControlEvents:UIControlEventTouchUpInside];

    _trailingBtnStack = [[UIStackView alloc] initWithArrangedSubviews:@[_rescueBtn, _browserAuthBtn, _reloadBtn]];
    _trailingBtnStack.translatesAutoresizingMaskIntoConstraints = NO;
    _trailingBtnStack.axis = UILayoutConstraintAxisHorizontal;
    _trailingBtnStack.alignment = UIStackViewAlignmentCenter;
    _trailingBtnStack.spacing = 10;
    [_headerBar addSubview:_trailingBtnStack];

    _webContainer = [[UIView alloc] initWithFrame:CGRectZero];
    _webContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [root addSubview:_webContainer];

    _maskView = [[UIView alloc] initWithFrame:CGRectZero];
    _maskView.translatesAutoresizingMaskIntoConstraints = NO;
    [root addSubview:_maskView];

    _maskSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _maskSpinner.translatesAutoresizingMaskIntoConstraints = NO;
    [_maskView addSubview:_maskSpinner];

    _maskLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _maskLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _maskLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    _maskLabel.textAlignment = NSTextAlignmentCenter;
    _maskLabel.numberOfLines = 2;
    [_maskView addSubview:_maskLabel];

    [NSLayoutConstraint activateConstraints:@[
        [_headerBar.topAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.topAnchor],
        [_headerBar.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [_headerBar.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [_headerBar.heightAnchor constraintEqualToConstant:50],

        [_closeBtn.leadingAnchor constraintEqualToAnchor:_headerBar.leadingAnchor constant:16],
        [_closeBtn.centerYAnchor constraintEqualToAnchor:_headerBar.centerYAnchor],

        [_headerTitleLabel.centerXAnchor constraintEqualToAnchor:_headerBar.centerXAnchor],
        [_headerTitleLabel.centerYAnchor constraintEqualToAnchor:_headerBar.centerYAnchor],
        [_headerTitleLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:_closeBtn.trailingAnchor constant:8],
        [_headerTitleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_trailingBtnStack.leadingAnchor constant:-8],

        [_trailingBtnStack.trailingAnchor constraintEqualToAnchor:_headerBar.trailingAnchor constant:-16],
        [_trailingBtnStack.centerYAnchor constraintEqualToAnchor:_headerBar.centerYAnchor],

        [_webContainer.topAnchor constraintEqualToAnchor:_headerBar.bottomAnchor],
        [_webContainer.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [_webContainer.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [_webContainer.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],

        [_maskView.topAnchor constraintEqualToAnchor:_webContainer.topAnchor],
        [_maskView.leadingAnchor constraintEqualToAnchor:_webContainer.leadingAnchor],
        [_maskView.trailingAnchor constraintEqualToAnchor:_webContainer.trailingAnchor],
        [_maskView.bottomAnchor constraintEqualToAnchor:_webContainer.bottomAnchor],

        [_maskSpinner.centerXAnchor constraintEqualToAnchor:_maskView.centerXAnchor],
        [_maskSpinner.centerYAnchor constraintEqualToAnchor:_maskView.centerYAnchor constant:-14],

        [_maskLabel.topAnchor constraintEqualToAnchor:_maskSpinner.bottomAnchor constant:12],
        [_maskLabel.leadingAnchor constraintEqualToAnchor:_maskView.leadingAnchor constant:24],
        [_maskLabel.trailingAnchor constraintEqualToAnchor:_maskView.trailingAnchor constant:-24],
    ]];
}

- (void)onTapReload {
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

- (void)onTapClose {
    self.cancelled = YES;
    [self hide];
    if (gEventReply) {
        sendReply(gEventReply, 0, @{ @"cfVerifyEvent": @"cancelled" }, nil);
    }
}

- (void)onTapBrowserAuth {
    self.cancelled = YES;
    [self hide];
    if (gEventReply) {
        sendReply(gEventReply, 0, @{ @"browserAuth": @YES }, nil);
    }
}

- (void)onTapRescueDirect {
    self.rescueBtnVisible = NO;
    [self applyVisualTheme];
    if (gEventReply) {
        sendReply(gEventReply, 0, @{ @"forceEchDirect": @YES }, nil);
    }
}

- (void)applyVisualTheme {
    if (!_sheetVC) return;
    BOOL dark = self.maskDarkState;
    _sheetVC.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    UIColor *bg = dark ? [UIColor colorWithRed:0.09 green:0.10 blue:0.13 alpha:1.0] : UIColor.systemBackgroundColor;
    UIColor *ink = dark ? UIColor.whiteColor : UIColor.labelColor;
    _sheetVC.view.backgroundColor = bg;
    _headerBar.backgroundColor = bg;
    _headerTitleLabel.textColor = ink;
    _headerTitleLabel.text = self.loginModeState ? @"登录 LINUX DO" : @"安全连接验证";
    _rescueBtn.hidden = !self.rescueBtnVisible;
    _browserAuthBtn.hidden = !(self.loginModeState && !self.showingForumConnection && !self.rescueBtnVisible);
    _maskView.backgroundColor = bg;
    _maskView.hidden = !self.maskVisibleState;
    _web.alpha = (self.maskVisibleState && self.challengeOriginReached) ? 0.0 : 1.0;
    _maskLabel.textColor = ink;
    _maskLabel.text = self.maskMessageState ?: @"校验连接中…";
    if (self.maskVisibleState) {
        [_maskSpinner startAnimating];
    } else {
        [_maskSpinner stopAnimating];
    }
}

- (void)setVerifyMask:(BOOL)visible dark:(BOOL)dark message:(NSString *)message {
    self.maskVisibleState = visible && self.sheetVisible && !self.loginModeState &&
        (!self.showingForumConnection || self.challengeOriginReached || self.forceStatusMask || self.postChallengeNavs > 0);
    self.maskDarkState = dark;
    if (!visible) {
        self.lastPostChallengeNavAt = 0.0;
        self.forceStatusMask = NO;
    }
    if (message.length > 0) self.maskMessageState = message;
    [self applyVisualTheme];
}

- (BOOL)show:(BOOL)dark loginMode:(BOOL)loginMode {
    self.pendingHiddenRecoveryNeutralize = NO;
    self.cancelled = NO;
    self.loginModeState = loginMode;
    self.forceStatusMask = NO;
    BOOL useInteractiveSheet = loginMode || self.showingForumConnection;
    if (useInteractiveSheet) self.maskVisibleState = NO;
    self.maskDarkState = dark;
    [self ensureSheetCreated];
    [self applyVisualTheme];

    if (_web.superview != _webContainer) {
        [_web removeFromSuperview];
        _web.frame = _webContainer.bounds;
        _web.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [_webContainer addSubview:_web];
    }
    if (_sheetVC.presentingViewController || _sheetVC.isBeingDismissed || _sheetVC.programmaticDismissInFlight) {
        self.sheetVisible = YES;
        return YES;
    }
    UIViewController *presenter = lindoTopMostViewController(_sheetVC);
    if (!presenter) {
        self.sheetVisible = NO;
        return NO;
    }
    self.sheetVisible = YES;
    [presenter presentViewController:_sheetVC animated:YES completion:nil];
    return YES;
}

- (void)hide {
    self.sheetVisible = NO;
    self.maskVisibleState = NO;
    self.documentPending = NO;
    self.loginModeState = NO;
    self.showingForumConnection = NO;
    self.rescueBtnVisible = NO;
    self.challengeOriginReached = NO;
    self.challengeInteractiveRequired = NO;
    self.forceStatusMask = NO;
    self.postChallengeNavs = 0;
    self.lastPostChallengeNavAt = 0.0;
    [self applyVisualTheme];
    _web.alpha = 1.0;
    if (_sheetVC && _sheetVC.presentingViewController && !_sheetVC.programmaticDismissInFlight) {
        LindoIosSheetController *vc = _sheetVC;
        __weak typeof(self) weakSelf = self;
        vc.programmaticDismissInFlight = YES;
        [vc dismissViewControllerAnimated:YES completion:^{
            vc.programmaticDismissInFlight = NO;
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf && strongSelf.sheetVisible && !vc.presentingViewController && !vc.isBeingDismissed) {
                UIViewController *presenter = lindoTopMostViewController(vc);
                if (presenter) {
                    [presenter presentViewController:vc animated:YES completion:nil];
                }
            }
        }];
    }
    [self parkHiddenFrame];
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

- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(WKNavigation *)nav {
    (void)webView;
    self.activeMainNavigation = nav;
    self.documentPending = YES;
    self.navigationError = nil;
    self.processTerminated = NO;
    self.lastMainFrameHttpStatus = 0;
    self.lastMainFrameWasCfChallenge = NO;
    self.lastMainFrameOriginCommitted = NO;
    self.challengeOriginReached = NO;
    self.challengeInteractiveRequired = NO;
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
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)nav {
    if (nav != self.activeMainNavigation) return;
    self.documentPending = NO;
    if (gEventReply) {
        sendReply(gEventReply, 0, @{ @"cfVerifyEvent": @"finished" }, nil);
    }
    if (self.pendingHiddenRecoveryNeutralize) {
        if (self.sheetVisible) {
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
    self.processTerminated = YES;
    self.documentPending = NO;
    BOOL isHidden = !self.sheetVisible;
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
                @"summary": @"iOS WebKit 内容进程被系统回收，正在后台恢复",
                @"detail": [NSString stringWithFormat:@"hidden=%@ host=%@ path=%@",
                    isHidden ? @"true" : @"false", host, path]
            }
        }, nil);
    }
    if (isHidden) {
        [self attachHiddenWebViewAtSize:CGSizeMake(390, 720)];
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

- (void)failNavigation:(NSError *)error {
    self.documentPending = NO;
    self.pendingHiddenRecoveryNeutralize = NO;
    if ([error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorCancelled) return;
    if ([error.domain isEqualToString:@"WebKitErrorDomain"] && error.code == 102) return;
    self.userReloading = NO;
    self.navigationError = error.localizedDescription ?: @"Navigation failed";
    if (!self.loginModeState && self.sheetVisible) {
        self.forceStatusMask = YES;
        [self setVerifyMask:YES dark:self.maskDarkState message:@"连接中断，请点右上角刷新重试"];
    }
    if (gEventReply) {
        NSString *domain = error.domain ?: @"unknown";
        NSString *host = _web.URL.host ?: @"";
        sendReply(gEventReply, 0, @{
            @"cfVerifyEvent": @"failed",
            @"bridgeDiag": @{
                @"level": @"WARN",
                @"category": @"BRIDGE",
                @"tag": @"WebKitNavFail",
                @"summary": [NSString stringWithFormat:@"iOS WebKit 导航失败 (%@ code=%ld)", domain, (long)error.code],
                @"detail": [NSString stringWithFormat:@"domain=%@ code=%ld host=%@ visible=%@",
                    domain, (long)error.code, host, self.sheetVisible ? @"true" : @"false"]
            }
        }, nil);
    }
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)nav withError:(NSError *)error {
    (void)webView;
    if (nav == self.activeMainNavigation) [self failNavigation:error];
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)nav withError:(NSError *)error {
    (void)webView;
    if (nav == self.activeMainNavigation) [self failNavigation:error];
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decision {
    (void)webView;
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
    NSString *navHost = url.host.lowercaseString ?: @"";
    NSString *navPath = url.path ?: @"";
    BOOL isPostTurnstileOriginPath = [navPath hasPrefix:@"/challenge"] || [navPath isEqualToString:@"/"] || navPath.length == 0;
    if (allowed && !self.loginModeState && !self.userReloading &&
        self.challengeInteractiveRequired && isForumHost(navHost) && isPostTurnstileOriginPath) {
        self.postChallengeNavs += 1;
        self.lastPostChallengeNavAt = NSDate.date.timeIntervalSince1970;
        [self setVerifyMask:YES dark:self.maskDarkState message:@"正在确认验证结果…"];
    }
    decision(allowed ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationResponse:(WKNavigationResponse *)navigationResponse decisionHandler:(void (^)(WKNavigationResponsePolicy))decisionHandler {
    (void)webView;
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
                    if (self.maskVisibleState) {
                        if (self.showingForumConnection) {
                            self.maskVisibleState = NO;
                            [self applyVisualTheme];
                        } else if ([self.maskMessageState isEqualToString:@"正在确认验证结果…"]) {
                            [self setVerifyMask:YES dark:self.maskDarkState message:@"校验连接中…"];
                        } else {
                            [self applyVisualTheme];
                        }
                    } else {
                        [self applyVisualTheme];
                    }
                } else {
                    [self applyVisualTheme];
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
                        if (!strongSelf.sheetVisible || !strongSelf.sheetVC.presentingViewController || strongSelf.loginModeState) return;
                        if (!strongSelf.lastMainFrameWasCfChallenge || strongSelf.challengeOriginReached || strongSelf.forceStatusMask) return;
                        if (strongSelf.maskVisibleState) {
                            if (strongSelf.showingForumConnection || strongSelf.challengeInteractiveRequired) {
                                strongSelf.maskVisibleState = NO;
                                [strongSelf applyVisualTheme];
                            } else if ([strongSelf.maskMessageState isEqualToString:@"正在确认验证结果…"]) {
                                [strongSelf setVerifyMask:YES dark:strongSelf.maskDarkState message:@"校验连接中…"];
                            } else {
                                [strongSelf applyVisualTheme];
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
                    self.maskVisibleState = NO;
                    [self applyVisualTheme];
                }
            }
        }
    }
    decisionHandler(WKNavigationResponsePolicyAllow);
}

- (void)webView:(WKWebView *)webView didReceiveAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge
    completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential * _Nullable))completionHandler {
    (void)webView;
    lindoHandleWebKitAuthChallenge(challenge, completionHandler);
}

- (WKWebView *)webView:(WKWebView *)webView createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
    forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)features {
    (void)configuration;
    (void)features;
    if (!action.targetFrame && action.request.URL) {
        [webView loadRequest:action.request];
    }
    return nil;
}

@end

@interface LindoIosBrowseHost : NSObject <WKNavigationDelegate, WKUIDelegate>
@property (strong) WKWebView *web;
@property (strong) UINavigationController *navVC;
@property (strong) UIViewController *pageVC;
- (void)openUrl:(NSURL *)url dark:(BOOL)dark compact:(BOOL)compact;
- (void)invalidate;
@end

@implementation LindoIosBrowseHost

- (void)ensureCreated {
    if (_web) return;
    WKWebViewConfiguration *cfg = [WKWebViewConfiguration new];
    cfg.websiteDataStore = WKWebsiteDataStore.defaultDataStore;
    cfg.allowsInlineMediaPlayback = YES;
    cfg.applicationNameForUserAgent = lindoSafariAppNameForUserAgent();
    _web = [[WKWebView alloc] initWithFrame:CGRectMake(0, 0, 390, 760) configuration:cfg];
    _web.customUserAgent = lindoFullMobileSafariUserAgent();
    _web.navigationDelegate = self;
    _web.UIDelegate = self;

    _pageVC = [UIViewController new];
    _web.frame = _pageVC.view.bounds;
    _web.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_pageVC.view addSubview:_web];
    _pageVC.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭"
                                                                                style:UIBarButtonItemStyleDone
                                                                               target:self
                                                                               action:@selector(closeSheet)];
    _pageVC.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                                                                                              target:self
                                                                                              action:@selector(reloadPage)];
    _navVC = [[UINavigationController alloc] initWithRootViewController:_pageVC];
    _navVC.modalPresentationStyle = UIModalPresentationPageSheet;
}

- (void)closeSheet {
    if (_navVC.presentingViewController) {
        [_navVC dismissViewControllerAnimated:YES completion:nil];
    }
    lindoLoadProtectedRequest(_web, [NSURLRequest requestWithURL:[NSURL URLWithString:@"about:blank"]], ^(WKNavigation *n, NSError *e) {
        (void)n; (void)e;
    });
}

- (void)reloadPage {
    [_web reload];
}

- (void)openUrl:(NSURL *)url dark:(BOOL)dark compact:(BOOL)compact {
    [self ensureCreated];
    _navVC.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    if (_navVC.sheetPresentationController) {
        _navVC.sheetPresentationController.detents = compact
            ? @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent]
            : @[UISheetPresentationControllerDetent.largeDetent];
        _navVC.sheetPresentationController.prefersGrabberVisible = YES;
    }
    _pageVC.title = url.host ?: @"LINUX DO";
    lindoLoadProtectedRequest(_web, [NSURLRequest requestWithURL:url], ^(WKNavigation *n, NSError *e) {
        (void)n; (void)e;
    });
    if (!_navVC.presentingViewController) {
        UIViewController *presenter = lindoTopMostViewController(_navVC);
        if (presenter) {
            [presenter presentViewController:_navVC animated:YES completion:nil];
        }
    }
}

- (void)invalidate {
    if (_navVC.presentingViewController) {
        [_navVC dismissViewControllerAnimated:NO completion:nil];
    }
    _web.navigationDelegate = nil;
    _web.UIDelegate = nil;
    _web = nil;
    _pageVC = nil;
    _navVC = nil;
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decision {
    (void)webView;
    if (action.targetFrame && !action.targetFrame.isMainFrame) {
        decision(lindoIsProtectedSubframeNavigation(action.request.URL) ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
        return;
    }
    NSURL *url = action.request.URL;
    NSString *scheme = url.scheme.lowercaseString;
    if ([scheme isEqualToString:@"discourse"] || [scheme isEqualToString:@"lindo"]) {
        if (gEventReply) sendReply(gEventReply, 0, @{@"redirect": url.absoluteString}, nil);
        [self closeSheet];
        decision(WKNavigationActionPolicyCancel);
        return;
    }
    decision(lindoIsProtectedNavigation(url) ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}

- (WKWebView *)webView:(WKWebView *)webView createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
    forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)features {
    (void)configuration; (void)features;
    if (!action.targetFrame && action.request.URL) {
        [webView loadRequest:action.request];
    }
    return nil;
}

- (void)webView:(WKWebView *)webView didReceiveAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge
    completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential * _Nullable))completionHandler {
    (void)webView;
    lindoHandleWebKitAuthChallenge(challenge, completionHandler);
}

@end

