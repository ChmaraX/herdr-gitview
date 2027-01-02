//! The JSON engine the Herdr app's gitview panel draws from
//! (`herdr-gitview json …`), run as the panel runs it: the real binary
//! against a real repo. These pin the contract the mod relies on.
//!
//! Failure modes this catches:
//! - status grouped differently from the TUI's list (a partly staged file
//!   in one section only, conflicts mixed into changes), or carrying fields
//!   the mods don't read;
//! - a folder path reaching past its own path component (`src` taking
//!   `src-old/`), or acting on another section than the one asked for (a
//!   conflict folder staging plain changes under it);
//! - a discard from "changes" throwing away the staged part too, or a path
//!   without changes discarded silently;
//! - a message or path starting with `--` read as a flag;
//! - a commit that takes conflict markers as resolved, sweeps in untracked
//!   files the list hides, or takes unstaged changes while something is
//!   staged;
//! - a branch base passed back by the caller kept after HEAD moved;
//! - a chosen base ignored, used for another branch of the stack, or, once
//!   its branch is deleted, an error instead of the automatic one;
//! - a diff of a path outside the repo (absolute, `..`) shown, where
//!   `json file` refuses it; or a path inside refused (a subfolder, an
//!   untracked file, `./`, a name with a newline);
//! - spans split where the colors don't change (more for the mod to
//!   build), or their text changed by the merge;
//! - a huge diff's last sent rows left without syntax colors (only the
//!   rows sent are highlighted, so a cap counted wrong shows as plain
//!   text);
//! - HEAD's commit or branch misread: before the first commit, on a branch,
//!   detached;
//! - branch scope or history before the first commit failing with git's
//!   raw message (`Not a valid object name HEAD`), not saying why;
//! - diff rows without their markers, numbers or tint roles; history, a
//!   commit's files or a commit's own diff (the root commit's too) wrong.

mod common;

use std::path::Path;

use common::{fixture, write};
use serde_json::Value;

/// `json <op> --repo REPO …`: whether it succeeded, and its one JSON object.
/// The config is `REPO/.git/gitview-config/config.toml` when a test wrote
/// one (see [`config`]), else the defaults.
fn json(repo: &Path, args: &[&str]) -> (bool, Value) {
    let out = common::gitview()
        .arg("json")
        .arg(args[0])
        .args(["--repo", &repo.display().to_string()])
        .args(&args[1..])
        .env("GITVIEW_CONFIG_DIR", repo.join(".git/gitview-config"))
        .env("GIT_AUTHOR_NAME", "t")
        .env("GIT_AUTHOR_EMAIL", "t@t")
        .env("GIT_COMMITTER_NAME", "t")
        .env("GIT_COMMITTER_EMAIL", "t@t")
        .output()
        .expect("spawn herdr-gitview");
    let v: Value = serde_json::from_slice(&out.stdout).expect("one JSON object");
    (out.status.success(), v)
}

fn gv(repo: &Path, args: &[&str]) -> Value {
    let (ok, v) = json(repo, args);
    assert!(ok, "json {args:?}: {v}");
    v
}

fn gv_err(repo: &Path, args: &[&str]) -> String {
    let (ok, v) = json(repo, args);
    assert!(!ok, "json {args:?} should fail: {v}");
    v["error"].as_str().unwrap().to_string()
}

/// The person's gitview config for this repo (inside `.git`, so it never
/// shows as an untracked file).
fn config(repo: &Path, toml: &str) {
    write(repo, ".git/gitview-config/config.toml", toml);
}

fn section<'a>(status: &'a Value, id: &str) -> Vec<&'a str> {
    status["sections"]
        .as_array()
        .unwrap()
        .iter()
        .find(|s| s["id"] == id)
        .map(|s| {
            s["files"]
                .as_array()
                .unwrap()
                .iter()
                .map(|f| f["path"].as_str().unwrap())
                .collect()
        })
        .unwrap_or_default()
}

#[test]
fn status_groups_like_the_tui_list_and_stage_moves_a_file() {
    let repo = fixture("json-status");
    write(&repo.dir, "base.txt", "one\nTWO\n");
    write(&repo.dir, "new.txt", "fresh\n");
    let status = gv(&repo.dir, &["status"]);
    assert_eq!(section(&status, "changes"), ["base.txt", "new.txt"]);
    assert!(section(&status, "staged").is_empty());

    gv(&repo.dir, &["stage", "base.txt"]);
    write(&repo.dir, "base.txt", "one\nTWO\nthree\n"); // partly staged now
    let status = gv(&repo.dir, &["status"]);
    assert_eq!(section(&status, "staged"), ["base.txt"]);
    // A partly staged file is in both sections, as in the TUI.
    assert_eq!(section(&status, "changes"), ["base.txt", "new.txt"]);
}

