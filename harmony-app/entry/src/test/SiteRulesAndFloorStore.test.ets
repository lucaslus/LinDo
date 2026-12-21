import { LinuxDoEmojiCatalog } from '../main/ets/core/site/LinuxDoEmojiCatalog';
import { chatBottomInsetVp, shouldUseWideSplitLayout } from '../main/ets/state/AppState';
import { resolveAvatarUrl } from '../main/ets/core/theme/LinDoPalette';
import { describe, beforeEach, it, expect } from '@ohos/hypium';
import {
  ExternalUrlAssessment,
  ExternalUrlSafetyTier,
  ForumSpecialEmbedSpec,
  LinuxDoInternalRoute,
  LinuxDoSiteRules,
} from '../main/ets/core/site/LinuxDoSiteRules';
import {
  TopicLastViewedFloorStore,
  TopicOpenFloorResolution,
} from '../main/ets/core/site/TopicLastViewedFloorStore';
import {
  PendingFeedApplyDecision,
  PendingFeedSnapshot,
  PostItem,
  STALE_PENDING_SNAPSHOT_MS,
  TopicDetail,
  TopicSummary,
  countEffectivePendingTopics,
  evaluatePendingFeedPoll,
  resolvePendingFeedApply,
} from '../main/ets/core/model/LinuxDoModels';
import {
  ChatAttachment,
  ChatChannel,
  ChatMessage,
  ChatRuntimeStore,
  messageBadgeTotal,
  DirectChatSnapshot,
  DirectChatUnread,
  expandChatDateTags,
  mergeChatArrival,
  normalizeChatUploadUrl,
  parseChatMessages,
} from '../main/ets/core/network/DirectChatUnread';
import { FeatureLinks, NativeFeature } from '../main/ets/core/links/FeatureLinks';
import { DiagnosticLogger, diagnosticRangeIncludes } from '../main/ets/core/diagnostics/DiagnosticLogger';
import {
  hasUnfinishedUploadPlaceholder,
  MarkdownUploadController,
  stripUnfinishedUploadPlaceholders,
} from '../main/ets/core/compose/ComposerUploadGuard';
import {
  BookmarkTagHistoryStore,
  ParsedBookmarkName,
  parseBookmarkName,
  serializeBookmarkName,
} from '../main/ets/core/site/BookmarkTagStore';
import { PinnedTopicEntry, PinnedTopicsStore } from '../main/ets/core/site/PinnedTopicsStore';
import {
  AnimatedSignatureSlotPool,
  NormalizedPostSignature,
  SIGNATURE_SAFE_HTTPS_BASE_URL,
  SIGNATURE_DOCUMENT_URL,
  signatureLoadFailed,
  isSignatureSvgDocument,
  buildSignatureWebViewDocument,
  isAllowedSignatureSubresourceUrl,
  isAllowedSignatureWebViewRequestUrl,
  normalizeAndClassifySignature,
} from '../main/ets/core/render/PostSignatureClassifier';
import {
  TopicBackStackEntry,
  TopicReaderBackStack,
} from '../main/ets/core/site/TopicReaderBackStack';
import { TopicExportEngine } from '../main/ets/core/export/TopicExportEngine';
import {
  HarmonyDeepLinkPolicy,
  HarmonyOrientationPolicy,
  MINI_APP_SERVICES,
  MiniAppLibrary,
  SavedMiniApp,
  WIKI_GUIDE_ENTRIES,
  parseMiniAppLinkOnly,
  parseSavedMiniApp,
} from '../main/ets/core/links/DeepLinkPolicy';
import { describeCircuitBreakerRecovery } from '../main/ets/core/network/WebBridgeContract';

function makeTopic(id: number, postsCount: number, highestPostNumber: number, pinned: boolean = false): TopicSummary {
  const t: TopicSummary = new TopicSummary();
  t.id = id;
  t.title = `Topic #${id}`;
  t.postsCount = postsCount;
  t.highestPostNumber = highestPostNumber;
  t.pinned = pinned;
  return t;
}

