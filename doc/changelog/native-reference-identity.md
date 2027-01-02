- [lean] External Lean directive parsing now returns written names. Elaboration
  resolves them before registration. Native adapter callers should replace
  `moduleName := owner` with `moduleName? := some owner` in `NativeSource.Request`.
  Pass `none` to infer an unrecorded owner from the checked declaration.
