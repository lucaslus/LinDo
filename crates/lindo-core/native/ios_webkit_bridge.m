#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <WebKit/WebKit.h>
#import <Security/Security.h>
#import <Network/Network.h>
#import <CFNetwork/CFNetwork.h>
#import <objc/runtime.h>
#include <ifaddrs.h>
#include <arpa/inet.h>
#include <net/if.h>
#include <stdatomic.h>
#include <string.h>

extern int lindo_ech_verify_leaf_der(const uint8_t *der_ptr, size_t der_len, const char *host_utf8);

static uint16_t gWebKitEchProxyPort = 0;

static NSURLCredential *lindoLocalGatewayCredential(NSURLAuthenticationChallenge *challenge) {
    if (gWebKitEchProxyPort == 0 || challenge.previousFailureCount != 0 ||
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
    if (@available(iOS 15.0, *)) {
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
    completionHandler(
        credential ? NSURLSessionAuthChallengeUseCredential : NSURLSessionAuthChallengePerformDefaultHandling,
        credential
    );
}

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
            if (port > 0 && gWebKitEchProxyPort == port && store.proxyConfigurations.count == 1) {
                return;
            }
            if (port == 0 && gWebKitEchProxyPort == 0 && store.proxyConfigurations.count == 0) {
                return;
            }
            gWebKitEchProxyPort = 0;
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
                    gWebKitEchProxyPort = port;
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

typedef void (*LindoBridgeReply)(long long request, const char *json);
static _Atomic(LindoBridgeReply) gEventReplyAtomic = NULL;
#define gEventReply atomic_load_explicit(&gEventReplyAtomic, memory_order_acquire)

static void sendReply(LindoBridgeReply callback, long long request, id value, NSString *error) {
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

static void installNetworkAndLifecycleMonitorsOnce(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        nw_path_monitor_t monitor = nw_path_monitor_create();
        if (monitor) {
            gNetPathMonitor = monitor;
            dispatch_queue_t q = dispatch_queue_create("do.linux.lindo.ios.netpath", DISPATCH_QUEUE_SERIAL);
            nw_path_monitor_set_update_handler(monitor, ^(nw_path_t path) {
                nw_path_status_t st = nw_path_get_status(path);
                if (st != nw_path_status_satisfied) return;
                BOOL wifi = nw_path_uses_interface_type(path, nw_interface_type_wifi);
                BOOL wired = nw_path_uses_interface_type(path, nw_interface_type_wired);
                BOOL cell = nw_path_uses_interface_type(path, nw_interface_type_cellular);
                BOOL other = nw_path_uses_interface_type(path, nw_interface_type_other);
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
        }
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

static NSString *lindoSafariAppNameForUserAgent(void) {
    static NSString *cached = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *sysVer = UIDevice.currentDevice.systemVersion ?: @"17.0";
        NSArray<NSString *> *parts = [sysVer componentsSeparatedByString:@"."];
        NSString *shortVer = parts.count >= 2
            ? [NSString stringWithFormat:@"%@.%@", parts[0], parts[1]]
            : sysVer;
        cached = [NSString stringWithFormat:@"Version/%@ Mobile/15E148 Safari/604.1", shortVer];
    });
    return cached;
}

static NSString *lindoFullMobileSafariUserAgent(void) {
    static NSString *cached = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *sysVer = [UIDevice.currentDevice.systemVersion stringByReplacingOccurrencesOfString:@"." withString:@"_"] ?: @"17_0";
        BOOL isPad = (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad);
        NSString *devToken = isPad
            ? [NSString stringWithFormat:@"iPad; CPU OS %@ like Mac OS X", sysVer]
            : [NSString stringWithFormat:@"iPhone; CPU iPhone OS %@ like Mac OS X", sysVer];
        cached = [NSString stringWithFormat:@"Mozilla/5.0 (%@) AppleWebKit/605.1.15 (KHTML, like Gecko) %@",
                  devToken, lindoSafariAppNameForUserAgent()];
    });
    return cached;
}

static UIWindow *lindoActiveForegroundWindow(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        UIWindowScene *ws = (UIWindowScene *)scene;
        if (ws.activationState == UISceneActivationStateForegroundActive ||
            ws.activationState == UISceneActivationStateForegroundInactive) {
            for (UIWindow *w in ws.windows) {
                if (w.isKeyWindow) return w;
            }
            for (UIWindow *w in ws.windows) {
                if (!w.isHidden && w.windowLevel == UIWindowLevelNormal) return w;
            }
        }
    }
    return nil;
}

static UIViewController *lindoTopMostViewController(UIViewController *exclude) {
    UIWindow *win = lindoActiveForegroundWindow();
    UIViewController *top = win.rootViewController;
    while (top.presentedViewController && top.presentedViewController != exclude) {
        top = top.presentedViewController;
    }
    return top;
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

static NSData *lindoConvertImageDataToPng(NSData *rawData) {
    if (!rawData.length) return nil;
    @autoreleasepool {
        UIImage *img = [UIImage imageWithData:rawData];
        if (!img) return nil;
        return UIImagePNGRepresentation(img);
    }
}

@class LindoIosBridgeHost;

@interface LindoIosCfScriptHandler : NSObject <WKScriptMessageHandler>
@property (weak) LindoIosBridgeHost *host;
@end

@interface LindoIosSheetController : UIViewController
@property (copy) dispatch_block_t onDismissedByUser;
@property (copy) dispatch_block_t onDismissAnimationFinished;
@property BOOL programmaticDismissInFlight;
@end

@implementation LindoIosSheetController
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed) {
        BOOL programmatic = self.programmaticDismissInFlight;
        self.programmaticDismissInFlight = NO;
        if (!programmatic && self.onDismissedByUser) {
            self.onDismissedByUser();
        }
        if (self.onDismissAnimationFinished) {
            self.onDismissAnimationFinished();
        }
    }
}
@end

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
- (void)show:(BOOL)dark loginMode:(BOOL)loginMode;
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

