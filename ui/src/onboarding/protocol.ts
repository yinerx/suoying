// 权限引导页（route: "onboarding"）的消息格式。
// 与 Sources/SwitcherCore/OnboardingUIState.swift 一一对应；改动时两边一起改。

export type PermissionKind = "accessibility" | "screenRecording";

export type OnboardingState = {
  version: number;
  seq: number;
  accessibility: boolean;
  screenRecording: boolean;
  allGranted: boolean;
  /** 内容顶部让给透明标题栏（红绿灯按钮）的高度。 */
  titlebarInset: number;
  appearance: { dark: boolean; increasedContrast: boolean; reducedMotion: boolean };
  /** 宿主画好的图片（本地路径）；缺失时用文字记号代替。 */
  images: {
    appIcon?: string | null;
    accessibility?: string | null;
    screenRecording?: string | null;
    granted?: string | null;
    ready?: string | null;
    grantedMark?: string | null;
    pendingMark?: string | null;
  };
  strings: {
    title: string;
    subtitle: string;
    accessibilityTitle: string;
    accessibilityDetail: string;
    screenTitle: string;
    screenDetail: string;
    granted: string;
    pending: string;
    request: string;
    openSettings: string;
    relaunchHint: string;
    relaunch: string;
    ready: string;
    done: string;
  };
};

/** 引导页发回宿主的消息（nsh.json 的 capabilities.host 要列出同样的名字）。 */
export const OnboardingMessage = {
  request: "request",
  openSettings: "openSettings",
  relaunch: "relaunch",
  done: "done",
  layout: "layout",
} as const;
