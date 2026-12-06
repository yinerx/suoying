// 动效，对应 SwiftUI 版的 PanelMotion（SwitcherMetrics.swift）。减少动态效果时一律即时切换。

import type { Appearance } from "./protocol";

/** SwiftUI `.spring(response: 0.32, dampingFraction: 0.78)`：刚度 (2π/0.32)² ≈ 385，阻尼 2·0.78·√385 ≈ 31。 */
const SELECTION_SPRING = "spring(385, 31)";

type Transition = {
  transitionProperty?: string;
  transitionDuration?: number;
  transitionTimingFunction?: "ease-in-out" | "ease-out" | `spring(${string})`;
};

const none: Transition = {};

/** 面板出现 / 消失：0.18s ease-in-out；减少动态效果时 0.12s ease-out 淡入淡出。 */
export function presentation(appearance: Appearance): Transition {
  return appearance.reducedMotion
    ? { transitionProperty: "opacity", transitionDuration: 120, transitionTimingFunction: "ease-out" }
    : { transitionProperty: "opacity", transitionDuration: 180, transitionTimingFunction: "ease-in-out" };
}

/** 选中项变化：卡片抬起 / 缩放、光晕滑动。 */
export function selection(appearance: Appearance, property: string): Transition {
  if (appearance.reducedMotion) return none;
  return { transitionProperty: property, transitionTimingFunction: SELECTION_SPRING };
}

/** 缩略图到达时淡入 0.15s。 */
export function thumbnailFade(appearance: Appearance): Transition {
  if (appearance.reducedMotion) return none;
  return { transitionProperty: "opacity", transitionDuration: 150, transitionTimingFunction: "ease-out" };
}
