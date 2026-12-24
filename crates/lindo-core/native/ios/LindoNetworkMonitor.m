// @contract
// Owned state:    gEventReplyAtomic, gNetPathMonitor, gLastNetPathSignature
// Inputs/Events:  sendReply, installNetworkAndLifecycleMonitorsOnce, UA/SPKI/PNG helpers
// Forbidden:      blocking main thread during NWPathMonitor callbacks
// Log tag:        [ios.network_monitor]
// Targeted test:  cargo check --manifest-path crates/lindo-core/Cargo.toml --locked --target aarch64-apple-ios-sim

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

