// @contract
// Owned state:    gHost, gBrowser
// Inputs/Events:  cookie store operations and exported lindo_bridge_* C-ABI entry points
// Forbidden:      bypassing main-thread WebKit dispatch requirements
// Log tag:        [ios.cookie_dispatch]
// Targeted test:  cargo check --manifest-path crates/lindo-core/Cargo.toml --locked --target aarch64-apple-ios-sim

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
