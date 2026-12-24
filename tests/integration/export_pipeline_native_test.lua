-- Real file reads/writes through a test SDK adapter, not Lightroom rendering.
package.path = './?.lua;' .. package.path
local pipe = assert(io.popen('pwd')); local root = pipe:read('*l'); assert(pipe:close())
local pluginPath = arg[1] or root .. '/src/FujiPhotoRenamer.lrplugin'
local sdk = require('tests.support.lightroom_native').install(pluginPath)
sdk.LrTasks.execute = function() error('Unexpected external process') end
local work = os.tmpname(); assert(os.remove(work)); assert(sdk.LrFileUtils.createAllDirectories(work))
local function read(path) local f = assert(io.open(path, 'rb')); local data = f:read('*a'); f:close(); return data end
local function write(path, data) local f = assert(io.open(path, 'wb')); assert(f:write(data)); assert(f:close()) end
local jpeg = read(root .. '/fixtures/metadata/phase2-sample.jpg')
local jumbfFixture = assert(loadfile('tests/support/jumbf_fixture.lua'))()
local xmp = read(root .. '/fixtures/metadata/phase2-lightroom-look.xmp')
write(work .. '/sample.jpg', jpeg); write(work .. '/sample.xmp', xmp)
assert(sdk.LrFileUtils.createAllDirectories(work .. '/output'))
local context = { fileUtils = sdk.LrFileUtils, pathUtils = sdk.LrPathUtils, tasks = sdk.LrTasks,
    pluginPath = pluginPath, platform = 'macos' }
local function loadModule(name, deps) return assert(loadfile(context.pluginPath .. '/' .. name))(deps) end
local copied = {}
local originalDelete = sdk.LrFileUtils.delete
sdk.LrFileUtils.delete = function(path)
    if path == work .. '/render.jpg' then return os.remove(path) end
    return originalDelete(path)
