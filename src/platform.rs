//! What differs between macOS, Linux and Windows, in one place: process
//! groups and killing a tree, what counts as a program, the home folder, the
//! system's text opener, and path forms. The rest of the engine calls these
//! and holds no `cfg` of its own.

use std::ffi::OsString;
use std::path::{Path, PathBuf};
use std::process::{Child, Command};

#[cfg(windows)]
use std::os::windows::process::CommandExt;

#[cfg(windows)]
const CREATE_NO_WINDOW: u32 = windows_sys::Win32::System::Threading::CREATE_NO_WINDOW;

/// Start `cmd` as the leader of its own process group, so [`kill_tree`]
/// ends it and whatever it started. Windows: its own console process group,
/// with no console window (the app's `exec` runs us without one; a console
/// child would flash a window).
pub fn new_process_group(cmd: &mut Command) {
    #[cfg(unix)]
    {
        use std::os::unix::process::CommandExt;
        cmd.process_group(0);
    }
    #[cfg(windows)]
    cmd.creation_flags(
        CREATE_NO_WINDOW | windows_sys::Win32::System::Threading::CREATE_NEW_PROCESS_GROUP,
    );
}

/// No console window for `cmd` on Windows (a console program started from
/// the app's GUI `exec` would flash one). Elsewhere nothing.
pub fn quiet(cmd: &mut Command) -> &mut Command {
    #[cfg(windows)]
    cmd.creation_flags(CREATE_NO_WINDOW);
    cmd
}

/// Kill `child` and everything it started, and reap it. The child must have
/// been spawned through [`new_process_group`] and not reaped yet (so its id
/// is still its own).
pub fn kill_tree(child: &mut Child) {
    #[cfg(unix)]
    // SAFETY: kill(2) with a negative pid signals that process group: the
    // child's own, which nothing else of ours belongs to.
    unsafe {
        libc::kill(-(child.id() as libc::pid_t), libc::SIGKILL);
    }
    #[cfg(windows)]
    {
        let root = std::env::var_os("SystemRoot").unwrap_or_else(|| r"C:\Windows".into());
        let _ = quiet(&mut Command::new(
            PathBuf::from(root).join("System32").join("taskkill.exe"),
        ))
        .args(["/PID", &child.id().to_string(), "/T", "/F"])
        .stdin(std::process::Stdio::null())
        .output();
    }
    let _ = child.kill();
    let _ = child.wait();
}

/// Whether `path` is a program this OS runs: an executable file (Unix: any
/// execute bit; Windows: any file, the extension says what it is).
pub fn is_executable(path: &Path) -> bool {
    let Ok(meta) = std::fs::metadata(path) else {
        return false;
    };
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        meta.is_file() && meta.permissions().mode() & 0o111 != 0
    }
    #[cfg(not(unix))]
    {
        meta.is_file()
    }
}

/// The file names a program called `name` may have: Windows adds each
/// `PATHEXT` extension (`.COM;.EXE;.BAT;.CMD` when unset) to a name without
/// one; elsewhere just `name`.
pub fn exe_candidates(name: &str) -> Vec<String> {
    if cfg!(windows) && Path::new(name).extension().is_none() {
        let pathext = std::env::var("PATHEXT").unwrap_or_else(|_| ".COM;.EXE;.BAT;.CMD".into());
        pathext
            .split(';')
            .filter(|e| !e.is_empty())
            .map(|e| format!("{name}{}", e.to_ascii_lowercase()))
            .collect()
    } else {
        vec![name.to_string()]
    }
}

/// Whether `name` names a file by its path (has a folder separator) rather
/// than a program to find on `PATH`.
pub fn is_path(name: &str) -> bool {
    name.contains('/') || (cfg!(windows) && name.contains('\\'))
}

/// Unix: put the folders programs are usually installed in (Homebrew,
/// `~/.local/bin`, `~/.cargo/bin`) after `PATH`, so git and nvim are found
/// when herdr starts the TUI plugin's commands with a minimal `PATH` (a
/// herdr started from the macOS GUI has `/usr/bin:/bin:/usr/sbin:/sbin`).
/// Windows passes its own `PATH` on: nothing to add. Call first thing in
/// `main`, before any thread starts.
pub fn augment_path() {
    if cfg!(windows) {
        return;
    }
    let mut dirs: Vec<PathBuf> = std::env::var_os("PATH")
        .map(|path| std::env::split_paths(&path).collect())
        .unwrap_or_default();
    let home = home_dir();
    let extra = ["/opt/homebrew/bin", "/usr/local/bin"]
        .into_iter()
        .map(PathBuf::from)
        .chain(
            [".local/bin", ".cargo/bin"]
                .into_iter()
                .filter_map(|d| home.as_ref().map(|h| h.join(d))),
        );
    for dir in extra {
        if !dirs.contains(&dir) {
            dirs.push(dir);
        }
    }
    if let Ok(path) = std::env::join_paths(dirs) {
        // SAFETY: called before any thread starts (see above).
        unsafe { std::env::set_var("PATH", path) };
    }
}

