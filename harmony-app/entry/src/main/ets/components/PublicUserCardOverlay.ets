import { LengthMetrics } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import {
  formatRelativeTime,
  GrantedBadgeItem,
  PublicUserCardModel,
  UserActivityRow
} from '../core/model/LinuxDoModels';
import { ApiResult, DiscourseClient } from '../core/network/DiscourseClient';
import {
  DEFAULT_LIGHT_PALETTE,
  formatCompactNumber,
  LinDoPalette,
  withHexAlpha
} from '../core/theme/LinDoPalette';
import { BackNavigationBridge, HARMONY_LIST_FLING_SPEED_LIMIT, HARMONY_LIST_FRICTION } from '../ui/layout/LayoutMetrics';
import { LinDoIcon } from './LinDoIcon';
import {
  BadgeDetailBottomSheet,
  PostGrantedBadgeIcon,
  SmartAvatar,
  UniversalBadgeChip,
  UserTitleTag
} from '../ui/components/SmartAvatarAndBadges';
import {
  LinearPulseLoadingFooter,
  LinDoEmptyState,
  LinDoLoadFailure,
  LinDoLoadingIndicator
} from '../ui/LinDoMascot';

type UserCardTabKey = 'all' | 'topics' | 'replies' | 'badges';

/**
 * 1:1 复刻 Android `PublicUserCardSheet`：
 * - 头部大头像 + `@username` + 信任等级 + 站内头衔 + 简介 + 元数据（加入/活跃/群组/地区/个人网站/解答数）；
 * - 独立响应式 `@State isFollowingUser` 乐观关注/取关 + `发私信`；
 * - 顶部徽章图标速览条 + 3 项核心统计（收到赞 / 访问天数 / 阅读时长）+ 可展开 5 项详细社区数据；
 * - 4 个标签页：动态 (`1,4,5`) / 主帖 (`4`) / 回复 (`5`) / 徽章墙。
 */
@Component
struct UserMetricBox {
  @Prop label: string = '';
  @Prop valText: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;

  build() {
    Column({ space: 3 }) {
      Text(this.valText)
        .fontSize(16.5)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.inkPrimary)
      Text(this.label)
        .fontSize(11.5)
        .fontColor(this.palette.inkSecondary)
    }
    .layoutWeight(1)
    .padding({ top: 8, bottom: 8 })
    .alignItems(HorizontalAlign.Center)
  }
}

@Component
export struct PublicUserCardOverlay {
  @Prop @Watch('onUsernameChanged') username: string = '';
  @Prop viewerUsername: string = '';
  @Prop isLoggedIn: boolean = false;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop fontScale: number = 1.0;
  @Prop topAvoidVp: number = 0;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  @Prop echRoutingMode: string = 'ech_force_direct';
  @Prop @Watch('onRetrySignalChanged') retrySignal: number = 0;
  @Prop showDirectChatAction: boolean = true;

  onClose: () => void = () => {};
  onOpenTopicFloor: (topicId: number, postNumber: number) => void = () => {};
  onOpenExternalUrl: (url: string) => void = () => {};
  onSendPm: (targetUsername: string) => void = () => {};
  onStartDirectChat: (targetUsername: string) => void = () => {};
  onRequireLogin: () => void = () => {};
  onSwitchNetworkModeAndRetry: (nextMode: string) => void = () => {};
  onToast: (msg: string) => void = () => {};

  @State private card: PublicUserCardModel | null = null;
  @State private isFollowingUser: boolean = false;
  @State private loadingCard: boolean = true;
  @State private profileSkeletonAlpha: number = 1.0;
  @State private errorMsg: string = '';
  @State private statsExpanded: boolean = false;
  @State private followBusy: boolean = false;

