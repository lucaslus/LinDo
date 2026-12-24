// DO NOT ADD LOGIC: pure re-export / forwarding facade during refactor transition.
pub use crate::coordinators::{
    global_chat_read_coordinator, global_notification_read_coordinator,
    ChatChannelSnapshotInput, ChatReadCoordinatorState, NotificationOverlayItemInput,
    NotificationReadCoordinatorState,
};
pub use crate::deeplink::{
    extract_first_shared_in_app_route_url, extract_in_app_route_url, resolve_feature_url,
    CoordinatorPairOutput,
};

#[cfg(test)]
mod tests {
    use super::*;
    use crate::coordinators::CHAT_MAX_PENDING_CHANNELS;

    #[test]
    fn chat_read_coordinator_isolates_owners_caps_entries_and_roundtrips_v1_ledger() {
        let mut coord = ChatReadCoordinatorState::default();
        assert!(!coord.ensure_owner(Some("  Alice ")));
        let (ack1, persist1) = coord.acknowledge_local_read(Some("Alice"), 31, 5001);
        assert!(ack1 && persist1);
        let (ack2, persist2) = coord.acknowledge_local_read(Some("alice"), 32, 6001);
        assert!(ack2 && persist2);

        let exported = coord.export();
        assert_eq!(exported, "v1|alice|31:5001,32:6001||31:5001,32:6001");

        let mut restored = ChatReadCoordinatorState::default();
        restored.restore(Some(&exported));
        assert_eq!(
            restored.snapshot_pending_reads(Some("alice")),
            vec![(31, 5001), (32, 6001)]
        );
        assert_eq!(restored.snapshot_pending_reads(Some("bob")), Vec::new());

        // Channel snapshot clearing main unread marks confirmed and drops pending
        assert!(restored.reconcile_channel_snapshot(
            Some("alice"),
            &[ChatChannelSnapshotInput {
                id: 31,
                unread: 0,
                thread_unread: 0,
                last_id: Some(5001),
                member_read: Some(5000),
            }]
        ));
        assert_eq!(restored.snapshot_pending_reads(Some("alice")), vec![(32, 6001)]);
        assert_eq!(
            restored.snapshot_server_confirmed_through(Some("alice")),
            vec![(31, 5001)]
        );

        // Switching owner clears prior owner ledgers cleanly
        assert!(restored.ensure_owner(Some("bob")));
        assert_eq!(restored.export(), "");
        assert!(restored.snapshot_local_read_through(Some("bob")).is_empty());

        // Capacity bound preserves insertion order and drops oldest
        let mut bounded = ChatReadCoordinatorState::default();
        for ch in 1..=(CHAT_MAX_PENDING_CHANNELS as i32 + 10) {
            bounded.acknowledge_local_read(Some("cap"), ch, ch as i64 * 10);
        }
        let pend = bounded.snapshot_pending_reads(Some("cap"));
        assert_eq!(pend.len(), CHAT_MAX_PENDING_CHANNELS);
        assert_eq!(pend.first().copied(), Some((11, 110)));
        assert_eq!(pend.last().copied(), Some((90, 900)));
    }

