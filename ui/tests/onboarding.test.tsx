// Linux 截图：权限引导页（route: "onboarding"）。状态来自 Swift（tools/ui-fixtures/main.swift 的 onboarding 场景）。
// 窗口宽 520；先用一个足够高的窗口排版，量出内容高度，再按这个高度重新截图（与真机上窗口跟内容走一致）。
// 按钮回传的消息在 onboarding.logic.test.tsx 里测（--target linux 不支持模拟宿主处理函数）。

import { expect, open, test } from "nsh/test";
import type { OnboardingState } from "../src/onboarding/protocol";
import { icons, symbols } from "./.generated/images";
import { onboardingFixtures } from "./.generated/onboarding";

type Fixture = { name: string; dark: boolean; state: OnboardingState };

function resolve(src: string | null | undefined): string | null {
  if (!src) return null;
  const icon = /^fixture:icon\/(\d+)$/.exec(src);
  if (icon) return icons[Number(icon[1]) % icons.length] ?? null;
  const symbol = /^fixture:symbol\/(\w+)$/.exec(src);
  if (symbol) return symbols[symbol[1]] ?? null;
  return src;
}

function withImages(state: OnboardingState): OnboardingState {
  const images = Object.fromEntries(Object.entries(state.images).map(([k, v]) => [k, resolve(v)]));
  return { ...state, images };
}

async function render(fixture: Fixture, height: number) {
  const app = await open("../App.tsx", {
    width: 520,
    height,
    colorScheme: fixture.dark ? "dark" : "light",
    reducedMotion: true,
    host: { params: { route: "onboarding" } },
  });
  await app.host.send("onboarding", withImages(fixture.state));
  return app;
}

for (const fixture of onboardingFixtures as Fixture[]) {
  test(fixture.name, async () => {
    const probe = await render(fixture, 900);
    const measured = probe.layout("id:onboarding-content")?.height ?? 480;
    const app = await render(fixture, Math.ceil(measured));
    await app.screenshot(`.snapshots/${fixture.name}.png`);
    const texts = app.texts();
    expect(texts).toContain(fixture.state.strings.title);
    expect(texts).toContain(fixture.state.allGranted ? fixture.state.strings.ready : fixture.state.strings.relaunch);
  });
}