#[test]
fn diff_rows_carry_markers_numbers_and_the_tui_colors() {
    let repo = fixture("json-diff");
    write(&repo.dir, "base.txt", "one\n2\n");
    let diff = gv(
        &repo.dir,
        &[
            "diff", "--path", "base.txt", "--kind", "modified", "--theme", "dark",
        ],
    );
    let rows = diff["rows"].as_array().unwrap();
    let kinds: Vec<&str> = rows.iter().map(|r| r["k"].as_str().unwrap()).collect();
    assert_eq!(kinds, ["ctx", "del", "add"]);
    assert_eq!(rows[1]["m"], "-two");
    assert_eq!(rows[1]["o"], 2);
    assert_eq!(rows[2]["m"], "+2");
    assert_eq!(rows[2]["n"], 2);
    // The TUI's tints come as roles, for the panel to paint in the app's theme.
    assert_eq!(rows[1]["bg"], "@del");
    assert_eq!(rows[2]["bg"], "@ins");
    assert_eq!(diff["first_change"], 2);
}

#[test]
fn discard_restores_the_file_and_notes_render_the_agent_message() {
    let repo = fixture("json-discard");
    write(&repo.dir, "base.txt", "changed\n");
    gv(&repo.dir, &["discard", "base.txt"]);
    assert_eq!(
        std::fs::read_to_string(repo.dir.join("base.txt")).unwrap(),
        "one\ntwo\n"
    );

    let notes = r#"[{"file":"base.txt","start":2,"end":3,"text":"why?\nreally","snippet":"+x\n"}]"#;
    let msg = gv(&repo.dir, &["notes", notes]);
    assert_eq!(
        msg["message"],
        "base.txt:2-3 — why?\n  really\n```diff\n+x\n```\n"
    );

    // A whole-file note on a commit's diff (the app's History) names the
    // commit too.
    let notes = r#"[{"file":"base.txt","start":0,"end":0,"text":"whole","commit":"abc1234567","side":"new"}]"#;
    let msg = gv(&repo.dir, &["notes", notes]);
    assert_eq!(
        msg["message"],
        "base.txt (commit abc1234, numbered as in that commit) — whole\n"
    );
}

#[test]
fn notes_say_what_their_line_numbers_count_when_not_the_file_on_disk() {
    let repo = fixture("json-note-lines");
    let notes = r#"[
      {"file":"a.rs","start":4,"end":4,"text":"new","section":"branch","side":"new",
       "base":{"label":"origin/main","merge_base":"0123456789abcdef"}},
      {"file":"a.rs","start":7,"end":8,"text":"gone","section":"branch","side":"old",
       "base":{"label":"origin/main","merge_base":"0123456789abcdef"}},
      {"file":"a.rs","start":2,"end":2,"text":"idx","section":"changes","side":"old"},
      {"file":"a.rs","start":3,"end":3,"text":"head","section":"staged","cached":true,"side":"old"},
      {"file":"a.rs","start":5,"end":5,"text":"why","commit":"abcdef0123","side":"new"},
      {"file":"a.rs","start":6,"end":6,"text":"was","commit":"abcdef0123","side":"old"}
    ]"#;
    let msg = gv(&repo.dir, &["notes", notes]);
    assert_eq!(
        msg["message"],
        "a.rs:4-4 — new\n\
         a.rs:7-8 (removed lines, numbered as in origin/main @ 0123456) — gone\n\
         a.rs:2-2 (removed lines, numbered as in the index) — idx\n\
         a.rs:3-3 (removed lines, numbered as in HEAD) — head\n\
         a.rs:5-5 (commit abcdef0, numbered as in that commit) — why\n\
         a.rs:6-6 (commit abcdef0, removed lines, numbered as in its parent) — was\n"
    );
}

#[test]
fn folders_stage_unstage_and_discard_what_their_section_holds() {
    let repo = fixture("json-folders");
    write(&repo.dir, "src/a.txt", "a\n");
    write(&repo.dir, "src/deep/b.txt", "b\n");
    write(&repo.dir, "src-old/c.txt", "c\n");
    write(&repo.dir, "base.txt", "changed\n");

    // A folder (with or without the slash) is everything under it, per
    // path component: `src` leaves `src-old/` alone.
    let staged = gv(&repo.dir, &["stage", "src"]);
    assert_eq!(staged["count"], 2);
    let status = gv(&repo.dir, &["status"]);
    assert_eq!(section(&status, "staged"), ["src/a.txt", "src/deep/b.txt"]);
    assert_eq!(section(&status, "changes"), ["base.txt", "src-old/c.txt"]);

    gv(&repo.dir, &["unstage", "src/deep/"]);
    let status = gv(&repo.dir, &["status"]);
    assert_eq!(section(&status, "staged"), ["src/a.txt"]);

    // `.` is the whole repo; `--section` keeps a discard to one side.
    gv(&repo.dir, &["discard", "--section", "changes", "."]);
    let status = gv(&repo.dir, &["status"]);
    assert_eq!(section(&status, "staged"), ["src/a.txt"]);
    assert!(section(&status, "changes").is_empty());
    assert_eq!(
        std::fs::read_to_string(repo.dir.join("base.txt")).unwrap(),
        "one\ntwo\n"
    );
}

