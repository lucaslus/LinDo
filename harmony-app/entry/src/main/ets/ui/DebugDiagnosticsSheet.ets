import { pasteboard } from '@kit.BasicServicesKit';
import { connection } from '@kit.NetworkKit';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import { DiagnosticEntry, DiagnosticLogger } from '../core/diagnostics/DiagnosticLogger';
import { ArkWebApiBridge } from '../core/network/ArkWebApiBridge';
import { EchGatewayBridge, EchStatusSnapshot } from '../core/network/EchGatewayBridge';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import {
  BackNavigationBridge,
  HARMONY_LIST_CACHED_COUNT,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION
} from '../state/AppState';
import { LinDoIcon } from './components/LinDoIcons';
import { LinDoEmptyState } from './LinDoMascot';

class DiagCategoryFilter {
  key: string;
  label: string;

  constructor(key: string, label: string) {
    this.key = key;
    this.label = label;
  }
}

class CollapsedDiagnosticRow {
  entry: DiagnosticEntry;
  repeatCount: number;
  rowKey: string;
  badgeLabel: string;

  constructor(entry: DiagnosticEntry, repeatCount: number, rowKey: string, badgeLabel: string) {
    this.entry = entry;
    this.repeatCount = repeatCount;
    this.rowKey = rowKey;
    this.badgeLabel = badgeLabel;
  }
}

const DIAG_FILTERS: DiagCategoryFilter[] = [
  new DiagCategoryFilter('ALL', '全部'),
  new DiagCategoryFilter('NETWORK', '网络'),
  new DiagCategoryFilter('AUTH', '认证'),
  new DiagCategoryFilter('CRASH', '崩溃'),
  new DiagCategoryFilter('SYSTEM', '系统')
];

/**
 * 1:1 复刻 Android `DebugDiagnosticsSheet`（状态圆点、复制/导出胶囊按钮、5 类带计数筛选、重复日志折叠、内联提示条与脱敏单条复制）。
 */
@Component
export struct DebugDiagnosticsSheet {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop topAvoidVp: number = 0;
  @Prop bottomAvoidVp: number = 0;
  @Prop isLoggedIn: boolean = false;
  @Prop enableAnimations: boolean = true;

  onClose: () => void = () => {};
  onToast: (msg: string) => void = () => {};

  @State private activeCategory: string = 'ALL';
  @State private logs: DiagnosticEntry[] = [];
  @State private networkOnline: boolean = true;
  @State private echActive: boolean = false;
  @State private echSupported: boolean = false;
  @State private echSummary: string = '';
  @State private sessionHealthy: boolean = false;
  @State private hasCfClearance: boolean = false;
  @State private expandedKey: string = '';
  @State private statusBanner: string = '';
  @State private confirmClearVisible: boolean = false;
  @State private trafficSummary: string = '';
  @State private recentBreadcrumbs: string[] = [];
  private bannerTimerId: number = -1;
  private backInterceptorId: number = 0;
  private memoLogsRef: DiagnosticEntry[] | null = null;
  private memoCategory: string = '';
  private memoRows: CollapsedDiagnosticRow[] = [];

  aboutToAppear(): void {
    this.backInterceptorId = BackNavigationBridge.register((): boolean => {
      if (this.confirmClearVisible) {
        this.confirmClearVisible = false;
        return true;
      }
      return false;
    }, 10);
    this.refreshSnapshot();
  }

  aboutToDisappear(): void {
    if (this.backInterceptorId > 0) {
      BackNavigationBridge.unregister(this.backInterceptorId);
      this.backInterceptorId = 0;
    }
    if (this.bannerTimerId >= 0) {
      clearTimeout(this.bannerTimerId);
      this.bannerTimerId = -1;
    }
  }

  private showInlineBanner(msg: string): void {
    this.statusBanner = msg;
    if (this.bannerTimerId >= 0) {
      clearTimeout(this.bannerTimerId);
    }
    this.bannerTimerId = setTimeout(() => {
      this.statusBanner = '';
      this.bannerTimerId = -1;
    }, 2600);
  }

