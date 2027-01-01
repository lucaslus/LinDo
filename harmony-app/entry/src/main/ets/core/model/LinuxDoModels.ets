/**
 * LINUX DO / Discourse 严格 ArkTS 数据模型与安全 JSON 解析适配层。
 */
import { LinuxDoEmojiCatalog } from '../site/LinuxDoEmojiCatalog';

export type MainTabKey = 'home' | 'discover' | 'messages' | 'profile';
export type FeedSortKey = 'latest' | 'hot' | 'top' | 'new' | 'unread' | 'follow';
export type LatestFeedSubFilter = 'activity' | 'created' | 'unanswered';
export type TopPeriodKey = 'daily' | 'weekly' | 'monthly' | 'quarterly' | 'yearly' | 'all' | 'custom';
export type MessagesSubTab = 'notifications' | 'pm';
export type NotificationFilterKey = 'all' | 'unread' | 'replies' | 'reactions' | 'mentions' | 'system';
export type PrivateMessageBoxKey = 'inbox' | 'sent' | 'new' | 'unread' | 'archive';

export class CurrentUserProfile {
  id: number = 0;
  username: string = '';
  name: string = '';
  avatarTemplate: string = '';
  animatedAvatar: string = '';
  trustLevel: number = 0;
  title: string = '';
  flairUrl: string = '';
  primaryGroupName: string = '';
  admin: boolean = false;
  moderator: boolean = false;
  canInviteToForum: boolean = false;
  canUseTemplates: boolean = true;
  unreadNotifications: number = 0;
  unreadHighPriorityNotifications: number = 0;
  allUnreadNotificationsCount: number = 0;
  unreadPrivateMessages: number = 0;

  get displayName(): string {
    const trimmedName: string = this.name.trim();
    return trimmedName.length > 0 ? trimmedName : this.username;
  }

  get effectiveUnreadCount(): number {
    return Math.max(
      this.allUnreadNotificationsCount,
      this.unreadNotifications + this.unreadHighPriorityNotifications,
      this.unreadPrivateMessages
    );
  }
}

export class TopicUser {
  id: number = 0;
  username: string = '';
  name: string = '';
  avatarTemplate: string = '';
  animatedAvatar: string = '';
  primaryGroupName: string = '';
  flairUrl: string = '';
  trustLevel: number = -1;
  admin: boolean = false;
  moderator: boolean = false;
}

export class CategoryMeta {
  id: number = 0;
  name: string = '';
  slug: string = '';
  colorHex: string = '0088CC';
  description: string = '';
  topicTemplate: string = '';
  topicCount: number = 0;
  parentCategoryId: number = 0;
  readRestricted: boolean = false;
  subcategories: CategoryMeta[] = [];
}

export class TopicSummary {
  id: number = 0;
  title: string = '';
  fancyTitle: string = '';
  slug: string = '';
  postsCount: number = 1;
  highestPostNumber: number = 1;
  lastReadPostNumber: number = 0;
  replyCount: number = 0;
  views: number = 0;
  likeCount: number = 0;
  categoryId: number = 0;
  categoryName: string = '综合';
  categoryColorHex: string = '0088CC';
  tags: string[] = [];
  excerpt: string = '';
  pinned: boolean = false;
  closed: boolean = false;
  archived: boolean = false;
  unseen: boolean = false;
  unreadPosts: number = 0;
  hasAcceptedAnswer: boolean = false;
  bookmarked: boolean = false;
  archetype: string = '';
  lastPostedAtIso: string = '';
  createdAtIso: string = '';
  originalPoster: TopicUser = new TopicUser();
  participantAvatars: TopicUser[] = [];

  clone(): TopicSummary {
    const c: TopicSummary = new TopicSummary();
    c.id = this.id;
    c.title = this.title;
    c.fancyTitle = this.fancyTitle;
    c.slug = this.slug;
    c.postsCount = this.postsCount;
    c.highestPostNumber = this.highestPostNumber;
    c.lastReadPostNumber = this.lastReadPostNumber;
    c.replyCount = this.replyCount;
    c.views = this.views;
    c.likeCount = this.likeCount;
    c.categoryId = this.categoryId;
    c.categoryName = this.categoryName;
    c.categoryColorHex = this.categoryColorHex;
    c.tags = this.tags.slice();
    c.excerpt = this.excerpt;
    c.pinned = this.pinned;
    c.closed = this.closed;
    c.archived = this.archived;
    c.unseen = this.unseen;
    c.unreadPosts = this.unreadPosts;
    c.hasAcceptedAnswer = this.hasAcceptedAnswer;
    c.bookmarked = this.bookmarked;
    c.archetype = this.archetype;
    c.lastPostedAtIso = this.lastPostedAtIso;
    c.createdAtIso = this.createdAtIso;
    c.originalPoster = this.originalPoster;
    c.participantAvatars = this.participantAvatars.slice();
    return c;
  }
}

export class PostContentSegment {
  kind: 'text' | 'image' | 'code' | 'quote' | 'link' = 'text';
  text: string = '';
  url: string = '';
  alt: string = '';

  constructor(kind: 'text' | 'image' | 'code' | 'quote' | 'link', text: string, url: string = '', alt: string = '') {
    this.kind = kind;
    this.text = text;
    this.url = url;
    this.alt = alt;
  }
}

export class PostReactionChip {
  id: string;
  count: number;

  constructor(id: string, count: number) {
    this.id = id;
    this.count = count;
  }
}

