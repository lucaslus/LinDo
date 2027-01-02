// @contract
// Owned state:    gWebKitEchProxyPort, gWebKitProxyBarrier*, gEventReply, gNetPathMonitor
// Inputs/Events:  TLS auth challenge, HTTPS rules, proxy barrier, NWPathMonitor, media helpers
// Forbidden:      excluding challenges.cloudflare.com onto split exit IP
// Log tag:        [macos.proxy_network]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test routing_bdd

static _Atomic uint16_t gWebKitEchProxyPort = 0;

static NSURLCredential *lindoLocalGatewayCredential(NSURLAuthenticationChallenge *challenge) {
    if (atomic_load(&gWebKitEchProxyPort) == 0 || challenge.previousFailureCount != 0 ||
        challenge.protectionSpace.isProxy || challenge.protectionSpace.port != 443) {
        return nil;
    }
    if (![challenge.protectionSpace.authenticationMethod isEqualToString:NSURLAuthenticationMethodServerTrust]) {
        return nil;
    }
    SecTrustRef trust = challenge.protectionSpace.serverTrust;
    NSString *host = challenge.protectionSpace.host ?: @"";
    if (!trust || !host.length) {
        return nil;
    }
    CFDataRef leafDer = NULL;
    if (@available(macOS 12.0, *)) {
        CFArrayRef chain = SecTrustCopyCertificateChain(trust);
        if (chain) {
            if (CFArrayGetCount(chain) > 0) {
                SecCertificateRef leaf = (SecCertificateRef)CFArrayGetValueAtIndex(chain, 0);
                if (leaf) {
                    leafDer = SecCertificateCopyData(leaf);
                }
            }
            CFRelease(chain);
        }
    }
    if (!leafDer) {
        #pragma clang diagnostic push
        #pragma clang diagnostic ignored "-Wdeprecated-declarations"
        if (SecTrustGetCertificateCount(trust) > 0) {
            SecCertificateRef leaf = SecTrustGetCertificateAtIndex(trust, 0);
            if (leaf) {
                leafDer = SecCertificateCopyData(leaf);
            }
        }
        #pragma clang diagnostic pop
    }
    BOOL verified = NO;
    if (leafDer) {
        const uint8_t *bytes = (const uint8_t *)CFDataGetBytePtr(leafDer);
        size_t len = (size_t)CFDataGetLength(leafDer);
        const char *hostUtf8 = host.UTF8String;
        if (bytes && len > 0 && hostUtf8) {
            verified = (lindo_ech_verify_leaf_der(bytes, len, hostUtf8) == 1);
        }
        CFRelease(leafDer);
    }
    return verified ? [NSURLCredential credentialForTrust:trust] : nil;
}

static void lindoHandleWebKitAuthChallenge(
    NSURLAuthenticationChallenge *challenge,
    void (^completionHandler)(NSURLSessionAuthChallengeDisposition, NSURLCredential *)
) {
    NSURLCredential *credential = lindoLocalGatewayCredential(challenge);
    completionHandler(credential ? NSURLSessionAuthChallengeUseCredential :
        NSURLSessionAuthChallengePerformDefaultHandling, credential);
}

@interface LindoMainTrustDelegate : NSObject <WKNavigationDelegate>
@property(nonatomic, strong) id<WKNavigationDelegate> downstream;
@end

@implementation LindoMainTrustDelegate
- (BOOL)respondsToSelector:(SEL)selector {
    return [super respondsToSelector:selector] || [self.downstream respondsToSelector:selector];
}
- (id)forwardingTargetForSelector:(SEL)selector {
    if ([self.downstream respondsToSelector:selector]) return self.downstream;
    return [super forwardingTargetForSelector:selector];
}
- (void)webView:(WKWebView *)webView didReceiveAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge
    completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential *))completionHandler {
    NSURLCredential *credential = lindoLocalGatewayCredential(challenge);
    if (credential) {
        completionHandler(NSURLSessionAuthChallengeUseCredential, credential);
    } else if ([self.downstream respondsToSelector:_cmd]) {
        [self.downstream webView:webView didReceiveAuthenticationChallenge:challenge completionHandler:completionHandler];
    } else {
        completionHandler(NSURLSessionAuthChallengePerformDefaultHandling, nil);
    }
}
@end

static char gMainTrustDelegateKey;
static char gProtectedRequestKey;
static char gHttpsRuleInstalledKey;

__attribute__((visibility("default"))) void lindo_macos_protect_main_webview(void *rawView) {
    WKWebView *view = (__bridge WKWebView *)rawView;
    if (!view || [view.navigationDelegate isKindOfClass:LindoMainTrustDelegate.class]) return;
    LindoMainTrustDelegate *delegate = [LindoMainTrustDelegate new];
    delegate.downstream = view.navigationDelegate;
    objc_setAssociatedObject(view, &gMainTrustDelegateKey, delegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    view.navigationDelegate = delegate;

    // The default macOS Window menu consumes ⌘W before WKWebView gets keydown.
    // Give only the main reader first refusal. Keep the normal single-tab close.
    __weak WKWebView *weakView = view;
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
        WKWebView *main = weakView;
        NSWindow *window = main.window;
        NSEventModifierFlags mods = event.modifierFlags & (NSEventModifierFlagCommand |
            NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagShift);
        NSString *key = event.charactersIgnoringModifiers.lowercaseString ?: @"";
        BOOL isCloseTabW = [key isEqualToString:@"w"] ||
            (event.keyCode == 13 && key.length == 1 && [key characterAtIndex:0] > 127);
        if (!window || !window.isKeyWindow || event.window != window || mods != NSEventModifierFlagCommand ||
            !isCloseTabW) return event;
        if (!event.isARepeat) {
            [main evaluateJavaScript:@"window.dispatchEvent(new Event('lindo:close-tab',{cancelable:true}))"
                   completionHandler:^(id unhandled, NSError *error) {
                if (!error && [unhandled isEqual:@YES] && window.isKeyWindow && main.window == window)
                    [window performClose:nil];
            }];
        }
        return nil;
    }];

    // Forward physical mouse Back side button (`otherMouseUp`, buttonNumber == 3)
    // to the main frontend so users who enabled `mouseSideButtonToggleFeed` get
    // reliable feed-pane collapse/expand even when WKWebView swallows DOM mouseup.
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskOtherMouseUp handler:^NSEvent *(NSEvent *event) {
        WKWebView *main = weakView;
        NSWindow *window = main.window;
        if (!window || !window.isKeyWindow || event.window != window || event.buttonNumber != 3) {
            return event;
        }
        [main evaluateJavaScript:@"window.dispatchEvent(new Event('lindo:mouse-side-back',{cancelable:true}))"
               completionHandler:nil];
        return event;
    }];
}

static BOOL lindoIsProtectedNavigation(NSURL *url) {
    return [url.scheme.lowercaseString isEqualToString:@"https"] ||
        [url.absoluteString isEqualToString:@"about:blank"];
}

