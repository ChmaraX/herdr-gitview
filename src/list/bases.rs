//! The base picker (`b`): the branches "vs base" can compare the checked-out
//! one with, "Automatic" first. Which ones, and where the choice is kept, is
//! git.rs's ([`crate::git::Repo::base_choices`], `choose_base`), the same for
//! the app.

use super::App;
use super::app::{BaseThen, CursorId, Mode};
use super::rows::ListRow;
use crate::git::{BaseChoices, branch_label, first_line};
use crate::keymap::Action;

pub struct BasePicker {
    /// Which opening this is: the answer to an earlier one is dropped.
    id: u64,
    pub branches: Branches,
    /// The row in use.
    in_use: usize,
    /// The file selected when it opened, selected again on the way back.
    came_from: Option<CursorId>,
    /// How far the files were scrolled then.
    files_offset: usize,
}

/// The branches, read off the UI thread.
pub enum Branches {
    Reading,
    Read(BaseChoices),
    Failed(String),
}

/// One row of the picker.
pub struct BaseRow<'a> {
    pub label: &'a str,
    pub in_use: bool,
    /// The full ref; `None`: automatic.
    full: Option<&'a str>,
}

impl BasePicker {
    /// What there is to choose from: nothing with no branch checked out.
    fn choices(&self) -> Option<(&str, &BaseChoices)> {
        match &self.branches {
            Branches::Read(c) => Some((c.branch.as_deref()?, c)),
            _ => None,
        }
    }

    pub fn branch(&self) -> Option<&str> {
        self.choices().map(|(branch, _)| branch)
    }

    /// How many rows: the branches, and "Automatic" above them.
    pub fn len(&self) -> usize {
        self.choices().map_or(0, |(_, c)| c.refs.len() + 1)
    }

    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }

    pub fn row(&self, i: usize) -> Option<BaseRow<'_>> {
        let (_, choices) = self.choices()?;
        let full = match i {
            0 => None,
            _ => Some(choices.refs.get(i - 1)?.as_str()),
        };
        Some(BaseRow {
            label: full.map_or("Automatic", branch_label),
            in_use: i == self.in_use,
            full,
        })
    }
}

impl App {
    pub(super) fn open_bases(&mut self) {
        if self.mode != Mode::Files {
            self.set_status("choose the base from the file list");
            return;
        }
        self.bases_opened += 1;
        self.picker = Some(BasePicker {
            id: self.bases_opened,
            branches: Branches::Reading,
            in_use: 0,
            came_from: self.cursor_identity(),
            files_offset: self.list_offset,
        });
        self.read_bases_request = Some(self.bases_opened);
        self.mode = Mode::Bases;
        self.cursor = 0;
        self.list_offset = 0;
        self.rebuild_rows();
    }

    /// The branches `read_bases_request` asked for.
    pub fn on_bases_read(&mut self, id: u64, read: Result<BaseChoices, String>) {
        let Some(picker) = self.picker.as_mut().filter(|p| p.id == id) else {
            return; // left meanwhile
        };
        picker.branches = match read {
            Ok(choices) => {
                // A chosen branch that's gone: the automatic one is in use.
                let chosen = choices.chosen.as_ref();
                let at = choices.refs.iter().position(|r| Some(r) == chosen);
                picker.in_use = at.map_or(0, |i| i + 1);
                Branches::Read(choices)
            }
            Err(err) => Branches::Failed(first_line(&err)),
        };
        self.cursor = picker.in_use;
        self.rebuild_rows();
    }

    /// Back to the files, as they are now.
    pub(super) fn close_bases(&mut self) {
        let Some(picker) = self.picker.take() else {
            return;
        };
        self.mode = Mode::Files;
        self.list_offset = picker.files_offset;
        self.rebuild_rows();
        self.restore_cursor(picker.came_from);
        self.force_refresh();
    }

    /// Enter: the selected row is the branch's base from now on.
    pub(super) fn pick_base(&mut self) {
        let Some(picker) = &self.picker else { return };
        let (Some(branch), Some(row)) = (picker.branch(), picker.row(self.cursor)) else {
            return;
        };
        if let Err(err) = self.repo.choose_base(branch, row.full) {
            // What happened first: a narrow pane cuts the rest.
            let why = first_line(&err.to_string());
            self.set_status(format!("couldn't save the base: {why}"));
            return;
        }
        self.close_bases();
        self.request_base(BaseThen::Picked);
    }

    /// The picker's keys (Enter comes as `pick_base`); the ones that act on
    /// a file do nothing here.
    pub(super) fn on_bases_action(&mut self, action: Action) {
        match action {
            Action::Down => self.move_cursor(1),
            Action::Up => self.move_cursor(-1),
            Action::Top => self.cursor_to_edge(true),
            Action::Bottom => self.cursor_to_edge(false),
            Action::Help => self.modal = Some(super::app::Modal::Help),
            Action::Quit | Action::ChooseBase => self.close_bases(),
            _ => {}
        }
    }

    pub(super) fn base_rows(&self) -> Vec<ListRow> {
        let n = self.picker.as_ref().map_or(0, BasePicker::len);
        (0..n).map(ListRow::Base).collect()
    }
}
