//! Shared fixtures for the integration tests: throwaway git repos and a fake
//! `herdr` binary that records its invocations and answers with canned JSON.

#![allow(dead_code)]

use std::path::{Path, PathBuf};
use std::process::Command;

/// The gitview binary, with its debug log kept out of the person's own
/// state folder.
pub fn gitview() -> Command {
    let mut cmd = Command::new(env!("CARGO_BIN_EXE_herdr-gitview"));
    cmd.env(
        "HERDR_PLUGIN_STATE_DIR",
        std::env::temp_dir().join(format!("gitview-test-state-{}", std::process::id())),
    );
    cmd
}

/// A throwaway git repo, removed on drop.
pub struct TempRepo {
    pub dir: PathBuf,
}

impl Drop for TempRepo {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.dir);
    }
}

pub fn git(dir: &Path, args: &[&str]) {
    let out = Command::new("git")
        .arg("-C")
        .arg(dir)
        .args(args)
        .env("GIT_AUTHOR_NAME", "t")
        .env("GIT_AUTHOR_EMAIL", "t@t")
        .env("GIT_COMMITTER_NAME", "t")
        .env("GIT_COMMITTER_EMAIL", "t@t")
        .output()
        .expect("spawn git");
    assert!(
        out.status.success(),
        "git {args:?} failed: {}",
        String::from_utf8_lossy(&out.stderr)
    );
}

/// Like [`git`], but tolerates a non-zero exit — a conflicting merge reports
/// failure after correctly leaving the conflict markers in place.
pub fn git_lenient(dir: &Path, args: &[&str]) {
    let _ = Command::new("git")
        .arg("-C")
        .arg(dir)
        .args(args)
        .env("GIT_AUTHOR_NAME", "t")
        .env("GIT_AUTHOR_EMAIL", "t@t")
        .env("GIT_COMMITTER_NAME", "t")
        .env("GIT_COMMITTER_EMAIL", "t@t")
        .output();
}

pub fn write(dir: &Path, rel: &str, content: &str) {
    let path = dir.join(rel);
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).unwrap();
    }
    std::fs::write(path, content).unwrap();
}

/// A repo with one committed file (`base.txt` = "one\ntwo\n") on `main`.
pub fn fixture(name: &str) -> TempRepo {
    let dir = std::env::temp_dir().join(format!(
        "gitview-scenario-{name}-{}-{:?}",
        std::process::id(),
        std::thread::current().id()
    ));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    git(&dir, &["init", "-q", "-b", "main"]);
    // Byte-exact on every OS (a Windows git checks out CRLF by default).
    git(&dir, &["config", "core.autocrlf", "false"]);
    write(&dir, "base.txt", "one\ntwo\n");
    git(&dir, &["add", "."]);
    git(&dir, &["commit", "-q", "-m", "base"]);
    // macOS /tmp is a symlink; on Windows no `\\?\` prefix, which git refuses.
    let dir = herdr_gitview::platform::canonical(&dir).unwrap();
    TempRepo { dir }
}

/// `examples/fake_herdr.rs` as a program: `cargo test` builds it into
/// `<target>/<profile>/examples/` (a filtered `cargo test --test x` doesn't:
/// then `cargo build --example fake_herdr` first). The herdr-gitview binary
/// is in `<target>/<profile>/` too.
fn fake_herdr_exe() -> PathBuf {
    let profile = Path::new(env!("CARGO_BIN_EXE_herdr-gitview"))
        .parent()
        .unwrap();
    let exe = profile
        .join("examples")
        .join(format!("fake_herdr{}", std::env::consts::EXE_SUFFIX));
    assert!(
        exe.exists(),
        "no {}: run `cargo build --example fake_herdr` (`cargo test` builds it)",
        exe.display()
    );
    exe
}

/// A fake `herdr` executable (`examples/fake_herdr.rs`, copied into `dir`):
/// logs every invocation (one line of argv per call) to `<dir>/herdr.log`,
/// answers `--version` with 0.7.4, `plugin pane open` with a canned pane
/// object, and `pane get` with success unless `<dir>/popup-dead` exists.
pub struct FakeHerdr {
    pub bin: PathBuf,
    pub log: PathBuf,
    pub dead_marker: PathBuf,
}

impl FakeHerdr {
    pub fn install(dir: &Path) -> FakeHerdr {
        let built = fake_herdr_exe();
        let bin = dir.join(built.file_name().unwrap());
        std::fs::copy(&built, &bin).unwrap_or_else(|e| panic!("copying {}: {e}", built.display()));
        FakeHerdr {
            bin,
            log: dir.join("herdr.log"),
            dead_marker: dir.join("popup-dead"),
        }
    }

    /// Every recorded invocation, one argv-line per call.
    pub fn calls(&self) -> Vec<String> {
        std::fs::read_to_string(&self.log)
            .unwrap_or_default()
            .lines()
            .map(str::to_string)
            .collect()
    }

    /// Mark the popup pane as dead (`pane get` starts failing).
    pub fn kill_popup(&self) {
        std::fs::write(&self.dead_marker, "").unwrap();
    }
}
