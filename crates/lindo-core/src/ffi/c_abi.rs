// @contract
// Owned state:    HOST_NET_EVENT_SEQ
// Inputs/Events:  lindo_core_{invoke,cancel,set_foreground,notify_ui_activity,call_sync,free_string}
// Forbidden:      missing catch_unwind on extern C entry points
// Log tag:        [ffi.c_abi]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test verify_bdd

use super::*;

#[no_mangle]
pub extern "C" fn lindo_core_invoke(
    call_id: u64,
    cmd_utf8: *const c_char,
    args_json_utf8: *const c_char,
) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        if call_id == 0 {
            return -4;
        }
        let (Some(ffi_host), Some(host_handle)) =
            (NATIVE_FFI_HOST.get().cloned(), global_core_host().cloned())
        else {
            return -1;
        };
        let Some(cmd) = cstr_to_string(cmd_utf8) else {
            return -2;
        };
        let args: Value = match optional_cstr_checked(args_json_utf8) {
            Err(()) => return -3,
            Ok(None) => json!({}),
            Ok(Some(raw)) if raw.trim().is_empty() => json!({}),
            Ok(Some(raw)) => match serde_json::from_str(&raw) {
                Ok(val) => val,
                Err(_) => return -3,
            },
        };

        let call_seq = ACTIVE_CALL_SEQ.fetch_add(1, Ordering::Relaxed);
        // Reserve `call_id` BEFORE spawning so duplicate active `call_id`s are rejected (-5)
        // instead of overwriting another in-flight task's AbortHandle or cross-removing it on exit.
        {
            let Ok(mut active) = ffi_host.active_calls.lock();
            if active.contains_key(&call_id) {
                return -5;
            }
            active.insert(call_id, (call_seq, ActiveCallSlot::Starting));
        }

        // Guard against any runtime panic between reserving `call_id` and spawning the waiter task
        // so `active_calls` never leaks a permanently occupied `call_id` slot.
        struct ActiveCallReservation {
            ffi_host: Arc<NativeFfiHost>,
            call_id: u64,
            call_seq: u64,
            abort_handle: Option<tokio::task::AbortHandle>,
            armed: bool,
        }
        impl Drop for ActiveCallReservation {
            fn drop(&mut self) {
                if !self.armed {
                    return;
                }
                if let Some(handle) = self.abort_handle.take() {
                    handle.abort();
                }
                // `SafeMutex::lock()` returns `Result<_, Infallible>` (poison-immune), so this
                // irrefutable pattern is guaranteed at compile time never to panic during unwind.
                let Ok(mut active) = self.ffi_host.active_calls.lock();
                if active
                    .get(&self.call_id)
                    .is_some_and(|(seq, _)| *seq == self.call_seq)
                {
                    active.remove(&self.call_id);
                }
            }
        }
        let mut reservation = ActiveCallReservation {
            ffi_host: Arc::clone(&ffi_host),
            call_id,
            call_seq,
            abort_handle: None,
            armed: true,
        };

        let rt = ensure_tokio_runtime_handle();
        let engine = Arc::clone(&ffi_host.engine);
        let inner_handle = rt.spawn(async move {
            dispatch_ffi_command_json(&host_handle, &engine, &cmd, args).await
        });
        let abort_handle = inner_handle.abort_handle();
        reservation.abort_handle = Some(abort_handle.clone());
        {
            let Ok(mut active) = ffi_host.active_calls.lock();
            if let Some((stored_seq, slot)) = active.get_mut(&call_id) {
                if *stored_seq == call_seq {
                    match slot {
                        ActiveCallSlot::CancelledBeforeStart => {
                            abort_handle.abort();
                            active.remove(&call_id);
                        }
                        ActiveCallSlot::Starting => {
                            *slot = ActiveCallSlot::Running(abort_handle);
                        }
                        ActiveCallSlot::Running(_) => {}
                    }
                }
            }
        }
        let ffi_host_wait = Arc::clone(&ffi_host);
        rt.spawn(async move {
            let outcome = inner_handle.await;
            {
                let Ok(mut active) = ffi_host_wait.active_calls.lock();
                if active.get(&call_id).is_some_and(|(seq, _)| *seq == call_seq) {
                    active.remove(&call_id);
                }
            }
            match outcome {
                Ok(Ok(text)) => {
                    ffi_host_wait.invoke_callback_owned(call_id, None, text);
                }
                Ok(Err(err)) => {
                    ffi_host_wait.invoke_callback_owned(call_id, Some(&err), "null".to_string());
                }
                Err(join_err) if join_err.is_cancelled() => {
                    ffi_host_wait.invoke_callback_owned(
                        call_id,
                        Some("request_cancelled"),
                        "null".to_string(),
                    );
                }
                Err(join_err) => {
                    ffi_host_wait.invoke_callback_owned(
                        call_id,
                        Some(&format!("internal async panic: {join_err}")),
                        "null".to_string(),
                    );
                }
            }
        });
        reservation.armed = false;
        0
    }))
    .unwrap_or(-99)
}

