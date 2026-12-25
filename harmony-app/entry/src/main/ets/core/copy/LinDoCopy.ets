/**
 * 1:1 对齐 Android 端 `LinDoCommonCopy` / `LinDoAuthCopy` / `LinDoFeedCopy` / `LinDoReaderCopy` / `LinDoMessagesCopy` 文案契约。
 */

export class LinDoCopy {
  static readonly APP_NAME: string = 'Lindo';
  static readonly BRAND_WORD_LIN: string = 'Lin';
  static readonly BRAND_WORD_DO: string = 'do';
  static readonly LINUX_DO: string = 'LINUX DO';
  static readonly THIRD_PARTY_CLIENT: string = 'LINUX DO 第三方客户端';
  static readonly SLOGAN_DOT: string = '真诚 · 友善 · 团结 · 专业';
  static readonly ABOUT_MOTTO_FULL: string = '真诚、友善、团结、专业，共建你我引以为荣之社区。';
  static readonly VERSION_LABEL: string = 'v1.1.77-beta.1';
  static readonly BUILD_NUMBER: number = 232;

  // 欢迎页与登录
  static readonly WELCOME_GREETING: string = '登录 Lindo';
  static readonly WELCOME_SUBTITLE: string = '欢迎来到 Lindo · 连接 LINUX DO，发现有趣的讨论。';
  static readonly IN_APP_WEB_LOGIN: string = '使用 Linuxdo 登录';
  static readonly BROWSER_AUTH_LOGIN: string = '浏览器授权';
  static readonly QR_SHORT_LOGIN: string = '扫码 / 口令';
  static readonly QR_OR_TOKEN_LOGIN: string = '扫码或口令登录';
  static readonly SWITCH_ACCOUNT: string = '切换账号';
  static readonly BROWSE_AS_GUEST: string = '先逛逛';
  static readonly WEB_MODAL_LOGIN_TITLE: string = 'LINUX DO 登录';
  static readonly WEB_MODAL_VERIFY_TITLE: string = '安全确认 · 完成后自动返回';
  static readonly WEB_MODAL_CONNECT_TITLE: string = 'LINUX DO Connect';
  static readonly RETURN_ANYTIME: string = '连接过程中可随时返回';

  // 底部主导航
  static readonly TAB_HOME: string = '首页';
  static readonly TAB_DISCOVER: string = '发现';
  static readonly TAB_PUBLISH: string = '发布';
  static readonly TAB_MESSAGES: string = '消息';
  static readonly TAB_PROFILE: string = '我的';

  // 首页排序与周期
  static readonly SORT_LATEST: string = '动态';
  static readonly SORT_HOT: string = '热门';
  static readonly SORT_TOP: string = '排行榜';
  static readonly SORT_NEW: string = '新帖';
  static readonly SORT_UNREAD: string = '未读';
  static readonly SORT_FOLLOW: string = '关注';
  static readonly NEW_TOPICS_BANNER: string = '{0} 篇新帖';
  static readonly NEW_CREATED_TOPICS_BANNER: string = '{0} 篇新主题';
  static readonly NEW_UNREAD_BANNER: string = '{0} 条未读更新';
  static readonly NEW_DYNAMIC_BANNER: string = '{0} 条新动态';
  static readonly ALL_LABEL: string = '全部';

  static readonly PERIOD_DAILY: string = '今日';
  static readonly PERIOD_WEEKLY: string = '本周';
  static readonly PERIOD_MONTHLY: string = '本月';
  static readonly PERIOD_QUARTERLY: string = '本季';
  static readonly PERIOD_YEARLY: string = '今年';
  static readonly PERIOD_ALL: string = '全部';
  static readonly PERIOD_CUSTOM: string = '自定义';

  // 发现页分区
  static readonly SECTION_HOT_TOPICS: string = '热门话题';
  static readonly SECTION_COMMUNITY_CATEGORIES: string = '社区版块';
  static readonly SECTION_HOT_TAGS: string = '热门标签';
  static readonly SECTION_OFFICIAL_ECOSYSTEM: string = '官方生态';

  // 消息页
  static readonly MSG_TAB_NOTIFICATIONS: string = '通知';
  static readonly MSG_TAB_PRIVATE_MESSAGES: string = '私信';
  static readonly MSG_TAB_CHAT: string = '聊天';
  static readonly MSG_MARK_ALL_READ: string = '全部标为已读';
  static readonly MSG_WRITE_PM: string = '写私信';
  static readonly MSG_MANAGE_PM: string = '管理私信';
  static readonly EMPTY_PRIVATE_MESSAGES: string = '暂无私信';

