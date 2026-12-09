/**
 * Shared JSDoc typedefs for the browser-facing Blueprint ESM APIs.
 *
 * The runtime remains JavaScript. These declarations document the generated
 * data contract that custom clients consume from `-verso-data/api/*.mjs`.
 *
 * @module blueprint-api-types
 */

/**
 * Custom JSON loader used by standalone clients that cannot or do not want to
 * use the page's global `fetch`.
 *
 * @callback BlueprintFetchJson
 * @param {string} url URL to load.
 * @param {Record<string, unknown>} [options] The resolved load options.
 * @returns {unknown | Promise<unknown>} Parsed JSON data or a promise for it.
 */

/**
 * Common options accepted by the generated-data loaders.
 *
 * @typedef {Object} BlueprintDataApiOptions
 * @property {string} [dataBaseUrl] Base URL used to resolve files under `-verso-data/`.
 * @property {BlueprintFetchJson} [fetchJson] Per-API JSON loader override.
 * @property {RequestInit} [fetchOptions] Options forwarded to `fetch` when no custom loader is supplied.
 */

/**
 * Options accepted by label-resolution helpers.
 *
 * This duplicates the small generated-data loader option surface because the
 * JSDoc/TypeScript toolchain used for the public API does not accept typedef
 * intersections consistently.
 *
 * @typedef {Object} BlueprintLabelResolveOptions
 * @property {string} [facet] Exact block facet. Omit it to prefer the prepared default preview.
 * @property {string} [dataBaseUrl] Base URL used to resolve files under `-verso-data/`.
 * @property {BlueprintFetchJson} [fetchJson] Per-API JSON loader override.
 * @property {RequestInit} [fetchOptions] Options forwarded to `fetch` when no custom loader is supplied.
 */

/**
 * Context passed to preview hydrators.
 *
 * @typedef {Object} BlueprintHydratorContext
 * @property {string} name Hydrator name when known.
 * @property {"registered" | "options" | string} source Where the hydrator came from.
 */

/**
 * Custom post-render hook for nested preview bindings, math, or client widgets.
 * Hydrators can run repeatedly and on lazily inserted descendants, so bindings
 * should remain scoped to `root` and idempotent.
 *
 * @callback BlueprintHydrator
 * @param {Element | Document} root Rendered root to hydrate.
 * @param {BlueprintHydratorContext} context Hydrator provenance.
 * @returns {void}
 */

/**
 * Named hydrator object accepted in preview options.
 *
 * @typedef {Object} BlueprintHydratorEntry
 * @property {string} [name] Optional hydrator name.
 * @property {BlueprintHydrator} [fn] Hydrator function.
 * @property {BlueprintHydrator} [hydrate] Hydrator method.
 */

/**
 * Hydrator collection accepted by preview render calls.
 *
 * @typedef {BlueprintHydrator | BlueprintHydratorEntry | Array<BlueprintHydrator | BlueprintHydratorEntry> | Map<string, BlueprintHydrator | BlueprintHydratorEntry> | Record<string, BlueprintHydrator | BlueprintHydratorEntry>} BlueprintHydrators
 */

/**
 * Custom binder for Lean-emitted preview templates in rendered fragments.
 *
 * @callback BlueprintTemplateBinder
 * @param {ParentNode | Element | Document | DocumentFragment} root Rendered root.
 * @param {BlueprintPreviewOptions} [options] Render options for this call.
 * @returns {unknown}
 */

/**
 * Custom text loader used by canonical generated-node rendering.
 *
 * @callback BlueprintFetchText
 * @param {string} url URL to load.
 * @param {BlueprintPreviewOptions} [options] Render options for this call.
 * @returns {string | Promise<string>} Loaded HTML text.
 */

/**
 * Payload passed to a custom canonical document loader.
 *
 * @typedef {Object} BlueprintLoadDocumentPayload
 * @property {string} url Canonical page URL without the hash.
 * @property {string} sourceUrl Canonical source URL including the requested hash.
 * @property {BlueprintPreviewOptions} options Render options for this call.
 */

/**
 * Custom canonical document loader.
 *
 * @callback BlueprintLoadDocument
 * @param {BlueprintLoadDocumentPayload} payload Canonical document load request.
 * @returns {Document | string | Promise<Document | string>} Loaded document or HTML source.
 */