#[test]
fn discard_takes_many_paths_and_refuses_one_without_changes() {
    let repo = fixture("json-discard-many");
    write(&repo.dir, "base.txt", "changed\n");
    write(&repo.dir, "new.txt", "fresh\n");
    write(&repo.dir, "dir/x.txt", "x\n");
    let done = gv(&repo.dir, &["discard", "base.txt", "new.txt", "dir/"]);
    assert_eq!(done["count"], 3);
    assert!(
        gv(&repo.dir, &["status"])["sections"]
            .as_array()
            .unwrap()
            .is_empty()
    );
    assert!(!repo.dir.join("new.txt").exists());
    assert!(gv_err(&repo.dir, &["discard", "base.txt"]).contains("has no changes"));
}

#[test]
fn log_commit_files_and_a_commits_diff() {
    let repo = fixture("json-log");
    common::git(&repo.dir, &["checkout", "-q", "-b", "feature"]);
    write(&repo.dir, "base.txt", "one\n2\n");
    write(&repo.dir, "added.txt", "new\n");
    common::git(&repo.dir, &["add", "."]);
    common::git(&repo.dir, &["commit", "-q", "-m", "feature work"]);

    let log = gv(&repo.dir, &["log"]);
    let commits = log["commits"].as_array().unwrap();
    let subjects: Vec<&str> = commits
        .iter()
        .map(|c| c["subject"].as_str().unwrap())
        .collect();
    assert_eq!(subjects, ["feature work", "base"]);
    let top = &commits[0];
    assert_eq!(top["author"], "t");
    assert!(
        top["sha"]
            .as_str()
            .unwrap()
            .starts_with(top["short"].as_str().unwrap())
    );
    assert!(top["when"].as_str().unwrap().ends_with("ago"), "{top}");
    assert_eq!(top["refs"], serde_json::json!(["HEAD -> feature"]));
    assert_eq!(commits[1]["refs"], serde_json::json!(["main"]));

    let base_sha = commits[1]["sha"].as_str().unwrap().to_string();
    let only = gv(&repo.dir, &["log", "--merge-base", &base_sha]);
    assert_eq!(only["commits"].as_array().unwrap().len(), 1);
    assert_eq!(
        gv(&repo.dir, &["log", "--limit", "1"])["commits"]
            .as_array()
            .unwrap()
            .len(),
        1
    );

    let sha = top["sha"].as_str().unwrap();
    let files = gv(&repo.dir, &["commit-files", "--sha", sha]);
    let files = files["files"].as_array().unwrap();
    let got: Vec<(&str, &str, u64)> = files
        .iter()
        .map(|f| {
            (
                f["path"].as_str().unwrap(),
                f["letter"].as_str().unwrap(),
                f["add"].as_u64().unwrap(),
            )
        })
        .collect();
    assert_eq!(got, [("added.txt", "A", 1), ("base.txt", "M", 1)]);

    // The commit's change, even after the worktree moved on.
    write(&repo.dir, "base.txt", "something else\n");
    let diff = gv(
        &repo.dir,
        &[
            "diff", "--path", "base.txt", "--kind", "modified", "--commit", sha,
        ],
    );
    let marks: Vec<&str> = diff["rows"]
        .as_array()
        .unwrap()
        .iter()
        .map(|r| r["m"].as_str().unwrap())
        .collect();
    assert_eq!(marks, [" one", "-two", "+2"]);
    // The root commit diffs against nothing.
    let root = gv(
        &repo.dir,
        &[
            "diff", "--path", "base.txt", "--kind", "added", "--commit", &base_sha,
        ],
    );
    assert_eq!(root["rows"].as_array().unwrap().len(), 2);
}

/// `git -C dir <args>`'s stdout.
fn git_out(dir: &Path, args: &[&str]) -> String {
    let out = std::process::Command::new("git")
        .arg("-C")
        .arg(dir)
        .args(args)
        .output()
        .expect("spawn git");
    String::from_utf8_lossy(&out.stdout).into_owned()
}

/// The paths a commit changed.
fn committed(dir: &Path, rev: &str) -> Vec<String> {
    git_out(dir, &["show", "--format=", "--name-only", rev])
        .lines()
        .map(str::to_string)
        .collect()
}

/// `main` in the middle of a merge whose one file, `dir/c.txt`, conflicted.
fn conflicted(repo: &Path) {
    let git = |args: &[&str]| common::git(repo, args);
    write(repo, "dir/c.txt", "base\n");
    git(&["add", "."]);
    git(&["commit", "-q", "-m", "c"]);
    git(&["checkout", "-q", "-b", "other"]);
    write(repo, "dir/c.txt", "theirs\n");
    git(&["commit", "-q", "-am", "theirs"]);
    git(&["checkout", "-q", "main"]);
    write(repo, "dir/c.txt", "ours\n");
    git(&["commit", "-q", "-am", "ours"]);
    common::git_lenient(repo, &["merge", "-q", "other"]);
}

