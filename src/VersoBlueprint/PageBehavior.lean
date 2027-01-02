/- 
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: Emilio J. Gallego Arias
-/

module

public import Lean

public section

namespace Informal.PageBehavior

structure JsConfig where
  proofHider : Bool := false
  hashReveal : Bool := false
  tocToggle : Bool := false
  anchorLinks : Bool := false
deriving Inhabited, Repr

private def jsTemplate : String := r##"(function () {
  const targetClass = "bp_decl_target";
  const targetBlockClass = "bp_decl_target_block";
  const tocCollapsedKey = "bp-toc-collapsed";
  const enableProofHider = __BP_ENABLE_PROOF_HIDER__;
  const enableHashReveal = __BP_ENABLE_HASH_REVEAL__;
  const enableTocToggle = __BP_ENABLE_TOC_TOGGLE__;
  const enableAnchorLinks = __BP_ENABLE_ANCHOR_LINKS__;

  function readTocCollapsed() {
    try {
      return window.localStorage.getItem(tocCollapsedKey) === "1";
    } catch (_) {
      return false;
    }
  }

  if (enableTocToggle && readTocCollapsed() && document.documentElement) {
    document.documentElement.classList.add("bp-toc-collapsed");
  }

  function installTocToggle() {
    const toc = document.getElementById("toc");
    const header = document.querySelector("header");
    if (!toc || !header || header.querySelector(".bp-toc-toggle, .toc-toggle-btn")) return;
    const host = header.querySelector(".header-logo-wrapper") || header;
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "bp-toc-toggle";
    btn.setAttribute("aria-controls", "toc");
    btn.innerHTML =
      '<svg viewBox="0 0 16 16" aria-hidden="true" focusable="false" fill="none" ' +
      'stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round">' +
      '<path class="bp-toc-toggle-pane" d="M3.5 2.5H6v11H3.5a2 2 0 0 1-2-2v-7a2 2 0 0 1 2-2z" ' +
      'fill="currentColor" fill-opacity="0.16" stroke="none"/>' +
      '<rect x="1.5" y="2.5" width="13" height="11" rx="2"/>' +
      '<line x1="6" y1="2.5" x2="6" y2="13.5"/>' +
      '<path class="bp-toc-toggle-arrow-hide" d="M11.25 6l-2 2 2 2"/>' +
      '<path class="bp-toc-toggle-arrow-show" d="M9.5 6l2 2-2 2"/></svg>';

    function syncButton(collapsed) {
      const label = collapsed ? "Show table of contents" : "Hide table of contents";
      btn.setAttribute("aria-expanded", collapsed ? "false" : "true");
      btn.setAttribute("aria-label", label);
      btn.title = label;
    }

    function setTocCollapsed(collapsed, persist) {
      document.documentElement.classList.toggle("bp-toc-collapsed", collapsed);
      syncButton(collapsed);
      if (persist) {
        try {
          if (collapsed) {
            window.localStorage.setItem(tocCollapsedKey, "1");
          } else {
            window.localStorage.removeItem(tocCollapsedKey);
          }
        } catch (_) {}
      }
      window.dispatchEvent(new Event("resize"));
    }

    syncButton(document.documentElement.classList.contains("bp-toc-collapsed"));
    btn.addEventListener("click", function () {
      setTocCollapsed(!document.documentElement.classList.contains("bp-toc-collapsed"), true);
    });
    window.addEventListener("storage", function (ev) {
      if (ev.key === tocCollapsedKey) {
        setTocCollapsed(ev.newValue === "1", false);
      }
    });
    host.insertBefore(btn, host.firstChild);
  }

  function copyText(text) {
    if (navigator.clipboard && window.isSecureContext) {
      return navigator.clipboard.writeText(text);
    }
    return new Promise(function (resolve, reject) {
      const area = document.createElement("textarea");
      area.value = text;
      area.setAttribute("readonly", "");
      area.style.position = "fixed";
      area.style.opacity = "0";
      document.body.appendChild(area);
      area.select();
      let copied = false;
      try { copied = document.execCommand("copy"); } catch (_) {}
      area.remove();
      if (copied) { resolve(); } else { reject(); }
    });
  }

  let anchorStatusRegion = null;

  function flashAnchorLink(link, text) {
    link.setAttribute("data-bp-feedback", text);
    link.classList.add("bp_anchor_link_copied");
    if (anchorStatusRegion) {
      anchorStatusRegion.textContent = text;
    }
    window.clearTimeout(link._bpCopyTimer);
    link._bpCopyTimer = window.setTimeout(function () {
      link.classList.remove("bp_anchor_link_copied");
      link.removeAttribute("data-bp-feedback");
      if (anchorStatusRegion) {
        anchorStatusRegion.textContent = "";
      }
    }, 1600);
  }

  function statementDisplayName(wrapper) {
    const caption = wrapper.querySelector(":scope > .bp_heading .bp_caption, :scope > summary.bp_heading .bp_caption");
    const number = wrapper.querySelector(":scope > .bp_heading .bp_label, :scope > summary.bp_heading .bp_label");
    const parts = [
      caption && caption.textContent ? caption.textContent.trim() : "",
      number && number.textContent ? number.textContent.trim() : ""
    ].filter(Boolean);
    return parts.join(" ") || "this statement";
  }

  function installAnchorLinks() {
    const wrappers = document.querySelectorAll(
      ".bp_wrapper[id]:not(.bp_kind_proof_wrapper):not(.bp_code_panel_wrapper)"
    );
    if (wrappers.length === 0) return;
    if (!anchorStatusRegion) {
      anchorStatusRegion = document.createElement("div");
      anchorStatusRegion.className = "bp_anchor_status";
      anchorStatusRegion.setAttribute("role", "status");
      document.body.appendChild(anchorStatusRegion);
    }
    wrappers.forEach(function (wrapper) {
      if (!(wrapper instanceof HTMLElement)) return;
      if (wrapper.closest(".bp_preview_panel")) return;
      const row = wrapper.querySelector(
        ":scope > .bp_heading .bp_heading_title_row_statement, :scope > summary.bp_heading .bp_heading_title_row_statement"
      );
      if (!row || row.closest("a") || row.querySelector(".bp_anchor_link, .bp-share-link")) return;
      // Build an absolute URL so pages carrying `<base href>` do not resolve `#id` to the site root.
      const url = window.location.origin + window.location.pathname + window.location.search +
        "#" + encodeURIComponent(wrapper.id);
      const label = "Copy link to " + statementDisplayName(wrapper);
      const link = document.createElement("a");
      link.className = "bp_anchor_link";
      link.href = url;
      link.title = label;
      link.setAttribute("aria-label", label);
      link.innerHTML =
        '<svg viewBox="0 0 16 16" aria-hidden="true" focusable="false" fill="none" ' +
        'stroke="currentColor" stroke-width="1.5" stroke-linecap="round">' +
        '<path d="M6.6 9.4l2.8-2.8"/>' +
        '<path d="M7.3 4.7l1.1-1.1a2.6 2.6 0 0 1 3.7 3.7l-1.1 1.1"/>' +
        '<path d="M8.7 11.3l-1.1 1.1a2.6 2.6 0 0 1-3.7-3.7l1.1-1.1"/></svg>';
      link.addEventListener("click", function (ev) {
        if (ev.button !== 0 || ev.metaKey || ev.ctrlKey || ev.shiftKey || ev.altKey) return;
        ev.preventDefault();
        ev.stopPropagation();
        try {
          window.history.replaceState(null, "", url);
        } catch (_) {}
        copyText(url).then(
          function () { flashAnchorLink(link, "Link copied"); },
          function () { flashAnchorLink(link, "Copy from address bar"); }
        );
      });
      row.appendChild(link);
    });
  }

  function installProofHider() {
    const blocks = document.querySelectorAll("details.bp_code_block code.hl.lean.block");
    const declKeywords = new Set(["theorem", "lemma", "corollary", "example"]);
    const commandStartKeywords = new Set([
      "theorem", "lemma", "corollary", "example", "def", "abbrev", "instance",
      "axiom", "constant", "opaque", "inductive", "structure", "class", "namespace",
      "section", "end", "open", "local", "attribute", "set_option", "variable",
      "variables", "notation", "infix", "infixl", "infixr", "prefix", "postfix",
      "macro", "syntax", "elab", "initialize", "mutual"
    ]);

    function locateTextPosition(rootNode, absIndex) {
      const walker = document.createTreeWalker(rootNode, NodeFilter.SHOW_TEXT);
      let seen = 0;
      while (true) {
        const node = walker.nextNode();
        if (!node) break;
        const len = node.nodeValue ? node.nodeValue.length : 0;
        if (absIndex <= seen + len) {
          return { node, offset: absIndex - seen };
        }
        seen += len;
      }
      return null;
    }

    function toggleProof(toggleNode, proofTail, gapNode) {
      const hidden = proofTail.classList.toggle("bp-proof-tail-hidden");
      toggleNode.classList.toggle("bp-proof-open", !hidden);
      toggleNode.setAttribute("aria-expanded", hidden ? "false" : "true");
      if (gapNode) {
        gapNode.classList.toggle("bp-proof-gap-hidden", !hidden);
      }
    }

    function absIndexBeforeElement(rootNode, el) {
      const r = document.createRange();
      r.setStart(rootNode, 0);
      r.setEndBefore(el);
      return r.toString().length;
    }

    function lineIndent(text, idx) {
      const lastNl = text.lastIndexOf("\n", Math.max(0, idx - 1));
      const lineStart = lastNl + 1;
      let i = lineStart;
      while (i < idx && text[i] === " ") i++;
      return i - lineStart;
    }

    function isFirstTokenOnLine(text, idx) {
      const lastNl = text.lastIndexOf("\n", Math.max(0, idx - 1));
      const lineStart = lastNl + 1;
      return /^[ \t]*$/.test(text.slice(lineStart, idx));
    }

    function isCommandStartText(tokText) {
      if (!tokText) return false;
      if (tokText[0] === "#") return true;
      return commandStartKeywords.has(tokText);
    }

    blocks.forEach((block) => {
      if (!(block instanceof HTMLElement)) return;
      const details = block.closest("details.bp_code_block");
      if (details instanceof HTMLElement && details.dataset.bpProofFold === "off") return;
      if (block.dataset.bpProofHider === "1") return;
      block.dataset.bpProofHider = "1";

      const text = block.textContent || "";
      if (!text) return;

      const tokenNodes = Array.from(block.querySelectorAll(".token"));
      const keywordNodes = Array.from(block.querySelectorAll(".keyword.token"));

      const allTokens = tokenNodes.map((el) => {
        const tokText = (el.textContent || "").trim();
        const start = absIndexBeforeElement(block, el);
        const end = start + (el.textContent || "").length;
        const firstOnLine = isFirstTokenOnLine(text, start);
        const indent = lineIndent(text, start);
        return { el, tokText, start, end, firstOnLine, indent };
      });

      const commandStarts = allTokens.filter((t) =>
        t.firstOnLine && isCommandStartText(t.tokText)
      );

      const keywordTokens = keywordNodes.map((el) => {
        const tokText = (el.textContent || "").trim();
        const start = absIndexBeforeElement(block, el);
        const end = start + (el.textContent || "").length;
        const indent = lineIndent(text, start);
        return { el, tokText, start, end, indent };
      });

      const declStarts = keywordTokens.filter((t) => declKeywords.has(t.tokText));
      if (declStarts.length === 0) return;

      const segments = [];
      for (const decl of declStarts) {
        const boundary = commandStarts.find((c) =>
          c.start > decl.start && c.indent <= decl.indent
        );
        const segmentEnd = boundary ? boundary.start : text.length;
        if (segmentEnd <= decl.start) continue;
        const byTok = keywordTokens.find((t) =>
          t.tokText === "by" && t.start > decl.start && t.end <= segmentEnd
        );
        if (!byTok) continue;
        let hideStart = byTok.end;
        if (hideStart >= segmentEnd) continue;
        const gapText = text.slice(hideStart, segmentEnd).includes("\n") ? "\n" : "";
        segments.push({
          byEl: byTok.el,
          byStart: byTok.start,
          byEnd: byTok.end,
          hideStart,
          hideEnd: segmentEnd,
          gapText
        });
      }
      if (segments.length === 0) return;

      for (let i = segments.length - 1; i >= 0; i--) {
        const seg = segments[i];
        const hideStartPos = locateTextPosition(block, seg.hideStart);
        const hideEndPos = locateTextPosition(block, seg.hideEnd);
        if (!hideStartPos || !hideEndPos) continue;
        const hideRange = document.createRange();
        hideRange.setStart(hideStartPos.node, hideStartPos.offset);
        hideRange.setEnd(hideEndPos.node, hideEndPos.offset);
        const fragment = hideRange.extractContents();
        if (!fragment.textContent || fragment.textContent.length === 0) continue;

        const proofTail = document.createElement("span");
        proofTail.className = "bp-proof-tail bp-proof-tail-hidden";
        proofTail.appendChild(fragment);
        hideRange.insertNode(proofTail);
        let gapNode = null;
        if (seg.gapText) {
          gapNode = document.createElement("span");
          gapNode.textContent = seg.gapText;
          proofTail.parentNode.insertBefore(gapNode, proofTail);
        }

        const toggle = seg.byEl;
        if (!(toggle instanceof HTMLElement)) continue;
        toggle.classList.add("bp-proof-by-toggle");
        toggle.tabIndex = 0;
        toggle.setAttribute("role", "button");
        toggle.setAttribute("aria-expanded", "false");
        toggle.setAttribute("aria-label", "Toggle proof");
        toggle.addEventListener("click", function () {
          toggleProof(toggle, proofTail, gapNode);
        });
        toggle.addEventListener("keydown", function (ev) {
          if (!(ev instanceof KeyboardEvent)) return;
          if (ev.key !== "Enter" && ev.key !== " ") return;
          ev.preventDefault();
          toggleProof(toggle, proofTail, gapNode);
        });
      }
    });
  }

  function openDetailsAncestors(elem) {
    let cur = elem;
    while (cur) {
      if (cur.tagName === "DETAILS") {
        cur.setAttribute("open", "open");
      }
      cur = cur.parentElement;
    }
  }

  function resolveHashTarget(id) {
    const direct = document.getElementById(id);
    if (direct) return direct;
    if (typeof CSS === "undefined" || typeof CSS.escape !== "function") return null;
    const escaped = CSS.escape(id);
    // Allow short `#<label>` fragment links to resolve to their statement card.
    return (
      document.querySelector(
        '.bp_wrapper:not(.bp_kind_proof_wrapper):not(.bp_code_panel_wrapper)[data-bp-owner="' + escaped + '"]'
      ) ||
      document.querySelector('.bp_wrapper[data-bp-owner="' + escaped + '"]')
    );
  }

  function revealDeclFromHash() {
    const hash = window.location.hash;
    if (!hash || hash.length < 2) return;
    let id;
    try {
      id = decodeURIComponent(hash.slice(1));
    } catch (_) {
      return;
    }
    const target = resolveHashTarget(id);
    if (!target) return;
    openDetailsAncestors(target);
    document.querySelectorAll("." + targetClass).forEach((el) => el.classList.remove(targetClass));
    document.querySelectorAll("." + targetBlockClass).forEach((el) => el.classList.remove(targetBlockClass));
    target.classList.remove(targetClass);
    void target.offsetWidth;
    target.classList.add(targetClass);
    const block = target.closest("code.hl.lean.block, pre.hl.lean, .example-file");
    if (block) {
      block.classList.remove(targetBlockClass);
      void block.offsetWidth;
      block.classList.add(targetBlockClass);
    }
    target.scrollIntoView({
      block: target.classList.contains("bp_wrapper") ? "start" : "center",
      inline: "nearest",
      behavior: "smooth"
    });
  }

  function initPageBehavior() {
    if (enableTocToggle) installTocToggle();
    if (enableAnchorLinks) installAnchorLinks();
    if (enableProofHider) installProofHider();
    if (enableHashReveal) revealDeclFromHash();
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", initPageBehavior);
  } else {
    initPageBehavior();
  }

  if (enableHashReveal) {
    window.addEventListener("hashchange", revealDeclFromHash);
    document.addEventListener("click", function (ev) {
      if (ev.defaultPrevented) return;
      const target = ev.target;
      if (!(target instanceof Element)) return;
      const a = target.closest("a[href]");
      // Following a link to the address already shown fires no `hashchange`. `href` is
      // resolved against the page's `<base>`, unlike the attribute.
      if (!a || a.href !== window.location.href) return;
      setTimeout(revealDeclFromHash, 0);
    });
  }
})();"##

private def boolLit (b : Bool) : String :=
  if b then "true" else "false"

def js (cfg : JsConfig := {}) : String :=
  (((jsTemplate.replace "__BP_ENABLE_PROOF_HIDER__" (boolLit cfg.proofHider)).replace
    "__BP_ENABLE_HASH_REVEAL__" (boolLit cfg.hashReveal)).replace
    "__BP_ENABLE_TOC_TOGGLE__" (boolLit cfg.tocToggle)).replace
    "__BP_ENABLE_ANCHOR_LINKS__" (boolLit cfg.anchorLinks)

def jsInteractive : String :=
  js { proofHider := true, hashReveal := true, tocToggle := true, anchorLinks := true }

end Informal.PageBehavior
