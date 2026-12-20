/** Internal checks for generated data used by the browser runtime. */

/**
 * Source file/range for a Blueprint manifest entry.
 *
 * Lines and characters use LSP zero-based UTF-16 coordinates.
 *
 * @typedef {Object} BlueprintSourceLocation
 * @property {string} path Source file path.
 * @property {{ start: { line: number, character: number }, end: { line: number, character: number } }} range Source range.
 */

/**
 * Result of looking up a source location for a manifest entry.
 *
 * @typedef {Object} BlueprintSourceLocationResult
 * @property {boolean} ok Whether a concrete source location is available.
 * @property {BlueprintSourceLocation | null} location Source location on success.
 * @property {string} error Diagnostic message when unavailable.
 */

/**
 * External source markup attached to a Blueprint label.
 *
 * @typedef {Object} BlueprintExternalMarkup
 * @property {string} language Source language, for example `markdown`, `tex`, or `verso`.
 * @property {string} slot Logical source slot, for example `statement` or `proof`.
 * @property {string} raw Raw source text.
 * @property {unknown} [location] Optional source provenance supplied by the generator.
 */

/**
 * Original source document declared by a Blueprint site.
 *
 * @typedef {Object} BlueprintSourceDocument
 * @property {string} id Canonical source-document id.
 * @property {string} title Human-readable source title.
 * @property {"pdf" | "text" | string} kind Broad source-document kind.
 * @property {string | null} pdf Source PDF path, or `null` when the document is not PDF-backed.
 * @property {string | null} pageRoot Root for extracted source pages, or `null` when unavailable.
 * @property {string | null} imageRoot Root for extracted page images, or `null` when unavailable.
 * @property {string | null} textRoot Directory, relative to the project root, that text span paths are relative to, or `null` when the document has no text spans.
 * @property {string | null} textUrl Pinned URL of `textRoot`, or `null` when it is not in a GitHub checkout.
 */

/**
 * Text source span for an original source reference.
 *
 * @typedef {Object} BlueprintSourceTextRange
 * @property {string} path Source text path.
 * @property {number} startLine One-based inclusive start line.
 * @property {number} endLine One-based inclusive end line.
 * @property {number | null} startCharacter Start character, or `null` when the span covers whole lines.
 * @property {number | null} endCharacter End character, or `null` when the span covers whole lines.
 */

/**
 * Source PDF crop box in top-left page coordinates.
 *
 * @typedef {Object} BlueprintSourcePdfBox
 * @property {number} scale Coordinate scale used for the extracted page.
 * @property {number} pageWidth Scaled page width.
 * @property {number} pageHeight Scaled page height.
 * @property {number} xMin Left edge.
 * @property {number} yMin Top edge.
 * @property {number} xMax Right edge.
 * @property {number} yMax Bottom edge.
 */

/**
 * PDF/page-image source data for an original source span.
 *
 * @typedef {Object} BlueprintSourcePdfSpan
 * @property {string} path Source PDF page path.
 * @property {string | null} image Rendered page image path, or `null` when unavailable.
 * @property {BlueprintSourcePdfBox | null} box Crop box, or `null` when the span covers the page.
 */

/**
 * One original source span attached to a Blueprint node.
 *
 * @typedef {Object} BlueprintSourceSpan
 * @property {string | null} page Source-local page identifier, or `null` for a page-less span.
 * @property {string | null} anchor Stable source-native identifier, such as a TeX `\\label`, or `null` when unavailable.
 * @property {string | null} citation Human-readable source-native reference, such as `Lemma 2.1(1)`, or `null` when unavailable.
 * @property {BlueprintSourceTextRange | null} text Text location, or `null` when unavailable.
 * @property {BlueprintSourcePdfSpan | null} pdf PDF/page-image location, or `null` when unavailable.
 */

/**
 * Original source provenance attached to a manifest entry.
 *
 * @typedef {Object} BlueprintSourceRef
 * @property {string} document Source-document id.
 * @property {BlueprintSourceSpan[]} spans Source spans within the document.
 */

