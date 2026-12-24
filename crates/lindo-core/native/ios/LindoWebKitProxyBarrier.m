// @contract
// Owned state:    gWebKitProxyBarrierPending, gWebKitProxyBarrierGen, gWebKitProxyWaiters
// Inputs/Events:  lindoLoadProtectedRequest, lindoRunWhenWebKitProxyReady, proxy config updates
// Forbidden:      dispatching protected requests before proxy barrier finishes
// Log tag:        [ios.proxy_barrier]
// Targeted test:  cargo check --manifest-path crates/lindo-core/Cargo.toml --locked --target aarch64-apple-ios-sim

static char gProtectedRequestKey;
static char gHttpsRuleInstalledKey;

static BOOL lindoIsProtectedNavigation(NSURL *url) {
    return [url.scheme.lowercaseString isEqualToString:@"https"] ||
        [url.absoluteString isEqualToString:@"about:blank"];
}

static BOOL lindoIsProtectedSubframeNavigation(NSURL *url) {
    if (!url) return NO;
    NSString *scheme = url.scheme.lowercaseString ?: @"";
    NSString *abs = url.absoluteString.lowercaseString ?: @"";
    if ([scheme isEqualToString:@"https"]) return YES;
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

__attribute__((visibility("default"))) int lindo_macos_test_subframe_navigation_policy(void) {
    @autoreleasepool {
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

static void lindoLoadProtectedRequest(WKWebView *view, NSURLRequest *request,
    void (^completed)(WKNavigation *, NSError *)) {
    lindoCancelProtectedRequest(view);
    if (!lindoIsProtectedNavigation(request.URL)) {
        completed(nil, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorUnsupportedURL userInfo:nil]);
        return;
    }
    if ([request.URL.absoluteString isEqualToString:@"about:blank"] ||
        objc_getAssociatedObject(view, &gHttpsRuleInstalledKey)) {
        completed([view loadRequest:request], nil);
        return;
    }
    NSObject *token = [NSObject new];
    objc_setAssociatedObject(view, &gProtectedRequestKey, token, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak WKWebView *weakView = view;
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
}

__attribute__((visibility("default"))) int lindo_macos_supports_wk_proxy(void) {
    if (@available(iOS 17.0, *)) {
        return 1;
    }
    return 0;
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

__attribute__((visibility("default"))) void lindo_macos_set_webkit_proxy(uint16_t port) {
    void (^applyBlock)(void) = ^{
        if (@available(iOS 17.0, *)) {
            WKWebsiteDataStore *store = WKWebsiteDataStore.defaultDataStore;
            if (!store) return;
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
                    nw_proxy_config_add_excluded_domain(cfg, "localhost");
                    store.proxyConfigurations = @[];
                    store.proxyConfigurations = @[cfg];
                    atomic_store(&gWebKitEchProxyPort, port);
                    uint64_t seq = ++gWebKitProxyBarrierGen;
                    gWebKitProxyBarrierPending = YES;
                    CFAbsoluteTime barrierStart = CFAbsoluteTimeGetCurrent();
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1500 * NSEC_PER_MSEC)),
                        dispatch_get_main_queue(), ^{
                        lindoFinishWebKitProxyBarrier(seq);
                    });
                    NSSet<NSString *> *types = [NSSet setWithObjects:
                        WKWebsiteDataTypeFetchCache,
                        WKWebsiteDataTypeDiskCache,
                        WKWebsiteDataTypeMemoryCache,
                        nil];
                    [store removeDataOfTypes:types modifiedSince:[NSDate distantPast] completionHandler:^{
                        dispatch_block_t complete = ^{
                            double elapsedMs = (CFAbsoluteTimeGetCurrent() - barrierStart) * 1000.0;
                            if (elapsedMs < 50.0) {
                                int64_t remainNs = (int64_t)((50.0 - elapsedMs) * (double)NSEC_PER_MSEC);
                                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, remainNs),
                                    dispatch_get_main_queue(), ^{
                                    lindoFinishWebKitProxyBarrier(seq);
                                });
                            } else {
                                lindoFinishWebKitProxyBarrier(seq);
                            }
                        };
                        if ([NSThread isMainThread]) {
                            complete();
                        } else {
                            dispatch_async(dispatch_get_main_queue(), complete);
                        }
                    }];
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

__attribute__((visibility("default"))) void lindo_macos_detect_proxy_json(
    const char *local_ip_utf8,
    uint8_t *buf,
    size_t buf_len
) {
    if (!buf || buf_len < 4) return;
    buf[0] = '{';
    buf[1] = '}';
    buf[2] = '\0';
    @autoreleasepool {
        BOOL sysProxy = NO;
        NSString *httpProxy = @"";
        CFDictionaryRef settingsRef = CFNetworkCopySystemProxySettings();
        NSDictionary *proxySettings = settingsRef ? CFBridgingRelease(settingsRef) : nil;
        if ([proxySettings isKindOfClass:NSDictionary.class]) {
            NSDictionary *s = proxySettings;
            NSNumber *httpEn = s[@"HTTPEnable"];
            NSNumber *httpsEn = s[@"HTTPSEnable"];
            NSNumber *socksEn = s[@"SOCKSEnable"];
            NSNumber *pacEn = s[@"ProxyAutoConfigEnable"];
            if (httpEn.boolValue || httpsEn.boolValue || socksEn.boolValue || pacEn.boolValue) {
                sysProxy = YES;
            }
            if (httpEn.boolValue) {
                NSString *h = s[@"HTTPProxy"];
                NSNumber *p = s[@"HTTPPort"];
                if ([h isKindOfClass:NSString.class] && h.length > 0 && p.intValue > 0) {
                    httpProxy = [NSString stringWithFormat:@"%@:%d", h, p.intValue];
                }
            } else if (httpsEn.boolValue) {
                NSString *h = s[@"HTTPSProxy"];
                NSNumber *p = s[@"HTTPSPort"];
                if ([h isKindOfClass:NSString.class] && h.length > 0 && p.intValue > 0) {
                    httpProxy = [NSString stringWithFormat:@"%@:%d", h, p.intValue];
                }
            } else if (socksEn.boolValue) {
                NSString *h = s[@"SOCKSProxy"];
                NSNumber *p = s[@"SOCKSPort"];
                if ([h isKindOfClass:NSString.class] && h.length > 0 && p.intValue > 0) {
                    httpProxy = [NSString stringWithFormat:@"socks5://%@:%d", h, p.intValue];
                }
            }
        }

        NSString *routeIface = @"";
        NSString *physIface = @"";
        unsigned int physIfIndex = 0;
        BOOL hasTunIface = NO;
        BOOL hasActiveIpv4Tun = NO;
        BOOL hasScopedTun = NO;
        if ([proxySettings isKindOfClass:NSDictionary.class]) {
            NSDictionary *scoped = proxySettings[@"__SCOPED__"];
            if ([scoped isKindOfClass:NSDictionary.class]) {
                for (id key in scoped) {
                    if ([key isKindOfClass:NSString.class]) {
                        NSString *lk = [(NSString *)key lowercaseString];
                        if ([lk hasPrefix:@"utun"] || [lk hasPrefix:@"ppp"] || [lk hasPrefix:@"ipsec"]) {
                            hasScopedTun = YES;
                            break;
                        }
                    }
                }
            }
        }
        NSString *targetIp = (local_ip_utf8 && local_ip_utf8[0] != '\0')
            ? ([NSString stringWithUTF8String:local_ip_utf8] ?: @"")
            : @"";
        struct ifaddrs *ifap = NULL;
        if (getifaddrs(&ifap) == 0 && ifap != NULL) {
            for (struct ifaddrs *ifa = ifap; ifa != NULL; ifa = ifa->ifa_next) {
                if (!ifa->ifa_addr || !ifa->ifa_name) continue;
                NSString *ifName = [NSString stringWithUTF8String:ifa->ifa_name] ?: @"";
                NSString *lowerName = ifName.lowercaseString;
                if ((ifa->ifa_flags & IFF_UP) && (ifa->ifa_flags & IFF_RUNNING)) {
                    if (ifa->ifa_addr->sa_family == AF_INET) {
                        char addrStr[INET_ADDRSTRLEN] = {0};
                        struct sockaddr_in *sin = (struct sockaddr_in *)ifa->ifa_addr;
                        if (inet_ntop(AF_INET, &sin->sin_addr, addrStr, sizeof(addrStr))) {
                            NSString *ipStr = [NSString stringWithUTF8String:addrStr] ?: @"";
                            if (targetIp.length > 0 && [targetIp isEqualToString:ipStr]) {
                                routeIface = ifName;
                            }
                            BOOL isNonLocalIpv4 = ![ipStr hasPrefix:@"127."] && ![ipStr hasPrefix:@"169.254."] && ![ipStr hasPrefix:@"0."];
                            if (isNonLocalIpv4 &&
                                ([lowerName hasPrefix:@"utun"] || [lowerName hasPrefix:@"ppp"] ||
                                 [lowerName hasPrefix:@"ipsec"] || [lowerName hasPrefix:@"tun"] ||
                                 [lowerName hasPrefix:@"tap"])) {
                                hasActiveIpv4Tun = YES;
                            }
                            if (physIface.length == 0 &&
                                ([lowerName hasPrefix:@"en"] || [lowerName hasPrefix:@"pdp_ip"]) &&
                                isNonLocalIpv4 &&
                                ![ipStr hasPrefix:@"198.18."] && ![ipStr hasPrefix:@"198.19."] &&
                                ![ipStr hasPrefix:@"172.19."]) {
                                physIface = ifName;
                                physIfIndex = if_nametoindex(ifa->ifa_name);
                            }
                        }
                    }
                }
            }
            freeifaddrs(ifap);
        }
        NSString *lowerIface = routeIface.lowercaseString;
        if (hasActiveIpv4Tun ||
            hasScopedTun ||
            [lowerIface hasPrefix:@"utun"] ||
            [lowerIface hasPrefix:@"ppp"] ||
            [lowerIface hasPrefix:@"ipsec"] ||
            [targetIp hasPrefix:@"198.18."] ||
            [targetIp hasPrefix:@"198.19."] ||
            [targetIp hasPrefix:@"172.19."]) {
            hasTunIface = YES;
        }

        NSDictionary *out = @{
            @"sysProxy": @(sysProxy),
            @"httpProxy": httpProxy,
            @"routeIface": routeIface,
            @"physIface": physIface,
            @"physIfIndex": @(physIfIndex),
            @"hasTunIface": @(hasTunIface),
            @"dnsConfiguration": @"",
            @"networkIdentity": routeIface,
        };
        NSData *jsonData = [NSJSONSerialization dataWithJSONObject:out options:0 error:nil];
        if (jsonData.length > 0) {
            size_t copyLen = MIN(jsonData.length, buf_len - 1);
            memcpy(buf, jsonData.bytes, copyLen);
            buf[copyLen] = '\0';
        }
    }
}

