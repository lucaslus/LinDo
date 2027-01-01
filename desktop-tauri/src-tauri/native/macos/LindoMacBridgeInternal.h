// @contract
// Owned state:    none (shared imports and internal declarations for macos/*.m)
// Inputs/Events:  imported by macos_webkit_bridge.m umbrella translation unit
// Forbidden:      business policy duplication outside Rust core
// Log tag:        [macos.webkit_bridge]
// Targeted test:  cargo check --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked --tests

#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#import <Security/Security.h>
#import <Network/Network.h>
#import <CFNetwork/CFNetwork.h>
#import <SystemConfiguration/SystemConfiguration.h>
#import <UserNotifications/UserNotifications.h>
#import <objc/runtime.h>
#include <ifaddrs.h>
#include <arpa/inet.h>
#include <net/if.h>
#include <mach/mach.h>
#include <stdatomic.h>
#include <sys/resource.h>

extern int lindo_macos_process_memory(
    uint64_t *rss_bytes,
    uint64_t *peak_rss_bytes,
    uint64_t *footprint_bytes
);
extern int lindo_macos_process_cpu_ms(
    uint64_t *user_ms,
    uint64_t *sys_ms
);
extern int lindo_ech_verify_leaf_der(const uint8_t *der_ptr, size_t der_len, const char *host_utf8);

static inline WKProcessPool * _Nonnull lindoSharedForumProcessPool(void) {
    static WKProcessPool *pool = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        pool = [WKProcessPool new];
    });
    return pool;
}

