// Browser-owned normalization, callback availability and object identities.
// Matching and failure precedence are implemented only by the Lean program.
import { getBlueprintProgram } from "./blueprint-vir-client.mjs";

const isObject = value => value !== null && typeof value === "object";

export function normalizeExternalMarkupPreferences(value) {
  if (!isObject(value)) return [];
  if (Array.isArray(value)) return value;
  if (Array.isArray(value.prefer)) return value.prefer;
  return [value];
}

export function normalizeExternalMarkupToken(value) {
  return typeof value === "string" ? value.trim().toLowerCase() : "";
}

export function externalMarkupPreferenceDisplay(preference) {
  return normalizeExternalMarkupToken(preference && preference.display);
}

export function externalMarkupPreferenceCanRender(preference) {
  return isObject(preference) && (typeof preference.render === "function" ||
    externalMarkupPreferenceDisplay(preference) === "source");
}

// Source bodies, opaque metadata and callbacks stay in their original arrays.
export function selectionInput(entry, preferences, facet = "") {
  const markups = Array.isArray(entry?.externalMarkup) ? entry.externalMarkup : [];
  return {
    markups: Array.from(markups, markup => ({
      language: normalizeExternalMarkupToken(isObject(markup) ? markup.language : ""),
      slot: isObject(markup) ? String(markup.slot || "").trim() : "",
      hasContent: isObject(markup) && typeof markup.raw === "string" && markup.raw.length > 0,
    })),
    preferences: Array.from(preferences, preference => ({
      language: normalizeExternalMarkupToken(isObject(preference) ? preference.language : ""),
      slot: isObject(preference) && typeof preference.slot === "string" ? preference.slot.trim() : "",
      canRender: externalMarkupPreferenceCanRender(preference),
      enabled: isObject(preference),
    })),
    facet: typeof facet === "string" && facet.length > 0
      ? { kind: "some", value: facet }
      : { kind: "none" },
  };
}

function decodeOptionIndex(optionValue, values) {
  if (!isObject(optionValue) || Array.isArray(optionValue)) {
    throw new Error("VIR returned an invalid external markup selection index");
  }
  if (optionValue.kind === "none") return null;
  if (optionValue.kind !== "some") {
    throw new Error("VIR returned an invalid external markup selection index");
  }
  const raw = optionValue.value;
  let index;
  if (typeof raw === "bigint") {
    if (raw < 0n || raw >= BigInt(values.length)) {
      throw new Error("VIR returned an invalid external markup selection index");
    }
    index = Number(raw);
  } else if (Number.isSafeInteger(raw) && raw >= 0 && raw < values.length) {
    index = raw;
  } else {
    throw new Error("VIR returned an invalid external markup selection index");
  }
  return values[index];
}

export function createExternalMarkupSelector(program, entryName) {
  return (entry, preferences, facet = "") => {
    const markups = Array.isArray(entry?.externalMarkup) ? entry.externalMarkup : [];
    const result = program.call(entryName, selectionInput(entry, preferences, facet));
    if (!isObject(result) || Array.isArray(result)) {
      throw new Error("VIR returned an invalid external markup selection");
    }
    if (typeof result.ok !== "boolean" || typeof result.reason !== "string") {
      throw new Error("VIR returned an invalid external markup selection");
    }
    const selected = {
      ok: result.ok,
      markup: decodeOptionIndex(result.markupIndex, markups),
      preference: decodeOptionIndex(result.preferenceIndex, preferences),
    };
    const isMatch = selected.markup !== null && selected.preference !== null;
    const valid = result.ok ? isMatch && result.reason === "" :
      (result.reason === "external-markup-renderer-missing" ? isMatch :
        result.reason === "external-markup-missing" && selected.markup === null);
    if (!valid) throw new Error("VIR returned an invalid external markup selection");
    return result.ok ? selected : { ...selected, reason: result.reason };
  };
}

// The common client owns the program; this bridge only owns its value boundary.
export async function selectExternalMarkup(entry, preferences, facet = "") {
  const {program, entries} = await getBlueprintProgram();
  return createExternalMarkupSelector(program, entries.externalMarkup)(entry, preferences, facet);
}
