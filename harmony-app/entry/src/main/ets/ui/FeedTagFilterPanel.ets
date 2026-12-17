import { KeyCode } from '@kit.InputKit';
import { LengthMetrics } from '@kit.ArkUI';
import { SearchTagItem, TopicSummary } from '../core/model/LinuxDoModels';
import { ArkWebApiBridge } from '../core/network/ArkWebApiBridge';
import { DiscourseClient, TagChoices } from '../core/network/DiscourseClient';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, resolveOfficialTagVisual, TagVisualSpec, withHexAlpha } from '../core/theme/LinDoPalette';
import { LinDoIcon } from './components/LinDoIcons';

const CURATED: string[] = ['人工智能', 'OpenAI', 'Claude', 'Docker', 'Linux', '开源项目',
  'Cursor', 'DeepSeek', 'VPS', '自建服务', '纯水', '福利', '抽奖'];

export function cleanFeedTag(raw: string): string {
  return raw.trim().replace(/^#+/, '').trim();
}

// 按当前列表中的出现次数排列。用户输入时再补充服务器结果，避免展开面板触发网络访问。
export function localTagPool(topics: TopicSummary[]): string[] {
  const names: Map<string, string> = new Map<string, string>();
  const counts: Map<string, number> = new Map<string, number>();
  for (const topic of topics) {
    for (const raw of topic.tags) {
      const name: string = cleanFeedTag(raw);
      const key: string = name.toLowerCase();
      if (!key) {
        continue;
      }
      if (!names.has(key)) {
        names.set(key, name);
      }
      counts.set(key, (counts.get(key) ?? 0) + 1);
    }
  }
  const pool: string[] = Array.from(names.values());
  pool.sort((a: string, b: string) => (counts.get(b.toLowerCase()) ?? 0) - (counts.get(a.toLowerCase()) ?? 0));
  for (const tag of CURATED) {
    if (!names.has(tag.toLowerCase())) {
      pool.push(tag);
    }
  }
  return pool;
}

export function feedTagSuggestions(pool: string[], remote: SearchTagItem[], query: string): SearchTagItem[] {
  const q: string = cleanFeedTag(query).toLowerCase();
  const fromServer: Map<string, SearchTagItem> = new Map<string, SearchTagItem>();
  if (q.length > 0) {
    for (const item of remote) {
      const name: string = cleanFeedTag(item.name);
      const key: string = name.toLowerCase();
      if (key.length > 0 && !fromServer.has(key)) {
        fromServer.set(key, new SearchTagItem(name, Math.max(0, item.count)));
      }
    }
  }
  const matched: string[] = pool.filter((name: string) => name.toLowerCase().includes(q));
  if (q.length > 0) {
    matched.sort((a: string, b: string) =>
      Number(b.toLowerCase().startsWith(q)) - Number(a.toLowerCase().startsWith(q)));
  }
  const result: SearchTagItem[] = [];
  for (const name of matched.slice(0, 24)) {
    const key: string = name.toLowerCase();
    result.push(new SearchTagItem(name, fromServer.get(key)?.count ?? 0));
    fromServer.delete(key);
  }
  return result.concat(Array.from(fromServer.values())).slice(0, 24);
}

@Component
export struct FeedTagFilterPanel {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop selectedTag: string = '';
  @Prop @Watch('reloadPool') topics: TopicSummary[] = [];
  @Prop maxFlowHeight: number = 188;
  onSubmitTag: (value: string) => void = () => {};
  onDismiss: () => void = () => {};
  @State private draft: string = '';
  @State private query: string = '';
  @State private suggestions: SearchTagItem[] = [];
  private pool: string[] = [];
  private remote: SearchTagItem[] = [];
  private timer: number = -1;
  private generation: number = 0;
  @State private composing: boolean = false;

  aboutToAppear(): void {
    this.draft = cleanFeedTag(this.selectedTag);
    this.reloadPool();
  }

  aboutToDisappear(): void {
    this.cancelSearch();
  }

  private reloadPool(): void {
    this.pool = localTagPool(this.topics);
    this.suggestions = feedTagSuggestions(this.pool, this.remote, this.query);
  }

  private cancelSearch(): void {
    this.generation++;
    if (this.timer >= 0) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
  }

  private edit(value: string): void {
    this.composing = false;
    this.draft = value;
    this.cancelSearch();
    this.query = cleanFeedTag(value);
    this.remote = [];
    this.suggestions = feedTagSuggestions(this.pool, this.remote, this.query);
    if (this.query.length === 0) {
      return;
    }
    const gen: number = this.generation;
    const session: number = ArkWebApiBridge.shared().getSessionGen();
    this.timer = setTimeout(async () => {
      this.timer = -1;
      if (gen !== this.generation || session !== ArkWebApiBridge.shared().getSessionGen()) {
        return;
      }
      try {
        const choices: TagChoices | null = await DiscourseClient.searchTags(this.query, 0, [], true);
        if (choices && gen === this.generation && session === ArkWebApiBridge.shared().getSessionGen()) {
          this.remote = choices.browseOptions;
          this.suggestions = feedTagSuggestions(this.pool, this.remote, this.query);
        }
      } catch (_) {
        // 静默搜索失败仍保留本地建议和直接浏览。
      }
    }, 300);
  }

  private selected(tag: string): boolean {
    return cleanFeedTag(this.selectedTag).toLowerCase() === tag.toLowerCase();
  }

  private submit(value: string): void {
    const tag: string = cleanFeedTag(value);
    if (tag.length === 0) {
      return;
    }
    if (this.selected(tag)) {
      this.onDismiss();
    } else {
      this.onSubmitTag(tag);
    }
  }

  @Builder
  private option(item: SearchTagItem, visual: TagVisualSpec) {
    Row({ space: 4 }) {
      LinDoIcon({ name: visual.iconName, sizeVp: visual.isFallback ? 10 : 11.5,
        color: visual.isFallback ? (this.selected(item.name) ? this.palette.activeChipText : this.palette.inkTertiary) : visual.colorHex })
      Text(item.name)
        .fontSize(12.5).fontWeight(this.selected(item.name) ? 600 : FontWeight.Medium)
        .fontColor(this.selected(item.name) ? this.palette.activeChipText : this.palette.inkSecondary)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
      if (item.count > 0) {
        Text(item.count.toString()).fontSize(11).fontColor(this.palette.inkTertiary)
      }
    }
    .constraintSize({ minHeight: 30, maxWidth: '100%' })
    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
    .borderRadius(this.palette.isLightweight ? 0 : 16)
    .backgroundColor(this.selected(item.name) ? this.palette.tonalPill : this.palette.cardSurface)
    .border({ width: 0.5, color: this.selected(item.name) ? withHexAlpha(this.palette.brandGold, '80') : this.palette.hairline })
    .accessibilityDescription(this.selected(item.name) ? '已选中' : '')
    .onClick(() => this.submit(item.name))
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Row({ space: 6 }) {
          LinDoIcon({ name: 'FaTag', sizeVp: 12, color: this.palette.inkTertiary })
          TextInput({ text: this.draft, placeholder: '输入或搜索标签名' })
            .id('feed_tag_input')
            .selectAll(true)
            .layoutWeight(1).height(34).fontSize(13).fontWeight(FontWeight.Medium)
            .fontColor(this.palette.inkPrimary).placeholderColor(this.palette.inkTertiary)
            .backgroundColor(Color.Transparent).padding(0).caretColor(this.palette.brandGold)
            .enterKeyType(EnterKeyType.Search)
            .onAppear(() => {
              this.getUIContext().getFocusController().requestFocus('feed_tag_input');
            })
            .onChange((value: string, preview?: PreviewText) => {
              this.composing = (preview?.value.length ?? 0) > 0;
              if (!this.composing) {
                this.edit(value);
              }
            })
            .onSubmit(() => {
              if (!this.composing) {
                this.submit(this.draft);
              }
            })
            .onKeyEvent((e: KeyEvent) => {
              if (e.type === KeyType.Down && e.keyCode === KeyCode.KEYCODE_ESCAPE && !this.composing) {
                this.onDismiss();
                e.stopPropagation();
              }
            })
          if (this.draft.length > 0) {
            Stack() {
              LinDoIcon({ name: 'Close', sizeVp: 12, color: this.palette.inkTertiary })
            }
            .width(22).height(22).accessibilityText('清空标签输入').onClick(() => this.edit(''))
          }
        }
        .layoutWeight(1).height(34).padding({ left: 9, right: 9 })
        .borderRadius(this.palette.isLightweight ? 0 : 8)
        .backgroundColor(this.palette.cardSurface).border({ width: 0.5, color: this.palette.hairline })
        Text('浏览')
          .fontSize(13).fontWeight(600).height(34).padding({ left: 12, right: 12 })
          .borderRadius(this.palette.isLightweight ? 0 : 8)
          .fontColor(cleanFeedTag(this.draft) ? this.palette.onAccent : this.palette.inkTertiary)
          .backgroundColor(cleanFeedTag(this.draft) ? this.palette.brandGold : this.palette.cardSurface)
          .border({ width: 0.5, color: cleanFeedTag(this.draft) ? Color.Transparent : this.palette.hairline })
          .enabled(!this.composing && cleanFeedTag(this.draft).length > 0)
          .onClick(() => this.submit(this.draft))
      }
      .width('100%')

      Row() {
        Text(this.query ? '匹配标签' : '当前与热门标签').fontSize(11.5).fontColor(this.palette.inkTertiary)
        Blank()
        if (this.selectedTag.length > 0) {
          Row({ space: 3 }) {
            LinDoIcon({ name: 'Close', sizeVp: 10.5, color: this.palette.inkSecondary })
            Text('清除标签筛选').fontSize(11.5).fontWeight(FontWeight.Medium).fontColor(this.palette.inkSecondary)
          }
          .padding({ left: 4, right: 4, top: 2, bottom: 2 }).onClick(() => this.onSubmitTag(''))
        }
      }
      .width('100%')

      if (this.suggestions.length > 0) {
        Scroll() {
          Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(7), cross: LengthMetrics.vp(7) } }) {
            ForEach(this.suggestions, (item: SearchTagItem) => {
              this.option(item, resolveOfficialTagVisual(item.name))
            }, (item: SearchTagItem) => item.name + ':' + item.count.toString())
          }.width('100%')
        }
        .width('100%').constraintSize({ maxHeight: this.maxFlowHeight }).scrollBar(BarState.Auto)
      } else {
        Text('按回车或点击「浏览」直接查看 #' + this.query)
          .width('100%').fontSize(11.5).fontColor(this.palette.inkTertiary).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .id('home_tag_filter_panel')
    .width('100%').margin({ top: 8 }).padding(10)
    .borderRadius(this.palette.isLightweight ? 0 : 12)
    .backgroundColor(this.palette.subtleSurface)
    .border({ width: 0.5, color: this.palette.hairline })
  }
}
