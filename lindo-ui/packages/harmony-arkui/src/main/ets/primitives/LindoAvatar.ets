// Lindo UI HarmonyOS NEXT — L1 Primitives: LindoAvatar (1:1 parity with Android Compose SmartAvatar)
import { LindoMetrics } from '../tokens/LindoTokens';
import {
  isLindoSquareAvatarUser,
  LindoAvatarGlowKind,
  resolveLindoAvatarGlow,
  resolveLindoAvatarGlowColor
} from '../foundations/LindoExtensibility';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoRadiusVp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';

export type LindoAvatarShape = 'auto' | 'circle' | 'rounded' | 'square';
export type LindoAvatarRing = 'none' | 'accent' | 'subtle';
export type LindoAvatarGlowOverride = 'auto' | 'none' | 'blue' | 'gold';

export interface LindoAvatarFlair {
  readonly iconName: string;
  readonly bgColor?: string;
  readonly fgColor?: string;
  readonly label?: string;
}

export class LindoAvatarSizes {
  static readonly XS: number = 20;
  static readonly SM: number = 28;
  static readonly MD: number = 36;
  static readonly LG: number = 48;
  static readonly XL: number = 64;
}

/**
 * LD-AVATAR: Canonical SmartAvatar (1:1 parity with Android Compose `LindoAvatar`):
 * - Graceful initial fallback when `imageSrc` is omitted or fails to load
 * - Automatic LINUX DO site rules (`@neo` 12% square + `#00AEFF` ice-blue aura; `g-merchant` `#F5BF03` gold aura)
 * - Lightweight mode collapses cleanly to crisp square and disables aura & flair
 */
@Component
export struct LindoAvatar {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop name: string = '?';
  @Prop username: string = '';
  @Prop primaryGroupName: string = '';
  @Prop imageSrc: string = '';
  @Prop autoSiteRules: boolean = true;
  @Prop useDefaultsAutoRules: boolean = true;
  @Prop sizeVp: number = LindoAvatarSizes.MD;
  @Prop shape: LindoAvatarShape = 'auto';
  @Prop glow: LindoAvatarGlowOverride = 'auto';
  @Prop ring: LindoAvatarRing = 'none';
  @Prop statusEmoji: string = '';
  @Prop online: boolean = false;
  flair?: LindoAvatarFlair = undefined;
  onAction?: () => void = undefined;

  @State private imageFailed: boolean = false;

  private effectiveAutoRules(): boolean {
    return this.useDefaultsAutoRules ? this.theme.defaults.avatarAutoSiteRules : this.autoSiteRules;
  }

  private resolveHandle(): string {
    return this.username.length > 0 ? this.username : this.name;
  }

  private resolveIsSquare(): boolean {
    if (this.shape !== 'auto') {
      return this.shape === 'square';
    }
    return this.effectiveAutoRules() && isLindoSquareAvatarUser(this.resolveHandle());
  }

  private resolveGlowKind(): LindoAvatarGlowKind {
    if (this.theme.palette.isLightweight) {
      return 'none';
    }
    if (this.glow !== 'auto') {
      return this.glow;
    }
    if (!this.effectiveAutoRules()) {
      return 'none';
    }
    return resolveLindoAvatarGlow(this.resolveHandle(), this.primaryGroupName);
  }

  private resolveRadiusVp(): number {
    if (this.theme.palette.isLightweight) {
      return 0;
    }
    if (this.shape === 'rounded') {
      return 6;
    }
    if (this.resolveIsSquare()) {
      return Math.round(this.sizeVp * 0.12);
    }
    return Math.round(this.sizeVp / 2);
  }

  private resolveInitial(): string {
    const trimmed: string = this.name.trim();
    if (trimmed.length === 0) {
      return '?';
    }
    return trimmed.slice(0, 1).toUpperCase();
  }

  private resolveFlairSizeVp(): number {
    if (this.sizeVp >= 60) {
      return 24;
    }
    if (this.sizeVp >= 48) {
      return 20;
    }
    if (this.sizeVp >= 36) {
      return 17;
    }
    return 14;
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      // Main clipped avatar surface
      Stack({ alignContent: Alignment.Center }) {
        if (this.imageSrc.length > 0 && !this.imageFailed) {
          Image(this.imageSrc)
            .width(this.sizeVp)
            .height(this.sizeVp)
            .objectFit(ImageFit.Cover)
            .onError(() => {
              this.imageFailed = true;
            })
        } else {
          Text(this.resolveInitial())
            .fontColor(this.theme.palette.surface.inkSecondary)
            .fontSize(Math.max(10, Math.round(this.sizeVp * 0.42)))
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
        }
      }
      .width(this.sizeVp)
      .height(this.sizeVp)
      .clip(true)
      .borderRadius(this.resolveRadiusVp())
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({
        width: this.ring === 'accent'
          ? 1.5
          : (this.resolveGlowKind() !== 'none' || this.ring === 'subtle' ? 1 : LindoMetrics.HAIRLINE),
        color: this.ring === 'accent'
          ? this.theme.palette.accent
          : (this.resolveGlowKind() !== 'none'
            ? lindoWithAlpha(resolveLindoAvatarGlowColor(this.resolveGlowKind()), 0.6)
            : this.theme.palette.surface.hairline)
      })
      .shadow(
        this.resolveGlowKind() !== 'none'
          ? {
            radius: Math.max(4, Math.min(12, Math.round(this.sizeVp * 0.22))),
            color: lindoWithAlpha(resolveLindoAvatarGlowColor(this.resolveGlowKind()), 0.52),
            offsetX: 0,
            offsetY: 0
          }
          : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 }
      )

      // Optional bottom-end Flair / Status Emoji / Online Dot
      if (!this.theme.palette.isLightweight && this.flair !== undefined && this.sizeVp >= 28) {
        Row() {
          if (this.flair.iconName.length > 0) {
            LindoIcon({
              name: this.flair.iconName,
              sizeVp: Math.round(this.resolveFlairSizeVp() * 0.62),
              color: this.flair.fgColor ?? this.theme.palette.surface.inkPrimary
            })
          }
        }
        .width(this.resolveFlairSizeVp())
        .height(this.resolveFlairSizeVp())
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(lindoRadiusVp('pill', this.theme))
        .backgroundColor(this.flair.bgColor ?? this.theme.palette.surface.elevatedSurface)
        .border({ width: 1, color: this.theme.palette.surface.canvas })
        .offset({ x: 2, y: 2 })
      } else if (this.statusEmoji.length > 0 && this.sizeVp >= 24) {
        Text(this.statusEmoji)
          .fontSize(Math.max(10, Math.round(this.sizeVp * 0.32)))
          .offset({ x: 2, y: 2 })
      } else if (this.online) {
        Row()
          .width(Math.max(7, Math.round(this.sizeVp * 0.24)))
          .height(Math.max(7, Math.round(this.sizeVp * 0.24)))
          .borderRadius(lindoRadiusVp('pill', this.theme))
          .backgroundColor(this.theme.palette.semantic.success)
          .border({ width: 1.5, color: this.theme.palette.surface.canvas })
      }
    }
    .width(this.sizeVp)
    .height(this.sizeVp)
    .accessibilityText(this.name)
    .onClick(() => {
      if (this.onAction !== undefined) {
        this.onAction();
      }
    })
  }
}
