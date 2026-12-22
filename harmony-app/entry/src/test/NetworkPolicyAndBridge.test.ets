import { HarmonyPreview } from '../main/ets/core/update/HarmonyPreview';
import { describe, beforeEach, it, expect } from '@ohos/hypium';
import {
  AdaptiveTokenBucket,
  BackgroundChallengeDecision,
  BackgroundChallengeTracker,
  ChallengeLoopDetector,
  challengeReadKey,
  EchDirectMicroPacer,
  ForegroundChallenge429Result,
  isPassiveBackgroundPollUrl,
  NetworkPolicyEngine,
  PriorityGate,
  PriorityPermit,
  ReadingTimingBackoff,
  SlidingWindowPacer,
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
  BridgeHttpRequestConfig,
  BridgeHttpResponse,
  BridgeTimeoutBudget,
  ClearanceSettleTracker,
  POST_CHALLENGE_SETTLE_404_BUDGET_MS,
  WebBridgeContract,
  canOfferForceDirectRecovery,
  canOfferSmartAutoRecovery,
  describeChallengeWidgetSubresourceBlocked,
  describeCircuitBreakerRecovery,
  describeDirectFailedWithEchDisabled,
  isChallengeFramePageLoopingConsoleMessage,
  isCriticalChallengeWidgetSubresourceFailure,
  isVerificationChallengeLooping,
} from '../main/ets/core/network/WebBridgeContract';

