# Staged Changelog Fragments (`doc/changelog/`)

To avoid merge conflicts across parallel pull requests, unreleased changelog
entries are staged as individual Markdown files in this directory rather than
editing [`../../CHANGES.md`](../../CHANGES.md) directly.

## Adding an Entry

For user-visible changes (new directives, CLI commands or flags, manifest/query
contracts, UI features, or breaking changes), add a new file named
`<area>-<short-slug>.md` (for example `cli-canonical-href.md`) containing one
or more bullets in the standard format:

```markdown
- [cli] Expose canonical `href` across `vbp query` list selectors (#719).
```

Wrap long bullets with two-space continuation indentation. Recommended area
tags: `lean`, `realizations`, `cli`, `build`, `ui`, `infoview`, `graph`,
`rosetta`, `vir`, `perf`, `docs`.

`python3 scripts/check_docs.py` and
`python3 -m scripts.blueprint_harness assemble-changelog --check` validate all
staged fragments.

## Assembling a Release

When cutting a release, join all staged fragments into `CHANGES.md` and remove
the consumed fragment files in one commit:

```bash
python3 -m scripts.blueprint_harness assemble-changelog v4.37.1 --dry-run
python3 -m scripts.blueprint_harness assemble-changelog v4.37.1
```