  // 阅读页
  static readonly READER_TITLE_ALL: string = '话题';
  static readonly READER_TITLE_SUMMARY: string = '热门回复';
  static readonly READER_TITLE_ONLY_OP: string = '只看楼主';
  static readonly EMPTY_READER_PLACEHOLDER: string = '选一篇帖子，开始阅读';
  static readonly REPLY_TOPIC_CTA: string = '回复话题';
  static readonly LOGIN_TO_PARTICIPATE: string = '登录后参与话题讨论';
  static readonly TOPIC_CLOSED_LABEL: string = '话题已关闭';
  static readonly TOPIC_ARCHIVED_LABEL: string = '话题已归档';

  // 编辑器与草稿确认
  static readonly COMPOSER_NEW_TOPIC: string = '新话题';
  static readonly COMPOSER_EDIT_TOPIC: string = '编辑话题';
  static readonly COMPOSER_EDIT_POST: string = '编辑回复 · {0} 楼';
  static readonly COMPOSER_REPLY_TOPIC: string = '回复话题';
  static readonly COMPOSER_REPLY: string = '回复';
  static readonly COMPOSER_NEW_PM: string = '写私信';
  static readonly DRAFT_SAVE_DIALOG_TITLE: string = '保存草稿？';
  static readonly DONT_SAVE: string = '不保存';

  // 个人中心分组与设置（LD-193 统一五组规范命名）
  static readonly PROFILE_GROUP_ACCOUNT: string = '账号与社区';
  static readonly PROFILE_GROUP_APPEARANCE: string = '外观与主题';
  static readonly PROFILE_GROUP_READING: string = '阅读与排版';
  static readonly PROFILE_GROUP_NAVIGATION: string = '导航与交互';
  static readonly PROFILE_GROUP_GENERAL: string = '网络与系统';
  static readonly PROFILE_CUSTOMIZATION: string = '佬友定制';
  static readonly PROFILE_APP_ICON: string = '应用图标';

  // 通用状态与操作
  static readonly LOADING: string = '加载中';
  static readonly REFRESHING: string = '刷新中';
  static readonly RETRY: string = '重试';
  static readonly REFRESH: string = '刷新';
  static readonly CANCEL: string = '取消';
  static readonly CONFIRM: string = '确定';
  static readonly CLOSE: string = '关闭';
  static readonly BACK: string = '返回';
  static readonly SEARCH: string = '搜索';
  static readonly COPY: string = '复制';
  static readonly COPIED: string = '已复制';
  static readonly LOGIN: string = '登录';
  static readonly GO_LOGIN: string = '去登录';
  static readonly GO_VERIFY: string = '去验证';
  static readonly LOGOUT: string = '退出当前账号';
  static readonly SEND: string = '发送';
  static readonly PUBLISH: string = '发布';
  static readonly SAVE: string = '保存';
  static readonly EMPTY_CONTENT: string = '暂无内容';
  static readonly EMPTY_TOPICS: string = '暂无话题';
  static readonly NO_MORE: string = '没有更多了';
  static readonly LOAD_MORE: string = '加载后续楼层';
  static readonly PINNED_BADGE: string = '置顶';
  static readonly SOLVED_BADGE: string = '已解答';
  static readonly ACCEPTED_ANSWER_BADGE: string = '最佳解答';
  static readonly OP_BADGE: string = '楼主';
  static readonly MOD_BADGE: string = '版主';
  static readonly SEARCH_PLACEHOLDER: string = '搜索话题、标签、用户或粘贴帖子链接';
  static readonly GUEST_MESSAGES_NOTICE: string = '登录后查看消息通知';
  static readonly GUEST_PROFILE_TITLE: string = '未登录游客';
  static readonly GUEST_PROFILE_SUBTITLE: string = '登录后同步个人资料、收藏与通知';
  static readonly DISCOVER_BADGES_URL: string = 'https://linux.do/badges';

  static format(template: string, args: string[]): string {
    let result: string = template;
    for (let i = 0; i < args.length; i++) {
      result = result.split('{' + i.toString() + '}').join(args[i]);
    }
    return result;
  }
}
