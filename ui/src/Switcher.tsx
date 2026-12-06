// 切换面板根视图 · 方案 C「画卷朱批」，移植自 SwitcherViews.swift 的 SwitcherView。
//
// 窗口四周留 windowMargin 的透明边（玻璃高光、投影和抬起动画不被裁）；内容区里是底子 + 聚焦栏 + 细墨线 + 卡片网格。

import { computed, untracked, View } from "nsh";
import { CardGrid } from "./CardGrid";
import { EmptyState } from "./EmptyState";
import * as Motion from "./motion";
import { palette } from "./palette";
import type { SwitcherState } from "./protocol";
import { SpotlightBar, SpotlightRule } from "./SpotlightBar";
import { GlassCore, GlassTray, PaperBackground } from "./surfaces";

export function Switcher(props: { state: () => SwitcherState }) {
  const appearance = () => props.state().appearance;
  const p = computed(() => palette(appearance()));
  const glass = computed(() => appearance().surface === "glass");
  const empty = computed(() => props.state().items.length === 0);
  const d = () => props.state().dimensions;
  const layout = () => props.state().layout;

  return (
    <View
      style={{
        position: "absolute",
        left: d().windowMargin,
        top: d().windowMargin,
        width: layout().contentWidth,
        height: layout().contentHeight,
        opacity: props.state().presented ? 1 : 0,
        ...Motion.presentation(appearance()),
      }}
    >
      {() =>
        glass()
          ? untracked(() => [<GlassTray palette={p} appearance={appearance} />, <GlassCore palette={p} size={() => ({ width: layout().contentWidth, height: layout().contentHeight })} />])
          : untracked(() => <PaperBackground palette={p} appearance={appearance} />)
      }
      {() =>
        empty()
          ? untracked(() => <EmptyState state={props.state} palette={p} />)
          : untracked(() => (
              <View style={{ flex: 1, paddingTop: d().topPadding, paddingBottom: d().bottomPadding }}>
                <SpotlightBar state={props.state} palette={p} />
                <SpotlightRule state={props.state} palette={p} />
                <CardGrid state={props.state} palette={p} />
              </View>
            ))
      }
    </View>
  );
}
