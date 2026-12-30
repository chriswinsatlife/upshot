import { tanstackConfig } from "@tanstack/eslint-config";

export default [
  // Generated output: build artifacts, binding types, the route tree.
  { ignores: [".cloudflare/**", "dist/**", "src/routeTree.gen.ts"] },
  // Kobra components installed by the shadcn CLI.
  { ignores: ["src/kobra/**"] },
  ...tanstackConfig,
];
