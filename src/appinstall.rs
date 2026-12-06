//! `herdr-gitview app-install [--uninstall] [--home DIR] [--app-bin PATH]
//! [--source DIR]`: gitview installs itself into the Herdr desktop app, the
//! same way on every OS. The bootstraps (`install.sh`, `install.ps1`) only
//! download, verify and unpack a release bundle and run its binary with this
//! command; a checkout's `herdr-app/install.sh` builds and runs it the same
//! way.
//!
//! Install, in `<home>` (`--home`, else `$HERDR_APP_HOME`, else
//! `~/.config/herdr-app`):
//! - finds `herdr-app` (`--app-bin`, `$HERDR_APP_BIN`, `PATH`, the macOS
//!   bundles, the Windows per-user install) and checks the app is open on
//!   that home (`herdr-app status`), and finds `hc` (`PATH`, `~/.local/bin`,
//!   the Windows per-user install);
//! - puts each mod of `<source>/herdr-app/mods` together in a hidden staging
//!   folder (`mods/.gitview-install`), shared files resolved (symlinks in
//!   the repo; text files naming their target in a Windows checkout without
//!   symlinks), with this binary in `gitview/bin/` and `gitview/config.json`
//!   (the binary, `herdr-app` and `hc` paths);
//! - runs `herdr-app check` on each before anything outside the staging
//!   folder changes;
//! - swaps in, one rename each, only the mods that differ from the installed
//!   ones: the app hot-reloads a mod on every file it sees change, and every
//!   reload keeps the old code for the app's life (herdr-app 0.1.13), so a
//!   file-by-file copy filled a long-running app's memory; an unchanged mod
//!   isn't touched;
//! - `app-setup install` ([`crate::appsetup`]) with this OS's keys.
//!
//! Uninstall: `app-setup uninstall`, then every gitview mod folder (the
//! ones the source ships and any `mods/gitview*` whose `mod.json` title
//! says gitview). A folder that isn't gitview's is never replaced or
//! removed.
//!
//! Every step converges: a second run changes nothing, and a run after a
//! crash clears the staging folder first.

use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use anyhow::{Context, Result, bail};
use serde_json::{Value, json};

use crate::apphost::App;

const USAGE: &str =
    "usage: herdr-gitview app-install [--uninstall] [--home DIR] [--app-bin PATH] [--source DIR]";

/// The staging folder in `mods/`: hidden, so the app doesn't load it.
const STAGE: &str = ".gitview-install";

#[derive(Debug, Default)]
struct Request {
    uninstall: bool,
    home: Option<PathBuf>,
    app_bin: Option<PathBuf>,
    source: Option<PathBuf>,
}

fn parse(args: &[String]) -> Result<Request> {
    let mut request = Request::default();
    let mut args = args.iter();
    while let Some(arg) = args.next() {
        let mut value = |name: &str| -> Result<PathBuf> {
            args.next()
                .map(PathBuf::from)
                .with_context(|| format!("{name} needs a value\n{USAGE}"))
        };
        match arg.as_str() {
            "--uninstall" => request.uninstall = true,
            "--home" => request.home = Some(value(arg)?),
            "--app-bin" => request.app_bin = Some(value(arg)?),
            "--source" => request.source = Some(value(arg)?),
            "-h" | "--help" => bail!("{USAGE}"),
            other => bail!("unknown argument {other}\n{USAGE}"),
        }
    }
    Ok(request)
}

fn say(line: impl AsRef<str>) {
    println!("gitview: {}", line.as_ref());
}

pub fn run(args: &[String]) -> Result<()> {
    let request = parse(args)?;
    let home = request
        .home
        .clone()
        .or_else(|| std::env::var_os("HERDR_APP_HOME").map(PathBuf::from))
        .or_else(|| crate::platform::home_dir().map(|h| h.join(".config").join("herdr-app")))
        .context("no app home: pass --home")?;
    if !home.is_dir() {
        bail!(
            "no Herdr app home at {} (start the app once, or set HERDR_APP_HOME)",
            home.display()
        );
    }
    let source = Source::locate(request.source.as_deref())?;
    if request.uninstall {
        uninstall(&home, &source)
    } else {
        install(&home, &source, request.app_bin.as_deref())
    }
}

// ---- what is installed ----------------------------------------------------------

/// The tree the mods come from: a release bundle, or a checkout.
struct Source {
    root: PathBuf,
    /// The mods it ships, by folder name.
    mods: Vec<String>,
    /// The files git has as symlinks (a checkout's; a Windows one without
    /// `core.symlinks` has them as text files holding the target).
    links: Vec<PathBuf>,
}

