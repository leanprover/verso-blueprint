  // Hydration extension points and math rendering.

  function isHydratableRoot(root) {
    const isElement =
      typeof Element !== "undefined" && root instanceof Element;
    const isDocument =
      typeof Document !== "undefined" && root instanceof Document;
    return isElement || isDocument;
  }

  function normalizeHydratorEntry(name, value) {
    if (typeof value === "function") {
      return {
        name: typeof name === "string" ? name : "",
        fn: value
      };
    }
    if (!value || typeof value !== "object") return null;
    if (typeof value.hydrate === "function") {
      return {
        name: typeof value.name === "string" ? value.name : (typeof name === "string" ? name : ""),
        fn: value.hydrate
      };
    }
    if (typeof value.fn === "function") {
      return {
        name: typeof value.name === "string" ? value.name : (typeof name === "string" ? name : ""),
        fn: value.fn
      };
    }
    return null;
  }

  export function normalizePreviewHydrators(hydrators) {
    if (!hydrators) return [];
    if (typeof hydrators === "function") {
      return [{ name: "", fn: hydrators }];
    }
    if (hydrators instanceof Map) {
      return Array.from(hydrators.entries()).flatMap(function (entry) {
        const normalized = normalizeHydratorEntry(String(entry[0] || ""), entry[1]);
        return normalized ? [normalized] : [];
      });
    }
    if (Array.isArray(hydrators)) {
      return hydrators.flatMap(function (entry, index) {
        const normalized = normalizeHydratorEntry(String(index), entry);
        return normalized ? [normalized] : [];
      });
    }
    if (typeof hydrators === "object") {
      return Object.entries(hydrators).flatMap(function (entry) {
        const normalized = normalizeHydratorEntry(entry[0], entry[1]);
        return normalized ? [normalized] : [];
      });
    }
    return [];
  }

  function runPreviewHydratorEntry(root, entry, source) {
    if (!entry || typeof entry.fn !== "function") return;
    try {
      entry.fn(root, {
        name: entry.name || "",
        source: source || ""
      });
    } catch (_err) {}
  }

  // Slides may register before VIR mounts. Each site keeps its own extensions
  // when it gives up the document and another site takes over.
  export function createPreviewHydration(dataApi, bindTemplates) {
    const registered = new Map();

    function registerPreviewHydrator(name, fn) {
      if (typeof name === "string" && name && typeof fn === "function") {
        registered.set(name, fn);
      }
    }

    function hydrate(root, options) {
      if (!isHydratableRoot(root)) return false;
      const opts = { ...options, dataApi };
      if (opts.hydrate !== false) {
        const bind = typeof opts.templateBinder === "function" ? opts.templateBinder : bindTemplates;
        bind(root, opts);
        if (opts.inheritPageHydrators !== false) {
          registered.forEach((fn, name) => runPreviewHydratorEntry(root, { name, fn }, "registered"));
        }
        normalizePreviewHydrators(opts.hydrators).forEach(entry => runPreviewHydratorEntry(root, entry, "options"));
      }
      if (opts.renderMath !== false) renderBlueprintMath(root, opts);
      return true;
    }

    return { hydrate, registerPreviewHydrator };
  }

  // A loaded project can deliberately have no macros. Only an unloaded
  // source (null) may fall back to the enclosing document's prelude.
  export function projectTexPrelude(dataApi, explicit) {
    return explicit ?? dataApi?.readManifestTexPrelude?.() ?? null;
  }

  export function pageTexPrelude(id = "default") {
    const value = typeof window !== "undefined" && window.bpTexPreludeTable?.[id];
    return typeof value === "string" ? value : null;
  }

  function mathInput(source, prelude) {
    const macros = prelude?.trim();
    return macros ? macros + "\n" + source : source;
  }

  // KaTeX mutates macros for definitions, so allocate a fresh map per formula.
  function mathOptions(displayMode, output) {
    return { displayMode, output, throwOnError: false, trust: false, macros: {} };
  }

  export function renderFormula(katex, source, prelude, displayMode, output) {
    return katex.renderToString(mathInput(source, prelude), mathOptions(displayMode, output));
  }

  export function renderBlueprintMath(root, options) {
    if (!isHydratableRoot(root)) return;
    if (typeof katex !== "object" || !katex || typeof katex.render !== "function") return;
    const project = projectTexPrelude(options?.dataApi, options?.texPrelude);
    function renderAll(selector, displayMode) {
      for (const node of root.querySelectorAll(selector)) {
        if (node.getAttribute("data-bp-math-rendered") === "1") continue;
        const id = (node.getAttribute("data-bp-tex-prelude-id") || "").trim();
        // Named page macros belong to the host document, never a detached project.
        const scoped = project === null && id ? pageTexPrelude(id)
          : id === "default" ? project : null;
        const prelude = scoped ?? node.getAttribute("data-bp-tex-prelude") ?? "";
        try {
          katex.render(mathInput(node.textContent || "", prelude), node,
            mathOptions(displayMode, "htmlAndMathml"));
          node.setAttribute("data-bp-math-rendered", "1");
        } catch (_err) {
          // Keep the original source visible and allow a later retry.
        }
      }
    }
    renderAll(".bp_math.inline", false);
    renderAll(".bp_math.display", true);
  }
