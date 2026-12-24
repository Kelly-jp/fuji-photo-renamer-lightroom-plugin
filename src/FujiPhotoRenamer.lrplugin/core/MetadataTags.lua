-- 取得方法が変わっても、タグの優先順位と確認済みの表示 ID を共通にする。
local Tags = {}
local fieldTags = {
    captureDateTime = { 'ExifIFD:DateTimeOriginal', 'XMP-exif:DateTimeOriginal' },
    cameraMaker = { 'IFD0:Make', 'XMP-tiff:Make' },
    camera = { 'IFD0:Model', 'XMP-tiff:Model' },
    lensMaker = { 'ExifIFD:LensMake', 'XMP-exifEX:LensMake' },
    lens = { 'ExifIFD:LensModel', 'XMP-exifEX:LensModel' },
    iso = { 'ExifIFD:ISO', 'XMP-exif:ISO' },
    focalLength = { 'ExifIFD:FocalLength', 'XMP-exif:FocalLength' },
}
local filmModes = {
    [0x000] = 'PROVIA', [0x120] = 'ASTIA', [0x200] = 'VELVIA', [0x400] = 'VELVIA',
    [0x500] = 'PRO_NEG_STD', [0x501] = 'PRO_NEG_HI', [0x600] = 'CLASSIC_CHROME',
    [0x700] = 'ETERNA', [0x800] = 'CLASSIC_NEGATIVE', [0x900] = 'ETERNA_BLEACH_BYPASS',
    [0xa00] = 'NOSTALGIC_NEG', [0xb00] = 'REALA_ACE', [0xc00] = 'FORTE_CHROME',
}
local monochromeModes = {
    [0x300] = 'MONOCHROME', [0x301] = 'MONOCHROME_R', [0x302] = 'MONOCHROME_Y',
    [0x303] = 'MONOCHROME_G', [0x310] = 'SEPIA', [0x500] = 'ACROS',
    [0x501] = 'ACROS_R', [0x502] = 'ACROS_Y', [0x503] = 'ACROS_G',
}
local profileNames = {
    ['PROVIA'] = 'PROVIA', ['PROVIA/STANDARD'] = 'PROVIA',
    ['VELVIA'] = 'VELVIA', ['VELVIA/VIVID'] = 'VELVIA',
    ['ASTIA'] = 'ASTIA', ['ASTIA/SOFT'] = 'ASTIA',
    ['PRO NEG. STD'] = 'PRO_NEG_STD', ['PRO NEG STD'] = 'PRO_NEG_STD',
    ['PRO NEG. HI'] = 'PRO_NEG_HI', ['PRO NEG HI'] = 'PRO_NEG_HI',
    ['FORTE CHROME'] = 'FORTE_CHROME', ['FORTE-CHROME'] = 'FORTE_CHROME',
    ['CLASSIC CHROME'] = 'CLASSIC_CHROME',
    ['CLASSIC NEG'] = 'CLASSIC_NEGATIVE', ['CLASSIC NEG.'] = 'CLASSIC_NEGATIVE',
    ['CLASSIC NEGATIVE'] = 'CLASSIC_NEGATIVE',
    ['ETERNA'] = 'ETERNA', ['ETERNA/CINEMA'] = 'ETERNA',
    ['ETERNA BLEACH BYPASS'] = 'ETERNA_BLEACH_BYPASS', ['BLEACH BYPASS'] = 'ETERNA_BLEACH_BYPASS',
    ['NOSTALGIC NEG'] = 'NOSTALGIC_NEG', ['NOSTALGIC NEG.'] = 'NOSTALGIC_NEG',
    ['REALA ACE'] = 'REALA_ACE', ['ACROS'] = 'ACROS', ['MONOCHROME'] = 'MONOCHROME', ['SEPIA'] = 'SEPIA',
}
for suffix, value in pairs { R = 'R', Y = 'Y', YE = 'Y', G = 'G' } do
    profileNames['ACROS+' .. suffix .. ' FILTER'] = 'ACROS_' .. value
    profileNames['ACROS+' .. suffix] = 'ACROS_' .. value
    profileNames['MONOCHROME+' .. suffix .. ' FILTER'] = 'MONOCHROME_' .. value
    profileNames['MONOCHROME+' .. suffix] = 'MONOCHROME_' .. value
