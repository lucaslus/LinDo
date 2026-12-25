// Lindo UI HarmonyOS NEXT — L5 Pattern: LindoUserIdentityLockup (LD-USER-LOCKUP / LD-222, 1:1 parity with Android Compose)
import { pasteboard } from '@kit.BasicServicesKit';
import { LindoMetrics } from '../tokens/LindoTokens';
import { normalizeLindoUserHandle } from '../foundations/LindoExtensibility';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import {
  LindoAvatar,
  LindoAvatarFlair
} from '../primitives/LindoAvatar';
import { LindoBadge } from '../primitives/LindoBadge';
import { LindoUserTitleTag } from '../primitives/LindoCommunityPrimitives';

@Builder
function emptyLockupSlot(): void {
}

export type LindoUserLockupVariant = 'hero' | 'compact' | 'inline';

/**
 * LD-USER-LOCKUP: Unified user identity lockup (hero / compact / inline).
 * Direct fix for LD-222: `@username` sits inside a wrapping Flex row with full priority so
 * `Lv.N` trust level and `titleTag` wrap cleanly onto the next line instead of truncating the handle.
 */
@Component
export struct LindoUserIdentityLockup {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop displayName: string = '';
  @Prop username: string = '';
  @Prop avatarSrc: string = '';
  @Prop primaryGroupName: string = '';
  /** Trust level (>= 0 renders `Lv.N` badge; < 0 omitted). */
  @Prop trustLevel: number = -1;
  @Prop titleTag: string = '';
  @Prop merchantGroupTitle: boolean = false;
  @Prop variant: LindoUserLockupVariant = 'compact';
  @Prop copyableHandle: boolean = false;
  @Prop hasAvatarSlot: boolean = false;
  @Prop hasActions: boolean = false;
  @Prop testId: string = '';
  avatarFlair?: LindoAvatarFlair = undefined;
  @BuilderParam avatarSlot: () => void = emptyLockupSlot;
  @BuilderParam actions: () => void = emptyLockupSlot;
  onCopyHandle?: (handle: string) => void = undefined;
  onTap?: () => void = undefined;

