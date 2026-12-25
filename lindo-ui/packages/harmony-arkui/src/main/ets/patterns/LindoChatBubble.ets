// Lindo UI HarmonyOS NEXT — L5 Pattern: LindoChatBubble (LD-CHAT-BUBBLE, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import {
  LindoChatMessageStatus,
  LindoChatReplyPreview
} from '../foundations/LindoExtensibility';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';
import { LindoAvatar, LindoAvatarSizes } from '../primitives/LindoAvatar';
import { LindoIconButton } from '../primitives/LindoButton';
import { LindoSpinner } from '../primitives/LindoFeedbackPrimitives';

export { LindoChatMessageStatus, LindoChatReplyPreview };

@Builder
function emptyChatBubbleSlot(): void {
}

/**
 * LD-CHAT-BUBBLE: Chat message bubble with consecutive grouping, centered hairline date separator,
 * subtle tail corner, clickable quote block, delivery status/retry, and >= 48vp left-swipe reply gesture.
 */
@Component
export struct LindoChatBubble {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop isOwn: boolean = false;
  @Prop senderName: string = '';
  @Prop senderAvatar: string = '';
  @Prop timestamp: string = '';
  @Prop groupedWithPrevious: boolean = false;
  @Prop dateSeparator: string = '';
  @Prop status: LindoChatMessageStatus = 'sent';
  @Prop hasAvatarSlot: boolean = false;
  @Prop hasActions: boolean = false;
  @Prop testId: string = '';
  replyPreview?: LindoChatReplyPreview = undefined;
  @BuilderParam avatarSlot: () => void = emptyChatBubbleSlot;
  @BuilderParam actions: () => void = emptyChatBubbleSlot;
  @BuilderParam content: () => void = emptyChatBubbleSlot;
  onRetry?: () => void = undefined;
  onReply?: () => void = undefined;

  @State private swipePullX: number = 0;

  private bubbleBg(): string {
    const p = this.theme.palette;
    if (this.isOwn) {
      return p.isLightweight ? p.surface.tonalPill : lindoWithAlpha(p.accent, 0.14);
    }
    return p.surface.subtleSurface;
  }

  private bubbleRadius(): BorderRadiuses {
    if (this.theme.palette.isLightweight) {
      return { topLeft: 0, topRight: 0, bottomLeft: 0, bottomRight: 0 };
    }
    return {
      topLeft: this.isOwn ? 13 : 4,
      topRight: this.isOwn ? 4 : 13,
      bottomLeft: 13,
      bottomRight: 13
    };
  }

