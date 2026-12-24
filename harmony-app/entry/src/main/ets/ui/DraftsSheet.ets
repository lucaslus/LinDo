import { LinDoCopy } from '../core/copy/LinDoCopy';
import { CloudDraftItem, formatRelativeTime } from '../core/model/LinuxDoModels';
import { ApiResult, DiscourseClient } from '../core/network/DiscourseClient';
import { LocalDraftEntry } from '../core/storage/SessionStore';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import {
  BackNavigationBridge,
  HARMONY_LIST_CACHED_COUNT,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION
} from './layout/LayoutMetrics';
import { LinDoIcon } from '../components/LinDoIcon';
import { LinDoEmptyState, LinDoLoadFailure, LinDoLoadingIndicator } from './LinDoMascot';

/**
 * 1:1 复刻 Android `DraftsSheet`（草稿箱弹层：本地草稿 + 云端草稿 `/drafts.json`、类型标签徽章、收件人提示、单条删除确认、一键清空全部确认）。
 */
@Component
export struct DraftsSheet {
  @Prop drafts: LocalDraftEntry[] = [];
  @Prop isLoggedIn: boolean = false;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop topAvoidVp: number = 0;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  onOpenDraft: (draft: LocalDraftEntry) => void = () => {};
  onDeleteDraft: (draftKey: string) => void = () => {};
  onClearAllDrafts: () => void = () => {};
  onClose: () => void = () => {};
  onToast: (msg: string) => void = () => {};

  @State private pendingDeleteDraft: LocalDraftEntry | null = null;
  @State private pendingDeleteCloudDraft: CloudDraftItem | null = null;
  @State private showClearAllConfirm: boolean = false;
  @State private cloudDrafts: CloudDraftItem[] = [];
  @State private cloudLoading: boolean = false;
  @State private cloudError: string = '';
  @State private cloudDeletingKey: string = '';
  private backInterceptorId: number = 0;
  private disposed: boolean = false;
  private listScroller: ListScroller = new ListScroller();

