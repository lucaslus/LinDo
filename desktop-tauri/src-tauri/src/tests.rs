    use super::*;

    #[test]
    fn dock_combines_chat_without_persisting_it_as_a_forum_notification() {
        let mut st: PersistedState = serde_json::from_value(serde_json::json!({
            "currentUser": {"userId":42,"username":"reader","displayName":"","avatarTemplate":""},
            "unreadNotifications": 3
        })).unwrap();
        st.chat_badge = Some((42, 5));
        assert_eq!(message_badge(&st), 8);
        assert_eq!(BootstrapState::from(&st).unread_notifications, 3);
        let disk = serde_json::to_value(&st).unwrap();
        assert!(disk.get("chatBadge").is_none());
        assert_eq!(message_badge(&serde_json::from_value(disk).unwrap()), 3);
        st.unread_notifications = 0;
        assert_eq!(message_badge(&st), 5);
        st.current_user.as_mut().unwrap().user_id = 43;
        assert_eq!(message_badge(&st), 0);
    }

    #[test]
    fn bootstrap_uses_display_fields_and_keeps_other_accounts_private() {
        let profile = serde_json::json!({"userId":1,"username":"test","displayName":"Test","avatarTemplate":""});
        let state: PersistedState = serde_json::from_value(serde_json::json!({
            "currentUser": profile, "clientId":"private", "rawCookies":"private",
            "readFloors":{"current":2}, "drafts":{},
            "pinnedTopics":[{"topicId":3328943,"title":"Lindo 官方主贴","pinnedAt":100}],
            "savedAccounts":[{"profile":profile,"cookies":"private","readFloors":{"other":4},"pinnedTopics":[{"topicId":99,"title":"private pin","pinnedAt":1}],"needsLogin":true}]
        })).unwrap();
        let ui = serde_json::to_value(BootstrapState::from(&state)).unwrap();
        assert_eq!(ui["readFloors"]["current"], 2);
        assert_eq!(ui["pinnedTopics"][0]["topicId"], 3328943);
        assert_eq!(ui["savedAccounts"][0], serde_json::json!({"profile":ui["currentUser"],"needsLogin":true}));
        assert!(!ui.to_string().contains("private"));
        assert!(ui.get("rawCookies").is_none());
        assert!(ui.get("clientId").is_none());
    }

    #[test]
    fn install_binds_version_platform_and_digest_to_the_same_release_asset() {
        let name = "Lindo-2.0.0-macos-arm64.zip";
        let url = format!("{GITHUB_RELEASES_PAGE}/download/v2.0.0/{name}");
        let digest = "a".repeat(64);
        let mut release = serde_json::json!({"tag_name":"v2.0.0","assets":[{
            "name":name,"browser_download_url":url,"digest":format!("sha256:{digest}")
        }]});
        let manifest = serde_json::json!({"desktop":{"version":"2.0.1","arm64ZipSha256":"b".repeat(64),
            "arm64ZipUrl":"https://example.test/package.zip"}});
        let parse = |rel: &serde_json::Value, arch| parse_github_release_for_desktop(rel, Some(&manifest), "1.1.28", "macos", arch);
        let info = parse(&release, "arm64");
        assert_eq!(install_asset(&info, "2.0.0").unwrap(), (url.as_str(), digest.as_str()));
        assert!(install_asset(&info, "2.0.1").is_err());
        assert!(install_asset(&parse(&release, "x64"), "2.0.0").is_err());
        release["assets"][0]["browser_download_url"] = serde_json::json!(url.replace("/v2.0.0/", "/v1.0.0/"));
        assert!(install_asset(&parse(&release, "arm64"), "2.0.0").is_err());
    }

    #[test]
    fn parses_standard_github_release_assets_and_digest_across_macos_and_windows() {
        let rel = serde_json::json!({
            "tag_name": "v1.0.39",
            "published_at": "2026-11-17T14:35:00Z",
            "body": "## 更新说明\n- 楼层未读黄点平滑淡出\n- 纯 GitHub Release 三端自动升级",
            "assets": [
                {
                    "name": "Lindo-1.0.39-macos-arm64.zip",
                    "digest": "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.0.39/Lindo-1.0.39-macos-arm64.zip"
                },
                {
                    "name": "Lindo-1.0.39-macos-x64.zip",
                    "digest": "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.0.39/Lindo-1.0.39-macos-x64.zip"
                },
                {
                    "name": "Lindo-1.0.39-windows-x64-setup.exe",
                    "digest": "sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.0.39/Lindo-1.0.39-windows-x64-setup.exe"
                },
                {
                    "name": "Lindo-1.0.39-windows-x64.msi",
                    "digest": "sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.0.39/Lindo-1.0.39-windows-x64.msi"
                }
            ]
        });

        let arm = parse_github_release_for_desktop(&rel, None, "1.0.38", "macos", "arm64");
        assert!(arm.has_update);
        assert_eq!(arm.latest_version, "1.0.39");
        assert_eq!(arm.arch, "arm64");
        assert_eq!(
            arm.sha256,
            "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
        );
        assert_eq!(arm.notes.len(), 2);

        let x64 = parse_github_release_for_desktop(&rel, None, "1.0.38", "macos", "x64");
        assert!(x64.has_update);
        assert_eq!(x64.arch, "x64");
        assert!(x64.zip_url.ends_with("Lindo-1.0.39-macos-x64.zip"));
        assert_eq!(
            x64.sha256,
            "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
        );

        let win = parse_github_release_for_desktop(&rel, None, "1.0.38", "windows", "x64");
        assert!(win.has_update);
        assert_eq!(win.arch, "windows-x64");
        assert!(win.zip_url.ends_with("Lindo-1.0.39-windows-x64-setup.exe"));
        assert!(win.dmg_url.ends_with("Lindo-1.0.39-windows-x64-setup.exe"));
        assert_eq!(
            win.sha256,
            "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
        );

        // Linux must never falsely match macOS/Windows assets when a release has no Linux package
        let linux_none = parse_github_release_for_desktop(&rel, None, "1.0.38", "linux", "x64");
        assert!(!linux_none.has_update);
        assert_eq!(linux_none.arch, "linux-x64");
        assert!(linux_none.zip_url.is_empty());

        let rel_with_linux = serde_json::json!({
            "tag_name": "v1.1.5",
            "published_at": "2026-11-25T12:00:00Z",
            "body": "- Linux Arch & AppImage 原生支持",
            "assets": [
                {
                    "name": "Lindo-1.1.5-macos-arm64.zip",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.5/Lindo-1.1.5-macos-arm64.zip"
                },
                {
                    "name": "lindo-1.1.5-1-x86_64.pkg.tar.zst",
                    "digest": "sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.5/lindo-1.1.5-1-x86_64.pkg.tar.zst"
                },
                {
                    "name": "Lindo-1.1.5-linux-amd64.deb",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.5/Lindo-1.1.5-linux-amd64.deb"
                }
            ]
        });
        let linux_pkg = parse_github_release_for_desktop(&rel_with_linux, None, "1.1.4", "linux", "x64");
        assert!(linux_pkg.has_update);
        assert_eq!(linux_pkg.arch, "linux-x64");
        assert!(linux_pkg.zip_url.ends_with("lindo-1.1.5-1-x86_64.pkg.tar.zst"));
        assert!(linux_pkg.dmg_url.ends_with("Lindo-1.1.5-linux-amd64.deb"));
        assert_eq!(
            linux_pkg.sha256,
            "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"
        );

        let rel_ci_linux = serde_json::json!({
            "tag_name": "v1.1.5",
            "published_at": "2026-11-25T12:00:00Z",
            "body": "- Linux Ubuntu/Debian/Fedora/AppImage 多发行版打包",
            "assets": [
                {
                    "name": "Lindo-1.1.5-linux-x86_64.AppImage",
                    "digest": "sha256:1111111111111111111111111111111111111111111111111111111111111111",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.5/Lindo-1.1.5-linux-x86_64.AppImage"
                },
                {
                    "name": "Lindo-1.1.5-linux-amd64.deb",
                    "digest": "sha256:2222222222222222222222222222222222222222222222222222222222222222",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.5/Lindo-1.1.5-linux-amd64.deb"
                },
                {
                    "name": "Lindo-1.1.5-linux-x86_64.rpm",
                    "digest": "sha256:3333333333333333333333333333333333333333333333333333333333333333",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.5/Lindo-1.1.5-linux-x86_64.rpm"
                }
            ]
        });
        let linux_ci = parse_github_release_for_desktop(&rel_ci_linux, None, "1.1.4", "linux", "x64");
        assert!(linux_ci.has_update);
        assert!(linux_ci.zip_url.ends_with("Lindo-1.1.5-linux-x86_64.AppImage"));
        assert!(linux_ci.dmg_url.ends_with("Lindo-1.1.5-linux-amd64.deb"));
        assert_eq!(
            linux_ci.sha256,
            "1111111111111111111111111111111111111111111111111111111111111111"
        );
        let mac_ignores_linux = parse_github_release_for_desktop(&rel_ci_linux, None, "1.1.4", "macos", "x64");
        assert!(!mac_ignores_linux.has_update);
    }

    #[test]
    fn falls_back_to_sha256sums_txt_without_mismatched_dmg_digest() {
        let rel = serde_json::json!({
            "tag_name": "v1.1.1",
            "published_at": "2026-11-24T12:00:00Z",
            "body": "- SHA256SUMS fallback verification",
            "assets": [
                {
                    "name": "Lindo-1.1.1-macos-arm64.zip",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.1/Lindo-1.1.1-macos-arm64.zip"
                },
                {
                    "name": "Lindo-1.1.1-macos-arm64.dmg",
                    "digest": "sha256:9999999999999999999999999999999999999999999999999999999999999999",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.1/Lindo-1.1.1-macos-arm64.dmg"
                },
                {
                    "name": "Lindo-1.1.1-windows-x64-setup.exe",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.1/Lindo-1.1.1-windows-x64-setup.exe"
                }
            ]
        });
        let sums = "\
            ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789  Lindo-1.1.1-macos-arm64.zip\n\
            1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef  *Lindo-1.1.1-windows-x64-setup.exe\n\
        ";

        // Without SHA256SUMS, zip_url must NOT inherit dmg's unrelated digest
        let arm_no_sums = parse_github_release_for_desktop(&rel, None, "1.1.0", "macos", "arm64");
        assert!(arm_no_sums.has_update);
        assert_eq!(arm_no_sums.sha256, "");

        let arm_with_sums = parse_github_release_for_desktop_with_sums(
            &rel,
            None,
            Some(sums),
            "1.1.0",
            "macos",
            "arm64",
        );
        assert_eq!(
            arm_with_sums.sha256,
            "abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789"
        );

        let win_with_sums = parse_github_release_for_desktop_with_sums(
            &rel,
            None,
            Some(sums),
            "1.1.0",
            "windows",
            "x64",
        );
        assert_eq!(
            win_with_sums.sha256,
            "1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef"
        );
    }

    #[test]
    fn sanitizes_github_full_changelog_and_markdown_syntax_from_release_notes() {
        let raw = "\
            ## What's Changed\n\
            * **极简更新弹窗**：移除多余装饰与链接 by @lucaslus in https://github.com/lucaslus/LinDo/pull/12\n\
            - chore(release): bump v1.1.1\n\
            **Full Changelog**: https://github.com/lucaslus/LinDo/commits/v1.1.1\n\
        ";
        let notes = extract_release_notes_from_markdown(raw);
        assert_eq!(notes, vec!["极简更新弹窗：移除多余装饰与链接".to_string()]);
        assert!(extract_release_notes_from_markdown(
            "**Full Changelog**: https://github.com/lucaslus/LinDo/commits/v1.1.0"
        )
        .is_empty());

        let with_os_matrix = "\
            ### 更新内容\n\n\
            - 新增 Linux 原生客户端与多发行版打包\n\
            - 补齐全端相关话题作者头像展示\n\n\
            ![Downloads](https://img.shields.io/github/downloads/lucaslus/LinDo/v1.1.5/total?logo=github)\n\n\
            **按系统选择下载（Download based on your OS）：**\n\n\
            | OS | Download |\n\
            | :--- | :--- |\n\
            | **Android** | [![APK-ARMv8](https://img.shields.io/badge/APK-ARMv8-2ea043)](https://github.com/lucaslus/LinDo/releases/download/v1.1.5/lindo-1.1.5-build105.apk) |\n\n\
            **完整变更记录**: [v1.1.4...v1.1.5](https://github.com/lucaslus/LinDo/compare/v1.1.4...v1.1.5)\n\
        ";
        assert_eq!(
            extract_release_notes_from_markdown(with_os_matrix),
            vec![
                "新增 Linux 原生客户端与多发行版打包".to_string(),
                "补齐全端相关话题作者头像展示".to_string(),
            ]
        );
    }

    #[tokio::test]
    async fn invalid_update_digest_fails_before_opening_url_or_cache() {
        let dest = std::env::temp_dir().join(uuid::Uuid::new_v4().to_string());
        std::fs::write(&dest, b"existing package").unwrap();
        for hash in [String::new(), "x".repeat(64), "0".repeat(63)] {
            let err = stream_download_and_verify_sha256("bad-url", &dest, &hash, |_, _| {}).await.unwrap_err();
            assert!(err.contains("SHA-256"));
            assert_eq!(std::fs::read(&dest).unwrap(), b"existing package");
        }
        std::fs::remove_file(dest).unwrap();
    }

    #[test]
    fn windows_updater_matches_msi_vs_nsis_package_type_and_avoids_duplicate_install() {
        assert_eq!(
            compress_msi_guid(WIX_UPGRADE_CODE).as_deref(),
            Some("13C7E4A98B2659D47B2FC8E143905A02")
        );

        assert_eq!(
            classify_windows_install_kind(
                Some(Path::new(r"C:\Program Files\Lindo\lindo-desktop.exe")),
                false,
                false
            ),
            WindowsInstallKind::Msi
        );
        assert_eq!(
            classify_windows_install_kind(
                Some(Path::new("/Users/me/AppData/Local/Lindo/lindo-desktop.exe")),
                true,
                true
            ),
            WindowsInstallKind::NsisExe
        );
        assert_eq!(
            classify_windows_install_kind(
                Some(Path::new("/CustomDir/Lindo/lindo-desktop.exe")),
                false,
                true
            ),
            WindowsInstallKind::Msi
        );

        let rel = serde_json::json!({
            "tag_name": "v1.2.0",
            "published_at": "2026-12-06T12:00:00Z",
            "body": "- Windows MSI upgrade matching",
            "assets": [
                {
                    "name": "Lindo-1.2.0-windows-x64-setup.exe",
                    "digest": "sha256:1111111111111111111111111111111111111111111111111111111111111111",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.2.0/Lindo-1.2.0-windows-x64-setup.exe"
                },
                {
                    "name": "Lindo-1.2.0-windows-x64.msi",
                    "digest": "sha256:2222222222222222222222222222222222222222222222222222222222222222",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.2.0/Lindo-1.2.0-windows-x64.msi"
                }
            ]
        });

        let msi_info = parse_github_release_for_desktop_with_sums_and_kind(
            &rel,
            None,
            None,
            "1.1.43",
            "windows",
            "x64",
            WindowsInstallKind::Msi,
        );
        assert!(msi_info.has_update);
        assert!(msi_info.zip_url.ends_with("Lindo-1.2.0-windows-x64.msi"));
        assert!(msi_info.dmg_url.ends_with("Lindo-1.2.0-windows-x64.msi"));
        assert_eq!(
            msi_info.sha256,
            "2222222222222222222222222222222222222222222222222222222222222222"
        );

        let nsis_info = parse_github_release_for_desktop_with_sums_and_kind(
            &rel,
            None,
            None,
            "1.1.43",
            "windows",
            "x64",
            WindowsInstallKind::NsisExe,
        );
        assert!(nsis_info.has_update);
        assert!(nsis_info.zip_url.ends_with("Lindo-1.2.0-windows-x64-setup.exe"));
        assert!(nsis_info.dmg_url.ends_with(".exe"));
        assert_eq!(nsis_info.dmg_url, nsis_info.zip_url);
        assert_eq!(
            nsis_info.sha256,
            "1111111111111111111111111111111111111111111111111111111111111111"
        );

        // If a release only provides NSIS `.exe`, an MSI install must NOT install `.exe` side-by-side.
        let exe_only_rel = serde_json::json!({
            "tag_name": "v1.2.0",
            "published_at": "2026-12-06T12:00:00Z",
            "body": "- exe only",
            "assets": [
                {
                    "name": "Lindo-1.2.0-windows-x64-setup.exe",
                    "digest": "sha256:1111111111111111111111111111111111111111111111111111111111111111",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.2.0/Lindo-1.2.0-windows-x64-setup.exe"
                }
            ]
        });
        let msi_missing = parse_github_release_for_desktop_with_sums_and_kind(
            &exe_only_rel,
            None,
            None,
            "1.1.43",
            "windows",
            "x64",
            WindowsInstallKind::Msi,
        );
        assert!(!msi_missing.has_update);
        assert!(msi_missing.zip_url.is_empty());

        // Conversely, if a release only provides `.msi`, an NSIS install must NOT auto-install `.msi` side-by-side.
        let msi_only_rel = serde_json::json!({
            "tag_name": "v1.2.0",
            "published_at": "2026-12-06T12:00:00Z",
            "body": "- msi only",
            "assets": [
                {
                    "name": "Lindo-1.2.0-windows-x64.msi",
                    "digest": "sha256:2222222222222222222222222222222222222222222222222222222222222222",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.2.0/Lindo-1.2.0-windows-x64.msi"
                }
            ]
        });
        let nsis_missing = parse_github_release_for_desktop_with_sums_and_kind(
            &msi_only_rel,
            None,
            None,
            "1.1.43",
            "windows",
            "x64",
            WindowsInstallKind::NsisExe,
        );
        assert!(!nsis_missing.has_update);
        assert!(nsis_missing.zip_url.is_empty());
        assert_eq!(nsis_missing.dmg_url, GITHUB_RELEASES_PAGE);
    }

    #[tokio::test]
    #[ignore = "opt-in live GitHub release E2E test (set LINDO_LIVE_GH_RELEASE_MODE)"]
    async fn live_github_release_e2e_when_enabled() {
        let mode = std::env::var("LINDO_LIVE_GH_RELEASE_MODE").unwrap_or_default();
        if mode.is_empty() {
            return;
        }
        let info = check_app_update()
            .await
            .expect("check_app_update should succeed against GitHub API");
        println!("LIVE GH DESKTOP UPDATE INFO ({mode}): {info:?}");
        if mode == "expect_empty" {
            assert!(
                !info.has_update,
                "Expected no update when GitHub has 0 releases"
            );
            return;
        }
        if mode == "expect_update" {
            assert!(info.has_update, "Expected has_update=true from live GitHub Release");
            assert!(
                info.zip_url.starts_with("https://github.com/lucaslus/LinDo/releases/download/"),
                "Unexpected zip_url: {}",
                info.zip_url
            );
            assert_eq!(info.sha256.len(), 64, "Expected 64-hex SHA-256 from GitHub Release");

            let tmp = std::env::temp_dir().join("lindo_gh_live_e2e_test");
            let _ = std::fs::remove_dir_all(&tmp);
            std::fs::create_dir_all(&tmp).unwrap();
            let zip_path = tmp.join("pkg.zip");

            let (bytes, actual_sha) = stream_download_and_verify_sha256(
                &info.zip_url,
                &zip_path,
                &info.sha256,
                |_, _| {},
            )
            .await
            .expect("Pure-Rust streaming download + SHA-256 verification failed");
            assert!(bytes > 1024, "Downloaded zip seems unexpectedly small");
            assert_eq!(actual_sha, info.sha256.to_ascii_lowercase());

            #[cfg(target_os = "macos")]
            {
                let ext = tmp.join("extracted");
                std::fs::create_dir_all(&ext).unwrap();
                let unz = tokio::process::Command::new("/usr/bin/ditto")
                    .args(["-x", "-k", zip_path.to_str().unwrap(), ext.to_str().unwrap()])
                    .status()
                    .await
                    .unwrap();
                assert!(unz.success(), "ditto extraction of downloaded zip failed");
                assert!(
                    ext.join("Lindo.app").exists(),
                    "Extracted Lindo.app bundle must exist"
                );
            }
            let _ = std::fs::remove_dir_all(&tmp);
        }
    }

    #[test]
    fn semver_prerelease_precedence_upgrades_beta_to_stable_and_blocks_prerelease_push() {
        assert_eq!(
            compare_semver("1.1.58", "1.1.58-beta.1"),
            std::cmp::Ordering::Greater
        );
        assert_eq!(
            compare_semver("1.1.57", "1.1.58-beta.1"),
            std::cmp::Ordering::Less
        );
        assert_eq!(
            compare_semver("1.1.58-beta.10", "1.1.58-beta.2"),
            std::cmp::Ordering::Greater
        );
        assert_eq!(
            compare_semver("1.1.58-rc.1", "1.1.58-beta.9"),
            std::cmp::Ordering::Greater
        );
        assert_eq!(
            compare_semver("1.1.58+build159", "1.1.58"),
            std::cmp::Ordering::Equal
        );

        let stable_1_1_58 = serde_json::json!({
            "tag_name": "v1.1.58",
            "prerelease": false,
            "draft": false,
            "published_at": "2026-12-10T12:00:00Z",
            "body": "- 正式版发布",
            "assets": [{
                "name": "Lindo-1.1.58-macos-arm64.zip",
                "digest": "sha256:1111111111111111111111111111111111111111111111111111111111111111",
                "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.58/Lindo-1.1.58-macos-arm64.zip"
            }]
        });
        let upgrade_from_beta = parse_github_release_for_desktop(
            &stable_1_1_58,
            None,
            "1.1.58-beta.1",
            "macos",
            "arm64",
        );
        assert!(
            upgrade_from_beta.has_update,
            "Desktop 1.1.58-beta.1 must receive stable v1.1.58 upgrade"
        );

        let older_stable_1_1_57 = serde_json::json!({
            "tag_name": "v1.1.57",
            "prerelease": false,
            "published_at": "2026-12-09T12:00:00Z",
            "assets": [{
                "name": "Lindo-1.1.57-macos-arm64.zip",
                "digest": "sha256:2222222222222222222222222222222222222222222222222222222222222222",
                "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.57/Lindo-1.1.57-macos-arm64.zip"
            }]
        });
        let no_downgrade = parse_github_release_for_desktop(
            &older_stable_1_1_57,
            None,
            "1.1.58-beta.1",
            "macos",
            "arm64",
        );
        assert!(
            !no_downgrade.has_update,
            "Desktop 1.1.58-beta.1 must never downgrade to v1.1.57"
        );

        let beta_prerelease = serde_json::json!({
            "tag_name": "v1.1.58-beta.1",
            "prerelease": true,
            "published_at": "2026-12-10T11:00:00Z",
            "assets": [{
                "name": "Lindo-1.1.58-beta.1-macos-arm64.zip",
                "digest": "sha256:3333333333333333333333333333333333333333333333333333333333333333",
                "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.58-beta.1/Lindo-1.1.58-beta.1-macos-arm64.zip"
            }]
        });
        let blocked_for_stable = parse_github_release_for_desktop(
            &beta_prerelease,
            None,
            "1.1.57",
            "macos",
            "arm64",
        );
        assert!(
            !blocked_for_stable.has_update,
            "Stable clients must never auto-update to a GitHub pre-release"
        );
    }

    #[test]
    fn apply_read_floor_update_is_monotonic_and_caps_map_size() {
        let mut st = PersistedState::default();
        assert!(apply_read_floor_update(&mut st, 1000, 5));
        assert!(!apply_read_floor_update(&mut st, 1000, 5));
        assert!(!apply_read_floor_update(&mut st, 1000, 3));
        assert!(apply_read_floor_update(&mut st, 1000, 9));
        assert_eq!(st.read_floors.get("1000"), Some(&9));

        for tid in 1..=(MAX_PERSISTED_READ_FLOORS as i64 + 25) {
            let _ = apply_read_floor_update(&mut st, tid, 2);
        }
        assert_eq!(st.read_floors.len(), MAX_PERSISTED_READ_FLOORS);
        assert!(!st.read_floors.contains_key("1"));
        assert!(st.read_floors.contains_key(&(MAX_PERSISTED_READ_FLOORS as i64 + 25).to_string()));
    }

    #[test]
    fn select_latest_beta_release_picks_highest_semver_prerelease_and_ignores_stable_and_drafts() {
        let releases = vec![
            serde_json::json!({
                "tag_name": "v1.1.60",
                "prerelease": false,
                "draft": false,
                "published_at": "2026-12-10T15:00:00Z",
            }),
            serde_json::json!({
                "tag_name": "v1.1.60-beta.1",
                "prerelease": true,
                "draft": true,
                "published_at": "2026-12-10T14:00:00Z",
            }),
            serde_json::json!({
                "tag_name": "v1.1.59-beta.2",
                "prerelease": true,
                "draft": false,
                "published_at": "2026-12-10T10:00:00Z",
            }),
            serde_json::json!({
                "tag_name": "v1.1.59-beta.10",
                "prerelease": true,
                "draft": false,
                "published_at": "2026-12-10T11:00:00Z",
            }),
            serde_json::json!({
                "tag_name": "v1.1.59-rc.1",
                "prerelease": true,
                "draft": false,
                "published_at": "2026-12-10T12:00:00Z",
            }),
        ];
        let picked = select_latest_beta_release(&releases).expect("must find highest prerelease");
        assert_eq!(picked["tag_name"], "v1.1.59-rc.1");

        // Numeric prerelease SemVer comparison: beta.10 > beta.2
        let numeric_only = vec![releases[2].clone(), releases[3].clone()];
        let picked_num = select_latest_beta_release(&numeric_only).expect("must pick beta.10");
        assert_eq!(picked_num["tag_name"], "v1.1.59-beta.10");

        // Only stable or draft releases -> None
        let no_beta = vec![releases[0].clone(), releases[1].clone()];
        assert!(select_latest_beta_release(&no_beta).is_none());
    }

    #[test]
    fn beta_channel_parsing_enforces_no_downgrade_sha256_binding_and_stable_isolation() {
        let beta_sha = "4444444444444444444444444444444444444444444444444444444444444444";
        let beta_release = serde_json::json!({
            "tag_name": "v1.1.59-beta.10",
            "prerelease": true,
            "draft": false,
            "published_at": "2026-12-10T11:00:00Z",
            "body": "- Beta fix A",
            "assets": [{
                "name": "Lindo-1.1.59-beta.10-macos-arm64.zip",
                "digest": format!("sha256:{beta_sha}"),
                "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.59-beta.10/Lindo-1.1.59-beta.10-macos-arm64.zip"
            }]
        });

        // 1. Beta channel upgrades Stable 1.1.58 -> Beta 1.1.59-beta.10 with exact SHA-256 binding
        let beta_from_stable = parse_github_release_for_desktop_channel(
            &beta_release,
            None,
            None,
            "1.1.58",
            "macos",
            "arm64",
            WindowsInstallKind::NsisExe,
            true,
        );
        assert!(beta_from_stable.has_update);
        assert_eq!(beta_from_stable.latest_version, "1.1.59-beta.10");
        let (url, sha) = install_asset(&beta_from_stable, "1.1.59-beta.10").unwrap();
        assert!(url.ends_with("Lindo-1.1.59-beta.10-macos-arm64.zip"));
        assert_eq!(sha, beta_sha);

        // 2. Beta channel upgrades Beta 1.1.59-beta.2 -> Beta 1.1.59-beta.10 (numeric prerelease)
        let beta_from_older_beta = parse_github_release_for_desktop_channel(
            &beta_release,
            None,
            None,
            "1.1.59-beta.2",
            "macos",
            "arm64",
            WindowsInstallKind::NsisExe,
            true,
        );
        assert!(beta_from_older_beta.has_update);

        // 3. Beta channel NEVER downgrades Stable 1.1.59 -> Beta 1.1.59-beta.10
        let no_downgrade = parse_github_release_for_desktop_channel(
            &beta_release,
            None,
            None,
            "1.1.59",
            "macos",
            "arm64",
            WindowsInstallKind::NsisExe,
            true,
        );
        assert!(!no_downgrade.has_update);
        assert!(install_asset(&no_downgrade, "1.1.59-beta.10").is_err());

        // 4. Stable channel strictly ignores Beta prereleases
        let stable_ignores_beta = parse_github_release_for_desktop_channel(
            &beta_release,
            None,
            None,
            "1.1.58",
            "macos",
            "arm64",
            WindowsInstallKind::NsisExe,
            false,
        );
        assert!(!stable_ignores_beta.has_update);

        // 5. Missing SHA-256 on Beta asset is rejected by install_asset
        let mut unsigned_beta = beta_from_stable.clone();
        unsigned_beta.sha256.clear();
        assert!(install_asset(&unsigned_beta, "1.1.59-beta.10").is_err());

        // 6. Channel parser accepts stable/beta and rejects unknown channels
        assert_eq!(UpdateChannel::from_opt(None).unwrap(), UpdateChannel::Stable);
        assert_eq!(UpdateChannel::from_opt(Some("stable")).unwrap(), UpdateChannel::Stable);
        assert_eq!(UpdateChannel::from_opt(Some("beta")).unwrap(), UpdateChannel::Beta);
        assert!(UpdateChannel::from_opt(Some("nightly")).is_err());
    }

    #[test]
    fn mixed_x64_and_arm64_windows_and_linux_assets_resolve_strictly_by_arch() {
        let rel = serde_json::json!({
            "tag_name": "v1.1.61",
            "published_at": "2026-12-12T12:00:00Z",
            "body": "- 新增 Windows 与 Linux ARM64 原生包",
            "assets": [
                {
                    "name": "Lindo-1.1.61-windows-arm64-setup.exe",
                    "digest": "sha256:1111111111111111111111111111111111111111111111111111111111111111",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.61/Lindo-1.1.61-windows-arm64-setup.exe"
                },
                {
                    "name": "Lindo-1.1.61-windows-arm64.msi",
                    "digest": "sha256:2222222222222222222222222222222222222222222222222222222222222222",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.61/Lindo-1.1.61-windows-arm64.msi"
                },
                {
                    "name": "Lindo-1.1.61-windows-x64-setup.exe",
                    "digest": "sha256:3333333333333333333333333333333333333333333333333333333333333333",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.61/Lindo-1.1.61-windows-x64-setup.exe"
                },
                {
                    "name": "Lindo-1.1.61-windows-x64.msi",
                    "digest": "sha256:4444444444444444444444444444444444444444444444444444444444444444",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.61/Lindo-1.1.61-windows-x64.msi"
                },
                {
                    "name": "Lindo-1.1.61-linux-aarch64.AppImage",
                    "digest": "sha256:5555555555555555555555555555555555555555555555555555555555555555",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.61/Lindo-1.1.61-linux-aarch64.AppImage"
                },
                {
                    "name": "Lindo-1.1.61-linux-arm64.deb",
                    "digest": "sha256:6666666666666666666666666666666666666666666666666666666666666666",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.61/Lindo-1.1.61-linux-arm64.deb"
                },
                {
                    "name": "Lindo-1.1.61-linux-aarch64.rpm",
                    "digest": "sha256:7777777777777777777777777777777777777777777777777777777777777777",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.61/Lindo-1.1.61-linux-aarch64.rpm"
                },
                {
                    "name": "Lindo-1.1.61-linux-x86_64.AppImage",
                    "digest": "sha256:8888888888888888888888888888888888888888888888888888888888888888",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.61/Lindo-1.1.61-linux-x86_64.AppImage"
                },
                {
                    "name": "Lindo-1.1.61-linux-amd64.deb",
                    "digest": "sha256:9999999999999999999999999999999999999999999999999999999999999999",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.61/Lindo-1.1.61-linux-amd64.deb"
                },
                {
                    "name": "Lindo-1.1.61-linux-x86_64.rpm",
                    "digest": "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.61/Lindo-1.1.61-linux-x86_64.rpm"
                }
            ]
        });

        let win_arm_nsis = parse_github_release_for_desktop_with_sums_and_kind(
            &rel,
            None,
            None,
            "1.1.60",
            "windows",
            "arm64",
            WindowsInstallKind::NsisExe,
        );
        assert!(win_arm_nsis.has_update);
        assert_eq!(win_arm_nsis.arch, "windows-arm64");
        assert!(win_arm_nsis.zip_url.ends_with("Lindo-1.1.61-windows-arm64-setup.exe"));
        assert_eq!(win_arm_nsis.sha256, "1111111111111111111111111111111111111111111111111111111111111111");

        let win_arm_msi = parse_github_release_for_desktop_with_sums_and_kind(
            &rel,
            None,
            None,
            "1.1.60",
            "windows",
            "arm64",
            WindowsInstallKind::Msi,
        );
        assert!(win_arm_msi.has_update);
        assert!(win_arm_msi.zip_url.ends_with("Lindo-1.1.61-windows-arm64.msi"));
        assert_eq!(win_arm_msi.sha256, "2222222222222222222222222222222222222222222222222222222222222222");

        let win_x64_nsis = parse_github_release_for_desktop_with_sums_and_kind(
            &rel,
            None,
            None,
            "1.1.60",
            "windows",
            "x64",
            WindowsInstallKind::NsisExe,
        );
        assert!(win_x64_nsis.has_update);
        assert!(win_x64_nsis.zip_url.ends_with("Lindo-1.1.61-windows-x64-setup.exe"));
        assert_eq!(win_x64_nsis.sha256, "3333333333333333333333333333333333333333333333333333333333333333");

        let win_x64_msi = parse_github_release_for_desktop_with_sums_and_kind(
            &rel,
            None,
            None,
            "1.1.60",
            "windows",
            "x64",
            WindowsInstallKind::Msi,
        );
        assert!(win_x64_msi.has_update);
        assert!(win_x64_msi.zip_url.ends_with("Lindo-1.1.61-windows-x64.msi"));
        assert_eq!(win_x64_msi.sha256, "4444444444444444444444444444444444444444444444444444444444444444");

        let linux_arm = parse_github_release_for_desktop(&rel, None, "1.1.60", "linux", "arm64");
        assert!(linux_arm.has_update);
        assert_eq!(linux_arm.arch, "linux-arm64");
        assert!(linux_arm.zip_url.ends_with("Lindo-1.1.61-linux-aarch64.AppImage"));
        assert!(linux_arm.dmg_url.ends_with("Lindo-1.1.61-linux-arm64.deb"));
        assert_eq!(linux_arm.sha256, "5555555555555555555555555555555555555555555555555555555555555555");

        let linux_x64 = parse_github_release_for_desktop(&rel, None, "1.1.60", "linux", "x64");
        assert!(linux_x64.has_update);
        assert_eq!(linux_x64.arch, "linux-x64");
        assert!(linux_x64.zip_url.ends_with("Lindo-1.1.61-linux-x86_64.AppImage"));
        assert!(linux_x64.dmg_url.ends_with("Lindo-1.1.61-linux-amd64.deb"));
        assert_eq!(linux_x64.sha256, "8888888888888888888888888888888888888888888888888888888888888888");
    }

    #[test]
    fn unique_update_filename_embeds_version_timestamp_pid_and_preserves_package_extension() {
        let exe_a = build_unique_update_filename(
            "https://github.com/lucaslus/LinDo/releases/download/v1.1.60/Lindo-1.1.60-windows-x64-setup.exe?token=1",
            "1.1.60",
            1735000000001,
            4200,
        );
        let exe_b = build_unique_update_filename(
            "https://github.com/lucaslus/LinDo/releases/download/v1.1.60/Lindo-1.1.60-windows-x64-setup.exe",
            "1.1.60",
            1735000000002,
            4200,
        );
        assert_eq!(exe_a, "Lindo-update-1.1.60-1735000000001-4200-setup.exe");
        assert_ne!(exe_a, exe_b);

        let msi = build_unique_update_filename(
            "https://github.com/lucaslus/LinDo/releases/download/v1.1.60-beta.2/Lindo-1.1.60-beta.2-windows-x64.msi",
            "v1.1.60-beta.2",
            1735000000123,
            9001,
        );
        assert_eq!(msi, "Lindo-update-1.1.60-beta.2-1735000000123-9001.msi");

        let zip = build_unique_update_filename(
            "https://github.com/lucaslus/LinDo/releases/download/v1.1.60/Lindo-1.1.60-macos-arm64.zip",
            "1.1.60/evil:name",
            100,
            7,
        );
        assert_eq!(zip, "Lindo-update-1.1.60_evil_name-100-7.zip");
        assert!(!zip.contains('/') && !zip.contains(':'));

        let zst = build_unique_update_filename(
            "https://github.com/lucaslus/LinDo/releases/download/v1.1.60/lindo-1.1.60-1-x86_64.pkg.tar.zst",
            "1.1.60",
            55,
            8,
        );
        assert_eq!(zst, "Lindo-update-1.1.60-55-8.pkg.tar.zst");

        let appimage = build_unique_update_filename(
            "https://github.com/lucaslus/LinDo/releases/download/v1.1.60/Lindo.AppImage",
            "",
            55,
            8,
        );
        assert_eq!(appimage, "Lindo-update-latest-55-8.AppImage");
    }

    #[test]
    fn prepare_update_cache_dir_cleans_unlocked_entries_and_tolerates_stale_locked_leftovers() {
        let root = std::env::temp_dir().join(format!("lindo_upd_cache_test_{}", uuid::Uuid::new_v4()));
        let updates_dir = root.join("updates");
        std::fs::create_dir_all(updates_dir.join("old_extracted")).unwrap();
        std::fs::write(updates_dir.join("Lindo-update-setup.exe"), b"old").unwrap();
        std::fs::write(updates_dir.join("old_extracted").join("a.txt"), b"stale").unwrap();

        // Standard cleanup removes stale files/dirs and ensures updates_dir exists.
        prepare_update_cache_dir_preserving(&updates_dir, "__keep_none__").unwrap();
        assert!(updates_dir.is_dir());
        assert!(!updates_dir.join("Lindo-update-setup.exe").exists());
        assert!(!updates_dir.join("old_extracted").exists());

        // Simulate a stale locked nested file (non-writable subdir on Unix prevents unlink)
        // and verify prepare_update_cache_dir_preserving does NOT hard-fail and still allows writing
        // a newly-named update package into updates_dir!
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let locked_sub = updates_dir.join("locked_av_dir");
            std::fs::create_dir_all(&locked_sub).unwrap();
            let locked_file = locked_sub.join("locked.exe");
            std::fs::write(&locked_file, b"held-by-av").unwrap();
            let mut ro = std::fs::metadata(&locked_sub).unwrap().permissions();
            ro.set_mode(0o555);
            std::fs::set_permissions(&locked_sub, ro).unwrap();

            // Must NOT return Err even though locked_av_dir/locked.exe cannot be deleted!
            prepare_update_cache_dir_preserving(&updates_dir, "__keep_none__")
                .expect("stale locked entry must not fail update prep");
            let fresh_pkg = updates_dir.join(build_unique_update_filename(
                "https://github.com/lucaslus/LinDo/releases/download/v1.1.60/Lindo-setup.exe",
                "1.1.60",
                999,
                1234,
            ));
            std::fs::write(&fresh_pkg, b"new-installer").unwrap();
            assert!(fresh_pkg.is_file());

            // Restore permissions before cleaning up test directory
            let mut rw = std::fs::metadata(&locked_sub).unwrap().permissions();
            rw.set_mode(0o755);
            std::fs::set_permissions(&locked_sub, rw).unwrap();
        }

        // If a regular file sits at base_dir, prepare_update_cache_dir_preserving replaces it with a directory.
        let file_blocking = root.join("file_blocking_updates");
        std::fs::write(&file_blocking, b"not-a-dir").unwrap();
        prepare_update_cache_dir_preserving(&file_blocking, "__keep_none__").unwrap();
        assert!(file_blocking.is_dir());

        let _ = std::fs::remove_dir_all(&root);
    }

    #[cfg(target_os = "macos")]
    #[test]
    fn attachment_proxy_follows_macos_https_settings_and_per_host_exclusions() {
        extern "C" {
            fn lindo_macos_test_attachment_proxy() -> i32;
        }
        assert_eq!(unsafe { lindo_macos_test_attachment_proxy() }, 0);
    }

    #[test]
    fn attachment_lookup_does_not_retry_denials_rate_limits_or_interrupted_bodies() {
        for (status, kind) in [
            (0, "redirect_failed"),
            (0, "cancelled"),
            (200, "error"),
            (401, "auth_required"),
            (403, "error"),
            (404, "not_found"),
            (413, "too_large"),
            (429, "challenge"),
            (429, "error"),
            (502, "error"),
        ] {
            assert!(!should_resolve_short_attachment(
                &SiteAttachmentDownloadResult::err(status, kind, "")
            ));
        }
        assert!(should_resolve_short_attachment(
            &SiteAttachmentDownloadResult::err(403, "challenge", "")
        ));
    }

    #[tokio::test]
    async fn attachment_cdn_denial_does_not_start_forum_verification_or_save_a_page() {
        use tokio::io::{AsyncReadExt, AsyncWriteExt};
        let server = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let target = url::Url::parse(&format!("http://{}/file.txt", server.local_addr().unwrap())).unwrap();
        let original = validate_site_attachment_url("https://linux.do/uploads/short-url/log.txt").unwrap();
        let client = reqwest::Client::builder().no_proxy().build().unwrap();
        let snapshot = bridge::AttachmentSessionSnapshot {
            cookie_header: "_t=fixture".into(),
            user_agent: "test".into(),
            is_logged_in: true,
            bootstrap_challenged: false,
            origin_ready: true,
        };
        let dir = tempfile::tempdir().unwrap();
        for (response, kind) in [
            ("200 OK\r\nContent-Type: text/html\r\n\r\n<html><title>Just a moment...</title></html>", "cdn_challenge"),
            ("403 Forbidden\r\ncf-mitigated: challenge\r\n\r\n", "cdn_challenge"),
            ("401 Unauthorized\r\n\r\n", "error"),
        ] {
            let serve = async {
                let (mut socket, _) = server.accept().await.unwrap();
                let mut buf = Vec::new();
                while !buf.ends_with(b"\r\n\r\n") {
                    buf.push(socket.read_u8().await.unwrap());
                    assert!(buf.len() < 8192);
                }
                assert!(!String::from_utf8(buf).unwrap().contains("_t=fixture"));
                socket.write_all(format!("HTTP/1.0 {response}").as_bytes()).await.unwrap();
            };
            let download = download_attachment_via_http(&client, &target, &original, &snapshot, dir.path());
            let ((), result) = tokio::time::timeout(std::time::Duration::from_secs(5), async {
                tokio::join!(serve, download)
            }).await.unwrap();
            let result = result.unwrap();
            assert_eq!(result.error_kind.as_deref(), Some(kind));
            assert!(!should_resolve_short_attachment(&result));
            assert_eq!(std::fs::read_dir(dir.path()).unwrap().count(), 0);
        }
    }

    #[tokio::test]
    async fn attachment_connection_error_resolves_zip_once_and_stages_without_cookies() {
        use tokio::io::{AsyncReadExt, AsyncWriteExt};
        // Everything stays on loopback. Fail the first CONNECT before TLS (HTTP 0),
        // then serve a synthetic empty ZIP at the injected local download endpoint.
        let server = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = server.local_addr().unwrap();
        let client = reqwest::Client::builder()
            .proxy(reqwest::Proxy::https(format!("http://{addr}")).unwrap())
            .build()
            .unwrap();
        let original =
            validate_site_attachment_url("https://linux.do/uploads/short-url/abc.zip?dl=1").unwrap();
        let snapshot = bridge::AttachmentSessionSnapshot {
            cookie_header: "_t=fixture".into(),
            user_agent: "test".into(),
            is_logged_in: true,
            bootstrap_challenged: false,
            origin_ready: true,
        };
        let dir = tempfile::tempdir().unwrap();
        let serve = async {
            for expected in ["CONNECT linux.do:443 ", "GET /file.zip "] {
                let (mut socket, _) = server.accept().await.unwrap();
                let mut buf = Vec::new();
                while !buf.ends_with(b"\r\n\r\n") {
                    buf.push(socket.read_u8().await.unwrap());
                    assert!(buf.len() < 8192);
                }
                let request = String::from_utf8(buf).unwrap();
                assert!(request.starts_with(expected));
                assert!(!request.contains("_t=fixture"));
                if expected.starts_with("CONNECT") {
                    socket
                        .write_all(b"HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n")
                        .await
                        .unwrap();
                } else {
                    socket.write_all(b"HTTP/1.1 200 OK\r\nContent-Type: application/zip\r\nContent-Length: 22\r\n\r\nPK\x05\x06").await.unwrap();
                    socket.write_all(&[0; 18]).await.unwrap();
                }
            }
        };
        let download =
            download_attachment_with_lookup(&client, &original, &snapshot, dir.path(), |key| async move {
                assert_eq!(key, "abc.zip");
                Some(url::Url::parse(&format!("http://{addr}/file.zip")).unwrap())
            });
        let ((), result) = tokio::time::timeout(std::time::Duration::from_secs(5), async {
            tokio::join!(serve, download)
        })
        .await
        .unwrap();
        let result = result.unwrap();
        assert!(result.ok && !result.opened, "{result:?}");
        assert_eq!(result.bytes, 22);
        assert_eq!(std::fs::read_dir(dir.path()).unwrap().count(), 1);
        assert_eq!(std::fs::read(result.saved_path.unwrap()).unwrap().len(), 22);
    }

    #[test]
    fn site_attachment_url_classification_and_redirect_guard_are_strict_and_accurate() {
        // Accepted attachment URLs
        for allowed in [
            "https://linux.do/uploads/short-url/abc123XYZ.pdf",
            "https://linux.do/uploads/short-url/abc123XYZ.pdf?dl=1",
            "https://linux.do/uploads/short-url/abc123XYZ",
            "https://linux.do/uploads/short-url/photo.png?dl=1",
            "https://linux.do/uploads/default/original/4X/a/b/c/spec.docx",
            "https://linux.do/secure-uploads/original/4X/a/b/c/report.pdf",
            "https://cdn3.ldstatic.com/original/4X/a/b/c/manual.pdf",
            "https://cdn.ldstatic.com/uploads/default/original/bundle.zip",
        ] {
            assert!(
                is_allowed_site_attachment_url(allowed),
                "expected allowed attachment URL: {allowed}"
            );
            assert!(
                is_auto_download_site_attachment_url(allowed),
                "expected auto-download attachment URL: {allowed}"
            );
        }

        // Bare images on uploads/ldstatic are NOT auto-downloaded (must remain image lightbox links)
        for image_url in [
            "https://linux.do/uploads/short-url/screenshot.png",
            "https://linux.do/uploads/default/original/4X/a/b/c/photo.jpeg",
            "https://cdn3.ldstatic.com/original/4X/a/b/c/cover.webp",
        ] {
            assert!(
                !is_auto_download_site_attachment_url(image_url),
                "bare image URL must never be auto-hijacked: {image_url}"
            );
        }

        // Normal forum routes, mini-apps, Connect, API endpoints, web pages, and external/malicious hosts are REJECTED
        for rejected in [
            "https://linux.do/t/topic/12345",
            "https://linux.do/t/pdf-guide/999/3",
            "https://linux.do/chat",
            "https://linux.do/chat/c/general/1",
            "https://connect.linux.do/",
            "https://credit.linux.do/redenvelope/abc123",
            "https://cdk.linux.do/receive/xyz",
            "https://linux.do/apps/mini-game",
            "https://linux.do/uploads/lookup-urls",
            "https://linux.do/uploads/short-url/page.html",
            "https://linux.do/uploads/short-url/../../etc/passwd",
            "http://linux.do/uploads/short-url/insecure.pdf",
            "https://evil.example/uploads/short-url/a.pdf",
            "https://linux.do.evil.com/uploads/short-url/a.pdf",
            "https://user:pass@linux.do/uploads/short-url/a.pdf",
            "javascript:alert(1)",
        ] {
            assert!(
                !is_allowed_site_attachment_url(rejected),
                "expected rejected attachment URL: {rejected}"
            );
            assert!(
                !is_auto_download_site_attachment_url(rejected),
                "expected non-auto-download URL: {rejected}"
            );
        }

        // Redirect target guard (including IPv4-mapped IPv6, 0.0.0.0/8, and 100.64.0.0/10 CGNAT)
        assert!(validate_attachment_redirect_url(
            &url::Url::parse("https://cdn3.ldstatic.com/original/4X/file.pdf").unwrap()
        )
        .is_ok());
        assert!(validate_attachment_redirect_url(
            &url::Url::parse("https://bucket.r2.cloudflarestorage.com/obj.pdf?sig=1").unwrap()
        )
        .is_ok());
        assert!(validate_attachment_redirect_url(
            &url::Url::parse("https://1.1.1.1/public.pdf").unwrap()
        )
        .is_ok());
        assert!(validate_attachment_redirect_url(
            &url::Url::parse("https://[2606:4700:4700::1111]/public.pdf").unwrap()
        )
        .is_ok());
        for bad_redir in [
            "https://linux.do:8443/uploads/test.pdf",
            "http://cdn3.ldstatic.com/original/file.pdf",
            "https://127.0.0.1/secret.pdf",
            "https://192.168.1.10/secret.pdf",
            "https://10.0.0.1/secret.pdf",
            "https://0.1.2.3/secret.pdf",
            "https://100.64.0.1/secret.pdf",
            "https://100.127.255.254/secret.pdf",
            "https://[::1]/secret.pdf",
            "https://[::ffff:127.0.0.1]/secret.pdf",
            "https://[::ffff:169.254.169.254]/latest/meta-data",
            "https://[::ffff:10.0.0.5]/internal.pdf",
            "https://[::ffff:100.64.1.2]/cgnat.pdf",
            "https://[::127.0.0.1]/compat.pdf",
            "https://localhost/secret.pdf",
            "https://user:pass@cdn3.ldstatic.com/file.pdf",
        ] {
            assert!(
                validate_attachment_redirect_url(&url::Url::parse(bad_redir).unwrap()).is_err(),
                "expected blocked redirect URL: {bad_redir}"
            );
        }
    }

    #[test]
    fn attachment_filename_derivation_sanitization_and_deduplication_preserve_extensions_safely() {
        // RFC 5987 UTF-8 filename* takes priority over ASCII fallback filename
        let cd_utf8 = "attachment; filename=\"fallback.pdf\"; filename*=UTF-8''%E6%9E%B6%E6%9E%84%E6%96%87%E6%A1%A3.pdf";
        assert_eq!(
            parse_content_disposition_filename(cd_utf8).as_deref(),
            Some("架构文档.pdf")
        );

        let orig = url::Url::parse("https://linux.do/uploads/short-url/abc123.pdf").unwrap();
        let final_cdn = url::Url::parse(
            "https://cdn3.ldstatic.com/original/4X/deadbeef.pdf?response-content-disposition=attachment%3B%20filename%3D%22%E4%BD%BF%E7%94%A8%E6%8C%87%E5%8D%97.pdf%22"
        ).unwrap();
        assert_eq!(
            derive_attachment_filename(Some(cd_utf8), &final_cdn, &orig, Some("application/pdf")),
            "架构文档.pdf"
        );
        assert_eq!(
            derive_attachment_filename(None, &final_cdn, &orig, Some("application/pdf")),
            "使用指南.pdf"
        );

        // Path traversal, Windows illegal characters, reserved device names, and trailing dots
        assert_eq!(sanitize_attachment_filename("../../etc\\evil:name?.pdf", None), "evil_name_.pdf");
        assert_eq!(sanitize_attachment_filename("CON.pdf", None), "_CON.pdf");
        assert_eq!(sanitize_attachment_filename("CON .foo.pdf", None), "_CON .foo.pdf");
        assert_eq!(sanitize_attachment_filename("  NUL .txt", None), "_NUL.txt");
        assert_eq!(sanitize_attachment_filename("NUL", Some("pdf")), "_NUL.pdf");
        assert_eq!(sanitize_attachment_filename("notes... ", Some("pdf")), "notes.pdf");
        assert_eq!(sanitize_attachment_filename("   ", Some("pdf")), "attachment.pdf");

        // Truncation at 120 chars must trim trailing dot/space AFTER truncation (Windows safe)
        let trunc_dot = format!("{}.very_long_non_extension_suffix_over_16_chars", "a".repeat(119));
        let sanitized_trunc_dot = sanitize_attachment_filename(&trunc_dot, None);
        assert!(!sanitized_trunc_dot.ends_with('.') && !sanitized_trunc_dot.ends_with(' '));
        assert_eq!(sanitized_trunc_dot.len(), 119);

        let trunc_space = format!("{} tail_after_space", "b".repeat(119));
        let sanitized_trunc_space = sanitize_attachment_filename(&trunc_space, None);
        assert!(!sanitized_trunc_space.ends_with(' ') && !sanitized_trunc_space.ends_with('.'));
        assert_eq!(sanitized_trunc_space.len(), 119);

        let very_long = format!("{}.pdf", "文".repeat(200));
        let sanitized_long = sanitize_attachment_filename(&very_long, None);
        assert!(sanitized_long.ends_with(".pdf"));
        assert!(sanitized_long.chars().count() <= 124);

        // Deduplication in Downloads directory
        let tmp = std::env::temp_dir().join(format!("lindo_dl_dedup_{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&tmp).unwrap();
        let (p0, f0) = create_unique_download_file(&tmp, "guide.pdf").unwrap();
        drop(f0);
        assert_eq!(p0.file_name().unwrap().to_str().unwrap(), "guide.pdf");

        assert_eq!(
            deduplicate_download_path(&tmp, "guide.pdf").file_name().unwrap().to_str().unwrap(),
            "guide (1).pdf"
        );
        let (p1, f1) = create_unique_download_file(&tmp, "guide.pdf").unwrap();
        drop(f1);
        assert_eq!(p1.file_name().unwrap().to_str().unwrap(), "guide (1).pdf");

        let (t0, ft0) = create_unique_download_file(&tmp, "archive.tar.gz").unwrap();
        drop(ft0);
        assert_eq!(t0.file_name().unwrap().to_str().unwrap(), "archive.tar.gz");
        let (t1, ft1) = create_unique_download_file(&tmp, "archive.tar.gz").unwrap();
        drop(ft1);
        assert_eq!(t1.file_name().unwrap().to_str().unwrap(), "archive (1).tar.gz");

        let _ = std::fs::remove_dir_all(&tmp);
    }

    #[test]
    fn attachment_logs_can_quote_challenge_html_without_triggering_verification() {
        let mut log = b"=== Diagnostics ===\n".to_vec();
        log.resize(3560, b' ');
        log.extend_from_slice(b"\nHTTP 403 response: <!DOCTYPE html><html><title>Just a moment...</title></html>");
        assert!(BridgeEngine::looks_like_challenge(&String::from_utf8_lossy(&log)));
        for mime in ["text/plain; charset=utf-8", "application/octet-stream", ""] {
            assert_eq!(inspect_attachment_payload(200, mime, "", &log, "report.log.txt", true), Ok(()));
        }
        for (mime, header, body) in [
            ("text/plain", "challenge", log.as_slice()),
            ("text/html", "", log.as_slice()),
            ("text/plain", "", b"\xef\xbb\xbf  <!-- edge -->\n<html><title>Just a moment...</title></html>".as_slice()),
        ] {
            let (kind, _) = inspect_attachment_payload(200, mime, header, body, "report.txt", true).unwrap_err();
            assert_eq!(kind, "challenge");
        }
    }

    #[test]
    fn attachment_payload_inspection_rejects_html_challenges_404_and_corrupt_pdfs() {
        // Valid PDF and ZIP pass
        assert!(inspect_attachment_payload(
            200,
            "application/pdf",
            "",
            b"%PDF-1.7\n1 0 obj\n<<>>\nendobj",
            "manual.pdf",
            true
        )
        .is_ok());
        assert!(inspect_attachment_payload(
            200,
            "application/zip",
            "",
            b"PK\x03\x04\x14\x00\x00\x00",
            "bundle.zip",
            true
        )
        .is_ok());

        // Cloudflare challenge header or Turnstile HTML is rejected as "challenge"
        let (kind, _) = inspect_attachment_payload(
            403,
            "text/html; charset=utf-8",
            "challenge",
            b"<!DOCTYPE html><html><title>Just a moment...</title></html>",
            "manual.pdf",
            true,
        )
        .unwrap_err();
        assert_eq!(kind, "challenge");

        let (kind_200_cf, _) = inspect_attachment_payload(
            200,
            "text/html",
            "",
            b"<html><head><title>Just a moment...</title></head><div class=\"cf-turnstile\"></div></html>",
            "manual.pdf",
            true,
        )
        .unwrap_err();
        assert_eq!(kind_200_cf, "challenge");

        // Issue #7 exact failure mode: Discourse 404 HTML ("糟糕！该页面不存在或者是一个不公开页面")
        let disc_404_html = "<!DOCTYPE html><html><body><h1>糟糕！该页面不存在或者是一个不公开页面。</h1><a href=\"/login\">登录</a></body></html>".as_bytes();
        let (kind_guest_404, _) = inspect_attachment_payload(
            404,
            "text/html; charset=utf-8",
            "",
            disc_404_html,
            "manual.pdf",
            false,
        )
        .unwrap_err();
        assert_eq!(kind_guest_404, "auth_required");

        let (kind_authed_404, _) = inspect_attachment_payload(
            404,
            "text/html; charset=utf-8",
            "",
            disc_404_html,
            "manual.pdf",
            true,
        )
        .unwrap_err();
        assert_eq!(kind_authed_404, "not_found");

        // Disguised HTML served with 200 application/octet-stream MUST NEVER be saved as .pdf!
        assert!(inspect_attachment_payload(
            200,
            "application/octet-stream",
            "",
            b"  \n<!DOCTYPE html><html><body>Error</body></html>",
            "manual.pdf",
            true,
        )
        .is_err());

        // Discourse JSON error served as 200 MUST NEVER be saved as .pdf!
        let (_, json_msg) = inspect_attachment_payload(
            200,
            "application/json",
            "",
            r#"{"errors":["找不到上传的文件"]}"#.as_bytes(),
            "manual.pdf",
            true,
        )
        .unwrap_err();
        assert!(json_msg.contains("找不到上传的文件"));

        // Empty body rejected
        assert!(inspect_attachment_payload(200, "application/pdf", "", b"", "manual.pdf", true).is_err());

        // Leading HTML comment prefix bypass MUST be rejected
        assert!(inspect_attachment_payload(
            200,
            "application/octet-stream",
            "",
            b"<!-- benign comment -->\n<!DOCTYPE html><html><body>phish</body></html>",
            "notes.txt",
            true,
        )
        .is_err());
        assert!(inspect_attachment_payload(
            200,
            "application/octet-stream",
            "",
            b"<!-- unclosed comment <script>alert(1)</script>",
            "notes.txt",
            true,
        )
        .is_err());

        // Content-Disposition web-page derived filename MUST be rejected even on 200 octet-stream
        for bad_name in ["evil.html", "evil.htm", "evil.xhtml", "shell.php"] {
            assert!(
                inspect_attachment_payload(
                    200,
                    "application/octet-stream",
                    "",
                    b"plain payload",
                    bad_name,
                    true,
                )
                .is_err(),
                "web-page derived filename must be rejected: {bad_name}"
            );
        }

        // Script-bearing SVG MUST be rejected regardless of MIME or filename
        assert!(inspect_attachment_payload(
            200,
            "image/svg+xml",
            "",
            b"<svg xmlns=\"http://www.w3.org/2000/svg\"><script>alert(1)</script></svg>",
            "diagram.svg",
            true,
        )
        .is_err());
        assert!(inspect_attachment_payload(
            200,
            "application/octet-stream",
            "",
            b"<svg onload=\"alert(1)\"></svg>",
            "attachment",
            true,
        )
        .is_err());

        // Legitimate plain XML still passes cleanly
        assert!(inspect_attachment_payload(
            200,
            "application/xml",
            "",
            b"<?xml version=\"1.0\" encoding=\"UTF-8\"?><config><ok>true</ok></config>",
            "config.xml",
            true,
        )
        .is_ok());
    }

    #[test]
    fn auto_open_allowlist_permits_only_passive_viewable_files_and_blocks_executables_archives_office_and_svg() {
        for safe in [
            "manual.pdf",
            "MANUAL.PDF",
            "readme.txt",
            "notes.md",
            "data.csv",
            "config.json",
            "feed.xml",
            "app.log",
            "photo.png",
            "photo.jpg",
            "photo.jpeg",
            "anim.gif",
            "img.webp",
            "pic.bmp",
            "icon.ico",
            "shot.heic",
            "shot.heif",
            "scan.tif",
            "scan.tiff",
            "audio.mp3",
            "clip.wav",
            "track.ogg",
            "lossless.flac",
            "voice.m4a",
            "video.mp4",
            "movie.mov",
            "clip.webm",
            "film.mkv",
            "book.epub",
        ] {
            assert!(
                is_safe_auto_open_path(Path::new(safe)),
                "expected safe passive viewable extension: {safe}"
            );
        }

        for unsafe_file in [
            "setup.exe",
            "installer.msi",
            "run.bat",
            "script.cmd",
            "payload.ps1",
            "macro.vbs",
            "dropper.js",
            "dropper.jse",
            "shortcut.lnk",
            "keys.reg",
            "screen.scr",
            "app.jar",
            "install.sh",
            "launch.command",
            "bundle.app",
            "disk.dmg",
            "pkg.pkg",
            "mobile.apk",
            "pkg.deb",
            "pkg.rpm",
            "tool.AppImage",
            "archive.zip",
            "archive.7z",
            "archive.rar",
            "archive.tar.gz",
            "vector.svg",
            "page.html",
            "page.htm",
            "doc.doc",
            "doc.docx",
            "doc.docm",
            "sheet.xlsx",
            "sheet.xlsm",
            "deck.pptx",
            "deck.pptm",
            "note.rtf",
            "tutorial.pdf.exe",
            "tutorial.pdf.bat",
            "extensionless_file",
            ".pdf",
        ] {
            assert!(
                !is_safe_auto_open_path(Path::new(unsafe_file)),
                "unsafe or non-passive file must NEVER auto-open: {unsafe_file}"
            );
        }
    }

    #[test]
    fn panic_diag_summary_formats_location_thread_and_redacts_secrets_and_paths() {
        let summary = format_panic_diag_summary(
            "failed syncing Cookie: _t=super_secret_tok for alice@example.com in C:\\Users\\Alice\\AppData\\Local\\Temp",
            Some(("/Users/devuser/Work/lindo/src/lib.rs", 142, 9)),
            Some("bridge-worker"),
        );
        assert!(summary.contains("panic thread=bridge-worker"));
        assert!(summary.contains("/Users/<USER>/Work/lindo/src/lib.rs:142:9"));
        assert!(summary.contains("C:\\Users\\<USER>\\AppData\\Local\\Temp"));
        assert!(!summary.contains("super_secret_tok"));
        assert!(!summary.contains("alice@example.com"));
        assert!(!summary.contains("/Users/devuser/"));
        assert!(summary.contains("<REDACTED>"));
        assert!(summary.contains("<REDACTED_EMAIL>"));

        let no_loc = format_panic_diag_summary("unexpected unwrap", None, None);
        assert_eq!(no_loc, "panic thread=unnamed: unexpected unwrap");
    }

    #[test]
    fn native_logger_forwards_warn_and_error_into_ring_with_redaction() {
        let _guard = bridge::NATIVE_DIAG_RING_TEST_LOCK.lock().unwrap();
        bridge::clear_native_diag_ring();
        record_rust_log_message(
            log::Level::Info,
            "lindo_desktop_lib::win_webview_bridge",
            "ignored info noise",
            false,
        );
        assert!(bridge::snapshot_native_diag_ring().is_empty());

        record_rust_log_message(
            log::Level::Warn,
            "lindo_desktop_lib::win_webview_bridge",
            "[win_webview_bridge] setCookies failed for _t=secret_cookie_val at C:\\Users\\Bob\\AppData",
            false,
        );
        let snap = bridge::snapshot_native_diag_ring();
        assert_eq!(snap.len(), 1);
        assert!(snap[0].contains("[WARN] [SYSTEM/win_webview_bridge]"));
        assert!(!snap[0].contains("secret_cookie_val"));
        assert!(!snap[0].contains("C:\\Users\\Bob\\"));
        assert!(snap[0].contains("C:\\Users\\<USER>\\AppData"));
        bridge::clear_native_diag_ring();
    }

    #[test]
    fn native_memory_diag_formats_rss_and_parses_linux_proc_files() {
        let formatted = format_native_process_memory_diag(
            "Linux",
            4242,
            64 * 1024 * 1024,
            Some(96 * 1024 * 1024),
            None,
        );
        assert_eq!(formatted, "Linux host pid=4242 rss=64.0MB peak=96.0MB");

        let proc_status = "Name:\tlindo-desktop\nVmHWM:\t  102400 kB\nVmRSS:\t   51200 kB\n";
        let (rss, hwm) = parse_linux_proc_status_kb(proc_status);
        assert_eq!(rss, Some(51200 * 1024));
        assert_eq!(hwm, Some(102400 * 1024));

        assert_eq!(
            parse_linux_proc_statm_rss_bytes("12000 4096 2000 100 0 8000 0", 4096),
            Some(4096 * 4096)
        );
        assert_eq!(parse_linux_proc_statm_rss_bytes("12000 0 0", 4096), None);

        #[cfg(target_os = "macos")]
        {
            let mac_mem = collect_macos_memory_diag().expect("macOS RSS reading should succeed");
            assert!(mac_mem.starts_with("macOS host pid="), "unexpected: {mac_mem}");
            assert!(mac_mem.contains("rss="), "unexpected: {mac_mem}");
            assert!(mac_mem.contains("cpu="), "expected CPU time in diag summary: {mac_mem}");
            assert!(!mac_mem.contains("rss=0.0MB"), "expected non-zero RSS: {mac_mem}");
        }
    }

    #[test]
    fn sanitize_save_dialog_filename_strips_traversal_and_controls() {
        assert_eq!(sanitize_save_dialog_filename("report.log.txt", "download"), "report.log.txt");
        assert_eq!(sanitize_save_dialog_filename("../../etc/passwd", "download"), "passwd");
        assert_eq!(sanitize_save_dialog_filename("bad:name*?.pdf", "download"), "bad_name__.pdf");
        assert_eq!(sanitize_save_dialog_filename("   ", "download"), "download");
        assert_eq!(sanitize_save_dialog_filename("...", "download"), "download");
        assert_eq!(sanitize_save_dialog_filename(".hidden", "download"), "hidden");
        assert_eq!(
            sanitize_save_dialog_filename("【Lindo】导出帖子-3328943.md", "topic.md"),
            "【Lindo】导出帖子-3328943.md"
        );
    }

    #[test]
    fn nonblocking_ring_and_reentrancy_guard_prevent_panic_and_logger_deadlocks() {
        let _test_guard = bridge::NATIVE_DIAG_RING_TEST_LOCK.lock().unwrap();
        bridge::clear_native_diag_ring();

        // While the current thread holds NATIVE_DIAG_RING, try_record_native_diag_ring must
        // return false immediately instead of deadlocking.
        {
            let _held = bridge::lock_native_diag_ring_for_test();
            assert!(!bridge::try_record_native_diag_ring(
                "ERROR",
                "SYSTEM",
                "RustPanic",
                "panic while holding ring lock",
                None,
            ));
        }
        // Once released, non-blocking recording succeeds normally.
        assert!(bridge::try_record_native_diag_ring(
            "ERROR",
            "SYSTEM",
            "RustPanic",
            "panic after lock release",
            None,
        ));
        let snap = bridge::snapshot_native_diag_ring();
        assert_eq!(snap.len(), 1);
        assert!(snap[0].contains("panic after lock release"));
        bridge::clear_native_diag_ring();

        // ReentrancyGuard blocks nested entry and resets cleanly even across unwinds.
        thread_local! {
            static TEST_REENTER: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
        }
        let outer = ReentrancyGuard::enter(&TEST_REENTER);
        assert!(outer.is_some());
        assert!(ReentrancyGuard::enter(&TEST_REENTER).is_none());
        drop(outer);
        let unwind_res = std::panic::catch_unwind(|| {
            let _g = ReentrancyGuard::enter(&TEST_REENTER).expect("should enter before panic");
            panic!("simulated nested panic");
        });
        assert!(unwind_res.is_err());
        assert!(
            ReentrancyGuard::enter(&TEST_REENTER).is_some(),
            "RAII guard must reset flag on unwind"
        );
    }

    #[test]
    fn scale_rgba_icon_bgra_swaps_rb_preserves_alpha_and_downscales_cleanly() {
        // 1. Same-size conversion swaps R and B and preserves G/A verbatim.
        let src_2x2 = vec![
            255, 10, 20, 255, // opaque red-ish
            0, 200, 50, 128,  // semi-transparent green-ish
            10, 20, 240, 255, // opaque blue-ish
            123, 45, 67, 0,   // fully transparent
        ];
        let same = scale_rgba_icon_bgra(&src_2x2, 2, 2, 2, 2).expect("same size");
        assert_eq!(
            same,
            vec![
                20, 10, 255, 255,
                50, 200, 0, 128,
                240, 20, 10, 255,
                67, 45, 123, 0,
            ]
        );

        // 2. Downscale 2x2 -> 1x1 ignores transparent pixel RGB via alpha-weighted average.
        let down = scale_rgba_icon_bgra(&vec![
            200, 0, 0, 255,
            200, 0, 0, 255,
            0, 0, 0, 0,
            0, 0, 0, 0,
        ], 2, 2, 1, 1).expect("downscale");
        assert_eq!(down, vec![0, 0, 200, 128]);

        // 3. Invalid dimensions or short buffers return None.
        assert!(scale_rgba_icon_bgra(&src_2x2, 0, 2, 2, 2).is_none());
        assert!(scale_rgba_icon_bgra(&src_2x2, 2, 2, 0, 2).is_none());
        assert!(scale_rgba_icon_bgra(&src_2x2[..4], 2, 2, 2, 2).is_none());
    }

    #[test]
    fn win11_taskbar_ico_embeds_six_bgra_dib_frames() {
        let mut rgba = Vec::with_capacity(64 * 64 * 4);
        for y in 0..64u8 {
            for x in 0..64u8 {
                rgba.extend_from_slice(&[x.wrapping_mul(4), y.wrapping_mul(4), 180, 255]);
            }
        }
        let ico = build_windows_ico_from_rgba(&rgba, 64, 64).expect("valid multi-size ico");
        assert_eq!(&ico[0..4], &[0, 0, 1, 0]);
        let count = u16::from_le_bytes([ico[4], ico[5]]);
        assert_eq!(count, 6);
        let expected_sizes: [u32; 6] = [16, 24, 32, 48, 64, 256];
        let mut expected_offset = 6 + 6 * 16;
        for (idx, &dim) in expected_sizes.iter().enumerate() {
            let entry = &ico[6 + idx * 16..6 + (idx + 1) * 16];
            let byte_dim = if dim == 256 { 0u8 } else { dim as u8 };
            assert_eq!(entry[0], byte_dim);
            assert_eq!(entry[1], byte_dim);
            assert_eq!(u16::from_le_bytes([entry[4], entry[5]]), 1);
            assert_eq!(u16::from_le_bytes([entry[6], entry[7]]), 32);
            let frame_len = u32::from_le_bytes([entry[8], entry[9], entry[10], entry[11]]) as usize;
            let frame_off = u32::from_le_bytes([entry[12], entry[13], entry[14], entry[15]]) as usize;
            let xor_len = (dim * dim * 4) as usize;
            let and_stride = (((dim + 31) / 32) * 4) as usize;
            let and_len = and_stride * dim as usize;
            assert_eq!(frame_len, 40 + xor_len + and_len);
            assert_eq!(frame_off, expected_offset);
            let bmp = &ico[frame_off..frame_off + 40];
            assert_eq!(u32::from_le_bytes([bmp[0], bmp[1], bmp[2], bmp[3]]), 40);
            assert_eq!(i32::from_le_bytes([bmp[4], bmp[5], bmp[6], bmp[7]]), dim as i32);
            assert_eq!(i32::from_le_bytes([bmp[8], bmp[9], bmp[10], bmp[11]]), (dim * 2) as i32);
            assert_eq!(u16::from_le_bytes([bmp[12], bmp[13]]), 1);
            assert_eq!(u16::from_le_bytes([bmp[14], bmp[15]]), 32);
            expected_offset += frame_len;
        }
        assert_eq!(ico.len(), expected_offset);
    }

    #[test]
    fn win11_taskbar_app_user_model_props_switch_and_reset_default() {
        let exe = Path::new(r"C:\Users\demo\AppData\Local\Lindo\lindo-desktop.exe");
        let ico = Path::new(r"C:\Users\demo\.lindo\app-icons\feather_white.ico");
        let (custom_id, custom_icon, custom_cmd, custom_name) =
            resolve_windows_taskbar_app_user_model_props("feather_white", Some(ico), exe);
        assert_eq!(custom_id, "do.linux.lindo.icon.feather_white");
        assert_eq!(custom_icon, format!("{},0", ico.display()));
        assert_eq!(custom_cmd, format!("\"{}\"", exe.display()));
        assert_eq!(custom_name, "Lindo");

        let (def_id, def_icon, def_cmd, def_name) =
            resolve_windows_taskbar_app_user_model_props("lin_amber", None, exe);
        assert_eq!(def_id, "do.linux.lindo");
        assert_eq!(def_icon, format!("{},0", exe.display()));
        assert_eq!(def_cmd, format!("\"{}\"", exe.display()));
        assert_eq!(def_name, "Lindo");

        let (auto_id, auto_icon, _, _) =
            resolve_windows_taskbar_app_user_model_props("lin_auto", None, exe);
        assert_eq!(auto_id, "do.linux.lindo");
        assert_eq!(auto_icon, format!("{},0", exe.display()));
    }

    #[test]
    fn static_manifest_candidates_do_not_short_circuit_on_stale_pages_cache() {
        let stale_pages = DesktopUpdateInfo {
            current_version: "1.1.73".to_string(),
            latest_version: "1.1.73".to_string(),
            has_update: false,
            arch: "windows-x64".to_string(),
            zip_url: String::new(),
            dmg_url: GITHUB_RELEASES_PAGE.to_string(),
            sha256: String::new(),
            updated_at: "2026-12-19".to_string(),
            notes: Vec::new(),
        };
        let fresh_release = DesktopUpdateInfo {
            current_version: "1.1.73".to_string(),
            latest_version: "1.1.74".to_string(),
            has_update: true,
            arch: "windows-x64".to_string(),
            zip_url: "https://github.com/lucaslus/LinDo/releases/download/v1.1.74/Lindo-1.1.74-windows-x64-setup.exe".to_string(),
            dmg_url: "https://github.com/lucaslus/LinDo/releases/download/v1.1.74/Lindo-1.1.74-windows-x64-setup.exe".to_string(),
            sha256: "a".repeat(64),
            updated_at: "2026-12-20".to_string(),
            notes: vec!["fix".to_string()],
        };
        let picked = select_freshest_desktop_update_candidate(vec![stale_pages.clone(), fresh_release.clone()])
            .expect("should pick freshest");
        assert!(picked.has_update);
        assert_eq!(picked.latest_version, "1.1.74");

        // All stale -> still returns stale only if caller exhausted 302 redirect fallback.
        let picked_stale = select_freshest_desktop_update_candidate(vec![stale_pages.clone()]).expect("stale fallback");
        assert!(!picked_stale.has_update);
        assert_eq!(picked_stale.latest_version, "1.1.73");
    }

    #[test]
    fn with_cache_buster_appends_timestamp_query_cleanly() {
        assert_eq!(
            append_cache_buster_with_ts("https://example.com/update-manifest.json", 12345),
            "https://example.com/update-manifest.json?_t=12345"
        );
        assert_eq!(
            append_cache_buster_with_ts("https://example.com/update-manifest.json?channel=stable", 99),
            "https://example.com/update-manifest.json?channel=stable&_t=99"
        );
    }

    #[test]
    fn windows_in_app_update_installer_arguments() {
        assert_eq!(windows_nsis_update_params(), "/P /UPDATE /R");
        let msi = Path::new(r"C:\tmp\Lindo-1.1.74-windows-x64.msi");
        assert_eq!(
            windows_msi_update_args(msi),
            vec!["/i".to_string(), msi.display().to_string(), "/passive".to_string()]
        );
    }

    #[test]
    fn windows_portable_install_kind_matches_portable_zip_and_never_collides_with_nsis_or_msi() {
        let exe = Path::new(r"D:\Tools\Lindo\lindo-desktop.exe");
        assert_eq!(
            classify_windows_install_kind_with_portable(Some(exe), true, true, true),
            WindowsInstallKind::PortableZip
        );
        assert_eq!(
            classify_windows_install_kind_with_portable(Some(exe), false, true, false),
            WindowsInstallKind::NsisExe
        );
        assert_eq!(
            classify_windows_install_kind_with_portable(Some(exe), false, false, true),
            WindowsInstallKind::Msi
        );

        let sha_exe = "1".repeat(64);
        let sha_msi = "2".repeat(64);
        let sha_zip = "3".repeat(64);
        let sha_arm = "4".repeat(64);
        let sha_mac = "5".repeat(64);
        let release = serde_json::json!({
            "tag_name": "v1.1.75",
            "prerelease": false,
            "draft": false,
            "published_at": "2026-12-20T12:00:00Z",
            "assets": [
                {
                    "name": "Lindo-1.1.75-windows-x64-setup.exe",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.75/Lindo-1.1.75-windows-x64-setup.exe",
                    "digest": format!("sha256:{sha_exe}")
                },
                {
                    "name": "Lindo-1.1.75-windows-x64.msi",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.75/Lindo-1.1.75-windows-x64.msi",
                    "digest": format!("sha256:{sha_msi}")
                },
                {
                    "name": "Lindo-1.1.75-windows-x64-portable.zip",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.75/Lindo-1.1.75-windows-x64-portable.zip",
                    "digest": format!("sha256:{sha_zip}")
                },
                {
                    "name": "Lindo-1.1.75-windows-arm64-portable.zip",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.75/Lindo-1.1.75-windows-arm64-portable.zip",
                    "digest": format!("sha256:{sha_arm}")
                },
                {
                    "name": "Lindo-1.1.75-macos-x64.zip",
                    "browser_download_url": "https://github.com/lucaslus/LinDo/releases/download/v1.1.75/Lindo-1.1.75-macos-x64.zip",
                    "digest": format!("sha256:{sha_mac}")
                }
            ]
        });

        let nsis = parse_github_release_for_desktop_with_sums_and_kind(
            &release, None, None, "1.1.74", "windows", "x64", WindowsInstallKind::NsisExe
        );
        assert!(nsis.zip_url.ends_with("Lindo-1.1.75-windows-x64-setup.exe"));
        assert_eq!(nsis.sha256, sha_exe);

        let msi = parse_github_release_for_desktop_with_sums_and_kind(
            &release, None, None, "1.1.74", "windows", "x64", WindowsInstallKind::Msi
        );
        assert!(msi.zip_url.ends_with("Lindo-1.1.75-windows-x64.msi"));
        assert_eq!(msi.sha256, sha_msi);

        let portable = parse_github_release_for_desktop_with_sums_and_kind(
            &release, None, None, "1.1.74", "windows", "x64", WindowsInstallKind::PortableZip
        );
        assert!(portable.has_update);
        assert!(portable.zip_url.ends_with("Lindo-1.1.75-windows-x64-portable.zip"));
        assert_eq!(portable.sha256, sha_zip);

        let portable_arm = parse_github_release_for_desktop_with_sums_and_kind(
            &release, None, None, "1.1.74", "windows", "arm64", WindowsInstallKind::PortableZip
        );
        assert!(portable_arm.has_update);
        assert!(portable_arm.zip_url.ends_with("Lindo-1.1.75-windows-arm64-portable.zip"));
        assert_eq!(portable_arm.sha256, sha_arm);
    }

    #[test]
    fn resolve_healthy_linux_tmpdir_falls_back_when_primary_unwritable() {
        let base = std::env::temp_dir().join(format!("lindo_tmpdir_test_{}", uuid::Uuid::new_v4().simple()));
        let fallback_base = base.join("fallback_home");
        std::fs::create_dir_all(&fallback_base).unwrap();

        // When primary probe fails (simulating full /tmp tmpfs), create and return fallback runtime-tmp.
        let picked = resolve_healthy_linux_tmpdir_with_probe(&fallback_base, || false);
        assert_eq!(picked, Some(fallback_base.join("runtime-tmp")));
        assert!(fallback_base.join("runtime-tmp").is_dir());

        // When primary probe succeeds, return None so TMPDIR stays untouched.
        assert_eq!(resolve_healthy_linux_tmpdir_with_probe(&fallback_base, || true), None);

        let _ = std::fs::remove_dir_all(&base);
    }

    #[test]
    fn cleanup_stale_stage_files_prunes_directory_safely() {
        let base = std::env::temp_dir().join(format!("lindo_stage_prune_{}", uuid::Uuid::new_v4().simple()));
        let stage = base.join("lindo-download-stage");
        std::fs::create_dir_all(&stage).unwrap();
        let file_path = stage.join("old.part");
        std::fs::write(&file_path, b"stale").unwrap();
        cleanup_stale_files_in_dir(&stage, std::time::Duration::from_secs(0));
        assert!(!file_path.exists());

        // Missing directory must not error or panic.
        cleanup_stale_files_in_dir(&base.join("missing"), std::time::Duration::from_secs(0));
        let _ = std::fs::remove_dir_all(&base);
    }

    #[test]
    fn attachment_redirect_blocks_ipv6_transition_and_nat64_ssrf_ranges() {
        for blocked in [
            "https://[64:ff9b::127.0.0.1]/secret.bin",
            "https://[64:ff9b:1::10.0.0.1]/secret.bin",
            "https://[2002:7f00:0001::1]/secret.bin",
            "https://[2001:0000:4136:e378:8000:63bf:3fff:fdd2]/secret.bin",
            "https://[2001:2::1]/secret.bin",
            "https://[2001:db8::1]/secret.bin",
            "https://[100::1]/secret.bin",
        ] {
            let parsed = url::Url::parse(blocked).unwrap();
            assert!(
                validate_attachment_redirect_url(&parsed).is_err(),
                "expected blocked IPv6 transition/special redirect: {blocked}"
            );
        }
        let public_v6 = url::Url::parse("https://[2606:4700:4700::1111]/asset.zip").unwrap();
        assert!(validate_attachment_redirect_url(&public_v6).is_ok());
    }
