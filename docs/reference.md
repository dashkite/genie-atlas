# Reference

This document provides a comprehensive reference for the commands, functions, and configurations introduced by the `@dashkite/genie-atlas` preset.

## Commands

### `atlas:generate`

Registers a Masonry asset pipeline that globs target HTML files (`target` / `targets`), reads each file, invokes `@dashkite/masonry-atlas` with `{ entries, map }`, injects or replaces `<script type="importmap">`, and writes the updated HTML file back to disk. Automatically hooked via `Genie.after "build", "atlas:generate"`.

## Functions

### `preset`

$preset: [Genie] \to void$

Default export invoked by `@dashkite/genie`. Reads `Genie.get "atlas"` merged with `src/defaults.yaml`, defines `atlas:generate`, and schedules it after `build`.

### `resolveOrigin`

$resolveOrigin: [value, drnOptions] \dashrightarrow string$

Resolves `value` (falling back to `configuration.provider`, `"drn:origin/modules/dashkite/com"`). If the value is a `drn:` URI, resolves it via `@dashkite/drn` and `@dashkite/drn-sky` with `{ mode: "production", ...drnOptions }`, returning `"https://modules.dashkite.com"` in production mode. Trailing slashes are stripped.

### `buildAtlasOptions`

$buildAtlasOptions: [options] \dashrightarrow \{ entries, map \}$

Merges `options` over `src/defaults.yaml`, resolves `origin`, compares all effective Sky resolver fields (`origin`, `root`, `strict`, `scope`) against the registered `"cdn@sky"` resolver (re-registering a fresh `Resolvers.Sky` instance whenever any field differs, including resets to defaults), and returns `{ entries, map }` matching `@dashkite/masonry-atlas`.

## Configuration

The preset reads options from the `atlas` key in `genie.yaml` and falls back to `src/defaults.yaml` and `src/configuration.yaml`.

### `target` / `targets`

$string \mid Array\langle string \rangle$

Glob pattern or array of patterns specifying the HTML files to process. Defaults to `"./build/browser/src/index.html"`.

### `entries`

$Array\langle string \rangle$

Entry point files for import map generation. Defaults to `["./build/browser/src/index.js"]`.

### `origin`

$string$

Sky module CDN origin URL or `drn:` URI. Defaults to `configuration.provider` (`"drn:origin/modules/dashkite/com"`).

### `drn`

$Object$

Optional context overrides passed to `@dashkite/drn` `resolve` (for example, `{ mode: "development", region: "us-east-1" }`). Defaults `mode` to `"production"`.

### `strict`

$boolean$

Forwarded to `Resolvers.Sky.make` when registering `"cdn@sky"`, causing missing `.sky/hashes.yaml` entries under `build/browser/` to throw during `match`.

### `scope`

$string$

Optional package scope override (default `"@dashkite"`) forwarded to `Resolvers.Sky.make`.

### `root`

$string$

Optional root directory override forwarded to `Resolvers.Sky.make` (defaults to `cwd`).

### `cwd`

$string$

Package root directory passed to Masonry (`M.glob` / `M.write`) and `Atlas.generate`. Defaults to `process.cwd()`.

### `source`

$string$

Optional base directory relative to `cwd` used by `Atlas.generate` to resolve `entries`.

### `platform`

$string$

Target platform passed to `Atlas.generate`. Defaults to `"browser"`.

### `conditions`

$Array\langle string \rangle$

Optional export conditions passed to `Atlas.generate`.

### `resolvers`

$Array\langle string \rangle$

Ordered resolver key list passed to `Atlas.generate`. Defaults to `@dashkite/atlas/presets/browser` (`["application", "cdn@sky", "local@default", "cdn@unpkg"]`).

### `external`

$Array\langle string \rangle$

Optional external module specifiers forwarded to `Atlas.generate`.

### `map`

$Object$

Optional low-level overrides merged into the `map` options object passed to `Atlas.generate`.
