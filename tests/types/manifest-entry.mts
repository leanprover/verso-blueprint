import { createPreview } from "verso-blueprint";
import { loadGraphs } from "verso-blueprint/graph";
import type {
  BlueprintAssessmentSummary,
  BlueprintGraphNodeVisual,
  BlueprintManifestFile,
  BlueprintManifestNode,
  BlueprintNodeAssessment,
} from "verso-blueprint/types";

// Consume the generated public declarations through the package export.
const preview = createPreview();
const entry = await preview.loadManifestEntry("code-only--statement", undefined);
if (entry) {
  // @ts-expect-error The semantic assessment belongs to the manifest node row.
  void entry.assessment;
}
if (entry?.codeOnlyPreview) {
  const composed: boolean = entry.codeOnlyPreview;
  const keys: string[] = entry.leanCodePreviewKeys;
  keys.map((key: string) => preview.loadHtmlCacheEntry(key, undefined));

  // @ts-expect-error The composition flag is not a string or an untyped value.
  const invalidFlag: string = entry.codeOnlyPreview;
  // @ts-expect-error Lean preview keys are strings, not numbers.
  const invalidKeys: number[] = entry.leanCodePreviewKeys;
}
if (entry?.externalDeclOccurrences) {
  for (const pair of entry.externalDeclOccurrences) {
    const declName: string = pair[0];
    const occ = pair[1];
    const occKind: "ok" | "missing" | "renderError" = occ.kind;
    const adopted: boolean = occ.adoptedDocstring;
    const badgeTitle: string = occ.badge.title;
    // @ts-expect-error Occurrence kind is a closed union matching Lean's OccurrenceKind.
    const invalidKind: "unknown" = occ.kind;
    void [declName, occKind, adopted, badgeTitle, invalidKind];
  }
}
const declCacheEntry = await preview.loadHtmlCacheEntry("Informal.LeanCodePreview.Nat.add_assoc", undefined);
if (declCacheEntry?.externalDeclView?.docstring) {
  const docFormat: "markdown" | "verso" = declCacheEntry.externalDeclView.docstring.format;
  // @ts-expect-error Docstring format is a closed union matching Lean's DocstringFormat.
  const invalidFormat: "html" = declCacheEntry.externalDeclView.docstring.format;
  void [docFormat, invalidFormat];
}


// Declaration evidence is typed independently of preview/loading status.
if (entry?.codeData) {
  for (const decl of entry.codeData.literateDeclarations.definedTheorems) {
    const status = decl.provedStatus;
    if (typeof status === "object") {
      const known = status.incomplete.knownSorry;
      const gaps = status.incomplete.unverified;
      gaps.forEach((gap) => {
        const axis: "statement" | "proof" | "unknown" = gap.location;
        const reason: "bodyUnavailable" | "declarationUnavailable" | "uncheckedExpression" = gap.reason;
        // @ts-expect-error Verification gaps are not observed source-reference counts.
        const refs: number = gap.refs;
        void [axis, reason, refs];
      });
      known.forEach((item) => {
        const origin: "direct" | "dependency" | "unknown" = item.origin;
        // @ts-expect-error Unknown origin cannot be treated as always direct.
        const direct: "direct" = item.origin;
        void [origin, direct];
      });
    }
  }
}

const visual: BlueprintGraphNodeVisual = {
  shape: "box", style: "filled", fillcolor: "#fff", color: "#000",
  penwidth: "1", fontcolor: "#000", peripheries: 1,
};
const row: BlueprintManifestNode = {
  label: "code-only", primaryKey: "code-only--statement", bodyless: null, assessment: null,
};
const manifestFile: BlueprintManifestFile = {
  nodes: [row], previews: [], groups: [], graphs: [], sourceDocuments: [],
};
for (const graph of await loadGraphs()) {
  const schemaVersion: 9 = graph.schemaVersion;
  const legends: ("full" | "group")[] = graph.legends.map((legend) => legend.kind);
  const tooltip: string | null | undefined = graph.nodes[0]?.visual.tooltip;
  const summary: BlueprintAssessmentSummary | null | undefined = graph.nodes[0]?.assessment;
  if (summary) {
    // @ts-expect-error Detailed assessment reports belong to manifest.nodes, not graph nodes.
    const graphDetails: Record<string, unknown> | null = summary.details;
    void graphDetails;
  }
  void [schemaVersion, legends, tooltip, summary];
}
const fullRowAssessment: BlueprintNodeAssessment | null = row.assessment;
if (fullRowAssessment) {
  const details: Record<string, unknown> | null = fullRowAssessment.details;
  // @ts-expect-error Full manifest assessments carry `details` and are rejected by the graph decoder.
  const invalidGraphSummary: BlueprintAssessmentSummary = fullRowAssessment;
  void [details, invalidGraphSummary];
}
void [visual, row, manifestFile, fullRowAssessment];
