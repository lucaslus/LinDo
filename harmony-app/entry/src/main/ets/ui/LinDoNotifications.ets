import { formatRelativeTime, NotificationItem } from '../core/model/LinuxDoModels';
import { DiscourseClient } from '../core/network/DiscourseClient';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette } from '../core/theme/LinDoPalette';
import { LinDoIcon } from './components/LinDoIcons';
import { SmartAvatar } from './components/SmartAvatarAndBadges';

/**
 * 1:1 复刻 Android `LinDoNotifications.kt` 通知行组件：
 * - 完整对齐 `DiscourseNotificationKind` 全部通知码（含 15=群组提及、20=审核通过、29..33=聊天、39=圈子表态、40/43/803=短评助力、800..802=关注插件）；
 * - 未读高亮底色 (`#140EA5E9` light / `#380E7490` dark)，绝不画独立未读蓝点；
 * - 40×40vp 头像容器 + `18vp` TopEnd `translate(3, -2)` 镂空语义切角徽章（`1.5vp` 自适应切边环）。
 */
@Component
export struct LinDoNotificationRow {
  @Prop @Watch('onItemChanged') item: NotificationItem = new NotificationItem();
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop fontScale: number = 1.0;
  @Prop showDivider: boolean = true;
  @Prop readState: number = -1;
  @Prop enableAnimations: boolean = true;
  @Prop @Watch('onHomeReadyChanged') homeReady: boolean = true;
  onTap: () => void = () => {};
  onInspectUser: (username: string) => void = () => {};

  @State private rowPressed: boolean = false;
  @State private resolvedAvatarTemplate: string = '';
  private disposed: boolean = false;
  private avatarReqSeq: number = 0;

  aboutToAppear(): void {
    this.disposed = false;
    this.syncAvatarTemplate();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.avatarReqSeq += 1;
  }

  onItemChanged(): void {
    this.rowPressed = false;
    this.syncAvatarTemplate();
  }

  private onHomeReadyChanged(): void {
    if (this.homeReady && this.resolvedAvatarTemplate.length === 0) {
      this.syncAvatarTemplate();
    }
  }

  private primaryActorUsername(): string {
    const raw: string = this.item.actorUsername.trim();
    if (raw.length === 0) {
      return '';
    }
    const sepIdx: number = raw.indexOf('、');
    return sepIdx > 0 ? raw.slice(0, sepIdx).trim() : raw;
  }

  private syncAvatarTemplate(): void {
    const direct: string = this.item.actingAvatarTemplate.trim();
    if (direct.length > 0) {
      this.resolvedAvatarTemplate = direct;
      return;
    }
    const actor: string = this.primaryActorUsername();
    if (actor.length === 0) {
      this.resolvedAvatarTemplate = '';
      return;
    }
    const cached: string = DiscourseClient.getCachedUserAvatar(actor);
    this.resolvedAvatarTemplate = cached;
    if (cached.length > 0 || !this.homeReady) {
      return;
    }
    const seq: number = ++this.avatarReqSeq;
    DiscourseClient.resolveUserAvatarTemplate(actor).then((tpl: string) => {
      if (this.disposed || seq !== this.avatarReqSeq) {
        return;
      }
      if (tpl.length > 0) {
        this.resolvedAvatarTemplate = tpl;
      }
    }).catch(() => {});
  }

  private effectiveAvatarTemplate(): string {
    const direct: string = this.item.actingAvatarTemplate.trim();
    if (direct.length > 0) {
      return direct;
    }
    return this.resolvedAvatarTemplate;
  }

  private isRead(): boolean {
    if (this.readState >= 0) {
      return this.readState === 1;
    }
    return this.item.read;
  }

  private rowTintBg(): string {
    if (this.isRead()) {
      return this.palette.cardSurface;
    }
    return this.palette.isDark ? '#380E7490' : '#140EA5E9';
  }

  private cutoutRingColor(): string {
    if (!this.isRead()) {
      return this.palette.isDark ? '#122B35' : '#E6F4FE';
    }
    return this.palette.cardSurface;
  }

