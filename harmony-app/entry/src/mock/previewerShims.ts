// Device-free Previewer runtime shims and offline Discourse fixtures.
// Active ONLY when running inside DevEco Previewer's partial declarative JS runtime
// (identified by `globalThis.Web` existing without `Web.onControllerAttached`).

const PNG_16X16_BASE64 =
  'iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAWElEQVR4nGNgoBAwMjAw/GfAAf7//8/AyMiI' +
  'X5ORkREuTpwYbjUgw6gBowYMPQOQ5R8zMvK4wP//fyQ3MDJCMYgP0iZ6GgB2A8hG4jQAGz2DAwAAAABJRU5ErkJggg==';

let previewerEnvLatched = false;

function isPreviewerEnvironment(): boolean {
  if (previewerEnvLatched) {
    return true;
  }
  try {
    const g = globalThis as Record<string, any>;
    if (g['__lindoPreviewerEnv'] === true) {
      previewerEnvLatched = true;
      return true;
    }
    const webObj = g['Web'];
    if (typeof webObj !== 'undefined' && typeof webObj.onControllerAttached !== 'function') {
      previewerEnvLatched = true;
      g['__lindoPreviewerEnv'] = true;
      return true;
    }
    return false;
  } catch (_err) {
    return false;
  }
}

function patchGlobalWebModifiers(): void {
  const g = globalThis as Record<string, any>;
  const webObj = g['Web'];
  if (!webObj) {
    return;
  }
  const noop = (): void => {};
  const methods: string[] = [
    'onControllerAttached',
    'onInterceptRequest',
    'onLoadIntercept',
    'onOverrideUrlLoading',
    'onPageBegin',
    'onPageEnd',
    'onProgressChange',
    'onTitleReceive',
    'onHttpErrorReceive',
    'onErrorReceive',
    'onSslErrorEvent',
    'onSslErrorEventReceive',
    'onClientAuthenticationRequest',
    'onRenderExited',
    'onRefreshAccessedHistory',
    'onResourceLoad',
    'onScaleChange',
    'onScroll',
    'onPermissionRequest',
    'onContextMenuShow',
    'onWindowNew',
    'onWindowExit',
    'onDownloadStart',
    'onAlert',
    'onConfirm',
    'onPrompt',
    'onBeforeUnload',
    'onShowFileSelector',
    'onConsole',
    'javaScriptProxy',
    'javaScriptAccess',
    'domStorageAccess',
    'databaseAccess',
    'fileAccess',
    'imageAccess',
    'onlineImageAccess',
    'mixedMode',
    'cacheMode',
    'darkMode',
    'forceDarkAccess',
    'zoomAccess',
    'overviewModeAccess',
    'multiWindowAccess',
    'allowWindowOpenMethod',
    'mediaPlayGestureAccess',
    'verticalScrollBarAccess',
    'horizontalScrollBarAccess',
    'nestedScroll',
    'layoutMode',
    'backgroundColor',
    'textZoomRatio',
    'initialScale',
    'userAgent',
    'copyOptions',
    'width',
    'height',
    'layoutWeight',
    'opacity'
  ];
  for (let i = 0; i < methods.length; i++) {
    const m = methods[i];
    if (typeof webObj[m] !== 'function') {
      webObj[m] = noop;
    }
  }
}

function patchWebViewKit(cookieMgr: any, ctrlCls: any): void {
  try {
    const mgr = cookieMgr;
    if (mgr) {
      if (typeof mgr.putAcceptCookieEnabled !== 'function') {
        mgr.putAcceptCookieEnabled = () => {};
      }
      if (typeof mgr.putAcceptThirdPartyCookieEnabled !== 'function') {
        mgr.putAcceptThirdPartyCookieEnabled = () => {};
      }
      if (typeof mgr.isThirdPartyCookieAllowed !== 'function') {
        mgr.isThirdPartyCookieAllowed = () => true;
      }
      if (typeof mgr.fetchCookieSync !== 'function') {
        mgr.fetchCookieSync = () => '';
      }
      if (typeof mgr.configCookieSync !== 'function') {
        mgr.configCookieSync = () => {};
      }
      if (typeof mgr.saveCookieAsync !== 'function') {
        mgr.saveCookieAsync = async () => {};
      }
      if (typeof mgr.clearAllCookiesAsync !== 'function') {
        mgr.clearAllCookiesAsync = async () => {};
      }
    }
    if (ctrlCls) {
      if (typeof ctrlCls.initializeWebEngine !== 'function') {
        ctrlCls.initializeWebEngine = () => {};
      }
      if (typeof ctrlCls.setWebDebuggingAccess !== 'function') {
        ctrlCls.setWebDebuggingAccess = () => {};
      }
      const proto = ctrlCls.prototype;
      if (proto) {
        if (typeof proto.runJavaScript !== 'function') {
          proto.runJavaScript = async () => '{}';
        }
        if (typeof proto.loadUrl !== 'function') {
          proto.loadUrl = () => {};
        }
        if (typeof proto.loadData !== 'function') {
          proto.loadData = () => {};
        }
        if (typeof proto.onActive !== 'function') {
          proto.onActive = () => {};
        }
        if (typeof proto.onInactive !== 'function') {
          proto.onInactive = () => {};
        }
        if (typeof proto.setCustomUserAgent !== 'function') {
          proto.setCustomUserAgent = () => {};
        }
        if (typeof proto.getUserAgent !== 'function') {
          proto.getUserAgent = () => 'Mozilla/5.0 (OpenHarmony; HarmonyOS) AppleWebKit/537.36 Chrome/114.0 Safari/537.36';
        }
        if (typeof proto.setDownloadDelegate !== 'function') {
          proto.setDownloadDelegate = () => {};
        }
        if (typeof proto.stop !== 'function') {
          proto.stop = () => {};
        }
      }
    }
  } catch (_err) {
    // ignore partial kit shape in previewer
  }
}

