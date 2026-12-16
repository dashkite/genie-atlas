import FS from "node:fs/promises"
import HTTP from "node:http"
import Path from "node:path"
import esbuild from "esbuild"
import { AtlasURL, Resolvers } from "@dashkite/atlas"
import { isString } from "@dashkite/joy/type"

localResolverKey = "cdn@sky"

fallbackAppModule =
  scope: "@local"
  name: "__app__"
  version: "0.0.0"

corsHeaders =
  "access-control-allow-origin": "*"
  "access-control-allow-methods": "GET, HEAD, OPTIONS"
  "access-control-allow-headers": "*"
  "cache-control": "no-store"

textMimeTypes =
  ".html": "text/html; charset=utf-8"
  ".css": "text/css; charset=utf-8"
  ".js": "application/javascript; charset=utf-8"
  ".mjs": "application/javascript; charset=utf-8"
  ".json": "application/json; charset=utf-8"
  ".svg": "image/svg+xml; charset=utf-8"

binaryMimeTypes =
  ".ico": "image/x-icon"
  ".png": "image/png"
  ".woff2": "font/woff2"

sanitizeToken = ( value, fallback ) ->
  ( value ? fallback ).replace /[^a-zA-Z0-9._-]/g, "_"

splitScopedName = ( rawScope, rawName ) ->
  if ( !rawScope? ) && ( rawName.startsWith "@" ) && ( rawName.includes "/" )
    rawName.split "/"
  else
    [ rawScope, rawName ]

packageKeyFor = ( mod ) ->
  if mod?
    [ rawScope, rawName ] = splitScopedName mod.scope, ( mod.name ? "pkg" )
    scope = sanitizeToken rawScope, "_"
    name = sanitizeToken rawName, "pkg"
    version = sanitizeToken mod.version, "0"
    "#{scope}--#{name}@#{version}"
  else
    "_--root@0"

toPosixRelative = ( fromDir, toDir ) ->
  rel = Path.relative fromDir, toDir
  ( rel.split Path.sep ).join "/"

formatAppUrl = ({ origin, buildPrefix, rawPath }) ->
  if ( buildPrefix.length > 0 ) && ( rawPath.startsWith "#{buildPrefix}/" )
    "#{origin}#{rawPath.slice buildPrefix.length}"
  else if ( buildPrefix.length > 0 ) && ( rawPath == buildPrefix )
    "#{origin}/"
  else
    "#{origin}/__app#{rawPath}"

isAppContext = ( context, cwd ) ->
  baseCwd = context.cwd ? cwd
  resolved = Path.resolve baseCwd, context.source
  inCwd = ( resolved == cwd ) || ( resolved.startsWith "#{cwd}#{Path.sep}" )
  !( context.source.includes "node_modules" ) && inCwd

resolveModuleRoot = ( context, cwd ) ->
  baseCwd = context.cwd ? cwd
  if context.module?.path?
    Path.resolve baseCwd, context.module.path
  else
    baseCwd

recordMatchedModule = ({ context, cwd, appKeys, moduleRoots }) ->
  if isAppContext context, cwd
    key = packageKeyFor ( context.module ? fallbackAppModule )
    appKeys.add key
  else if context.module?
    key = packageKeyFor context.module
    if !( moduleRoots.has key )
      moduleRoots.set key, ( resolveModuleRoot context, cwd )
  return

resolveEncodedUrl = ({ url, origin, buildPrefix, appKeys }) ->
  parsed = AtlasURL.decode url
  key = packageKeyFor parsed.module
  rawPath = parsed.path ? ""
  if appKeys.has key
    formatAppUrl { origin, buildPrefix, rawPath }
  else if rawPath == ""
    "#{origin}/__modules/#{key}/"
  else
    "#{origin}/__modules/#{key}#{rawPath}"

buildLocalSkyResolver = ({ cwd, buildRoot, origin, moduleRoots }) ->
  rel = toPosixRelative cwd, buildRoot
  buildPrefix = if rel.length > 0 then "/#{rel}" else ""
  appKeys = new Set [( packageKeyFor fallbackAppModule )]
  compressible: false
  match: ( context ) ->
    if ( isAppContext context, cwd ) || ( context.module? )
      recordMatchedModule { context, cwd, appKeys, moduleRoots }
      true
    else
      false
  encode: ( descriptor ) ->
    mod = descriptor.module ? fallbackAppModule
    AtlasURL.encode { descriptor..., resolver: localResolverKey, module: mod }
  decode: ( url ) ->
    AtlasURL.decode url
  resolve: ( url ) ->
    resolveEncodedUrl { url, origin, buildPrefix, appKeys }

