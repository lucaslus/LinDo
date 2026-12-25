import { LinDoCopy } from '../core/copy/LinDoCopy';
import { CloudDraftItem, formatRelativeTime } from '../core/model/LinuxDoModels';
import { ApiResult, DiscourseClient } from '../core/network/DiscourseClient';
import { LocalDraftEntry, SessionStore } from '../core/storage/SessionStore';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette } from '../core/theme/LinDoPalette';
import {
  BackNavigationBridge,
  HARMONY_LIST_CACHED_COUNT,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION
} from './layout/LayoutMetrics';
import { LinDoIcon } from '../components/LinDoIcon';
import { LinDoEmptyState, LinDoLoadingIndicator } from './LinDoMascot';

class UnifiedDraftRow {
  canonicalKey: string = '';
  local: LocalDraftEntry | null = null;
  cloud: CloudDraftItem | null = null;
  kindLabel: string = '回复';
  title: string = '';
  recipients: string = '';
  raw: string = '';
  updatedTimeIso: string = '';
  sortTimestampMs: number = 0;
}

/**
 * 统一草稿箱弹层（自动合并去重、隐藏本地/云端技术术语，支持单条与一键清空）。
 */
@Component
export struct DraftsSheet {
  @Prop drafts: LocalDraftEntry[] = [];
  @Prop owner: string = '';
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