/**
 * Options accepted by render-capable preview APIs.
 *
 * @typedef {Object} BlueprintPreviewOptions
 * @property {string} [dataBaseUrl] Base URL used to resolve files under `-verso-data/`.
 * @property {BlueprintFetchJson} [fetchJson] Per-API JSON loader override.
 * @property {RequestInit} [fetchOptions] Options forwarded to `fetch` when no custom loader is supplied.
 * @property {boolean} [hydrate] Set to `false` to skip preview-template and hydrator hooks.
 * @property {boolean} [renderMath] Set to `false` to skip KaTeX rendering.
 * @property {string} [texPrelude] Optional project TeX macro prelude for detached math hydration (defaults to the loaded HTML cache's prelude when available).
 * @property {BlueprintHydrators} [hydrators] Per-render or per-preview hydrators.
 * @property {boolean} [inheritPageHydrators] Set to `false` to ignore registered page hydrators.
 * @property {BlueprintTemplateBinder} [templateBinder] Custom preview-template binder.
 * @property {BlueprintFetchText} [fetchText] Custom text loader for canonical generated pages.
 * @property {BlueprintLoadDocument} [loadDocument] Custom document loader for canonical generated pages.
 * @property {string} [canonicalBaseUrl] Base URL used to resolve canonical generated-page links.
 * @property {Map<string, Document | Promise<Document>>} [canonicalPreviewDocuments] Canonical page document cache.
 * @property {Map<string, string>} [canonicalPreviewHtmlByKey] Canonical generated-node HTML cache.
 */

/**
 * Loading status for a generated JSON store such as the manifest or HTML cache.
 *
 * @typedef {Object} BlueprintStoreStatus
 * @property {"idle" | "loading" | "ready" | "error" | string} state Current loader state.
 * @property {number} attempts Number of load attempts.
 * @property {string} url URL most recently used for the store.
 * @property {string} lastError Last error message, or an empty string.
 * @property {number} entryCount Number of decoded entries when ready.
 */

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
 * Semantic manifest entry emitted for a rendered Blueprint preview or a
 * source-backed external-markup node.
 *
 * @typedef {Object} BlueprintManifestEntry
 * @property {BlueprintCodeData|null} codeData Declaration status facts for this facet as of generation.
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
 * @property {boolean} codeOnlyPreview Whether preview readers compose associated Lean fragments instead of the inert block body.
 * @property {boolean} sourceBackedPreview Whether the preview body was rendered from external source markup rather than native Verso prose.
 * @property {boolean} defaultPreview Whether the generated output selected this entry for default label previews.
 * @property {string[]} leanCodePreviewKeys Associated Lean-code manifest/cache keys, in display order.
 * @property {BlueprintRelatedEntry[]} uses Related nodes used by this entry.
 * @property {BlueprintRelatedEntry[]} usedBy Related nodes that use this entry.
 */

/**
 * A realization's address: its node's label and its slug within that node.
 *
 * @typedef {Object} BlueprintRealizationAddress
 * @property {BlueprintFrontierKey} key Exact realization key.
 * @property {string | null} system Formal system of the endpoint, if any.
 * @property {string} node Node label.
 * @property {string} slug Realization slug, unique within the node.
 * @property {"target"|"context"} role A link endpoint's role: `target` for a semantic endpoint, `context` for one that only contributes content to the link's review.
 */

/**
 * A document a realization selects.
 *
 * @typedef {Object} BlueprintRealizationDocument
 * @property {string} format Selected document format.
 * @property {string} name File name, without its directories.
 * @property {string} text Captured text, for languages other than Lean and prose; otherwise empty, since their content has its own previews.
 */

/**
 * One realization of a node, as the registry evaluated it.
 *
 * @typedef {Object} BlueprintRealization
 * @property {BlueprintFrontierKey} key Exact realization key.
 * @property {string | null} system Formal system, if any.
 * @property {boolean} planned Whether the body is planned.
 * @property {string} slug Provisional readable address within the node: `<language>.<role>`, then `-2`, `-3`… for repeats.
 * @property {string} language Realization language, such as `lean` or `verso`.
 * @property {string} project Logical project of the realization.
 * @property {string} role Mathematical role, such as `statement` or `proof`.
 * @property {string[]} declarations Native names of the selected declarations.
 * @property {BlueprintRealizationDocument[]} documents The selected documents.
 * @property {"complete"|"pending"|"blocked"|"unassessed"} status Registry result.
 * @property {boolean} localComplete Whether local evidence passed, whatever the prerequisites' state.
 * @property {BlueprintRealizationRequirement[]} requirements What must hold for the realization to count.
 * @property {BlueprintRequirementReason[]} reasons Reasons on the realization itself, beyond its requirements' own.
 * @property {string[]} checkedThrough For an unchecked realization, links with complete correspondence to a complete opposite-side peer on the same node.
 */

/**
 * A requirement's address: the subject it constrains and its name.
 *
 * @typedef {Object} BlueprintRequirementRef
 * @property {string} node Label to look the subject up by: a realization's node, or a node at the source of a link.
 * @property {"realization"|"declaration"|"link"|"claim"} kind Kind of subject.
 * @property {string} subject The realization's slug, or the link's name.
 * @property {string} declaration Declaration of a `declaration` requirement; otherwise empty.
 * @property {string} claim Claim of a `claim` requirement; otherwise empty.
 * @property {string} name Requirement name.
 */

