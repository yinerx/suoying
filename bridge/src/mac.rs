//! macOS 实现：`AppView` + `nsh/host` 通道，经 C ABI 交给 Swift。

use std::cell::RefCell;
use std::ffi::{c_char, c_void};
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::sync::{Arc, Mutex, Once};

use nsh_engine::{App, Bundle};
use nsh_engine::LoadedPackage;
use nsh_package::{PackageReceipt, PublicKey, TrustStore};
use nsh_platform_macos::objc2::MainThreadMarker;
use nsh_platform_macos::{AppOptions, AppView, AssetBase, set_ui_sets};

use crate::ffi::{SyUiCallback, borrow_str, into_c_string, parse_params, parse_payload, write_string};

/// TSX 侧的 app id（`ui/nsh.json` 的 `"id"`），也是签名包证书允许的范围。
const UI_APP_ID: &str = "io.github.yinerx.suoying.ui";

#[derive(Clone, Copy)]
struct Callback {
    func: SyUiCallback,
    ctx: usize,
}

/// 一个 nsh 界面：Swift 持有它的指针，`sy_ui_destroy` 释放。
pub struct SyUi {
    view: Rc<AppView>,
    callback: Arc<Mutex<Option<Callback>>>,
    /// 刚加载、还没确认健康的签名包：`sy_ui_accept_package` 时才记下它的 build（防回滚）。
    pending: RefCell<Option<Pending>>,
}

struct Pending {
    trust_dir: PathBuf,
    root: PublicKey,
    receipt: PackageReceipt,
}

static UI_SETS: Once = Once::new();

/// 在 FFI 边界接住 panic：panic 时返回 `fallback`，并写日志。
fn guarded<T>(fallback: T, body: impl FnOnce() -> T) -> T {
    catch_unwind(AssertUnwindSafe(body)).unwrap_or_else(|_| {
        log::error!("suoying-ui-bridge: panic caught at the FFI boundary");
        fallback
    })
}

/// # Safety
/// `ui` 为空，或是 `sy_ui_create` 返回且尚未 `sy_ui_destroy` 的指针。
unsafe fn ui_ref<'a>(ui: *mut SyUi) -> Option<&'a SyUi> {
    // SAFETY: 由调用者保证。
    unsafe { ui.as_ref() }
}

/// 建一个透明、尚未加载 app 的界面。`data_dir` 是 TSX 的 `${dataDir}`（缩略图、图标缓存放在里面，
/// TSX 在 `nsh.json` 的 `capabilities.fs.read` 里声明它）。不在主线程或参数无效时返回空指针。
///
/// # Safety
/// `data_dir` 是有效的 C 字符串。
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sy_ui_create(width: f64, height: f64, data_dir: *const c_char) -> *mut SyUi {
    guarded(std::ptr::null_mut(), || {
        let Some(mtm) = MainThreadMarker::new() else { return std::ptr::null_mut() };
        // SAFETY: 由调用者保证。
        let Some(data_dir) = (unsafe { borrow_str(data_dir) }) else { return std::ptr::null_mut() };
        UI_SETS.call_once(|| set_ui_sets(vec![nsh_base::registry()]));
        let options = AppOptions {
            transparent: true,
            size: (width.max(1.0) as i32, height.max(1.0) as i32),
            app_id: UI_APP_ID.to_owned(),
            data_dir: Some(PathBuf::from(data_dir)),
            ..AppOptions::default()
        };
        let view = AppView::new(mtm, options);
        Box::into_raw(Box::new(SyUi { view, callback: Arc::new(Mutex::new(None)), pending: RefCell::new(None) }))
    })
}

/// 界面的 `NSView *`（+0，归 `SyUi` 持有）。Swift 用 `Unmanaged` 取出后 addSubview。
///
/// # Safety
/// `ui` 有效。
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sy_ui_view(ui: *mut SyUi) -> *mut c_void {
    guarded(std::ptr::null_mut(), || {
        // SAFETY: 由调用者保证。
        let Some(ui) = (unsafe { ui_ref(ui) }) else { return std::ptr::null_mut() };
        let view = ui.view.view();
        // 容器归 AppView 持有，返回裸指针不转移所有权。
        nsh_platform_macos::objc2::rc::Retained::as_ptr(&view) as *mut c_void
    })
}

