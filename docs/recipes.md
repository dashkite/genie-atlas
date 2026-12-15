# Recipes

This document provides task-oriented guides for working with the `@dashkite/genie-atlas` preset.

## Generating Import Maps for a Build

To inject an import map into your browser HTML shell after every `npx genie build`, configure the `atlas` section in `genie.yaml`:

```yaml
atlas:
  target: "./build/browser/src/index.html"
  entries:
    - "./build/browser/src/index.js"
```

1. `genie-atlas` hooks `atlas:generate` after `build`, resolving `@dashkite/*` browser dependencies (`cdn@sky`) via `drn:origin/modules/dashkite/com` with `{ mode: process.env.mode ? "development", region: process.env.AWS_REGION ? "us-east-1", ...drn }` (for example, `https://modules-<address>.dashkite.com` in `development` mode or `https://modules.dashkite.com` when `mode=production`) and third-party packages via `cdn@unpkg`.
2. Run the standard build command:

```bash
npx genie build
```

The generated `<script type="importmap">` element is inserted or updated inside `<head>` of each matched target HTML file.

## Targeting a Custom Sky Origin, Production Mode, or Strict Validation

To resolve against `production` mode (`https://modules.dashkite.com` without AWS lookups), target a non-default Sky module CDN origin, or enforce strict `.sky/hashes.yaml` checks for `@dashkite/*` browser dependencies, set `origin`, `drn`, or `strict` in `genie.yaml`:

```yaml
atlas:
  target: "./build/browser/src/index.html"
  entries:
    - "./build/browser/src/index.js"
  origin: "drn:origin/modules/dashkite/com"
  drn:
    mode: "production"
    region: "us-east-1"
  strict: true
```

When `drn.mode` or `drn.region` are omitted, `genie-atlas` defaults the DRN context to `{ mode: process.env.mode ? "development", region: process.env.AWS_REGION ? "us-east-1" }` (matching `@dashkite/genie-drn`). You can also override the environment directly with `mode=production npx genie build` or specify a literal HTTP/HTTPS `origin` URL.

## Generating Import Maps Programmatically

Host-side tools (such as deployment pipelines staging `import-map.json` artifacts) can invoke [`generateImportMap`](reference.md#generateimportmap) directly without defining Genie tasks or reading an HTML target:

```coffee
import { generateImportMap } from "@dashkite/genie-atlas"

importMap = await generateImportMap
  cwd: "/path/to/package"
  source: "build/browser/src"
  entries: [ "./index.js" ]
  drn:
    mode: "production"
    region: "us-east-1"
  resolvers: [ "application", "cdn@sky", "cdn@esm" ]
  strict: true
```

Concurrent calls to `generateImportMap` are automatically serialized around `"cdn@sky"` registration and `Atlas.generate`, so separate callers targeting different modes, origins, roots, or scopes never interfere with one another.

## Running Offline Browser Tests (`genie test`)

When `@dashkite/genie-atlas` is listed in `devDependencies`, running `pnpm test` (`npx genie test`) automatically starts `atlas:serve` before `build` $\to$ `atlas:generate` and exposes `process.env.ATLAS_URL` to the test runner:

- **Headless module runner suites**: Set `atlas.target: []` and `atlas.entries: ["./build/browser/test/client/index.js"]` in `genie.yaml` and navigate `@dashkite/mimic` directly to `"#{process.env.ATLAS_URL}/__runner?entry=/test/client/index.js"`.
- **Static / Pug HTML suites**: Configure `atlas.build`, `atlas.target`, and `atlas.entries` in `genie.yaml` and navigate `@dashkite/mimic` directly to `"#{process.env.ATLAS_URL}/test/..."`.
- **Dynamic in-memory HTML suites**: Set `atlas.target: []` and `atlas.entries` in `genie.yaml`, fetch `"#{process.env.ATLAS_URL}/import-map.json"`, and inject `<script type="importmap">` into each generated HTML page.
