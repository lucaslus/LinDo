// @contract
// Owned state:    gWebKitEchProxyPort
// Inputs/Events:  lindoLocalGatewayCredential, lindoHandleWebKitAuthChallenge
// Forbidden:      trusting non-loopback or non-MITM leaf certificates
// Log tag:        [ios.webkit_auth]
// Targeted test:  cargo check --manifest-path crates/lindo-core/Cargo.toml --locked --target aarch64-apple-ios-sim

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

