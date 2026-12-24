// @contract
// Owned state:    BackNavigationBridge.stack, ReaderDwellReadTracker.readByTopic/tick (writes APP_STORAGE_READER_DWELL_TICK)
// Inputs/Events:  shouldUseWideSplitLayout, computeSplitPaneBoundsVp, WebModalRequest, BackNavigationBridge, ReaderDwellReadTracker
// Forbidden:      ArkUI component rendering or business network/session state
// Log tag:        [harmony.layout_metrics]
// Targeted test:  bash scripts/run_harmony_tests.sh --local

import { APP_STORAGE_READER_DWELL_TICK, WebModalMode } from './ScrollPhysics';
export * from './ScrollPhysics';

export const DEFAULT_MOBILE_SPLIT_FRACTION: number = 0.5;
export const MIN_SPLIT_PANE_FRACTION: number = 0.28;
export const MAX_SPLIT_PANE_FRACTION: number = 0.62;
export const MIN_LEFT_PANE_WIDTH_VP: number = 280;
export const MIN_RIGHT_PANE_WIDTH_VP: number = 320;
export const FOLDABLE_COMPACT_MIN_LEFT_PANE_WIDTH_VP: number = 248;
export const FOLDABLE_COMPACT_MIN_RIGHT_PANE_WIDTH_VP: number = 284;
export const DUAL_FOLD_INNER_MIN_WIDTH_VP: number = 700;
export const DUAL_FOLD_INNER_MIN_HEIGHT_VP: number = 480;
export const WIDE_LANDSCAPE_MIN_WIDTH_VP: number = 840;
export const DUAL_FOLD_MAX_PORTRAIT_ASPECT_RATIO: number = 1.42;

export const COLLAPSED_FEED_MAX_WIDTH_VP: number = 820;
export const CENTERED_READER_MAX_WIDTH_VP: number = 860;
export const FLOATING_DOCK_HEIGHT_VP: number = 57;
export const FLAT_DOCK_HEIGHT_VP: number = 59;
export const FLOATING_DOCK_TOP_GAP_VP: number = 6;
export const DOCK_BOTTOM_GAP_VP: number = 10;

export function floatingDockClearanceVp(bottomAvoidVp: number, flat: boolean): number {
  return Math.max(0, bottomAvoidVp) + (flat ? FLAT_DOCK_HEIGHT_VP :
    FLOATING_DOCK_HEIGHT_VP + FLOATING_DOCK_TOP_GAP_VP + DOCK_BOTTOM_GAP_VP);
}

export function readerControlsBottomVp(bottomAvoidVp: number, stackedDockVp: number): number {
  const systemBottom: number = Math.max(0, bottomAvoidVp) + DOCK_BOTTOM_GAP_VP;
  return stackedDockVp > 0 ? Math.max(systemBottom, stackedDockVp + 8) : systemBottom;
}

export function readerViewportBottomVp(controlsBottomVp: number, measuredControlsHeightVp: number,
  dockClearanceVp: number, keyboardVisible: boolean): number {
  if (keyboardVisible) {
    return 0;
  }
  return Math.max(dockClearanceVp, controlsBottomVp + Math.max(48, measuredControlsHeightVp)) + 6;
}

export function pinnedDrawerWidthVp(available: number, left: number, collapsed: boolean): number {
  return Math.max(0, Math.min(available, collapsed ? COLLAPSED_FEED_MAX_WIDTH_VP : left));
}

export class SplitPaneBounds {
  minLeftVp: number;
  maxLeftVp: number;

  constructor(minLeftVp: number, maxLeftVp: number) {
    this.minLeftVp = minLeftVp;
    this.maxLeftVp = maxLeftVp;
  }
}

// ArkUI RESIZE already removes the keyboard from the measured viewport.
export function chatBottomInsetVp(keyboardVp: number, bottomVp: number, spacingVp: number): number {
  return keyboardVp > 0 ? 8 : Math.max(0, bottomVp) + spacingVp;
}

