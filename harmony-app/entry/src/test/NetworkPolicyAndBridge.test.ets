import { describe, beforeEach, it, expect } from '@ohos/hypium';
import { HarmonyPreview } from '../main/ets/core/update/HarmonyPreview';
import {
  AdaptiveTokenBucket,
  BackgroundChallengeDecision,
  BackgroundChallengeTracker,
  ChallengeLoopDetector,
  challengeReadKey,
  ForegroundChallenge429Result,
  isPassiveBackgroundPollUrl,
  NetworkPolicyEngine,
} from '../main/ets/core/network/NetworkPolicyEngine';
import {
  RouteDecision,
  decideHarmonyEchRoute,
  normalizeEchRoutingMode,
  parseChromiumMajorVersion,
} from '../main/ets/core/network/EchGatewayBridge';
import {
  AppUpdateManager,
  ReleaseCheckBackoff,
  ReleaseCheckRejectedError,
  UpdateCheckInfo,
} from '../main/ets/core/update/AppUpdateManager';
import {
  classifySystemDnsAddresses,
  FakeIpProbeHistory,
  ForumProxyMatcher,
  NetworkHistory,
  sha256Hex,
} from '../main/ets/core/network/NetworkHistory';
import {
  PostLoginSettlePolicy,
  PostLoginSettleResult,
} from '../main/ets/core/network/PostLoginSettlePolicy';
import {
  BridgeHttpResponse,
  ParsedProxyEndpoint,
  WebBridgeContract,
  canOfferForceDirectRecovery,
  canOfferSmartAutoRecovery,
  describeChallengeLoopingHint,
  describeChallengeWidgetSubresourceBlocked,
  describeVerifyLoopEgressIssue,
  isChallengeFramePageLoopingConsoleMessage,
  isCriticalChallengeWidgetSubresourceFailure,
  isLinuxDoEcosystemOrChallengeUrl,
  isVerificationChallengeLooping,
  parseProxyHostPort,
  resolveModalPostChallengeReturnUrl,
  shouldEnableModalLinuxDoChallengeProtection,
  shouldNavigateBackInsideModal,
} from '../main/ets/core/network/WebBridgeContract';
import { HarmonyLindoWebViewHost } from '../main/ets/core/network/HarmonyLindoWebViewHost';