/**
 * Why something is not met, with the registry's stable diagnostic code.
 *
 * @typedef {Object} BlueprintRequirementReason
 * @property {string} code Stable diagnostic code, such as `no-current-review`.
 * @property {string} message Readable explanation.
 * @property {string} node Node the reason concerns when it is another, such as a dependency without Lean code; otherwise empty.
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
 * Something that must hold for a realization to count, with its current result.
 * Fields that do not apply to its kind are empty strings.
 *
 * @typedef {Object} BlueprintRealizationRequirement
 * @property {BlueprintRequirementRef} ref Its address.
 * @property {string} name Requirement name.
 * @property {"check"|"review"|"proof"|"proves"} kind What satisfies it.
 * @property {string} declaration Native name of the declaration a requirement on one declaration concerns.
 * @property {string} validator Checker of a `check`.
 * @property {string} criterion Criterion of a `review`.
 * @property {string} reviewer Reviewer of a `review`.
 * @property {string} witness Declaration proving a `proof` or `proves` requirement.
 * @property {"complete"|"pending"|"blocked"|"unassessed"} status Registry result, with its prerequisites.
 * @property {"complete"|"pending"|"blocked"|"unassessed"} localStatus Result on its own evidence, whatever its prerequisites' state.
 * @property {boolean} reviewOutOfDate Whether the selected review was made for different content.
 * @property {BlueprintRequirementReason[]} reasons Why its own evidence does not meet it.
 * @property {BlueprintRequirementRef[]} waitsOn Unfinished prerequisites it waits on, and the other members of its cycle.
 * @property {boolean} inCycle Whether it sits in a cycle of requirements that require one another.
 * @property {BlueprintRequirementEvidence[]} evidence What was recorded for it: check and proof results, and every review, the selected one marked.
 */

/**
 * A named claim of a link.
 *
 * @typedef {Object} BlueprintRealizationClaim
 * @property {string} name Claim name within its link.
 * @property {string} interpretation What the claim asserts.
 * @property {string[]} assumptions Stated assumptions.
 * @property {"complete"|"pending"|"blocked"|"unassessed"} status Registry result.
 * @property {boolean} reviewOutOfDate Whether a selected review was made for different content.
 * @property {string[]} reviewers Reviewers named by the claim's required reviews.
 * @property {BlueprintRealizationRequirement[]} requirements The claim's requirements.
 */

/**
 * A directed relation between realizations.
 *
 * @typedef {Object} BlueprintRealizationLink
 * @property {BlueprintFrontierTranslationKey} key Exact translation key.
 * @property {BlueprintFrontierResult | null} coverageResult Independent coverage status, when applicable.
 * @property {BlueprintFrontierResult | null} correspondenceResult Independent correspondence status, when applicable.
 * @property {number} blockedByCount Number of blocking prerequisites.
 * @property {string} name Link name.
 * @property {string} kind Link kind, such as `proves` or `correspondence`.
 * @property {BlueprintRealizationAddress[]} source Source realizations.
 * @property {BlueprintRealizationAddress[]} target Target realizations.
 * @property {"complete"|"pending"|"blocked"|"unassessed"} status Registry result.
 * @property {boolean} localComplete Whether local evidence passed, with only prerequisites open.
 * @property {boolean} hasCorrespondenceContract Whether the link has an attached claim or a required correspondence review.
 * @property {boolean} correspondenceComplete Whether correspondence is complete, independently of target coverage.
 * @property {boolean} reviewOutOfDate Whether a selected review was made for different content.
 * @property {string[]} reviewers Reviewers named by the link's own required reviews.
 * @property {BlueprintRealizationClaim[]} claims The link's claims.
 * @property {BlueprintRealizationRequirement[]} requirements The link's own requirements; its claims hold theirs.
 * @property {BlueprintRequirementReason[]} reasons Reasons on the link itself, beyond its requirements' own.
 */

/**
 * One way to read a node: its realizations in one language.
 *
 * @typedef {Object} BlueprintRealizationView
 * @property {string} language Realization language, such as `lean` or `rocq`.
 * @property {string[]} realizations Slugs of the node's realizations in this language, in key order.
 * @property {"complete"|"unfinished"|"waiting"|"unassessed"|"linked"} status The least finished of these realizations; `waiting` means local evidence passed and prerequisites are open; `linked` means nothing checks them, but complete links tie them to checked content.
 * @property {string} role Role of the realization `status` names, when the realizations disagree; otherwise empty.
 * @property {string[]} through For a `linked` view, the links tying its realizations to checked content; otherwise empty.
 */

/**
 * A node's realizations and the links that touch them.
 *
 * @typedef {Object} BlueprintRealizationDisplay
 * @property {BlueprintRealization[]} realizations The node's realizations, in key order.
 * @property {BlueprintRealizationLink[]} links Links with an endpoint among them.
 * @property {BlueprintRealizationView[]} views Views a reader can switch between, Lean first; empty when the node has nothing beyond its Lean code and informal text.
 * @property {BlueprintRealizationRequirement[]} prerequisites Requirements elsewhere that the node's open requirements wait on, directly or through others.
 */

