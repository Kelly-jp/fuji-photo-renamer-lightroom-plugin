-- TIFF 6.0 / EXIF のうち命名・診断に使う項目に限定。サムネイルや RAW 画素はたどらない。
local xmp = assert(..., 'TiffReader requires XmpReader')
local Tiff = {}
local function fail(reason)
    error({ code = 'InvalidTiff', message = reason }, 0)
end
local function u16(s, i, little)
    local a, b = s:byte(i, i + 1)
    if little then return b * 256 + a end
    return a * 256 + b
end
local function u32(s, i, little)
    local a, b = u16(s, i, little), u16(s, i + 2, little)
    if little then return b * 65536 + a end
    return a * 65536 + b
end
local function directory(input, offset, little, visit, maker)
    if offset < (maker and 12 or 8) then fail('IFD の位置がヘッダー内にあります。') end
    local count = u16(input.read(offset, 2), 1, little)
    if count > 4096 then fail('IFD 項目数の上限を超えています。') end
    local entries = input.read(offset + 2, count * 12 + (maker and 0 or 4))
    for i = 1, count * 12, 12 do
        local key, kind = u16(entries, i, little), u16(entries, i + 2, little)
        local n = u32(entries, i + 4, little)
        local function data(bytes)
            if bytes <= 4 then return input.slice(offset + 2 + i - 1 + 8, bytes) end
            local start = u32(entries, i + 8, little)
            if start < 8 then fail('IFD の値の位置が不正です。') end
            return input.slice(start, bytes)
        end
        visit(key, kind, n, data)
    end
    if not maker then return u32(entries, count * 12 + 1, little) end
end

local function makerNotes(input, emit)
    if input.size < 8 or input.read(0, 8) ~= 'FUJIFILM' then return end
    -- 富士フイルムの MakerNote は、外側の TIFF のバイト順に関わらずリトルエンディアン。
    local offset = u32(input.read(8, 4), 1, true)
    directory(input, offset, true, function(key, kind, n, data)
        if key == 0x1003 or key == 0x1401 then
            if kind ~= 3 or n ~= 1 then fail('富士フイルムの撮影設定の型が不正です。') end
            emit(key == 0x1003 and 'FujiFilm:Saturation' or 'FujiFilm:FilmMode', u16(data(2).read(0, 2), 1, true))
        end
    end, true)
end

local function privateData(input, emit)
    if input.size < 6 or input.read(0, 6) ~= 'Adobe\0' then return end
    local pos = 6
    while pos + 8 <= input.size do
        local name = input.read(pos, 4)
        local bytes = u32(input.read(pos + 4, 4), 1, false)
        local block = input.slice(pos + 8, bytes)
        if name == 'MakN' then
            local order = block.read(0, 2)
            if order ~= 'II' and order ~= 'MM' then fail('DNG MakN のバイト順が不正です。') end
            -- 先頭は元のバイト順とオフセット。FUJIFILM のオフセットは MakerNote 先頭相対。
            makerNotes(block.slice(6, bytes - 6), emit)
        end
        pos = pos + 8 + bytes
    end
end

local ifdStrings = { [0x010f] = 'IFD0:Make', [0x0110] = 'IFD0:Model' }
local exifStrings = {
    [0x9003] = 'ExifIFD:DateTimeOriginal', [0xa433] = 'ExifIFD:LensMake', [0xa434] = 'ExifIFD:LensModel',
}
local function ascii(tag, kind, n, data, emit)
    if kind ~= 2 or n > 65536 then fail('EXIF の文字列の型または長さが不正です。') end
    local value = data(n).read(0, n):match('^[^%z]*')
    value = value:match('^%s*(.-)%s*$')
    if value ~= '' then emit(tag, value) end
end

function Tiff.read(input, emit, dng)
    local header = input.read(0, 8)
    local order = header:sub(1, 2)
    local little = order == 'II'
    if not (little or order == 'MM') or u16(header, 3, little) ~= 42 then fail('TIFF ヘッダーが不正です。') end
    local first = u32(header, 5, little)
    local exif, version
    local nextIfd = directory(input, first, little, function(key, kind, n, data)
        if ifdStrings[key] then
            ascii(ifdStrings[key], kind, n, data, emit)
        elseif key == 0x8769 then
            if exif or kind ~= 4 or n ~= 1 then fail('ExifIFD ポインターが不正または重複しています。') end
            exif = u32(data(4).read(0, 4), 1, little)
        elseif key == 0x02bc then
            if (kind ~= 1 and kind ~= 7) or n > xmp.maxBytes then fail('TIFF 内の XMP が不正または過大です。') end
            xmp.read(data(n).read(0, n), emit)
        elseif dng and key == 0xc612 then
            if version or kind ~= 1 or n ~= 4 or data(4).read(0, 1):byte() ~= 1 then
                fail('DNG バージョンが不正または未対応です。')
            end
            version = true
        elseif dng and key == 0xc634 and (kind == 1 or kind == 7) then
            privateData(data(n), emit)
        end
    end)
    if dng and not version then fail('DNG バージョンがありません。') end
    if nextIfd == first or exif == first or exif == nextIfd then fail('IFD が循環または重複しています。') end
    if not exif then return end
    local following = directory(input, exif, little, function(key, kind, n, data)
        if exifStrings[key] then
            ascii(exifStrings[key], kind, n, data, emit)
        elseif key == 0x8827 and n == 1 and (kind == 3 or kind == 4) then
            local iso = kind == 3 and u16(data(2).read(0, 2), 1, little) or u32(data(4).read(0, 4), 1, little)
            emit('ExifIFD:ISO', iso)
        elseif key == 0x920a and kind == 5 and n == 1 then
            local value = data(8).read(0, 8)
            local denominator = u32(value, 5, little)
            if denominator ~= 0 then emit('ExifIFD:FocalLength', u32(value, 1, little) / denominator) end
        elseif key == 0x927c and (kind == 7 or kind == 1) then
            makerNotes(data(n), emit)
        end
    end)
    if following == first or following == exif then fail('ExifIFD が循環しています。') end
end

return Tiff