/**
 * Structured dependency reference between Blueprint nodes.
 *
 * @typedef {Object} BlueprintUseRef
 * @property {string} label Target Blueprint node label.
 * @property {string} origin Dependency origin, such as `manual` or `automatic`.
 * @property {string} intent Dependency intent, such as `regular`, `auxiliary`, or `technical`.
 */

/**
 * Related Blueprint node reference attached to a manifest entry.
 *
 * `previewKey` is `null` when the related node has no manifest/cache-backed
 * preview. Non-empty strings are exact preview keys.
 *
 * @typedef {Object} BlueprintRelatedEntry
 * @property {string} label Canonical Blueprint node label.
 * @property {string} title Resolved display title for the related node.
 * @property {string | null} href Link to the canonical generated node, when available.
 * @property {string | null} previewKey Manifest/cache-backed preview key for this related node, when available.
 * @property {BlueprintRelationDependency[]} dependencies Facet-bound dependency origin and intent connecting these nodes.
 */

/**
 * One facet-bound dependency fact in a related-node entry.
 * @typedef {Object} BlueprintRelationDependency
 * @property {"statement"|"proof"} facet Dependency facet.
 * @property {"manual"|"automatic"} origin Dependency authority.
 * @property {"regular"|"auxiliary"|"technical"} intent Dependency intent.
 */

/**
 * Shared group relation metadata from the manifest's top-level group catalog.
 * Group labels are unique, and each member label belongs to at most one group.
 *
 * @typedef {Object} BlueprintGroupRelation
 * @property {string} label Canonical group label.
 * @property {string} title Resolved display title for the group.
 * @property {boolean} declared Whether the group was explicitly declared.
 * @property {BlueprintRelatedEntry[]} entries Traversal-ordered statement members. Members advertising a preview key join to matching block or external-markup entries; members without a preview may have no manifest entry.
 */

/**
 * Checked-declaration absence/evidence status as of Blueprint generation.
 * Only "proved" certifies absence of reachable sorryAx. Empty incomplete
 * payloads are unverified; zero source counts do not establish completeness.
 * @typedef {"proved"|"missing"|"axiomLike"|{incomplete: {knownSorry: BlueprintSorryEvidence[], unverified: BlueprintVerificationGap[]}}} BlueprintProvedStatus
 */

/**
 * Observed admitted-hole evidence; unknown attribution is kept explicit.
 * @typedef {Object} BlueprintSorryEvidence
 * @property {"statement"|"proof"|"unknown"} location
 * @property {"direct"|"dependency"|"unknown"} origin
 * @property {number} [refs] Observed source-reference count, not an absence certificate.
 */

/**
 * A failure to inspect the full checked dependency closure, not an observed hole.
 * @typedef {Object} BlueprintVerificationGap
 * @property {"statement"|"proof"|"unknown"} location
 * @property {string} declaration
 * @property {"bodyUnavailable"|"declarationUnavailable"|"uncheckedExpression"} reason
 */

/**
 * A declaration's kind as readers name it: Lean's kernel kind, with structures,
 * classes and instances named as such.
 * @typedef {"definition" | "theorem" | "axiom" | "opaque" | "quotient" | "inductive" | "constructor" | "recursor" | "structure" | "class" | "instance"} BlueprintDeclarationKind
 */

/**
 * Declaration display snapshots retained even without a visible code panel.
 * These provider facts support inventory and rendering; the current admitted
 * node assessment and its requirements remain the validation authority.
 * @typedef {Object} BlueprintCodeData
 * @property {{definedDefs: Array<{name: string, kind: BlueprintDeclarationKind, provedStatus: BlueprintProvedStatus}>, definedTheorems: Array<{name: string, kind: BlueprintDeclarationKind, provedStatus: BlueprintProvedStatus}>}} literateDeclarations
 * @property {Array<{canonical: string, present: boolean, provedStatus: BlueprintProvedStatus | null, kind: string}>} externalDecls Registration-time source inventory; `kind` names the declaration as inline declarations do.
 * @property {Array<{0: string, 1: (BlueprintProvedStatus | null), length: number}>} externalChecks Per-declaration results from the current capture.
 */