export function shouldUseWideSplitLayout(widthVp: number, heightVp: number): boolean {
  if (!Number.isFinite(widthVp) || !Number.isFinite(heightVp) || widthVp <= 0 || heightVp <= 0) {
    return false;
  }
  // 1) 所有竖屏状态（heightVp > widthVp，含 Pura X / Pura X Max 阔折叠展开竖屏、Mate X5/X6/X7 展开竖屏、平板竖屏）一律保持直板单栏展示；
  // 2) 横屏或方屏状态必须同时满足宽度 >= 700vp（确保左右双栏每栏 >= ~350vp）且高度 >= 480vp（排除直板机横屏 844x390 及 6.3" 小阔折叠矮胖横屏 ~675x425）。
  if (heightVp > widthVp) {
    return false;
  }
  return widthVp >= DUAL_FOLD_INNER_MIN_WIDTH_VP && heightVp >= DUAL_FOLD_INNER_MIN_HEIGHT_VP;
}

export function clampSplitPaneFraction(raw: number): number {
  if (!Number.isFinite(raw)) {
    return DEFAULT_MOBILE_SPLIT_FRACTION;
  }
  return Math.max(MIN_SPLIT_PANE_FRACTION, Math.min(MAX_SPLIT_PANE_FRACTION, raw));
}

export function computeSplitPaneBoundsVp(availableContentWidthVp: number): SplitPaneBounds {
  const isCompactFoldableInner: boolean = availableContentWidthVp < 700;
  const baseMinLeft: number = isCompactFoldableInner ? FOLDABLE_COMPACT_MIN_LEFT_PANE_WIDTH_VP : MIN_LEFT_PANE_WIDTH_VP;
  const baseMinRight: number = isCompactFoldableInner ? FOLDABLE_COMPACT_MIN_RIGHT_PANE_WIDTH_VP : MIN_RIGHT_PANE_WIDTH_VP;
  const usable: number = Math.max(baseMinLeft, availableContentWidthVp - 1);
  const minLeft: number = Math.min(baseMinLeft, usable * 0.45);
  const maxLeft: number = Math.max(minLeft, usable - baseMinRight);
  return new SplitPaneBounds(minLeft, maxLeft);
}

export function computeSplitPaneLeftWidthVp(availableContentWidthVp: number, fraction: number): number {
  const bounds: SplitPaneBounds = computeSplitPaneBoundsVp(availableContentWidthVp);
  const usable: number = Math.max(bounds.minLeftVp, availableContentWidthVp - 1);
  const desired: number = usable * clampSplitPaneFraction(fraction);
  return Math.max(bounds.minLeftVp, Math.min(bounds.maxLeftVp, desired));
}

export function computeUpdatedSplitFractionAfterDrag(
  availableContentWidthVp: number,
  currentLeftWidthVp: number,
  dragDeltaVp: number
): number {
  const bounds: SplitPaneBounds = computeSplitPaneBoundsVp(availableContentWidthVp);
  const usable: number = Math.max(bounds.minLeftVp, availableContentWidthVp - 1);
  if (usable <= 0) {
    return DEFAULT_MOBILE_SPLIT_FRACTION;
  }
  const nextLeft: number = Math.max(bounds.minLeftVp, Math.min(bounds.maxLeftVp, currentLeftWidthVp + dragDeltaVp));
  return clampSplitPaneFraction(nextLeft / usable);
}

export class WebModalRequest {
  mode: WebModalMode;
  title: string;
  url: string;

  constructor(mode: WebModalMode, title: string, url: string) {
    this.mode = mode;
    this.title = title;
    this.url = url;
  }
}

class BackInterceptorEntry {
  id: number;
  layer: number;
  handler: () => boolean;

  constructor(id: number, handler: () => boolean, layer: number = 0) {
    this.id = id;
    this.layer = layer;
    this.handler = handler;
  }
}

