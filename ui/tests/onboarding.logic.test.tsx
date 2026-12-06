// 权限引导页的交互（无头运行，不加 --target）：按钮回传给宿主的消息、内容高度 `layout`、授权状态切换。

import { expect, open, test } from "nsh/test";
import type { OnboardingState } from "../src/onboarding/protocol";
import { onboardingFixtures } from "./.generated/onboarding";

type Fixture = { name: string; state: OnboardingState };
const fixtures = onboardingFixtures as Fixture[];
const byName = (name: string) => fixtures.find((f) => f.name === name) as Fixture;
const handlers = { ready: null, request: null, openSettings: null, relaunch: null, done: null, layout: null };

async function openWith(state: OnboardingState) {
  const app = await open("../App.tsx", { width: 520, height: 700, host: { params: { route: "onboarding" }, handlers } });
  // 交互测试不需要图片（占位地址在无头运行里会被沙箱拦下并告警）。
  await app.host.send("onboarding", { ...state, images: {} });
  return app;
}

const posts = (app: Awaited<ReturnType<typeof openWith>>, name: string) =>
  app.host.posts().filter((p) => p.name === name).map((p) => p.data);

test("posts ready, then its content height", async () => {
  const app = await openWith(byName("onboarding-light-none").state);
  expect(posts(app, "ready").length).toBe(1);
  const heights = posts(app, "layout") as { height: number }[];
  expect(heights.length > 0).toBe(true);
  const last = heights[heights.length - 1].height;
  expect(last).toBe(Math.ceil(app.layout("id:onboarding-content")?.height ?? -1));
  expect(last > 300 && last < 700).toBe(true);
});

test("request and open settings name the permission", async () => {
  const app = await openWith(byName("onboarding-light-none").state);
  const strings = byName("onboarding-light-none").state.strings;
  expect(app.count(`text:${strings.request}`)).toBe(2);
  await app.press(`text:${strings.request} >> nth=0`);
  await app.press(`text:${strings.openSettings} >> nth=1`);
  expect(posts(app, "request")).toEqual([{ kind: "accessibility" }]);
  expect(posts(app, "openSettings")).toEqual([{ kind: "screenRecording" }]);
});

test("granted permissions hide their buttons", async () => {
  const fixture = byName("onboarding-light-ax");
  const app = await openWith(fixture.state);
  expect(app.count(`text:${fixture.state.strings.request}`)).toBe(1);
  await app.press(`text:${fixture.state.strings.request}`);
  expect(posts(app, "request")).toEqual([{ kind: "screenRecording" }]);
});

test("relaunch and done", async () => {
  const fixture = byName("onboarding-light-none");
  const app = await openWith(fixture.state);
  await app.press(`text:${fixture.state.strings.relaunch}`);
  await app.press(`text:${fixture.state.strings.done}`);
  expect(posts(app, "relaunch").length).toBe(1);
  expect(posts(app, "done").length).toBe(1);
});

test("all granted shows the ready footer without relaunch", async () => {
  const fixture = byName("onboarding-light-all");
  const app = await openWith(fixture.state);
  expect(app.texts()).toContain(fixture.state.strings.ready);
  expect(app.count(`text:${fixture.state.strings.relaunch}`)).toBe(0);
  expect(app.count(`text:${fixture.state.strings.request}`)).toBe(0);
});

test("a granted update re-renders in place", async () => {
  const none = byName("onboarding-light-none").state;
  const app = await openWith(none);
  await app.host.send("onboarding", { ...none, images: {}, seq: 2, accessibility: true, screenRecording: true, allGranted: true });
  expect(app.texts()).toContain(none.strings.ready);
  expect(app.count(`text:${none.strings.request}`)).toBe(0);
});