/// The processes `pid` started (`pgrep -P`). Windows: none (finding an
/// nvim by its pid's auto-listen socket is Unix's naming anyway).
pub fn child_pids(pid: u64) -> Vec<u64> {
    if cfg!(windows) {
        return Vec::new();
    }
    Command::new("pgrep")
        .args(["-P", &pid.to_string()])
        .output()
        .map(|out| {
            String::from_utf8_lossy(&out.stdout)
                .lines()
                .filter_map(|l| l.trim().parse().ok())
                .collect()
        })
        .unwrap_or_default()
}

/// The person's home folder: `HOME`, else (Windows) `USERPROFILE`.
pub fn home_dir() -> Option<PathBuf> {
    let var = |k: &str| std::env::var_os(k).filter(|v| !v.is_empty());
    var("HOME")
        .or_else(|| var("USERPROFILE"))
        .map(PathBuf::from)
}

/// The system's text opener, as an argv the file goes after, and its name:
/// macOS `open -t` (the default text editor), Windows Notepad (in every
/// Windows), elsewhere `xdg-open` when it's on `PATH`. No line, no pane.
pub fn system_opener() -> Option<(Vec<String>, &'static str)> {
    if cfg!(target_os = "macos") {
        let open = Path::new("/usr/bin/open");
        is_executable(open).then(|| (vec![open.display().to_string(), "-t".to_string()], "open"))
    } else if cfg!(windows) {
        let root = std::env::var_os("SystemRoot").unwrap_or_else(|| OsString::from(r"C:\Windows"));
        let notepad = PathBuf::from(root).join("System32").join("notepad.exe");
        is_executable(&notepad).then(|| (vec![notepad.display().to_string()], "notepad"))
    } else {
        Some((vec![crate::editor::on_path("xdg-open")?], "xdg-open"))
    }
}

/// The local socket a view's socket file `path` stands for: that path on
/// Unix; on Windows, where a socket is a named pipe and not a file, the pipe
/// `\\.\pipe\herdr-gitview-<hash of the path>-<file name>`, so it is
/// unique per path and still reads like the file it stands for.
pub fn local_socket(path: &Path) -> PathBuf {
    if cfg!(windows) {
        let full = path.to_string_lossy();
        let mut hash: u32 = 0x811c_9dc5;
        for byte in full.as_bytes() {
            hash ^= u32::from(*byte);
            hash = hash.wrapping_mul(0x0100_0193);
        }
        let name = path.file_name().unwrap_or_default().to_string_lossy();
        PathBuf::from(format!(r"\\.\pipe\herdr-gitview-{hash:08x}-{name}"))
    } else {
        path.to_path_buf()
    }
}

/// Whether something listens on the local socket `endpoint` (from
/// [`local_socket`]), as far as can be told without connecting: on Unix
/// the socket file is there; a pipe is no file, so on Windows a caller
/// tries it.
pub fn socket_may_listen(endpoint: &Path) -> bool {
    cfg!(windows) || endpoint.exists()
}

/// `path` canonicalized, without Windows' verbatim prefix: `\\?\C:\x` is
/// `C:\x`, `\\?\UNC\host\share` is `\\host\share`, so it reads and compares
/// like the paths git and the app give. Elsewhere [`std::fs::canonicalize`].
pub fn canonical(path: &Path) -> std::io::Result<PathBuf> {
    let full = std::fs::canonicalize(path)?;
    Ok(strip_verbatim(full))
}

fn strip_verbatim(path: PathBuf) -> PathBuf {
    let Some(text) = path.to_str() else {
        return path;
    };
    if let Some(rest) = text.strip_prefix(r"\\?\UNC\") {
        return PathBuf::from(format!(r"\\{rest}"));
    }
    match text.strip_prefix(r"\\?\") {
        // A drive path only (`C:\…`); other verbatim forms keep the prefix.
        Some(rest) if rest.as_bytes().get(1) == Some(&b':') => PathBuf::from(rest),
        _ => path,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn verbatim_drive_and_unc_paths_lose_the_prefix() {
        let s = |p: &str| strip_verbatim(PathBuf::from(p));
        assert_eq!(
            s(r"\\?\C:\Users\me\repo"),
            PathBuf::from(r"C:\Users\me\repo")
        );
        assert_eq!(s(r"\\?\UNC\host\share\x"), PathBuf::from(r"\\host\share\x"));
        assert_eq!(s(r"\\?\Volume{abc}\x"), PathBuf::from(r"\\?\Volume{abc}\x"));
        assert_eq!(s("/home/me/repo"), PathBuf::from("/home/me/repo"));
    }
}
