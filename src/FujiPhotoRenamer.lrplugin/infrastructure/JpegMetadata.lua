local context = assert(...)
local xmp, tiff, digest = assert(context.xmp), assert(context.tiff), assert(context.digest)
local Jpeg = {}
local standardId = 'http://ns.adobe.com/xap/1.0/\0'
local extendedId = 'http://ns.adobe.com/xmp/extension/\0'
local function fail(message)
    error({ code = 'InvalidJpeg', message = message }, 0)
end
local function big32(bytes)
    local a, b, c, d = bytes:byte(1, 4)
    return ((a * 256 + b) * 256 + c) * 256 + d
end

function Jpeg.rafPreview(input)
    if input.read(0, 16) ~= 'FUJIFILMCCD-RAW ' then
        error({ code = 'InvalidRaf', message = 'RAF のヘッダーが不正です。' }, 0)
    end
    local offset, size = big32(input.read(84, 4)), big32(input.read(88, 4))
    if offset < 92 or size < 4 then fail('RAF 内の JPEG の範囲が不正です。') end
    return input.slice(offset, size)
end

local function addChunk(chunks, payload)
    local header = #extendedId
    if #payload <= header + 40 then fail('拡張 XMP のヘッダーが途中で終わっています。') end
    local id = payload:sub(header + 1, header + 32):upper()
    local total = big32(payload:sub(header + 33, header + 36))
    local offset = big32(payload:sub(header + 37, header + 40))
    local bytes = payload:sub(header + 41)
    if not id:match('^%x+$') or total > xmp.maxBytes or offset + #bytes > total
        or chunks[offset] or chunks.id and (chunks.id ~= id or chunks.total ~= total) then
        fail('拡張 XMP の識別子・長さ・オフセットが不正です。')
    end
    chunks.id, chunks.total, chunks[offset] = id, total, bytes
    chunks.received = chunks.received + #bytes
    if chunks.received > total then fail('拡張 XMP の範囲が重複しています。') end
end

local function readPackets(packet, chunks, emit)
    local expected
    if packet then
        xmp.read(packet, function(key, value)
            if key == 'XMP-xmpNote:HasExtendedXMP' then expected = value:upper() end
            emit(key, value)
        end)
    end
    if not expected and not chunks.id then return end
    if expected ~= chunks.id or chunks.received ~= chunks.total then fail('拡張 XMP の対応またはサイズが不正です。') end
    local parts, offset = {}, 0
    while offset < chunks.total do
        local part = chunks[offset]
        if not part then fail('拡張 XMP の一部が欠落しています。') end
        parts[#parts + 1], offset = part, offset + #part
    end
    local extended = table.concat(parts)
    -- Adobe XMP Part 3 の HasExtendedXMP 識別子で、混在・破損を検出する。
    local actual = digest(extended)
    if #actual == 16 then actual = actual:gsub('.', function(c) return string.format('%02X', c:byte()) end) end
    if actual:upper() ~= expected then fail('拡張 XMP の識別子が内容と一致しません。') end
    xmp.read(extended, emit)
end

function Jpeg.read(input, emit)
    if input.read(0, 2) ~= '\255\216' then fail('JPEG の SOI がありません。') end
    local offset, chunks, packet, exif, frame = 2, { received = 0 }
    -- APP1 は SOS の前にある。画像データのデコードや、サムネイル内の再探索は行わない。
    for _ = 1, 4096 do
        if input.read(offset, 1) ~= '\255' then fail('JPEG マーカーの境界が不正です。') end
        repeat offset = offset + 1 until input.read(offset, 1) ~= '\255'
        local marker = input.read(offset, 1):byte()
        if marker == 0 or marker == 1 or marker >= 208 and marker <= 217 then
            fail('JPEG のヘッダーに不正なマーカーがあります。')
        end
        local a, b = input.read(offset + 1, 2):byte(1, 2)
        local length = a * 256 + b
        local payload = input.slice(offset + 3, length - 2)
        if marker == 225 then
            local head = payload.read(0, math.min(payload.size, #extendedId))
            if head:sub(1, 6) == 'Exif\0\0' then
                if exif then fail('JPEG に EXIF が重複しています。') end
                exif = true
                tiff.read(payload.slice(6, payload.size - 6), emit, false)
            elseif head:sub(1, #standardId) == standardId then
                if packet then fail('JPEG に標準 XMP が重複しています。') end
                packet = payload.read(#standardId, payload.size - #standardId)
            elseif head == extendedId then
                addChunk(chunks, payload.read(0, payload.size))
            end
        elseif marker >= 192 and marker <= 195 then
            if length < 11 or length ~= 8 + 3 * payload.read(5, 1):byte() then fail('JPEG のフレームが不正です。') end
            frame = true
        elseif marker == 218 then
            if not frame or length < 8 or length ~= 6 + 2 * payload.read(0, 1):byte()
                or offset + length + 3 >= input.size then fail('JPEG のフレームまたは SOS が不正です。') end
            readPackets(packet, chunks, emit)
            return
        end
        offset = offset + length + 1
    end
    fail('JPEG のセグメント数が上限を超えています。')
end
return Jpeg