// Standalone browse window (zero Tauri IPC) supports general external http/https pages
// while still strictly blocking file:, javascript:, data:, and custom schemes on main frame.
static BOOL lindoIsBrowseNavigation(NSURL *url) {
    if (!url) return NO;
    NSString *scheme = url.scheme.lowercaseString ?: @"";
    if ([scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"]) return YES;
    return [url.absoluteString isEqualToString:@"about:blank"];
}

static BOOL lindoIsBrowseSubframeNavigation(NSURL *url);

// Subframes (such as Cloudflare Turnstile verification iframes) legitimately use
// about:srcdoc, about:blank, blob:https://, blob:null/ (opaque-origin sandboxed
// iframes created under an HTTPS parent), data:, and javascript: URLs while
// WKContentRuleList still blocks cleartext http:// resources. Block http://,
// blob:http://, file://, etc.
static BOOL lindoIsProtectedSubframeNavigation(NSURL *url) {
    if (!url) return NO;
    NSString *scheme = url.scheme.lowercaseString ?: @"";
    NSString *abs = url.absoluteString.lowercaseString ?: @"";
    if ([scheme isEqualToString:@"https"]) return YES;
    // macOS 15+ / newer WebKit percent-encodes `#` in `about:` URLs as `%23`
    // (e.g. `about:blank%23turnstile` / `about:srcdoc%23...`) in WKNavigationAction.
    if ([abs isEqualToString:@"about:blank"] ||
        [abs hasPrefix:@"about:blank#"] ||
        [abs hasPrefix:@"about:blank%23"] ||
        [abs hasPrefix:@"about:blank?"] ||
        [abs isEqualToString:@"about:srcdoc"] ||
        [abs hasPrefix:@"about:srcdoc#"] ||
        [abs hasPrefix:@"about:srcdoc%23"] ||
        [abs hasPrefix:@"about:srcdoc?"]) return YES;
    if ([scheme isEqualToString:@"blob"]) {
        return [abs hasPrefix:@"blob:https://"] || [abs hasPrefix:@"blob:null/"];
    }
    if ([scheme isEqualToString:@"data"] || [scheme isEqualToString:@"javascript"]) return YES;
    return NO;
}

static BOOL lindoIsBrowseSubframeNavigation(NSURL *url) {
    if (lindoIsProtectedSubframeNavigation(url)) return YES;
    if (!url) return NO;
    NSString *scheme = url.scheme.lowercaseString ?: @"";
    NSString *abs = url.absoluteString.lowercaseString ?: @"";
    if ([scheme isEqualToString:@"http"]) return YES;
    if ([scheme isEqualToString:@"blob"] && [abs hasPrefix:@"blob:http://"]) return YES;
    return NO;
}

__attribute__((visibility("default"))) int lindo_macos_test_subframe_navigation_policy(void) {
    @autoreleasepool {
        // Turnstile & secure iframe URLs must be allowed in subframes (including macOS 15+ `%23` fragment encoding)
        NSArray<NSString *> *allowSub = @[
            @"https://challenges.cloudflare.com/cdn-cgi/challenge-platform/h/b/turnstile/f/ov2/av0/rch/1/0x4/auto/fbE/new/normal?lang=auto",
            @"about:blank",
            @"about:blank#turnstile",
            @"about:blank%23turnstile",
            @"about:blank?cf=1",
            @"about:srcdoc",
            @"about:srcdoc#turnstile",
            @"about:srcdoc%23turnstile",
            @"about:srcdoc?cf=1",
            @"blob:https://challenges.cloudflare.com/12345678-1234-1234-1234-1234567890ab",
            @"blob:null/12345678-1234-1234-1234-1234567890ab",
            @"data:text/html;charset=utf-8,<html></html>",
            @"javascript:false",
        ];
        for (NSString *s in allowSub) {
            if (!lindoIsProtectedSubframeNavigation([NSURL URLWithString:s])) return 1;
        }
        // Cleartext HTTP & local/external schemes must remain blocked even in subframes
        NSArray<NSString *> *blockSub = @[
            @"http://linux.do/",
            @"blob:http://evil.example/uuid",
            @"file:///etc/passwd",
            @"ftp://example.com/file",
            @"customscheme://launch",
            @"about:blankevil",
            @"about:srcdocevil",
        ];
        for (NSString *s in blockSub) {
            if (lindoIsProtectedSubframeNavigation([NSURL URLWithString:s])) return 2;
        }
        // Main-frame policy stays strictly https: or plain about:blank
        if (!lindoIsProtectedNavigation([NSURL URLWithString:@"https://linux.do/"])) return 3;
        if (!lindoIsProtectedNavigation([NSURL URLWithString:@"about:blank"])) return 4;
        if (lindoIsProtectedNavigation([NSURL URLWithString:@"about:srcdoc"])) return 5;
        if (lindoIsProtectedNavigation([NSURL URLWithString:@"blob:https://linux.do/abc"])) return 6;
        if (lindoIsProtectedNavigation([NSURL URLWithString:@"http://linux.do/"])) return 7;
        if (lindoIsProtectedNavigation([NSURL URLWithString:@"about:blank%23turnstile"])) return 8;
        if (lindoIsProtectedNavigation([NSURL URLWithString:@"about:blank#turnstile"])) return 9;
        return 0;
    }
}

static void lindoCancelProtectedRequest(WKWebView *view) {
    objc_setAssociatedObject(view, &gProtectedRequestKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// App Transport Security exceptions are per domain. Install the HTTP resource
// block before admitting any remote document to a native browser view.
typedef void (^LindoHttpsRuleCallback)(WKContentRuleList *, NSError *);
static void lindoWithHttpsRule(LindoHttpsRuleCallback callback) {
    static WKContentRuleList *rule;
    static NSMutableArray<LindoHttpsRuleCallback> *waiters;
    if (rule) {
        callback(rule, nil);
        return;
    }
    if (waiters) {
        [waiters addObject:[callback copy]];
        return;
    }
    waiters = [NSMutableArray arrayWithObject:[callback copy]];
    NSData *json = [NSJSONSerialization dataWithJSONObject:@[
        @{@"trigger": @{@"url-filter": @"^[hH][tT][tT][pP]://"}, @"action": @{@"type": @"block"}}
    ] options:0 error:NULL];
    NSString *encoded = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
    [WKContentRuleListStore.defaultStore compileContentRuleListForIdentifier:@"lindo-https-only-v1"
        encodedContentRuleList:encoded completionHandler:^(WKContentRuleList *compiled, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            rule = compiled;
            NSArray<LindoHttpsRuleCallback> *callbacks = waiters;
            waiters = nil;
            for (LindoHttpsRuleCallback waiting in callbacks) waiting(compiled, error);
        });
    }];
}

static NSSet<NSString *> *lindoWebKitTransportMetadataTypes(void) {
    static NSSet<NSString *> *types = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        SEL allPrivateSel = NSSelectorFromString(@"_allWebsiteDataTypesIncludingPrivate");
        if ([WKWebsiteDataStore respondsToSelector:allPrivateSel]) {
            #pragma clang diagnostic push
            #pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            id raw = [WKWebsiteDataStore performSelector:allPrivateSel];
            #pragma clang diagnostic pop
            if ([raw isKindOfClass:NSSet.class]) {
                NSMutableSet<NSString *> *matched = [NSMutableSet new];
                for (NSString *candidate in @[@"_WKWebsiteDataTypeHSTSCache", @"_WKWebsiteDataTypeAlternativeServices"]) {
                    if ([(NSSet *)raw containsObject:candidate]) {
                        [matched addObject:candidate];
                    }
                }
                if (matched.count > 0) {
                    types = [matched copy];
                }
            }
        }
    });
    return types;
}

