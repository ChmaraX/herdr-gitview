//! IPC between the two panes over a local socket: a Unix domain socket, or
//! on Windows a named pipe ([`crate::platform::local_socket`] names it).
//!
//! Framing: one JSON object per `\n`-terminated line (`serde_json`).
//! - **preview** is the listener: it binds the socket and accepts one client.
//! - **list** is the connector: it retries every 100 ms until a deadline.
//!
//! `Conn` owns a writer half plus (until `spawn_reader`) a buffered reader
//! half. `send` writes one line; `spawn_reader` moves the reader onto a thread
//! that decodes lines into an mpsc `Sender`. EOF (or a dropped receiver) ends
//! the reader thread — the channel closing is how the app learns the peer went
//! away.

use std::io::{BufRead, BufReader, Read, Write};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::mpsc::Sender;
use std::time::{Duration, Instant};

use anyhow::{Context, Result};
use interprocess::local_socket::prelude::*;
use interprocess::local_socket::{GenericFilePath, ListenerOptions, Name, Stream};
use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};

use crate::git::{ChangeKind, Scope};

/// One diff to show: which file, which pair of sides. Also what the preview
/// compares results against — a worker result for any other request is
/// stale and dropped — and part of its cache key.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ShowReq {
    pub file: PathBuf,
    pub orig_path: Option<PathBuf>,
    pub scope: Scope,
    pub cached: bool,
    pub kind: ChangeKind,
    /// History view: show this commit's change to the file instead of the
    /// worktree/branch diff.
    #[serde(default)]
    pub commit: Option<String>,
    /// Branch scope: the base the list resolved. The list is the only place
    /// a base is resolved, so both panes always name the same one.
    #[serde(default)]
    pub base: Option<BranchBase>,
}

impl ShowReq {
    /// A live worktree-scope diff (no commit, no branch base).
    pub fn worktree(
        file: PathBuf,
        orig_path: Option<PathBuf>,
        cached: bool,
        kind: ChangeKind,
    ) -> ShowReq {
        ShowReq {
            file,
            orig_path,
            scope: Scope::Worktree,
            cached,
            kind,
            commit: None,
            base: None,
        }
    }
}

/// A resolved branch base: the ref named in headers, and its merge-base
/// with HEAD (the old side of every branch-scope diff).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BranchBase {
    pub label: String,
    pub merge_base: String,
}

/// Messages the list pane sends to the preview pane.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ToPreview {
    /// Render the diff for this entry. Sent on every cursor move (debounced).
    Show(ShowReq),
    /// Scroll the diff without switching pane focus. delta in lines;
    /// `i32::MIN`/`MAX` = home/end.
    Scroll {
        delta: i32,
    },
    /// Half/full page relative to preview's own viewport height.
    Page {
        down: bool,
        full: bool,
    },
    /// Suspend TUI, run editor on file, restore.
    Edit {
        file: PathBuf,
    },
    /// Suspend TUI, run `git -C <repo> <argv...>` interactively (e.g.
    /// `["commit", "-e"]`).
    GitInPane {
        argv: Vec<String>,
    },
    /// The cursor settled: build these `Show`s (the neighbors) in the
    /// background so moving onto them paints at once. Never shown.
    Prefetch {
        shows: Vec<ShowReq>,
    },
    /// Nothing is selected any more (list emptied) — drop the shown diff.
    Clear,
    /// The list asked for a whole-file note: the preview shows this diff and
    /// opens its inline composer on it, so notes are always written in the
    /// same place. The `Show` rides along rather than being assumed already
    /// delivered — the list's own Show is debounced.
    ComposeNote {
        show: ShowReq,
    },
    /// The list's notes view asked to rewrite a note: same composer, prefilled.
    ComposeEditNote {
        id: u64,
    },
    /// The list asked to send the batched notes (preview owns the store).
    SendNotes,
    /// The list's notes view hovers a note: show its file + scroll to it.
    FocusNote {
        id: u64,
    },
    DeleteNote {
        id: u64,
    },
    Quit,
}

/// Messages the preview pane sends back to the list pane.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ToList {
    /// First message after accept; tells list the preview is alive.
    Ready,
    /// Editor exited (any exit code). List must refresh + re-Show + refocus.
    EditDone { file: PathBuf },
    /// GitInPane finished. `ok` = exit status 0.
    GitDone { ok: bool },
    /// The batched review notes changed; full snapshot for the notes view.
    Notes { notes: Vec<NoteMeta> },
    /// The preview pane asked to open the notes view (n works everywhere).
    ShowNotesView,
    /// Enter in the preview pane: open the current selection in the editor
    /// exactly as if Enter was pressed in the list.
    EditRequest,
}