/**
 * Rendered-fragment cache entry.
 *
 * @typedef {Object} BlueprintHtmlCacheEntry
 * @property {string} key Canonical cache key.
 * @property {string} html Rendered HTML fragment.
 */

/**
 * Graph warning flags attached to a finalized node.
 *
 * @typedef {Object} BlueprintGraphWarningFlags
 * @property {boolean} unknownRef The node refers to a label missing from traversal.
 */

/**
 * Scalar realization assessment summary attached to finalized graph nodes.
 * Omits `details` (which lives once per label on `manifest.nodes[].assessment`).
 *
 * @typedef {Object} BlueprintAssessmentSummary
 * @property {boolean} hasNativeDeclarations Whether the node has selected native declarations in its Lean realizations.
 * @property {boolean} hasAxiomLike Whether a selected native declaration has a freshly checked axiom-like status.
 * @property {boolean} nativeStatementComplete Local native statement checks, before Blueprint prerequisites.
 * @property {boolean} hasNativeBodyRequirement Whether the selected declarations require a native proof or implementation check.
 * @property {boolean} nativeBodyComplete Whether native contracts cover every selected declaration and all applicable proof and implementation bodies pass locally. False when no body check applies.
 * @property {boolean | null} proofRoleComplete Whether native contracts cover every selected declaration and all selected proof roles pass locally, or null when no proof role is selected.
 * @property {boolean} requiredComplete Whether the generated native requirements and selected prerequisites complete; not universal node completion.
 * @property {number} selectedLeanUseCount Nonnegative integer count of ordinary native uses assessed in their exact contexts, including failed selections.
 * @property {boolean} statementDependenciesComplete Whether the selected statement-axis prerequisites complete.
 * @property {boolean} proofDependenciesComplete Whether the selected proof-axis prerequisites complete.
 * @property {never} [details] Forbidden on finalized graph nodes; full details live on `manifest.nodes[].assessment`.
 */

/**
 * Full safe assessment captured from the admitted realization registry for the
 * manifest node catalog (`manifest.nodes[].assessment`). `null` means the node
 * was uncaptured. `details` contains report/selection diagnostics but no raw
 * source or content bindings.
 *
 * @typedef {Object} BlueprintNodeAssessment
 * @property {boolean} hasNativeDeclarations Whether the node has selected native declarations in its Lean realizations.
 * @property {boolean} hasAxiomLike Whether a selected native declaration has a freshly checked axiom-like status.
 * @property {boolean} nativeStatementComplete Local native statement checks, before Blueprint prerequisites.
 * @property {boolean} hasNativeBodyRequirement Whether the selected declarations require a native proof or implementation check.
 * @property {boolean} nativeBodyComplete Whether native contracts cover every selected declaration and all applicable proof and implementation bodies pass locally. False when no body check applies.
 * @property {boolean | null} proofRoleComplete Whether native contracts cover every selected declaration and all selected proof roles pass locally, or null when no proof role is selected.
 * @property {boolean} requiredComplete Whether the generated native requirements and selected prerequisites complete; not universal node completion.
 * @property {number} selectedLeanUseCount Nonnegative integer count of ordinary native uses assessed in their exact contexts, including failed selections.
 * @property {boolean} statementDependenciesComplete Whether the selected statement-axis prerequisites complete.
 * @property {boolean} proofDependenciesComplete Whether the selected proof-axis prerequisites complete.
 * @property {Record<string, unknown> | null} details Safe current requirements, captured selected-use scopes/results, and diagnostics.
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
 * Semantic node row in the manifest's top-level `nodes` array. Each row
 * has either a primary resource or bodyless occurrence metadata.
 *
 * @typedef {Object} BlueprintManifestNode
 * @property {string} label Canonical label, listed once per included node.
 * @property {string | null} primaryKey Manifest resource supplying the node's display metadata.
 * @property {BlueprintNodeOccurrenceMetadata | null} bodyless Display metadata when no primary resource exists.
 * @property {BlueprintRealizationDisplay} realizations The node's realizations and their links, shaped for display; empty lists when nothing was captured.
 * @property {BlueprintNodeAssessment | null} assessment Captured assessment, independent of graph and preview occurrences.
 */

/**
 * @typedef {{node: string, origin: string, format: string}} BlueprintFrontierBase
 */

/**
 * @typedef {{node: string, origin: string, format: string, role: string}} BlueprintFrontierKey
 */

/**
 * @typedef {{project: string, name: string}} BlueprintFrontierTranslationKey
 */

/**
 * @typedef {{context: {system: string | null, project: string}, native: string}} BlueprintFrontierObjectKey
 */

/**
 * @typedef {{realization: {key: BlueprintFrontierKey}} | {declaration: {key: BlueprintFrontierKey, object: BlueprintFrontierObjectKey}} | {translation: {key: BlueprintFrontierTranslationKey}} | {claim: {key: {translation: BlueprintFrontierTranslationKey, name: string}}}} BlueprintFrontierSubject
 */

/**
 * @typedef {{subject: BlueprintFrontierSubject, name: string}} BlueprintFrontierRequirementKey
 */

