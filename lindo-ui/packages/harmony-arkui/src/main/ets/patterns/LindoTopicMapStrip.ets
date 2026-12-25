// Lindo UI HarmonyOS NEXT — L5 Pattern: LindoTopicMapStrip (LD-TOPIC-MAP, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoMetricItem, LindoMetricStrip } from '../layout/LindoPageChrome';
import { LindoAvatar, LindoAvatarSizes } from '../primitives/LindoAvatar';

export interface LindoTopicParticipant {
  readonly username: string;
  readonly displayName?: string;
  readonly avatarSrc?: string;
  readonly postCount?: number;
}

export interface LindoTopicPopularLink {
  readonly url: string;
  readonly title: string;
  readonly domain?: string;
  readonly clicks?: number;
}

/**
 * LD-TOPIC-MAP: Compact data-driven topic overview strip (`radius.md`, `px-14 py-10`):
 * - Row 1: Inline tabular metrics + right-aligned pill `"热门链接 (N)"` toggle (`accent` Link + `activeChipFg`).
 * - Row 2: Compact wrapping `radius.pill` `24vp` avatar + tabular count pills (`cardSurface` + `0.5` hairline).
 * - Expanded links separated by `0.5` hairline divider.
 */
@Component
export struct LindoTopicMapStrip {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop metrics: LindoMetricItem[] = [];
  @Prop participants: LindoTopicParticipant[] = [];
  @Prop links: LindoTopicPopularLink[] = [];
  @Prop isControlledLinksExpanded: boolean = false;
  @Prop linksExpanded: boolean = false;
  @Prop defaultLinksExpanded: boolean = false;
  @Prop testId: string = '';
  onSelectParticipant?: (username: string) => void = undefined;
  onOpenLink?: (url: string) => void = undefined;
  onLinksExpandedChange?: (next: boolean) => void = undefined;

  @State private internalLinksExpanded: boolean = false;

  aboutToAppear(): void {
    this.internalLinksExpanded = this.defaultLinksExpanded;
  }

  private isLinksExpanded(): boolean {
    return this.isControlledLinksExpanded ? this.linksExpanded : this.internalLinksExpanded;
  }

  private toggleLinks(): void {
    const next: boolean = !this.isLinksExpanded();
    if (!this.isControlledLinksExpanded) {
      if (this.theme.reduceMotion) {
        this.internalLinksExpanded = next;
      } else {
        try {
          this.getUIContext().animateTo({ duration: LindoMetrics.MOTION_FAST_MS, curve: Curve.EaseOut }, () => {
            this.internalLinksExpanded = next;
          });
        } catch (_err) {
          this.internalLinksExpanded = next;
        }
      }
    }
    if (this.onLinksExpandedChange !== undefined) {
      this.onLinksExpandedChange(next);
    }
  }

  private participantLabel(p: LindoTopicParticipant): string {
    const name: string = (p.displayName !== undefined && p.displayName.trim().length > 0)
      ? p.displayName.trim()
      : p.username;
    if (p.postCount !== undefined && p.postCount > 0) {
      return `${name}，${Math.floor(p.postCount)} 条回复`;
    }
    return name;
  }

  private hasContent(): boolean {
    return this.metrics.length > 0 || this.participants.length > 0 || this.links.length > 0;
  }