export class PostBoostChip {
  id: number = 0;
  userId: number = 0;
  username: string = '';
  displayName: string = '';
  avatarTemplate: string = '';
  raw: string = '';
  cookedHtml: string = '';
  createdAtIso: string = '';
  canDelete: boolean = false;
}

/**
 * 对齐 Android `BoostInputStats`（`MAX_VISIBLE_LENGTH = 16`, `MAX_EMOJI = 5`）：
 * 每个 `:shortcode:` 计为 1 个可见字符 + 1 个表情，常规字符按 Unicode 码点簇计为 1 个可见字符。
 */
export class BoostInputStats {
  static readonly MAX_BOOST_VISIBLE_LENGTH: number = 16;
  static readonly MAX_BOOST_EMOJI_COUNT: number = 5;

  visibleLength: number;
  emojiCount: number;

  constructor(visibleLength: number, emojiCount: number) {
    this.visibleLength = visibleLength;
    this.emojiCount = emojiCount;
  }

  get isEmpty(): boolean {
    return this.visibleLength === 0;
  }

  get exceedsLength(): boolean {
    return this.visibleLength > BoostInputStats.MAX_BOOST_VISIBLE_LENGTH;
  }

  get exceedsEmojiLimit(): boolean {
    return this.emojiCount > BoostInputStats.MAX_BOOST_EMOJI_COUNT;
  }

  get canSubmit(): boolean {
    return this.visibleLength >= 1 &&
      this.visibleLength <= BoostInputStats.MAX_BOOST_VISIBLE_LENGTH &&
      this.emojiCount <= BoostInputStats.MAX_BOOST_EMOJI_COUNT;
  }

  static compute(raw: string): BoostInputStats {
    const trimmed: string = raw.trim();
    if (trimmed.length === 0) {
      return new BoostInputStats(0, 0);
    }
    let shortcodeCount: number = 0;
    const replaced: string = trimmed.replace(/:[a-zA-Z0-9_+-]{2,36}(?::t\d)?:/g, (): string => {
      shortcodeCount += 1;
      return '\uFFFC';
    });
    const codePoints: number[] = [];
    for (let i = 0; i < replaced.length; i++) {
      const cp: number = replaced.codePointAt(i) ?? 0;
      codePoints.push(cp);
      if (cp > 0xFFFF) {
        i += 1;
      }
    }
    let visibleCount: number = 0;
    let unicodeEmojiCount: number = 0;
    let idx: number = 0;
    while (idx < codePoints.length) {
      const cp: number = codePoints[idx];
      let clusterHasEmoji: boolean = BoostInputStats.isEmojiCodePoint(cp);
      idx += 1;
      while (idx < codePoints.length) {
        const nextCp: number = codePoints[idx];
        if (nextCp === 0xFE0F || nextCp === 0xFE0E || (nextCp >= 0x1F3FB && nextCp <= 0x1F3FF)) {
          if (nextCp === 0xFE0F) {
            clusterHasEmoji = true;
          }
          idx += 1;
        } else if (nextCp === 0x200D && idx + 1 < codePoints.length) {
          const joined: number = codePoints[idx + 1];
          if (BoostInputStats.isEmojiCodePoint(joined)) {
            clusterHasEmoji = true;
          }
          idx += 2;
        } else {
          break;
        }
      }
      visibleCount += 1;
      if (cp !== 0xFFFC && clusterHasEmoji) {
        unicodeEmojiCount += 1;
      }
    }
    return new BoostInputStats(visibleCount, shortcodeCount + unicodeEmojiCount);
  }

  private static isEmojiCodePoint(cp: number): boolean {
    return (cp >= 0x1F000 && cp <= 0x1FAFF) ||
      (cp >= 0x2600 && cp <= 0x27BF) ||
      (cp >= 0x2300 && cp <= 0x23FF) ||
      cp === 0x2B50 ||
      cp === 0x2764 ||
      cp === 0xFE0F;
  }
}

export class PostRevisionModel {
  postId: number = 0;
  currentRevision: number = 2;
  previousRevision: number = 0;
  nextRevision: number = 0;
  versionCount: number = 2;
  username: string = '';
  displayName: string = '';
  avatarTemplate: string = '';
  createdAtIso: string = '';
  editReason: string = '';
  bodyChangesHtml: string = '';
  titleChangesHtml: string = '';
}

export class ReactionUserEntry {
  username: string = '';
  name: string = '';
  avatarTemplate: string = '';
}

export class ReactionUserGroup {
  id: string = '';
  users: ReactionUserEntry[] = [];
}

export class PollOptionModel {
  id: string;
  text: string;
  votes: number;

  constructor(id: string, text: string, votes: number) {
    this.id = id;
    this.text = text;
    this.votes = votes;
  }
}

export class PollModel {
  name: string = 'poll';
  pollType: 'regular' | 'multiple' = 'regular';
  status: string = 'open';
  voters: number = 0;
  options: PollOptionModel[] = [];
  myVotes: string[] = [];
  resultsMode: string = 'always';
}