/**
 * Manifest locator pointing one record to its revisioned VIR `json-safe-v1`
 * data chunk under `-verso-data/`.
 *
 * @typedef {Object} BlueprintChunkLocator
 * @property {string} chunkName Content-hashed chunk filename inside its store directory under `-verso-data/`.
 * @property {string} revision Content revision hash (FNV-1a 64-bit hex) of the encoded chunk JSON.
 * @property {string} recordKey Record key inside the chunk's `records` array.
 */

/**
 * VIR `json-safe-v1` encodes optional row fields with explicit tags.
 * @template T
 * @typedef {{kind: "none"} | {kind: "some", value: T}} BlueprintWireOption
 */

/**
 * Status at this occurrence of the declaration.
 * @typedef {{className: string, markSuffix: string, symbol: string, title: string}} BlueprintDeclHeaderBadge
 */

/**
 * The wire format preserves the Lean field name `href?`.
 * @typedef {{origin: string, text: string, "href?": BlueprintWireOption<string>}} BlueprintDeclHeaderOrigin
 */

/**
 * Ordered declaration preview row. Only a snippet row requires a chunk load.
 * @typedef {{kind: "snippet", fields: {locator: BlueprintChunkLocator, badge: BlueprintWireOption<BlueprintDeclHeaderBadge>, origin: BlueprintWireOption<BlueprintDeclHeaderOrigin>}} | {kind: "missing", value: string} | {kind: "renderError", fields: {written: string, message: string, sourceHref: BlueprintWireOption<string>}}} BlueprintDeclPopupItem
 */

/**
 * Semantic manifest entry emitted for a rendered Blueprint preview or a
 * source-backed external-markup node.
 *
 * @typedef {Object} BlueprintManifestEntry
 * @property {BlueprintCodeData|null} codeData Declaration status facts for this facet as of generation.
 * @property {BlueprintDeclPopupItem[]} declPopupItems Ordered external declaration rows. When non-empty, popups render only these rows and never fall back to the HTML cache. Other previews, including mixed inline and external groups, have no rows.
 * @property {BlueprintChunkLocator | null} typedBody Typed prose body in the `bodies` store, or null. It is present when the entry's prose renders faithfully in the browser, and popups then render only this body. Without it, popups use the entry's rendered fragment.
 * @property {string} key Canonical manifest key.
 * @property {"block" | "leanDecl" | "inlineLeanCode" | "citation" | "externalMarkup"} targetKind Target family for interpreting `key` and `label`.
 * @property {string} [label] Canonical Blueprint node label when available.
 * @property {string} authoredLabel Authored/display label without Lean pretty-name quoting.
 * @property {string} [facet] Rendered facet such as `statement` or `proof`.
 * @property {string} [href] Link to the canonical generated node.
 * @property {string | null} parent Parent group label, used by block and external-markup entries to join against the shared group catalog.
 * @property {string | null} parentTitle Resolved display title for the parent group; when `parent` is present, this agrees with the catalog title.
 * @property {BlueprintSourceLocationResult} sourceLocation Original source location lookup result for this entry.
 * @property {BlueprintExternalMarkup[]} [externalMarkup] Attached external source snippets.
 * @property {BlueprintSourceRef[]} [sources] Original source refs for this entry.
 * @property {BlueprintUseRef[]} statementUses Structured statement dependency refs.
 * @property {BlueprintUseRef[]} proofUses Structured proof dependency refs.
 * @property {boolean} foldProofBlock Whether the canonical proof shell is collapsed for proof entries.
 * @property {boolean} foldCodeBlock Whether the associated code panel is collapsed for this canonical traversal entry.
 * @property {boolean} codeOnlyPreview Whether ordered Lean panels supply the whole preview without a parent body.
 * @property {boolean} sourceBackedPreview Whether the preview body was rendered from external source markup rather than native Verso prose.
 * @property {boolean} defaultPreview Whether the generated output selected this entry for default label previews.
 * @property {string[]} leanCodePreviewKeys Associated Lean-code manifest/cache keys, in display order.
 * @property {BlueprintRelatedEntry[]} uses Related nodes used by this entry.
 * @property {BlueprintRelatedEntry[]} usedBy Related nodes that use this entry.
 */

