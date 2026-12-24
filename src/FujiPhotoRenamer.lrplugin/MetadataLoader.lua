local context = assert(..., 'MetadataLoader requires the plugin context')
local function load(relativePath, dependencies)
    local path = context.pathUtils.child(context.pluginPath, relativePath)
    local chunk, message = loadfile(path)
    if not chunk then error('読み込みに失敗しました：' .. path .. '\n' .. tostring(message)) end
    return chunk(dependencies)
end
local xmp = load('infrastructure/XmpReader.lua', context.xml)
local tiff = load('infrastructure/TiffReader.lua', xmp)
return load('infrastructure/FileMetadata.lua', {
    fileUtils = context.fileUtils, pathUtils = context.pathUtils, tasks = context.tasks,
    tags = load('core/MetadataTags.lua'), xmp = xmp, tiff = tiff,
    jpeg = load('infrastructure/JpegMetadata.lua', { xmp = xmp, tiff = tiff, digest = context.digest }),
})