static void lindoPurgeWebKitHstsAndAltSvc(WKWebsiteDataStore *store, dispatch_block_t completion) {
    NSSet<NSString *> *types = lindoWebKitTransportMetadataTypes();
    if (!store || types.count == 0) {
        if (completion) completion();
        return;
    }
    [store removeDataOfTypes:types modifiedSince:[NSDate distantPast] completionHandler:^{
        if (!completion) return;
        if ([NSThread isMainThread]) {
            completion();
        } else {
            dispatch_async(dispatch_get_main_queue(), completion);
        }
    }];
}

static BOOL gWebKitProxyBarrierPending = NO;
static uint64_t gWebKitProxyBarrierGen = 0;
static NSMutableArray<dispatch_block_t> *gWebKitProxyWaiters = nil;

static void lindoFinishWebKitProxyBarrier(uint64_t gen) {
    if (gen != gWebKitProxyBarrierGen) return;
    gWebKitProxyBarrierPending = NO;
    NSArray<dispatch_block_t> *waiters = gWebKitProxyWaiters;
    gWebKitProxyWaiters = nil;
    for (dispatch_block_t waiting in waiters) {
        waiting();
    }
}

static void lindoRunWhenWebKitProxyReady(dispatch_block_t block) {
    if (!block) return;
    if (!gWebKitProxyBarrierPending) {
        block();
        return;
    }
    if (!gWebKitProxyWaiters) {
        gWebKitProxyWaiters = [NSMutableArray new];
    }
    [gWebKitProxyWaiters addObject:[block copy]];
}

static void lindoLoadProtectedRequest(WKWebView *view, NSURLRequest *request,
    void (^completed)(WKNavigation *, NSError *)) {
    lindoCancelProtectedRequest(view);
    if (!lindoIsProtectedNavigation(request.URL)) {
        completed(nil, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorUnsupportedURL userInfo:nil]);
        return;
    }
    if ([request.URL.absoluteString isEqualToString:@"about:blank"]) {
        completed([view loadRequest:request], nil);
        return;
    }
    NSObject *token = [NSObject new];
    objc_setAssociatedObject(view, &gProtectedRequestKey, token, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak WKWebView *weakView = view;
    lindoRunWhenWebKitProxyReady(^{
        WKWebView *readyView = weakView;
        if (!readyView || objc_getAssociatedObject(readyView, &gProtectedRequestKey) != token) {
            completed(nil, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]);
            return;
        }
        if (objc_getAssociatedObject(readyView, &gHttpsRuleInstalledKey)) {
            lindoCancelProtectedRequest(readyView);
            completed([readyView loadRequest:request], nil);
            return;
        }
        lindoWithHttpsRule(^(WKContentRuleList *rule, NSError *error) {
            WKWebView *current = weakView;
            if (!current || objc_getAssociatedObject(current, &gProtectedRequestKey) != token) {
                completed(nil, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]);
                return;
            }
            lindoCancelProtectedRequest(current);
            if (!rule) {
                completed(nil, error ?: [NSError errorWithDomain:NSURLErrorDomain
                    code:NSURLErrorAppTransportSecurityRequiresSecureConnection userInfo:nil]);
                return;
            }
            [current.configuration.userContentController addContentRuleList:rule];
            objc_setAssociatedObject(current, &gHttpsRuleInstalledKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            completed([current loadRequest:request], nil);
        });
    });
}

static void lindoLoadBrowseRequest(WKWebView *view, NSURLRequest *request,
    void (^completed)(WKNavigation *, NSError *)) {
    lindoCancelProtectedRequest(view);
    if (!lindoIsBrowseNavigation(request.URL)) {
        completed(nil, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorUnsupportedURL userInfo:nil]);
        return;
    }
    if ([request.URL.absoluteString isEqualToString:@"about:blank"]) {
        completed([view loadRequest:request], nil);
        return;
    }
    NSObject *token = [NSObject new];
    objc_setAssociatedObject(view, &gProtectedRequestKey, token, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak WKWebView *weakView = view;
    lindoRunWhenWebKitProxyReady(^{
        WKWebView *readyView = weakView;
        if (!readyView || objc_getAssociatedObject(readyView, &gProtectedRequestKey) != token) {
            completed(nil, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]);
            return;
        }
        lindoCancelProtectedRequest(readyView);
        completed([readyView loadRequest:request], nil);
    });
}

__attribute__((visibility("default"))) int lindo_macos_supports_wk_proxy(void) {
    if (@available(macOS 14.0, *)) {
        return 1;
    }
    return 0;
}