  build() {
    Column({ space: 6 }) {
      if (this.dateSeparator.length > 0) {
        Row({ space: 10 }) {
          Row() {
            LindoDivider({ soft: true })
          }
          .layoutWeight(1)

          Text(this.dateSeparator)
            .fontColor(this.theme.palette.surface.inkTertiary)
            .fontSize(lindoMetaFp(11.5, this.theme))
            .maxLines(1)

          Row() {
            LindoDivider({ soft: true })
          }
          .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ top: 8, bottom: 4 })
      }

      Stack({ alignContent: Alignment.End }) {
        if (this.onReply !== undefined && this.swipePullX < -16) {
          Row() {
            LindoIcon({
              name: 'Reply',
              sizeVp: 16,
              color: this.swipePullX <= -48 ? this.theme.palette.accent : this.theme.palette.surface.inkTertiary
            })
          }
          .padding({ right: 10 })
        }

        Row({ space: 8 }) {
          if (!this.isOwn) {
            if (!this.groupedWithPrevious) {
              if (this.hasAvatarSlot) {
                this.avatarSlot();
              } else {
                LindoAvatar({
                  name: this.senderName.length > 0 ? this.senderName : '?',
                  imageSrc: this.senderAvatar,
                  sizeVp: LindoAvatarSizes.SM,
                  useDefaultsAutoRules: false,
                  autoSiteRules: false
                })
              }
            } else {
              Row().width(LindoAvatarSizes.SM).height(1)
            }
          }

          Column({ space: 4 }) {
            if (!this.isOwn && !this.groupedWithPrevious && this.senderName.length > 0) {
              Text(this.senderName)
                .fontColor(this.theme.palette.surface.inkSecondary)
                .fontSize(lindoMetaFp(12, this.theme))
                .fontWeight(FontWeight.Medium)
                .maxLines(1)
            }

            Row({ space: 6 }) {
              if (this.isOwn && this.status === 'sending') {
                LindoSpinner({ sizeVp: 13, color: this.theme.palette.surface.inkTertiary })
              } else if (this.isOwn && this.status === 'failed') {
                if (this.onRetry !== undefined) {
                  LindoIconButton({
                    iconName: 'AlertTriangle',
                    label: '发送失败，点击重试',
                    tone: 'danger',
                    buttonSize: 'sm',
                    onAction: this.onRetry
                  })
                } else {
                  LindoIcon({ name: 'AlertTriangle', sizeVp: 15, color: this.theme.palette.semantic.danger })
                }
              }

              Column({ space: 6 }) {
                if (this.replyPreview !== undefined) {
                  Row({ space: 6 }) {
                    Row()
                      .width(2)
                      .height(28)
                      .borderRadius(lindoRadiusVp('pill', this.theme))
                      .backgroundColor(this.theme.palette.accent)
                    Column({ space: 1 }) {
                      Text(this.replyPreview.authorName)
                        .fontColor(this.theme.palette.surface.inkPrimary)
                        .fontSize(lindoMetaFp(11.5, this.theme))
                        .fontWeight(FontWeight.Medium)
                        .maxLines(1)
                      Text(this.replyPreview.excerpt)
                        .fontColor(this.theme.palette.surface.inkSecondary)
                        .fontSize(lindoMetaFp(11.5, this.theme))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .alignItems(HorizontalAlign.Start)
                  }
                  .constraintSize({
                    minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
                    minHeight: this.replyPreview.onJump !== undefined ? LindoMetrics.MOBILE_MIN_HIT_TARGET : 0
                  })
                  .alignItems(VerticalAlign.Center)
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(lindoRadiusVp('xs', this.theme))
                  .backgroundColor(lindoWithAlpha(this.theme.palette.surface.canvas, 0.45))
                  .accessibilityRole(
                    this.replyPreview.onJump !== undefined
                      ? AccessibilityRoleType.BUTTON
                      : AccessibilityRoleType.TEXT
                  )
                  .accessibilityText(`引用 ${this.replyPreview.authorName}：${this.replyPreview.excerpt}`)
                  .onClick(() => {
                    if (this.replyPreview !== undefined && this.replyPreview.onJump !== undefined) {
                      this.replyPreview.onJump();
                    }
                  })
                }

                this.content();

                if (this.timestamp.length > 0) {
                  Row() {
                    Text(this.timestamp)
                      .fontColor(this.theme.palette.surface.inkTertiary)
                      .fontSize(lindoMetaFp(10.5, this.theme))
                      .maxLines(1)
                  }
                  .width('100%')
                  .justifyContent(FlexAlign.End)
                }
              }
              .alignItems(HorizontalAlign.Start)
              .padding({ left: 12, right: 12, top: 8, bottom: 7 })
              .borderRadius(this.bubbleRadius())
              .backgroundColor(this.bubbleBg())
              .border({
                width: this.status === 'failed' ? LindoMetrics.HAIRLINE : 0,
                color: this.status === 'failed'
                  ? this.theme.palette.semantic.dangerBorder
                  : Color.Transparent
              })
              .constraintSize({ maxWidth: '82%' })

              if (!this.isOwn && this.status === 'failed' && this.onRetry !== undefined) {
                LindoIconButton({
                  iconName: 'AlertTriangle',
                  label: '重试',
                  tone: 'danger',
                  buttonSize: 'sm',
                  onAction: this.onRetry
                })
              }
            }
            .alignItems(VerticalAlign.Center)

            if (this.onReply !== undefined || this.hasActions) {
              Row({ space: 6 }) {
                if (this.onReply !== undefined) {
                  LindoIconButton({
                    iconName: 'Reply',
                    label: '回复此消息',
                    buttonSize: 'sm',
                    onAction: this.onReply
                  })
                }
                if (this.hasActions) {
                  this.actions();
                }
              }
              .alignItems(VerticalAlign.Center)
            }
          }
          .alignItems(this.isOwn ? HorizontalAlign.End : HorizontalAlign.Start)
        }
        .width('100%')
        .justifyContent(this.isOwn ? FlexAlign.End : FlexAlign.Start)
        .alignItems(VerticalAlign.Top)
        .translate({ x: this.swipePullX, y: 0 })
        .animation(this.theme.reduceMotion ? undefined : { duration: 120, curve: Curve.EaseOut })
      }
      .width('100%')
      .gesture(
        PanGesture({ direction: PanDirection.Horizontal, distance: 12 })
          .onActionUpdate((event: GestureEvent) => {
            if (this.onReply === undefined) {
              this.swipePullX = 0;
              return;
            }
            this.swipePullX = event.offsetX < 0 ? Math.max(-56, Math.round(event.offsetX)) : 0;
          })
          .onActionEnd(() => {
            const triggered: boolean = this.onReply !== undefined && this.swipePullX <= -48;
            this.swipePullX = 0;
            if (triggered && this.onReply !== undefined) {
              this.onReply();
            }
          })
          .onActionCancel(() => {
            this.swipePullX = 0;
          })
      )
    }
    .width('100%')
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
