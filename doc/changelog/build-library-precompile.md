- [build] Precompile whole libraries instead of single modules. Editing a function
  body no longer rebuilds every module that imports it: an edit to
  `Realizations/Capture.lean` re-elaborates 22 library modules instead of 91.