__attribute__((visibility("default"))) void lindo_macos_set_webkit_proxy(uint16_t port) {
    void (^applyBlock)(void) = ^{
        if (@available(macOS 14.0, *)) {
            WKWebsiteDataStore *store = WKWebsiteDataStore.defaultDataStore;
            if (!store) return;
            // Idempotent: every macOS reconcile calls this while ECH is in use. The match/excluded
            // domains are fixed, so the installed config only depends on the port. Re-setting an
            // identical config resets WebKit's proxy state (and re-arms the barrier + HSTS purge),
            // which can break a bootstrap / Turnstile navigation already in flight. Skip it.
            // A barrier armed by the earlier apply still finishes via its own timer / purge callback.
            uint16_t currentPort = atomic_load(&gWebKitEchProxyPort);
            if (port > 0 && currentPort == port && store.proxyConfigurations.count == 1) {
                return;
            }
            if (port == 0 && currentPort == 0 && store.proxyConfigurations.count == 0) {
                return;
            }
            atomic_store(&gWebKitEchProxyPort, 0);
            if (port > 0) {
                char portBuf[16];
                snprintf(portBuf, sizeof(portBuf), "%u", (unsigned int)port);
                nw_endpoint_t ep = nw_endpoint_create_host("127.0.0.1", portBuf);
                nw_proxy_config_t cfg = ep ? nw_proxy_config_create_http_connect(ep, NULL) : nil;
                if (cfg) {
                    nw_proxy_config_add_match_domain(cfg, "linux.do");
                    nw_proxy_config_add_match_domain(cfg, "ldstatic.com");
                    nw_proxy_config_add_match_domain(cfg, "idcflare.com");
                    nw_proxy_config_add_match_domain(cfg, "challenges.cloudflare.com");
                    nw_proxy_config_add_match_domain(cfg, "cloudflareinsights.com");
                    nw_proxy_config_add_excluded_domain(cfg, "localhost");
                    store.proxyConfigurations = @[];
                    store.proxyConfigurations = @[cfg];
                    atomic_store(&gWebKitEchProxyPort, port);
                    uint64_t seq = ++gWebKitProxyBarrierGen;
                    gWebKitProxyBarrierPending = YES;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1500 * NSEC_PER_MSEC)),
                        dispatch_get_main_queue(), ^{
                        lindoFinishWebKitProxyBarrier(seq);
                    });
                    lindoPurgeWebKitHstsAndAltSvc(store, ^{
                        lindoFinishWebKitProxyBarrier(seq);
                    });
                    return;
                }
            } else {
                store.proxyConfigurations = @[];
            }
            uint64_t seq = ++gWebKitProxyBarrierGen;
            lindoFinishWebKitProxyBarrier(seq);
        }
    };
    if ([NSThread isMainThread]) {
        applyBlock();
    } else {
        dispatch_async(dispatch_get_main_queue(), applyBlock);
    }
}

static uint64_t lindoFnv1a64(const void *bytes, size_t len) {
    const uint8_t *p = (const uint8_t *)bytes;
    uint64_t h = 14695981039346656037ULL;
    for (size_t i = 0; i < len; i++) {
        h ^= (uint64_t)p[i];
        h *= 1099511628211ULL;
    }
    return h;
}

static id lindoSanitizePropertyListForJson(id obj, NSUInteger depth) {
    if (!obj || obj == NSNull.null || depth > 16) return NSNull.null;
    if ([obj isKindOfClass:NSString.class]) return obj;
    if ([obj isKindOfClass:NSNumber.class]) {
        double d = [(NSNumber *)obj doubleValue];
        return (isnan(d) || isinf(d)) ? @0 : obj;
    }
    if ([obj isKindOfClass:NSData.class]) {
        return [(NSData *)obj base64EncodedStringWithOptions:0] ?: @"";
    }
    if ([obj isKindOfClass:NSDate.class]) {
        return [NSString stringWithFormat:@"%.6f", [(NSDate *)obj timeIntervalSince1970]];
    }
    if ([obj isKindOfClass:NSArray.class]) {
        NSArray *arr = (NSArray *)obj;
        NSMutableArray *out = [NSMutableArray arrayWithCapacity:arr.count];
        for (id item in arr) {
            [out addObject:lindoSanitizePropertyListForJson(item, depth + 1)];
        }
        return out;
    }
    if ([obj isKindOfClass:NSDictionary.class]) {
        NSDictionary *dict = (NSDictionary *)obj;
        NSMutableDictionary *out = [NSMutableDictionary dictionaryWithCapacity:dict.count];
        for (id key in dict) {
            NSString *strKey = [key isKindOfClass:NSString.class] ? (NSString *)key : ([key description] ?: @"");
            out[strKey] = lindoSanitizePropertyListForJson(dict[key], depth + 1);
        }
        return out;
    }
    return [obj description] ?: @"";
}

static NSString *lindoDigestDynamicStoreDictionary(NSDictionary *dns) {
    if (![dns isKindOfClass:NSDictionary.class] || dns.count == 0) {
        return @"";
    }
    @try {
        id sanitized = lindoSanitizePropertyListForJson(dns, 0);
        if ([sanitized isKindOfClass:NSDictionary.class] && [NSJSONSerialization isValidJSONObject:sanitized]) {
            NSData *canonical = [NSJSONSerialization dataWithJSONObject:sanitized
                                                                options:NSJSONWritingSortedKeys
                                                                  error:nil];
            if (canonical.length > 0) {
                uint64_t digest = lindoFnv1a64(canonical.bytes, canonical.length);
                return [NSString stringWithFormat:@"%016llx", (unsigned long long)digest];
            }
        }
        NSData *plist = [NSPropertyListSerialization dataWithPropertyList:dns
                                                                   format:NSPropertyListXMLFormat_v1_0
                                                                  options:0
                                                                    error:nil];
        if (plist.length > 0) {
            uint64_t digest = lindoFnv1a64(plist.bytes, plist.length);
            return [NSString stringWithFormat:@"%016llx", (unsigned long long)digest];
        }
    } @catch (NSException * _) {
    }
    return @"";
}

__attribute__((visibility("default"))) int lindo_macos_test_dns_digest_safety(void) {
    @autoreleasepool {
        const uint8_t rawBytes[] = {0xde, 0xad, 0xbe, 0xef, 0x00, 0x42};
        NSData *binaryBlob = [NSData dataWithBytes:rawBytes length:sizeof(rawBytes)];
        NSDate *stamp = [NSDate dateWithTimeIntervalSince1970:1700000000.125];
        NSString *longPadding = [@"" stringByPaddingToLength:140 withString:@"x" startingAtIndex:0];

        NSMutableDictionary *d1 = [NSMutableDictionary new];
        d1[@"State:/Network/Global/DNS"] = @{
            @"ServerAddresses": @[@"192.168.1.1"],
            @"VendorData": binaryBlob,
            @"UpdatedAt": stamp,
            @"BadMetric": @(NAN),
            @"Padding": longPadding,
        };
        d1[@"State:/Network/Service/AAAA-BBBB-CCCC/DNS"] = @{
            @"ServerAddresses": @[@"8.8.8.8", @"8.8.4.4"],
        };

        NSMutableDictionary *d2 = [NSMutableDictionary new];
        d2[@"State:/Network/Service/AAAA-BBBB-CCCC/DNS"] = @{
            @"ServerAddresses": @[@"8.8.8.8", @"8.8.4.4"],
        };
        d2[@"State:/Network/Global/DNS"] = @{
            @"Padding": longPadding,
            @"BadMetric": @(INFINITY),
            @"UpdatedAt": stamp,
            @"VendorData": binaryBlob,
            @"ServerAddresses": @[@"192.168.1.1"],
        };

        NSMutableDictionary *d3 = [d1 mutableCopy];
        d3[@"State:/Network/Service/AAAA-BBBB-CCCC/DNS"] = @{
            @"ServerAddresses": @[@"8.8.8.8", @"1.1.1.1"],
        };

        NSString *h1 = lindoDigestDynamicStoreDictionary(d1);
        NSString *h2 = lindoDigestDynamicStoreDictionary(d2);
        NSString *h3 = lindoDigestDynamicStoreDictionary(d3);
        if (h1.length != 16 || ![h1 isEqualToString:h2]) return 1;
        if ([h1 isEqualToString:h3]) return 2;
        return 0;
    }
}