function createMemoryPreferences(): Record<string, any> {
  const store = new Map<string, any>();
  const prefs: Record<string, any> = {
    getSync: (key: string, defValue: any): any => (store.has(key) ? store.get(key) : defValue),
    getAllSync: (): Record<string, any> => {
      const out: Record<string, any> = {};
      store.forEach((v, k) => {
        out[k] = v;
      });
      return out;
    },
    hasSync: (key: string): boolean => store.has(key),
    putSync: (key: string, value: any): void => {
      store.set(key, value);
    },
    deleteSync: (key: string): void => {
      store.delete(key);
    },
    clearSync: (): void => {
      store.clear();
    },
    flushSync: (): void => {},
    flush: async (): Promise<void> => {},
    get: async (key: string, defValue: any): Promise<any> => (store.has(key) ? store.get(key) : defValue),
    put: async (key: string, value: any): Promise<void> => {
      store.set(key, value);
    },
    clear: async (): Promise<void> => {
      store.clear();
    },
    on: (): void => {},
    off: (): void => {}
  };
  prefs['delete'] = async (key: string): Promise<void> => {
    store.delete(key);
  };
  return prefs;
}

function parseRectSize(rawRect: string): { width: number; height: number } | null {
  if (typeof rawRect !== 'string' || rawRect.length === 0) {
    return null;
  }
  const nums = rawRect.match(/-?\d+(?:\.\d+)?/g);
  if (!nums || nums.length < 4) {
    return null;
  }
  const w = Number(nums[2]);
  const h = Number(nums[3]);
  if (!Number.isFinite(w) || !Number.isFinite(h) || w <= 0 || h <= 0) {
    return null;
  }
  return { width: w, height: h };
}

function syncPreviewerViewport(deps: Record<string, any>): void {
  const appStorage = deps['appStorage'];
  if (!appStorage) {
    return;
  }
  let widthVp = 0;
  let heightVp = 0;

  try {
    const g = globalThis as Record<string, any>;
    if (typeof g['getInspectorTree'] === 'function') {
      const tree = g['getInspectorTree']();
      if (tree && typeof tree === 'object') {
        const t = tree as Record<string, any>;
        const res = Number(t['$resolution']);
        let pxW = Number(t['width']);
        let pxH = Number(t['height']);
        if (!Number.isFinite(pxW) || !Number.isFinite(pxH) || pxW <= 0 || pxH <= 0) {
          const rect = parseRectSize(String(t['$rect'] || ''));
          if (rect) {
            pxW = rect.width;
            pxH = rect.height;
          }
        }
        if (Number.isFinite(pxW) && Number.isFinite(pxH) && pxW > 0 && pxH > 0 && Number.isFinite(res) && res > 0) {
          widthVp = Math.round(pxW / res);
          heightVp = Math.round(pxH / res);
        }
      }
    }
  } catch (_treeErr) {
    // ignore inspector unavailability early at boot
  }

  if ((widthVp <= 0 || heightVp <= 0) && typeof deps['getDisplaySnapshot'] === 'function') {
    try {
      const d = deps['getDisplaySnapshot']();
      const pxW = Number(d?.width ?? 0);
      const pxH = Number(d?.height ?? 0);
      let scale = Number(d?.densityPixels ?? 0);
      if (!Number.isFinite(scale) || scale <= 0) {
        const dpi = Number(d?.densityDPI ?? 0);
        if (Number.isFinite(dpi) && dpi > 0) {
          scale = dpi / 160;
        }
      }
      if (!Number.isFinite(scale) || scale <= 0) {
        scale = 3;
      }
      if (pxW > 0 && pxH > 0) {
        widthVp = Math.round(pxW / scale);
        heightVp = Math.round(pxH / scale);
      }
    } catch (_dispErr) {
      // ignore display fallback error
    }
  }

  if (widthVp <= 0 || heightVp <= 0) {
    widthVp = 360;
    heightVp = 780;
  }

  const prevW = appStorage.get('lindoWindowWidthVp');
  const prevH = appStorage.get('lindoWindowHeightVp');
  const dimsChanged = prevW !== widthVp || prevH !== heightVp;
  if (prevW !== widthVp) {
    appStorage.setOrCreate('lindoWindowWidthVp', widthVp);
  }
  if (prevH !== heightVp) {
    appStorage.setOrCreate('lindoWindowHeightVp', heightVp);
  }

  const isWide = widthVp >= 600;
  const topAvoid = isWide ? 24 : 32;
  const bottomAvoid = isWide ? 18 : 20;
  if (dimsChanged || appStorage.get('lindoTopAvoidVp') === undefined) {
    appStorage.setOrCreate('lindoTopAvoidVp', topAvoid);
  }
  if (dimsChanged || appStorage.get('lindoBottomAvoidVp') === undefined) {
    appStorage.setOrCreate('lindoBottomAvoidVp', bottomAvoid);
  }
  if (appStorage.get('lindoLeftAvoidVp') === undefined) {
    appStorage.setOrCreate('lindoLeftAvoidVp', 0);
  }
  if (appStorage.get('lindoRightAvoidVp') === undefined) {
    appStorage.setOrCreate('lindoRightAvoidVp', 0);
  }

  const foldStatus = widthVp >= 700 && heightVp >= 480 && widthVp >= heightVp ? 1 : 2;
  if (appStorage.get('lindoFoldStatus') !== foldStatus) {
    appStorage.setOrCreate('lindoFoldStatus', foldStatus);
  }
  if (typeof deps['onTick'] === 'function') {
    try {
      deps['onTick']();
    } catch (_tickErr) {
      // ignore lazy async shim retry error
    }
  }
}