    #[test]
    fn notification_read_coordinator_guards_non_authoritative_cache_and_page_zero_exact_unread() {
        let mut coord = NotificationReadCoordinatorState::default();
        assert!(!coord.ensure_owner(Some("Jedilus")));
        let (added1, p1) = coord.acknowledge_single_read(901, true);
        let (added2, p2) = coord.acknowledge_single_read(902, true);
        assert!(added1 && p1 && added2 && p2);
        assert_eq!(coord.adjust_external_server_unread_count(2), 0);
        assert_eq!(coord.adjust_external_server_unread_count(3), 1);

        // Non-authoritative local cache pass MUST NOT delete pending IDs even when read=true
        let (flags_cache, changed_cache) = coord.overlay_notifications(
            &[
                NotificationOverlayItemInput {
                    id: 901,
                    notification_type: 2,
                    read: true,
                    topic_id: 10,
                    post_number: 3,
                    count: 1,
                    confirmed_topic_floor: 0,
                },
                NotificationOverlayItemInput {
                    id: 902,
                    notification_type: 2,
                    read: false,
                    topic_id: 11,
                    post_number: 4,
                    count: 1,
                    confirmed_topic_floor: 0,
                },
            ],
            false,
            false,
            60,
        );
        assert_eq!(flags_cache, vec![true, true]);
        assert!(!changed_cache);
        assert_eq!(coord.snapshot_pending_ids(), vec![901, 902]);

        // Topic floor auto-read marks unread notification read and queues pending mark-read
        let (flags_floor, changed_floor) = coord.overlay_notifications(
            &[NotificationOverlayItemInput {
                id: 903,
                notification_type: 2,
                read: false,
                topic_id: 50,
                post_number: 8,
                count: 1,
                confirmed_topic_floor: 9,
            }],
            true,
            false,
            60,
        );
        assert_eq!(flags_floor, vec![true]);
        assert!(changed_floor);
        assert_eq!(coord.snapshot_pending_ids(), vec![901, 902, 903]);

        // Export & restore v1 5-part and legacy 4-part formats
        let exported = coord.export();
        let mut restored = NotificationReadCoordinatorState::default();
        restored.restore(Some(&exported));
        assert_eq!(restored.snapshot_pending_ids(), vec![901, 902, 903]);
        assert!(restored.is_locally_read(903));

        restored.restore(Some("v1|jedilus|10,11|12"));
        assert_eq!(restored.snapshot_pending_ids(), vec![12]);
        assert!(restored.is_locally_read(12));
        assert_eq!(restored.adjust_external_server_unread_count(5), 4);

        // Page-0 < 60 exact unread calculation
        assert_eq!(
            NotificationReadCoordinatorState::resolve_authoritative_unread_count(&[false, true], 18, 60),
            1
        );
        // v1.1.73: PM notifications are excluded from regular notification unread count
        assert_eq!(
            NotificationReadCoordinatorState::resolve_authoritative_unread_count_with_pm(
                &[false, false, true],
                &[true, false, false],
                18,
                60
            ),
            1
        );
        assert!(NotificationReadCoordinatorState::is_auto_readable_by_topic_floor(10, 2, 1, 7));
        let full_unread_page = vec![false; 60];
        assert_eq!(
            NotificationReadCoordinatorState::resolve_authoritative_unread_count(
                &full_unread_page,
                75,
                60
            ),
            75
        );
        let full_page_all_pm_plus_one_read = {
            let mut reads = vec![false; 60];
            reads[59] = true;
            reads
        };
        let pm_flags = vec![true; 60];
        assert_eq!(
            NotificationReadCoordinatorState::resolve_authoritative_unread_count_with_pm(
                &full_page_all_pm_plus_one_read,
                &pm_flags,
                12,
                60
            ),
            0
        );
    }

    #[test]
    fn deep_link_policy_matches_android_allow_and_reject_rules() {
        assert_eq!(
            extract_in_app_route_url(Some("https://linux.do/t/topic-slug/12345/18")),
            Some("https://linux.do/t/topic-slug/12345/18".to_string())
        );
        assert_eq!(
            extract_in_app_route_url(Some("https://www.linux.do/t/12345?u=neo")),
            Some("https://linux.do/t/12345?u=neo".to_string())
        );
        assert_eq!(
            extract_in_app_route_url(Some("https://www.linux.do/tags/c/develop/4/rust")),
            Some("https://linux.do/tags/c/develop/4/rust".to_string())
        );
        assert_eq!(
            extract_in_app_route_url(Some("https://linux.do/badges")),
            Some("https://linux.do/badges".to_string())
        );
        assert_eq!(
            extract_in_app_route_url(Some("lindo://go/connect")),
            Some("lindo://go/connect".to_string())
        );
        assert_eq!(
            extract_in_app_route_url(Some("lindo://go/t/5566")),
            Some("https://linux.do/t/5566".to_string())
        );

        for blocked in [
            "https://linux.do/user-api-key/new?client_id=abc",
            "https://linux.do/login",
            "https://linux.do/session/sso",
            "https://linux.do/challenge",
            "https://linux.do/t/topic/12345?web=1",
            "https://linux.do/t/topic/12345?u=neo&web=1",
            "https://linux.do/t/topic/12345#lindo-verify",
            "https://linux.do/",
            "https://linux.do/t/..%2Fuser-api-key/new",
            "http://linux.do/t/12345",
            "https://connect.linux.do/t/12345",
            "https://evil-linux.do/t/12345",
            "https://example.com/t/12345",
            "lindo://auth_redirect?payload=xyz",
            "discourse://auth_redirect?payload=xyz",
        ] {
            assert_eq!(
                extract_in_app_route_url(Some(blocked)),
                None,
                "expected deep link to be rejected: {blocked}"
            );
        }

        assert_eq!(
            resolve_feature_url("https://lucaslus.github.io/LinDo/go/network/"),
            Some("lindo://go/network".to_string())
        );
        assert_eq!(
            resolve_feature_url("https://linux.do/t/topic/12345/2#lindo-go-beta"),
            Some("lindo://go/beta".to_string())
        );

        assert_eq!(
            extract_first_shared_in_app_route_url(Some(
                "推荐好帖：《Rust 实践》https://linux.do/t/rust/12345/2），快看看！"
            )),
            Some("https://linux.do/t/rust/12345/2".to_string())
        );
        assert_eq!(
            extract_first_shared_in_app_route_url(Some(
                "忽略外链 https://example.com/foo 然后打开 (lindo://go/connect)!"
            )),
            Some("lindo://go/connect".to_string())
        );
        assert_eq!(
            extract_first_shared_in_app_route_url(Some("https://linux.do/login?next=/t/123")),
            None
        );
    }
}