  @State private pendingDeleteRow: UnifiedDraftRow | null = null;
  @State private showClearAllConfirm: boolean = false;
  @State private cloudDrafts: CloudDraftItem[] = [];
  @State private cloudLoading: boolean = false;
  @State private cloudError: string = '';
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
    if (this.pendingDeleteRow !== null) {
      this.pendingDeleteRow = null;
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

  private canonicalDraftKey(rawKey: string): string {
    const clean: string = rawKey.trim();
    return clean === 'new_pm' ? 'new_private_message' : clean;
  }

  private buildUnifiedRows(): UnifiedDraftRow[] {
    const map: Map<string, UnifiedDraftRow> = new Map<string, UnifiedDraftRow>();
    const order: string[] = [];

    for (let i = 0; i < this.drafts.length; i++) {
      const ld: LocalDraftEntry = this.drafts[i];
      const ck: string = this.canonicalDraftKey(ld.draftKey);
      const row: UnifiedDraftRow = new UnifiedDraftRow();
      row.canonicalKey = ck;
      row.local = ld;
      row.kindLabel = this.resolveKindLabel(ld);
      row.title = this.resolveDraftTitle(ld);
      row.recipients = ld.recipients.trim();
      row.raw = ld.raw.trim();
      row.sortTimestampMs = ld.updatedAtMs > 0 ? ld.updatedAtMs : 0;
      row.updatedTimeIso = ld.updatedAtMs > 0 ? new Date(ld.updatedAtMs).toISOString() : '';
      map.set(ck, row);
      order.push(ck);
    }

    for (let i = 0; i < this.cloudDrafts.length; i++) {
      const cd: CloudDraftItem = this.cloudDrafts[i];
      if (SessionStore.isCloudDraftSuppressedByDiscard(this.owner, cd.draftKey, cd.sequence, cd.replyToPostNumber)) {
        continue;
      }
      const ck: string = this.canonicalDraftKey(cd.draftKey);
      const existing: UnifiedDraftRow | undefined = map.get(ck);
      if (existing !== undefined) {
        existing.cloud = cd;
      } else {
        const row: UnifiedDraftRow = new UnifiedDraftRow();
        row.canonicalKey = ck;
        row.cloud = cd;
        row.kindLabel = this.resolveCloudKindLabel(cd);
        row.title = this.resolveCloudDraftTitle(cd);
        row.recipients = cd.recipients.trim();
        row.raw = cd.raw.trim();
        const parsedMs: number = cd.createdAtIso.length > 0 ? Date.parse(cd.createdAtIso) : 0;
        row.sortTimestampMs = (!Number.isNaN(parsedMs) && parsedMs > 0) ? parsedMs : 0;
        row.updatedTimeIso = cd.createdAtIso;
        map.set(ck, row);
        order.push(ck);
      }
    }

    const out: UnifiedDraftRow[] = [];
    for (let i = 0; i < order.length; i++) {
      const row: UnifiedDraftRow | undefined = map.get(order[i]);
      if (row !== undefined) {
        out.push(row);
      }
    }
    out.sort((a: UnifiedDraftRow, b: UnifiedDraftRow) => b.sortTimestampMs - a.sortTimestampMs);
    return out;
  }

  private confirmDeleteRow(row: UnifiedDraftRow): void {
    const cloudItem: CloudDraftItem | null = row.cloud;
    const localItem: LocalDraftEntry | null = row.local;
    if (cloudItem !== null) {
      const token: number = SessionStore.markCloudDraftDiscarded(
        this.owner,
        cloudItem.draftKey,
        cloudItem.sequence,
        cloudItem.replyToPostNumber
      );
      const next: CloudDraftItem[] = [];
      for (let i = 0; i < this.cloudDrafts.length; i++) {
        if (this.cloudDrafts[i].draftKey !== cloudItem.draftKey) {
          next.push(this.cloudDrafts[i]);
        }
      }
      this.cloudDrafts = next;
      const ownerSnap: string = this.owner;
      DiscourseClient.deleteCloudDraft(cloudItem.draftKey, cloudItem.sequence, true).then((res: ApiResult<boolean>) => {
        if (res.ok) {
          SessionStore.clearCloudDraftDiscarded(ownerSnap, cloudItem.draftKey, token);
        }
      }).catch(() => {});
    }
    if (localItem !== null) {
      this.onDeleteDraft(localItem.draftKey);
    }
  }

  private confirmClearAllUnified(): void {
    const cloudSnap: CloudDraftItem[] = this.cloudDrafts.slice();
    const ownerSnap: string = this.owner;
    this.cloudDrafts = [];
    for (let i = 0; i < cloudSnap.length; i++) {
      const cd: CloudDraftItem = cloudSnap[i];
      const token: number = SessionStore.markCloudDraftDiscarded(ownerSnap, cd.draftKey, cd.sequence, cd.replyToPostNumber);
      DiscourseClient.deleteCloudDraft(cd.draftKey, cd.sequence, true).then((res: ApiResult<boolean>) => {
        if (res.ok) {
          SessionStore.clearCloudDraftDiscarded(ownerSnap, cd.draftKey, token);
        }
      }).catch(() => {});
    }
    this.onClearAllDrafts();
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
    return '未命名话题草稿';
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

            Text(this.buildUnifiedRows().length > 0 ? ('草稿箱 (' + this.buildUnifiedRows().length.toString() + ')') : '草稿箱')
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

            if (this.buildUnifiedRows().length > 0) {
              Text('清空全部')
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

          if (this.buildUnifiedRows().length === 0 && this.cloudLoading) {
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
          } else if (this.buildUnifiedRows().length === 0 && !this.cloudLoading) {
            Column({ space: 10 }) {
              LinDoEmptyState({
                message: '暂无草稿',
                actionLabel: this.cloudError.length > 0 ? '重试' : '',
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
              ForEach(this.buildUnifiedRows(), (row: UnifiedDraftRow, idx: number) => {
                ListItem() {
                  Column() {
                    Row({ space: 10 }) {
                      Column({ space: 3 }) {
                        Row({ space: 6 }) {
                          Text(row.kindLabel)
                            .fontSize(11)
                            .fontWeight(600)
                            .fontColor(this.palette.activeChipText)
                            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                            .borderRadius(4)
                            .backgroundColor(this.palette.subtleSurface)
                          Text(row.title)
                            .fontSize(14.5)
                            .fontWeight(600)
                            .fontColor(this.palette.inkPrimary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .layoutWeight(1)
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Center)

                        if (row.recipients.length > 0) {
                          Text('收件人：' + row.recipients)
                            .fontSize(12)
                            .fontColor(this.palette.inkSecondary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }

                        if (row.raw.length > 0) {
                          Text(row.raw)
                            .fontSize(13)
                            .fontColor(this.palette.inkSecondary)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }

                        if (row.updatedTimeIso.length > 0) {
                          Text('更新于 ' + formatRelativeTime(row.updatedTimeIso))
                            .fontSize(11.5)
                            .fontColor(this.palette.inkTertiary)
                        }
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      Stack({ alignContent: Alignment.Center }) {
                        LinDoIcon({ name: 'Trash', sizeVp: 18, color: this.palette.inkSecondary })
                      }
                      .width(36)
                      .height(36)
                      .onClick(() => {
                        this.pendingDeleteRow = row;
                      })
                    }
                    .width('100%')
                    .padding({ left: 16, right: 12, top: 12, bottom: 12 })
                    .alignItems(VerticalAlign.Center)
                    .onClick(() => {
                      if (row.local !== null) {
                        this.onOpenDraft(row.local);
                      } else if (row.cloud !== null) {
                        this.onOpenDraft(this.toLocalDraftEntry(row.cloud));
                      }
                    })

                    if (idx < this.buildUnifiedRows().length - 1) {
                      Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 16, right: 16 })
                    }
                  }
                }
              }, (row: UnifiedDraftRow, idx: number) => row.canonicalKey + '_' + row.sortTimestampMs.toString() + '_' + idx.toString())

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

      if (this.pendingDeleteRow !== null) {
        Stack({ alignContent: Alignment.Center }) {
          Column().width('100%').height('100%').backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.pendingDeleteRow = null;
            })

          Column({ space: 12 }) {
            Text('删除这条草稿？')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .width('100%')
            Text('删除后无法恢复。')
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
                  this.pendingDeleteRow = null;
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
                  const target: UnifiedDraftRow = this.pendingDeleteRow as UnifiedDraftRow;
                  this.pendingDeleteRow = null;
                  this.confirmDeleteRow(target);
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

      if (this.showClearAllConfirm) {
        Stack({ alignContent: Alignment.Center }) {
          Column().width('100%').height('100%').backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.showClearAllConfirm = false;
            })

          Column({ space: 12 }) {
            Text('清空全部 ' + this.buildUnifiedRows().length.toString() + ' 条草稿？')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .width('100%')
            Text('清空后所有未发布草稿均不可恢复。')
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
                  this.confirmClearAllUnified();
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
