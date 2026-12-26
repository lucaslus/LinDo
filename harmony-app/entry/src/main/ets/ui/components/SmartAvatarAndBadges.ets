import { UniversalBadgeEngine } from '../../core/badge/UniversalBadgeEngine';
import { formatRelativeTime, GrantedBadgeItem, stripHtmlToPlainText } from '../../core/model/LinuxDoModels';
import { LinuxDoSiteRules } from '../../core/site/LinuxDoSiteRules';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../../core/theme/LinDoPalette';
import { EchImage } from '../../components/EchImage';
import { LinDoIcon } from '../../components/LinDoIcon';

export { SmartAvatar } from '../../components/SmartAvatar';

/**
 * 楼层作者小徽章图标（1:1 对齐 Android `PostGrantedBadgeIcon`）：
 * 优先渲染 Discourse 自定义远端 `imageUrl`，否则渲染本地 34 枚 `Badge_*` 矢量并按金/银/铜三阶着色。
 */
@Component
export struct PostGrantedBadgeIcon {
  @Prop badge: GrantedBadgeItem = new GrantedBadgeItem();
  @Prop sizeVp: number = 14;
  @Prop tintHex: string = '';

  private hasRemoteArt(): boolean {
    return UniversalBadgeEngine.artworkUrl(this.badge).length > 0;
  }

  private resolvedArtUrl(): string {
    return UniversalBadgeEngine.artworkUrl(this.badge);
  }

  private resolvedIconKey(): string {
    return UniversalBadgeEngine.resolveLocalBadgeIconKey(
      this.badge.iconName,
      this.badge.id,
      this.badge.name
    );
  }

  private resolvedColor(): string {
    if (this.tintHex.trim().length > 0) {
      return this.tintHex;
    }
    return UniversalBadgeEngine.badgeTierColor(this.badge.badgeTypeId);
  }

  build() {
    if (this.hasRemoteArt()) {
      EchImage({
        url: this.resolvedArtUrl(),
        imgWidth: this.sizeVp,
        imgHeight: this.sizeVp,
        radiusVp: 2,
        fit: ImageFit.Contain,
        placeholderBg: '#00000000'
      })
    } else {
      LinDoIcon({
        name: this.resolvedIconKey(),
        sizeVp: this.sizeVp,
        color: this.resolvedColor()
      })
    }
  }
}

/**
 * 徽章胶囊（1:1 对齐 Android `UniversalBadgeChip`）。
 */
@Component
export struct UniversalBadgeChip {
  @Prop badge: GrantedBadgeItem = new GrantedBadgeItem();
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop compact: boolean = true;
  onTap: () => void = () => {};

  @Styles
  private normalChipStyle() {
    .backgroundColor(this.palette.cardSurface)
  }

  @Styles
  private pressedChipStyle() {
    .backgroundColor(this.palette.subtleSurface)
  }

  private tierColor(): string {
    return UniversalBadgeEngine.badgeTierColor(this.badge.badgeTypeId);
  }

  private hPad(): number {
    return this.compact ? 7 : 9;
  }

  private vPad(): number {
    return this.compact ? 3.5 : 4.5;
  }

  build() {
    Row({ space: 4 }) {
      PostGrantedBadgeIcon({
        badge: this.badge,
        sizeVp: 14,
        tintHex: this.tierColor()
      })
      Text(this.badge.name)
        .fontSize(this.compact ? 11 : 12)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.inkPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .flexShrink(1)
        .constraintSize({ maxWidth: 168 })
      if (this.badge.earnedCount > 1) {
        Text('×' + this.badge.earnedCount.toString())
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.tierColor())
      }
    }
    .padding({ left: this.hPad(), right: this.hPad(), top: this.vPad(), bottom: this.vPad() })
    .borderRadius(6)
    .border({ width: 0.6, color: this.palette.hairline })
    .stateStyles({
      normal: this.normalChipStyle,
      pressed: this.pressedChipStyle
    })
    .onClick(() => {
      this.onTap();
    })
  }
}