/**
 * 分层返回拦截栈（对齐 Android `BackNavigationBridge`，支持 Z-order 分层防错关底层弹窗）：
 * - layer 100: WebModalOverlay
 * - layer 80: ImageLightboxOverlay
 * - layer 70: ComposerOverlay
 * - layer 60: PublicUserCardOverlay
 * - layer 10 (默认): TopicDetailView / MessagesTabView / ProfileTabView 内部子浮层
 */
export class BackNavigationBridge {
  private static nextId: number = 1;
  private static stack: BackInterceptorEntry[] = [];

  static register(handler: () => boolean, layer: number = 10): number {
    const id: number = BackNavigationBridge.nextId++;
    BackNavigationBridge.stack.push(new BackInterceptorEntry(id, handler, layer));
    return id;
  }

  static unregister(id: number): void {
    if (id <= 0) {
      return;
    }
    const next: BackInterceptorEntry[] = [];
    for (let i = 0; i < BackNavigationBridge.stack.length; i++) {
      if (BackNavigationBridge.stack[i].id !== id) {
        next.push(BackNavigationBridge.stack[i]);
      }
    }
    BackNavigationBridge.stack = next;
  }

  static tryDispatchAtLayer(layer: number): boolean {
    for (let i = BackNavigationBridge.stack.length - 1; i >= 0; i--) {
      if (BackNavigationBridge.stack[i].layer === layer && BackNavigationBridge.stack[i].handler()) {
        return true;
      }
    }
    return false;
  }

  static tryDispatch(): boolean {
    for (let i = BackNavigationBridge.stack.length - 1; i >= 0; i--) {
      if (BackNavigationBridge.stack[i].handler()) {
        return true;
      }
    }
    return false;
  }

  static clear(): void {
    BackNavigationBridge.stack = [];
  }
}

export class ReaderDwellReadTracker {
  private static readByTopic: Map<number, Set<number>> = new Map<number, Set<number>>();
  private static tick: number = 0;

  static markFloorRead(topicId: number, postNumber: number): boolean {
    if (topicId <= 0 || postNumber <= 0) {
      return false;
    }
    let floors: Set<number> | undefined = ReaderDwellReadTracker.readByTopic.get(topicId);
    if (floors === undefined) {
      if (ReaderDwellReadTracker.readByTopic.size >= 16) {
        const oldestKey: number | undefined = ReaderDwellReadTracker.readByTopic.keys().next().value;
        if (oldestKey !== undefined) {
          ReaderDwellReadTracker.readByTopic.delete(oldestKey);
        }
      }
      floors = new Set<number>();
      ReaderDwellReadTracker.readByTopic.set(topicId, floors);
    }
    if (floors.has(postNumber)) {
      return false;
    }
    floors.add(postNumber);
    ReaderDwellReadTracker.tick += 1;
    try {
      AppStorage.setOrCreate(APP_STORAGE_READER_DWELL_TICK, ReaderDwellReadTracker.tick);
    } catch (_err) {
      // Ignore missing AppStorage setter in isolated Node test doubles.
    }
    return true;
  }

  static isFloorRead(topicId: number, postNumber: number): boolean {
    const floors: Set<number> | undefined = ReaderDwellReadTracker.readByTopic.get(topicId);
    return floors !== undefined && floors.has(postNumber);
  }

  static resetTopic(topicId: number): void {
    if (topicId > 0) {
      ReaderDwellReadTracker.readByTopic.delete(topicId);
    }
  }

  static clearAll(): void {
    ReaderDwellReadTracker.readByTopic.clear();
    ReaderDwellReadTracker.tick += 1;
    try {
      AppStorage.setOrCreate(APP_STORAGE_READER_DWELL_TICK, ReaderDwellReadTracker.tick);
    } catch (_err) {
      // Ignore missing AppStorage setter in isolated Node test doubles.
    }
  }
}