  build() {
    if (this.hasContent()) {
      Column({ space: 8 }) {
        // Row 1: Inline tabular metrics + right-aligned pill 热门链接 toggle
        if (this.metrics.length > 0 || this.links.length > 0) {
          Row({ space: 8 }) {
            if (this.metrics.length > 0) {
              Row() {
                LindoMetricStrip({
                  items: this.metrics,
                  layout: 'inline'
                })
              }
              .layoutWeight(1)
            } else {
              Row().layoutWeight(1)
            }

            if (this.links.length > 0) {
              Row() {
                Row({ space: 4 }) {
                  LindoIcon({
                    name: 'Link',
                    sizeVp: 12.5,
                    color: this.theme.palette.accent
                  })
                  Text(`热门链接 (${this.links.length})`)
                    .fontColor(this.theme.palette.activeChipFg)
                    .fontSize(lindoMetaFp(11.5, this.theme))
                    .fontWeight(FontWeight.Medium)
                    .maxLines(1)
                  LindoIcon({
                    name: this.isLinksExpanded() ? 'ChevronUp' : 'ChevronDown',
                    sizeVp: 12,
                    color: this.theme.palette.surface.inkTertiary
                  })
                }
                .alignItems(VerticalAlign.Center)
                .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                .borderRadius(this.theme.palette.isLightweight ? 0 : lindoRadiusVp('pill', this.theme))
                .backgroundColor(this.theme.palette.surface.cardSurface)
                .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
              }
              .constraintSize({
                minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
                minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
              })
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityText(`热门链接 ${this.links.length} 条，${this.isLinksExpanded() ? '点击收起' : '点击展开'}`)
              .onClick(() => {
                this.toggleLinks();
              })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }

        // Row 2: Compact wrapping pill avatar+count pills (24vp avatars)
        if (this.participants.length > 0) {
          Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
            ForEach(this.participants, (p: LindoTopicParticipant) => {
              Row() {
                Row({ space: 5 }) {
                  LindoAvatar({
                    name: p.displayName !== undefined && p.displayName.length > 0 ? p.displayName : p.username,
                    username: p.username,
                    imageSrc: p.avatarSrc ?? '',
                    sizeVp: LindoAvatarSizes.XS,
                    useDefaultsAutoRules: false,
                    autoSiteRules: false
                  })
                  if (p.postCount !== undefined && p.postCount > 0) {
                    Text(`${Math.floor(p.postCount)}`)
                      .fontColor(this.theme.palette.surface.inkSecondary)
                      .fontSize(lindoMetaFp(11.5, this.theme))
                      .fontWeight(FontWeight.Medium)
                      .maxLines(1)
                  }
                }
                .alignItems(VerticalAlign.Center)
                .padding({ left: 3, right: p.postCount !== undefined && p.postCount > 0 ? 8 : 3, top: 2.5, bottom: 2.5 })
                .borderRadius(this.theme.palette.isLightweight ? 0 : lindoRadiusVp('pill', this.theme))
                .backgroundColor(this.theme.palette.surface.cardSurface)
                .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
              }
              .constraintSize(
                this.onSelectParticipant !== undefined
                  ? { minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET, minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET }
                  : undefined
              )
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .margin({ right: 6, bottom: 4 })
              .accessibilityRole(
                this.onSelectParticipant !== undefined
                  ? AccessibilityRoleType.BUTTON
                  : AccessibilityRoleType.LIST_ITEM
              )
              .accessibilityText(this.participantLabel(p))
              .onClick(() => {
                if (this.onSelectParticipant !== undefined) {
                  this.onSelectParticipant(p.username);
                }
              })
            }, (p: LindoTopicParticipant, idx: number) => `${idx}_${p.username}`)
          }
          .width('100%')
        }

        // Expanded popular links below hairline divider
        if (this.links.length > 0 && this.isLinksExpanded()) {
          Column({ space: 6 }) {
            LindoDivider({ soft: true })

            ForEach(this.links, (link: LindoTopicPopularLink, idx: number) => {
              Row({ space: 8 }) {
                LindoIcon({
                  name: 'ExternalLink',
                  sizeVp: 13,
                  color: this.theme.palette.surface.inkTertiary
                })

                Column({ space: link.domain !== undefined && link.domain.length > 0 ? 1 : 0 }) {
                  Text(link.title.trim().length > 0 ? link.title.trim() : link.url)
                    .fontColor(this.theme.palette.surface.inkPrimary)
                    .fontSize(lindoReadingFp(13, this.theme))
                    .fontWeight(FontWeight.Medium)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (link.domain !== undefined && link.domain.trim().length > 0) {
                    Text(link.domain.trim())
                      .fontColor(this.theme.palette.surface.inkTertiary)
                      .fontSize(lindoMetaFp(11.5, this.theme))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (link.clicks !== undefined && link.clicks > 0) {
                  Row() {
                    Text(`${Math.floor(link.clicks)}`)
                      .fontColor(this.theme.palette.surface.inkSecondary)
                      .fontSize(lindoMetaFp(11.5, this.theme))
                      .maxLines(1)
                  }
                  .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                  .borderRadius(this.theme.palette.isLightweight ? 0 : lindoRadiusVp('pill', this.theme))
                  .backgroundColor(this.theme.palette.surface.subtleSurface)
                }
              }
              .width('100%')
              .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
              .alignItems(VerticalAlign.Center)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .borderRadius(lindoRadiusVp('xs', this.theme))
              .backgroundColor(this.theme.palette.surface.cardSurface)
              .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
              .accessibilityRole(
                this.onOpenLink !== undefined ? AccessibilityRoleType.BUTTON : AccessibilityRoleType.LIST_ITEM
              )
              .accessibilityText(link.title.trim().length > 0 ? link.title.trim() : link.url)
              .onClick(() => {
                if (this.onOpenLink !== undefined) {
                  this.onOpenLink(link.url);
                }
              })
            }, (link: LindoTopicPopularLink, idx: number) => `${idx}_${link.url}`)
          }
          .width('100%')
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 14, right: 14, top: 10, bottom: 10 })
      .borderRadius(this.theme.palette.isLightweight ? 0 : lindoRadiusVp('md', this.theme))
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}