impl Source {
    /// `explicit`, else the first folder above this binary with
    /// `herdr-app/mods/gitview/mod.json`: `<bundle>/bin/herdr-gitview`,
    /// `<checkout>/target/release/herdr-gitview`.
    fn locate(explicit: Option<&Path>) -> Result<Source> {
        let is_tree = |dir: &Path| dir.join("herdr-app/mods/gitview/mod.json").is_file();
        let root = match explicit {
            Some(dir) if is_tree(dir) => dir.to_path_buf(),
            Some(dir) => bail!("{} has no herdr-app/mods/gitview", dir.display()),
            None => {
                let exe = std::env::current_exe().context("cannot find this binary")?;
                exe.ancestors()
                    .skip(1)
                    .find(|dir| is_tree(dir))
                    .map(Path::to_path_buf)
                    .with_context(|| {
                        format!(
                            "no herdr-app/mods above {}; pass --source DIR",
                            exe.display()
                        )
                    })?
            }
        };
        let mut mods: Vec<String> = std::fs::read_dir(root.join("herdr-app/mods"))?
            .flatten()
            .filter(|e| e.path().join("mod.json").is_file())
            .map(|e| e.file_name().to_string_lossy().into_owned())
            .collect();
        mods.sort();
        if mods.is_empty() {
            bail!("no mods in {}", root.join("herdr-app/mods").display());
        }
        let links = git_links(&root);
        Ok(Source { root, mods, links })
    }

    fn mod_dir(&self, name: &str) -> PathBuf {
        self.root.join("herdr-app/mods").join(name)
    }

    /// The bytes of `file` (in a mod), its link followed: a real symlink by
    /// the OS, a git symlink checked out as text by the target it holds.
    fn read(&self, file: &Path) -> Result<Vec<u8>> {
        let mut file = file.to_path_buf();
        for _ in 0..8 {
            let bytes =
                std::fs::read(&file).with_context(|| format!("cannot read {}", file.display()))?;
            let rel = file.strip_prefix(&self.root).unwrap_or(&file);
            if file.is_symlink() || !self.links.iter().any(|link| link == rel) {
                return Ok(bytes);
            }
            let target = String::from_utf8_lossy(&bytes).into_owned();
            file = file.parent().context("a link at the root")?.join(target);
        }
        bail!("{}: too many links", file.display())
    }
}

/// The files git records under `herdr-app/mods` as symlinks (mode 120000),
/// when `root` is a git checkout; none otherwise.
fn git_links(root: &Path) -> Vec<PathBuf> {
    let out = crate::platform::quiet(
        Command::new(crate::remote::git_bin())
            .arg("-C")
            .arg(root)
            .args(["ls-files", "-s", "-z", "--", "herdr-app/mods"]),
    )
    .stderr(Stdio::null())
    .output();
    let Ok(out) = out
        .map_err(drop)
        .and_then(|o| o.status.success().then_some(o).ok_or(()))
    else {
        return Vec::new();
    };
    out.stdout
        .split(|b| *b == 0)
        .filter_map(|entry| {
            // `<mode> <object> <stage>\t<path>`
            let entry = std::str::from_utf8(entry).ok()?;
            let (meta, path) = entry.split_once('\t')?;
            meta.starts_with("120000 ").then(|| PathBuf::from(path))
        })
        .collect()
}

/// Only ever replace or remove our own folders: absent, or a `mod.json`
/// whose title starts with "gitview".
fn ours(dir: &Path) -> bool {
    if !dir.exists() {
        return true;
    }
    std::fs::read(dir.join("mod.json"))
        .ok()
        .and_then(|bytes| serde_json::from_slice::<Value>(&bytes).ok())
        .and_then(|m| m.get("title")?.as_str().map(|t| t.starts_with("gitview")))
        .unwrap_or(false)
}

/// The keys for this OS in the keys file `path`: its section for it
/// (`macos`, `linux`, `windows`). A file without those sections is the keys
/// themselves (an older bundle's).
pub fn keys_for_this_os(path: &Path) -> Result<Value> {
    let all: Value = serde_json::from_slice(
        &std::fs::read(path).with_context(|| format!("cannot read {}", path.display()))?,
    )
    .with_context(|| format!("{}: invalid JSON", path.display()))?;
    let os = if cfg!(target_os = "macos") {
        "macos"
    } else if cfg!(windows) {
        "windows"
    } else {
        "linux"
    };
    Ok(all.get(os).cloned().unwrap_or(all))
}

// ---- finding the app and hc ------------------------------------------------------

/// `herdr-app status` for `home` printed a JSON object: this is the app,
/// open on that home.
fn answers(bin: &Path, home: &Path) -> bool {
    crate::platform::quiet(Command::new(bin).arg("status"))
        .env("HERDR_APP_HOME", home)
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .ok()
        .filter(|out| out.status.success())
        .and_then(|out| serde_json::from_slice::<Value>(&out.stdout).ok())
        .is_some_and(|status| status.is_object())
}

