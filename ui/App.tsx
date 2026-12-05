// 梭影的 nsh 界面入口。由 Swift 宿主（App/Sources/UIHost/NshSwitcherHost.swift）嵌进切换面板的 NSPanel：
// 宿主推 `state`（SwitcherState），界面画出来后回 `frame { seq }`，悬停 / 点击回 `hover` / `click`。
//
// 启动参数 `preview: true`（只在 Linux 截图测试里用）会在面板后面画一张假桌面，方便看清玻璃与投影。

import { appInfo, computed, effect, host, mount, signal, untracked, View } from "nsh";
import { Message, PROTOCOL_VERSION, type SwitcherState } from "./src/protocol";
import { Switcher } from "./src/Switcher";

type Params = { route?: string; preview?: boolean; dark?: boolean };

function App() {
  const params = host.params as Params;
  const state = signal<SwitcherState | null>(null);
  const ready = computed(() => state() !== null);

  host.on("state", (payload) => state.set(payload as SwitcherState));

  // 每画完一版就回执序号：宿主据此量「推送 → 画出」的延迟。
  effect(() => {
    const current = state();
    if (!current) return;
    const seq = current.seq;
    requestAnimationFrame(() => host.post(Message.frame, { seq }));
  });

  host.post(Message.ready, { protocol: PROTOCOL_VERSION, ui: appInfo().version });

  return (
    <View style={{ flex: 1 }}>
      {params.preview ? <PreviewDesktop dark={params.dark === true} /> : null}
      {() => (ready() ? untracked(() => <Switcher state={() => state() as SwitcherState} />) : null)}
    </View>
  );
}

/** Linux 截图用的假桌面：几块彩色窗口，让半透明的托盘和光晕看得出层次。 */
function PreviewDesktop(props: { dark: boolean }) {
  const base = props.dark
    ? "linear-gradient(135deg, #1d2433 0%, #2d1f2b 55%, #12171f 100%)"
    : "linear-gradient(135deg, #cfd9e6 0%, #e9dccb 55%, #c8d6cf 100%)";
  const blocks = [
    { left: "6%", top: "10%", width: "38%", height: "46%", color: props.dark ? "#3b4a63" : "#ffffff" },
    { left: "52%", top: "18%", width: "40%", height: "54%", color: props.dark ? "#5a3a46" : "#f3c9a8" },
    { left: "18%", top: "60%", width: "50%", height: "32%", color: props.dark ? "#2f5249" : "#a9cbb9" },
  ] as const;
  return (
    <View style={{ position: "absolute", left: 0, top: 0, right: 0, bottom: 0, backgroundImage: base }}>
      {blocks.map((b) => (
        <View
          style={{
            position: "absolute",
            left: b.left,
            top: b.top,
            width: b.width,
            height: b.height,
            borderRadius: 10,
            backgroundColor: b.color,
            boxShadow: "0px 8px 24px rgba(0, 0, 0, 0.18)",
          }}
        />
      ))}
    </View>
  );
}

mount(App);
