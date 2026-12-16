import assert from "@dashkite/assert"
import { test, success } from "@dashkite/amen"
import print from "@dashkite/amen-console"
import FS from "node:fs/promises"
import Path from "node:path"
import OS from "node:os"
import * as DRN from "@dashkite/drn"
import * as Genie from "@dashkite/genie"
import { Resolvers } from "@dashkite/atlas"
import configuration from "../src/configuration"
import preset, {
  resolveOrigin
  buildAtlasOptions
  generateImportMap
} from "../src/index"

createQueue = ->
  pending = Promise.resolve()
  ( action ) ->
    next = pending.then action, action
    pending = next
    next

enqueue = createQueue()

DRN.register
  type: "test:origin"
  template: "drn:test:origin/{name}"
  apply: ({ name }, { mode, region }) ->
    "https://#{name}.#{mode}.#{region}.example.com/"

withEnv = ( overrides, action ) ->
  previous = {}
  for key, value of overrides
    if Object.hasOwn process.env, key
      previous[ key ] = process.env[ key ]
    else
      previous[ key ] = undefined
    if value?
      process.env[ key ] = value
    else
      delete process.env[ key ]
  try
    await action()
  finally
    for key, value of previous
      if value?
        process.env[ key ] = value
      else
        delete process.env[ key ]

writeAlphaPackage = ( root ) ->
  alphaDir = Path.join root, "alpha"
  browserSrc = Path.join alphaDir, "build", "browser", "src"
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
  indexUrl = "#{alphaBase}/build/browser/src/index.js"
  handleUrl = "#{alphaBase}/build/browser/src/handle.js"
  onceUrl = "#{alphaBase}/build/browser/src/helpers/once.js"
  normalizedHandle = "#{alphaBase}/build/browser/src/handle"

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

writeBrowserModule = ({ wsDir, appDir, pkgName, published = false }) ->
  shortName = ( pkgName.split "/" ).pop()
  pkgDir = if published
    Path.join appDir, "node_modules", pkgName
  else
    Path.join wsDir, shortName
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
  if !published
    linkPath = Path.join appDir, "node_modules", pkgName
    await FS.mkdir ( Path.dirname linkPath ), recursive: true
    await FS.symlink pkgDir, linkPath, "dir"
  pkgDir

