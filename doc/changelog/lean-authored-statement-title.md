- [lean] Add optional `(title := "...")` on statement directives and
  `@[blueprint]` attributes, stored as `authoredTitle` on `NodeMetadata` and
  projected into `BlockMetadata`, `BlockHeading`, HTML/TeX headings, and
  `vbp query` without changing `title` or invalidating existing reviews
  (rebuild generated sites for manifest schema 48). Thanks to the Beneficial
  AI Foundation (BAIF) team for their feedback and real-world blueprint
  testing.