function buildFixtureUsers(): any[] {
  return [
    {
      id: 101,
      username: 'neo',
      name: 'Neo',
      avatar_template: '/user_avatar/linux.do/neo/{size}/101.png',
      trust_level: 3,
      primary_group_name: 'developers',
      admin: false,
      moderator: false
    },
    {
      id: 102,
      username: 'lucas',
      name: 'Lucas',
      avatar_template: '/user_avatar/linux.do/lucas/{size}/102.png',
      trust_level: 4,
      primary_group_name: 'core',
      admin: true,
      moderator: true
    },
    {
      id: 103,
      username: 'linus_arm',
      name: 'Linus',
      avatar_template: '/user_avatar/linux.do/linus_arm/{size}/103.png',
      trust_level: 2,
      primary_group_name: '',
      admin: false,
      moderator: false
    }
  ];
}

function buildFixtureCategoriesPayload(): string {
  return JSON.stringify({
    category_list: {
      categories: [
        {
          id: 4,
          name: '开发调优',
          slug: 'develop',
          color: '2563EB',
          description_text: '工程实践、架构设计与性能调优讨论',
          topic_count: 1420,
          read_restricted: false,
          subcategory_list: [
            { id: 14, name: '鸿蒙专栏', slug: 'harmonyos', color: '0EA5E9', parent_category_id: 4, read_restricted: false }
          ]
        },
        {
          id: 10,
          name: '搞七捻三',
          slug: 'gossip',
          color: 'EA580C',
          description_text: '日常交流与见闻分享',
          topic_count: 2380,
          read_restricted: false,
          subcategory_list: []
        },
        {
          id: 11,
          name: '人工智能',
          slug: 'ai',
          color: '7C3AED',
          description_text: '大模型应用、Agent 与推理优化',
          topic_count: 980,
          read_restricted: false,
          subcategory_list: []
        },
        {
          id: 27,
          name: '福利羊毛',
          slug: 'welfare',
          color: '16A34A',
          description_text: '实用资源与限时福利信息',
          topic_count: 640,
          read_restricted: true,
          subcategory_list: []
        }
      ]
    }
  });
}

