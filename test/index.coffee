import assert from "@dashkite/assert"
import { test, success } from "@dashkite/amen"
import print from "@dashkite/amen-console"
import FS from "node:fs/promises"
import Path from "node:path"
import OS from "node:os"
import * as Genie from "@dashkite/genie"
import { Resolvers } from "@dashkite/atlas"
import preset, { resolveOrigin, buildAtlasOptions } from "../src/index"

createQueue = ->
  pending = Promise.resolve()
  ( action ) ->
    next = pending.then action, action
    pending = next
    next

enqueue = createQueue()

writeAlphaPackage = ( root ) ->
  alphaDir = Path.join root, "alpha"
  browserSrc = Path.join alphaDir, "build", "browser", "src"
  await FS.mkdir ( Path.join alphaDir, ".sky" ), recursive: true
  await FS.mkdir ( Path.join browserSrc, "helpers" ), recursive: true
  manifest = JSON.stringify
    name: "@dashkite/alpha"
    version: "1.2.3"
    exports:
      ".":
        browser: "./build/browser/src/index.js"
    imports:
      "#helpers/*": "./build/browser/src/helpers/*.js"
  await FS.writeFile ( Path.join alphaDir, "package.json" ), manifest
  hashEntries = [
    "build/browser/src/index.js: HIndex01"
    "build/browser/src/handle.js: HHandl02"
    "build/browser/src/helpers/once.js: HOnce003"
  ]
  await FS.writeFile ( Path.join alphaDir, ".sky", "hashes.yaml" ),
    hashEntries.join "\n"
  indexSource =
    "import { handle } from './handle';\n" +
    "import { once } from '#helpers/once';\n" +
    "export const main = () => [handle, once];\n"
  await FS.writeFile ( Path.join browserSrc, "index.js" ), indexSource
  await FS.writeFile ( Path.join browserSrc, "handle.js" ),
    "export const handle = 'handle';\n"
  await FS.writeFile ( Path.join browserSrc, "helpers", "once.js" ),
    "export const once = 'once';\n"
  alphaDir

setupFixture = ( root ) ->
  alphaDir = await writeAlphaPackage root
  appDir = Path.join root, "app"
  appSrc = Path.join appDir, "build", "browser", "src"
  scopeDir = Path.join appDir, "node_modules", "@dashkite"
  vendorDir = Path.join appDir, "node_modules", "vendor-pkg"

  await FS.mkdir appSrc, recursive: true
  await FS.mkdir scopeDir, recursive: true
  await FS.symlink alphaDir, ( Path.join scopeDir, "alpha" ), "dir"
  await FS.mkdir vendorDir, recursive: true

  vendorManifest = JSON.stringify
    name: "vendor-pkg"
    version: "1.0.0"
    main: "index.js"
  await FS.writeFile ( Path.join vendorDir, "package.json" ), vendorManifest
  await FS.writeFile ( Path.join vendorDir, "index.js" ),
    "export const vendor = 'vendor';\n"

  appManifest = JSON.stringify
    name: "test-genie-atlas-app"
    version: "0.1.0"
    dependencies:
      "@dashkite/alpha": "link:../alpha"
      "vendor-pkg": "1.0.0"
  await FS.writeFile ( Path.join appDir, "package.json" ), appManifest
  mainSource =
    "import { main } from '@dashkite/alpha';\n" +
    "import { vendor } from 'vendor-pkg';\n" +
    "console.log(main(), vendor);\n"
  await FS.writeFile ( Path.join appSrc, "main.js" ), mainSource
  htmlSource =
    "<!doctype html><html><head><title>App</title></head>" +
    "<body></body></html>"
  await FS.writeFile ( Path.join appSrc, "index.html" ), htmlSource
  appDir

extractImportMap = ( html ) ->
  pattern = /<script\s+type="importmap">([\s\S]*?)<\/script>/
  matched = html.match pattern
  assert matched?, "Expected <script type=\"importmap\"> in HTML output"
  JSON.parse matched[ 1 ]

