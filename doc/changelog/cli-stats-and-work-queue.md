- [cli] Unify `vbp query work-queue` over all ready native (`finish-native`)
  and prose creation (`create-target`) actions with an `actions` array,
  `--action` filtering, and the shared case-normalized node filter (`--tag`,
  `--exclude-tag`, `--group`, `--owner`, `--kind`, `--completion`,
  `--native-state`) used by `vbp query labels`.
- [cli] Replace overlapping `actionableCount` / `readyProseCount` in
  `vbp query stats` with `ready: {nodes, finishNative, createTarget}` and map
  `byTag`, `byOwner`, and `byKind` to uniform
  `{total, complete, incomplete, unassessed, uncaptured, ready}` progress
  records derived from one shared rollup (`Informal.Progress.computeRollup`).
