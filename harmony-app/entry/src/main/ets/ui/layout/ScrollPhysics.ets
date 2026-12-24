// @contract
// Owned state:    none (scroll physics constants & AppStorage key definitions)
// Inputs/Events:  imported by lists, reader, and ui/layout/LayoutMetrics
// Forbidden:      removing EntryAbility system AppStorage keys
// Log tag:        [harmony.scroll_physics]
// Targeted test:  bash scripts/run_harmony_tests.sh --local

export type WebModalMode = 'none' | 'login' | 'verify' | 'browse';

/**
 * HarmonyOS NEXT / ArkUI 统一滚动物理与刷新参数（对齐 Android Compose LazyColumn / OverScroller 手感）：
 * - ArkUI API 12+ 默认 friction=0.75、flingSpeedLimit=9000 vp/s，在 120Hz 旗舰屏上显得极滑过快；
 * - 统一收紧阻尼与初速上限，并在所有垂直列表/滚动容器启用 `{ alwaysEnabled: true }` 弹簧边效。
 */
export const HARMONY_LIST_FRICTION: number = 0.85;
export const HARMONY_LIST_FLING_SPEED_LIMIT: number = 7200;
export const HARMONY_LIST_CACHED_COUNT: number = 6;
export const HARMONY_READER_CACHED_COUNT: number = 2;
export const HARMONY_REFRESH_PULL_DOWN_RATIO: number = 0.55;
export const HARMONY_REFRESH_OFFSET_VP: number = 64;
export const APP_STORAGE_KEYBOARD_HEIGHT_VP: string = 'lindoKeyboardHeightVp';
export const APP_STORAGE_WINDOW_WIDTH_VP: string = 'lindoWindowWidthVp';
export const APP_STORAGE_WINDOW_HEIGHT_VP: string = 'lindoWindowHeightVp';
export const APP_STORAGE_TOP_AVOID_VP: string = 'lindoTopAvoidVp';
export const APP_STORAGE_BOTTOM_AVOID_VP: string = 'lindoBottomAvoidVp';
export const APP_STORAGE_LEFT_AVOID_VP: string = 'lindoLeftAvoidVp';
export const APP_STORAGE_RIGHT_AVOID_VP: string = 'lindoRightAvoidVp';
export const APP_STORAGE_FOLD_STATUS: string = 'lindoFoldStatus';
export const APP_STORAGE_MEDIA_RECOVERY_EPOCH: string = 'lindoMediaRecoveryEpoch';
export const APP_STORAGE_FEED_SCROLLING: string = 'lindoFeedListScrolling';
export const APP_STORAGE_READER_SCROLLING: string = 'lindoReaderListScrolling';
export const APP_STORAGE_READER_DWELL_TICK: string = 'lindoReaderDwellTick';

// Match the Android window thresholds. Narrow or tall windows stay single
// pane, and near-square unfolded windows can use two panes.
