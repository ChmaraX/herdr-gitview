#!/usr/bin/env bash
# Replace the snapshot (~/src) with the worktree (/work, mounted read-only): the
# files the host lists on stdin, NUL-separated (its tracked and untracked files
# that git doesn't ignore), so the snapshot holds what the run's stamp says. The
# snapshot is a git repo the tests can write and run git in; /tmp/worktree.bundle
# (the host sends it first) gives it the worktree's history and tags.
# Builds go to $CARGO_TARGET_DIR (/cargo-target), outside it: they survive a sync.
# $1: the worktree's commit as the host saw it (written to ~/src/.box-rev).
set -euo pipefail
src=$HOME/src
rm -rf "$src"
mkdir -p "$src"
tar -C /work --null -T - -cf - | tar -C "$src" -xf -
printf '%s\n' "${1:-unknown}" >"$src/.box-rev"
git -C "$src" init -q
if [ -s /tmp/worktree.bundle ]; then
  git -C "$src" fetch -q /tmp/worktree.bundle 'refs/tags/*:refs/tags/*' 'HEAD:refs/heads/base' 2>/dev/null &&
    git -C "$src" symbolic-ref HEAD refs/heads/base && git -C "$src" read-tree base
fi
git -C "$src" add -A >/dev/null 2>&1
git -C "$src" -c user.email=box@local -c user.name=box commit -qm "snapshot ${1:-}" >/dev/null 2>&1
echo "synced $(cat "$src/.box-rev")"