export default function networkPolicyAndBridgeTest(): void {
  describe('NetworkPolicyAndBridgeSuite', () => {
    beforeEach(() => {
      NetworkPolicyEngine.resetForTest();
    });

    it('parseRetryAfterMs_parsesAllFourSources', 0, () => {
      const now: number = 1_700_000_000_000;
      expect(NetworkPolicyEngine.parseRetryAfterMs('12', '', '', now)).assertEqual(12_000);
      const waitFromJson: number = NetworkPolicyEngine.parseRetryAfterMs(
        '',
        '',
        '{"errors":["too many"],"extras":{"wait_seconds":25}}',
        now
      );
      expect(waitFromJson).assertEqual(25_000);
      const waitFromChineseText: number = NetworkPolicyEngine.parseRetryAfterMs(
        '',
        '',
        '请等待 18 秒后再试',
        now
      );
      expect(waitFromChineseText).assertEqual(18_000);
      const waitFromEnglishText: number = NetworkPolicyEngine.parseRetryAfterMs(
        '',
        '',
        'Please wait 9 seconds before trying again.',
        now
      );
      expect(waitFromEnglishText).assertEqual(9_000);
    });

    it('cf429Classifier_backsOff30sThen60sAndHonorsManualRetryAndVerify', 0, () => {
      const now: number = 1_700_000_100_000;
      const readKey: string = challengeReadKey(1, 'GET', 'https://linux.do/latest.json');

      const first: ForegroundChallenge429Result = NetworkPolicyEngine.handleForegroundChallenge429(
        429,
        '<html><title>Just a moment...</title></html>',
        '',
        false,
        now,
        readKey
      );
      expect(first.kind).assertEqual('short_cooldown');
      expect(first.cooldownMs).assertEqual(30_000);
      expect(NetworkPolicyEngine.getCf429BackoffRemainingMs(now + 1_000) > 0).assertTrue();
      expect(NetworkPolicyEngine.isPausedChallengeRead(readKey, now + 1_000)).assertTrue();

      const second: ForegroundChallenge429Result = NetworkPolicyEngine.handleForegroundChallenge429(
        429,
        '<html><title>Just a moment...</title></html>',
        '',
        true,
        now + 31_000,
        readKey
      );
      expect(second.kind).assertEqual('escalate_passive_attention');
      expect(second.cooldownMs).assertEqual(60_000);

      NetworkPolicyEngine.clearChallenge429BackoffOnVerifyPass();
      expect(NetworkPolicyEngine.getCf429BackoffRemainingMs(now + 32_000)).assertEqual(0);
      expect(NetworkPolicyEngine.isPausedChallengeRead(readKey, now + 32_000)).assertFalse();
    });

    it('cf429Classifier_ignoresJsonApi429', 0, () => {
      const now: number = 1_700_000_200_000;
      const res: ForegroundChallenge429Result = NetworkPolicyEngine.handleForegroundChallenge429(
        429,
        '{"errors":["rate limited"],"extras":{"wait_seconds":5}}',
        '',
        false,
        now,
        ''
      );
      expect(res.kind).assertEqual('ignore');
    });

    it('rateLimitRecovery_preservesActiveRetryAfterOnManualRecoveryAndIsolatesBg', 0, () => {
      const now: number = 1_700_000_300_000;
      NetworkPolicyEngine.recordBackgroundRateLimit(20_000, now);
      expect(NetworkPolicyEngine.shouldBlockBackgroundForRateLimit(now + 1_000)).assertTrue();
      expect(NetworkPolicyEngine.getServerRateLimitUntilMs(now + 1_000)).assertEqual(0);
      expect(NetworkPolicyEngine.canResumePostImage(now + 1_000)).assertFalse();

      NetworkPolicyEngine.resetForTest();

      NetworkPolicyEngine.recordServerRateLimit(30_000, now);
      expect(NetworkPolicyEngine.shouldBlockBackgroundForRateLimit(now + 1_000)).assertTrue();

      NetworkPolicyEngine.prepareForManualRecovery(now + 2_000);
      expect(NetworkPolicyEngine.getServerRateLimitUntilMs(now + 2_000) > now + 2_000).assertTrue();
      expect(NetworkPolicyEngine.shouldBlockBackgroundForRateLimit(now + 2_000)).assertTrue();
    });

    it('networkHistory_dnsClassificationHysteresisProxyAndPersistence', 0, () => {
      expect(classifySystemDnsAddresses(['198.18.0.1'])).assertEqual('FAKE_IP');
      expect(classifySystemDnsAddresses(['198.19.255.254'])).assertEqual('FAKE_IP');
      expect(classifySystemDnsAddresses(['172.19.0.1'])).assertEqual('UNKNOWN');
      expect(classifySystemDnsAddresses(['10.0.0.1'])).assertEqual('UNKNOWN');
      expect(classifySystemDnsAddresses(['104.21.1.1'])).assertEqual('PUBLIC');
      expect(classifySystemDnsAddresses(['2606:4700::1'])).assertEqual('PUBLIC');

      const fromHint: FakeIpProbeHistory = new FakeIpProbeHistory(true);
      expect(fromHint.detected).assertTrue();
      fromHint.observe('PUBLIC');
      expect(fromHint.detected).assertFalse();

      const live: FakeIpProbeHistory = new FakeIpProbeHistory(false);
      live.observe('FAKE_IP');
      expect(live.detected).assertTrue();
      live.observe('PUBLIC');
      expect(live.detected).assertTrue();
      expect(live.awaitingSecondPublic).assertTrue();
      live.observe('PUBLIC');
      expect(live.detected).assertFalse();

      expect(ForumProxyMatcher.applies('linux.do', true, false, false, ['localhost', '127.0.0.1'])).assertTrue();
      expect(ForumProxyMatcher.applies('linux.do', true, false, false, ['*.linux.do'])).assertFalse();
      expect(ForumProxyMatcher.applies('linux.do', true, false, false, ['*'])).assertFalse();
      expect(ForumProxyMatcher.applies('linux.do', false, false, false, [])).assertFalse();

      expect(sha256Hex('abc')).assertEqual('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
      let savedRaw: string = '';
      const now: number = 1_700_000_500_000;
      const hist: NetworkHistory = new NetworkHistory(null, now, (raw: string) => {
        savedRaw = raw;
      });
      const id: string | null = NetworkHistory.buildIdentity(100, 'wlan0', ['192.168.1.1'], ['223.5.5.5'], '');
      expect(id !== null).assertTrue();
      if (id !== null) {
        const k: string = hist.key(id);
        hist.record(k, true, now);
        expect(hist.hint(k, now + 1_000)).assertTrue();
        expect(hist.hint(k, now + NetworkHistory.TTL_MS + 1_000)).assertFalse();
        expect(savedRaw.length > 0).assertTrue();

        const oldBuild: NetworkHistory = new NetworkHistory(
          savedRaw.replace(/"appBuild":\d+/, '"appBuild":198'), now + 1_000, () => {});
        expect(oldBuild.hint(k, now + 2_000)).assertFalse();
        const legacy: NetworkHistory = new NetworkHistory(
          savedRaw.replace(/"appBuild":\d+,/, ''), now + 1_000, () => {});
        expect(legacy.hint(k, now + 2_000)).assertFalse();
        const reloaded: NetworkHistory = new NetworkHistory(savedRaw, now + 1_000, () => {});
        const kReloaded: string = reloaded.key(id);
        expect(kReloaded).assertEqual(k);
        expect(reloaded.hint(kReloaded, now + 2_000)).assertTrue();

        reloaded.clear();
        expect(reloaded.hint(reloaded.key(id), now + 2_000)).assertFalse();
      }
    });

    it('webBridgeContract_detectsLocal502ValidOriginAndCloudflareChallenge', 0, () => {
      expect(WebBridgeContract.isLocalGatewayTransportFailure502(502, 'upstream tls handshake timeout for linux.do')).assertTrue();
      expect(WebBridgeContract.requiresExternalStickyRotateForLocal502(502, 'pooled h2 send timeout')).assertTrue();
      expect(WebBridgeContract.isLocalGatewayTransportFailure502(502, '<html>Cloudflare 502</html>')).assertFalse();
      expect(WebBridgeContract.isValidLinuxDoDocumentUrl('https://linux.do/__lindo_bridge__')).assertTrue();
      expect(WebBridgeContract.isValidLinuxDoDocumentUrl('https://evil.example.com/')).assertFalse();

      const cfResp: BridgeHttpResponse = new BridgeHttpResponse(
        403,
        '<html><title>Just a moment...</title></html>',
        'challenge',
        '',
        '',
        'ray_cf',
        'cloudflare',
        '',
        'target',
        true,
        ''
      );
      expect(cfResp.isCloudflareChallenge()).assertTrue();

      const rateLimitResp: BridgeHttpResponse = new BridgeHttpResponse(
        429,
        '{"extras":{"wait_seconds":15}}',
        '',
        '0',
        '',
        'ray_1',
        'cloudflare',
        'shared',
        'csrf_preflight',
        false,
        '1800000015'
      );
      expect(rateLimitResp.isCloudflareChallenge()).assertFalse();
      expect(rateLimitResp.rateLimitReset).assertEqual('1800000015');
      expect(rateLimitResp.csrfSource).assertEqual('shared');
    });

    it('tokenBucketAndRetryAfter_scalesBurstAndHonorsFallbackPrecedence', 0, () => {
      const bucket: AdaptiveTokenBucket = new AdaptiveTokenBucket(2.0, 0.5, 4.0, 6.0);
      expect(bucket.currentRate()).assertEqual(2.0);
      expect(bucket.total429s()).assertEqual(0);
      bucket.onTrue429(2000);
      expect(bucket.currentRate() < 2.0).assertTrue();
      expect(bucket.total429s()).assertEqual(1);
      expect(bucket.reserveDelayMs(2000, 6.0) > 0).assertTrue();

      const now: number = 1_900_000_000_000;
      const waitBody: string = '{"extras":{"wait_seconds":12}}';
      expect(NetworkPolicyEngine.serverRetryAfterMs('0', '8', waitBody, now)).assertEqual(8_000);
      expect(NetworkPolicyEngine.effectiveRetryAfter(429, '0', '1900000008', now)).assertEqual('8');
      expect(NetworkPolicyEngine.serverRetryAfterMs('0', '0', waitBody, now)).assertEqual(12_000);
      expect(NetworkPolicyEngine.serverRetryAfterMs('0', '', '', now)).assertEqual(0);
    });

    it('releaseCheckBackoff_scopesOriginForQuotaAndEndpointForPlain403', 0, () => {
      const checks: ReleaseCheckBackoff = new ReleaseCheckBackoff();
      const latest: string = 'https://api.github.com/repos/lucaslus/LinDo/releases/latest';
      const beta: string = 'https://api.github.com/repos/lucaslus/LinDo/releases?per_page=20';
      const now: number = 1_770_000_000_000;

      const err1: ReleaseCheckRejectedError = checks.reject(beta, 403, '0', '0', '1770000008', now);
      expect(err1.waitMs).assertEqual(8_000);
      expect(err1.waitSource).assertEqual('quota-reset');
      checks.check('https://linux.do/latest.json', now);

      let blockedLatest: boolean = false;
      try {
        checks.check(latest, now + 7_999);
      } catch (_e) {
        blockedLatest = true;
      }
      expect(blockedLatest).assertTrue();
      checks.check(latest, now + 8_000);

      const plainErr: ReleaseCheckRejectedError = checks.reject(beta, 403, '', '42', '1770003600', now + 10_000);
      expect(plainErr.waitMs).assertEqual(60_000);
      expect(plainErr.waitSource).assertEqual('local');
      checks.check(latest, now + 11_000);
    });

    it('cf429SessionHits_accumulatesAcrossReadsAndGatesVerifyAttention', 0, () => {
      const now: number = 1_810_000_000_000;
      const keyA: string = challengeReadKey(1, 'GET', 'https://linux.do/latest.json');
      const keyB: string = challengeReadKey(1, 'GET', 'https://linux.do/top.json');

      const hit1: ForegroundChallenge429Result = NetworkPolicyEngine.handleForegroundChallenge429(
        429,
        '<html><title>Just a moment...</title></html>',
        '',
        false,
        now,
        keyA
      );
      expect(hit1.sessionHits).assertEqual(1);
      expect(NetworkPolicyEngine.getCf429SessionHits()).assertEqual(1);

      const hit2: ForegroundChallenge429Result = NetworkPolicyEngine.handleForegroundChallenge429(
        429,
        '<html><title>Attention Required!</title></html>',
        '',
        true,
        now + 35_000,
        keyB
      );
      expect(hit2.sessionHits).assertEqual(2);
      expect(NetworkPolicyEngine.getCf429SessionHits()).assertEqual(2);
      expect(NetworkPolicyEngine.isVerifyAttentionNeeded()).assertTrue();
      expect(NetworkPolicyEngine.shouldBlockBackgroundForRateLimit(now + 120_000)).assertTrue();

      NetworkPolicyEngine.setVerifyAttentionNeeded(false);
      expect(NetworkPolicyEngine.isVerifyAttentionNeeded()).assertFalse();
      NetworkPolicyEngine.clearChallenge429BackoffOnVerifyPass();
      expect(NetworkPolicyEngine.getCf429SessionHits()).assertEqual(0);
    });

    const previewJson = '{"schemaVersion":1,"channel":"appgallery-preview","bundleName":"do.linux.lindo.preview",' +
      '"enabled":true,"versionCode":1001207,"versionName":"1.1.66-beta.4","taskId":"0123456789abcdef0123456789abcdef",' +
      '"startsAt":"2026-12-18T01:00:00Z","endsAt":"2026-12-19T01:00:00Z","releaseNotes":["优化滚动"]}';
    const previewStart = Date.parse('2026-12-18T01:00:00Z');

    it('galleryPreview_onlyHigherBuildDuringActiveWindow', 0, () => {
      const release = HarmonyPreview.parse(previewJson);
      expect(release.available(1001206, previewStart)).assertTrue();
      expect(release.available(1001207, previewStart)).assertFalse();
      expect(release.available(1001208, previewStart)).assertFalse();
      expect(release.available(0, previewStart)).assertFalse();
      expect(release.available(1001206, previewStart - 1)).assertFalse();
      expect(release.available(1001206, previewStart + 86400000)).assertFalse();
      expect(release.notes[0]).assertEqual('优化滚动');
    });

    it('galleryPreview_disabledNeverOffersUpdate', 0, () => {
      const disabled = HarmonyPreview.parse('{"schemaVersion":1,"channel":"appgallery-preview",' +
        '"bundleName":"do.linux.lindo.preview","enabled":false}');
      expect(disabled.available(1001206, previewStart)).assertFalse();
      expect(disabled.linkFor(HarmonyPreview.parse(previewJson), 1001206, previewStart)).assertEqual('');
    });

    it('galleryPreview_exactLinkRechecksOriginalTaskAndVersion', 0, () => {
      const shown = HarmonyPreview.parse(previewJson);
      const latest = HarmonyPreview.parse(previewJson);
      expect(latest.linkFor(shown, 1001206, previewStart)).assertEqual(
        'https://appgallery.huawei.com/app/test?taskId=0123456789abcdef0123456789abcdef');
      latest.versionCode++;
      expect(latest.linkFor(shown, 1001206, previewStart)).assertEqual('');
      latest.versionCode--;
      latest.taskId = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
      expect(latest.linkFor(shown, 1001206, previewStart)).assertEqual('');
      expect(shown.linkFor(shown, 1001206, previewStart + 86400000)).assertEqual('');
    });

    it('galleryPreview_failsClosedOnBadInputs', 0, () => {
      const invalid: string[] = [
        '<html>404</html>', 'null', '[]', previewJson.replace('1001207', '"1001207"'),
        previewJson.replace('true', '"true"'), previewJson.replace('1001207', '10.5'),
        previewJson.replace('do.linux.lindo.preview', 'do.linux.lindo'),
        previewJson.replace('appgallery-preview', 'stable'), previewJson.replace('2026-12-19', '2026-12-17'),
        previewJson.replace('2026-12-19', '2026-11-31'), previewJson.replace('01234567', 'bad&code='),
        previewJson.replace('["优化滚动"]', '[1]'), previewJson.replace('优化滚动', 'a'.repeat(121)),
        ' '.repeat(16385) + previewJson
      ];
      for (let i = 0; i < invalid.length; i++) {
        let rejected = false;
        try {
          HarmonyPreview.parse(invalid[i]);
        } catch (_err) {
          rejected = true;
        }
        expect(rejected).assertTrue();
      }
    });

    it('appUpdateManager_semverManifestAndSha256SumsSynthesis', 0, () => {
      expect(AppUpdateManager.CURRENT_VERSION).assertEqual('1.2.8-beta.2');
      expect(AppUpdateManager.CURRENT_BUILD_NUMBER).assertEqual(271);
      expect(AppUpdateManager.CURRENT_HARMONY_VERSION_CODE).assertEqual(1002271);
      AppUpdateManager.resetPreviewStateForTest();
      expect(AppUpdateManager.previewCheckDue(1_000_000)).assertTrue();
      expect(AppUpdateManager.hasAvailableUpdate()).assertFalse();

      expect(AppUpdateManager.compareSemver('1.1.65', '1.1.64') > 0).assertTrue();
      expect(AppUpdateManager.compareSemver('1.1.65-beta.1', '1.1.64') > 0).assertTrue();
      expect(AppUpdateManager.compareSemver('1.1.64', '1.1.64')).assertEqual(0);
      expect(AppUpdateManager.compareSemver('1.1.64-beta.7', '1.1.64') < 0).assertTrue();
      expect(AppUpdateManager.compareSemver('1.1.63', '1.1.64') < 0).assertTrue();

      const sameVersionManifest: string =
        '{"stable":{"tag_name":"v1.1.76","prerelease":false,"draft":false,"body":"- 正式版基线发布","assets":[{"name":"lindo-1.1.76-build231-harmony-arm64-unsigned.hap","browser_download_url":"https://github.com/lucaslus/LinDo/releases/download/v1.1.76/lindo-1.1.76-build231-harmony-arm64-unsigned.hap"}]}}';
      const sameStable: UpdateCheckInfo | null = AppUpdateManager.parseStaticManifestChannel(sameVersionManifest, false);
      expect(sameStable !== null && !sameStable.hasUpdate).assertTrue();

      const manifestJson: string =
        '{"stable":{"tag_name":"v9.9.0","prerelease":false,"draft":false,"body":"- 下一正式版发布","assets":[{"name":"lindo-9.9.0-build999-harmony-arm64-signed.hap","browser_download_url":"https://github.com/lucaslus/LinDo/releases/download/v9.9.0/lindo-9.9.0-build999-harmony-arm64-signed.hap"}]},' +
        '"beta":{"tag_name":"v9.9.0-beta.1","prerelease":true,"draft":false,"body":"- Beta 1 增量优化","assets":[{"name":"lindo-9.9.0-beta.1-build999-harmony-arm64-signed.hap","browser_download_url":"https://github.com/lucaslus/LinDo/releases/download/v9.9.0-beta.1/lindo-9.9.0-beta.1-build999-harmony-arm64-signed.hap"}]}}';

      const unsafe: UpdateCheckInfo | null = AppUpdateManager.parseStaticManifestChannel(
        manifestJson.replace(/arm64-signed/g, 'arm64-unsigned'), false);
      expect(unsafe === null).assertTrue();
      const stableInfo: UpdateCheckInfo | null = AppUpdateManager.parseStaticManifestChannel(manifestJson, false);
      expect(stableInfo !== null).assertTrue();
      if (stableInfo !== null) {
        expect(stableInfo.hasUpdate).assertTrue();
        expect(stableInfo.hasHapAsset).assertTrue();
        expect(stableInfo.latestVersion).assertEqual('9.9.0');
        expect(stableInfo.releaseUrl).assertContain('lindo-9.9.0-build999-harmony-arm64-signed.hap');
      }

      const betaInfo: UpdateCheckInfo | null = AppUpdateManager.parseStaticManifestChannel(manifestJson, true);
      expect(betaInfo !== null).assertTrue();
      if (betaInfo !== null) {
        expect(betaInfo.hasUpdate).assertTrue();
        expect(betaInfo.isPrerelease).assertTrue();
        expect(betaInfo.latestVersion).assertEqual('9.9.0-beta.1');
      }

      const sumsText: string =
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef  lindo-9.9.0-build999-harmony-arm64-signed.hap\n' +
        'fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210  *Lindo-9.9.0-android.apk\n';
      const synthJson: string | null = AppUpdateManager.synthesizeReleaseJsonFromSums('v9.9.0', sumsText);
      expect(synthJson !== null).assertTrue();
      if (synthJson !== null) {
        const synthInfo: UpdateCheckInfo | null = AppUpdateManager.parseStaticManifestChannel(synthJson, false);
        expect(synthInfo !== null).assertTrue();
        if (synthInfo !== null) {
          expect(synthInfo.hasUpdate).assertTrue();
          expect(synthInfo.hasHapAsset).assertTrue();
          expect(synthInfo.releaseUrl).assertEqual(
            'https://github.com/lucaslus/LinDo/releases/download/v9.9.0/lindo-9.9.0-build999-harmony-arm64-signed.hap'
          );
        }
      }
    });

    it('mediaCooldownPassiveUrlsLoopDetectorAndBgChallengeTracker', 0, () => {
      expect(NetworkPolicyEngine.isMediaInCooldown(1_000)).assertFalse();
      expect(NetworkPolicyEngine.noteMediaRateLimit(true, '', 1_000)).assertEqual(8_000);
      expect(NetworkPolicyEngine.isMediaInCooldown(8_999)).assertTrue();
      expect(NetworkPolicyEngine.canResumePostImage(5_000, false, 0)).assertFalse();
      expect(NetworkPolicyEngine.isMediaInCooldown(9_000)).assertFalse();
      expect(NetworkPolicyEngine.canResumePostImage(9_000, false, 0)).assertTrue();

      NetworkPolicyEngine.noteMediaRateLimit(false, '120', 10_000);
      expect(NetworkPolicyEngine.isMediaInCooldown(69_999)).assertTrue();
      expect(NetworkPolicyEngine.isMediaInCooldown(70_000)).assertFalse();
      NetworkPolicyEngine.noteMediaRateLimit(true, '', 80_000);
      NetworkPolicyEngine.clearChallenge429BackoffOnVerifyPass();
      expect(NetworkPolicyEngine.isMediaInCooldown(81_000)).assertFalse();

      expect(isPassiveBackgroundPollUrl('GET', 'https://linux.do/chat/api/me/channels')).assertTrue();
      expect(isPassiveBackgroundPollUrl('GET', 'https://linux.do/t/12345/posts.json?post_number=10')).assertTrue();
      expect(isPassiveBackgroundPollUrl('POST', 'https://linux.do/topics/timings')).assertTrue();
      expect(isPassiveBackgroundPollUrl('PUT', 'https://linux.do/notifications/mark-read.json')).assertFalse();
      expect(isPassiveBackgroundPollUrl('POST', 'https://linux.do/posts.json')).assertFalse();

      const det: ChallengeLoopDetector = new ChallengeLoopDetector();
      const t0: number = 500_000;
      det.noteVerifyPassed(t0);
      det.noteChallenge429(t0 + 11_000);
      expect(det.shouldRotateEchStickyIpOnChallenge429(true, false, t0 + 11_000)).assertFalse();
      det.noteChallenge429(t0 + 13_000);
      expect(det.shouldRotateEchStickyIpOnChallenge429(false, false, t0 + 13_000)).assertFalse();
      expect(det.shouldRotateEchStickyIpOnChallenge429(true, true, t0 + 13_000)).assertFalse();
      expect(det.shouldRotateEchStickyIpOnChallenge429(true, false, t0 + 13_000)).assertTrue();
      expect(det.shouldRotateEchStickyIpOnChallenge429(true, false, t0 + 15_000)).assertFalse();
      det.noteChallenge429(t0 + 240_000);
      expect(det.shouldRotateEchStickyIpOnChallenge429(true, false, t0 + 240_000)).assertTrue();

      const det2: ChallengeLoopDetector = new ChallengeLoopDetector();
      det2.noteChallenge429(t0);
      expect(det2.shouldRotateEchStickyIpOnChallenge429(true, false, t0)).assertFalse();
      det2.noteChallenge429(t0 + 30_000);
      expect(det2.shouldRotateEchStickyIpOnChallenge429(true, false, t0 + 30_000)).assertTrue();

      expect(det2.tryAcquireBackgroundStickyRotate(true, false, t0 + 31_000)).assertFalse();
      expect(det2.tryAcquireBackgroundStickyRotate(true, false, t0 + 91_000)).assertTrue();

      const bg: BackgroundChallengeTracker = new BackgroundChallengeTracker();
      const bd1: BackgroundChallengeDecision = bg.onBackgroundChallenge(true, true, t0, true);
      const bd2: BackgroundChallengeDecision = bg.onBackgroundChallenge(true, true, t0 + 90_000, true);
      bg.noteHealthyResponse(false);
      const bd3: BackgroundChallengeDecision = bg.onBackgroundChallenge(true, true, t0 + 180_000, true);
      expect(bd1.rotateEchStickyIp).assertFalse();
      expect(bd2.rotateEchStickyIp).assertFalse();
      expect(bd3.rotateEchStickyIp).assertFalse();
      expect(bd3.invalidateClearance).assertFalse();
      expect(bd3.requestPrewarm).assertFalse();

      const rw1: BackgroundChallengeDecision = bg.onBackgroundChallenge(true, true, t0 + 200_000, false);
      const rw2: BackgroundChallengeDecision = bg.onBackgroundChallenge(true, true, t0 + 210_000, false);
      expect(rw1.rotateEchStickyIp).assertFalse();
      expect(rw2.rotateEchStickyIp).assertTrue();

      const bgNoCf: BackgroundChallengeTracker = new BackgroundChallengeTracker();
      const nc1: BackgroundChallengeDecision = bgNoCf.onBackgroundChallenge(false, false, t0, false);
      const nc2: BackgroundChallengeDecision = bgNoCf.onBackgroundChallenge(false, false, t0 + 30_000, false);
      expect(nc1.requestPrewarm).assertTrue();
      expect(nc1.rotateEchStickyIp).assertFalse();
      expect(nc2.requestPrewarm).assertTrue();
      expect(nc2.rotateEchStickyIp).assertTrue();

      expect(NetworkPolicyEngine.effectiveGlobalChallenge429CooldownMs(30_000, 1, false)).assertEqual(6_000);
      expect(NetworkPolicyEngine.effectiveGlobalChallenge429CooldownMs(30_000, 2, false)).assertEqual(30_000);
      expect(NetworkPolicyEngine.effectiveGlobalChallenge429CooldownMs(30_000, 1, true)).assertEqual(30_000);
    });

    it('challengeWidgetBlockAndSmartAutoRecovery_classifiers', 0, () => {
      expect(isCriticalChallengeWidgetSubresourceFailure('challenges.cloudflare.com', 'ERR_CONNECTION_RESET', -101)).assertTrue();
      expect(isCriticalChallengeWidgetSubresourceFailure('static.challenges.cloudflare.com', 'ERR_BLOCKED', -20)).assertTrue();
      expect(isCriticalChallengeWidgetSubresourceFailure('challenges.cloudflare.com', 'net::ERR_ABORTED', -3)).assertFalse();
      expect(isCriticalChallengeWidgetSubresourceFailure('challenges.cloudflare.com', 'net::ERR_FAILED', -1, '/cdn-cgi/challenge-platform/h/b/fo/abc')).assertFalse();
      expect(isCriticalChallengeWidgetSubresourceFailure('challenges.cloudflare.com', 'net::ERR_FAILED', -1, '/turnstile/v0/api.js')).assertTrue();
      expect(isCriticalChallengeWidgetSubresourceFailure('cdn.ldstatic.com', 'ERR_TIMED_OUT', -7)).assertFalse();

      expect(isChallengeFramePageLoopingConsoleMessage('https://linux.do/cdn-cgi/challenge-platform/h/g/orchestrate/chl_page/v1 page-looping')).assertTrue();
      expect(isChallengeFramePageLoopingConsoleMessage('regular console error')).assertFalse();

      expect(canOfferSmartAutoRecovery('system_default', true, false, false, true, '')).assertTrue();
      expect(canOfferSmartAutoRecovery('system_default', true, false, true, true, '')).assertFalse();
      expect(canOfferSmartAutoRecovery('smart_auto', true, true, false, true, '')).assertFalse();

      expect(describeChallengeWidgetSubresourceBlocked(true, false)).assertContain('challenges.cloudflare.com');
      expect(describeChallengeWidgetSubresourceBlocked(false, true)).assertContain('代理优先');
    });

    it('echRoutingChromiumMajorLoopRescueAndReadingTimingBackoff', 0, () => {
      expect(normalizeEchRoutingMode('')).assertEqual('smart_auto');
      expect(normalizeEchRoutingMode('ech_force_direct')).assertEqual('ech_force_direct');
      expect(normalizeEchRoutingMode('force_direct')).assertEqual('ech_force_direct');
      expect(normalizeEchRoutingMode('smart_auto')).assertEqual('smart_auto');
      expect(normalizeEchRoutingMode('system_default')).assertEqual('system_default');

      expect(parseChromiumMajorVersion('Mozilla/5.0 (Phone; OpenHarmony 5.0) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/114.0.0.0 Safari/537.36 ArkWeb/4.1.6.1 Mobile')).assertEqual(114);
      expect(parseChromiumMajorVersion('Mozilla/5.0 (Phone; OpenHarmony 6.0) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36 ArkWeb/6.0.0.1 Mobile')).assertEqual(132);
      expect(parseChromiumMajorVersion('114.0.5735.196')).assertEqual(114);
      expect(parseChromiumMajorVersion('UnknownBrowser/1.0')).assertEqual(0);

      const directNoVpn: RouteDecision = decideHarmonyEchRoute('ech_force_direct', false, true, false, false, true, false);
      expect(directNoVpn.wantEchDirect).assertTrue();
      expect(directNoVpn.bypassVpn).assertFalse();
      expect(directNoVpn.yielded).assertFalse();

      const directVpnBindable: RouteDecision = decideHarmonyEchRoute('ech_force_direct', true, false, false, true, true, true);
      expect(directVpnBindable.wantEchDirect).assertTrue();
      expect(directVpnBindable.bypassVpn).assertTrue();
      expect(directVpnBindable.yielded).assertFalse();

      const directVpnLockdown: RouteDecision = decideHarmonyEchRoute('ech_force_direct', true, false, false, true, true, false);
      expect(directVpnLockdown.wantEchDirect).assertFalse();
      expect(directVpnLockdown.bypassVpn).assertFalse();
      expect(directVpnLockdown.yielded).assertTrue();

      const proxyPriorityWithVpn: RouteDecision = decideHarmonyEchRoute('smart_auto', true, false, false, false, true, true);
      expect(proxyPriorityWithVpn.wantEchDirect).assertFalse();
      expect(proxyPriorityWithVpn.yielded).assertFalse();

      const proxyPriorityClean: RouteDecision = decideHarmonyEchRoute('smart_auto', false, false, false, false, true, false);
      expect(proxyPriorityClean.wantEchDirect).assertFalse();

      expect(isVerificationChallengeLooping(2, 12_000)).assertFalse();
      expect(isVerificationChallengeLooping(3, 7_500)).assertFalse();
      expect(isVerificationChallengeLooping(3, 8_000)).assertTrue();
      expect(isVerificationChallengeLooping(4, 1_000)).assertTrue();

      expect(canOfferForceDirectRecovery('smart_auto', true, false, false, true, '')).assertFalse();
      expect(canOfferForceDirectRecovery('system_default', true, false, false, true, '')).assertFalse();
      expect(canOfferForceDirectRecovery('ech_force_direct', true, false, false, true, '')).assertFalse();
      expect(canOfferForceDirectRecovery('smart_auto', true, false, true, true, '')).assertFalse();

      expect(describeVerifyLoopEgressIssue(false, false)).assertEqual('');
      expect(describeVerifyLoopEgressIssue(true, false)).assertContain('关闭 IPv6');
      expect(describeVerifyLoopEgressIssue(true, false)).assertContain('全局模式无效');
      expect(describeVerifyLoopEgressIssue(false, true)).assertContain('同一固定节点策略组');
      expect(describeChallengeLoopingHint(true, true, false, '')).assertEqual('验证反复跳转，可切换代理为全局模式重试');
      expect(describeChallengeLoopingHint(false, true, false, '')).assertContain('关闭 IPv6');
      expect(describeChallengeLoopingHint(false, false, false, '  自定义诊断提示  ')).assertEqual('自定义诊断提示');
      expect(describeChallengeLoopingHint(false, true, false, '   ')).assertContain('关闭 IPv6');
      expect(describeChallengeLoopingHint(false, false, false, '')).assertContain('固定代理单节点');

      const p4: ParsedProxyEndpoint | null = parseProxyHostPort('127.0.0.1:7890');
      expect(p4 !== null && p4.host === '127.0.0.1' && p4.port === 7890).assertTrue();
      const pDomain: ParsedProxyEndpoint | null = parseProxyHostPort('proxy.lan:10808');
      expect(pDomain !== null && pDomain.host === 'proxy.lan' && pDomain.port === 10808).assertTrue();
      const p6: ParsedProxyEndpoint | null = parseProxyHostPort('[2001:db8::1]:7890');
      expect(p6 !== null && p6.host === '2001:db8::1' && p6.port === 7890).assertTrue();
      expect(parseProxyHostPort('') === null).assertTrue();
      expect(parseProxyHostPort(':0') === null).assertTrue();
      expect(parseProxyHostPort('2001:db8::1') === null).assertTrue();
      expect(parseProxyHostPort('[2001:db8::1]') === null).assertTrue();
      expect(parseProxyHostPort('[2001:db8::1:7890') === null).assertTrue();
      expect(parseProxyHostPort('2001:db8::1]:7890') === null).assertTrue();
      expect(parseProxyHostPort('http://127.0.0.1:7890') === null).assertTrue();
      expect(parseProxyHostPort('127.0.0.1:7890/pac') === null).assertTrue();
      expect(parseProxyHostPort('127.0.0.1:0') === null).assertTrue();
      expect(parseProxyHostPort('127.0.0.1:65536') === null).assertTrue();
      expect(parseProxyHostPort('127.0.0.1:78.9') === null).assertTrue();

      NetworkPolicyEngine.resetReadingSyncChallengeState();
      expect(NetworkPolicyEngine.deferReadingTimings(1, 10_000)).assertEqual(120_000);
      expect(NetworkPolicyEngine.deferReadingTimings(1, 12_000)).assertEqual(118_000);
      expect(NetworkPolicyEngine.deferReadingTimings(1, 20_000)).assertEqual(240_000);
      expect(NetworkPolicyEngine.deferReadingTimings(1, 30_000)).assertEqual(300_000);
      expect(NetworkPolicyEngine.getReadingTimingBackoffRemainingMs(2, 35_000)).assertEqual(0);
      expect(NetworkPolicyEngine.deferReadingTimings(2, 35_000)).assertEqual(120_000);
      NetworkPolicyEngine.resetReadingSyncChallengeState();
      expect(NetworkPolicyEngine.getReadingTimingBackoffRemainingMs(2, 35_000)).assertEqual(0);
    });

    it('postLoginSettlePolicy_evaluatesRotationUnrotatedAndHardCap', 0, () => {
      const aborted: PostLoginSettleResult = PostLoginSettlePolicy.evaluateSettleTick(1_000, 1_000, false, false);
      expect(aborted.decision).assertEqual('abort_session_changed');

      const pending: PostLoginSettleResult = PostLoginSettlePolicy.evaluateSettleTick(1_000, 1_000, false, true);
      expect(pending.decision).assertEqual('continue');

      const rotated: PostLoginSettleResult = PostLoginSettlePolicy.evaluateSettleTick(3_500, 3_000, true, true);
      expect(rotated.decision).assertEqual('complete');

      const unrotated: PostLoginSettleResult = PostLoginSettlePolicy.evaluateSettleTick(6_500, 6_500, false, true);
      expect(unrotated.decision).assertEqual('complete');

      const capped: PostLoginSettleResult = PostLoginSettlePolicy.evaluateSettleTick(
        PostLoginSettlePolicy.HARD_MAX_PARK_MS,
        null,
        false,
        true
      );
      expect(capped.decision).assertEqual('complete');
    });

    it('zeroJsChallengeProbeGuardAndBrowseModalRedEnvelopeProtection', 0, () => {
      expect(HarmonyLindoWebViewHost.shouldRunBridgeDocumentJsProbes('https://linux.do/challenge', false)).assertFalse();
      expect(HarmonyLindoWebViewHost.shouldRunBridgeDocumentJsProbes('https://linux.do/', true)).assertFalse();
      expect(HarmonyLindoWebViewHost.shouldRunBridgeDocumentJsProbes('https://linux.do/login', false)).assertFalse();
      expect(HarmonyLindoWebViewHost.shouldRunBridgeDocumentJsProbes('https://linux.do/session/otp/tok', false)).assertFalse();
      expect(HarmonyLindoWebViewHost.shouldRunBridgeDocumentJsProbes('https://linux.do/', false)).assertTrue();
      expect(HarmonyLindoWebViewHost.shouldRunBridgeDocumentJsProbes('https://linux.do/t/3461574', false)).assertTrue();

      expect(isLinuxDoEcosystemOrChallengeUrl('https://credit.linux.do/redenvelope/123')).assertTrue();
      expect(isLinuxDoEcosystemOrChallengeUrl('https://linux.do/apps/019a')).assertTrue();
      expect(isLinuxDoEcosystemOrChallengeUrl('https://github.com/lucaslus/LinDo')).assertFalse();
      expect(isLinuxDoEcosystemOrChallengeUrl('https://credit.linux.do:80@evil.example/phish')).assertFalse();

      expect(shouldEnableModalLinuxDoChallengeProtection(
        'browse',
        'https://credit.linux.do/redenvelope/123',
        'https://linux.do/session/sso_provider?sso=x'
      )).assertTrue();
      expect(shouldEnableModalLinuxDoChallengeProtection(
        'browse',
        'https://github.com/lucaslus/LinDo',
        'https://github.com/lucaslus/LinDo'
      )).assertFalse();
      expect(shouldEnableModalLinuxDoChallengeProtection(
        'browse',
        'https://x.linux.do:80@evil.example/phish',
        'https://x.linux.do:80@evil.example/phish'
      )).assertFalse();

      expect(resolveModalPostChallengeReturnUrl(
        'browse',
        'https://credit.linux.do/redenvelope/123',
        'https://linux.do/session/sso_provider?sso=x&sig=y'
      )).assertEqual('https://credit.linux.do/redenvelope/123');
      expect(resolveModalPostChallengeReturnUrl(
        'browse',
        'https://linux.do/apps',
        'https://linux.do/apps/019a?next=/login&id=7#session'
      )).assertEqual('https://linux.do/apps/019a?next=/login&id=7#session');
      expect(resolveModalPostChallengeReturnUrl(
        'browse',
        'https://credit.linux.do/redenvelope/123',
        'https://x.linux.do:80@evil.example/apps/1'
      )).assertEqual('https://credit.linux.do/redenvelope/123');

      expect(shouldNavigateBackInsideModal(false, true, 'https://linux.do/challenge?pivot=1')).assertFalse();
      expect(shouldNavigateBackInsideModal(false, true, 'https://linux.do/challenge-topic')).assertTrue();
    });
  });
}