/**
 * A document a realization selects.
 *
 * @typedef {Object} BlueprintRealizationDocument
 * @property {string} format Selected document format.
 * @property {string} name File name, without its directories.
 * @property {string} selection Opaque document selection identity.
 * @property {string|null} digest SHA-256 of the UTF-8 payload, or null for separately rendered content.
 */

/**
 * @typedef {"missing" | "stub" | "unfinished" | "unassessed" | "review-out-of-date" | "awaiting-review" | "waiting" | "linked" | "complete"} BlueprintValidationStanding
 */

/**
 * @typedef {{realization: BlueprintFrontierKey, role: "target"|"context"}} BlueprintEndpoint
 * @typedef {{code: string, message: string}} BlueprintIssue
 * @typedef {{check: {validator: string}} | {review: {criterion: string, reviewer: string}} | "proofTarget" | {proof: {witness: string}} | {proves: {witness: string}}} BlueprintContract
 */

/**
 * @typedef {Object} BlueprintRealization
 * @property {BlueprintFrontierKey} key
 * @property {string|null} system
 * @property {string} [externalFormat] Source format of an off-site endpoint.
 * @property {boolean} planned
 * @property {string} project
 * @property {string[]} declarations
 * @property {BlueprintRealizationDocument[]} documents
 * @property {BlueprintValidationStanding} standing
 * @property {BlueprintFrontierRequirementKey[]} required Ordered direct checks.
 * @property {BlueprintIssue[]} issues
 * @property {BlueprintFrontierTranslationKey[]} witnesses
 */

/**
 * A result recorded for a requirement: a native check or proof, or a review.
 *
 * @typedef {Object} BlueprintRequirementEvidence
 * @property {"check"|"proof"|"review"} kind What recorded it.
 * @property {"passed"|"failed"|"unavailable"|"notApplicable"} outcome What it found.
 * @property {string} reviewer Reviewer of a review; otherwise empty.
 * @property {boolean} current Whether it was recorded for the requirement's current content and contract.
 * @property {string} mismatch When not current, the registry's code for why, such as `stale-content`; otherwise empty.
 * @property {boolean} selected Whether it is the review the project selected for its requirement.
 * @property {string} note The reviewer's note on a review; otherwise empty.
 * @property {string[]} assumptions Axioms the checked declaration relies on, as Lean reports them; listed, not judged.
 */

/**
 * @typedef {Object} BlueprintRealizationRequirement
 * @property {BlueprintFrontierRequirementKey} key
 * @property {BlueprintContract} contract
 * @property {BlueprintFrontierRequirementKey[]} prerequisites
 * @property {BlueprintFrontierStatus} status
 * @property {BlueprintFrontierStatus} localStatus
 * @property {BlueprintFrontierRequirementKey[]} blockedBy Current causes, including retired checks.
 * @property {BlueprintIssue[]} issues
 * @property {BlueprintRequirementEvidence[]} evidence
 * @property {string[]} [openCodes] Present when this check counts as unfinished work.
 * @property {boolean} ordinaryNative
 */

/**
 * @typedef {Object} BlueprintRealizationClaim
 * @property {string} name
 * @property {string} interpretation
 * @property {string[]} assumptions
 * @property {BlueprintValidationStanding} standing
 * @property {BlueprintFrontierRequirementKey[]} required
 */

/**
 * @typedef {Object} BlueprintRealizationLink
 * @property {{authored: {project: string, name: string, kind: "correspondence"|"proves"|"formalization"|"informalization", source: BlueprintEndpoint[], target: BlueprintEndpoint[], delivery: {target: BlueprintFrontierBase, slot: BlueprintObligation["slot"]} | null}} | {policy: {obligation: BlueprintObligation, roles: string[]}}} spec
 * @property {BlueprintValidationStanding} standing
 * @property {BlueprintFrontierRequirementKey[]} required
 * @property {BlueprintRealizationClaim[]} claims
 * @property {BlueprintIssue[]} issues
 * @property {BlueprintRelationJudgment|null} coverageResult
 * @property {BlueprintRelationJudgment|null} correspondenceResult
 * @property {BlueprintOpenResult} [openTranslation] Unfinished whole-translation request.
 */