#[test]
fn a_folder_in_merge_conflicts_stages_the_conflicts_not_the_changes_under_it() {
    let repo = fixture("json-conflicts");
    conflicted(&repo.dir);
    write(&repo.dir, "dir/plain.txt", "unrelated change\n");
    let status = gv(&repo.dir, &["status"]);
    assert_eq!(section(&status, "conflicts"), ["dir/c.txt"]);
    assert_eq!(section(&status, "changes"), ["dir/plain.txt"]);

    let staged = gv(
        &repo.dir,
        &["stage", "--section", "conflicts", "--", "dir/"],
    );
    assert_eq!(staged["count"], 1);
    let status = gv(&repo.dir, &["status"]);
    assert!(section(&status, "conflicts").is_empty());
    assert_eq!(section(&status, "staged"), ["dir/c.txt"]);
    assert_eq!(section(&status, "changes"), ["dir/plain.txt"], "left alone");
}

/// The app lists the sections as they come: what's left to review, then
/// what's staged.
#[test]
fn status_lists_conflicts_then_changes_then_staged() {
    let repo = fixture("json-order");
    conflicted(&repo.dir);
    write(&repo.dir, "ready.txt", "ready\n");
    write(&repo.dir, "later.txt", "later\n");
    gv(&repo.dir, &["stage", "--", "ready.txt"]);
    let status = gv(&repo.dir, &["status"]);
    let ids: Vec<&str> = status["sections"]
        .as_array()
        .unwrap()
        .iter()
        .map(|s| s["id"].as_str().unwrap())
        .collect();
    assert_eq!(ids, ["conflicts", "changes", "staged"]);
}

#[test]
fn discard_from_changes_keeps_the_staged_part_of_a_partly_staged_file() {
    let repo = fixture("json-partial");
    write(&repo.dir, "base.txt", "one\nTWO\n");
    gv(&repo.dir, &["stage", "--", "base.txt"]);
    write(&repo.dir, "base.txt", "one\nTWO\nthree\n");
    gv(
        &repo.dir,
        &["discard", "--section", "changes", "--", "base.txt"],
    );
    assert_eq!(
        std::fs::read_to_string(repo.dir.join("base.txt")).unwrap(),
        "one\nTWO\n",
        "the worktree is back to the staged version"
    );
    let status = gv(&repo.dir, &["status"]);
    assert_eq!(section(&status, "staged"), ["base.txt"]);
    assert!(section(&status, "changes").is_empty());

    // Without a section: everything goes, as before.
    write(&repo.dir, "base.txt", "one\nTWO\nthree\n");
    gv(&repo.dir, &["discard", "--", "base.txt"]);
    assert_eq!(
        std::fs::read_to_string(repo.dir.join("base.txt")).unwrap(),
        "one\ntwo\n"
    );
}

#[test]
fn after_a_double_dash_everything_is_positional() {
    let repo = fixture("json-dashes");
    write(&repo.dir, "--odd.txt", "x\n");
    gv(&repo.dir, &["stage", "--", "--odd.txt"]);
    let done = gv(&repo.dir, &["commit", "--", "--wip: a message"]);
    assert!(
        done["summary"]
            .as_str()
            .unwrap()
            .ends_with(" --wip: a message"),
        "{done}"
    );
}

/// A filename that is a git glob (`*`, a Next.js `[slug]` route) must act on
/// exactly the selected file, never on everything the glob matches: git
/// still globs operands after `--`. Before the fix, staging one row also
/// staged its unselected siblings and discarding it destroyed their edits
/// (issue #21).
// A file named `*` can't exist on Windows.
#[cfg(unix)]
#[test]
fn glob_named_files_act_only_on_the_selected_file() {
    let repo = fixture("json-literal-pathspec");
    let read = |rel: &str| std::fs::read_to_string(repo.dir.join(rel)).unwrap();
    // `app/s/page.tsx` matches the `[slug]` character class.
    write(&repo.dir, "app/[slug]/page.tsx", "bracket v1\n");
    write(&repo.dir, "app/s/page.tsx", "sibling v1\n");
    write(&repo.dir, "*", "star v1\n");
    write(&repo.dir, "victim.txt", "victim v1\n");
    common::git(&repo.dir, &["add", "-A"]);
    common::git(&repo.dir, &["commit", "-q", "-m", "routes"]);
    for (rel, text) in [
        ("app/[slug]/page.tsx", "bracket v2\n"),
        ("app/s/page.tsx", "sibling v2\n"),
        ("*", "star v2\n"),
        ("victim.txt", "victim v2\n"),
    ] {
        write(&repo.dir, rel, text);
    }

    // Stage: only the selected file.
    gv(&repo.dir, &["stage", "--", "app/[slug]/page.tsx"]);
    gv(&repo.dir, &["stage", "--", "*"]);
    let status = gv(&repo.dir, &["status"]);
    assert_eq!(section(&status, "staged"), ["*", "app/[slug]/page.tsx"]);

    // Unstage: the sibling staged by hand stays staged.
    common::git(&repo.dir, &["add", "app/s/page.tsx", "victim.txt"]);
    gv(&repo.dir, &["unstage", "--", "app/[slug]/page.tsx"]);
    gv(&repo.dir, &["unstage", "--", "*"]);
    let status = gv(&repo.dir, &["status"]);
    assert_eq!(section(&status, "staged"), ["app/s/page.tsx", "victim.txt"]);
    common::git(&repo.dir, &["reset", "-q"]);

    // Discard: the unselected files keep their edits.
    gv(&repo.dir, &["discard", "--", "app/[slug]/page.tsx"]);
    gv(&repo.dir, &["discard", "--", "*"]);
    assert_eq!(read("app/[slug]/page.tsx"), "bracket v1\n");
    assert_eq!(read("*"), "star v1\n");
    assert_eq!(read("app/s/page.tsx"), "sibling v2\n");
    assert_eq!(read("victim.txt"), "victim v2\n");

    // A typed glob that names no changed file stages nothing.
    let _ = json(&repo.dir, &["stage", "--", "*.txt"]);
    assert!(section(&gv(&repo.dir, &["status"]), "staged").is_empty());

    // The app's folder expansion still covers everything under a folder.
    write(&repo.dir, "pkg/a.rs", "a\n");
    write(&repo.dir, "pkg/b.rs", "b\n");
    assert_eq!(gv(&repo.dir, &["stage", "--", "pkg/"])["count"], 2);
}

