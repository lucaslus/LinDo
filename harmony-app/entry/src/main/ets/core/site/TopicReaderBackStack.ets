import { TopicSummary } from '../model/LinuxDoModels';

/**
 * 阅读器跨帖跳转后退栈（最多保留 10 层，同帖去重并 LIFO 回退滚动位置/筛选视图/来源抽屉）。
 * 对齐 Android `CommunityCustomization.kt` `TopicReaderBackStack`（v1.1.64-beta.2）。
 */
export class TopicBackStackEntry {
  summary: TopicSummary;
  scrollIndex: number;
  scrollOffset: number;
  filterMode: string;
  floor: number;
  returnSource: string;

  constructor(
    summary: TopicSummary,
    scrollIndex: number = 0,
    scrollOffset: number = 0,
    filterMode: string = 'all',
    floor: number = 0,
    returnSource: string = ''
  ) {
    this.summary = summary;
    this.scrollIndex = Math.max(0, scrollIndex);
    this.scrollOffset = Math.max(0, scrollOffset);
    this.filterMode = filterMode.length > 0 ? filterMode : 'all';
    this.floor = Math.max(0, floor);
    this.returnSource = returnSource;
  }
}

export class TopicReaderBackStack {
  private readonly maxDepth: number;
  private entries: TopicBackStackEntry[] = [];

  constructor(maxDepth: number = 10) {
    this.maxDepth = Math.max(1, Math.floor(maxDepth));
  }

  get isNotEmpty(): boolean {
    return this.entries.length > 0;
  }

  get size(): number {
    return this.entries.length;
  }

  push(entry: TopicBackStackEntry): void {
    const next: TopicBackStackEntry[] = [];
    for (let i = 0; i < this.entries.length; i++) {
      if (this.entries[i].summary.id !== entry.summary.id) {
        next.push(this.entries[i]);
      }
    }
    while (next.length >= this.maxDepth) {
      next.shift();
    }
    next.push(entry);
    this.entries = next;
  }

  pop(): TopicBackStackEntry | null {
    if (this.entries.length === 0) {
      return null;
    }
    const popped: TopicBackStackEntry | undefined = this.entries.pop();
    return popped !== undefined ? popped : null;
  }

  clear(): void {
    this.entries = [];
  }

  removeTopic(topicId: number): void {
    const next: TopicBackStackEntry[] = [];
    for (let i = 0; i < this.entries.length; i++) {
      if (this.entries[i].summary.id !== topicId) {
        next.push(this.entries[i]);
      }
    }
    this.entries = next;
  }

  topicIds(): Set<number> {
    const ids: Set<number> = new Set<number>();
    for (let i = 0; i < this.entries.length; i++) {
      ids.add(this.entries[i].summary.id);
    }
    return ids;
  }
}
