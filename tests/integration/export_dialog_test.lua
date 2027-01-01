local pluginPath = arg[1] or 'src/FujiPhotoRenamer.lrplugin'
local count = 0
local function equal(actual, expected) assert(actual == expected, tostring(actual) .. ' ~= ' .. tostring(expected)) end
local function test(name, callback) callback(); count = count + 1; print('PASS ' .. name) end
local properties = assert(loadfile('tests/support/observable_properties.lua'))()
local factory = {}
function factory:control_spacing() return 6 end
for _, kind in ipairs { 'static_text', 'edit_field', 'popup_menu', 'checkbox', 'push_button', 'row', 'column', 'view', 'separator', 'simple_list' } do
    factory[kind] = function(_, specification) specification.kind = kind; return specification end
end
local queuedTasks, inTask
local function cooperativeTask(_, callback)
    local function run()
        local handlers = {}
        local ctx = { addCleanupHandler = function(_, handler) handlers[#handlers+1] = handler end }
        inTask = true
        local ok, result = pcall(callback, ctx)
        for i = #handlers, 1, -1 do handlers[i](ok, result) end
        inTask = false
    end
    if queuedTasks then queuedTasks[#queuedTasks + 1] = run else run() end
end
local namespaces = {
    LrXml = {}, LrMD5 = { digest = function() error('Unexpected digest') end },
        LrLogger = function() return { enable = function() end, warn = function() end } end,
    LrDialogs = {}, LrShell = {}, LrFileUtils = { exists = function(path) return (path == '/Applications/Editor.app' or path == '/Applications/New Editor.app' or path == '/Applications') and 'directory' or false end }, LrTasks = { pcall = pcall, startAsyncTask = function() error('Preview must not start a task') end },
    LrBinding = { makePropertyTable = function() return properties() end },
    LrFunctionContext = { postAsyncTaskWithContext = cooperativeTask, callWithContext = function(_, callback) return callback({}) end },
    LrPathUtils = { child = function(parent, leaf) return parent .. '/' .. leaf end,
        isAbsolute = function(path) return path:sub(1, 1) == '/' or path:match('^%a:[/\\]') ~= nil end,
        parent = function(path) return path:match('^(.*)[/\\][^/\\]+$') end, extension = function(path) return path:match('%.([^.]*)$') or '' end },
    LrView = { bind = function(key) return { bindingKey = type(key) == 'table' and (key.key or (key.keys and key.keys[2])) or key, bound = type(key) == 'table' and key.bind_to_object, operation = type(key) == 'table' and key.operation } end, osFactory = function() return factory end },
}
local function loadProvider(win)
    local loader = assert(loadfile(pluginPath .. '/ExportServiceProvider.lua'))
    setfenv(loader, setmetatable({ _PLUGIN = { path = pluginPath }, WIN_ENV = win == true,
        import = function(name) return assert(namespaces[name], name) end,
        require = function(name) error('No script by the name ' .. name) end,
    }, { __index = _G }))
    return loader()
end
local provider = loadProvider(false)
local function start(initial, options) local props, observed, drain = properties(initial, options); provider.startDialog(props); return props, observed, drain end
local function find(root, predicate)
    if predicate(root) then return root end
    for _, child in ipairs(root) do
        local found = find(child, predicate)
        if found then return found end
    end
end
local function findBound(root, key)
    return find(root, function(control)
        local binding = control.value or control.title
        return type(binding) == 'table' and binding.bindingKey == key
    end)
end
local function findControl(props, key)
    for _, builder in ipairs { provider.sectionsForTopOfDialog, provider.sectionsForBottomOfDialog } do
        local control = findBound(builder(factory, props), key)
        if control then return control end
    end
    error('Missing control ' .. key)
end
local function chooseMode(props, value)
    local menu = findControl(props, 'fprOpenActionsRequest')
    assert(menu.value.operation)
    local values = setmetatable({ value = value }, {
        __index = function(_, key) return props[key] end,
        __newindex = function(_, key, v) props[key] = v end,
    })
    menu.value.operation(nil, values, false)
end
local function displayMode(props)
    return findControl(props, 'fprOpenActionsRequest').value.operation(nil, props, true)
end
local function findTitle(root, title)
    return assert(find(root, function(c) return c.title == title end), 'Missing ' .. title)
end
local function appRow(props, selectedProvider)
    local bottom = (selectedProvider or provider).sectionsForBottomOfDialog(factory, props)
    return assert(find(bottom[2], function(c)
        return c.kind == 'row' and c[1] and c[1].title == 'ファイルパス :'
    end))
end
local function appButton(props, selectedProvider)
    return findTitle(appRow(props, selectedProvider), '選択…')
end
local function handlePanel(callback)
    namespaces.LrDialogs.presentModalDialog = function() error('Unexpected intermediate app dialog') end
    namespaces.LrDialogs.runOpenPanel = callback
    namespaces.LrDialogs.message = function(title, info) error(title .. ': ' .. tostring(info)) end
end
local function handleModal(callback)
    namespaces.LrDialogs.presentModalDialog = callback
    namespaces.LrDialogs.message = function(title, info) error(title .. ': ' .. tostring(info)) end
end
test('uses Lightroom standard export location and eight persistent settings', function()
    equal(provider.showSections[1], 'exportLocation'); equal(#provider.exportPresetFields, 8)
    local expected = { fprTemplate = 'string', fprRawSearchMode = 'string', fprOmitDuplicateManufacturer = 'boolean', fprRemoveC2pa = 'boolean',
        fprExcludedStrings = 'string', fprPostProcessing = 'string', fprPostProcessingApplication = 'string', fprUseCatalogMetadata = 'boolean' }
    for _, field in ipairs(provider.exportPresetFields) do equal(type(field.default), expected[field.key]); expected[field.key] = nil end
    equal(next(expected), nil)
end)
test('retains catalog options and ignores obsolete executable and performance settings', function()
    local props = start { fprExifToolPath = '/old/tool', fprMeasurePerformance = 'invalid' }
    equal(props.fprUseCatalogMetadata, false)
    equal(findControl(props, 'fprUseCatalogMetadata').kind, 'checkbox')
    props.fprUseCatalogMetadata = true
    props.fprTemplate = '{Camera}_{FilmSim}'
    equal(props.fprPreview, 'X-H2S_PROVIA.jpg')
    equal(props.LR_cantExportBecause, nil)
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
    equal(props.fprPreviewStatus, '')
end)
test('reuses sanitizer in the UI preview', function()
    local props = start { fprTemplate = 'name?:{Original}' }
    equal(props.fprPreview, 'name__DSCF1234.jpg')
end)
for _, template in ipairs { '{Unknown}', '{Date', '', 'a/b', 'CON', '.hidden' } do
    test('reports invalid template without throwing: ' .. template, function()
        local props = start { fprTemplate = template }
        assert(type(props.LR_cantExportBecause) == 'string'); equal(props.fprTemplate, template)
        assert(props.fprPreview:find('プレビュー不可', 1, true)); assert(props.fprPreviewStatus ~= '')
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
    local preview = findControl(props, 'fprPreview')
    equal(preview.kind, 'static_text'); equal(preview.enabled, nil)
    equal(preview.truncation, 'middle'); equal(preview.selectable, true)
    local items = findControl(props, 'fprRawSearchMode').items; equal(#items, 3)
    equal(items[1].value, 'same_directory'); equal(items[2].value, 'parent_directory'); equal(items[3].value, 'same_then_parent')
    equal(findControl(props, 'fprOmitDuplicateManufacturer').kind, 'checkbox')
    equal(findControl(props, 'fprRemoveC2pa').kind, 'checkbox')
end)
test('shows an explicitly labeled sample and no performance or selected-photo control', function()
    local props = start()
    local sections = provider.sectionsForTopOfDialog(factory, props)
    equal(#sections, 1); equal(sections[1].title, 'ファイル名'); equal(sections[1].bind_to_object, props)
    assert(findTitle(sections, 'プレビュー（サンプル）'))
    local forbidden = find(sections, function(c)
        return type(c.title) == 'string' and (c.title:find('性能計測', 1, true) or c.title:find('選択中の写真', 1, true) or c.title:find('詳細設定', 1, true))
    end)
    equal(forbidden, nil)
    equal(findBound(sections, 'fprMeasurePerformance'), nil)
    equal(props.fprPreviewStatus, '')
end)
test('removes observers on close and avoids duplicates on reopening', function()
    local props, observed = start(); equal(observed(), 12)
    provider.startDialog(props); equal(observed(), 12)
    provider.endDialog(props, 'cancel'); equal(observed(), 0)
    local preview = props.fprPreview; props.fprTemplate = '{FilmSim}'; equal(props.fprPreview, preview)
    provider.startDialog(props); equal(observed(), 12); equal(props.fprPreview, 'PROVIA.jpg')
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
test('the single token menu includes all nine tokens and supports repeated selection', function()
    local props = start { fprTemplate = 'prefix_' }
    local menu = findControl(props, 'fprTokenToAdd')
    equal(menu.kind, 'popup_menu'); equal(#menu.items, 10); equal(menu.items[1].value, '')
    equal(props.fprTokenToAdd, '')
    local titles = {}
    for i = 2, #menu.items do
        local token = menu.items[i].value
        props.fprTemplate = 'prefix_'
        props.fprTokenToAdd = token
        equal(props.fprTemplate, 'prefix_' .. token); equal(props.fprTokenToAdd, '')
        props.fprTokenToAdd = token
        equal(props.fprTemplate, 'prefix_' .. token .. token); equal(props.fprTokenToAdd, '')
        assert(props.fprPreview:find('prefix', 1, true)); equal(props.LR_cantExportBecause, nil)
        titles[token] = true
    end
    equal(titles['{Extension}'], nil); equal(titles['{ISO}'], nil); equal(titles['{FocalLength}'], nil); equal(titles['{Sequence}'], nil)
    props.fprTokenToAdd = 'invalid'; equal(props.fprTokenToAdd, '')
    for _, field in ipairs(provider.exportPresetFields) do assert(field.key ~= 'fprTokenToAdd') end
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
    equal(props.fprExclusionsSummary, '1件'); equal(findBound(provider.sectionsForTopOfDialog(factory, props), 'fprExcludedStrings'), nil)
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
    equal(provider.sectionsForBottomOfDialog(factory, props)[2].title, '後処理')
    equal(props.fprPostProcessingApplicationEnabled, true)
    equal(props.LR_cantExportBecause, nil)
    equal(findControl(props, 'fprOpenActionsRequest').items[3].value, 'open_application')
    props.fprPostProcessingApplication = '/missing.app'; assert(props.LR_cantExportBecause)
    props.fprPostProcessing = 'none'; equal(props.LR_cantExportBecause, nil)
end)
test('keeps C2PA separate and uses OS-appropriate postprocessing labels', function()
    local props = start()
    local bottom = provider.sectionsForBottomOfDialog(factory, props)
    equal(#bottom, 2); equal(bottom[1].title, 'Content Credentials（C2PA）'); equal(bottom[2].title, '後処理')
    local checkbox = findControl(props, 'fprRemoveC2pa')
    equal(checkbox.title, '書き出し時にC2PAを削除する')
    equal(#bottom[1], 1); equal(bottom[1][1].kind, 'checkbox')
    assert(checkbox.tooltip:find('JUMBF', 1, true))
    assert(checkbox.tooltip:find('保存しません', 1, true))
    equal(props.fprC2paSynopsis, '削除しない'); equal(props.fprC2paWarning, nil)
    props.fprRemoveC2pa = true
    equal(props.fprC2paSynopsis, '削除する'); equal(props.fprC2paWarning, nil)
    local enabledBottom = provider.sectionsForBottomOfDialog(factory, props)
    equal(#enabledBottom[1], 1); equal(enabledBottom[1][1].kind, 'checkbox')
    equal(props.fprC2paEnabled, nil)
    local mac = findControl(props, 'fprOpenActionsRequest')
    equal(mac.items[1].title, 'なにもしない'); equal(mac.items[2].title, 'Finder で表示')
    equal(mac.items[3].title, '他のアプリケーションで開く...')
    equal(#mac.items, 5); equal(mac.items[4].separator, true)
    equal(mac.items[5].title, '今すぐ Export Actions フォルダーを表示')
    equal(mac.enabled.bindingKey, 'fprEditEnabled')
    local win = loadProvider(true)
    local winProps = properties(); win.startDialog(winProps)
    equal(findBound(win.sectionsForBottomOfDialog(factory, winProps), 'fprOpenActionsRequest').items[2].title, 'エクスプローラー で表示')
    equal(findBound(win.sectionsForTopOfDialog(factory, winProps), 'fprPreview').selectable, false)
    win.endDialog(winProps)
end)
test('application path and fixed chooser appear on the separate conditional row only', function()
    local props = start { fprPostProcessingApplication = '/Applications/Editor.app' }
    local row = appRow(props)
    local button = appButton(props)
    local display = findBound(row, 'fprApplicationPath')
    equal(row.kind, 'row'); equal(row.fill_horizontal, 1)
    assert(row.height >= 28, 'Use a native button row with adequate minimum vertical space')
    assert(row.margin_bottom > 0, 'Keep bottom breathing room for native controls')
    equal(#row, 3)
    for _, child in ipairs(row) do
        equal(child.visible.bindingKey, 'fprPostProcessingApplicationEnabled')
        equal(child.place_vertical, 0.5)
    end
    equal(row[1].title, 'ファイルパス :'); equal(button.kind, 'push_button'); equal(button.title, '選択…')
    equal(button.height, nil); equal(button.width, 88); equal(button.fill_horizontal, nil)
    equal(display.kind, 'static_text'); equal(display.truncation, 'middle'); equal(display.selectable, true)
    equal(display.tooltip.bindingKey, 'fprApplicationTooltip')
    equal(display.width_in_chars, 12); equal(display.fill_horizontal, 1)
    equal(display.enabled, nil); equal(props.fprApplicationPath, '/Applications/Editor.app')
    equal(props.fprApplicationTooltip, '/Applications/Editor.app')
    local opens = 0
    handlePanel(function() opens = opens + 1; return nil end)
    for _, mode in ipairs { 'none', 'reveal', 'open_application', 'reveal', 'none' } do
        props.fprPostProcessing = mode
        equal(props.fprPostProcessingApplicationEnabled, mode == 'open_application')
        equal(props.fprPostProcessingApplication, '/Applications/Editor.app')
        if mode ~= 'open_application' then button.action() end
    end
    equal(opens, 0)
    props.fprPostProcessing = 'open_application'
    handlePanel(function(options)
        assert(inTask)
        equal(options.allowsMultipleSelection, false)
        equal(options.canChooseFiles, true); equal(options.canChooseDirectories, false)
        equal(options.initialDirectory, '/Applications')
        equal(options.title, 'アプリケーションを選択...')
        equal(#options.fileTypes, 2); equal(options.fileTypes[1], 'app'); equal(options.fileTypes[2], 'command')
        return nil
    end)
    button.action(); equal(props.fprPostProcessingApplication, '/Applications/Editor.app')
    local errors = {}
    namespaces.LrDialogs.message = function(title, text) errors[#errors+1] = { title, text } end
    namespaces.LrDialogs.runOpenPanel = function() return { '/missing.app' } end
    button.action(); equal(props.fprPostProcessingApplication, '/Applications/Editor.app')
    equal(#errors, 1); equal(errors[1][1], 'ファイルを選択できません')
    equal(props.fprApplicationPath, '/Applications/Editor.app'); equal(props.LR_cantExportBecause, nil)
    handlePanel(function() return { '/Applications/New Editor.app' } end)
    button.action(); equal(props.fprPostProcessingApplication, '/Applications/New Editor.app')
    equal(props.fprApplicationPath, '/Applications/New Editor.app')
    equal(props.fprApplicationTooltip, '/Applications/New Editor.app')
    equal(appButton(props).title, '選択…')
    namespaces.LrDialogs.runOpenPanel = nil
    provider.endDialog(props); equal(props.fprPostProcessingApplicationEnabled, false)
end)
test('macOS chooser accepts a command script but Windows keeps the exe filter and full path tooltip', function()
    local p = start { fprPostProcessing = 'open_application' }
    local script = '/Scripts/日本語.command'
    local exe = 'C:/Program Files/日本語/Editor.exe'
    local exists = namespaces.LrFileUtils.exists
    namespaces.LrFileUtils.exists = function(path)
        if path == script or path == exe then return 'file' end
        return exists(path)
    end
    equal(p.fprApplicationPath, '未選択'); assert(p.LR_cantExportBecause)
    handlePanel(function(options)
        equal(#options.fileTypes, 2); equal(options.fileTypes[1], 'app'); equal(options.fileTypes[2], 'command')
        return { script }
    end)
    appButton(p).action()
    equal(p.fprPostProcessingApplication, script); equal(p.fprApplicationPath, script); equal(p.LR_cantExportBecause, nil)
    provider.endDialog(p)
    local win = loadProvider(true)
    local wp = properties { fprPostProcessing = 'open_application' }
    win.startDialog(wp)
    local winRow = appRow(wp, win)
    equal(winRow.kind, 'row'); assert(winRow.height >= 28); assert(winRow.margin_bottom > 0)
    local winPath = findBound(winRow, 'fprApplicationPath')
    equal(winPath.selectable, false); equal(winPath.fill_horizontal, 1); equal(winPath.width_in_chars, 12)
    for _, child in ipairs(winRow) do equal(child.visible.bindingKey, 'fprPostProcessingApplicationEnabled') end
    handlePanel(function(options)
        equal(#options.fileTypes, 1); equal(options.fileTypes[1], 'exe'); return { exe }
    end)
    appButton(wp, win).action()
    equal(wp.fprPostProcessingApplication, exe); equal(wp.fprApplicationPath, exe)
    equal(wp.fprApplicationTooltip, exe); equal(wp.LR_cantExportBecause, nil)
    equal(appButton(wp, win).title, '選択…')
    win.endDialog(wp); namespaces.LrFileUtils.exists = exists; namespaces.LrDialogs.runOpenPanel = nil
end)
test('invalid old paths remain visible for diagnosis without being reset or passed to native text unsafely', function()
    for _, path in ipairs { '/missing.app', 'relative.exe' } do
        local props = start { fprPostProcessing = 'open_application', fprPostProcessingApplication = path }
        equal(props.fprApplicationPath, path); equal(props.fprApplicationTooltip, path)
        equal(props.fprPostProcessingApplication, path); assert(props.LR_cantExportBecause)
        props.fprPostProcessing = 'none'; equal(props.LR_cantExportBecause, nil)
        equal(props.fprPostProcessingApplication, path)
    end
    for _, path in ipairs { false, '/bad\npath.app', '/bad\0path.app' } do
        local props = start { fprPostProcessing = 'open_application', fprPostProcessingApplication = path }
        equal(props.fprApplicationPath, '不正なファイルパス'); assert(props.LR_cantExportBecause)
        equal(props.fprPostProcessingApplication, path)
    end
end)
test('legacy ordinary file path remains a valid saved choice even when the picker filters it', function()
    local legacy = '/custom-tools/finish.sh'
    local exists = namespaces.LrFileUtils.exists
    namespaces.LrFileUtils.exists = function(path) if path == legacy then return 'file' end; return exists(path) end
    local props = start { fprPostProcessing = 'open_application', fprPostProcessingApplication = legacy }
    equal(props.fprApplicationPath, legacy); equal(props.fprApplicationTooltip, legacy); equal(props.LR_cantExportBecause, nil)
    handlePanel(function() return nil end)
    appButton(props).action(); equal(props.fprPostProcessingApplication, legacy)
    props.fprPostProcessing = 'reveal'; props.fprPostProcessing = 'open_application'
    equal(props.fprApplicationPath, legacy); equal(props.LR_cantExportBecause, nil)
    namespaces.LrFileUtils.exists = exists
end)
test('inaccessible saved parent does not prevent choosing a different file', function()
    local legacy = '/old/Editor.app'
    local exists = namespaces.LrFileUtils.exists
    namespaces.LrFileUtils.exists = function(path)
        if path == '/old' then error('Parent is inaccessible') end
        if path == legacy then return 'directory' end
        return exists(path)
    end
    local props = start { fprPostProcessing = 'open_application', fprPostProcessingApplication = legacy }
    handlePanel(function(options) equal(options.initialDirectory, nil); return { '/Applications/Editor.app' } end)
    appButton(props).action(); equal(props.fprPostProcessingApplication, '/Applications/Editor.app')
    equal(props.fprApplicationPath, '/Applications/Editor.app'); equal(props.LR_cantExportBecause, nil)
    namespaces.LrFileUtils.exists = exists
end)
test('old manually entered app path remains supported and a same-named different file is distinguishable', function()
    local first, second = '/A/Editor.app', '/B/Editor.app'
    local exists = namespaces.LrFileUtils.exists
    namespaces.LrFileUtils.exists = function(path)
        if path == first or path == second then return 'directory' end
        return exists(path)
    end
    local props = start { fprPostProcessing = 'open_application', fprPostProcessingApplication = first }
    equal(props.fprApplicationPath, first); equal(props.LR_cantExportBecause, nil)
    handlePanel(function(options) equal(options.initialDirectory, nil); return { second } end)
    appButton(props).action(); equal(props.fprApplicationPath, second); equal(props.fprApplicationTooltip, second)
    equal(props.fprPostProcessingApplication, second); equal(props.LR_cantExportBecause, nil)
    namespaces.LrFileUtils.exists = exists
end)
local function folderFixture(callback)
    local exists, standard, command = namespaces.LrFileUtils.exists, namespaces.LrPathUtils.getStandardFilePath, namespaces.LrShell.openPathsViaCommandLine
    local home = '/fixture/user'
    local root = home .. '/Library/Application Support/Adobe/Lightroom'; local folder = root .. '/Export Actions'
    local invocations = {}
    namespaces.LrFileUtils.exists = function(path)
        if path == root or path == folder then return 'directory' end
        return exists(path)
    end
    namespaces.LrPathUtils.getStandardFilePath = function(which) equal(which, 'home'); return home end
    namespaces.LrShell.openPathsViaCommandLine = function(paths, executable)
        assert(inTask, 'Open folder in a cooperative context')
        equal(executable, '/usr/bin/open'); equal(#paths, 1); equal(paths[1], folder)
        invocations[#invocations + 1] = paths[1]
        if callback then return callback() end
        return 0
    end
    return invocations, function()
        namespaces.LrFileUtils.exists, namespaces.LrPathUtils.getStandardFilePath, namespaces.LrShell.openPathsViaCommandLine = exists, standard, command
    end
end
test('immediate folder menu never changes any saved choice or app path and can be repeated', function()
    local calls, restore = folderFixture()
    local props = start { fprPostProcessingApplication = '/Applications/Editor.app' }
    local menu = findControl(props, 'fprOpenActionsRequest')
    local folderAction = menu.items[5].value
    equal(#calls, 0)
    for _, mode in ipairs { 'none', 'reveal', 'open_application' } do
        chooseMode(props, mode)
        equal(props.fprPostProcessing, mode)
        for _ = 1, 2 do
            chooseMode(props, folderAction)
            equal(displayMode(props), mode); equal(props.fprPostProcessing, mode)
            equal(props.fprPostProcessingApplication, '/Applications/Editor.app'); equal(props.LR_cantExportBecause, nil)
            equal(props.fprPostProcessingApplicationEnabled, mode == 'open_application')
        end
    end
    equal(#calls, 6); provider.endDialog(props); equal(props.fprOpenActionsRequest, nil); restore()
end)
test('folder action failure reports error and recovers to the previous choice', function()
    local calls, restore = folderFixture(function() return 1 end)
    local props = start { fprPostProcessing = 'reveal' }
    local errors = {}
    namespaces.LrDialogs.message = function(title, message, severity) errors[#errors + 1] = { title, message, severity } end
    chooseMode(props, findControl(props, 'fprOpenActionsRequest').items[5].value)
    equal(#calls, 1); equal(#errors, 1); equal(errors[1][1], 'Export Actionsフォルダーを開けません')
    assert(errors[1][2]:find('SDK戻り値：1', 1, true)); equal(errors[1][3], 'critical')
    equal(displayMode(props), 'reveal'); equal(props.fprPostProcessing, 'reveal')
    equal(props.LR_cantExportBecause, nil); equal(props.fprEditEnabled, true)
    chooseMode(props, 'none'); equal(props.fprPostProcessing, 'none'); restore()
end)
test('queued folder action is not repeated or opened after dialog cancellation', function()
    local calls, restore = folderFixture()
    local props = start { fprPostProcessing = 'reveal' }
    local folderAction = findControl(props, 'fprOpenActionsRequest').items[5].value
    queuedTasks = {}
    chooseMode(props, folderAction); equal(#queuedTasks, 1)
    equal(props.fprPostProcessing, 'reveal'); equal(displayMode(props), 'reveal')
    equal(props.fprEditEnabled, false)
    chooseMode(props, folderAction); equal(#queuedTasks, 1)
    provider.endDialog(props); queuedTasks[1](); queuedTasks = nil
    equal(#calls, 0); equal(props.fprPostProcessing, 'reveal'); restore()
end)
test('two rapid delayed selections preserve the previous normal action before opening the folder', function()
    local calls, restore = folderFixture()
    local props, _, drain = start({ fprPostProcessing = 'none' },
        { defer = function(key) return key == 'fprOpenActionsRequest' or key == 'fprPostProcessing' end })
    local menu = findControl(props, 'fprOpenActionsRequest')
    chooseMode(props, 'reveal'); equal(props.fprPostProcessing, 'reveal'); chooseMode(props, menu.items[5].value)
    drain(); drain(); drain()
    equal(props.fprPostProcessing, 'reveal'); equal(displayMode(props), 'reveal')
    equal(menu.value.operation(nil, props, true), 'reveal')
    equal(#calls, 1)
    chooseMode(props, 'none'); chooseMode(props, menu.items[5].value); drain(); drain(); drain()
    equal(props.fprPostProcessing, 'none'); equal(displayMode(props), 'none')
    equal(#calls, 2); restore()
end)
test('only an explicit view request opens the folder, not transient model writes', function()
    local calls, restore = folderFixture()
    local props = start { fprPostProcessing = 'reveal' }
    props.fprOpenActionsRequest = 123
    props.fprOpenActionsRequest = 'not-an-action'
    props.fprOpenActionsRequest = 1 -- Must not consume or suppress a future real request.
    equal(#calls, 0); equal(displayMode(props), 'reveal')
    chooseMode(props, findControl(props, 'fprOpenActionsRequest').items[5].value)
    equal(#calls, 1); equal(displayMode(props), 'reveal')
    restore()
end)
test('late choice notifications preserve a newly loaded preset', function()
    local calls, restore = folderFixture()
    local props, _, drain = start({ fprPostProcessing = 'none', fprPostProcessingApplication = '/Applications/Editor.app' },
        { defer = function(key) return key == 'fprOpenActionsRequest' or key == 'fprPostProcessing' end })
    local folderAction = findControl(props, 'fprOpenActionsRequest').items[5].value
    chooseMode(props, folderAction)
    props.fprPostProcessing = 'open_application'; drain(); drain()
    equal(displayMode(props), 'open_application'); equal(props.fprPostProcessing, 'open_application'); equal(#calls, 1)
    chooseMode(props, folderAction); drain(); drain()
    equal(displayMode(props), 'open_application'); equal(#calls, 2)
    restore()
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
test('exclusion modal blocks export and commits only the final OK', function()
    local props = start { fprTemplate = '{Original}', fprExcludedStrings = 'unused' }
    local button = findTitle(provider.sectionsForTopOfDialog(factory, props), '編集…')
    handleModal(function(spec)
        local p = spec.contents.bind_to_object
        equal(props.fprEditEnabled, false); assert(props.LR_cantExportBecause)
        assert(not pcall(provider.updateExportSettings, props))
        p.input = 'DSCF'
        equal(p.canOk, false); equal(p.canAdd, true)
        findBound(spec.contents, 'addTitle').action()
        equal(p.canOk, true); equal(#p.items, 2); equal(props.fprExcludedStrings, 'unused')
        equal(props.fprPreview, 'DSCF1234.jpg')
        return 'ok'
    end)
    button.action(); equal(props.fprEditEnabled, true); equal(props.fprExcludedStrings, 'unused\nDSCF')
    equal(props.fprPreview, '1234.jpg'); equal(props.LR_cantExportBecause, nil)
end)
test('queued exclusion edit does not open with older rules after a preset changes', function()
    local props, _, drain = start({ fprTemplate = '{Original}', fprExcludedStrings = 'unused' }, {
        defer = function(key) return key == 'fprExcludedStrings' end,
    })
    local opens = 0
    handleModal(function(spec)
        opens = opens + 1
        local p = spec.contents.bind_to_object
        p.input = 'DSCF'; findBound(spec.contents, 'addTitle').action()
        return 'ok'
    end)
    queuedTasks = {}
    local button = findTitle(provider.sectionsForTopOfDialog(factory, props), '編集…')
    button.action(); equal(#queuedTasks, 1); equal(props.fprEditEnabled, false)
    local newer = '1234\r\n_NIK'
    props.fprExcludedStrings = newer -- The SDK observer has not run yet.
    queuedTasks[1](); drain()
    equal(props.fprExcludedStrings, newer); equal(opens, 0)
    equal(props.fprPreview, 'DSCF.jpg'); equal(props.fprExclusionsSummary, '2件')
    equal(props.fprEditEnabled, true); equal(props.LR_cantExportBecause, nil)
    queuedTasks = nil
end)
test('late exclusion OK preserves newer preset and permits a fresh edit', function()
    local props, _, drain = start({ fprTemplate = '{Original}', fprExcludedStrings = 'unused' }, {
        defer = function(key) return key == 'fprExcludedStrings' end,
    })
    local newer = '1234\r\n_NIK'
    handleModal(function(spec)
        local p = spec.contents.bind_to_object
        p.input = 'DSCF'; findBound(spec.contents, 'addTitle').action()
        props.fprExcludedStrings = newer -- The SDK observer has not run yet.
        return 'ok'
    end)
    local button = findTitle(provider.sectionsForTopOfDialog(factory, props), '編集…')
    button.action(); drain()
    equal(props.fprExcludedStrings, newer); equal(props.fprPreview, 'DSCF.jpg')
    equal(props.fprEditEnabled, true); equal(props.LR_cantExportBecause, nil)
    handleModal(function(spec)
        local p = spec.contents.bind_to_object
        equal(#p.items, 2); equal(p.items[1].title, '1234'); equal(p.items[2].title, '_NIK')
        p.input = 'DS'; findBound(spec.contents, 'addTitle').action()
        return 'ok'
    end)
    button.action(); drain()
    equal(props.fprExcludedStrings, '1234\n_NIK\nDS')
    equal(props.fprPreview, 'CF.jpg'); equal(props.fprExclusionsSummary, '3件')
    equal(props.fprEditEnabled, true); equal(props.LR_cantExportBecause, nil)
end)
test('closing, cancelling or forced OK while editing keeps the old exclusions', function()
    for _, result in ipairs { 'cancel', 'ok' } do
        local props = start { fprTemplate = '{Original}', fprExcludedStrings = 'unused' }
        handleModal(function(spec)
            local p = spec.contents.bind_to_object
            p.input = 'DSCF'; equal(p.canOk, false)
            return result
        end)
        findTitle(provider.sectionsForTopOfDialog(factory, props), '編集…').action()
        equal(props.fprExcludedStrings, 'unused')
        equal(props.fprPreview, 'DSCF1234.jpg'); equal(props.LR_cantExportBecause, nil)
    end
end)
test('does not commit a modal after the parent dialog was closed', function()
    local props = start { fprExcludedStrings = 'unused' }
    handleModal(function(spec)
        local p = spec.contents.bind_to_object
        p.input = 'DSCF'; findBound(spec.contents, 'addTitle').action()
        provider.endDialog(props, 'cancel')
        return 'ok'
    end)
    findTitle(provider.sectionsForTopOfDialog(factory, props), '編集…').action()
    equal(props.fprExcludedStrings, 'unused'); equal(props.LR_cantExportBecause, nil)
end)
test('reports catalog addition only when requested', function()
    local props = start()
    equal(props.fprCatalogWarning, '')
    props.LR_reimportExportedPhoto = true; assert(props.fprCatalogWarning ~= '')
    props.LR_reimportExportedPhoto = false; equal(props.fprCatalogWarning, '')
    props.LR_reimport_stackWithOriginal = true; assert(props.fprCatalogWarning ~= '')
end)
test('long sample names remain available in the complete preview tooltip', function()
    local props = start { fprTemplate = string.rep('abc_', 40) .. '{Original}' }
    local control = findControl(props, 'fprPreview')
    equal(control.tooltip.bindingKey, 'fprPreviewTooltip')
    assert(props.fprPreviewTooltip:find(props.fprPreview, 1, true))
    assert(#props.fprPreview > 100)
end)
test('refresh recovers from a transient SDK path validation exception', function()
    local props = start()
    local exists = namespaces.LrFileUtils.exists
    namespaces.LrFileUtils.exists = function() error('fixture app check failed') end
    props.fprPostProcessing = 'open_application'
    props.fprPostProcessingApplication = '/Applications/Editor.app'
    assert(props.LR_cantExportBecause:find('fixture app check failed', 1, true))
    assert(props.fprPreviewTooltip:find('fixture app check failed', 1, true))
    namespaces.LrFileUtils.exists = exists
    props.fprPostProcessing = 'none'
    equal(props.LR_cantExportBecause, nil)
    props.fprTemplate = '{FilmSim}'; equal(props.fprPreview, 'PROVIA.jpg')
end)
test('a long Japanese application name remains identifiable without widening the UI', function()
    local path = '/Applications/' .. string.rep('日本語', 20) .. '.app'
    local exists = namespaces.LrFileUtils.exists
    namespaces.LrFileUtils.exists = function(p) return p == path and 'directory' or exists(p) end
    local props = start { fprPostProcessing = 'open_application', fprPostProcessingApplication = path }
    equal(props.LR_cantExportBecause, nil)
    equal(props.fprApplicationPath, path)
    equal(props.fprApplicationTooltip, path)
    local display = findControl(props, 'fprApplicationPath')
    equal(display.truncation, 'middle'); equal(display.width_in_chars, 12)
    equal(display.fill_horizontal, 1)
    local button = appButton(props)
    equal(button.title, '選択…'); equal(button.width, 88); equal(button.height, nil)
    namespaces.LrFileUtils.exists = exists
end)
test('app OK runs in a cooperative task, not a yieldable pcall from the native callback', function()
    local props = start { fprPostProcessing = 'open_application' }
    local button = appButton(props)
    queuedTasks = {}
    local originalPcall = namespaces.LrTasks.pcall
    -- Model an SDK pcall that throws at the modal return boundary if invoked
    -- directly from the native push-button callback. The former synchronous
    -- implementation would leak its busy guard in this situation.
    namespaces.LrTasks.pcall = function(fn, ...)
        if not inTask and select('#', ...) == 1 then error('SDK native modal pcall failure') end
        return pcall(fn, ...)
    end
    local opens = 0
    handlePanel(function()
        assert(inTask)
        opens = opens + 1
        return { '/Applications/Editor.app' }
    end)
    local scheduled, fault = pcall(button.action)
    if not scheduled then
        -- Demonstrate the original candidate's exact externally visible
        -- failure with this fault injection before failing the regression.
        equal(props.fprEditEnabled, false)
        equal(props.LR_cantExportBecause, '設定の編集を完了してください。')
        props.fprPostProcessing = 'none'
        equal(props.LR_cantExportBecause, '設定の編集を完了してください。')
        error('Native modal callback leaked its busy guard across mode change: ' .. tostring(fault))
    end
    equal(opens, 0); equal(#queuedTasks, 1)
    equal(props.fprEditEnabled, false); assert(props.LR_cantExportBecause)
    button.action(); equal(#queuedTasks, 1)
    queuedTasks[1]()
    equal(opens, 1); equal(props.fprPostProcessingApplication, '/Applications/Editor.app')
    equal(props.fprEditEnabled, true); equal(props.LR_cantExportBecause, nil)
    props.fprPostProcessing = 'none'; equal(props.LR_cantExportBecause, nil)
    props.fprPostProcessing = 'open_application'; button.action(); equal(#queuedTasks, 2)
    queuedTasks[2](); equal(opens, 2); equal(props.fprEditEnabled, true); equal(props.LR_cantExportBecause, nil)
    namespaces.LrTasks.pcall = originalPcall
    queuedTasks = nil
end)
test('native chooser exception, Cancel and malformed selection all release the guard', function()
    local props = start { fprPostProcessing = 'open_application', fprPostProcessingApplication = '/Applications/Editor.app' }
    local failures = {}
    namespaces.LrDialogs.message = function(_, text) failures[#failures+1] = text end
    local button = appButton(props)
    namespaces.LrDialogs.runOpenPanel = function() error('SDK failed on native chooser return') end
    button.action(); equal(#failures, 1); assert(failures[1]:find('SDK failed', 1, true))
    equal(props.fprPostProcessingApplication, '/Applications/Editor.app')
    equal(props.fprEditEnabled, true); equal(props.LR_cantExportBecause, nil)
    for _, result in ipairs { false, {}, { '/Applications/Editor.app', '/Applications/New Editor.app' } } do
        namespaces.LrDialogs.runOpenPanel = function() return result end
        button.action(); equal(props.fprEditEnabled, true); equal(props.LR_cantExportBecause, nil)
        equal(props.fprPostProcessingApplication, '/Applications/Editor.app')
    end
    equal(#failures, 4)
    namespaces.LrDialogs.runOpenPanel = function() return nil end
    button.action(); equal(props.fprEditEnabled, true); equal(props.LR_cantExportBecause, nil)
    equal(#failures, 4)
end)
test('scheduling or context registration failure clears the modal guard', function()
    local props = start { fprPostProcessing = 'open_application', fprPostProcessingApplication = '/Applications/Editor.app' }
    local messages = {}
    namespaces.LrDialogs.message = function(_, m) messages[#messages+1] = m end
    local button = appButton(props)
    namespaces.LrFunctionContext.postAsyncTaskWithContext = function() error('SDK cannot schedule') end
    button.action(); equal(props.fprEditEnabled, true); equal(props.LR_cantExportBecause, nil)
    namespaces.LrFunctionContext.postAsyncTaskWithContext = function(_, callback)
        callback({ addCleanupHandler = function() error('SDK cleanup registration failed') end })
    end
    button.action(); equal(props.fprEditEnabled, true); equal(props.LR_cantExportBecause, nil)
    equal(#messages, 2)
    namespaces.LrFunctionContext.postAsyncTaskWithContext = cooperativeTask
end)
test('a parent property write that throws after notification is rolled back', function()
    local previous, nextValue = '/Applications/Editor.app', '/Applications/New Editor.app'
    local props = start({ fprPostProcessing = 'open_application', fprPostProcessingApplication = previous }, {
        afterWrite = function(key, value)
            if key == 'fprPostProcessingApplication' and value == nextValue then error('SDK property update failed after write') end
        end,
    })
    namespaces.LrDialogs.runOpenPanel = function() return { nextValue } end
    local messages = {}
    namespaces.LrDialogs.message = function(_, m) messages[#messages+1] = m end
    appButton(props).action()
    equal(props.fprPostProcessingApplication, previous); equal(#messages, 1)
    equal(props.fprEditEnabled, true); equal(props.LR_cantExportBecause, nil)
    props.fprPostProcessing = 'none'; equal(props.LR_cantExportBecause, nil)
end)
test('a parent property write that throws before the write does not retain busy', function()
    local props = start({ fprPostProcessing = 'open_application', fprPostProcessingApplication = '/Applications/Editor.app' }, {
        beforeWrite = function(key, value)
            if key == 'fprPostProcessingApplication' and value == '/Applications/New Editor.app' then error('SDK property write refused') end
        end,
    })
    namespaces.LrDialogs.runOpenPanel = function() return { '/Applications/New Editor.app' } end
    local messages = {}
    namespaces.LrDialogs.message = function(_, m) messages[#messages+1] = m end
    appButton(props).action()
    equal(props.fprPostProcessingApplication, '/Applications/Editor.app'); equal(#messages, 1)
    equal(props.fprEditEnabled, true); equal(props.LR_cantExportBecause, nil)
end)
test('delayed parent notifications and stale service observers do not poison another editor', function()
    local props, _, drain = start({ fprPostProcessing = 'open_application', fprPostProcessingApplication = '/Applications/Editor.app' }, {
        defer = function(key) return key == 'fprPostProcessingApplication' or key == 'fprTokenToAdd' end,
    })
    handlePanel(function() return { '/Applications/New Editor.app' } end)
    appButton(props).action()
    equal(props.fprPostProcessingApplication, '/Applications/New Editor.app')
    equal(props.fprEditEnabled, true); equal(props.LR_cantExportBecause, nil)
    drain(); equal(props.fprEditEnabled, true); equal(props.LR_cantExportBecause, nil)
    props.fprTokenToAdd = '{Date}' -- Notification queued for old owner.
    provider.endDialog(props, 'changedServiceProvider')
    provider.startDialog(props)
    local oldTemplate = props.fprTemplate
    drain(); equal(props.fprTemplate, oldTemplate); equal(props.LR_cantExportBecause, nil)
end)
test('closing parent before a queued task starts discards it, including after reopening', function()
    local props = start { fprPostProcessing = 'open_application', fprPostProcessingApplication = '/Applications/Editor.app' }
    queuedTasks = {}
    handlePanel(function() error('Stale task opened a native chooser') end)
    appButton(props).action(); equal(#queuedTasks, 1)
    provider.endDialog(props, 'cancel'); provider.startDialog(props)
    queuedTasks[1]()
    equal(props.fprPostProcessingApplication, '/Applications/Editor.app')
    equal(props.fprEditEnabled, true); equal(props.LR_cantExportBecause, nil)
    queuedTasks = nil
end)
test('a queued chooser cannot open after another mode or preset path is selected', function()
    local props = start { fprPostProcessing = 'open_application', fprPostProcessingApplication = '/Applications/Editor.app' }
    queuedTasks = {}
    local opens = 0
    handlePanel(function() opens = opens + 1; return { '/Applications/Editor.app' } end)
    appButton(props).action(); equal(#queuedTasks, 1)
    props.fprPostProcessing = 'reveal'; queuedTasks[1]()
    equal(opens, 0); equal(props.fprPostProcessingApplication, '/Applications/Editor.app')
    props.fprPostProcessing = 'open_application'; appButton(props).action(); equal(#queuedTasks, 2)
    props.fprPostProcessingApplication = '/Applications/New Editor.app'
    queuedTasks[2]()
    equal(opens, 0); equal(props.fprApplicationPath, '/Applications/New Editor.app')
    equal(props.fprPostProcessingApplication, '/Applications/New Editor.app')
    equal(props.fprEditEnabled, true); equal(props.LR_cantExportBecause, nil)
    queuedTasks = nil
end)
test('a late picker result must not overwrite a newer preset or switched mode', function()
    local props = start { fprPostProcessing = 'open_application', fprPostProcessingApplication = '/Applications/Editor.app' }
    handlePanel(function()
        props.fprPostProcessingApplication = '/Applications/New Editor.app'
        return { '/Applications/Editor.app' }
    end)
    appButton(props).action()
    equal(props.fprPostProcessingApplication, '/Applications/New Editor.app'); equal(props.fprApplicationPath, '/Applications/New Editor.app')
    handlePanel(function()
        props.fprPostProcessing = 'none'
        return { '/Applications/Editor.app' }
    end)
    appButton(props).action()
    equal(props.fprPostProcessingApplication, '/Applications/New Editor.app')
    equal(props.fprEditEnabled, true); equal(props.fprPostProcessingApplicationEnabled, false)
    equal(props.LR_cantExportBecause, nil)
end)
test('an unrecoverable property rollback blocks export but allows a new successful edit', function()
    local previous, nextValue = '/Applications/Editor.app', '/Applications/New Editor.app'
    local failed = false
    local props = start({ fprPostProcessing = 'open_application', fprPostProcessingApplication = previous }, {
        beforeWrite = function(key, value)
            if failed and key == 'fprPostProcessingApplication' and value == previous then error('Rollback refused') end
        end,
        afterWrite = function(key, value)
            if not failed and key == 'fprPostProcessingApplication' and value == nextValue then failed = true; error('Write failed') end
        end,
    })
    namespaces.LrDialogs.runOpenPanel = function() return { nextValue } end
    local messages = {}
    namespaces.LrDialogs.message = function(_, m) messages[#messages+1] = m end
    local button = appButton(props)
    button.action()
    equal(props.fprEditEnabled, true); assert(props.LR_cantExportBecause:find('元に戻せません', 1, true))
    equal(props.fprPostProcessingApplication, nextValue); equal(#messages, 1)
    -- Reconfirm the actual stored value in a fresh editor.
    button.action(); equal(props.fprEditEnabled, true); equal(props.LR_cantExportBecause, nil)
end)
print(string.format('%d SDK-boundary UI tests passed; Lightroom manual verification remains required.', count))