/**
 * 用户头衔标签（1:1 对齐 Android `UserTitleTag`）：
 * 认证商家呈现 `#F5BF03` 鎏金文案，全息头衔（种子用户/破界者/Premium）呈现流光金橙高亮，其余使用 `inkSecondary`。
 */
@Component
export struct UserTitleTag {
  @Prop title: string = '';
  @Prop primaryGroupName: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop fontSizeFp: number = 12;

  private isMerchant(): boolean {
    const grp: string = this.primaryGroupName.trim().toLowerCase();
    return grp === 'g-merchant' || grp === 'g-merchant2';
  }

  private isHolo(): boolean {
    return LinuxDoSiteRules.isHolographicTitle(this.title);
  }

  private resolvedColor(): string {
    if (this.isMerchant()) {
      return '#F5BF03';
    }
    if (this.isHolo()) {
      return this.palette.brandGold;
    }
    return this.palette.inkSecondary;
  }

  private resolvedWeight(): FontWeight | number {
    if (this.isHolo()) {
      return 600;
    }
    if (this.isMerchant()) {
      return FontWeight.Medium;
    }
    return FontWeight.Normal;
  }

  build() {
    if (this.title.trim().length > 0) {
      if (this.isHolo()) {
        Row() {
          Text(this.title.trim())
            .fontSize(this.fontSizeFp)
            .fontWeight(600)
            .fontColor(this.palette.isDark ? '#F5D0FE' : '#9333EA')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .padding({ left: 6, right: 6, top: 1, bottom: 1 })
        .borderRadius(5)
        .linearGradient({
          angle: 90,
          colors: this.palette.isDark
            ? [['#33E879F9', 0.0], ['#3338BDF8', 0.5], ['#33FACC15', 1.0]]
            : [['#1EC026D3', 0.0], ['#1E0284C7', 0.5], ['#1ED97706', 1.0]]
        })
        .border({
          width: 0.5,
          color: this.palette.isDark ? '#59E879F9' : '#40C026D3'
        })
      } else {
        Text(this.title.trim())
          .fontSize(this.fontSizeFp)
          .fontWeight(this.resolvedWeight())
          .fontColor(this.resolvedColor())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
  }
}

/**
 * 徽章详情底部弹窗（对齐 Android `BadgeDetailBottomSheet`）：
 * 支持在个人主页设置/取消个人头衔，或在帖子楼层卡片点击作者小徽章时展示简介与获颁时间。
 */
@Component
export struct BadgeDetailBottomSheet {
  @Prop badge: GrantedBadgeItem = new GrantedBadgeItem();
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop canSetAsTitle: boolean = false;
  @Prop isCurrentTitle: boolean = false;
  @Prop busy: boolean = false;
  @Prop enableAnimations: boolean = true;
  onSetTitle: (badge: GrantedBadgeItem) => void = () => {};
  onClearTitle: () => void = () => {};
  onDismiss: () => void = () => {};

  private scrimTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut });
  }

