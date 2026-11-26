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

1. `genie-atlas` hooks `atlas:generate` after `build`, resolving `@dashkite/*` browser dependencies from `https://modules.dashkite.com` (`cdn@sky`) via `drn:origin/modules/dashkite/com` in `production` mode and third-party packages via `cdn@unpkg`.
2. Run the standard build command:

```bash
npx genie build
```

The generated `<script type="importmap">` element is inserted or updated inside `<head>` of each matched target HTML file.

## Targeting a Custom Sky Origin or Strict Validation

To resolve against a non-default Sky module CDN origin (or enforce strict `.sky/hashes.yaml` checks for `@dashkite/*` browser dependencies), set `origin`, `drn`, or `strict` in `genie.yaml`:

```yaml
atlas:
  target: "./build/browser/src/index.html"
  entries:
    - "./build/browser/src/index.js"
  origin: "drn:origin/modules/dashkite/com"
  drn:
    mode: "development"
    region: "us-east-1"
  strict: true
```

When `drn.mode` is omitted, `genie-atlas` always defaults `mode` to `"production"`, resolving `drn:origin/modules/dashkite/com` to `"https://modules.dashkite.com"` without AWS lookups.