// Follow the first route for this destination, including system exclusions. Do not
// execute PAC scripts or treat SOCKS or a later fallback as an HTTP CONNECT proxy.
static int lindoAttachmentProxy(NSURL *url, NSDictionary *settings, char *host, size_t len) {
    if (!url || !settings || !host || len == 0) return 0;
    NSArray *proxies = CFBridgingRelease(CFNetworkCopyProxiesForURL(
        (__bridge CFURLRef)url, (__bridge CFDictionaryRef)settings));
    NSDictionary *proxy = proxies.firstObject;
    NSString *type = proxy[(__bridge NSString *)kCFProxyTypeKey];
    if (![type isEqualToString:(__bridge NSString *)kCFProxyTypeHTTP] &&
        ![type isEqualToString:(__bridge NSString *)kCFProxyTypeHTTPS]) return 0;
    NSString *name = proxy[(__bridge NSString *)kCFProxyHostNameKey];
    NSInteger port = [proxy[(__bridge NSString *)kCFProxyPortNumberKey] integerValue];
    if (![name isKindOfClass:NSString.class] || !name.length || port < 1 || port > 65535) return 0;
    return [name getCString:host maxLength:len encoding:NSUTF8StringEncoding] ? (int)port : 0;
}

__attribute__((visibility("default"))) int lindo_macos_attachment_proxy(const char *origin, char *host, size_t len) {
    @autoreleasepool {
        NSURL *url = [NSURL URLWithString:[NSString stringWithUTF8String:origin]];
        NSDictionary *settings = CFBridgingRelease(CFNetworkCopySystemProxySettings());
        return lindoAttachmentProxy(url, settings, host, len);
    }
}

__attribute__((visibility("default"))) int lindo_macos_test_attachment_proxy(void) {
    @autoreleasepool {
        NSDictionary *settings = @{
            (__bridge NSString *)kCFNetworkProxiesHTTPSEnable: @1,
            (__bridge NSString *)kCFNetworkProxiesHTTPSProxy: @"127.0.0.1",
            (__bridge NSString *)kCFNetworkProxiesHTTPSPort: @9001,
            (__bridge NSString *)kCFNetworkProxiesExceptionsList: @[@"cdn.example.org"],
        };
        char host[64] = {0};
        NSURL *origin = [NSURL URLWithString:@"https://example.org"];
        NSURL *cdn = [NSURL URLWithString:@"https://cdn.example.org"];
        if (lindoAttachmentProxy(origin, settings, host, sizeof(host)) != 9001) return 1;
        if (strcmp(host, "127.0.0.1") != 0) return 2;
        if (lindoAttachmentProxy(cdn, settings, host, sizeof(host)) != 0) return 3;
        if (lindoAttachmentProxy(origin, settings, host, 2) != 0) return 4;
        return 0;
    }
}

static BOOL lindoIsVirtualOrTunIfaceName(NSString *name) {
    if (![name isKindOfClass:NSString.class] || name.length == 0) return YES;
    NSString *lower = name.lowercaseString;
    NSArray<NSString *> *prefixes = @[
        @"utun", @"ppp", @"ipsec", @"lo", @"awdl", @"llw",
        @"bridge", @"gif", @"stf", @"anpi", @"ap", @"vmnet", @"vmenet", @"tun", @"tap"
    ];
    for (NSString *prefix in prefixes) {
        if ([lower hasPrefix:prefix]) return YES;
    }
    return NO;
}

static BOOL lindoIsPrivateOrPublicPhysicalIpv4(uint32_t ipHostOrder) {
    uint8_t o0 = (uint8_t)((ipHostOrder >> 24) & 0xFF);
    uint8_t o1 = (uint8_t)((ipHostOrder >> 16) & 0xFF);
    if (o0 == 0 || o0 == 127 || o0 >= 224) return NO;
    if (o0 == 169 && o1 == 254) return NO; // link-local
    if (o0 == 198 && (o1 == 18 || o1 == 19)) return NO; // Fake-IP / benchmark TUN
    if (o0 == 172 && o1 == 19) return NO; // Clash TUN default subnet
    return YES;
}

