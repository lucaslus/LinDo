import { describe, beforeAll, it, expect } from '@ohos/hypium';
import { abilityDelegatorRegistry, Driver, ON, Component, Rect } from '@kit.TestKit';
import { window } from '@kit.ArkUI';
import { Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG: string = 'LinDoUiTest';
const BUNDLE_NAME: string = 'do.linux.lindo';
const ENTRY_ABILITY: string = 'EntryAbility';

async function sleep(ms: number): Promise<void> {
  return new Promise<void>((resolve) => {
    setTimeout(() => resolve(), ms);
  });
}

async function enterMainShellIfOnWelcome(driver: Driver): Promise<void> {
  const guestBtn: Component | null = await driver.findComponent(ON.text('先逛逛'));
  if (guestBtn !== null) {
    hilog.info(0x0000, TAG, 'Detected WelcomeView, tapping 先逛逛 to enter main shell');
    await guestBtn.click();
    await driver.delayMs(1200);
    return;
  }
  const continueGuest: Component | null = await driver.findComponent(ON.text('继续游客浏览'));
  if (continueGuest !== null) {
    hilog.info(0x0000, TAG, 'Detected GuestLoginGuideSheet, tapping 继续游客浏览');
    await continueGuest.click();
    await driver.delayMs(1200);
  }
}

export default function appSmokeUiTest(): void {
  describe('LinDoEmulatorUiSmokeSuite', () => {
    let delegator: abilityDelegatorRegistry.AbilityDelegator;
    let driver: Driver;

    beforeAll(async () => {
      delegator = abilityDelegatorRegistry.getAbilityDelegator();
      driver = Driver.create();
      const want: Want = {
        bundleName: BUNDLE_NAME,
        abilityName: ENTRY_ABILITY,
      };
      await delegator.startAbility(want);
      await driver.delayMs(2500);
    });

    it('coldStart_topAbilityIsEntryAbilityAndShellRenders', 0, async () => {
      const topAbility = await delegator.getCurrentTopAbility();
      expect(topAbility !== null && topAbility !== undefined).assertTrue();
      expect(topAbility.context.abilityInfo.name).assertEqual(ENTRY_ABILITY);

      if (await driver.findComponent(ON.text('先逛逛')) !== null) {
        const iconPicker = await driver.findComponent(ON.id('welcome_open_icon_picker'));
        const appearance = await driver.findComponent(ON.id('welcome_toggle_appearance'));
        const greeting = await driver.findComponent(ON.text('登录 Lindo'));
        const web = await driver.findComponent(ON.text('使用 Linuxdo 登录'));
        const browser = await driver.findComponent(ON.text('浏览器授权'));
        const scan = await driver.findComponent(ON.text('扫码 / 口令'));
        expect(iconPicker !== null && appearance !== null && greeting !== null && web !== null &&
          browser !== null && scan !== null).assertTrue();
        if (iconPicker !== null && greeting !== null && web !== null && browser !== null && scan !== null) {
          const scanBounds = await scan.getBounds();
          const browserBounds = await browser.getBounds();
          expect((await iconPicker.getBounds()).bottom < (await greeting.getBounds()).top).assertTrue();
          expect((await greeting.getBounds()).bottom < (await web.getBounds()).top).assertTrue();
          expect((await web.getBounds()).bottom < scanBounds.top).assertTrue();
          expect(Math.abs(browserBounds.top - scanBounds.top) <= 2 && browserBounds.right < scanBounds.left).assertTrue();
        }
        expect(await driver.findComponent(ON.text('下次打开直接看帖')) !== null).assertTrue();
        await scan?.click();
        await driver.waitForIdle(400, 3000);
        expect(await driver.findComponent(ON.text('口令登录')) !== null).assertTrue();
        expect(await driver.findComponent(ON.text('从相册识图')) !== null).assertTrue();
        expect(await driver.findComponent(ON.text('扫码登录')) !== null).assertTrue();
        expect(await driver.findComponent(ON.text('生成登录码')) === null).assertTrue();
        await driver.pressBack();
        await driver.waitForIdle(400, 3000);
      }
      await enterMainShellIfOnWelcome(driver);
      await driver.waitForIdle(500, 3000);

      const homeTab: Component | null = await driver.findComponent(ON.text('首页'));
      const discoverTab: Component | null = await driver.findComponent(ON.text('发现'));
      const profileTab: Component | null = await driver.findComponent(ON.text('我的'));
      expect(homeTab !== null).assertTrue();
      expect(discoverTab !== null).assertTrue();
      expect(profileTab !== null).assertTrue();
    });

    it('home_toolbarHasFourAlignedIconsAndExclusiveInlineFilters', 0, async () => {
      await enterMainShellIfOnWelcome(driver);
      await driver.waitForIdle(500, 3000);
      const buttons: Component[] = [];
      for (const id of ['home_feed_category_filter_btn', 'home_feed_tag_filter_btn',
        'home_feed_refresh_btn', 'home_feed_layout_btn']) {
        const button: Component | null = await driver.findComponent(ON.id(id));
        expect(button !== null).assertTrue();
        if (button === null) {
          return;
        }
        buttons.push(button);
      }
      const first: Readonly<Rect> = await buttons[0].getBounds();
      let end: number = first.right;
      expect(first.right > first.left && first.bottom > first.top).assertTrue();
      for (let i = 1; i < buttons.length; i++) {
        const bounds: Readonly<Rect> = await buttons[i].getBounds();
        expect(Math.abs(bounds.top - first.top) <= 1 && Math.abs(bounds.bottom - first.bottom) <= 1).assertTrue();
        expect(Math.abs(bounds.left - end) <= 1).assertTrue();
        expect(Math.abs(bounds.right - bounds.left - (first.right - first.left)) <= 1).assertTrue();
        end = bounds.right;
      }
      expect(await driver.findComponent(ON.text('分类')) === null).assertTrue();
      await buttons[0].click();
      await driver.waitForIdle(400, 2500);
      expect(await driver.findComponent(ON.id('home_category_filter_panel')) !== null).assertTrue();
      await buttons[1].click();
      await driver.waitForIdle(400, 2500);
      expect(await driver.findComponent(ON.id('home_category_filter_panel')) === null).assertTrue();
      expect(await driver.findComponent(ON.id('home_tag_filter_panel')) !== null).assertTrue();
      await buttons[1].click();
      await driver.waitForIdle(400, 2500);
      expect(await driver.findComponent(ON.id('home_tag_filter_panel')) === null).assertTrue();
    });

    it('search_userScopeHidesPostFiltersAndRestoresThemOnReturn', 0, async () => {
      await enterMainShellIfOnWelcome(driver);
      await driver.waitForIdle(400, 2500);
      const search = await driver.findComponent(ON.id('home_global_search'));
      expect(search !== null).assertTrue();
      await search?.click();
      await driver.waitForIdle(400, 2500);
      const users = await driver.findComponent(ON.id('search_scope_users'));
      expect(users !== null).assertTrue();
      expect(await driver.findComponent(ON.text('更多筛选')) !== null).assertTrue();
      await users?.click();
      await driver.waitForIdle(400, 2500);
      expect(await driver.findComponent(ON.text('更多筛选')) === null).assertTrue();
      expect(await driver.findComponent(ON.text('仅搜标题')) === null).assertTrue();
      const all = await driver.findComponent(ON.id('search_scope_all'));
      expect(all !== null).assertTrue();
      await all?.click();
      await driver.waitForIdle(400, 2500);
      expect(await driver.findComponent(ON.text('更多筛选')) !== null).assertTrue();
      const back = await driver.findComponent(ON.id('search_back'));
      expect(back !== null).assertTrue();
      await back?.click();
      await driver.waitForIdle(400, 2500);
    });

    it('dock_tapsReachAllFourPagesAndOpenPublishWithoutChangingTabs', 0, async () => {
      await enterMainShellIfOnWelcome(driver);
      // Tap the visible row, including the non-page Publish action. Checking
      // that a label exists alone misses broken hit testing on a glass bar.
      const tap = async (item: string): Promise<void> => {
        const slot = await driver.findComponent(ON.id('bottom_nav_' + item));
        expect(slot !== null).assertTrue();
        await slot?.click();
        await driver.waitForIdle(400, 3000);
      };
      await tap('DISCOVER');
      expect(await driver.findComponent(ON.text('微应用')) !== null).assertTrue();
      await tap('MESSAGES');
      const notificationTab = await driver.findComponent(ON.text('通知'));
      const guestNotice = await driver.findComponent(ON.text('登录后查看消息通知'));
      expect(notificationTab !== null || guestNotice !== null).assertTrue();
      await tap('PROFILE');
      expect(await driver.findComponent(ON.text('账号与登录')) !== null).assertTrue();
      await tap('HOME');
      expect(await driver.findComponent(ON.id('home_global_search')) !== null).assertTrue();
      await tap('PUBLISH');
      const composer = await driver.findComponent(ON.text('新话题'));
      const guestPrompt = await driver.findComponent(ON.text('登录后发布新话题'));
      expect(composer !== null || guestPrompt !== null).assertTrue();
      await driver.pressBack();
      await driver.waitForIdle(400, 3000);
      expect(await driver.findComponent(ON.id('home_global_search')) !== null).assertTrue();
      expect(await driver.findComponent(ON.text('登录后发布新话题')) === null).assertTrue();
      expect(await driver.findComponent(ON.text('新话题')) === null).assertTrue();
    });

    it('navigation_switchesDiscoverProfileAndChecksEchPolicyRow', 0, async () => {
      await enterMainShellIfOnWelcome(driver);

      const discoverTab: Component | null = await driver.findComponent(ON.text('发现'));
      expect(discoverTab !== null).assertTrue();
      if (discoverTab !== null) {
        await discoverTab.click();
        await driver.delayMs(800);
      }
      expect(await driver.findComponent(ON.text('微应用')) !== null).assertTrue();
      const hotTopicsHeading: Component | null = await driver.findComponent(ON.text('热门话题'));
      const ecosystemHeading: Component | null = await driver.findComponent(ON.text('官方生态'));
      expect(hotTopicsHeading !== null || ecosystemHeading !== null).assertTrue();

      const profileTab: Component | null = await driver.findComponent(ON.text('我的'));
      expect(profileTab !== null).assertTrue();
      if (profileTab !== null) {
        await profileTab.click();
        await driver.delayMs(800);
      }

      // Scroll down in Profile settings to verify ECH routing policy setting row renders
      const ability = await delegator.getCurrentTopAbility();
      const appWindow = await window.getLastWindow(ability.context);
      const bounds = appWindow.getWindowProperties().windowRect;
      const midX: number = bounds.left + Math.floor(bounds.width / 2);
      const startY: number = bounds.top + Math.floor(bounds.height * 0.72);
      const endY: number = bounds.top + Math.floor(bounds.height * 0.25);
      let echRow: Component | null = await driver.findComponent(ON.text('ECH 直连策略'));
      for (let attempt: number = 0; attempt < 4 && echRow === null; attempt++) {
        await driver.swipe(midX, startY, midX, endY, 1200);
        await driver.delayMs(500);
        echRow = await driver.findComponent(ON.text('ECH 直连策略'));
      }
      expect(echRow !== null).assertTrue();
      if (echRow !== null) {
        // Check the two choices. Native routing requires a separate connectivity test.
        await echRow.click();
        await driver.delayMs(500);
        const smartAuto: Component | null = await driver.findComponent(ON.text('智能推荐'));
        const systemDefault: Component | null = await driver.findComponent(ON.text('跟随系统网络'));
        expect(smartAuto !== null && systemDefault !== null).assertTrue();
      }

      const homeTab: Component | null = await driver.findComponent(ON.text('首页'));
      expect(homeTab !== null).assertTrue();
      if (homeTab !== null) {
        await homeTab.click();
        await driver.delayMs(600);
      }
    });

    it('feed_scrollGestureRemainsStableWithoutCrash', 0, async () => {
      await enterMainShellIfOnWelcome(driver);
      const ability = await delegator.getCurrentTopAbility();
      const appWindow = await window.getLastWindow(ability.context);
      const bounds = appWindow.getWindowProperties().windowRect;
      const midX: number = bounds.left + Math.floor(bounds.width * 0.20);
      const yBottom: number = bounds.top + Math.floor(bounds.height * 0.70);
      const yTop: number = bounds.top + Math.floor(bounds.height * 0.30);

      await driver.swipe(midX, yBottom, midX, yTop, 1000);
      await sleep(400);
      await driver.swipe(midX, yTop, midX, yBottom, 1000);
      await driver.waitForIdle(500, 3000);

      const topAbility = await delegator.getCurrentTopAbility();
      expect(topAbility.context.abilityInfo.name).assertEqual(ENTRY_ABILITY);
    });
  });
}