/**
 * @typedef {{codes: string[], blockedBy: BlueprintFrontierRequirementKey[]}} BlueprintOpenReasons
 * @typedef {BlueprintOpenReasons & {status: BlueprintFrontierStatus}} BlueprintOpenResult
 */

/**
 * @typedef {Object} BlueprintRelationJudgment
 * @property {BlueprintFrontierStatus} status
 * @property {BlueprintOpenReasons} [openReasons] Present precisely for a selected unfinished request.
 */

/**
 * Rendered-fragment cache entry.
 *
 * @typedef {Object} BlueprintHtmlCacheEntry
 * @property {string} key Canonical cache key.
 * @property {string} [html] Rendered HTML fragment. Typed prose and code-only groups have a record only for `codeOverrides`.
 * @property {string[][]} [codeOverrides] Two-item `[codeKey, html]` pairs for panels that differ from their canonical fragments.
 */

/**
 * Graph warning flags attached to a finalized node.
 *
 * @typedef {Object} BlueprintGraphWarningFlags
 * @property {boolean} unknownRef The node refers to a label missing from traversal.
 */

/**
 * Native role standings in the manifest node catalog (`manifest.nodes[].assessment`).
 * A null assessment indicates uncaptured status. A null role indicates no
 * ordinary native realization for that role.
 *
 * @typedef {Object} BlueprintNodeAssessment
 * @property {BlueprintValidationStanding | null} statement Aggregate ordinary statement standing.
 * @property {BlueprintValidationStanding | null} implementation Aggregate ordinary implementation standing.
 * @property {BlueprintValidationStanding | null} proof Aggregate ordinary proof standing.
 * @property {boolean} axiomLike Whether an accepted native check reports an axiom-like declaration.
 */

/**
 * Display data retained for an occurrence without a rendered preview resource.
 *
 * @typedef {Object} BlueprintNodeOccurrenceMetadata
 * @property {string} label Canonical Blueprint node label.
 * @property {string} authoredLabel Authored display label.
 * @property {string} title Display title.
 * @property {string | null} kind Blueprint declaration kind.
 * @property {string | null} href Link to the canonical occurrence.
 * @property {string | null} parent Parent group label.
 * @property {string | null} parentTitle Parent group title.
 * @property {string | null} owner Assigned owner identifier.
 * @property {string | null} ownerDisplayName Assigned owner's display name.
 * @property {string | null} ownerUrl Assigned owner's link.
 * @property {string | null} ownerImageUrl Assigned owner's image URL.
 * @property {string[]} tags Authored topic tags.
 * @property {string | null} effort Authored effort estimate.
 * @property {string | null} priority Authored triage priority.
 * @property {string | null} prUrl Associated pull request.
 * @property {string | null} issueUrl Associated tracking issue.
 * @property {BlueprintUseRef[]} statementUses Direct statement dependencies.
 * @property {BlueprintUseRef[]} proofUses Direct proof dependencies.
 * @property {BlueprintRelatedEntry[]} uses Related dependencies.
 * @property {BlueprintRelatedEntry[]} usedBy Related dependents.
 */

/**
 * @typedef {Object} BlueprintCompletionCounts
 * @property {number} satisfied Requested results currently complete.
 * @property {number} total Selected results. Zero means unassessed.
 */

/**
 * @typedef {Object} BlueprintProgress
 * @property {BlueprintCompletionCounts} blueprint Distinct requests across the entire blueprint.
 * @property {BlueprintCompletionCounts} nodes Completed and assessed nodes.
 * @property {number} unassessedNodes Registered nodes with no requests.
 */

/**
 * Semantic node row in the manifest's top-level `nodes` array. Each row
 * has either a primary resource or bodyless occurrence metadata.
 *
 * @typedef {Object} BlueprintManifestNode
 * @property {string} label Canonical label, listed once per included node.
 * @property {string | null} primaryKey Manifest resource supplying the node's display metadata.
 * @property {BlueprintNodeOccurrenceMetadata | null} bodyless Display metadata when no primary resource exists.
 * @property {BlueprintCompletionCounts | null} completion Requested work at this label.
 * @property {BlueprintNodeAssessment | null} assessment Captured assessment, independent of graph and preview occurrences.
 */

