# Technical Notes

This document describes architectural decisions and internal mechanics of `@dashkite/genie-atlas`.

### Browser Preset & `cdn@sky` Integration

`@dashkite/genie-atlas` delegates import map generation to `@dashkite/atlas` using `@dashkite/atlas/presets/browser` (`["application", "cdn@sky", "local@default", "cdn@unpkg"]`) and `platform: "browser"`. Prioritizing `cdn@sky` ahead of `local@default` and `cdn@unpkg` ensures that `@dashkite/*` browser dependencies with `.sky/hashes.yaml` manifests resolve to their per-file content-hashed URLs on the Sky module CDN while third-party `node_modules` packages fall back to `cdn@unpkg`.

### Runtime `drn:` Origin Resolution

`src/configuration.yaml` specifies `provider: drn:origin/modules/dashkite/com`, and `genie-atlas/genie.yaml` sets `drn: glob: []` so `genie-drn` does not rewrite `src/configuration.yaml` with build-machine development URLs when `@dashkite/genie-atlas` itself is compiled.

Instead, `resolveOrigin` resolves `options.origin ? configuration.provider` at `atlas:generate` execution time via `@dashkite/drn` and `@dashkite/drn-sky`, always defaulting `context.mode` to `"production"` unless explicitly overridden in `options.drn`. In production mode, `drn:origin/modules/dashkite/com` resolves deterministically to `"https://modules.dashkite.com"` with zero AWS network calls. `configureSkyResolver` computes the effective `origin`, `root` (`Path.resolve(options.root ? cwd)`), `strict` (`false` default), and `scope` (`"@dashkite"` default), compares all four fields against the currently registered `"cdn@sky"` resolver, and re-registers a fresh `Resolvers.Sky` instance whenever any field differs—preventing `origin`, `root`, `strict`, or `scope` overrides from leaking into subsequent default runs.

### Masonry Transformation Pipeline

`atlas:generate` is defined as a lazy Masonry pipeline (`M.glob` $\to$ `M.read` $\to$ `M.tr` $\to$ `M.write`). Wrapping `@dashkite/masonry-atlas` inside `transform` ensures `buildAtlasOptions` runs only when `atlas:generate` is invoked, passing the `{ entries, map }` object expected by `@dashkite/masonry-atlas`.
