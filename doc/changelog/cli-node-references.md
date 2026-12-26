- [cli] Use the ordinary node title and destination across queries, search and
  graph navigation, including when only the proof has a preview (#730).
- [lean] Use `PreviewManifest.Index.resolveNode?` to read the ordinary node
  and its primary resource together. `nodeMetadata?` now includes reference
  overrides and replaces the separate `canonicalHref?` lookup (#730).
- [ui] Keep link names consistent across cards and open work, identify stale
  reviewers, and support keyboard navigation to links without claims (#730).
