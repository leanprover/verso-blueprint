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
  realizations: { realizations: [], links: [], views: [], prerequisites: [] },
};
// A populated realization record checks the closed string unions end to end.
const realizedRow: BlueprintManifestNode = {
  label: "thm", primaryKey: "thm--statement", bodyless: null, assessment: null,
  realizations: {
    realizations: [{
      slug: "verso.statement", language: "verso", project: "P", role: "statement",
      declarations: [], documents: [], status: "unassessed", localComplete: false,
      requirements: [], reasons: [], checkedThrough: ["readerCorrespondence"],
    }],
    links: [{
      name: "readerCorrespondence", kind: "correspondence",
      source: [{ node: "thm", slug: "verso.statement", role: "target" }],
      target: [{ node: "thm", slug: "lean.statement", role: "context" }],
      status: "complete", localComplete: true, hasCorrespondenceContract: true, correspondenceComplete: true,
      reviewOutOfDate: false, reviewers: [], claims: [], requirements: [], reasons: [],
    }],
    views: [{ language: "verso", realizations: ["verso.statement"], status: "linked", role: "",
      through: ["readerCorrespondence"] }],
    prerequisites: [],
  },
};
const realizedLink = realizedRow.realizations.links[0];
if (realizedLink) {
  // @ts-expect-error Endpoint roles are `target` or `context`.
  const invalidRole: "source" = realizedLink.source[0]!.role;
  // @ts-expect-error Link status is the registry's closed result vocabulary.
  const invalidStatus: "done" = realizedLink.status;
  void [invalidRole, invalidStatus];
}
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
void [visual, row, realizedRow, manifestFile, fullRowAssessment];