export class PostItem {
  id: number = 0;
  topicId: number = 0;
  postNumber: number = 1;
  userId: number = 0;
  username: string = '';
  displayName: string = '';
  avatarTemplate: string = '';
  animatedAvatar: string = '';
  primaryGroupName: string = '';
  flairUrl: string = '';
  userTitle: string = '';
  trustLevel: number = -1;
  moderator: boolean = false;
  admin: boolean = false;
  version: number = 1;
  postType: number = 1;
  actionCode: string = '';
  createdAtIso: string = '';
  cookedHtml: string = '';
  segments: PostContentSegment[] = [];
  likeCount: number = 0;
  likedByMe: boolean = false;
  myReactionId: string = '';
  reactions: PostReactionChip[] = [];
  polls: PollModel[] = [];
  replyToPostNumber: number = 0;
  replyToUsername: string = '';
  replyToAvatarTemplate: string = '';
  replyCount: number = 0;
  isAcceptedAnswer: boolean = false;
  canAcceptAnswer: boolean = false;
  bookmarked: boolean = false;
  bookmarkId: number = 0;
  bookmarkName: string = '';
  bookmarkReminderAtIso: string = '';
  isRead: boolean = false;
  canViewEditHistory: boolean = false;
  editReason: string = '';
  yours: boolean = false;
  canLike: boolean = true;
  canEdit: boolean = false;
  canDelete: boolean = false;
  deletedAtIso: string = '';
  boosts: PostBoostChip[] = [];
  canBoost: boolean = false;
  authorBadges: GrantedBadgeItem[] = [];
  userSignature: string = '';

  cloneUpdated(): PostItem {
    const c: PostItem = new PostItem();
    c.id = this.id;
    c.topicId = this.topicId;
    c.postNumber = this.postNumber;
    c.userId = this.userId;
    c.username = this.username;
    c.displayName = this.displayName;
    c.avatarTemplate = this.avatarTemplate;
    c.animatedAvatar = this.animatedAvatar;
    c.primaryGroupName = this.primaryGroupName;
    c.flairUrl = this.flairUrl;
    c.userTitle = this.userTitle;
    c.trustLevel = this.trustLevel;
    c.moderator = this.moderator;
    c.admin = this.admin;
    c.version = this.version;
    c.postType = this.postType;
    c.actionCode = this.actionCode;
    c.createdAtIso = this.createdAtIso;
    c.cookedHtml = this.cookedHtml;
    c.segments = this.segments;
    c.likeCount = this.likeCount;
    c.likedByMe = this.likedByMe;
    c.myReactionId = this.myReactionId;
    c.reactions = this.reactions.slice();
    c.polls = this.polls.slice();
    c.replyToPostNumber = this.replyToPostNumber;
    c.replyToUsername = this.replyToUsername;
    c.replyToAvatarTemplate = this.replyToAvatarTemplate;
    c.replyCount = this.replyCount;
    c.isAcceptedAnswer = this.isAcceptedAnswer;
    c.canAcceptAnswer = this.canAcceptAnswer;
    c.bookmarked = this.bookmarked;
    c.bookmarkId = this.bookmarkId;
    c.bookmarkName = this.bookmarkName;
    c.bookmarkReminderAtIso = this.bookmarkReminderAtIso;
    c.isRead = this.isRead;
    c.canViewEditHistory = this.canViewEditHistory;
    c.editReason = this.editReason;
    c.yours = this.yours;
    c.canLike = this.canLike;
    c.canEdit = this.canEdit;
    c.canDelete = this.canDelete;
    c.deletedAtIso = this.deletedAtIso;
    c.boosts = this.boosts.slice();
    c.canBoost = this.canBoost;
    c.authorBadges = this.authorBadges.slice();
    c.userSignature = this.userSignature;
    return c;
  }
}

export class TopicMapParticipant {
  userId: number = 0;
  username: string = '';
  displayName: string = '';
  avatarTemplate: string = '';
  postCount: number = 1;
}

export class TopicMapLink {
  url: string = '';
  title: string = '';
  domain: string = '';
  clicks: number = 0;
  isInternal: boolean = false;
  isAttachment: boolean = false;
}

export class TopicMapInfo {
  createdAtIso: string = '';
  lastPostedAtIso: string = '';
  participantCount: number = 0;
  participants: TopicMapParticipant[] = [];
  links: TopicMapLink[] = [];
}

export class TopicDetail {
  id: number = 0;
  title: string = '';
  fancyTitle: string = '';
  slug: string = '';
  opUsername: string = '';
  categoryId: number = 0;
  categoryName: string = '';
  categoryColorHex: string = '0088CC';
  tags: string[] = [];
  postsCount: number = 0;
  highestPostNumber: number = 0;
  lastReadPostNumber: number = 0;
  views: number = 0;
  likeCount: number = 0;
  closed: boolean = false;
  archived: boolean = false;
  hasSummary: boolean = false;
  bookmarked: boolean = false;
  bookmarkId: number = 0;
  bookmarkName: string = '';
  bookmarkReminderAtIso: string = '';
  canEditTopic: boolean = false;
  canInviteTo: boolean = false;
  canRemoveAllowedUsers: boolean = false;
  allowedUsers: string[] = [];
  notificationLevel: number = 1;
  acceptedAnswerPostNumber: number = 0;
  hasAcceptedAnswer: boolean = false;
  archetype: string = '';
  streamIds: number[] = [];
  posts: PostItem[] = [];
  relatedTopics: TopicSummary[] = [];
  recommendedTopics: TopicSummary[] = [];
  suggestedTopics: TopicSummary[] = [];
  topicMap: TopicMapInfo | null = null;