/**
 * @typedef {{node: string, origin: string, format: string}} BlueprintFrontierBase
 */

/**
 * @typedef {{node: string, origin: string, format: string, role: string}} BlueprintFrontierKey
 */

/**
 * @typedef {{kind: "formalization" | "informalization", source: BlueprintFrontierKey, target: BlueprintFrontierBase, slot: "proof" | "proofCoverage" | "statement"}} BlueprintObligation
 * @typedef {{authored: {project: string, name: string}} | {policy: {obligation: BlueprintObligation}}} BlueprintFrontierTranslationKey
 */

/**
 * @typedef {{context: {system: string | null, project: string}, native: string}} BlueprintFrontierObjectKey
 */

/**
 * @typedef {{realization: {key: BlueprintFrontierKey}} | {declaration: {key: BlueprintFrontierKey, object: BlueprintFrontierObjectKey}} | {translation: {key: BlueprintFrontierTranslationKey}} | {claim: {key: {translation: BlueprintFrontierTranslationKey, name: string}}}} BlueprintFrontierSubject
 */

/**
 * @typedef {Array.<string | {num: string}>} BlueprintReviewName
 */

/**
 * @typedef {{subject: BlueprintFrontierSubject, name: string} | {policyReview: {owner: BlueprintFrontierTranslationKey, criterion: BlueprintReviewName, reviewer: BlueprintReviewName}}} BlueprintFrontierRequirementKey
 */

/**
 * @typedef {{bare: {label: string, demand: "statement" | "complete"}} | {reachedBase: {base: BlueprintFrontierBase, demand: "statement" | "complete"}} | {exact: {key: BlueprintFrontierKey}}} BlueprintFrontierSelector
 */

/**
 * @typedef {{createTarget: {target: BlueprintFrontierKey}} | {finishNative: {requirement: BlueprintFrontierRequirementKey}} | {reviewCorrespondence: {requirement: BlueprintFrontierRequirementKey}}} BlueprintFrontierAction
 */

/**
 * @typedef {"complete" | "pending" | "blocked" | "unassessed"} BlueprintFrontierStatus
 */

/**
 * @typedef {{code: string, subject: string, message: string, provenance: Array.<{id: string, moduleName: string, source: string, generated: boolean}>}} BlueprintFrontierDiagnostic
 */

/**
 * @typedef {Object} BlueprintFrontierUse
 * @property {BlueprintFrontierKey} source Exact realizing source.
 * @property {BlueprintFrontierSelector} authoredSelector Recorded target selection.
 * @property {BlueprintFrontierKey[]} selectedTargets Exact resolved or predicted destinations.
 * @property {"citation" | "validation"} edgePurpose Role of this incidence in the frontier.
 * @property {{requirements: BlueprintFrontierRequirementKey[], diagnostic: BlueprintFrontierDiagnostic | null}} resolutionOutcome Selected checks and any scoped failure.
 * @property {"manual" | "automatic"} origin Authoring authority.
 * @property {"regular" | "technical" | "auxiliary"} intent Dependency intent.
 * @property {boolean} defaultVisible Whether this source is selected for concept-level navigation.
 * @property {boolean} ordinaryNative Whether this edge is owned by an ordinary native realization.
 * @property {Array.<{target: BlueprintFrontierKey, status: BlueprintFrontierStatus, outstanding: BlueprintFrontierKey[]}>} citationChecks Readiness and incomplete roles at exact policy destinations.
 */