function buildFixtureTopics(tagFilter: string = '', catId: number = 0): any[] {
  const now = Date.now();
  const iso = (minsAgo: number): string => new Date(now - minsAgo * 60_000).toISOString();
  const baseTopics: any[] = [
    {
      id: 900101,
      title: 'HarmonyOS NEXT ArkUI 玻璃毛玻璃浮层与 ECH 代理架构实战总结',
      slug: 'harmony-next-arkui-ech',
      posts_count: 129,
      highest_post_number: 129,
      last_read_post_number: 0,
      reply_count: 128,
      views: 4820,
      like_count: 96,
      category_id: 4,
      tags: ['鸿蒙', 'ArkUI', '性能优化'],
      excerpt: '详细拆解 HarmonyOS NEXT 中 hitTestBehavior 与 BoringSSL ECH 直连路由策略的关键实践。',
      pinned: true,
      pinned_globally: true,
      closed: false,
      archived: false,
      unseen: true,
      unread_posts: 3,
      has_accepted_answer: true,
      created_at: iso(180),
      last_posted_at: iso(2),
      posters: [{ user_id: 101, description: 'Original Poster' }, { user_id: 102, description: 'Frequent Poster' }]
    },
    {
      id: 900102,
      title: 'LinDo 跨端双栏阅读器设计：直板、16:10 阔折叠与大折叠自适应布局实录',
      slug: 'lindo-foldable-dual-pane',
      posts_count: 42,
      highest_post_number: 42,
      last_read_post_number: 10,
      reply_count: 41,
      views: 2150,
      like_count: 64,
      category_id: 11,
      tags: ['AI', '开源', '折叠屏'],
      excerpt: '通过单一组件树和 viewport aspect ratio 门限实现展开不丢阅读楼层的连续体验。',
      pinned: false,
      closed: false,
      archived: false,
      unseen: false,
      unread_posts: 2,
      has_accepted_answer: false,
      created_at: iso(260),
      last_posted_at: iso(8),
      posters: [{ user_id: 102, description: 'Original Poster' }]
    },
    {
      id: 900103,
      title: 'Cloudflare 429 限流与退避调度分析：如何避免并发探针雪崩',
      slug: 'cf-429-backoff-analysis',
      posts_count: 18,
      highest_post_number: 18,
      last_read_post_number: 18,
      reply_count: 17,
      views: 1590,
      like_count: 38,
      category_id: 4,
      tags: ['Rust', '经验分享', '性能优化'],
      excerpt: '从单一串行前向探针与 20s 过盾后台静默窗聊起，如何保障交互流畅不掉登。',
      pinned: false,
      closed: false,
      archived: false,
      unseen: false,
      unread_posts: 0,
      has_accepted_answer: false,
      created_at: iso(420),
      last_posted_at: iso(19),
      posters: [{ user_id: 103, description: 'Original Poster' }]
    },
    {
      id: 900104,
      title: '本地无真机自动化验证管线：Previewer C++ ArkUI 引擎 + Chromium CDP 联调记',
      slug: 'device-free-previewer-cdp',
      posts_count: 25,
      highest_post_number: 25,
      last_read_post_number: 0,
      reply_count: 24,
      views: 940,
      like_count: 45,
      category_id: 14,
      tags: ['鸿蒙', '开源', 'Rust'],
      excerpt: '结合 ArkUI Inspector 坐标点击、UxTestService 合规审查与 Headless Chromium 同源请求测试。',
      pinned: false,
      closed: false,
      archived: false,
      unseen: true,
      unread_posts: 5,
      has_accepted_answer: true,
      created_at: iso(540),
      last_posted_at: iso(35),
      posters: [{ user_id: 101, description: 'Original Poster' }]
    },
    {
      id: 900105,
      title: '周末折腾桌面环境与字体渲染微调笔记（附对比表）',
      slug: 'weekend-font-tuning',
      posts_count: 9,
      highest_post_number: 9,
      last_read_post_number: 0,
      reply_count: 8,
      views: 620,
      like_count: 21,
      category_id: 10,
      tags: ['经验分享', 'AI'],
      excerpt: '针对高分屏与移动端可读性调整行高与等宽字体大小。',
      pinned: false,
      closed: false,
      archived: false,
      unseen: false,
      unread_posts: 0,
      has_accepted_answer: false,
      created_at: iso(720),
      last_posted_at: iso(64),
      posters: [{ user_id: 103, description: 'Original Poster' }]
    }
  ];

  return baseTopics.filter((t) => {
    if (catId > 0 && t.category_id !== catId) {
      return false;
    }
    if (tagFilter && (!Array.isArray(t.tags) || !t.tags.some((tg: string) => tg.toLowerCase() === tagFilter.toLowerCase()))) {
      return false;
    }
    return true;
  });
}