assertGeneratedMap = ( map, originBase ) ->
  alphaBase = "#{originBase}/@dashkite/alpha"
  indexUrl = "#{alphaBase}/HIndex01/build/browser/src/index.js"
  handleUrl = "#{alphaBase}/HHandl02/build/browser/src/handle.js"
  onceUrl = "#{alphaBase}/HOnce003/build/browser/src/helpers/once.js"
  normalizedHandle = "#{alphaBase}/HIndex01/build/browser/src/handle"

  assert.equal map.imports[ "@dashkite/alpha" ], indexUrl
  assert.equal map.imports[ "vendor-pkg" ],
    "https://unpkg.com/vendor-pkg@1.0.0/index.js"
  assert map.scopes[ indexUrl ]?,
    "Expected scope entry for @dashkite/alpha"
  assert.equal map.scopes[ indexUrl ][ normalizedHandle ], handleUrl
  assert.equal map.scopes[ indexUrl ][ "#helpers/once" ], onceUrl
  return

runGeneration = ( appDir, extraOptions = {}) ->
  Genie.set "atlas", {
    target: "./build/browser/src/index.html"
    entries: [ "./build/browser/src/main.js" ]
    cwd: appDir
    extraOptions...
  }
  preset Genie
  task = Genie.lookup "atlas:generate"
  assert task?, "Expected atlas:generate task"
  await task.actions[ 0 ]()
  html = await FS.readFile (
    Path.join appDir, "build", "browser", "src", "index.html"
  ), "utf8"
  extractImportMap html

withFixture = ( action ) ->
  root = await FS.mkdtemp Path.join OS.tmpdir(), "genie-atlas-"
  try
    appDir = await setupFixture root
    await action appDir
  finally
    await FS.rm root, recursive: true, force: true

writeBrowserModule = ({ baseDir, pkgName, hash }) ->
  pkgDir = Path.join baseDir, "node_modules", pkgName
  browserSrc = Path.join pkgDir, "build", "browser", "src"
  await FS.mkdir browserSrc, recursive: true
  manifest = JSON.stringify
    name: pkgName
    version: "1.0.0"
    exports:
      ".":
        browser: "./build/browser/src/index.js"
  await FS.writeFile ( Path.join pkgDir, "package.json" ), manifest
  await FS.writeFile ( Path.join browserSrc, "index.js" ),
    "export const value = '#{pkgName}';\n"
  if hash?
    await FS.mkdir ( Path.join pkgDir, ".sky" ), recursive: true
    await FS.writeFile ( Path.join pkgDir, ".sky", "hashes.yaml" ),
      "build/browser/src/index.js: #{hash}\n"
  pkgDir

setupScopedFixture = ({ root, name, imports }) ->
  appDir = Path.join root, name
  appSrc = Path.join appDir, "build", "browser", "src"
  await FS.mkdir appSrc, recursive: true
  dependencies = {}
  lines = []
  for item in imports
    await writeBrowserModule {
      baseDir: appDir
      pkgName: item.pkgName
      hash: item.hash
    }
    dependencies[ item.pkgName ] = "1.0.0"
    lines.push "import '#{item.pkgName}';"
  manifest = JSON.stringify
    name: "app-#{name}"
    version: "0.1.0"
    dependencies: dependencies
  await FS.writeFile ( Path.join appDir, "package.json" ), manifest
  await FS.writeFile ( Path.join appSrc, "main.js" ), ( lines.join "\n" )
  html = "<!doctype html><html><head></head><body></body></html>"
  await FS.writeFile ( Path.join appSrc, "index.html" ), html
  appDir

assertSkyState = ({ origin, root, strict, scope }) ->
  sky = Resolvers.Registry.get "cdn@sky"
  assert.equal sky.origin, origin
  assert.equal sky.root, ( Path.resolve root )
  assert.equal sky.strict, strict
  assert.equal sky.scope, scope
  return

