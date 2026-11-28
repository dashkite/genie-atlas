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

resolveAtlasConfig = ( options = {}) ->
  merged = { defaults..., options... }
  cwd = Path.resolve ( merged.cwd ? merged.map?.cwd ? process.cwd() )
  drnOptions = buildDrnOptions merged
  origin = await resolveOrigin ( merged.origin ? configuration.provider ),
    drnOptions
  entries = resolveEntries options
  map = buildMapOptions merged, cwd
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

transform = ( options ) ->
  ( context ) ->
    { origin, merged, cwd, entries, map } = await resolveAtlasConfig options
    await serializeAtlas ->
      configureSkyResolver origin, merged, cwd
      applyAtlas = atlas { entries, map }
      await applyAtlas context

preset = ( Genie ) ->
  options = { defaults..., (( Genie.get "atlas" ) ? {})... }
  targets = options.target ? options.targets
  root = options.cwd ? "."

  Genie.define "atlas:generate", M.start [
    M.glob targets, { root }
    M.read
    M.tr ( transform options )
    M.write root
  ]

  Genie.after "build", "atlas:generate"

export default preset
export { resolveOrigin, buildAtlasOptions, generateImportMap }
