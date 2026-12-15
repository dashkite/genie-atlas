# Genie-Atlas Interfaces

This document defines the architectural boundaries for `@dashkite/genie-atlas`.
For complete signatures and configuration details, read [Reference](reference.md).

## Public Interface

The public interface contains the Genie preset entrypoint, exported helper functions, and the `genie.yaml` `atlas` configuration schema consumed by external projects.

- **Genie Preset Entrypoint (`src/index.coffee`)**:
  - [`default` (`preset`)](reference.md#preset): Registers `atlas:generate` (hooked via `Genie.after "build", "atlas:generate"`), `atlas:serve` (hooked via `Genie.before "test", "atlas:serve"`), and `atlas:stop` (hooked via `Genie.after "test", "atlas:stop"`). Reads `Genie.get "atlas"` merged over `src/defaults.yaml`. During `genie test`, `atlas:serve` binds an in-process CORS-enabled local HTTP module server on `127.0.0.1`, sets `process.env.ATLAS_URL`, and causes the subsequent `build` $\to$ `atlas:generate` pass to resolve all current-package and workspace/`node_modules` browser dependencies against `process.env.ATLAS_URL` while exposing `GET /import-map.json`.
  - [`resolveOrigin`](reference.md#resolveorigin): Resolves an explicit origin string or `drn:` URI (`options.origin ? configuration.provider`) using `@dashkite/drn` and `@dashkite/drn-sky` with `{ mode: process.env.mode ? "development", region: process.env.AWS_REGION ? "us-east-1", ...drnOptions }`, falling back to `{ type: "origin", name: "modules", namespace: "dashkite", tld: "com" }` via `DRN.resolve` for non-string inputs.
  - [`buildAtlasOptions`](reference.md#buildatlasoptions): Resolves the Sky origin, configures `"cdn@sky"` on `@dashkite/atlas`'s `Resolvers.Registry` when needed, and normalizes `{ entries, map }` for `@dashkite/masonry-atlas`.
  - [`generateImportMap`](reference.md#generateimportmap): Programmatic host-side API that resolves options (`entries` / `entry`, `cwd`, `source`, `origin`, `drn` / `{ mode, region }`, `strict`, `scope`, `root`, `resolvers`, `platform`, `conditions`, `external`, `map`), serializes `"cdn@sky"` configuration + `Atlas.generate`, and returns the generated `{ imports, scopes }` import map object.
- **Configuration Boundary (`genie.yaml` `atlas` block)**:
  - Accepts `target` / `targets`, `entries` / `entry`, `build`, `port` / `test.port`, `origin`, `drn`, `mode`, `region`, `strict`, `scope`, `root`, `cwd`, `source`, `platform`, `conditions`, `resolvers`, `external`, and `map`.

## Internal Interfaces

Internal interfaces represent boundaries between internal helpers and packaged YAML defaults (`src/configuration.yaml`, `src/defaults.yaml`).

- `stripTrailingSlash`: Normalizes resolved HTTP/HTTPS origin URLs by removing trailing slashes.
- `buildDrnOptions`: Combines top-level `mode` / `region` convenience options with `drn` overrides before passing context to `resolveOrigin`.
- `resolveEntries`: Resolves `options.entries`, single `options.entry`, or `src/defaults.yaml` `entries`.
- `configureSkyResolver`: Compares all effective Sky resolver fields (`origin`, `root`, `strict`, `scope`) against the currently registered `"cdn@sky"` resolver and re-registers a clean `Resolvers.Sky` instance whenever any effective field differs (including resets back to defaults).
- `buildMapOptions`: Constructs the `map` argument passed to `@dashkite/atlas`'s `generate` (defaulting `resolvers` to `@dashkite/atlas/presets/browser` and `platform` to `"browser"`).
- `resolveAtlasConfig`: Resolves `origin`, `cwd`, `entries`, and `map` asynchronously prior to entering the serialized `Resolvers.Registry` critical section.
- `serializeAtlas`: FIFO promise queue serializing `configureSkyResolver` + `Atlas.generate` / `@dashkite/masonry-atlas` execution so concurrent calls never race on global resolver state while recovering cleanly from rejected runs.
- `transform`: Masonry transform wrapper invoking `resolveLocalConfig` + `runWithSessionResolvers` when `atlas:serve` is active (during `genie test`) or `resolveAtlasConfig` + `configureSkyResolver` + `@dashkite/masonry-atlas` inside `serializeAtlas` during normal builds.
- **Local Test Server Module (`src/local.coffee`)**:
  - `withLocalResolvers`: Temporarily swaps `"cdn@sky"` on `Resolvers.Registry` (restored in `finally`) to emit `http://127.0.0.1:<port>/...` and `/__modules/<packageKey>/...` URLs (including intra-package `#` aliases and extensionless relative `scopes`) during `genie test`.
  - `startLocalServer` / `stopLocalServer`: Manages the unref'd `127.0.0.1` HTTP server serving `buildRoot` (`/`), package root (`/__app/`), discovered dependencies (`/__modules/`), and `GET /import-map.json` with CORS headers, `302` extensionless/directory redirects, UMD `pluralize.js` wrapping, and dual `Path.resolve` + `FS.realpath` containment.

## Boundary Evolution

Authors MAY adjust boundaries provided they update the Contract Triad in lockstep:
1. Code: Update `src/index.coffee` and `src/defaults.yaml` / `src/configuration.yaml`.
2. Tests: Update zero-mock assertions in `test/index.coffee`.
3. Documentation: Update both `docs/interfaces.md` and `docs/reference.md`.
