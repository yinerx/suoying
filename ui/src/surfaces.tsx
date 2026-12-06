// 面板底子：「凝露」玻璃托盘 + 凝实芯、宣纸整块底子、选中光晕。移植自 SwitcherViews.swift 的「底子」一节。
//
// macOS 26 上用系统的 Liquid Glass（glassEffect）；别的平台（Linux 预览截图）画不出玻璃，
// 用半透明底 + 细描边近似，只为看清层次，不追求还原折射。

import { platform, View } from "nsh";
import { FEATHER_REACH, featherMask } from "./feather";
import { Theme, type Palette } from "./palette";
import type { Appearance } from "./protocol";

const nativeGlass = platform.os === "macos";

/** 「凝露」托盘：一整块只带一丝染色的玻璃；只有增强对比度时补一道描边。 */
export function GlassTray(props: { palette: () => Palette; appearance: () => Appearance }) {
  return (
    <View
      style={{
        position: "absolute",
        left: 0,
        top: 0,
        right: 0,
        bottom: 0,
        borderRadius: Theme.glassPanelCorner,
        glassEffect: "regular",
        glassTintColor: props.palette().glassTint,
        backdropFilter: "blur(30px)",
        ...(nativeGlass ? {} : previewGlass(props.palette().dark, 0.42)),
        ...(props.appearance().increasedContrast
          ? { borderWidth: props.palette().glassOutlineWidth, borderColor: props.palette().glassOutline }
          : {}),
      }}
    />
  );
}

/**
 * 凝实芯：托盘内一块边缘羽化的纸色 / 墨色内容层，托住文字；芯外一圈是清透的折光边。
 * SwiftUI 版是圆角矩形 `.blur(radius: coreFeather)`；这里用两层渐变遮罩（外层横向、内层纵向）做同样的高斯羽化，
 * 因为 Mac 上普通 View 的 `filter: blur()` 不生效（见 feather.ts）。
 */
export function GlassCore(props: { palette: () => Palette; size: () => { width: number; height: number } }) {
  const sigma = Theme.coreFeather;
  const reach = FEATHER_REACH * sigma;
  const solidWidth = () => Math.max(0, props.size().width - Theme.coreInset * 2);
  const solidHeight = () => Math.max(0, props.size().height - Theme.coreInset * 2);
  return (
    <View
      importantForAccessibility="no"
      style={{
        pointerEvents: "none",
        position: "absolute",
        left: Theme.coreInset - reach,
        top: Theme.coreInset - reach,
        width: solidWidth() + reach * 2,
        height: solidHeight() + reach * 2,
        maskImage: featherMask("to right", solidWidth(), sigma),
      }}
    >
      <View
        style={{
          flex: 1,
          backgroundColor: props.palette().coreFill,
          maskImage: featherMask("to bottom", solidHeight(), sigma),
        }}
      />
    </View>
  );
}

/** 宣纸：不透明纸色整块底子 + 发丝描边 + 投影。 */
export function PaperBackground(props: { palette: () => Palette; appearance: () => Appearance }) {
  return (
    <View
      style={{
        position: "absolute",
        left: 0,
        top: 0,
        right: 0,
        bottom: 0,
        borderRadius: Theme.panelCorner,
        backgroundColor: props.palette().paper,
        borderWidth: props.appearance().increasedContrast ? 1.5 : 0.5,
        borderColor: props.palette().paperStroke,
        boxShadow: "0px 6px 32px rgba(0, 0, 0, 0.22)",
      }}
    />
  );
}

/** 选中卡片底下的一块高透玻璃：外扩 haloInset，圆角与缩略图同心；增强对比度时换 regular 玻璃并补描边。 */
export function SelectionHalo(props: {
  palette: () => Palette;
  appearance: () => Appearance;
  frame: () => { x: number; y: number; width: number; height: number } | null;
  transition: () => object;
}) {
  return (
    <View
      style={haloStyle(props)}
    />
  );
}

function haloStyle(props: {
  palette: () => Palette;
  appearance: () => Appearance;
  frame: () => { x: number; y: number; width: number; height: number } | null;
  transition: () => object;
}) {
  const frame = props.frame();
  const contrast = props.appearance().increasedContrast;
  const inset = Theme.haloInset;
  return {
    position: "absolute" as const,
    pointerEvents: "none" as const,
    // 用 transform 定位：left / top 不参与过渡，transform 才能让光晕在卡片间滑动。
    left: 0,
    top: 0,
    transform: [{ translateX: (frame?.x ?? 0) - inset }, { translateY: (frame?.y ?? 0) - inset }],
    width: (frame?.width ?? 0) + inset * 2,
    height: (frame?.height ?? 0) + inset * 2,
    opacity: frame ? 1 : 0,
    borderRadius: Theme.thumbCorner + inset,
    glassEffect: (contrast ? "regular" : "clear") as "regular" | "clear",
    glassTintColor: props.palette().haloTint,
    backdropFilter: "blur(12px)",
    ...(nativeGlass ? {} : previewGlass(props.palette().dark, 0.5)),
    ...(contrast ? { borderWidth: props.palette().glassOutlineWidth, borderColor: props.palette().glassOutline } : {}),
    ...props.transition(),
  };
}

/** 没有系统玻璃时的近似：一层半透明底 + 一道亮边。 */
function previewGlass(dark: boolean, alpha: number) {
  return {
    backgroundColor: dark ? `rgba(60, 60, 66, ${alpha})` : `rgba(255, 255, 255, ${alpha})`,
    borderWidth: 1,
    borderColor: dark ? "rgba(255, 255, 255, 0.22)" : "rgba(255, 255, 255, 0.85)",
  };
}
