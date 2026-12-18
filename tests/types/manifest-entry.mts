import { getGraphData } from "../../src/VersoBlueprint/blueprint-graph-core.mjs";
import type {
  BlueprintGraphNodeVisual,
  BlueprintManifestFile,
  BlueprintManifestNode,
  BlueprintNodeAssessment,
  BlueprintValidationStanding,
} from "../../src/VersoBlueprint/blueprint-api-types.mjs";

declare const entry: import("../../src/VersoBlueprint/blueprint-api-types.mjs").BlueprintManifestEntry | null;
if (entry) {
  // @ts-expect-error The semantic assessment belongs to the manifest node row.
  void entry.assessment;
}
if (entry?.codeOnlyPreview) {
  const composed: boolean = entry.codeOnlyPreview;
  const keys: string[] = entry.leanCodePreviewKeys;

  // @ts-expect-error The composition flag is not a string or an untyped value.
  const invalidFlag: string = entry.codeOnlyPreview;
  // @ts-expect-error Lean preview keys are strings, not numbers.
  const invalidKeys: number[] = entry.leanCodePreviewKeys;
}

if (entry) {
  // The typed body is always present, as a locator or null.
  const body: { chunkName: string, revision: string, recordKey: string } | null = entry.typedBody;
  if (body) body.recordKey.toUpperCase();
  // @ts-expect-error The typed body may be null.
  const required: { recordKey: string } = entry.typedBody;
  void required;
}

