// 首次启动的权限引导页，移植自 App/Sources/Permissions/OnboardingView.swift：
// 宣纸底 + 标题；「辅助功能」「屏幕录制」两张分组卡片（已授权玉色对勾 + 徽标，未授权琥珀「待授权」+ 两个按钮）；
// 底部：都授权后显示就绪提示，否则显示「重启」提示与按钮。「完成」是默认按钮（回车由宿主处理）。
//
// 窗口宽度固定 520，高度跟内容走：排版后 post `layout { height }`，宿主据此调整窗口。

import { host, Image, Text, View } from "nsh";
import { OnboardingMessage, type OnboardingState, type PermissionKind } from "./protocol";

const RGB = {
  cinnabar: "204, 64, 46",
  jade: "61, 140, 115",
  amber: "189, 125, 31",
} as const;

function colors(state: OnboardingState) {
  const { dark, increasedContrast: contrast } = state.appearance;
  const ink = dark ? "255, 255, 255" : "0, 0, 0";
  return {
    paper: dark ? "rgb(28, 28, 31)" : "rgb(247, 242, 232)",
    primary: `rgba(${ink}, ${dark ? 0.88 : 0.85})`,
    secondary: `rgba(${ink}, ${contrast ? 0.75 : dark ? 0.55 : 0.5})`,
    cardFill: `rgba(${ink}, 0.03)`,
    hairline: `rgba(${ink}, ${contrast ? 0.45 : 0.12})`,
    button: dark ? "rgba(255, 255, 255, 0.16)" : "rgb(255, 255, 255)",
    buttonBorder: `rgba(${ink}, ${contrast ? 0.45 : dark ? 0.08 : 0.12})`,
    tint: (rgb: string, alpha = 1) => `rgba(${rgb}, ${alpha})`,
  };
}

type Colors = ReturnType<typeof colors>;
type Props = { state: () => OnboardingState };

const SERIF = "'New York', 'Songti SC', 'Noto Serif CJK SC', serif";

export function Onboarding(props: Props) {
  const c = () => colors(props.state());
  const s = () => props.state().strings;
  const motion = () =>
    props.state().appearance.reducedMotion
      ? {}
      : { transitionProperty: "colors, opacity", transitionDuration: 200, transitionTimingFunction: "ease-in-out" as const };

  return (
    <View style={{ flex: 1, backgroundColor: c().paper }}>
      <View
        testID="onboarding-content"
        onLayout={(e) => host.post(OnboardingMessage.layout, { height: Math.ceil(e.bounds.size.height) })}
        style={{
          paddingHorizontal: 28,
          paddingTop: props.state().titlebarInset + 6,
          paddingBottom: 24,
          gap: 16,
        }}
      >
        <Header {...props} colors={c} />
        <PermissionCard
          {...props}
          colors={c}
          motion={motion}
          kind="accessibility"
          title={() => s().accessibilityTitle}
          detail={() => s().accessibilityDetail}
          granted={() => props.state().accessibility}
        />
        <PermissionCard
          {...props}
          colors={c}
          motion={motion}
          kind="screenRecording"
          title={() => s().screenTitle}
          detail={() => s().screenDetail}
          granted={() => props.state().screenRecording}
        />
        <View style={{ marginTop: 2 }}>
          {() => (props.state().allGranted ? <ReadyFooter {...props} colors={c} /> : <PendingFooter {...props} colors={c} />)}
        </View>
      </View>
    </View>
  );
}

function Header(props: Props & { colors: () => Colors }) {
  return (
    <View style={{ flexDirection: "row", alignItems: "center", gap: 14 }}>
      {() => {
        const icon = props.state().images.appIcon;
        return icon ? <Image src={icon} importantForAccessibility="no" style={{ width: 56, height: 56 }} /> : null;
      }}
      <View style={{ flex: 1, gap: 4 }}>
        <Text role="header" style={{ fontSize: 22, fontWeight: 600, fontFamily: SERIF, color: props.colors().primary }}>
          {props.state().strings.title}
        </Text>
        <Text style={{ fontSize: 12, lineHeight: 16, color: props.colors().secondary }}>{props.state().strings.subtitle}</Text>
      </View>
    </View>
  );
}

type CardProps = Props & {
  colors: () => Colors;
  motion: () => object;
  kind: PermissionKind;
  title: () => string;
  detail: () => string;
  granted: () => boolean;
};

/** 一项权限的分组卡片：轻描边圆角底；已授权时玉色描边，未授权时多一行操作按钮。 */
function PermissionCard(props: CardProps) {
  const c = () => props.colors();
  return (
    <View
      style={{
        flexDirection: "row",
        alignItems: "flex-start",
        gap: 14,
        padding: 14,
        borderRadius: 12,
        backgroundColor: c().cardFill,
        borderWidth: props.granted() ? 1 : 0.75,
        borderColor: props.granted() ? c().tint(RGB.jade, 0.4) : c().hairline,
        ...props.motion(),
      }}
    >
      <CardSymbol {...props} />
      <View style={{ flex: 1, gap: 4 }}>
        <View style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
          <Text style={{ fontSize: 13, fontWeight: 700, color: c().primary }}>{props.title()}</Text>
          <StatusPill granted={props.granted} state={props.state} colors={props.colors} />
        </View>
        <Text style={{ fontSize: 12, lineHeight: 16, color: c().secondary }}>{props.detail()}</Text>
        {() =>
          props.granted() ? null : (
            <View style={{ flexDirection: "row", gap: 8, marginTop: 4 }}>
              <PushButton
                label={() => props.state().strings.request}
                colors={props.colors}
                onPress={() => host.post(OnboardingMessage.request, { kind: props.kind })}
              />
              <PushButton
                label={() => props.state().strings.openSettings}
                colors={props.colors}
                onPress={() => host.post(OnboardingMessage.openSettings, { kind: props.kind })}
              />
            </View>
          )
        }
      </View>
    </View>
  );
}

