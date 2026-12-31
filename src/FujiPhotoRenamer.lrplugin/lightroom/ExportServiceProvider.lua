local context = assert(..., 'ExportServiceProvider requires plugin dependencies')
local LrDialogs, LrFileUtils = assert(context.dialogs), assert(context.fileUtils)
local LrPathUtils, LrTasks = assert(context.pathUtils), assert(context.tasks)
local exportDialog = assert(context.ui)

local provider = {
    exportPresetFields = exportDialog.exportPresetFields,
    showSections = { 'exportLocation', 'fileSettings', 'imageSettings', 'outputSharpening', 'metadata', 'watermarking' },
    allowFileFormats = { 'JPEG' },
    canExportVideo = false,
    canExportToTemporaryLocation = false,
}

function provider.startDialog(propertyTable)
    local previous = propertyTable.phase1Destination
    if propertyTable.LR_export_destinationType == 'tempFolder' and type(previous) == 'table' then
        propertyTable.LR_export_destinationType = previous.kind
        propertyTable.LR_export_destinationPathPrefix = previous.path
        propertyTable.LR_export_useSubfolder = previous.useSubfolder
        propertyTable.LR_export_destinationPathSuffix = previous.subfolder
    end
    -- Migrate the earlier Phase 1 folder setting without retaining a second destination UI.
    if not propertyTable.LR_export_destinationType or propertyTable.LR_export_destinationType == 'tempFolder' then
        propertyTable.LR_export_destinationType = 'specificFolder'
        propertyTable.LR_export_destinationPathPrefix = propertyTable.phase1OutputDirectory or ''
    end
    exportDialog.startDialog(propertyTable)
end

function provider.endDialog(propertyTable)
    exportDialog.endDialog(propertyTable)
end

function provider.sectionsForTopOfDialog(f, propertyTable)
    return exportDialog.sections(f, propertyTable)
end

function provider.sectionsForBottomOfDialog(f, propertyTable)
    return exportDialog.postProcessingSections(f, propertyTable)
end

function provider.updateExportSettings(exportSettings)
    local reason = exportDialog.cannotExportBecause(exportSettings)
    if reason then error(reason) end
    -- Keep the user's final destination before redirecting only the SDK's render output.
    local previous = exportSettings.phase1Destination
    if exportSettings.LR_export_destinationType == 'tempFolder' then
        if type(previous) ~= 'table' or not previous.kind or previous.kind == 'tempFolder' then
            error('前回の最終保存先を復元できません。書き出し画面で保存先を指定し直してください。')
        end
        exportSettings.phase1Destination = {
            kind = previous.kind, path = previous.path, useSubfolder = previous.useSubfolder, subfolder = previous.subfolder,
        }
    else
        exportSettings.phase1Destination = {
            kind = exportSettings.LR_export_destinationType,
            path = exportSettings.LR_export_destinationPathPrefix,
            useSubfolder = exportSettings.LR_export_useSubfolder,
            subfolder = exportSettings.LR_export_destinationPathSuffix,
        }
    end
    exportSettings.LR_format = 'JPEG'
    exportSettings.LR_export_destinationType = 'tempFolder'
    exportSettings.LR_export_useSubfolder = false
    exportSettings.LR_reimportExportedPhoto = false
    exportSettings.LR_renamingTokensOn = false
    exportSettings.LR_collisionHandling = 'rename'
end

