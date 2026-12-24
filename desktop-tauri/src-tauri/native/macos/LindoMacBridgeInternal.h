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
#import <objc/runtime.h>
#include <ifaddrs.h>
#include <arpa/inet.h>
#include <net/if.h>
#include <mach/mach.h>
#include <sys/resource.h>

__attribute__((visibility("default"))) int lindo_macos_process_memory(
    uint64_t *rss_bytes,
    uint64_t *peak_rss_bytes,
    uint64_t *footprint_bytes
) {
    if (rss_bytes) *rss_bytes = 0;
    if (peak_rss_bytes) *peak_rss_bytes = 0;
    if (footprint_bytes) *footprint_bytes = 0;

    mach_task_basic_info_data_t basic_info;
    mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
    kern_return_t kr = task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&basic_info, &count);
    if (kr == KERN_SUCCESS) {
        if (rss_bytes) *rss_bytes = (uint64_t)basic_info.resident_size;
        if (peak_rss_bytes) *peak_rss_bytes = (uint64_t)basic_info.resident_size_max;
    }

    struct rusage ru;
    if (getrusage(RUSAGE_SELF, &ru) == 0 && ru.ru_maxrss > 0) {
        uint64_t ru_peak = (uint64_t)ru.ru_maxrss;
        if (peak_rss_bytes && ru_peak > *peak_rss_bytes) {
            *peak_rss_bytes = ru_peak;
        }
    }

    task_vm_info_data_t vm_info;
    mach_msg_type_number_t vm_count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&vm_info, &vm_count) == KERN_SUCCESS) {
        if (footprint_bytes) *footprint_bytes = (uint64_t)vm_info.phys_footprint;
    }

    return (kr == KERN_SUCCESS) ? 0 : -1;
}

__attribute__((visibility("default"))) int lindo_macos_process_cpu_ms(
    uint64_t *user_ms,
    uint64_t *sys_ms
) {
    if (user_ms) *user_ms = 0;
    if (sys_ms) *sys_ms = 0;
    struct rusage ru;
    if (getrusage(RUSAGE_SELF, &ru) != 0) return -1;
    if (user_ms) {
        *user_ms = (uint64_t)ru.ru_utime.tv_sec * 1000ULL + (uint64_t)(ru.ru_utime.tv_usec / 1000);
    }
    if (sys_ms) {
        *sys_ms = (uint64_t)ru.ru_stime.tv_sec * 1000ULL + (uint64_t)(ru.ru_stime.tv_usec / 1000);
    }
    return 0;
}

extern int lindo_ech_verify_leaf_der(const uint8_t *der_ptr, size_t der_len, const char *host_utf8);

