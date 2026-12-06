// 「宣纸与朱砂」配色，移植自 App/Sources/App/Theme.swift（Theme + InkPalette）。
// 颜色值逐项对应 SwiftUI 版；视图里只读这里，不散落颜色判断。

import type { Appearance } from "./protocol";

type RGB = readonly [number, number, number];

const rgb = (r: number, g: number, b: number): RGB => [Math.round(r * 255), Math.round(g * 255), Math.round(b * 255)];
const rgba = ([r, g, b]: RGB, alpha = 1) => `rgba(${r}, ${g}, ${b}, ${Number(alpha.toFixed(3))})`;

const WHITE: RGB = [255, 255, 255];
const BLACK: RGB = [0, 0, 0];

export const Theme = {
  cinnabar: rgb(0.8, 0.25, 0.18),
  cinnabarHighlight: rgb(0.93, 0.4, 0.31),
  paperLight: rgb(0.97, 0.95, 0.91),
  paperDark: rgb(0.11, 0.11, 0.12),
  silkGlassTint: rgb(0.98, 0.97, 0.94),
  inkGlassTint: rgb(0.11, 0.1, 0.11),
  silkCore: rgb(0.98, 0.96, 0.92),
  inkCore: rgb(0.09, 0.09, 0.1),
  inkPrimary: rgb(0.09, 0.1, 0.11),
  inkSecondary: rgb(0.14, 0.15, 0.18),

  panelCorner: 22,
  glassPanelCorner: 30,
  thumbCorner: 12,
  /** 选中光晕比卡片外扩的距离。 */
  haloInset: 8,
  /** 凝实芯离托盘边缘的距离与羽化半径。 */
  coreInset: 16,
  coreFeather: 14,
} as const;

/** 只在视图内部使用的细节尺寸（不影响窗口大小，所以不从宿主下发）。 */
export const Detail = {
  spotlightIconSize: 30,
  cornerIconSize: 22,
  cornerIconPadding: 2.5,
  cornerIconRadius: 7,
  thumbBadgeInset: 8,
  placeholderIconSize: 60,
  scrollFadeLength: 14,
} as const;

export type Shadow = { color: string; radius: number; y: number };

/** 与 SwiftUI 的 `InkPalette` 相同的一套墨色。 */
export function palette(appearance: Appearance) {
  const dark = appearance.dark;
  const contrast = appearance.increasedContrast;
  const glass = appearance.surface === "glass";
  const primary: RGB = dark ? WHITE : Theme.inkPrimary;
  const primaryAlpha = dark ? 0.94 : 1;
  const unselectedTitleAlpha = primaryAlpha * (contrast ? 0.92 : 0.72);
  const strongBase: RGB = dark ? WHITE : Theme.inkPrimary;

  return {
    dark,
    primaryText: rgba(primary, primaryAlpha),
    secondaryText: dark
      ? rgba(WHITE, contrast ? 0.82 : 0.64)
      : contrast
        ? rgba(Theme.inkPrimary, 0.82)
        : rgba(Theme.inkSecondary, 0.64),
    unselectedTitle: rgba(primary, unselectedTitleAlpha),
    selectedTitle: dark ? rgba(WHITE) : rgba(primary, unselectedTitleAlpha),
    accent: rgba(dark ? Theme.cinnabarHighlight : Theme.cinnabar),

    paper: rgba(dark ? Theme.paperDark : Theme.paperLight),
    paperStroke: rgba(dark ? WHITE : BLACK, contrast ? 0.45 : 0.12),
    glassTint: dark ? rgba(Theme.inkGlassTint, 0.18) : rgba(Theme.silkGlassTint, 0.1),
    coreFill: rgba(
      dark ? Theme.inkCore : Theme.silkCore,
      contrast ? (dark ? 0.78 : 0.72) : dark ? 0.55 : 0.5,
    ),
    glassOutline: rgba(strongBase, dark ? 0.55 : 0.4),
    glassOutlineWidth: 1.5,
    haloTint: rgba(WHITE, dark ? 0.06 : 0.12),
    rule: rgba(strongBase, contrast ? 0.36 : 0.14),

    thumbWell: dark ? rgba(WHITE, 0.07) : rgba(BLACK, 0.05),
    thumbHairline: thumbHairline(glass, dark, contrast),
    selectedThumbShadow: { color: rgba(Theme.cinnabar, 0.2), radius: 12, y: 4 } as Shadow,
    unselectedThumbShadow: (glass
      ? { color: rgba(BLACK, dark ? 0.28 : 0.12), radius: 6, y: 3 }
      : { color: rgba(BLACK, 0.08), radius: 4, y: 1.5 }) as Shadow,

    tagFill: rgba(strongBase, 0.08),
    tagStroke: rgba(strongBase, contrast ? 0.4 : 0.14),
    emptyCardFill: dark ? rgba(WHITE, 0.06) : rgba(BLACK, 0.035),
  };
}

export type Palette = ReturnType<typeof palette>;

function thumbHairline(glass: boolean, dark: boolean, contrast: boolean): string {
  if (!glass) return rgba(dark ? WHITE : BLACK, contrast ? 0.45 : 0.12);
  if (dark) return rgba(WHITE, contrast ? 0.6 : 0.16);
  return rgba(BLACK, contrast ? 0.4 : 0.1);
}

/** SwiftUI 的 `.shadow(radius:)` 是高斯半径，CSS 的模糊长度约为它的两倍。 */
export function boxShadow(shadow: Shadow): string {
  return `0px ${shadow.y}px ${shadow.radius * 2}px ${shadow.color}`;
}
