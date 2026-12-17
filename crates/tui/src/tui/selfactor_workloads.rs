//! Selfactor workload chains as the `/model` picker's data source.
//!
//! The `self` CLI owns the user's workload → model chains
//! (`models.workloads.<w>` in Selfactor config). Codewhale reads the
//! resolved form — `self model workload --json --resolved` emits every
//! canonical workload with its exact ordered provider/model attempts —
//! and offers it as a tree picker: workloads first, models inside.
//! Reading is best-effort by design: when `self` is absent, times out,
//! or returns something unrecognisable, the picker keeps its built-in
//! catalog behaviour and nothing about the session route changes.

#[cfg(not(test))]
use std::process::Command;
use std::sync::OnceLock;
#[cfg(not(test))]
use std::sync::mpsc;
#[cfg(not(test))]
use std::time::Duration;

#[cfg(not(test))]
const LOAD_TIMEOUT: Duration = Duration::from_secs(3);

use std::borrow::Cow;

use codewhale_config::ProviderKind;
use codewhale_engine::codex_model_cache;
use codewhale_runtime::codex_model_roster::CodexModelRoster;
use crossterm::event::{KeyCode, KeyEvent};

use crate::tui::model_picker::{ModelListView, ModelPickerProjection};
use crate::tui::views::ViewAction;

use crate::tui::model_picker::{
    EffectivePickerMetadata, ModelPickerRow, ModelPickerView, Pane, PaneRow,
    effective_picker_metadata_for_identity, model_row_matches_route, model_row_meta_chips,
    push_model_row, push_provider_model_rows,
};

/// Selfactor workload tree level: the workload list, or one workload's
/// resolved models after drilling in with Enter.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) enum WorkloadLevel {
    Workloads,
    Models { slug: String },
}

#[derive(Debug, Clone)]
pub(crate) struct WorkloadTreeState {
    workloads: Vec<SelfactorWorkload>,
    level: WorkloadLevel,
}

impl ModelPickerView {
    pub(crate) fn in_workload_list(&self) -> bool {
        matches!(
            self.workload_tree.as_ref().map(|tree| &tree.level),
            Some(WorkloadLevel::Workloads)
        )
    }

    pub(crate) fn in_workload_models(&self) -> bool {
        matches!(
            self.workload_tree.as_ref().map(|tree| &tree.level),
            Some(WorkloadLevel::Models { .. })
        )
    }

    pub(crate) fn activate_workload_tree(&mut self) {
        if let Some(workloads) = load_workloads() {
            self.activate_workload_tree_with(workloads);
        }
    }

    pub(crate) fn activate_workload_tree_with(&mut self, workloads: Vec<SelfactorWorkload>) {
        if workloads.is_empty() {
            return;
        }
        self.saved_rows = Some(std::mem::take(&mut self.model_rows));
        self.workload_tree = Some(WorkloadTreeState {
            workloads,
            level: WorkloadLevel::Workloads,
        });
        self.rebuild_workload_level_rows();
        let chat_pos = {
            let rows = self.visible_model_rows();
            rows.iter().position(|row| row.id == "chat")
        };
        if let Some(position) = chat_pos {
            self.selected_model_idx = position;
        }
        self.show_custom_model_row = false;
        self.select_effort_for_current_model();
    }

    pub(crate) fn deactivate_workload_tree(&mut self) {
        if self.workload_tree.take().is_some() {
            if let Some(saved) = self.saved_rows.take() {
                self.model_rows = saved;
            }
            *self.projection.borrow_mut() = None;
        }
    }