  cloneWithPosts(nextPosts: PostItem[]): TopicDetail {
    const copy: TopicDetail = new TopicDetail();
    copy.id = this.id;
    copy.title = this.title;
    copy.slug = this.slug;
    copy.opUsername = this.opUsername;
    copy.categoryId = this.categoryId;
    copy.categoryName = this.categoryName;
    copy.categoryColorHex = this.categoryColorHex;
    copy.tags = this.tags.slice();
    copy.postsCount = this.postsCount;
    copy.highestPostNumber = this.highestPostNumber;
    copy.lastReadPostNumber = this.lastReadPostNumber;
    copy.views = this.views;
    copy.likeCount = this.likeCount;
    copy.closed = this.closed;
    copy.archived = this.archived;
    copy.hasSummary = this.hasSummary;
    copy.bookmarked = this.bookmarked;
    copy.bookmarkId = this.bookmarkId;
    copy.bookmarkName = this.bookmarkName;
    copy.bookmarkReminderAtIso = this.bookmarkReminderAtIso;
    copy.canEditTopic = this.canEditTopic;
    copy.canInviteTo = this.canInviteTo;
    copy.canRemoveAllowedUsers = this.canRemoveAllowedUsers;
    copy.allowedUsers = this.allowedUsers.slice();
    copy.notificationLevel = this.notificationLevel;
    copy.acceptedAnswerPostNumber = this.acceptedAnswerPostNumber;
    copy.hasAcceptedAnswer = this.hasAcceptedAnswer;
    copy.archetype = this.archetype;
    copy.streamIds = this.streamIds.slice();
    copy.posts = nextPosts;
    copy.relatedTopics = this.relatedTopics.slice();
    copy.recommendedTopics = this.recommendedTopics.slice();
    copy.suggestedTopics = this.suggestedTopics.slice();
    copy.topicMap = this.topicMap;
    return copy;
  }
}

export class NotificationItem {
  id: number = 0;
  notificationType: number = 0;
  isPrivateMessage: boolean = false;
  read: boolean = false;
  createdAtIso: string = '';
  topicId: number = 0;
  postNumber: number = 1;
  slug: string = '';
  fancyTitle: string = '';
  actorUsername: string = '';
  actingAvatarTemplate: string = '';
  displayExcerpt: string = '';
  reactionIcon: string = '';
  count: number = 1;
  badgeId: number = 0;
  badgeName: string = '';
  chatChannelId: number = 0;
  chatMessageId: number = 0;
  groupName: string = '';
  customActionLabel: string = '';
}

export class GrantedBadgeItem {
  id: number = 0;
  userBadgeId: number = 0;
  name: string = '';
  description: string = '';
  longDescription: string = '';
  badgeTypeId: number = 3; // 1=gold, 2=silver, 3=bronze
  badgeGroupingId: number = 0;
  badgeGroupingName: string = '';
  /** Per-user earned times (`count` from Discourse user_badges). */
  earnedCount: number = 1;
  /** Site-wide total grants (`grantCount` from Discourse badges metadata). */
  grantCount: number = 0;
  grantedAtIso: string = '';
  iconName: string = '';
  imageUrl: string = '';
  allowTitle: boolean = false;
  granted: boolean = true;
}

export class PublicUserCardModel {
  id: number = 0;
  username: string = '';
  name: string = '';
  avatarTemplate: string = '';
  animatedAvatar: string = '';
  flairUrl: string = '';
  primaryGroupName: string = '';
  trustLevel: number = -1;
  title: string = '';
  statusEmoji: string = '';
  statusDescription: string = '';
  bioExcerpt: string = '';
  location: string = '';
  website: string = '';
  websiteName: string = '';
  createdAtIso: string = '';
  lastSeenAtIso: string = '';
  moderator: boolean = false;
  admin: boolean = false;
  badgeCount: number = 0;
  daysVisited: number = 0;
  timeReadSecs: number = 0;
  topicsEntered: number = 0;
  postsReadCount: number = 0;
  likesReceived: number = 0;
  likesGiven: number = 0;
  topicCount: number = 0;
  postCount: number = 0;
  solvedCount: number = 0;
  isFollowing: boolean = false;
  canFollow: boolean = true;
  canChatUser: boolean = true;
  isSuspended: boolean = false;
  isPermanentlySuspended: boolean = false;
  suspendedAt: string = '';
  suspendedTill: string = '';
  suspendReason: string = '';
  isSilenced: boolean = false;
  isPermanentlySilenced: boolean = false;
  silencedTill: string = '';
  silenceReason: string = '';
  profileHidden: boolean = false;
  inactive: boolean = false;
  featuredBadges: GrantedBadgeItem[] = [];
}

export class UserActivityRow {
  topicId: number = 0;
  postNumber: number = 1;
  title: string = '';
  fancyTitle: string = '';
  excerpt: string = '';
  categoryId: number = 0;
  createdAtIso: string = '';
  username: string = '';
  avatarTemplate: string = '';
  actionType: number = 0;
}

export class BookmarkRowItem {
  id: number = 0;
  bookmarkableId: number = 0;
  bookmarkableType: string = 'Topic';
  topicId: number = 0;
  postNumber: number = 1;
  title: string = '';
  fancyTitle: string = '';
  excerpt: string = '';
  name: string = '';
  reminderAtIso: string = '';
  createdAtIso: string = '';
  username: string = '';
  avatarTemplate: string = '';
}

export class SearchHitItem {
  topicId: number = 0;
  postNumber: number = 1;
  postsCount: number = 1;
  title: string = '';
  blurb: string = '';
  username: string = '';
  avatarTemplate: string = '';
  categoryId: number = 0;
  likeCount: number = 0;
  createdAtIso: string = '';
  visited: boolean = false;
}