restoreResolver = ( registry, key, previous ) ->
  if previous?
    registry.resolvers[ key ] = previous
  else
    delete registry.resolvers[ key ]
  return

withLocalResolvers = ({ cwd, buildRoot, origin, moduleRoots }, action ) ->
  registry = Resolvers.Registry
  prevSky = registry.resolvers[ localResolverKey ]
  registry.resolvers[ localResolverKey ] =
    buildLocalSkyResolver { cwd, buildRoot, origin, moduleRoots }
  try
    await action [ localResolverKey ]
  finally
    restoreResolver registry, localResolverKey, prevSky

sendResponse = ({ res, status, contentType, body }) ->
  headers = { corsHeaders..., "content-type": contentType }
  res.writeHead status, headers
  res.end body
  return

sendEmpty = ( res, status, extraHeaders = {}) ->
  res.writeHead status, { corsHeaders..., extraHeaders... }
  res.end()
  return

sendError = ( res, status, reason = "" ) ->
  label =
    if status == 400 then "Bad Request"
    else if status == 404 then "Not Found"
    else "Forbidden"
  sendResponse {
    res
    status
    contentType: "text/plain; charset=utf-8"
    body: "#{label}: #{reason}"
  }

statOrNull = ( candidate ) ->
  try
    await FS.stat candidate
  catch
    null

isRegularFile = ( candidate ) ->
  ( await statOrNull candidate )?.isFile() == true

isDirectory = ( candidate ) ->
  ( await statOrNull candidate )?.isDirectory() == true

hasKnownExtension = ( candidate ) ->
  ext = Path.extname candidate
  ( Object.hasOwn textMimeTypes, ext ) ||
    ( Object.hasOwn binaryMimeTypes, ext )

resolveDirectoryTarget = ( candidate, allowHtmlIndex ) ->
  htmlIndex = Path.join candidate, "index.html"
  jsIndex = Path.join candidate, "index.js"
  if allowHtmlIndex && ( await isRegularFile htmlIndex )
    { targetPath: htmlIndex, redirectSuffix: "" }
  else if await isRegularFile jsIndex
    { targetPath: jsIndex, redirectSuffix: "/index.js" }
  else
    null

resolveFileTarget = ( resolvedPath, allowHtmlIndex = false ) ->
  if await isRegularFile resolvedPath
    { targetPath: resolvedPath, redirectSuffix: "" }
  else if await isDirectory resolvedPath
    await resolveDirectoryTarget resolvedPath, allowHtmlIndex
  else if !( hasKnownExtension resolvedPath ) &&
      ( await isRegularFile "#{resolvedPath}.js" )
    { targetPath: "#{resolvedPath}.js", redirectSuffix: ".js" }
  else
    null

isWithinRoot = ( targetPath, rootPath ) ->
  ( targetPath == rootPath ) ||
    ( targetPath.startsWith "#{rootPath}#{Path.sep}" )

hasDotTraversal = ( relPath ) ->
  if relPath.length == 0
    false
  else
    segments = relPath.split "/"
    ( ".." in segments ) || ( "." in segments )

cjsBundleCache = new Map()

esmExportSource =
  "(?:^|[\\r\\n;])\\s*export\\s*" +
  "(?:default\\b|const\\b|let\\b|var\\b|function\\b|class\\b|async\\b|\\{|\\*)"
esmExportPattern = new RegExp esmExportSource

hasEsmSyntax = ( content ) ->
  esmExportPattern.test content

isLegacyNodeModuleJs = ( realPath, ext, content ) ->
  ( ext in [ ".js", ".cjs" ]) &&
    ( realPath.includes "#{Path.sep}node_modules#{Path.sep}" ) &&
    !( realPath.endsWith "#{Path.sep}pluralize.js" ) &&
    !( hasEsmSyntax content )

buildCjsWrapperStdin = ( realPath ) ->
  quoted = JSON.stringify realPath
  contents: """
    import mod from #{quoted};
    const def = mod && mod.__esModule && "default" in mod ? mod.default : mod;
    export default def;
    export * from #{quoted};
  """
  resolveDir: Path.dirname realPath
  loader: "js"

