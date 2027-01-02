// @contract
// Owned state:    none (thin Compose effect bridging unread counts & OS-notification click routing)
// Inputs/Events:  LinDoLocalMessageNotificationEffect
// Forbidden:      duplicating unread delta/cooldown policy in Compose; keep LinDoApp bytecode slim
// Log tag:        [ui.messages.local_notify]
// Targeted test:  scripts/fast-verify.sh --compose-only

package do_.linux.lindo.ui.messages

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import do_.linux.lindo.core.connect.UserPresenceService
import do_.linux.lindo.core.copy.MessagesSubTab
import do_.linux.lindo.core.network.LinuxDoRepository
import do_.linux.lindo.core.notify.LivePushNotificationMeta
import do_.linux.lindo.core.notify.LocalMessageNotificationBridge
import do_.linux.lindo.ui.CommunityPage
import do_.linux.lindo.ui.navigation.MainTab

@Composable
internal fun LinDoLocalMessageNotificationEffect(
    isAuthorized: Boolean,
    homeReady: Boolean,
    username: String,
    notificationCount: Int,
    pmUnreadCount: Int,
    chatUnreadCount: Int,
    forumReady: Boolean,
    chatReady: Boolean,
    unreadSyncGeneration: Long,
    latestPushNotification: LivePushNotificationMeta? = null,
    currentTab: MainTab,
    messagesSubTab: MessagesSubTab,
    communityPage: CommunityPage?,
    onOpenMessagesRoute: (MessagesSubTab) -> Unit
) {
    val latestOpenRoute by rememberUpdatedState(onOpenMessagesRoute)
    val notificationsEnabled = do_.linux.lindo.ui.CommunityCustomization.preferences.enableMessageNotifications

    var activeOwner by remember { mutableStateOf("") }
    var lastEvaluatedPushSeq by remember { mutableStateOf(0L) }

    LaunchedEffect(isAuthorized, homeReady, notificationsEnabled) {
        if (isAuthorized && homeReady && notificationsEnabled) {
            LocalMessageNotificationBridge.onRequestPermissionIfNeeded?.invoke()
        }
    }

    LaunchedEffect(
        isAuthorized,
        homeReady,
        notificationsEnabled,
        username,
        notificationCount,
        pmUnreadCount,
        chatUnreadCount,
        forumReady,
        chatReady,
        unreadSyncGeneration,
        latestPushNotification?.seq ?: 0L,
        currentTab,
        messagesSubTab,
        communityPage
    ) {
        val cleanOwner = username.trim()
        if (!isAuthorized || cleanOwner.isEmpty()) {
            lastEvaluatedPushSeq = 0L
            if (activeOwner.isNotEmpty()) {
                activeOwner = ""
                LocalMessageNotificationBridge.reset()
            }
            return@LaunchedEffect
        }
        if (!homeReady) return@LaunchedEffect
        val ownerLower = cleanOwner.lowercase()
        activeOwner = cleanOwner
        val activeSurface = when {
            communityPage == CommunityPage.CHAT -> "messages_chat"
            currentTab != MainTab.MESSAGES -> "other"
            messagesSubTab == MessagesSubTab.CHAT -> "messages_chat"
            messagesSubTab == MessagesSubTab.PRIVATE_MESSAGES -> "messages_pm"
            else -> "messages_notifications"
        }
        val cachedNotif = if (notificationCount > 0) {
            LinuxDoRepository.getCachedRecentNotifications(cleanOwner)
                .firstOrNull { !it.read && !it.isPrivateMessage }
        } else {
            null
        }
        val pushNotif = if (notificationCount > 0) {
            latestPushNotification?.takeIf { it.owner == ownerLower }
        } else {
            null
        }
        val usePush = pushNotif != null && (cachedNotif == null || pushNotif.id > cachedNotif.id.toLong())
        val latestId = if (usePush) pushNotif!!.id else (cachedNotif?.id?.toLong() ?: 0L)
        val latestActor = if (usePush) pushNotif!!.actor else cachedNotif?.actorUsername.orEmpty()
        val latestTitle = if (usePush) pushNotif!!.title else cachedNotif?.title.orEmpty()
        val fromLivePush = usePush && pushNotif!!.seq > lastEvaluatedPushSeq
        if (pushNotif != null && pushNotif.seq > lastEvaluatedPushSeq) {
            lastEvaluatedPushSeq = pushNotif.seq
        }
        LocalMessageNotificationBridge.evaluateAndDeliver(
            owner = cleanOwner,
            notifications = notificationCount,
            privateMessages = pmUnreadCount,
            chatUnread = chatUnreadCount,
            appInForeground = UserPresenceService.isForeground,
            activeSurface = activeSurface,
            enabled = notificationsEnabled,
            forumReady = forumReady,
            chatReady = chatReady,
            latestNotificationId = latestId,
            latestActor = latestActor,
            latestTitle = latestTitle,
            fromLivePush = fromLivePush
        )
    }

    val pendingRoute by LocalMessageNotificationBridge.pendingOpenMessagesRouteTab.collectAsState()
    LaunchedEffect(pendingRoute, isAuthorized, homeReady) {
        val raw = pendingRoute ?: return@LaunchedEffect
        if (!isAuthorized || !homeReady) return@LaunchedEffect
        val consumed = LocalMessageNotificationBridge.consumeOpenMessagesRoute(raw) ?: return@LaunchedEffect
        val targetSubTab = when (consumed) {
            "pm" -> MessagesSubTab.PRIVATE_MESSAGES
            "chat" -> MessagesSubTab.CHAT
            else -> MessagesSubTab.NOTIFICATIONS
        }
        latestOpenRoute(targetSubTab)
    }
}
