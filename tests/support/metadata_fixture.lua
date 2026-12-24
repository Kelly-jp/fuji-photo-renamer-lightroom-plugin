-- Byte fixtures contain no camera images or identifying information.
local F = {}
local function u16(n, le)
    local s = string.char(math.floor(n / 256) % 256, n % 256)
    return le and s:reverse() or s
end
local function u32(n, le)
    local s = u16(math.floor(n / 65536)) .. u16(n)
    return le and s:reverse() or s
end
local function ifd(entries, base, le, following)
    local out, tail = { u16(#entries, le) }, ''
    local offset = base + 2 + 12 * #entries + 4
    for _, e in ipairs(entries) do
        local bytes = e[3]
        local value
        if #bytes > 4 then
            value = u32(offset + #tail, le)
            tail = tail .. bytes .. (#bytes % 2 == 1 and '\0' or '')
        else
            value = bytes .. string.rep('\0', 4 - #bytes)
        end
        out[#out + 1] = u16(e[1], le) .. u16(e[2], le) .. u32(e[4] or #bytes, le) .. value
    end
    return table.concat(out) .. u32(following or 0, le) .. tail
end

function F.tiff(opts)
    local le = opts.little
    local maker = 'FUJIFILM' .. u32(opts.makerOffset or 12, true) .. ifd({
        { 0x1003, 3, u16(opts.saturation or 0, true), 1 },
        { 0x1401, 3, u16(opts.film or 0xc00, true), 1 },
    }, 12, true)
    local top = { { 0x010f, 2, 'FUJIFILM\0' }, { 0x0110, 2, 'X-T6\0' } }
    if opts.dng then top[#top + 1] = { 0xc612, 1, '\1\4\0\0' } end
    if opts.xmp then top[#top + 1] = { 0x02bc, 1, opts.xmp } end
    local exif = {
        { 0x9003, 2, '2026:12:23 01:02:03\0' }, { 0xa433, 2, 'FUJIFILM\0' },
        { 0xa434, 2, 'XF 35mm\0' }, { 0x8827, 3, u16(160, le), 1 },
        { 0x920a, 5, u32(70, le) .. u32(2, le), 1 },
    }
    if opts.private then
        top[#top + 1] = { 0xc634, 1, 'Adobe\0MakN' .. u32(#maker + 6) .. 'II' .. u32(123) .. maker }
    else
        exif[#exif + 1] = { 0x927c, 7, maker }
    end
    local offset = 8 + #ifd(top, 8, le) + 12
    top[#top + 1] = { 0x8769, 4, u32(opts.exifOffset or offset, le), 1 }
    return (le and 'II' or 'MM') .. u16(42, le) .. u32(8, le) .. ifd(top, 8, le, opts.following)
        .. ifd(exif, offset, le)
end
function F.app1(data)
    return '\255\225' .. u16(#data + 2) .. data
end
function F.xmp(value, content)
    return '<x:xmpmeta xmlns:x="adobe:ns:meta/"><r:RDF xmlns:r="http://www.w3.org/1999/02/22-rdf-syntax-ns#">'
        .. '<r:Description xmlns:c="http://ns.adobe.com/camera-raw-settings/1.0/" '
        .. 'xmlns:n="http://ns.adobe.com/xmp/note/" ' .. (value or '') .. '>'
        .. (content or '') .. '</r:Description></r:RDF></x:xmpmeta>'
end
function F.standard(packet) return F.app1('http://ns.adobe.com/xap/1.0/\0' .. packet) end
function F.extended(id, bytes, offset, total)
    return F.app1('http://ns.adobe.com/xmp/extension/\0' .. id .. u32(total) .. u32(offset) .. bytes)
end
function F.jpeg(jpeg, segments)
    -- Keep the original scan and quantization tables, replacing the fixture's EXIF APP1.
    local pos = assert(jpeg:find('\255\225', 3, true))
    local n = jpeg:byte(pos + 2) * 256 + jpeg:byte(pos + 3)
    return jpeg:sub(1, pos - 1) .. segments .. jpeg:sub(pos + 2 + n)
end
function F.raf(jpeg, offset, size)
    return 'FUJIFILMCCD-RAW ' .. string.rep('\0', 68) .. u32(offset or 148) .. u32(size or #jpeg)
        .. string.rep('\0', 56) .. jpeg
end
return F
