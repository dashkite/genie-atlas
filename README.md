# genie-atlas

*Task preset for generating import maps.*

[![Hippocratic License HL3-CORE](https://img.shields.io/static/v1?label=Hippocratic%20License&message=HL3-CORE&labelColor=5e2751&color=bc8c3d)](https://firstdonoharm.dev/version/3/0/core.html)

The `genie-atlas` package is a preset for the Genie task runner that automates the generation and management of Atlas import maps for projects.

## Features

- Defines the `atlas:generate` task for creating import maps.
- Automatically hooks `atlas:generate` to execute after the `build` task.
- Exports a programmatic [`generateImportMap`](docs/reference.md#generateimportmap) API for host-side tools to generate `{ imports, scopes }` objects directly without HTML targets.
- Integrates with `@dashkite/atlas/presets/browser` (`cdn@sky`) and resolves `drn:origin/modules/dashkite/com` using `{ mode: process.env.mode ? "development", region: process.env.AWS_REGION ? "us-east-1", ...drn }`.
- Serializes `"cdn@sky"` registration and `Atlas.generate` execution so concurrent calls remain isolated.
- Configurable via the project `genie.yaml` configuration.

## Installation

Install this preset as a development dependency:

```bash
pnpm install -D @dashkite/genie-atlas
```

Because it is installed as a Genie preset, it will be automatically registered and available for use in the project.

## Usage

Configure the plugin in the `genie.yaml` and define the Atlas options.

```yaml
atlas:
  target: "build/browser/src/index.html"
```

For host-side programmatic import map generation (for example, staging a shared `import-map.json` without modifying HTML files), call `generateImportMap`:

```coffee
import { generateImportMap } from "@dashkite/genie-atlas"

importMap = await generateImportMap
  cwd: process.cwd()
  entries: [ "./build/browser/src/index.js" ]
  drn: { mode: "development", region: "us-east-1" }
```

## Other Resources

- [Interfaces](docs/interfaces.md)
- [Recipes](docs/recipes.md)
- [Reference](docs/reference.md)
- [Technical Notes](docs/technical-notes.md)
- [Testing](docs/testing.md)
