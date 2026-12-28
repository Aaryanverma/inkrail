//! The only raw pointers crossing the desk boundary. The platform owns one
//! core, serializes dispatch, and releases each owned reply via string_free.
use super::*;
use std::ffi::{c_char, CStr};
use std::ptr::null_mut;

unsafe fn text<'a>(p: *const c_char) -> Option<&'a str> {
    if p.is_null() {
        return None;
    }
    CStr::from_ptr(p).to_str().ok()
}

fn owned(s: String) -> *mut c_char {
    CString::new(s).map_or(null_mut(), CString::into_raw)
}

fn reply(id: u64, result: Result<Value>) -> *mut c_char {
    let (value, error) = match result {
        Ok(value) => (value, None),
        Err(e) => (Value::Null, Some(e.to_string())),
    };
    // Treat the reply as JSON data even if a document contains JS syntax,
    // control characters or special property names such as "__proto__".
    let data = json!({"id":id,"value":value,"error":error}).to_string();
    owned(format!(
        "window.__inkrailReply(JSON.parse({}))",
        Value::String(data)
    ))
}

#[no_mangle]
unsafe extern "C" fn inkrail_core_new(profile: *const c_char) -> *mut InkrailCore {
    let Some(dir) = text(profile) else {
        return null_mut();
    };
    InkrailCore::new(Path::new(dir)).map_or(null_mut(), |c| Box::into_raw(Box::new(c)))
}

#[no_mangle]
unsafe extern "C" fn inkrail_core_token(core: *const InkrailCore) -> *const c_char {
    core.as_ref().map_or(std::ptr::null(), |c| c.token.as_ptr())
}

#[no_mangle]
unsafe extern "C" fn inkrail_core_free(core: *mut InkrailCore) {
    if !core.is_null() {
        drop(Box::from_raw(core));
    }
}

#[no_mangle]
unsafe extern "C" fn inkrail_string_free(s: *mut c_char) {
    if !s.is_null() {
        drop(CString::from_raw(s));
    }
}

#[no_mangle]
unsafe extern "C" fn inkrail_core_dialog(
    token: *const c_char,
    packet: *const c_char,
    suggestion: *mut *mut c_char,
) -> i32 {
    let Some(out) = suggestion.as_mut() else {
        return -1;
    };
    *out = null_mut();
    let (Some(key), Some(raw)) = (text(token), text(packet)) else {
        return -1;
    };
    let Some(req) = Request::authenticated(key, raw) else {
        return -1;
    };
    let Ok((kind, name)) = req.dialog() else {
        return -1;
    };
    if let Some(name) = name {
        *out = owned(name);
        if out.is_null() {
            return -1;
        }
    }
    kind
}

#[no_mangle]
unsafe extern "C" fn inkrail_core_dispatch(
    core: *mut InkrailCore,
    packet: *const c_char,
    action: *mut i32,
    selection: *const c_char,
) -> *mut c_char {
    let Some(out) = action.as_mut() else {
        return null_mut();
    };
    *out = Action::None as i32;
    let (Some(core), Some(raw)) = (core.as_mut(), text(packet)) else {
        return null_mut();
    };
    let Some(req) = Request::authenticated(core.token.to_str().unwrap_or_default(), raw) else {
        return null_mut();
    };
    let choice = text(selection);
    if !selection.is_null() && choice.is_none() {
        return reply(
            req.id,
            Err(anyhow::anyhow!("The selected path is not valid UTF-8.")),
        );
    }
    match core.handle(&req, choice) {
        Ok((action, value)) => {
            *out = action as i32;
            if action == Action::Print {
                null_mut()
            } else {
                reply(req.id, Ok(value))
            }
        }
        Err(error) => reply(req.id, Err(error)),
    }
}

#[no_mangle]
unsafe extern "C" fn inkrail_core_print_job(
    core: *mut InkrailCore,
    path: *mut *mut c_char,
    width: *mut f64,
    height: *mut f64,
) -> i32 {
    let (Some(out), Some(w), Some(h)) = (path.as_mut(), width.as_mut(), height.as_mut()) else {
        return 0;
    };
    *out = null_mut();
    let Some(job) = core.as_ref().and_then(|c| c.print.as_ref()) else {
        return 0;
    };
    let Some(file) = job.temporary().to_str() else {
        return 0;
    };
    *out = owned(file.into());
    *w = job.width;
    *h = job.height;
    i32::from(!out.is_null())
}