__attribute__((visibility("default"))) void lindo_macos_detect_proxy_json(const char *local_ip_utf8, char *buf, size_t buf_len) {
    if (!buf || buf_len == 0) return;
    buf[0] = '\0';
    @autoreleasepool {
        BOOL sysProxy = NO;
        NSString *httpProxy = @"";
        NSString *pacUrl = @"";
        NSString *proxyBypass = @"";
        NSDictionary *settings = CFBridgingRelease(CFNetworkCopySystemProxySettings());
        if ([settings isKindOfClass:NSDictionary.class]) {
            BOOL httpEn = [settings[(__bridge NSString *)kCFNetworkProxiesHTTPEnable] boolValue];
            BOOL httpsEn = [settings[(__bridge NSString *)kCFNetworkProxiesHTTPSEnable] boolValue];
            BOOL socksEn = [settings[(__bridge NSString *)kCFNetworkProxiesSOCKSEnable] boolValue];
            BOOL pacEn = [settings[(__bridge NSString *)kCFNetworkProxiesProxyAutoConfigEnable] boolValue];
            BOOL autoDisc = [settings[(__bridge NSString *)kCFNetworkProxiesProxyAutoDiscoveryEnable] boolValue];
            sysProxy = httpEn || httpsEn || socksEn || pacEn || autoDisc;
            NSString *(^formatHostPort)(NSString *, NSString *, id) = ^NSString *(NSString *prefix, NSString *rawHost, id rawPort) {
                if (![rawHost isKindOfClass:NSString.class] || ![rawPort respondsToSelector:@selector(intValue)]) {
                    return @"";
                }
                NSString *trimmed = [rawHost stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                int portVal = [rawPort intValue];
                if (trimmed.length == 0 || portVal <= 0 || portVal > 65535) {
                    return @"";
                }
                BOOL needsBrackets = [trimmed containsString:@":"] && ![trimmed hasPrefix:@"["];
                NSString *hostPart = needsBrackets ? [NSString stringWithFormat:@"[%@]", trimmed] : trimmed;
                return [NSString stringWithFormat:@"%@%@:%d", prefix, hostPart, portVal];
            };
            if (httpsEn) {
                httpProxy = formatHostPort(@"", settings[(__bridge NSString *)kCFNetworkProxiesHTTPSProxy], settings[(__bridge NSString *)kCFNetworkProxiesHTTPSPort]);
            }
            if (httpProxy.length == 0 && httpEn) {
                httpProxy = formatHostPort(@"", settings[(__bridge NSString *)kCFNetworkProxiesHTTPProxy], settings[(__bridge NSString *)kCFNetworkProxiesHTTPPort]);
            }
            if (httpProxy.length == 0 && socksEn) {
                httpProxy = formatHostPort(@"socks5://", settings[(__bridge NSString *)kCFNetworkProxiesSOCKSProxy], settings[(__bridge NSString *)kCFNetworkProxiesSOCKSPort]);
            }
            if (pacEn) {
                NSString *pac = settings[(__bridge NSString *)kCFNetworkProxiesProxyAutoConfigURLString];
                if ([pac isKindOfClass:NSString.class] && pac.length > 0) {
                    pacUrl = pac;
                }
            }
            NSArray *exceptions = settings[(__bridge NSString *)kCFNetworkProxiesExceptionsList];
            if ([exceptions isKindOfClass:NSArray.class] && exceptions.count > 0) {
                NSMutableArray<NSString *> *items = [NSMutableArray arrayWithCapacity:exceptions.count];
                for (id item in exceptions) {
                    if ([item isKindOfClass:NSString.class] && [(NSString *)item length] > 0) {
                        [items addObject:(NSString *)item];
                    }
                }
                if (items.count > 0) {
                    proxyBypass = [items componentsJoinedByString:@";"];
                }
            }
        }

        NSString *routeIface = @"";
        BOOL hasTunIface = NO;
        NSString *targetIp = (local_ip_utf8 && local_ip_utf8[0] != '\0')
            ? [NSString stringWithUTF8String:local_ip_utf8]
            : @"";
        if (targetIp.length > 0) {
            struct ifaddrs *ifap = NULL;
            if (getifaddrs(&ifap) == 0 && ifap != NULL) {
                for (struct ifaddrs *ifa = ifap; ifa != NULL; ifa = ifa->ifa_next) {
                    if (!ifa->ifa_addr || !ifa->ifa_name) continue;
                    if (ifa->ifa_addr->sa_family == AF_INET) {
                        char addrStr[INET_ADDRSTRLEN] = {0};
                        struct sockaddr_in *sin = (struct sockaddr_in *)ifa->ifa_addr;
                        if (inet_ntop(AF_INET, &sin->sin_addr, addrStr, sizeof(addrStr))) {
                            if ([targetIp isEqualToString:[NSString stringWithUTF8String:addrStr]]) {
                                routeIface = [NSString stringWithUTF8String:ifa->ifa_name] ?: @"";
                                break;
                            }
                        }
                    }
                }
                freeifaddrs(ifap);
            }
            NSString *lowerIface = routeIface.lowercaseString;
            if ([lowerIface hasPrefix:@"utun"] ||
                [lowerIface hasPrefix:@"ppp"] ||
                [lowerIface hasPrefix:@"ipsec"] ||
                [targetIp hasPrefix:@"198.18."] ||
                [targetIp hasPrefix:@"198.19."]) {
                hasTunIface = YES;
            }
        }

        CFDictionaryRef dnsState = SCDynamicStoreCopyMultiple(NULL, NULL,
            (__bridge CFArrayRef)@[@"State:/Network/Global/DNS", @"State:/Network/Service/[^/]+/DNS"]);
        NSDictionary *dns = CFBridgingRelease(dnsState);
        NSString *dnsConfiguration = lindoDigestDynamicStoreDictionary(dns);
        // Only accept a service signature for the actual IPv4 interface. Never export the
        // dynamic store's raw router address, Wi-Fi name, or network signature.
        NSDictionary *ipv4 = CFBridgingRelease(SCDynamicStoreCopyValue(NULL, CFSTR("State:/Network/Global/IPv4")));
        NSString *service = ipv4[@"PrimaryService"];
        NSString *identity = @"";
        if ([service isKindOfClass:NSString.class] && routeIface.length &&
            [routeIface isEqual:ipv4[@"PrimaryInterface"]]) {
            NSString *key = [NSString stringWithFormat:@"State:/Network/Service/%@/IPv4", service];
            NSDictionary *info = CFBridgingRelease(SCDynamicStoreCopyValue(NULL, (__bridge CFStringRef)key));
            id signature = info[@"NetworkSignatureHash"] ?: info[@"ARPResolvedHardwareAddress"];
            if (signature && [routeIface isEqual:info[@"InterfaceName"]]) {
                identity = lindoDigestDynamicStoreDictionary(@{@"signature":signature, @"interface":routeIface});
            }
        }
        // Discover the underlying physical IPv4 interface (`en0`, `en1`, etc.) so `ech_force_direct`
        // can bind sockets via `IP_BOUND_IF` and cleanly bypass `utun*` without tearing down user VPNs.
        NSString *physIface = @"";
        if (!hasTunIface && routeIface.length > 0 && !lindoIsVirtualOrTunIfaceName(routeIface)) {
            physIface = routeIface;
        }
        if (physIface.length == 0 && [ipv4 isKindOfClass:NSDictionary.class]) {
            NSString *primaryIf = ipv4[@"PrimaryInterface"];
            if ([primaryIf isKindOfClass:NSString.class] && primaryIf.length > 0 && !lindoIsVirtualOrTunIfaceName(primaryIf)) {
                physIface = primaryIf;
            }
        }
        if (physIface.length == 0) {
            NSDictionary *servicesIpv4 = CFBridgingRelease(
                SCDynamicStoreCopyMultiple(NULL, NULL, (__bridge CFArrayRef)@[@"State:/Network/Service/[^/]+/IPv4"])
            );
            if ([servicesIpv4 isKindOfClass:NSDictionary.class]) {
                for (id key in servicesIpv4) {
                    NSDictionary *svc = servicesIpv4[key];
                    if (![svc isKindOfClass:NSDictionary.class]) continue;
                    NSString *ifaceName = svc[@"InterfaceName"];
                    NSString *router = svc[@"Router"];
                    if ([ifaceName isKindOfClass:NSString.class] &&
                        [router isKindOfClass:NSString.class] && router.length > 0 &&
                        !lindoIsVirtualOrTunIfaceName(ifaceName)) {
                        physIface = ifaceName;
                        if ([ifaceName isEqualToString:@"en0"]) break;
                    }
                }
            }
        }
        if (physIface.length == 0) {
            struct ifaddrs *ifap = NULL;
            if (getifaddrs(&ifap) == 0 && ifap != NULL) {
                int bestRank = -1;
                for (struct ifaddrs *ifa = ifap; ifa != NULL; ifa = ifa->ifa_next) {
                    if (!ifa->ifa_addr || !ifa->ifa_name) continue;
                    if (ifa->ifa_addr->sa_family != AF_INET) continue;
                    unsigned int flags = ifa->ifa_flags;
                    if (!(flags & IFF_UP) || !(flags & IFF_RUNNING)) continue;
                    if (flags & (IFF_LOOPBACK | IFF_POINTOPOINT)) continue;
                    NSString *name = [NSString stringWithUTF8String:ifa->ifa_name] ?: @"";
                    if (lindoIsVirtualOrTunIfaceName(name)) continue;
                    struct sockaddr_in *sin = (struct sockaddr_in *)ifa->ifa_addr;
                    uint32_t ipHost = ntohl(sin->sin_addr.s_addr);
                    if (!lindoIsPrivateOrPublicPhysicalIpv4(ipHost)) continue;
                    int rank = [name isEqualToString:@"en0"] ? 3 : ([name hasPrefix:@"en"] ? 2 : 1);
                    if (rank > bestRank) {
                        bestRank = rank;
                        physIface = name;
                    }
                }
                freeifaddrs(ifap);
            }
        }
        unsigned int physIfIndex = physIface.length > 0 ? if_nametoindex(physIface.UTF8String) : 0;

        NSDictionary *out = @{
            @"sysProxy": @(sysProxy),
            @"httpProxy": httpProxy,
            @"pacUrl": pacUrl,
            @"proxyBypass": proxyBypass,
            @"routeIface": routeIface,
            @"hasTunIface": @(hasTunIface),
            @"physIface": physIface,
            @"physIfIndex": @(physIfIndex),
            @"dnsConfiguration": dnsConfiguration,
            @"networkIdentity": identity,
        };
        NSData *jsonData = [NSJSONSerialization dataWithJSONObject:out options:0 error:nil];
        if (jsonData.length >= buf_len) {
            NSMutableDictionary *compact = [out mutableCopy];
            compact[@"proxyBypass"] = @"";
            compact[@"pacUrl"] = @"";
            jsonData = [NSJSONSerialization dataWithJSONObject:compact options:0 error:nil];
        }
        if (jsonData.length > 0 && jsonData.length < buf_len) {
            memcpy(buf, jsonData.bytes, jsonData.length);
            buf[jsonData.length] = '\0';
        }
    }
}

typedef void (*LindoBridgeReply)(long long request, const char *json);
static LindoBridgeReply gEventReply = NULL;
static void lindoNotifyBridgeRequestCompleted(long long request);

static void sendReply(LindoBridgeReply callback, long long request, id value, NSString *error) {
    if (request > 0) {
        lindoNotifyBridgeRequestCompleted(request);
    }
    if (!callback) return;
    NSMutableDictionary *payload = [NSMutableDictionary new];
    if (error) {
        payload[@"error"] = error;
    } else if (value && value != NSNull.null) {
        if (![NSJSONSerialization isValidJSONObject:@{@"value": value}]) {
            payload[@"error"] = @"Unsupported WebKit result type";
        } else {
            payload[@"value"] = value;
        }
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"{\"error\":\"Invalid response\"}";
    callback(request, text.UTF8String);
}

static nw_path_monitor_t gNetPathMonitor = NULL;
static NSString *gLastNetPathSignature = nil;

static void installNetworkPathMonitorOnce(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        nw_path_monitor_t monitor = nw_path_monitor_create();
        if (!monitor) return;
        gNetPathMonitor = monitor;
        dispatch_queue_t q = dispatch_queue_create("do.linux.lindo.netpath", DISPATCH_QUEUE_SERIAL);
        nw_path_monitor_set_update_handler(monitor, ^(nw_path_t path) {
            nw_path_status_t st = nw_path_get_status(path);
            if (st != nw_path_status_satisfied) return;
            BOOL wifi = nw_path_uses_interface_type(path, nw_interface_type_wifi);
            BOOL wired = nw_path_uses_interface_type(path, nw_interface_type_wired);
            BOOL cell = nw_path_uses_interface_type(path, nw_interface_type_cellular);
            BOOL other = nw_path_uses_interface_type(path, nw_interface_type_other); // VPN / utun
            BOOL expensive = nw_path_is_expensive(path);
            NSString *sig = [NSString stringWithFormat:@"w%d_e%d_c%d_v%d_x%d", wifi, wired, cell, other, expensive];
            if (!gLastNetPathSignature) {
                gLastNetPathSignature = sig;
                return;
            }
            if (![gLastNetPathSignature isEqualToString:sig]) {
                gLastNetPathSignature = sig;
                if (gEventReply) {
                    sendReply(gEventReply, 0, @{ @"networkChanged": sig }, nil);
                }
            }
        });
        nw_path_monitor_set_queue(monitor, q);
        nw_path_monitor_start(monitor);
    });
}