/// A review note as shared between the panes. The preview owns the store and
/// allocates the ids; the list acts on notes *by id*, so a mutation between
/// snapshot and command can never hit the wrong note.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct NoteMeta {
    pub id: u64,
    pub file: PathBuf,
    pub start: u32,
    pub end: u32,
    pub text: String,
    /// Whether this note's diff was the staged (cached) side, so the notes
    /// view re-shows the same diff the note was written against.
    pub cached: bool,
}

/// Collapse a (possibly multi-line) note into one display line. Note text is
/// free-form now that the input is a text area, but the list rows and the
/// preview's note cards are one line each — a raw newline inside a span
/// corrupts the render, so line breaks become a visible marker instead.
pub fn one_line(text: &str) -> String {
    text.lines()
        .map(str::trim_end)
        .filter(|l| !l.is_empty())
        .collect::<Vec<_>>()
        .join(" \u{23ce} ")
}

/// One end of the IPC link: a write half plus an optional reader half.
pub struct Conn {
    writer: Shared,
    /// Taken by `spawn_reader`; `None` afterwards.
    reader: Option<BufReader<Shared>>,
}

/// One stream, read on one thread and written on another (`&Stream` reads
/// and writes).
struct Shared(Arc<Stream>);

impl Read for Shared {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        (&*self.0).read(buf)
    }
}

impl Write for Shared {
    fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
        (&*self.0).write(buf)
    }

    fn flush(&mut self) -> std::io::Result<()> {
        (&*self.0).flush()
    }
}

/// The local socket the view file `sock` stands for.
fn name_of(sock: &Path) -> std::io::Result<Name<'static>> {
    crate::platform::local_socket(sock).to_fs_name::<GenericFilePath>()
}

impl Conn {
    /// Preview side: bind (replacing a stale socket from a crashed run), and
    /// block until one client connects.
    pub fn listen(sock: &Path) -> Result<Conn> {
        let listener = name_of(sock)
            .and_then(|name| {
                ListenerOptions::new()
                    .name(name)
                    .try_overwrite(true)
                    .create_sync()
            })
            .with_context(|| format!("binding IPC socket {}", sock.display()))?;
        let stream = listener.accept().context("accepting IPC client")?;
        Ok(Conn::from_stream(stream))
    }

    /// List side: retry connecting every 100 ms until `timeout` elapses.
    pub fn connect_retry(sock: &Path, timeout: Duration) -> Result<Conn> {
        let deadline = Instant::now() + timeout;
        loop {
            match name_of(sock).and_then(Stream::connect) {
                Ok(stream) => return Ok(Conn::from_stream(stream)),
                Err(err) => {
                    if Instant::now() >= deadline {
                        return Err(anyhow::Error::new(err)).with_context(|| {
                            format!("connecting to IPC socket {} timed out", sock.display())
                        });
                    }
                    std::thread::sleep(Duration::from_millis(100));
                }
            }
        }
    }

    /// Share the stream so the reader thread and the writer act independently.
    fn from_stream(stream: Stream) -> Conn {
        let stream = Arc::new(stream);
        Conn {
            writer: Shared(Arc::clone(&stream)),
            reader: Some(BufReader::new(Shared(stream))),
        }
    }

    /// Serialize `msg` to one JSON line and flush it.
    pub fn send<T: Serialize>(&mut self, msg: &T) -> Result<()> {
        let mut line = serde_json::to_string(msg).context("serializing IPC message")?;
        line.push('\n');
        self.writer
            .write_all(line.as_bytes())
            .context("writing IPC message")?;
        self.writer.flush().context("flushing IPC message")?;
        Ok(())
    }