export default function siteRulesAndFloorStoreTest(): void {
  describe('SiteRulesAndFloorStoreSuite', () => {
    beforeEach(() => {
      TopicLastViewedFloorStore.clear(false);
    });

    it('search_opensSharedTopicsFloorsAndPermalinks', 0, () => {
      const bare = LinuxDoSiteRules.parseInternalRoute('https://linux.do/t/12345/8');
      expect(bare?.topicId).assertEqual(12345);
      expect(bare?.postNumber).assertEqual(8);
      const shared = LinuxDoSiteRules.pastedTopicLink('看这个【帖子】(linux.do/t/中文/12345?u=test#post_42)。');
      expect(shared?.topicId).assertEqual(12345);
      expect(shared?.postNumber).assertEqual(42);
      expect(LinuxDoSiteRules.pastedTopicLink('//www.linux.do/t/123/last')?.postNumber).assertEqual(999999);
      expect(LinuxDoSiteRules.pastedTopicLink('详情：https://linux.do/p/888。')?.postId).assertEqual(888);
      expect(LinuxDoSiteRules.pastedTopicLink('linux.do/t/99/7#post_8')?.postNumber).assertEqual(7);
    });

    it('search_doesNotNavigateLookalikesOrForeignPaths', 0, () => {
      const blocked: string[] = ['https://notlinux.do/t/20', 'https://fake.linux.do/t/20', 'user@linux.do/t/20',
        'https://example.org/linux.do/t/20', 'linux.do/t/0', 'linux.do/t/100/xyz', 'linux.do/p/2147483648',
        'linux.do:8181/t/8', 'linux.do/t/100/200/300', 'linux.do/u/someone'];
      blocked.forEach((text: string) => {
        expect(LinuxDoSiteRules.pastedTopicLink(text) === null).assertTrue();
      });
    });

    it('chat_resizeConsumesKeyboardAndOnlyAppliesSafeInsetWhenClosed', 0, () => {
      expect(chatBottomInsetVp(0, 28, 10)).assertEqual(38);
      expect(chatBottomInsetVp(322, 28, 10)).assertEqual(8);
      expect(chatBottomInsetVp(401, 28, 12)).assertEqual(8);
      expect(chatBottomInsetVp(0, 0, 12)).assertEqual(12);
    });

    it('splitLayoutMatchesAndroidOnPhonesFoldablesAndTablets', 0, () => {
      // Portrait windows stay single-pane to prevent cramped 320-420vp split columns (LD-101)
      expect(shouldUseWideSplitLayout(326, 326)).assertFalse(); // Pura X outer 1:1 square
      expect(shouldUseWideSplitLayout(390, 844)).assertFalse(); // Straight phone portrait
      expect(shouldUseWideSplitLayout(440, 704)).assertFalse(); // Pura X 16:10 inner unfolded portrait
      expect(shouldUseWideSplitLayout(459, 672)).assertFalse();
      expect(shouldUseWideSplitLayout(640, 900)).assertFalse();
      expect(shouldUseWideSplitLayout(609, 861)).assertFalse(); // Pura X Max 7.7" inner portrait (default DPI)
      expect(shouldUseWideSplitLayout(680, 990)).assertFalse();
      expect(shouldUseWideSplitLayout(700, 850)).assertFalse();
      expect(shouldUseWideSplitLayout(720, 1040)).assertFalse();
      expect(shouldUseWideSplitLayout(738, 807)).assertFalse(); // Mate X7 unfolded portrait
      expect(shouldUseWideSplitLayout(840, 1190)).assertFalse(); // Pura X Max portrait at compact zoom
      expect(shouldUseWideSplitLayout(840, 1300)).assertFalse();
      expect(shouldUseWideSplitLayout(664, 939)).assertFalse();
      expect(shouldUseWideSplitLayout(711, 798)).assertFalse();
      // Compact/short-wide ("矮胖") landscape & phone landscape stay single-pane
      expect(shouldUseWideSplitLayout(590, 404)).assertFalse(); // Pura X Max 5.4" outer landscape
      expect(shouldUseWideSplitLayout(675, 422)).assertFalse(); // Pura X 6.3" inner compact landscape
      expect(shouldUseWideSplitLayout(844, 390)).assertFalse(); // Straight phone landscape
      expect(shouldUseWideSplitLayout(915, 412)).assertFalse(); // Tall straight phone landscape
      // Landscape and square unfolded windows >= 700x480 engage dual-pane split
      expect(shouldUseWideSplitLayout(720, 720)).assertTrue();
      expect(shouldUseWideSplitLayout(798, 711)).assertTrue();
      expect(shouldUseWideSplitLayout(807, 738)).assertTrue(); // Mate X7 unfolded landscape
      expect(shouldUseWideSplitLayout(861, 609)).assertTrue(); // Pura X Max 7.7" inner landscape
      expect(shouldUseWideSplitLayout(880, 760)).assertTrue();
      expect(shouldUseWideSplitLayout(939, 664)).assertTrue();
      expect(shouldUseWideSplitLayout(990, 680)).assertTrue();
    });

    it('chatEmoji_handlesHeartsThumbSaluteAndSkinTone', 0, () => {
      expect(LinuxDoEmojiCatalog.replaceShortcodesInText('好:smiling_face_with_three_hearts::+1: :saluting_face:'))
        .assertEqual('好🥰👍 🫡');
      expect(LinuxDoEmojiCatalog.shortcodeToUnicode(':+1:t4:')).assertEqual('👍🏽');
      expect(LinuxDoEmojiCatalog.replaceShortcodesInText(':unknown_test:')).assertEqual(':unknown_test:');
    });

    it('avatar_postUpdatesKeepBothImageSources', 0, () => {
      const post: PostItem = new PostItem();
      post.animatedAvatar = '/uploads/short-url/test.gif';
      post.avatarTemplate = '/user_avatar/linux.do/test/{size}/12.png';
      const updated: PostItem = post.cloneUpdated();
      expect(updated.avatarTemplate).assertEqual(post.avatarTemplate);
      expect(updated.animatedAvatar).assertEqual(post.animatedAvatar);
    });

    it('avatars_normalizeSizeCdnAndLetterTemplates', 0, () => {
      expect(resolveAvatarUrl('/user_avatar/linux.do/neo/{size}/101.png', 144))
        .assertEqual('https://cdn.ldstatic.com/user_avatar/linux.do/neo/144/101.png');
      expect(resolveAvatarUrl('https://linux.do/user_avatar/linux.do/x/45/99.png?v=1', 288))
        .assertEqual('https://cdn.ldstatic.com/user_avatar/linux.do/x/288/99.png?v=1');
      expect(resolveAvatarUrl('/letter_avatar_proxy/v4/letter/a/abcdef/45.webp?v=1', 144))
        .assertEqual('https://avatars.discourse-cdn.com/v4/letter/a/abcdef/144.png?v=1');
      expect(resolveAvatarUrl('//example.org/avatar.png', 144)).assertEqual('https://example.org/avatar.png');
      expect(resolveAvatarUrl('', 144)).assertEqual('');
    });

    it('siteRules_parsesInternalRoutesAndSpecialEmbeds', 0, () => {
      const topicRoute: LinuxDoInternalRoute | null = LinuxDoSiteRules.parseInternalRoute('https://linux.do/t/topic/12345/8');
      expect(topicRoute !== null).assertTrue();
      if (topicRoute !== null) {
        expect(topicRoute.kind).assertEqual('topic');
        expect(topicRoute.topicId).assertEqual(12345);
        expect(topicRoute.postNumber).assertEqual(8);
      }

      const userRoute: LinuxDoInternalRoute | null = LinuxDoSiteRules.parseInternalRoute('https://linux.do/u/neo/summary');
      expect(userRoute !== null).assertTrue();
      if (userRoute !== null) {
        expect(userRoute.kind).assertEqual('user');
        expect(userRoute.username).assertEqual('neo');
      }

      const safeTier: ExternalUrlAssessment = LinuxDoSiteRules.classifyExternalUrl('https://github.com/lucaslus/LinDo', 'GitHub');
      expect(safeTier.tier !== ExternalUrlSafetyTier.BLOCKED).assertTrue();

      const blockedTier: ExternalUrlAssessment = LinuxDoSiteRules.classifyExternalUrl('javascript:alert(1)', 'click');
      expect(blockedTier.tier).assertEqual(ExternalUrlSafetyTier.BLOCKED);

      const redEnvelope: ForumSpecialEmbedSpec | null = LinuxDoSiteRules.classifyForumSpecialEmbed(
        'https://credit.linux.do/redenvelope/abc',
        false,
        '红包'
      );
      expect(redEnvelope !== null).assertTrue();
      if (redEnvelope !== null) {
        expect(redEnvelope.kind).assertEqual('red_envelope');
      }

      // v1.1.61: /apps and /apps/ catalog must NOT open as compactSheet; individual /apps/<id> still does
      expect(LinuxDoSiteRules.classifyForumSpecialEmbed('https://linux.do/apps', false, '应用广场') === null).assertTrue();
      expect(LinuxDoSiteRules.classifyForumSpecialEmbed('https://linux.do/apps/', false, '应用广场') === null).assertTrue();
      expect(LinuxDoSiteRules.isCompactBrowseWebUrl('https://linux.do/apps')).assertFalse();
      const singleMiniApp: ForumSpecialEmbedSpec | null = LinuxDoSiteRules.classifyForumSpecialEmbed(
        'https://linux.do/apps/demo-tool',
        false,
        '工具'
      );
      expect(singleMiniApp !== null).assertTrue();
      if (singleMiniApp !== null) {
        expect(singleMiniApp.kind).assertEqual('mini_app');
        expect(singleMiniApp.compactSheet).assertTrue();
      }
    });

    it('floorStore_sevenStepResolutionAndRoundtrip', 0, () => {
      TopicLastViewedFloorStore.record(101, 42);
      expect(TopicLastViewedFloorStore.get(101)).assertEqual(42);

      const encoded: string = TopicLastViewedFloorStore.exportEncoded();
      TopicLastViewedFloorStore.clear(false);
      expect(TopicLastViewedFloorStore.get(101)).assertEqual(0);
      TopicLastViewedFloorStore.restore(encoded);
      expect(TopicLastViewedFloorStore.get(101)).assertEqual(42);

      // 1. Explicit target floor wins over everything
      const explicitRes: TopicOpenFloorResolution = TopicLastViewedFloorStore.resolveTopicOpenFloor(
        15, false, false, 30, true, 42, 20, 100
      );
      expect(explicitRes.targetFloor).assertEqual(15);
      expect(explicitRes.resumedFromHistory).assertFalse();

      // 5. Local floor overrides older server floor and clamps to highestPostNumber
      const localRes: TopicOpenFloorResolution = TopicLastViewedFloorStore.resolveTopicOpenFloor(
        0, false, false, 0, true, 120, 20, 80
      );
      expect(localRes.targetFloor).assertEqual(80);
      expect(localRes.resumedFromHistory).assertTrue();

      // 4. Disabled rememberReadingFloor opens OP
      const disabledRes: TopicOpenFloorResolution = TopicLastViewedFloorStore.resolveTopicOpenFloor(
        0, false, false, 0, false, 42, 20, 100
      );
      expect(disabledRes.targetFloor).assertEqual(0);
    });

    it('pendingFeedStateMachine_tracksNewTopicsAndRespectsStaleWindow', 0, () => {
      const now: number = 1_700_000_500_000;
      const current: TopicSummary[] = [
        makeTopic(1, 5, 5, true),
        makeTopic(10, 3, 3, false),
        makeTopic(11, 4, 4, false),
      ];
      const fresh: TopicSummary[] = [
        makeTopic(1, 6, 6, true),
        makeTopic(12, 1, 1, false),
        makeTopic(10, 3, 3, false),
        makeTopic(11, 4, 4, false),
      ];

      const snap: PendingFeedSnapshot = evaluatePendingFeedPoll(new PendingFeedSnapshot(), current, fresh, now, false);
      // Only non-pinned new topic #12 should count (pinned #1 ignored)
      expect(countEffectivePendingTopics(snap, current, false)).assertEqual(1);

      const freshApply: PendingFeedApplyDecision = resolvePendingFeedApply(snap, current, now + 10_000);
      expect(freshApply.fetchLivePageZero).assertFalse();
      expect(freshApply.nextTopics.length >= 4).assertTrue();

      const staleApply: PendingFeedApplyDecision = resolvePendingFeedApply(
        snap,
        current,
        now + STALE_PENDING_SNAPSHOT_MS + 1_000
      );
      expect(staleApply.fetchLivePageZero).assertTrue();
    });

    it('directChatUnread_respectsMutedAndUnreadCounts', 0, () => {
      const mutedJson: Record<string, Object> = JSON.parse(
        '{"direct_message_channels":[{"id":1,"current_user_membership":{"muted":true,"following":true}}],"tracking":{"channel_tracking":{"1":{"unread_count":3}}}}'
      ) as Record<string, Object>;
      expect(DirectChatUnread.parseDirectChatUnread(mutedJson, 7)).assertFalse();

      const activeJson: Record<string, Object> = JSON.parse(
        '{"direct_message_channels":[{"id":2,"current_user_membership":{"muted":false,"following":true}}],"tracking":{"channel_tracking":{"2":{"unread_count":2}}}}'
      ) as Record<string, Object>;
      expect(DirectChatUnread.parseDirectChatUnread(activeJson, 7)).assertTrue();
    });

    it('v1163_featureLinksAndDiagnosticTimeRangeAndSnippetOmission', 0, () => {
      const fNet: NativeFeature | null = FeatureLinks.resolveFeature('lindo://go/network');
      expect(fNet !== null && fNet.slug === 'network').assertTrue();

      const fDiag: NativeFeature | null = FeatureLinks.resolveFeature('#lindo-go-diagnostics');
      expect(fDiag !== null && fDiag.slug === 'diagnostics').assertTrue();

      const fBeta: NativeFeature | null = FeatureLinks.resolveFeature('https://lucaslus.github.io/LinDo/go/beta/');
      expect(fBeta !== null && fBeta.slug === 'beta').assertTrue();

      const fApps: NativeFeature | null = FeatureLinks.resolveFeature('https://linux.do/t/topic/3364890/2#lindo-go-apps');
      expect(fApps !== null && fApps.slug === 'apps').assertTrue();

      expect(FeatureLinks.resolveFeature('https://linux.do/t/topic/3364890') === null).assertTrue();
      expect(FeatureLinks.resolveFeature('javascript:alert(1)') === null).assertTrue();

      const now: number = 1_770_000_000_000;
      expect(diagnosticRangeIncludes('HOUR', now - 1_800_000, now)).assertTrue();
      expect(diagnosticRangeIncludes('HOUR', now - 7_200_000, now)).assertFalse();
      expect(diagnosticRangeIncludes('ALL', 1_000, now)).assertTrue();

      expect(DiagnosticLogger.formatHttpResponseSnippet(401, '{"secret":"token"}', '')).assertContain('body=<omitted>');
      expect(DiagnosticLogger.formatHttpResponseSnippet(429, 'rate limited', '')).assertContain('body=<omitted>');
      expect(DiagnosticLogger.formatHttpResponseSnippet(403, '<html>cf</html>', 'challenge')).assertEqual('response: challenge_page');
    });

    it('v1164_composerUploadGuard_detectsStripsAndAborts', 0, () => {
      const pendingZh: string = '先写两句\n![正在上传 demo.png...](uploading-0-1)\n再写一句';
      const pendingScheme: string = '正文 ![正在上传 a.webp](uploading://pending-99)';
      const pendingDiscourse: string = '正文 ![Uploading: Screen_1.png]() 结尾';
      const finished: string = '正文 ![demo|600x400](upload://abcXYZ123.png) 结尾';

      expect(hasUnfinishedUploadPlaceholder(pendingZh)).assertTrue();
      expect(hasUnfinishedUploadPlaceholder(pendingScheme)).assertTrue();
      expect(hasUnfinishedUploadPlaceholder(pendingDiscourse)).assertTrue();
      expect(hasUnfinishedUploadPlaceholder(finished)).assertFalse();

      expect(stripUnfinishedUploadPlaceholders(pendingZh)).assertEqual('先写两句\n再写一句');
      expect(stripUnfinishedUploadPlaceholders(finished)).assertEqual(finished);

      const ctrl: MarkdownUploadController = new MarkdownUploadController();
      let strippedCount: number = 0;
      ctrl.onStripAndReset = () => {
        strippedCount += 1;
      };
      const e0: number = ctrl.currentEpoch();
      ctrl.abortAll();
      expect(ctrl.currentEpoch()).assertEqual(e0 + 1);
      expect(strippedCount).assertEqual(1);
    });

    it('v1164_bookmarkTagStore_parseSerializeEscapeAndOwnerHistory', 0, () => {
      BookmarkTagHistoryStore.clearMemoryForTest();
      BookmarkTagHistoryStore.read = null;
      BookmarkTagHistoryStore.write = null;

      const parsed: ParsedBookmarkName = parseBookmarkName('#rust #harmony 明天复盘');
      expect(parsed.tags.length).assertEqual(2);
      expect(parsed.tags[0]).assertEqual('rust');
      expect(parsed.tags[1]).assertEqual('harmony');
      expect(parsed.note).assertEqual('明天复盘');

      // Note starting with '#' must be escaped with '· ' so roundtrip does not misparse '#123' as a tag
      const serializedHashNote: string = serializeBookmarkName(['rust', 'harmony'], '#123 楼关键结论');
      expect(serializedHashNote).assertEqual('#rust #harmony · #123 楼关键结论');
      const roundtrip: ParsedBookmarkName = parseBookmarkName(serializedHashNote);
      expect(roundtrip.tags.length).assertEqual(2);
      expect(roundtrip.note).assertEqual('#123 楼关键结论');

      // Per-account isolation & suggestion filtering
      BookmarkTagHistoryStore.recordTags('Alice', ['鸿蒙', '网络优化', '待办']);
      BookmarkTagHistoryStore.recordTags('Bob', ['前端']);
      const aliceSuggestions: string[] = BookmarkTagHistoryStore.suggestTags(
        'alice',
        ['#归档 备注'],
        ['待办'],
        ''
      );
      expect(aliceSuggestions.includes('鸿蒙')).assertTrue();
      expect(aliceSuggestions.includes('归档')).assertTrue();
      expect(aliceSuggestions.includes('待办')).assertFalse();
      expect(aliceSuggestions.includes('前端')).assertFalse();
    });

    it('beta3_signatureThemeLinksAndCachedSvg', 0, () => {
      const sig: NormalizedPostSignature = normalizeAndClassifySignature(
        '<picture><source media="(prefers-color-scheme: dark)" srcset="//cdn.example/a.svg 1x, //cdn.example/b.svg 2x">' +
        '<source srcset="https://cdn.example/day.svg" media="(prefers-color-scheme: light)">' +
        '<img src="https://cdn.example/default.png"></picture>');
      expect(sig.kind).assertEqual('animated_svg');
      expect(sig.resolveStaticImageUrl(true)).assertEqual('https://cdn.example/a.svg');
      expect(sig.resolveStaticImageUrl(false)).assertEqual('https://cdn.example/day.svg');
      const doc: string = buildSignatureWebViewDocument(sig.sanitizedHtml, true);
      expect(doc).assertContain('color-scheme:dark');
      expect(doc).assertContain('media="all" srcset=');
      expect(doc).assertContain('day.svg" media="not all"');
      const linked: NormalizedPostSignature = normalizeAndClassifySignature(
        '<a href="/uploads/default/a.png"><img src="/uploads/default/a.png"></a>');
      expect(linked.primaryLinkUrl).assertEqual('');
      expect(linked.resolveStaticImageUrl(true)).assertEqual('https://linux.do/uploads/default/a.png');
      expect(normalizeAndClassifySignature('<a href="/t/100"><img src="/uploads/a.png"></a>').primaryLinkUrl)
        .assertEqual('https://linux.do/t/100');
      expect(isAllowedSignatureWebViewRequestUrl(SIGNATURE_DOCUMENT_URL, true)).assertTrue();
      expect(signatureLoadFailed('https://cdn.example/favicon.ico', false)).assertFalse();
      expect(signatureLoadFailed('https://cdn.example/a.svg', false)).assertTrue();
      expect(signatureLoadFailed('https://linux.do/uploads/a.svg', false)).assertFalse();
      expect(isSignatureSvgDocument('<?xml version="1.0"?><!-- badge --><svg width="100">')).assertTrue();
      expect(isSignatureSvgDocument('<html><svg></svg></html>')).assertFalse();
    });

    it('beta3_badgeTotalClampsAndSeparatesForumFromDirectMessages', 0, () => {
      expect(messageBadgeTotal(4, 9)).assertEqual(13);
      expect(messageBadgeTotal(-1, 9)).assertEqual(9);
      expect(messageBadgeTotal(2147483647, 6)).assertEqual(2147483647);
    });

    it('v1164_postSignatureClassifier_sanitizesXssClassifiesSvgAndCapsSlots', 0, () => {
      AnimatedSignatureSlotPool.resetForTest();

      const xssRaw: string =
        '<a href="javascript:alert(1)" onclick="evil()"><img src="/uploads/default/original/3X/a/b/sig.png" onerror="alert(2)" /></a><script>steal()</script>';
      const cleanStatic: NormalizedPostSignature = normalizeAndClassifySignature(xssRaw);
      expect(cleanStatic.kind).assertEqual('static_or_raster');
      expect(cleanStatic.singleImageUrl).assertEqual('https://linux.do/uploads/default/original/3X/a/b/sig.png');
      expect(cleanStatic.sanitizedHtml.toLowerCase().includes('script')).assertFalse();
      expect(cleanStatic.sanitizedHtml.toLowerCase().includes('onerror')).assertFalse();
      expect(cleanStatic.sanitizedHtml.toLowerCase().includes('javascript:')).assertFalse();

      const animSvg: NormalizedPostSignature = normalizeAndClassifySignature(
        '<a href="https://linux.do/u/neo"><img src="https://readme-typing-svg.demolab.com?lines=Hello+LinDo" /></a>'
      );
      expect(animSvg.kind).assertEqual('animated_svg');
      expect(animSvg.primaryLinkUrl).assertEqual('https://linux.do/u/neo');

      expect(isAllowedSignatureSubresourceUrl('https://readme-typing-svg.demolab.com/?lines=Hi')).assertTrue();
      expect(isAllowedSignatureSubresourceUrl('data:image/png;base64,iVBORw0KGgo=')).assertTrue();
      expect(isAllowedSignatureSubresourceUrl('http://readme-typing-svg.demolab.com/?lines=Hi')).assertFalse();
      expect(isAllowedSignatureSubresourceUrl('https://127.0.0.1:8080/probe.svg')).assertFalse();
      expect(isAllowedSignatureSubresourceUrl('https://localhost/a.svg')).assertFalse();

      const s1: number = AnimatedSignatureSlotPool.tryAcquire();
      const s2: number = AnimatedSignatureSlotPool.tryAcquire();
      const s3: number = AnimatedSignatureSlotPool.tryAcquire();
      const s4: number = AnimatedSignatureSlotPool.tryAcquire();
      expect(s1 > 0 && s2 > 0 && s3 > 0).assertTrue();
      expect(s4).assertEqual(0);
      AnimatedSignatureSlotPool.release(s2);
      const s5: number = AnimatedSignatureSlotPool.tryAcquire();
      expect(s5 > 0).assertTrue();
      AnimatedSignatureSlotPool.resetForTest();
    });

    it('v1164_topicReaderBackStack_capsAtTenDedupesAndPopsLifo', 0, () => {
      const stack: TopicReaderBackStack = new TopicReaderBackStack(10);
      for (let i = 1; i <= 12; i++) {
        stack.push(new TopicBackStackEntry(makeTopic(1000 + i, 10, 10), i, i * 10, 'all', i));
      }
      expect(stack.size).assertEqual(10);
      expect(stack.topicIds().has(1001)).assertFalse();
      expect(stack.topicIds().has(1002)).assertFalse();
      expect(stack.topicIds().has(1003)).assertTrue();

      // Re-pushing topic 1005 deduplicates and moves it to LIFO top with updated scroll state
      stack.push(new TopicBackStackEntry(makeTopic(1005, 20, 20), 7, 140, 'only_op', 18, 'search'));
      expect(stack.size).assertEqual(10);
      stack.removeTopic(1012);
      expect(stack.size).assertEqual(9);

      const top: TopicBackStackEntry | null = stack.pop();
      expect(top !== null).assertTrue();
      if (top !== null) {
        expect(top.summary.id).assertEqual(1005);
        expect(top.scrollIndex).assertEqual(7);
        expect(top.scrollOffset).assertEqual(140);
        expect(top.filterMode).assertEqual('only_op');
        expect(top.floor).assertEqual(18);
        expect(top.returnSource).assertEqual('search');
      }
    });

    it('v1164_diagnosticLogger_filtersReportOnlyPreservesSafePaginationAndExportsMedia60s', 0, () => {
      DiagnosticLogger.clear();
      expect(
        DiagnosticLogger.isNoisyWebViewConsoleError(
          'linux.do',
          '[Report Only] Refused to execute inline script because it violates Content Security Policy'
        )
      ).assertTrue();

      const normPath: string = DiagnosticLogger.normalizePathForTelemetry(
        'https://linux.do/latest.json?page=2&order=created&api_key=super_secret_token'
      );
      expect(normPath).assertEqual('/latest.json?page=2&order=created');
      expect(normPath.includes('super_secret')).assertFalse();

      const nowMs: number = 1_820_000_000_000;
      DiagnosticLogger.recordMediaObservation(200, 64, 'netstack_ech', nowMs - 1_000);
      const exported: string = DiagnosticLogger.exportPlainText('HOUR', nowMs);
      expect(exported).assertContain(DiagnosticLogger.getRuntimeVersionLabel());
      expect(exported).assertContain('Media(60s)');
      expect(exported).assertContain('netstack_echx1');
      expect(DiagnosticLogger.secretTag('_t', '')).assertEqual('_t#none');
      const tag: string = DiagnosticLogger.secretTag('_t', 'super_secret_cookie_value');
      expect(tag.startsWith('_t#') && tag.length === 9).assertTrue();
      expect(tag.includes('super_secret')).assertFalse();
    });

    it('v1164beta3_pinnedTopicsStore_togglePinMoveMetadata20CapAndRestore', 0, () => {
      PinnedTopicsStore.resetForTest();
      let persistedPayload: string = '';
      PinnedTopicsStore.onPersist = (encoded: string): void => {
        persistedPayload = encoded;
      };

      expect(PinnedTopicsStore.parseTopicIdFromInput('123456')).assertEqual(123456);
      expect(PinnedTopicsStore.parseTopicIdFromInput('https://linux.do/t/topic/987654/12')).assertEqual(987654);
      expect(PinnedTopicsStore.parseTopicIdFromInput('https://example.com/t/999')).assertEqual(0);

      expect(
        PinnedTopicsStore.toggle(101, '  第一帖\n标题  ', '开发调优', 1_000, '0088CC', false, ['鸿蒙', '鸿蒙', 'ECH'], 'lucas', '/user_avatar/linux.do/lucas/{size}/1.png')
      ).assertTrue();
      expect(PinnedTopicsStore.isPinned(101)).assertTrue();
      expect(PinnedTopicsStore.toggle(102, '第二帖', '福利羊毛', 2_000)).assertTrue();
      // Newest pinned sits at index 0
      expect(PinnedTopicsStore.getEntries()[0].topicId).assertEqual(102);
      expect(PinnedTopicsStore.getEntries()[1].topicId).assertEqual(101);
      expect(PinnedTopicsStore.getEntries()[1].title).assertEqual('第一帖 标题');
      expect(PinnedTopicsStore.getEntries()[1].tags.length).assertEqual(2);

      // Update metadata in place without changing order or pinnedAtMs
      expect(
        PinnedTopicsStore.updateMetadataIfPinned(101, '第一帖更新标题', '开发调优', '10B981', true, ['HarmonyOS'])
      ).assertTrue();
      expect(PinnedTopicsStore.getEntries()[1].title).assertEqual('第一帖更新标题');
      expect(PinnedTopicsStore.getEntries()[1].pinnedAtMs).assertEqual(1_000);
      expect(PinnedTopicsStore.getEntries()[1].categoryRestricted).assertTrue();

      // Move 101 up to index 0
      expect(PinnedTopicsStore.move(101, true)).assertTrue();
      expect(PinnedTopicsStore.getEntries()[0].topicId).assertEqual(101);
      expect(PinnedTopicsStore.move(101, true)).assertFalse();

      // Export & restore roundtrip
      const snapshot: string = persistedPayload;
      expect(snapshot.length > 10).assertTrue();
      PinnedTopicsStore.clear(false);
      expect(PinnedTopicsStore.getEntries().length).assertEqual(0);
      PinnedTopicsStore.restore(snapshot);
      expect(PinnedTopicsStore.getEntries().length).assertEqual(2);
      expect(PinnedTopicsStore.getEntries()[0].topicId).assertEqual(101);

      // Toggle off unpins
      expect(PinnedTopicsStore.toggle(102, '')).assertFalse();
      expect(PinnedTopicsStore.isPinned(102)).assertFalse();

      // Cap at MAX_ITEMS (20)
      for (let id = 200; id < 225; id++) {
        PinnedTopicsStore.pin(id, 'Topic ' + id.toString(), '', id * 10);
      }
      const capped: PinnedTopicEntry[] = PinnedTopicsStore.getEntries();
      expect(capped.length).assertEqual(PinnedTopicsStore.MAX_ITEMS);
      expect(capped[0].topicId).assertEqual(224);
      PinnedTopicsStore.resetForTest();
    });

    it('pinnedTopicAuthorChangeNeverCarriesThePreviousAvatar', 0, () => {
      PinnedTopicsStore.resetForTest();
      PinnedTopicsStore.pin(701, '原保存标题', '', 1_000, '', false, [], 'alex', '/avatar/alex.png');
      expect(PinnedTopicsStore.updateMetadataIfPinned(701, '', '', '', false, [], 'sam')).assertTrue();
      let entry: PinnedTopicEntry = PinnedTopicsStore.getEntries()[0];
      expect(entry.title).assertEqual('原保存标题');
      expect(entry.authorUsername).assertEqual('sam');
      expect(entry.authorAvatarTemplate).assertEqual('');
      PinnedTopicsStore.updateMetadataIfPinned(701, '', '', '', false, [], 'sam', '/avatar/sam.png');
      PinnedTopicsStore.pin(701, '', '', 2_000, '', false, [], 'SAM');
      entry = PinnedTopicsStore.getEntries()[0];
      expect(entry.authorAvatarTemplate).assertEqual('/avatar/sam.png');
      expect(entry.pinnedAtMs).assertEqual(1_000);
      PinnedTopicsStore.resetForTest();
    });

    it('nativeChat_snapshotMessagesUploadsAndCoveredUnreadSync', 0, () => {
      ChatRuntimeStore.clear();

      // 1. Internal route parsing for /chat and /chat/c/<slug>/<id>
      const dirRoute: LinuxDoInternalRoute | null = LinuxDoSiteRules.parseInternalRoute('https://linux.do/chat/');
      expect(dirRoute !== null && dirRoute.kind === 'chat' && dirRoute.chatChannelId === 0).assertTrue();
      const roomRoute: LinuxDoInternalRoute | null = LinuxDoSiteRules.parseInternalRoute('https://linux.do/chat/c/general/512/9876');
      expect(
        roomRoute !== null &&
        roomRoute.kind === 'chat' &&
        roomRoute.chatChannelId === 512 &&
        roomRoute.chatMessageId === 9876
      ).assertTrue();

      // 2. Upload URL allowlist & path traversal defense
      expect(normalizeChatUploadUrl('upload://abc123XYZ.png')).assertEqual('https://linux.do/uploads/short-url/abc123XYZ.png');
      expect(normalizeChatUploadUrl('/uploads/default/original/4X/a/b/c/demo.webp'))
        .assertEqual('https://linux.do/uploads/default/original/4X/a/b/c/demo.webp');
      expect(normalizeChatUploadUrl('https://evil.example.com/uploads/a.png')).assertEqual('');
      expect(normalizeChatUploadUrl('https://linux.do/uploads/default/../../etc/passwd')).assertEqual('');

      // 3. Snapshot parsing (DM + Public + Muted + Unread + Covered noteRoomLatest)
      const rawSnapJson: string =
        '{"direct_message_channels":[' +
          '{"id":77,"title":"","chatable":{"users":[{"id":10,"username":"lucas"},' +
          '{"id":20,"username":"jedilus","avatar_template":"/user_avatar/linux.do/jedilus/{size}/1_2.png"}]},' +
          '"current_user_membership":{"muted":false,"last_read_message_id":500},' +
          '"last_message":{"id":502,"message":"最新私聊消息","created_at":"2026-12-16T02:00:00.000Z"},' +
          '"meta":{"message_bus_last_ids":{"new_messages":12}}},' +
          '{"id":78,"title":"静音私聊","current_user_membership":{"muted":true,"last_read_message_id":100},' +
          '"last_message":{"id":105,"message":"muted msg","created_at":"2026-12-16T01:00:00.000Z"}}' +
        '],' +
        '"public_channels":[' +
          '{"id":301,"title":"常规交流","current_user_membership":{"muted":false,"last_read_message_id":900},' +
          '"last_message":{"id":903,"excerpt":"大家好","created_at":"2026-12-16T02:10:00.000Z"}}' +
        '],' +
        '"tracking":{"channel_tracking":{' +
          '"77":{"unread_count":2,"watched_threads_unread_count":0},' +
          '"78":{"unread_count":5,"watched_threads_unread_count":1},' +
          '"301":{"unread_count":3,"watched_threads_unread_count":1}' +
        '}}}';
      const snapRoot: Record<string, Object> = JSON.parse(rawSnapJson) as Record<string, Object>;
      const snap: DirectChatSnapshot | null = DirectChatUnread.parseDirectChatSnapshot(snapRoot, 10);
      expect(snap !== null).assertTrue();
      if (snap !== null) {
        expect(snap.unread).assertTrue();
        expect(snap.channels.length).assertEqual(3);
        const dmRow: ChatChannel = snap.channels[0];
        expect(dmRow.id).assertEqual(77);
        expect(dmRow.direct).assertTrue();
        expect(dmRow.peer).assertEqual('jedilus');
        expect(dmRow.title).assertEqual('jedilus');
        expect(dmRow.unread).assertEqual(2);
        expect(snap.channels[1].unread).assertEqual(0); // muted
        expect(snap.channels[2].direct).assertFalse();
        expect(snap.channels[2].unread).assertEqual(4); // 3 + 1 thread

        ChatRuntimeStore.applySnapshot('lucas', snap, 10000);
        expect(ChatRuntimeStore.hasFreshSnapshot('LUCAS', 8000, 17999)).assertTrue();
        expect(ChatRuntimeStore.hasFreshSnapshot('lucas', 8000, 18000)).assertFalse();
        expect(ChatRuntimeStore.hasFreshSnapshot('different', 8000, 11000)).assertFalse();
        expect(ChatRuntimeStore.directUnreadCount()).assertEqual(2);
        expect(ChatRuntimeStore.hasUnreadDirect()).assertTrue();

        // Mark channel 77 read through 502 -> remaining drops to 0
        ChatRuntimeStore.confirmRead(dmRow, 77, 502);
        expect(ChatRuntimeStore.remaining(dmRow)).assertEqual(0);
        expect(ChatRuntimeStore.directUnreadCount()).assertEqual(0);
        expect(messageBadgeTotal(3, ChatRuntimeStore.directUnreadCount())).assertEqual(3);
        expect(ChatRuntimeStore.hasUnreadDirect()).assertFalse();

        // v1.1.64-beta.4 regression check: advancing lastId on an already-covered room must NOT resurrect stale unread=2
        const selfEcho: ChatMessage = new ChatMessage(503, 'lucas', '我刚发的新消息', '2026-12-16T02:05:00.000Z');
        expect(ChatRuntimeStore.noteRoomLatest(77, selfEcho)).assertTrue();
        const updatedDm: ChatChannel | null = ChatRuntimeStore.findChannel(77);
        expect(updatedDm !== null && updatedDm.lastId === 503 && updatedDm.unread === 0).assertTrue();
        expect(ChatRuntimeStore.hasUnreadDirect()).assertFalse();

        // Account switch wipes previous owner's channels & drafts
        ChatRuntimeStore.drafts.set(77, 'secret draft');
        ChatRuntimeStore.ensureOwner('another_user');
        expect(ChatRuntimeStore.channels === null).assertTrue();
        expect(ChatRuntimeStore.drafts.size).assertEqual(0);
      }

      // 4. Message parsing, quotes, deleted/cross-channel filtering & arrival merge
      const rawMsgsJson: string =
        '{"messages":[' +
          '{"id":602,"chat_channel_id":77,"message":"收到！","created_at":"2026-12-16T02:02:00.000Z",' +
          '"user":{"username":"lucas","avatar_template":"/user_avatar/linux.do/lucas/{size}/2.png"},' +
          '"in_reply_to":{"id":600,"chat_channel_id":77,"excerpt":"你好鸿蒙原生聊天","user":{"username":"jedilus"}}},' +
          '{"id":600,"chat_channel_id":77,"message":"","created_at":"2026-12-16T02:00:00.000Z",' +
          '"user":{"username":"jedilus"},' +
          '"uploads":[{"id":91,"original_filename":"demo.png","short_url":"upload://demoShort.png","width":800,"height":600},' +
          '{"id":92,"original_filename":"bad.png","url":"https://attacker.invalid/uploads/bad.png"}]},' +
          '{"id":601,"chat_channel_id":77,"deleted_at":"2026-12-16T02:01:00.000Z","message":"已删除"},' +
          '{"id":603,"chat_channel_id":999,"message":"串房间消息必须被丢弃"}' +
        ']}';
      const parsedMsgs: ChatMessage[] | null = parseChatMessages(
        JSON.parse(rawMsgsJson) as Record<string, Object>,
        77
      );
      expect(parsedMsgs !== null && parsedMsgs.length === 2).assertTrue();
      if (parsedMsgs !== null) {
        expect(parsedMsgs[0].id).assertEqual(600);
        expect(parsedMsgs[0].attachments.length).assertEqual(1);
        const att: ChatAttachment = parsedMsgs[0].attachments[0];
        expect(att.isImage()).assertTrue();
        expect(att.url).assertEqual('https://linux.do/uploads/short-url/demoShort.png');
        expect(parsedMsgs[1].id).assertEqual(602);
        expect(parsedMsgs[1].quote !== null && parsedMsgs[1].quote.author === 'jedilus').assertTrue();

        // mergeChatArrival rejects older-than-window IDs and appends newer IDs
        expect(mergeChatArrival(parsedMsgs, new ChatMessage(550, 'jedilus', 'older', '')) === null).assertTrue();
        const merged: ChatMessage[] | null = mergeChatArrival(parsedMsgs, new ChatMessage(605, 'jedilus', 'newer', ''));
        expect(merged !== null && merged.length === 3 && merged[2].id === 605).assertTrue();
      }

      expect(expandChatDateTags('会议 [date=2026-12-18 time=14:30:00 timezone="Asia/Shanghai"]')).assertEqual('会议 2026/12/18 14:30');
      ChatRuntimeStore.clear();
    });

    it('v1164formal_pendingFeedNewTopicsOnly_ignoresBumpedOldTopics', 0, () => {
      const now: number = 1_830_000_000_000;
      const current: TopicSummary[] = [
        makeTopic(100, 5, 5, false),
        makeTopic(95, 2, 2, false),
      ];
      // Poll includes bumped older topic #80 (id <= baseline 100) AND newly created topic #105 (id > 100)
      const polled: TopicSummary[] = [
        makeTopic(105, 1, 1, false),
        makeTopic(80, 12, 12, false),
        makeTopic(100, 5, 5, false),
      ];

      const snapBumpedAllowed: PendingFeedSnapshot = evaluatePendingFeedPoll(
        new PendingFeedSnapshot(),
        current,
        polled,
        now,
        false,
        false
      );
      expect(countEffectivePendingTopics(snapBumpedAllowed, current, false)).assertEqual(2);

      const snapNewOnly: PendingFeedSnapshot = evaluatePendingFeedPoll(
        new PendingFeedSnapshot(),
        current,
        polled,
        now,
        false,
        true
      );
      expect(snapNewOnly.baselineMaxTopicId).assertEqual(100);
      expect(countEffectivePendingTopics(snapNewOnly, current, false)).assertEqual(1);
    });

    it('v1164formal_topicExportEngine_filenameScopesMarkdownAndPrintHtmlSanitizer', 0, () => {
      expect(TopicExportEngine.buildSafeExportFilename('  鸿蒙 / LinuxDo : 指南?*"<>|  ', 4288, '.MD'))
        .assertEqual('鸿蒙-LinuxDo-指南-4288.md');
      expect(TopicExportEngine.buildSafeExportFilename('   ', 4288, 'html'))
        .assertEqual('lindo-topic-4288.html');

      const detail: TopicDetail = new TopicDetail();
      detail.id = 4288;
      detail.title = 'HarmonyOS 1.1.64 导出测试';
      detail.categoryName = '开发调优';
      detail.tags = ['鸿蒙', '导出'];
      detail.postsCount = 10;
      detail.highestPostNumber = 10;
      detail.opUsername = 'lucas';

      const p1: PostItem = new PostItem();
      p1.id = 1;
      p1.postNumber = 1;
      p1.username = 'lucas';
      p1.displayName = 'Lucas';
      p1.createdAtIso = '2026-12-16 12:00';
      p1.cookedHtml =
        '<h2>一、标题</h2><p>正文 <strong>加粗</strong> 与 <code>hvigorw</code>，链接 <a href="/t/topic/99">内链</a></p>' +
        '<pre><code class="lang-ts">const x = 1;</code></pre>' +
        '<ul><li>[x] 已完成</li><li>[ ] 待办</li></ul>' +
        '<table><thead><tr><th>列A</th><th>列B</th></tr></thead><tbody><tr><td>1</td><td>2</td></tr></tbody></table>';

      const p2: PostItem = new PostItem();
      p2.id = 2;
      p2.postNumber = 2;
      p2.username = 'bob';
      p2.cookedHtml = '<p>路人回复</p><script>alert(1)</script>';

      const p3: PostItem = new PostItem();
      p3.id = 3;
      p3.postNumber = 3;
      p3.username = 'lucas';
      p3.cookedHtml = '<details><summary>展开补充</summary><p onclick="evil()">楼主二楼 <a href="javascript:alert(2)">危险链接</a> <img src="/uploads/default/a.png" onerror="x()" /></p></details>';

      const smallAction: PostItem = new PostItem();
      smallAction.id = 4;
      smallAction.postNumber = 4;
      smallAction.postType = 3;
      smallAction.actionCode = 'pinned.enabled';
      smallAction.username = 'lucas';

      detail.posts = [p3, p1, p2, smallAction];

      const onlyFirst: PostItem[] = TopicExportEngine.selectPostsForExport(detail, 'first_post_only');
      expect(onlyFirst.length).assertEqual(1);
      expect(onlyFirst[0].postNumber).assertEqual(1);

      const onlyOp: PostItem[] = TopicExportEngine.selectPostsForExport(detail, 'loaded_op_posts');
      expect(onlyOp.length).assertEqual(2);
      expect(onlyOp[0].postNumber).assertEqual(1);
      expect(onlyOp[1].postNumber).assertEqual(3);

      const allLoaded: PostItem[] = TopicExportEngine.selectPostsForExport(detail, 'all_loaded_posts');
      expect(allLoaded.length).assertEqual(3);

      const rangeHdr: string = TopicExportEngine.buildExportRangeHeader(detail, 'loaded_op_posts', onlyOp);
      expect(rangeHdr).assertContain('当前已加载 2 层（#1–#3 / 全帖共 10 层）');

      const mdOut: string = TopicExportEngine.buildTopicMarkdown(detail, 'first_post_only', onlyFirst);
      expect(mdOut).assertContain('# HarmonyOS 1.1.64 导出测试');
      expect(mdOut).assertContain('https://linux.do/t/topic/99');
      expect(mdOut).assertContain('```ts');
      expect(mdOut).assertContain('| 列A | 列B |');

      const htmlOut: string = TopicExportEngine.buildStandalonePrintHtml(detail, 'loaded_op_posts', onlyOp);
      expect(htmlOut).assertContain('@page');
      expect(htmlOut.toLowerCase().includes('<script')).assertFalse();
      expect(htmlOut.toLowerCase().includes('onclick=')).assertFalse();
      expect(htmlOut.toLowerCase().includes('onerror=')).assertFalse();
      expect(htmlOut.toLowerCase().includes('javascript:')).assertFalse();
      expect(htmlOut).assertContain('<details open="open"');
      expect(htmlOut).assertContain('https://linux.do/uploads/default/a.png');
    });

    it('v1164formal_deepLinkOrientationAndSiteRules_routesAndRejections', 0, () => {
      // Orientation policy: phones (< 600vp) lock portrait when enabled; foldables/tablets (>= 600vp) rotate freely
      expect(HarmonyOrientationPolicy.shouldLockPortrait(true, 360)).assertTrue();
      expect(HarmonyOrientationPolicy.shouldLockPortrait(true, 599)).assertTrue();
      expect(HarmonyOrientationPolicy.shouldLockPortrait(true, 600)).assertFalse();
      expect(HarmonyOrientationPolicy.shouldLockPortrait(true, 720)).assertFalse();
      expect(HarmonyOrientationPolicy.shouldLockPortrait(false, 360)).assertFalse();

      // DeepLink allowlist & rejections
      expect(HarmonyDeepLinkPolicy.extractInAppRouteUrl('lindo://go/apps')).assertEqual('lindo://go/apps');
      expect(HarmonyDeepLinkPolicy.extractInAppRouteUrl('lindo://go/t/topic/12345/6'))
        .assertEqual('https://linux.do/t/topic/12345/6');
      expect(HarmonyDeepLinkPolicy.extractInAppRouteUrl('https://linux.do/tags/c/develop/4/arkts'))
        .assertEqual('https://linux.do/tags/c/develop/4/arkts');
      expect(HarmonyDeepLinkPolicy.extractInAppRouteUrl('https://linux.do/badges'))
        .assertEqual('https://linux.do/badges');
      expect(HarmonyDeepLinkPolicy.extractInAppRouteUrl('http://linux.do/t/topic/12345') === null).assertTrue();
      expect(HarmonyDeepLinkPolicy.extractInAppRouteUrl('https://linux.do/login') === null).assertTrue();
      expect(HarmonyDeepLinkPolicy.extractInAppRouteUrl('https://linux.do/user-api-key/new') === null).assertTrue();
      expect(HarmonyDeepLinkPolicy.extractInAppRouteUrl('https://linux.do/challenge') === null).assertTrue();
      expect(HarmonyDeepLinkPolicy.extractInAppRouteUrl('https://linux.do/t/topic/12345?web=1') === null).assertTrue();
      expect(HarmonyDeepLinkPolicy.extractInAppRouteUrl('https://linux.do/t/topic/12345#lindo-verify') === null).assertTrue();
      expect(HarmonyDeepLinkPolicy.extractInAppRouteUrl('https://linux.do/t/../admin') === null).assertTrue();
      expect(HarmonyDeepLinkPolicy.extractInAppRouteUrl('https://user@linux.do/t/topic/12345') === null).assertTrue();
      expect(HarmonyDeepLinkPolicy.extractInAppRouteUrl('https://evil.example.com/t/topic/12345') === null).assertTrue();

      // Slug-only category route & /badges route in LinuxDoSiteRules
      const slugOnlyCat: LinuxDoInternalRoute | null = LinuxDoSiteRules.parseInternalRoute('https://linux.do/c/develop');
      expect(slugOnlyCat !== null && slugOnlyCat.kind === 'category' && slugOnlyCat.categorySlug === 'develop').assertTrue();
      const badgesRoute: LinuxDoInternalRoute | null = LinuxDoSiteRules.parseInternalRoute('https://linux.do/badges');
      expect(badgesRoute !== null && badgesRoute.kind === 'badges').assertTrue();
    });

    it('v1164formal_miniAppLibrary_parseFavoriteCapAndCatalogs', 0, () => {
      expect(MINI_APP_SERVICES.length).assertEqual(4);
      expect(WIKI_GUIDE_ENTRIES.length >= 8).assertTrue();

      const hubParsed: SavedMiniApp | null = parseSavedMiniApp('https://hub.linux.do/');
      expect(hubParsed !== null && hubParsed.title === 'LD Hub' && !hubParsed.isMiniApp).assertTrue();
      expect(parseMiniAppLinkOnly('https://hub.linux.do/') === null).assertTrue();

      const miniParsed: SavedMiniApp | null = parseMiniAppLinkOnly('https://linux.do/apps/rss-reader/?from=share');
      expect(miniParsed !== null && miniParsed.url === 'https://linux.do/apps/rss-reader' && miniParsed.isMiniApp).assertTrue();

      const memStore: Map<string, string> = new Map<string, string>();
      MiniAppLibrary.read = (owner: string): string => memStore.get(owner) ?? '';
      MiniAppLibrary.write = (owner: string, jsonStr: string): void => {
        memStore.set(owner, jsonStr);
      };

      let list: SavedMiniApp[] = [];
      // Starred item survives even if 35 unstarred items are subsequently opened
      list = MiniAppLibrary.update('lucas', list, new SavedMiniApp('https://hub.linux.do/', 'LD Hub', true, true), true);
      for (let i = 1; i <= 35; i++) {
        MiniAppLibrary.record('lucas', 'https://linux.do/apps/tool-' + i.toString(), 'Tool ' + i.toString());
      }
      const reloaded: SavedMiniApp[] = MiniAppLibrary.load('lucas');
      // 1 starred (which also counted as 1 opened) + 29 unstarred recent = 30 total, starred preserved!
      let foundStarredHub: boolean = false;
      for (let i = 0; i < reloaded.length; i++) {
        if (reloaded[i].url === 'https://hub.linux.do/' && reloaded[i].favorite) {
          foundStarredHub = true;
        }
      }
      expect(foundStarredHub).assertTrue();
      expect(reloaded.length <= 31).assertTrue();
      expect(MiniAppLibrary.load('other_user').length).assertEqual(0);

      MiniAppLibrary.read = null;
      MiniAppLibrary.write = null;
    });

    it('v1164formal_signatureIsolationAndCircuitBreakerCopy_blocksFirstPartyOrigin', 0, () => {
      // Main frame allows isolated neutral HTTPS origin, blocks linux.do
      expect(isAllowedSignatureWebViewRequestUrl(SIGNATURE_SAFE_HTTPS_BASE_URL, true)).assertTrue();
      expect(isAllowedSignatureWebViewRequestUrl('https://linux.do/', true)).assertFalse();

      // Subresources block linux.do & *.linux.do so auxiliary WebView never challenges first-party origin
      expect(isAllowedSignatureSubresourceUrl('https://linux.do/uploads/default/sig.svg')).assertFalse();
      expect(isAllowedSignatureSubresourceUrl('https://cdn.linux.do/sig.svg')).assertFalse();
      expect(isAllowedSignatureSubresourceUrl('https://readme-typing-svg.demolab.com/?lines=LinDo')).assertTrue();

      const doc: string = buildSignatureWebViewDocument('<img src="https://shields.io/badge/a-b-blue" />', false);
      expect(doc).assertContain('<meta name="referrer" content="no-referrer" />');

      // Circuit breaker copy only suggests switching to system network when BOTH ECH and VPN/proxy are active
      expect(describeCircuitBreakerRecovery(true, true)).assertContain('切换为跟随系统网络');
      expect(describeCircuitBreakerRecovery(true, false).includes('切换为跟随系统网络')).assertFalse();
      expect(describeCircuitBreakerRecovery(false, true).includes('切换为跟随系统网络')).assertFalse();
      expect(describeCircuitBreakerRecovery(false, false).includes('切换为跟随系统网络')).assertFalse();
    });
  });
}
