mod app;
mod editor;
mod event;
mod mouse;
mod pages;
use collection_core::{resource, settings, task};
#[cfg(test)]
mod tests;
mod theme;

use app::App;
use ratatui::crossterm::{
    event::{
        self as input, DisableBracketedPaste, DisableMouseCapture, EnableBracketedPaste,
        EnableMouseCapture, Event, MouseEventKind,
    },
    execute,
};
use std::{
    io::{self, IsTerminal},
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};

struct TerminalGuard;

impl Drop for TerminalGuard {
    fn drop(&mut self) {
        let _ = execute!(io::stdout(), DisableMouseCapture, DisableBracketedPaste);
        ratatui::restore();
    }
}

// Polling input and rendering can block. Keep the scheduler on the Tokio
// runtime and release the state lock before waiting for a terminal event.
struct Session {
    state: Arc<Mutex<App>>,
    wake: Arc<tokio::sync::Notify>,
    driver: tokio::task::JoinHandle<()>,
}

impl Session {
    fn new(app: App) -> Self {
        let state = Arc::new(Mutex::new(app));
        let wake = Arc::new(tokio::sync::Notify::new());
        let driver = {
            let state = state.clone();
            let wake = wake.clone();
            tokio::spawn(async move {
                loop {
                    let active = {
                        let mut app = state.lock().unwrap();
                        if app.quit {
                            break;
                        }
                        app.update();
                        app.loading().is_some()
                            || app.queue.pending() > 0
                            || app.updates.pending.is_some()
                    };
                    if active {
                        tokio::select! {
                            _ = tokio::time::sleep(Duration::from_millis(75)) => {},
                            _ = wake.notified() => {},
                        }
                    } else {
                        wake.notified().await;
                    }
                }
            })
        };
        Self {
            state,
            wake,
            driver,
        }
    }
}
impl Drop for Session {
    fn drop(&mut self) {
        self.driver.abort();
    }
}

/// 在 Tokio 多线程运行时的主线程运行终端事件循环。
pub fn run() -> Result<(), Box<dyn std::error::Error>> {
    if !io::stdin().is_terminal() || !io::stdout().is_terminal() {
        return Err("请在交互式终端中运行 Collection Down".into());
    }
    let mut app = App::new()?;
    app.updates.refresh();
    if app.modal.is_none() && app.updates.view.as_ref().is_some_and(|v| v.automatic) {
        app.updates.start(false);
    }
    let session = Session::new(app);
    let _guard = TerminalGuard;
    let mut terminal = ratatui::try_init()?;
    execute!(io::stdout(), EnableBracketedPaste, EnableMouseCapture)?;
    loop {
        let busy = {
            let mut app = session.state.lock().unwrap();
            if app.quit {
                break;
            }
            terminal.draw(|frame| app.render(frame))?;
            app.loading().is_some() || app.queue.pending() > 0 || app.updates.pending.is_some()
        };
        // 只在有请求或下载时定时刷新，空闲时等待键盘或鼠标事件。
        let deadline = Instant::now() + Duration::from_millis(100);
        loop {
            if busy {
                let remaining = deadline.saturating_duration_since(Instant::now());
                if remaining.is_zero() || !input::poll(remaining)? {
                    break;
                }
            }
            let event = input::read()?;
            if matches!(&event, Event::Mouse(m) if matches!(m.kind, MouseEventKind::Moved | MouseEventKind::Up(_) | MouseEventKind::Drag(_)))
            {
                continue;
            }
            session.state.lock().unwrap().handle(event);
            session.wake.notify_one();
            break;
        }
    }
    Ok(())
}