  @State private activeTab: UserCardTabKey = 'all';
  @State private activityRows: UserActivityRow[] = [];
  @State private activityHasMore: boolean = false;
  @State private activityLoadingMore: boolean = false;
  @State private badges: GrantedBadgeItem[] = [];
  @State private selectedBadge: GrantedBadgeItem | null = null;
  @State private tabLoading: boolean = false;
  private profileReqSeq: number = 0;
  private tabReqSeq: number = 0;
  private backInterceptorId: number = 0;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.backInterceptorId = BackNavigationBridge.register((): boolean => {
      if (this.selectedBadge !== null) {
        this.selectedBadge = null;
        return true;
      }
      return false;
    }, 60);
    this.loadProfileAndTab();
  }

  private onRetrySignalChanged(): void {
    if (!this.disposed && this.retrySignal > 0 && this.username.trim().length > 0) {
      this.loadProfileAndTab();
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.profileReqSeq += 1;
    this.tabReqSeq += 1;
    if (this.backInterceptorId > 0) {
      BackNavigationBridge.unregister(this.backInterceptorId);
      this.backInterceptorId = 0;
    }
  }

  private copyHandle(handle: string): void {
    const clean: string = handle.replace(/^@+/, '').trim();
    if (clean.length === 0) {
      return;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, clean);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        this.onToast('已复制 @' + clean);
      }).catch(() => {});
    } catch (_err) {
      // ignore
    }
  }

  private isSelfProfile(): boolean {
    return this.card !== null && this.card.username.toLowerCase() === this.viewerUsername.toLowerCase();
  }

  private animEnabled(): boolean {
    return this.enableAnimations;
  }

  private expandTransition(): TransitionEffect {
    if (!this.animEnabled()) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -8 }))
        .animation({ duration: 180, curve: Curve.EaseOut }),
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -6 }))
        .animation({ duration: 130, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  private resolvedDisplayName(): string {
    if (this.card !== null && this.card.name.trim().length > 0) {
      return this.card.name.trim();
    }
    return this.username.trim();
  }

  private hasDistinctHandle(): boolean {
    const uname: string = this.username.trim();
    const dname: string = this.resolvedDisplayName();
    return uname.length > 0 && dname.toLowerCase() !== uname.toLowerCase();
  }

  onUsernameChanged(): void {
    this.profileReqSeq += 1;
    this.tabReqSeq += 1;
    this.card = null;
    this.isFollowingUser = false;
    this.followBusy = false;
    this.activeTab = 'all';
    this.activityRows = [];
    this.activityHasMore = false;
    this.activityLoadingMore = false;
    this.badges = [];
    this.selectedBadge = null;
    this.statsExpanded = false;
    this.loadProfileAndTab();
  }

  private isLastActivityRow(idx: number): boolean {
    return idx >= this.activityRows.length - 1;
  }

  private async loadProfileAndTab(): Promise<void> {
    const seq: number = ++this.profileReqSeq;
    const targetUser: string = this.username.trim();
    if (targetUser.length === 0) {
      this.loadingCard = false;
      this.errorMsg = '无效用户名';
      return;
    }
    this.loadingCard = true;
    this.errorMsg = '';
    const cardRes: ApiResult<PublicUserCardModel> = await DiscourseClient.fetchPublicUserCard(
      targetUser,
      this.viewerUsername
    );
    if (seq !== this.profileReqSeq) {
      return;
    }
    this.loadingCard = false;
    if (cardRes.ok && cardRes.data !== null) {
      this.card = cardRes.data;
      this.isFollowingUser = cardRes.data.isFollowing;
      await this.loadActiveTab();
    } else {
      this.errorMsg = cardRes.errorMessage.length > 0 ? cardRes.errorMessage : '无法获取用户资料';
    }
  }

  private activeActionFilter(): string {
    if (this.activeTab === 'topics') {
      return '4';
    }
    if (this.activeTab === 'replies') {
      return '5';
    }
    return '1,4,5';
  }

  private async loadActiveTab(): Promise<void> {
    const seq: number = ++this.tabReqSeq;
    const targetUser: string = this.username;
    this.tabLoading = true;
    this.activityHasMore = false;
    this.activityLoadingMore = false;
    if (this.activeTab === 'badges') {
      const res: ApiResult<GrantedBadgeItem[]> = await DiscourseClient.fetchUserBadges(targetUser);
      if (seq !== this.tabReqSeq) {
        return;
      }
      this.tabLoading = false;
      if (res.ok && res.data !== null) {
        this.badges = res.data;
      }
      return;
    }
    const res: ApiResult<UserActivityRow[]> = await DiscourseClient.fetchUserActions(
      targetUser,
      this.activeActionFilter(),
      0
    );
    if (seq !== this.tabReqSeq) {
      return;
    }
    this.tabLoading = false;
    if (res.ok && res.data !== null) {
      this.activityRows = res.data;
      this.activityHasMore = res.data.length >= 20;
    }
  }

  private async loadMoreActivities(): Promise<void> {
    if (this.tabLoading || this.activityLoadingMore || !this.activityHasMore || this.activeTab === 'badges') {
      return;
    }
    const seq: number = this.tabReqSeq;
    const targetUser: string = this.username;
    this.activityLoadingMore = true;
    const res: ApiResult<UserActivityRow[]> = await DiscourseClient.fetchUserActions(
      targetUser,
      this.activeActionFilter(),
      this.activityRows.length
    );
    if (seq !== this.tabReqSeq) {
      return;
    }
    this.activityLoadingMore = false;
    if (res.ok && res.data !== null) {
      this.activityRows = this.activityRows.concat(res.data);
      this.activityHasMore = res.data.length >= 20;
    }
  }

  private hasMetadataChips(): boolean {
    if (this.card === null) {
      return false;
    }
    return this.card.createdAtIso.length > 0 ||
      this.card.lastSeenAtIso.length > 0 ||
      this.card.primaryGroupName.trim().length > 0 ||
      this.card.location.length > 0 ||
      this.card.website.length > 0 ||
      this.card.solvedCount > 0;
  }

  private websiteLabel(): string {
    if (this.card === null) {
      return '';
    }
    if (this.card.websiteName.trim().length > 0) {
      return this.card.websiteName.trim();
    }
    return this.card.website.replace(/^https?:\/\//i, '').replace(/\/$/, '');
  }

  private trustLevelBadgeLabel(level: number): string {
    if (level >= 4) {
      return 'Lv.4 领袖';
    }
    if (level === 3) {
      return 'Lv.3 活跃';
    }
    if (level === 2) {
      return 'Lv.2 成员';
    }
    if (level === 1) {
      return 'Lv.1 基础';
    }
    return 'Lv.0 新手';
  }

  private actionTypeBadge(actionType: number): string {
    if (actionType === 4) {
      return '主帖';
    }
    if (actionType === 5) {
      return '回复';
    }
    if (actionType === 1) {
      return '赞过';
    }
    return '';
  }

  private async handleToggleFollow(): Promise<void> {
    if (!this.isLoggedIn) {
      this.onRequireLogin();
      return;
    }
    if (this.card === null || this.followBusy) {
      return;
    }
    const targetUser: string = this.card.username;
    const reqSeq: number = this.profileReqSeq;
    const prevFollow: boolean = this.isFollowingUser;
    const targetNext: boolean = !prevFollow;
    this.isFollowingUser = targetNext;
    this.followBusy = true;
    const res: ApiResult<boolean> = await DiscourseClient.toggleFollowUser(targetUser, targetNext);
    if (reqSeq !== this.profileReqSeq || this.card === null || this.card.username !== targetUser) {
      return;
    }
    this.followBusy = false;
    if (res.ok) {
      this.card.isFollowing = targetNext;
      this.onToast(targetNext ? ('已关注 @' + targetUser) : '已取消关注');
    } else {
      this.isFollowingUser = prevFollow;
      this.onToast(res.errorMessage.length > 0 ? res.errorMessage : (targetNext ? '关注失败，请稍后重试' : '取消关注失败，请稍后重试'));
    }
  }

  private formatReadDuration(seconds: number): string {
    if (seconds <= 0) {
      return '0 分钟';
    }
    const hours: number = Math.floor(seconds / 3600);
    const mins: number = Math.floor((seconds % 3600) / 60);
    if (hours >= 24) {
      return Math.floor(hours / 24).toString() + ' 天 ' + (hours % 24).toString() + ' 时';
    }
    if (hours > 0) {
      return hours.toString() + ' 小时 ' + mins.toString() + ' 分';
    }
    return Math.max(1, mins).toString() + ' 分钟';
  }

  private tabLabel(tab: UserCardTabKey): string {
    if (this.card === null) {
      if (tab === 'topics') {
        return '主帖';
      }
      if (tab === 'replies') {
        return '回复';
      }
      if (tab === 'badges') {
        return '徽章';
      }
      return '动态';
    }
    if (tab === 'topics') {
      return this.card.topicCount > 0 ? ('主帖 ' + formatCompactNumber(this.card.topicCount)) : '主帖';
    }
    if (tab === 'replies') {
      return this.card.postCount > 0 ? ('回复 ' + formatCompactNumber(this.card.postCount)) : '回复';
    }
    if (tab === 'badges') {
      const badgeTotal: number = Math.max(this.card.badgeCount, this.badges.length, this.card.featuredBadges.length);
      return badgeTotal > 0 ? ('徽章 ' + badgeTotal.toString()) : '徽章';
    }
    return '动态';
  }

  @Builder
  private profileSkeleton() {
    Column() {
      Row().width('88%').height(13).borderRadius(4).backgroundColor(this.palette.subtleSurface)
      Row().width('56%').height(12).borderRadius(4).backgroundColor(this.palette.subtleSurface).margin({ top: 7 })
      Divider().strokeWidth(0.5).color(this.palette.hairline).margin({ top: 14, bottom: 10 })
      Row({ space: 22 }) {
        Row().width(56).height(15).borderRadius(4).backgroundColor(this.palette.subtleSurface)
        Row().width(68).height(15).borderRadius(4).backgroundColor(this.palette.subtleSurface)
        Row().width(68).height(15).borderRadius(4).backgroundColor(this.palette.subtleSurface)
      }
      Divider().strokeWidth(0.5).color(this.palette.hairline).margin({ top: 14 })
      Row({ space: 20 }) {
        ForEach(['动态', '主题', '回复', '徽章'], (label: string) => {
          Text(label).fontSize(13).fontColor(this.palette.inkTertiary)
        }, (label: string) => label)
      }
      .padding({ top: 10, bottom: 10 })
      ForEach([0, 1, 2, 3], (idx: number) => {
        Divider().strokeWidth(0.5).color(this.palette.hairline)
        Column({ space: 7 }) {
          Row() {
            Row().width(96).height(11).borderRadius(4).backgroundColor(this.palette.subtleSurface)
            Blank()
            Row().width(34).height(11).borderRadius(4).backgroundColor(this.palette.subtleSurface)
          }.width('100%')
          Row().width('82%').height(15).borderRadius(4).backgroundColor(this.palette.subtleSurface)
          Row().width('62%').height(13).borderRadius(4).backgroundColor(this.palette.subtleSurface)
        }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 12 })
      }, (idx: number) => idx.toString())
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ top: 6 })
    .opacity(this.palette.isLightweight ? 1.0 : this.profileSkeletonAlpha)
    .onAppear(() => {
      if (!this.palette.isLightweight) {
        this.profileSkeletonAlpha = 1.0;
        try {
          this.getUIContext().animateTo(
            { duration: 850, curve: Curve.EaseInOut, iterations: -1, playMode: PlayMode.Alternate },
            () => {
              this.profileSkeletonAlpha = 0.48;
            }
          );
        } catch (_err) {
          this.profileSkeletonAlpha = 1.0;
        }
      }
    })
    .onDisAppear(() => {
      try {
        this.getUIContext().animateTo({ duration: 0, iterations: 1 }, () => {
          this.profileSkeletonAlpha = 1.0;
        });
      } catch (_err) {
        this.profileSkeletonAlpha = 1.0;
      }
    })
  }

  @Builder
  private renderAccountRestrictionBanners(c: PublicUserCardModel) {
    Column({ space: 6 }) {
      if (c.isSuspended || c.isSilenced) {
        Column({ space: 3 }) {
          Row({ space: 6 }) {
            LinDoIcon({
              name: 'AlertTriangle',
              sizeVp: 14,
              color: c.isSuspended
                ? (this.palette.isDark ? '#F87171' : '#DC2626')
                : (this.palette.isDark ? '#FBBF24' : '#D97706')
            })
            Text(c.isSuspended
              ? (c.isPermanentlySuspended
                ? '该账号已被永久封禁'
                : (c.suspendedTill.length > 0 ? ('该账号已被封禁至 ' + c.suspendedTill) : '该账号已被封禁处理'))
              : (c.isPermanentlySilenced
                ? '该账号已被永久禁言'
                : (c.silencedTill.length > 0 ? ('该账号已被禁言至 ' + c.silencedTill) : '该账号已被禁言处理')))
              .fontSize(12.5)
              .fontWeight(600)
              .fontColor(c.isSuspended
                ? (this.palette.isDark ? '#F87171' : '#DC2626')
                : (this.palette.isDark ? '#FBBF24' : '#D97706'))
          }
          .alignItems(VerticalAlign.Center)

          if ((c.isSuspended ? c.suspendReason : c.silenceReason).length > 0) {
            Text('原因：' + (c.isSuspended ? c.suspendReason : c.silenceReason))
              .fontSize(11.8)
              .lineHeight(16)
              .fontColor(this.palette.inkSecondary)
              .width('100%')
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 11, right: 11, top: 8, bottom: 8 })
        .borderRadius(this.palette.isLightweight ? 0 : 8)
        .backgroundColor(withHexAlpha(
          c.isSuspended
            ? (this.palette.isDark ? '#F87171' : '#DC2626')
            : (this.palette.isDark ? '#FBBF24' : '#D97706'),
          this.palette.isDark ? '24' : '17'
        ))
        .border({
          width: 0.8,
          color: withHexAlpha(
            c.isSuspended
              ? (this.palette.isDark ? '#F87171' : '#DC2626')
              : (this.palette.isDark ? '#FBBF24' : '#D97706'),
            this.palette.isDark ? '52' : '3D'
          )
        })
      }

      if (c.profileHidden) {
        Row({ space: 6 }) {
          LinDoIcon({ name: 'Lock', sizeVp: 13, color: this.palette.inkTertiary })
          Text('该用户已隐藏个人公开资料')
            .fontSize(12)
            .fontColor(this.palette.inkSecondary)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: 11, right: 11, top: 7, bottom: 7 })
        .borderRadius(this.palette.isLightweight ? 0 : 8)
        .backgroundColor(this.palette.subtleSurface)
      }
    }
    .width('100%')
  }

  @Builder
  private tabPill(tab: UserCardTabKey) {
    Column({ space: 4 }) {
      Text(this.tabLabel(tab))
        .fontSize(13.5)
        .fontWeight(this.activeTab === tab ? 600 : FontWeight.Normal)
        .fontColor(this.activeTab === tab ? this.palette.inkPrimary : this.palette.inkSecondary)
        .maxLines(1)
      Column()
        .width(20)
        .height(2.5)
        .borderRadius(1.25)
        .backgroundColor(this.activeTab === tab ? this.palette.tabIndicatorColor : Color.Transparent)
        .animation(this.animEnabled() ? { duration: 180, curve: Curve.EaseOut } : { duration: 0 })
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
    .padding({ top: 8, bottom: 4 })
    .onClick(() => {
      if (this.activeTab !== tab) {
        this.activeTab = tab;
        this.loadActiveTab();
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        Column() {
        // 顶栏："用户主页" + 关注 / 发私信 + 返回
        Row({ space: 8 }) {
          Button() {
            LinDoIcon({ name: 'ArrowLeft', sizeVp: 20, color: this.palette.inkPrimary })
          }
          .type(ButtonType.Circle)
          .width(42)
          .height(42)
          .backgroundColor(Color.Transparent)
          .onClick(() => {
            this.onClose();
          })

          Text('用户主页')
            .layoutWeight(1)
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.inkPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .height(48 + this.topAvoidVp)
        .padding({ left: 10, right: 14, top: this.topAvoidVp })
        .backgroundColor(this.palette.cardSurface)

        Divider().color(this.palette.hairline).strokeWidth(0.5)

        Scroll() {
          Column({ space: 12 }) {
            // 1:1 对齐 Android PublicUserCardSheet：首帧即渲染头部身份占位，再于下方就地加载/报错，彻底消除全屏闪白跳变
            Row({ space: 14 }) {
              SmartAvatar({
                avatarTemplate: this.card !== null ? this.card.avatarTemplate : '',
                animatedAvatar: this.card !== null ? this.card.animatedAvatar : '',
                motionEnabled: this.enableAnimations,
                username: this.card !== null ? this.card.username : this.username,
                primaryGroupName: this.card !== null ? this.card.primaryGroupName : '',
                flairUrl: this.card !== null ? this.card.flairUrl : '',
                sizeVp: 58,
                palette: this.palette
              })

              Column({ space: 4 }) {
                Row({ space: 6 }) {
                  Text(this.resolvedDisplayName())
                    .fontSize(19.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.inkPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .flexShrink(1)

                  if (this.card !== null && (this.card.admin || this.card.moderator)) {
                    Text(LinDoCopy.MOD_BADGE)
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#FFFFFF')
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(6)
                      .backgroundColor('#3B82F6')
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Row({ space: 6 }) {
                  Text('@' + (this.card !== null ? this.card.username : this.username))
                    .fontSize(12.5)
                    .fontColor(this.palette.inkSecondary)
                    .padding({ top: 2, bottom: 2 })
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .flexShrink(1)
                    .accessibilityText('复制人员 ID')
                    .onClick(() => {
                      const target: string = this.card !== null ? this.card.username : this.username;
                      if (target.trim().length > 0) {
                        this.copyHandle(target);
                      }
                    })

                  if (this.card !== null && this.card.trustLevel >= 0) {
                    Text(this.trustLevelBadgeLabel(this.card.trustLevel))
                      .fontSize(11)
                      .fontWeight(600)
                      .fontColor(this.palette.activeChipText)
                      .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                      .borderRadius(this.palette.isLightweight ? 0 : 5)
                      .backgroundColor(this.palette.activeChipBg)
                  }
                }
                .alignItems(VerticalAlign.Center)

                if (this.card !== null) {
                  UserTitleTag({
                    title: this.card.title,
                    primaryGroupName: this.card.primaryGroupName,
                    palette: this.palette,
                    fontSizeFp: 12
                  })
                  if (this.card.statusDescription.trim().length > 0 || this.card.statusEmoji.trim().length > 0) {
                    Text((this.card.statusEmoji.trim().length > 0 ? (':' + this.card.statusEmoji.trim() + ': ') : '') +
                      this.card.statusDescription.trim())
                      .fontSize(12)
                      .fontColor(this.palette.inkSecondary)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')

            // 专属操作行（对齐 Android PublicUserCardSheet：脱离顶栏，给名字与 @id 充足显示空间；封禁账号隐藏互动操作）
            if (this.card !== null && !this.isSelfProfile() && !this.card.isSuspended) {
              Row({ space: 8 }) {
                Row({ space: 5 }) {
                  Text(this.isFollowingUser ? '已关注' : '+ 关注')
                    .fontSize(13)
                    .fontWeight(600)
                    .fontColor(this.followBusy
                      ? this.palette.inkTertiary
                      : (this.isFollowingUser ? this.palette.inkSecondary : this.palette.brandGold))
                }
                .layoutWeight(1)
                .height(38)
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)
                .borderRadius(this.palette.isLightweight ? 0 : 10)
                .backgroundColor(this.isFollowingUser ? this.palette.subtleSurface : withHexAlpha(this.palette.brandGold, '1A'))
                .border({ width: 0.5, color: this.isFollowingUser ? this.palette.hairline : withHexAlpha(this.palette.brandGold, '55') })
                .onClick(() => {
                  this.handleToggleFollow();
                })

                Row({ space: 5 }) {
                  LinDoIcon({ name: 'Mail', sizeVp: 14, color: this.palette.inkPrimary })
                  Text('发私信')
                    .fontSize(13)
                    .fontWeight(600)
                    .fontColor(this.palette.inkPrimary)
                }
                .layoutWeight(1)
                .height(38)
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)
                .borderRadius(this.palette.isLightweight ? 0 : 10)
                .backgroundColor(this.palette.subtleSurface)
                .border({ width: 0.5, color: this.palette.hairline })
                .onClick(() => {
                  if (!this.isLoggedIn) {
                    this.onRequireLogin();
                    return;
                  }
                  if (this.card !== null) {
                    this.onSendPm(this.card.username);
                  }
                })

                if (this.card.canChatUser && this.showDirectChatAction) {
                  Row({ space: 5 }) {
                    LinDoIcon({ name: 'MessageCircle', sizeVp: 14, color: this.palette.inkPrimary })
                    Text('发起聊天')
                      .fontSize(13)
                      .fontWeight(600)
                      .fontColor(this.palette.inkPrimary)
                  }
                  .layoutWeight(1)
                  .height(38)
                  .justifyContent(FlexAlign.Center)
                  .alignItems(VerticalAlign.Center)
                  .borderRadius(this.palette.isLightweight ? 0 : 10)
                  .backgroundColor(this.palette.subtleSurface)
                  .border({ width: 0.5, color: this.palette.hairline })
                  .onClick(() => {
                    if (this.card !== null) {
                      this.onStartDirectChat(this.card.username);
                    }
                  })
                }
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }

            if (this.card !== null && (this.card.isSuspended || this.card.isSilenced || this.card.profileHidden)) {
              this.renderAccountRestrictionBanners(this.card)
            }

            if (this.loadingCard && this.card === null) {
              this.profileSkeleton()
            } else if ((this.errorMsg.length > 0 || this.card === null) && this.card === null) {
              LinDoLoadFailure({
                message: this.errorMsg.length > 0 ? this.errorMsg : '无法获取用户资料',
                palette: this.palette,
                echRoutingMode: this.echRoutingMode,
                enableNetworkSwitch: true,
                onRetry: () => {
                  this.loadProfileAndTab();
                },
                onSwitchModeAndRetry: (nextMode: string) => {
                  this.onSwitchNetworkModeAndRetry(nextMode);
                }
              })
            } else if (this.card !== null) {

              if (this.card.bioExcerpt.length > 0) {
                Text(this.card.bioExcerpt)
                  .fontSize(13.2 * this.fontScale)
                  .lineHeight(19.5 * this.fontScale)
                  .fontColor(this.palette.inkSecondary)
                  .maxLines(4)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }

              if (this.hasMetadataChips()) {
                Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(12), cross: LengthMetrics.vp(5) } }) {
                  if (this.card.createdAtIso.length > 0) {
                    Text('加入于 ' + formatRelativeTime(this.card.createdAtIso))
                      .fontSize(11.5)
                      .fontColor(this.palette.inkTertiary)
                  }
                  if (this.card.lastSeenAtIso.length > 0) {
                    Text('近期活跃 ' + formatRelativeTime(this.card.lastSeenAtIso))
                      .fontSize(11.5)
                      .fontColor(this.palette.inkTertiary)
                  }
                  if (this.card.primaryGroupName.trim().length > 0) {
                    Text('群组 ' + this.card.primaryGroupName.trim())
                      .fontSize(11.5)
                      .fontColor(this.palette.inkTertiary)
                  }
                  if (this.card.location.length > 0) {
                    Text('地区 ' + this.card.location)
                      .fontSize(11.5)
                      .fontColor(this.palette.inkTertiary)
                  }
                  if (this.card.website.length > 0) {
                    Row({ space: 3 }) {
                      LinDoIcon({ name: 'Link', sizeVp: 11, color: this.palette.activeChipText })
                      Text(this.websiteLabel())
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.activeChipText)
                        .maxLines(1)
                    }
                    .alignItems(VerticalAlign.Center)
                    .onClick(() => {
                      if (this.card !== null) {
                        this.onOpenExternalUrl(this.card.website);
                      }
                    })
                  }
                  if (this.card.solvedCount > 0) {
                    Text('已解决 ' + this.card.solvedCount.toString() + ' 个问题')
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.brandGold)
                  }
                }
                .width('100%')
              }

              // 精选徽章图标横滚速览条（对齐 Android badges_strip，无框裸图标）
              if (this.card.featuredBadges.length > 0) {
                Scroll() {
                  Row({ space: 12 }) {
                    ForEach(this.card.featuredBadges, (fb: GrantedBadgeItem) => {
                      Stack({ alignContent: Alignment.Center }) {
                        PostGrantedBadgeIcon({
                          badge: fb,
                          sizeVp: 23
                        })
                      }
                      .width(36)
                      .height(36)
                      .onClick(() => {
                        this.selectedBadge = fb;
                      })
                    }, (fb: GrantedBadgeItem) => 'fbadge_' + fb.id.toString())
                  }
                  .padding({ top: 2, bottom: 2 })
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .width('100%')
              }

              Divider().color(this.palette.hairline).strokeWidth(0.5)

              // 3 项无底框统计 + 可展开 5 项详细社区数据（严格对齐 Android）
              Row() {
                UserMetricBox({ label: '收到赞', valText: formatCompactNumber(this.card.likesReceived), palette: this.palette })
                Column().width(0.5).height(26).backgroundColor(this.palette.hairline)
                UserMetricBox({ label: '访问天数', valText: this.card.daysVisited.toString(), palette: this.palette })
                Column().width(0.5).height(26).backgroundColor(this.palette.hairline)
                UserMetricBox({ label: '阅读时长', valText: this.formatReadDuration(this.card.timeReadSecs), palette: this.palette })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Column({ space: 6 }) {
                Row({ space: 4 }) {
                  Text(this.statsExpanded ? '收起社区数据' : '社区数据')
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.inkSecondary)
                  Stack({ alignContent: Alignment.Center }) {
                    LinDoIcon({
                      name: 'ChevronDown',
                      sizeVp: 15,
                      color: this.palette.inkSecondary
                    })
                  }
                  .width(16)
                  .height(16)
                  .rotate({ angle: this.statsExpanded ? 180 : 0 })
                  .animation(this.animEnabled() ? { duration: 180, curve: Curve.FastOutSlowIn } : { duration: 0 })
                }
                .padding({ top: 4, bottom: 4 })
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  this.statsExpanded = !this.statsExpanded;
                })

                if (this.statsExpanded) {
                  Column({ space: 6 }) {
                    Row() {
                      UserMetricBox({ label: '浏览话题', valText: formatCompactNumber(this.card.topicsEntered), palette: this.palette })
                      UserMetricBox({ label: '阅读帖子', valText: formatCompactNumber(this.card.postsReadCount), palette: this.palette })
                      UserMetricBox({ label: '送出赞', valText: formatCompactNumber(this.card.likesGiven), palette: this.palette })
                    }
                    .width('100%')

                    Row() {
                      UserMetricBox({ label: '发布主帖', valText: formatCompactNumber(this.card.topicCount), palette: this.palette })
                      UserMetricBox({ label: '发表回复', valText: formatCompactNumber(this.card.postCount), palette: this.palette })
                      if (this.card.solvedCount > 0) {
                        UserMetricBox({ label: '已解答', valText: formatCompactNumber(this.card.solvedCount), palette: this.palette })
                      } else {
                        Blank().layoutWeight(1)
                      }
                    }
                    .width('100%')
                  }
                  .width('100%')
                  .transition(this.expandTransition())
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)

              Divider().color(this.palette.hairline).strokeWidth(0.5)

              // 4 标签页：动态 / 主帖 N / 回复 N / 徽章 N
              Row() {
                this.tabPill('all')
                this.tabPill('topics')
                this.tabPill('replies')
                this.tabPill('badges')
              }
              .width('100%')
              .border({ width: { bottom: 0.5 }, color: this.palette.hairline })

              if (this.tabLoading) {
                Row() {
                  LinDoLoadingIndicator({
                    label: this.activeTab === 'badges' ? '加载徽章' : LinDoCopy.LOADING,
                    palette: this.palette,
                    compact: true,
                    enableAnimations: this.animEnabled()
                  })
                }
                .width('100%')
                .padding({ top: 16, bottom: 16 })
                .justifyContent(FlexAlign.Center)
              } else if (this.activeTab === 'badges') {
                if (this.badges.length === 0) {
                  LinDoEmptyState({
                    message: '暂无公开展示的徽章',
                    actionLabel: '',
                    palette: this.palette,
                    enableAnimations: this.animEnabled()
                  })
                } else {
                  Column({ space: 12 }) {
                    Flex({
                      wrap: FlexWrap.Wrap,
                      space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) }
                    }) {
                      ForEach(this.badges, (b: GrantedBadgeItem) => {
                        UniversalBadgeChip({
                          badge: b,
                          palette: this.palette,
                          compact: false,
                          onTap: () => {
                            this.selectedBadge = b;
                          }
                        })
                      }, (b: GrantedBadgeItem) => 'ubadge_' + b.id.toString() + '_' + b.earnedCount.toString())
                    }
                    .width('100%')
                  }
                  .width('100%')
                }
              } else {
                if (this.activityRows.length === 0) {
                  LinDoEmptyState({
                    message: '暂无相关公开社区动态',
                    actionLabel: '',
                    palette: this.palette,
                    enableAnimations: this.animEnabled()
                  })
                } else {
                  Column() {
                    ForEach(this.activityRows, (row: UserActivityRow, idx: number) => {
                      Column() {
                        Column({ space: 5 }) {
                          Row({ space: 6 }) {
                            if (this.activeTab === 'all' && this.actionTypeBadge(row.actionType).length > 0) {
                              Text(this.actionTypeBadge(row.actionType))
                                .fontSize(10.5)
                                .fontWeight(600)
                                .fontColor(this.palette.activeChipText)
                                .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                                .borderRadius(5)
                                .backgroundColor(this.palette.activeChipBg)
                            }
                            Text(row.title)
                              .layoutWeight(1)
                              .fontSize(14.5 * this.fontScale)
                              .fontWeight(600)
                              .fontColor(this.palette.inkPrimary)
                              .maxLines(2)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                            Text('#' + row.postNumber.toString())
                              .fontSize(11.5)
                              .fontColor(this.palette.inkTertiary)
                          }
                          .width('100%')
                          .alignItems(VerticalAlign.Center)

                          if (row.excerpt.length > 0) {
                            Text(row.excerpt)
                              .fontSize(12.5 * this.fontScale)
                              .fontColor(this.palette.inkSecondary)
                              .maxLines(2)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                              .width('100%')
                          }

                          if (row.createdAtIso.length > 0) {
                            Text(formatRelativeTime(row.createdAtIso))
                              .fontSize(11.5)
                              .fontColor(this.palette.inkTertiary)
                          }
                        }
                        .width('100%')
                        .alignItems(HorizontalAlign.Start)
                        .padding({ top: 10, bottom: 10 })

                        if (!this.isLastActivityRow(idx)) {
                          Divider().color(this.palette.hairline).strokeWidth(0.5)
                        }
                      }
                      .width('100%')
                      .onClick(() => {
                        this.onOpenTopicFloor(row.topicId, row.postNumber);
                      })
                    }, (row: UserActivityRow, idx: number) => 'uact_' + row.topicId.toString() + '_' + row.postNumber.toString() + '_' + idx.toString() + '_' + (this.isLastActivityRow(idx) ? 'l' : 'm'))

                    LinearPulseLoadingFooter({
                      loading: this.activityLoadingMore,
                      hasMore: this.activityHasMore,
                      atEnd: !this.activityHasMore && !this.activityLoadingMore,
                      palette: this.palette,
                      enableAnimations: this.animEnabled(),
                      onLoadMore: () => {
                        this.loadMoreActivities();
                      }
                    })
                  }
                  .width('100%')
                }
              }
            }

            Row().height(24 + this.bottomAvoidVp)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 14 })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .onScrollEdge((edge: Edge) => {
          if (edge === Edge.Bottom && this.activeTab !== 'badges' && this.activityHasMore && !this.activityLoadingMore && !this.tabLoading) {
            this.loadMoreActivities();
          }
        })
        .backgroundColor(this.palette.cardSurface)
        }
        .width('100%')
        .constraintSize({ maxWidth: 768 })
        .height('100%')
      }
      .width('100%')
      .height('100%')
      .alignItems(HorizontalAlign.Center)
      .backgroundColor(this.palette.cardSurface)

      if (this.selectedBadge !== null) {
        BadgeDetailBottomSheet({
          badge: this.selectedBadge,
          palette: this.palette,
          bottomAvoidVp: this.bottomAvoidVp,
          canSetAsTitle: false,
          enableAnimations: this.animEnabled(),
          onDismiss: () => {
            this.selectedBadge = null;
          }
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
