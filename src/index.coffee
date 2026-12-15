import FS from "node:fs/promises"
import Path from "node:path"
import M from "@dashkite/masonry"
import atlas from "@dashkite/masonry-atlas"
import browserResolvers from "@dashkite/atlas/presets/browser"
import { generate, Resolvers } from "@dashkite/atlas"
import { isString } from "@dashkite/joy/type"
import "@dashkite/drn-sky"
import * as DRN from "@dashkite/drn"
import configuration from "./configuration"
import defaults from "./defaults"
import {
  withLocalResolvers
  startLocalServer
  stopLocalServer
} from "./local"

defaultScope = "@dashkite"
defaultOriginSpecifier =
  type: "origin"
  name: "modules"
  namespace: "dashkite"
  tld: "com"

stripTrailingSlash = ( value ) ->
  value.replace /\/+$/, ""

resolveContext = ( drnOptions = {}) -> {
  mode: process.env.mode ? "development"
  region: process.env.AWS_REGION ? "us-east-1"
  drnOptions...
}

resolveOrigin = ( value, drnOptions = {}) ->
  raw = value ? configuration.provider
  if ( isString raw ) && ( DRN.isDRN raw )
    stripTrailingSlash (
      await DRN.resolve raw, ( resolveContext drnOptions )
    )
  else if isString raw
    stripTrailingSlash raw
  else
    stripTrailingSlash (
      await DRN.resolve defaultOriginSpecifier, ( resolveContext drnOptions )
    )

configureSkyResolver = ( origin, options, cwd ) ->
  root = Path.resolve ( options.root ? cwd )
  strict = options.strict ? false
  scope = options.scope ? defaultScope
  current = Resolvers.Registry.get "cdn@sky"
  needsUpdate =
    ( !current? ) ||
    ( current.origin != origin ) ||
    ( current.root != root ) ||
    ( current.strict != strict ) ||
    ( current.scope != scope )
  if needsUpdate
    sky = Resolvers.Sky.make { origin, root, strict, scope }
    Resolvers.Registry.register "cdn@sky", sky
  return

buildDrnOptions = ( merged ) ->
  drn = {}
  if merged.mode?
    drn.mode = merged.mode
  if merged.region?
    drn.region = merged.region
  { drn..., ( merged.drn ? {})... }

resolveEntries = ( options ) ->
  options.entries ? (
    if options.entry? then [ options.entry ] else defaults.entries
  )

buildMapOptions = ( merged, cwd ) ->
  resolvers = merged.resolvers ? merged.map?.resolvers ? browserResolvers
  platform = merged.platform ? merged.map?.platform ? "browser"
  map = {( merged.map ? {})..., cwd, resolvers, platform }
  if ( source = merged.source ? merged.map?.source )?
    map.source = source
  if ( conditions = merged.conditions ? merged.map?.conditions )?
    map.conditions = conditions
  if ( external = merged.external ? merged.map?.external )?
    map.external = external
  map

resolveLocalConfig = ( options = {}) ->
  merged = { defaults..., options... }
  cwd = Path.resolve ( merged.cwd ? merged.map?.cwd ? process.cwd() )
  entries = resolveEntries options
  map = buildMapOptions merged, cwd
  { merged, cwd, entries, map }

resolveAtlasConfig = ( options = {}) ->
  { merged, cwd, entries, map } = resolveLocalConfig options
  drnOptions = buildDrnOptions merged
  origin = await resolveOrigin ( merged.origin ? configuration.provider ),
    drnOptions
  { origin, merged, cwd, entries, map }

atlasQueue = Promise.resolve()

serializeAtlas = ( action ) ->
  run = -> action()
  next = atlasQueue.then run, run
  atlasQueue = next.catch -> return
  next

buildAtlasOptions = ( options = {}) ->
  { origin, merged, cwd, entries, map } = await resolveAtlasConfig options
  configureSkyResolver origin, merged, cwd
  { entries, map }

generateImportMap = ( options = {}) ->
  { origin, merged, cwd, entries, map } = await resolveAtlasConfig options
  await serializeAtlas ->
    configureSkyResolver origin, merged, cwd
    await generate entries, map

buildLocalMapOptions = ( map, resolvers ) ->
  conditions = map.conditions ? [ "browser" ]
  { map..., resolvers, platform: ( map.platform ? "browser" ), conditions }

runWithSessionResolvers = ( session, map, action ) ->
  serializeAtlas ->
    withLocalResolvers {
      cwd: session.cwd
      buildRoot: session.buildRoot
      origin: session.origin
      moduleRoots: session.moduleRoots
    }, ( resolvers ) ->
      action ( buildLocalMapOptions map, resolvers )

entriesExistOnDisk = ( cwd, map, entries ) ->
  sourceDir = Path.resolve cwd, ( map.source ? "." )
  checks = for entry in entries
    do ( entry ) ->
      try
        ( await FS.stat ( Path.resolve sourceDir, entry )).isFile()
      catch
        false
  results = await Promise.all checks
  ( results.length > 0 ) && ( results.every Boolean )

transform = ( options, getSession ) ->
  ( context ) ->
    session = getSession?()
    if session?
      { entries, map } = resolveLocalConfig options
      await runWithSessionResolvers session, map, ( localMap ) ->
        applyAtlas = atlas { entries, map: localMap }
        await applyAtlas context
    else
      { origin, merged, cwd, entries, map } = await resolveAtlasConfig options
      await serializeAtlas ->
        configureSkyResolver origin, merged, cwd
        applyAtlas = atlas { entries, map }
        await applyAtlas context

restoreAtlasEnv = ( previousUrl ) ->
  if previousUrl?
    process.env.ATLAS_URL = previousUrl
  else
    delete process.env.ATLAS_URL
  return

preset = ( Genie ) ->
  rawOptions = ( Genie.get "atlas" ) ? {}
  options = { defaults..., rawOptions... }
  targets = rawOptions.target ? rawOptions.targets ? defaults.target
  root = options.cwd ? "."
  activeSession = null
  previousAtlasUrl = undefined

  generateSessionMap = ( session ) ->
    { entries, map } = resolveLocalConfig rawOptions
    runWithSessionResolvers session, map, ( localMap ) ->
      generate entries, localMap

  runPipeline = M.start [
    M.glob targets, { root }
    M.read
    M.tr ( transform rawOptions, -> activeSession )
    M.write root
  ]

  Genie.define "atlas:serve", ->
    if !activeSession?
      previousAtlasUrl = process.env.ATLAS_URL
      cwd = Path.resolve root
      activeSession = await startLocalServer
        cwd: cwd
        options: options
        generateForSession: generateSessionMap
      process.env.ATLAS_URL = activeSession.origin
    return

  Genie.define "atlas:stop", ->
    if activeSession?
      session = activeSession
      activeSession = null
      restoreAtlasEnv previousAtlasUrl
      previousAtlasUrl = undefined
      await stopLocalServer session
    return

  Genie.define "atlas:generate", ->
    if activeSession?
      activeSession.importMap = null
      activeSession.moduleRoots.clear()
    await runPipeline()
    if ( activeSession? ) && ( !activeSession.importMap? )
      { cwd, entries, map } = resolveLocalConfig rawOptions
      if await entriesExistOnDisk cwd, map, entries
        await activeSession.ensureImportMap()
    return

  Genie.after "build", "atlas:generate"
  Genie.before "test", "atlas:serve"
  Genie.after "test", "atlas:stop"

export default preset
export { resolveOrigin, buildAtlasOptions, generateImportMap }
