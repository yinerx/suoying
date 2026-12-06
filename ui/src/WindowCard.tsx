// 大缩略图极简卡片，移植自 SwitcherWindowCard.swift：缩略图 + 单行窗口标题（中间省略）。
// 应用名不在卡片上重复：由缩略图左下角的图标角标与顶部朱批聚焦栏呈现。

import { host, Image, Text, View } from "nsh";
import * as Motion from "./motion";
import { boxShadow, Detail, Theme, type Palette } from "./palette";
import { Message, type Item, type SwitcherState } from "./protocol";

type CardProps = {
  index: number;
  state: () => SwitcherState;
  palette: () => Palette;
  x: () => number;
  y: () => number;
};

export function WindowCard(props: CardProps) {
  const item = () => props.state().items[props.index] as Item | undefined;
  const selected = () => props.state().selection === props.index;
  const appearance = () => props.state().appearance;
  const dims = () => props.state().dimensions;
  const hover = () => host.post(Message.hover, { index: props.index });

  return (
    <View
      role="button"
      accessibilityLabel={accessibilityText(item(), props.state().strings.minimized)}
      accessibilityState={{ selected: selected() }}
      onPress={() => host.post(Message.click, { index: props.index })}
      // 每次移动都报：「指针真的动过才采纳」的防误触在宿主（SwitcherController）里把关。
      onMouseEnter={hover}
      onMouseMove={hover}
      style={{
        position: "absolute",
        left: props.x(),
        top: props.y(),
        width: dims().cardWidth,
        height: dims().cardHeight,
        alignItems: "center",
        zIndex: selected() ? 1 : 0,
      }}
    >
      <Thumbnail {...props} item={item} selected={selected} />
      <Text
        style={{
          numberOfLines: 1,
          marginTop: dims().titleGap,
          width: dims().cardWidth,
          height: dims().titleHeight,
          paddingHorizontal: 4,
          fontSize: 12,
          lineHeight: dims().titleHeight,
          fontWeight: selected() ? 600 : 400,
          color: selected() ? props.palette().selectedTitle : props.palette().unselectedTitle,
          textAlign: "center",
          textOverflow: "ellipsis-middle",
        }}
      >
        {item()?.title ?? ""}
      </Text>
    </View>
  );
}

function accessibilityText(item: Item | undefined, minimized: string): string {
  if (!item) return "";
  return [item.title, item.appName, item.minimized ? minimized : null].filter(Boolean).join(", ");
}

/** 缩略图：宣纸风格选中时抬起、放大、朱砂描边 + 朱砂投影；玻璃风格的选中项由光晕标出。 */
function Thumbnail(props: CardProps & { item: () => Item | undefined; selected: () => boolean }) {
  const appearance = () => props.state().appearance;
  const dims = () => props.state().dimensions;
  /** 选中且没有玻璃光晕代劳时，缩略图自己画朱砂描边与投影。 */
  const marks = () => props.selected() && !appearance().selectionHalo;
  const saturation = () => {
    const base = props.item()?.minimized ? appearance().minimizedSaturation : 1;
    return props.selected() ? base : Math.min(base, appearance().unselectedSaturation);
  };

  return (
    <View
      style={{
        width: dims().cardWidth,
        height: dims().thumbHeight,
        borderRadius: Theme.thumbCorner,
        backgroundColor: props.palette().thumbWell,
        borderWidth: marks() ? appearance().selectedStrokeWidth : appearance().unselectedStrokeWidth,
        borderColor: marks() ? props.palette().accent : props.palette().thumbHairline,
        boxShadow: boxShadow(marks() ? props.palette().selectedThumbShadow : props.palette().unselectedThumbShadow),
        opacity: props.selected() ? 1 : appearance().unselectedOpacity,
        scale: props.selected() ? appearance().selectedScale : appearance().unselectedScale,
        transform: [{ translateY: props.selected() ? -appearance().selectedLift : 0 }],
        ...Motion.selection(appearance(), "transform, scale, opacity, box-shadow, border-color"),
      }}
    >
      <View style={{ position: "absolute", left: 3, top: 3, right: 3, bottom: 3 }}>
        <Artwork item={props.item} state={props.state} filter={() => `saturate(${saturation()})`} />
      </View>
      {() => (props.item()?.minimized ? <MinimizedBadge state={props.state} /> : null)}
    </View>
  );
}

/**
 * 缩略图画面或默认大图标；有画面时左下角叠应用图标角标。
 * `filter`（降饱和）写在每张图片自己身上：Mac 上的 nsh 只把图片自己的 filter 烤进像素，外层 View 的会被忽略。
 */
function Artwork(props: { item: () => Item | undefined; state: () => SwitcherState; filter: () => string }) {
  const appearance = () => props.state().appearance;
  return (
    <View style={{ flex: 1, alignItems: "center", justifyContent: "center" }}>
      {() => {
        const item = props.item();
        if (item?.thumbnail) {
          return (
            <Image
              src={item.thumbnail}
              style={{ width: "100%", height: "100%", objectFit: "contain", borderRadius: Theme.thumbCorner - 2, filter: props.filter(), ...Motion.thumbnailFade(appearance()) }}
            />
          );
        }
        if (item?.icon) {
          return (
            <Image
              src={item.icon}
              style={{ width: Detail.placeholderIconSize, height: Detail.placeholderIconSize, opacity: 0.88, filter: props.filter() }}
            />
          );
        }
        return null;
      }}
      {() => {
        const item = props.item();
        return item?.thumbnail && item.icon ? <CornerIcon src={item.icon} solid={appearance().prefersSolidFills} filter={props.filter} /> : null;
      }}
    </View>
  );
}

function CornerIcon(props: { src: string; solid: boolean; filter: () => string }) {
  return (
    <View
      style={{
        position: "absolute",
        left: Detail.thumbBadgeInset - 3,
        bottom: Detail.thumbBadgeInset - 3,
        padding: Detail.cornerIconPadding,
        borderRadius: Detail.cornerIconRadius,
        backgroundColor: `rgba(0, 0, 0, ${props.solid ? 0.62 : 0.35})`,
      }}
    >
      <Image src={props.src} style={{ width: Detail.cornerIconSize, height: Detail.cornerIconSize, filter: props.filter() }} />
    </View>
  );
}

/** 缩略图右上角的「已收起」暗半透明胶囊微标。 */
function MinimizedBadge(props: { state: () => SwitcherState }) {
  const solid = () => props.state().appearance.prefersSolidFills;
  return (
    <View
      style={{
        position: "absolute",
        top: 7,
        right: 7,
        paddingHorizontal: 6,
        paddingVertical: 2,
        borderRadius: 999,
        backgroundColor: `rgba(0, 0, 0, ${solid() ? 0.72 : 0.48})`,
      }}
    >
      <Text style={{ fontSize: 9.5, fontWeight: 600, color: "rgba(255, 255, 255, 0.94)" }}>
        {props.state().strings.minimized}
      </Text>
    </View>
  );
}
