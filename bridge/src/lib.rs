//! 梭影的 nsh 宿主桥（C ABI，头文件见 `include/suoying_ui.h`）。
//!
//! Swift 持有一个 `SyUi`：里面是 nsh-platform-macos 的 `AppView`（一个透明 `NSView`）和它的
//! `nsh/host` 通道。Swift 把这个视图放进 `SwitcherPanel`，用 `sy_ui_send` 推状态，
//! TSX 的 `host.post(name, data)` 经 `sy_ui_handle` 注册的回调回到 Swift（在引擎线程上回调，
//! Swift 自己转回主线程）。
//!
//! 除 `sy_ui_string_free` 外，所有函数都必须在主线程调用。每个函数都接住 panic，不让它越过 FFI。

mod ffi;

#[cfg(target_os = "macos")]
mod mac;

#[cfg(target_os = "macos")]
pub use mac::*;

pub use ffi::sy_ui_string_free;