/** 卡片左侧 22pt 符号：宿主画好的 SF Symbol；没有图时用文字记号。 */
function CardSymbol(props: CardProps) {
  const src = () => {
    const images = props.state().images;
    return props.granted() ? images.granted : images[props.kind];
  };
  return (
    <View style={{ width: 30, height: 26, alignItems: "center", justifyContent: "center" }}>
      {() => {
        const image = src();
        if (image) return <Image src={image} importantForAccessibility="no" style={{ width: 24, height: 24, objectFit: "contain" }} />;
        return (
          <Text
            importantForAccessibility="no"
            style={{
              fontSize: 18,
              color: props.granted() ? props.colors().tint(RGB.jade) : props.colors().secondary,
            }}
          >
            {props.granted() ? "✓" : "○"}
          </Text>
        );
      }}
    </View>
  );
}

function StatusPill(props: { granted: () => boolean; state: () => OnboardingState; colors: () => Colors }) {
  const tint = () => (props.granted() ? RGB.jade : RGB.amber);
  return (
    <View
      style={{
        flexDirection: "row",
        alignItems: "center",
        gap: 3,
        paddingHorizontal: 8,
        paddingVertical: 2,
        borderRadius: 999,
        backgroundColor: props.colors().tint(tint(), 0.16),
      }}
    >
      {() => {
        const images = props.state().images;
        const mark = props.granted() ? images.grantedMark : images.pendingMark;
        if (mark) return <Image src={mark} importantForAccessibility="no" style={{ width: 9, height: 9, objectFit: "contain" }} />;
        return (
          <Text style={{ fontSize: 9, fontWeight: 700, color: props.colors().tint(tint()) }}>
            {props.granted() ? "✓" : "•"}
          </Text>
        );
      }}
      <Text style={{ fontSize: 10, fontWeight: 500, color: props.colors().tint(tint()) }}>
        {props.granted() ? props.state().strings.granted : props.state().strings.pending}
      </Text>
    </View>
  );
}

/** 两项都已授权：玉色徽章 + 就绪提示 + 完成。 */
function ReadyFooter(props: Props & { colors: () => Colors }) {
  return (
    <View style={{ flexDirection: "row", alignItems: "center", gap: 10 }}>
      {() => {
        const badge = props.state().images.ready;
        return badge ? (
          <Image src={badge} importantForAccessibility="no" style={{ width: 18, height: 18, objectFit: "contain" }} />
        ) : (
          <Text importantForAccessibility="no" style={{ fontSize: 16, color: props.colors().tint(RGB.jade) }}>
            ✓
          </Text>
        );
      }}
      <Text style={{ flex: 1, fontSize: 12, fontWeight: 500, color: props.colors().primary }}>
        {props.state().strings.ready}
      </Text>
      <DoneButton {...props} />
    </View>
  );
}

/** 还有权限没给：提示勾选后若无变化请重启，并给出重启按钮。 */
function PendingFooter(props: Props & { colors: () => Colors }) {
  return (
    <View style={{ gap: 10 }}>
      <Text style={{ fontSize: 10, lineHeight: 14, color: props.colors().secondary }}>
        {props.state().strings.relaunchHint}
      </Text>
      <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
        <PushButton
          label={() => props.state().strings.relaunch}
          colors={props.colors}
          onPress={() => host.post(OnboardingMessage.relaunch, null)}
        />
        <DoneButton {...props} />
      </View>
    </View>
  );
}

function DoneButton(props: Props & { colors: () => Colors }) {
  return (
    <PushButton
      label={() => props.state().strings.done}
      colors={props.colors}
      primary
      onPress={() => host.post(OnboardingMessage.done, null)}
    />
  );
}

/** macOS 风格的按钮；`primary` 是朱砂色默认按钮。 */
function PushButton(props: { label: () => string; colors: () => Colors; primary?: boolean; onPress: () => void }) {
  const c = () => props.colors();
  return (
    <View
      role="button"
      accessibilityLabel={props.label()}
      onPress={props.onPress}
      style={{
        height: 24,
        paddingHorizontal: 12,
        justifyContent: "center",
        borderRadius: 6,
        backgroundColor: props.primary ? c().tint(RGB.cinnabar) : c().button,
        borderWidth: props.primary ? 0 : 0.5,
        borderColor: c().buttonBorder,
        boxShadow: "0px 0.5px 1.5px rgba(0, 0, 0, 0.18)",
        cursor: "default",
      }}
      activeStyle={{ opacity: 0.75 }}
    >
      <Text style={{ fontSize: 13, color: props.primary ? "rgb(255, 255, 255)" : c().primary }}>{props.label()}</Text>
    </View>
  );
}
