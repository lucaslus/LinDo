/**
 * 1:1 对齐 Android `MiniAppsPanel.kt` 与 `CommunityPanel.kt` (`WikiDirectory`)：
 * - `mode === 'apps'`（应用广场）：支持 `广场 / 最近使用 / 收藏` 三栏、搜索或直接粘贴 `https://linux.do/apps/<id>`、
 *   官方广场入口、`我的微应用 / 常用服务 / 社区指南` 分组、本地重命名/收藏/移除管理，全程 0 后台请求；
 * - `mode === 'wiki'`（社区 Wiki）：内置 8 篇官方指南检索、本地收藏同步与一键打开「网页版」。
 */
import { pasteboard } from '@kit.BasicServicesKit';
import {
  findMiniAppService,
  findWikiGuideByUrl,
  MINI_APP_SERVICES,
  MiniAppLibrary,
  MiniAppServiceDef,
  parseMiniAppLinkOnly,
  parseSavedMiniApp,
  SavedMiniApp,
  WIKI_GUIDE_ENTRIES,
  WikiGuideEntryDef
} from '../core/links/DeepLinkPolicy';
import { FeatureLinks } from '../core/links/FeatureLinks';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import {
  BackNavigationBridge,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION
} from '../ui/layout/LayoutMetrics';
import { LinDoIcon } from './LinDoIcon';

export type CommunityDirectoryMode = 'none' | 'apps' | 'wiki';

const MINI_APPS_TABS: string[] = ['广场', '最近使用', '收藏'];
const MINI_APP_BASE_PREFIX: string = 'https://linux.do/apps/';

@Component
export struct CommunityDirectoryOverlay {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop topAvoidVp: number = 0;
  @Prop bottomAvoidVp: number = 0;
  @Prop @Watch('onOwnerOrModeChanged') ownerUsername: string = '';
  @Prop @Watch('onOwnerOrModeChanged') mode: CommunityDirectoryMode = 'apps';

  onClose: () => void = () => {};
  onOpenWebUrl: (url: string, title: string, compactSheet: boolean) => void = () => {};
  onToast: (msg: string) => void = () => {};

  @State private entries: SavedMiniApp[] = [];
  @State private activeTab: number = 0;
  @State private searchQuery: string = '';
  @State private addingApp: boolean = false;
  @State private editingApp: SavedMiniApp | null = null;
  @State private removingApp: SavedMiniApp | null = null;
  @State private editorUrl: string = '';
  @State private editorName: string = '';

  private backInterceptorId: number = 0;

  aboutToAppear(): void {
    this.reloadEntries();
    this.backInterceptorId = BackNavigationBridge.register((): boolean => this.handleInternalBack(), 51);
  }

  aboutToDisappear(): void {
    if (this.backInterceptorId > 0) {
      BackNavigationBridge.unregister(this.backInterceptorId);
      this.backInterceptorId = 0;
    }
  }

  private onOwnerOrModeChanged(): void {
    this.searchQuery = '';
    this.activeTab = 0;
    this.addingApp = false;
    this.editingApp = null;
    this.removingApp = null;
    this.reloadEntries();
  }

  private reloadEntries(): void {
    this.entries = MiniAppLibrary.load(this.ownerUsername);
  }

  private handleInternalBack(): boolean {
    if (this.removingApp !== null) {
      this.removingApp = null;
      return true;
    }
    if (this.addingApp || this.editingApp !== null) {
      this.addingApp = false;
      this.editingApp = null;
      return true;
    }
    return false;
  }

  private findSavedByUrl(url: string): SavedMiniApp | null {
    for (let i = 0; i < this.entries.length; i++) {
      if (this.entries[i].url === url) {
        return this.entries[i];
      }
    }
    return null;
  }

  private saveItem(item: SavedMiniApp, launch: boolean = false): void {
    this.entries = MiniAppLibrary.update(this.ownerUsername, this.entries, item, launch);
  }

  private openEntry(item: SavedMiniApp): void {
    const updated: SavedMiniApp = item.cloneWith(item.title, item.favorite, true);
    this.saveItem(updated, true);
    this.onOpenWebUrl(updated.url, updated.title, updated.isMiniApp);
  }

