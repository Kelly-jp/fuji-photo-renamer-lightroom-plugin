package.path = './?.lua;' .. package.path
local pipe = assert(io.popen('pwd')); local root = pipe:read('*l'); assert(pipe:close())
local sdk = require('tests.support.lightroom_native').install(root .. '/src/FujiPhotoRenamer.lrplugin')
local fixture = assert(loadfile(root .. '/tests/support/jumbf_fixture.lua'))()

local work = os.tmpname(); assert(os.remove(work)); assert(sdk.LrFileUtils.createAllDirectories(work))
local function read(path) local f = assert(io.open(path, 'rb')); local s = f:read('*a'); f:close(); return s end
local function write(path, data) local f = assert(io.open(path, 'wb')); assert(f:write(data)); assert(f:close()) end
local jpeg = read(root .. '/fixtures/metadata/phase2-sample.jpg')
write(work .. '/original.jpg', jpeg)
local context = { fileUtils = sdk.LrFileUtils, pathUtils = sdk.LrPathUtils, tasks = sdk.LrTasks,
    pluginPath = root .. '/src/FujiPhotoRenamer.lrplugin', platform = 'macos' }
local function loadModule(path, deps) return assert(loadfile(context.pluginPath .. '/' .. path))(deps) end
context.artifacts = loadModule('infrastructure/ExportArtifact.lua', { fileUtils = sdk.LrFileUtils, pathUtils = sdk.LrPathUtils, integrity = loadModule('core/JpegIntegrity.lua') })
local reader = context.artifacts
local delete = sdk.LrFileUtils.delete
sdk.LrFileUtils.delete = function(path)
    if path == work .. '/render.jpg' then return os.remove(path) end
    return delete(path)
end
local function capture(data, original)
    original = original or work .. '/original.jpg'
    write(work .. '/render.jpg', data)
    local rendition = { type = function() return 'LrExportRendition' end, destinationPath = work .. '/render.jpg',
        photo = { getRawMetadata = function(_, key) assert(key == 'path'); return original end } }
    return assert(context.artifacts.capture(rendition, rendition.destinationPath, original, { jpeg = original }))
end
local count = 0
local function test(name, callback) callback(); count = count + 1; print('PASS ' .. name) end
local function prepare(cap)
    local path, err = reader.prepare(cap)
    assert(path, err and err.message)
    return path
end
for _, fragmented in ipairs { false, true } do
    test('removes synthetic JUMBF and preserves all other bytes: fragmented=' .. tostring(fragmented), function()
        local input = fixture.add(jpeg, fragmented); local cap = capture(input)
        local path = prepare(cap); assert(read(path) == jpeg); assert(read(work .. '/render.jpg') == input)
        assert(read(work .. '/original.jpg') == jpeg)
        assert(#reader.release(cap) == 0)
    end)
end
test('creates a byte-identical private copy when JUMBF is absent', function()
    local cap = capture(jpeg); local path = prepare(cap); assert(read(path) == jpeg)
    assert(#reader.release(cap) == 0)
end)
test('rejects a fabricated capability before executing a write', function()
    local result, err = reader.prepare({}); assert(not result and err.code == 'ArtifactRejected')
end)
test('rejects an original JPEG presented as its own rendering', function()
    local original = work .. '/original.jpg'
    local result, err = context.artifacts.capture({ type = function() return 'LrExportRendition' end,
        destinationPath = original, photo = { getRawMetadata = function() return original end } }, original, original, {})
    assert(not result and err.code == 'ArtifactRejected'); assert(read(original) == jpeg)
end)
test('rejects malformed JPEG before a mutation command', function()
    write(work .. '/render.jpg', 'broken')
    local result, err = context.artifacts.capture({ type = function() return 'LrExportRendition' end,
        destinationPath = work .. '/render.jpg', photo = { getRawMetadata = function() return work .. '/original.jpg' end } },
        work .. '/render.jpg', work .. '/original.jpg', {})
    assert(not result and err.code == 'InvalidJpeg')
end)
test('will not consume a rendering that changed while processing', function()
    local cap = capture(fixture.add(jpeg)); prepare(cap)
    write(work .. '/render.jpg', jpeg)
    local path, err = context.artifacts.commitPath(cap); assert(not path and err.code == 'ArtifactRejected')
    assert(read(work .. '/render.jpg') == jpeg); assert(#reader.release(cap) == 0)
end)
test('does not remove the replacement of a stage file', function()
    local cap = capture(fixture.add(jpeg))
    local output = prepare(cap); assert(os.remove(output))
    write(output, 'a different file')
    local result, err = reader.commitPath(cap); assert(not result and err.code == 'ArtifactRejected')
    assert(#reader.release(cap) == 1); assert(read(output) == 'a different file')
    assert(os.remove(output))
end)
test('preserves render and removes only its own stage after cancellation', function()
    local cap = capture(fixture.add(jpeg, true))
    local output = prepare(cap)
    local result, err = reader.commitPath(cap, function() return true end)
    assert(not result and err.code == 'ArtifactRejected')
    assert(#reader.release(cap) == 0); assert(not sdk.LrFileUtils.exists(output))
    assert(read(work .. '/render.jpg') == fixture.add(jpeg, true))
end)
test('does not accept an artifact after the catalog path changes to the rendition', function()
    write(work .. '/render.jpg', jpeg)
    local original = work .. '/original.jpg'
    local rendition = { type = function() return 'LrExportRendition' end, destinationPath = work .. '/render.jpg',
        photo = { getRawMetadata = function() return original end } }
    local cap = assert(context.artifacts.capture(rendition, rendition.destinationPath, original, {}))
    original = work .. '/render.jpg'
    local source, err = context.artifacts.source(cap)
    assert(not source and err.code == 'ArtifactRejected'); assert(read(original) == jpeg)
    reader.release(cap)
end)
if arg[1] then
    test('removes JUMBF from the user-authorized JPEG copy without changing the input', function()
        local before = read(arg[1]); local cap = capture(before, arg[1])
        local output = prepare(cap)
        local verified = assert(loadModule('core/JpegIntegrity.lua').verifyRemoval(before, read(output)))
        assert(verified.removedSegments > 0); assert(read(arg[1]) == before)
        assert(read(work .. '/render.jpg') == before)
        if arg[2] then
            local function quote(path) return "'" .. path:gsub("'", "'\\''") .. "'" end
            assert(os.execute(quote(arg[2]) .. ' ' .. quote(root .. '/tests/support/verify_jpeg_pixels.py')
                .. ' ' .. quote(arg[1]) .. ' ' .. quote(output)) == 0)
            print('Real JPEG: independent Pillow decode and pixel equality passed.')
        end
        assert(#reader.release(cap) == 0)
        print('Real JPEG: JUMBF removed; all non-JUMBF bytes and authorized input unchanged.')
    end)
end
assert(os.remove(work .. '/render.jpg')); assert(os.remove(work .. '/original.jpg')); assert(os.remove(work))
print(string.format('%d native C2PA tests passed; Lightroom and Windows remain separate.', count))