    pub(crate) fn rebuild_workload_level_rows(&mut self) {
        let Some(level) = self.workload_tree.as_ref().map(|tree| tree.level.clone()) else {
            return;
        };
        self.model_rows = match &level {
            WorkloadLevel::Workloads => self
                .workload_tree
                .as_ref()
                .map(|tree| {
                    tree.workloads
                        .iter()
                        .map(|workload| ModelPickerRow {
                            id: workload.slug.clone(),
                            provider: None,
                            provider_identity: None,
                            admitted_identity: None,
                            route_selection: None,
                            hint: if workload.attempts.is_empty() {
                                workload
                                    .error_detail
                                    .clone()
                                    .unwrap_or_else(|| "no models configured".to_string())
                            } else {
                                format!(
                                    "{} models · {}",
                                    workload.attempts.len(),
                                    workload
                                        .attempts
                                        .iter()
                                        .map(|attempt| attempt.model.as_str())
                                        .collect::<Vec<_>>()
                                        .join(", ")
                                )
                            },
                            metadata: EffectivePickerMetadata {
                                display_name: Some(workload.slug.clone()),
                                ..EffectivePickerMetadata::default()
                            },
                            selectable: false,
                            blocked_reason: None,
                            default_rank: None,
                            credentialed: false,
                            not_listed: None,
                            external_agent: None,
                        })
                        .collect()
                })
                .unwrap_or_default(),
            WorkloadLevel::Models { slug } => self.workload_model_rows(slug),
        };
        *self.projection.borrow_mut() = None;
    }

    pub(crate) fn build_tree_projection(&self) {
        let query = self.query.trim().to_ascii_lowercase();
        let indices: Vec<usize> = self
            .model_rows
            .iter()
            .enumerate()
            .filter(|(_, row)| query.is_empty() || tree_row_matches_query(row, &query))
            .map(|(index, _)| index)
            .collect();
        let rows = indices
            .iter()
            .map(|&index| self.tree_pane_row(&self.model_rows[index]))
            .collect();
        *self.projection.borrow_mut() = Some(ModelPickerProjection {
            query: self.query.clone(),
            provider_filter: self.provider_filter.clone(),
            view: self.view,
            sort: self.sort,
            indices,
            rows,
            custom: None,
        });
    }

    pub(crate) fn drill_into_selected_workload(&mut self) {
        if !self.in_workload_list() {
            return;
        }
        let slug = {
            let rows = self.visible_model_rows();
            rows.get(self.selected_model_idx).map(|row| row.id.clone())
        };
        let Some(slug) = slug else {
            return;
        };
        self.query.clear();
        if let Some(tree) = self.workload_tree.as_mut() {
            tree.level = WorkloadLevel::Models { slug };
        }
        self.rebuild_workload_level_rows();
        self.focus = Pane::Model;
        let first_selectable = {
            let rows = self.visible_model_rows();
            (0..rows.len()).find(|index| rows[*index].selectable)
        };
        self.selected_model_idx = first_selectable.unwrap_or(0);
        self.clamp_model_selection();
        self.select_effort_for_current_model();
    }

    pub(crate) fn pop_workload_level(&mut self) {
        let Some(WorkloadLevel::Models { slug }) =
            self.workload_tree.as_ref().map(|tree| tree.level.clone())
        else {
            return;
        };
        self.query.clear();
        if let Some(tree) = self.workload_tree.as_mut() {
            tree.level = WorkloadLevel::Workloads;
        }
        self.rebuild_workload_level_rows();
        self.focus = Pane::Model;
        self.selected_model_idx = {
            let rows = self.visible_model_rows();
            rows.iter().position(|row| row.id == slug).unwrap_or(0)
        };
        self.select_effort_for_current_model();
    }

    pub(crate) fn workload_model_rows(&self, slug: &str) -> Vec<ModelPickerRow> {
        let Some(workload) = self
            .workload_tree
            .as_ref()
            .and_then(|tree| tree.workloads.iter().find(|workload| workload.slug == slug))
        else {
            return Vec::new();
        };
        let roster = codex_model_cache::model_roster_for(&self.route_config);
        workload
            .attempts
            .iter()
            .map(|attempt| self.workload_attempt_row(attempt, &roster))
            .collect()
    }

