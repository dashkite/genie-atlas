# Technical Notes

This document describes architectural decisions and internal mechanics of `@dashkite/genie-atlas`.

### Browser Preset & `cdn@sky` Integration

`@dashkite/genie-atlas` delegates import map generation to `@dashkite/atlas` using `@dashkite/atlas/presets/browser` (`["application", "cdn@sky", "local@default", "cdn@unpkg"]`) and `platform: "browser"`. Prioritizing `cdn@sky` ahead of `local@default` and `cdn@unpkg` ensures that `@dashkite/*` browser dependencies with `.sky/hashes.yaml` manifests resolve to their per-file content-hashed URLs on the Sky module CDN while third-party `node_modules` packages fall back to `cdn@unpkg`.

### Runtime `drn:` Origin Resolution

`src/configuration.yaml` specifies `provider: drn:origin/modules/dashkite/com`, and `genie-atlas/genie.yaml` sets `drn: glob: []` so `genie-drn` does not rewrite `src/configuration.yaml` with build-machine development URLs when `@dashkite/genie-atlas` itself is compiled.

Instead, `resolveOrigin` resolves `options.origin ? configuration.provider` at `atlas:generate` execution time via `@dashkite/drn` and `@dashkite/drn-sky`, defaulting the DRN context to `{ mode: process.env.mode ? "development", region: process.env.AWS_REGION ? "us-east-1", ...drnOptions }` (matching `@dashkite/genie-drn`). In `development` mode, `drn:origin/modules/dashkite/com` resolves via `@dashkite/drn-sky` using the account's `sky-<hash>` drive bucket; in `production` mode (via `process.env.mode` or `options.drn`), it resolves deterministically to `"https://modules.dashkite.com"` with zero AWS network calls. `configureSkyResolver` computes the effective `origin`, `root` (`Path.resolve(options.root ? cwd)`), `strict` (`false` default), and `scope` (`"@dashkite"` default), compares all four fields against the currently registered `"cdn@sky"` resolver, and re-registers a fresh `Resolvers.Sky` instance whenever any field differs—preventing `origin`, `root`, `strict`, or `scope` overrides from leaking into subsequent default runs.

### Masonry Transformation Pipeline

`atlas:generate` is defined as a lazy Masonry pipeline (`M.glob` $\to$ `M.read` $\to$ `M.tr` $\to$ `M.write`). Wrapping `@dashkite/masonry-atlas` inside `transform` ensures options are resolved only when `atlas:generate` is invoked, passing the `{ entries, map }` object expected by `@dashkite/masonry-atlas`.

### Serialized Programmatic Generation & Global Registry Isolation

`@dashkite/atlas` maintains global resolver instances in `Resolvers.Registry` (including `"cdn@sky"`, whose `origin`, `root`, `strict`, `scope`, and per-run `@activeBaseDir` state are mutated during `configureSkyResolver` and `Atlas.generate`, as well as `"cdn@esm"`, which tracks `@activeBaseDir`).

To keep concurrent `generateImportMap(options)` calls and multi-target `atlas:generate` runs race-free:
1. `resolveAtlasConfig` completes asynchronous `resolveOrigin` work first so independent DRN lookups do not block the resolver lock.
2. Both `generateImportMap` and `transform` wrap `configureSkyResolver` + `Atlas.generate` (or `@dashkite/masonry-atlas`) inside `serializeAtlas`, a FIFO promise queue that catches errors on the queue continuation chain (`next.catch -> return`) so a single failing run (such as `strict: true` rejecting a missing `.sky/hashes.yaml`) propagates its rejection to its caller without poisoning subsequent queued calls.
