//! Shows PowerPoint files (.pptx) with their animations, buttons and sounds. Needs no internet.
//!
//! ```no_run
//! pptxed::show("lesson.pptx").unwrap();
//! ```

use base64::{engine::general_purpose::STANDARD, Engine};

const PLAYER: &str = include_str!("pptxed.html");

/// The show as one web page, for a web view of your own. `pptx` is the content of the file.
pub fn html(pptx: &[u8]) -> String {
    format!(
        "{PLAYER}<script>pptxed.open(\"{}\")</script>",
        STANDARD.encode(pptx)
    )
}

#[cfg(feature = "window")]
pub use window::show;

#[cfg(feature = "window")]
mod window {
    use std::{borrow::Cow, error::Error, path::Path};
    use tao::{
        dpi::LogicalSize,
        event::{Event, WindowEvent},
        event_loop::{ControlFlow, EventLoop},
        platform::run_return::EventLoopExtRunReturn,
        window::WindowBuilder,
    };
    use wry::{
        http::{header::CONTENT_TYPE, Response},
        NewWindowResponse, WebViewBuilder,
    };

    /// Shows the PowerPoint in a window and returns when it is closed or the show is over.
    /// Call it from the main thread.
    pub fn show(path: impl AsRef<Path>) -> Result<(), Box<dyn Error>> {
        let path = path.as_ref();
        let page = super::html(&std::fs::read(path)?).into_bytes();

        let mut events = EventLoop::new();
        let over = events.create_proxy();
        let window = WindowBuilder::new()
            .with_title(path.file_name().unwrap_or_default().to_string_lossy())
            .with_inner_size(LogicalSize::new(1280.0, 720.0))
            .build(&events)?;
        let view = WebViewBuilder::new()
            // Not with_html: Windows takes no more than 2 MB there.
            .with_custom_protocol("pptxed".into(), move |_, _| {
                let page: Cow<[u8]> = page.clone().into();
                Response::builder()
                    .header(CONTENT_TYPE, "text/html; charset=utf-8")
                    .body(page)
                    .unwrap()
            })
            .with_url("pptxed://localhost")
            .with_autoplay(true)
            .with_background_color((0, 0, 0, 255))
            .with_initialization_script(
                "addEventListener('load', () => { pptxed.onEnd = () => ipc.postMessage('end') })",
            )
            .with_ipc_handler(move |_| {
                let _ = over.send_event(());
            })
            .with_new_window_req_handler(|url, _| {
                // Only web and mail addresses: pptxed reads no others from a file.
                let _ = open::that_detached(url);
                NewWindowResponse::Deny
            });
        #[cfg(any(target_os = "windows", target_os = "macos"))]
        let _view = view.build(&window)?;
        #[cfg(not(any(target_os = "windows", target_os = "macos")))]
        let _view = {
            use tao::platform::unix::WindowExtUnix;
            use wry::WebViewBuilderExtUnix;
            view.build_gtk(
                window
                    .default_vbox()
                    .ok_or("the window has no room for the show")?,
            )?
        };

        events.run_return(|event, _, flow| {
            *flow = match event {
                Event::UserEvent(())
                | Event::WindowEvent {
                    event: WindowEvent::CloseRequested,
                    ..
                } => ControlFlow::Exit,
                _ => ControlFlow::Wait,
            }
        });
        Ok(())
    }
}

/// For C: see pptxed.h.
mod c {
    use std::{
        ffi::{c_char, CStr, CString},
        ptr::null_mut,
    };

    /// # Safety
    /// `path` is null or ends with a zero.
    unsafe fn text(path: *const c_char) -> Option<String> {
        if path.is_null() {
            return None;
        }
        Some(CStr::from_ptr(path).to_str().ok()?.to_owned())
    }

    /// # Safety
    /// `path` is null or ends with a zero.
    #[cfg(feature = "window")]
    #[no_mangle]
    pub unsafe extern "C" fn pptxed_show(path: *const c_char) -> i32 {
        let Some(path) = text(path) else { return 1 };
        // A panic must not reach C.
        match std::panic::catch_unwind(|| super::show(path).map_err(|e| e.to_string())) {
            Ok(Ok(())) => 0,
            Ok(Err(problem)) => {
                eprintln!("pptxed: {problem}");
                1
            }
            Err(_) => 1,
        }
    }

    /// # Safety
    /// `path` is null or ends with a zero.
    #[no_mangle]
    pub unsafe extern "C" fn pptxed_html(path: *const c_char) -> *mut c_char {
        text(path)
            .and_then(|path| std::fs::read(path).ok())
            .and_then(|pptx| CString::new(super::html(&pptx)).ok())
            .map_or(null_mut(), CString::into_raw)
    }

    /// # Safety
    /// `html` is null or came from `pptxed_html`, and is freed once.
    #[no_mangle]
    pub unsafe extern "C" fn pptxed_free(html: *mut c_char) {
        if !html.is_null() {
            drop(CString::from_raw(html));
        }
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn the_file_is_in_the_page() {
        let page = super::html(b"PK slides");
        assert!(page.starts_with("<!DOCTYPE html>"));
        assert!(page.ends_with("<script>pptxed.open(\"UEsgc2xpZGVz\")</script>"));
    }
}