    pub(crate) fn workload_attempt_row(
        &self,
        attempt: &SelfactorAttempt,
        roster: &CodexModelRoster,
    ) -> ModelPickerRow {
        let selector_hint = if attempt.selector.is_empty() {
            format!("{}/{}", attempt.provider, attempt.model)
        } else {
            attempt.selector.clone()
        };
        let blocked_row = |rows: &mut Vec<ModelPickerRow>,
                           provider: Option<ProviderKind>,
                           provider_identity: Option<String>,
                           metadata: EffectivePickerMetadata,
                           blocked: String| {
            push_model_row(
                rows,
                attempt.model.clone(),
                provider,
                provider_identity,
                format!("{selector_hint} · {blocked}"),
                metadata,
                false,
                Some(blocked),
            );
        };
        let Some(provider) = ProviderKind::parse(&attempt.provider) else {
            let blocked = format!(
                "Selfactor provider '{}' is not a Codewhale provider",
                attempt.provider
            );
            let mut rows = Vec::new();
            blocked_row(
                &mut rows,
                None,
                None,
                EffectivePickerMetadata {
                    display_name: Some(attempt.model.clone()),
                    ..EffectivePickerMetadata::default()
                },
                blocked,
            );
            return rows.pop().expect("blocked row pushed");
        };
        let identity = self
            .route_config
            .provider_identities()
            .into_iter()
            .find(|identity| identity.provider == provider);
        let Some(identity) = identity else {
            let mut rows = Vec::new();
            blocked_row(
                &mut rows,
                Some(provider),
                Some(provider.as_str().to_string()),
                effective_picker_metadata_for_identity(
                    &self.route_config,
                    Some(provider),
                    Some(provider.as_str()),
                    &attempt.model,
                ),
                "provider not configured in Codewhale".to_string(),
            );
            return rows.pop().expect("blocked row pushed");
        };
        let mut rows = Vec::new();
        push_provider_model_rows(
            &mut rows,
            &identity,
            vec![attempt.model.clone()],
            provider,
            &self.route_config,
            roster,
            &self.provider_health,
        );
        if let Some(row) = rows.last_mut() {
            row.hint = format!("{selector_hint} · {}", row.hint);
            return row.clone();
        }
        let mut rows = Vec::new();
        blocked_row(
            &mut rows,
            Some(provider),
            Some(provider.as_str().to_string()),
            effective_picker_metadata_for_identity(
                &self.route_config,
                Some(provider),
                Some(provider.as_str()),
                &attempt.model,
            ),
            "provider route unavailable in Codewhale".to_string(),
        );
        rows.pop().expect("blocked row pushed")
    }

    pub(crate) fn tree_pane_row(&self, row: &ModelPickerRow) -> PaneRow {
        let chips = model_row_meta_chips(row);
        PaneRow {
            primary: match row.metadata.display_name.as_deref() {
                Some(name) if name != row.id => format!("{name} ({})", row.id),
                _ => row.id.clone(),
            },
            route: row.provider_identity.clone().unwrap_or_default(),
            meta: if chips.is_empty() {
                vec![row.hint.clone()]
            } else {
                chips
            },
            group: None,
            group_scoped_by_route: true,
            active: row.id == self.initial_model
                && model_row_matches_route(
                    row,
                    self.initial_provider,
                    &self.initial_provider_identity,
                ),
            locked: !row.selectable && row.blocked_reason.is_some(),
            dim: row.not_listed.is_some(),
        }
    }

