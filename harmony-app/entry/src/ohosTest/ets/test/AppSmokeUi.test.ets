import { describe, beforeAll, it, expect } from '@ohos/hypium';
import { abilityDelegatorRegistry, Driver, ON, Component, Rect, MatchPattern } from '@kit.TestKit';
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

async function tapAtCenter(driver: Driver, id: string): Promise<void> {
  const target: Component | null = await driver.findComponent(ON.id(id));
  expect(target !== null).assertTrue();
  if (target !== null) {
    const bounds: Readonly<Rect> = await target.getBounds();
    await driver.click(Math.floor((bounds.left + bounds.right) / 2), Math.floor((bounds.top + bounds.bottom) / 2));
  }
  await driver.waitForIdle(500, 3000);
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
      const hot = await driver.findComponent(ON.id('feed_sort_hot'));
      const top = await driver.findComponent(ON.id('feed_sort_top'));
      expect(hot !== null && top !== null).assertTrue();
      expect(await driver.findComponent(ON.text('热门')) !== null).assertTrue();
      expect(await driver.findComponent(ON.text('排行榜')) !== null).assertTrue();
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
      const category = 'home_category_filter_panel';
      const tags = 'home_tag_filter_panel';
      const expectFilterState = async (categoryOpen: boolean, tagsOpen: boolean): Promise<void> => {
        expect((await driver.findComponent(ON.id(category)) !== null) === categoryOpen).assertTrue();
        expect((await driver.findComponent(ON.id(tags)) !== null) === tagsOpen).assertTrue();
      };
      await expectFilterState(false, false);
      await tapAtCenter(driver, 'home_feed_category_filter_btn');
      await expectFilterState(true, false);
      await tapAtCenter(driver, 'home_feed_tag_filter_btn');
      await expectFilterState(false, true);
      await tapAtCenter(driver, 'home_feed_category_filter_btn');
      await expectFilterState(true, false);
      await tapAtCenter(driver, 'home_feed_category_filter_btn');
      await expectFilterState(false, false);
      await tapAtCenter(driver, 'home_feed_tag_filter_btn');
      await expectFilterState(false, true);
      await tapAtCenter(driver, 'home_feed_tag_filter_btn');
      await expectFilterState(false, false);
    });

    it('search_userScopeHidesPostFiltersAndRestoresThemOnReturn', 0, async () => {
      await enterMainShellIfOnWelcome(driver);
      await driver.waitForIdle(400, 2500);
      await tapAtCenter(driver, 'home_global_search');
      await driver.delayMs(280);
      const users = await driver.findComponent(ON.id('search_scope_users'));
      expect(users !== null).assertTrue();
      expect(await driver.findComponent(ON.text('更多筛选')) !== null).assertTrue();
      await tapAtCenter(driver, 'search_scope_users');
      await driver.waitForIdle(400, 2500);
      expect(await driver.findComponent(ON.text('更多筛选')) === null).assertTrue();
      expect(await driver.findComponent(ON.text('仅搜标题')) === null).assertTrue();
      const all = await driver.findComponent(ON.id('search_scope_all'));
      expect(all !== null).assertTrue();
      await tapAtCenter(driver, 'search_scope_all');
      await driver.waitForIdle(400, 2500);
      expect(await driver.findComponent(ON.text('更多筛选')) !== null).assertTrue();
      await tapAtCenter(driver, 'search_back');
      expect(await driver.findComponent(ON.id('global_search_input')) === null).assertTrue();
      expect(await driver.findComponent(ON.id('home_global_search')) !== null).assertTrue();
    });

    it('discoverAndMessages_headerControlsReachTheirTargets', 0, async () => {
      await enterMainShellIfOnWelcome(driver);
      await tapAtCenter(driver, 'bottom_nav_DISCOVER');
      await tapAtCenter(driver, 'discover_mini_apps');
      expect(await driver.findComponent(ON.text('应用广场')) !== null).assertTrue();
      await driver.pressBack();
      await driver.waitForIdle(500, 3000);
      expect(await driver.findComponent(ON.text('应用广场')) === null).assertTrue();
      await tapAtCenter(driver, 'discover_search');
      expect(await driver.findComponent(ON.id('global_search_input')) !== null).assertTrue();
      await tapAtCenter(driver, 'search_back');
      expect(await driver.findComponent(ON.id('global_search_input')) === null).assertTrue();
      expect(await driver.findComponent(ON.id('discover_search')) !== null).assertTrue();

      await tapAtCenter(driver, 'bottom_nav_MESSAGES');
      if (await driver.findComponent(ON.id('messages_header_login')) !== null) {
        await tapAtCenter(driver, 'messages_header_login');
        expect(await driver.findComponent(ON.text('继续游客浏览')) !== null).assertTrue();
        await driver.pressBack();
        await driver.waitForIdle(500, 3000);
        expect(await driver.findComponent(ON.text('继续游客浏览')) === null).assertTrue();
      } else {
        await tapAtCenter(driver, 'messages_header_tab_pm');
        expect(await driver.findComponent(ON.id('messages_header_compose_pm')) !== null).assertTrue();
        await tapAtCenter(driver, 'messages_header_tab_notifications');
        expect(await driver.findComponent(ON.id('messages_header_compose_pm')) === null).assertTrue();
      }
      await tapAtCenter(driver, 'bottom_nav_HOME');
      expect(await driver.findComponent(ON.id('home_global_search')) !== null).assertTrue();
    });

    it('dock_tapsReachAllFourPagesAndOpenPublishWithoutChangingTabs', 0, async () => {
      await enterMainShellIfOnWelcome(driver);
      // Tap the visible row, including the non-page Publish action. Checking
      // that a label exists alone misses broken hit testing on a glass bar.
      const tap = (item: string): Promise<void> => tapAtCenter(driver, 'bottom_nav_' + item);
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
        const echBounds: Readonly<Rect> = await echRow.getBounds();
        if (echBounds.bottom > bounds.top + Math.floor(bounds.height * 0.65)) {
          await driver.swipe(midX, startY, midX, bounds.top + Math.floor(bounds.height * 0.42), 1200);
          await driver.delayMs(500);
          echRow = await driver.findComponent(ON.text('ECH 直连策略'));
          expect(echRow !== null).assertTrue();
        }
      }
      if (echRow !== null) {
        // Check the two choices. Native routing requires a separate connectivity test.
        await echRow.click();
        await driver.delayMs(500);
        let smartAuto: Component | null = await driver.findComponent(ON.text('智能推荐'));
        let systemDefault: Component | null = await driver.findComponent(ON.text('跟随系统网络'));
        if (smartAuto === null || systemDefault === null) {
          await driver.swipe(midX, startY, midX, bounds.top + Math.floor(bounds.height * 0.45), 1200);
          await driver.delayMs(500);
          smartAuto = await driver.findComponent(ON.text('智能推荐'));
          systemDefault = await driver.findComponent(ON.text('跟随系统网络'));
        }
        expect(smartAuto !== null && systemDefault !== null).assertTrue();
      }

      const homeTab: Component | null = await driver.findComponent(ON.text('首页'));
      expect(homeTab !== null).assertTrue();
      if (homeTab !== null) {
        await homeTab.click();
        await driver.delayMs(600);
      }
    });

    it('reader_moreButtonShowsActionsAndBackClosesOnlyTheToolbar', 0, async () => {
      await enterMainShellIfOnWelcome(driver);
      if (await driver.findComponent(ON.id('home_global_search')) === null) {
        await tapAtCenter(driver, 'bottom_nav_HOME');
      }
      const topic = await driver.waitForComponent(ON.id('home_topic_', MatchPattern.STARTS_WITH), 15000);
      expect(topic !== null).assertTrue();
      await topic?.click();
      const more = await driver.waitForComponent(ON.id('reader_more_actions'), 15000);
      expect(more !== null).assertTrue();
      expect(await driver.findComponent(ON.id('reader_secondary_actions')) === null).assertTrue();
      await tapAtCenter(driver, 'reader_more_actions');
      const actions = await driver.waitForComponent(ON.id('reader_secondary_actions'), 2500);
      expect(actions !== null).assertTrue();
      expect(await driver.findComponent(ON.text('沉浸阅读')) !== null).assertTrue();
      await driver.pressBack();
      await driver.waitForIdle(350, 2500);
      expect(await driver.findComponent(ON.id('reader_secondary_actions')) === null).assertTrue();
      expect(await driver.findComponent(ON.id('reader_more_actions')) !== null).assertTrue();
      await tapAtCenter(driver, 'reader_more_actions');
      expect(await driver.findComponent(ON.id('reader_secondary_actions')) !== null).assertTrue();
      await tapAtCenter(driver, 'reader_more_actions');
      expect(await driver.findComponent(ON.id('reader_secondary_actions')) === null).assertTrue();
      const viewport = await driver.findComponent(ON.id('reader_post_viewport'));
      const toolbar = await driver.findComponent(ON.id('reader_top_toolbar'));
      const controls = await driver.findComponent(ON.id('reader_action_group'));
      expect(viewport !== null && toolbar !== null && controls !== null).assertTrue();
      if (viewport !== null && toolbar !== null && controls !== null) {
        const page = await viewport.getBounds();
        const header = await toolbar.getBounds();
        const actions = await controls.getBounds();
        expect(page.top >= header.bottom && page.bottom <= actions.top).assertTrue();
        const navigation = await driver.findComponent(ON.id('main_navigation_dock'));
        if (navigation !== null) {
          const dock = await navigation.getBounds();
          expect(page.bottom <= dock.top && (actions.bottom <= dock.top || actions.left >= dock.right)).assertTrue();
        }
      }

      await tapAtCenter(driver, 'reader_floor_jump_button');
      let floorNavigator: Component | null = await driver.waitForComponent(ON.id('reader_floor_navigator'), 1500);
      if (floorNavigator === null) {
        await driver.delayMs(1000);
        await tapAtCenter(driver, 'reader_floor_jump_button');
        floorNavigator = await driver.waitForComponent(ON.id('reader_floor_navigator'), 2500);
      }
      expect(floorNavigator !== null).assertTrue();
      await driver.pressBack();
      await driver.waitForIdle(350, 2500);
      expect(await driver.findComponent(ON.id('reader_floor_navigator')) === null).assertTrue();
      await tapAtCenter(driver, 'reader_reply_button');
      const editor: Component | null = await driver.findComponent(ON.text('回复话题'));
      const guestGate: Component | null = (await driver.findComponent(ON.text('登录后参与回复讨论'))) ??
        (await driver.findComponent(ON.text('登录后参与话题回复与互动')));
      expect(editor !== null || guestGate !== null).assertTrue();
      await driver.pressBack();
      await driver.waitForIdle(350, 2500);
      if (await driver.findComponent(ON.text('回复话题')) !== null) {
        await driver.pressBack();
        await driver.waitForIdle(350, 2500);
      }
      expect(await driver.findComponent(ON.id('reader_more_actions')) !== null).assertTrue();
      await driver.pressBack();
      await driver.waitForIdle(350, 2500);
      expect(await driver.findComponent(ON.id('home_global_search')) !== null).assertTrue();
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