/**
 * @typedef {{bare: {label: string, demand: "statement" | "complete"}} | {reachedBase: {base: BlueprintFrontierBase, demand: "statement" | "complete"}} | {exact: {key: BlueprintFrontierKey}}} BlueprintFrontierSelector
 */

/**
 * @typedef {{createTarget: {target: BlueprintFrontierKey}} | {finishNative: {requirement: BlueprintFrontierRequirementKey}} | {reviewCorrespondence: {translation: BlueprintFrontierTranslationKey, requirement: BlueprintFrontierRequirementKey}}} BlueprintFrontierAction
 */

/**
 * @typedef {"complete" | "pending" | "blocked" | "unassessed"} BlueprintFrontierStatus
 */

/**
 * @typedef {{code: string, subject: string, message: string, provenance: Array.<{id: string, moduleName: string, source: string, generated: boolean}>}} BlueprintFrontierDiagnostic
 */

/**
 * @typedef {{status: BlueprintFrontierStatus, localComplete: boolean, blockedByCount: number}} BlueprintFrontierResult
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
 * @property {Array.<{target: BlueprintFrontierKey, destination: BlueprintFrontierBase, status: BlueprintFrontierStatus, outstanding: BlueprintFrontierKey[]}>} citationChecks Readiness and incomplete roles at exact policy destinations.
 */

/**
 * Exact captured frontier, including dependency nodes without rendered rows.
 *
 * @typedef {Object} BlueprintFrontierSnapshot
 * @property {BlueprintFrontierUse[]} uses Source-owned incidences.
 * @property {Array.<{key: BlueprintFrontierRequirementKey, prerequisites: BlueprintFrontierRequirementKey[], status: BlueprintFrontierStatus}>} requirements Direct validation graph.
 * @property {Array.<{key: BlueprintFrontierTranslationKey, kind: "correspondence" | "proves" | "formalization" | "informalization", source: BlueprintFrontierKey[], target: BlueprintFrontierKey[]}>} relations Exact semantic relation incidences, including off-site links.
 * @property {Array.<{action: BlueprintFrontierAction, anchors: BlueprintFrontierKey[]}>} actions Registry-computed actionable work and its exact anchors.
 */

/**
 * Top-level generated `blueprint-manifest.json` payload.
 *
 * @typedef {Object} BlueprintManifestFile
 * @property {25} vbpInternalSchemaVersion Internal generated-data schema marker.
 * @property {BlueprintFrontierSnapshot} frontier Exact captured dependencies and readiness.
 * @property {BlueprintManifestNode[]} nodes Included Blueprint node rows, one per label.
 * @property {BlueprintManifestEntry[]} previews Keyed semantic preview entries.
 * @property {BlueprintGroupRelation[]} groups Normalized group catalog referenced by node `parent` fields.
 * @property {BlueprintGraphData[]} graphs Finalized dependency graph payloads.
 * @property {BlueprintSourceDocument[]} sourceDocuments Declared original source documents.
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
 * In manifest-loaded graph records, `previewKey` is the finalized
 * manifest/cache-backed preview key for this label. Embedded page records are
 * emitted earlier and may carry a traversal candidate that the runtime still
 * resolves through the manifest/cache pair. It is `null` when no key is
 * advertised by that record.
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
 * @property {BlueprintAssessmentSummary | null} assessment Scalar assessment summary from the same admitted capture (without `details`; full details live on `manifest.nodes[].assessment.details`); null for unresolved endpoints.
 * @property {"statement" | "proof" | null} actionableStage Canonical next step, absent when its selected prerequisites block work.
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
 * Graph data exported by the Blueprint manifest or embedded in a graph page.
 *
 * Node `statementUses`, `proofUses`, and `parent` fields are topology projections.
 * Exact selected-use scope and diagnostics live once per node in
 * `manifest.nodes[].assessment.details` (omitted from finalized graph nodes'
 * `assessment` summaries); clients should use `actionableStage` instead of
 * recomputing readiness from statuses.
 * Lean materializes `edges`, group `children`, and render `variants` together
 * from that topology at the graph finalization boundary.
 *
 * @typedef {Object} BlueprintGraphData
 * @property {9} schemaVersion Current finalized graph payload schema version.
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
 * @property {BlueprintGraphNodeIdPair[]} previewKeyByNodeId Two-item `[svgNodeId, previewKey]` pairs; manifest records omit nodes without artifact-backed previews.
 */

/**
 * Runtime dependency URLs accepted by graph rendering helpers.
 *
 * @typedef {Object} BlueprintGraphRuntimeLibraries
 * @property {string} [d3] URL for D3 when the page has not loaded it already.
 * @property {string} [graphviz] URL for d3-graphviz when the page has not loaded it already.
 */