export default function networkPolicyAndBridgeTest(): void {
  describe('NetworkPolicyAndBridgeSuite', () => {
    beforeEach(() => {
      NetworkPolicyEngine.resetForTest();
    });

    it('foregroundPresence_expiresAtSixtySecondsAndNeverMarksBackground', 0, () => {
      const active: Record<string, string> = {};
      WebBridgeContract.applyPresenceHeaders(active, true, false, true, 1000, 60999);
      expect(active['Discourse-Logged-In']).assertEqual('true');
      expect(active['Discourse-Present']).assertEqual('true');
      expect(active['Discourse-Background'] === undefined).assertTrue();
      const idle: Record<string, string> = {};
      WebBridgeContract.applyPresenceHeaders(idle, true, false, true, 1000, 61000);
      expect(idle['Discourse-Present'] === undefined).assertTrue();
      const silent: Record<string, string> = {};
      WebBridgeContract.applyPresenceHeaders(silent, true, true, true, 1000, 1100);
      expect(silent['Discourse-Present'] === undefined).assertTrue();
      expect(silent['Discourse-Background']).assertEqual('true');
      const paused: Record<string, string> = {};
      WebBridgeContract.applyPresenceHeaders(paused, false, false, false, 1000, 1100);
      expect(paused['Discourse-Present'] === undefined).assertTrue();
      expect(paused['Discourse-Logged-In'] === undefined).assertTrue();
    });

    it('presence_requiresLoginAndAnInteractionSinceResume', 0, () => {
      const guest: Record<string, string> = {};
      WebBridgeContract.applyPresenceHeaders(guest, false, false, true, 1000, 1100);
      expect(guest['Discourse-Present'] === undefined).assertTrue();
      const resumed: Record<string, string> = {};
      WebBridgeContract.applyPresenceHeaders(resumed, true, false, true, 0, 1100);
      expect(resumed['Discourse-Present'] === undefined).assertTrue();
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

    it('cf429Classifier_v1161_backsOff30sThen60sAndHonorsManualRetryAndVerify', 0, () => {
      const now: number = 1_700_000_100_000;
      const readKey: string = challengeReadKey(1, 'GET', 'https://linux.do/latest.json');

      // First hit: 30s backoff + pauses auto reads for this target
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
      expect(NetworkPolicyEngine.isChallenge429BackingOff(now + 1_000)).assertTrue();
      expect(NetworkPolicyEngine.isPausedChallengeRead(readKey, now + 1_000)).assertTrue();

      // Manual recovery grants a one-shot manual retry token for the paused read
      NetworkPolicyEngine.prepareForManualRecovery(now + 4_000);
      expect(NetworkPolicyEngine.consumeManualChallengeRetry(readKey, now + 4_500)).assertTrue();
      expect(NetworkPolicyEngine.consumeManualChallengeRetry(readKey, now + 4_600)).assertFalse();

      // After first 30s backoff expires, repeated manual hit on same read escalates with 60s backoff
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

      // Verify pass clears CF 429 backoff cleanly
      NetworkPolicyEngine.clearChallenge429BackoffOnVerifyPass();
      expect(NetworkPolicyEngine.isChallenge429BackingOff(now + 32_000)).assertFalse();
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
      // Background 429 blocks background reads and image resume, without setting global foreground Retry-After
      NetworkPolicyEngine.recordBackgroundRateLimit(20_000, now);
      expect(NetworkPolicyEngine.shouldBlockBackgroundForRateLimit(now + 1_000)).assertTrue();
      expect(NetworkPolicyEngine.getServerRateLimitUntilMs(now + 1_000)).assertEqual(0);
      expect(NetworkPolicyEngine.canResumePostImage(now + 1_000)).assertFalse();

      NetworkPolicyEngine.resetForTest();

      // Long 30s server cooldown blocks background & auto foreground probe; manual recovery MUST NOT clear active Retry-After
      NetworkPolicyEngine.recordServerRateLimit(30_000, now);
      expect(NetworkPolicyEngine.shouldBlockBackgroundForRateLimit(now + 1_000)).assertTrue();
      expect(NetworkPolicyEngine.tryAcquireForegroundRateLimitProbe(now + 1_000)).assertFalse();

      NetworkPolicyEngine.prepareForManualRecovery(now + 2_000);
      expect(NetworkPolicyEngine.getServerRateLimitUntilMs(now + 2_000) > now + 2_000).assertTrue();
      expect(NetworkPolicyEngine.shouldBlockBackgroundForRateLimit(now + 2_000)).assertTrue();

      // Short 5s cooldown allows a single foreground probe
      NetworkPolicyEngine.resetForTest();
      NetworkPolicyEngine.recordServerRateLimit(5_000, now);
      expect(NetworkPolicyEngine.shouldBlockBackgroundForRateLimit(now + 1_000)).assertTrue();
      expect(NetworkPolicyEngine.tryAcquireForegroundRateLimitProbe(now + 1_000)).assertTrue();
      expect(NetworkPolicyEngine.tryAcquireForegroundRateLimitProbe(now + 1_000)).assertFalse();
      NetworkPolicyEngine.releaseForegroundRateLimitProbe(false);
      expect(NetworkPolicyEngine.isForegroundRateLimitProbeActive()).assertFalse();
    });

    it('networkHistory_dnsClassificationHysteresisProxyAndPersistence', 0, () => {
      // Strict RFC 2544 Fake-IP classification (198.18.0.0/15 only; 172.19.x.x is UNKNOWN, not FAKE_IP)
      expect(classifySystemDnsAddresses(['198.18.0.1'])).assertEqual('FAKE_IP');
      expect(classifySystemDnsAddresses(['198.19.255.254'])).assertEqual('FAKE_IP');
      expect(classifySystemDnsAddresses(['172.19.0.1'])).assertEqual('UNKNOWN');
      expect(classifySystemDnsAddresses(['10.0.0.1'])).assertEqual('UNKNOWN');
      expect(classifySystemDnsAddresses(['104.21.1.1'])).assertEqual('PUBLIC');
      expect(classifySystemDnsAddresses(['2606:4700::1'])).assertEqual('PUBLIC');

      // Provisional hint cleared by 1 PUBLIC; live FAKE_IP requires 2 consecutive PUBLIC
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

      // Proxy exclusion matcher
      expect(ForumProxyMatcher.applies('linux.do', true, false, false, ['localhost', '127.0.0.1'])).assertTrue();
      expect(ForumProxyMatcher.applies('linux.do', true, false, false, ['*.linux.do'])).assertFalse();
      expect(ForumProxyMatcher.applies('linux.do', true, false, false, ['*'])).assertFalse();
      expect(ForumProxyMatcher.applies('linux.do', false, false, false, [])).assertFalse();

      // Salted SHA-256 NetworkHistory persistence + TTL + clear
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

    it('webBridgeContract_timeoutMatrixPreserves5sHeadroom', 0, () => {
      const profiles: BridgeTimeoutBudget[] = [
        WebBridgeContract.computeTimeouts(true, false),
        WebBridgeContract.computeTimeouts(true, true),
        WebBridgeContract.computeTimeouts(false, false),
        WebBridgeContract.computeTimeouts(false, true),
      ];
      for (let i: number = 0; i < profiles.length; i++) {
        const b: BridgeTimeoutBudget = profiles[i];
        expect(b.jsHardCapMs > 0).assertTrue();
        expect(b.nativeTimeoutMs >= b.jsHardCapMs + 5_000).assertTrue();
      }
    });

    it('webBridgeContract_sanitizesForbiddenHeadersAndDetectsLocal502', 0, () => {
      const raw: Map<string, string> = new Map<string, string>();
      raw.set('Cookie', '_t=secret');
      raw.set('User-Agent', 'spoof');
      raw.set('X-CSRF-Token', 'csrf_123');
      raw.set('Accept', 'application/json');
      const cleaned: Record<string, string> = WebBridgeContract.sanitizeJsHeaders(raw, true);
      expect(cleaned['Cookie'] === undefined).assertTrue();
      expect(cleaned['User-Agent'] === undefined).assertTrue();
      expect(cleaned['X-CSRF-Token']).assertEqual('csrf_123');
      expect(cleaned['Accept']).assertEqual('application/json');

      expect(WebBridgeContract.isLocalGatewayTransportFailure502(502, 'upstream tls handshake timeout for linux.do')).assertTrue();
      expect(WebBridgeContract.requiresExternalStickyRotateForLocal502(502, 'pooled h2 send timeout')).assertTrue();
      expect(WebBridgeContract.isLocalGatewayTransportFailure502(502, '<html>Cloudflare 502</html>')).assertFalse();
      expect(WebBridgeContract.isValidLinuxDoDocumentUrl('https://linux.do/__lindo_bridge__')).assertTrue();
      expect(WebBridgeContract.isValidLinuxDoDocumentUrl('https://evil.example.com/')).assertFalse();

      const cfg: BridgeHttpRequestConfig = new BridgeHttpRequestConfig(
        'req_1',
        'https://linux.do/latest.json',
        'GET',
        {},
        '',
        'https://linux.do/',
        'guest',
        '',
        false,
        true,
        WebBridgeContract.computeTimeouts(true, true)
      );
      const script: string = WebBridgeContract.buildHttpBridgeScript(cfg);
      expect(script).assertContain('Discourse-Background');
    });

    it('v1163_pacerSlotSpacingBucketBurstPriorityBypassAndEarlyRetryCap', 0, async () => {
      // 1. SlidingWindowPacer +100ms tail slot spacing when window is full
      const pacer: SlidingWindowPacer = new SlidingWindowPacer(2, 3000);
      expect(pacer.reserveDelayMs(1000)).assertEqual(0);
      expect(pacer.reserveDelayMs(1000)).assertEqual(0);
      expect(pacer.reserveDelayMs(1000)).assertEqual(3000);
      expect(pacer.reserveDelayMs(1000)).assertEqual(3100);

      // 2. AdaptiveTokenBucket scales burst ceiling proportionally after 429
      const bucket: AdaptiveTokenBucket = new AdaptiveTokenBucket(2.0, 0.5, 4.0, 6.0);
      expect(bucket.currentMaxBurst()).assertEqual(6.0);
      bucket.onTrue429(2000);
      expect(bucket.currentMaxBurst() < 6.0).assertTrue();
      expect(bucket.currentMaxBurst() >= 2.0).assertTrue();

      // 3. PriorityGate lets foreground bypass a queued low waiter blocked on maxLowInflight
      const gate: PriorityGate = new PriorityGate(3, 1, 4000);
      const low1: PriorityPermit = await gate.acquire('low', 1000);
      let low2Resolved: boolean = false;
      const low2Promise: Promise<PriorityPermit> = gate.acquire('low', 1000).then((p: PriorityPermit): PriorityPermit => {
        low2Resolved = true;
        return p;
      });
      const fgPermit: PriorityPermit = await gate.acquire('normal', 1010);
      expect(low2Resolved).assertFalse();
      expect(gate.getInflightCount()).assertEqual(2);
      fgPermit.release();
      low1.release();
      const low2: PriorityPermit = await low2Promise;
      expect(low2Resolved).assertTrue();
      low2.release();

      // 4. zero/expired Retry-After must NOT mask X-RateLimit-Reset or body wait_seconds
      const now: number = 1_900_000_000_000;
      const waitBody: string = '{"extras":{"wait_seconds":12}}';
      expect(NetworkPolicyEngine.serverRetryAfterMs('0', '8', waitBody, now)).assertEqual(8_000);
      expect(NetworkPolicyEngine.effectiveRetryAfter(429, '0', '1900000008', now)).assertEqual('8');
      expect(NetworkPolicyEngine.serverRetryAfterMs('0', '0', waitBody, now)).assertEqual(12_000);
      expect(NetworkPolicyEngine.serverRetryAfterMs('0', '', '', now)).assertEqual(0);

      // 5. Cf429AdaptiveClassifier earlyRetryUsed allows at most 1 early manual retry per active window,
      //    and automatic recovery (explicitRetry=false) never arms a manual retry bypass
      const rk: string = challengeReadKey(2, 'GET', 'https://linux.do/top.json');
      NetworkPolicyEngine.handleForegroundChallenge429(429, '<html>challenge</html>', '', false, now, rk);
      NetworkPolicyEngine.prepareForManualRecovery(now + 1_000, false);
      expect(NetworkPolicyEngine.consumeManualChallengeRetry(rk, now + 1_100)).assertFalse();

      NetworkPolicyEngine.prepareForManualRecovery(now + 2_000, true);
      expect(NetworkPolicyEngine.consumeManualChallengeRetry(rk, now + 2_100)).assertTrue();
      // Second manual retry inside same 30s backoff window is blocked by earlyRetryUsed
      NetworkPolicyEngine.prepareForManualRecovery(now + 3_000, true);
      expect(NetworkPolicyEngine.consumeManualChallengeRetry(rk, now + 3_100)).assertFalse();
    });

    it('v1163_releaseCheckBackoff_scopesOriginForQuotaAndEndpointForPlain403', 0, () => {
      const checks: ReleaseCheckBackoff = new ReleaseCheckBackoff();
      const latest: string = 'https://api.github.com/repos/lucaslus/LinDo/releases/latest';
      const beta: string = 'https://api.github.com/repos/lucaslus/LinDo/releases?per_page=20';
      const now: number = 1_770_000_000_000;

      const err1: ReleaseCheckRejectedError = checks.reject(beta, 403, '0', '0', '1770000008', now);
      expect(err1.waitMs).assertEqual(8_000);
      expect(err1.waitSource).assertEqual('quota-reset');
      // Unrelated origin unaffected
      checks.check('https://linux.do/latest.json', now);

      let blockedLatest: boolean = false;
      try {
        checks.check(latest, now + 7_999);
      } catch (_e) {
        blockedLatest = true;
      }
      expect(blockedLatest).assertTrue();
      // Unblocked once reset window elapses
      checks.check(latest, now + 8_000);

      // Plain 403 without quota exhaustion only blocks that specific endpoint
      const plainErr: ReleaseCheckRejectedError = checks.reject(beta, 403, '', '42', '1770003600', now + 10_000);
      expect(plainErr.waitMs).assertEqual(60_000);
      checks.check(latest, now + 11_000);
    });

    it('v1163_clearanceSettleTracker_sharedCsrfFailureAndCircuitBreakerGuidance', 0, () => {
      // 1. Budget expiry ends polling WITHOUT falsely claiming a fresh clearance settled
      const start: number = 1_800_000_000_000;
      const timeoutTracker: ClearanceSettleTracker = new ClearanceSettleTracker(
        ['cf_stale_1'],
        start,
        1250,
        POST_CHALLENGE_SETTLE_404_BUDGET_MS
      );
      expect(timeoutTracker.evaluateAll(['cf_stale_1'], start + 2_000)).assertFalse();
      expect(timeoutTracker.settledClearance).assertEqual('');
      expect(timeoutTracker.evaluateAll(['cf_stale_1'], start + POST_CHALLENGE_SETTLE_404_BUDGET_MS)).assertTrue();
      expect(timeoutTracker.settledClearance).assertEqual('');

      // 2. Fresh clearance must stay stable across the full 1250ms window; mid-window rotation resets timer
      const settleTracker: ClearanceSettleTracker = new ClearanceSettleTracker(['cf_old'], start);
      expect(settleTracker.evaluateAll(['cf_old', 'cf_fresh_a'], start + 250)).assertFalse();
      expect(settleTracker.settledClearance).assertEqual('');
      // Rotated before 1250ms elapsed -> stability clock resets at start + 1000
      expect(settleTracker.evaluateAll(['cf_fresh_b'], start + 1_000)).assertFalse();
      expect(settleTracker.evaluateAll(['cf_fresh_b'], start + 2_000)).assertFalse();
      expect(settleTracker.evaluateAll(['cf_fresh_b'], start + 2_250)).assertTrue();
      expect(settleTracker.settledClearance).assertEqual('cf_fresh_b');

      // 3. BridgeHttpResponse carries rateLimitReset & JS bridge script extracts x-ratelimit-reset + coalesces failed CSRF
      const resp: BridgeHttpResponse = new BridgeHttpResponse(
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
      expect(resp.rateLimitReset).assertEqual('1800000015');
      expect(resp.csrfSource).assertEqual('shared');

      const writeCfg: BridgeHttpRequestConfig = new BridgeHttpRequestConfig(
        'req_post_1',
        'https://linux.do/posts.json',
        'POST',
        {},
        'raw=hello',
        'https://linux.do/',
        'uid:42',
        '',
        false,
        false,
        WebBridgeContract.computeTimeouts(false, false)
      );
      const writeScript: string = WebBridgeContract.buildHttpBridgeScript(writeCfg);
      expect(writeScript).assertContain('x-ratelimit-reset');
      expect(writeScript).assertContain('csrf_shared');
      expect(writeScript).assertContain('sharedCsrfFailure');

      // 4. Non-destructive circuit-breaker guidance only offers system switch when BOTH ECH and VPN/proxy are active
      expect(describeCircuitBreakerRecovery(true, true)).assertContain('切换为跟随系统网络');
      expect(describeCircuitBreakerRecovery(true, false).includes('切换为跟随系统网络')).assertFalse();
      expect(describeCircuitBreakerRecovery(true, false)).assertContain('重新加载重试');
      expect(describeCircuitBreakerRecovery(false, true)).assertContain('challenges.cloudflare.com');
      expect(describeCircuitBreakerRecovery(false, false)).assertContain('切换网络环境');
    });

    it('v1164_cf429SessionHits_accumulatesAcrossReadsAndGatesVerifyAttention', 0, () => {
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

      // Hit on a different route after first window still increments cumulative sessionHits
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
      // Even after the short 429 cooldown expires, background traffic stays gated while verify attention is needed
      expect(NetworkPolicyEngine.shouldBlockBackgroundForRateLimit(now + 120_000)).assertTrue();

      // Confirmed 2xx clears attention gate; verify pass resets sessionHits to 0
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

    it('v1164_appUpdateManager_semverManifestAndSha256SumsSynthesis', 0, () => {
      expect(AppUpdateManager.CURRENT_VERSION).assertEqual('1.1.77-beta.1');
      expect(AppUpdateManager.CURRENT_BUILD_NUMBER).assertEqual(232);
      expect(AppUpdateManager.CURRENT_HARMONY_VERSION_CODE).assertEqual(1001232);
      AppUpdateManager.resetPreviewStateForTest();
      expect(AppUpdateManager.previewCheckDue(1_000_000)).assertTrue();
      expect(AppUpdateManager.hasAvailableUpdate()).assertFalse();

      // Semver prerelease ordering: 1.1.65 > 1.1.65-beta.1 > 1.1.64 > 1.1.64-beta.7 > 1.1.63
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
        '{"stable":{"tag_name":"v1.1.77","prerelease":false,"draft":false,"body":"- 下一正式版发布","assets":[{"name":"lindo-1.1.77-build233-harmony-arm64-signed.hap","browser_download_url":"https://github.com/lucaslus/LinDo/releases/download/v1.1.77/lindo-1.1.77-build233-harmony-arm64-signed.hap"}]},' +
        '"beta":{"tag_name":"v1.1.77-beta.2","prerelease":true,"draft":false,"body":"- Beta 2 增量优化","assets":[{"name":"lindo-1.1.77-beta.2-build233-harmony-arm64-signed.hap","browser_download_url":"https://github.com/lucaslus/LinDo/releases/download/v1.1.77-beta.2/lindo-1.1.77-beta.2-build233-harmony-arm64-signed.hap"}]}}';

      const unsafe: UpdateCheckInfo | null = AppUpdateManager.parseStaticManifestChannel(
        manifestJson.replace(/arm64-signed/g, 'arm64-unsigned'), false);
      expect(unsafe === null).assertTrue();
      const stableInfo: UpdateCheckInfo | null = AppUpdateManager.parseStaticManifestChannel(manifestJson, false);
      expect(stableInfo !== null).assertTrue();
      if (stableInfo !== null) {
        expect(stableInfo.hasUpdate).assertTrue();
        expect(stableInfo.hasHapAsset).assertTrue();
        expect(stableInfo.latestVersion).assertEqual('1.1.77');
        expect(stableInfo.releaseUrl).assertContain('lindo-1.1.77-build233-harmony-arm64-signed.hap');
      }

      const betaInfo: UpdateCheckInfo | null = AppUpdateManager.parseStaticManifestChannel(manifestJson, true);
      expect(betaInfo !== null).assertTrue();
      if (betaInfo !== null) {
        expect(betaInfo.hasUpdate).assertTrue();
        expect(betaInfo.isPrerelease).assertTrue();
        expect(betaInfo.latestVersion).assertEqual('1.1.77-beta.2');
      }

      const sumsText: string =
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef  lindo-1.1.77-build233-harmony-arm64-signed.hap\n' +
        'fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210  *Lindo-1.1.77-android.apk\n';
      const synthJson: string | null = AppUpdateManager.synthesizeReleaseJsonFromSums('v1.1.77', sumsText);
      expect(synthJson !== null).assertTrue();
      if (synthJson !== null) {
        const synthInfo: UpdateCheckInfo | null = AppUpdateManager.parseStaticManifestChannel(synthJson, false);
        expect(synthInfo !== null).assertTrue();
        if (synthInfo !== null) {
          expect(synthInfo.hasUpdate).assertTrue();
          expect(synthInfo.hasHapAsset).assertTrue();
          expect(synthInfo.releaseUrl).assertEqual(
            'https://github.com/lucaslus/LinDo/releases/download/v1.1.77/lindo-1.1.77-build233-harmony-arm64-signed.hap'
          );
        }
      }
    });

    it('v1164beta3_mediaCooldownPassiveQuietUrlsEchStickyRotateAndMicroPacer', 0, () => {
      // 1. Media 429 & challenge cooldowns clamp properly, block image resume, and clear on verify reset
      expect(NetworkPolicyEngine.isMediaInCooldown(1_000)).assertFalse();
      expect(NetworkPolicyEngine.noteMediaRateLimit(true, '', 1_000)).assertEqual(8_000);
      expect(NetworkPolicyEngine.isMediaInCooldown(8_999)).assertTrue();
      expect(NetworkPolicyEngine.canResumePostImage(5_000, false, 0)).assertFalse();
      expect(NetworkPolicyEngine.isMediaInCooldown(9_000)).assertFalse();
      expect(Math.abs(NetworkPolicyEngine.currentMediaRate() - 1.1) < 0.01).assertTrue();

      NetworkPolicyEngine.noteMediaRateLimit(false, '120', 10_000);
      expect(NetworkPolicyEngine.isMediaInCooldown(69_999)).assertTrue();
      expect(NetworkPolicyEngine.isMediaInCooldown(70_000)).assertFalse();
      NetworkPolicyEngine.noteMediaRateLimit(true, '', 80_000);
      NetworkPolicyEngine.clearChallenge429BackoffOnVerifyPass();
      expect(NetworkPolicyEngine.isMediaInCooldown(81_000)).assertFalse();

      // 2. Passive background poll URL classifier matches passive polls/timings and excludes explicit user writes
      expect(isPassiveBackgroundPollUrl('GET', 'https://linux.do/chat/api/me/channels')).assertTrue();
      expect(isPassiveBackgroundPollUrl('GET', 'https://linux.do/t/12345/posts.json?post_number=10')).assertTrue();
      expect(isPassiveBackgroundPollUrl('POST', 'https://linux.do/topics/timings')).assertTrue();
      expect(isPassiveBackgroundPollUrl('PUT', 'https://linux.do/notifications/mark-read.json')).assertFalse();
      expect(isPassiveBackgroundPollUrl('POST', 'https://linux.do/posts.json')).assertFalse();

      // 3. ECH sticky IP rotation triggers within 5m post-pass (60s debounced) or on >=2 recent challenge-429 hits
      const det: ChallengeLoopDetector = new ChallengeLoopDetector();
      const t0: number = 500_000;
      det.noteVerifyPassed(t0);
      det.noteChallenge429(t0 + 13_000);
      expect(det.shouldRotateEchStickyIpOnChallenge429(false, false, t0 + 13_000)).assertFalse();
      expect(det.shouldRotateEchStickyIpOnChallenge429(true, true, t0 + 13_000)).assertFalse();
      expect(det.shouldRotateEchStickyIpOnChallenge429(true, false, t0 + 13_000)).assertTrue();
      // Debounced within 60s cooldown so a retry 2s later does not double-rotate
      expect(det.shouldRotateEchStickyIpOnChallenge429(true, false, t0 + 15_000)).assertFalse();
      // Still allowed inside 5m post-pass window once 60s cooldown elapses (240s <= 300s)
      det.noteChallenge429(t0 + 240_000);
      expect(det.shouldRotateEchStickyIpOnChallenge429(true, false, t0 + 240_000)).assertTrue();

      // Fresh detector without prior verify pass rotates on >=2 recent challenge-429 hits
      const det2: ChallengeLoopDetector = new ChallengeLoopDetector();
      det2.noteChallenge429(t0);
      expect(det2.shouldRotateEchStickyIpOnChallenge429(true, false, t0)).assertFalse();
      det2.noteChallenge429(t0 + 30_000);
      expect(det2.shouldRotateEchStickyIpOnChallenge429(true, false, t0 + 30_000)).assertTrue();

      // Background sticky rotate also enforces 60s cooldown
      expect(det2.tryAcquireBackgroundStickyRotate(true, false, t0 + 31_000)).assertFalse();
      expect(det2.tryAcquireBackgroundStickyRotate(true, false, t0 + 91_000)).assertTrue();

      // BackgroundChallengeTracker: telemetry challenges never poison clearance or rotate sticky IP;
      // real non-telemetry writes and missing-clearance reads still prewarm/rotate per Rust canonical contract.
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

      // 4. First soft challenge-429 cross-op guard caps at 6s when holding clearance; escalates on >=2 or cold miss
      expect(NetworkPolicyEngine.effectiveGlobalChallenge429CooldownMs(30_000, 1, false)).assertEqual(6_000);
      expect(NetworkPolicyEngine.effectiveGlobalChallenge429CooldownMs(30_000, 2, false)).assertEqual(30_000);
      expect(NetworkPolicyEngine.effectiveGlobalChallenge429CooldownMs(30_000, 1, true)).assertEqual(30_000);

      // 5. ECH direct micro-pacer lets first 3 requests in 6s pass at 0ms, then pads 280ms only when echActive=true
      const micro: EchDirectMicroPacer = new EchDirectMicroPacer();
      const m0: number = 900_000;
      for (let i = 0; i < 6; i++) {
        expect(micro.reserveDelayMs(false, m0)).assertEqual(0);
      }
      for (let i = 0; i < 3; i++) {
        expect(micro.reserveDelayMs(true, m0)).assertEqual(0);
      }
      expect(micro.reserveDelayMs(true, m0)).assertEqual(280);
      expect(micro.reserveDelayMs(true, m0)).assertEqual(560);
      expect(micro.reserveDelayMs(true, m0 + 6_600)).assertEqual(0);
    });

    it('v1165_widgetSubresourceBlockAndSmartAutoRecoveryHelpers', 0, () => {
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
      expect(describeChallengeWidgetSubresourceBlocked(false, true)).assertContain('智能推荐');
      expect(describeDirectFailedWithEchDisabled()).assertContain('智能推荐');
    });

    it('v1171_defaultForceDirectRoutingChromiumMajorAndTimingBackoff', 0, () => {
      // 1. Default routing mode normalization & 3-way modes
      expect(normalizeEchRoutingMode('')).assertEqual('ech_force_direct');
      expect(normalizeEchRoutingMode('ech_force_direct')).assertEqual('ech_force_direct');
      expect(normalizeEchRoutingMode('force_direct')).assertEqual('ech_force_direct');
      expect(normalizeEchRoutingMode('smart_auto')).assertEqual('smart_auto');
      expect(normalizeEchRoutingMode('system_default')).assertEqual('system_default');

      // 2. Chromium major version parser for HarmonyOS 5.0 (M114) vs HarmonyOS 6.0 (M132)
      expect(parseChromiumMajorVersion('Mozilla/5.0 (Phone; OpenHarmony 5.0) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/114.0.0.0 Safari/537.36 ArkWeb/4.1.6.1 Mobile')).assertEqual(114);
      expect(parseChromiumMajorVersion('Mozilla/5.0 (Phone; OpenHarmony 6.0) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36 ArkWeb/6.0.0.1 Mobile')).assertEqual(132);
      expect(parseChromiumMajorVersion('114.0.5735.196')).assertEqual(114);
      expect(parseChromiumMajorVersion('UnknownBrowser/1.0')).assertEqual(0);

      // 3. decideHarmonyEchRoute: ech_force_direct bypasses VPN when physical NIC bind is permitted, yields cleanly on lockdown VPN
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
      expect(proxyPriorityClean.wantEchDirect).assertTrue();

      // 4. Verification challenge loop detection & one-click force-direct rescue eligibility
      expect(isVerificationChallengeLooping(2, 12_000)).assertFalse();
      expect(isVerificationChallengeLooping(3, 7_500)).assertFalse();
      expect(isVerificationChallengeLooping(3, 8_000)).assertTrue();
      expect(isVerificationChallengeLooping(4, 1_000)).assertTrue();

      expect(canOfferForceDirectRecovery('smart_auto', true, false, false, true, '')).assertTrue();
      expect(canOfferForceDirectRecovery('system_default', true, false, false, true, '')).assertTrue();
      expect(canOfferForceDirectRecovery('ech_force_direct', true, false, false, true, '')).assertFalse();
      expect(canOfferForceDirectRecovery('smart_auto', true, false, true, true, '')).assertFalse();

      // 5. ReadingTimingBackoff: 120s -> 240s -> 300s per sessionGen, resets on gen change
      const tb: ReadingTimingBackoff = new ReadingTimingBackoff();
      expect(tb.record(1, 10_000)).assertEqual(120_000);
      // Deduped inside 4s window
      expect(tb.record(1, 12_000)).assertEqual(118_000);
      expect(tb.record(1, 20_000)).assertEqual(240_000);
      expect(tb.record(1, 30_000)).assertEqual(300_000);
      expect(tb.remainingMs(2, 35_000)).assertEqual(0);
      expect(tb.record(2, 35_000)).assertEqual(120_000);
      tb.reset();
      expect(tb.remainingMs(2, 35_000)).assertEqual(0);
    });
  });
}
