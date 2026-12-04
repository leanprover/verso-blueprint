/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

import VersoManual
import VersoBlueprint.Commands.Common
import VersoBlueprint.PageBehavior
import VersoBlueprint.Stylesheet

namespace Informal.Block.Assets

def css : String := Informal.Stylesheet.mark Informal.Stylesheet.featureRank r##"
.bp_wrapper {
  scroll-margin-top: 1rem;
  margin: 0.85rem 0;
  border: 1px solid var(--bp-color-border);
  border-radius: var(--bp-radius-lg);
  padding: 0.6rem 1rem 0.8rem;
  background: var(--bp-color-surface);
}

/* A node's statement, proof and Lean code, placed together, read as one card: the
   page marks each part that continues into the next (block-parts.mjs). */
.bp_wrapper.bp_part_continues {
  margin-bottom: 0;
  border-bottom-width: 0;
  border-bottom-left-radius: 0;
  border-bottom-right-radius: 0;
}

.bp_wrapper.bp_part_joined {
  margin-top: 0;
  border-top-color: var(--bp-color-border-soft);
  border-top-left-radius: 0;
  border-top-right-radius: 0;
}

/* Joined to its statement, a proof reads "Proof." and a code panel "Lean". */
.bp_part_joined .bp_proof_of,
.bp_part_joined .bp_code_for {
  display: none;
}

.bp_heading {
  display: flex;
  align-items: baseline;
  gap: 0.55rem 1rem;
  flex-wrap: wrap;
  font-style: normal;
  font-weight: bold;
}

.bp_heading_title_row {
  display: inline-flex;
  align-items: baseline;
  gap: 0.3em;
  min-width: 0;
}

.bp_caption {
  display: inline;
}

.bp_kind_proof_caption {
  font-style: italic;
}

.bp_label {
  font-variant-numeric: tabular-nums;
}

/*
 * Header extras sit at the right in fixed columns, so chips line up from block to
 * block and a missing chip leaves its column empty. Source and markup badges are
 * optional and take no space when absent; spacing is padding, not grid gaps, so
 * an empty column adds nothing.
 */
.bp_extras {
  /* Each minimum fits its usual chip ("used by 12", "◐ L∃∀N") with its padding, so
     a proof row, which has only a uses chip, lines up with statement rows. */
  --bp-extra-group-col: minmax(4.4rem, max-content);
  --bp-extra-uses-col: minmax(5rem, max-content);
  --bp-extra-used-by-col: minmax(6.2rem, max-content);
  --bp-extra-code-col: minmax(5.2rem, max-content);
  display: inline-grid;
  align-items: baseline;
  grid-template-columns:
    auto var(--bp-extra-group-col) var(--bp-extra-uses-col)
    var(--bp-extra-used-by-col) auto var(--bp-extra-code-col);
  grid-template-areas: "source group uses used markup code";
  margin-left: auto;
}

.bp_extra_slot {
  display: inline-flex;
  align-items: center;
  min-height: 1.1rem;
  min-width: 0;
  padding-left: 0.9rem;
}

.bp_extra_slot_code {
  grid-area: code;
  justify-content: flex-end;
}

.bp_extra_slot_source {
  grid-area: source;
}

.bp_extra_slot_group {
  grid-area: group;
}

/* The group chip names its group; a long title is cut short, and the chip's
   tooltip and popup give it whole. */
.bp_extra_slot_group .bp_relation_chip {
  display: inline-block;
  max-width: 8rem;
  overflow: hidden;
  text-overflow: ellipsis;
  vertical-align: bottom;
}

.bp_extra_slot_uses {
  grid-area: uses;
}

.bp_extra_slot_used_by {
  grid-area: used;
}

.bp_extra_slot_markup {
  grid-area: markup;
}

@media (max-width: 700px) {
  .bp_extras {
    display: flex;
    flex: 1 1 100%;
    flex-wrap: wrap;
    justify-content: flex-start;
    width: 100%;
    margin-left: 0;
    gap: 0.2rem 1rem;
  }

  .bp_extra_slot {
    max-width: 100%;
    min-height: 1.75rem;
    padding-left: 0;
  }

  .bp_extra_slot_code {
    margin-left: auto;
  }

  /* A proof's only chip stays on its title line. */
  .bp_kind_proof_heading .bp_extras {
    flex: 0 0 auto;
    width: auto;
    margin-left: auto;
  }
}

.bp_external_markup_badges {
  display: inline-flex;
  align-items: center;
  gap: 0.22rem;
  min-width: 0;
}

.bp_external_markup_badge {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: 0.18rem;
  min-height: 1.08rem;
  border: 1px solid var(--bp-color-border-panel);
  border-radius: var(--bp-radius-md);
  background: var(--bp-color-surface-muted);
  color: var(--bp-color-text-muted);
  padding: 0.06rem 0.36rem;
  font-size: 0.68rem;
  line-height: 1;
  white-space: nowrap;
}

.bp_external_markup_badge_prefix {
  color: var(--bp-color-text-faint);
  font-size: 0.56rem;
  font-weight: 800;
  text-transform: uppercase;
  letter-spacing: 0;
}

.bp_external_markup_badge_language {
  color: var(--bp-color-text-strong);
  font-size: 0.68rem;
  font-weight: 850;
}