/// 设置回调（替换旧的）。`ctx` 原样传回；回调在引擎线程上调用。
///
/// # Safety
/// `ui` 有效；`ctx` 在 `sy_ui_destroy` 之前都可以从任意线程使用。
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sy_ui_set_callback(ui: *mut SyUi, func: SyUiCallback, ctx: *mut c_void) {
    guarded((), || {
        // SAFETY: 由调用者保证。
        let Some(ui) = (unsafe { ui_ref(ui) }) else { return };
        *ui.callback.lock().unwrap_or_else(|e| e.into_inner()) = Some(Callback { func, ctx: ctx as usize });
    })
}

/// 接收 TSX 的 `host.post(name, …)` / `host.call(name, …)`，转给回调。要在加载 app 之前注册。
/// call 一律以 `null` 应答。
///
/// # Safety
/// `ui` 有效，`name` 是有效的 C 字符串。
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sy_ui_handle(ui: *mut SyUi, name: *const c_char) -> bool {
    guarded(false, || {
        // SAFETY: 由调用者保证。
        let (Some(ui), Some(name)) = (unsafe { ui_ref(ui) }, unsafe { borrow_str(name) }) else { return false };
        let callback = Arc::clone(&ui.callback);
        ui.view.host().handle(name, move |call| {
            forward(&callback, call.name(), &call.data().to_string());
            if !call.is_post() {
                call.resolve(serde_json::Value::Null);
            }
        });
        true
    })
}

fn forward(callback: &Mutex<Option<Callback>>, name: &str, json: &str) {
    let Some(cb) = *callback.lock().unwrap_or_else(|e| e.into_inner()) else { return };
    let name = into_c_string(name);
    let json = into_c_string(json);
    (cb.func)(cb.ctx as *mut c_void, name, json);
    // SAFETY: 刚由 into_c_string 创建，回调期间之外不再使用。
    unsafe {
        crate::ffi::sy_ui_string_free(name);
        crate::ffi::sy_ui_string_free(json);
    }
}

/// 设置启动参数（JSON 对象），下次加载 app 时生效。
///
/// # Safety
/// `ui` 有效，`json` 是有效的 C 字符串；`error` 为空或可写。
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sy_ui_set_params(ui: *mut SyUi, json: *const c_char, error: *mut *mut c_char) -> bool {
    guarded(false, || {
        // SAFETY: 由调用者保证。
        let (Some(ui), Some(json)) = (unsafe { ui_ref(ui) }, unsafe { borrow_str(json) }) else { return false };
        match parse_params(json) {
            Ok(params) => {
                ui.view.host().set_params(params);
                true
            }
            // SAFETY: 由调用者保证。
            Err(message) => unsafe { fail(error, &message) },
        }
    })
}

/// 向 TSX 推一个事件（`host.on(name, …)`），`json` 是数据。任何时候都可以调用。
///
/// # Safety
/// `ui` 有效，`name`、`json` 是有效的 C 字符串；`error` 为空或可写。
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sy_ui_send(
    ui: *mut SyUi,
    name: *const c_char,
    json: *const c_char,
    error: *mut *mut c_char,
) -> bool {
    guarded(false, || {
        // SAFETY: 由调用者保证。
        let (Some(ui), Some(name), Some(json)) =
            (unsafe { ui_ref(ui) }, unsafe { borrow_str(name) }, unsafe { borrow_str(json) })
        else {
            return false;
        };
        let sent = parse_payload(json).and_then(|data| ui.view.host().send(name, data));
        match sent {
            Ok(()) => true,
            // SAFETY: 由调用者保证。
            Err(message) => unsafe { fail(error, &message) },
        }
    })
}

/// 开发用：加载 `nsh build` 写出的源码包 `bundle.js`（旁边的 `app.json`、`capabilities.json` 一起读）。
/// Release 构建不应调用（文件可被替换，只有签名包与 App 自带资源可信）。
///
/// # Safety
/// `ui` 有效，路径是有效的 C 字符串；`error` 为空或可写。
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sy_ui_load_source(
    ui: *mut SyUi,
    bundle_js: *const c_char,
    assets_dir: *const c_char,
    error: *mut *mut c_char,
) -> bool {
    guarded(false, || {
        // SAFETY: 由调用者保证。
        let (Some(ui), Some(path), Some(assets)) =
            (unsafe { ui_ref(ui) }, unsafe { borrow_str(bundle_js) }, unsafe { borrow_str(assets_dir) })
        else {
            return false;
        };
        match Bundle::read(Path::new(path)) {
            Ok(bundle) => run(ui, bundle, assets),
            // SAFETY: 由调用者保证。
            Err(e) => unsafe { fail(error, &format!("{path}: {e}")) },
        }
    })
}