  @State private copied: boolean = false;
  private copyTimerId: number = -1;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
  }

  aboutToDisappear(): void {
    this.disposed = true;
    if (this.copyTimerId >= 0) {
      clearTimeout(this.copyTimerId);
      this.copyTimerId = -1;
    }
  }

  private resolvedAvatarSize(): number {
    if (this.variant === 'hero') {
      return 56;
    }
    if (this.variant === 'inline') {
      return 28;
    }
    return 44;
  }

  private resolvedHandle(): string {
    return normalizeLindoUserHandle(this.username);
  }

  private resolvedDisplayName(): string {
    const dn: string = this.displayName.trim();
    if (dn.length > 0) {
      return dn;
    }
    const handle: string = this.resolvedHandle();
    return handle.length > 1 ? handle.slice(1) : '';
  }

  private hasMetaLine(): boolean {
    return this.resolvedHandle().length > 0 || this.trustLevel >= 0 || this.titleTag.trim().length > 0;
  }

  private hasInnerInteractiveChildren(): boolean {
    return (this.copyableHandle && this.resolvedHandle().length > 0) || this.hasActions;
  }

  private async triggerCopyHandle(): Promise<void> {
    const handle: string = this.resolvedHandle();
    if (handle.length === 0) {
      return;
    }
    let ok: boolean = false;
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, handle);
      const sysBoard: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
      await sysBoard.setData(data);
      ok = true;
    } catch (_err) {
      ok = false;
    }
    if (this.disposed || !ok) {
      return;
    }
    this.copied = true;
    if (this.copyTimerId >= 0) {
      clearTimeout(this.copyTimerId);
    }
    this.copyTimerId = setTimeout(() => {
      if (!this.disposed) {
        this.copied = false;
      }
      this.copyTimerId = -1;
    }, 1600);
    if (this.onCopyHandle !== undefined) {
      this.onCopyHandle(handle);
    }
  }

  @Builder
  private avatarVisual(): void {
    if (this.hasAvatarSlot) {
      this.avatarSlot();
    } else {
      LindoAvatar({
        name: this.resolvedDisplayName(),
        username: this.username,
        primaryGroupName: this.primaryGroupName,
        imageSrc: this.avatarSrc,
        flair: this.avatarFlair,
        sizeVp: this.resolvedAvatarSize()
      })
    }
  }

  @Builder
  private handleMetaRow(): void {
    if (this.hasMetaLine()) {
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
        if (this.resolvedHandle().length > 0) {
          if (this.copyableHandle) {
            Row({ space: 4 }) {
              Text(this.resolvedHandle())
                .fontColor(this.theme.palette.surface.inkSecondary)
                .fontSize(lindoMetaFp(this.variant === 'hero' ? 13 : 12, this.theme))
                .wordBreak(WordBreak.BREAK_ALL)
              LindoIcon({
                name: this.copied ? 'Check' : 'Copy',
                sizeVp: 12,
                color: this.copied ? this.theme.palette.semantic.success : this.theme.palette.surface.inkTertiary
              })
            }
            .constraintSize({
              minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
              minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
            })
            .alignItems(VerticalAlign.Center)
            .padding({ left: 2, right: 6 })
            .margin({ right: 6 })
            .borderRadius(lindoRadiusVp('xs', this.theme))
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityText(this.copied ? `已复制 ${this.resolvedHandle()}` : `复制用户名 ${this.resolvedHandle()}`)
            .onClick(() => {
              this.triggerCopyHandle();
            })
          } else {
            Text(this.resolvedHandle())
              .fontColor(this.theme.palette.surface.inkSecondary)
              .fontSize(lindoMetaFp(this.variant === 'hero' ? 13 : 12, this.theme))
              .wordBreak(WordBreak.BREAK_ALL)
              .margin({ right: 6, top: 2, bottom: 2 })
          }
        }

        if (this.trustLevel >= 0) {
          Row() {
            LindoBadge({ kind: 'trust_level', level: this.trustLevel })
          }
          .margin({ right: 6, top: 2, bottom: 2 })
        }

        if (this.titleTag.trim().length > 0) {
          Row() {
            LindoUserTitleTag({
              title: this.titleTag,
              merchantGroupTitle: this.merchantGroupTitle
            })
          }
          .margin({ right: 6, top: 2, bottom: 2 })
        }
      }
      .width('100%')
    }
  }

  @Builder
  private identityTextColumn(): void {
    Column({ space: this.variant === 'hero' ? 4 : 2 }) {
      if (this.resolvedDisplayName().length > 0) {
        if (this.onTap !== undefined && this.hasInnerInteractiveChildren()) {
          // Non-overlapping sibling tap target for profile navigation when copyableHandle/actions exist
          Row() {
            Text(this.resolvedDisplayName())
              .fontColor(this.theme.palette.surface.inkPrimary)
              .fontSize(lindoReadingFp(this.variant === 'hero' ? 19 : (this.variant === 'inline' ? 14 : 15.5), this.theme))
              .fontWeight(this.variant === 'hero' ? FontWeight.Bold : FontWeight.Medium)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
          .alignItems(VerticalAlign.Center)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(this.resolvedDisplayName())
          .onClick(() => {
            if (this.onTap !== undefined) {
              this.onTap();
            }
          })
        } else {
          Text(this.resolvedDisplayName())
            .fontColor(this.theme.palette.surface.inkPrimary)
            .fontSize(lindoReadingFp(this.variant === 'hero' ? 19 : (this.variant === 'inline' ? 14 : 15.5), this.theme))
            .fontWeight(this.variant === 'hero' ? FontWeight.Bold : FontWeight.Medium)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }

      this.handleMetaRow();
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    if (this.variant === 'hero') {
      Column({ space: 10 }) {
        if (this.onTap !== undefined && !this.hasInnerInteractiveChildren()) {
          Row({ space: 14 }) {
            this.avatarVisual();
            this.identityTextColumn();
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(`${this.resolvedDisplayName()} ${this.resolvedHandle()}`.trim())
          .onClick(() => {
            if (this.onTap !== undefined) {
              this.onTap();
            }
          })
        } else {
          Row({ space: 14 }) {
            if (this.onTap !== undefined) {
              Row() {
                this.avatarVisual();
              }
              .constraintSize({
                minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
                minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
              })
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityText(`查看 ${this.resolvedDisplayName()}`)
              .onClick(() => {
                if (this.onTap !== undefined) {
                  this.onTap();
                }
              })
            } else {
              this.avatarVisual();
            }
            this.identityTextColumn();
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }

        if (this.hasActions) {
          Row({ space: 8 }) {
            this.actions();
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else if (this.onTap !== undefined && !this.hasInnerInteractiveChildren()) {
      Row({ space: this.variant === 'inline' ? 8 : 12 }) {
        this.avatarVisual();
        this.identityTextColumn();
      }
      .width('100%')
      .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
      .alignItems(VerticalAlign.Center)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText(`${this.resolvedDisplayName()} ${this.resolvedHandle()}`.trim())
      .onClick(() => {
        if (this.onTap !== undefined) {
          this.onTap();
        }
      })
      .id(this.testId.length > 0 ? this.testId : undefined)
    } else {
      Row({ space: this.variant === 'inline' ? 8 : 12 }) {
        if (this.onTap !== undefined) {
          Row() {
            this.avatarVisual();
          }
          .constraintSize({
            minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
            minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
          })
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(`查看 ${this.resolvedDisplayName()}`)
          .onClick(() => {
            if (this.onTap !== undefined) {
              this.onTap();
            }
          })
        } else {
          this.avatarVisual();
        }
        this.identityTextColumn();
        if (this.hasActions) {
          Row({ space: 6 }) {
            this.actions();
          }
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
      .alignItems(VerticalAlign.Center)
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}