  private refreshSnapshot(): void {
    try {
      this.networkOnline = connection.hasDefaultNetSync();
    } catch (_err) {
      this.networkOnline = true;
    }
    const snap: EchStatusSnapshot = EchGatewayBridge.getSnapshot();
    this.echSupported = snap.supported;
    this.echActive = snap.active;
    this.echSummary = EchGatewayBridge.getDiagnosticSummary();
    try {
      this.sessionHealthy = this.isLoggedIn && ArkWebApiBridge.shared().hasAuthCookie();
      this.hasCfClearance = ArkWebApiBridge.shared().hasHealthyUnchallengedClearance();
    } catch (_err) {
      this.sessionHealthy = this.isLoggedIn;
      this.hasCfClearance = false;
    }
    this.memoLogsRef = null;
    this.trafficSummary = DiagnosticLogger.getTrafficSummary60s();
    this.recentBreadcrumbs = DiagnosticLogger.getRecentBreadcrumbs(12);
    this.logs = DiagnosticLogger.getRecentEntries(1500).slice().reverse();
  }

  private matchesFilter(e: DiagnosticEntry, filterKey: string): boolean {
    const cat: string = e.category.toUpperCase();
    const lvl: string = e.level.toUpperCase();
    if (filterKey === 'ALL') {
      return true;
    }
    if (filterKey === 'CRASH') {
      return cat === 'CRASH' || lvl === 'CRASH';
    }
    if (filterKey === 'NETWORK') {
      return cat === 'NETWORK';
    }
    if (filterKey === 'AUTH') {
      return cat === 'AUTH';
    }
    return cat !== 'NETWORK' && cat !== 'AUTH' && cat !== 'CRASH';
  }

  private countForFilter(filterKey: string): number {
    let n: number = 0;
    for (let i = 0; i < this.logs.length; i++) {
      if (this.matchesFilter(this.logs[i], filterKey)) {
        n += 1;
      }
    }
    return n;
  }

  private detectRowBadge(e: DiagnosticEntry): string {
    const lower: string = e.message.toLowerCase();
    if (lower.includes('429') || lower.includes('rate_limit') || lower.includes('限流')) {
      return '限流';
    }
    if (lower.includes('challenge') || lower.includes('cf_clearance') || lower.includes('cf=')) {
      return 'CF 验证';
    }
    return '';
  }

  private collapsedFilteredRows(): CollapsedDiagnosticRow[] {
    if (this.memoLogsRef === this.logs && this.memoCategory === this.activeCategory) {
      return this.memoRows;
    }
    const filtered: DiagnosticEntry[] = [];
    for (let i = 0; i < this.logs.length; i++) {
      if (this.matchesFilter(this.logs[i], this.activeCategory)) {
        filtered.push(this.logs[i]);
      }
    }
    const rows: CollapsedDiagnosticRow[] = [];
    let i: number = 0;
    while (i < filtered.length) {
      const first: DiagnosticEntry = filtered[i];
      let rep: number = 1;
      while (
        i + rep < filtered.length &&
        filtered[i + rep].category === first.category &&
        filtered[i + rep].tag === first.tag &&
        filtered[i + rep].level === first.level &&
        filtered[i + rep].message === first.message
      ) {
        rep += 1;
      }
      rows.push(new CollapsedDiagnosticRow(
        first,
        rep,
        first.timestamp + '_' + first.tag + '_' + i.toString(),
        this.detectRowBadge(first)
      ));
      i += rep;
    }
    this.memoLogsRef = this.logs;
    this.memoCategory = this.activeCategory;
    this.memoRows = rows;
    return rows;
  }

  private categoryLabelZh(category: string): string {
    const upper: string = category.toUpperCase();
    if (upper === 'NETWORK') {
      return '网络';
    }
    if (upper === 'AUTH') {
      return '认证';
    }
    if (upper === 'CRASH') {
      return '崩溃';
    }
    return '系统';
  }

  private levelLabelZh(level: string): string {
    const upper: string = level.toUpperCase();
    if (upper === 'CRASH') {
      return '崩溃';
    }
    if (upper === 'ERROR') {
      return '异常';
    }
    if (upper === 'WARN') {
      return '警告';
    }
    return '正常';
  }

