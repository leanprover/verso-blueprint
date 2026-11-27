// The parts of one Blueprint node (its statement, its proof and its Lean code)
// render as separate blocks. When they sit together on the page, each directly
// after the last and all carrying the same `data-bp-owner`, they are joined into
// one card: the earlier part continues into the next. Parts placed elsewhere, or
// after another node's block, stay cards of their own. CSS cannot compare two
// elements' labels, so the page marks the joins.
//
// A statement's realizations section renders right after the statement. Before
// joining, it moves to the end of its node's run of parts, so the card ends with
// it instead of separating the statement from its proof.

const partSelector = ".bp_wrapper[data-bp-owner]";
const trailingPartSelector = ".bp_realizations_wrapper[data-bp-owner]";

function sameOwner(a, b) {
  return a instanceof Element && a.matches(partSelector) &&
    a.getAttribute("data-bp-owner") === b.getAttribute("data-bp-owner");
}

function moveTrailingParts(scope) {
  scope.querySelectorAll(trailingPartSelector).forEach(function (part) {
    let last = part;
    while (sameOwner(last.nextElementSibling, part)) last = last.nextElementSibling;
    if (last !== part) last.after(part);
  });
}

export function joinBlockParts(root) {
  const scope = root instanceof Element || root instanceof Document ? root : document;
  moveTrailingParts(scope);
  scope.querySelectorAll(partSelector).forEach(function (part) {
    const previous = part.previousElementSibling;
    if (!(previous instanceof Element) || !previous.matches(partSelector)) return;
    if (previous.getAttribute("data-bp-owner") !== part.getAttribute("data-bp-owner")) return;
    previous.classList.add("bp_part_continues");
    part.classList.add("bp_part_joined");
  });
}

export function startBlockParts() {
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", function () { joinBlockParts(document); });
  } else {
    joinBlockParts(document);
  }
}

export default { joinBlockParts, startBlockParts };