/// Where `herdr-app` may be, best first.
fn app_candidates(given: Option<&Path>) -> Vec<PathBuf> {
    if let Some(bin) = given
        .map(Path::to_path_buf)
        .or_else(|| std::env::var_os("HERDR_APP_BIN").map(PathBuf::from))
    {
        return vec![bin];
    }
    let mut found: Vec<PathBuf> = crate::editor::on_path("herdr-app")
        .into_iter()
        .map(PathBuf::from)
        .collect();
    if cfg!(target_os = "macos") {
        // Several apps are called Herdr: each is asked which it is.
        let homes = crate::platform::home_dir().map(|h| h.join("Applications"));
        for apps in [Some(PathBuf::from("/Applications")), homes]
            .into_iter()
            .flatten()
        {
            for entry in std::fs::read_dir(apps).into_iter().flatten().flatten() {
                found.push(entry.path().join("Contents/MacOS/Herdr"));
            }
        }
    }
    if let Some(local) = std::env::var_os("LOCALAPPDATA") {
        found.push(PathBuf::from(local).join(r"Programs\herdr-app\herdr-app.exe"));
    }
    found
}

/// The app open on `home`.
fn find_app(home: &Path, given: Option<&Path>) -> Result<PathBuf> {
    let candidates = app_candidates(given);
    if let Some(bin) = candidates.iter().find(|bin| answers(bin, home)) {
        return Ok(bin.clone());
    }
    if candidates.is_empty() {
        bail!("herdr-app not found; set HERDR_APP_BIN=/path/to/herdr-app");
    }
    bail!(
        "start the Herdr app first (home: {}; tried {})",
        home.display(),
        candidates
            .iter()
            .map(|b| b.display().to_string())
            .collect::<Vec<_>>()
            .join(", ")
    )
}

/// herdr-core's `hc`: on `PATH`, `~/.local/bin/hc`, or the Windows per-user
/// install.
fn find_hc() -> Result<PathBuf> {
    let mut found: Vec<PathBuf> = crate::editor::on_path("hc")
        .into_iter()
        .map(PathBuf::from)
        .collect();
    if let Some(home) = crate::platform::home_dir() {
        found.push(home.join(".local/bin/hc"));
    }
    if let Some(local) = std::env::var_os("LOCALAPPDATA") {
        found.push(PathBuf::from(local).join(r"Programs\herdr-core\hc.exe"));
    }
    found
        .into_iter()
        .find(|p| crate::platform::is_executable(p))
        .context("hc (herdr-core) not found; install the Herdr app's core")
}

// ---- install --------------------------------------------------------------------

fn install(home: &Path, source: &Source, app_bin: Option<&Path>) -> Result<()> {
    if crate::editor::on_path("git").is_none() {
        bail!("git not found: gitview needs git");
    }
    let app_bin = find_app(home, app_bin)?;
    let hc = find_hc()?;
    let mods = home.join("mods");
    for m in &source.mods {
        if !ours(&mods.join(m)) {
            bail!(
                "{} exists and isn't gitview's; not overwriting it",
                mods.join(m).display()
            );
        }
    }
    let stage = mods.join(STAGE);
    let _ = std::fs::remove_dir_all(&stage);
    std::fs::create_dir_all(&stage)
        .with_context(|| format!("cannot create {}", stage.display()))?;
    let result = stage_and_swap(home, source, &stage, &app_bin, &hc);
    let _ = std::fs::remove_dir_all(&stage);
    result?;
    crate::appsetup::install_with(
        &App {
            bin: app_bin.clone().into_os_string(),
            home: home.to_path_buf(),
        },
        &keys_for_this_os(&source.root.join("herdr-app/keys.json"))?,
    )?;
    say(format!(
        "installed into {} (herdr-app: {})",
        home.display(),
        app_bin.display()
    ));
    Ok(())
}

