// 顶部「朱批聚焦栏」，移植自 SwitcherSpotlightBar.swift：
// 左侧应用图标；右侧完整标题（已收起时附小标）+「应用名 · 模式说明」（同应用模式只显示应用名）。

import { Image, Text, View } from "nsh";
import { Detail, type Palette } from "./palette";
import { activeIndex, type SwitcherState } from "./protocol";

export function SpotlightBar(props: { state: () => SwitcherState; palette: () => Palette }) {
  const item = () => {
    const index = activeIndex(props.state());
    return index === null ? undefined : props.state().items[index];
  };
  const p = () => props.palette();

  return (
    <View
      accessible
      style={{
        height: props.state().dimensions.spotlightHeight,
        paddingHorizontal: props.state().dimensions.panelPadding,
        flexDirection: "row",
        alignItems: "center",
        gap: 12,
      }}
    >
      <View
        style={{
          width: Detail.spotlightIconSize,
          height: Detail.spotlightIconSize,
          boxShadow: `0px 1.5px 6px rgba(0, 0, 0, ${p().dark ? 0.4 : 0.18})`,
        }}
      >
        {() => {
          const icon = item()?.icon;
          return icon ? (
            <Image src={icon} style={{ width: Detail.spotlightIconSize, height: Detail.spotlightIconSize }} />
          ) : null;
        }}
      </View>
      <View style={{ flex: 1, gap: 3 }}>
        <View style={{ flexDirection: "row", alignItems: "center", gap: 6 }}>
          <Text style={{ flexShrink: 1, numberOfLines: 1, fontSize: 13.5, fontWeight: 600, color: p().primaryText }}
          >
            {item()?.title ?? ""}
          </Text>
          {() => (item()?.minimized ? <MinimizedTag state={props.state} palette={props.palette} /> : null)}
        </View>
        <Text style={{ numberOfLines: 1, fontSize: 11, color: p().secondaryText }}>
          {detail(props.state(), item()?.appName ?? "")}
        </Text>
      </View>
    </View>
  );
}

function detail(state: SwitcherState, appName: string): string {
  return state.showsScopeLabel ? `${appName} · ${state.strings.scopeAll}` : appName;
}

/** 聚焦栏标题旁的轻胶囊小标「已收起」。 */
function MinimizedTag(props: { state: () => SwitcherState; palette: () => Palette }) {
  return (
    <View
      style={{
        paddingHorizontal: 6,
        paddingVertical: 1.5,
        borderRadius: 999,
        backgroundColor: props.palette().tagFill,
        borderWidth: 0.6,
        borderColor: props.palette().tagStroke,
      }}
    >
      <Text style={{ fontSize: 10, fontWeight: 500, color: props.palette().secondaryText }}>
        {props.state().strings.minimized}
      </Text>
    </View>
  );
}

/** 聚焦栏与网格之间的一道细墨线，两端渐隐，像画卷的界栏。 */
export function SpotlightRule(props: { state: () => SwitcherState; palette: () => Palette }) {
  const color = () => props.palette().rule;
  return (
    <View
      style={{
        height: props.state().dimensions.spotlightSpacing,
        paddingHorizontal: props.state().dimensions.panelPadding,
        justifyContent: "center",
      }}
    >
      <View
        style={{
          height: 0.75,
          backgroundImage: `linear-gradient(to right, transparent, ${color()} 25%, ${color()} 75%, transparent)`,
        }}
      />
    </View>
  );
}
