// @contract
// Owned state:    none (pure session/storage DTO models & cookie snapshot helper)
// Inputs/Events:  accountCookieSnapshot, ReadHistoryEntry, LocalDraftEntry, SavedAccountEntry, PendingBrowserOAuth, StoredPreferencesSnapshot
// Forbidden:      direct AssetStore or Preferences I/O
// Log tag:        [harmony.storage.models]
// Targeted test:  bash scripts/run_harmony_tests.sh --local

import { AppearanceMode, BrandThemeKey, ColorSchemePreset } from '../theme/LinDoPalette';

// Only the forum session can be restored from disk. Browser-scoped cookies stay in ArkWeb.
export function accountCookieSnapshot(raw: string): string {
  const entries: string[] = raw.split(';');
  const saved: string[] = [];
  for (let i = 0; i < entries.length; i++) {
    const part: string = entries[i].trim();
    if ((part.startsWith('_t=') || part.startsWith('_forum_session=')) &&
      part.slice(part.indexOf('=') + 1).trim().length > 0 && !/[\r\n]/.test(part)) {
      saved.push(part);
    }
  }
  return saved.join('; ');
}

export class ReadHistoryEntry {
  topicId: number = 0;
  title: string = '';
  categoryName: string = '';
  lastFloor: number = 1;
  visitedAtMs: number = 0;
}

export class LocalDraftEntry {
  draftKey: string = '';
  owner: string = '';
  action: string = 'reply';
  title: string = '';
  raw: string = '';
  categoryId: number = 0;
  tags: string[] = [];
  topicId: number = 0;
  replyToPostNumber: number = 0;
  editPostId: number = 0;
  recipients: string = '';
  updatedAtMs: number = 0;
}

export class SavedAccountEntry {
  username: string = '';
  displayName: string = '';
  avatarTemplate: string = '';
  trustLevel: number = 0;
  primaryGroupName: string = '';
  cookies: string = '';
  lastViewedFloors: string = '';
  savedAtMs: number = 0;
  needsLogin: boolean = false;
}

export class PendingBrowserOAuth {
  privateKeyPem: string = '';
  nonce: string = '';
  createdAtMs: number = 0;

  constructor(privateKeyPem: string = '', nonce: string = '', createdAtMs: number = 0) {
    this.privateKeyPem = privateKeyPem;
    this.nonce = nonce;
    this.createdAtMs = createdAtMs;
  }
}

export type GuestChoice = 'welcome' | 'browse' | 'expired';

export class StoredPreferencesSnapshot {
  appearance: AppearanceMode = 'system';
  themeKey: BrandThemeKey = 'WARM_ORANGE';
  colorSchemePreset: ColorSchemePreset = 'lindo_default';
  lightweight: boolean = false;
  fontScaleIndex: number = 2;
  guestEntered: boolean = false;
  guestChoice: GuestChoice = 'welcome';
  lastUsername: string = '';
  isCompactFeed: boolean = true;
  wideSplitEnabled: boolean = true;
  splitFraction: number = 0.5;
  enableAnimations: boolean = false;
  hideMascot: boolean = false;
  showHomeMotto: boolean = false;
  defaultFeedSort: string = 'latest';
  autoOpenFirstTopic: boolean = false;
  keepOpenTopics: boolean = false;
  rememberReadingFloor: boolean = true;
  expandFloorRepliesByDefault: boolean = false;
  flatPostStreamLayout: boolean = false;
  showExactPostTime: boolean = false;
  compactAdjacentReplyQuote: boolean = true;
  quickImmersiveReader: boolean = false;
  defaultImmersiveReader: boolean = false;
  quickSilentBookmark: boolean = false;
  showPostSignatures: boolean = true;
  playAnimatedSignatures: boolean = true;
  readerFontFamily: string = 'sans';
  readerFontStep: number = 0;
  readerWidthMode: string = 'standard';
  readerPaperMode: string = 'theme';
  lockPhonePortrait: boolean = false;
  floatingRefreshButton: boolean = false;
  floatingRefreshOnRight: boolean = true;
  floatingRefreshYRatio: number = 0.82;
  verticalFloorScrubber: boolean = true;
  openExternalLinksInAppTab: boolean = true;
  pendingFeedNewTopicsOnly: boolean = false;
  showFeedCreatedTime: boolean = false;
  showFeedBookmarkBadge: boolean = false;
  showFeedTopicExcerpt: boolean = false;
  hideAvatars: boolean = false;
  focusScrollAutoHide: boolean = false;
  enableMessageNotifications: boolean = true;
  chatRich: boolean = true;
  navOrder: string = 'HOME,DISCOVER,PUBLISH,MESSAGES,PROFILE';
  discoverSectionOrder: string = 'HOT_TOPICS,CATEGORIES,TAGS,ECOSYSTEM';
  echRoutingMode: string = 'smart_auto';
  appIconArtwork: string = 'emblem_auto';
  appIconBg: string = 'system';
}

export class AssetReadOutcome {
  value: string;
  transientFailure: boolean;

  constructor(value: string, transientFailure: boolean) {
    this.value = value;
    this.transientFailure = transientFailure;
  }
}