  private toggleFavoriteEntry(item: SavedMiniApp): void {
    const filter: string = this.searchQuery.trim();
    const pasted: SavedMiniApp | null = parseMiniAppLinkOnly(filter);
    if (pasted !== null && this.findSavedByUrl(item.url) === null) {
      this.openAddEditor(pasted);
      return;
    }
    this.saveItem(item.cloneWith(item.title, !item.favorite, item.opened), false);
  }

  private openAddEditor(prefill: SavedMiniApp | null = null): void {
    const pasted: SavedMiniApp | null = prefill !== null ? prefill : parseMiniAppLinkOnly(this.searchQuery.trim());
    this.editingApp = null;
    this.addingApp = true;
    this.editorUrl = pasted !== null ? pasted.url : '';
    const existing: SavedMiniApp | null = pasted !== null ? this.findSavedByUrl(pasted.url) : null;
    this.editorName = existing !== null ? existing.title : '';
  }

  private openManageEditor(target: SavedMiniApp): void {
    this.addingApp = false;
    this.editingApp = target;
    this.editorUrl = target.url;
    this.editorName = target.title;
  }

  private copyAppsFeatureLink(): void {
    const link: string = FeatureLinks.forSlug('apps');
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, link);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        this.onToast('已复制应用广场口令链接');
      });
    } catch (_err) {
      this.onToast('复制链接失败');
    }
  }

  private directoryEntries(): SavedMiniApp[] {
    const out: SavedMiniApp[] = [];
    if (this.ownerUsername.trim().length > 0) {
      for (let i = 0; i < MINI_APP_SERVICES.length; i++) {
        const svc: MiniAppServiceDef = MINI_APP_SERVICES[i];
        const saved: SavedMiniApp | null = this.findSavedByUrl(svc.url);
        out.push(saved !== null ? saved : new SavedMiniApp(svc.url, svc.title, false, false));
      }
    }
    for (let i = 0; i < WIKI_GUIDE_ENTRIES.length; i++) {
      const g: WikiGuideEntryDef = WIKI_GUIDE_ENTRIES[i];
      const saved: SavedMiniApp | null = this.findSavedByUrl(g.url);
      out.push(saved !== null ? saved : new SavedMiniApp(g.url, g.title, false, false));
    }
    return out;
  }

  private availableSavedEntries(): SavedMiniApp[] {
    const isLoggedIn: boolean = this.ownerUsername.trim().length > 0;
    const out: SavedMiniApp[] = [];
    for (let i = 0; i < this.entries.length; i++) {
      const item: SavedMiniApp = this.entries[i];
      if (isLoggedIn || findMiniAppService(item.url) === null) {
        out.push(item);
      }
    }
    return out;
  }

  private filteredAppResults(): SavedMiniApp[] {
    const filter: string = this.searchQuery.trim();
    const pasted: SavedMiniApp | null = parseMiniAppLinkOnly(filter);
    if (pasted !== null) {
      const existing: SavedMiniApp | null = this.findSavedByUrl(pasted.url);
      return [existing !== null ? existing : pasted.cloneWith(pasted.title, false, false)];
    }

    const available: SavedMiniApp[] = this.availableSavedEntries();
    let candidates: SavedMiniApp[] = [];
    if (this.activeTab === 1) {
      for (let i = 0; i < available.length; i++) {
        if (available[i].opened) {
          candidates.push(available[i]);
        }
      }
    } else if (this.activeTab === 2) {
      for (let i = 0; i < available.length; i++) {
        if (available[i].favorite) {
          candidates.push(available[i]);
        }
      }
    } else {
      for (let i = 0; i < available.length; i++) {
        if (available[i].isMiniApp) {
          candidates.push(available[i]);
        }
      }
      const dir: SavedMiniApp[] = this.directoryEntries();
      for (let i = 0; i < dir.length; i++) {
        candidates.push(dir[i]);
      }
    }

    if (filter.length === 0) {
      return candidates;
    }
    const lowerFilter: string = filter.toLowerCase();
    const matched: SavedMiniApp[] = [];
    for (let i = 0; i < candidates.length; i++) {
      const item: SavedMiniApp = candidates[i];
      const svc: MiniAppServiceDef | null = findMiniAppService(item.url);
      const guide: WikiGuideEntryDef | null = findWikiGuideByUrl(item.url);
      const sub1: string = svc !== null ? svc.subtitle : '';
      const sub2: string = guide !== null ? guide.title : '';
      if (
        item.title.toLowerCase().includes(lowerFilter) ||
        item.url.toLowerCase().includes(lowerFilter) ||
        sub1.toLowerCase().includes(lowerFilter) ||
        sub2.toLowerCase().includes(lowerFilter)
      ) {
        matched.push(item);
      }
    }
    return matched;
  }

  private mineMiniApps(): SavedMiniApp[] {
    const all: SavedMiniApp[] = this.filteredAppResults();
    const favs: SavedMiniApp[] = [];
    const rest: SavedMiniApp[] = [];
    for (let i = 0; i < all.length; i++) {
      if (all[i].isMiniApp) {
        if (all[i].favorite) {
          favs.push(all[i]);
        } else {
          rest.push(all[i]);
        }
      }
    }
    return favs.concat(rest);
  }

  private serviceDirectoryItems(): SavedMiniApp[] {
    const dir: SavedMiniApp[] = this.directoryEntries();
    const out: SavedMiniApp[] = [];
    for (let i = 0; i < dir.length; i++) {
      if (findMiniAppService(dir[i].url) !== null) {
        out.push(dir[i]);
      }
    }
    return out;
  }

  private wikiDirectoryItems(): SavedMiniApp[] {
    const dir: SavedMiniApp[] = this.directoryEntries();
    const out: SavedMiniApp[] = [];
    for (let i = 0; i < dir.length; i++) {
      if (findWikiGuideByUrl(dir[i].url) !== null) {
        out.push(dir[i]);
      }
    }
    return out;
  }

  private filteredWikiGuides(): WikiGuideEntryDef[] {
    const q: string = this.searchQuery.trim().toLowerCase();
    if (q.length === 0) {
      return WIKI_GUIDE_ENTRIES;
    }
    const out: WikiGuideEntryDef[] = [];
    for (let i = 0; i < WIKI_GUIDE_ENTRIES.length; i++) {
      const g: WikiGuideEntryDef = WIKI_GUIDE_ENTRIES[i];
      if ((g.title + ' ' + g.slug).toLowerCase().includes(q)) {
        out.push(g);
      }
    }
    return out;
  }

  private entryIconName(item: SavedMiniApp): string {
    const svc: MiniAppServiceDef | null = findMiniAppService(item.url);
    if (svc !== null) {
      return svc.iconName;
    }
    if (item.isMiniApp) {
      return 'AppsGrid';
    }
    const guide: WikiGuideEntryDef | null = findWikiGuideByUrl(item.url);
    return guide !== null ? guide.iconName : 'BookOpen';
  }

  private entryToneHex(item: SavedMiniApp): string {
    const svc: MiniAppServiceDef | null = findMiniAppService(item.url);
    if (svc !== null) {
      return svc.colorHex;
    }
    if (item.isMiniApp) {
      return this.palette.activeChipText;
    }
    return '#348D81';
  }

  private entryInitialLetter(item: SavedMiniApp): string {
    if (!item.isMiniApp || item.title.trim().length === 0) {
      return '';
    }
    const ch: string = item.title.trim().charAt(0);
    return /^[a-zA-Z0-9]$/.test(ch) ? ch.toUpperCase() : '';
  }

  private entrySubtitle(item: SavedMiniApp): string {
    const svc: MiniAppServiceDef | null = findMiniAppService(item.url);
    if (svc !== null) {
      return svc.subtitle;
    }
    if (item.isMiniApp) {
      const id: string = item.url.startsWith(MINI_APP_BASE_PREFIX)
        ? item.url.slice(MINI_APP_BASE_PREFIX.length)
        : item.url;
      return (item.title === id || id.length > 24) ? 'LINUX DO 微应用' : id;
    }
    return '';
  }

  @Builder
  private renderAppEntryRow(item: SavedMiniApp, allowManage: boolean) {
    Column({ space: 0 }) {
      Row({ space: 4 }) {
        Row({ space: 12 }) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.entryInitialLetter(item).length > 0) {
              Text(this.entryInitialLetter(item))
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.entryToneHex(item))
            } else {
              LinDoIcon({
                name: this.entryIconName(item),
                sizeVp: findWikiGuideByUrl(item.url) !== null ? 17 : 20,
                color: this.entryToneHex(item)
              })
            }
          }
          .width(findWikiGuideByUrl(item.url) !== null ? 34 : 38)
          .height(findWikiGuideByUrl(item.url) !== null ? 34 : 38)
          .borderRadius(12)
          .backgroundColor(withHexAlpha(this.entryToneHex(item), this.palette.isDark ? '2B' : '1C'))

          Column({ space: 3 }) {
            Text(item.title)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.inkPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            if (this.entrySubtitle(item).length > 0) {
              Text(this.entrySubtitle(item))
                .fontSize(12.5)
                .fontColor(this.palette.inkSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .padding({ left: 16, top: 11, bottom: 11 })
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.openEntry(item);
        })

        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({
            name: item.favorite ? 'BookmarkFilled' : 'Bookmark',
            sizeVp: 19,
            color: item.favorite ? this.palette.activeChipText : this.palette.inkTertiary
          })
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .onClick(() => {
          this.toggleFavoriteEntry(item);
        })

        if (allowManage) {
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({
              name: 'MoreHoriz',
              sizeVp: 20,
              color: this.palette.inkSecondary
            })
          }
          .width(38)
          .height(38)
          .borderRadius(19)
          .onClick(() => {
            this.openManageEditor(item);
          })
        }
      }
      .width('100%')
      .padding({ right: 6 })
      .alignItems(VerticalAlign.Center)

      Divider()
        .color(this.palette.hairline)
        .strokeWidth(0.5)
        .margin({ left: findWikiGuideByUrl(item.url) !== null ? 62 : 66, right: 16 })
    }
    .width('100%')
  }

  @Builder
  private renderSectionHeading(title: string) {
    Text(title)
      .fontSize(13)
      .fontWeight(600)
      .fontColor(this.palette.inkSecondary)
      .width('100%')
      .padding({ left: 16, top: 17, bottom: 5 })
  }

  @Builder
  private renderAppsEmptyState() {
    Column({ space: 10 }) {
      LinDoIcon({
        name: this.searchQuery.trim().length > 0
          ? 'Search'
          : (this.activeTab === 1 ? 'HistoryClock' : 'Bookmark'),
        sizeVp: 35,
        color: this.palette.inkTertiary
      })
      Text(
        this.searchQuery.trim().includes('://')
          ? '无法识别这个链接'
          : (this.searchQuery.trim().length > 0
            ? '没有匹配的应用'
            : (this.activeTab === 1 ? '还没有使用记录' : '还没有收藏'))
      )
        .fontSize(17)
        .fontWeight(600)
        .fontColor(this.palette.inkPrimary)

      Text(
        this.searchQuery.trim().includes('://')
          ? '请使用 https://linux.do/apps/ 开头的微应用链接'
          : (this.searchQuery.trim().length > 0
            ? (this.activeTab === 0 ? '可在官方广场查找更多微应用' : '换个关键词，或在广场中查找')
            : (this.activeTab === 1 ? '从帖子或广场打开的应用会显示在这里' : '点应用右侧的书签，或通过链接添加'))
      )
        .fontSize(14)
        .fontColor(this.palette.inkSecondary)
        .textAlign(TextAlign.Center)

      Text(
        this.searchQuery.trim().includes('://')
          ? '清空搜索词'
          : (this.searchQuery.trim().length > 0 && this.activeTab !== 0 ? '在广场搜索' : '浏览全部微应用')
      )
        .fontSize(14)
        .fontWeight(600)
        .fontColor(this.palette.activeChipText)
        .padding({ left: 14, right: 14, top: 6, bottom: 6 })
        .onClick(() => {
          if (this.searchQuery.trim().includes('://')) {
            this.searchQuery = '';
          } else if (this.searchQuery.trim().length > 0 && this.activeTab !== 0) {
            this.activeTab = 0;
          } else {
            this.onOpenWebUrl('https://linux.do/apps', '应用广场', false);
          }
        })
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 24, right: 24 })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private renderMiniAppsContent() {
    Column({ space: 0 }) {
      // Top bar
      Row({ space: 8 }) {
        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({ name: 'ArrowLeft', sizeVp: 20, color: this.palette.inkPrimary })
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .onClick(() => {
          this.onClose();
        })

        Text('应用广场')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.inkPrimary)
          .layoutWeight(1)

        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({ name: 'Link', sizeVp: 18, color: this.palette.inkSecondary })
        }
        .width(36)
        .height(36)
        .borderRadius(18)
        .onClick(() => {
          this.copyAppsFeatureLink();
        })

        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({ name: 'Plus', sizeVp: 21, color: this.palette.activeChipText })
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .onClick(() => {
          this.openAddEditor();
        })
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: this.topAvoidVp + 6, bottom: 6 })
      .alignItems(VerticalAlign.Center)

      // Search input
      Row({ space: 8 }) {
        LinDoIcon({ name: 'Search', sizeVp: 16, color: this.palette.inkTertiary })
        TextInput({ text: this.searchQuery, placeholder: '搜索本地或粘贴微应用链接' })
          .layoutWeight(1)
          .height(40)
          .fontSize(14)
          .fontColor(this.palette.inkPrimary)
          .placeholderColor(this.palette.inkTertiary)
          .caretColor(this.palette.brandGold)
          .backgroundColor(Color.Transparent)
          .padding({ left: 0, right: 0 })
          .onChange((val: string) => {
            this.searchQuery = val;
          })
        if (this.searchQuery.length > 0) {
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 15, color: this.palette.inkSecondary })
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .onClick(() => {
            this.searchQuery = '';
          })
        }
      }
      .width('100%')
      .padding({ left: 13, right: 6 })
      .margin({ left: 16, right: 16, top: 6 })
      .borderRadius(20)
      .backgroundColor(this.palette.subtleSurface)
      .alignItems(VerticalAlign.Center)

      // 3 Tabs: 广场 / 最近使用 / 收藏
      Row({ space: 20 }) {
        ForEach(MINI_APPS_TABS, (tabLabel: string, idx: number) => {
          Column({ space: 5 }) {
            Text(tabLabel)
              .fontSize(14)
              .fontWeight(this.activeTab === idx ? 600 : FontWeight.Normal)
              .fontColor(this.activeTab === idx ? this.palette.inkPrimary : this.palette.inkSecondary)
            Row()
              .width(18)
              .height(2.5)
              .borderRadius(1.25)
              .backgroundColor(this.activeTab === idx ? this.palette.tabIndicatorColor : Color.Transparent)
          }
          .padding({ top: 10, bottom: 6 })
          .alignItems(HorizontalAlign.Center)
          .onClick(() => {
            this.activeTab = idx;
            this.searchQuery = '';
          })
        }, (tabLabel: string) => tabLabel)
      }
      .width('100%')
      .padding({ left: 18, right: 18 })
      .alignItems(VerticalAlign.Bottom)

      Divider().color(this.palette.hairline).strokeWidth(0.5)

      if (this.filteredAppResults().length === 0) {
        this.renderAppsEmptyState()
      } else {
        Scroll() {
          Column({ space: 0 }) {
            if (this.activeTab === 0 && this.searchQuery.trim().length === 0) {
              // Official App Catalog Banner
              Column({ space: 0 }) {
                Row({ space: 12 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    LinDoIcon({ name: 'AppsGrid', sizeVp: 25, color: this.palette.activeChipText })
                  }
                  .width(46)
                  .height(46)
                  .borderRadius(14)
                  .backgroundColor(this.palette.activeChipBg)

                  Column({ space: 3 }) {
                    Text('浏览全部微应用')
                      .fontSize(16)
                      .fontWeight(600)
                      .fontColor(this.palette.inkPrimary)
                    Text('LINUX DO 官方应用广场')
                      .fontSize(12.5)
                      .fontColor(this.palette.inkSecondary)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  LinDoIcon({ name: 'ExternalLink', sizeVp: 18, color: this.palette.inkSecondary })
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 15, bottom: 15 })
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  this.onOpenWebUrl('https://linux.do/apps', '应用广场', false);
                })

                Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 16, right: 16 })
              }
              .width('100%')

              if (this.mineMiniApps().length > 0) {
                this.renderSectionHeading('我的微应用')
                ForEach(this.mineMiniApps(), (item: SavedMiniApp) => {
                  this.renderAppEntryRow(item, true)
                }, (item: SavedMiniApp) => 'mine_' + item.url + '_' + item.title + '_' + (item.favorite ? '1' : '0'))
              }

              if (this.serviceDirectoryItems().length > 0) {
                this.renderSectionHeading('常用服务')
                ForEach(this.serviceDirectoryItems(), (item: SavedMiniApp) => {
                  this.renderAppEntryRow(item, false)
                }, (item: SavedMiniApp) => 'svc_' + item.url + '_' + (item.favorite ? '1' : '0'))
              }

              this.renderSectionHeading('社区指南')
              ForEach(this.wikiDirectoryItems(), (item: SavedMiniApp) => {
                this.renderAppEntryRow(item, false)
              }, (item: SavedMiniApp) => 'wdir_' + item.url + '_' + (item.favorite ? '1' : '0'))
            } else {
              ForEach(this.filteredAppResults(), (item: SavedMiniApp) => {
                this.renderAppEntryRow(item, item.isMiniApp && this.findSavedByUrl(item.url) !== null)
              }, (item: SavedMiniApp) => 'res_' + item.url + '_' + item.title + '_' + (item.favorite ? '1' : '0'))
            }
          }
          .width('100%')
          .padding({ bottom: 24 + this.bottomAvoidVp })
        }
        .layoutWeight(1)
        .width('100%')
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.canvas)
  }

  @Builder
  private renderWikiDirectoryContent() {
    Column({ space: 0 }) {
      Row({ space: 8 }) {
        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({ name: 'ArrowLeft', sizeVp: 20, color: this.palette.inkPrimary })
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .onClick(() => {
          this.onClose();
        })

        Text('社区 Wiki')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.inkPrimary)
          .layoutWeight(1)

        Text('网页版')
          .fontSize(13.5)
          .fontWeight(600)
          .fontColor(this.palette.activeChipText)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .onClick(() => {
            this.onOpenWebUrl('https://wiki.linux.do/', '社区 Wiki', false);
          })
      }
      .width('100%')
      .padding({ left: 10, right: 12, top: this.topAvoidVp + 6, bottom: 6 })
      .alignItems(VerticalAlign.Center)

      Row({ space: 8 }) {
        LinDoIcon({ name: 'Search', sizeVp: 16, color: this.palette.inkTertiary })
        TextInput({ text: this.searchQuery, placeholder: '搜索常用指南' })
          .layoutWeight(1)
          .height(40)
          .fontSize(14)
          .fontColor(this.palette.inkPrimary)
          .placeholderColor(this.palette.inkTertiary)
          .caretColor(this.palette.brandGold)
          .backgroundColor(Color.Transparent)
          .padding({ left: 0, right: 0 })
          .onChange((val: string) => {
            this.searchQuery = val;
          })
        if (this.searchQuery.length > 0) {
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 15, color: this.palette.inkSecondary })
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .onClick(() => {
            this.searchQuery = '';
          })
        }
      }
      .width('100%')
      .padding({ left: 13, right: 6 })
      .margin({ left: 16, right: 16, top: 6, bottom: 10 })
      .borderRadius(12)
      .backgroundColor(this.palette.subtleSurface)
      .border({ width: 0.5, color: this.palette.hairline })
      .alignItems(VerticalAlign.Center)

      Divider().color(this.palette.hairline).strokeWidth(0.5)

      Scroll() {
        Column({ space: 0 }) {
          if (this.filteredWikiGuides().length === 0) {
            Text('未找到指南')
              .fontSize(14)
              .fontColor(this.palette.inkSecondary)
              .padding({ left: 16, right: 16, top: 24, bottom: 24 })
          } else {
            ForEach(this.filteredWikiGuides(), (g: WikiGuideEntryDef) => {
              Column({ space: 0 }) {
                Row({ space: 10 }) {
                  Row({ space: 12 }) {
                    Stack({ alignContent: Alignment.Center }) {
                      LinDoIcon({ name: g.iconName, sizeVp: 17, color: '#348D81' })
                    }
                    .width(34)
                    .height(34)
                    .borderRadius(10)
                    .backgroundColor(withHexAlpha('#348D81', this.palette.isDark ? '2B' : '1C'))

                    Column({ space: 2 }) {
                      Text(g.title)
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.inkPrimary)
                      Text(g.slug)
                        .fontSize(12)
                        .fontColor(this.palette.inkTertiary)
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    LinDoIcon({ name: 'ExternalLink', sizeVp: 15, color: this.palette.inkTertiary })
                  }
                  .layoutWeight(1)
                  .padding({ left: 16, top: 12, bottom: 12 })
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => {
                    const existing: SavedMiniApp | null = this.findSavedByUrl(g.url);
                    const base: SavedMiniApp = existing !== null
                      ? existing.cloneWith(existing.title, existing.favorite, true)
                      : new SavedMiniApp(g.url, g.title, false, true);
                    this.saveItem(base, true);
                    this.onOpenWebUrl(g.url, g.title, false);
                  })

                  Text(this.findSavedByUrl(g.url)?.favorite === true ? '取消收藏' : '收藏')
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.activeChipText)
                    .padding({ left: 10, right: 14, top: 8, bottom: 8 })
                    .onClick(() => {
                      const existing: SavedMiniApp | null = this.findSavedByUrl(g.url);
                      const nextFav: boolean = !(existing !== null && existing.favorite);
                      const updated: SavedMiniApp = existing !== null
                        ? existing.cloneWith(existing.title, nextFav, existing.opened)
                        : new SavedMiniApp(g.url, g.title, true, false);
                      this.saveItem(updated, false);
                    })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 62, right: 16 })
              }
              .width('100%')
            }, (g: WikiGuideEntryDef) => 'wg_' + g.url + '_' + (this.findSavedByUrl(g.url)?.favorite === true ? '1' : '0'))
          }
        }
        .width('100%')
        .padding({ bottom: 24 + this.bottomAvoidVp })
      }
      .layoutWeight(1)
      .width('100%')
      .friction(HARMONY_LIST_FRICTION)
      .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.canvas)
  }

  private parsedEditorTarget(): SavedMiniApp | null {
    if (this.editingApp !== null) {
      return this.editingApp;
    }
    return parseMiniAppLinkOnly(this.editorUrl);
  }

  private isEditorValid(): boolean {
    const parsed: SavedMiniApp | null = this.parsedEditorTarget();
    if (parsed === null) {
      return false;
    }
    return this.editingApp === null || this.editorName.trim().length > 0;
  }

  private submitAppEditor(): void {
    const parsed: SavedMiniApp | null = this.parsedEditorTarget();
    if (parsed === null || !this.isEditorValid()) {
      return;
    }
    const found: SavedMiniApp | null = this.findSavedByUrl(parsed.url);
    const base: SavedMiniApp = found !== null
      ? found
      : parsed.cloneWith(parsed.title, false, false);
    const finalTitle: string = this.editorName.trim().length > 0
      ? this.editorName.trim().slice(0, 64)
      : base.title;
    const finalFav: boolean = this.editingApp !== null ? this.editingApp.favorite : true;
    const wasAdding: boolean = this.addingApp;
    this.saveItem(base.cloneWith(finalTitle, finalFav, base.opened), false);
    if (wasAdding) {
      this.activeTab = 2;
      this.searchQuery = '';
    }
    this.addingApp = false;
    this.editingApp = null;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.mode === 'wiki') {
        this.renderWikiDirectoryContent()
      } else {
        this.renderMiniAppsContent()
      }

      if (this.addingApp || this.editingApp !== null) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#73000000')
            .onClick(() => {
              this.addingApp = false;
              this.editingApp = null;
            })

          Column({ space: 10 }) {
            Text(this.editingApp === null ? '添加微应用' : '管理微应用')
              .fontSize(16.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .width('100%')

            if (this.editingApp === null) {
              Text('微应用链接')
                .fontSize(13)
                .fontColor(this.palette.inkSecondary)
                .width('100%')
              TextInput({ text: this.editorUrl, placeholder: 'https://linux.do/apps/…' })
                .width('100%')
                .height(40)
                .fontSize(14)
                .fontColor(this.palette.inkPrimary)
                .placeholderColor(this.palette.inkTertiary)
                .backgroundColor(this.palette.subtleSurface)
                .borderRadius(11)
                .padding({ left: 12, right: 12 })
                .onChange((val: string) => {
                  this.editorUrl = val;
                })
              if (this.editorUrl.trim().length > 0 && parseMiniAppLinkOnly(this.editorUrl) === null) {
                Text('请填写有效的 LINUX DO 微应用链接')
                  .fontSize(12)
                  .fontColor(this.palette.dangerText)
                  .width('100%')
              }
            }

            Text('本地名称')
              .fontSize(13)
              .fontColor(this.palette.inkSecondary)
              .width('100%')
            TextInput({ text: this.editorName, placeholder: '选填，默认使用应用 ID' })
              .width('100%')
              .height(40)
              .fontSize(14)
              .fontColor(this.palette.inkPrimary)
              .placeholderColor(this.palette.inkTertiary)
              .backgroundColor(this.palette.subtleSurface)
              .borderRadius(11)
              .maxLength(64)
              .padding({ left: 12, right: 12 })
              .onChange((val: string) => {
                this.editorName = val;
              })

            if (this.editingApp !== null) {
              Text(this.editingApp.url)
                .fontSize(12)
                .fontColor(this.palette.inkTertiary)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')

              Row({ space: 5 }) {
                LinDoIcon({ name: 'Trash', sizeVp: 15, color: this.palette.dangerText })
                Text('移除')
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.dangerText)
              }
              .padding({ top: 4, bottom: 4 })
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                this.removingApp = this.editingApp;
                this.editingApp = null;
              })
            }

            Row({ space: 8 }) {
              Row().layoutWeight(1)
              Text('取消')
                .fontSize(14)
                .fontColor(this.palette.inkSecondary)
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .onClick(() => {
                  this.addingApp = false;
                  this.editingApp = null;
                })
              Text(this.editingApp === null ? '添加到收藏' : '保存')
                .fontSize(14)
                .fontWeight(600)
                .fontColor(this.isEditorValid() ? this.palette.activeChipText : this.palette.inkTertiary)
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .onClick(() => {
                  this.submitAppEditor();
                })
            }
            .width('100%')
            .padding({ top: 6 })
            .alignItems(VerticalAlign.Center)
          }
          .width('86%')
          .constraintSize({ maxWidth: 400 })
          .padding({ left: 20, right: 20, top: 18, bottom: 16 })
          .borderRadius(20)
          .backgroundColor(this.palette.cardSurface)
          .border({ width: 0.7, color: this.palette.hairline })
        }
        .width('100%')
        .height('100%')
      }

      if (this.removingApp !== null) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#73000000')
            .onClick(() => {
              this.removingApp = null;
            })

          Column({ space: 12 }) {
            Text('移除「' + this.removingApp.title + '」？')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .width('100%')
            Text('同时移除此账号在本机的使用记录和收藏。')
              .fontSize(13.5)
              .fontColor(this.palette.inkSecondary)
              .width('100%')
            Row({ space: 10 }) {
              Row().layoutWeight(1)
              Text('取消')
                .fontSize(14)
                .fontColor(this.palette.inkSecondary)
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .onClick(() => {
                  this.removingApp = null;
                })
              Text('移除')
                .fontSize(14)
                .fontWeight(600)
                .fontColor(this.palette.dangerText)
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .onClick(() => {
                  const targetUrl: string = this.removingApp !== null ? this.removingApp.url : '';
                  const remaining: SavedMiniApp[] = [];
                  for (let i = 0; i < this.entries.length; i++) {
                    if (this.entries[i].url !== targetUrl) {
                      remaining.push(this.entries[i]);
                    }
                  }
                  this.entries = MiniAppLibrary.save(this.ownerUsername, remaining);
                  this.removingApp = null;
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          .width('84%')
          .constraintSize({ maxWidth: 360 })
          .padding({ left: 20, right: 20, top: 18, bottom: 16 })
          .borderRadius(18)
          .backgroundColor(this.palette.cardSurface)
          .border({ width: 0.7, color: this.palette.hairline })
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
  }
}