#[no_mangle]
pub extern "C" fn lindo_core_cancel(call_id: u64) -> i32 {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        if call_id == 0 {
            return 0;
        }
        let Some(ffi_host) = NATIVE_FFI_HOST.get() else {
            return -1;
        };
        let Ok(mut active) = ffi_host.active_calls.lock();
        match active.remove(&call_id) {
            Some((_, ActiveCallSlot::Running(handle))) => {
                handle.abort();
                1
            }
            Some((seq, ActiveCallSlot::Starting)) => {
                active.insert(call_id, (seq, ActiveCallSlot::CancelledBeforeStart));
                1
            }
            Some((seq, ActiveCallSlot::CancelledBeforeStart)) => {
                active.insert(call_id, (seq, ActiveCallSlot::CancelledBeforeStart));
                0
            }
            None => 0,
        }
    }))
    .unwrap_or(-99)
}

pub(super) static HOST_NET_EVENT_SEQ: AtomicU64 = AtomicU64::new(1);

pub(crate) fn notify_ffi_host_network_changed(snapshot: Option<String>) {
    let parsed_sig = snapshot
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty() && *s != "{}")
        .map(|raw| {
            serde_json::from_str::<Value>(raw)
                .ok()
                .and_then(|v| {
                    v.get("signature")
                        .and_then(Value::as_str)
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                        .map(ToOwned::to_owned)
                })
                .unwrap_or_else(|| raw.to_string())
        });
    let native_sig = parsed_sig.unwrap_or_else(|| {
        format!(
            "host_net_event:{}",
            HOST_NET_EVENT_SEQ.fetch_add(1, Ordering::Relaxed)
        )
    });
    if let (Some(ffi_host), Some(host_handle)) =
        (NATIVE_FFI_HOST.get().cloned(), global_core_host().cloned())
    {
        spawn_async(async move {
            ffi_host
                .engine
                .on_network_changed(&host_handle, &native_sig)
                .await;
        });
    }
}

#[no_mangle]
pub extern "C" fn lindo_core_set_foreground(active: i32) {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let is_active = active != 0;
        if let Some(ffi_host) = NATIVE_FFI_HOST.get() {
            ffi_host
                .foreground_visible
                .store(is_active, Ordering::Release);
        }
        crate::bridge::set_main_window_active(is_active);
        if let (Some(ffi_host), Some(host_handle)) =
            (NATIVE_FFI_HOST.get().cloned(), global_core_host().cloned())
        {
            let now_ms = now_epoch_ms();
            spawn_async(async move {
                ffi_host
                    .engine
                    .handle_foreground_transition(&host_handle, is_active, now_ms)
                    .await;
            });
        }
    }));
}

#[no_mangle]
pub extern "C" fn lindo_core_notify_ui_activity(activity_json_utf8: *const c_char) {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let (Some(ffi_host), Some(host_handle)) = (NATIVE_FFI_HOST.get(), global_core_host())
        else {
            return;
        };
        let Some(raw) = cstr_to_string(activity_json_utf8) else {
            return;
        };
        if let Ok(payload) = serde_json::from_str::<UiActivityEventPayload>(&raw) {
            ffi_host.engine.handle_ui_activity_event(host_handle, payload);
        }
    }));
}


#[no_mangle]
pub extern "C" fn lindo_core_call_sync(
    cmd_utf8: *const c_char,
    args_json_utf8: *const c_char,
) -> *mut c_char {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let cmd = cstr_to_string(cmd_utf8).unwrap_or_default();
        let args_str = cstr_to_string(args_json_utf8).unwrap_or_else(|| "{}".to_string());
        let serialized = call_sync_str(&cmd, &args_str);
        sanitize_cstring(&serialized).into_raw()
    }))
    .unwrap_or_else(|_| {
        sanitize_cstring("{\"ok\":false,\"error\":\"internal panic in lindo_core_call_sync\"}")
            .into_raw()
    })
}

/// Releases an owned C string previously returned by [`lindo_core_call_sync`].
///
/// # Safety
/// - `ptr` must either be `NULL` (a safe no-op) or a non-null pointer originally allocated and
///   returned by [`lindo_core_call_sync`] via `CString::into_raw`.
/// - Each returned pointer may be passed to `lindo_core_free_string` at most once.
/// - Callers must NEVER pass pointers borrowed during [`LindoCoreEventCallback`] /
///   [`LindoCoreOpenUrlCallback`] or pointers allocated outside Rust's allocator.
#[no_mangle]
pub unsafe extern "C" fn lindo_core_free_string(ptr: *mut c_char) {
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        if !ptr.is_null() {
            let _ = unsafe { CString::from_raw(ptr) };
        }
    }));
}