if (entry) {
  // @ts-expect-error Locators belong to snippet rows only.
  void entry.declSnippet;
  for (const row of entry.declPopupItems) {
    switch (row.kind) {
      case "snippet": {
        const { locator, badge, origin } = row.fields;
        const key: string = locator.recordKey;
        // @ts-expect-error Chunk names are strings.
        const badName: number = locator.chunkName;
        if (badge.kind === "some") badge.value.symbol.toUpperCase();
        if (origin.kind === "some") {
          const link = origin.value["href?"];
          if (link.kind === "some") link.value.toUpperCase();
        }
        void [key, badName];
        break;
      }
      case "missing":
        row.value.toUpperCase();
        // @ts-expect-error Missing declarations have no chunk.
        void row.fields.locator;
        break;
      case "renderError":
        row.fields.message.toUpperCase();
        if (row.fields.sourceHref.kind === "some") row.fields.sourceHref.value.toUpperCase();
        break;
      default: {
        const unreachable: never = row;
        void unreachable;
      }
    }
  }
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
  label: "code-only", primaryKey: "code-only--statement", bodyless: null, assessment: null, completion: null,
  realizations: { realizations: [], links: [], views: [], proofTargets: [], prerequisites: [] },
};
const proseKey = { node: "thm", origin: "P", format: "verso", role: "statement" };
const leanKey = { ...proseKey, format: "lean" };
// A populated realization record checks the closed string unions end to end.
const realizedRow: BlueprintManifestNode = {
  label: "thm", primaryKey: "thm--statement", bodyless: null, assessment: null, completion: null,
  realizations: {
    realizations: [{
      key: proseKey, system: null, planned: false,
      slug: "verso.statement", language: "verso", project: "P", role: "statement",
      declarations: [], documents: [], standing: "linked",
      requirements: [], reasons: [], checkedThrough: ["readerCorrespondence"],
    }],
    links: [{
      key: { authored: { project: "P", name: "readerCorrespondence" } },
      coverageResult: null, correspondenceResult: "complete",
      name: "readerCorrespondence", kind: "correspondence",
      source: [{ key: proseKey, system: null, node: "thm", slug: "verso.statement", role: "target" }],
      target: [{ key: leanKey, system: "lean", node: "thm", slug: "lean.statement", role: "context" }],
      standing: "complete", hasCorrespondenceContract: true, reviewers: [], requirements: [], reasons: [],
      claims: [{ name: "alignment", interpretation: "The statements agree", assumptions: [],
        standing: "complete", reviewers: [], requirements: [] }],
    }],
    views: [{ language: "verso", realizations: ["verso.statement"], standing: "linked", role: "",
      through: ["readerCorrespondence"] }],
    proofTargets: [],
    prerequisites: [],
  },
};
const realizedLink = realizedRow.realizations.links[0];
if (realizedLink) {
  // @ts-expect-error Endpoint roles are `target` or `context`.
  const invalidRole: "source" = realizedLink.source[0]!.role;
  // @ts-expect-error Link standing is the registry's closed subject vocabulary.
  const invalidStanding: "pending" = realizedLink.standing;
  // @ts-expect-error Correspondence is a status enum rather than a result object.
  void realizedLink.correspondenceResult?.status;
  // @ts-expect-error The aggregate link status was replaced by standing.
  void realizedLink.status;
  void [invalidRole, invalidStanding];
}
const manifestFile: BlueprintManifestFile = {
  vbpInternalSchemaVersion: 40, completion: null,
  nodes: [row], previews: [], groups: [], realizationDocuments: [], sourceDocuments: [], texPrelude: "",
  frontier: {
    uses: [{
      source: proseKey, authoredSelector: { bare: { label: leanKey.node, demand: "complete" } },
      selectedTargets: [leanKey], edgePurpose: "citation", resolutionOutcome: { requirements: [], diagnostic: null },
      origin: "manual", intent: "regular", defaultVisible: true, ordinaryNative: false,
      citationChecks: [{
        target: leanKey, status: "pending",
        destination: { node: leanKey.node, origin: leanKey.origin, format: leanKey.format },
        outstanding: [{ ...leanKey, role: "proof" }],
      }],
    }],
    requirements: [{
      key: { subject: { realization: { key: leanKey } }, name: "coverage" },
      prerequisites: [], status: "pending", ordinaryNative: false,
    }],
    relations: [{ key: { policy: { obligation: { kind: "formalization", source: proseKey, target: { node: leanKey.node, origin: leanKey.origin, format: leanKey.format }, slot: "statement" } } }, kind: "formalization", source: [proseKey], target: [leanKey], standing: "complete" }],
    actions: [{ anchors: [proseKey], action: { createTarget: {
      target: { node: "test", origin: "LeanPort", format: "lean", role: "statement" },
    } } }],
    sourceDiagnostics: [{
      node: "",
      document: { context: { system: "rocq", project: "PackageA" }, path: "missing.v" },
      diagnostic: { code: "missing-document", subject: "missing.v", message: "missing", provenance: [] },
    }],
  },
};
const frontierRelStanding: BlueprintValidationStanding | undefined = manifestFile.frontier.relations[0]?.standing;
const frontierAction = manifestFile.frontier.actions[0]?.action;
if (frontierAction && "createTarget" in frontierAction) {
  const role: string = frontierAction.createTarget.target.role;
  // @ts-expect-error The exact target carries the destination identity.
  const invalidDestinationRole = frontierAction.createTarget.policyDestination.role;
  void [frontierRelStanding, role, invalidDestinationRole];
}
const graph = getGraphData(document);
if (graph) {
  const schemaVersion: 12 = graph.schemaVersion;
  const legends: ("full" | "group")[] = graph.legends.map((legend) => legend.kind);
  const tooltip: string | null | undefined = graph.nodes[0]?.visual.tooltip;
  const stage: "statement" | "implementation" | "proof" | null | undefined = graph.nodes[0]?.actionableStage;
  void [schemaVersion, legends, tooltip, stage];
}
const rowAssessment: BlueprintNodeAssessment | null = row.assessment;
if (rowAssessment) {
  // @ts-expect-error Retired details payloads are omitted from manifest.nodes[].assessment too.
  const details: Record<string, unknown> | null = rowAssessment.details;
  // @ts-expect-error An assessment literal cannot carry retired `details`.
  const assignedLegacy: BlueprintNodeAssessment = { ...rowAssessment, details: null };
  void [details, assignedLegacy];
}
void [visual, row, realizedRow, manifestFile, rowAssessment];
