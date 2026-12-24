local context = assert(..., 'Diagnostic requires the plugin context')
local LrDialogs = assert(context.dialogs)
local LrPathUtils = assert(context.pathUtils)

return function()
    -- Keep module loading independent of SDK script-name registration.
    local loaderPath = LrPathUtils.child(context.pluginPath, 'MetadataLoader.lua')
    local loader, loadError = loadfile(loaderPath)
    if not loader then error('検証モジュールを読み込めません：' .. tostring(loadError)) end
    local reader = loader(context)
    local photos = LrDialogs.runOpenPanel {
        title = 'Phase 2：読み取り専用で検証する RAF / DNG / JPG / XMP を選択',
        canChooseFiles = true, canChooseDirectories = false, allowsMultipleSelection = false,
    }
    if not photos or not photos[1] then return end
    local result, readError = reader.readMetadata(photos[1])
    if not result then
        local detail = readError.message
        LrDialogs.message('メタデータ取得に失敗しました：' .. readError.code, detail, 'critical')
        return
    end
    local names = {
        { 'captureDateTime', '撮影日時' }, { 'cameraMaker', 'CameraMaker' }, { 'camera', 'Camera' },
        { 'lensMaker', 'LensMaker' }, { 'lens', 'Lens' }, { 'filmSim', 'FilmSim' },
        { 'iso', 'ISO' }, { 'focalLength', '焦点距離（mm）' },
    }
    local lines = { '選択したファイルから取得した項目とタグ' }
    for _, item in ipairs(names) do
        local origin = result.fieldSources[item[1]]
        lines[#lines + 1] = item[2] .. '：' .. tostring(result.metadata[item[1]] or '未取得')
            .. (origin and '（' .. origin.tag .. '）' or '')
    end
    for _, warning in ipairs(result.warnings) do lines[#lines + 1] = '警告：' .. warning end
    LrDialogs.message('Phase 2：読み取り専用の取得結果', table.concat(lines, '\n'),
        #result.warnings > 0 and 'warning' or 'info')
end