do ->
  print await test "Genie Import Maps", [
    test "registers atlas:generate task and hooks after build", ->
      await enqueue ->
        Genie.set "atlas", target: "./build/browser/src/index.html"
        preset Genie
        task = Genie.lookup "atlas:generate"
        buildTask = Genie.lookup "build"
        assert task?, "Expected atlas:generate task to be defined"
        assert.equal task.actions.length, 1
        assert buildTask?, "Expected build hook target to exist"
        assert buildTask.after.includes "atlas:generate"

    test "resolves drn:origin/modules/dashkite/com in production mode", ->
      resolved = await resolveOrigin "drn:origin/modules/dashkite/com"
      assert.equal resolved, "https://modules.dashkite.com"
      custom = await resolveOrigin "https://cdn.example.com/"
      assert.equal custom, "https://cdn.example.com"

    test "generates and injects importmap HTML via atlas:generate", ->
      await enqueue ->
        await withFixture ( appDir ) ->
          map = await runGeneration appDir
          assertGeneratedMap map, "https://modules.dashkite.com"

    test "supports custom resolved DRN origin without leaking state", ->
      await enqueue ->
        await withFixture ( appDir ) ->
          customMap = await runGeneration appDir,
            origin: "drn:origin/modules/example/com"
          assertGeneratedMap customMap, "https://modules.example.com"

          defaultMap = await runGeneration appDir
          assertGeneratedMap defaultMap, "https://modules.dashkite.com"

    test "resets strict, scope, and root when returning to default options",
      ->
        await enqueue ->
          root = await FS.mkdtemp Path.join OS.tmpdir(), "genie-atlas-reset-"
          try
            fixture1 = await setupScopedFixture
              root: root
              name: "fixture1"
              imports: [{ pkgName: "@custom/beta", hash: "CustomHash1" }]
            fixture2 = await setupScopedFixture
              root: root
              name: "fixture2"
              imports: [
                { pkgName: "@dashkite/alpha", hash: "AlphaHash2" }
                { pkgName: "@dashkite/missing", hash: null }
                { pkgName: "@custom/beta", hash: "CustomHash2" }
              ]
            fixture3 = await setupScopedFixture
              root: root
              name: "fixture3"
              imports: [{ pkgName: "@dashkite/alpha", hash: "AlphaHash3" }]

            defaultOrigin = "https://modules.dashkite.com"

            map1 = await runGeneration fixture1,
              origin: defaultOrigin
              strict: true
              scope: "@custom"
              root: fixture1
            assertSkyState
              origin: defaultOrigin
              root: fixture1
              strict: true
              scope: "@custom"
            assert.equal map1.imports[ "@custom/beta" ],
              "#{defaultOrigin}/@custom/beta/CustomHash1/" +
              "build/browser/src/index.js"

            map2 = await runGeneration fixture2
            assertSkyState
              origin: defaultOrigin
              root: fixture2
              strict: false
              scope: "@dashkite"
            assert.equal map2.imports[ "@dashkite/alpha" ],
              "#{defaultOrigin}/@dashkite/alpha/AlphaHash2/" +
              "build/browser/src/index.js"
            assert.equal map2.imports[ "@dashkite/missing" ],
              "https://unpkg.com/@dashkite/missing@1.0.0/" +
              "build/browser/src/index.js"
            assert.equal map2.imports[ "@custom/beta" ],
              "https://unpkg.com/@custom/beta@1.0.0/" +
              "build/browser/src/index.js"

            await buildAtlasOptions
              strict: true
              scope: "@custom"
              root: fixture1
            assertSkyState
              origin: defaultOrigin
              root: fixture1
              strict: true
              scope: "@custom"

            map3 = await runGeneration fixture3
            assertSkyState
              origin: defaultOrigin
              root: fixture3
              strict: false
              scope: "@dashkite"
            assert.equal map3.imports[ "@dashkite/alpha" ],
              "#{defaultOrigin}/@dashkite/alpha/AlphaHash3/" +
              "build/browser/src/index.js"
          finally
            await FS.rm root, recursive: true, force: true
  ]

  process.exit if success then 0 else 1