export class PollVoterEntry {
  username: string = '';
  name: string = '';
  avatarTemplate: string = '';
}

export class CloudDraftItem {
  draftKey: string = '';
  sequence: number = 0;
  action: string = 'reply';
  title: string = '';
  raw: string = '';
  categoryId: number = 0;
  tags: string[] = [];
  topicId: number = 0;
  replyToPostNumber: number = 0;
  editPostId: number = 0;
  recipients: string = '';
  createdAtIso: string = '';
}

export const STALE_PENDING_SNAPSHOT_MS: number = 90000;
export const MAX_TRACKED_PENDING_TOPICS: number = 150;
const TOP_PAGE_ANCHOR_WINDOW: number = 30;

export class PendingTopicWatermark {
  highestPostNumber: number;
  postsCount: number;

  constructor(highestPostNumber: number, postsCount: number) {
    this.highestPostNumber = highestPostNumber;
    this.postsCount = postsCount;
  }
}

export class PendingFeedSnapshot {
  freshPage0: TopicSummary[] = [];
  seenChanges: Map<number, PendingTopicWatermark> = new Map<number, PendingTopicWatermark>();
  fetchedAtMs: number = 0;
  baselineMaxTopicId: number = 0;
  newTopicsOnly: boolean = false;
}

export class PendingFeedApplyDecision {
  fetchLivePageZero: boolean = false;
  nextTopics: TopicSummary[] = [];
  resetPageToZero: boolean = false;
}

function isWatermarkAheadOfTopic(watermark: PendingTopicWatermark, current: TopicSummary | undefined): boolean {
  if (current === undefined) {
    return true;
  }
  return watermark.highestPostNumber > current.highestPostNumber || watermark.postsCount > current.postsCount;
}

function isTopicAheadOfCurrent(fresh: TopicSummary, current: TopicSummary | undefined): boolean {
  if (current === undefined) {
    return true;
  }
  return fresh.highestPostNumber > current.highestPostNumber || fresh.postsCount > current.postsCount;
}

export function countEffectivePendingTopics(
  snapshot: PendingFeedSnapshot,
  currentTopics: TopicSummary[],
  allowEmptyCurrent: boolean = false
): number {
  if ((!allowEmptyCurrent && currentTopics.length === 0) || snapshot.freshPage0.length === 0 || snapshot.seenChanges.size === 0) {
    return 0;
  }
  const currentById: Map<number, TopicSummary> = new Map<number, TopicSummary>();
  for (let i = 0; i < currentTopics.length; i++) {
    currentById.set(currentTopics[i].id, currentTopics[i]);
  }
  let count: number = 0;
  snapshot.seenChanges.forEach((watermark: PendingTopicWatermark, id: number) => {
    if ((!snapshot.newTopicsOnly || id > snapshot.baselineMaxTopicId) && isWatermarkAheadOfTopic(watermark, currentById.get(id))) {
      count += 1;
    }
  });
  return count;
}

export function evaluatePendingFeedPoll(
  prev: PendingFeedSnapshot,
  currentTopics: TopicSummary[],
  freshPage0: TopicSummary[],
  nowMs: number,
  allowEmptyCurrent: boolean = false,
  newTopicsOnly: boolean = false
): PendingFeedSnapshot {
  let currentMaxId: number = 0;
  for (let i = 0; i < currentTopics.length; i++) {
    if (currentTopics[i].id > currentMaxId) {
      currentMaxId = currentTopics[i].id;
    }
  }
  const resolvedBaselineMaxId: number = prev.baselineMaxTopicId > 0
    ? Math.max(prev.baselineMaxTopicId, currentMaxId)
    : currentMaxId;
  const empty: PendingFeedSnapshot = new PendingFeedSnapshot();
  empty.baselineMaxTopicId = resolvedBaselineMaxId;
  empty.newTopicsOnly = newTopicsOnly;
  if ((!allowEmptyCurrent && currentTopics.length === 0) || freshPage0.length === 0) {
    return empty;
  }
  const currentById: Map<number, TopicSummary> = new Map<number, TopicSummary>();
  for (let i = 0; i < currentTopics.length; i++) {
    currentById.set(currentTopics[i].id, currentTopics[i]);
  }
  const freshById: Map<number, TopicSummary> = new Map<number, TopicSummary>();
  const changedInFresh: TopicSummary[] = [];
  for (let i = 0; i < freshPage0.length; i++) {
    const item: TopicSummary = freshPage0[i];
    freshById.set(item.id, item);
    if (
      !item.pinned &&
      (!newTopicsOnly || item.id > resolvedBaselineMaxId) &&
      isTopicAheadOfCurrent(item, currentById.get(item.id))
    ) {
      changedInFresh.push(item);
    }
  }
  const nextSeen: Map<number, PendingTopicWatermark> = new Map<number, PendingTopicWatermark>();
  prev.seenChanges.forEach((prevWatermark: PendingTopicWatermark, id: number) => {
    if (
      (!newTopicsOnly || id > resolvedBaselineMaxId) &&
      !freshById.has(id) &&
      isWatermarkAheadOfTopic(prevWatermark, currentById.get(id))
    ) {
      nextSeen.set(id, prevWatermark);
    }
  });
  for (let i = 0; i < changedInFresh.length; i++) {
    const item: TopicSummary = changedInFresh[i];
    nextSeen.delete(item.id);
    nextSeen.set(item.id, new PendingTopicWatermark(item.highestPostNumber, item.postsCount));
  }
  if (nextSeen.size === 0) {
    return empty;
  }
  while (nextSeen.size > MAX_TRACKED_PENDING_TOPICS) {
    const iter = nextSeen.keys().next();
    if (iter.done) {
      break;
    }
    nextSeen.delete(iter.value);
  }
  const snap: PendingFeedSnapshot = new PendingFeedSnapshot();
  snap.freshPage0 = freshPage0;
  snap.seenChanges = nextSeen;
  snap.fetchedAtMs = nowMs;
  snap.baselineMaxTopicId = resolvedBaselineMaxId;
  snap.newTopicsOnly = newTopicsOnly;
  return snap;
}

