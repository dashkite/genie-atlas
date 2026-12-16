# Reference

This document provides a comprehensive reference for the commands, functions, and configurations introduced by the `@dashkite/genie-atlas` preset.

## Commands

### `atlas:generate`

Registers a Masonry asset pipeline that globs target HTML files (`target` / `targets`), reads each file, invokes `@dashkite/masonry-atlas` with `{ entries, map }`, injects or replaces `<script type="importmap">`, and writes the updated HTML file back to disk. Automatically hooked via `Genie.after "build", "atlas:generate"`. When `atlas:serve` is active during `genie test`, `atlas:generate` resolves all imports against the local `process.env.ATLAS_URL` HTTP server and pre-warms `GET /import-map.json` even when `target` is `[]`.

### `atlas:serve`

Starts an in-process CORS-enabled (`Access-Control-Allow-Origin: *`) local HTTP server on `127.0.0.1` (`port` / `test.port`, defaulting to ephemeral `0` with `server.unref()`), sets `process.env.ATLAS_URL` for child test processes, and activates local test-mode import-map resolution (serving all workspace and native-ESM modules 1-to-1 unbundled under `/__modules/` while automatically wrapping legacy CommonJS/UMD `node_modules` packages such as `pluralize.js` and `ajv` into memoized browser ES modules). Automatically hooked via `Genie.before "test", "atlas:serve"`.

### `atlas:stop`

Closes the local HTTP module server started by `atlas:serve`, restores `process.env.ATLAS_URL`, and resets local test mode. Automatically hooked via `Genie.after "test", "atlas:stop"`.

## Functions

### `preset`

$preset: [Genie] \to \emptyset$

Default export invoked by `@dashkite/genie`. Reads `Genie.get "atlas"` merged with `src/defaults.yaml`, defines `atlas:generate`, `atlas:serve`, and `atlas:stop`, hooks `Genie.after "build", "atlas:generate"`, and hooks `Genie.before "test", "atlas:serve"` and `Genie.after "test", "atlas:stop"`.

### `resolveOrigin`

$resolveOrigin: [value, drnOptions] \dashrightarrow string$

Resolves `value` (falling back to `configuration.provider`, `"drn:origin/modules/dashkite/com"`). If the value is a `drn:` URI, resolves it via `@dashkite/drn` and `@dashkite/drn-sky` with `{ mode: process.env.mode ? "development", region: process.env.AWS_REGION ? "us-east-1", ...drnOptions }`, returning the environment-matched Sky origin (such as `"https://modules-<address>.dashkite.com"` in `development` mode or `"https://modules.dashkite.com"` in `production` mode). Non-DRN strings are returned directly; non-string values fall back to resolving `{ type: "origin", name: "modules", namespace: "dashkite", tld: "com" }` via `@dashkite/drn` with the same context. Trailing slashes are stripped.

### `buildAtlasOptions`

$buildAtlasOptions: [options] \dashrightarrow \{ entries, map \}$

Merges `options` over `src/defaults.yaml`, resolves `origin` (accepting `drn` or top-level `mode` / `region`), compares all effective Sky resolver fields (`origin`, `root`, `strict`, `scope`) against the registered `"cdn@sky"` resolver (re-registering a fresh `Resolvers.Sky` instance whenever any field differs, including resets to defaults), and returns `{ entries, map }` matching `@dashkite/masonry-atlas`.

### `generateImportMap`

$generateImportMap: [options] \dashrightarrow \{ imports, scopes \}$

Programmatic entrypoint that resolves `options` using the same defaults, DRN context (`drn` / `{ mode, region }`), `entries` / `entry`, `cwd`, `source`, `origin`, `strict`, `scope`, `root`, `resolvers`, `platform`, `conditions`, `external`, and `map` normalization as `buildAtlasOptions`, serializes `"cdn@sky"` configuration together with `@dashkite/atlas`'s `generate`, and returns the generated `{ imports, scopes }` import map object directly.

## Configuration

The preset reads options from the `atlas` key in `genie.yaml` and falls back to `src/defaults.yaml` and `src/configuration.yaml`.

### `target` / `targets`

$string \mid Array\langle string \rangle$

Glob pattern or array of patterns specifying the HTML files to process. Defaults to `"./build/browser/src/index.html"`.

### `entries` / `entry`

$Array\langle string \rangle \mid string$

Entry point file(s) for import map generation. `entries` defaults to `["./build/browser/src/index.js"]`; programmatic callers may also pass a singular `entry` string when `entries` is omitted.

### `build`

$string$

Compiled browser asset root served at `/` by `atlas:serve` during `genie test` and stripped from `"application"` module paths. Defaults to `"./build/browser"`.

### `port` / `test.port`

$number$

Optional TCP port on `127.0.0.1` for `atlas:serve` during `genie test`. Defaults to `0` (ephemeral OS-assigned port).

### `origin`

$string$

Sky module CDN origin URL or `drn:` URI. Defaults to `configuration.provider` (`"drn:origin/modules/dashkite/com"`).

### `drn` / `mode` / `region`

$Object$ / $string$ / $string$

Optional context overrides passed to `@dashkite/drn` `resolve` (for example, `drn: { mode: "production", region: "us-east-1" }` or top-level `mode: "production"`, `region: "us-east-1"`, with `drn` taking precedence if both are provided). Defaults to `{ mode: process.env.mode ? "development", region: process.env.AWS_REGION ? "us-east-1" }`.

### `strict`

$boolean$

Forwarded to `Resolvers.Sky.make` when registering `"cdn@sky"`, requiring a valid `origin` at configuration time.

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
