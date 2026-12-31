local pluginPath = 'src/FujiPhotoRenamer.lrplugin'
local count = 0
local function equal(actual, expected) assert(actual == expected, tostring(actual) .. ' ~= ' .. tostring(expected)) end
local function test(name, callback) callback(); count = count + 1; print('PASS ' .. name) end
local properties = assert(loadfile('tests/support/observable_properties.lua'))()
local factory = {}
function factory:control_spacing() return 6 end
for _, kind in ipairs { 'static_text', 'edit_field', 'popup_menu', 'checkbox', 'push_button', 'row' } do
    factory[kind] = function(_, specification) specification.kind = kind; return specification end
end
local namespaces = {
    LrXml = {}, LrMD5 = { digest = function() error('Unexpected digest') end },
        LrDate = { currentTime = os.clock },
        LrLogger = function() return { enable = function() end, warn = function() end } end,
    LrDialogs = {}, LrShell = {}, LrFileUtils = { exists = function(path) return path == '/Applications/Editor.app' and 'directory' or false end }, LrTasks = {}, LrApplication = {},
    LrPathUtils = { child = function(parent, leaf) return parent .. '/' .. leaf end,
        isAbsolute = function(path) return path:sub(1, 1) == '/' end, extension = function(path) return path:match('%.([^.]*)$') or '' end },
    LrView = { bind = function(key) return { bindingKey = key } end },
}
local loader = assert(loadfile(pluginPath .. '/ExportServiceProvider.lua'))
setfenv(loader, setmetatable({ _PLUGIN = { path = pluginPath },
    import = function(name) return assert(namespaces[name], name) end,
    require = function(name) error('No script by the name ' .. name) end,
}, { __index = _G }))
local provider = loader()
local function start(initial) local props, observed = properties(initial); provider.startDialog(props); return props, observed end
local function findControl(props, key)
    for _, builder in ipairs { provider.sectionsForTopOfDialog, provider.sectionsForBottomOfDialog } do
        for _, section in ipairs(builder(factory, props)) do
            for _, control in ipairs(section) do
                local binding = control.value or control.title
                if type(binding) == 'table' and binding.bindingKey == key then return control end
            end
        end
    end
    error('Missing control ' .. key)
end