function mergeFreshTopicWithCurrent(fresh: TopicSummary, existing: TopicSummary | undefined): TopicSummary {
  if (existing === undefined) {
    return fresh;
  }
  const copy: TopicSummary = fresh.clone();
  copy.unseen = !existing.unseen ? false : fresh.unseen;
  copy.highestPostNumber = Math.max(fresh.highestPostNumber, existing.highestPostNumber);
  copy.postsCount = Math.max(fresh.postsCount, existing.postsCount);
  copy.lastReadPostNumber = Math.max(fresh.lastReadPostNumber, existing.lastReadPostNumber);
  copy.replyCount = Math.max(fresh.replyCount, existing.replyCount);
  copy.views = Math.max(fresh.views, existing.views);
  copy.likeCount = Math.max(fresh.likeCount, existing.likeCount);
  if (
    !existing.unseen &&
    existing.unreadPosts === 0 &&
    fresh.highestPostNumber <= existing.highestPostNumber &&
    fresh.postsCount <= existing.postsCount
  ) {
    copy.unreadPosts = 0;
  } else if (copy.lastReadPostNumber > 0) {
    copy.unreadPosts = Math.min(fresh.unreadPosts, Math.max(0, copy.highestPostNumber - copy.lastReadPostNumber));
  }
  return copy;
}

export function resolvePendingFeedApply(
  snapshot: PendingFeedSnapshot,
  currentTopics: TopicSummary[],
  nowMs: number
): PendingFeedApplyDecision {
  const decision: PendingFeedApplyDecision = new PendingFeedApplyDecision();
  if (
    snapshot.freshPage0.length === 0 ||
    snapshot.fetchedAtMs <= 0 ||
    nowMs < snapshot.fetchedAtMs ||
    (nowMs - snapshot.fetchedAtMs) >= STALE_PENDING_SNAPSHOT_MS
  ) {
    decision.fetchLivePageZero = true;
    return decision;
  }
  const currentById: Map<number, TopicSummary> = new Map<number, TopicSummary>();
  const topRegularIds: Set<number> = new Set<number>();
  for (let i = 0; i < currentTopics.length; i++) {
    const t: TopicSummary = currentTopics[i];
    currentById.set(t.id, t);
    if (!t.pinned && topRegularIds.size < TOP_PAGE_ANCHOR_WINDOW) {
      topRegularIds.add(t.id);
    }
  }
  const mergedFresh: TopicSummary[] = [];
  let hasUnchangedAnchor: boolean = false;
  for (let i = 0; i < snapshot.freshPage0.length; i++) {
    const fresh: TopicSummary = snapshot.freshPage0[i];
    mergedFresh.push(mergeFreshTopicWithCurrent(fresh, currentById.get(fresh.id)));
    if (
      !fresh.pinned &&
      topRegularIds.has(fresh.id) &&
      !snapshot.seenChanges.has(fresh.id) &&
      !isTopicAheadOfCurrent(fresh, currentById.get(fresh.id))
    ) {
      hasUnchangedAnchor = true;
    }
  }
  if (hasUnchangedAnchor) {
    const freshIds: Set<number> = new Set<number>();
    for (let i = 0; i < mergedFresh.length; i++) {
      freshIds.add(mergedFresh[i].id);
    }
    const combined: TopicSummary[] = mergedFresh.slice();
    for (let i = 0; i < currentTopics.length; i++) {
      if (!freshIds.has(currentTopics[i].id)) {
        combined.push(currentTopics[i]);
      }
    }
    decision.nextTopics = combined;
    decision.resetPageToZero = false;
  } else {
    decision.nextTopics = mergedFresh;
    decision.resetPageToZero = true;
  }
  return decision;
}

export class SearchTagItem {
  name: string;
  count: number;

  constructor(name: string, count: number = 0) {
    this.name = name;
    this.count = count;
  }
}

export class FollowFeedRow {
  topicId: number = 0;
  postNumber: number = 1;
  title: string = '';
  fancyTitle: string = '';
  excerpt: string = '';
  categoryId: number = 0;
  createdAtIso: string = '';
  username: string = '';
  displayName: string = '';
  avatarTemplate: string = '';
}

export class EcosystemPortal {
  id: string;
  title: string;
  subtitle: string;
  url: string;
  requiresAuth: boolean;
  iconName: string;
  iconColorHex: string;

  constructor(
    id: string,
    title: string,
    subtitle: string,
    url: string,
    requiresAuth: boolean,
    iconName: string,
    iconColorHex: string
  ) {
    this.id = id;
    this.title = title;
    this.subtitle = subtitle;
    this.url = url;
    this.requiresAuth = requiresAuth;
    this.iconName = iconName;
    this.iconColorHex = iconColorHex;
  }
}

