-- Native file reads through the SDK test adapter; export is not involved.
package.path = './?.lua;' .. package.path
local pipe = assert(io.popen('pwd')); local root = pipe:read('*l'); assert(pipe:close())
local sdk = require('tests.support.lightroom_native').install(root .. '/src/FujiPhotoRenamer.lrplugin')
local context = { fileUtils = sdk.LrFileUtils, pathUtils = sdk.LrPathUtils, tasks = sdk.LrTasks,
    pluginPath = root .. '/src/FujiPhotoRenamer.lrplugin', xml = sdk.LrXml, digest = sdk.LrMD5.digest }
local reader = assert(loadfile(context.pluginPath .. '/MetadataLoader.lua'))(context)
local resolver = assert(loadfile(context.pluginPath .. '/core/MetadataResolver.lua'))()
local count = 0
local function readFile(path)
    local handle = assert(io.open(path, 'rb')); local text = handle:read('*a'); handle:close(); return text
end
local function test(name, callback) callback(); count = count + 1; print('PASS ' .. name) end
local function envelope(result) return { metadata = result.metadata, fieldSources = result.fieldSources } end
local fixture = assert(loadfile('tests/support/metadata_fixture.lua'))()
local profilePath = root .. '/fixtures/metadata/phase2-lightroom-look.xmp'
local jpegPath = root .. '/fixtures/metadata/phase2-sample.jpg'
local profileBefore, jpegBefore = readFile(profilePath), readFile(jpegPath)
local xmp = assert(reader.readMetadata(profilePath))
local jpeg = assert(reader.readMetadata(jpegPath))
local temp = os.tmpname(); assert(os.remove(temp)); assert(sdk.LrFileUtils.createAllDirectories(temp))
local function synthetic(leaf, data)
    local path = temp .. '/' .. leaf
    local file = assert(io.open(path, 'wbx')); assert(file:write(data)); assert(file:close())
    local result, err = reader.readMetadata(path)
    assert(result, err and err.message)
    assert(readFile(path) == data); assert(os.remove(path))
    return result
end
local raw = synthetic('sample.raf', fixture.raf(fixture.jpeg(jpegBefore, fixture.app1('Exif\0\0' .. fixture.tiff { film = 0 }))))

test('merges a changed embedded DNG profile before JPEG capture metadata', function()
    local dng = synthetic('sample.dng', fixture.tiff {
        dng = true, film = 0, xmp = fixture.xmp('c:CameraProfile="Camera CLASSIC Neg"'),
    })
    local result = assert(resolver.resolve { raw = envelope(dng), jpeg = envelope(raw) })
    assert(result.metadata.filmSim == 'CLASSIC_NEGATIVE')
    assert(result.fieldSources.filmSim.sourceKind == 'raw')
    assert(result.fieldSources.filmSim.tag == 'XMP-crs:CameraProfile')
end)

