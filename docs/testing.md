# Testing

This document outlines the testing strategy for `@dashkite/genie-atlas`.

## General Approach

The zero-mock test suite in `test/index.coffee` exercises real `@dashkite/genie`, `@dashkite/drn`, `@dashkite/drn-sky`, `@dashkite/masonry`, `@dashkite/masonry-atlas`, and `@dashkite/atlas` integrations over temporary fixture directories on disk:

- **Task Registration & Lifecycle Hook**: Verifies `preset(Genie)` defines `atlas:generate` and hooks it via `Genie.after "build", "atlas:generate"`.
- **DRN Production-Mode Resolution**: Verifies `resolveOrigin("drn:origin/modules/dashkite/com")` defaults `mode: "production"` and resolves to `"https://modules.dashkite.com"`, and strips trailing slashes on literal HTTP/HTTPS origins.
- **End-to-End HTML Import Map Injection**: Builds a temporary fixture containing a `@dashkite/*` browser package (`.sky/hashes.yaml`, relative `./` import, `#` subpath import) alongside a third-party `node_modules` dependency, executes `atlas:generate`, and parses the resulting `<script type="importmap">` in `index.html`.
- **Custom Origin & Option Reset Isolation**: Verifies custom `drn:` origins and `{ origin: defaultOrigin (or omitted), strict: true, scope: "@custom", root }` overrides update `"cdn@sky"` cleanly and subsequent default runs in distinct fixtures reset `origin` (`"https://modules.dashkite.com"`), `strict` (`false`), `scope` (`"@dashkite"`), and `root` (`cwd`) without state leakage.

## Running Tests and Lint

```bash
pnpm test
npx genie lint
```
