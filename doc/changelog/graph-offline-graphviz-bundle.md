- [graph] Bundle `d3-selection` and `d3-graphviz` locally as
  `-verso-data/Commands/blueprint-graphviz-bundle.mjs` (with generated
  third-party notices in `blueprint-graphviz-bundle.LICENSES.txt`) using a
  module-local `d3` binding, rendering dependency graphs offline with zero
  CDN requests and dropping `cdn.jsdelivr.net` from the default site CSP (#720).