.bp_external_markup_badge_markdown {
  border-color: color-mix(in srgb, #0f766e 35%, var(--bp-color-border-panel));
  background: color-mix(in srgb, #0f766e 8%, var(--bp-color-surface-muted));
}

.bp_external_markup_badge_tex {
  border-color: color-mix(in srgb, #7c2d12 34%, var(--bp-color-border-panel));
  background: color-mix(in srgb, #7c2d12 7%, var(--bp-color-surface-muted));
}

/* Metadata is a quiet line under the title, not a panel of its own. */
.bp_metadata_panel {
  display: flex;
  flex-wrap: wrap;
  gap: 0.3rem 0.9rem;
  align-items: center;
  margin: 0.2rem 0 0.1rem;
  color: var(--bp-color-text-subtle);
  font-size: 0.8rem;
  font-style: normal;
  font-weight: 400;
}

.bp_metadata_item {
  display: inline-flex;
  align-items: center;
  gap: 0.3rem;
  min-width: 0;
  flex-wrap: wrap;
}

.bp_metadata_owner {
  gap: 0.35rem;
}

.bp_metadata_key {
  font-weight: 400;
  color: var(--bp-color-text-subtle);
}

.bp_metadata_value {
  color: var(--bp-color-text-muted);
  font-weight: 600;
}

.bp_metadata_tags {
  display: inline-flex;
  flex-wrap: wrap;
  gap: 0.3rem;
}

.bp_metadata_tag {
  display: inline-flex;
  align-items: center;
  border-radius: var(--bp-radius-pill);
  background: var(--bp-color-surface-muted);
  box-shadow: inset 0 0 0 1px var(--bp-color-border-soft);
  color: var(--bp-color-text-muted);
  padding: 0.05rem 0.5rem;
  font-size: 0.76rem;
}

.bp_metadata_link {
  color: inherit;
  text-decoration: none;
  font-weight: 600;
}

.bp_metadata_link:hover {
  text-decoration: underline;
}

.bp_metadata_avatar {
  width: 1.6rem;
  height: 1.6rem;
  border-radius: 999px;
  object-fit: cover;
  border: 1px solid var(--bp-color-border);
  background: var(--bp-color-surface);
}

.bp_code_link {
  display: inline-flex;
  align-items: center;
  gap: 0.28rem;
  font-size: 0.8rem;
  color: inherit;
  text-decoration: none;
}

.bp_code_link_label {
  display: inline-flex;
  align-items: center;
}

.bp_code_status_symbol {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  min-width: 0.9rem;
  font-size: 0.78rem;
  font-weight: 700;
  line-height: 1;
}

.bp_code_link_status_proved .bp_code_status_symbol {
  color: inherit;
}

.bp_code_link_status_warning .bp_code_status_symbol {
  color: var(--bp-color-accent-warning);
}

.bp_code_link_status_missing .bp_code_status_symbol,
.bp_code_link_status_axiom .bp_code_status_symbol {
  color: var(--bp-color-accent-danger);
}

.bp_code_link_status_requirements_open .bp_code_status_symbol {
  color: var(--bp-color-status-success-text);
}

.bp_code_link_status_absent .bp_code_status_symbol {
  color: var(--bp-color-text-faint);
}

.bp_render_warning_badge {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  min-width: 1rem;
  height: 1rem;
  border-radius: 999px;
  padding: 0 0.22rem;
  background: rgba(185, 28, 28, 0.08);
  color: var(--bp-color-status-error-text);
  font-size: 0.68rem;
  font-weight: 800;
  line-height: 1;
  border: 1px solid rgba(185, 28, 28, 0.18);
}

.bp_code_render_warning_badge {
  margin-right: 0.32rem;
}

.bp_code_summary_preview_root {
  position: relative;
  display: inline-flex;
  align-items: center;
  min-width: 0;
}

.bp_code_summary_preview_wrap {
  display: inline-flex;
  align-items: center;
  min-width: 0;
}

.bp_code_summary_preview_wrap_active {
  border-radius: var(--bp-radius-sm);
  cursor: help;
}

.bp_code_summary_preview_wrap_active[tabindex="0"] {
  outline: none;
}

.bp_code_summary_preview_wrap_active:focus-visible {
  background: var(--bp-color-focus-surface);
  box-shadow: 0 0 0 0.16rem var(--bp-color-focus-ring);
}

.bp_preview_panel.bp_code_summary_preview_panel {
  position: fixed;
  z-index: 36;
  width: max-content;
  min-width: min(20rem, calc(100vw - 1.5rem));
  max-width: min(32rem, calc(100vw - 1.5rem));
  max-height: min(26rem, 80vh);
}

.bp_code_summary_preview_content {
  display: grid;
  gap: 0.6rem;
}

.bp_code_summary_preview_panel .bp_code_hover_section {
  margin-top: 0;
  padding-top: 0.5rem;
  border-top: 1px solid var(--bp-color-border-soft);
}

.bp_code_summary_preview_panel .bp_code_hover_label {
  display: inline-flex;
  align-items: center;
  font-size: 0.7rem;
  font-weight: 700;
  letter-spacing: 0.04em;
  text-transform: uppercase;
  color: var(--bp-color-text-faint);
}

.bp_code_summary_preview_panel .bp_code_hover_list {
  list-style: none;
}

.bp_code_decl_list {
  display: grid;
  gap: 0.35rem;
  margin: 0;
  padding: 0;
  list-style: none;
}

/* One line per declaration. A long name breaks inside itself rather than pushing
   the row's mark onto a line of its own. */
.bp_code_decl_item {
  display: flex;
  align-items: baseline;
  gap: 0.2rem 0.5rem;
}

.bp_code_decl_mark {
  flex: none;
  display: inline-flex;
  justify-content: center;
  width: 0.9rem;
}

.bp_code_decl_name {
  min-width: 0;
  overflow-wrap: anywhere;
}

.bp_code_decl_name code {
  font-size: 0.8rem;
  overflow-wrap: anywhere;
}

.bp_code_decl_kind,
.bp_code_decl_item .bp_code_decl_status {
  flex: none;
}

.bp_code_decl_kind {
  color: var(--bp-color-text-faint);
  font-size: 0.75rem;
}

/* In the popup the mark already shows the status, so the word stays quiet. */
.bp_code_decl_item .bp_code_decl_status {
  margin-left: auto;
  padding: 0;
  border: 0;
  background: none;
  font-size: 0.75rem;
  font-weight: 600;
}

.bp_code_decl_name a {
  color: var(--bp-color-link);
  text-decoration: none;
}

.bp_code_decl_name a:hover {
  text-decoration: underline;
}

/* The popup's last line: the block's mark, then what it means. */
.bp_code_summary_status {
  display: flex;
  align-items: baseline;
  gap: 0.5rem;
  margin: 0.5rem 0 0;
  padding-top: 0.45rem;
  border-top: 1px solid var(--bp-color-border-soft);
  color: var(--bp-color-text-subtle);
  font-size: 0.82rem;
  line-height: 1.45;
}

.bp_code_summary_status_mark {
  flex: none;
  display: inline-flex;
  justify-content: center;
  width: 0.9rem;
}

.bp_code_decl_status {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  white-space: nowrap;
  padding: 0.08rem 0.42rem;
  border: 1px solid var(--bp-color-border);
  border-radius: var(--bp-radius-pill);
  background: var(--bp-color-surface-muted);
  color: var(--bp-color-text-muted);
  font-size: 0.7rem;
  font-weight: 700;
  line-height: 1.2;
}

.bp_code_decl_status_warning,
.bp_code_decl_status_axiom {
  border-color: rgba(161, 98, 7, 0.2);
  background: rgba(161, 98, 7, 0.09);
  color: var(--bp-color-status-warning-text);
}

.bp_code_decl_status_missing {
  border-color: rgba(185, 28, 28, 0.18);
  background: rgba(185, 28, 28, 0.08);
  color: var(--bp-color-status-error-text);
}

.bp_code_hover {
  position: absolute;
  left: 50%;
  top: 100%;
  transform: translateX(-50%);
  min-width: 20rem;
  max-width: min(34rem, 75vw);
  z-index: 20;
  border: 1px solid var(--bp-color-border);
  border-radius: var(--bp-radius-md);
  padding: 0.45rem 0.55rem;
  background: var(--bp-color-surface);
  box-shadow: 0 8px 20px rgba(15, 23, 42, 0.15);
  display: none;
  font-size: 0.78rem;
  font-style: normal;
  font-weight: 400;
}

.bp_code_hover_wrap:is(:hover, :focus-within) > .bp_code_hover,
.bp_code_link_wrap:is(:hover, :focus-within) > .bp_code_hover {
  display: block;
}

.bp_code_hover_title {
  font-weight: 700;
  margin-bottom: 0.3rem;
}

.bp_code_block summary {
  display: flex;
  align-items: center;
  gap: 0.55rem;
}

.bp_code_summary_text {
  white-space: nowrap;
}

.bp_code_summary_indicator,
.bp_code_summary_indicator .bp_code_summary_preview_root,
.bp_code_summary_indicator .bp_code_summary_preview_wrap {
  display: flex;
  flex: 1 1 auto;
  align-items: baseline;
  min-width: 0;
}

/* The code panel's summary: its declarations, then one status for all of them. */
.bp_code_panel_summary {
  display: flex;
  flex: 1 1 auto;
  align-items: baseline;
  gap: 0.75rem;
  min-width: 0;
  font-weight: 400;
}

.bp_code_panel_decls {
  flex: 1 1 auto;
  min-width: 0;
  overflow: hidden;
  color: var(--bp-color-text-faint);
  font-size: 0.82rem;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.bp_code_panel_decls code {
  color: var(--bp-color-link);
  font-size: 0.82rem;
}

/* Open, the panel shows each declaration below; its header gives their count instead. */
.bp_code_panel_count {
  display: none;
  flex: 1 1 auto;
  color: var(--bp-color-text-muted);
  font-size: 0.82rem;
}

details.bp_code_panel[open] > summary .bp_code_panel_decls {
  display: none;
}

details.bp_code_panel[open] > summary .bp_code_panel_count {
  display: inline;
}

.bp_code_panel_status {
  flex: none;
  margin-left: auto;
  font-size: 0.8rem;
  font-weight: 600;
}

.bp_code_panel_status.bp_code_link_status_proved {
  color: var(--bp-color-status-success-text);
}

.bp_code_panel_status.bp_code_link_status_warning {
  color: var(--bp-color-status-warning-text);
}

.bp_code_panel_status.bp_code_link_status_missing,
.bp_code_panel_status.bp_code_link_status_axiom {
  color: var(--bp-color-status-error-text);
}

.bp_external_status_icon {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 1.08rem;
  height: 1.08rem;
  border-radius: 999px;
  font-size: 0.74rem;
  line-height: 1;
  color: var(--bp-color-surface);
  border: 1px solid rgba(15, 23, 42, 0.14);
  box-shadow: 0 1px 2px rgba(15, 23, 42, 0.18);
}

.bp_external_status_ok {
  background: var(--bp-color-accent-success);
}

.bp_external_status_sorry {
  background: var(--bp-color-accent-warning);
}

.bp_external_status_missing {
  background: var(--bp-color-accent-danger);
}

.bp_external_status_error {
  background: var(--bp-color-accent-info);
}

.bp_code_panel {
  margin: 0;
}

/* Lean code is a light section: joined to its statement, it reads as the card's
   last part; on its own it is a card titled "Lean code for Theorem 1.1.4". */
.bp_code_panel_wrapper {
  background: var(--bp-color-surface-muted);
}

.bp_part_joined.bp_code_panel_wrapper .bp_code_summary_text {
  color: var(--bp-color-text-faint);
  font-size: 0.6875rem;
  font-weight: 600;
  letter-spacing: 0.06em;
  text-transform: uppercase;
}

/* Realizations: a light section like the Lean code, one row per language with its
   statement and proof status, then the links between realizations. */
.bp_realizations_wrapper {
  background: var(--bp-color-surface-muted);
}

.bp_realizations {
  display: flex;
  flex-direction: column;
  gap: 0.35rem;
  font-size: 0.85rem;
}

.bp_realizations_eyebrow {
  color: var(--bp-color-text-faint);
  font-size: 0.6875rem;
  font-weight: 600;
  letter-spacing: 0.06em;
  text-transform: uppercase;
}

.bp_realizations_table {
  width: 100%;
  border-collapse: collapse;
}

.bp_realizations_table th,
.bp_realizations_table td {
  padding: 0.15rem 0.9rem 0.15rem 0;
  text-align: left;
  vertical-align: baseline;
}

.bp_realizations_table thead th {
  color: var(--bp-color-text-faint);
  font-size: 0.75rem;
  font-weight: 500;
}

.bp_realizations_table tbody th {
  width: 4.5rem;
  color: var(--bp-color-text-strong);
  font-weight: 600;
}

.bp_realizations_table th:nth-child(3),
.bp_realizations_table th:nth-child(4),
.bp_realizations_table td:nth-child(3),
.bp_realizations_table td:nth-child(4) {
  width: 11rem;
}

.bp_realization_source {
  color: var(--bp-color-text-muted);
  overflow-wrap: anywhere;
}

.bp_realization_source code {
  color: var(--bp-color-link);
  font-size: 0.8rem;
}

.bp_realization_status {
  font-weight: 600;
  white-space: nowrap;
}

.bp_realization_status_complete {
  color: var(--bp-color-status-success-text);
}

/* Checked through a complete link, not by itself: same colour, lighter weight,
   so a review never reads as a kernel check. */
.bp_realization_status_linked {
  color: var(--bp-color-status-success-text);
  font-weight: 500;
}

.bp_realization_status_open,
.bp_realization_status_unfinished,
.bp_realization_status_stale {
  color: var(--bp-color-status-warning-text);
}

.bp_realization_status_unassessed,
.bp_realization_status_none {
  color: var(--bp-color-text-faint);
  font-weight: 500;
}

.bp_realization_links {
  display: flex;
  flex-direction: column;
  gap: 0.3rem;
  margin: 0.2rem 0 0;
  padding: 0.45rem 0 0;
  border-top: 1px dashed var(--bp-color-border-soft);
  list-style: none;
}

.bp_realization_link {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  gap: 0.1rem 0.9rem;
}

.bp_realization_link_ends {
  color: var(--bp-color-text-strong);
}

.bp_realization_claim {
  flex-basis: 100%;
  color: var(--bp-color-text-muted);
  font-style: italic;
}

/* A link's ends open its comparison. */
.bp_realization_compare {
  padding: 0;
  border: 0;
  background: none;
  color: var(--bp-color-link);
  font: inherit;
  text-align: left;
  text-decoration: underline;
  text-decoration-color: var(--bp-color-border-soft);
  text-underline-offset: 0.2em;
  cursor: pointer;
}

.bp_realization_compare:hover,
.bp_realization_compare[aria-expanded="true"] {
  text-decoration-color: currentColor;
}

/* Realization popups: a realization's content, requirements and links, or a
   comparison: a link's claims and review state, then its realizations side by side.
   Wider than a relation popup, since they hold code or prose. */
.bp_preview_panel.bp_realization_popup_panel {
  position: fixed;
  z-index: 60;
  width: min(64rem, calc(100vw - 1.5rem));
  max-height: min(40rem, 85vh);
}

.bp_realization_popup_panel:not([data-bp-placed]) {
  visibility: hidden;
}

.bp_realization_popup_panel .bp_preview_panel_body {
  overflow: auto;
}

.bp_preview_panel.bp_realization_popup_realization {
  width: min(44rem, calc(100vw - 1.5rem));
}

/* A status opens its realization. */
.bp_realization_open {
  padding: 0;
  border: 0;
  background: none;
  font: inherit;
  text-align: left;
  cursor: pointer;
}

.bp_realization_open .bp_realization_status {
  text-decoration: underline dotted;
  text-decoration-color: var(--bp-color-border-soft);
  text-underline-offset: 0.25em;
}

.bp_realization_open:hover .bp_realization_status,
.bp_realization_open[aria-expanded="true"] .bp_realization_status {
  text-decoration-color: currentColor;
}

.bp_realization_detail {
  display: flex;
  flex-direction: column;
  gap: 0.9rem;
  font-size: 0.9rem;
}

.bp_realization_detail_part {
  display: flex;
  flex-direction: column;
  gap: 0.35rem;
}

.bp_realization_requirements,
.bp_realization_popup_links {
  display: flex;
  flex-direction: column;
  gap: 0.3rem;
  margin: 0;
  padding: 0;
  list-style: none;
}

.bp_realization_requirement,
.bp_realization_popup_links li {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  gap: 0.1rem 0.9rem;
}

.bp_realization_requirement_problem {
  flex-basis: 100%;
  color: var(--bp-color-text-muted);
  font-size: 0.85rem;
}

/* "Why not complete?": the requirements still open, the one to act on first at
   the top, each with its reasons in the registry's codes and what it waits on. */
.bp_explain {
  display: flex;
  flex-direction: column;
  gap: 0.45rem;
}

.bp_explain_lead,
.bp_explain_note,
.bp_explain_cycle {
  margin: 0;
  color: var(--bp-color-text-muted);
}

.bp_explain_steps {
  display: flex;
  flex-direction: column;
  gap: 0.5rem;
  margin: 0;
  padding: 0;
  list-style: none;
}

.bp_explain_step {
  display: flex;
  flex-direction: column;
  gap: 0.2rem;
  padding: 0.45rem 0.6rem;
  border: 1px solid var(--bp-color-border-soft);
  border-radius: var(--bp-radius-sm);
}

.bp_explain_first {
  border-color: var(--bp-color-status-warning-border);
  background: var(--bp-color-status-warning-surface);
}

.bp_explain_first_label {
  color: var(--bp-color-status-warning-text);
  font-size: 0.6875rem;
  font-weight: 700;
  letter-spacing: 0.06em;
  text-transform: uppercase;
}

.bp_explain_step_head {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  gap: 0.1rem 0.9rem;
}

.bp_explain_where {
  color: var(--bp-color-text-faint);
  font-size: 0.8125rem;
}

.bp_explain_reasons,
.bp_explain_waits ul {
  margin: 0;
  padding-left: 1.1rem;
  color: var(--bp-color-text-muted);
  font-size: 0.85rem;
}

.bp_explain_reasons code,
.bp_explain_note code {
  color: var(--bp-color-text-strong);
  font-size: 0.8rem;
}

.bp_explain_waits {
  font-size: 0.85rem;
}

/* What was recorded for a requirement: reviews and the axioms a proof relies on. */
.bp_evidence_list {
  flex-basis: 100%;
  margin: 0.15rem 0 0;
  padding-left: 1.1rem;
  color: var(--bp-color-text-muted);
  font-size: 0.85rem;
  list-style: "– ";
}

.bp_evidence code {
  color: var(--bp-color-text-strong);
  font-size: 0.8rem;
}

.bp_evidence_selected {
  color: var(--bp-color-text-strong);
}

.bp_evidence_note {
  display: block;
  font-style: italic;
}

.bp_contract {
  display: grid;
  gap: 0.25rem;
  margin-top: 0.5rem;
}

.bp_explain_waits > span {
  color: var(--bp-color-text-muted);
  font-weight: 600;
}

.bp_explain_group {
  display: flex;
  flex-direction: column;
  gap: 0.3rem;
}

.bp_explain_group_label {
  color: var(--bp-color-text-muted);
  font-size: 0.8125rem;
  font-weight: 600;
}

.bp_explain_of {
  display: flex;
  flex-direction: column;
  gap: 0.25rem;
}

.bp_explain_of_name {
  font-weight: 600;
  color: var(--bp-color-text-strong);
}

/* Views (realization-views.mjs). A card shows one realization language at a time;
   parts of other views are hidden. The heading's switcher names the view shown. */
[data-bp-view-hidden],
.bp_view_mark[hidden],
.bp_view_bar_summary[hidden] {
  display: none !important;
}

.bp_view_switcher {
  display: inline-flex;
  align-items: baseline;
  gap: 0.35rem;
  margin-left: 0.35rem;
}

.bp_view_mark {
  display: inline-flex;
  align-items: baseline;
  gap: 0.3em;
  font-weight: 700;
  color: var(--bp-color-text-strong);
}

.bp_view_mark .bp_view_mark_symbol {
  font-weight: 700;
}

.bp_view_mark.bp_realization_status_complete .bp_view_mark_symbol,
.bp_view_mark.bp_realization_status_linked .bp_view_mark_symbol {
  color: var(--bp-color-status-success-text);
}

.bp_view_mark.bp_realization_status_open .bp_view_mark_symbol,
.bp_view_mark.bp_realization_status_unfinished .bp_view_mark_symbol {
  color: var(--bp-color-status-warning-text);
}

.bp_view_mark.bp_realization_status_unassessed .bp_view_mark_symbol,
.bp_view_mark_missing {
  color: var(--bp-color-text-faint);
}

.bp_view_switcher_button {
  display: inline-flex;
  align-items: center;
  gap: 0.25rem;
  min-height: 1.5rem;
  padding: 0 0.35rem;
  border: 1px solid var(--bp-color-border-soft);
  border-radius: var(--bp-radius-sm);
  background: var(--bp-color-surface);
  color: var(--bp-color-text-muted);
  font: inherit;
  font-size: 0.8rem;
  font-weight: 600;
  cursor: pointer;
}

.bp_view_switcher_button:hover,
.bp_view_switcher_button[aria-expanded="true"] {
  border-color: var(--bp-color-border-strong);
  color: var(--bp-color-text-strong);
}

/* Another view than the document's is tinted, so a switched card stands out. */
.bp_view_switcher[data-bp-view-switched] {
  padding: 0 0.1rem 0 0.4rem;
  border-radius: var(--bp-radius-sm);
  background: var(--bp-color-status-warning-surface);
}

.bp_view_banner {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  gap: 0.2rem 0.75rem;
  margin: 0.4rem 0 0.2rem;
  padding: 0.3rem 0.6rem;
  border-radius: var(--bp-radius-sm);
  background: var(--bp-color-status-warning-surface);
  color: var(--bp-color-text);
  font-size: 0.85rem;
}

.bp_view_banner > span {
  flex: 1 1 auto;
}

.bp_view_back {
  padding: 0;
  border: 0;
  background: none;
  color: var(--bp-color-link);
  font: inherit;
  font-weight: 600;
  cursor: pointer;
}

.bp_view_back:hover {
  text-decoration: underline;
}

.bp_preview_panel.bp_view_menu_panel {
  position: fixed;
  z-index: 60;
  width: min(26rem, calc(100vw - 1.5rem));
}

.bp_view_menu_panel:not([data-bp-placed]) {
  visibility: hidden;
}

.bp_view_menu {
  display: flex;
  flex-direction: column;
  font-size: 0.875rem;
}

.bp_view_choice {
  display: grid;
  grid-template-columns: 1rem 3.75rem minmax(0, 1fr) auto;
  column-gap: 0.5rem;
  align-items: baseline;
  width: 100%;
  min-height: 2.25rem;
  padding: 0.35rem 0.5rem;
  border: 0;
  border-radius: var(--bp-radius-sm);
  background: none;
  color: var(--bp-color-text);
  font: inherit;
  text-align: left;
  cursor: pointer;
}

.bp_view_choice:hover,
.bp_view_choice:focus-visible {
  background: var(--bp-color-surface-subtle);
}

.bp_view_choice[aria-checked="true"] {
  background: var(--bp-color-surface-muted);
}

.bp_view_choice[aria-checked="true"] .bp_view_choice_check::before {
  content: "✓";
  color: var(--bp-color-link);
  font-weight: 700;
}

.bp_view_choice_name {
  font-weight: 700;
  color: var(--bp-color-text-strong);
}

.bp_view_choice_source {
  overflow: hidden;
  color: var(--bp-color-text-muted);
  text-overflow: ellipsis;
  white-space: nowrap;
}

.bp_view_choice_source code {
  font-size: 0.8rem;
}

.bp_view_menu_footer {
  display: flex;
  flex-direction: column;
  gap: 0.3rem;
  margin-top: 0.4rem;
  padding: 0.5rem 0.5rem 0.1rem;
  border-top: 1px solid var(--bp-color-border-soft);
  font-size: 0.8125rem;
}

.bp_view_everywhere {
  display: flex;
  align-items: center;
  gap: 0.5rem;
  cursor: pointer;
}

.bp_view_menu_note {
  color: var(--bp-color-text-faint);
}

/* A view's part replaces the Lean code: its content, requirements and links. */
.bp_realization_view_wrapper {
  background: var(--bp-color-surface-muted);
}

.bp_realization_view {
  display: flex;
  flex-direction: column;
  gap: 0.7rem;
  font-size: 0.875rem;
}

.bp_realization_view_head {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  gap: 0.2rem 0.75rem;
}

.bp_realization_view_statuses {
  display: inline-flex;
  flex-wrap: wrap;
  gap: 0.2rem 0.75rem;
  margin-left: auto;
}

.bp_realization_view_content .bp_comparison_document {
  margin: 0;
}

.bp_view_also_row {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  gap: 0.2rem 1rem;
  padding-top: 0.45rem;
  border-top: 1px dashed var(--bp-color-border-soft);
  color: var(--bp-color-text-muted);
  font-size: 0.8125rem;
}

.bp_view_also {
  padding: 0;
  border: 0;
  background: none;
  color: var(--bp-color-text-strong);
  font: inherit;
  font-weight: 600;
  cursor: pointer;
}

.bp_view_also:hover {
  text-decoration: underline;
}

/* A node with no realization in the page's view says so instead of falling back. */
.bp_view_missing_wrapper {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  gap: 0.2rem 1rem;
  border-style: dashed;
  color: var(--bp-color-text-muted);
  font-size: 0.875rem;
}

.bp_view_missing_text {
  flex: 1 1 auto;
}

/* The page-wide control, under the page title, kept in view below Verso's bar. */
.bp_view_bar {
  position: sticky;
  top: var(--verso-header-height, 0px);
  z-index: 20;
  display: flex;
  flex-direction: column;
  gap: 0.35rem;
  margin: 0.5rem 0 1rem;
  padding: 0.45rem 0;
  background: var(--bp-color-surface);
}

.bp_view_bar_control {
  display: inline-flex;
  align-self: flex-start;
  overflow: hidden;
  border: 1px solid var(--bp-color-border);
  border-radius: var(--bp-radius-md);
  font-size: 0.8125rem;
  font-weight: 600;
}

.bp_view_bar_label {
  padding: 0.3rem 0.6rem;
  border-right: 1px solid var(--bp-color-border-soft);
  color: var(--bp-color-text-faint);
  font-weight: 500;
}

.bp_view_bar_control button {
  min-height: 1.9rem;
  padding: 0.2rem 0.75rem;
  border: 0;
  border-right: 1px solid var(--bp-color-border-soft);
  background: var(--bp-color-surface);
  color: var(--bp-color-text);
  font: inherit;
  cursor: pointer;
}

.bp_view_bar_control button:last-child {
  border-right: 0;
}

.bp_view_bar_control button[aria-checked="true"] {
  background: var(--bp-color-text-strong);
  color: var(--bp-color-surface);
}

.bp_view_bar_summary {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  gap: 0.2rem 1.1rem;
  margin: 0;
  padding: 0.35rem 0.6rem;
  border-radius: var(--bp-radius-sm);
  background: var(--bp-color-surface-muted);
  color: var(--bp-color-text);
  font-size: 0.8125rem;
}

.bp_view_bar_note {
  margin-left: auto;
  color: var(--bp-color-text-faint);
}

/* Narrow screens: a row of the card's views replaces the menu button, and the
   page control's choices grow to touch size. */
.bp_view_segments {
  display: none;
}

@media (max-width: 640px) {
  .bp_view_switcher_button {
    display: none;
  }

  .bp_view_segments {
    display: grid;
    grid-auto-columns: minmax(0, 1fr);
    grid-auto-flow: column;
    margin: 0.4rem 0 0.3rem;
    overflow: hidden;
    border: 1px solid var(--bp-color-border);
    border-radius: var(--bp-radius-md);
  }

  .bp_view_segments button {
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    gap: 0.05rem;
    min-width: 0;
    min-height: 2.75rem;
    padding: 0.25rem 0.3rem;
    border: 0;
    border-right: 1px solid var(--bp-color-border-soft);
    background: var(--bp-color-surface);
    color: var(--bp-color-text-strong);
    font: inherit;
    font-size: 0.8125rem;
    font-weight: 600;
    cursor: pointer;
  }

  .bp_view_segments button:last-child {
    border-right: 0;
  }

  /* A status wraps rather than cut off: "reviewed against Lean" is the point. */
  .bp_view_segment_status {
    max-width: 100%;
    font-size: 0.6875rem;
    font-weight: 500;
    line-height: 1.2;
    text-align: center;
    text-wrap: balance;
  }

  .bp_view_segments button[aria-checked="true"] {
    background: var(--bp-color-text-strong);
    color: var(--bp-color-surface);
  }

  .bp_view_segments button[aria-checked="true"] .bp_view_segment_status {
    color: var(--bp-color-surface);
  }

  .bp_view_bar_control button {
    min-height: 2.75rem;
  }
}

.bp_comparison {
  display: flex;
  flex-direction: column;
  gap: 0.9rem;
  font-size: 0.9rem;
}

.bp_comparison_claims {
  display: flex;
  flex-direction: column;
  gap: 0.6rem;
}

.bp_comparison_claim {
  display: flex;
  flex-direction: column;
  gap: 0.3rem;
}

.bp_comparison_claim_text,
.bp_comparison_review {
  margin: 0;
}

.bp_comparison_claim_text {
  color: var(--bp-color-text-strong);
  font-style: italic;
}

.bp_comparison_review {
  color: var(--bp-color-text-muted);
}

.bp_comparison_label {
  color: var(--bp-color-text-faint);
  font-size: 0.6875rem;
  font-weight: 600;
  letter-spacing: 0.06em;
  text-transform: uppercase;
}

.bp_comparison_assumptions ul {
  margin: 0.15rem 0 0;
  padding-left: 1.2rem;
}

.bp_comparison_sides {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(min(100%, 22rem), 1fr));
  align-items: start;
  gap: 0.75rem;
}

.bp_comparison_side {
  display: flex;
  flex-direction: column;
  min-width: 0;
  border: 1px solid var(--bp-color-border-soft);
  border-radius: 6px;
  background: var(--bp-color-surface);
}

.bp_comparison_side_header {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  justify-content: space-between;
  gap: 0.2rem 0.75rem;
  padding: 0.4rem 0.75rem;
  border-bottom: 1px solid var(--bp-color-border-soft);
  background: var(--bp-color-surface-muted);
  font-size: 0.85rem;
}

.bp_comparison_side_name {
  color: var(--bp-color-text-strong);
  font-weight: 600;
}

.bp_comparison_side_body {
  min-width: 0;
  padding: 0.6rem 0.75rem;
  overflow-x: auto;
}

.bp_comparison_side_body > :first-child {
  margin-top: 0;
}

.bp_comparison_side_body > :last-child {
  margin-bottom: 0;
}

.bp_comparison_note {
  color: var(--bp-color-text-muted);
}

.bp_comparison_document {
  margin: 0;
}

.bp_comparison_document figcaption {
  margin-bottom: 0.3rem;
  color: var(--bp-color-text-faint);
  font-size: 0.75rem;
}

.bp_comparison_document pre {
  margin: 0;
  overflow-x: auto;
  font-size: 0.8rem;
  line-height: 1.45;
  white-space: pre;
}

.bp_comparison_document_prose pre {
  white-space: pre-wrap;
  overflow-wrap: anywhere;
}

.bp_comparison_document_prose pre,
.bp_comparison_document_prose pre code {
  font-family: var(--verso-text-font-family, inherit);
  font-size: 0.9rem;
}

.bp_visually_hidden {
  position: absolute;
  width: 1px;
  height: 1px;
  overflow: hidden;
  clip-path: inset(50%);
  white-space: nowrap;
}

@media (max-width: 640px) {
  .bp_realizations_table th:nth-child(2),
  .bp_realizations_table td:nth-child(2) {
    display: none;
  }

  .bp_realizations_table th:nth-child(3),
  .bp_realizations_table th:nth-child(4),
  .bp_realizations_table td:nth-child(3),
  .bp_realizations_table td:nth-child(4) {
    width: auto;
  }

  .bp_realization_status {
    white-space: normal;
  }
}

/* A library declaration in a code panel is a row of the panel, not a card inside it. */
.bp_code_panel .bp_external_decl_rendered .declaration {
  --bp-box-border-width: 0;
  --bp-box-border-left-width: 0;
  --bp-box-background: transparent;
  --bp-box-header-background: transparent;
  --bp-box-header-border-bottom-width: 0;
  --bp-box-radius: 0;
  --bp-box-shadow: none;
}

.bp_code_panel_wrapper .bp_code_block > summary {
  align-items: baseline;
  cursor: pointer;
  color: var(--bp-color-text-strong);
}

.bp_code_panel_wrapper .bp_code_block > summary::marker {
  content: "";
}

.bp_code_panel_wrapper .bp_code_block > summary::-webkit-details-marker {
  display: none;
}

.bp_code_panel_wrapper .bp_code_block > summary::before {
  content: "";
  flex: 0 0 0.52rem;
  width: 0.52rem;
  height: 0.52rem;
  align-self: center;
  border-right: 0.12rem solid var(--bp-color-text-faint);
  border-bottom: 0.12rem solid var(--bp-color-text-faint);
  transform: rotate(-45deg);
  transition: transform 120ms ease;
}

.bp_code_panel_wrapper .bp_code_block[open] > summary::before {
  transform: rotate(45deg);
}

.bp_code_panel .bp_heading_title_row {
  min-width: 0;
}

.bp_code_panel .bp_code_summary_text {
  color: var(--bp-color-text-strong);
  white-space: normal;
  overflow-wrap: anywhere;
}

.bp_code_panel .bp_code_summary_label {
  flex: 0 0 auto;
}

.bp_code_panel .bp_code_summary_indicator {
  max-width: 100%;
}

/* Code written in the blueprint sits under the summary row, indented past its chevron,
   with its origin at the end of the first line, as for environment declarations. */
.bp_inline_code_rows {
  display: grid;
  grid-template-columns: minmax(0, 1fr) auto;
  align-items: baseline;
  column-gap: 1rem;
  margin: 0.45rem 0 0 1.1rem;
}

.bp_inline_code_body {
  min-width: 0;
}

.bp_inline_code_body > code.hl.lean.block {
  display: block;
  margin: 0;
  padding: 0;
  overflow-x: auto;
  font-size: 0.85rem;
}

.bp_inline_code_end {
  padding-right: 0.35rem;
  white-space: nowrap;
  color: var(--bp-color-text-muted);
  font-size: 0.72rem;
}

/* A panel's rows sit indented under its header, like its written code. */
.bp_code_panel .bp_external_decl_item_rendered {
  padding-left: 1.1rem;
}

.bp_code_panel .bp_external_decl_line {
  padding-top: 0.3rem;
}

/* With one declaration, the heading or summary row above already shows its status. */
.bp_external_decl_list:not(:has(> .bp_external_decl_item + .bp_external_decl_item))
    .bp_external_decl_end .bp_external_status_badge {
  display: none;
}

.bp_decl_target {
  background: var(--bp-color-selection);
  border-radius: 0.18rem;
  box-shadow: 0 0 0 0.12rem var(--bp-color-selection-ring);
  animation: bp-decl-target-pulse 1.8s ease-out;
}

.bp_decl_target_block {
  border-radius: 0.3rem;
  box-shadow: 0 0 0 0.18rem var(--bp-color-selection-ring);
  background: linear-gradient(180deg, var(--bp-color-selection-surface-soft), rgba(59, 130, 246, 0.04));
  animation: bp-decl-block-pulse 2.2s ease-out;
}

@keyframes bp-decl-target-pulse {
  0% {
    background: var(--bp-color-selection-surface-strong);
    box-shadow: 0 0 0 0.2rem var(--bp-color-selection-shadow-strong);
  }
  100% {
    background: var(--bp-color-selection-surface-faint);
    box-shadow: 0 0 0 0.08rem var(--bp-color-selection-shadow-faint);
  }
}

@keyframes bp-decl-block-pulse {
  0% {
    background: var(--bp-color-selection-surface-soft);
    box-shadow: 0 0 0 0.28rem var(--bp-color-selection-shadow-soft);
  }
  100% {
    background: rgba(59, 130, 246, 0.04);
    box-shadow: 0 0 0 0.14rem var(--bp-color-selection-shadow-faint);
  }
}

.bp_code_link:hover {
  text-decoration: underline;
}

.bp_code_link_empty:hover {
  text-decoration: none;
}

.bp_relation_wrap,
.bp_source_ref_wrap {
  position: relative;
  display: inline-flex;
  align-items: center;
}

.bp_relation_chip {
  display: inline-flex;
  align-items: center;
  appearance: none;
  border: 0;
  background: none;
  padding: 0;
  color: inherit;
  font: inherit;
  line-height: inherit;
  text-align: left;
  font-size: 0.78rem;
  font-weight: 600;
  color: var(--bp-color-text-muted);
  white-space: nowrap;
  cursor: default;
}

/* Every chip gets the same hit area, so empty and active chips stay aligned. */
.bp_relation_chip {
  margin: -0.15rem -0.3rem;
  padding: 0.15rem 0.3rem;
  border-radius: var(--bp-radius-sm);
}

button.bp_relation_chip {
  cursor: pointer;
}

button.bp_relation_chip:hover,
.bp_relation_wrap_open > .bp_relation_chip {
  background: var(--bp-color-selection-surface-soft);
  color: var(--bp-color-text-strong);
}

button.bp_relation_chip:focus-visible {
  outline: 2px solid var(--bp-color-focus-border);
  outline-offset: 1px;
}

.bp_relation_chip_empty {
  color: var(--bp-color-text-faint);
  font-weight: 500;
}

/* An empty relation keeps its column, so chips stay aligned across blocks, but shows
   nothing. An undeclared group is a warning and stays visible. */
.bp_relation_chip_empty:not(.bp_relation_chip_warn) {
  visibility: hidden;
}

.bp_relation_chip_warn {
  color: var(--bp-color-status-warning-text);
}

/* Relation popups: the shared panel shell, with the rows beside a preview of the
   selected one. The runtime places them next to their chip; until it has, they stay
   invisible rather than flash over the chip. */
.bp_preview_panel.bp_relation_panel {
  position: fixed;
  z-index: 60;
  width: min(42rem, calc(100vw - 1.5rem));
  max-height: min(32rem, 80vh);
}

.bp_preview_panel.bp_relation_panel_single {
  width: min(34rem, calc(100vw - 1.5rem));
}

.bp_preview_panel.bp_relation_panel_placed:not([data-bp-placed]) {
  visibility: hidden;
}

.bp_relation_panel .bp_preview_panel_body {
  display: grid;
  grid-template-columns: fit-content(18rem) minmax(0, 1fr);
  grid-template-rows: auto minmax(0, 1fr);
  padding: 0;
  overflow: hidden;
}

.bp_relation_panel_single .bp_preview_panel_body {
  grid-template-columns: minmax(0, 1fr);
}

.bp_relation_panel_single .bp_relation_list {
  display: none;
}

.bp_relation_note {
  grid-column: 1 / -1;
  padding: 0.5rem 1rem;
  border-bottom: 1px solid var(--bp-color-status-warning-border-soft);
  background: var(--bp-color-surface-warn);
  color: var(--bp-color-status-warning-strong);
  font-size: 0.8rem;
}

.bp_relation_list {
  grid-row: -2;
  list-style: none;
  margin: 0;
  padding: 0.5rem;
  display: flex;
  flex-direction: column;
  gap: 1px;
  min-height: 0;
  overflow: auto;
  border-right: 1px solid var(--bp-color-border-soft);
}

.bp_relation_target {
  display: flex;
  align-items: baseline;
  flex-wrap: wrap;
  gap: 0.15rem 0.4rem;
  padding: 0.4rem 0.6rem;
  border-radius: 0.375rem;
  color: var(--bp-color-text-strong);
  font-size: 0.85rem;
  font-weight: 600;
  line-height: 1.35;
  text-decoration: none;
}

a.bp_relation_target:hover {
  text-decoration: none;
}

.bp_relation_item:hover > .bp_relation_target,
.bp_relation_item_active > .bp_relation_target {
  background: var(--bp-color-selection-surface-faint);
}

.bp_relation_target:focus-visible {
  outline: 2px solid var(--bp-color-focus-border);
  outline-offset: -2px;
}

.bp_relation_status {
  flex: none;
  display: inline-flex;
  justify-content: center;
  width: 0.9rem;
}

.bp_relation_current_tag {
  color: var(--bp-color-text-faint);
  font-size: 0.7rem;
  font-weight: 500;
}

.bp_relation_item_current .bp_relation_target {
  color: var(--bp-color-text-subtle);
}

.bp_relation_axis_badge {
  --bp-relation-badge-bg: var(--bp-color-surface);
  --bp-relation-badge-border: var(--bp-color-border);
  --bp-relation-badge-text: var(--bp-color-text-muted);
  --bp-relation-badge-prefix: var(--bp-color-text-faint);
  display: inline-flex;
  align-items: center;
  border: 1px solid var(--bp-relation-badge-border);
  border-radius: var(--bp-radius-pill);
  background: var(--bp-relation-badge-bg);
  color: var(--bp-relation-badge-text);
  font-size: 0.66rem;
  font-weight: 700;
  letter-spacing: 0;
  line-height: 1.2;
  text-transform: none;
  padding: 0.1rem 0.36rem;
  box-shadow: inset 0 -1px 0 rgba(255, 255, 255, 0.35);
}

.bp_relation_badge_axis {
  font-weight: 700;
}

.bp_relation_badge_statement {
  --bp-relation-badge-bg: rgba(37, 99, 235, 0.1);
  --bp-relation-badge-border: rgba(37, 99, 235, 0.28);
  --bp-relation-badge-text: #1d4ed8;
}

.bp_relation_badge_proof {
  --bp-relation-badge-bg: rgba(5, 150, 105, 0.12);
  --bp-relation-badge-border: rgba(5, 150, 105, 0.28);
  --bp-relation-badge-text: #047857;
}

.bp_relation_badge_origin::before,
.bp_relation_badge_intent::before {
  color: var(--bp-relation-badge-prefix);
  font-weight: 600;
  margin-right: 0.22rem;
}

.bp_relation_badge_origin::before {
  content: "origin";
}

.bp_relation_badge_intent::before {
  content: "intent";
}

.bp_relation_badge_origin_automatic {
  --bp-relation-badge-bg: rgba(124, 58, 237, 0.1);
  --bp-relation-badge-border: rgba(124, 58, 237, 0.26);
  --bp-relation-badge-text: #6d28d9;
  --bp-relation-badge-prefix: #7c3aed;
}

.bp_relation_badge_intent_auxiliary {
  --bp-relation-badge-bg: rgba(245, 158, 11, 0.14);
  --bp-relation-badge-border: rgba(245, 158, 11, 0.32);
  --bp-relation-badge-text: #92400e;
  --bp-relation-badge-prefix: #b45309;
}

.bp_relation_badge_intent_technical {
  --bp-relation-badge-bg: rgba(79, 70, 229, 0.1);
  --bp-relation-badge-border: rgba(79, 70, 229, 0.26);
  --bp-relation-badge-text: #4338ca;
  --bp-relation-badge-prefix: #4f46e5;
}

.bp_relation_preview {
  grid-row: -2;
  display: flex;
  flex-direction: column;
  min-width: 0;
  min-height: 0;
}

.bp_relation_preview_heading {
  display: flex;
  align-items: baseline;
  flex-wrap: wrap;
  gap: 0.15rem 0.5rem;
  padding: 0.75rem 1rem 0;
}

.bp_relation_preview_status {
  display: inline-flex;
}

.bp_relation_preview_badges {
  display: inline-flex;
  flex-wrap: wrap;
  gap: 0.25rem;
}

.bp_relation_preview_badges:empty {
  display: none;
}

.bp_relation_preview_title {
  color: var(--bp-color-text-strong);
  font-size: 0.82rem;
  font-weight: 700;
}

.bp_relation_preview_label {
  color: var(--bp-color-text-faint);
  font-family: var(--bp-font-mono, ui-monospace, SFMono-Regular, Menlo, Consolas, monospace);
  font-size: 0.72rem;
  text-decoration: none;
}

.bp_relation_preview_label[href]:hover {
  color: var(--bp-color-link);
  text-decoration: underline;
}

.bp_relation_preview_label[hidden] {
  display: none;
}

.bp_relation_preview_body {
  min-height: 0;
  overflow: auto;
  padding: 0.4rem 1rem 0.9rem;
  font-size: 0.9rem;
  line-height: 1.5;
}

.bp_relation_preview_body > :first-child,
.bp_relation_preview_body > :first-child > :first-child {
  margin-top: 0;
}

.bp_relation_preview_body > :last-child,
.bp_relation_preview_body > :last-child > :last-child {
  margin-bottom: 0;
}

@media (max-width: 640px) {
  .bp_relation_panel .bp_preview_panel_body {
    grid-template-columns: minmax(0, 1fr);
    grid-template-rows: auto auto minmax(0, 1fr);
  }

  .bp_relation_list {
    grid-row: -3;
    max-height: 9rem;
    border-right: 0;
    border-bottom: 1px solid var(--bp-color-border-soft);
  }

  .bp_relation_preview {
    grid-row: -2;
  }
}

/* The page runtime builds the source provenance panel and places it beside its chip. */
.bp_preview_panel.bp_source_ref_panel {
  position: fixed;
  z-index: 36;
  width: min(32rem, calc(100vw - 1.5rem));
  max-height: min(24rem, 70vh);
}

/* The spans sit directly in the panel body, with no card around them; several
   documents are separated by their names. */
.bp_source_ref_panel_list {
  list-style: none;
  display: grid;
  gap: 0.7rem;
  margin: 0;
  padding: 0;
}

.bp_source_ref_panel_item {
  display: grid;
  gap: 0.25rem;
  color: var(--bp-color-text-muted);
  font-size: 0.85rem;
  line-height: 1.4;
}

.bp_source_ref_panel_document {
  color: var(--bp-color-text-strong);
  font-weight: 700;
}

.bp_source_ref_panel_spans {
  display: grid;
  gap: 0.22rem;
  margin: 0;
  padding-left: 1rem;
}

.bp_source_ref_panel_span {
  overflow-wrap: anywhere;
}

.bp_source_ref_panel_span_empty {
  color: var(--bp-color-text-faint);
}

.bp_status_mark {
  font-size: 0.78rem;
  font-weight: 600;
}

.bp_external_badge {
  font-size: 0.74rem;
  font-weight: 600;
  color: var(--bp-color-text-muted);
  border: 1px solid var(--bp-color-border-panel);
  border-radius: var(--bp-radius-pill);
  padding: 0.12rem 0.45rem;
  background: linear-gradient(180deg, var(--bp-color-surface), var(--bp-color-surface-muted));
}

.bp_external_badge_kind {
  text-transform: capitalize;
}

.bp_external_status_badge {
  display: inline-flex;
  align-items: center;
  gap: 0.35rem;
  border-radius: 999px;
  border: 1px solid currentColor;
  padding: 0.14rem 0.48rem;
  font-size: 0.75rem;
  font-weight: 700;
  line-height: 1.2;
  white-space: nowrap;
}

.bp_external_status_badge_summary {
  padding-right: 0.58rem;
}

.bp_external_status_badge_text {
  display: inline-block;
}

.bp_external_decl_ok {
  color: var(--bp-color-status-success-text);
}

.bp_external_decl_sorry {
  color: var(--bp-color-status-warning-text);
}

.bp_external_decl_missing {
  color: var(--bp-color-status-error-text);
}

.bp_external_decl_error {
  color: #7c3aed;
}

.bp_external_status_badge.bp_external_decl_ok,
.bp_external_status_badge.bp_external_status_ok {
  background: rgba(22, 101, 52, 0.08);
  border-color: rgba(22, 101, 52, 0.18);
}

.bp_external_status_badge.bp_external_decl_sorry,
.bp_external_status_badge.bp_external_status_sorry {
  background: rgba(161, 98, 7, 0.09);
  border-color: rgba(161, 98, 7, 0.2);
}

.bp_external_status_badge.bp_external_decl_missing,
.bp_external_status_badge.bp_external_status_missing {
  background: rgba(185, 28, 28, 0.08);
  border-color: rgba(185, 28, 28, 0.18);
}

.bp_external_status_badge.bp_external_decl_error,
.bp_external_status_badge.bp_external_status_error {
  background: rgba(124, 58, 237, 0.08);
  border-color: rgba(124, 58, 237, 0.18);
}

.bp_external_decl_meta {
  margin-top: 0.18rem;
  color: #475569;
  font-size: 0.75rem;
  line-height: 1.45;
}

.bp_external_decl_rendered_meta {
  display: flex;
  align-items: center;
  gap: 0.3rem 0.7rem;
  flex-wrap: wrap;
}

.bp_external_decl_footer_status {
  padding: 0.1rem 0.42rem;
  font-size: 0.7rem;
  font-weight: 700;
}

.bp_external_decl_list {
  list-style: none;
  margin: 0.45rem 0 0;
  padding-left: 0;
}

.bp_external_decl_item {
  margin: 0;
  padding: 0;
}

.bp_external_decl_item_rendered {
  padding: 0 0 0.1rem;
}

/* Declarations in one panel are separated by a faint rule, so where one ends and the
   next begins does not rest on spacing alone. */
.bp_external_decl_list > .bp_external_decl_item + .bp_external_decl_item {
  margin-top: 0.5rem;
  padding-top: 0.3rem;
  border-top: 1px solid var(--bp-color-border-soft);
}

.bp_external_decl_head {
  display: flex;
  align-items: baseline;
  gap: 0.3rem 0.7rem;
  flex-wrap: wrap;
  min-width: 0;
  line-height: 1.5;
}

.bp_external_decl_head .bp_inline_preview_ref,
.bp_external_decl_head a,
.bp_external_decl_head code {
  max-width: 100%;
  white-space: normal;
  overflow-wrap: anywhere;
  word-break: break-word;
}

.bp_external_decl_head_meta {
  color: #64748b;
  font-size: 0.76rem;
}

.bp_external_decl_rendered_source {
  margin-left: auto;
}

.bp_external_decl_details {
  margin-top: 0.12rem;
}

.bp_external_decl_details summary {
  cursor: pointer;
  font-size: 0.72rem;
  color: var(--bp-color-text-muted);
}

.bp_external_decl_preview {
  margin-top: 0.2rem;
  border-left: 2px solid var(--bp-color-border-soft);
  padding-left: 0.45rem;
}

.bp_external_decl_preview summary {
  cursor: pointer;
  font-size: 0.72rem;
  color: var(--bp-color-text-strong);
}

.bp_external_decl_preview pre {
  margin: 0.2rem 0 0;
  max-height: 8.5rem;
  overflow: auto;
  white-space: pre-wrap;
  font-size: 0.7rem;
  line-height: 1.35;
}

.bp_external_decl_stmt {
  margin: 0.32rem 0 0;
  padding: 0.1rem 0 0.1rem 0.7rem;
  border: 0;
  border-left: 0.18rem solid var(--bp-color-border-strong);
  border-radius: 0;
  background: transparent;
  white-space: pre-wrap;
  font-size: 0.8rem;
  line-height: 1.5;
  color: var(--bp-color-text-strong);
}

.bp_external_decl_stmt.bp_code_hover_none {
  color: var(--bp-color-text-faint);
}

.bp_external_decl_rendered {
  margin: 0.35rem 0 0;
  border: 0;
  border-radius: 0;
  background: transparent;
  box-shadow: none;
  padding: 0;
  overflow-x: visible;
}

/* A library declaration is a row wherever it shows (code panels, previews, hovers,
   the summary), never a card: one look, so the same declaration reads the same. */
.bp_external_decl_rendered .declaration {
  box-sizing: border-box;
  width: 100%;
  min-width: 0;
  margin: 0;
  padding: 0;
  border: 0;
  border-radius: 0;
  background: transparent;
  box-shadow: none;
}

/* A declaration's first line is its code. Where it comes from, and its status when the
   panel calls for it, follow at the end of that line, wrapping under it when space runs out. */
.bp_external_decl_line {
  display: grid;
  grid-template-columns: minmax(0, 1fr) auto;
  align-items: baseline;
  column-gap: 1rem;
  min-width: 0;
}

.bp_external_decl_line > .bp_external_decl_signature_wrap {
  min-width: 0;
}

.bp_external_decl_end {
  display: inline-flex;
  align-items: baseline;
  gap: 0.6rem;
  padding-right: 0.35rem;
  white-space: nowrap;
  color: var(--bp-color-text-muted);
  font-size: 0.72rem;
  line-height: 1.35;
}

.bp_external_decl_end .bp_external_status_badge {
  padding: 0;
  border: 0;
  background: none;
  box-shadow: none;
  font-size: inherit;
  font-weight: 700;
}

/* A row shows its mark, as the Lean code popup does, with its meaning as a tooltip.
   A complete row needs none: the ✓ in the panel header says so. */
.bp_external_decl_end .bp_external_status_badge.bp_external_decl_ok {
  display: none;
}

.bp_code_origin {
  color: inherit;
  text-decoration: none;
}

a.bp_code_origin {
  border-bottom: 1px dotted var(--bp-color-text-faint);
}

a.bp_code_origin::after {
  content: " ↗";
}

a.bp_code_origin:hover {
  color: var(--bp-color-text-strong);
  border-bottom-style: solid;
}

.bp_external_decl_rendered .bp_external_decl_signature {
  margin: 0;
  padding: 0;
  max-width: 100%;
  overflow-x: auto;
  background: transparent;
  border: 0;
  font-size: 0.85rem;
  line-height: 1.45;
  white-space: pre-wrap;
  overflow-wrap: anywhere;
}

.bp_external_decl_rendered .bp_external_decl_signature.hl.lean,
.bp_external_decl_rendered .name-and-type.hl.lean {
  white-space: pre-wrap;
}

/* A signature that wraps continues indented, so its type is not read as a new line. */
.bp_external_decl_rendered .bp_external_decl_signature.hl.lean {
  margin: 0;
  padding-left: 4ch;
  text-indent: -4ch;
}

/* The declaration's namespace is muted, so its own name stands out. */
.bp_external_decl_rendered .bp_decl_namespace {
  color: var(--bp-color-text-muted);
}

.bp_external_decl_rendered .bp_external_decl_signature .token,
.bp_external_decl_rendered .name-and-type .token {
  overflow-wrap: anywhere;
  word-break: break-word;
}

.bp_external_decl_rendered .bp_external_decl_body:empty {
  display: none;
}

/* The body (docstring, then member sections) hangs from the signature behind a thin
   rule, so it reads as that declaration's, not as page prose. */
/* The body's rule lines up under the signature's first character. */
.bp_external_decl_rendered .bp_external_decl_body:not(:empty) {
  margin: 0.1rem 0 0.1rem 0.35rem;
  padding: 0.15rem 0 0.1rem 0.8rem;
  border-left: 2px solid var(--bp-color-border-soft);
}

.bp_external_decl_rendered .bp_external_decl_body > :first-child {
  margin-top: 0;
}

.bp_external_decl_rendered .bp_external_decl_body > :last-child {
  margin-bottom: 0;
}

.bp_external_decl_rendered .bp_external_decl_section {
  margin-top: 0.6rem;
}

.bp_external_decl_rendered .bp_external_decl_body > .bp_external_decl_section:first-child {
  margin-top: 0;
}

.bp_external_decl_rendered .bp_external_decl_section_label {
  margin: 0 0 0.2rem;
  color: var(--bp-color-text-muted);
  font-size: 0.7rem;
  font-weight: 600;
  letter-spacing: 0.06em;
  text-transform: uppercase;
}

.bp_external_decl_rendered pre {
  overflow-x: auto;
}

/* A member is one line: its name and type, then its doc beside them when it fits. */
.bp_external_decl_rendered .constructor + .constructor,
.bp_external_decl_rendered .subdocs + .subdocs {
  margin-top: 0.15rem;
}

/* A doc that does not fit beside its member wraps under it, indented, so it stays
   with its member rather than reading as the next one. */
.bp_external_decl_rendered .constructor,
.bp_external_decl_rendered .subdocs {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  column-gap: 1rem;
  padding: 0 0 0 1.25rem;
  border: 0;
}

.bp_external_decl_rendered .constructor > .name-and-type,
.bp_external_decl_rendered .subdocs > .name-and-type {
  margin-left: -1.25rem;
}

/* The member's own name, its first token, stands out from its type. */
.bp_external_decl_rendered .name-and-type > .const.token:first-child,
.bp_external_decl_rendered .name-and-type > .inter-text:first-child + .const.token {
  font-weight: 700;
}

.bp_external_decl_rendered .constructor > .docs,
.bp_external_decl_rendered .subdocs > .docs {
  margin: 0;
}

/* Lean breaks member signatures for their full names; the list shows them short, so
   their spaces collapse and a long one wraps where it must. */
.bp_external_decl_rendered .constructor > .name-and-type.hl.lean,
.bp_external_decl_rendered .subdocs > .name-and-type.hl.lean {
  white-space: normal;
}

.bp_external_decl_rendered .constructor .docstring,
.bp_external_decl_rendered .subdocs .docstring {
  font-size: 0.88rem;
}

.bp_external_decl_rendered .constructor .docstring > p,
.bp_external_decl_rendered .subdocs .docstring > p {
  margin: 0;
}

.bp_external_decl_rendered .name-and-type {
  margin: 0;
  white-space: pre-wrap;
  overflow-wrap: anywhere;
  font-size: 0.82rem;
  line-height: 1.45;
}

.bp_external_decl_rendered .docs {
  margin: 0.28rem 0 0 0.35rem;
  color: var(--bp-color-text-muted);
}

.bp_external_decl_rendered .inheritance {
  margin-top: 0.25rem;
  color: #64748b;
  font-size: 0.82rem;
}

.bp_external_decl_rendered .inheritance ol {
  display: inline;
  margin: 0;
  padding: 0;
}

.bp_external_decl_rendered .inheritance li {
  display: inline;
  list-style: none;
}

.bp_external_decl_rendered .inheritance li + li::before {
  content: " > ";
}

.bp_external_decl_rendered .docstring {
  margin-top: 0;
  padding: 0;
  border: 0;
  background: transparent;
  color: var(--bp-color-text-subtle);
  font-family: var(--verso-text-font-family, inherit);
  font-size: 0.9em;
  line-height: 1.55;
  overflow: visible;
  max-height: none;
  max-width: none;
  width: auto;
}

/* A block that adopted this declaration's docstring shows it as its statement; the
   row's note says so instead of repeating it. Constructor docstrings stay. */
.bp_external_decl_docstring_adopted .bp_external_decl_body > div.docstring {
  display: none;
}

.bp_external_decl_adopted_note {
  margin: 0.3rem 0 0;
  color: var(--bp-color-text-muted);
  font-size: 0.82rem;
  font-style: italic;
}

.bp_external_decl_rendered div.docstring {
  white-space: normal;
}

.bp_external_decl_rendered div.docstring > :first-child {
  margin-top: 0;
}

.bp_external_decl_rendered div.docstring > :last-child {
  margin-bottom: 0;
}

.bp_external_decl_rendered details {
  margin-top: 0.55rem;
}

.bp_external_decl_rendered details > summary {
  cursor: pointer;
  font-weight: 600;
}

.bp_external_decl_rendered details > ul {
  margin: 0.4rem 0 0;
  padding-left: 1rem;
}

.bp_external_decl_rendered details > ul > li {
  margin: 0.18rem 0;
  overflow-wrap: anywhere;
}

.bp_external_decl_rendered_source .bp_code_link {
  font-size: 0.76rem;
  white-space: nowrap;
}

@media (max-width: 700px) {
  .bp_code_block summary {
    align-items: flex-start;
    flex-wrap: wrap;
  }

  .bp_code_summary_text {
    white-space: normal;
  }

  .bp_code_summary_indicator {
    margin-left: 0;
  }

  .bp_external_decl_head_meta,
  .bp_external_decl_rendered_source {
    width: 100%;
    margin-left: 0;
  }

  .bp_external_decl_list > .bp_external_decl_item + .bp_external_decl_item {
    margin-top: 0.4rem;
  }
}

.bp_content {
  margin-top: 0.3rem;
}

.bp_content > :first-child {
  margin-top: 0;
}

.bp_content > :last-child {
  margin-bottom: 0;
}

.bp-proof-tail-hidden {
  display: none;
}

.bp-proof-gap-hidden {
  display: none;
}

.bp-proof-by-toggle {
  cursor: pointer;
  text-decoration: underline dotted;
  text-decoration-thickness: 1px;
}

.bp-proof-by-toggle::after {
  content: " ...";
  color: var(--bp-color-text-faint);
}

.bp-proof-by-toggle.bp-proof-open::after {
  content: "";
}

details.bp_kind_proof_wrapper > summary.bp_heading {
  cursor: pointer;
}

details.bp_kind_proof_wrapper > summary.bp_heading::marker {
  color: var(--bp-color-text-faint);
}

.bp_wrapper.bp_style_plain .bp_heading,
div.theorem-style-plain div[class$="_thmheading"] {
  font-style: normal;
  font-weight: bold;
}

.bp_wrapper.bp_style_plain .bp_content,
div.theorem-style-plain div[class$="_thmcontent"] {
  font-style: italic;
  font-weight: normal;
}

/* Code is set upright inside an italic statement: a slanted monospace name reads
   as a different identifier. */
.bp_wrapper.bp_style_plain .bp_content code,
div.theorem-style-plain div[class$="_thmcontent"] code {
  font-style: normal;
}

.bp_wrapper.bp_style_definition .bp_heading,
div.theorem-style-definition div[class$="_thmheading"] {
  font-style: normal;
  font-weight: bold;
}

.bp_wrapper:target {
  animation: bp-target-pulse 1.6s ease-out;
  box-shadow: 0 0 0 0.18rem var(--bp-color-target-ring);
  border-radius: 0.35rem;
}

@keyframes bp-target-pulse {
  0% {
    background-color: var(--bp-color-target-surface);
    box-shadow: 0 0 0 0.28rem var(--bp-color-target-ring-strong);
  }
  100% {
    background-color: transparent;
    box-shadow: 0 0 0 0.18rem var(--bp-color-target-ring);
  }
}
"##

def codeAssetBundle : Informal.Commands.BlueprintAssetBundle :=
  Informal.Commands.blueprintCssAssetBundle [css, Verso.Genre.Manual.docstringStyle]

def blockAssetBundle : Informal.Commands.BlueprintAssetBundle :=
  Informal.Commands.previewPanelAssetBundle
    (cssExtras := [css, Verso.Genre.Manual.docstringStyle])
    (jsAfter := [Informal.PageBehavior.jsInteractive])

def codeCssAssets : List String :=
  codeAssetBundle.css

def blockCssAssets : List String :=
  blockAssetBundle.css

def blockJsAssets : List String :=
  blockAssetBundle.js

end Informal.Block.Assets