/// The person's commit hooks see git as they configured it: a hook that
/// lists the staged files with a glob still finds them when gitview commits.
#[test]
fn commit_hooks_keep_their_own_globs() {
    let repo = fixture("json-hook-globs");
    write(&repo.dir, "a.rs", "fn a() {}\n");
    common::git(&repo.dir, &["add", "a.rs"]);
    common::git(&repo.dir, &["config", "core.hooksPath", ".git/hooks"]);
    write(
        &repo.dir,
        ".git/hooks/pre-commit",
        "#!/bin/sh\ngit diff --cached --name-only -- '*.rs' > .git/hook-saw\n",
    );
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let hook = repo.dir.join(".git/hooks/pre-commit");
        std::fs::set_permissions(&hook, std::fs::Permissions::from_mode(0o755)).unwrap();
    }
    gv(&repo.dir, &["commit", "--", "add a"]);
    assert_eq!(
        std::fs::read_to_string(repo.dir.join(".git/hook-saw")).unwrap(),
        "a.rs\n"
    );
}

#[test]
fn status_carries_only_what_the_mods_read_and_takes_a_base_from_the_caller() {
    let repo = fixture("json-trim");
    common::git(&repo.dir, &["checkout", "-q", "-b", "feature"]);
    write(&repo.dir, "base.txt", "one\n2\n");
    let status = gv(&repo.dir, &["status"]);
    let keys: Vec<&str> = status
        .as_object()
        .unwrap()
        .keys()
        .map(String::as_str)
        .collect();
    assert_eq!(
        keys,
        [
            "root",
            "branch",
            "head",
            "scope",
            "sections",
            "editor",
            "ignored_dirs",
            "ignore_submodules"
        ]
    );
    let file = &status["sections"][0]["files"][0];
    let keys: Vec<&str> = file
        .as_object()
        .unwrap()
        .keys()
        .map(String::as_str)
        .collect();
    assert_eq!(
        keys,
        ["path", "orig", "kind", "letter", "add", "del", "rev"]
    );

    let branch = gv(&repo.dir, &["status", "--scope", "branch"]);
    assert_eq!(branch["base"]["label"], "main");
    // A base passed in (with the HEAD it was for) is used as given, not
    // detected again.
    let sha = branch["base"]["merge_base"].as_str().unwrap().to_string();
    let head = branch["head"].as_str().unwrap().to_string();
    let given = gv(
        &repo.dir,
        &[
            "status",
            "--scope",
            "branch",
            "--base",
            "elsewhere",
            "--merge-base",
            &sha,
            "--head",
            &head,
        ],
    );
    assert_eq!(given["base"]["label"], "elsewhere");
    assert_eq!(given["sections"], branch["sections"]);

    let log = gv(&repo.dir, &["log"]);
    let keys: Vec<&str> = log["commits"][0]
        .as_object()
        .unwrap()
        .keys()
        .map(String::as_str)
        .collect();
    assert_eq!(keys, ["sha", "short", "subject", "author", "when", "refs"]);
}