  private sheetTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.move(TransitionEdge.BOTTOM).combine(TransitionEffect.OPACITY)
        .animation({ duration: 220, curve: Curve.FastOutSlowIn }),
      TransitionEffect.move(TransitionEdge.BOTTOM).combine(TransitionEffect.OPACITY)
        .animation({ duration: 180, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  private tierColor(): string {
    return UniversalBadgeEngine.badgeTierColor(this.badge.badgeTypeId);
  }

  private tierName(): string {
    return UniversalBadgeEngine.badgeTierName(this.badge.badgeTypeId);
  }

  private cleanDescription(): string {
    return stripHtmlToPlainText(this.badge.description, false).trim();
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#73000000')
        .transition(this.scrimTransition())
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 14 }) {
        Row()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor(this.palette.hairline)

        Row({ space: 12 }) {
          Stack({ alignContent: Alignment.Center }) {
            PostGrantedBadgeIcon({
              badge: this.badge,
              sizeVp: 26,
              tintHex: this.tierColor()
            })
          }
          .width(44)
          .height(44)
          .borderRadius(12)
          .backgroundColor(withHexAlpha(this.tierColor(), this.palette.isDark ? '22' : '16'))
          .border({ width: 0.6, color: withHexAlpha(this.tierColor(), '55') })

          Column({ space: 4 }) {
            Row({ space: 6 }) {
              Text(this.badge.name)
                .fontSize(16.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.inkPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .flexShrink(1)
              if (this.badge.earnedCount > 1) {
                Text('×' + this.badge.earnedCount.toString())
                  .fontSize(12)
                  .fontWeight(600)
                  .fontColor(this.tierColor())
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row({ space: 6 }) {
              Text(this.tierName())
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.tierColor())
                .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                .borderRadius(6)
                .backgroundColor(withHexAlpha(this.tierColor(), this.palette.isDark ? '24' : '14'))

              if (this.isCurrentTitle) {
                Text('当前头衔')
                  .fontSize(11)
                  .fontWeight(600)
                  .fontColor(this.palette.brandGold)
                  .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                  .borderRadius(6)
                  .backgroundColor(withHexAlpha(this.palette.brandGold, this.palette.isDark ? '26' : '16'))
              } else if (this.badge.allowTitle) {
                Text('可设头衔')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.activeChipText)
                  .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                  .borderRadius(6)
                  .backgroundColor(this.palette.activeChipBg)
              }

              if (this.badge.earnedCount > 1) {
                Text('已获得 ' + this.badge.earnedCount.toString() + ' 次')
                  .fontSize(11)
                  .fontColor(this.palette.inkTertiary)
              }
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 18, color: this.palette.inkSecondary })
          }
          .width(40)
          .height(40)
          .borderRadius(20)
          .onClick(() => {
            this.onDismiss();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(this.cleanDescription().length > 0 ? this.cleanDescription() : '暂无徽章说明')
          .fontSize(13.5)
          .lineHeight(20)
          .fontColor(this.cleanDescription().length > 0 ? this.palette.inkBody : this.palette.inkTertiary)
          .width('100%')
          .padding(12)
          .borderRadius(10)
          .backgroundColor(this.palette.subtleSurface)

        if (this.badge.grantedAtIso.length > 0) {
          Text(formatRelativeTime(this.badge.grantedAtIso) + ' 获得')
            .fontSize(12)
            .fontColor(this.palette.inkTertiary)
            .width('100%')
        }

        if (this.canSetAsTitle && this.badge.allowTitle && this.badge.userBadgeId > 0) {
          Button() {
            Row({ space: 6 }) {
              if (this.busy) {
                LoadingProgress()
                  .width(15)
                  .height(15)
                  .color(this.isCurrentTitle ? '#EF4444' : this.palette.publishBtnContent)
              }
              Text(this.busy ? '处理中…' : (this.isCurrentTitle ? '取消此头衔' : '设为头衔'))
                .fontSize(14)
                .fontWeight(600)
                .fontColor(this.isCurrentTitle ? '#EF4444' : this.palette.publishBtnContent)
            }
            .alignItems(VerticalAlign.Center)
          }
            .type(ButtonType.Capsule)
            .width('100%')
            .height(42)
            .backgroundColor(this.isCurrentTitle ? withHexAlpha('#EF4444', '16') : this.palette.publishBtnBg)
            .enabled(!this.busy)
            .onClick(() => {
              if (this.isCurrentTitle) {
                this.onClearTitle();
              } else {
                this.onSetTitle(this.badge);
              }
            })
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 520 })
      .padding({ left: 18, right: 18, top: 10, bottom: Math.max(22, this.bottomAvoidVp + 16) })
      .borderRadius({ topLeft: 24, topRight: 24 })
      .backgroundColor(this.palette.elevatedCardSurface)
      .border({ width: { top: 0.6 }, color: this.palette.hairline })
      .transition(this.sheetTransition())
    }
    .width('100%')
    .height('100%')
    .transition(this.scrimTransition())
  }
}
