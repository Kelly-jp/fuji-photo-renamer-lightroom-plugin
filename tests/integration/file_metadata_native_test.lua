-- Real Lua IO on synthetic files, with an SDK XML DOM double.
local root = assert(os.getenv('PWD'))
local path = arg[1] or root .. '/src/FujiPhotoRenamer.lrplugin'
local sdk = require('tests.support.lightroom_native').install(path)
local reader = assert(loadfile(path .. '/MetadataLoader.lua')) {
    xml = sdk.LrXml, digest = sdk.LrMD5.digest,
    pluginPath = path, pathUtils = sdk.LrPathUtils, fileUtils = sdk.LrFileUtils, tasks = sdk.LrTasks,
}
local fixture = assert(loadfile('tests/support/metadata_fixture.lua'))()
local count = 0
local function equal(a, b) assert(a == b, tostring(a) .. ' ~= ' .. tostring(b)) end
local function test(name, callback) callback(); count = count + 1; print('PASS ' .. name) end
local function read(file)
    local f = assert(io.open(file, 'rb')); local data = assert(f:read('*a')); assert(f:close()); return data
end
local folder = os.tmpname(); assert(os.remove(folder)); assert(sdk.LrFileUtils.createAllDirectories(folder))
local function parse(ext, bytes, canceled)
    local input = folder .. "/撮影 ' %! " .. count .. '.' .. ext
    local file = assert(io.open(input, 'wbx'))
    assert(file:write(bytes)); assert(file:close())
    local result, err = reader.readMetadata(input, canceled)
    equal(read(input), bytes)
    assert(os.remove(input))
    return result, err
end
local function metadata(ext, bytes)
    local result, err = parse(ext, bytes)
    assert(result, err and (err.code .. ' ' .. err.message))
    return result
end
local function bad(ext, bytes, code)
    local value, err = parse(ext, bytes)
    equal(value, nil); equal(err.code, code)
end
local jpeg = read('fixtures/metadata/phase2-sample.jpg')
local look = fixture.xmp('c:CameraProfile="Camera PROVIA/Standard"',
    '<c:Look><r:Description c:Name="Camera FORTE CHROME"/></c:Look>')
local function wide(s, little)
    return (s:gsub('.', function(c) return little and c .. '\0' or '\0' .. c end))
end
for _, little in ipairs { true, false } do
    test('normalizes UTF-16 XMP packet and BOM, little=' .. tostring(little), function()
        local bom = little and '\255\254' or '\254\255'
        local packet = wide('<?xml version="1.0" encoding="UTF-16"?>' .. look, little)
        equal(metadata('xmp', bom .. packet).metadata.filmSim, 'FORTE_CHROME')
        equal(metadata('jpg', fixture.jpeg(jpeg, fixture.standard(wide(look, little)))).metadata.filmSim, 'FORTE_CHROME')
        bad('xmp', bom .. wide('<!DOCTYPE r>' .. look, little), 'InvalidXmp')
        bad('xmp', bom .. packet .. 'x', 'InvalidXmp')
    end)
end
test('trims trailing NUL padding and continues to reject embedded NUL and DTD', function()
    equal(metadata('xmp', look .. string.rep('\0', 32768)).metadata.filmSim, 'FORTE_CHROME')
    bad('xmp', look .. '\0x', 'InvalidXmp')
    bad('xmp', '<!DOCTYPE r [<!ENTITY x "unsafe">]>' .. look .. '\0', 'InvalidXmp')
end)
test('supports UTF-16 surrogate pairs and refuses unpaired surrogates', function()
    local xml = wide(fixture.xmp('xmlns:t="http://ns.adobe.com/tiff/1.0/" t:Model="!"'))
    local packet = xml:gsub('%z!', '\216\61\220\247')
    equal(metadata('xmp', packet).metadata.camera, '📷')
    bad('xmp', xml:gsub('%z!', '\216\61'), 'InvalidXmp')
    bad('xmp', xml:gsub('%z!', '\220\247'), 'InvalidXmp')
end)
test('tolerates a legacy SUB byte in the packet marker only', function()
    equal(metadata('xmp', '<?xpacket begin="\026" id="testing"?>' .. look).metadata.filmSim, 'FORTE_CHROME')
    bad('xmp', fixture.xmp('c:LookName="\026invalid"'), 'InvalidXmp')
end)
local function captured(opts, extra)
    return fixture.jpeg(jpeg, fixture.app1('Exif\0\0' .. fixture.tiff(opts)) .. (extra or ''))