end
local profileTags = { 'XMP-crs:LookName', 'XMP-crs:CameraProfile', 'XMP-crs:CameraProfilesProfileName' }

local function fieldValue(value, numeric)
    if type(value) == 'table' and #value == 1 then value = value[1] end
    if numeric then
        if type(value) ~= 'number' and type(value) ~= 'string' then return nil end
        local number = tonumber(value)
        if number and number > 0 and number < math.huge then return number end
    elseif type(value) == 'string' and value:find('%S') then
        return value
    end
    return nil
end

local function resolveProfileFilmSim(tags)
    local hasProfile = false
    for _, tag in ipairs(profileTags) do
        local value = fieldValue(tags[tag], false)
        if value then
            hasProfile = true
            local name = value:match('^%s*(.-)%s*$'):upper()
            name = name:gsub('^"(.*)"$', '%1'):gsub('^CAMERA%s+', '')
            name = name:gsub('%s+', ' '):gsub('%s+V%d+%.?%d*$', '')
            -- Only explicit aliases are recognized; arbitrary profile names are not film simulations.
            if profileNames[name] then return profileNames[name], tag, true end
        end
    end
    return nil, nil, hasProfile
end

function Tags.resolve(tags, inputPath, extension, warnings)
    local result = { metadata = {}, fieldSources = {}, rawTags = tags, warnings = warnings or {}, missingFields = {} }
    local sourceKind = extension == 'xmp' and 'xmp' or (extension == 'raf' or extension == 'dng') and 'raw' or 'jpeg'
    for field, candidates in pairs(fieldTags) do
        for _, tag in ipairs(candidates) do
            local value = fieldValue(tags[tag], field == 'iso' or field == 'focalLength')
            if field == 'iso' and value and value ~= math.floor(value) then value = nil end
            if value ~= nil then
                result.metadata[field] = value
                result.fieldSources[field] = { sourcePath = inputPath, sourceKind = sourceKind, tag = tag }
                break
            end
        end
        if result.metadata[field] == nil then result.missingFields[#result.missingFields + 1] = field end
    end
    local saturation = tags['FujiFilm:Saturation']
    local filmMode = tags['FujiFilm:FilmMode']
    local filmSim = type(saturation) == 'number' and monochromeModes[saturation] or nil
    local filmTag = 'FujiFilm:Saturation'
    if not filmSim then
        filmSim = type(filmMode) == 'number' and filmModes[filmMode] or nil
        filmTag = 'FujiFilm:FilmMode'
    end
    local profileSim, profileTag, hasProfile = resolveProfileFilmSim(tags)
    -- DNG/JPEG can retain capture MakerNotes after a different development profile is saved.
    local preferDevelopmentProfile = sourceKind == 'xmp' or extension == 'dng' or sourceKind == 'jpeg'
    if profileSim and (preferDevelopmentProfile or not filmSim) then
        filmSim, filmTag = profileSim, profileTag
    end
    result.metadata.filmSim = filmSim
    if filmSim then
        result.fieldSources.filmSim = { sourcePath = inputPath, sourceKind = sourceKind, tag = filmTag }
    else
        result.missingFields[#result.missingFields + 1] = 'filmSim'
        if filmMode ~= nil or saturation ~= nil then
            result.warnings[#result.warnings + 1] = 'FilmSim のコードが未対応のため値を推測しません。'
        end
        if hasProfile then
            result.warnings[#result.warnings + 1] = 'XMP のプロファイル名が対応するフィルム名に一致しません。'
        end
    end
    table.sort(result.missingFields)
    return result
end

return Tags
