fn main() {
    let target_os = std::env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    let target_env = std::env::var("CARGO_CFG_TARGET_ENV").unwrap_or_default();
    // Note: `native/macos_webkit_bridge.m` is compiled and linked by `crates/lindo-core/build.rs`
    // on macOS so both `lindo_core` and `lindo_desktop_lib` share a single Objective-C bridge object.
    if target_os == "windows" && target_env == "msvc" {
        // tauri-build 2.7.x links its generated resource (containing the Common Controls v6
        // application manifest) only into `[[bin]]` targets, so `cargo test --lib` crashes on
        // Windows startup with `0xc0000139 (STATUS_ENTRYPOINT_NOT_FOUND)` whenever library code
        // links `wry` / `tauri::WebviewWindow` (`TaskDialogIndirect` / `comctl32.dll` v6).
        // Mirror Tauri's own `new_without_app_manifest()` + MSVC `/MANIFEST:EMBED` setup so both
        // app executables and library unit test binaries embed the exact Common Controls v6
        // manifest without duplicate `RT_MANIFEST` linker conflicts.
        let out_dir = std::path::PathBuf::from(
            std::env::var_os("OUT_DIR").expect("OUT_DIR missing in build script"),
        );
        let manifest_path = out_dir.join("lindo-windows-app.manifest");
        let manifest_xml = r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <dependency>
    <dependentAssembly>
      <assemblyIdentity
        type="win32"
        name="Microsoft.Windows.Common-Controls"
        version="6.0.0.0"
        processorArchitecture="*"
        publicKeyToken="6595b64144ccf1df"
        language="*"
      />
    </dependentAssembly>
  </dependency>
</assembly>
"#;
        std::fs::write(&manifest_path, manifest_xml)
            .expect("failed to write Windows Common Controls v6 manifest");
        let attrs = tauri_build::Attributes::new()
            .windows_attributes(tauri_build::WindowsAttributes::new_without_app_manifest());
        tauri_build::try_build(attrs).expect("failed to run tauri-build");
        println!("cargo:rustc-link-arg=/MANIFEST:EMBED");
        println!(
            "cargo:rustc-link-arg=/MANIFESTINPUT:{}",
            manifest_path.display()
        );
        return;
    }
    tauri_build::build()
}