test('uses Lightroom standard export location and nine persistent settings', function()
    equal(provider.showSections[1], 'exportLocation'); equal(#provider.exportPresetFields, 9)
    local expected = { fprTemplate = 'string', fprRawSearchMode = 'string', fprOmitDuplicateManufacturer = 'boolean', fprRemoveC2pa = 'boolean',
        fprExcludedStrings = 'string', fprPostProcessing = 'string', fprPostProcessingApplication = 'string', fprUseCatalogMetadata = 'boolean', fprMeasurePerformance = 'boolean' }
    for _, field in ipairs(provider.exportPresetFields) do equal(type(field.default), expected[field.key]); expected[field.key] = nil end
    equal(next(expected), nil)
end)
test('shows the chosen source and ignores the obsolete executable setting', function()
    local props = start { fprExifToolPath = '/old/tool' }
    equal(props.fprUseCatalogMetadata, false)
    equal(findControl(props, 'fprUseCatalogMetadata').kind, 'checkbox')
    assert(props.fprExportStatus:find('XMP → RAW → JPG', 1, true))
    props.fprUseCatalogMetadata = true
    assert(props.fprExportStatus:find('カタログの情報', 1, true))
    props.fprTemplate = '{Camera}_{FilmSim}'
    assert(props.fprExportStatus:find('カタログとファイルの情報', 1, true))
    props.fprUseCatalogMetadata = 'true'
    assert(props.LR_cantExportBecause)
end)
test('shows a sample when no photo or ExifTool is available', function()
    local props = start()
    equal(props.fprPreview, '20261008_123456_DSCF1234.jpg')
    equal(props.fprOmitDuplicateManufacturer, true); equal(props.fprRemoveC2pa, false)
    equal(props.fprRawSearchMode, 'same_then_parent'); equal(props.LR_cantExportBecause, nil)
end)
test('preserves restored settings including false instead of resetting defaults', function()
    local props = start { fprTemplate = '{Original}', fprRawSearchMode = 'parent_directory', fprOmitDuplicateManufacturer = false }
    equal(props.fprTemplate, '{Original}'); equal(props.fprRawSearchMode, 'parent_directory'); equal(props.fprOmitDuplicateManufacturer, false)
end)
test('updates preview on template edits without losing typed text', function()
    local props = start(); props.fprTemplate = '{Date}_{Time}_{Original}'
    equal(props.fprPreview, '20261008_123456_DSCF1234.jpg'); equal(props.fprTemplate, '{Date}_{Time}_{Original}')
end)
test('updates manufacturer omission live in both directions', function()
    local props = start { fprTemplate = '{CameraMaker}_{Camera}_{LensMaker}' }
    equal(props.fprPreview, 'FUJIFILM_X-H2S.jpg')
    props.fprOmitDuplicateManufacturer = false; equal(props.fprPreview, 'FUJIFILM_X-H2S_FUJIFILM.jpg')
    props.fprOmitDuplicateManufacturer = true; equal(props.fprPreview, 'FUJIFILM_X-H2S.jpg')
    assert(props.fprPreviewStatus:find('LensMaker', 1, true))
end)
test('reuses sanitizer in the UI preview', function()
    local props = start { fprTemplate = 'name?:{Original}' }
    equal(props.fprPreview, 'name__DSCF1234.jpg')
end)
for _, template in ipairs { '{Unknown}', '{Date', '', 'a/b', 'CON', '.hidden' } do
    test('reports invalid template without throwing: ' .. template, function()
        local props = start { fprTemplate = template }
        assert(type(props.LR_cantExportBecause) == 'string'); equal(props.fprTemplate, template)
        equal(props.fprPreview, 'プレビューを作成できません。')
        props.fprTemplate = '{Original}'; equal(props.LR_cantExportBecause, nil); equal(props.fprPreview, 'DSCF1234.jpg')
    end)
end
for _, mode in ipairs { 'same_directory', 'parent_directory', 'same_then_parent' } do
    test('stores RAW search mode: ' .. mode, function()
        local props = start(); props.fprRawSearchMode = mode
        equal(props.fprRawSearchMode, mode); equal(props.LR_cantExportBecause, nil)
    end)
end
for _, values in ipairs { { fprRawSearchMode = 'recursive' }, { fprOmitDuplicateManufacturer = 'ON' }, { fprRemoveC2pa = 1 } } do
    test('blocks corrupt preset values', function() local props = start(values); assert(type(props.LR_cantExportBecause) == 'string') end)
end
test('stores C2PA ON and allows verified export processing', function()
    local props = start(); props.fprRemoveC2pa = true
    equal(props.LR_cantExportBecause, nil); equal(props.fprRemoveC2pa, true)
    props.fprRemoveC2pa = false; equal(props.LR_cantExportBecause, nil)
end)
test('restoring an ON preset never silently turns C2PA off', function()
    local props = start { fprRemoveC2pa = true }; equal(props.fprRemoveC2pa, true); equal(props.LR_cantExportBecause, nil)
end)
test('declares immediate edits, read-only preview and all RAW choices', function()
    local props = start(); local edit = findControl(props, 'fprTemplate'); equal(edit.immediate, true)
    equal(findControl(props, 'fprPreview').enabled, false)
    local items = findControl(props, 'fprRawSearchMode').items; equal(#items, 3)
    equal(items[1].value, 'same_directory'); equal(items[2].value, 'parent_directory'); equal(items[3].value, 'same_then_parent')
    equal(findControl(props, 'fprOmitDuplicateManufacturer').kind, 'checkbox')
    equal(findControl(props, 'fprRemoveC2pa').kind, 'checkbox')
end)
test('makes sample and actual export behavior explicit', function()
    local props = start(); local section = provider.sectionsForTopOfDialog(factory, props)[1]
    equal(section.bind_to_object, props)
    local labels = {}
    for _, view in ipairs(section) do if type(view.title) == 'string' then labels[#labels + 1] = view.title end end
    assert(props.fprPreviewSource:find('サンプル情報', 1, true))
    assert(props.fprExportStatus:find('このテンプレートで保存', 1, true))
end)
test('removes observers on close and avoids duplicates on reopening', function()
    local props, observed = start(); equal(observed(), 9)
    provider.startDialog(props); equal(observed(), 9)
    provider.endDialog(props, 'cancel'); equal(observed(), 0)
    local preview = props.fprPreview; props.fprTemplate = '{FilmSim}'; equal(props.fprPreview, preview)
    provider.startDialog(props); equal(observed(), 9); equal(props.fprPreview, 'PROVIA.jpg')
    provider.endDialog(props, 'changedServiceProvider'); equal(observed(), 0)
    provider.endDialog(props, 'ok'); equal(observed(), 0)
end)
test('declares only scalar settings for Lightroom preset storage', function()
    local original = start { fprTemplate = '{Camera}', fprRawSearchMode = 'parent_directory', fprOmitDuplicateManufacturer = false }
    local preset = {}
    for _, field in ipairs(provider.exportPresetFields) do preset[field.key] = original[field.key] end
    equal(preset.fprPreview, nil); equal(preset.fprPreviewStatus, nil); equal(preset.LR_cantExportBecause, nil)
    local restored = start(preset); equal(restored.fprPreview, 'X-H2S.jpg'); equal(restored.fprOmitDuplicateManufacturer, false)
end)
test('preserves enabled C2PA in export settings', function()
    local settings = { fprRemoveC2pa = true, LR_export_destinationType = 'sourceFolder' }
    provider.updateExportSettings(settings)
    equal(settings.fprRemoveC2pa, true); equal(settings.LR_export_destinationType, 'tempFolder')
end)
test('blocks invalid templates for programmatic export too', function()
    local ok = pcall(provider.updateExportSettings, { fprTemplate = '{Unknown}' }); equal(ok, false)
end)
test('preserves custom settings while directing actual export to temporary JPEG', function()
    local settings = { fprTemplate = '{Camera}', fprRawSearchMode = 'parent_directory', fprOmitDuplicateManufacturer = false,
        fprRemoveC2pa = false, LR_export_destinationType = 'sourceFolder', LR_export_useSubfolder = true, LR_export_destinationPathSuffix = 'exports' }
    provider.updateExportSettings(settings)
    equal(settings.fprTemplate, '{Camera}'); equal(settings.fprOmitDuplicateManufacturer, false)
    equal(settings.phase1Destination.kind, 'sourceFolder'); equal(settings.phase1Destination.subfolder, 'exports')
    equal(settings.LR_export_destinationType, 'tempFolder'); equal(settings.LR_format, 'JPEG')
end)
test('clears only this provider export blocker when switching services', function()
    local props = start { fprTemplate = '{Unknown}' }
    assert(props.LR_cantExportBecause)
    provider.endDialog(props, 'changedServiceProvider'); equal(props.LR_cantExportBecause, nil)
    provider.startDialog(props); props.LR_cantExportBecause = 'Another provider reason'
    provider.endDialog(props, 'changedServiceProvider'); equal(props.LR_cantExportBecause, 'Another provider reason')
end)
test('all token buttons share one row and immediately update the preview', function()
    local props = start { fprTemplate = 'prefix_' }
    local section = provider.sectionsForTopOfDialog(factory, props)[1]
    local titles, rowCount = {}, 0
    for _, view in ipairs(section) do
        if view.kind == 'row' then
            rowCount = rowCount + 1
            equal(#view, 9)
            for _, button in ipairs(view) do
                props.fprTemplate = 'prefix_'
                button.action()
                equal(props.fprTemplate, 'prefix_' .. button.title)
                assert(props.fprPreview:find('prefix_', 1, true)); equal(props.LR_cantExportBecause, nil)
                titles[button.title] = true
            end
        end
    end
    local n = 0; for _ in pairs(titles) do n = n + 1 end
    equal(rowCount, 1)
    equal(n, 9); equal(titles['{Extension}'], nil); equal(titles['{ISO}'], nil); equal(titles['{FocalLength}'], nil); equal(titles['{Sequence}'], nil)
end)
test('migrates the old extension suffix on opening and applying presets', function()
    local props = start { fprTemplate = '{Original}.{Extension}' }
    equal(props.fprTemplate, '{Original}'); equal(props.fprPreview, 'DSCF1234.jpg')
    props.fprTemplate = '{Camera}.{Extension}'
    equal(props.fprTemplate, '{Camera}'); equal(props.fprPreview, 'X-H2S.jpg')
end)
test('rejects removed tokens except for the legacy terminal suffix', function()
    local props = start { fprTemplate = '{Extension}_{Original}' }; assert(props.LR_cantExportBecause)
    props.fprTemplate = '{Extention}'; assert(props.LR_cantExportBecause)
    props.fprTemplate = '{{Extension}}_{Original}'
    equal(props.fprTemplate, '{{Extension}}_{Original}'); equal(props.fprPreview, '{Extension}_DSCF1234.jpg')
end)
for _, template in ipairs { '{ISO}', '{FocalLength}' } do
    test('reports removed numeric tokens in existing templates: ' .. template, function()
        local props = start { fprTemplate = template }
        equal(props.fprTemplate, template); assert(props.LR_cantExportBecause)
        props.fprTemplate = '{Original}'; equal(props.LR_cantExportBecause, nil)
    end)
end
test('migrates the legacy terminal sequence and extension suffix', function()
    local props = start { fprTemplate = '{DateTime}_{Original}_{Sequence}.{Extension}' }
    equal(props.fprTemplate, '{DateTime}_{Original}'); equal(props.fprPreview, '20261008_123456_DSCF1234.jpg')
    props.fprTemplate = '{Original}_{Sequence}'; equal(props.fprTemplate, '{Original}')
    props.fprTemplate = '{{Sequence}}_{Original}'; equal(props.fprPreview, '{Sequence}_DSCF1234.jpg')
    props.fprTemplate = '{Sequence}_{Original}'; assert(props.LR_cantExportBecause)
end)
test('exclusion settings refresh the original token before template formatting', function()
    local props = start { fprTemplate = 'DSCF_{Original}', fprExcludedStrings = 'DSCF' }
    equal(props.fprPreview, 'DSCF_1234.jpg')
    props.fprExcludedStrings = '1234'; equal(props.fprPreview, 'DSCF_DSCF.jpg')
    equal(findControl(props, 'fprExcludedStrings').height_in_lines, 4)
end)
test('a rule removing the sample name does not block exporting unrelated real photos', function()
    local props = start { fprTemplate = '{Original}', fprExcludedStrings = 'DSCF1234' }
    assert(props.fprPreview:find('プレビュー', 1, true)); equal(props.LR_cantExportBecause, nil)
end)
test('invalid exclusions block exports and recover after editing', function()
    local props = start(); props.fprExcludedStrings = false; assert(props.LR_cantExportBecause)
    props.fprExcludedStrings = ''; equal(props.LR_cantExportBecause, nil)
end)
test('post-processing settings persist and validate the chosen app', function()
    local props = start { fprPostProcessing = 'open_application', fprPostProcessingApplication = '/Applications/Editor.app' }
    equal(provider.sectionsForBottomOfDialog(factory, props)[1].title, '後処理')
    equal(props.fprPostProcessingApplicationEnabled, true)
    equal(props.LR_cantExportBecause, nil)
    equal(findControl(props, 'fprPostProcessing').items[3].value, 'open_application')
    props.fprPostProcessingApplication = '/missing.app'; assert(props.LR_cantExportBecause)
    props.fprPostProcessing = 'none'; equal(props.LR_cantExportBecause, nil)
end)
test('places the application path and chooser on the same row and enables them only in application mode', function()
    local props = start { fprPostProcessingApplication = '/Applications/Editor.app' }
    local section = provider.sectionsForBottomOfDialog(factory, props)[1]
    local row
    for _, control in ipairs(section) do
        if control.kind == 'row' then row = control end
    end
    assert(row)
    equal(#row, 2)
    equal(row[1].kind, 'edit_field')
    equal(row[1].value.bindingKey, 'fprPostProcessingApplication')
    equal(row[2].kind, 'push_button')
    local enabledKey = row[1].enabled.bindingKey
    equal(row[2].enabled.bindingKey, enabledKey)
    for _, mode in ipairs { 'none', 'reveal', 'open_application', 'reveal', 'none' } do
        props.fprPostProcessing = mode
        equal(props[enabledKey], mode == 'open_application')
        equal(props.fprPostProcessingApplication, '/Applications/Editor.app')
        if mode ~= 'open_application' then row[2].action() end
    end
    props.fprPostProcessing = 'open_application'
    namespaces.LrDialogs.runOpenPanel = function() return nil end
    row[2].action()
    equal(props.fprPostProcessingApplication, '/Applications/Editor.app')
    namespaces.LrDialogs.runOpenPanel = function(options)
        equal(options.allowsMultipleSelection, false)
        return { '/Applications/New Editor.app' }
    end
    row[2].action()
    equal(props.fprPostProcessingApplication, '/Applications/New Editor.app')
    namespaces.LrDialogs.runOpenPanel = nil
    provider.endDialog(props)
    equal(props[enabledKey], false)
end)
test('standard watermark settings are displayed and preserved', function()
    local found = false
    for _, section in ipairs(provider.showSections) do if section == 'watermarking' then found = true end end
    assert(found)
    local settings = { LR_useWatermark = true, LR_watermarking_id = 'fixture-watermark',
        LR_export_destinationType = 'specificFolder', LR_export_destinationPathPrefix = '/output' }
    provider.updateExportSettings(settings)
    equal(settings.LR_useWatermark, true); equal(settings.LR_watermarking_id, 'fixture-watermark')
end)
test('exclusion editing disables export until explicitly completed', function()
    local props = start { fprTemplate = '{Original}' }
    local toggle = findControl(props, 'fprExclusionsEditButtonTitle')
    equal(props.fprExclusionsEditing, false)
    equal(findControl(props, 'fprExcludedStrings').enabled.bindingKey, 'fprExclusionsEditing')
    toggle.action(); equal(props.fprExclusionsEditing, true); assert(props.LR_cantExportBecause)
    props.fprExcludedStrings = 'DSCF\nunused'; equal(props.fprPreview, '1234.jpg'); assert(props.LR_cantExportBecause)
    assert(not pcall(provider.updateExportSettings, props))
    toggle.action(); equal(props.fprExclusionsEditing, false); equal(props.LR_cantExportBecause, nil)
end)
test('exclusion input explains Mac and Windows newline keys without an append button', function()
    local props = start { fprExcludedStrings = '-DxO' }
    local hasInstructions = false
    for _, view in ipairs(provider.sectionsForTopOfDialog(factory, props)[1]) do
        assert(view.title ~= '改行を追加')
        if view.kind == 'static_text' and type(view.title) == 'string' then
            assert(not view.title:find('編集中は書き出しを無効', 1, true))
        end
        if view.kind == 'static_text' and type(view.title) == 'string'
            and view.title:find('MacはOption＋Return', 1, true)
            and view.title:find('WindowsはCtrl＋J', 1, true) then
            hasInstructions = true
        end
    end
    assert(hasInstructions); equal(props.fprExcludedStrings, '-DxO')
end)
test('closing and restoring presets does not preserve exclusion editing mode', function()
    local props = start(); findControl(props, 'fprExclusionsEditButtonTitle').action()
    assert(props.LR_cantExportBecause)
    for _, field in ipairs(provider.exportPresetFields) do assert(field.key ~= 'fprExclusionsEditing') end
    provider.endDialog(props, 'cancel'); equal(props.fprExclusionsEditing, false); equal(props.LR_cantExportBecause, nil)
    provider.startDialog(props); equal(props.fprExclusionsEditing, false); equal(props.LR_cantExportBecause, nil)
end)
test('finishing exclusion editing retains validation errors', function()
    local props = start(); local toggle = findControl(props, 'fprExclusionsEditButtonTitle')
    toggle.action(); props.fprExcludedStrings = string.rep('a\n', 129)
    toggle.action(); equal(props.fprExclusionsEditing, false); assert(props.LR_cantExportBecause)
end)
print(string.format('%d Phase 8 SDK-boundary tests passed; Lightroom manual verification remains required.', count))
