fn main() -> anyhow::Result<()> {
    herdr_gitview::logx::init_panic_hook();
    let args: Vec<String> = std::env::args().collect();
    let mode = args.get(1).map(String::as_str);
    // The TUI plugin's commands: herdr starts them with a minimal PATH. The
    // app's (`json`, `app-*`) run with the app's own.
    if !matches!(mode, Some("json" | "app-setup" | "app-install")) {
        herdr_gitview::platform::augment_path();
    }
    // `json [--trace FILE] <op>`: the op names the log line.
    let op = match args.get(2).map(String::as_str) {
        Some("--trace") => args.get(4),
        _ => args.get(2),
    };
    herdr_gitview::logx::init(&match (mode, op) {
        (Some("json"), Some(op)) => format!("json {op}"),
        (mode, _) => mode.unwrap_or("?").to_string(),
    });
    match mode {
        Some("list") => herdr_gitview::list::run(),
        Some("preview") => herdr_gitview::preview::run(),
        Some("toggle") | None => herdr_gitview::orchestrate::toggle(),
        Some("toggle-tab") => herdr_gitview::orchestrate::toggle_tab(),
        Some("open") => herdr_gitview::orchestrate::open(),
        Some("close") => herdr_gitview::orchestrate::close(),
        Some("ask") => herdr_gitview::ask::run(),
        Some("pick-agent") => herdr_gitview::annotate::run_pick_agent(),
        Some("json") => herdr_gitview::appjson::run(&args[2..]),
        Some("app-setup") => herdr_gitview::appsetup::run(&args[2..]),
        Some("app-install") => herdr_gitview::appinstall::run(&args[2..]),
        Some(other) => {
            anyhow::bail!(
                "unknown mode: {other} (expected list|preview|toggle|toggle-tab|open|close|ask|pick-agent|json|app-setup|app-install)"
            )
        }
    }
}
