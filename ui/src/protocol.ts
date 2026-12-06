// 宿主（Swift）↔ 界面（TSX）的消息格式。
// 与 Sources/SwitcherCore/SwitcherUIState.swift 一一对应；改动时两边一起改，并提升 PROTOCOL_VERSION。

export const PROTOCOL_VERSION = 1;

export type Item = {
  /** 稳定的窗口标识，用作 key。 */
  id: string;
  title: string;
  appName: string;
  /** 应用图标的本地路径（或测试里的 data: URL）。 */
  icon: string | null;
  /** 缩略图的本地路径（或测试里的 data: URL）；尚未抓到为 null。 */
  thumbnail: string | null;
  minimized: boolean;
};

export type Appearance = {
  surface: "glass" | "paper";
  dark: boolean;
  selectionHalo: boolean;
  increasedContrast: boolean;
  prefersSolidFills: boolean;
  reducedMotion: boolean;
  unselectedOpacity: number;
  unselectedSaturation: number;
  minimizedSaturation: number;
  unselectedScale: number;
  selectedScale: number;
  selectedLift: number;
  selectedStrokeWidth: number;
  unselectedStrokeWidth: number;
};

export type Row = { start: number; count: number; leadingOffset: number };

export type Layout = {
  columns: number;
  rows: Row[];
  contentWidth: number;
  contentHeight: number;
  gridViewportHeight: number;
  gridContentHeight: number;
  scrolls: boolean;
};

export type Dimensions = {
  cardWidth: number;
  thumbHeight: number;
  titleGap: number;
  titleHeight: number;
  cardHeight: number;
  cardSpacing: number;
  rowSpacing: number;
  panelPadding: number;
  gridVerticalInset: number;
  topPadding: number;
  spotlightHeight: number;
  spotlightSpacing: number;
  bottomPadding: number;
  windowMargin: number;
};

export type Strings = { empty: string; scopeAll: string; minimized: string };

export type SwitcherState = {
  version: number;
  seq: number;
  presented: boolean;
  showsScopeLabel: boolean;
  items: Item[];
  /** Swift 的 nil 编成缺省（JSONEncoder 不写 null 字段）。 */
  selection?: number | null;
  scrollToSelection: boolean;
  appearance: Appearance;
  layout: Layout;
  dimensions: Dimensions;
  strings: Strings;
};

/** 界面发回宿主的消息（nsh.json 的 capabilities.host 要列出同样的名字）。 */
export const Message = {
  ready: "ready",
  hover: "hover",
  click: "click",
  frame: "frame",
} as const;

/** 卡片在网格内容坐标里的位置（左上角）。与 SwiftUI 版一致：每行居中，行间距与网格上下余量来自 dimensions。 */
export function cardOrigin(state: SwitcherState, index: number): { x: number; y: number } | null {
  const { layout, dimensions: d } = state;
  for (const [rowIndex, row] of layout.rows.entries()) {
    if (index < row.start || index >= row.start + row.count) continue;
    const column = index - row.start;
    return {
      x: row.leadingOffset + column * (d.cardWidth + d.cardSpacing),
      y: d.gridVerticalInset + rowIndex * (d.cardHeight + d.rowSpacing),
    };
  }
  return null;
}

/** 选中项所在行（滚动跟随用）。 */
export function rowOf(state: SwitcherState, index: number): number | null {
  const found = state.layout.rows.findIndex((row) => index >= row.start && index < row.start + row.count);
  return found >= 0 ? found : null;
}

/** 选中项的合法下标；没有卡片时为 null。 */
export function activeIndex(state: SwitcherState): number | null {
  if (state.items.length === 0) return null;
  const raw = state.selection ?? 0;
  return Math.min(Math.max(raw, 0), state.items.length - 1);
}
