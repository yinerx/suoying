// 多行卡片网格，移植自 SwitcherViews.swift 的 CardGridView：
// 行列拆法与每行居中偏移由宿主（PanelGeometry）算好；超出屏幕高度时纵向滚动，上下边缘按滚动位置渐隐。
// 选中光晕是网格的最底层，卡片永远画在它上面。

import { computed, effect, Scroll, signal, untracked, View, type ScrollRef } from "nsh";
import * as Motion from "./motion";
import { Detail, type Palette } from "./palette";
import { cardOrigin, rowOf, type SwitcherState } from "./protocol";
import { SelectionHalo } from "./surfaces";
import { WindowCard } from "./WindowCard";

type GridProps = { state: () => SwitcherState; palette: () => Palette };

export function CardGrid(props: GridProps) {
  const layout = () => props.state().layout;
  return (
    <View style={{ height: layout().gridViewportHeight }}>
      {() => (layout().scrolls ? untracked(() => <ScrollingGrid {...props} />) : untracked(() => <GridContent {...props} />))}
    </View>
  );
}

/** 卡片与光晕。卡片只在窗口列表（id 序列）变化时重建，选中项变化只更新样式，过渡动画才连贯。 */
function GridContent(props: GridProps) {
  const ids = computed(() => props.state().items.map((item) => item.id).join("\n"));
  const appearance = () => props.state().appearance;
  const dims = () => props.state().dimensions;
  const haloFrame = () => {
    const state = props.state();
    if (!state.appearance.selectionHalo || state.selection == null) return null;
    const origin = cardOrigin(state, state.selection);
    return origin && { ...origin, width: dims().cardWidth, height: dims().cardHeight };
  };

  return (
    <View style={{ width: props.state().layout.contentWidth, height: props.state().layout.gridContentHeight }}>
      <SelectionHalo
        palette={props.palette}
        appearance={appearance}
        frame={haloFrame}
        transition={() => Motion.selection(appearance(), "transform")}
      />
      {() => {
        ids();
        return untracked(() =>
          props.state().items.map((_, index) => (
            <WindowCard
              index={index}
              state={props.state}
              palette={props.palette}
              x={() => cardOrigin(props.state(), index)?.x ?? 0}
              y={() => cardOrigin(props.state(), index)?.y ?? 0}
            />
          )),
        );
      }}
    </View>
  );
}

/** 纵向滚动：键盘挑选时把选中行滚到中间；鼠标悬停改写的选中项不滚（宿主给 scrollToSelection=false）。 */
function ScrollingGrid(props: GridProps) {
  let scroll: ScrollRef | undefined;
  const offset = signal(0);
  const layout = () => props.state().layout;
  const dims = () => props.state().dimensions;
  const fadesTop = () => offset() > 0.5;
  const fadesBottom = () => offset() < layout().gridContentHeight - layout().gridViewportHeight - 0.5;
  const mask = () => {
    const top = fadesTop() ? "transparent" : "black";
    const bottom = fadesBottom() ? "transparent" : "black";
    const edge = Detail.scrollFadeLength;
    const height = layout().gridViewportHeight;
    return `linear-gradient(to bottom, ${top} 0px, black ${edge}px, black ${height - edge}px, ${bottom} ${height}px)`;
  };

  effect(() => {
    const state = props.state();
    if (!state.scrollToSelection || state.selection == null) return;
    const row = rowOf(state, state.selection);
    if (row === null || !scroll) return;
    const center = dims().gridVerticalInset + row * (dims().cardHeight + dims().rowSpacing) + dims().cardHeight / 2;
    const y = Math.max(0, Math.min(center - layout().gridViewportHeight / 2, layout().gridContentHeight - layout().gridViewportHeight));
    scroll.scrollTo({ y, animated: !state.appearance.reducedMotion });
  });

  return (
    <Scroll
      ref={(ref: ScrollRef) => (scroll = ref)}
      onScroll={(e) => offset.set(e.offset.y)}
      scrollEventThrottle={16}
      style={{ height: layout().gridViewportHeight, maskImage: mask(), transitionProperty: "mask-image", transitionDuration: 120 }}
    >
      <GridContent {...props} />
    </Scroll>
  );
}