/// 加载 App 自带资源里的包（`Contents/Resources/ui/bundle.nshc` 或 `bundle.js`）：随 App 一起签名，可信。
///
/// # Safety
/// `ui` 有效，路径是有效的 C 字符串且位于 App 自己的已签名 bundle 内；`error` 为空或可写。
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sy_ui_load_bundled(
    ui: *mut SyUi,
    bundle_path: *const c_char,
    assets_dir: *const c_char,
    error: *mut *mut c_char,
) -> bool {
    guarded(false, || {
        // SAFETY: 由调用者保证。
        let (Some(ui), Some(path), Some(assets)) =
            (unsafe { ui_ref(ui) }, unsafe { borrow_str(bundle_path) }, unsafe { borrow_str(assets_dir) })
        else {
            return false;
        };
        // SAFETY: 调用者保证路径在 App 自己的已签名 bundle 内。
        match unsafe { Bundle::read_trusted(Path::new(path)) } {
            Ok(bundle) => run(ui, bundle, assets),
            // SAFETY: 由调用者保证。
            Err(e) => unsafe { fail(error, &format!("{path}: {e}")) },
        }
    })
}

/// 校验并加载签名包（`.nshpkg`）：只信任 `root_public_key`（base64，`nsh keygen` 的 `.pub`）。
/// `trust_dir` 记录已接受的 build（防回滚），`assets_root` 是包内资源解出来的位置。
/// 成功时 `info` 得到 `{"id","version","build"}`（JSON），失败时 `error` 得到原因；两者都由调用者释放。
///
/// 这里**不**记下 build：宿主确认新包能正常画出来后再调 `sy_ui_accept_package`。
/// 在那之前出问题，宿主可以退回上一个包，它仍然能通过校验（nsh 推荐的嵌入方式）。
///
/// # Safety
/// `ui` 有效，字符串参数有效；`info`、`error` 为空或可写。
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sy_ui_load_package(
    ui: *mut SyUi,
    package_path: *const c_char,
    root_public_key: *const c_char,
    trust_dir: *const c_char,
    assets_root: *const c_char,
    info: *mut *mut c_char,
    error: *mut *mut c_char,
) -> bool {
    guarded(false, || {
        // SAFETY: 由调用者保证。
        let args = unsafe { PackageArgs::borrow(package_path, root_public_key, trust_dir, assets_root) };
        // SAFETY: 由调用者保证。
        let (Some(ui), Some(args)) = (unsafe { ui_ref(ui) }, args) else { return false };
        match load_verified(ui, &args) {
            Ok(summary) => {
                // SAFETY: 由调用者保证。
                unsafe { write_string(info, &summary) };
                true
            }
            // SAFETY: 由调用者保证。
            Err(message) => unsafe { fail(error, &message) },
        }
    })
}

struct PackageArgs<'a> {
    package: &'a str,
    root: &'a str,
    trust_dir: &'a str,
    assets_root: &'a str,
}

impl<'a> PackageArgs<'a> {
    /// # Safety
    /// 四个指针都是有效的 C 字符串（或为空）。
    unsafe fn borrow(
        package: *const c_char,
        root: *const c_char,
        trust_dir: *const c_char,
        assets_root: *const c_char,
    ) -> Option<PackageArgs<'a>> {
        // SAFETY: 由调用者保证。
        unsafe {
            Some(PackageArgs {
                package: borrow_str(package)?,
                root: borrow_str(root)?,
                trust_dir: borrow_str(trust_dir)?,
                assets_root: borrow_str(assets_root)?,
            })
        }
    }
}

/// 校验签名（根公钥、证书、吊销、哈希、不早于已接受的 build），解出资源；不记下 build。
fn verify(args: &PackageArgs) -> Result<(LoadedPackage, PublicKey), String> {
    let root = PublicKey::from_base64(args.root.trim()).map_err(|e| format!("root key: {e}"))?;
    let mut trust = TrustStore::open(args.trust_dir).map_err(|e| format!("trust store: {e}"))?;
    trust.add_root(root.clone());
    let bytes = std::fs::read(args.package).map_err(|e| format!("{}: {e}", args.package))?;
    let package = nsh_engine::verify_package(&trust, &bytes, Path::new(args.assets_root))?;
    if package.app.id != UI_APP_ID {
        return Err(format!("package is for app `{}`, not `{UI_APP_ID}`", package.app.id));
    }
    Ok((package, root))
}

