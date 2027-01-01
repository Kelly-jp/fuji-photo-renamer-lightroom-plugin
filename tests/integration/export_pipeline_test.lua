local newHarness = assert(loadfile('tests/support/export_harness.lua'))()
local count = 0
local function equal(a, b) assert(a == b, tostring(a) .. ' ~= ' .. tostring(b)) end
local function test(name, callback) callback(); count = count + 1; print('PASS ' .. name) end
local metadata = { captureDateTime = '2026:10:09 12:34:56', cameraMaker = 'FUJIFILM', camera = 'X-H2S', lensMaker = 'Fujifilm Corporation', lens = 'XF18/55mm', filmSim = 'PROVIA' }
for _, template in ipairs { 'fixed', '{Original}', '{{FilmSim}}_{Original}' } do
    test('avoids all content reads for ' .. template, function()
        local h = newHarness()
        h.settings.fprTemplate = template
        h.run()
        equal(h.fileReads, nil); equal(h.reads, 1); equal(#h.copies, 1)
    end)
end
local catalog = { dateTimeOriginalISO8601 = '2026-12-23T23:58:07.100-08:00',
    cameraMake = 'Fujifilm Corporation', cameraModel = 'X-T6', lens = 'XF 35mm' }
test('uses only requested SDK fields and keeps local capture time', function()
    local h = newHarness { catalog = catalog }
    h.settings.fprTemplate = '{Date}_{Time}_{DateTime}_{CameraMaker}_{Camera}_{Lens}_{Original}'
    h.settings.fprUseCatalogMetadata = true
    h.run(); equal(h.dateReads, 1); equal(h.fileReads, nil)
    equal(h.copies[1][2], '/output/20261223_235807_20261223_235807_FUJIFILM_X-T6_XF-35mm_DSCF1234.jpg')
end)
test('freezes catalog mode and does not read unrequested fields', function()
    local h = newHarness { catalog = catalog, repeatCount = 2, formattedError = true,
        onRead = function(state) state.settings.fprUseCatalogMetadata = false end }
    h.settings.fprTemplate = '{DateTime}_{Original}'; h.settings.fprUseCatalogMetadata = true
    h.run(); equal(h.dateReads, 2); equal(#h.copies, 2)
end)
test('preserves existing file priority without the new option', function()
    local h = newHarness { catalog = catalog, metadata = metadata }
    h.settings.fprTemplate = '{DateTime}_{Camera}'
    h.run(); equal(h.dateReads, nil); equal(h.fileReads, 1)
    equal(h.copies[1][2], '/output/20261009_123456_X-H2S.jpg')
end)
test('combines catalog fields with lens maker and virtual-copy FilmSim', function()
    local h = newHarness { catalog = catalog, metadata = metadata, renderFilm = 'ETERNA', renderTag = 'XMP-crs:LookName' }
    h.settings.fprTemplate = '{Camera}_{LensMaker}_{Lens}_{FilmSim}'
    h.settings.fprUseCatalogMetadata = true
    h.run(); equal(h.fileReads, 1); equal(h.renderReads, 1)
    equal(h.copies[1][2], '/output/X-T6_FUJIFILM_XF-35mm_ETERNA.jpg')
end)
for _, bad in ipairs { {}, { dateTimeOriginalISO8601 = '2026-02-30T12:00:00' }, { dateTimeOriginalISO8601 = false } } do
    test('never replaces missing or invalid catalog dates with file dates', function()
        local h = newHarness { catalog = bad, metadata = metadata }
        h.settings.fprTemplate = '{DateTime}_{LensMaker}'; h.settings.fprUseCatalogMetadata = true
        h.run(); equal(#h.copies, 0); equal(#h.errors, 1)
    end)
end
test('fails the affected photo on a catalog exception', function()
    local h = newHarness { formattedError = true }
    h.settings.fprTemplate = '{Lens}'; h.settings.fprUseCatalogMetadata = true
    h.run(); equal(#h.copies, 0); equal(#h.errors, 1); equal(h.fileReads, nil)
end)
for _, token in ipairs { '{FilmSim}', '{LensMaker}', '{Original}' } do
    test('ignores the obsolete tool path for file metadata and C2PA ' .. token, function()
        local h = newHarness { metadata = metadata }
        h.settings.fprExifToolPath = '/missing'
        h.settings.fprUseCatalogMetadata = true; h.settings.fprTemplate = token
        h.settings.fprRemoveC2pa = token == '{Original}'
        h.run(); equal(h.waits, 1); equal(#h.copies, 1); equal(#h.errors, 0)
    end)
end
test('runs C2PA without reading unrelated file metadata', function()
    local h = newHarness { catalog = catalog }
    h.settings.fprUseCatalogMetadata = true; h.settings.fprTemplate = '{Time}'; h.settings.fprRemoveC2pa = true
    h.run(); equal(h.c2paCalls, 1); equal(h.fileReads, nil); equal(h.copies[1][2], '/output/235807.jpg')
end)
test('saves expanded metadata names and sanitizes them', function()
    local h = newHarness { metadata = metadata }
    h.settings.fprTemplate = '{DateTime}_{CameraMaker}_{Camera}_{LensMaker}_{Lens}_{Original}'
    h.run(); equal(#h.errors, 0)
    equal(h.copies[1][2], '/output/20261009_123456_FUJIFILM_X-H2S_XF18_55mm_DSCF1234.jpg')
end)
test('honors maker omission OFF in actual saves', function()
    local h = newHarness { metadata = metadata }; h.settings.fprTemplate = '{CameraMaker}_{LensMaker}'
    h.settings.fprOmitDuplicateManufacturer = false; h.run()
    equal(h.copies[1][2], '/output/FUJIFILM_FUJIFILM.jpg')
end)
test('uses actual JPEG extension instead of a template token', function()
    local h = newHarness { rendered = '/temporary/photo.JPEG' }; h.settings.fprTemplate = '{Original}'; h.run()
    equal(h.copies[1][2], '/output/DSCF1234.jpeg')
end)
for _, mode in ipairs { 'same_directory', 'parent_directory', 'same_then_parent' } do
    test('passes RAW mode to the reader: ' .. mode, function()
        local h = newHarness(); h.settings.fprTemplate = '{CameraMaker}'; h.settings.fprRawSearchMode = mode; h.run()
        equal(h.lastRead.mode, mode); equal(h.lastRead.path, '/original/DSCF1234.RAF'); equal(h.fileReads, 1)
    end)
end
test('does not number an output just because an earlier photo failed', function()
    local h = newHarness { repeatCount = 2, firstReadError = true }; h.settings.fprTemplate = '{Original}'
    h.run(); equal(#h.errors, 1); equal(#h.copies, 1); equal(h.copies[1][2], '/output/DSCF1234.jpg')
end)
test('freezes naming and RAW mode during the session', function()
    local h = newHarness { repeatCount = 2, onRead = function(state)
        state.settings.fprTemplate = 'changed'; state.settings.fprRawSearchMode = 'parent_directory'
    end }
    h.settings.fprTemplate = '{Original}'; h.run()
    equal(h.copies[2][2], '/output/DSCF1234_001.jpg'); equal(h.lastRead.mode, 'same_then_parent')
end)
for _, options in ipairs { { readError = true }, { metadata = {} }, { onRead = function(state) state.cancelRequested = true end } } do
    test('does not copy after read failure, missing required date, or cancellation', function()
        local h = newHarness(options); h.settings.fprTemplate = '{DateTime}_{Original}'; h.run()
        equal(#h.copies, 0); equal(#h.errors, 1)
    end)
end
test('rejects empty metadata expansion', function()
    local h = newHarness { metadata = {} }; h.settings.fprTemplate = '{Lens}'; h.run()
    equal(#h.copies, 0); equal(#h.errors, 1)
end)
test('logs reader warnings without a completion dialog after a successful save', function()
    local h = newHarness { warnings = { 'Metadata warning' } }; h.settings.fprTemplate = '{CameraMaker}'; h.run()
    equal(#h.copies, 1); equal(#h.messages, 0); assert(h.warnings[1]:find('Metadata warning', 1, true))
end)
test('fails without deleting a partial copy', function()
    local h = newHarness { partialFailure = true }; h.run()
    equal(#h.errors, 1); equal(h.files['/output/test_DSCF1234.jpg'], 'file')
end)
local function pipeline(paths, values, failureKind)
    local resolver = assert(loadfile('src/FujiPhotoRenamer.lrplugin/core/MetadataResolver.lua'))()
    local calls = {}
    local reader = assert(loadfile('src/FujiPhotoRenamer.lrplugin/infrastructure/MetadataReader.lua')) {
        scanner = { resolve = function() return paths end }, resolver = resolver,
    }
    local inputReader = {
        readMetadata = function(path)
            calls[#calls + 1] = path
            if failureKind == path then return nil, { code = 'ReadError', message = 'Unreadable source' } end
            return { metadata = values[path], warnings = { path .. ' warning' } }
        end,
    }
    return { read = function(path, mode, canceled, rendered)
        return reader.read(path, { mode = mode, reader = inputReader,
            plan = { files = true, catalog = {} }, isCanceled = canceled, isRenderedSource = rendered })
    end }, calls
end
test('merges XMP RAW JPG individually and retains source paths and warnings', function()
    local reader, calls = pipeline({ xmp = 'xmp', raw = 'raw', jpeg = 'jpeg' }, {
        xmp = { filmSim = 'CLASSIC_NEGATIVE' }, raw = { camera = 'X-H2S', lensMaker = 'FUJIFILM' }, jpeg = { captureDateTime = '2026:10:09 12:34:56' },
    })
    local result = assert(reader.read('/photo.jpg', 'same_then_parent'))
    equal(result.metadata.filmSim, 'CLASSIC_NEGATIVE'); equal(result.metadata.camera, 'X-H2S')
    equal(result.fieldSources.captureDateTime.sourceKind, 'jpeg'); equal(#calls, 3); equal(#result.warnings, 3)
    equal(result.paths.raw, 'raw')
end)
test('does not fall through an XMP read error', function()
    local reader, calls = pipeline({ xmp = 'xmp', raw = 'raw' }, { raw = { camera = 'X-H2S' } }, 'xmp')
    local result, err = reader.read('/photo.jpg', 'same_then_parent'); equal(result, nil); equal(err.code, 'ReadError'); equal(#calls, 1)
end)
test('cancels before reading a source', function()
    local reader, calls = pipeline({ raw = 'raw' }, { raw = {} })
    local result, err = reader.read('/photo.RAF', 'same_then_parent', function() return true end)
    equal(result, nil); equal(err.code, 'Canceled'); equal(#calls, 0)
end)
test('asks the filesystem about case-equivalent existing names', function()
    local h = newHarness { caseInsensitive = true, extraFiles = { ['/output/TEST_DSCF1234.JPG'] = 'file' } }
    h.run(); equal(h.copies[1][2], '/output/test_DSCF1234_001.jpg')
end)
test('asks the filesystem about Unicode-equivalent existing names', function()
    local h = newHarness { original = '/original/café.JPG',
        extraFiles = { ['/output/test_cafe\204\129.jpg'] = 'file' },
        existsTransform = function(path) return (path:gsub('é', 'e\204\129')) end }
    -- Keep the synthetic original readable after the test-only filesystem transform.
    h.files['/original/cafe\204\129.JPG'] = 'file'
    h.run(); equal(h.copies[1][2], '/output/test_café_001.jpg')
end)
for _, name in ipairs { 'COM¹', 'LPT³' } do
    test('rejects superscript port names for subfolders: ' .. name, function()
        local h = newHarness { useSubfolder = true, subfolder = name }; h.run()
        equal(#h.errors, 1); equal(#h.copies, 0); equal(#h.createdDirectories, 0)
    end)
end
test('uses only collision suffixes across repeated independent exports', function()
    local h = newHarness(); h.settings.fprTemplate = '{Original}'
    h.run(); h.run(); h.run()
    equal(h.copies[1][2], '/output/DSCF1234.jpg')
    equal(h.copies[2][2], '/output/DSCF1234_001.jpg')
    equal(h.copies[3][2], '/output/DSCF1234_002.jpg')
end)
for _, case in ipairs {
    { 'XMP-crs:CameraProfile', 'ETERNA', 'ETERNA' },
    { 'XMP-crs:LookName', 'CLASSIC_NEGATIVE', 'CLASSIC-Neg' },
    { 'FujiFilm:FilmMode', 'VELVIA', 'FORTE-CHROME' },
    { nil, nil, 'FORTE-CHROME' },
} do
    test('uses only rendered development profiles for FilmSim: ' .. tostring(case[1]), function()
        local source = { camera = 'X-T6', filmSim = 'FORTE_CHROME' }
        local h = newHarness { metadata = source, renderTag = case[1], renderFilm = case[2] }
        h.settings.fprTemplate = '{Camera}_{FilmSim}_{Original}'
        h.run(); equal(h.renderReads, 1); equal(#h.errors, 0)
        equal(h.copies[1][2], '/output/X-T6_' .. case[3] .. '_DSCF1234.jpg')
        equal(source.filmSim, 'FORTE_CHROME')
    end)
end
test('skips rendered metadata without FilmSim', function()
    local h = newHarness { renderReadError = true }
    h.settings.fprTemplate = '{Original}'
    h.run(); equal(h.renderReads, nil); equal(#h.copies, 1)
end)
for _, option in ipairs { 'renderReadError', 'cancelRenderRead' } do
    test('stops before saving on ' .. option, function()
        local h = newHarness { [option] = true }
        h.settings.fprTemplate = '{FilmSim}_{Original}'
        h.run(); equal(h.renderReads, 1); equal(#h.copies, 0)
        if option == 'renderReadError' then equal(#h.errors, 1) end
    end)
end
test('uses formatted lens and film display names in actual saves', function()
    local h = newHarness { metadata = { lens = 'XF200mm  F2 R LM  OIS WR', filmSim = 'PRO_NEG_HI' } }
    h.settings.fprTemplate = '{Lens}_{FilmSim}_{Original}'
    h.run(); equal(h.copies[1][2], '/output/XF200mm-F2-R-LM-OIS-WR_PRO-Neg-Hi_DSCF1234.jpg')
end)
test('transfers a rendition rendered into the final folder without leaving the original name', function()
    local h = newHarness { rendered = '/output/DSCF1234.jpg' }; h.run()
    equal(#h.errors, 0); equal(h.files['/output/test_DSCF1234.jpg'], 'file')
    equal(h.files['/output/DSCF1234.jpg'], nil); equal(h.files['/original/DSCF1234.RAF'], 'file')
end)
test('accepts the owned SDK output when it already has the final name', function()
    local h = newHarness { rendered = '/output/DSCF1234.jpg' }; h.settings.fprTemplate = '{Original}'
    h.run(); equal(#h.errors, 0); equal(#h.copies, 0)
    equal(h.files['/output/DSCF1234.jpg'], 'file'); equal(h.files['/output/DSCF1234_001.jpg'], nil)
end)
test('preserves existing output while transferring a rendition from the final folder', function()
    local h = newHarness { rendered = '/output/DSCF1234.jpg', extraFiles = { ['/output/test_DSCF1234.jpg'] = 'file' } }
    h.run(); equal(#h.errors, 0); equal(h.files['/output/test_DSCF1234.jpg'], 'file')
    equal(h.files['/output/test_DSCF1234_001.jpg'], 'file'); equal(h.files['/output/DSCF1234.jpg'], nil)
end)
test('preserves final destination across repeated update callbacks without opening a dialog', function()
    local h = newHarness { useSubfolder = true, subfolder = 'exports' }
    h.provider.updateExportSettings(h.settings); h.provider.updateExportSettings(h.settings)
    equal(h.settings.phase1Destination.kind, 'specificFolder'); equal(h.settings.phase1Destination.path, '/output')
    equal(h.settings.phase1Destination.useSubfolder, true); equal(h.settings.phase1Destination.subfolder, 'exports')
    h.run(); equal(h.copies[1][2], '/output/exports/test_DSCF1234.jpg')
end)
test('rejects cached temporary settings without an original destination', function()
    local h = newHarness(); h.settings.phase1Destination = nil
    local ok, message = pcall(h.provider.updateExportSettings, h.settings)
    equal(ok, false); assert(message:find('保存先を復元', 1, true)); equal(#h.copies, 0)
end)
test('does not read a fresh SDK JPEG discovered next to its RAW as source metadata', function()
    local paths = { raw = 'raw', jpeg = 'rendered' }
    local reader, calls = pipeline(paths, { raw = { camera = 'X-H2S' }, rendered = { camera = 'Wrong source' } })
    local result = assert(reader.read('/photo.RAF', 'same_then_parent', nil,
        function(path) return path == 'rendered' end))
    equal(#calls, 1); equal(result.paths.jpeg, nil); equal(result.metadata.camera, 'X-H2S')
    equal(paths.jpeg, 'rendered')
end)
test('invokes C2PA preparation only when ON', function()
    local h = newHarness(); h.settings.fprRemoveC2pa = true; h.run()
    equal(h.c2paCalls, 1); equal(h.releases, 1); equal(#h.errors, 0)
    equal(h.copies[1][1], '/temporary/c2pa-clean.jpg')
    local off = newHarness(); off.run(); equal(off.c2paCalls, nil)
end)
for _, options in ipairs { { c2paError = true }, { cancelC2pa = true }, { commitError = true } } do
    test('never publishes a failed, canceled, or changed C2PA artifact', function()
        local h = newHarness(options); h.settings.fprRemoveC2pa = true; h.run()
        equal(#h.copies, 0); equal(#h.errors, 1); equal(h.releases, 1)
        equal(h.files['/original/DSCF1234.RAF'], 'file')
    end)
end
for _, options in ipairs { { copyFailure = true }, { partialFailure = true }, { copyException = true } } do
    test('reports a final transfer failure after C2PA removal and releases its work copy', function()
        local h = newHarness(options); h.settings.fprRemoveC2pa = true; h.run()
        equal(#h.errors, 1); equal(h.releases, 1); equal(h.c2paCalls, 1)
        equal(h.files['/original/DSCF1234.RAF'], 'file'); equal(h.files['/temporary/c2pa-clean.jpg'], nil)
        if options.partialFailure then equal(h.files['/output/test_DSCF1234.jpg'], 'file') end
    end)
end
test('cleans the original name before formatting without altering literals or camera metadata', function()
    local h = newHarness { original = '/original/DSCF9649-DxO_DeepPRIME XD2s_XD.DNG', metadata = { camera = 'DxO' } }
    h.settings.fprTemplate = 'DxO_{Camera}_{Original}'; h.settings.fprExcludedStrings = '-DxO_DeepPRIME XD2s_XD\nDxO'
    h.run(); equal(#h.errors, 0); equal(h.copies[1][2], '/output/DxO_DxO_DSCF9649.jpg')
end)
test('can omit Original entirely even if its cleaned value is empty', function()
    local h = newHarness { metadata = { camera = 'X-H2S' } }; h.settings.fprTemplate = '{Camera}'
    h.settings.fprExcludedStrings = 'DSCF1234'; h.run(); equal(#h.errors, 0); equal(h.copies[1][2], '/output/X-H2S.jpg')
end)
test('fails an empty cleaned Original only when the template needs it', function()
    local h = newHarness(); h.settings.fprTemplate = '{Original}'; h.settings.fprExcludedStrings = 'DSCF1234'
    h.run(); equal(#h.errors, 1); equal(#h.copies, 0)
end)
test('cleans names before resolving collisions and reveals only final paths', function()
    local h = newHarness { original = '/original/DSCF1234-DxO.RAF', repeatCount = 2 }
    h.settings.fprTemplate = '{Original}'; h.settings.fprExcludedStrings = '-DxO'; h.settings.fprPostProcessing = 'reveal'
    h.run(); equal(h.copies[2][2], '/output/DSCF1234_001.jpg'); equal(#h.revealed, 1)
    equal(h.revealed[1], '/output/DSCF1234.jpg')
end)
test('opens only successful final outputs after C2PA processing', function()
    local h = newHarness { repeatCount = 2, firstReadError = true, extraFiles = { ['/Apps/Editor.app'] = 'directory' } }
    h.settings.fprRemoveC2pa = true; h.settings.fprPostProcessing = 'open_application'; h.settings.fprPostProcessingApplication = '/Apps/Editor.app'
    h.run(); equal(#h.errors, 1); equal(#h.opened, 1); equal(h.opened[1], '/output/test_DSCF1234.jpg')
end)
test('mac command receives only successful final JPEGs after C2PA and renaming', function()
    local script = '/Scripts/Finish.command'
    local h = newHarness { repeatCount = 2, firstReadError = true, extraFiles = { [script] = 'file' } }
    h.settings.fprRemoveC2pa = true; h.settings.fprPostProcessing = 'open_application'; h.settings.fprPostProcessingApplication = script
    h.run(); equal(#h.errors, 1); equal(h.commandPath, script)
    equal(#h.commandPaths, 1); equal(h.commandPaths[1], '/output/test_DSCF1234.jpg'); equal(h.opened, nil)
end)
test('command exit or exception is a warning while completed JPEGs survive', function()
    local script = '/Scripts/Finish.command'
    for _, options in ipairs { { commandExit = 7 }, { postFailure = true } } do
        options.extraFiles = { [script] = 'file' }
        local h = newHarness(options); h.settings.fprPostProcessing = 'open_application'; h.settings.fprPostProcessingApplication = script
        h.run(); equal(#h.errors, 0); equal(h.files['/output/test_DSCF1234.jpg'], 'file')
        equal(#h.messages, 0); assert(h.warnings[1]:find('後処理に失敗しました', 1, true))
        equal(h.opened, nil)
    end
end)
test('command never launches after cancellation or with no successful JPEG', function()
    local script = '/Scripts/Finish.command'
    for _, options in ipairs { { canceled = true }, { skipped = true }, { firstReadError = true } } do
        options.extraFiles = { [script] = 'file' }
        local h = newHarness(options); h.settings.fprPostProcessing = 'open_application'; h.settings.fprPostProcessingApplication = script
        h.run(); equal(h.commandPath, nil)
    end
end)
test('post-processing failure is a warning and does not roll back saved JPEGs', function()
    local h = newHarness { postFailure = true }; h.settings.fprPostProcessing = 'reveal'; h.run()
    equal(#h.errors, 0); equal(h.files['/output/test_DSCF1234.jpg'], 'file'); equal(#h.messages, 0)
    assert(h.warnings[1]:find('後処理に失敗しました', 1, true))
end)
test('cancellation does not invoke post-processing', function()
    local h = newHarness { canceled = true }; h.settings.fprPostProcessing = 'reveal'; h.run()
    equal(h.revealed, nil); equal(h.iterated, nil); equal(h.waits, 0)
end)
test('uses the planned rendition count even when a photo fails', function()
    local h = newHarness { repeatCount = 3, firstReadError = true }; h.run()
    equal(h.progressTitle, '3個のファイルを書き出し中'); equal(#h.copies, 2)
end)
test('cancelling a later photo keeps saved files without launching post-processing', function()
    local h = newHarness { repeatCount = 2, onRead = function(state)
        if state.reads == 2 then state.cancelRequested = true end
    end }
    h.settings.fprPostProcessing = 'reveal'; h.run()
    equal(#h.copies, 1); equal(h.revealed, nil); equal(h.files['/output/test_DSCF1234.jpg'], 'file')
end)
test('invalid post-processing settings fail before rendering', function()
    local h = newHarness(); h.settings.fprPostProcessing = 'open_application'; h.settings.fprPostProcessingApplication = '/missing.app'
    h.run(); equal(h.waits, 0); equal(#h.copies, 0); equal(h.messages[1][3], 'critical')
end)
test('freezes exclusion and post-processing settings across the whole session', function()
    local h = newHarness { original = '/original/DSCF1234-DxO.RAF', repeatCount = 2, onRead = function(state)
        state.settings.fprExcludedStrings = ''; state.settings.fprPostProcessing = 'none'
    end }
    h.settings.fprTemplate = '{Original}'; h.settings.fprExcludedStrings = '-DxO'; h.settings.fprPostProcessing = 'reveal'
    h.run(); equal(h.copies[2][2], '/output/DSCF1234_001.jpg'); equal(#h.revealed, 1)
end)
test('successful exports do not show completion information dialogs', function()
    local h = newHarness(); h.run(); equal(#h.copies, 1); equal(#h.messages, 0)
end)
test('successful C2PA processing and Finder reveal do not show completion dialogs', function()
    local h = newHarness(); h.settings.fprRemoveC2pa = true; h.settings.fprPostProcessing = 'reveal'
    h.run(); equal(#h.copies, 1); equal(#h.revealed, 1); equal(#h.messages, 0)
end)
test('exports with no processed files do not show information dialogs', function()
    local h = newHarness { skipped = true }; h.run(); equal(#h.copies, 0); equal(#h.messages, 0)
end)
test('records aggregate anonymous performance only when explicitly injected by the harness', function()
    local now = 0
    local h = newHarness { measurePerformance = true, clock = function() now = now + 0.01; return now end }
    h.settings.fprTemplate = '{FilmSim}_{Original}'
    h.run()
    assert(#h.copies == 1 and next(h.errors) == nil)
    local summary = assert(h.measurements[1])
    assert(summary:find('selected=1 saved=1 failed=0 skipped=0 canceled=false', 1, true))
    for _, stage in ipairs { 'render_wait', 'source_search', 'source_raw', 'render_metadata', 'naming', 'save', 'name_search', 'move', 'total' } do
        assert(summary:find(stage .. '=1/', 1, true), stage)
    end
    assert(summary:find('c2pa_enabled=false', 1, true))
    assert(not summary:find('DSCF', 1, true) and not summary:find('/original', 1, true))
end)
test('does not invoke the performance clock on ordinary exports', function()
    local h = newHarness { clock = function() error('Clock unexpectedly invoked') end }
    h.run()
    assert(#h.copies == 1 and next(h.errors) == nil and not h.measurements)
end)
test('a broken clock does not block export', function()
    local h = newHarness { measurePerformance = true, clock = function() error('Clock failure') end }
    h.run()
    assert(#h.copies == 1 and next(h.errors) == nil)
    assert(h.measurements[1]:find('render_wait=0/0.000s', 1, true))
end)
for _, legacy in ipairs { true, false, 'invalid', 1, {} } do
    test('ignores old performance preference: ' .. type(legacy) .. tostring(legacy), function()
        local h = newHarness { clock = function() error('Legacy clock unexpectedly invoked') end }
        h.settings.fprMeasurePerformance = legacy
        h.provider.updateExportSettings(h.settings)
        h.run()
        equal(#h.copies, 1); equal(#h.errors, 0); equal(h.measurements, nil)
    end)
end
print(string.format('%d Phase 9 pipeline tests passed.', count))