bundleCommonJs = ( realPath ) ->
  cached = cjsBundleCache.get realPath
  if cached?
    cached
  else
    result = await esbuild.build
      stdin: buildCjsWrapperStdin realPath
      bundle: true
      write: false
      format: "esm"
      platform: "browser"
      logLevel: "silent"
    code = result.outputFiles[ 0 ].text
    cjsBundleCache.set realPath, code
    code

transformServedText = ( realPath, ext, content ) ->
  if realPath.endsWith "#{Path.sep}pluralize.js"
    """
      const scope = {};
      (function () {
      #{content}
      }).call(scope);
      export default scope.pluralize;
    """
  else if isLegacyNodeModuleJs realPath, ext, content
    await bundleCommonJs realPath
  else
    content

readServedPayload = ( realPath ) ->
  ext = Path.extname realPath
  if Object.hasOwn textMimeTypes, ext
    raw = await FS.readFile realPath, "utf8"
    body: await transformServedText realPath, ext, raw
    contentType: textMimeTypes[ ext ]
  else
    body: await FS.readFile realPath
    contentType: binaryMimeTypes[ ext ] ? "application/octet-stream"

verifyRealContainment = ( rootDir, targetPath ) ->
  [ realRoot, realTarget ] = await Promise.all [
    FS.realpath rootDir
    FS.realpath targetPath
  ]
  if isWithinRoot realTarget, realRoot then realTarget else null

deliverFoundTarget = ({ res, pathname, rootDir, found }) ->
  realTarget = await verifyRealContainment rootDir, found.targetPath
  if !realTarget?
    sendError res, 403, "outside root"
  else if found.redirectSuffix.length > 0
    base = if pathname.endsWith "/" then pathname.slice 0, -1 else pathname
    sendEmpty res, 302, { location: "#{base}#{found.redirectSuffix}" }
  else
    { body, contentType } = await readServedPayload realTarget
    sendResponse { res, status: 200, contentType, body }

serveRootedFile = ({ res, pathname, rootDir, relPath, allowHtmlIndex }) ->
  if hasDotTraversal relPath
    sendError res, 403, "invalid path"
  else
    resolvedRoot = Path.resolve rootDir
    resolvedPath = Path.resolve resolvedRoot, relPath
    if !( isWithinRoot resolvedPath, resolvedRoot )
      sendError res, 403, "outside root"
    else
      found = await resolveFileTarget resolvedPath, allowHtmlIndex
      if !found?
        sendError res, 404, relPath
      else
        await deliverFoundTarget { res, pathname, rootDir: resolvedRoot, found }

decodePathPart = ( raw ) ->
  try
    value: decodeURIComponent raw
  catch error
    error: error?.message ? "malformed URI"

parseModuleRoute = ( pathname ) ->
  rest = pathname.slice "/__modules/".length
  slashIndex = rest.indexOf "/"
  if slashIndex <= 0
    { status: 403, reason: "invalid module path" }
  else
    keyPart = decodePathPart ( rest.slice 0, slashIndex )
    relPart = decodePathPart ( rest.slice ( slashIndex + 1 ))
    if ( keyPart.error? ) || ( relPart.error? )
      { status: 400, reason: keyPart.error ? relPart.error }
    else if ( keyPart.value in [ ".", ".." ]) || ( relPart.value.length == 0 )
      { status: 403, reason: "invalid module specifier" }
    else
      { key: keyPart.value, relPath: relPart.value }

handleModuleRequest = ({ res, pathname, moduleRoots }) ->
  parsed = parseModuleRoute pathname
  if parsed.status?
    sendError res, parsed.status, parsed.reason
  else
    rootDir = moduleRoots.get parsed.key
    if !rootDir?
      sendError res, 404, parsed.key
    else
      await serveRootedFile
        res: res
        pathname: pathname
        rootDir: rootDir
        relPath: parsed.relPath
        allowHtmlIndex: false

