  // Runtime-local diagnostics and fragment helpers.

  // VIR can rethrow any JavaScript value. Reading a message or coercing a
  // foreign object can itself throw. Failure views always need nonempty text.
  /** @param {unknown} value */
  export function failureMessage(value) {
    try {
      if (value != null && typeof value === "object" && "message" in value) {
        const message = value.message;
        if (typeof message === "string" && message.trim()) return message;
      }
      if (value != null) {
        const text = String(value);
        if (text.trim()) return text;
      }
    } catch {}
    return "Unknown error";
  }

  export function previewDebugEnabled() {
    try {
      return window.localStorage.getItem("bp-debug-preview") === "1";
    } catch (_err) {
      return false;
    }
  }

  export function previewDebug(eventName, payload) {
    if (!previewDebugEnabled()) return;
    try {
      console.log("[bp-preview]", eventName, payload || {});
    } catch (_err) {}
  }

  export function readHtml(entry) {
    if (typeof entry === "string") {
      return entry;
    }
    if (entry && typeof entry === "object" && typeof entry.html === "string") {
      return entry.html;
    }
    return "";
  }

  export function escapeHtml(text) {
    return String(text || "")
      .replaceAll("&", "&amp;")
      .replaceAll("<", "&lt;")
      .replaceAll(">", "&gt;")
      .replaceAll('"', "&quot;")
      .replaceAll("'", "&#39;");
  }