/**
 * Options accepted by graph rendering helpers in `api/graph.mjs`.
 *
 * @typedef {Object} BlueprintGraphRenderOptions
 * @property {Record<string, unknown>} [previewUtils] Render-capable Blueprint preview API required by rendering operations; `createGraphBlock` does not use it.
 * @property {"page" | "block" | "fill" | string} [layout] Graph sizing mode.
 * @property {BlueprintGraphLayoutOptions} [graphOptions] Initial graph-control values for graph data rendered from manifest records.
 * @property {"pinned" | "hover" | string} [previewMode] Initial graph node preview behavior for graph data rendered from manifest records.
 * @property {"docked" | "anchored" | string} [previewPlacement] Initial graph node preview placement for graph data rendered from manifest records.
 * @property {boolean} [replace] In `renderGraphData`, replace host children by default; set to `false` to append.
 * @property {boolean} [refresh] Re-render immediately after initialization.
 * @property {BlueprintGraphRuntimeLibraries} [libraries] Runtime dependency URL overrides.
 */

/**
 * Layout options accepted by graph controllers.
 *
 * @typedef {Object} BlueprintGraphLayoutOptions
 * @property {string} [direction] Graphviz rank direction.
 * @property {boolean} [pack] Enable or disable Graphviz packing.
 */

/**
 * Controller returned by graph rendering helpers.
 *
 * @typedef {Object} BlueprintGraphController
 * @property {function(): void} render Re-render the active graph view immediately.
 * @property {function(): void} scheduleRender Schedule a debounced render.
 * @property {function(string): void} setView Select a graph variant by key.
 * @property {function(BlueprintGraphLayoutOptions): void} setOptions Update graph layout options.
 * @property {function(string): void} setDirection Update the Graphviz rank direction.
 * @property {function(boolean): void} setPack Enable or disable Graphviz packing.
 * @property {function(string, string=): void} setPreviewBehavior Update graph preview behavior.
 */

/**
 * Result of resolving a preview key against the manifest and HTML cache.
 *
 * @typedef {Object} BlueprintPreviewResult
 * @property {boolean} ok Whether the rendered preview is available.
 * @property {string} key Requested preview key.
 * @property {string} reason Empty on success; diagnostic reason otherwise.
 * @property {BlueprintManifestEntry | null} manifestEntry Matching manifest entry.
 * @property {BlueprintHtmlCacheEntry | null} htmlCacheEntry Matching HTML cache entry.
 * @property {string} html Rendered fragment HTML on success.
 * @property {string} diagnosticHtml Diagnostic HTML when unavailable.
 */

/**
 * Result of resolving a canonical generated node for insertion into another
 * document.
 *
 * @typedef {Object} BlueprintCanonicalPreviewResult
 * @property {boolean} ok Whether the canonical node is available.
 * @property {string} key Requested preview key.
 * @property {string} reason Empty on success; diagnostic reason otherwise.
 * @property {BlueprintManifestEntry | null} manifestEntry Matching manifest entry.
 * @property {BlueprintHtmlCacheEntry | null} htmlCacheEntry Matching HTML cache entry.
 * @property {string} html Rendered fragment HTML on success.
 * @property {string} diagnosticHtml Diagnostic HTML when unavailable.
 * @property {string} [canonicalHtml] Full canonical generated-node HTML.
 * @property {string} [canonicalSourceHref] Source document URL for the canonical node.
 */

/**
 * Result of resolving a Blueprint block label.
 *
 * @typedef {Object} BlueprintResolveLabelResult
 * @property {boolean} ok Whether the label resolved to a manifest entry.
 * @property {string} label Requested Blueprint label.
 * @property {string} facet Requested or resolved facet.
 * @property {string} key Resolved preview key, or the requested key when missing.
 * @property {string} reason Empty on success; diagnostic reason otherwise.
 * @property {BlueprintManifestEntry | null} manifestEntry Matching manifest entry.
 * @property {string} href Generated-page href on success.
 * @property {BlueprintSourceLocationResult} sourceLocation Source location result for the label entry.
 */

/**
 * Result of resolving a Lean declaration name to a declaration-keyed preview
 * entry.
 *
 * @typedef {Object} BlueprintResolveDeclarationResult
 * @property {boolean} ok Whether the declaration resolved to a manifest entry.
 * @property {string} declaration Requested or resolved Lean declaration name.
 * @property {string} key Resolved preview key, or the requested key when missing.
 * @property {string} reason Empty on success; diagnostic reason otherwise.
 * @property {BlueprintManifestEntry | null} manifestEntry Matching manifest entry.
 * @property {string} href Generated-page href on success.
 * @property {BlueprintSourceLocationResult} sourceLocation Source location result for the declaration.
 */

/**
 * Payload supplied to a call-scoped external markup renderer.
 *
 * @typedef {Object} BlueprintExternalMarkupPayload
 * @property {string} raw Raw external source.
 * @property {string} language Selected source language.
 * @property {string} slot Selected source slot.
 * @property {unknown} location Source provenance when available.
 * @property {BlueprintManifestEntry | null} node Manifest node data.
 * @property {BlueprintManifestEntry | null} manifestEntry Manifest node data.
 * @property {string} label Requested Blueprint label.
 * @property {string} facet Requested rendered facet.
 * @property {BlueprintPreviewResult | null} nativePreview Native preview resolution result.
 * @property {BlueprintExternalMarkup} externalMarkup Selected external source entry.
 */

