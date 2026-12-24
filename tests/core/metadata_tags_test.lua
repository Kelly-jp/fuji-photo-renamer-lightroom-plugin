local tags = assert(loadfile('src/FujiPhotoRenamer.lrplugin/core/MetadataTags.lua'))()
local count = 0
local function test(name, callback) callback(); count = count + 1; print('PASS ' .. name) end
local function equal(actual, expected) assert(actual == expected, tostring(actual) .. ' ~= ' .. tostring(expected)) end
local inputPath = '/fixtures/sample.RAF'
local function fixture()
    return {
        ['ExifIFD:DateTimeOriginal'] = '2026:10:08 12:34:56', ['IFD0:Make'] = 'FUJIFILM', ['IFD0:Model'] = 'X-H2S',
        ['ExifIFD:LensMake'] = 'FUJIFILM', ['ExifIFD:LensModel'] = 'XF200mmF2 R LM OIS WR + 1.4x F2',
        ['FujiFilm:FilmMode'] = 0, ['FujiFilm:Saturation'] = 384, ['ExifIFD:ISO'] = 160, ['ExifIFD:FocalLength'] = 280,
    }
end
local function decode(data, path)
    return tags.resolve(data, path, path:match('%.(%w+)$'):lower())
end

test('decodes the observed RAF tag groups into eight internal fields', function()
    local result = assert(decode(fixture(), inputPath))
    equal(result.metadata.cameraMaker, 'FUJIFILM'); equal(result.metadata.camera, 'X-H2S')
    equal(result.metadata.lensMaker, 'FUJIFILM'); equal(result.metadata.filmSim, 'PROVIA')
    equal(result.metadata.iso, 160); equal(result.metadata.focalLength, 280)
    equal(#result.missingFields, 0)
    equal(result.metadata.Make, nil); equal(result.metadata['FujiFilm:FilmMode'], nil)
    equal(result.fieldSources.filmSim.sourceKind, 'raw')
end)

test('does not infer a missing lens manufacturer from the camera', function()
    local data = fixture(); data['ExifIFD:LensMake'] = nil
    local result = assert(decode(data, inputPath))
    equal(result.metadata.lensMaker, nil); equal(result.metadata.cameraMaker, 'FUJIFILM')
end)

for _, value in ipairs { '', '   ', false, { unknown = true } } do
    test('marks an invalid or empty manufacturer as missing: ' .. type(value), function()
        local data = fixture(); data['ExifIFD:LensMake'] = value
        local result = assert(decode(data, inputPath))
        equal(result.metadata.lensMaker, nil)
    end)
end

for _, number in ipairs { 0, -1, 160.5 } do
    test('rejects an invalid ISO ' .. tostring(number), function()
        local data = fixture(); data['ExifIFD:ISO'] = number
        local result = assert(decode(data, inputPath))
        equal(result.metadata.iso, nil)
    end)
end

test('preserves Japanese lens strings', function()
    local data = fixture(); data['ExifIFD:LensModel'] = '検証レンズ'
    local result = assert(decode(data, inputPath))
    equal(result.metadata.lens, '検証レンズ')
end)

test('decodes XMP namespaces and a one-element ISO array', function()
    local path = '/fixtures/sample.xmp'
    local data = { ['XMP-tiff:Make'] = 'FUJIFILM', ['XMP-tiff:Model'] = 'X-H2S',
        ['XMP-exifEX:LensMake'] = 'TAMRON', ['XMP-exifEX:LensModel'] = 'Synthetic Lens',
        ['XMP-exif:ISO'] = { 800 }, ['XMP-exif:FocalLength'] = 23.5,
        ['XMP-exif:DateTimeOriginal'] = '2026:10:08 12:34:56+09:00' }
    local result = assert(decode(data, path))
    equal(result.metadata.iso, 800); equal(result.metadata.lensMaker, 'TAMRON')
    equal(result.metadata.filmSim, nil); equal(result.fieldSources.camera.sourceKind, 'xmp')
end)

for code, name in pairs { [0x300] = 'MONOCHROME', [0x301] = 'MONOCHROME_R', [0x500] = 'ACROS', [0x503] = 'ACROS_G' } do
    test('resolves monochrome Saturation before FilmMode: ' .. name, function()
        local data = fixture(); data['FujiFilm:Saturation'] = code
        local result = assert(decode(data, inputPath))
        equal(result.metadata.filmSim, name); equal(result.fieldSources.filmSim.tag, 'FujiFilm:Saturation')
    end)
end

for _, extension in ipairs { 'RAF', 'JPG' } do
    test('reads FORTE CHROME from capture FilmMode in ' .. extension, function()
        local path = '/fixtures/sample.' .. extension
        local data = { ['FujiFilm:FilmMode'] = 3072 }
        local result = assert(decode(data, path))
        equal(result.metadata.filmSim, 'FORTE_CHROME')
        equal(result.fieldSources.filmSim.tag, 'FujiFilm:FilmMode')
    end)
end

for _, extension in ipairs { 'xmp', 'jpg' } do
    test('prefers the FORTE CHROME Look over the base profile in ' .. extension, function()
        local path = '/fixtures/sample.' .. extension
        local data = { ['XMP-crs:LookName'] = 'Camera FORTE CHROME',
            ['XMP-crs:CameraProfile'] = 'Camera PROVIA/Standard', ['XMP-crd:CameraProfile'] = 'Camera Velvia/Vivid' }
        local result = assert(decode(data, path))
        equal(result.metadata.filmSim, 'FORTE_CHROME')
        equal(result.fieldSources.filmSim.tag, 'XMP-crs:LookName')
    end)
end

test('leaves unknown film codes missing with a diagnostic', function()
    local data = fixture(); data['FujiFilm:FilmMode'] = 65535
    local result = assert(decode(data, inputPath))
    equal(result.metadata.filmSim, nil); assert(#result.warnings > 0)
end)

for _, case in ipairs {
    { 'Camera PROVIA/Standard', 'PROVIA' }, { 'Camera Velvia/Vivid', 'VELVIA' },
    { 'Camera ASTIA/Soft', 'ASTIA' }, { 'Camera CLASSIC Neg', 'CLASSIC_NEGATIVE' },
    { 'Camera FORTE CHROME', 'FORTE_CHROME' }, { 'FORTE-CHROME', 'FORTE_CHROME' },
    { 'Camera REALA ACE v2', 'REALA_ACE' }, { 'Camera ACROS+R Filter', 'ACROS_R' },
    { 'Camera ACROS+Ye Filter', 'ACROS_Y' }, { 'Camera MONOCHROME+G Filter', 'MONOCHROME_G' },
    { '  camera   PROVIA/Standard  ', 'PROVIA' },
} do
    test('resolves a known XMP CameraProfile: ' .. case[1], function()
        local path = '/fixtures/sample.xmp'
        local data = { ['XMP-crs:CameraProfile'] = case[1] }
        local result = assert(decode(data, path))
        equal(result.metadata.filmSim, case[2])
        equal(result.fieldSources.filmSim.tag, 'XMP-crs:CameraProfile')
        equal(result.rawTags['XMP-crs:CameraProfile'], case[1])
    end)
end

for _, name in ipairs { 'Adobe Color', 'Adobe Standard', 'My PROVIA preset', 'Camera Custom Film',
    'Camera FORTE CHROME Custom' } do
    test('does not guess a film simulation from an unrelated profile: ' .. name, function()
        local path = '/fixtures/sample.xmp'
        local data = { ['XMP-crs:CameraProfile'] = name }
        local result = assert(decode(data, path))
        equal(result.metadata.filmSim, nil); assert(#result.warnings > 0)
    end)
end

test('prefers the edited XMP LookName over CameraProfile and capture FilmMode', function()
    local data = fixture(); local path = '/fixtures/sample.xmp'
    data['XMP-crs:LookName'] = 'Camera CLASSIC Neg'
    data['XMP-crs:CameraProfile'] = 'Camera PROVIA/Standard'
    local result = assert(decode(data, path))
    equal(result.metadata.filmSim, 'CLASSIC_NEGATIVE')
    equal(result.fieldSources.filmSim.tag, 'XMP-crs:LookName')
end)

test('falls back from an unrecognized LookName to a recognized CameraProfile', function()
    local path = '/fixtures/sample.xmp'
    local data = { ['XMP-crs:LookName'] = 'Custom Look',
        ['XMP-crs:CameraProfile'] = 'Camera PROVIA/Standard', ['XMP-crd:LookName'] = 'Camera REALA ACE' }
    equal(assert(decode(data, path)).metadata.filmSim, 'PROVIA')
end)

test('keeps RAW capture simulation before embedded development profile', function()
    local data = fixture(); data['XMP-crs:CameraProfile'] = 'Camera CLASSIC Neg'
    equal(assert(decode(data, inputPath)).metadata.filmSim, 'PROVIA')
end)

for _, extension in ipairs { 'DNG', 'dng', 'JPG', 'jpeg' } do
    test('prefers a changed development profile over capture MakerNotes in ' .. extension, function()
        local data = fixture(); local path = '/fixtures/sample.' .. extension
        data['XMP-crs:CameraProfile'] = 'Camera CLASSIC Neg'
        local result = assert(decode(data, path))
        equal(result.metadata.filmSim, 'CLASSIC_NEGATIVE')
        equal(result.fieldSources.filmSim.tag, 'XMP-crs:CameraProfile')
    end)
end
test('prefers the changed DNG LookName over its base profile and original film mode', function()
    local data = fixture(); local path = '/fixtures/sample.dng'
    data['XMP-crs:CameraProfile'] = 'Camera PROVIA/Standard'
    data['XMP-crs:LookName'] = 'Camera ACROS+R Filter'
    local result = assert(decode(data, path))
    equal(result.metadata.filmSim, 'ACROS_R'); equal(result.fieldSources.filmSim.tag, 'XMP-crs:LookName')
end)
test('still uses capture metadata when DNG has no development profile', function()
    local data = fixture(); local path = '/fixtures/sample.dng'
    equal(assert(decode(data, path)).metadata.filmSim, 'PROVIA')
end)

test('resolves one CameraProfilesProfileName but does not choose between several', function()
    local path = '/fixtures/sample.xmp'
    local data = { ['XMP-crs:CameraProfilesProfileName'] = { 'Camera PROVIA/Standard' } }
    equal(assert(decode(data, path)).metadata.filmSim, 'PROVIA')
    data['XMP-crs:CameraProfilesProfileName'] = { 'Camera PROVIA/Standard', 'Camera CLASSIC Neg' }
    equal(assert(decode(data, path)).metadata.filmSim, nil)
end)

print(string.format('%d metadata tags tests passed.', count))
