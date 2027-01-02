- [ui] Add a built-in desktop table-of-contents collapse toggle
  (`html.bp-toc-collapsed`, persisted in `localStorage`) across all Blueprint
  site pages while keeping Verso's mobile TOC drawer unchanged.
- [ui] Add statement card copy-link controls (`.bp_anchor_link`, immune to
  `<base href>` on multi-page routes) and short `#<label>` fragment alias
  resolution via `data-bp-owner` in `Informal.PageBehavior`.
- [ui] Link declaration names directly to source (`.bp_code_panel_decl_link`)
  in folded code-panel summaries while keeping the status chip as the popup
  trigger. Thanks to the Beneficial AI Foundation (BAIF) team for their
  feedback and real-world blueprint testing.