#[no_mangle]
unsafe extern "C" fn inkrail_core_finish_print(
    core: *mut InkrailCore,
    success: i32,
) -> *mut c_char {
    let Some(job) = core.as_mut().and_then(|c| c.print.take()) else {
        return null_mut();
    };
    reply(job.id, job.finish(success != 0).map(|_| Value::Bool(true)))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn wrong_token_and_malformed_packets_do_not_trigger_native_actions() {
        let dir = tempfile::tempdir().unwrap();
        let mut core = InkrailCore::new(dir.path()).unwrap();
        for packet in [
            "{",
            r#"{"id":1,"token":"wrong","op":"import","args":{}}"#,
            r#"{"id":2,"token":"","op":"windowClosed","args":{}}"#,
        ] {
            let raw = CString::new(packet).unwrap();
            let mut suggestion = null_mut();
            let mut action = -1;
            unsafe {
                assert_eq!(
                    inkrail_core_dialog(core.token.as_ptr(), raw.as_ptr(), &mut suggestion),
                    -1
                );
                assert!(suggestion.is_null());
                assert!(inkrail_core_dispatch(
                    &mut core,
                    raw.as_ptr(),
                    &mut action,
                    std::ptr::null()
                )
                .is_null());
            }
            assert_eq!(action, 0);
        }
    }

    #[test]
    fn bridge_replies_treat_arbitrary_document_text_as_data() {
        let value = json!({"text":"\u{0}\\\");alert(1);//\u{2028}🐈","__proto__":{"custom":true}});
        let script = reply(3, Ok(value.clone()));
        let body = unsafe { text(script).unwrap() };
        let literal = body
            .strip_prefix("window.__inkrailReply(JSON.parse(")
            .unwrap()
            .strip_suffix("))")
            .unwrap();
        let payload: String = serde_json::from_str(literal).unwrap();
        let envelope: Value = serde_json::from_str(&payload).unwrap();
        assert_eq!(envelope, json!({"id":3,"value":value,"error":null}));
        unsafe { inkrail_string_free(script) };
    }

    #[test]
    fn pdf_workflow_does_not_grant_overlapping_jobs_or_finish_before_the_printer() {
        let dir = tempfile::tempdir().unwrap();
        let mut core = InkrailCore::new(dir.path()).unwrap();
        let req = |op: &str, args| Request {
            id: 42,
            token: String::new(),
            op: op.into(),
            args,
        };
        let begin = req("beginPdfExport", json!({}));
        assert_eq!(
            core.handle(&begin, None).unwrap(),
            (Action::None, json!(false))
        );
        assert_eq!(
            core.handle(&begin, Some("1")).unwrap(),
            (Action::PdfBegin, json!(true))
        );
        assert_eq!(
            core.handle(&begin, Some("1")).unwrap(),
            (Action::None, json!(false))
        );
        let export = req("exportPDF", json!({"width":640,"height":900}));
        let finish = req("endPdfExport", json!(true));
        let path = dir.path().join("test.pdf");
        assert_eq!(
            core.handle(&export, path.to_str()).unwrap().0,
            Action::Print
        );
        assert!(core.handle(&finish, None).is_err());
        assert!(core.handle(&export, path.to_str()).is_err());
        let mut tmp = null_mut();
        let (mut w, mut h) = (0.0, 0.0);
        unsafe {
            assert_eq!(
                inkrail_core_print_job(&mut core, &mut tmp, &mut w, &mut h),
                1
            );
            assert_eq!((w, h), (640.0, 900.0));
            std::fs::write(text(tmp).unwrap(), b"%PDF-1.7\n").unwrap();
            inkrail_string_free(tmp);
            let script = inkrail_core_finish_print(&mut core, 1);
            assert!(!script.is_null());
            inkrail_string_free(script);
        }
        assert!(path.exists());
        assert_eq!(core.handle(&finish, None).unwrap().0, Action::PdfEnd);
    }
}
