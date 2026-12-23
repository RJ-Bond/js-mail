// eslint для мини-приложения: проверяется склеенный app.js (части из src/app/js/ — одна общая область),
// и приёмник src/hook/hook.js. Только правила, которые ловят настоящие ошибки, без оформления.
const browser = ["window", "document", "navigator", "location", "localStorage", "sessionStorage", "fetch", "URL", "URLSearchParams", "Blob", "File", "FileReader",
  "FormData", "Image", "Notification", "MutationObserver", "ResizeObserver", "IntersectionObserver", "requestAnimationFrame", "cancelAnimationFrame", "setTimeout", "clearTimeout",
  "setInterval", "clearInterval", "getComputedStyle", "matchMedia", "history", "screen", "console", "alert", "confirm", "prompt", "atob", "btoa", "crypto", "performance", "Event",
  "CustomEvent", "KeyboardEvent", "Node", "HTMLElement", "DOMParser", "XMLSerializer", "TextEncoder", "TextDecoder", "AbortController", "Intl", "caches", "indexedDB", "self", "clients", "WebSocket",
  "EventSource", "PublicKeyCredential", "queueMicrotask", "structuredClone", "visualViewport", "innerWidth", "innerHeight", "devicePixelRatio", "open", "print", "XMLHttpRequest", "NodeFilter", "CSS", "scrollTo", "scrollBy"];
const node = ["require", "module", "process", "Buffer", "__dirname", "console", "setTimeout", "clearTimeout", "setInterval", "clearInterval", "URL", "URLSearchParams", "TextEncoder", "TextDecoder", "AbortController", "fetch", "queueMicrotask", "structuredClone"];
const g = (l) => Object.fromEntries(l.map((x) => [x, "readonly"]));
const rules = {
  "no-undef": "error", "no-redeclare": "error", "no-dupe-keys": "error", "no-dupe-args": "error", "no-dupe-else-if": "error", "no-duplicate-case": "error",
  "no-unreachable": "error", "no-unsafe-finally": "error", "no-self-assign": "error", "no-self-compare": "error", "no-const-assign": "error", "no-func-assign": "error",
  "use-isnan": "error", "valid-typeof": "error", "no-unused-vars": ["error", { vars: "local", args: "none", caughtErrors: "none" }], "no-cond-assign": ["error", "except-parens"],
  "no-sparse-arrays": "error", "no-unsafe-negation": "error", "no-loss-of-precision": "error", "no-constant-binary-expression": "error",
};
export default [
  { files: ["**/app.bundle.js"], languageOptions: { ecmaVersion: 2023, sourceType: "script", globals: g(browser) }, rules },
  { files: ["**/hook.js"], languageOptions: { ecmaVersion: 2023, sourceType: "commonjs", globals: g(node) }, rules },
];