  aboutToAppear(): void {
    this.disposed = false;
    this.backInterceptorId = BackNavigationBridge.register((): boolean => this.handleDraftsBackPress(), 10);
    if (this.isLoggedIn) {
      this.loadCloudDrafts();
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
    if (this.backInterceptorId > 0) {
      BackNavigationBridge.unregister(this.backInterceptorId);
      this.backInterceptorId = 0;
    }
  }

  private handleDraftsBackPress(): boolean {
    if (this.showClearAllConfirm) {
      this.showClearAllConfirm = false;
      return true;
    }
    if (this.pendingDeleteCloudDraft !== null) {
      this.pendingDeleteCloudDraft = null;
      return true;
    }
    if (this.pendingDeleteDraft !== null) {
      this.pendingDeleteDraft = null;
      return true;
    }
    return false;
  }

  private async loadCloudDrafts(): Promise<void> {
    if (!this.isLoggedIn || this.cloudLoading) {
      return;
    }
    this.cloudLoading = true;
    this.cloudError = '';
    const res: ApiResult<CloudDraftItem[]> = await DiscourseClient.fetchCloudDrafts();
    if (this.disposed) {
      return;
    }
    this.cloudLoading = false;
    if (res.ok && res.data !== null) {
      this.cloudDrafts = res.data;
    } else if (res.errorMessage.length > 0) {
      this.cloudError = res.errorMessage;
    }
  }

  private async confirmDeleteCloudDraft(item: CloudDraftItem): Promise<void> {
    this.cloudDeletingKey = item.draftKey;
    const res: ApiResult<boolean> = await DiscourseClient.deleteCloudDraft(item.draftKey, item.sequence);
    if (this.disposed) {
      return;
    }
    this.cloudDeletingKey = '';
    if (res.ok) {
      const next: CloudDraftItem[] = [];
      for (let i = 0; i < this.cloudDrafts.length; i++) {
        if (this.cloudDrafts[i].draftKey !== item.draftKey) {
          next.push(this.cloudDrafts[i]);
        }
      }
      this.cloudDrafts = next;
    } else {
      if (res.status === 409) {
        this.loadCloudDrafts();
      }
      const errMsg: string = res.errorMessage.length > 0 ? res.errorMessage : '删除云端草稿失败';
      if (this.cloudDrafts.length === 0) {
        this.cloudError = errMsg;
      }
      this.onToast(errMsg);
    }
  }

  private totalDraftCount(): number {
    return this.drafts.length + this.cloudDrafts.length;
  }

  private scrimTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut });
  }

  private dialogCardTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
        .animation({ duration: 180, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
        .animation({ duration: 140, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  private resolveKindLabel(draft: LocalDraftEntry): string {
    if (draft.action === 'new_topic' || draft.draftKey === 'new_topic') {
      return '新话题';
    }
    if (draft.action === 'new_pm' || draft.draftKey === 'new_pm' || draft.draftKey.startsWith('new_private_message')) {
      return '私信';
    }
    if (draft.action === 'edit' || draft.draftKey.startsWith('edit_post_')) {
      return '编辑';
    }
    return '回复';
  }

  private resolveCloudKindLabel(item: CloudDraftItem): string {
    const lowerAction: string = item.action.trim().toLowerCase();
    if (lowerAction === 'createtopic' || item.draftKey === 'new_topic') {
      return '新话题';
    }
    if (lowerAction === 'privatemessage' || item.draftKey.startsWith('new_private_message')) {
      return '私信';
    }
    if (lowerAction.startsWith('edit') || item.draftKey.startsWith('edit_post_') || item.editPostId > 0) {
      return '编辑';
    }
    return '回复';
  }

  private resolveDraftTitle(draft: LocalDraftEntry): string {
    const clean: string = draft.title.trim();
    if (clean.length > 0) {
      return clean;
    }
    if (draft.action === 'new_pm') {
      return '未命名私信草稿';
    }
    if (draft.action === 'reply') {
      return draft.topicId > 0 ? ('回复话题 #' + draft.topicId.toString()) : '回复草稿';
    }
    return '未命名话题草稿';
  }

  private resolveCloudDraftTitle(item: CloudDraftItem): string {
    const clean: string = item.title.trim();
    if (clean.length > 0) {
      return clean;
    }
    if (item.action === 'privateMessage' || item.draftKey.startsWith('new_private_message')) {
      return '未命名私信草稿';
    }
    if (item.topicId > 0) {
      return '回复话题 #' + item.topicId.toString();
    }
    return '未命名云端草稿';
  }

  private toLocalDraftEntry(item: CloudDraftItem): LocalDraftEntry {
    const entry: LocalDraftEntry = new LocalDraftEntry();
    entry.draftKey = item.draftKey;
    const lowerAction: string = item.action.trim().toLowerCase();
    if (lowerAction === 'createtopic' || item.draftKey === 'new_topic') {
      entry.action = 'new_topic';
    } else if (lowerAction === 'privatemessage' || item.draftKey.startsWith('new_private_message')) {
      entry.action = 'new_pm';
    } else if (lowerAction.startsWith('edit') || item.draftKey.startsWith('edit_post_') || item.editPostId > 0) {
      entry.action = 'edit';
    } else {
      entry.action = 'reply';
    }
    entry.title = item.title;
    entry.raw = item.raw;
    entry.categoryId = item.categoryId;
    entry.tags = item.tags.slice();
    entry.topicId = item.topicId;
    entry.editPostId = item.editPostId;
    entry.replyToPostNumber = item.replyToPostNumber;
    entry.recipients = item.recipients;
    const parsedMs: number = item.createdAtIso.length > 0 ? Date.parse(item.createdAtIso) : 0;
    entry.updatedAtMs = (!Number.isNaN(parsedMs) && parsedMs > 0) ? parsedMs : Date.now();
    return entry;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column() {
        Column() {
        Row({ space: 6 }) {
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'ArrowLeft', sizeVp: 20, color: this.palette.inkPrimary })
          }
          .width(42)
          .height(42)
          .onClick(() => {
            this.onClose();
          })

          Text(this.totalDraftCount() > 0 ? ('草稿箱 (' + this.totalDraftCount().toString() + ')') : '草稿箱')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
            .margin({ left: 2 })

          if (this.isLoggedIn) {
            Stack({ alignContent: Alignment.Center }) {
              if (this.cloudLoading) {
                LoadingProgress().width(16).height(16).color(this.palette.inkSecondary)
              } else {
                LinDoIcon({ name: 'Refresh', sizeVp: 17, color: this.palette.inkSecondary })
              }
            }
            .width(34)
            .height(34)
            .onClick(() => {
              this.loadCloudDrafts();
            })
          }

          if (this.drafts.length > 0) {
            Text('清空本地')
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.dangerText)
              .padding({ left: 8, right: 6, top: 8, bottom: 8 })
              .onClick(() => {
                this.showClearAllConfirm = true;
              })
          }
        }
        .width('100%')
        .height(52)
        .padding({ left: 6, right: 12 })
        .backgroundColor(this.palette.cardSurface)
        .border({ width: { bottom: 0.5 }, color: this.palette.hairline })
        .alignItems(VerticalAlign.Center)

        if (this.drafts.length === 0 && this.cloudDrafts.length === 0 && this.cloudLoading) {
          Column() {
            LinDoLoadingIndicator({
              label: LinDoCopy.LOADING,
              palette: this.palette,
              enableAnimations: this.enableAnimations
            })
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else if (this.drafts.length === 0 && this.cloudDrafts.length === 0 && !this.cloudLoading) {
          Column({ space: 10 }) {
            LinDoEmptyState({
              message: '暂无保存的草稿',
              actionLabel: this.cloudError.length > 0 ? '重试加载云端草稿' : '',
              palette: this.palette,
              enableAnimations: this.enableAnimations,
              onAction: () => {
                this.loadCloudDrafts();
              }
            })
            if (this.cloudError.length > 0) {
              Text(this.cloudError)
                .fontSize(12)
                .fontColor(this.palette.inkTertiary)
                .textAlign(TextAlign.Center)
                .padding({ left: 24, right: 24 })
            }
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else {
          List({ scroller: this.listScroller }) {
            if (this.drafts.length > 0) {
              if (this.isLoggedIn) {
                ListItem() {
                  Text('本地草稿 (' + this.drafts.length.toString() + ')')
                    .fontSize(12)
                    .fontWeight(600)
                    .fontColor(this.palette.inkTertiary)
                    .width('100%')
                    .padding({ left: 16, right: 16, top: 12, bottom: 4 })
                }
              }

              ForEach(this.drafts, (d: LocalDraftEntry, idx: number) => {
                ListItem() {
                  Column() {
                    Row({ space: 10 }) {
                      Column({ space: 3 }) {
                        Row({ space: 6 }) {
                          Text(this.resolveKindLabel(d))
                            .fontSize(11)
                            .fontWeight(600)
                            .fontColor(this.palette.activeChipText)
                            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                            .borderRadius(4)
                            .backgroundColor(this.palette.subtleSurface)
                          Text(this.resolveDraftTitle(d))
                            .fontSize(14.5)
                            .fontWeight(600)
                            .fontColor(this.palette.inkPrimary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .layoutWeight(1)
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Center)

                        if (d.recipients.trim().length > 0) {
                          Text('收件人：' + d.recipients.trim())
                            .fontSize(12)
                            .fontColor(this.palette.inkSecondary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }

                        if (d.raw.trim().length > 0) {
                          Text(d.raw.trim())
                            .fontSize(13)
                            .fontColor(this.palette.inkSecondary)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }

                        Text('更新于 ' + formatRelativeTime(new Date(d.updatedAtMs).toISOString()))
                          .fontSize(11.5)
                          .fontColor(this.palette.inkTertiary)
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      Stack({ alignContent: Alignment.Center }) {
                        LinDoIcon({ name: 'Trash', sizeVp: 18, color: this.palette.inkSecondary })
                      }
                      .width(36)
                      .height(36)
                      .onClick(() => {
                        this.pendingDeleteDraft = d;
                      })
                    }
                    .width('100%')
                    .padding({ left: 16, right: 12, top: 12, bottom: 12 })
                    .alignItems(VerticalAlign.Center)
                    .onClick(() => {
                      this.onOpenDraft(d);
                    })

                    if (idx < this.drafts.length - 1) {
                      Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 16, right: 16 })
                    }
                  }
                }
              }, (d: LocalDraftEntry, idx: number) => d.draftKey + '_' + d.updatedAtMs.toString() + '_' + (idx === this.drafts.length - 1 ? 'l' : 'm'))
            }

            if (this.isLoggedIn && (this.cloudLoading || this.cloudDrafts.length > 0 || this.cloudError.length > 0)) {
              ListItem() {
                Row({ space: 6 }) {
                  LinDoIcon({ name: 'Globe', sizeVp: 13, color: this.palette.inkTertiary })
                  Text('云端草稿' + (this.cloudDrafts.length > 0 ? (' (' + this.cloudDrafts.length.toString() + ')') : ''))
                    .fontSize(12)
                    .fontWeight(600)
                    .fontColor(this.palette.inkTertiary)
                    .layoutWeight(1)
                  if (this.cloudLoading) {
                    LoadingProgress().width(14).height(14).color(this.palette.inkTertiary)
                  }
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: this.drafts.length > 0 ? 16 : 12, bottom: 6 })
                .alignItems(VerticalAlign.Center)
              }

              if (this.cloudError.length > 0 && this.cloudDrafts.length === 0) {
                ListItem() {
                  LinDoLoadFailure({
                    message: this.cloudError,
                    palette: this.palette,
                    onRetry: () => {
                      this.loadCloudDrafts();
                    }
                  })
                }
              }

              ForEach(this.cloudDrafts, (cd: CloudDraftItem, cIdx: number) => {
                ListItem() {
                  Column() {
                    Row({ space: 10 }) {
                      Column({ space: 3 }) {
                        Row({ space: 6 }) {
                          Text('云端')
                            .fontSize(10.5)
                            .fontWeight(600)
                            .fontColor(this.palette.brandGold)
                            .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                            .borderRadius(4)
                            .backgroundColor(withHexAlpha(this.palette.brandGold, '1C'))
                          Text(this.resolveCloudKindLabel(cd))
                            .fontSize(11)
                            .fontWeight(600)
                            .fontColor(this.palette.activeChipText)
                            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                            .borderRadius(4)
                            .backgroundColor(this.palette.subtleSurface)
                          Text(this.resolveCloudDraftTitle(cd))
                            .fontSize(14.5)
                            .fontWeight(600)
                            .fontColor(this.palette.inkPrimary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .layoutWeight(1)
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Center)

                        if (cd.recipients.trim().length > 0) {
                          Text('收件人：' + cd.recipients.trim())
                            .fontSize(12)
                            .fontColor(this.palette.inkSecondary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }

                        if (cd.raw.trim().length > 0) {
                          Text(cd.raw.trim())
                            .fontSize(13)
                            .fontColor(this.palette.inkSecondary)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }

                        if (cd.createdAtIso.length > 0) {
                          Text('云端保存于 ' + formatRelativeTime(cd.createdAtIso))
                            .fontSize(11.5)
                            .fontColor(this.palette.inkTertiary)
                        }
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      Stack({ alignContent: Alignment.Center }) {
                        if (this.cloudDeletingKey === cd.draftKey) {
                          LoadingProgress().width(16).height(16).color(this.palette.inkSecondary)
                        } else {
                          LinDoIcon({ name: 'Trash', sizeVp: 18, color: this.palette.inkSecondary })
                        }
                      }
                      .width(36)
                      .height(36)
                      .onClick(() => {
                        if (this.cloudDeletingKey.length === 0) {
                          this.pendingDeleteCloudDraft = cd;
                        }
                      })
                    }
                    .width('100%')
                    .padding({ left: 16, right: 12, top: 12, bottom: 12 })
                    .alignItems(VerticalAlign.Center)
                    .onClick(() => {
                      this.onOpenDraft(this.toLocalDraftEntry(cd));
                    })

                    if (cIdx < this.cloudDrafts.length - 1) {
                      Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 16, right: 16 })
                    }
                  }
                }
              }, (cd: CloudDraftItem, cIdx: number) => 'cloud_' + cd.draftKey + '_' + cd.sequence.toString() + '_' + (cIdx === this.cloudDrafts.length - 1 ? 'l' : 'm'))
            }

            ListItem() {
              Column().height(20 + this.bottomAvoidVp)
            }
          }
          .layoutWeight(1)
          .width('100%')
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .cachedCount(HARMONY_LIST_CACHED_COUNT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
        }
        .width('100%')
        .constraintSize({ maxWidth: 768 })
        .height('100%')
      }
      .width('100%')
      .height('100%')
      .alignItems(HorizontalAlign.Center)
      .padding({ top: this.topAvoidVp })
      .backgroundColor(this.palette.cardSurface)

      // 单条本地草稿删除确认弹窗
      if (this.pendingDeleteDraft !== null) {
        Stack({ alignContent: Alignment.Center }) {
          Column().width('100%').height('100%').backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.pendingDeleteDraft = null;
            })

          Column({ space: 12 }) {
            Text('删除这条草稿？')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .width('100%')
            Text('删除后无法恢复，将同时从本地草稿箱中移除。')
              .fontSize(13.5)
              .lineHeight(19)
              .fontColor(this.palette.inkSecondary)
              .width('100%')

            Row({ space: 10 }) {
              Button(LinDoCopy.CANCEL)
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.subtleSurface)
                .fontColor(this.palette.inkPrimary)
                .fontSize(13.5)
                .onClick(() => {
                  this.pendingDeleteDraft = null;
                })
              Button('删除')
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.dangerBg)
                .fontColor(this.palette.dangerText)
                .fontSize(13.5)
                .fontWeight(600)
                .onClick(() => {
                  const targetKey: string = (this.pendingDeleteDraft as LocalDraftEntry).draftKey;
                  this.pendingDeleteDraft = null;
                  this.onDeleteDraft(targetKey);
                })
            }
            .width('100%')
          }
          .width('84%')
          .constraintSize({ maxWidth: 360 })
          .padding(18)
          .borderRadius(20)
          .backgroundColor(this.palette.elevatedCardSurface)
          .transition(this.dialogCardTransition())
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimTransition())
      }

      // 单条云端草稿删除确认弹窗
      if (this.pendingDeleteCloudDraft !== null) {
        Stack({ alignContent: Alignment.Center }) {
          Column().width('100%').height('100%').backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.pendingDeleteCloudDraft = null;
            })

          Column({ space: 12 }) {
            Text('删除这条云端草稿？')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .width('100%')
            Text('将同步删除服务器上的该条草稿记录，删除后无法恢复。')
              .fontSize(13.5)
              .lineHeight(19)
              .fontColor(this.palette.inkSecondary)
              .width('100%')

            Row({ space: 10 }) {
              Button(LinDoCopy.CANCEL)
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.subtleSurface)
                .fontColor(this.palette.inkPrimary)
                .fontSize(13.5)
                .onClick(() => {
                  this.pendingDeleteCloudDraft = null;
                })
              Button('删除')
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.dangerBg)
                .fontColor(this.palette.dangerText)
                .fontSize(13.5)
                .fontWeight(600)
                .onClick(() => {
                  const target: CloudDraftItem = this.pendingDeleteCloudDraft as CloudDraftItem;
                  this.pendingDeleteCloudDraft = null;
                  this.confirmDeleteCloudDraft(target);
                })
            }
            .width('100%')
          }
          .width('84%')
          .constraintSize({ maxWidth: 360 })
          .padding(18)
          .borderRadius(20)
          .backgroundColor(this.palette.elevatedCardSurface)
          .transition(this.dialogCardTransition())
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimTransition())
      }

      // 清空全部本地草稿确认弹窗
      if (this.showClearAllConfirm) {
        Stack({ alignContent: Alignment.Center }) {
          Column().width('100%').height('100%').backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.showClearAllConfirm = false;
            })

          Column({ space: 12 }) {
            Text('清空全部 ' + this.drafts.length.toString() + ' 条本地草稿？')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .width('100%')
            Text('将永久移除当前账号下的所有本地草稿，此操作不可撤销。')
              .fontSize(13.5)
              .lineHeight(19)
              .fontColor(this.palette.inkSecondary)
              .width('100%')

            Row({ space: 10 }) {
              Button(LinDoCopy.CANCEL)
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.subtleSurface)
                .fontColor(this.palette.inkPrimary)
                .fontSize(13.5)
                .onClick(() => {
                  this.showClearAllConfirm = false;
                })
              Button('清空全部')
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.dangerBg)
                .fontColor(this.palette.dangerText)
                .fontSize(13.5)
                .fontWeight(600)
                .onClick(() => {
                  this.showClearAllConfirm = false;
                  this.onClearAllDrafts();
                })
            }
            .width('100%')
          }
          .width('84%')
          .constraintSize({ maxWidth: 360 })
          .padding(18)
          .borderRadius(20)
          .backgroundColor(this.palette.elevatedCardSurface)
          .transition(this.dialogCardTransition())
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimTransition())
      }
    }
    .width('100%')
    .height('100%')
  }
}
