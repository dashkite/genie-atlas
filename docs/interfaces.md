# Genie-Atlas Interfaces

This document defines the architectural boundaries for `@dashkite/genie-atlas`.
For complete signatures and configuration details, read [Reference](reference.md).

## Public Interface

The public interface contains the Genie preset entrypoint, exported helper functions, and the `genie.yaml` `atlas` configuration schema consumed by external projects.

- **Genie Preset Entrypoint (`src/index.coffee`)**:
  - [`default` (`preset`)](reference.md#preset): Registers the `atlas:generate` task with `@dashkite/genie` and hooks `Genie.after "build", "atlas:generate"`. Reads `Genie.get "atlas"` merged over `src/defaults.yaml`.
  - [`resolveOrigin`](reference.md#resolveorigin): Resolves an explicit origin string or `drn:` URI (`options.origin ? configuration.provider`) using `@dashkite/drn` and `@dashkite/drn-sky` with `{ mode: "production", ...drnOptions }`.
  - [`buildAtlasOptions`](reference.md#buildatlasoptions): Resolves the Sky origin, configures `"cdn@sky"` on `@dashkite/atlas`'s `Resolvers.Registry` when needed, and normalizes `{ entries, map }` for `@dashkite/masonry-atlas`.
- **Configuration Boundary (`genie.yaml` `atlas` block)**:
  - Accepts `target` / `targets`, `entries`, `origin`, `drn`, `strict`, `scope`, `root`, `cwd`, `source`, `platform`, `conditions`, `resolvers`, `external`, and `map`.

## Internal Interfaces

Internal interfaces represent boundaries between internal helpers and packaged YAML defaults (`src/configuration.yaml`, `src/defaults.yaml`).

- `stripTrailingSlash`: Normalizes resolved HTTP/HTTPS origin URLs by removing trailing slashes.
- `configureSkyResolver`: Compares all effective Sky resolver fields (`origin`, `root`, `strict`, `scope`) against the currently registered `"cdn@sky"` resolver and re-registers a clean `Resolvers.Sky` instance whenever any effective field differs (including resets back to defaults).
- `buildMapOptions`: Constructs the `map` argument passed to `@dashkite/atlas`'s `generate` (defaulting `resolvers` to `@dashkite/atlas/presets/browser` and `platform` to `"browser"`).
- `transform`: Masonry transform wrapper invoking `buildAtlasOptions` lazily when `atlas:generate` runs and forwarding `{ entries, map }` to `@dashkite/masonry-atlas`.

## Boundary Evolution

Authors MAY adjust boundaries provided they update the Contract Triad in lockstep:
1. Code: Update `src/index.coffee` and `src/defaults.yaml` / `src/configuration.yaml`.
2. Tests: Update zero-mock assertions in `test/index.coffee`.
3. Documentation: Update both `docs/interfaces.md` and `docs/reference.md`.