  private levelColor(e: DiagnosticEntry): string {
    const upper: string = e.level.toUpperCase();
    if (upper === 'ERROR' || upper === 'CRASH') {
      return '#EF4444';
    }
    if (upper === 'WARN') {
      return '#F59E0B';
    }
    if (e.category.toUpperCase() === 'AUTH') {
      return '#10B981';
    }
    return '#3B82F6';
  }

  private buildScopedReport(): string {
    const lines: string[] = [
      '=== Lindo HarmonyOS Diagnostic Report ===',
      'Version: ' + LinDoCopy.VERSION_LABEL + ' (' + LinDoCopy.BUILD_NUMBER.toString() + ')',
      'Filter: ' + this.activeCategory,
      'Network: ' + (this.networkOnline ? 'online' : 'offline'),
      'Session: ' + (this.sessionHealthy ? 'authenticated' : 'guest'),
      'CF Clearance: ' + (this.hasCfClearance ? 'healthy' : 'none'),
      'Gateway: ' + this.echSummary,
      'Traffic(60s): ' + (this.trafficSummary.length > 0 ? this.trafficSummary : 'idle'),
      'Logs: ' + this.countForFilter(this.activeCategory).toString() + ' / ' + this.logs.length.toString()
    ];
    if (this.recentBreadcrumbs.length > 0) {
      lines.push('--- Recent Breadcrumbs ---');
      for (let b = 0; b < this.recentBreadcrumbs.length; b++) {
        lines.push('  ' + this.recentBreadcrumbs[b]);
      }
    }
    lines.push('');
    for (let i = this.logs.length - 1; i >= 0; i--) {
      if (this.matchesFilter(this.logs[i], this.activeCategory)) {
        lines.push(this.logs[i].formatLine());
      }
    }
    return lines.join('\n');
  }

