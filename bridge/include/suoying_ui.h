// 梭影的 nsh 宿主桥（bridge/src/mac.rs 的 C ABI）。实现与语义见 Rust 源码的文档注释。
// 除 sy_ui_string_free 外，所有函数都必须在主线程调用。
// 返回的字符串（info / error 输出参数）由调用者用 sy_ui_string_free 释放。
#ifndef SUOYING_UI_H
#define SUOYING_UI_H

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct SyUi SyUi;

/// TSX 的 host.post(name, data) / host.call(name, data) 到达时调用（在引擎线程上）。
/// name、json 只在回调期间有效。
typedef void (*SyUiCallback)(void *_Nullable ctx, const char *_Nonnull name, const char *_Nonnull json);

/// 建一个透明、尚未加载 app 的界面；data_dir 是 TSX 的 ${dataDir}。失败返回 NULL。
SyUi *_Nullable sy_ui_create(double width, double height, const char *_Nonnull data_dir);

/// 界面的 NSView *（+0，归 SyUi 持有）。
void *_Nullable sy_ui_view(SyUi *_Nonnull ui);

/// 设置回调（替换旧的）。ctx 在 sy_ui_destroy 之前要能从任意线程使用。
void sy_ui_set_callback(SyUi *_Nonnull ui, SyUiCallback _Nonnull callback, void *_Nullable ctx);

/// 接收名为 name 的 post / call，转给回调。要在加载 app 之前注册。
bool sy_ui_handle(SyUi *_Nonnull ui, const char *_Nonnull name);

/// 启动参数（JSON 对象），下次加载 app 时生效。
bool sy_ui_set_params(SyUi *_Nonnull ui, const char *_Nonnull json, char *_Nullable *_Nullable error);

/// 向 TSX 推事件（host.on(name, ...)）。
bool sy_ui_send(SyUi *_Nonnull ui, const char *_Nonnull name, const char *_Nonnull json,
                char *_Nullable *_Nullable error);

/// 开发用：加载 nsh build 写出的 bundle.js。
bool sy_ui_load_source(SyUi *_Nonnull ui, const char *_Nonnull bundle_js, const char *_Nonnull assets_dir,
                       char *_Nullable *_Nullable error);

/// 加载 App 自带（已随 App 签名）的 bundle.nshc / bundle.js。
bool sy_ui_load_bundled(SyUi *_Nonnull ui, const char *_Nonnull bundle_path, const char *_Nonnull assets_dir,
                        char *_Nullable *_Nullable error);

/// 校验并加载签名包；root_public_key 是 base64（nsh keygen 的 .pub 内容）。
/// 成功时 info 为 {"id","version","build"}。不记下 build：确认健康后调 sy_ui_accept_package。
bool sy_ui_load_package(SyUi *_Nonnull ui, const char *_Nonnull package_path, const char *_Nonnull root_public_key,
                        const char *_Nonnull trust_dir, const char *_Nonnull assets_root,
                        char *_Nullable *_Nullable info, char *_Nullable *_Nullable error);

/// 确认最近加载的签名包健康（首帧已画出），记下它的 build（防回滚）。没有待确认的包时返回 true。
bool sy_ui_accept_package(SyUi *_Nonnull ui, char *_Nullable *_Nullable error);

/// 只校验、不加载签名包（下载后、换上前用）；任何线程可调用。成功时 info 为 {"id","version","build"}。
bool sy_ui_verify_package(const char *_Nonnull package_path, const char *_Nonnull root_public_key,
                          const char *_Nonnull trust_dir, const char *_Nonnull assets_root,
                          char *_Nullable *_Nullable info, char *_Nullable *_Nullable error);

/// 停止引擎并释放；之后不再有回调。
void sy_ui_destroy(SyUi *_Nullable ui);

/// 释放本库返回的字符串。任何线程都可以调用。
void sy_ui_string_free(char *_Nullable text);

#ifdef __cplusplus
}
#endif

#endif
