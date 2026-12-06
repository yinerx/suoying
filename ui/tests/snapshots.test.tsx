// Linux 截图：每个场景打开一次界面，推一版状态，截图到 ui/.snapshots/<场景>.png。
// 由 tools/ui-snapshots.sh 生成数据后在 Xvfb 下运行（--target linux）；场景与状态来自 Swift
// （tools/ui-fixtures/main.swift），与真机上宿主推的数据同一来源。

import { expect, open, test } from "nsh/test";
import type { SwitcherState } from "../src/protocol";
import { icons, thumbs } from "./.generated/images";
import { fixtures } from "./.generated/states";

type Fixture = { name: string; dark: boolean; windowWidth: number; windowHeight: number; state: SwitcherState };

/** 把 `fixture:thumb/N` / `fixture:icon/N` 换成生成的 data: URL。 */
function resolveImages(state: SwitcherState): SwitcherState {
  const resolve = (src: string | null) => {
    if (!src) return null;
    const [, kind, index] = /^fixture:(thumb|icon)\/(\d+)$/.exec(src) ?? [];
    if (!kind) return src;
    const list = kind === "thumb" ? thumbs : icons;
    return list[Number(index) % list.length] ?? null;
  };
  return {
    ...state,
    items: state.items.map((item) => ({ ...item, icon: resolve(item.icon), thumbnail: resolve(item.thumbnail) })),
  };
}

const only = (globalThis as { process?: { env?: Record<string, string | undefined> } }).process?.env?.SNAPSHOT;

for (const fixture of fixtures as Fixture[]) {
  if (only && !fixture.name.includes(only)) continue;
  test(fixture.name, async () => {
    const app = await open("../App.tsx", {
      width: Math.ceil(fixture.windowWidth),
      height: Math.ceil(fixture.windowHeight),
      colorScheme: fixture.dark ? "dark" : "light",
      reducedMotion: true, // 截图要终态，不截过渡的中间帧
      host: { params: { route: "switcher", preview: true, dark: fixture.dark } },
    });
    await app.host.send("state", resolveImages(fixture.state));
    await app.screenshot(`.snapshots/${fixture.name}.png`);
    const items = fixture.state.items;
    if (items.length > 0) {
      const selected = items[fixture.state.selection ?? 0];
      expect(app.texts()).toContain(selected.title);
    } else {
      expect(app.texts()).toContain(fixture.state.strings.empty);
    }
  });
}
