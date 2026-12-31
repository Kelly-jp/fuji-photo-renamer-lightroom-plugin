local context = assert(..., 'MetadataReader requires infrastructure and core dependencies')
local scanner, resolver = assert(context.scanner), assert(context.resolver)
local Reader = {}
local catalogKeys = {
    captureDateTime = 'dateTimeOriginalISO8601', cameraMaker = 'cameraMake', camera = 'cameraModel', lens = 'lens',
}

function Reader.read(originalPath, options)
    -- 取得元に関わらず入力候補を保護し、曖昧な対応付けは保存前に拒否する。
    local isCanceled, isRenderedSource = options.isCanceled, options.isRenderedSource
    if isCanceled and isCanceled() then return nil, { code = 'Canceled', message = 'キャンセルされました。' } end
    local measure = options.metrics
    local start = measure and measure.start()
    local paths, scanError = scanner.resolve(originalPath, options.mode, isCanceled)
    if measure then measure.finish('source_search', start) end
    if not paths then return nil, scanError end
    local inputPaths = {}
    for kind, path in pairs(paths) do
        if not isRenderedSource or not isRenderedSource(path) then inputPaths[kind] = path end
    end
    paths = inputPaths
    local sources, warnings = {}, {}
    for _, kind in ipairs { 'xmp', 'raw', 'jpeg' } do
        if isCanceled and isCanceled() then return nil, { code = 'Canceled', message = 'キャンセルされました。' } end
        if options.plan.files and paths[kind] then
            start = measure and measure.start()
            local result, readError = options.reader.readMetadata(paths[kind], isCanceled)
            if measure then measure.finish('source_' .. kind, start) end
            if not result then return nil, readError end
            sources[kind] = { metadata = result.metadata, fieldSources = result.fieldSources }
            for _, warning in ipairs(result.warnings or {}) do warnings[#warnings + 1] = kind .. '：' .. warning end
        end
    end
    local catalog = { metadata = {}, fieldSources = {} }
    start = measure and next(options.plan.catalog) and measure.start()
    for field in pairs(options.plan.catalog) do
        if isCanceled and isCanceled() then return nil, { code = 'Canceled', message = 'キャンセルされました。' } end
        local key = catalogKeys[field]
        local value
        if field == 'captureDateTime' then
            value = options.photo:getRawMetadata(key)
        else
            value = options.photo:getFormattedMetadata(key)
        end
        if value ~= nil and type(value) ~= 'string' then
            return nil, { code = 'InvalidMetadata', message = 'カタログの値が不正です：' .. key }
        end
        catalog.metadata[field] = value
        catalog.fieldSources[field] = { tag = key }
    end
    if next(options.plan.catalog) then
        if measure then measure.finish('catalog', start) end
        sources.catalog = catalog
    end
    local result, mergeError = resolver.resolve(sources)
    if not result then return nil, mergeError end
    result.paths, result.warnings = paths, warnings
    return result
end
return Reader