/**
 * Exact captured frontier, including dependency nodes without rendered rows.
 *
 * @typedef {Object} BlueprintFrontierSnapshot
 * @property {BlueprintFrontierUse[]} uses Source-owned incidences.
 * @property {BlueprintRealization[]} realizations Ordered by exact key.
 * @property {Array.<{key: BlueprintFrontierRequirementKey, specifications: string[]}>} proofTargets
 * @property {BlueprintRealizationRequirement[]} requirements
 * @property {BlueprintRealizationLink[]} relations In registry order, including contextual endpoints.
 * @property {Array.<BlueprintOpenResult & {key: BlueprintFrontierKey}>} [openRealizations]
 * @property {Array.<{action: BlueprintFrontierAction, anchors: BlueprintFrontierKey[]}>} actions Registry-computed actionable work and its exact anchors.
 * @property {Array.<{node: string, document: {context: {system: string | null, project: string}, path: string} | null, diagnostic: BlueprintFrontierDiagnostic}>} sourceDiagnostics Source and provider diagnostics associated with admitted concepts, site-level checks, or unattached source documents.
 */

/**
 * Top-level generated `blueprint-manifest.json` payload.
 *
 * @typedef {Object} BlueprintManifestFile
 * @property {BlueprintProgress | null} completion Progress across the entire blueprint.
 * @property {40} vbpInternalSchemaVersion Internal generated-data schema marker.
 * @property {BlueprintFrontierSnapshot} frontier Exact captured dependencies and readiness.
 * @property {BlueprintManifestNode[]} nodes Included Blueprint node rows, one per label.
 * @property {BlueprintManifestEntry[]} previews Keyed semantic preview entries.
 * @property {BlueprintGroupRelation[]} groups Normalized group catalog referenced by node `parent` fields.
 * @property {Array.<{digest: string, text: string}>} realizationDocuments Selected text bodies shared by digest.
 * @property {BlueprintSourceDocument[]} sourceDocuments Declared original source documents.
 * @property {string} texPrelude Project-wide TeX macro prelude shared by math formulas in this site.
 */

/**
 * Visual metadata for renderers that reuse Blueprint's graph styling.
 *
 * @typedef {Object} BlueprintGraphNodeVisual
 * @property {string} shape Graphviz node shape.
 * @property {string} style Graphviz node style.
 * @property {string} fillcolor Fill color.
 * @property {string} color Border color.
 * @property {string} penwidth Border width.
 * @property {string} fontcolor Font color.
 * @property {number} peripheries Number of node outlines.
 * @property {string | null} [gradientangle] Graphviz gradient angle, when present.
 * @property {string | null} [tooltip] Tooltip text, when present.
 */

/**
 * Public graph dependency edge payload.
 *
 * This is a derived projection of the target node's `statementUses` and
 * `proofUses`. Duplicate dependencies are combined by source/target and
 * dangling dependencies are omitted.
 *
 * @typedef {Object} BlueprintGraphEdge
 * @property {string} source Dependency source label.
 * @property {string} target Dependent target label.
 * @property {string[]} axes Statement/proof axes carried by this edge.
 */

/**
 * Public graph group payload.
 *
 * @typedef {Object} BlueprintGraphGroup
 * @property {string} label Canonical group label.
 * @property {string} title Resolved group title.
 * @property {boolean} declared Whether the group was explicitly declared.
 * @property {string[]} children Child node labels derived from node `parent` fields.
 */

/**
 * Graph-renderer mapping emitted as exactly two elements:
 * `[svgNodeId, value]`. The runtime decoder enforces the tuple length.
 *
 * @typedef {Array.<string>} BlueprintGraphNodeIdPair
 */

/**
 * Public graph node payload.
 *
 * Preview-enabled pages finalize `previewKey` against the manifest and cache.
 * Plain pages may carry a traversal candidate. A null key advertises no preview.
 *
 * @typedef {Object} BlueprintGraphNode
 * @property {string} label Canonical Blueprint node label.
 * @property {string} title Resolved display title.
 * @property {string} displayLabel Short display label.
 * @property {"definition" | "proposition" | "lemma" | "theorem" | "corollary" | null} kind Node kind, when available.
 * @property {string | null} parent Parent/group label, when available.
 * @property {string | null} href Link to the canonical generated node, when available.
 * @property {string | null} previewKey Preview key advertised by this graph record, when available.
 * @property {BlueprintUseRef[]} statementUses Deduplicated statement-axis graph topology.
 * @property {BlueprintUseRef[]} proofUses Deduplicated proof-axis graph topology.
 * @property {"statement" | "implementation" | "proof" | null} actionableStage Canonical next step, absent when its selected prerequisites block work.
 * @property {"unassessed" | "blocked" | "ready" | "formalized"} statementStatus Statement-track projection.
 * @property {"unassessed" | "none" | "incomplete" | "formalized" | "formalizedWithAncestors"} proofStatus Proof-track projection.
 * @property {BlueprintGraphWarningFlags} warnings Graph warning flags.
 * @property {BlueprintGraphNodeVisual} visual Current Blueprint graph styling metadata.
 */

