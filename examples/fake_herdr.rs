//! A stand-in for the herdr TUI's `herdr` CLI, for the scenario tests
//! (`tests/common/mod.rs`, `FakeHerdr`): a real exe, so it runs the same on
//! every OS. Each test copies it into a folder of its own; beside the copy
//! it appends its argv, space-joined, as one line to `herdr.log`, and
//! answers:
//! - `--version`: `herdr 0.7.4`;
//! - `plugin …` (pane open, focus): a canned pane object;
//! - `pane get …`: success, unless `popup-dead` is there beside it;
//! - anything else: an empty result.

use std::io::Write;

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let exe = std::env::current_exe().expect("own path");
    let dir = exe.parent().expect("a folder");
    if let Ok(mut file) = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(dir.join("herdr.log"))
    {
        let _ = file.write_all(format!("{}\n", args.join(" ")).as_bytes());
    }
    let dead = dir.join("popup-dead").exists();
    match args.first().map(String::as_str) {
        Some("--version") => println!("herdr 0.7.4"),
        Some("plugin") => println!(
            r#"{{"id":"cli:plugin","result":{{"plugin_pane":{{"pane":{{"pane_id":"wT:pPOP","tab_id":"wT:t1"}}}}}}}}"#
        ),
        Some("pane") if args.get(1).map(String::as_str) == Some("get") && dead => {
            println!(r#"{{"error":{{"code":"pane_not_found","message":"gone"}}}}"#);
            std::process::exit(1);
        }
        Some("pane") => println!(r#"{{"id":"cli:pane","result":{{}}}}"#),
        _ => println!(r#"{{"id":"cli","result":{{}}}}"#),
    }
}
