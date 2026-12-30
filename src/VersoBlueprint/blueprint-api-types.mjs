/** Internal graph adapter types. The preview manifest is decoded by Lean. */

/** @import { graphDataSchemaVersion, statementStatuses, proofStatuses } from "./blueprint-graph-core.mjs" */

/**
 * Structured dependency reference between Blueprint nodes.
 *
 * @typedef {Object} BlueprintUseRef
 * @property {string} label Target Blueprint node label.
 * @property {string} origin Dependency origin, such as `manual` or `automatic`.
 * @property {string} intent Dependency intent, such as `regular`, `auxiliary`, or `technical`.
 */

/**
 * Graph warning flags attached to a finalized node.
 *
 * @typedef {Object} BlueprintGraphWarningFlags
 * @property {boolean} unknownRef The node refers to a label missing from traversal.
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
 * Graph dependency edge payload.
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
 * Graph group payload.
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
 * @typedef {[string, string]} BlueprintGraphNodeIdPair
 */

/**
 * Graph node payload.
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
 * @property {(typeof statementStatuses)[number]} statementStatus Statement-track projection.
 * @property {(typeof proofStatuses)[number]} proofStatus Proof-track projection.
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
 * @property {typeof graphDataSchemaVersion} schemaVersion Current finalized graph payload schema version.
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
 * Layout options validated by the graph adapter.
 *
 * @typedef {Object} BlueprintGraphLayoutOptions
 * @property {"TB" | "LR" | "RL" | "BT"} direction Graphviz rank direction.
 * @property {boolean} pack Enable or disable Graphviz packing.
 */

export {};