/**
 * The style of one sample in a graph legend.
 *
 * @typedef {Object} BlueprintGraphLegendSwatch
 * @property {string} background Swatch fill color.
 * @property {string} borderColor Swatch border color.
 * @property {number} borderWidth Swatch border width in pixels.
 * @property {string} borderStyle Swatch CSS border style.
 * @property {string} borderRadius Swatch CSS border radius.
 */

/**
 * @typedef {Object} BlueprintGraphLegendItem
 * @property {string} label Visible legend explanation.
 * @property {BlueprintGraphLegendSwatch | null} [swatch] Example of the described appearance.
 */

/**
 * @typedef {Object} BlueprintGraphLegendGroup
 * @property {string} key Stable key within a legend.
 * @property {string} title Legend group heading.
 * @property {string | null} [summary] Short description of the group.
 * @property {BlueprintGraphLegendItem[]} items Legend explanations in display order.
 */

/**
 * Legend section selected by Lean for a graph view.
 *
 * @typedef {Object} BlueprintGraphLegend
 * @property {"full" | "group"} kind Graph view whose appearance this legend explains.
 * @property {string} note Explanation of the selected graph view.
 * @property {BlueprintGraphLegendGroup[]} groups Legend groups in display order.
 */

/**
 * Graph data embedded in a graph page.
 *
 * Node `statementUses`, `proofUses`, and `parent` fields are topology projections.
 * Exact selected-use scope, requirements, actions, and source diagnostics live
 * in `manifest.frontier`; clients should use `actionableStage` instead of
 * recomputing readiness from statuses.
 * Lean materializes `edges`, group `children`, and render `variants` together
 * from that topology at the graph finalization boundary.
 *
 * @typedef {Object} BlueprintGraphData
 * @property {12} schemaVersion Current finalized graph payload schema version.
 * @property {string} key Stable graph/block key.
 * @property {BlueprintGraphNode[]} nodes Graph node payloads.
 * @property {BlueprintGraphEdge[]} edges Derived, deduplicated graph edge payloads with dangling sources omitted.
 * @property {BlueprintGraphGroup[]} groups Group metadata with membership derived from node parents.
 * @property {BlueprintGraphLegend[]} legends The full legend and, when the group variant exists, the group legend.
 * @property {BlueprintGraphVariant[]} variants Precomputed DOT variants for the bundled graph renderer. The first variant is `full`; keys are unique, and select/hover mappings target keys in this array.
 */

/**
 * Graph render variant emitted by Lean for the bundled graph renderer.
 *
 * @typedef {Object} BlueprintGraphVariant
 * @property {string} key Variant key.
 * @property {string} label Human-readable variant label.
 * @property {string} dot DOT source.
 * @property {BlueprintGraphLayoutOptions} options Rendering options emitted with the variant.
 * @property {BlueprintGraphNodeIdPair[]} selectOnNodeId Two-item `[svgNodeId, variantKey]` pairs selected when the variant is active.
 * @property {BlueprintGraphNodeIdPair[]} hoverOnNodeId Two-item `[svgNodeId, variantKey]` pairs highlighted on hover.
 * @property {BlueprintGraphNodeIdPair[]} previewKeyByNodeId Two-item `[svgNodeId, previewKey]` pairs; preview-enabled pages omit nodes without artifact-backed previews.
 */

/**
 * Layout options accepted by graph controllers.
 *
 * @typedef {Object} BlueprintGraphLayoutOptions
 * @property {string} [direction] Graphviz rank direction.
 * @property {boolean} [pack] Enable or disable Graphviz packing.
 */

export {};