handleBuildOrAppRequest = ({ res, pathname, rootDir, prefix, allowHtml }) ->
  rawRel = pathname.slice prefix.length
  decoded = decodePathPart rawRel
  if decoded.error?
    sendError res, 400, decoded.error
  else if ( !allowHtml ) && ( decoded.value.length == 0 )
    sendError res, 403, "empty path"
  else
    if ( pathname == "/favicon.ico" ) &&
        !( await isRegularFile ( Path.resolve rootDir, "favicon.ico" ))
      sendEmpty res, 204
    else
      await serveRootedFile
        res: res
        pathname: pathname
        rootDir: rootDir
        relPath: decoded.value
        allowHtmlIndex: allowHtml

isValidRunnerEntry = ( entry ) ->
  ( isString entry ) &&
    ( entry.startsWith "/" ) &&
    !( entry.startsWith "//" ) &&
    !( hasDotTraversal ( entry.slice 1 )) &&
    !( /["'<>\\]/.test entry )

renderRunnerHtml = ( importMap, entry ) ->
  rawJson = JSON.stringify importMap, null, 2
  safeJson = rawJson.replace /<\/script/gi, "<\\/script"
  """
    <!doctype html>
    <html lang="en">
      <head>
        <meta charset="utf-8">
        <script type="importmap">#{safeJson}</script>
        <script type="module" src="#{entry}"></script>
      </head>
      <body></body>
    </html>
  """

handleRunnerRequest = ( session, searchParams, res ) ->
  entry = searchParams.get "entry"
  if !( isValidRunnerEntry entry )
    sendError res, 400, "invalid runner entry"
  else
    importMap = await session.ensureImportMap()
    body = renderRunnerHtml importMap, entry
    sendResponse {
      res
      status: 200
      contentType: "text/html; charset=utf-8"
      body
    }

dispatchHttpRequest = ( session, req, res ) ->
  parsedUrl = new URL ( req.url ? "/" ), "http://127.0.0.1"
  { pathname, searchParams } = parsedUrl
  if req.method == "OPTIONS"
    sendEmpty res, 204
  else if pathname == "/__runner"
    await handleRunnerRequest session, searchParams, res
  else if pathname == "/import-map.json"
    importMap = await session.ensureImportMap()
    body = JSON.stringify importMap, null, 2
    sendResponse {
      res
      status: 200
      contentType: "application/json; charset=utf-8"
      body
    }
  else if pathname.startsWith "/__modules/"
    await session.ensureImportMap()
    await handleModuleRequest
      res: res
      pathname: pathname
      moduleRoots: session.moduleRoots
  else if pathname.startsWith "/__app/"
    await handleBuildOrAppRequest
      res: res
      pathname: pathname
      rootDir: session.cwd
      prefix: "/__app/"
      allowHtml: false
  else
    await handleBuildOrAppRequest
      res: res
      pathname: pathname
      rootDir: session.buildRoot
      prefix: "/"
      allowHtml: true

resolvePort = ( options ) ->
  port = options?.test?.port ? options?.port ? 0
  if ( Number.isInteger port ) && ( port >= 0 ) then port else 0

resolveBuildRoot = ( cwd, options ) ->
  rawBuild =
    if isString options?.build then options.build else "./build/browser"
  Path.resolve cwd, rawBuild

startLocalServer = ({ cwd, options, generateForSession }) ->
  buildRoot = resolveBuildRoot cwd, options
  session =
    cwd: cwd
    buildRoot: buildRoot
    origin: null
    server: null
    moduleRoots: new Map()
    importMap: null
    pendingImportMap: null
  session.ensureImportMap = ->
    if session.importMap?
      session.importMap
    else
      session.pendingImportMap ?= do ->
        try
          session.importMap = await generateForSession session
        finally
          session.pendingImportMap = null
  server = HTTP.createServer ( req, res ) ->
    try
      await dispatchHttpRequest session, req, res
    catch error
      sendError res, 500, ( error?.message ? "internal error" )
  listenPort = resolvePort options
  await new Promise ( resolve, reject ) ->
    server.once "error", reject
    server.listen listenPort, "127.0.0.1", resolve
  server.unref()
  { port } = server.address()
  session.server = server
  session.origin = "http://127.0.0.1:#{port}"
  session

stopLocalServer = ( session ) ->
  if session?.server?
    server = session.server
    session.server = null
    await new Promise ( resolve ) ->
      server.close -> resolve()
  return

export {
  localResolverKey
  withLocalResolvers
  startLocalServer
  stopLocalServer
}
