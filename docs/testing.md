# Testing

This document outlines the testing strategy for `@dashkite/genie-atlas`.

## General Approach

The zero-mock test suite in `test/index.coffee` exercises real `@dashkite/genie`, `@dashkite/drn`, `@dashkite/drn-sky`, `@dashkite/masonry`, `@dashkite/masonry-atlas`, and `@dashkite/atlas` integrations over temporary fixture directories on disk:

- **Task Registration & Lifecycle Hook**: Verifies `preset(Genie)` defines `atlas:generate` and hooks it via `Genie.after "build", "atlas:generate"`.
- **DRN Production-Mode Resolution**: Verifies `configuration.provider` (`"drn:origin/modules/dashkite/com"`), `resolveOrigin(undefined, { mode: "production" })`, and `process.env.mode = "production"` all resolve to `"https://modules.dashkite.com"` without AWS lookups, and strips trailing slashes on literal HTTP/HTTPS origins.
- **Non-String Fallback DRN Resolution**: Verifies non-string inputs (`false`, `42`, `{}`) resolve `{ type: "origin", name: "modules", namespace: "dashkite", tld: "com" }` via `DRN.resolve` using `{ mode: process.env.mode ? "development", region: process.env.AWS_REGION ? "us-east-1", ...drnOptions }`.
- **Default DRN Context & Precedence**: Verifies via a registered `@dashkite/drn` test resolver (`DRN.encode { type: "test:origin", name: "modules" }`) that `resolveOrigin` defaults to `{ mode: "development", region: "us-east-1" }` when `process.env.mode` and `process.env.AWS_REGION` are unset, reads `process.env.mode` and `process.env.AWS_REGION` when present, and gives explicit `drnOptions` highest precedence.
- **End-to-End HTML Import Map Injection**: Builds a temporary fixture containing a `@dashkite/*` browser package (`.sky/hashes.yaml`, relative `./` import, `#` subpath import) alongside a third-party `node_modules` dependency, executes `atlas:generate` in both explicit `production` mode (`drn: { mode: "production" }`) and default `development` / `us-east-1` context, and parses the resulting `<script type="importmap">` in `index.html`.
- **Custom Origin & Option Reset Isolation**: Verifies custom `DRN.encode` origins and `{ origin: productionOrigin (or omitted), strict: true, scope: "@custom", root }` overrides update `"cdn@sky"` cleanly and subsequent default runs in distinct fixtures reset `origin` (`"https://modules.dashkite.com"` under `mode=production`), `strict` (`false`), `scope` (`"@dashkite"`), and `root` (`cwd`) without state leakage.
- **Programmatic `generateImportMap` (DRN & Top-Level Mode)**: Verifies `generateImportMap` generates identical `{ imports, scopes }` maps directly from disk fixtures for both `drn: { mode: "production" }` and top-level `{ mode: "production", region: "us-east-1" }`.
- **Custom `entries`/`entry`, `source`, `platform`, `conditions`, and `strict` Validation**: Verifies `generateImportMap` resolves `entry` relative to `Path.resolve(cwd, source)`, forwards `platform` and `conditions`, and throws under `strict: true` when a `@dashkite/*` browser dependency lacks `.sky/hashes.yaml`.
- **CJS `cdn@esm` Package Resolution via `@dashkite/atlas`**: Verifies `generateImportMap` with `resolvers: ["application", "cdn@sky", "cdn@esm"]` resolves CJS main packages (`pluralize@8.0.0` $\to$ `https://esm.sh/pluralize@8.0.0`) and CJS subpath modules (`cjs-helper/lib/format` $\to$ `https://esm.sh/cjs-helper@1.2.3/lib/format`) alongside `cdn@sky` packages.
- **Concurrent `generateImportMap` Serialization**: Launches concurrent `generateImportMap` calls via `Promise.all` with distinct `origin`, `scope`, `root`, `cwd`, and failing `strict: true` options, confirming zero cross-run state leakage and clean queue recovery after errors.
- **Lifecycle `test` Hook (`atlas:serve` / `atlas:stop`) & Local Module Server**: Verifies `Genie.run "test"` starts the `127.0.0.1` HTTP server, populates `process.env.ATLAS_URL` during `test` and restores it afterward, injects local `http://127.0.0.1:<port>` import maps into HTML targets (and warms `GET /import-map.json` when `target: []`), serves `buildRoot`, `/__app/`, and `/__modules/` files with CORS headers, wraps `pluralize.js` UMD shims, emits `302` redirects for extensionless relative modules, returns `204` for missing `/favicon.ico`, and enforces `400`/`403`/`404` URI and symlink/path containment.

## Running Tests and Lint

```bash
pnpm test
npx genie lint
```