test('combines actual XMP/JPEG reads with normalized synthetic RAW metadata by field', function()
    local result = assert(resolver.resolve { xmp = envelope(xmp), raw = envelope(raw), jpeg = envelope(jpeg) })
    assert(result.metadata.filmSim == 'CLASSIC_NEGATIVE' and result.fieldSources.filmSim.sourceKind == 'xmp')
    assert(result.metadata.camera == 'X-T6' and result.fieldSources.camera.sourceKind == 'raw')
    assert(result.fieldSources.captureDateTime.sourceKind == 'raw')
    assert(result.fieldSources.filmSim.tag == 'XMP-crs:LookName')
end)
test('fills fields directly from JPEG when XMP lacks them and RAW is absent', function()
    local result = assert(resolver.resolve { xmp = envelope(xmp), jpeg = envelope(jpeg) })
    assert(result.metadata.iso == 160 and result.fieldSources.iso.sourceKind == 'jpeg')
    assert(result.metadata.filmSim == 'CLASSIC_NEGATIVE')
end)
test('keeps native inputs byte-identical', function()
    assert(readFile(profilePath) == profileBefore and readFile(jpegPath) == jpegBefore)
end)
for _, choice in ipairs { 'ok', 'other', 'cancel' } do
    test('dispatches merged metadata or cancellation without new SDK script names: ' .. choice, function()
        local previousImport, previousRequire = import, require
        local confirms, panels, messages = 0, 0, {}
        local namespaces = {
            LrXml = sdk.LrXml, LrMD5 = sdk.LrMD5,
            LrFileUtils = sdk.LrFileUtils, LrPathUtils = sdk.LrPathUtils,
            LrTasks = { pcall = pcall, execute = function() error('Unexpected external process') end, startAsyncTask = function(callback) callback() end },
            LrDialogs = {
                confirm = function() confirms = confirms + 1; return confirms == 1 and 'other' or choice end,
                runOpenPanel = function()
                    panels = panels + 1
                    return { jpegPath }
                end,
                message = function(title, info) messages[#messages + 1] = { title, info } end,
            },
        }
        _G.import = function(name) return assert(namespaces[name]) end
        _G.require = function(name) error('No script by the name ' .. name) end
        local ok, message = pcall(dofile, context.pluginPath .. '/Phase2Diagnostic.lua')
        _G.import, _G.require = previousImport, previousRequire
        assert(ok, message)
        if choice == 'ok' then
            assert(panels == 1 and #messages == 1 and messages[1][1] == 'Phase 4：項目単位の統合結果')
            assert(messages[1][2]:find('（xmp）', 1, true))
            assert(messages[1][2]:find('CameraMaker 比較キー：FUJIFILM', 1, true))
            assert(messages[1][2]:find('LensMaker 比較キー：FUJIFILM', 1, true))
            assert(messages[1][2]:find('同一メーカー：はい', 1, true))
            assert(messages[1][2]:find('ファイル名候補（Phase 6）', 1, true))
            assert(messages[1][2]:find('省略 ON：20261008_123456_FUJIFILM_X-H2S_Synthetic-Test-Lens_phase2-sample.jpg', 1, true))
            assert(messages[1][2]:find('省略 OFF：20261008_123456_FUJIFILM_X-H2S_FUJIFILM_Synthetic-Test-Lens_phase2-sample.jpg', 1, true))
            assert(messages[1][2]:find('Phase 7 整形後：20261008_123456_FUJIFILM_X-H2S_Synthetic-Test-Lens_phase2-sample.jpg', 1, true))
            assert(messages[1][2]:find('同名ありを仮定した例：20261008_123456_FUJIFILM_X-H2S_Synthetic-Test-Lens_phase2-sample_001.jpg', 1, true))
            assert(messages[1][2]:find('上の候補も使用済みと仮定した例：20261008_123456_FUJIFILM_X-H2S_Synthetic-Test-Lens_phase2-sample_002.jpg', 1, true))
            assert(messages[1][2]:find('衝突例は仮想データ', 1, true))
            assert(readFile(profilePath) == profileBefore and readFile(jpegPath) == jpegBefore)
        elseif choice == 'other' then
            assert(panels == 1 and #messages == 1)
            assert(messages[1][1] == 'Phase 2：読み取り専用の取得結果')
            assert(messages[1][2]:find('X-H2S（IFD0:Model）', 1, true))
        else
            assert(panels == 0 and #messages == 0)
        end
    end)
end

assert(os.remove(temp))
if arg[1] then
    test('merges the user-authorized real related sources', function()
        local scanner = assert(loadfile(context.pluginPath .. '/infrastructure/MetadataSourceResolver.lua'))(context)
        local paths, scanError = scanner.resolve(arg[1], 'same_then_parent')
        assert(paths, scanError and scanError.message)
        local sources = {}
        for _, kind in ipairs { 'xmp', 'raw', 'jpeg' } do
            if paths[kind] then
                local result, readError = reader.readMetadata(paths[kind])
                assert(result, readError and readError.message)
                sources[kind] = envelope(result)
            end
        end
        local result = assert(resolver.resolve(sources))
        assert(result.metadata.camera == 'X-H2S' and result.metadata.filmSim == 'PROVIA')
        assert(result.fieldSources.filmSim.sourceKind == 'xmp')
    end)
end
print(string.format('%d Phase 4 native tests passed; Lightroom integration remains separate.', count))