  private copyPlainText(text: string, okHint: string): void {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        this.showInlineBanner(okHint);
      }).catch(() => {
        this.onToast('复制到剪贴板失败');
      });
    } catch (_err) {
      this.onToast('复制到剪贴板失败');
    }
  }

  private isLastRow(idx: number, total: number): boolean {
    return idx >= total - 1;
  }

  private inlineRevealTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -6 }))
        .animation({ duration: 170, curve: Curve.EaseOut }),
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -4 }))
        .animation({ duration: 120, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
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

          Text('诊断与崩溃日志')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Row({ space: 4 }) {
            LinDoIcon({ name: 'FaClone', sizeVp: 11.5, color: this.palette.inkSecondary })
            Text('复制')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.inkPrimary)
          }
          .height(30)
          .padding({ left: 10, right: 10 })
          .borderRadius(15)
          .backgroundColor(this.palette.subtleSurface)
          .border({ width: 0.5, color: this.palette.hairline })
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.copyPlainText(this.buildScopedReport(), '诊断报告已复制到剪贴板（已自动脱敏凭据）');
          })

          Row({ space: 4 }) {
            LinDoIcon({ name: 'FileText', sizeVp: 12, color: this.palette.activeChipText })
            Text('导出')
              .fontSize(12)
              .fontWeight(600)
              .fontColor(this.palette.activeChipText)
          }
          .height(30)
          .padding({ left: 10, right: 10 })
          .borderRadius(15)
          .backgroundColor(this.palette.activeChipBg)
          .border({ width: 0.5, color: withHexAlpha(this.palette.brandGold, '6B') })
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.copyPlainText(DiagnosticLogger.exportPlainText(), '完整脱敏诊断日志已复制到剪贴板');
          })

          if (this.logs.length > 0) {
            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'Trash', sizeVp: 15, color: this.palette.inkSecondary })
            }
            .width(32)
            .height(32)
            .onClick(() => {
              this.confirmClearVisible = true;
            })
          }
        }
        .width('100%')
        .height(52)
        .padding({ left: 8, right: 12 })
        .backgroundColor(this.palette.cardSurface)
        .border({ width: { bottom: 0.5 }, color: this.palette.hairline })

        // 状态概览条（版本 + 条数 + 状态圆点胶囊）
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            Text('Lindo ' + LinDoCopy.VERSION_LABEL + ' · ' + this.logs.length.toString() + ' 条')
              .fontSize(12)
              .fontColor(this.palette.inkSecondary)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'Refresh', sizeVp: 14, color: this.palette.accent })
            }
            .width(26)
            .height(26)
            .borderRadius(13)
            .backgroundColor(withHexAlpha(this.palette.accent, '16'))
            .onClick(() => {
              this.refreshSnapshot();
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Scroll() {
            Row({ space: 6 }) {
              Row({ space: 4.5 }) {
                Row()
                  .width(5.5)
                  .height(5.5)
                  .borderRadius(2.75)
                  .backgroundColor(this.sessionHealthy ? '#10B981' : this.palette.inkTertiary)
                Text(this.sessionHealthy ? '会话已保持' : '访客模式')
                  .fontSize(11)
                  .fontColor(this.palette.inkSecondary)
              }
              .padding({ left: 7.5, right: 7.5, top: 3.5, bottom: 3.5 })
              .borderRadius(12)
              .backgroundColor(this.palette.subtleSurface)
              .alignItems(VerticalAlign.Center)

              Row({ space: 4.5 }) {
                Row()
                  .width(5.5)
                  .height(5.5)
                  .borderRadius(2.75)
                  .backgroundColor(this.hasCfClearance ? '#10B981' : this.palette.inkTertiary)
                Text(this.hasCfClearance ? 'CF 凭证有效' : '通道就绪')
                  .fontSize(11)
                  .fontColor(this.palette.inkSecondary)
              }
              .padding({ left: 7.5, right: 7.5, top: 3.5, bottom: 3.5 })
              .borderRadius(12)
              .backgroundColor(this.palette.subtleSurface)
              .alignItems(VerticalAlign.Center)

              Row({ space: 4.5 }) {
                Row()
                  .width(5.5)
                  .height(5.5)
                  .borderRadius(2.75)
                  .backgroundColor(this.networkOnline ? '#10B981' : '#EF4444')
                Text(this.networkOnline ? '网络连通' : '网络离线')
                  .fontSize(11)
                  .fontColor(this.palette.inkSecondary)
              }
              .padding({ left: 7.5, right: 7.5, top: 3.5, bottom: 3.5 })
              .borderRadius(12)
              .backgroundColor(this.palette.subtleSurface)
              .alignItems(VerticalAlign.Center)

              if (this.echSupported) {
                Row({ space: 4.5 }) {
                  Row()
                    .width(5.5)
                    .height(5.5)
                    .borderRadius(2.75)
                    .backgroundColor(this.echActive ? '#10B981' : this.palette.inkTertiary)
                  Text(this.echActive ? 'ECH 已开启' : 'ECH 默认')
                    .fontSize(11)
                    .fontColor(this.palette.inkSecondary)
                }
                .padding({ left: 7.5, right: 7.5, top: 3.5, bottom: 3.5 })
                .borderRadius(12)
                .backgroundColor(this.palette.subtleSurface)
                .alignItems(VerticalAlign.Center)
              }
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')

          if (this.echSummary.length > 0) {
            Text(this.echSummary)
              .fontSize(11.5)
              .lineHeight(16.5)
              .fontColor(this.palette.inkTertiary)
              .width('100%')
          }

          if (this.trafficSummary.length > 0) {
            Text('Traffic(60s): ' + this.trafficSummary)
              .fontSize(11)
              .lineHeight(15.5)
              .fontColor(this.palette.inkTertiary)
              .width('100%')
          }

          if (this.statusBanner.length > 0) {
            Row({ space: 6 }) {
              LinDoIcon({ name: 'Check', sizeVp: 13, color: this.palette.activeChipText })
              Text(this.statusBanner)
                .fontSize(12)
                .fontColor(this.palette.inkPrimary)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width('100%')
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(8)
            .backgroundColor(this.palette.subtleSurface)
            .border({ width: 0.5, color: this.palette.hairline })
            .alignItems(VerticalAlign.Center)
            .transition(this.inlineRevealTransition())
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: 8 })
        .backgroundColor(this.palette.cardSurface)

        // 5 分类筛选条（带实时数量统计）
        Scroll() {
          Row({ space: 6 }) {
            ForEach(DIAG_FILTERS, (f: DiagCategoryFilter) => {
              Row({ space: 4 }) {
                Text(f.label)
                  .fontSize(12)
                  .fontWeight(this.activeCategory === f.key ? 600 : FontWeight.Normal)
                  .fontColor(this.activeCategory === f.key ? this.palette.activeChipText : this.palette.inkSecondary)
                if (this.countForFilter(f.key) > 0) {
                  Text(this.countForFilter(f.key).toString())
                    .fontSize(11)
                    .fontColor(this.activeCategory === f.key
                      ? withHexAlpha(this.palette.activeChipText, 'D9')
                      : this.palette.inkTertiary)
                }
              }
              .height(28)
              .padding({ left: 11, right: 11 })
              .borderRadius(14)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .backgroundColor(this.activeCategory === f.key
                ? this.palette.activeChipBg
                : withHexAlpha(this.palette.subtleSurface, 'A6'))
              .border({
                width: 0.5,
                color: this.activeCategory === f.key
                  ? withHexAlpha(this.palette.brandGold, '73')
                  : Color.Transparent
              })
              .animation(this.enableAnimations ? { duration: 160, curve: Curve.EaseOut } : { duration: 0 })
              .onClick(() => {
                this.activeCategory = f.key;
                this.expandedKey = '';
              })
            }, (f: DiagCategoryFilter) => f.key)
          }
          .padding({ left: 16, right: 16, top: 2, bottom: 10 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
        .backgroundColor(this.palette.cardSurface)
        .border({ width: { bottom: 0.5 }, color: this.palette.hairline })

        if (this.collapsedFilteredRows().length === 0) {
          Column() {
            LinDoEmptyState({
              message: '暂无匹配的诊断或崩溃日志',
              actionLabel: '',
              palette: this.palette,
              enableAnimations: this.enableAnimations
            })
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else {
          List() {
            ForEach(this.collapsedFilteredRows(), (row: CollapsedDiagnosticRow, idx: number) => {
              ListItem() {
                Column({ space: 0 }) {
                  Row({ space: 10 }) {
                    Row()
                      .width(6.5)
                      .height(6.5)
                      .borderRadius(3.25)
                      .backgroundColor(this.levelColor(row.entry))
                      .margin({ top: 6 })

                    Column({ space: 3 }) {
                      Row({ space: 6 }) {
                        Text(this.categoryLabelZh(row.entry.category) + ' · ' + this.levelLabelZh(row.entry.level))
                          .fontSize(11.5)
                          .fontWeight(600)
                          .fontColor(this.levelColor(row.entry))

                        if (row.entry.tag.length > 0 && row.entry.tag !== 'App') {
                          Text(row.entry.tag)
                            .fontSize(11.5)
                            .fontColor(this.palette.inkTertiary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .constraintSize({ maxWidth: 110 })
                        }

                        if (row.badgeLabel.length > 0) {
                          Text(row.badgeLabel)
                            .fontSize(10)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.levelColor(row.entry))
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(withHexAlpha(this.levelColor(row.entry), '1F'))
                        }

                        if (row.repeatCount > 1) {
                          Text('×' + row.repeatCount.toString())
                            .fontSize(10)
                            .fontWeight(600)
                            .fontColor(this.palette.inkSecondary)
                            .padding({ left: 5.5, right: 5.5, top: 0.5, bottom: 0.5 })
                            .borderRadius(8)
                            .backgroundColor(this.palette.subtleSurface)
                            .border({ width: 0.5, color: this.palette.hairline })
                        }

                        Blank()

                        Text(row.entry.timestamp)
                          .fontSize(11)
                          .fontColor(this.palette.inkTertiary)
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)

                      Text(row.entry.message)
                        .fontSize(13)
                        .lineHeight(19)
                        .fontColor(this.palette.inkPrimary)
                        .maxLines(this.expandedKey === row.rowKey ? 8 : 2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')

                      if (this.expandedKey === row.rowKey) {
                        Column({ space: 6 }) {
                          Row() {
                            Text(row.entry.timestamp + ' [' + row.entry.category + '/' + row.entry.tag + ']')
                              .fontSize(10.5)
                              .fontColor(this.palette.inkTertiary)
                              .layoutWeight(1)
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                            Text('复制单条')
                              .fontSize(11)
                              .fontWeight(FontWeight.Medium)
                              .fontColor(this.palette.activeChipText)
                              .padding({ left: 6, right: 4, top: 2, bottom: 2 })
                              .onClick(() => {
                                this.copyPlainText(row.entry.formatLine(), '已复制该条诊断记录（已自动脱敏）');
                              })
                          }
                          .width('100%')
                          .alignItems(VerticalAlign.Center)

                          Divider().color(this.palette.hairline).strokeWidth(0.5)

                          Text(row.entry.message)
                            .fontSize(11.5)
                            .lineHeight(16.5)
                            .fontColor(this.palette.inkPrimary)
                            .copyOption(CopyOptions.LocalDevice)
                            .width('100%')
                        }
                        .width('100%')
                        .margin({ top: 4 })
                        .padding(10)
                        .borderRadius(8)
                        .backgroundColor(this.palette.subtleSurface)
                        .border({ width: 0.5, color: this.palette.hairline })
                        .transition(this.inlineRevealTransition())
                      }
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    Stack({ alignContent: Alignment.Center }) {
                      LinDoIcon({
                        name: 'ChevronDown',
                        sizeVp: 14,
                        color: withHexAlpha(this.palette.inkTertiary, 'B3')
                      })
                    }
                    .width(16)
                    .height(16)
                    .rotate({ angle: this.expandedKey === row.rowKey ? 180 : 0 })
                    .animation(this.enableAnimations ? { duration: 180, curve: Curve.FastOutSlowIn } : { duration: 0 })
                  }
                  .width('100%')
                  .padding({ left: 16, right: 16, top: 11, bottom: 11 })
                  .alignItems(VerticalAlign.Top)
                  .onClick(() => {
                    if (this.expandedKey === row.rowKey) {
                      this.expandedKey = '';
                    } else {
                      this.expandedKey = row.rowKey;
                    }
                  })

                  if (!this.isLastRow(idx, this.collapsedFilteredRows().length)) {
                    Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 32, right: 16 })
                  }
                }
              }
            }, (row: CollapsedDiagnosticRow) => row.rowKey + '_' + row.repeatCount.toString())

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
        .constraintSize({ maxWidth: 820 })
        .height('100%')
      }
      .width('100%')
      .height('100%')
      .alignItems(HorizontalAlign.Center)
      .padding({ top: this.topAvoidVp })
      .backgroundColor(this.palette.cardSurface)

      if (this.confirmClearVisible) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.confirmClearVisible = false;
            })
          Column({ space: 12 }) {
            Text('清空诊断日志？')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
            Text('本地保存的网络与异常诊断记录将被清空，不影响登录状态与草稿。')
              .fontSize(13.5)
              .lineHeight(19)
              .fontColor(this.palette.inkSecondary)
              .width('100%')
            Row({ space: 10 }) {
              Button('取消')
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(38)
                .backgroundColor(this.palette.subtleSurface)
                .fontColor(this.palette.inkPrimary)
                .onClick(() => {
                  this.confirmClearVisible = false;
                })
              Button('清空日志')
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(38)
                .backgroundColor('#EF4444')
                .fontColor('#FFFFFF')
                .fontWeight(600)
                .onClick(() => {
                  this.confirmClearVisible = false;
                  DiagnosticLogger.clear();
                  this.expandedKey = '';
                  this.refreshSnapshot();
                  this.showInlineBanner('已清空全部本地诊断与崩溃日志');
                })
            }
            .width('100%')
          }
          .width('86%')
          .constraintSize({ maxWidth: 340 })
          .padding(18)
          .borderRadius(18)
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