  private badgeFillColor(): string {
    return this.isRead() ? this.cutoutRingColor() : '#0EA5E9';
  }

  private isGroupedReply(): boolean {
    const t: number = this.item.notificationType;
    return (t === 2 || t === 9) && this.item.count > 1;
  }

  private isBoostNotification(): boolean {
    const t: number = this.item.notificationType;
    if (t === 40 || t === 43 || t === 803) {
      return true;
    }
    const rx: string = this.item.reactionIcon.trim().toLowerCase();
    return rx === 'rocket';
  }

  private isChatNotification(): boolean {
    const t: number = this.item.notificationType;
    return this.item.chatChannelId > 0 || (t >= 29 && t <= 33);
  }

  private resolveActionText(): string {
    if (this.item.customActionLabel.trim().length > 0) {
      return this.item.customActionLabel.trim();
    }
    const t: number = this.item.notificationType;
    if (t === 800 || t === 36) {
      return '关注了你';
    }
    if (t === 37 || t === 801 || t === 17) {
      return '发布了新话题';
    }
    if (t === 38 || t === 802) {
      return '发表了新回复';
    }
    if (this.isBoostNotification()) {
      return '给你发了短评';
    }
    if (t === 29 || t === 32) {
      return '在聊天中提及了你';
    }
    if (t === 33) {
      return '在聊天中引用了你';
    }
    if (this.isChatNotification()) {
      return '发来聊天消息';
    }
    if (t === 1 || t === 15) {
      return '提及了你';
    }
    if (t === 2 || t === 9) {
      return '回复了你的帖子';
    }
    if (t === 3) {
      return '引用了你的内容';
    }
    if (t === 4) {
      return '编辑了帖子';
    }
    if (t === 8) {
      return '邀请了你';
    }
    if (t === 10) {
      return '移动了帖子';
    }
    if (t === 11) {
      return '关联了你的帖子';
    }
    if (t === 13) {
      return '接受了你的邀请';
    }
    if (t === 5 || t === 19 || t === 25 || t === 39 || t === 900) {
      return '赞了你的帖子';
    }
    if (t === 6 || t === 7 || t === 16) {
      return '发送了私信';
    }
    if (t === 12) {
      const b: string = this.item.badgeName.trim();
      if (b.length > 0) {
        return b.includes('徽章') ? ('授予「' + b + '」') : ('授予「' + b + '」徽章');
      }
      return '授予你新徽章';
    }
    if (t === 20) {
      return '帖子已通过审核';
    }
    if (t === 24) {
      return '书签提醒';
    }
    if (t === 35 || t === 41 || t === 42 || t === 44 || t === 45 || t === 1000) {
      return t === 35 ? '提及了你' : (t === 1000 ? '采纳了你的回答' : '社区通知');
    }
    if (t === 14 || t === 18 || t === 21 || t === 22 || t === 23) {
      return '社区系统更新';
    }
    return '给你发来新通知';
  }

  private resolveInlineActionTag(): string {
    const title: string = this.item.fancyTitle.trim();
    const actor: string = this.item.actorUsername.trim();
    const t: number = this.item.notificationType;
    if (title.length === 0 || actor.length === 0 || t === 12 || t === 20) {
      return '';
    }
    const custom: string = this.item.customActionLabel.trim();
    if (custom.length > 0) {
      if (custom.includes('采纳')) {
        return '采纳了回答';
      }
      if (custom.includes('指派')) {
        return '指派了话题';
      }
      return custom !== title ? custom : '';
    }
    if (t === 1 || t === 15 || t === 35) {
      return '提及了你';
    }
    if (t === 2) {
      return '回复了你';
    }
    if (t === 9) {
      return '回复了话题';
    }
    if (t === 3) {
      return '引用了你';
    }
    if (t === 4) {
      return '编辑了帖子';
    }
    if (t === 5 || t === 19 || t === 25 || t === 39 || t === 900) {
      return this.item.postNumber > 1 ? '赞了回复' : '赞了主帖';
    }
    if (t === 6) {
      return '发来私信';
    }
    if (t === 7) {
      return '私信邀请';
    }
    if (t === 11) {
      return '关联了帖子';
    }
    if (t === 13) {
      return '接受了邀请';
    }
    if (t === 17 || t === 37 || t === 801) {
      return '发布了话题';
    }
    if (t === 38 || t === 802) {
      return '发表了回复';
    }
    if (t === 24) {
      return '书签提醒';
    }
    if (t === 36 || t === 800) {
      return '关注了你';
    }
    if (this.isBoostNotification()) {
      return '发来短评';
    }
    if (t === 29 || t === 32) {
      return '聊天提及';
    }
    if (t === 33) {
      return '聊天引用';
    }
    if (this.isChatNotification()) {
      return '发来聊天';
    }
    if (t === 1000) {
      return '采纳了回答';
    }
    return '';
  }

