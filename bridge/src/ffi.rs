//! 与平台无关的 FFI 小工具：C 字符串转换、JSON 参数解析。在 Linux 上也能跑单测。

use std::ffi::{CStr, CString, c_char};

/// 回调：`name` 是 TSX `host.post` 的名字，`json` 是它的数据（JSON 文本）。两者只在回调期间有效。
pub type SyUiCallback = extern "C" fn(ctx: *mut std::ffi::c_void, name: *const c_char, json: *const c_char);

/// 借用 C 字符串为 `&str`；空指针或非 UTF-8 返回 `None`。
///
/// # Safety
/// `ptr` 为空，或指向一个在返回值存活期间有效、以 NUL 结尾的字符串。
pub unsafe fn borrow_str<'a>(ptr: *const c_char) -> Option<&'a str> {
    if ptr.is_null() {
        return None;
    }
    // SAFETY: 由调用者保证。
    unsafe { CStr::from_ptr(ptr) }.to_str().ok()
}

/// 把 Rust 字符串交给 C（调用者用 `sy_ui_string_free` 释放）。内部 NUL 被替换掉，保证不失败。
pub fn into_c_string(text: &str) -> *mut c_char {
    let clean = text.replace('\0', "\u{FFFD}");
    CString::new(clean).expect("no interior NUL").into_raw()
}

/// 把文本交给 C 侧的输出参数 `out`（可为空），调用者用 `sy_ui_string_free` 释放。
///
/// # Safety
/// `out` 为空，或指向一个可写的 `*mut c_char`。
pub unsafe fn write_string(out: *mut *mut c_char, message: &str) {
    if !out.is_null() {
        // SAFETY: 由调用者保证。
        unsafe { *out = into_c_string(message) };
    }
}

/// 解析启动参数：必须是 JSON 对象。
pub fn parse_params(json: &str) -> Result<serde_json::Map<String, serde_json::Value>, String> {
    match serde_json::from_str::<serde_json::Value>(json) {
        Ok(serde_json::Value::Object(map)) => Ok(map),
        Ok(_) => Err("launch parameters must be a JSON object".to_owned()),
        Err(e) => Err(format!("launch parameters: {e}")),
    }
}

/// 解析事件数据：任意 JSON 值；空字符串当作 `null`。
pub fn parse_payload(json: &str) -> Result<serde_json::Value, String> {
    if json.trim().is_empty() {
        return Ok(serde_json::Value::Null);
    }
    serde_json::from_str(json).map_err(|e| format!("event payload: {e}"))
}

/// 释放本库返回的字符串（错误信息、包信息）。任何线程都可以调用；空指针什么也不做。
///
/// # Safety
/// `ptr` 为空，或是本库返回且尚未释放的字符串。
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sy_ui_string_free(ptr: *mut c_char) {
    if !ptr.is_null() {
        // SAFETY: 由调用者保证，来自 `CString::into_raw`。
        drop(unsafe { CString::from_raw(ptr) });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn params_must_be_object() {
        assert!(parse_params(r#"{"route":"switcher"}"#).is_ok());
        assert!(parse_params("[1,2]").is_err());
        assert!(parse_params("not json").is_err());
    }

    #[test]
    fn empty_payload_is_null() {
        assert_eq!(parse_payload("").unwrap(), serde_json::Value::Null);
        assert_eq!(parse_payload(r#"{"index":2}"#).unwrap()["index"], 2);
        assert!(parse_payload("{").is_err());
    }

    #[test]
    fn c_strings_round_trip_and_survive_nul() {
        let raw = into_c_string("梭影\0影");
        // SAFETY: 刚创建。
        let text = unsafe { borrow_str(raw) }.unwrap().to_owned();
        unsafe { sy_ui_string_free(raw) };
        assert_eq!(text, "梭影\u{FFFD}影");
        assert!(unsafe { borrow_str(std::ptr::null()) }.is_none());
    }

    #[test]
    fn write_string_ignores_null_out() {
        unsafe { write_string(std::ptr::null_mut(), "x") };
        let mut out: *mut c_char = std::ptr::null_mut();
        unsafe { write_string(&mut out, "坏了") };
        assert_eq!(unsafe { borrow_str(out) }, Some("坏了"));
        unsafe { sy_ui_string_free(out) };
    }
}