/**
 * Renders selected external markup into a target element.
 *
 * @callback BlueprintExternalMarkupRenderer
 * @param {BlueprintExternalMarkupPayload} payload VBP-owned source and provenance data.
 * @param {Element} target Element whose contents should be replaced or updated.
 * @returns {void | string | Node | Promise<void | string | Node>}
 */

/**
 * Preference used by `renderNode` when a native rendered preview is absent.
 *
 * @typedef {Object} BlueprintExternalMarkupPreference
 * @property {string} [language] Preferred language such as `markdown`, `tex`, or `verso`.
 * @property {string} [slot] Preferred source slot.
 * @property {"source" | string} [display] Use `source` to render the raw source without a custom renderer.
 * @property {BlueprintExternalMarkupRenderer} [render] Per-call renderer for this preference.
 */

/**
 * Ordered external-markup fallback preferences.
 *
 * @typedef {Object} BlueprintExternalMarkupPreferences
 * @property {BlueprintExternalMarkupPreference[]} prefer Ordered external-markup preferences.
 */

/**
 * Label-oriented render request.
 *
 * @typedef {Object} BlueprintRenderNodeRequest
 * @property {string} label Blueprint label to render.
 * @property {string} [facet] Exact rendered facet. Omit it to use the generated default preview.
 * @property {BlueprintExternalMarkupPreference | BlueprintExternalMarkupPreference[] | BlueprintExternalMarkupPreferences} [externalMarkup] External-markup fallback preferences.
 * @property {BlueprintExternalMarkupPreference} [preferredExternalMarkup] Shorthand for a single external-markup preference.
 */

/**
 * Result returned by `renderNode`.
 *
 * @typedef {Object} BlueprintRenderNodeResult
 * @property {boolean} ok Whether rendering succeeded.
 * @property {string} key Requested preview key.
 * @property {string} reason Empty on success; diagnostic reason otherwise.
 * @property {BlueprintManifestEntry | null} manifestEntry Matching manifest entry.
 * @property {BlueprintHtmlCacheEntry | null} htmlCacheEntry Matching HTML cache entry.
 * @property {string} html Rendered fragment HTML when available.
 * @property {string} diagnosticHtml Diagnostic HTML when unavailable.
 * @property {"native" | "external-markup" | "diagnostic" | string} [renderMode] Rendering path used.
 * @property {string} [label] Requested Blueprint label.
 * @property {string} [facet] Requested rendered facet.
 * @property {BlueprintExternalMarkup | null} [externalMarkup] Selected external markup, if any.
 * @property {BlueprintPreviewResult | null} [nativePreview] Native preview lookup result.
 * @property {string} [canonicalHtml] Full canonical generated-node HTML.
 * @property {string} [canonicalSourceHref] Source document URL for the canonical node.
 */

/**
 * One source reference after resolving its source-document metadata.
 *
 * @typedef {Object} BlueprintResolvedSourceRef
 * @property {BlueprintSourceRef} sourceRef Original manifest source ref.
 * @property {string} documentId Source-document id from `sourceRef.document`.
 * @property {BlueprintSourceDocument | null} document Resolved source-document metadata, or `null` when missing.
 * @property {BlueprintSourceSpan[]} spans Source spans from the original source ref.
 */

/**
 * Input accepted by source-metadata helpers.
 *
 * @typedef {string | BlueprintManifestEntry | BlueprintPreviewResult | BlueprintCanonicalPreviewResult | BlueprintRenderNodeResult} BlueprintSourceMetadataInput
 */

/**
 * Result returned by source-metadata helpers.
 *
 * @typedef {Object} BlueprintSourceMetadataResult
 * @property {boolean} ok Whether source provenance was available.
 * @property {string} key Requested or resolved preview key.
 * @property {string} reason Empty on success; diagnostic reason otherwise.
 * @property {BlueprintManifestEntry | null} manifestEntry Matching manifest entry.
 * @property {BlueprintResolvedSourceRef[]} sources Resolved source references.
 */

