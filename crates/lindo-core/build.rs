fn main() {
    let target_os = std::env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    if target_os == "macos" {
        let macos_bridge = "../../desktop-tauri/src-tauri/native/macos_webkit_bridge.m";
        println!("cargo:rerun-if-changed={macos_bridge}");
        for part in [
            "LindoMacBridgeInternal.h",
            "LindoMacProxyAndNetwork.m",
            "LindoMacVerifyOverlay.m",
            "LindoMacNavigationDelegate.m",
            "LindoMacBridge.m",
        ] {
            println!("cargo:rerun-if-changed=../../desktop-tauri/src-tauri/native/macos/{part}");
        }
        cc::Build::new()
            .file(macos_bridge)
            .flag("-fobjc-arc")
            .flag("-Wno-deprecated-declarations")
            .compile("lindo_macos_webkit_bridge");
        println!("cargo:rustc-link-lib=framework=Cocoa");
        println!("cargo:rustc-link-lib=framework=WebKit");
        println!("cargo:rustc-link-lib=framework=Security");
        println!("cargo:rustc-link-lib=framework=Network");
        println!("cargo:rustc-link-lib=framework=CFNetwork");
        println!("cargo:rustc-link-lib=framework=SystemConfiguration");
    } else if target_os == "ios" {
        let ios_bridge = "native/ios_webkit_bridge.m";
        println!("cargo:rerun-if-changed={ios_bridge}");
        for part in [
            "LindoIosBridgeInternal.h",
            "LindoWebKitAuthAndCert.m",
            "LindoWebKitProxyBarrier.m",
            "LindoNetworkMonitor.m",
            "LindoIosSheetController.m",
            "LindoIosBridgeHost.m",
            "LindoIosCookieAndDispatch.m",
        ] {
            println!("cargo:rerun-if-changed=native/ios/{part}");
        }
        println!("cargo:rerun-if-changed=include/lindo_core.h");
        let target = std::env::var("TARGET").unwrap_or_default();
        let mut build = cc::Build::new();
        build
            .file(ios_bridge)
            .flag("-fobjc-arc")
            .flag("-Wno-deprecated-declarations");
        if target.contains("sim") || target.starts_with("x86_64-apple-ios") {
            build.flag("-mios-simulator-version-min=15.0");
        } else {
            build.flag("-miphoneos-version-min=15.0");
        }
        build.compile("lindo_ios_webkit_bridge");
        println!("cargo:rustc-link-lib=framework=Foundation");
        println!("cargo:rustc-link-lib=framework=UIKit");
        println!("cargo:rustc-link-lib=framework=CoreGraphics");
        println!("cargo:rustc-link-lib=framework=WebKit");
        println!("cargo:rustc-link-lib=framework=Security");
        println!("cargo:rustc-link-lib=framework=Network");
        println!("cargo:rustc-link-lib=framework=CFNetwork");
    }
}
