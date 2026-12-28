export {};

declare global {
  interface Window {
    VersoBlueprint?: {
      slides?: Record<string, unknown>;
    };
    bpTexPreludeTable?: Record<string, string>;
    Reveal?: {
      on?: (event: string, fn: (event: { currentSlide?: Element }) => void) => void;
      off?: (event: string, fn: (event: { currentSlide?: Element }) => void) => void;
    };
  }

  const katex: {
    render: (tex: string, element: Element, options?: Record<string, unknown>) => void;
    renderToString?: (tex: string, options?: Record<string, unknown>) => string;
  };
}
