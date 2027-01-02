- [ui] Expose whitespace-separated `data-bp-tags` on tagged statement
  `.bp_wrapper` cards for semantic CSS selectors (`[data-bp-tags~="..."]`), and
  align `scroll-margin-top: 5rem` on `.bp_wrapper` and `.bp_external_decl_item`
  so direct anchor links clear the fixed page header (thanks to Beneficial AI
  Foundation for testing and feedback).

- [build] Reject duplicate internal `Multi.InternalId` collisions across parts,
  blocks, and inlines during `HtmlDocument` admission instead of emitting
  duplicate HTML anchors (thanks to Beneficial AI Foundation for testing and
  feedback).

- [docs] Document `v4.37` migration notes for downstream progress/dashboard
  scripts (querying `vbp query stats` / `labels` / `status` instead of scraping
  `externalDecls[].provedStatus`) and note that `<base href>` makes nested
  multi-page `-verso-docs.json` copies unnecessary on `v4.37` (thanks to
  Beneficial AI Foundation for real-world `v4.37` migration testing).