fn stage_and_swap(
    home: &Path,
    source: &Source,
    stage: &Path,
    app_bin: &Path,
    hc: &Path,
) -> Result<()> {
    let mods = home.join("mods");
    for m in &source.mods {
        copy_mod(source, &source.mod_dir(m), &stage.join(m))?;
    }
    let exe_name = format!("herdr-gitview{}", std::env::consts::EXE_SUFFIX);
    let bin_dir = stage.join("gitview/bin");
    std::fs::create_dir_all(&bin_dir)?;
    let me = std::env::current_exe().context("cannot find this binary")?;
    std::fs::copy(&me, bin_dir.join(&exe_name))
        .with_context(|| format!("cannot copy {}", me.display()))?;
    let config = json!({
        "bin": mods.join("gitview/bin").join(&exe_name),
        "herdr_app": app_bin,
        "hc": hc,
    });
    std::fs::write(
        stage.join("gitview/config.json"),
        format!("{}\n", serde_json::to_string_pretty(&config)?),
    )?;
    for m in &source.mods {
        let out = crate::platform::quiet(Command::new(app_bin).arg("check").arg(stage.join(m)))
            .env("HERDR_APP_HOME", home)
            .stdin(Stdio::null())
            .output()
            .with_context(|| format!("cannot run {}", app_bin.display()))?;
        if !out.status.success() {
            bail!(
                "herdr-app check failed for {m}: {}{}",
                String::from_utf8_lossy(&out.stdout).trim(),
                String::from_utf8_lossy(&out.stderr).trim()
            );
        }
    }
    let mut changed = Vec::new();
    for m in &source.mods {
        let (new, old) = (stage.join(m), mods.join(m));
        if old.is_dir() && same_tree(&new, &old)? {
            continue;
        }
        if old.exists() {
            let aside = stage.join(format!(".old-{m}"));
            std::fs::rename(&old, &aside)
                .with_context(|| format!("cannot move {} aside", old.display()))?;
        }
        std::fs::rename(&new, &old)
            .with_context(|| format!("cannot put {} in place", old.display()))?;
        changed.push(m.as_str());
    }
    say(format!(
        "mods: {}",
        if changed.is_empty() {
            "none changed".to_string()
        } else {
            changed.join(" ")
        }
    ));
    Ok(())
}

/// What the app or an editor writes into a mod folder (`jsconfig.json`,
/// `*.d.ts`, hidden caches): not the mod's, never copied or compared.
fn not_ours(name: &std::ffi::OsStr) -> bool {
    let name = name.to_string_lossy();
    name.starts_with('.') || name == "jsconfig.json" || name.ends_with(".d.ts")
}

/// Copy the mod folder `from` to `to`, files read through their links
/// ([`Source::read`]), leaving out what [`not_ours`].
fn copy_mod(source: &Source, from: &Path, to: &Path) -> Result<()> {
    std::fs::create_dir_all(to)?;
    for entry in std::fs::read_dir(from)? {
        let entry = entry?;
        let name = entry.file_name();
        if not_ours(&name) {
            continue;
        }
        let path = entry.path();
        if path.is_dir() {
            copy_mod(source, &path, &to.join(&name))?;
        } else {
            std::fs::write(to.join(&name), source.read(&path)?)?;
        }
    }
    Ok(())
}

/// Whether the folders hold the same files with the same bytes, leaving out
/// what [`not_ours`].
fn same_tree(a: &Path, b: &Path) -> Result<bool> {
    Ok(listing(a)? == listing(b)?)
}

fn listing(dir: &Path) -> Result<Vec<(PathBuf, Vec<u8>)>> {
    let mut out = Vec::new();
    let mut todo = vec![dir.to_path_buf()];
    while let Some(d) = todo.pop() {
        for entry in std::fs::read_dir(&d)? {
            let entry = entry?;
            if not_ours(&entry.file_name()) {
                continue;
            }
            let path = entry.path();
            if path.is_dir() {
                todo.push(path);
            } else {
                let rel = path.strip_prefix(dir).unwrap_or(&path).to_path_buf();
                out.push((rel, std::fs::read(&path)?));
            }
        }
    }
    out.sort();
    Ok(out)
}

// ---- uninstall ------------------------------------------------------------------

fn uninstall(home: &Path, source: &Source) -> Result<()> {
    let mods = home.join("mods");
    for m in &source.mods {
        if !ours(&mods.join(m)) {
            bail!("{} isn't gitview's; leaving it", mods.join(m).display());
        }
    }
    crate::appsetup::uninstall_from(
        home,
        &keys_for_this_os(&source.root.join("herdr-app/keys.json"))?,
    )?;
    let _ = std::fs::remove_dir_all(mods.join(STAGE));
    // Ours: what the source ships, and gitview mods an older install left.
    for entry in std::fs::read_dir(&mods).into_iter().flatten().flatten() {
        let name = entry.file_name().to_string_lossy().into_owned();
        if !(name == "gitview" || name.starts_with("gitview-")) || !entry.path().is_dir() {
            continue;
        }
        if ours(&entry.path()) {
            std::fs::remove_dir_all(entry.path())
                .with_context(|| format!("cannot remove {}", entry.path().display()))?;
        } else {
            say(format!("left {} (not gitview's)", entry.path().display()));
        }
    }
    say(format!("uninstalled from {}", home.display()));
    Ok(())
}