  private cornerIconName(): string {
    const rx: string = this.item.reactionIcon.trim().toLowerCase();
    if (rx === 'rocket') {
      return 'BoostRocket';
    }
    if (rx === '+1' || rx === 'thumbsup' || rx === 'thumb_up' || rx === 'clap' || rx === 'tieba_087') {
      return 'ThumbUp';
    }
    if (rx === 'fire' || rx === 'flame') {
      return 'Flame';
    }
    if (rx === 'tada' || rx === 'confetti_ball' || rx === 'sparkles') {
      return 'Sparkles';
    }
    if (rx === 'laughing' || rx === 'joy' || rx === 'open_mouth' || rx === 'hugs' || rx === 'distorted_face') {
      return 'Smile';
    }

    const t: number = this.item.notificationType;
    if (t === 40 || t === 43 || t === 803) {
      return 'BoostRocket';
    }
    if (t === 5 || t === 19 || t === 25 || t === 39 || t === 900) {
      if (this.isGroupedReply()) {
        return 'Reply';
      }
      if (this.item.badgeId > 0) {
        return 'Trophy';
      }
      return 'HeartFilled';
    }
    if (t === 4) {
      return 'Edit';
    }
    if (t === 11) {
      return 'Link';
    }
    if (t === 13) {
      return 'User';
    }
    if (t === 24) {
      return 'Bookmark';
    }
    if (t === 1000) {
      return 'Check';
    }
    if (t === 2 || t === 9 || t === 17 || t === 37 || t === 38 || t === 801 || t === 802) {
      return 'Reply';
    }
    if (t === 3 || t === 33) {
      return 'Quote';
    }
    if (t === 1 || t === 15 || t === 29 || t === 32 || t === 35) {
      return 'AtSign';
    }
    if (t === 6 || t === 7 || t === 16) {
      return 'Inbox';
    }
    if (t === 12) {
      return 'Trophy';
    }
    if (t === 36 || t === 800) {
      return 'User';
    }
    if (t === 20) {
      return 'ShieldCheck';
    }
    if (this.item.chatChannelId > 0 || t === 30 || t === 31 || t === 41 || t === 42) {
      return 'MessageCircle';
    }
    return 'Bell';
  }

  private cornerIconColor(): string {
    if (!this.isRead()) {
      return '#FFFFFF';
    }
    return this.palette.isDark ? '#E5E7EB' : '#4B5563';
  }

  private actorNameLabel(): string {
    const t: number = this.item.notificationType;
    const u: string = this.item.actorUsername.trim();
    if (this.isGroupedReply() && u.length === 0) {
      return Math.max(2, this.item.count).toString() + ' 个回复';
    }
    if (t === 12) {
      return '获得徽章';
    }
    if (t === 20) {
      return '帖子已审核通过';
    }
    if (u.length > 0) {
      if (this.item.count > 1 && (t === 5 || t === 19 || t === 25 || t === 39)) {
        return u + ' 等 ' + this.item.count.toString() + ' 人';
      }
      return u;
    }
    return 'LINUX DO';
  }

