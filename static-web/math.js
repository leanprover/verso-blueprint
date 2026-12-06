document.addEventListener("DOMContentLoaded", () => {
    if (typeof katex !== "object" || katex === null || typeof katex.render !== "function") return;
    const resolvePrelude = (node) => {
        const table =
            window.bpTexPreludeTable && typeof window.bpTexPreludeTable === "object"
                ? window.bpTexPreludeTable
                : {};
        const preludeId = (node.getAttribute("data-bp-tex-prelude-id") || "").trim();
        if (preludeId && typeof table[preludeId] === "string") {
            return table[preludeId].trim();
        }
        const fallback = (node.getAttribute("data-bp-tex-prelude") || "").trim();
        return fallback;
    };
    const renderMath = (node, displayMode) => {
        const tex = node.textContent || "";
        const prelude = resolvePrelude(node);
        const renderInput = prelude ? `${prelude}\n${tex}` : tex;
        try {
            katex.render(renderInput, node, { throwOnError: false, displayMode });
            node.setAttribute("data-bp-math-rendered", "1");
        } catch (_err) {}
    };
    for (const m of document.querySelectorAll(".bp_math.inline")) {
        if (m.getAttribute("data-bp-math-rendered") === "1") continue;
        renderMath(m, false);
    }
    for (const m of document.querySelectorAll(".bp_math.display")) {
        if (m.getAttribute("data-bp-math-rendered") === "1") continue;
        renderMath(m, true);
    }
});