    pub(crate) fn tree_view_action(&self) -> Option<Cow<'static, str>> {
        match self.workload_tree.as_ref().map(|tree| &tree.level) {
            Some(WorkloadLevel::Workloads) => Some("workloads".into()),
            Some(WorkloadLevel::Models { slug }) => Some(slug.clone().into()),
            None => None,
        }
    }

    pub(crate) fn tree_title(&self, fallback: String) -> String {
        match self.workload_tree.as_ref().map(|tree| &tree.level) {
            Some(WorkloadLevel::Workloads) => "workloads".to_string(),
            Some(WorkloadLevel::Models { slug }) => format!("workload · {slug}"),
            None => fallback,
        }
    }

    pub(crate) fn tree_esc_label(&self, searching: bool) -> Option<Cow<'static, str>> {
        if self.in_workload_models() && !searching {
            Some("back".into())
        } else {
            None
        }
    }

    pub(crate) fn tree_enter_action(&self) -> Option<Cow<'static, str>> {
        self.in_workload_list().then(|| "open".into())
    }

    pub(crate) fn model_picker_counts(&self) -> (usize, usize) {
        if self.workload_tree.is_some() {
            let visible = {
                let rows = self.visible_model_rows();
                rows.len()
            };
            return (self.model_rows.len(), visible);
        }
        (
            self.model_rows
                .iter()
                .filter(|row| row.provider.is_some())
                .count(),
            self.projection
                .borrow()
                .as_ref()
                .map_or(0, |projection| projection.rows.len()),
        )
    }

    pub(crate) fn selected_is_external_or_in_workload_list(&self) -> bool {
        self.in_workload_list()
            || self
                .visible_model_rows()
                .get(self.selected_model_idx)
                .is_some_and(|row| row.external_agent.is_some())
    }

    pub(crate) fn tree_mouse_drill(&mut self, pane: Pane, apply: bool) -> bool {
        if apply && pane == Pane::Model && self.in_workload_list() {
            self.drill_into_selected_workload();
            true
        } else {
            false
        }
    }

    pub(crate) fn catalog_view_action(&self, view: ModelListView) -> Cow<'static, str> {
        use codewhale_localization::{MessageId, tr};
        match view {
            _ if self.broaden_search() => tr(self.locale, MessageId::RouteActionSearchAnyModel),
            ModelListView::Configured => format!(
                "{} ({})",
                tr(self.locale, MessageId::RouteBrowseCatalog),
                self.model_rows
                    .iter()
                    .filter(|row| row.provider.is_some())
                    .count()
            )
            .into(),
            other => other.next().title_label().into(),
        }
    }

    pub(crate) fn catalog_esc_label(&self, searching: bool) -> Cow<'static, str> {
        use codewhale_localization::{MessageId, tr};
        tr(
            self.locale,
            if self.broaden_search() {
                MessageId::RouteActionSearchAnyModel
            } else if searching {
                MessageId::PickerActionClearSearch
            } else if self.provider_filter.is_some() {
                MessageId::PickerActionBrowseAll
            } else {
                MessageId::PickerActionCancel
            },
        )
    }

    pub(crate) fn catalog_model_title(&self) -> String {
        if self.query.trim().is_empty() {
            format!("Model · {}", self.effective_view().title_label())
        } else {
            format!("Model: {}", self.query.trim())
        }
    }

    pub(crate) fn tree_model_title(&self) -> Option<String> {
        match self.workload_tree.as_ref().map(|tree| &tree.level) {
            Some(WorkloadLevel::Workloads) => Some("Workloads".to_string()),
            Some(WorkloadLevel::Models { slug }) => Some(slug.clone()),
            None => None,
        }
    }

    pub(crate) fn tree_key_intercept(&mut self, key: KeyEvent) -> Option<ViewAction> {
        if self.workload_tree.is_none() || self.focus != Pane::Model {
            return None;
        }
        match key.code {
            KeyCode::Right if self.in_workload_list() => {
                self.drill_into_selected_workload();
                Some(ViewAction::None)
            }
            KeyCode::Left if self.in_workload_models() => {
                self.pop_workload_level();
                Some(ViewAction::None)
            }
            KeyCode::Enter if self.in_workload_list() => {
                self.drill_into_selected_workload();
                Some(ViewAction::None)
            }
            KeyCode::Esc if self.in_workload_models() && self.query.is_empty() => {
                self.pop_workload_level();
                Some(ViewAction::None)
            }
            _ => None,
        }
    }
}