function buildTopicDetailPayload(topicId: number): string {
  const topics = buildFixtureTopics();
  const matched = topics.find((t) => t.id === topicId) ?? topics[0];
  const now = Date.now();
  const iso = (minsAgo: number): string => new Date(now - minsAgo * 60_000).toISOString();
  const streamIds: number[] = [];
  for (let i = 0; i < 129; i++) {
    streamIds.push(topicId * 1000 + i + 1);
  }
  const posts: any[] = [
    {
      id: streamIds[0],
      topic_id: topicId,
      post_number: 1,
      user_id: 101,
      username: 'neo',
      name: 'Neo',
      avatar_template: '/user_avatar/linux.do/neo/{size}/101.png',
      primary_group_name: 'developers',
      user_title: '核心开发',
      trust_level: 3,
      created_at: iso(180),
      post_type: 1,
      reply_count: 2,
      yours: false,
      can_edit: false,
      can_delete: false,
      can_boost: true,
      bookmarked: false,
      accepted_answer: false,
      cooked:
        '<p>这是 <strong>LinDo HarmonyOS NEXT</strong> 自动化验证的丰富楼层测试正文，覆盖表格、引用、代码块、投票与表情回应 :smiling_face_with_three_hearts: :lark_008:：</p>' +
        '<blockquote><p>所有关键交互按钮在玻璃态容器之上均需通过真实屏幕坐标命中校验。</p></blockquote>' +
        '<table><thead><tr><th>层级</th><th>验证引擎</th><th>关键覆盖能力</th></tr></thead>' +
        '<tbody><tr><td>Layer 1</td><td>原生 Previewer + UxTest</td><td>真实 ArkUI 排版与坐标点击</td></tr>' +
        '<tr><td>Layer 2</td><td>Chromium CDP</td><td>Fetch / CORS / Turnstile 沙箱</td></tr></tbody></table>' +
        '<pre><code class="language-ts">const layoutWide = shouldUseWideSplitLayout(1080, 960); // true on Mate X</code></pre>',
      actions_summary: [{ id: 2, count: 18, acted: false, can_act: true }],
      reactions: [
        { id: 'heart', count: 18 },
        { id: 'thumbsup', count: 11 },
        { id: 'clap', count: 7 },
        { id: 'confetti_ball', count: 4 }
      ],
      boosts: Array.from({ length: 24 }, (_unused: Object, idx: number): Object => ({
        id: 7001 + idx,
        user: {
          id: 102 + (idx % 2),
          username: idx % 2 === 0 ? 'lucas' : 'linus_arm',
          name: idx % 2 === 0 ? 'Lucas' : 'Linus',
          avatar_template: idx % 2 === 0
            ? '/user_avatar/linux.do/lucas/{size}/102.png'
            : '/user_avatar/linux.do/linus_arm/{size}/103.png'
        },
        raw: idx === 0 ? '稳扎稳打' : (idx === 1 ? '前排支持 :lark_008:' : `实测反馈 #${idx + 1}`),
        cooked: idx === 0 ? '<p>稳扎稳打</p>' : `<p>实测反馈 #${idx + 1}</p>`,
        created_at: iso(120 - idx)
      })),
      polls: [
        {
          name: 'poll',
          type: 'regular',
          status: 'open',
          voters: 42,
          results: 'always',
          options: [
            { id: 'opt1', html: 'ArkUI Previewer 坐标命中测试', votes: 28 },
            { id: 'opt2', html: 'Headless Chromium 桥接验证', votes: 14 }
          ]
        }
      ],
      user_signature: '<a href="https://linux.do/u/neo"><img class="signature-img" src="https://cdn.ldstatic.com/original/1X/sig.png" alt="sig"/></a>'
    },
    {
      id: streamIds[1],
      topic_id: topicId,
      post_number: 2,
      user_id: 102,
      username: 'lucas',
      name: 'Lucas',
      avatar_template: '/user_avatar/linux.do/lucas/{size}/102.png',
      primary_group_name: 'core',
      user_title: '维护者',
      trust_level: 4,
      admin: true,
      moderator: true,
      created_at: iso(95),
      post_type: 1,
      reply_to_post_number: 1,
      reply_to_user: { username: 'neo', avatar_template: '/user_avatar/linux.do/neo/{size}/101.png' },
      reply_count: 1,
      accepted_answer: true,
      can_boost: true,
      cooked:
        '<p>已确认双栏布局下底栏与阅读器右下操作条保持水平独立热区，折叠屏 16:10 与大折叠展开态均表现一致。</p>' +
        '<p>演示视频：<video preload="metadata"><source src="/uploads/short-url/testVideoToken.xz" type="video/mp4"></video></p>',
      actions_summary: [{ id: 2, count: 9, acted: false, can_act: true }],
      reactions: [{ id: 'heart', count: 9 }, { id: 'thumbsup', count: 6 }],
      boosts: [],
      polls: []
    },
    {
      id: streamIds[2],
      topic_id: topicId,
      post_number: 3,
      user_id: 103,
      username: 'linus_arm',
      name: 'Linus',
      avatar_template: '/user_avatar/linux.do/linus_arm/{size}/103.png',
      trust_level: 2,
      created_at: iso(14),
      post_type: 1,
      reply_to_post_number: 2,
      reply_to_user: { username: 'lucas', avatar_template: '/user_avatar/linux.do/lucas/{size}/102.png' },
      reply_count: 0,
      can_boost: true,
      cooked: '<p>实测返回手势只收起更多操作抽屉，不会误退整篇帖子，非常顺滑！</p>',
      actions_summary: [{ id: 2, count: 4, acted: false, can_act: true }],
      reactions: [{ id: 'heart', count: 4 }],
      boosts: [],
      polls: []
    },
    {
      id: streamIds[3],
      topic_id: topicId,
      post_number: 4,
      user_id: 101,
      username: 'neo',
      name: 'Neo',
      avatar_template: '/user_avatar/linux.do/neo/{size}/101.png',
      trust_level: 3,
      created_at: iso(9),
      post_type: 1,
      reply_count: 0,
      can_boost: true,
      cooked: '<p>第 4 楼长文测试：验证帖子列表 `contentStartOffset` 与 `contentEndOffset` 在底部 44vp 半透明液态玻璃胶囊后方完整贯穿滚动，不再出现底部白墙裁切。</p><pre><code class="language-ts">list.contentStartOffset(startVp).contentEndOffset(endVp);</code></pre>',
      actions_summary: [{ id: 2, count: 3, acted: false, can_act: true }],
      reactions: [{ id: 'heart', count: 3 }],
      boosts: [],
      polls: []
    },
    {
      id: streamIds[4],
      topic_id: topicId,
      post_number: 5,
      user_id: 102,
      username: 'lucas',
      name: 'Lucas',
      avatar_template: '/user_avatar/linux.do/lucas/{size}/102.png',
      trust_level: 4,
      created_at: iso(4),
      post_type: 1,
      reply_count: 0,
      can_boost: true,
      cooked: '<p>第 5 楼收尾验证：确保超出一屏的内容继续上划后仍紧贴玻璃胶囊下方自然过渡，不留大片纯白底遮挡。</p>',
      actions_summary: [{ id: 2, count: 2, acted: false, can_act: true }],
      reactions: [],
      boosts: [],
      polls: []
    }
  ];

  return JSON.stringify({
    id: matched.id,
    title: matched.title,
    slug: matched.slug,
    category_id: matched.category_id,
    posts_count: matched.posts_count,
    highest_post_number: matched.highest_post_number,
    last_read_post_number: matched.last_read_post_number,
    views: matched.views,
    like_count: matched.like_count,
    closed: false,
    archived: false,
    has_summary: true,
    bookmarked: false,
    has_accepted_answer: true,
    accepted_answer: { post_number: 2 },
    participant_count: 3,
    tags: matched.tags,
    created_at: matched.created_at,
    last_posted_at: matched.last_posted_at,
    details: {
      notification_level: 2,
      created_by: { id: 101, username: 'neo', name: 'Neo', avatar_template: '/user_avatar/linux.do/neo/{size}/101.png' },
      participants: [
        { id: 101, username: 'neo', name: 'Neo', avatar_template: '/user_avatar/linux.do/neo/{size}/101.png', post_count: 1 },
        { id: 102, username: 'lucas', name: 'Lucas', avatar_template: '/user_avatar/linux.do/lucas/{size}/102.png', post_count: 1 },
        { id: 103, username: 'linus_arm', name: 'Linus', avatar_template: '/user_avatar/linux.do/linus_arm/{size}/103.png', post_count: 1 }
      ],
      links: [
        { url: 'https://linux.do/t/topic/900102', title: '折叠屏双栏布局实录', clicks: 37, internal: true, domain: 'linux.do' },
        { url: 'https://developer.huawei.com', title: 'HarmonyOS ArkUI Docs', clicks: 19, internal: false, domain: 'developer.huawei.com' }
      ]
    },
    post_stream: {
      stream: streamIds,
      posts
    },
    suggested_topics: buildFixtureTopics().filter((t) => t.id !== matched.id),
    users: buildFixtureUsers()
  });
}

