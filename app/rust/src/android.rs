//! The service can start without a Flutter engine. The Android class loader and FRB
//! load the same dynamic library and share the queue and runtime in this process.
use crate::backend::{RUNTIME, bootstrap};
use anyhow::Result;
use jni::{
    JNIEnv,
    objects::{JClass, JString},
    sys::jstring,
};
use serde_json::{Value, json};
use std::path::PathBuf;

fn call(data: String, input: String) -> Result<Value> {
    let command: Value = serde_json::from_str(&input)?;
    let e = bootstrap(PathBuf::from(data), PathBuf::new(), true)?;
    RUNTIME.block_on(async {
        let op = command["op"].as_str().unwrap_or("poll");
        if matches!(op, "pause" | "resume" | "cancel") {
            e.control(op, None).await?;
        }
        let mut q = e.downloads.lock().await;
        match op {
            "start" => q.mobile_enabled(true),
            "stop" => q.mobile_enabled(false),
            "suspend" => {
                q.suspend_mobile().await?;
                e.publish(&q);
            }
            "checked" => {
                if let Some(checks) = command["files"].as_array() {
                    for check in checks {
                        q.checked(
                            check["id"].as_i64().unwrap_or_default(),
                            check["uri"].as_str().unwrap_or_default().into(),
                            check["size"].as_u64().unwrap_or_default(),
                            check["error"].as_str().unwrap_or_default().into(),
                        );
                    }
                    q.advance()?;
                    e.publish(&q);
                }
            }
            "export" => {
                q.finish_export(
                    command["id"].as_i64().unwrap_or_default(),
                    command["uri"].as_str().unwrap_or_default().into(),
                    command["skipped"].as_bool().unwrap_or(false),
                    command["error"].as_str().unwrap_or_default().into(),
                )?;
                e.publish(&q);
            }
            _ => {}
        }
        if op != "poll" {
            e.wake.notify_one()
        }
        let rows = e.events.borrow();
        let mut active = 0;
        let mut speed = 0i64;
        let mut progress = 0.;
        let mut paused = 0;
        let mut failed = 0;
        let mut name = "";
        for row in rows.iter() {
            match row.state.as_str() {
                "paused" => paused += 1,
                "failed" => failed += 1,
                "running" | "waiting" | "rendering" | "exporting" => {
                    active += 1;
                    speed += row.speed;
                    progress += row.fraction;
                    if row.state != "waiting" {
                        name = row.relative.rsplit('/').next().unwrap_or_default()
                    }
                }
                _ => {}
            }
        }
        Ok(
            json!({"active":active,"speed":speed,"progress":progress,"paused":paused,
            "failed":failed,"name":name,"export":q.next_export(),"checks":q.pending_checks()}),
        )
    })
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_heartalborada_collection_1down_Native_call(
    mut env: JNIEnv<'_>,
    _class: JClass<'_>,
    directory: JString<'_>,
    command: JString<'_>,
) -> jstring {
    let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| -> Result<Value> {
        let data: String = env.get_string(&directory)?.into();
        let input: String = env.get_string(&command)?.into();
        call(data, input)
    }));
    let json = match result {
        Ok(Ok(v)) => v,
        Ok(Err(err)) => json!({"error":err.to_string()}),
        Err(_) => json!({"error":"下载服务初始化失败"}),
    };
    env.new_string(json.to_string())
        .map(|s| s.into_raw())
        .unwrap_or(std::ptr::null_mut())
}