end

for _, ext in ipairs { 'jpeg', 'jpg', 'RAF', 'dNg' } do
    for _, le in ipairs { true, false } do
        test('reads big/little-endian EXIF and Fuji capture tags ' .. ext .. ' little=' .. tostring(le), function()
            local opts = { little = le, dng = ext == 'dNg' }
            local bytes = opts.dng and fixture.tiff(opts) or captured(opts)
            if ext == 'RAF' then bytes = fixture.raf(bytes) end
            local result = metadata(ext, bytes)
            local md = result.metadata
            equal(md.filmSim, 'FORTE_CHROME'); equal(result.fieldSources.filmSim.tag, 'FujiFilm:FilmMode')
            equal(md.captureDateTime, '2026:12:23 01:02:03'); equal(md.iso, 160); equal(md.focalLength, 35)
            equal(md.cameraMaker, 'FUJIFILM'); equal(md.camera, 'X-T6')
            equal(md.lensMaker, 'FUJIFILM'); equal(md.lens, 'XF 35mm')
            equal(#result.missingFields, 0)
        end)
    end
end
test('reads Adobe MakN DNGPrivateData and favors monochrome saturation', function()
    local result = metadata('DNG', fixture.tiff { dng = true, private = true, saturation = 0x501 })
    equal(result.metadata.filmSim, 'ACROS_R'); equal(result.fieldSources.filmSim.tag, 'FujiFilm:Saturation')
end)
test('separates captured RAF from edited JPEG and DNG', function()
    local edited = captured({ film = 0x400 }, fixture.standard(look))
    equal(metadata('raf', fixture.raf(edited)).metadata.filmSim, 'VELVIA')
    equal(metadata('jpg', edited).metadata.filmSim, 'FORTE_CHROME')
    local dng = metadata('dng', fixture.tiff { dng = true, private = true, film = 0, xmp = look })
    equal(dng.metadata.filmSim, 'FORTE_CHROME'); equal(dng.fieldSources.filmSim.tag, 'XMP-crs:LookName')
end)
test('ignores unrelated namespaces, develop history and nested parameters', function()
    local xml = fixture.xmp('xmlns:fake="urn:other" fake:LookName="Camera FORTE CHROME" c:CameraProfile="Camera ETERNA/Cinema"',
        '<c:History><c:LookName>Camera ACROS</c:LookName></c:History><c:Look><c:Parameters c:Name="Camera PROVIA"/></c:Look>')
    equal(metadata('xmp', xml).metadata.filmSim, 'ETERNA')
end)
test('reads the known sidecar fields, ISO lists, rationals and the recorded timezone', function()
    local m = metadata('xmp', read('fixtures/metadata/phase2-sample.xmp')).metadata
    equal(m.iso, 160); equal(m.focalLength, 280); equal(m.camera, 'X-H2S')
    equal(m.lens, 'Synthetic Test Lens'); equal(m.lensMaker, 'FUJIFILM')
    equal(m.captureDateTime, '2026:10:08 12:34:56+09:00')
end)
test('accepts escaped characters and alternate XML prefixes', function()
    local d = metadata('xmp', fixture.xmp('xmlns:t="http://ns.adobe.com/tiff/1.0/" t:Model="A&amp;B &#x691c;"',
        '<c:Look r:parseType="Resource"><c:Name>Camera CLASSIC Neg</c:Name></c:Look>'))
    equal(d.metadata.camera, 'A&B 検'); equal(d.metadata.filmSim, 'CLASSIC_NEGATIVE')
end)
test('does not guess unknown profiles or choose one from multiple structured camera profiles', function()
    local function profiles(extra)
        return fixture.xmp('xmlns:p="http://ns.adobe.com/photoshop/1.0/camera-profile"',
            '<c:CameraProfiles><r:Seq><r:li p:ProfileName="Camera ASTIA/Soft"/>' .. extra .. '</r:Seq></c:CameraProfiles>')
    end
    equal(metadata('xmp', profiles('')).metadata.filmSim, 'ASTIA')
    local multiple = metadata('xmp', profiles('<r:li p:ProfileName="Camera FORTE CHROME"/>'))
    equal(multiple.metadata.filmSim, nil); equal(#multiple.warnings, 1)
    local unknown = metadata('xmp', fixture.xmp('c:LookName="Camera FORTE CHROME Custom"'))
    equal(unknown.metadata.filmSim, nil); equal(#unknown.warnings, 1)
end)
local id = sdk.LrMD5.digest(look):upper()
local base = fixture.standard(fixture.xmp('n:HasExtendedXMP="' .. id .. '"'))
local first = fixture.extended(id, look:sub(1, 30), 0, #look)
local last = fixture.extended(id, look:sub(31), 30, #look)
test('reassembles out-of-order ExtendedXMP chunks around standard XMP', function()
    equal(metadata('jpg', fixture.jpeg(jpeg, last .. base .. first)).metadata.filmSim, 'FORTE_CHROME')
end)
for i, blocks in ipairs { base, first .. last, base .. first, base .. first .. first .. last,
    base .. first .. fixture.extended(id, look:sub(31), 29, #look),
    base .. first .. fixture.extended(id, '!' .. look:sub(32), 30, #look),
    base .. first .. fixture.extended(string.rep('F', 32), look:sub(31), 30, #look),
    base .. fixture.extended(id, 'a', 0, 0x7fffffff),
    fixture.standard(look) .. fixture.standard(look) } do
    test('rejects malformed or ambiguous XMP chunks ' .. i, function()
        bad('jpg', fixture.jpeg(jpeg, blocks), 'InvalidJpeg')
    end)
end
for _, packet in ipairs { '<broken>', '<root/>', '<!DOCTYPE r [<!ENTITY x "unsafe">]>' .. look,
    'abc\0' .. look, fixture.xmp('', '<c:Look>') } do
    test('rejects malformed or unsafe XMP', function() bad('xmp', packet, 'InvalidXmp') end)
end
test('rejects duplicate scalar values instead of choosing by traversal order', function()
    bad('xmp', fixture.xmp('c:LookName="Camera ACROS"', '<c:LookName>Camera Velvia</c:LookName>'), 'AmbiguousMetadata')
end)
test('refuses an oversized sidecar before parsing', function()
    bad('xmp', string.rep(' ', 16 * 1024 * 1024 + 1), 'MetadataLimit')
end)
for _, case in ipairs {
    { 'dng', fixture.tiff { dng = true, exifOffset = 8 }, 'InvalidTiff' },
    { 'dng', fixture.tiff { dng = true, following = 8 }, 'InvalidTiff' },
    { 'dng', fixture.tiff { dng = true, exifOffset = 4294967295 }, 'InvalidMetadata' },
    { 'dng', fixture.tiff { dng = true, makerOffset = 8192 }, 'InvalidMetadata' },
    { 'dng', fixture.tiff {}, 'InvalidTiff' }, { 'dng', 'II*\0\8\0\0\0\255\255', 'InvalidTiff' },
    { 'DNG', 'MM\0+\0\0\0\8', 'InvalidTiff' },
    { 'raf', fixture.raf(jpeg, 4294967295), 'InvalidMetadata' },
    { 'raf', fixture.raf(jpeg, 148, 10), 'InvalidMetadata' },
    { 'raf', jpeg, 'InvalidRaf' }, { 'jpg', 'invalid file', 'InvalidJpeg' },
    { 'jpg', jpeg:sub(1, 22), 'InvalidMetadata' },
    { 'jpg', jpeg:sub(1, 100) .. jpeg:sub(1, 30), 'InvalidMetadata' },
    { 'png', jpeg, 'UnsupportedInput' },
} do
    test('rejects invalid ' .. case[1] .. ' input: ' .. case[3], function() bad(unpack(case)) end)
end
test('rejects unsafe or absent paths', function()
    for _, file in ipairs { '', 'relative.jpg', '/a\0b.raf', '/a\nb.xmp' } do
        local result, err = reader.readMetadata(file); equal(result, nil); equal(err.code, 'InvalidInputPath')
    end
    local result, err = reader.readMetadata(folder .. '/missing.dng')
    equal(result, nil); equal(err.code, 'InputUnreadable')
end)
test('stops on cancellation during metadata reads', function()
    local requests = 0
    local result, err = parse('jpg', jpeg, function() requests = requests + 1; return requests > 2 end)
    equal(result, nil); equal(err.code, 'Canceled')
end)
assert(os.remove(folder))
print(string.format('%d file metadata tests passed.', count))
