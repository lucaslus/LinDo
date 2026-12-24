import { PollModel, PollOptionModel, ReactionUserEntry } from '../core/model/LinuxDoModels';
import { ApiResult, DiscourseClient } from '../core/network/DiscourseClient';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import {
  APP_STORAGE_MEDIA_RECOVERY_EPOCH,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION
} from '../ui/layout/LayoutMetrics';
import { LinDoWaveDots } from '../ui/LinDoMascot';
import { LinDoIcon } from './LinDoIcon';
import { SmartAvatar } from './SmartAvatar';

/**
 * 1:1 对齐 Android `NativePostPoll`：
 * - 单选 / 多选（遵循 min..max 选择范围）、查看/隐藏结果切换、动画进度条与票数百分比；
 * - 点击选项票数可展开查看公开投票成员（`DiscourseClient.fetchPollVoters` + `SmartAvatar` 胶囊）；
 * - 完整覆盖未登录引导、已关闭、未发布预览、已投票更新/撤回与提交态反馈。
 */
@Component
export struct PollCardView {
  @Prop postId: number = 0;
  @Prop @Watch('onPollPropChanged') poll: PollModel = new PollModel();
  @Prop pollTitle: string = '';
  @Prop pollMin: number = 1;
  @Prop pollMax: number = 1;
  @Prop pollClosed: boolean = false;
  @Prop isLoggedIn: boolean = true;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop fontScale: number = 1.0;
  @Prop enableAnimations: boolean = true;
  onRequireLogin: () => void = () => {};
  onInspectUser: (username: string) => void = () => {};
  onChallengeRequired: () => void = () => {};
  onPollUpdated: (updated: PollModel) => void = () => {};
  onToast: (msg: string) => void = () => {};