export const OFFICIAL_PORTALS: EcosystemPortal[] = [
  new EcosystemPortal('connect', 'Connect 中心', '信任等级 / 邮箱 / DeepLX', 'https://connect.linux.do/', true, 'ShieldCheck', '#3B82F6'),
  new EcosystemPortal('badges', '全站徽章墙', '荣誉与成就徽章', 'https://linux.do/badges', false, 'AwardBadge', '#EAB308'),
  new EcosystemPortal('credit', 'Credit 积分', '积分流转与服务认证', 'https://credit.linux.do/', true, 'Coins', '#F59E0B'),
  new EcosystemPortal('cdk', 'CDK 分发', '社区福利领取与发布', 'https://cdk.linux.do/', true, 'Gift', '#EC4899'),
  new EcosystemPortal('hub', 'LD Hub', '生态 AI 与聚合中心', 'https://hub.linux.do/', true, 'Sparkles', '#8B5CF6'),
  new EcosystemPortal('apps', '应用广场', '微应用与本地收藏', 'https://linux.do/apps', false, 'AppsGrid', '#D97706'),
  new EcosystemPortal('wiki', '社区 Wiki', '共建指南与文档库', 'https://wiki.linux.do/', false, 'BookOpen', '#10B981'),
  new EcosystemPortal('idcflare', 'IDC Flare', '云主机与服务器交流', 'https://idcflare.com/', false, 'CloudServer', '#06B6D4'),
  new EcosystemPortal('lottery', 'Lottery 抽奖', '官方楼层开奖工具', 'https://lottery.linux.do/', true, 'Trophy', '#F97316')
];

export const DISCOVER_HOT_TAGS: string[] = [
  '人工智能',
  'OpenAI',
  'Claude',
  'Docker',
  'Linux',
  '开源项目',
  'Cursor',
  'DeepSeek',
  'VPS',
  '自建服务',
  '福利',
  '抽奖'
];

// ============================================================================
// 严格 ArkTS 安全 JSON 读取辅助
// ============================================================================

export function asRecord(val: Object | null | undefined): Record<string, Object> | null {
  if (val === null || val === undefined || typeof val !== 'object' || Array.isArray(val)) {
    return null;
  }
  return val as Record<string, Object>;
}

export function asArray(val: Object | null | undefined): Object[] {
  if (val === null || val === undefined || !Array.isArray(val)) {
    return [];
  }
  return val as Object[];
}

export function readStr(rec: Record<string, Object> | null, key: string, fallback: string = ''): string {
  if (rec === null) {
    return fallback;
  }
  const v: Object | undefined = rec[key];
  if (typeof v === 'string') {
    return v;
  }
  return fallback;
}

export function readNonEmptyStr(rec: Record<string, Object> | null, key: string, fallback: string = ''): string {
  if (rec === null) {
    return fallback;
  }
  const v: Object | undefined = rec[key];
  if (typeof v === 'string' && v.trim().length > 0) {
    return v;
  }
  return fallback;
}

export function readNum(rec: Record<string, Object> | null, key: string, fallback: number = 0): number {
  if (rec === null) {
    return fallback;
  }
  const v: Object | undefined = rec[key];
  if (typeof v === 'number' && Number.isFinite(v)) {
    return v;
  }
  if (typeof v === 'string') {
    const trimmed: string = v.trim();
    if (trimmed.length === 0) {
      return fallback;
    }
    const parsed: number = Number(trimmed);
    if (Number.isFinite(parsed)) {
      return parsed;
    }
  }
  return fallback;
}

export function readPositiveNum(rec: Record<string, Object> | null, key: string, fallback: number = 0): number {
  const n: number = readNum(rec, key, 0);
  return n > 0 ? n : fallback;
}

export function readBool(rec: Record<string, Object> | null, key: string, fallback: boolean = false): boolean {
  if (rec === null) {
    return fallback;
  }
  const v: Object | undefined = rec[key];
  if (typeof v === 'boolean') {
    return v;
  }
  return fallback;
}

export function decodeHtmlEntities(input: string): string {
  if (!input || input.length === 0) {
    return '';
  }
  let s: string = input
    .split('&nbsp;').join(' ')
    .split('&amp;').join('&')
    .split('&lt;').join('<')
    .split('&gt;').join('>')
    .split('&quot;').join('"')
    .split('&#39;').join('\'')
    .split('&apos;').join('\'')
    .split('&hellip;').join('…')
    .split('&mdash;').join('—')
    .split('&ndash;').join('–');

  s = s.replace(/&#(\d+);/g, (_m: string, dec: string): string => {
    const code: number = Number(dec);
    return Number.isFinite(code) && code > 0 && code <= 0x10FFFF ? String.fromCodePoint(code) : '';
  });
  s = s.replace(/&#x([0-9a-fA-F]+);/g, (_m: string, hex: string): string => {
    const code: number = parseInt(hex, 16);
    return Number.isFinite(code) && code > 0 && code <= 0x10FFFF ? String.fromCodePoint(code) : '';
  });
  return s;
}

