export interface KeyedListEntry {
  readonly renderKey: string;
}

/**
 * 严格 ArkTS 增量同步 `IDataSource`：
 * - 内容签名未变化时零通知；
 * - 尾部追加优先派发 `onDataChange` + `onDataAdd`，保留已挂载列表项复用；
 * - 小范围局部字段变更精确派发 `onDataChange`，其余场景回退 `onDataReloaded`。
 */
export class BasicListDataSource<T extends KeyedListEntry> implements IDataSource {
  private items: T[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): T {
    return this.items[index];
  }

  getItems(): T[] {
    return this.items;
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const idx: number = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }

  sync(nextItems: T[]): void {
    const prev: T[] = this.items;
    const prevLen: number = prev.length;
    const nextLen: number = nextItems.length;

    if (prevLen === nextLen) {
      const changed: number[] = [];
      for (let i = 0; i < nextLen; i++) {
        if (prev[i].renderKey !== nextItems[i].renderKey) {
          changed.push(i);
          if (changed.length > 8) {
            break;
          }
        }
      }
      this.items = nextItems;
      if (changed.length === 0) {
        return;
      }
      if (changed.length <= 8) {
        for (let ci = 0; ci < changed.length; ci++) {
          this.notifyDataChange(changed[ci]);
        }
        return;
      }
      this.notifyDataReloaded();
      return;
    }

    if (nextLen > prevLen && prevLen > 0) {
      let prefixMatch: boolean = true;
      for (let i = 0; i < prevLen - 1; i++) {
        if (prev[i].renderKey !== nextItems[i].renderKey) {
          prefixMatch = false;
          break;
        }
      }
      if (prefixMatch) {
        const lastPrevChanged: boolean = prev[prevLen - 1].renderKey !== nextItems[prevLen - 1].renderKey;
        this.items = nextItems;
        if (lastPrevChanged) {
          this.notifyDataChange(prevLen - 1);
        }
        for (let i = prevLen; i < nextLen; i++) {
          this.notifyDataAdd(i);
        }
        return;
      }
    }

    this.items = nextItems;
    this.notifyDataReloaded();
  }

  private notifyDataReloaded(): void {
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }

  private notifyDataAdd(index: number): void {
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataAdd(index);
    }
  }

  private notifyDataChange(index: number): void {
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataChange(index);
    }
  }
}
