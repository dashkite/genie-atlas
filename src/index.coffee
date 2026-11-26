import Path from "node:path"
import M from "@dashkite/masonry"
import atlas from "@dashkite/masonry-atlas"
import browserResolvers from "@dashkite/atlas/presets/browser"
import { Resolvers } from "@dashkite/atlas"
import { isString } from "@dashkite/joy/type"
import "@dashkite/drn-sky"
import * as DRN from "@dashkite/drn"
import configuration from "./configuration"
import defaults from "./defaults"

defaultOrigin = "https://modules.dashkite.com"
defaultScope = "@dashkite"

stripTrailingSlash = ( value ) ->
  value.replace /\/+$/, ""

resolveOrigin = ( value, drnOptions = {}) ->
  raw = value ? configuration.provider
  if ( isString raw ) && ( DRN.isDRN raw )
    context = { mode: "production", drnOptions... }
    stripTrailingSlash ( await DRN.resolve raw, context )
  else if isString raw
    stripTrailingSlash raw
  else
    defaultOrigin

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

buildAtlasOptions = ( options = {}) ->
  merged = { defaults..., options... }
  cwd = Path.resolve ( merged.cwd ? merged.map?.cwd ? process.cwd() )
  origin = await resolveOrigin ( merged.origin ? configuration.provider ),
    merged.drn
  configureSkyResolver origin, merged, cwd
  entries: merged.entries
  map: buildMapOptions merged, cwd

transform = ( options ) ->
  ( context ) ->
    resolved = await buildAtlasOptions options
    await ( atlas resolved ) context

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
export { resolveOrigin, buildAtlasOptions }