static BOOL isEcosystemSubdomain(NSString *domain) {
    NSString *clean = domain.lowercaseString;
    if ([clean hasPrefix:@"."]) clean = [clean substringFromIndex:1];
    return [clean isEqualToString:@"connect.linux.do"] ||
           [clean isEqualToString:@"credit.linux.do"] ||
           [clean isEqualToString:@"cdk.linux.do"] ||
           [clean isEqualToString:@"hub.linux.do"] ||
           [clean isEqualToString:@"lottery.linux.do"];
}

static BOOL isForumHost(NSString *host) {
    NSString *h = host.lowercaseString;
    return [h isEqualToString:@"linux.do"] || [h hasSuffix:@".linux.do"];
}

// Match the installed macOS Safari version so WKWebView sends a 100% authentic macOS Safari User-Agent
// (a bare WKWebView omits `Version/... Safari/605.1.15`, which Cloudflare WAF flags as an embedded non-browser client).
static NSString *lindoSafariAppNameForUserAgent(void) {
    static NSString *cached = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *ver = nil;
        NSDictionary *plist = [NSDictionary dictionaryWithContentsOfFile:@"/Applications/Safari.app/Contents/Info.plist"];
        id rawVer = plist[@"CFBundleShortVersionString"];
        if ([rawVer isKindOfClass:NSString.class] && ((NSString *)rawVer).length > 0) {
            ver = (NSString *)rawVer;
        }
        if (!ver.length) {
            ver = @"18.3";
        }
        cached = [NSString stringWithFormat:@"Version/%@ Safari/605.1.15", ver];
    });
    return cached;
}

static NSString *lindoFullSafariUserAgent(void) {
    return [NSString stringWithFormat:@"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) %@",
            lindoSafariAppNameForUserAgent()];
}

static void appendDerLength(NSMutableData *out, NSUInteger len) {
    if (len < 128) {
        uint8_t b = (uint8_t)len;
        [out appendBytes:&b length:1];
    } else if (len <= 0xFF) {
        uint8_t b[2] = {0x81, (uint8_t)len};
        [out appendBytes:b length:2];
    } else {
        uint8_t b[3] = {0x82, (uint8_t)((len >> 8) & 0xFF), (uint8_t)(len & 0xFF)};
        [out appendBytes:b length:3];
    }
}