export function stripHtmlToPlainText(rawHtml: string, preserveBreaks: boolean = false): string {
  if (!rawHtml || rawHtml.length === 0) {
    return '';
  }
  let cleanedHtml: string = rawHtml
    .replace(/<div\b[^>]*class="[^"]*\bmeta\b[^"]*"[^>]*>(?:(?!<\/div>)[\s\S])*<\/div>/gi, '')
    .replace(/<span\b[^>]*class="[^"]*\b(?:informations|filename)\b[^"]*"[^>]*>[\s\S]*?<\/span>/gi, '');
  let text: string = cleanedHtml
    .replace(/<img[^>]*alt="([^"]*)"[^>]*>/gi, (_m: string, alt: string): string => {
      const trimmedAlt: string = alt.trim();
      if (trimmedAlt.length === 0) {
        return '';
      }
      if (trimmedAlt.startsWith(':') && trimmedAlt.endsWith(':')) {
        const uni: string = LinuxDoEmojiCatalog.shortcodeToUnicode(trimmedAlt);
        if (uni.length > 0) {
          return uni;
        }
      }
      return ' ' + trimmedAlt + ' ';
    })
    .replace(/<br\s*\/?>/gi, preserveBreaks ? '\n' : ' ')
    .replace(/<\/(p|div|li|blockquote|h[1-6]|pre|tr)>/gi, preserveBreaks ? '\n' : ' ')
    .replace(/<[^>]+>/g, '');
  text = decodeHtmlEntities(text);
  text = LinuxDoEmojiCatalog.replaceShortcodesInText(text);
  if (preserveBreaks) {
    return text.replace(/\r\n/g, '\n').replace(/\n{3,}/g, '\n\n').trim();
  }
  return text.replace(/\s+/g, ' ').trim();
}

export function parseCookedSegments(cookedHtml: string): PostContentSegment[] {
  const segments: PostContentSegment[] = [];
  if (!cookedHtml || cookedHtml.trim().length === 0) {
    return segments;
  }

  const blockPattern: RegExp = /<pre[^>]*>[\s\S]*?<\/pre>|<blockquote[^>]*>[\s\S]*?<\/blockquote>|<img[^>]+>/gi;
  let cursor: number = 0;
  let match: RegExpExecArray | null = blockPattern.exec(cookedHtml);

  while (match !== null) {
    if (match.index > cursor) {
      const beforeText: string = stripHtmlToPlainText(cookedHtml.slice(cursor, match.index), true);
      if (beforeText.length > 0) {
        segments.push(new PostContentSegment('text', beforeText));
      }
    }
    const token: string = match[0];
    const lower: string = token.toLowerCase();
    if (lower.startsWith('<pre')) {
      const codeText: string = stripHtmlToPlainText(token, true);
      if (codeText.length > 0) {
        segments.push(new PostContentSegment('code', codeText));
      }
    } else if (lower.startsWith('<blockquote')) {
      const quoteText: string = stripHtmlToPlainText(token, true);
      if (quoteText.length > 0) {
        segments.push(new PostContentSegment('quote', quoteText));
      }
    } else if (lower.startsWith('<img')) {
      const isEmoji: boolean = /class="[^"]*\bemoji\b[^"]*"/i.test(token);
      const srcMatch: RegExpExecArray | null = /src="([^"]+)"/i.exec(token);
      const altMatch: RegExpExecArray | null = /alt="([^"]*)"/i.exec(token);
      if (!isEmoji && srcMatch !== null) {
        let imgUrl: string = decodeHtmlEntities(srcMatch[1] ?? '');
        if (imgUrl.toLowerCase().startsWith('upload://')) {
          imgUrl = 'https://linux.do/uploads/short-url/' + imgUrl.slice('upload://'.length);
        } else if (imgUrl.startsWith('//')) {
          imgUrl = 'https:' + imgUrl;
        } else if (imgUrl.startsWith('/')) {
          imgUrl = 'https://linux.do' + imgUrl;
        }
        const alt: string = altMatch !== null ? decodeHtmlEntities(altMatch[1] ?? '') : '';
        segments.push(new PostContentSegment('image', '', imgUrl, alt));
      } else if (isEmoji && altMatch !== null && (altMatch[1] ?? '').trim().length > 0) {
        segments.push(new PostContentSegment('text', (altMatch[1] ?? '').trim()));
      }
    }
    cursor = match.index + token.length;
    match = blockPattern.exec(cookedHtml);
  }

  if (cursor < cookedHtml.length) {
    const tailText: string = stripHtmlToPlainText(cookedHtml.slice(cursor), true);
    if (tailText.length > 0) {
      segments.push(new PostContentSegment('text', tailText));
    }
  }

  if (segments.length === 0) {
    const plain: string = stripHtmlToPlainText(cookedHtml, true);
    if (plain.length > 0) {
      segments.push(new PostContentSegment('text', plain));
    }
  }
  return segments;
}

export function formatRelativeTime(isoString: string): string {
  if (isoString.trim().length === 0) {
    return '';
  }
  const ts: number = Date.parse(isoString);
  if (Number.isNaN(ts)) {
    return '';
  }
  const diffSec: number = Math.max(0, Math.floor((Date.now() - ts) / 1000));
  if (diffSec < 60) {
    return '刚刚';
  }
  const diffMin: number = Math.floor(diffSec / 60);
  if (diffMin < 60) {
    return diffMin.toString() + 'm';
  }
  const diffHour: number = Math.floor(diffMin / 60);
  if (diffHour < 24) {
    return diffHour.toString() + 'h';
  }
  const diffDay: number = Math.floor(diffHour / 24);
  if (diffDay < 30) {
    return diffDay.toString() + 'd';
  }
  const dt: Date = new Date(ts);
  const nowYear: number = new Date().getFullYear();
  if (dt.getFullYear() === nowYear) {
    return (dt.getMonth() + 1).toString() + '月' + dt.getDate().toString() + '日';
  }
  return dt.getFullYear().toString() + '年' + (dt.getMonth() + 1).toString() + '月';
}
