import { asArray, asRecord, readBool, readNum, readStr } from '../model/LinuxDoModels';

/**
 * Discourse Chat 私聊频道未读快照解析器（1:1 对齐 Android `DirectChatUnread.kt`）。
 */
export class DirectChatUnread {
  static parseDirectChatUnread(root: Record<string, Object> | null, currentUserId: number): boolean {
    if (root === null) {
      return false;
    }
    const channels: Object[] = asArray(root['direct_message_channels']);
    if (channels.length === 0) {
      return false;
    }

    const trackingObj: Record<string, Object> | null = asRecord(root['tracking']);
    const channelTracking: Record<string, Object> | null =
      trackingObj !== null ? asRecord(trackingObj['channel_tracking']) : null;

    for (let i = 0; i < channels.length; i++) {
      const ch: Record<string, Object> | null = asRecord(channels[i]);
      if (ch === null) {
        continue;
      }
      const chId: number = readNum(ch, 'id', 0);
      if (chId <= 0) {
        continue;
      }
      const meta: Record<string, Object> | null = asRecord(ch['meta']);
      const chatable: Record<string, Object> | null = asRecord(ch['chatable']);
      if (DirectChatUnread.isMuted(ch, meta, chatable, currentUserId)) {
        continue;
      }
      const trackEntry: Record<string, Object> | null =
        channelTracking !== null ? asRecord(channelTracking[chId.toString()]) : null;
      const trackTarget: Record<string, Object> | null =
        trackEntry !== null ? trackEntry : asRecord(ch['tracking']);
      if (trackTarget !== null) {
        const unread: number = readNum(trackTarget, 'unread_count', 0);
        const threadUnread: number = readNum(trackTarget, 'watched_threads_unread_count', 0);
        if (unread > 0 || threadUnread > 0) {
          return true;
        }
      }
    }
    return false;
  }

  private static isMuted(
    ch: Record<string, Object>,
    meta: Record<string, Object> | null,
    chatable: Record<string, Object> | null,
    currentUserId: number
  ): boolean {
    const topMuted: Object | undefined = ch['current_user_membership'];
    const mem: Record<string, Object> | null = asRecord(topMuted);
    if (mem !== null && readBool(mem, 'muted', false)) {
      return true;
    }
    if (meta !== null && readBool(meta, 'muted', false)) {
      return true;
    }
    const memberships: Object[] = asArray(chatable !== null ? chatable['users'] : null);
    for (let i = 0; i < memberships.length; i++) {
      const u: Record<string, Object> | null = asRecord(memberships[i]);
      if (u !== null && readNum(u, 'id', 0) === currentUserId) {
        if (readBool(u, 'muted', false)) {
          return true;
        }
      }
    }
    const chMuted: string = readStr(ch, 'notification_level', '');
    return chMuted === 'never';
  }
}