end
sdk.LrFileUtils.move = function(source, destination)
    if sdk.LrFileUtils.exists(destination) then return false, 'Destination exists' end
    -- Test-only transfer under a private temp directory; race behavior is covered by the SDK boundary double.
    assert(destination:sub(1, #work + 1) == work .. '/')
    write(destination, read(source)); assert(os.remove(source)); copied[#copied + 1] = destination; return true
end
local messages = {}
local revealed = {}
sdk.LrShell.revealInShell = function(path)
    assert(sdk.LrFileUtils.exists(path) == 'file'); revealed[#revealed + 1] = path
end
sdk.LrDialogs = { message = function(title, message) messages[#messages + 1] = { title, message } end }
sdk.LrView = { bind = function(key) return key end }
local selectedPhoto
sdk.LrApplication = { activeCatalog = function() return { getTargetPhoto = function() return selectedPhoto end } end }
sdk.LrTasks.startAsyncTask = function(callback) callback() end
_G.import = function(name) return assert(sdk[name], name) end
local providerChunk = assert(loadfile(context.pluginPath .. '/ExportServiceProvider.lua'))
setfenv(providerChunk, setmetatable({ loadfile = function(path)
    if path:match('/ExifToolLoader%.lua$') or path:match('/dkjson%.lua$') then
        error('Unexpected external dependency: ' .. path)
    end
    return loadfile(path)
end }, { __index = _G }))
local provider = providerChunk()
local count = 0
local originalPath = work .. '/sample.jpg'
local function test(name, callback) callback(); count = count + 1; print('PASS ' .. name) end
local function export(template, directPath, removeC2pa, renderedData, excludedStrings, postProcessing, catalogPhoto)
    local settings = { fprExifToolPath = work .. '/obsolete-tool', fprTemplate = template, fprRemoveC2pa = removeC2pa or false,
        fprExcludedStrings = excludedStrings or '', fprPostProcessing = postProcessing or 'none',
        LR_export_destinationType = 'specificFolder', LR_export_destinationPathPrefix = work .. '/output' }
    if catalogPhoto then
        settings.fprUseCatalogMetadata = true
        settings.fprExifToolPath = work .. '/absent-tool'
    end
    local renderedPath = directPath or work .. '/render.jpg'
    assert(not sdk.LrFileUtils.exists(renderedPath), 'Refusing to overwrite an existing test file')
    write(renderedPath, renderedData or jpeg)
    provider.updateExportSettings(settings)
    local failures, emitted = {}, false
    local progress = { isCanceled = function() return false end, cancel = function() error('Unexpected cancel') end }
    provider.processRenderedPhotos({}, {
        propertyTable = settings, exportSession = { countRenditions = function() return 1 end },
        configureProgress = function(_, args) assert(args.title == '1個のファイルを書き出し中'); return progress end,
        renditions = function() return function()
            if emitted then return end; emitted = true
            return 1, { type = function() return 'LrExportRendition' end, destinationPath = renderedPath, photo = catalogPhoto or { getRawMetadata = function(_, key) assert(key == 'path'); return originalPath end },
                waitForRender = function() return true, renderedPath end,
                uploadFailed = function(_, message) failures[#failures + 1] = message end }
        end end,
    })
    assert(#failures == 0, table.concat(failures, '\n'))
end
local function preview(props, photo)
    provider.startDialog(props)
    selectedPhoto = photo
    local factory = {}
    for _, name in ipairs { 'static_text', 'edit_field', 'push_button', 'row', 'popup_menu', 'checkbox' } do
        factory[name] = function(_, specification) return specification end
    end
    local invoked = false
    for _, control in ipairs(provider.sectionsForTopOfDialog(factory, props)[1]) do
        if control.title == '選択中の写真でプレビューを更新' then control.action(); invoked = true end
    end
    assert(invoked and props.fprPreviewSource:find('sample', 1, true), props.fprPreviewStatus)
    provider.endDialog(props); selectedPhoto = nil
    return props.fprPreview
end
test('previews and saves without loading the tool or dkjson', function()
    local photo = {
        getRawMetadata = function(_, key)
            if key == 'path' then return originalPath end
            assert(key == 'dateTimeOriginalISO8601'); return '2026-12-24T00:02:03+09:00'
        end,
        getFormattedMetadata = function(_, key) assert(key == 'cameraModel'); return 'X-T6' end,
    }
    local template = '{DateTime}_{Camera}_{Original}'
    local props = assert(loadfile('tests/support/observable_properties.lua'))() {
        fprTemplate = template, fprUseCatalogMetadata = true, fprExifToolPath = work .. '/absent-tool',
    }
    local name = preview(props, photo)
    assert(name == '20261224_000203_X-T6_sample.jpg')
    export(template, nil, false, nil, nil, nil, photo)
    assert(copied[#copied] == work .. '/output/' .. name and read(copied[#copied]) == jpeg)
    export('plain_{Original}')
    assert(copied[#copied] == work .. '/output/plain_sample.jpg')
end)
test('loads the registered entry and previews selected metadata through Lua', function()
    local props = assert(loadfile('tests/support/observable_properties.lua'))() {
        fprTemplate = '{FilmSim}_{Original}', fprExifToolPath = work .. '/obsolete-tool',
    }
    local photo = { getRawMetadata = function(_, key) assert(key == 'path'); return originalPath end }
    assert(preview(props, photo) == 'CLASSIC-Neg_sample.jpg')
end)
test('reads actual XMP JPEG and exports the merged edited FilmSim', function()
    local before = #copied
    export('{DateTime}_{CameraMaker}_{FilmSim}_{Original}')
    assert(copied[before + 1] == work .. '/output/20261008_123456_FUJIFILM_CLASSIC-Neg_sample.jpg')
    assert(read(copied[before + 1]) == jpeg)
end)
test('uses the actual edited output profile with C2PA enabled for a virtual copy', function()
    local f = assert(loadfile('tests/support/metadata_fixture.lua'))()
    local data = f.jpeg(jpeg, f.standard(f.xmp('c:CameraProfile="Camera ETERNA/Cinema"')))
    local input = work .. '/virtual.raf'
    local xml = work .. '/virtual.xmp'
    local raw = f.raf(f.jpeg(jpeg, f.app1('Exif\0\0' .. f.tiff { film = 0x400 })))
    local sidecar = f.xmp('c:CameraProfile="Camera PROVIA/Standard" c:LookName="Camera FORTE CHROME"')
    write(input, raw); write(xml, sidecar); originalPath = input
    export('{FilmSim}_{Original}', nil, true, jumbfFixture.add(data, true))
    assert(read(work .. '/output/ETERNA_virtual.jpg') == data)
    export('{FilmSim}_{Original}', nil, false, jpeg)
    assert(read(work .. '/output/FORTE-CHROME_virtual.jpg') == jpeg)
    assert(read(input) == raw and read(xml) == sidecar)
    originalPath = work .. '/sample.jpg'; assert(os.remove(input)); assert(os.remove(xml))
end)
test('keeps an existing output and writes a numbered collision copy', function()
    -- Create this case's existing output here; do not depend on a previous test's save.
    export('collision_{DateTime}_{CameraMaker}_{FilmSim}_{Original}')
    local existing = copied[#copied]; local before = read(existing)
    export('collision_{DateTime}_{CameraMaker}_{FilmSim}_{Original}')
    local numbered = copied[#copied]
    assert(numbered == work .. '/output/collision_20261008_123456_FUJIFILM_CLASSIC-Neg_sample_001.jpg')
    assert(read(existing) == before and read(numbered) == jpeg)
end)
test('transfers a standard-name rendition from the output folder without leaving a second file', function()
    local ordinary = work .. '/output/ordinary.jpg'
    export('{FilmSim}_{Original}', ordinary)
    assert(not sdk.LrFileUtils.exists(ordinary))
    assert(read(work .. '/output/CLASSIC-Neg_sample.jpg') == jpeg)
end)
test('keeps an SDK rendition already at the final name as one output', function()
    local final = work .. '/output/sample.jpg'
    local before = #copied
    export('{Original}', final)
    assert(#copied == before and read(final) == jpeg)
    assert(not sdk.LrFileUtils.exists(work .. '/output/sample_001.jpg'))
    assert(os.remove(final))
end)
test('C2PA ON removes JUMBF before final save', function()
    export('c2pa-on_{Original}', nil, true, jumbfFixture.add(jpeg))
    assert(read(work .. '/output/c2pa-on_sample.jpg') == jpeg)
    assert(not sdk.LrFileUtils.exists(work .. '/render.jpg'))
end)
test('C2PA OFF preserves all original rendition bytes', function()
    local input = jumbfFixture.add(jpeg)
    export('c2pa-off_{Original}', nil, false, input)
    assert(read(work .. '/output/c2pa-off_sample.jpg') == input)
end)
test('keeps original JPEG XMP byte-identical and transfers the SDK render', function()
    assert(read(work .. '/sample.jpg') == jpeg and read(work .. '/sample.xmp') == xmp and not sdk.LrFileUtils.exists(work .. '/render.jpg'))
end)
test('cleans a PureRAW source name before formatting and reveals the final C2PA-clean JPEG', function()
    local source = work .. '/DSCF9649-DxO_DeepPRIME XD2s_XD.jpg'; write(source, jpeg)
    originalPath = source
    export('DxO_{Original}', nil, true, jumbfFixture.add(jpeg), '-DxO_DeepPRIME XD2s_XD', 'reveal')
    originalPath = work .. '/sample.jpg'
    assert(revealed[#revealed] == work .. '/output/DxO_DSCF9649.jpg')
    assert(read(revealed[#revealed]) == jpeg and read(source) == jpeg); assert(os.remove(source))
end)
-- Only known files created by this test are removed.
for _, path in ipairs(copied) do assert(os.remove(path)) end
for _, name in ipairs { 'sample.jpg', 'sample.xmp' } do assert(os.remove(work .. '/' .. name)) end
assert(os.remove(work .. '/output')); assert(os.remove(work))
print(string.format('%d Phase 9 native pipeline tests passed; Lightroom and Windows verification remain separate.', count))
