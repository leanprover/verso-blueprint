// Reproducible entry point for the lazily loaded browser React host bundle
// (`src/VersoBlueprint/Commands/blueprint-react-host.mjs`).
//
// Bundled with `node scripts/build-react-host.mjs` into a single minified ESM
// asset so static Blueprint sites and offline tests run React + VersoCast with
// zero CDN requests and zero bytes downloaded on initial static page load.

import * as React from "react";
import { createPortal } from "react-dom";
import { createRoot } from "react-dom/client";

// A server has no layout phase. Select once so hook order stays fixed.
const useBrowserLayoutEffect =
  typeof document === "undefined" ? React.useEffect : React.useLayoutEffect;

/**
 * Create VIR `react.*` host bindings backed by official React 19 + ReactDOM
 * with deterministic LIFO root teardown.
 *
 * Matches `lean-vir`'s `createBrowserReactHostBindings` contract.
 */
export function createReactHostBindings() {
  /** @type {Map<unknown, () => void>} */
  const disposables = new Map();

  function releaseRoot(root) {
    if (!disposables.has(root)) return;
    disposables.delete(root);
    root.unmount();
  }

  function registerRoot(root) {
    disposables.set(root, () => root.unmount());
    return root;
  }

  const hostBindings = {
    "react.root.create": (container) => registerRoot(createRoot(container)),
    "react.root.createWithPrefix": (container, identifierPrefix) =>
      registerRoot(createRoot(container, { identifierPrefix })),
    "react.root.renderNode": (root, node) => root.render(node),
    "react.root.unmount": (root) => releaseRoot(root),
    "react.node.createElement": (elementType, props, children) =>
      React.createElement(elementType, props, ...children),
    "react.portal.create": (children, container) => createPortal(children, container),
    "infoview.hover.portal": (node) => createPortal(node, document.body),
    "react.props.withData.make": (data) => ({ data }),
    "react.props.withData.get": (props) => props.data,
    "react.props.withData.children": (props) => props.children,
    "react.node.fragment": (props, children) =>
      React.createElement(React.Fragment, props, ...children),
    "react.syntheticEvent.nativeEvent": (event) => event.nativeEvent,
    "react.syntheticEvent.target": (event) => event.target,
    "react.syntheticEvent.currentTarget": (event) => event.currentTarget,
    "react.syntheticEvent.defaultPrevented": (event) => event.defaultPrevented,
    "react.syntheticEvent.preventDefault": (event) => event.preventDefault(),
    "react.syntheticEvent.stopPropagation": (event) => event.stopPropagation(),
    "react.useState": (initial) => React.useState(initial),
    "react.useReducer": (reducer, initial) => React.useReducer(reducer, initial),
    "react.useReducerWithInit": (reducer, initial, initialize) =>
      React.useReducer(reducer, initial, initialize),
    "react.useRef": (initial) => React.useRef(initial),
    "react.useId": () => React.useId(),
    "react.useMemo": (calculate, deps) => React.useMemo(calculate, deps),
    "react.useCallback": (callback, deps) => React.useCallback(callback, deps),
    "react.useContext": (context) => React.useContext(context),
    "react.useBrowserLayoutEffect": (setup, deps) => useBrowserLayoutEffect(setup, deps),
    "react.useEffect": (setup, deps) => React.useEffect(setup, deps),
    "react.ref.get": (ref) => ref.current,
    "react.ref.set": (ref, value) => {
      ref.current = value;
      return undefined;
    },
  };

  function dispose() {
    const entries = [...disposables.values()].reverse();
    disposables.clear();
    for (const fn of entries) {
      try {
        fn();
      } catch (_err) {}
    }
  }

  return { hostBindings, dispose };
}

/**
 * KaTeX formula leaf compatible with `VersoCast.Renderer.Renderers.mathComponent?`
 * (mirrors `verso-cast/js/katex.mjs`).
 *
 * Each formula evaluates `prelude` afresh against a fresh `macros: {}` map so
 * formula-local `\gdef` definitions never leak across formulas.
 */
export function createMathComponent(katex, { prelude = "" } = {}) {
  return function MathFormula({ source, children: _children, ...attributes }) {
    const displayMode = attributes["data-verso-math-mode"] === "display";
    const html = React.useMemo(
      () =>
        katex.renderToString(prelude ? `${prelude}\n${source}` : source, {
          displayMode,
          output: "htmlAndMathml",
          throwOnError: false,
          trust: false,
          macros: {},
        }),
      [source, displayMode],
    );
    return React.createElement("span", {
      ...attributes,
      dangerouslySetInnerHTML: { __html: html },
    });
  };
}

export { React, createRoot };