setupScopedFixture = ({ root, name, imports }) ->
  wsDir = Path.join root, name
  appDir = Path.join wsDir, "app"
  appSrc = Path.join appDir, "build", "browser", "src"
  await FS.mkdir appSrc, recursive: true
  dependencies = {}
  lines = []
  for item in imports
    await writeBrowserModule
      wsDir: wsDir
      appDir: appDir
      pkgName: item.pkgName
      published: item.published ? false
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
        serveTask = Genie.lookup "atlas:serve"
        stopTask = Genie.lookup "atlas:stop"
        buildTask = Genie.lookup "build"
        testTask = Genie.lookup "test"
        assert task?, "Expected atlas:generate task to be defined"
        assert serveTask?, "Expected atlas:serve task to be defined"
        assert stopTask?, "Expected atlas:stop task to be defined"
        assert.equal task.actions.length, 1
        assert buildTask?, "Expected build hook target to exist"
        assert testTask?, "Expected test hook target to exist"
        assert buildTask.after.includes "atlas:generate"
        assert testTask.before.includes "atlas:serve"
        assert testTask.after.includes "atlas:stop"

    test "resolves configuration.yaml origin in production mode", ->
      await enqueue ->
        assert.equal configuration.provider, "drn:origin/modules/dashkite/com"

        explicit = await resolveOrigin "drn:origin/modules/dashkite/com",
          mode: "production"
        assert.equal explicit, "https://modules.dashkite.com"

        fromConfig = await resolveOrigin undefined,
          mode: "production"
        assert.equal fromConfig, "https://modules.dashkite.com"

        fromEnv = await withEnv { mode: "production", AWS_REGION: undefined },
          -> await resolveOrigin "drn:origin/modules/dashkite/com"
        assert.equal fromEnv, "https://modules.dashkite.com"

        custom = await resolveOrigin "https://cdn.example.com/"
        assert.equal custom, "https://cdn.example.com"

    test "falls back to structured default specifier for non-string value", ->
      await enqueue ->
        expected = await DRN.resolve {
          type: "origin"
          name: "modules"
          namespace: "dashkite"
          tld: "com"
        }, { mode: "production", region: "us-east-1" }

        fromFalse = await resolveOrigin false, mode: "production"
        assert.equal fromFalse, expected

        fromNumber = await withEnv
          mode: "production"
          AWS_REGION: undefined
        , -> await resolveOrigin 42
        assert.equal fromNumber, expected

        fromObject = await resolveOrigin {}, mode: "production"
        assert.equal fromObject, expected

        error = null
        try
          await resolveOrigin false,
            mode: "development"
            region: ""
        catch err
          error = err
        assert error?, "Expected DRN.resolve failure for invalid region"
        assert error.message.includes "Domain resolution requires"

    test "defaults DRN context to mode=development and region=us-east-1", ->
      await enqueue ->
        testOriginDrn = DRN.encode
          type: "test:origin"
          name: "modules"

        await withEnv { mode: undefined, AWS_REGION: undefined }, ->
          resolved = await resolveOrigin testOriginDrn
          assert.equal resolved,
            "https://modules.development.us-east-1.example.com"

        await withEnv { mode: "staging", AWS_REGION: "us-west-2" }, ->
          fromEnv = await resolveOrigin testOriginDrn
          assert.equal fromEnv,
            "https://modules.staging.us-west-2.example.com"

          overridden = await resolveOrigin testOriginDrn,
            mode: "production"
            region: "eu-west-1"
          assert.equal overridden,
            "https://modules.production.eu-west-1.example.com"

    test "generates and injects importmap HTML via atlas:generate", ->
      await enqueue ->
        testOriginDrn = DRN.encode
          type: "test:origin"
          name: "modules"

        await withFixture ( appDir ) ->
          prodMap = await runGeneration appDir,
            drn: { mode: "production" }
          assertGeneratedMap prodMap, "https://modules.dashkite.com"

          await withEnv { mode: undefined, AWS_REGION: undefined }, ->
            devMap = await runGeneration appDir,
              origin: testOriginDrn
            assertGeneratedMap devMap,
              "https://modules.development.us-east-1.example.com"

    test "supports custom resolved DRN origin without leaking state", ->
      await enqueue ->
        customOriginDrn = DRN.encode
          type: "origin"
          name: "modules"
          namespace: "example"
          tld: "com"

        await withEnv { mode: "production" }, ->
          await withFixture ( appDir ) ->
            customMap = await runGeneration appDir,
              origin: customOriginDrn
            assertGeneratedMap customMap, "https://modules.example.com"

            defaultMap = await runGeneration appDir
            assertGeneratedMap defaultMap, "https://modules.dashkite.com"

    test "resets strict, scope, and root when returning to default options",
      ->
        await enqueue ->
          await withEnv { mode: "production" }, ->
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
                  { pkgName: "@dashkite/missing", hash: null, published: true }
                  {
                    pkgName: "@custom/beta"
                    hash: "CustomHash2"
                    published: true
                  }
                ]
              fixture3 = await setupScopedFixture
                root: root
                name: "fixture3"
                imports: [{ pkgName: "@dashkite/alpha", hash: "AlphaHash3" }]

              productionOrigin = "https://modules.dashkite.com"

              map1 = await runGeneration fixture1,
                origin: productionOrigin
                strict: true
                scope: "@custom"
                root: fixture1
              assertSkyState
                origin: productionOrigin
                root: fixture1
                strict: true
                scope: "@custom"
              assert.equal map1.imports[ "@custom/beta" ],
                "#{productionOrigin}/@custom/beta/build/browser/src/index.js"

              map2 = await runGeneration fixture2
              assertSkyState
                origin: productionOrigin
                root: fixture2
                strict: false
                scope: "@dashkite"
              assert.equal map2.imports[ "@dashkite/alpha" ],
                "#{productionOrigin}/@dashkite/alpha/build/browser/src/index.js"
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
                origin: productionOrigin
                root: fixture1
                strict: true
                scope: "@custom"

              map3 = await runGeneration fixture3
              assertSkyState
                origin: productionOrigin
                root: fixture3
                strict: false
                scope: "@dashkite"
              assert.equal map3.imports[ "@dashkite/alpha" ],
                "#{productionOrigin}/@dashkite/alpha/build/browser/src/index.js"
            finally
              await FS.rm root, recursive: true, force: true

    test "generates import map programmatically with drn and top-level mode",
      ->
        await enqueue ->
          await withFixture ( appDir ) ->
            map = await generateImportMap
              cwd: appDir
              entries: [ "./build/browser/src/main.js" ]
              drn: { mode: "production" }
            assertGeneratedMap map, "https://modules.dashkite.com"

            topLevelMap = await generateImportMap
              cwd: appDir
              entries: [ "./build/browser/src/main.js" ]
              mode: "production"
              region: "us-east-1"
            assertGeneratedMap topLevelMap, "https://modules.dashkite.com"

    test "supports custom entries, source, platform, and strict mode", ->
      await enqueue ->
        root = await FS.mkdtemp Path.join OS.tmpdir(), "genie-atlas-api-"
        try
          alphaDir = await writeAlphaPackage root
          appDir = Path.join root, "custom-app"
          sourceDir = Path.join appDir, "dist", "client"
          scopeDir = Path.join appDir, "node_modules", "@dashkite"
          await FS.mkdir sourceDir, recursive: true
          await FS.mkdir scopeDir, recursive: true
          await FS.symlink alphaDir, ( Path.join scopeDir, "alpha" ), "dir"
          await FS.writeFile ( Path.join appDir, "package.json" ),
            JSON.stringify
              name: "custom-app"
              version: "0.1.0"
              dependencies:
                "@dashkite/alpha": "link:../alpha"
          await FS.writeFile ( Path.join sourceDir, "boot.js" ),
            "import { main } from '@dashkite/alpha';\nconsole.log(main());\n"

          map = await generateImportMap
            cwd: appDir
            source: "dist/client"
            entry: "./boot.js"
            drn: { mode: "production" }
            platform: "browser"
            conditions: [ "browser", "import" ]
            strict: true
          alphaBase = "https://modules.dashkite.com/@dashkite/alpha"
          indexUrl = "#{alphaBase}/build/browser/src/index.js"
          assert.equal map.imports[ "@dashkite/alpha" ], indexUrl
          assert map.scopes[ indexUrl ]?,
            "Expected scope bindings for @dashkite/alpha"

          unhashedDir = Path.join root, "nohash"
          await FS.mkdir ( Path.join unhashedDir, "build", "browser", "src" ),
            recursive: true
          await FS.writeFile ( Path.join unhashedDir, "package.json" ),
            JSON.stringify
              name: "@dashkite/nohash"
              version: "1.0.0"
              exports:
                ".":
                  browser: "./build/browser/src/index.js"
          await FS.writeFile (
            Path.join unhashedDir, "build", "browser", "src", "index.js"
          ), "export const ok = true;\n"
          await FS.symlink unhashedDir,
            ( Path.join scopeDir, "nohash" ), "dir"
          await FS.writeFile ( Path.join sourceDir, "nohash-entry.js" ),
            "import { ok } from '@dashkite/nohash';\nconsole.log(ok);\n"

          nohashMap = await generateImportMap
            cwd: appDir
            source: "dist/client"
            entries: [ "./nohash-entry.js" ]
            drn: { mode: "production" }
            strict: true
          assert.equal nohashMap.imports[ "@dashkite/nohash" ],
            "https://modules.dashkite.com/@dashkite/nohash/" +
            "build/browser/src/index.js"
        finally
          await FS.rm root, recursive: true, force: true

    test "resolves CJS packages via cdn@esm through updated atlas", ->
      await enqueue ->
        root = await FS.mkdtemp Path.join OS.tmpdir(), "genie-atlas-esm-"
        try
          alphaDir = await writeAlphaPackage root
          appDir = Path.join root, "esm-app"
          appSrc = Path.join appDir, "build", "browser", "src"
          scopeDir = Path.join appDir, "node_modules", "@dashkite"
          cjsMainDir = Path.join appDir, "node_modules", "pluralize"
          cjsSubDir = Path.join appDir, "node_modules", "cjs-helper"
          await FS.mkdir appSrc, recursive: true
          await FS.mkdir scopeDir, recursive: true
          await FS.symlink alphaDir, ( Path.join scopeDir, "alpha" ), "dir"
          await FS.mkdir cjsMainDir, recursive: true
          await FS.mkdir ( Path.join cjsSubDir, "lib" ), recursive: true

          await FS.writeFile ( Path.join cjsMainDir, "package.json" ),
            JSON.stringify
              name: "pluralize"
              version: "8.0.0"
              main: "pluralize.js"
          await FS.writeFile ( Path.join cjsMainDir, "pluralize.js" ),
            "module.exports = function (word) { return word + 's'; };\n"

          await FS.writeFile ( Path.join cjsSubDir, "package.json" ),
            JSON.stringify
              name: "cjs-helper"
              version: "1.2.3"
              main: "index.js"
          await FS.writeFile ( Path.join cjsSubDir, "index.js" ),
            "module.exports = require('./lib/format');\n"
          await FS.writeFile ( Path.join cjsSubDir, "lib", "format.js" ),
            "module.exports = function (v) { return String(v); };\n"

          await FS.writeFile ( Path.join appDir, "package.json" ),
            JSON.stringify
              name: "esm-app"
              version: "0.1.0"
              dependencies:
                "@dashkite/alpha": "link:../alpha"
                "pluralize": "8.0.0"
                "cjs-helper": "1.2.3"
          entrySource =
            "import { main } from '@dashkite/alpha';\n" +
            "import pluralize from 'pluralize';\n" +
            "import format from 'cjs-helper/lib/format';\n" +
            "console.log(main(), pluralize('post'), format(1));\n"
          await FS.writeFile ( Path.join appSrc, "main.js" ), entrySource

          map = await generateImportMap
            cwd: appDir
            entries: [ "./build/browser/src/main.js" ]
            drn: { mode: "production" }
            resolvers: [ "application", "cdn@sky", "cdn@esm" ]

          assert.equal map.imports[ "@dashkite/alpha" ],
            "https://modules.dashkite.com/@dashkite/alpha/" +
            "build/browser/src/index.js"
          assert.equal map.imports[ "pluralize" ],
            "https://esm.sh/pluralize@8.0.0/pluralize.js"
          assert.equal map.imports[ "cjs-helper/lib/format" ],
            "https://esm.sh/cjs-helper@1.2.3/lib/format.js"
        finally
          await FS.rm root, recursive: true, force: true

    test "serializes concurrent generateImportMap calls cleanly", ->
      await enqueue ->
        root = await FS.mkdtemp Path.join OS.tmpdir(), "genie-atlas-conc-"
        try
          fixtureA = await setupScopedFixture
            root: root
            name: "app-a"
            imports: [{ pkgName: "@custom/one", hash: "HashOne01" }]
          fixtureB = await setupScopedFixture
            root: root
            name: "app-b"
            imports: [{ pkgName: "@dashkite/two", hash: "HashTwo02" }]
          fixtureMissing = await setupScopedFixture
            root: root
            name: "app-missing"
            imports: [{ pkgName: "@dashkite/nohash", hash: null }]

          originA = "https://cdn-a.example.com"
          originB = "https://modules.dashkite.com"

          failingCall = do ->
            try
              await generateImportMap
                cwd: fixtureMissing
                entries: [ "./build/browser/src/missing-entry.js" ]
                origin: originB
                strict: true
              null
            catch err
              err

          [ mapA, errResult, mapB ] = await Promise.all [
            generateImportMap
              cwd: fixtureA
              entries: [ "./build/browser/src/main.js" ]
              origin: originA
              scope: "@custom"
              strict: true
              root: fixtureA
            failingCall
            generateImportMap
              cwd: fixtureB
              entries: [ "./build/browser/src/main.js" ]
              drn: { mode: "production" }
              scope: "@dashkite"
              strict: false
              root: fixtureB
          ]

          assert errResult?, "Expected failing entry call to reject"
          assert.equal mapA.imports[ "@custom/one" ],
            "#{originA}/@custom/one/build/browser/src/index.js"
          assert.equal mapB.imports[ "@dashkite/two" ],
            "#{originB}/@dashkite/two/build/browser/src/index.js"
        finally
          await FS.rm root, recursive: true, force: true

    test "serves local modules, HTML importmap, and /import-map.json " +
        "during test hook lifecycle", ->
      await enqueue ->
        await withFixture ( appDir ) ->
          outsideFile = Path.join ( Path.dirname appDir ), "secret.txt"
          await FS.writeFile outsideFile, "top-secret"
          escapeLink = Path.join appDir, "build", "browser", "escape.js"
          await FS.symlink outsideFile, escapeLink
          pluralizeDir = Path.join appDir, "node_modules", "pluralize"
          cjsPkgDir = Path.join appDir, "node_modules", "cjs-multi"
          await FS.mkdir pluralizeDir, recursive: true
          await FS.mkdir cjsPkgDir, recursive: true
          await FS.writeFile ( Path.join pluralizeDir, "package.json" ),
            JSON.stringify {
              name: "pluralize"
              version: "8.0.0"
              main: "pluralize.js"
            }
          await FS.writeFile ( Path.join pluralizeDir, "pluralize.js" ),
            "this.pluralize = function (w) { return w + 's'; };\n"
          await FS.writeFile ( Path.join cjsPkgDir, "package.json" ),
            JSON.stringify {
              name: "cjs-multi"
              version: "1.0.0"
              main: "index.js"
            }
          await FS.writeFile ( Path.join cjsPkgDir, "helper.js" ),
            "exports.tag = function (v) { return '[' + v + ']'; };\n"
          await FS.writeFile ( Path.join cjsPkgDir, "index.js" ),
            "const { tag } = require('./helper');\n" +
            "module.exports = function (v) { return tag(v); };\n"
          mainPath = Path.join appDir, "build", "browser", "src", "main.js"
          existingMain = await FS.readFile mainPath, "utf8"
          await FS.writeFile mainPath,
            "import pluralize from 'pluralize';\n" +
            "import cjsMulti from 'cjs-multi';\n" +
            "import './local-util';\n" +
            existingMain
          await FS.writeFile (
            Path.join appDir, "build", "browser", "src", "local-util.js"
          ), "export const util = 42;\n"

          prevUrl = process.env.ATLAS_URL
          Genie.set "atlas",
            cwd: appDir
            build: "./build/browser"
            targets: [ "./build/browser/src/index.html" ]
            entries: [ "./build/browser/src/main.js" ]
          preset Genie

          Genie.define "build", -> return
          observedOrigin = null
          Genie.define "test", "build", ->
            observedOrigin = process.env.ATLAS_URL
            assert ( observedOrigin?.startsWith "http://127.0.0.1:" ),
              "Expected ATLAS_URL during test run"

            optRes = await fetch "#{observedOrigin}/import-map.json",
              method: "OPTIONS"
            assert.equal optRes.status, 204
            allowOrigin = optRes.headers.get "access-control-allow-origin"
            assert.equal allowOrigin, "*"

            mapRes = await fetch "#{observedOrigin}/import-map.json"
            assert.equal mapRes.status, 200
            mapJson = await mapRes.json()
            alphaUrl = mapJson.imports[ "@dashkite/alpha" ]
            pluralUrl = mapJson.imports[ "pluralize" ]
            assert ( alphaUrl?.startsWith "#{observedOrigin}/__modules/" ),
              "Expected local __modules URL for @dashkite/alpha"
            assert ( pluralUrl?.startsWith "#{observedOrigin}/__modules/" ),
              "Expected local __modules URL for pluralize"

            htmlRes = await fetch "#{observedOrigin}/src/index.html"
            assert.equal htmlRes.status, 200
            htmlText = await htmlRes.text()
            assert ( htmlText.includes observedOrigin ),
              "Expected local origin injected into HTML importmap"

            alphaRes = await fetch alphaUrl
            assert.equal alphaRes.status, 200
            alphaText = await alphaRes.text()
            assert ( alphaText.includes "export const main" )

            pluralRes = await fetch pluralUrl
            assert.equal pluralRes.status, 200
            pluralText = await pluralRes.text()
            assert ( pluralText.includes "export default scope.pluralize;" )

            cjsUrl = mapJson.imports[ "cjs-multi" ]
            assert ( cjsUrl?.startsWith "#{observedOrigin}/__modules/" )
            cjsRes = await fetch cjsUrl
            assert.equal cjsRes.status, 200
            cjsText = await cjsRes.text()
            assert ( cjsText.includes "export" ),
              "Expected CommonJS node_modules package converted to ESM"

            extRedirect = await fetch "#{observedOrigin}/src/local-util",
              redirect: "manual"
            assert.equal extRedirect.status, 302
            redirectLoc = extRedirect.headers.get "location"
            assert.equal redirectLoc, "/src/local-util.js"

            favRes = await fetch "#{observedOrigin}/favicon.ico"
            assert.equal favRes.status, 204

            badUriRes = await fetch "#{observedOrigin}/__modules/%E0%A4%A/a.js"
            assert.equal badUriRes.status, 400

            dotUrl =
              "#{observedOrigin}/__modules/@dashkite--alpha@1.2.3/%2e%2e/x.js"
            dotRes = await fetch dotUrl
            assert.equal dotRes.status, 403

            unknownUrl =
              "#{observedOrigin}/__modules/missing--pkg@0.0.0/index.js"
            unknownPkg = await fetch unknownUrl
            assert.equal unknownPkg.status, 404

            symlinkEscape = await fetch "#{observedOrigin}/escape.js"
            assert.equal symlinkEscape.status, 403

          await Genie.run "test"
          assert.equal process.env.ATLAS_URL, prevUrl

    test "warms /import-map.json during test hook even when target is []", ->
      await enqueue ->
        await withFixture ( appDir ) ->
          helperEntry = Path.join appDir, "test-entry.mjs"
          await FS.writeFile helperEntry,
            "export * from './build/browser/src/main.js';\n"
          Genie.set "atlas",
            cwd: appDir
            build: "./build/browser"
            target: []
            entries: [ "./test-entry.mjs" ]
          preset Genie
          Genie.define "build", -> return
          Genie.define "test", "build", ->
            origin = process.env.ATLAS_URL
            res = await fetch "#{origin}/import-map.json"
            assert.equal res.status, 200
            body = await res.json()
            alphaTarget = body.imports[ "@dashkite/alpha" ]
            assert ( alphaTarget?.startsWith "#{origin}/__modules/" )
            appEntryRes = await fetch "#{origin}/__app/test-entry.mjs"
            assert.equal appEntryRes.status, 200
            runnerUrl = "#{origin}/__runner?entry=/src/main.js"
            runnerRes = await fetch runnerUrl
            assert.equal runnerRes.status, 200
            runnerHtml = await runnerRes.text()
            assert ( runnerHtml.includes "src=\"/src/main.js\"" )
            assert ( runnerHtml.includes "type=\"importmap\"" )
            badRunner = await fetch "#{origin}/__runner?entry=//evil.example"
            assert.equal badRunner.status, 400
          await Genie.run "test"
  ]

  process.exit if success then 0 else 1