#[test]
fn commit_refuses_while_files_are_in_conflict_and_stages_nothing() {
    let repo = fixture("json-commit-conflicts");
    conflicted(&repo.dir);
    let head = git_out(&repo.dir, &["rev-parse", "HEAD"]);
    let markers = std::fs::read_to_string(repo.dir.join("dir/c.txt")).unwrap();
    assert!(markers.contains("<<<<<<<"), "{markers}");

    let err = gv_err(&repo.dir, &["commit", "--", "merge other"]);
    assert_eq!(err, "resolve the merge conflicts first");
    // Nothing moved: no commit, the conflict still a conflict (an `add`
    // would have marked the markers resolved), the merge still going.
    assert_eq!(git_out(&repo.dir, &["rev-parse", "HEAD"]), head);
    let status = gv(&repo.dir, &["status"]);
    assert_eq!(section(&status, "conflicts"), ["dir/c.txt"]);
    assert!(section(&status, "staged").is_empty());
    assert!(repo.dir.join(".git/MERGE_HEAD").exists());
}

#[test]
fn commit_with_nothing_staged_takes_every_change_but_hidden_untracked_files() {
    let repo = fixture("json-commit-all");
    config(&repo.dir, "show_untracked = false\n");
    write(&repo.dir, "base.txt", "one\n2\n");
    write(&repo.dir, "hidden.txt", "not on screen\n");
    let done = gv(&repo.dir, &["commit", "--", "tracked only"]);
    assert_eq!(done["all"], true, "{done}");
    assert!(done["summary"].as_str().unwrap().ends_with(" tracked only"));
    assert_eq!(committed(&repo.dir, "HEAD"), ["base.txt"]);
    assert_eq!(
        git_out(&repo.dir, &["status", "--porcelain"]),
        "?? hidden.txt\n",
        "an untracked file the list didn't show stays out"
    );

    // With untracked files shown, they're part of "everything".
    config(&repo.dir, "show_untracked = true\n");
    write(&repo.dir, "base.txt", "one\n3\n");
    let done = gv(&repo.dir, &["commit", "--", "everything"]);
    assert_eq!(done["all"], true);
    assert_eq!(committed(&repo.dir, "HEAD"), ["base.txt", "hidden.txt"]);
    assert_eq!(git_out(&repo.dir, &["status", "--porcelain"]), "");
}

#[test]
fn commit_with_something_staged_takes_only_the_staged_changes() {
    let repo = fixture("json-commit-staged");
    write(&repo.dir, "staged.txt", "one\n");
    write(&repo.dir, "base.txt", "one\nTWO\n");
    gv(&repo.dir, &["stage", "--", "staged.txt", "base.txt"]);
    // Changes made after staging: a partly staged file, a new untracked one.
    write(&repo.dir, "base.txt", "one\nTWO\nthree\n");
    write(&repo.dir, "later.txt", "later\n");

    let done = gv(&repo.dir, &["commit", "--", "just the staged"]);
    assert_eq!(done["all"], false, "{done}");
    assert_eq!(committed(&repo.dir, "HEAD"), ["base.txt", "staged.txt"]);
    assert_eq!(
        git_out(&repo.dir, &["show", "HEAD:base.txt"]),
        "one\nTWO\n",
        "the staged version, not the worktree's"
    );
    let status = gv(&repo.dir, &["status"]);
    assert!(section(&status, "staged").is_empty());
    assert_eq!(section(&status, "changes"), ["base.txt", "later.txt"]);
}

#[test]
fn a_branch_base_passed_back_is_resolved_again_once_head_moved() {
    let repo = fixture("json-head-moved");
    let git = |args: &[&str]| common::git(&repo.dir, args);
    git(&["checkout", "-q", "-b", "feature"]);
    write(&repo.dir, "mine.txt", "feature work\n");
    git(&["add", "."]);
    git(&["commit", "-q", "-m", "feature work"]);
    let first = gv(&repo.dir, &["status", "--scope", "branch"]);
    let head = first["head"].as_str().unwrap().to_string();
    let base = first["base"]["merge_base"].as_str().unwrap().to_string();
    assert_eq!(head, git_out(&repo.dir, &["rev-parse", "HEAD"]).trim());
    assert_eq!(section(&first, "branch"), ["mine.txt"]);
    let again = |head: &str| {
        gv(
            &repo.dir,
            &[
                "status",
                "--scope",
                "branch",
                "--base",
                "main",
                "--merge-base",
                &base,
                "--head",
                head,
            ],
        )
    };
    // HEAD where it was: the base is used as given.
    assert_eq!(again(&head)["base"]["merge_base"], base);

    // main moves on and feature merges it: the old merge-base would show
    // main's own file as this branch's change.
    git(&["checkout", "-q", "main"]);
    write(&repo.dir, "theirs.txt", "main moved on\n");
    git(&["add", "."]);
    git(&["commit", "-q", "-m", "main work"]);
    git(&["checkout", "-q", "feature"]);
    git(&["merge", "-q", "--no-edit", "main"]);
    let moved = again(&head);
    let main = git_out(&repo.dir, &["rev-parse", "main"]);
    assert_eq!(moved["base"]["merge_base"], main.trim(), "resolved again");
    assert_eq!(section(&moved, "branch"), ["mine.txt"]);
    assert_ne!(moved["head"], head.as_str());
}