/**
 * Data API returned by `createPreviewData`.
 *
 * @typedef {Object} BlueprintDataApi
 * @property {function(string): string} dataUrl
 * @property {function(): string} manifestUrl
 * @property {function(): string} htmlCacheUrl
 * @property {function(): string} dataApiModuleUrl
 * @property {function(): string} previewApiModuleUrl
 * @property {function(): string} graphApiModuleUrl
 * @property {function(string, string=): string} previewKey
 * @property {function(string): string} statementPreviewKey
 * @property {function(): BlueprintStoreStatus} readManifestStatus
 * @property {function(): BlueprintStoreStatus} readHtmlCacheStatus
 * @property {function(BlueprintDataApiOptions=): Promise<Map.<string, BlueprintManifestEntry>>} loadManifest
 * @property {function(BlueprintDataApiOptions=): Promise<Map.<string, BlueprintHtmlCacheEntry>>} loadHtmlCache
 * @property {function(string, BlueprintDataApiOptions=): Promise<(BlueprintManifestEntry | null)>} loadManifestEntry
 * @property {function(string, BlueprintDataApiOptions=): Promise<(BlueprintManifestNode | null)>} loadManifestNode
 * @property {function(BlueprintDataApiOptions=): Promise<BlueprintGroupRelation[]>} loadGroups
 * @property {function(string, BlueprintDataApiOptions=): Promise<(BlueprintGroupRelation | null)>} loadGroup
 * @property {function(BlueprintDataApiOptions=): Promise<BlueprintSourceDocument[]>} loadSourceDocuments
 * @property {function(string, BlueprintDataApiOptions=): Promise<(BlueprintSourceDocument | null)>} loadSourceDocument
 * @property {function(string, BlueprintLabelResolveOptions=): Promise<BlueprintResolveLabelResult>} resolveLabel
 * @property {function(string, BlueprintDataApiOptions=): Promise<BlueprintResolveDeclarationResult>} resolveDeclaration
 * @property {function(BlueprintSourceMetadataInput, BlueprintDataApiOptions=): Promise<BlueprintSourceMetadataResult>} resolveSourceMetadata
 * @property {function(string, BlueprintDataApiOptions=): Promise<(BlueprintHtmlCacheEntry | null)>} loadHtmlCacheEntry
 */

/**
 * Preview API returned by `createPreview`.
 *
 * @typedef {Object} BlueprintPreviewApi
 * @property {function(string): string} dataUrl
 * @property {function(): string} manifestUrl
 * @property {function(): string} htmlCacheUrl
 * @property {function(): string} dataApiModuleUrl
 * @property {function(): string} previewApiModuleUrl
 * @property {function(): string} graphApiModuleUrl
 * @property {function(string, string=): string} previewKey
 * @property {function(string): string} statementPreviewKey
 * @property {function(): BlueprintStoreStatus} readManifestStatus
 * @property {function(): BlueprintStoreStatus} readHtmlCacheStatus
 * @property {function(BlueprintDataApiOptions=): Promise<Map.<string, BlueprintManifestEntry>>} loadManifest
 * @property {function(BlueprintDataApiOptions=): Promise<Map.<string, BlueprintHtmlCacheEntry>>} loadHtmlCache
 * @property {function(string, BlueprintDataApiOptions=): Promise<(BlueprintManifestEntry | null)>} loadManifestEntry
 * @property {function(string, BlueprintDataApiOptions=): Promise<(BlueprintManifestNode | null)>} loadManifestNode
 * @property {function(BlueprintDataApiOptions=): Promise<BlueprintGroupRelation[]>} loadGroups
 * @property {function(string, BlueprintDataApiOptions=): Promise<(BlueprintGroupRelation | null)>} loadGroup
 * @property {function(BlueprintDataApiOptions=): Promise<BlueprintSourceDocument[]>} loadSourceDocuments
 * @property {function(string, BlueprintDataApiOptions=): Promise<(BlueprintSourceDocument | null)>} loadSourceDocument
 * @property {function(string, BlueprintDataApiOptions=): Promise<(BlueprintHtmlCacheEntry | null)>} loadHtmlCacheEntry
 * @property {function(string, BlueprintLabelResolveOptions=): Promise<BlueprintResolveLabelResult>} resolveLabel
 * @property {function(string, BlueprintDataApiOptions=): Promise<BlueprintResolveDeclarationResult>} resolveDeclaration
 * @property {function(string, BlueprintDataApiOptions=): Promise<BlueprintPreviewResult>} resolvePreview
 * @property {function(Element, string, BlueprintPreviewOptions=): Promise<BlueprintPreviewResult>} renderPreviewInto
 * @property {function(string, BlueprintPreviewOptions=): Promise<BlueprintCanonicalPreviewResult>} resolveCanonicalPreview
 * @property {function(Element, string, BlueprintPreviewOptions=): Promise<BlueprintCanonicalPreviewResult>} renderCanonicalPreviewInto
 * @property {function(Element, (string | BlueprintRenderNodeRequest), BlueprintPreviewOptions=): Promise<BlueprintRenderNodeResult>} renderNode
 * @property {function(BlueprintSourceMetadataInput, BlueprintPreviewOptions=): Promise<BlueprintSourceMetadataResult>} resolveSourceMetadata
 * @property {function(Element, BlueprintPreviewOptions=): boolean} hydrate
 * @property {function(BlueprintGraphData, BlueprintGraphRenderOptions=): Element | null} [createGraphBlock] Installed by the graph runtime when graph rendering is started.
 * @property {function(Element, BlueprintGraphData, BlueprintGraphRenderOptions=): Promise<BlueprintGraphController | null>} [renderGraphData] Installed by the graph runtime when graph rendering is started.
 */

export {};
