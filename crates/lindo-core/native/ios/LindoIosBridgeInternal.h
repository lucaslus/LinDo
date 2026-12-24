// @contract
// Owned state:    none (shared imports and internal declarations for ios/*.m)
// Inputs/Events:  imported by ios_webkit_bridge.m umbrella translation unit
// Forbidden:      business policy duplication outside Rust core
// Log tag:        [ios.webkit_bridge]
// Targeted test:  cargo check --manifest-path crates/lindo-core/Cargo.toml --locked --target aarch64-apple-ios-sim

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