  private targetTitleLabel(): string {
    if (this.item.notificationType === 12) {
      const b: string = this.item.badgeName.trim();
      if (b.length > 0) {
        return b.includes('徽章') ? ('授予「' + b + '」') : ('授予「' + b + '」徽章');
      }
      if (this.item.fancyTitle.trim().length > 0) {
        return this.item.fancyTitle.trim();
      }
      return this.resolveActionText();
    }
    if (this.item.fancyTitle.trim().length > 0) {
      return this.item.fancyTitle.trim();
    }
    if (this.item.displayExcerpt.trim().length > 0) {
      return this.item.displayExcerpt.trim();
    }
    return this.resolveActionText();
  }

  build() {
    Column() {
      Row({ space: 11 }) {
        Stack({ alignContent: Alignment.TopEnd }) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.primaryActorUsername().length > 0) {
              SmartAvatar({
                avatarTemplate: this.effectiveAvatarTemplate(),
                username: this.primaryActorUsername(),
                sizeVp: 38,
                palette: this.palette,
                onTap: () => {
                  const targetActor: string = this.primaryActorUsername();
                  if (targetActor.length > 0) {
                    this.onInspectUser(targetActor);
                  }
                }
              })
            } else {
              Image($r('app.media.linuxdo_mark'))
                .width(38)
                .height(38)
                .borderRadius(19)
                .objectFit(ImageFit.Cover)
            }
          }
          .width(38)
          .height(38)

          // 右上角镂空语义动作角标（对齐 Android：未读天蓝圆底白标，已读深浅自适应切边）
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({
              name: this.cornerIconName(),
              sizeVp: 10.5,
              color: this.cornerIconColor()
            })
          }
          .width(18)
          .height(18)
          .borderRadius(9)
          .backgroundColor(this.badgeFillColor())
          .border({ width: 1.5, color: this.cutoutRingColor() })
          .translate({ x: 3, y: -2 })
          .animation(this.enableAnimations ? { duration: 180, curve: Curve.EaseOut } : { duration: 0 })
        }
        .width(40)
        .height(40)
        .margin({ top: 1 })

        Column({ space: 2.5 }) {
          Row({ space: 8 }) {
            Row({ space: 6 }) {
              Text(this.actorNameLabel())
                .fontSize(13.8 * this.fontScale)
                .lineHeight(18.5 * this.fontScale)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.inkPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: '72%' })

              if (this.resolveInlineActionTag().length > 0) {
                Text(this.resolveInlineActionTag())
                  .fontSize(11.8 * this.fontScale)
                  .lineHeight(16 * this.fontScale)
                  .fontColor(this.palette.inkTertiary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
            }
            .layoutWeight(1)
            .alignItems(VerticalAlign.Center)

            if (this.item.createdAtIso.trim().length > 0) {
              Text(formatRelativeTime(this.item.createdAtIso))
                .fontSize(11.2)
                .fontColor(this.palette.inkTertiary)
                .maxLines(1)
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Text(this.targetTitleLabel())
            .fontSize(13.6 * this.fontScale)
            .lineHeight(19.5 * this.fontScale)
            .fontWeight(this.isRead() ? FontWeight.Normal : FontWeight.Medium)
            .fontColor(this.isRead() ? this.palette.inkSecondary : this.palette.inkPrimary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding({ left: 14, right: 16, top: 11, bottom: 11 })
      .backgroundColor(this.rowPressed ? this.palette.subtleSurface : this.rowTintBg())
      .animation(this.enableAnimations ? { duration: 180, curve: Curve.EaseOut } : { duration: 0 })
      .alignItems(VerticalAlign.Top)
      .onTouch((ev: TouchEvent) => {
        if (ev.type === TouchType.Down) {
          this.rowPressed = true;
        } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
          this.rowPressed = false;
        }
      })
      .onClick(() => {
        this.rowPressed = false;
        this.onTap();
      })

      if (this.showDivider) {
        Divider()
          .color(this.palette.hairline)
          .strokeWidth(0.5)
          .margin({ left: 65, right: 16 })
      }
    }
    .width('100%')
  }
}