    /// A connected in-process pair over a real local socket, under a unique
    /// name in the temp dir. Used by the scenario tests to wire the two
    /// panes together directly.
    pub fn pair() -> std::io::Result<(Conn, Conn)> {
        use std::sync::atomic::{AtomicU32, Ordering};
        static NEXT: AtomicU32 = AtomicU32::new(0);
        let sock = std::env::temp_dir().join(format!(
            "gv-pair-{}-{}.sock",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        let listener = ListenerOptions::new()
            .name(name_of(&sock)?)
            .try_overwrite(true)
            .create_sync()?;
        let client = Stream::connect(name_of(&sock)?)?;
        let server = listener.accept()?;
        Ok((Conn::from_stream(client), Conn::from_stream(server)))
    }

    /// Move the reader half onto a background thread that decodes each line
    /// into `T` and pushes it into `tx`. Undecodable lines (e.g. a half-written
    /// frame) are logged and skipped; EOF or a dropped `tx` ends the thread.
    /// Returns the `Conn` so the caller can keep sending.
    pub fn spawn_reader<T: DeserializeOwned + Send + 'static>(mut self, tx: Sender<T>) -> Conn {
        if let Some(reader) = self.reader.take() {
            std::thread::spawn(move || {
                for line in reader.lines() {
                    let line = match line {
                        Ok(l) => l,
                        Err(_) => break, // EOF / broken pipe
                    };
                    if line.trim().is_empty() {
                        continue;
                    }
                    match serde_json::from_str::<T>(&line) {
                        Ok(msg) => {
                            if tx.send(msg).is_err() {
                                break; // receiver gone
                            }
                        }
                        Err(err) => {
                            crate::logx::log(format!("ipc: skipping undecodable line: {err}"));
                        }
                    }
                }
                // Falling out of the loop drops `tx`, closing the channel:
                // that is how the app detects the peer disconnected (EOF).
            });
        }
        self
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::mpsc;

    #[test]
    fn round_trip_over_socket() {
        let dir = std::env::temp_dir().join(format!("gitview-ipc-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let sock = dir.join("test.sock");

        // Preview listens on a thread (accept blocks); list connects.
        let sock_l = sock.clone();
        let listener = std::thread::spawn(move || Conn::listen(&sock_l).unwrap());
        let mut list_conn = Conn::connect_retry(&sock, Duration::from_secs(5)).unwrap();
        let mut preview_conn = listener.join().unwrap();

        let (ptx, prx) = mpsc::channel::<ToPreview>();
        preview_conn = preview_conn.spawn_reader(ptx);
        let (ltx, lrx) = mpsc::channel::<ToList>();
        list_conn = list_conn.spawn_reader(ltx);

        // list -> preview: every ToPreview variant.
        let to_preview = vec![
            ToPreview::Show(ShowReq {
                file: "a.rs".into(),
                orig_path: Some("old.rs".into()),
                scope: Scope::Branch,
                cached: false,
                kind: ChangeKind::Modified,
                commit: Some("abc123".into()),
                base: Some(BranchBase {
                    label: "origin/main".into(),
                    merge_base: "def456".into(),
                }),
            }),
            ToPreview::Scroll { delta: -3 },
            ToPreview::Page {
                down: true,
                full: false,
            },
            ToPreview::Edit {
                file: "b.rs".into(),
            },
            ToPreview::GitInPane {
                argv: vec!["commit".into(), "-e".into()],
            },
            ToPreview::Quit,
        ];
        for msg in &to_preview {
            list_conn.send(msg).unwrap();
        }
        for expected in &to_preview {
            let got = prx.recv_timeout(Duration::from_secs(5)).unwrap();
            assert_eq!(format!("{got:?}"), format!("{expected:?}"));
        }

        // preview -> list: every ToList variant.
        let to_list = vec![
            ToList::Ready,
            ToList::EditDone {
                file: "a.rs".into(),
            },
            ToList::GitDone { ok: true },
        ];
        for msg in &to_list {
            preview_conn.send(msg).unwrap();
        }
        for expected in &to_list {
            let got = lrx.recv_timeout(Duration::from_secs(5)).unwrap();
            assert_eq!(format!("{got:?}"), format!("{expected:?}"));
        }

        let _ = std::fs::remove_dir_all(&dir);
    }
}

#[cfg(test)]
mod note_display_tests {
    use super::one_line;

    #[test]
    fn single_line_text_is_unchanged() {
        assert_eq!(one_line("just a note"), "just a note");
    }

    #[test]
    fn line_breaks_become_a_visible_marker() {
        assert_eq!(one_line("first\nsecond"), "first ⏎ second");
    }

    #[test]
    fn blank_lines_and_trailing_space_are_dropped() {
        assert_eq!(one_line("a\n\n\nb  \n"), "a ⏎ b");
        assert_eq!(one_line("\n\n"), "");
    }

    #[test]
    fn the_result_never_contains_a_newline() {
        for text in ["a\nb", "\n", "", "a\r\nb", "x\n\ny"] {
            assert!(!one_line(text).contains('\n'), "{text:?}");
        }
    }
}