fn summary(package: &LoadedPackage) -> String {
    serde_json::json!({
        "id": package.app.id,
        "version": package.app.version,
        "build": package.app.build,
    })
    .to_string()
}

fn load_verified(ui: &SyUi, args: &PackageArgs) -> Result<String, String> {
    let (package, root) = verify(args)?;
    let info = summary(&package);
    *ui.pending.borrow_mut() = Some(Pending {
        trust_dir: PathBuf::from(args.trust_dir),
        root,
        receipt: package.receipt.clone(),
    });
    ui.view.set_asset_base(Some(AssetBase::Directory(package.assets.clone())));
    ui.view.load(App::Js(package.bundle));
    Ok(info)
}

/// 只校验、不加载（下载新界面包后、换上之前用）：成功时 `info` 得到 `{"id","version","build"}`。
/// 不需要界面实例，任何线程都可以调用。
///
/// # Safety
/// 字符串参数有效；`info`、`error` 为空或可写。
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sy_ui_verify_package(
    package_path: *const c_char,
    root_public_key: *const c_char,
    trust_dir: *const c_char,
    assets_root: *const c_char,
    info: *mut *mut c_char,
    error: *mut *mut c_char,
) -> bool {
    guarded(false, || {
        // SAFETY: 由调用者保证。
        let Some(args) = (unsafe { PackageArgs::borrow(package_path, root_public_key, trust_dir, assets_root) }) else {
            return false;
        };
        match verify(&args) {
            Ok((package, _)) => {
                // SAFETY: 由调用者保证。
                unsafe { write_string(info, &summary(&package)) };
                true
            }
            // SAFETY: 由调用者保证。
            Err(message) => unsafe { fail(error, &message) },
        }
    })
}

/// 确认最近一次 `sy_ui_load_package` 加载的包健康（首帧已画出）：记下它的 build，
/// 从此更早的 build 不再通过校验。没有待确认的包时什么也不做，返回 true。
///
/// # Safety
/// `ui` 有效；`error` 为空或可写。
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sy_ui_accept_package(ui: *mut SyUi, error: *mut *mut c_char) -> bool {
    guarded(false, || {
        // SAFETY: 由调用者保证。
        let Some(ui) = (unsafe { ui_ref(ui) }) else { return false };
        let Some(pending) = ui.pending.borrow_mut().take() else { return true };
        match accept(&pending) {
            Ok(()) => true,
            // SAFETY: 由调用者保证。
            Err(message) => unsafe { fail(error, &message) },
        }
    })
}

fn accept(pending: &Pending) -> Result<(), String> {
    let mut trust = TrustStore::open(&pending.trust_dir).map_err(|e| format!("trust store: {e}"))?;
    trust.add_root(pending.root.clone());
    trust.accept_receipt(&pending.receipt).map_err(|e| e.to_string())
}

fn run(ui: &SyUi, bundle: Bundle, assets_dir: &str) -> bool {
    // 换成非签名包：之前待确认的签名包不再确认。
    ui.pending.borrow_mut().take();
    ui.view.set_asset_base(Some(AssetBase::Directory(PathBuf::from(assets_dir))));
    ui.view.load(App::Js(bundle));
    true
}

/// # Safety
/// `error` 为空或可写。
unsafe fn fail(error: *mut *mut c_char, message: &str) -> bool {
    log::warn!("suoying-ui-bridge: {message}");
    // SAFETY: 由调用者保证。
    unsafe { write_string(error, message) };
    false
}

/// 停止引擎并释放界面。之后不再有回调。
///
/// # Safety
/// `ui` 为空，或是 `sy_ui_create` 返回且尚未释放的指针。
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sy_ui_destroy(ui: *mut SyUi) {
    guarded((), || {
        if ui.is_null() {
            return;
        }
        // SAFETY: 由调用者保证，来自 Box::into_raw。
        let ui = unsafe { Box::from_raw(ui) };
        *ui.callback.lock().unwrap_or_else(|e| e.into_inner()) = None;
        ui.view.stop();
    })
}