#[test]
fn a_chosen_base_is_its_branchs_own_until_that_base_is_deleted() {
    let repo = fixture("json-choose-base");
    let d = &repo.dir;
    let commit = |file: &str, body: &str| {
        write(d, file, body);
        common::git(d, &["add", "."]);
        common::git(d, &["commit", "-q", "-m", file]);
    };
    // main <- api <- ui, and api moved on after ui was cut from it: no
    // longer an ancestor, so the detected base is main.
    common::git(d, &["checkout", "-q", "-b", "api"]);
    commit("api.txt", "one\n");
    common::git(d, &["checkout", "-q", "-b", "ui"]);
    commit("ui.txt", "ui\n");
    common::git(d, &["checkout", "-q", "api"]);
    commit("api.txt", "two\n");
    common::git(d, &["checkout", "-q", "ui"]);
    let branch = || gv(d, &["status", "--scope", "branch"]);
    let automatic = branch();
    assert_eq!(section(&automatic, "branch"), ["api.txt", "ui.txt"]);
    // A poll of a list that still shows the automatic base.
    let poll = || {
        let base = &automatic["base"];
        let mut args = vec!["status", "--scope", "branch"];
        args.extend(["--base", base["label"].as_str().unwrap()]);
        args.extend(["--merge-base", base["merge_base"].as_str().unwrap()]);
        args.extend(["--head", automatic["head"].as_str().unwrap()]);
        gv(d, &args)
    };
    assert_eq!(poll(), automatic);

    let choices = gv(d, &["bases"]);
    assert_eq!(choices["branch"], "ui");
    assert_eq!(choices["chosen"], Value::Null);
    let mut labels: Vec<&str> = choices["bases"]
        .as_array()
        .unwrap()
        .iter()
        .map(|b| b["label"].as_str().unwrap())
        .collect();
    labels.sort();
    assert_eq!(labels, ["api", "main"], "every branch but its own");

    let api = "refs/heads/api";
    gv(d, &["set-base", "--branch", "ui", "--base", api]);
    assert_eq!(gv(d, &["bases"])["chosen"], api);
    let st = branch();
    assert_eq!(st["base"]["label"], "api");
    assert_eq!(section(&st, "branch"), ["ui.txt"]);
    assert_eq!(st["chosen_base"], true);
    assert_eq!(poll(), st, "the base passed back isn't the chosen one");
    // Down the stack: api still has its own base.
    common::git(d, &["checkout", "-q", "api"]);
    assert_eq!(branch()["base"]["label"], "main");
    common::git(d, &["checkout", "-q", "ui"]);

    // Its PR merged and the branch deleted: the automatic base, and why.
    common::git(d, &["branch", "-q", "-D", "api"]);
    let st = branch();
    assert_eq!(st["base"]["label"], "main");
    assert_eq!(st["unusable_base"], "api");
    assert_eq!(poll()["unusable_base"], "api");
    // Automatic again, asked twice (two lists can).
    gv(d, &["set-base", "--branch", "ui"]);
    gv(d, &["set-base", "--branch", "ui"]);
    assert_eq!(branch()["unusable_base"], Value::Null);

    let err = gv_err(d, &["set-base", "--branch", "ui", "--base", "--unset"]);
    assert_eq!(err, "--unset is not a branch");
}

#[test]
fn status_names_heads_commit_and_branch_as_git_has_them() {
    let repo = fixture("json-head");
    let d = &repo.dir;
    let st = gv(d, &["status"]);
    assert_eq!(st["branch"], "main");
    assert_eq!(st["head"], git_out(d, &["rev-parse", "HEAD"]).trim());
    common::git(d, &["checkout", "-q", "--detach"]);
    let st = gv(d, &["status"]);
    assert_eq!(st["branch"], Value::Null, "detached");
    assert_eq!(st["head"], git_out(d, &["rev-parse", "HEAD"]).trim());
    common::git(d, &["checkout", "-q", "--orphan", "fresh"]);
    let st = gv(d, &["status"]);
    assert_eq!(st["branch"], "fresh");
    assert_eq!(st["head"], Value::Null, "before the first commit");
}

#[test]
fn every_row_sent_of_a_huge_diff_has_its_syntax_colors() {
    let repo = fixture("json-huge");
    let d = &repo.dir;
    let line = "fn f() -> u32 { 1 }\n";
    write(d, "big.rs", &line.repeat(6000));
    let v = gv(
        d,
        &[
            "diff",
            "--path",
            "big.rs",
            "--kind",
            "untracked",
            "--unfold",
        ],
    );
    assert_eq!(v["truncated"], true, "more rows than are sent");
    let rows = v["rows"].as_array().unwrap();
    let code = |row: &Value| {
        let spans = row["s"].as_array().unwrap();
        let gutter = spans.iter().position(|s| s[1] == "@gutter").unwrap();
        spans[gutter + 1..].to_vec()
    };
    let first = code(&rows[0]);
    assert!(first.len() > 3, "colored: {first:?}");
    assert_eq!(code(rows.last().unwrap()), first, "the last row sent");
    // Neighbours of the same colors come as one span: the same text.
    let text: String = first.iter().map(|s| s[0].as_str().unwrap()).collect();
    assert_eq!(text, line.trim_end());
    for pair in first.windows(2) {
        assert!(
            (&pair[0][1], &pair[0][2]) != (&pair[1][1], &pair[1][2]),
            "{pair:?}"
        );
    }
}