  @State private localPoll: PollModel = new PollModel();
  @State private selectedIds: string[] = [];
  @State private snapshotSelectedIds: string[] = [];
  @State private submitting: boolean = false;
  @State private retracting: boolean = false;
  @State private showResultsManually: boolean = false;
  @State private expandedVotersOptionId: string = '';
  @State private loadingVotersOptionId: string = '';
  @State private votersCache: Map<string, ReactionUserEntry[]> = new Map<string, ReactionUserEntry[]>();
  @State private votersVersion: number = 0;
  @State private errorMessage: string = '';
  @StorageProp(APP_STORAGE_MEDIA_RECOVERY_EPOCH) @Watch('onRecoveryEpochChanged') private recoveryEpoch: number = 0;
  private lastPollDigest: string = '';
  private lastPollIdentity: string = '';
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.syncFromProp(true);
  }

  aboutToDisappear(): void {
    this.disposed = true;
  }

  private onPollPropChanged(): void {
    this.syncFromProp(false);
  }

  private onRecoveryEpochChanged(): void {
    if (!this.disposed && this.errorMessage.length > 0 && !this.submitting && !this.retracting) {
      this.errorMessage = '';
    }
  }

  private buildPollDigest(): string {
    let optParts: string = '';
    for (let i = 0; i < this.poll.options.length; i++) {
      optParts += this.poll.options[i].id + ':' + this.poll.options[i].votes.toString() + ',';
    }
    return this.postId.toString() + '|' + this.poll.name + '|' + this.poll.status + '|' +
      this.poll.voters.toString() + '|' + this.poll.myVotes.join(',') + '|' + optParts;
  }

  private syncFromProp(force: boolean): void {
    const identity: string = this.postId.toString() + '|' + this.poll.name;
    const digest: string = this.buildPollDigest();
    if (!force && digest === this.lastPollDigest) {
      return;
    }
    const identityChanged: boolean = force || identity !== this.lastPollIdentity;
    this.lastPollIdentity = identity;
    this.lastPollDigest = digest;
    this.localPoll = this.poll;
    this.selectedIds = this.poll.myVotes.slice();
    this.snapshotSelectedIds = this.poll.myVotes.slice();
    if (identityChanged) {
      this.showResultsManually = false;
      this.expandedVotersOptionId = '';
      this.loadingVotersOptionId = '';
      this.votersCache = new Map<string, ReactionUserEntry[]>();
      this.votersVersion += 1;
      this.errorMessage = '';
    }
  }

  private isMultiple(): boolean {
    return this.localPoll.pollType === 'multiple';
  }

  private isClosed(): boolean {
    return this.pollClosed || this.localPoll.status === 'closed';
  }

  private isBusy(): boolean {
    return this.submitting || this.retracting;
  }

  private hasSubmitted(): boolean {
    return this.snapshotSelectedIds.length > 0;
  }

  private effectiveMin(): number {
    if (!this.isMultiple()) {
      return 1;
    }
    return Math.max(1, this.pollMin);
  }

  private effectiveMax(): number {
    if (!this.isMultiple()) {
      return 1;
    }
    const optCount: number = Math.max(1, this.localPoll.options.length);
    if (this.pollMax > 0) {
      return Math.max(this.effectiveMin(), Math.min(optCount, this.pollMax));
    }
    return optCount;
  }

  private selectionMatchesRange(): boolean {
    const n: number = this.selectedIds.length;
    return n >= this.effectiveMin() && n <= this.effectiveMax();
  }

  private selectionChangedFromSnapshot(): boolean {
    if (this.selectedIds.length !== this.snapshotSelectedIds.length) {
      return true;
    }
    for (let i = 0; i < this.selectedIds.length; i++) {
      if (!this.snapshotSelectedIds.includes(this.selectedIds[i])) {
        return true;
      }
    }
    return false;
  }

  private hasAnyVoteCounts(): boolean {
    if (this.localPoll.voters > 0) {
      return true;
    }
    for (let i = 0; i < this.localPoll.options.length; i++) {
      if (this.localPoll.options[i].votes > 0) {
        return true;
      }
    }
    return this.localPoll.resultsMode === 'always' && this.localPoll.options.length > 0;
  }

  private shouldShowResultBars(): boolean {
    return this.hasSubmitted() || this.isClosed() || this.showResultsManually;
  }

  private totalVotesSum(): number {
    let sum: number = 0;
    for (let i = 0; i < this.localPoll.options.length; i++) {
      sum += Math.max(0, this.localPoll.options[i].votes);
    }
    return sum > 0 ? sum : Math.max(0, this.localPoll.voters);
  }

  private optionPercent(votes: number): number {
    const total: number = this.totalVotesSum();
    if (total <= 0) {
      return 0;
    }
    return Math.max(0, Math.min(100, Math.round((votes * 100) / total)));
  }

  private isOptionSelected(id: string): boolean {
    return this.selectedIds.includes(id);
  }

  private votersTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: -4 }))
      .animation({ duration: 160, curve: Curve.EaseOut });
  }

  private resolvedTitle(): string {
    const trimmed: string = this.pollTitle.trim();
    if (trimmed.length > 0) {
      return trimmed;
    }
    return this.isMultiple() ? '多选投票' : '投票';
  }

  private toggleOption(optionId: string): void {
    if (this.postId <= 0 || this.isClosed() || this.isBusy()) {
      return;
    }
    this.errorMessage = '';
    if (this.isOptionSelected(optionId)) {
      const next: string[] = [];
      for (let i = 0; i < this.selectedIds.length; i++) {
        if (this.selectedIds[i] !== optionId) {
          next.push(this.selectedIds[i]);
        }
      }
      this.selectedIds = next;
      return;
    }
    if (!this.isMultiple()) {
      this.selectedIds = [optionId];
      return;
    }
    if (this.selectedIds.length < this.effectiveMax()) {
      this.selectedIds = this.selectedIds.concat([optionId]);
    }
  }

  private async submitVote(): Promise<void> {
    if (this.postId <= 0 || this.isBusy()) {
      return;
    }
    if (!this.isLoggedIn) {
      this.onRequireLogin();
      return;
    }
    if (!this.selectionMatchesRange()) {
      return;
    }
    const wasSubmitted: boolean = this.hasSubmitted();
    this.submitting = true;
    this.errorMessage = '';
    const res: ApiResult<PollModel> = await DiscourseClient.votePoll(this.postId, this.localPoll.name, this.selectedIds);
    if (this.disposed) {
      return;
    }
    this.submitting = false;
    if (res.ok && res.data !== null) {
      this.localPoll = res.data;
      this.selectedIds = res.data.myVotes.slice();
      this.snapshotSelectedIds = res.data.myVotes.slice();
      this.votersCache = new Map<string, ReactionUserEntry[]>();
      this.votersVersion += 1;
      this.onPollUpdated(res.data);
      this.onToast(wasSubmitted ? '投票已更新' : '投票已提交');
    } else if (res.challengeRequired) {
      this.onChallengeRequired();
    } else {
      this.errorMessage = res.errorMessage.length > 0
        ? res.errorMessage
        : (wasSubmitted ? '更新投票失败，请重试' : '提交投票失败，请重试');
    }
  }

  private async withdrawVote(): Promise<void> {
    if (this.postId <= 0 || this.isBusy()) {
      return;
    }
    if (!this.isLoggedIn) {
      this.onRequireLogin();
      return;
    }
    this.retracting = true;
    this.errorMessage = '';
    const res: ApiResult<PollModel> = await DiscourseClient.removePollVote(this.postId, this.localPoll.name);
    if (this.disposed) {
      return;
    }
    this.retracting = false;
    if (res.ok && res.data !== null) {
      this.localPoll = res.data;
      this.selectedIds = [];
      this.snapshotSelectedIds = [];
      this.votersCache = new Map<string, ReactionUserEntry[]>();
      this.votersVersion += 1;
      this.onPollUpdated(res.data);
      this.onToast('已撤回投票');
    } else if (res.challengeRequired) {
      this.onChallengeRequired();
    } else {
      this.errorMessage = res.errorMessage.length > 0 ? res.errorMessage : '撤回投票失败，请重试';
    }
  }

  private async toggleOptionVoters(optionId: string, votes: number): Promise<void> {
    if (votes <= 0 || this.postId <= 0) {
      return;
    }
    if (this.expandedVotersOptionId === optionId) {
      this.expandedVotersOptionId = '';
      return;
    }
    this.expandedVotersOptionId = optionId;
    if (this.votersCache.has(optionId)) {
      return;
    }
    this.loadingVotersOptionId = optionId;
    const res: ApiResult<ReactionUserEntry[]> = await DiscourseClient.fetchPollVoters(this.postId, this.localPoll.name, optionId, 1);
    if (this.disposed) {
      return;
    }
    if (this.loadingVotersOptionId === optionId) {
      this.loadingVotersOptionId = '';
    }
    const copy: Map<string, ReactionUserEntry[]> = new Map<string, ReactionUserEntry[]>(this.votersCache);
    copy.set(optionId, res.ok && res.data !== null ? res.data : []);
    this.votersCache = copy;
    this.votersVersion += 1;
  }

  private optionVoters(optionId: string): ReactionUserEntry[] {
    return this.votersCache.get(optionId) ?? [];
  }

  private optionVotersPreview(optionId: string): ReactionUserEntry[] {
    return this.optionVoters(optionId).slice(0, 12);
  }

  build() {
    Column({ space: 6 }) {
      // 标题行 + 查看/隐藏结果开关
      Row({ space: 8 }) {
        Text(this.resolvedTitle())
          .fontSize(14 * this.fontScale)
          .fontWeight(600)
          .fontColor(this.palette.inkPrimary)
          .layoutWeight(1)

        if (this.hasAnyVoteCounts() && !this.hasSubmitted() && !this.isClosed()) {
          Text(this.showResultsManually ? '隐藏结果' : '查看结果')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.activeChipText)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(6)
            .onClick(() => {
              this.showResultsManually = !this.showResultsManually;
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 选项列表
      ForEach(this.localPoll.options, (opt: PollOptionModel) => {
        Column({ space: 2 }) {
          Row({ space: 10 }) {
            // 18vp 单选/多选指示器
            Stack({ alignContent: Alignment.Center }) {
              if (this.isOptionSelected(opt.id)) {
                if (this.isMultiple()) {
                  LinDoIcon({ name: 'Check', sizeVp: 12, color: '#FFFFFF' })
                } else {
                  Column()
                    .width(8.5)
                    .height(8.5)
                    .borderRadius(4.25)
                    .backgroundColor(this.palette.brandGold)
                }
              }
            }
            .width(18)
            .height(18)
            .borderRadius(this.isMultiple() ? 4 : 9)
            .border({
              width: this.isOptionSelected(opt.id) ? 1.5 : 1,
              color: this.isOptionSelected(opt.id) ? this.palette.brandGold : this.palette.inkTertiary
            })
            .backgroundColor(this.isOptionSelected(opt.id) && this.isMultiple() ? this.palette.brandGold : Color.Transparent)

            Text(opt.text)
              .fontSize(14 * this.fontScale)
              .fontColor(this.palette.inkPrimary)
              .lineHeight(20 * this.fontScale)
              .layoutWeight(1)

            if (this.shouldShowResultBars()) {
              Text(this.optionPercent(opt.votes).toString() + '% (' + opt.votes.toString() + ' 票)')
                .fontSize(12)
                .fontWeight(this.isOptionSelected(opt.id) ? 600 : FontWeight.Normal)
                .fontColor(opt.votes > 0 && this.postId > 0 ? this.palette.activeChipText : this.palette.inkSecondary)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(6)
                .onClick(() => {
                  this.toggleOptionVoters(opt.id, opt.votes);
                })
            }
          }
          .width('100%')
          .constraintSize({ minHeight: 44 })
          .padding({ left: 6, right: 6, top: 7, bottom: 7 })
          .borderRadius(8)
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.toggleOption(opt.id);
          })

          // 结果进度条（左缩进 34vp，高度 6vp）
          if (this.shouldShowResultBars()) {
            Stack({ alignContent: Alignment.Start }) {
              Column()
                .width('100%')
                .height(6)
                .borderRadius(999)
                .backgroundColor(this.palette.subtleSurface)
              Column()
                .width(this.optionPercent(opt.votes).toString() + '%')
                .height(6)
                .borderRadius(999)
                .backgroundColor(
                  this.isOptionSelected(opt.id)
                    ? this.palette.brandGold
                    : withHexAlpha(this.palette.activeChipText, 'B8')
                )
                .animation({ duration: this.enableAnimations ? 260 : 0, curve: Curve.EaseOut })
            }
            .width('100%')
            .padding({ left: 34, right: 6, bottom: 4 })
          }

          // 公开投票成员横向滚动条
          if (this.expandedVotersOptionId === opt.id) {
            Scroll() {
              Row({ space: 6 }) {
                if (this.loadingVotersOptionId === opt.id) {
                  LinDoWaveDots({
                    colorHex: this.palette.inkTertiary,
                    dotSizeVp: 3,
                    enableAnimations: this.enableAnimations
                  })
                  Text('加载投票成员…')
                    .fontSize(11.5)
                    .fontColor(this.palette.inkTertiary)
                } else if (this.optionVoters(opt.id).length === 0) {
                  Text('该投票未公开投票成员')
                    .fontSize(11.5)
                    .fontColor(this.palette.inkTertiary)
                } else {
                  ForEach(this.optionVotersPreview(opt.id), (voter: ReactionUserEntry) => {
                    Row({ space: 4 }) {
                      SmartAvatar({
                        username: voter.username,
                        avatarTemplate: voter.avatarTemplate,
                        sizeVp: 15,
                        palette: this.palette
                      })
                      Text('@' + voter.username)
                        .fontSize(11.2)
                        .fontColor(this.palette.inkSecondary)
                    }
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .borderRadius(999)
                    .backgroundColor(this.palette.subtleSurface)
                    .alignItems(VerticalAlign.Center)
                    .onClick(() => {
                      this.onInspectUser(voter.username);
                    })
                  }, (voter: ReactionUserEntry) => opt.id + '_v_' + voter.username + '_' + this.votersVersion.toString())

                  if (this.optionVoters(opt.id).length > 12) {
                    Text('等 ' + this.optionVoters(opt.id).length.toString() + ' 人')
                      .fontSize(11.2)
                      .fontColor(this.palette.inkTertiary)
                  }
                }
              }
              .alignItems(VerticalAlign.Center)
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .friction(HARMONY_LIST_FRICTION)
            .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
            .width('100%')
            .padding({ left: 34, right: 6, bottom: 6 })
            .transition(this.votersTransition())
          }
        }
        .width('100%')
      }, (opt: PollOptionModel) =>
        opt.id + '_' + opt.votes.toString() + '_' + (this.isOptionSelected(opt.id) ? '1' : '0') + '_' +
          (this.shouldShowResultBars() ? 'r' : 'h') + '_' + this.expandedVotersOptionId + '_' +
          this.loadingVotersOptionId + '_' + this.votersVersion.toString())

      // 底部操作区（严格对齐 Android NativePostPoll）
      if (this.isClosed()) {
        Text(
          this.localPoll.voters > 0
            ? '投票已关闭 · 共 ' + this.localPoll.voters.toString() + ' 人参与'
            : '投票已关闭'
        )
          .fontSize(12)
          .fontColor(this.palette.inkSecondary)
          .padding({ left: 6, top: 2 })
      } else if (this.postId <= 0) {
        Text('发布后即可参与投票')
          .fontSize(12)
          .fontColor(this.palette.inkSecondary)
          .padding({ left: 6, top: 2 })
      } else if (!this.isLoggedIn) {
        Text('登录后投票')
          .fontSize(12.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.brandGold)
          .padding({ left: 6, right: 10, top: 6, bottom: 6 })
          .onClick(() => {
            if (!this.isBusy()) {
              this.onRequireLogin();
            }
          })
      } else if (this.hasSubmitted()) {
        Row({ space: 6 }) {
          Text(
            this.localPoll.voters > 0
              ? '投票已提交 · 共 ' + this.localPoll.voters.toString() + ' 人参与'
              : '投票已提交'
          )
            .fontSize(13)
            .fontColor(this.palette.inkSecondary)
            .layoutWeight(1)

          if (this.selectionChangedFromSnapshot()) {
            Text(this.submitting ? '更新中…' : '更新投票')
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(!this.isBusy() && this.selectionMatchesRange() || this.submitting
                ? this.palette.brandGold
                : this.palette.inkTertiary)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .onClick(() => {
                if (!this.isBusy() && this.selectionMatchesRange()) {
                  this.submitVote();
                }
              })
          }

          Text(this.retracting ? '撤回中…' : '撤回投票')
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.inkSecondary)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .onClick(() => {
              if (!this.isBusy()) {
                this.withdrawVote();
              }
            })
        }
        .width('100%')
        .padding({ left: 6, top: 2 })
        .alignItems(VerticalAlign.Center)
      } else {
        Text(this.submitting ? '提交中…' : '提交投票')
          .fontSize(12.5)
          .fontWeight(FontWeight.Bold)
          .fontColor((!this.isBusy() && this.selectionMatchesRange()) || this.submitting
            ? this.palette.brandGold
            : this.palette.inkTertiary)
          .padding({ left: 6, right: 10, top: 6, bottom: 6 })
          .onClick(() => {
            if (!this.isBusy() && this.selectionMatchesRange()) {
              this.submitVote();
            }
          })
      }

      if (this.errorMessage.length > 0) {
        Text(this.errorMessage)
          .fontSize(12)
          .fontColor(this.palette.dangerText)
          .padding({ left: 6, right: 6, top: 2 })
      }
    }
    .width('100%')
    .padding({ top: 8, bottom: 8, left: 10, right: 10 })
    .borderRadius(10)
    .backgroundColor(withHexAlpha(this.palette.subtleSurface, this.palette.isDark ? '99' : 'B8'))
    .border({ width: 0.5, color: this.palette.hairline })
    .alignItems(HorizontalAlign.Start)
  }
}