function parseUrlParts(rawUrl: string): { pathname: string; query: Record<string, string> } {
  const s = String(rawUrl || '');
  const noHash = s.split('#')[0];
  const qIdx = noHash.indexOf('?');
  const preQuery = qIdx >= 0 ? noHash.slice(0, qIdx) : noHash;
  const queryStr = qIdx >= 0 ? noHash.slice(qIdx + 1) : '';
  let pathname = preQuery;
  const schemeIdx = preQuery.indexOf('://');
  if (schemeIdx >= 0) {
    const slashIdx = preQuery.indexOf('/', schemeIdx + 3);
    pathname = slashIdx >= 0 ? preQuery.slice(slashIdx) : '/';
  }
  const query: Record<string, string> = {};
  if (queryStr.length > 0) {
    const pairs = queryStr.split('&');
    for (let i = 0; i < pairs.length; i++) {
      const eq = pairs[i].indexOf('=');
      if (eq > 0) {
        const k = decodeURIComponent(pairs[i].slice(0, eq).replace(/\+/g, ' '));
        const v = decodeURIComponent(pairs[i].slice(eq + 1).replace(/\+/g, ' '));
        query[k] = v;
      }
    }
  }
  return { pathname, query };
}

function handleOfflineFixtureHttp(url: string, BridgeHttpResponseCtor: any): any {
  const parsedUrl = parseUrlParts(url);
  const pathname = parsedUrl.pathname;
  const queryParams = parsedUrl.query;

  const okJson = (body: string) => new BridgeHttpResponseCtor(200, body, '', '', '', '', 'previewer-mock', '', 'mock_cache', true);

  if (pathname === '/categories.json') {
    return okJson(buildFixtureCategoriesPayload());
  }
  if (pathname === '/site.json') {
    return okJson(JSON.stringify({
      can_create_tag: true,
      top_tags: ['鸿蒙', 'AI', '开源', '经验分享', 'Rust', '性能优化'],
      reactions: ['heart', 'thumbsup', 'laughing', 'open_mouth', 'clap', 'confetti_ball']
    }));
  }
  if (pathname === '/about.json') {
    return okJson(JSON.stringify({
      about: { title: 'LINUX DO', version: '3.4.0', description: 'Previewer Mock Connectivity OK' }
    }));
  }
  if (pathname === '/emojis.json') {
    return okJson(JSON.stringify([
      { name: 'lark_008', url: '/images/emoji/lark_008.png', group: 'lark' }
    ]));
  }
  if (pathname === '/uploads/lookup-urls') {
    return okJson(JSON.stringify([
      {
        short_url: 'upload://testVideoToken.xz',
        url: 'https://cdn.ldstatic.com/original/1X/demo_clip.mp4',
        short_path: '/uploads/short-url/testVideoToken.xz'
      }
    ]));
  }
  if (pathname === '/session/current.json') {
    return new BridgeHttpResponseCtor(404, '{"errors":["not logged in"]}', '', '', 'true', '', 'previewer-mock', '', 'mock_cache', true);
  }
  if (pathname === '/search.json' || pathname === '/search/query.json') {
    const q = (queryParams['q'] || '').trim();
    const topics = buildFixtureTopics();
    return okJson(JSON.stringify({
      topics,
      users: buildFixtureUsers(),
      tags: [{ name: '鸿蒙', count: 82 }, { name: '开源', count: 150 }],
      posts: topics.map((t, i) => ({
        id: 8000 + i,
        topic_id: t.id,
        post_number: 1,
        username: 'neo',
        avatar_template: '/user_avatar/linux.do/neo/{size}/101.png',
        blurb: q ? `[${q}] ${t.excerpt}` : t.excerpt,
        like_count: t.like_count,
        created_at: t.created_at,
        topic_title: t.title
      })),
      grouped_search_result: { more_full_page_results: false }
    }));
  }
  if (pathname === '/tags/filter/search.json' || pathname === '/tags.json') {
    return okJson(JSON.stringify({
      results: [
        { name: '鸿蒙', text: '鸿蒙', count: 82 },
        { name: 'AI', text: 'AI', count: 215 },
        { name: '开源', text: '开源', count: 164 },
        { name: '经验分享', text: '经验分享', count: 140 },
        { name: 'Rust', text: 'Rust', count: 78 },
        { name: '性能优化', text: '性能优化', count: 65 }
      ],
      tags: [{ id: '鸿蒙', text: '鸿蒙', count: 82 }, { id: 'AI', text: 'AI', count: 215 }],
      max_tags_per_topic: 5
    }));
  }
  if (pathname.startsWith('/t/')) {
    const m = /^\/t\/(\d+)/.exec(pathname);
    const tid = m ? Number(m[1]) : 900101;
    if (pathname.endsWith('/posts.json')) {
      const detail = JSON.parse(buildTopicDetailPayload(tid));
      return okJson(JSON.stringify({ post_stream: detail.post_stream }));
    }
    return okJson(buildTopicDetailPayload(tid));
  }
  if (pathname.startsWith('/u/')) {
    return okJson(JSON.stringify({
      user: buildFixtureUsers()[0]
    }));
  }
  // Feed routes: /latest.json, /hot.json, /top.json, /new.json, /tag/*.json, /c/*.json
  let tagFilter = '';
  let catId = 0;
  const tagMatch = /^\/tag\/([^/]+)/.exec(pathname);
  if (tagMatch) {
    tagFilter = decodeURIComponent(tagMatch[1]).replace(/\.json$/, '');
  }
  const catMatch = /^\/c\/(?:.+\/)?(\d+)(?:\/|\.json)/.exec(pathname);
  if (catMatch) {
    catId = Number(catMatch[1]) || 0;
  }
  const topics = buildFixtureTopics(tagFilter, catId);
  return okJson(JSON.stringify({
    users: buildFixtureUsers(),
    topic_list: {
      topics: pathname.includes('/hot.json') ? topics.slice().reverse() : topics,
      per_page: 30,
      more_topics_url: ''
    }
  }));
}