static NSData *wrapPkcs1PublicKeyInSpki(NSData *pkcs1) {
    // AlgorithmIdentifier for rsaEncryption: 30 0d 06 09 2a 86 48 86 f7 0d 01 01 01 05 00
    static const uint8_t algId[] = {
        0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86,
        0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0x00
    };
    NSMutableData *bitString = [NSMutableData data];
    uint8_t bitTag = 0x03;
    [bitString appendBytes:&bitTag length:1];
    appendDerLength(bitString, pkcs1.length + 1);
    uint8_t unusedBits = 0x00;
    [bitString appendBytes:&unusedBits length:1];
    [bitString appendData:pkcs1];

    NSMutableData *body = [NSMutableData dataWithBytes:algId length:sizeof(algId)];
    [body appendData:bitString];

    NSMutableData *spki = [NSMutableData data];
    uint8_t seqTag = 0x30;
    [spki appendBytes:&seqTag length:1];
    appendDerLength(spki, body.length);
    [spki appendData:body];
    return spki;
}

static NSString *lindoMimeForExtension(NSString *rawExt) {
    NSString *ext = rawExt.lowercaseString ?: @"";
    if ([ext isEqualToString:@"png"]) return @"image/png";
    if ([ext isEqualToString:@"jpg"] || [ext isEqualToString:@"jpeg"]) return @"image/jpeg";
    if ([ext isEqualToString:@"gif"]) return @"image/gif";
    if ([ext isEqualToString:@"webp"]) return @"image/webp";
    if ([ext isEqualToString:@"svg"]) return @"image/svg+xml";
    if ([ext isEqualToString:@"avif"]) return @"image/avif";
    if ([ext isEqualToString:@"bmp"]) return @"image/bmp";
    if ([ext isEqualToString:@"tif"] || [ext isEqualToString:@"tiff"]) return @"image/tiff";
    if ([ext isEqualToString:@"heic"]) return @"image/heic";
    if ([ext isEqualToString:@"heif"]) return @"image/heif";
    if ([ext isEqualToString:@"pdf"]) return @"application/pdf";
    if ([ext isEqualToString:@"txt"]) return @"text/plain";
    if ([ext isEqualToString:@"md"]) return @"text/markdown";
    if ([ext isEqualToString:@"json"]) return @"application/json";
    if ([ext isEqualToString:@"zip"]) return @"application/zip";
    if ([ext isEqualToString:@"mp4"]) return @"video/mp4";
    if ([ext isEqualToString:@"webm"]) return @"video/webm";
    if ([ext isEqualToString:@"mov"]) return @"video/quicktime";
    return @"application/octet-stream";
}

static BOOL lindoNeedsPngConversion(NSString *rawExt) {
    NSString *ext = rawExt.lowercaseString ?: @"";
    return [ext isEqualToString:@"tif"]
        || [ext isEqualToString:@"tiff"]
        || [ext isEqualToString:@"heic"]
        || [ext isEqualToString:@"heif"]
        || [ext isEqualToString:@"bmp"];
}

static NSData *lindoConvertImageDataToPng(NSData *rawData) {
    if (!rawData.length) return nil;
    @autoreleasepool {
        NSBitmapImageRep *bitmap = [NSBitmapImageRep imageRepWithData:rawData];
        if (!bitmap) {
            NSImage *img = [[NSImage alloc] initWithData:rawData];
            if (img) {
                CGImageRef cgImg = [img CGImageForProposedRect:NULL context:nil hints:nil];
                if (cgImg) {
                    bitmap = [[NSBitmapImageRep alloc] initWithCGImage:cgImg];
                }
            }
        }
        if (!bitmap) return nil;
        return [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    }
}

static NSString *lindoSniffImageExtension(NSData *raw) {
    if (raw.length < 12) return nil;
    const uint8_t *b = (const uint8_t *)raw.bytes;
    // PNG: 89 50 4E 47 0D 0A 1A 0A
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return @"png";
    // JPEG: FF D8 FF
    if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return @"jpg";
    // GIF: GIF87a / GIF89a
    if (b[0] == 'G' && b[1] == 'I' && b[2] == 'F' && b[3] == '8') return @"gif";
    // WebP: RIFF....WEBP
    if (b[0] == 'R' && b[1] == 'I' && b[2] == 'F' && b[3] == 'F' &&
        b[8] == 'W' && b[9] == 'E' && b[10] == 'B' && b[11] == 'P') return @"webp";
    // BMP: BM
    if (b[0] == 'B' && b[1] == 'M') return @"bmp";
    // TIFF: II*\0 or MM\0*
    if ((b[0] == 'I' && b[1] == 'I' && b[2] == 0x2A && b[3] == 0x00) ||
        (b[0] == 'M' && b[1] == 'M' && b[2] == 0x00 && b[3] == 0x2A)) return @"tiff";
    // HEIC / HEIF / AVIF ISO BMFF ftyp box
    if (b[4] == 'f' && b[5] == 't' && b[6] == 'y' && b[7] == 'p') {
        if ((b[8] == 'h' && b[9] == 'e' && b[10] == 'i') ||
            (b[8] == 'm' && b[9] == 'i' && b[10] == 'f')) return @"heic";
        if (b[8] == 'a' && b[9] == 'v' && b[10] == 'i' && b[11] == 'f') return @"avif";
    }
    return nil;
}

static NSDictionary *lindoReadLocalMediaFile(NSString *path, NSUInteger maxBytes) {
    if (!path.length) return nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    if (![fm fileExistsAtPath:path isDirectory:&isDir] || isDir) return nil;
    NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
    unsigned long long fileSize = [attrs[NSFileSize] unsignedLongLongValue];
    if (fileSize == 0 || fileSize > (unsigned long long)maxBytes * 2ULL) return nil;

    NSData *raw = [NSData dataWithContentsOfFile:path];
    if (!raw.length) return nil;

    NSString *name = path.lastPathComponent ?: @"attachment";
    NSString *ext = name.pathExtension.lowercaseString ?: @"";
    NSData *finalData = raw;
    NSString *mime = lindoMimeForExtension(ext);

    // Feishu / Electron cache files sometimes omit extensions (e.g. `img_v3_...`); sniff magic bytes so they upload as images.
    if ([mime isEqualToString:@"application/octet-stream"]) {
        NSString *sniffedExt = lindoSniffImageExtension(raw);
        if (sniffedExt.length > 0) {
            ext = sniffedExt;
            mime = lindoMimeForExtension(ext);
            if (!name.pathExtension.length) {
                name = [NSString stringWithFormat:@"%@.%@", name, ext];
            }
        }
    }

    if (lindoNeedsPngConversion(ext)) {
        NSData *png = lindoConvertImageDataToPng(raw);
        if (png.length > 0 && png.length <= maxBytes) {
            finalData = png;
            mime = @"image/png";
            NSString *stem = [name stringByDeletingPathExtension];
            name = [NSString stringWithFormat:@"%@.png", stem.length ? stem : @"image"];
        }
    }
    if (finalData.length == 0 || finalData.length > maxBytes) return nil;
    return @{
        @"filename": name,
        @"mime": mime,
        @"dataBase64": [finalData base64EncodedStringWithOptions:0]
    };
}