pub(crate) fn tree_row_matches_query(row: &ModelPickerRow, query_lower: &str) -> bool {
    row.id.to_ascii_lowercase().contains(query_lower)
        || row.hint.to_ascii_lowercase().contains(query_lower)
        || row
            .metadata
            .display_name
            .as_deref()
            .is_some_and(|name| name.to_ascii_lowercase().contains(query_lower))
        || row
            .provider_identity
            .as_deref()
            .is_some_and(|identity| identity.to_ascii_lowercase().contains(query_lower))
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SelfactorAttempt {
    pub provider: String,
    pub model: String,
    pub selector: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SelfactorWorkload {
    pub slug: String,
    pub attempts: Vec<SelfactorAttempt>,
    /// Resolver-side problem for this workload (for example a required
    /// workload with no configured chain), when one was reported.
    pub error_detail: Option<String>,
}

/// Parse the `--resolved` JSON document. Unknown shapes yield `None`
/// (caller falls back) rather than a partial tree.
#[must_use]
pub fn parse_resolved_workloads(json: &str) -> Option<Vec<SelfactorWorkload>> {
    let root: serde_json::Value = serde_json::from_str(json).ok()?;
    let entries = root.get("workloads")?.as_array()?;
    let mut workloads = Vec::with_capacity(entries.len());
    for entry in entries {
        let slug = entry.get("workload")?.as_str()?.to_string();
        let attempts = entry
            .get("attempts")
            .and_then(serde_json::Value::as_array)
            .map(|attempts| {
                attempts
                    .iter()
                    .filter_map(|attempt| {
                        Some(SelfactorAttempt {
                            provider: attempt.get("provider")?.as_str()?.to_string(),
                            model: attempt.get("model")?.as_str()?.to_string(),
                            selector: attempt
                                .get("selector")
                                .and_then(serde_json::Value::as_str)
                                .unwrap_or_default()
                                .to_string(),
                        })
                    })
                    .collect()
            })
            .unwrap_or_default();
        let error_detail = entry
            .get("error")
            .and_then(|error| error.get("detail"))
            .and_then(serde_json::Value::as_str)
            .map(str::to_string);
        workloads.push(SelfactorWorkload {
            slug,
            attempts,
            error_detail,
        });
    }
    Some(workloads).filter(|workloads| !workloads.is_empty())
}

fn load_workloads_uncached() -> Option<Vec<SelfactorWorkload>> {
    if std::env::var_os("CODEWHALE_NO_SELFACTOR_WORKLOADS").is_some() {
        return None;
    }
    #[cfg(test)]
    if let Ok(fixture) = std::env::var("CODEWHALE_SELFACTOR_WORKLOADS_JSON") {
        return parse_resolved_workloads(&fixture);
    }
    #[cfg(test)]
    {
        return None;
    }
    #[cfg(not(test))]
    {
        let (sender, receiver) = mpsc::channel();
        std::thread::spawn(move || {
            let output = Command::new("self")
                .args(["model", "workload", "--json", "--resolved"])
                .output();
            let _ = sender.send(output);
        });
        let output = receiver.recv_timeout(LOAD_TIMEOUT).ok()?.ok()?;
        if !output.status.success() {
            return None;
        }
        parse_resolved_workloads(&String::from_utf8_lossy(&output.stdout))
    }
}

/// The resolved workloads, fetched once per process. `None` means the
/// tree selector is unavailable and `/model` behaves as before.
#[must_use]
pub fn load_workloads() -> Option<Vec<SelfactorWorkload>> {
    static CACHE: OnceLock<Option<Vec<SelfactorWorkload>>> = OnceLock::new();
    CACHE.get_or_init(load_workloads_uncached).clone()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn resolved_json_parses_attempts_in_order_and_error_details() {
        let json = r#"{"schema_version":1,"workloads":[
            {"workload":"chat","attempts":[
                {"attempt_index":0,"selector":"muse/muse-ember-1.1","provider":"muse","model":"muse-ember-1.1"},
                {"attempt_index":1,"selector":"claude/claude-opus-5-5","provider":"claude","model":"claude-opus-5-5"}],
             "error":null},
            {"workload":"computer-perception","attempts":[],
             "error":{"kind":"missing_workload","detail":"no chain configured"}}
        ]}"#;
        let workloads = parse_resolved_workloads(json).expect("resolved shape");
        assert_eq!(workloads.len(), 2);
        assert_eq!(workloads[0].slug, "chat");
        assert_eq!(workloads[0].attempts.len(), 2);
        assert_eq!(workloads[0].attempts[0].provider, "muse");
        assert_eq!(workloads[0].attempts[1].model, "claude-opus-5-5");
        assert_eq!(workloads[0].error_detail, None);
        assert_eq!(
            workloads[1].error_detail.as_deref(),
            Some("no chain configured")
        );
    }

    #[test]
    fn unrecognisable_documents_fall_back_to_none() {
        assert_eq!(parse_resolved_workloads("not json"), None);
        assert_eq!(parse_resolved_workloads(r#"{"workloads":[]}"#), None);
        assert_eq!(parse_resolved_workloads(r#"{"nope":true}"#), None);
    }
    fn render_text(picker: &ModelPickerView, width: u16, height: u16) -> String {
        use crate::tui::views::ModalView;
        crate::tui::golden_harness::render_golden_text(width, height, |buf| {
            picker.render(ratatui::layout::Rect::new(0, 0, width, height), buf);
        })
    }

    #[test]
    fn workload_tree_opens_on_chat_drills_pops_and_applies() {
        use crate::tui::app::App;
        use crate::tui::views::{ModalView, ViewAction, ViewEvent};
        use codewhale_config::ProviderKind as PickerProviderKind;
        use codewhale_runtime::config::Config;
        use crossterm::event::{KeyCode, KeyEvent, KeyModifiers};
        let config = Config::default();
        let app = App::new(
            crate::tui::test_support::test_tui_options(std::env::current_dir().unwrap()),
            &config,
        );
        let mut picker = ModelPickerView::new(&app, &config);
        assert!(
            picker.workload_tree.is_none(),
            "tests inject workloads explicitly; new() must stay catalog-only here"
        );
        let deepseek_model = picker.initial_model.clone();
        picker.activate_workload_tree_with(vec![
            SelfactorWorkload {
                slug: "judge".to_string(),
                attempts: vec![],
                error_detail: None,
            },
            SelfactorWorkload {
                slug: "chat".to_string(),
                attempts: vec![
                    SelfactorAttempt {
                        provider: "muse".to_string(),
                        model: "muse-ember-1.1".to_string(),
                        selector: "muse/muse-ember-1.1".to_string(),
                    },
                    SelfactorAttempt {
                        provider: "deepseek".to_string(),
                        model: deepseek_model.clone(),
                        selector: format!("deepseek/{deepseek_model}"),
                    },
                ],
                error_detail: None,
            },
        ]);
        assert!(picker.in_workload_list());
        assert_eq!(
            picker.visible_model_rows()[picker.selected_model_idx].id,
            "chat",
            "chat workload must be the default selection"
        );
        assert!(render_text(&picker, 80, 24).contains("chat"));

        // Enter drills into chat's resolved models; the unmappable
        // Selfactor provider stays visible but blocked, and selection
        // lands on the first selectable model.
        let drill = picker.handle_key(KeyEvent::new(KeyCode::Enter, KeyModifiers::NONE));
        assert!(matches!(drill, ViewAction::None));
        assert!(picker.in_workload_models());
        let rows: Vec<(String, bool)> = picker
            .visible_model_rows()
            .iter()
            .map(|row| (row.id.clone(), row.selectable))
            .collect();
        assert_eq!(rows[0], ("muse-ember-1.1".to_string(), false));
        // The deepseek attempt resolves through the route inventory (the
        // configured/aliased id canonicalizes to the provider's routed
        // model); with no saved credential in this fixture it stays
        // unselectable, exactly like the same row in the catalog picker.
        assert_eq!(
            picker.visible_model_rows()[1].provider,
            Some(PickerProviderKind::Deepseek)
        );
        assert!(
            !rows[1].1,
            "credential-less inventory row must stay blocked"
        );
        assert_eq!(
            picker.selected_model_idx, 0,
            "no selectable row: land on first"
        );
        assert!(render_text(&picker, 80, 24).contains("muse-ember-1.1"));

        // Esc pops back to the workload list with chat still selected.
        let pop = picker.handle_key(KeyEvent::new(KeyCode::Esc, KeyModifiers::NONE));
        assert!(matches!(pop, ViewAction::None));
        assert!(picker.in_workload_list());
        assert_eq!(
            picker.visible_model_rows()[picker.selected_model_idx].id,
            "chat"
        );

        // Drill again: Enter on the blocked muse row explains instead of
        // applying. Once the deepseek inventory row is ready (admitted
        // identity, as a credentialed route resolves), Enter applies it
        // as the session model through the shared apply path.
        picker.handle_key(KeyEvent::new(KeyCode::Enter, KeyModifiers::NONE));
        picker.selected_model_idx = 0;
        let blocked = picker.handle_key(KeyEvent::new(KeyCode::Enter, KeyModifiers::NONE));
        assert!(
            !matches!(blocked, ViewAction::EmitAndClose(_)),
            "blocked workload model must not apply: {blocked:?}"
        );
        let ready_model = picker.model_rows[1].id.clone();
        picker.model_rows[1].selectable = true;
        picker.model_rows[1].blocked_reason = None;
        picker.model_rows[1].admitted_identity = picker.initial_identity.clone();
        picker.selected_model_idx = 1;
        let applied = picker.handle_key(KeyEvent::new(KeyCode::Enter, KeyModifiers::NONE));
        assert!(
            matches!(
                applied,
                ViewAction::EmitAndClose(ViewEvent::ModelPickerApplied { ref model, .. })
                    if model == &ready_model
            ),
            "expected applied workload model {ready_model}, got {applied:?}"
        );
    }
}