function patchSessionStore(deps: Record<string, any>): void {
  const sessionStore = deps['SessionStore'];
  if (!sessionStore) {
    return;
  }
  const memPref = createMemoryPreferences();
  const memSecrets = new Map<string, string>();
  try {
    sessionStore['pref'] = memPref;
    sessionStore['initialized'] = true;
    sessionStore['sessionRestoreIncompleteFlag'] = false;
    if (typeof sessionStore['initializeVault'] === 'function') {
      sessionStore['initializeVault'] = async () => {};
    }
    sessionStore['readAssetSecretDetailed'] = async (alias: string) => ({
      value: memSecrets.get(alias) ?? '',
      transientFailure: false
    });
    sessionStore['writeAssetSecret'] = async (alias: string, secret: string) => {
      memSecrets.set(alias, secret);
      return true;
    };
    sessionStore['removeAssetSecret'] = async (alias: string) => {
      memSecrets.delete(alias);
    };
    sessionStore['readProtected'] = (p: any, key: string) => String(p.getSync(key, '') ?? '');
    sessionStore['writeProtected'] = (p: any, key: string, val: string) => {
      p.putSync(key, val);
    };
  } catch (_err) {
    // ignore
  }
  const bmStore = deps['BookmarkTagHistoryStore'];
  if (bmStore) {
    bmStore.read = (owner: string) => memPref.getSync('lindo_bookmark_tags_' + owner, '[]');
    bmStore.write = (owner: string, raw: string) => memPref.putSync('lindo_bookmark_tags_' + owner, raw);
  }
  const miniStore = deps['MiniAppLibrary'];
  if (miniStore) {
    miniStore.read = (owner: string) => memPref.getSync('lindo_mini_apps_v1_' + owner, '[]');
    miniStore.write = (owner: string, raw: string) => memPref.putSync('lindo_mini_apps_v1_' + owner, raw);
  }
}