local function saveRendition(rendition, destination, progressScope, settings, session)
    local measure = settings.metrics
    local start = measure and measure.start()
    local rendered, renderedPath = rendition:waitForRender()
    if measure then measure.finish('render_wait', start) end
    if progressScope:isCanceled() then return false, '書き出しがキャンセルされました。' end
    if not rendered then return false, 'レンダリングに失敗しました：' .. tostring(renderedPath) end
    if type(renderedPath) ~= 'string' or not LrPathUtils.isAbsolute(renderedPath)
        or LrFileUtils.exists(renderedPath) ~= 'file' then return false, 'レンダリング済みファイルが見つかりません。' end
    local extension = LrPathUtils.extension(renderedPath):lower()
    if extension ~= 'jpg' and extension ~= 'jpeg' then return false, 'JPEG 以外は保存しません。' end
    local originalPath = rendition.photo:getRawMetadata('path')
    if type(originalPath) ~= 'string' or not LrPathUtils.isAbsolute(originalPath)
        or LrFileUtils.exists(originalPath) ~= 'file' or not LrFileUtils.isReadable(originalPath) then
        return false, '元画像のパスを取得できないか、元画像が読み取れません。'
    end
    local renderCanonical = LrPathUtils.standardizePath(LrFileUtils.resolveAllAliases(renderedPath)):lower()
    local function isRenderedSource(path)
        return LrPathUtils.standardizePath(LrFileUtils.resolveAllAliases(path)):lower() == renderCanonical
    end
    if isRenderedSource(originalPath) then return false, 'レンダリング結果が元画像と同じため保存しません。' end
    local function isCanceled() return progressScope:isCanceled() end
    local metadata, readError = context.metadataReader.read(originalPath, {
        mode = settings.fprRawSearchMode, photo = rendition.photo, plan = settings.plan,
        reader = context.reader, isCanceled = isCanceled, isRenderedSource = isRenderedSource, metrics = measure,
    })
    if not metadata then return false, readError.code .. '：' .. readError.message end
    if progressScope:isCanceled() then return false, '書き出しがキャンセルされました。' end
    local parsed = settings.parsed
    start = measure and measure.start()
    local original, filterError = settings.cleanOriginal(LrPathUtils.removeExtension(LrPathUtils.leafName(originalPath)))
    if not original then return false, filterError.message end
    if parsed.tokens.Original and not original:find('%S') then return false, '除外文字列の削除後、{Original}に使う元ファイル名が空になりました。' end
    local namingMetadata = metadata.metadata
    if measure then measure.finish('name_prepare', start) end
    if parsed.tokens.FilmSim then
        -- 仮想コピーは元画像と XMP を共有するため、今回の JPEG の現像設定だけを優先する。
        start = measure and measure.start()
        local output, outputError = context.reader.readMetadata(renderedPath, isCanceled)
        if measure then measure.finish('render_metadata', start) end
        if not output then return false, outputError.code .. '：' .. outputError.message end
        if progressScope:isCanceled() then return false, '書き出しがキャンセルされました。' end
        local origin = output.fieldSources.filmSim
        if origin and origin.tag:match('^XMP%-crs:') then
            namingMetadata = {}
            for key, value in pairs(metadata.metadata) do namingMetadata[key] = value end
            namingMetadata.filmSim = output.metadata.filmSim
        end
        for _, warning in ipairs(output.warnings or {}) do
            metadata.warnings[#metadata.warnings + 1] = '書き出し JPEG：' .. warning
        end
    end
    start = measure and measure.start()
    local candidate, tokenError = context.tokens.resolve(parsed, namingMetadata, {
        original = original, extension = extension,
        omitDuplicateManufacturer = settings.fprOmitDuplicateManufacturer,
    })
    if not candidate then return false, tokenError.message end
    local safe, safetyError = context.sanitizer.sanitize(candidate.filename)
    if measure then measure.finish('naming', start) end
    if not safe then return false, safetyError.message end
    if not settings.fprRemoveC2pa then
        start = measure and measure.start()
        local path, saveError = context.fileSystem.save(renderedPath, safe.filename, destination, originalPath,
            metadata.paths, progressScope, session, measure)
        if measure then measure.finish('save', start) end
        if not path then return false, saveError end
        return true, table.concat(metadata.warnings, '\n'), path
    end
    start = measure and measure.start()
    local artifact, artifactError = context.artifacts.capture(rendition, renderedPath, originalPath, metadata.paths)
    if not artifact then
        if measure then measure.finish('c2pa', start) end
        return false, artifactError.code .. '：' .. artifactError.message
    end
    local measuredC2pa = false
    local ok, saved, message, finalPath = LrTasks.pcall(function()
        local prepared, prepareError = context.artifacts.prepare(artifact, isCanceled)
        if not prepared then return false, prepareError.code .. '：' .. prepareError.message end
        if progressScope:isCanceled() then return false, 'C2PA 削除後にキャンセルされました。' end
        local stage, stageError = context.artifacts.commitPath(artifact, isCanceled)
        if not stage then return false, stageError.code .. '：' .. stageError.message end
        if measure then measure.finish('c2pa', start); measuredC2pa = true end
        start = measure and measure.start()
        local path, saveError = context.fileSystem.save(stage, safe.filename, destination, originalPath,
            metadata.paths, progressScope, session, measure)
        if measure then measure.finish('save', start) end
        if not path then return false, saveError end
        return true, nil, path
    end)
    if not ok then saved, message = false, tostring(saved) end
    if measure and not measuredC2pa then measure.finish('c2pa', start) end
    local cleanupOk, warnings = LrTasks.pcall(context.artifacts.release, artifact, saved)
    if not cleanupOk then warnings = { '作業コピーの清掃に失敗しました：' .. tostring(warnings) } end
    for _, warning in ipairs(warnings) do metadata.warnings[#metadata.warnings + 1] = warning end
    if not saved then return false, (message or 'C2PA 削除に失敗しました。') .. (#warnings > 0 and '\n' .. table.concat(warnings, '\n') or '') end
    return true, table.concat(metadata.warnings, '\n'), finalPath
end

function provider.processRenderedPhotos(functionContext, exportContext)
    local input = exportContext.propertyTable
    local settings = {}
    for _, field in ipairs(exportDialog.exportPresetFields) do
        settings[field.key] = input[field.key]
        if settings[field.key] == nil then settings[field.key] = field.default end
    end
    settings.LR_format, settings.LR_export_destinationType = input.LR_format, input.LR_export_destinationType
    local destination = {}
    for key, value in pairs(input.phase1Destination or {}) do destination[key] = value end
    local total = exportContext.exportSession:countRenditions()
    local progressScope = exportContext:configureProgress {
        title = string.format('%d個のファイルを書き出し中', total),
    }
    if progressScope:isCanceled() then return end
    if destination.kind == 'chooseLater' then
        local ok, paths = LrTasks.pcall(function()
            return LrDialogs.runOpenPanel {
                title = 'JPEG の保存先フォルダーを選択',
                canChooseFiles = false,
                canChooseDirectories = true,
                canCreateDirectories = true,
                allowsMultipleSelection = false,
            }
        end)
        if not ok then
            LrDialogs.message('保存先を選択できません', tostring(paths), 'critical')
            progressScope:cancel()
            return
        end
        if not paths or not paths[1] then
            progressScope:cancel()
            return
        end
        destination.kind = 'specificFolder'
        destination.path = paths[1]
    end
    local reason, parsed = exportDialog.cannotExportBecause(settings)
    if reason then
        LrDialogs.message('書き出しを開始できません', reason, 'critical')
        progressScope:cancel()
        return
    end
    local cleanOriginal, exclusionError = context.exclusions.compile(settings.fprExcludedStrings)
    if not cleanOriginal then
        LrDialogs.message('書き出しを開始できません', exclusionError.message, 'critical')
        progressScope:cancel()
        return
    end
    settings.cleanOriginal = cleanOriginal
    settings.parsed = parsed
    settings.plan = context.tokens.metadataPlan(parsed, settings.fprUseCatalogMetadata)
    local session, savedPaths = {}, {}
    local measure = settings.fprMeasurePerformance and context.metrics.new(context.clock)
    settings.metrics = measure
    local start = measure and measure.start()
    local succeeded, failed, skipped = 0, 0, 0

    -- 開始前の取消しで SDK に未開始セッションの停止を要求しない。
    if progressScope:isCanceled() then return end
    for _, rendition in exportContext:renditions { stopIfCanceled = true } do
        if progressScope:isCanceled() then
            break
        end
        if not rendition.wasSkipped then
            local ok, saved, message, finalPath = LrTasks.pcall(function()
                if settings.LR_format ~= 'JPEG' or settings.LR_export_destinationType ~= 'tempFolder' then
                    return false, 'JPEG の一時レンダリング設定が適用されていません。'
                end
                return saveRendition(rendition, destination, progressScope, settings, session)
            end)
            if not ok then
                message = 'SDK 処理中にエラーが発生しました：' .. tostring(saved)
                saved = false
            end
            if saved then
                succeeded = succeeded + 1
                if settings.fprPostProcessing ~= 'none' then savedPaths[#savedPaths + 1] = finalPath end
                if message and message ~= '' then context.logger:warn(message) end
            else
                failed = failed + 1
                rendition:uploadFailed(message)
            end
        else
            skipped = skipped + 1
        end
    end

    if not progressScope:isCanceled() and #savedPaths > 0 then
        local postStart = measure and measure.start()
        local ok, message = LrTasks.pcall(context.postProcessing.run, settings.fprPostProcessing,
            settings.fprPostProcessingApplication, savedPaths)
        if measure then measure.finish('post_processing', postStart) end
        if not ok then context.logger:warn('JPEGは保存済みですが、後処理に失敗しました：' .. tostring(message)) end
    end
    if measure then
        measure.finish('total', start)
        local summary = measure.summary(total, succeeded, failed, skipped, progressScope:isCanceled(), settings.fprRemoveC2pa)
        LrTasks.pcall(function() context.logger:info(summary) end)
    end
    -- Only SDK-generated renditions are transferred; originals remain read-only.
end

return provider
