local properties = assert(loadfile('tests/support/observable_properties.lua'))()
local count = 0
local function equal(a, b) assert(a == b, tostring(a) .. ' ~= ' .. tostring(b)) end
local function test(name, callback) callback(); count = count + 1; print('PASS ' .. name) end
local function loadCore(name, deps) return assert(loadfile('src/FujiPhotoRenamer.lrplugin/core/' .. name .. '.lua'))(deps) end
local function forbidden() error('Sample calculation must not access real metadata or schedule an asynchronous task.') end
local function harness(initial)
    local resolver = loadCore('MetadataResolver')
    local validations = 0
    local ui = assert(loadfile('src/FujiPhotoRenamer.lrplugin/ui/ExportDialog.lua')) {
        bind = function(key) return key end, parser = loadCore('TemplateParser'), sanitizer = loadCore('FilenameSanitizer'),
        tokens = loadCore('TokenResolver', { normalizer = loadCore('ManufacturerNormalizer'), metadataResolver = resolver }),
        tasks = { startAsyncTask = forbidden }, readPreview = forbidden,
        exclusions = loadCore('FilenameExclusions'),
        postProcessing = { validate = function(action, path)
            if action == 'open_application' then
                validations = validations + 1
                return path == '/Editor.app' or nil, 'アプリケーションが見つかりません。'
            end
            return true
        end },
    }
    local props = properties(initial or { fprTemplate = '{Camera}_{Original}' })
    ui.startDialog(props)
    return ui, props, function() return validations end
end
test('keeps the fixed sample even when real metadata access fails', function()
    local ui, props = harness()
    equal(ui.requestPreview, nil)
    equal(props.fprPreview, 'X-H2S_DSCF1234.jpg')
    props.fprTemplate = '{FilmSim}_{Original}'; equal(props.fprPreview, 'PROVIA_DSCF1234.jpg')
    equal(props.fprPreviewStatus, '')
end)
for _, case in ipairs {
    {'{Date}','20261008.jpg'}, {'{Time}','123456.jpg'}, {'{DateTime}','20261008_123456.jpg'},
    {'{CameraMaker}','FUJIFILM.jpg'}, {'{Camera}','X-H2S.jpg'}, {'{LensMaker}','FUJIFILM.jpg'},
    {'{Lens}','XF100-400mm.jpg'}, {'{FilmSim}','PROVIA.jpg'}, {'{Original}','DSCF1234.jpg'},
} do
    test('fixed sample token: ' .. case[1], function()
        local _, props = harness { fprTemplate = case[1], fprOmitDuplicateManufacturer = false }
        equal(props.fprPreview, case[2]); equal(props.LR_cantExportBecause, nil)
    end)
end
test('uses the same formatter and omissions for combined fixed data', function()
    local _, props = harness { fprTemplate = '{DateTime}_{CameraMaker}_{Camera}_{LensMaker}_{Lens}_{FilmSim}_{Original}' }
    equal(props.fprPreview, '20261008_123456_FUJIFILM_X-H2S_XF100-400mm_PROVIA_DSCF1234.jpg')
    props.fprOmitDuplicateManufacturer = false
    equal(props.fprPreview, '20261008_123456_FUJIFILM_X-H2S_FUJIFILM_XF100-400mm_PROVIA_DSCF1234.jpg')
end)
test('acquisition settings are saved but never change fixed sample data', function()
    local _, props = harness()
    for _, mode in ipairs { 'same_directory', 'parent_directory', 'same_then_parent' } do
        props.fprRawSearchMode = mode
        for _, selected in ipairs {true, false} do
            props.fprUseCatalogMetadata = selected
            equal(props.fprPreview, 'X-H2S_DSCF1234.jpg')
        end
    end
end)
test('recalculates sample only from committed literal rules', function()
    local _, props = harness { fprTemplate = '{Camera}_{Original}' }
    props.fprExcludedStrings = 'DSCF'; equal(props.fprPreview, 'X-H2S_1234.jpg')
    props.fprExcludedStrings = 'X-H2S'; equal(props.fprPreview, 'X-H2S_DSCF1234.jpg')
    props.fprExcludedStrings = 'DSCF1234'; assert(props.fprPreview:find('プレビュー不可', 1, true))
    equal(props.LR_cantExportBecause, nil)
end)
test('sample closure does not change settings or keep stale observers', function()
    local ui, props = harness()
    ui.endDialog(props); props.fprTemplate = '{Original}'; equal(props.fprPreview, 'X-H2S_DSCF1234.jpg')
    ui.startDialog(props); equal(props.fprPreview, 'DSCF1234.jpg')
end)
test('invalid settings are still blocked and show their reason', function()
    local _, props = harness()
    props.fprTemplate = '{Unknown}'; assert(props.LR_cantExportBecause); assert(props.fprPreviewStatus ~= '')
    props.fprTemplate = '{Original}'; equal(props.LR_cantExportBecause, nil); equal(props.fprPreviewStatus, '')
end)
test('app-path existence validation is independent of real-photo I/O', function()
    local _, props, checks = harness()
    equal(checks(), 0); props.fprPostProcessing = 'open_application'; equal(checks(), 1); assert(props.LR_cantExportBecause)
    equal(props.fprPreview, 'X-H2S_DSCF1234.jpg')
    equal(props.fprApplicationPath, '未選択')
    props.fprPostProcessingApplication = '/Editor.app'; equal(props.LR_cantExportBecause, nil); equal(props.fprApplicationPath, '/Editor.app')
    equal(props.fprPreview, 'X-H2S_DSCF1234.jpg')
    local before = checks(); props.fprPostProcessing = 'none'; equal(checks(), before)
end)
print(string.format('%d fixed sample tests passed.', count))