function patchNetworkBridgeAndGateway(deps: Record<string, any>): boolean {
  const appStorage = deps['appStorage'];
  if (appStorage) {
    appStorage.setOrCreate('lindoEchReady', true);
    appStorage.setOrCreate('lindoAppInForeground', true);
    if (appStorage.get('lindoSystemDark') === undefined) {
      appStorage.setOrCreate('lindoSystemDark', false);
    }
    if (appStorage.get('lindoPendingDeepLink') === undefined) {
      appStorage.setOrCreate('lindoPendingDeepLink', '');
    }
    if (appStorage.get('lindoKeyboardHeightVp') === undefined) {
      appStorage.setOrCreate('lindoKeyboardHeightVp', 0);
    }
  }

  let bridgePatched = false;
  const BridgeCls = deps['ArkWebApiBridge'];
  const BinaryFetchResultCtor = deps['BinaryFetchResult'];
  const BridgeHttpResponseCtor = deps['BridgeHttpResponse'];
  if (BridgeCls && typeof BridgeCls.shared === 'function' && BridgeHttpResponseCtor) {
    const execMock = async (url: string) => handleOfflineFixtureHttp(url, BridgeHttpResponseCtor);
    const waitMock = async () => true;
    const prepMock = async () => {};
    const ensureMock = function (this: any) {
      if (this) {
        this.originReady = true;
      }
    };
    const binaryMock = async () =>
      BinaryFetchResultCtor ? new BinaryFetchResultCtor(true, PNG_16X16_BASE64, 200, false, false, 0, false, '') : null;

    if (BridgeCls.prototype) {
      BridgeCls.prototype.ensureOriginLoaded = ensureMock;
      BridgeCls.prototype.prepareStartupBrowser = prepMock;
      BridgeCls.prototype.waitForOriginReady = waitMock;
      BridgeCls.prototype.executeHttp = execMock;
      if (BinaryFetchResultCtor) {
        BridgeCls.prototype.fetchBinaryBase64Detailed = binaryMock;
      }
    }

    const bridge = BridgeCls.shared();
    if (bridge) {
      bridge.originReady = true;
      bridge.ensureOriginLoaded = () => {
        bridge.originReady = true;
      };
      bridge.prepareStartupBrowser = prepMock;
      bridge.waitForOriginReady = waitMock;
      bridge.executeHttp = execMock;
      if (BinaryFetchResultCtor) {
        bridge.fetchBinaryBase64Detailed = binaryMock;
      }
      bridgePatched = true;
    }
  }

  const EchCls = deps['EchGatewayBridge'];
  if (EchCls) {
    try {
      EchCls['initialized'] = true;
      EchCls['started'] = true;
      if (EchCls['snapshot']) {
        EchCls['snapshot'].supported = true;
        EchCls['snapshot'].active = true;
        EchCls['snapshot'].routeMode = 'ech_direct';
        EchCls['snapshot'].listenPort = 19080;
        EchCls['snapshot'].stickyIp = '172.64.200.1';
        EchCls['snapshot'].apiLevel = 20;
      }
      EchCls['isProxyOverrideSupported'] = () => true;
      EchCls['initializeAndApply'] = async () => {
        if (appStorage) {
          appStorage.setOrCreate('lindoEchReady', true);
        }
        return true;
      };
      EchCls['registerNetworkMonitor'] = () => {};
      EchCls['enqueueReconcile'] = async () => {};
    } catch (_err) {
      // ignore
    }
  }
  return bridgePatched;
}

let installed = false;
let viewportWatcherStarted = false;

export function installSyncPreviewerShims(depsObj: Object): boolean {
  if (!isPreviewerEnvironment()) {
    return false;
  }
  const deps = depsObj as Record<string, any>;
  patchGlobalWebModifiers();
  patchWebViewKit(deps['webviewCookieMgr'], deps['webviewController']);
  patchSessionStore(deps);
  const appStorage = deps['appStorage'];
  if (appStorage) {
    appStorage.setOrCreate('lindoEchReady', true);
    appStorage.setOrCreate('lindoAppInForeground', true);
    if (appStorage.get('lindoSystemDark') === undefined) {
      appStorage.setOrCreate('lindoSystemDark', false);
    }
    if (appStorage.get('lindoPendingDeepLink') === undefined) {
      appStorage.setOrCreate('lindoPendingDeepLink', '');
    }
    if (appStorage.get('lindoKeyboardHeightVp') === undefined) {
      appStorage.setOrCreate('lindoKeyboardHeightVp', 0);
    }
  }
  syncPreviewerViewport(deps);
  if (!viewportWatcherStarted) {
    viewportWatcherStarted = true;
    setInterval(() => {
      syncPreviewerViewport(deps);
    }, 120);
  }
  return true;
}

export function installAsyncPreviewerShims(depsObj: Object): boolean {
  if (!isPreviewerEnvironment()) {
    return false;
  }
  if (installed) {
    return true;
  }
  const deps = depsObj as Record<string, any>;
  const ok = patchNetworkBridgeAndGateway(deps);
  if (ok) {
    installed = true;
  }
  return installed;
}
