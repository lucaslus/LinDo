package do_.linux.lindo.core

import do_.linux.lindo.core.links.AndroidDeepLinkPolicy
import do_.linux.lindo.core.model.UserNotificationItem
import do_.linux.lindo.core.network.ChatChannel
import do_.linux.lindo.core.network.ChatReadCoordinator
import do_.linux.lindo.core.network.NotificationReadCoordinator
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class LindoCoreJniContractTest {

    @AfterTest
    fun cleanUp() {
        ChatReadCoordinator.onPersist = null
        NotificationReadCoordinator.onPersist = null
        ChatReadCoordinator.clear()
        NotificationReadCoordinator.clear()
    }

    @Test
    fun jniHostSharedLibraryLoadsWhenRequiredAndMatchesQrV2Contract() {
        val requireJni = System.getenv("LINDO_REQUIRE_CORE_JNI") == "1"
        if (requireJni) {
            assertTrue(
                NativeLindoCoreBridge.loaded,
                "Expected NativeLindoCoreBridge JNI library to load when LINDO_REQUIRE_CORE_JNI=1 (err=${NativeLindoCoreBridge.loadError})"
            )
        }
        if (!NativeLindoCoreBridge.loaded) {
            return
        }

        val encoded = NativeLindoCoreBridge.callSync(
            "encode_qr_login_uri",
            buildJsonObject {
                put("apiKey", "ak_jni_test")
                put("otp", "otp_jni_123")
                put("username", "lucas")
                put("expiresAtEpochMs", 4_102_444_800_000L)
            }
        )?.jsonPrimitive?.content
        assertTrue(encoded != null && encoded.startsWith("lindo://qr-login?v=2&"))

        val parsed = NativeLindoCoreBridge.callSync(
            "parse_qr_login_uri",
            buildJsonObject {
                put("uri", encoded)
                put("nowMs", 1_765_900_000_000L)
            }
        )?.jsonObject
        assertEquals("lucas", parsed?.get("username")?.jsonPrimitive?.content)
        assertEquals("ak_jni_test", parsed?.get("apiKey")?.jsonPrimitive?.content)
    }

    @Test
    fun chatAndNotificationCoordinatorsPreserveV1LedgerAndAuthoritativeOverlaysOverJni() {
        var persistedChat = ""
        var persistedNotif = ""
        ChatReadCoordinator.clear()
        NotificationReadCoordinator.clear()
        ChatReadCoordinator.onPersist = { persistedChat = it }
        NotificationReadCoordinator.onPersist = { persistedNotif = it }

        ChatReadCoordinator.ensureOwner("Jedilus")
        assertTrue(ChatReadCoordinator.acknowledgeLocalRead("jedilus", 31, 5001L))
        assertTrue(ChatReadCoordinator.acknowledgeLocalRead("jedilus", 32, 6001L))
        assertEquals(listOf(31 to 5001L, 32 to 6001L), ChatReadCoordinator.snapshotPendingReads("jedilus"))
        assertEquals("v1|jedilus|31:5001,32:6001||31:5001,32:6001", persistedChat)

        ChatReadCoordinator.reconcileChannelSnapshot(
            "jedilus",
            listOf(ChatChannel(id = 31, title = "c1", direct = true, unread = 0, lastId = 5001L, memberRead = 5000L))
        )
        assertEquals(listOf(32 to 6001L), ChatReadCoordinator.snapshotPendingReads("jedilus"))
        assertEquals(mapOf(31 to 5001L), ChatReadCoordinator.snapshotServerConfirmedThrough("jedilus"))

        NotificationReadCoordinator.ensureOwner("Jedilus")
        assertTrue(NotificationReadCoordinator.acknowledgeSingleRead(901, wasUnreadOnServer = true))
        val overlaid = NotificationReadCoordinator.overlayNotifications(
            items = listOf(
                UserNotificationItem(id = 901, notificationType = 2, read = false, createdAtText = "1m", topicId = 10, postNumber = 2, title = "A"),
                UserNotificationItem(id = 902, notificationType = 2, read = false, createdAtText = "1m", topicId = 11, postNumber = 3, count = 1, title = "B")
            ),
            fromAuthoritativeServerPayload = true,
            isAuthoritativePageZero = true,
            confirmedFloorForTopic = { topicId -> if (topicId == 11) 4 else 0 }
        )
        assertTrue(overlaid.all { it.read })
        assertEquals(listOf(901, 902), NotificationReadCoordinator.snapshotPendingIds())
        assertEquals(0, NotificationReadCoordinator.adjustExternalServerUnreadCount(2))
        assertEquals(1, NotificationReadCoordinator.adjustExternalServerUnreadCount(3))
        assertTrue(persistedNotif.startsWith("v1|jedilus|"))

        assertEquals("https://linux.do/t/5566", AndroidDeepLinkPolicy.extractInAppRouteUrl("lindo://go/t/5566"))
        assertEquals("lindo://go/connect", AndroidDeepLinkPolicy.extractInAppRouteUrl("lindo://go/connect"))
        assertNull(AndroidDeepLinkPolicy.extractInAppRouteUrl("https://linux.do/t/..%2Fuser-api-key/new"))
        assertNull(AndroidDeepLinkPolicy.extractInAppRouteUrl("https://linux.do/login"))
        assertFalse(NotificationReadCoordinator.isLocallyRead(999999))
    }
}