#[test]
fn a_diff_of_a_path_outside_the_repo_is_refused_as_file_refuses_it() {
    let repo = fixture("json-diff-outside");
    let d = &repo.dir;
    let outside = d
        .parent()
        .unwrap()
        .join(format!("gitview-diff-outside-{}.txt", std::process::id()));
    std::fs::write(&outside, "secret\n").unwrap();
    let rel = format!("../{}", outside.file_name().unwrap().to_str().unwrap());
    let abs = outside.to_str().unwrap();
    for args in [
        vec!["--path", rel.as_str(), "--kind", "untracked"],
        vec!["--path", abs, "--kind", "untracked"],
        vec!["--path", "base.txt", "--orig", abs, "--kind", "renamed"],
    ] {
        let err = gv_err(d, &[&["diff"][..], &args].concat());
        assert!(err.contains("a path inside the repo"), "{args:?}: {err}");
        assert!(!err.contains("secret"));
    }
    let _ = std::fs::remove_file(&outside);

    write(d, "sub/new.txt", "fresh\n");
    let mut paths = vec!["sub/new.txt", "./sub/new.txt"];
    // Windows file names can't hold a newline.
    if cfg!(unix) {
        write(d, "odd\nname.txt", "fresh\n");
        paths.push("odd\nname.txt");
    }
    for path in paths {
        let v = gv(d, &["diff", "--path", path, "--kind", "untracked"]);
        assert_eq!(v["rows"].as_array().unwrap().len(), 1, "{path}: {v}");
    }
}

#[test]
fn branch_scope_and_history_before_the_first_commit_say_so() {
    let repo = fixture("json-unborn");
    let d = &repo.dir;
    common::git(d, &["checkout", "-q", "--orphan", "fresh"]);
    for args in [&["status", "--scope", "branch"][..], &["log"]] {
        let err = gv_err(d, args);
        assert!(err.starts_with("no commits yet, so "), "{args:?}: {err}");
        assert!(!err.contains("fatal"), "{err}");
    }
    // With commits, a failure still says git's own words.
    common::git(d, &["checkout", "-q", "main"]);
    let err = gv_err(d, &["log", "--merge-base", "nosuchrev"]);
    assert!(err.contains("nosuchrev"), "{err}");
}

/// Issue #22: a tracked symlink whose target is a file OUTSIDE the repo must
/// not have its target's bytes read back as worktree content. Git stores a
/// symlink as mode 120000 whose blob is the target path string; a worktree
/// preview must stay consistent with that (show the target text), not cross
/// the repo boundary and disclose unrelated local content. Covers the
/// relative and absolute cases and confirms the git-object sides are
/// unaffected.
#[cfg(unix)]
#[test]
fn a_worktree_symlink_to_an_outside_file_is_not_dereferenced() {
    use std::os::unix::fs::symlink;
    let repo = fixture("json-symlink-outside");
    let d = &repo.dir;
    let outside = d.parent().unwrap().join(format!(
        "gitview-symlink-outside-{}.txt",
        std::process::id()
    ));
    std::fs::write(&outside, "SYNTHETIC_OUTSIDE_SECRET\n").unwrap();

    // review.md -> ../<outside>, committed so git knows it as a symlink.
    let rel_target = format!("../{}", outside.file_name().unwrap().to_str().unwrap());
    symlink(&rel_target, d.join("review.md")).unwrap();
    // abs.md -> /abs/path/outside, an absolute link.
    symlink(&outside, d.join("abs.md")).unwrap();
    common::git(d, &["add", "-A"]);
    common::git(d, &["commit", "-qm", "symlinks"]);

    for (path, target) in [
        ("review.md", rel_target.as_str()),
        ("abs.md", outside.to_str().unwrap()),
    ] {
        let v = gv(d, &["file", "--path", path, "--side", "worktree"]);
        let text = v["text"].as_str().unwrap_or("");
        assert!(
            !v.to_string().contains("OUTSIDE_SECRET"),
            "{path}: worktree read dereferenced the symlink and disclosed outside content: {v}"
        );
        assert_eq!(
            text, target,
            "{path}: a symlink should read as its target text (git's behaviour), got {v}"
        );
        // The git-object sides already store the link blob; they must keep it.
        let head = gv(d, &["file", "--path", path, "--side", "head"]);
        assert_eq!(
            head["text"].as_str().unwrap_or(""),
            target,
            "{path} head: {head}"
        );
    }
    let _ = std::fs::remove_file(&outside);
}
