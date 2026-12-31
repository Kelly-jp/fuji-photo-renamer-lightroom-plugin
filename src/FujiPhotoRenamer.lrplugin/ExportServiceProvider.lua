local LrDialogs = import 'LrDialogs'
local LrFileUtils = import 'LrFileUtils'
local LrPathUtils = import 'LrPathUtils'
local LrTasks = import 'LrTasks'
local LrView = import 'LrView'
local LrApplication = import 'LrApplication'
local LrShell = import 'LrShell'
local LrDate = import 'LrDate'
local logger = (import 'LrLogger')('FujiPhotoRenamer')
logger:enable('logfile')

local function loadModule(relativePath, dependencies)
    local path = LrPathUtils.child(_PLUGIN.path, relativePath)
    local chunk, message = loadfile(path)
    if not chunk then error('読み込みに失敗しました：' .. path .. '\n' .. tostring(message)) end
    return chunk(dependencies)
end
local metadataResolver = loadModule('core/MetadataResolver.lua')
local normalizer = loadModule('core/ManufacturerNormalizer.lua')
local parser = loadModule('core/TemplateParser.lua')
local sanitizer = loadModule('core/FilenameSanitizer.lua')
local exclusions = loadModule('core/FilenameExclusions.lua')
local postProcessing = loadModule('infrastructure/ExportPostProcessing.lua', {
    fileUtils = LrFileUtils, pathUtils = LrPathUtils, shell = LrShell,
})
local tokens = loadModule('core/TokenResolver.lua', { normalizer = normalizer, metadataResolver = metadataResolver })
local context = { fileUtils = LrFileUtils, pathUtils = LrPathUtils, tasks = LrTasks, pluginPath = _PLUGIN.path,
    xml = import 'LrXml', digest = (import 'LrMD5').digest }
context.artifacts = loadModule('infrastructure/ExportArtifact.lua', {
    fileUtils = LrFileUtils, pathUtils = LrPathUtils, integrity = loadModule('core/JpegIntegrity.lua'),
})
local reader = loadModule('MetadataLoader.lua', context)
local metadataReader = loadModule('infrastructure/MetadataReader.lua', {
    scanner = loadModule('infrastructure/MetadataSourceResolver.lua', context), resolver = metadataResolver,
})
local exportDialog = loadModule('ui/ExportDialog.lua', {
    bind = LrView.bind, parser = parser, tokens = tokens, sanitizer = sanitizer,
    exclusions = exclusions, postProcessing = postProcessing,
    tasks = LrTasks, dialogs = LrDialogs,
    readPreview = function(mode, plan, isCanceled)
        if isCanceled and isCanceled() then return nil, 'キャンセルされました。' end
        local photo = LrApplication.activeCatalog():getTargetPhoto()
        if not photo then return nil, 'カタログで写真を選択してください。' end
        local original = photo:getRawMetadata('path')
        local result, err = metadataReader.read(original, {
            photo = photo, plan = plan, mode = mode, reader = reader, isCanceled = isCanceled,
        })
        if not result then return nil, err.code .. '：' .. err.message end
        return { metadata = result.metadata, original = LrPathUtils.removeExtension(LrPathUtils.leafName(original)),
            warnings = table.concat(result.warnings, '\n') }
    end,
})

context.collisions = loadModule('core/CollisionResolver.lua', { sanitizer = sanitizer })
return loadModule('lightroom/ExportServiceProvider.lua', {
    dialogs = LrDialogs, fileUtils = LrFileUtils, pathUtils = LrPathUtils, tasks = LrTasks, logger = logger,
    tokens = tokens, sanitizer = sanitizer, ui = exportDialog,
    metrics = loadModule('core/PerformanceMetrics.lua'), clock = LrDate.currentTime,
    exclusions = exclusions, postProcessing = postProcessing,
    reader = reader, metadataReader = metadataReader, artifacts = context.artifacts,
    fileSystem = loadModule('infrastructure/FileSystem.lua', context),
})