static LindoIosBridgeHost *gHost = nil;
static LindoIosBrowseHost *gBrowser = nil;

__attribute__((visibility("default"))) void lindo_bridge_enable_high_refresh(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        installNetworkAndLifecycleMonitorsOnce();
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
        if ([dom.lowercaseString isEqualToString:@"linux.do"] && [authNames containsObject:c.name]) {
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
    atomic_store_explicit(&gEventReplyAtomic, callback, memory_order_release);
}

__attribute__((visibility("default"))) const char *lindo_network_build_id(void) {
    static const char *buildId = NULL;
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

static void clearForumClearance(WKWebsiteDataStore *data, dispatch_block_t done) {
    deleteBridgeCookies(data, ^BOOL(NSHTTPCookie *cookie) {
        NSString *domain = cookie.domain.lowercaseString;
        return [cookie.name isEqualToString:@"cf_clearance"] &&
            ([domain isEqualToString:@"linux.do"] || [domain isEqualToString:@".linux.do"]);
    }, done);
}

static void clearAccountSubdomains(WKWebsiteDataStore *data, dispatch_block_t done) {
    deleteBridgeCookies(data, ^BOOL(NSHTTPCookie *cookie) {
        return isEcosystemSubdomain(cookie.domain);
    }, done);
}

__attribute__((visibility("default"))) void lindo_bridge_command(long long request, const char *raw, LindoBridgeReply callback) {
    NSString *input = raw ? [NSString stringWithUTF8String:raw] : @"{}";
    if (!input) {
        sendReply(callback, request, nil, @"Invalid UTF-8 command payload");
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        NSData *inputData = [input dataUsingEncoding:NSUTF8StringEncoding];
        id parsedObj = inputData ? [NSJSONSerialization JSONObjectWithData:inputData options:0 error:nil] : nil;
        if (![parsedObj isKindOfClass:NSDictionary.class]) {
            sendReply(callback, request, nil, @"Invalid command JSON object");
            return;
        }
        NSDictionary *c = (NSDictionary *)parsedObj;
        NSString *method = [c[@"method"] isKindOfClass:NSString.class] ? c[@"method"] : @"";
        NSDictionary *p = [c[@"params"] isKindOfClass:NSDictionary.class] ? c[@"params"] : @{};
        if ([method isEqualToString:@"rsaGenerate"]) {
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
            CFErrorRef privErr = NULL;
            NSData *privData = (__bridge_transfer NSData *)SecKeyCopyExternalRepresentation(privKey, &privErr);
            CFErrorRef pubErr = NULL;
            NSData *pubPkcs1 = pubKey ? (__bridge_transfer NSData *)SecKeyCopyExternalRepresentation(pubKey, &pubErr) : nil;
            if (pubKey) CFRelease(pubKey);
            CFRelease(privKey);
            if (privErr) CFRelease(privErr);
            if (pubErr) CFRelease(pubErr);
            if (!privData || !pubPkcs1) {
                sendReply(callback, request, nil, @"RSA key export failed");
                return;
            }
            NSData *spki = wrapPkcs1PublicKeyInSpki(pubPkcs1);
            NSString *b64Pub = [spki base64EncodedStringWithOptions:NSDataBase64Encoding64CharacterLineLength | NSDataBase64EncodingEndLineWithLineFeed];
            NSString *pem = [NSString stringWithFormat:@"-----BEGIN PUBLIC KEY-----\n%@\n-----END PUBLIC KEY-----", b64Pub];
            NSString *privB64 = [privData base64EncodedStringWithOptions:0];
            sendReply(callback, request, @{@"publicPem": pem, @"privateBase64": privB64}, nil);
            return;
        }
        if ([method isEqualToString:@"rsaDecrypt"]) {
            NSString *privB64 = [p[@"privateBase64"] isKindOfClass:NSString.class] ? p[@"privateBase64"] : @"";
            NSString *cipherB64 = [p[@"cipherBase64"] isKindOfClass:NSString.class] ? p[@"cipherBase64"] : @"";
            NSData *privData = [[NSData alloc] initWithBase64EncodedString:privB64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
            NSData *cipherData = [[NSData alloc] initWithBase64EncodedString:cipherB64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
            if (!privData.length || !cipherData.length) {
                sendReply(callback, request, nil, @"Invalid RSA base64 input");
                return;
            }
            NSDictionary *attrs = @{
                (id)kSecAttrKeyType: (id)kSecAttrKeyTypeRSA,
                (id)kSecAttrKeyClass: (id)kSecAttrKeyClassPrivate
            };
            CFErrorRef err = NULL;
            SecKeyRef privKey = SecKeyCreateWithData((__bridge CFDataRef)privData, (__bridge CFDictionaryRef)attrs, &err);
            if (!privKey) {
                NSString *msg = err ? [(__bridge NSError *)err localizedDescription] : @"Invalid RSA private key";
                if (err) CFRelease(err);
                sendReply(callback, request, nil, msg);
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
            return;
        }
        if (!gHost) gHost = [LindoIosBridgeHost new];
        WKWebsiteDataStore *dataStore = gHost.web.configuration.websiteDataStore;
        WKHTTPCookieStore *store = dataStore.httpCookieStore;

        if ([method isEqualToString:@"init"]) {
            gHost.cancelled = NO;
            purgeSharedStorageAuthCookies(NO);
            installNetworkAndLifecycleMonitorsOnce();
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
            BOOL valid = [url.scheme isEqualToString:@"https"] && isForumHost(url.host);
            if (!valid) {
                sendReply(callback, request, nil, @"Invalid browser URL");
                return;
            }
            if (!gBrowser) gBrowser = [LindoIosBrowseHost new];
            [gBrowser openUrl:url dark:[p[@"dark"] boolValue] compact:[p[@"compact"] boolValue]];
            sendReply(callback, request, @{}, nil);
        } else if ([method isEqualToString:@"show"]) {
            gHost.showingForumConnection = [p[@"forumConnection"] boolValue];
            BOOL presented = [gHost show:[p[@"dark"] boolValue] loginMode:[p[@"login"] boolValue]];
            if (presented) {
                sendReply(callback, request, @{}, nil);
            } else {
                sendReply(callback, request, nil, @"No active iOS view controller to present verification sheet");
            }
        } else if ([method isEqualToString:@"hide"]) {
            [gHost hide];
            sendReply(callback, request, @{}, nil);
        } else if ([method isEqualToString:@"parkHiddenFrame"]) {
            [gHost parkHiddenFrame];
            sendReply(callback, request, @{}, nil);
        } else if ([method isEqualToString:@"setRescueButton"]) {
            gHost.rescueBtnVisible = [p[@"visible"] boolValue];
            [gHost applyVisualTheme];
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
                @"bridgeUa": lindoFullMobileSafariUserAgent(),
                @"error": gHost.navigationError ?: @""
            }, nil);
        } else if ([method isEqualToString:@"setDockBadge"]) {
            NSString *label = [p[@"label"] isKindOfClass:NSString.class] ? p[@"label"] : @"";
            NSInteger badgeNum = label.length > 0 ? ([label hasPrefix:@"99"] ? 99 : label.integerValue) : 0;
            #pragma clang diagnostic push
            #pragma clang diagnostic ignored "-Wdeprecated-declarations"
            UIApplication.sharedApplication.applicationIconBadgeNumber = MAX(0, badgeNum);
            #pragma clang diagnostic pop
            sendReply(callback, request, @{}, nil);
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
            gHost.observedMainFrameChallenge = NO;
            gHost.subframeAllowed = 0;
            gHost.subframeBlocked = 0;
            gHost.processTerminated = NO;
            gHost.challengeOriginReached = NO;
            gHost.challengeInteractiveRequired = NO;
            gHost.forceStatusMask = NO;
            gHost.documentPending = NO;
            gHost.lastMainFrameHttpStatus = 0;
            gHost.lastMainFrameWasCfChallenge = NO;
            gHost.lastMainFrameOriginCommitted = NO;
            gHost.postChallengeNavs = 0;
            gHost.mainFrameChallengeCount = 0;
            gHost.lastPostChallengeNavAt = 0.0;
            gHost.userReloading = [url.path hasPrefix:@"/challenge"];
            if ([url.path hasPrefix:@"/login"] || [url.path hasPrefix:@"/session/otp/"]) {
                gHost.loginModeState = YES;
            } else if ([url.path hasPrefix:@"/challenge"]) {
                gHost.loginModeState = NO;
            }
            if (!gHost.sheetVisible) {
                if ([url.absoluteString isEqualToString:@"about:blank"]) {
                    [gHost parkHiddenFrame];
                } else {
                    [gHost attachHiddenWebViewAtSize:CGSizeMake(390, 720)];
                }
            }
            lindoRunWhenWebKitProxyReady(^{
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
            NSMutableSet<NSString *> *targetNames = [NSMutableSet new];
            NSMutableArray<NSHTTPCookie *> *canonicalCookies = [NSMutableArray new];
            for (NSDictionary *item in incoming) {
                NSString *name = item[@"name"];
                NSString *val = item[@"value"];
                if (![name isEqual:@"_t"] && ![name isEqual:@"_forum_session"]) continue;
                if (![val isKindOfClass:NSString.class] || !val.length) continue;
                BOOL persistent = [name isEqualToString:@"_t"];
                NSHTTPCookie *cookie = makeHostOnlyForumCookie(name, val, persistent);
                if (cookie) {
                    [targetNames addObject:name];
                    [canonicalCookies addObject:cookie];
                }
            }
            if (!canonicalCookies.count) {
                sendReply(callback, request, @{}, nil);
                return;
            }
            dispatch_group_t setGroup = dispatch_group_create();
            for (NSHTTPCookie *cookie in canonicalCookies) {
                dispatch_group_enter(setGroup);
                [store setCookie:cookie completionHandler:^{ dispatch_group_leave(setGroup); }];
            }
            dispatch_group_notify(setGroup, dispatch_get_main_queue(), ^{
                readBridgeCookies(dataStore, ^(NSArray<NSHTTPCookie *> *existing) {
                    dispatch_group_t delGroup = dispatch_group_create();
                    for (NSHTTPCookie *c in existing) {
                        NSString *dom = [c.domain hasPrefix:@"."] ? [c.domain substringFromIndex:1] : c.domain;
                        BOOL isNonCanonical = [c.domain hasPrefix:@"."] || ![c.path isEqualToString:@"/"];
                        if ([dom.lowercaseString isEqualToString:@"linux.do"] && [targetNames containsObject:c.name] && isNonCanonical) {
                            dispatch_group_enter(delGroup);
                            [store deleteCookie:c completionHandler:^{ dispatch_group_leave(delGroup); }];
                        }
                    }
                    dispatch_group_notify(delGroup, dispatch_get_main_queue(), ^{
                        purgeSharedStorageAuthCookies(NO);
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
                    if (bestHostOnly) winnerT = bestHostOnly.value;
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
            clearForumClearance(dataStore, ^{ sendReply(callback, request, @{}, nil); });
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
        } else if ([method isEqualToString:@"readClipboardMedia"]) {
            UIPasteboard *pb = [UIPasteboard generalPasteboard];
            NSMutableArray<NSDictionary *> *items = [NSMutableArray array];
            NSString *source = @"none";
            if (![p[@"onlyFileUrls"] boolValue] && pb.hasImages && pb.image) {
                NSData *png = UIImagePNGRepresentation(pb.image);
                if (png.length > 0 && png.length <= 20 * 1024 * 1024) {
                    source = @"image";
                    [items addObject:@{
                        @"filename": @"clipboard.png",
                        @"mime": @"image/png",
                        @"dataBase64": [png base64EncodedStringWithOptions:0]
                    }];
                }
            }
            sendReply(callback, request, @{@"source": source, @"items": items}, nil);
        } else if ([method isEqualToString:@"convertLocalImageToPng"]) {
            NSString *path = [p[@"path"] isKindOfClass:NSString.class] ? p[@"path"] : @"";
            NSData *rawData = path.length > 0 ? [NSData dataWithContentsOfFile:path] : nil;
            NSData *png = rawData ? lindoConvertImageDataToPng(rawData) : nil;
            if (png.length > 0) {
                sendReply(callback, request, @{@"dataBase64": [png base64EncodedStringWithOptions:0]}, nil);
            } else {
                sendReply(callback, request, @{}, nil);
            }
        } else {
            sendReply(callback, request, nil, [NSString stringWithFormat:@"Unknown iOS WebKit bridge method: %@", method]);
        }
    });
}
