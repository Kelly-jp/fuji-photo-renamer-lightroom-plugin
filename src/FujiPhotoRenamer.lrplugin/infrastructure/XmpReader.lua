-- Lightroom の XML DOM は OS により空白・コメントの扱いが違う。配列位置に依存しない。
local xml = assert(..., 'XmpReader requires LrXml')
local Xmp = { maxBytes = 16 * 1024 * 1024 }
local namespaces = {
    ['adobe:ns:meta/'] = 'x',
    ['http://www.w3.org/1999/02/22-rdf-syntax-ns#'] = 'rdf',
    ['http://ns.adobe.com/tiff/1.0/'] = 'tiff',
    ['http://ns.adobe.com/exif/1.0/'] = 'exif',
    ['http://cipa.jp/exif/1.0/'] = 'exifEX',
    ['http://ns.adobe.com/camera-raw-settings/1.0/'] = 'crs',
    ['http://ns.adobe.com/photoshop/1.0/camera-profile'] = 'stCamera',
    ['http://ns.adobe.com/xmp/note/'] = 'xmpNote',
}
local properties = {
    ['tiff:Make'] = 'XMP-tiff:Make', ['tiff:Model'] = 'XMP-tiff:Model',
    ['exif:DateTimeOriginal'] = 'XMP-exif:DateTimeOriginal',
    ['exif:FocalLength'] = 'XMP-exif:FocalLength', ['exif:ISOSpeedRatings'] = 'XMP-exif:ISO',
    ['exifEX:LensMake'] = 'XMP-exifEX:LensMake', ['exifEX:LensModel'] = 'XMP-exifEX:LensModel',
    ['crs:LookName'] = 'XMP-crs:LookName', ['crs:CameraProfile'] = 'XMP-crs:CameraProfile',
    ['crs:CameraProfilesProfileName'] = 'XMP-crs:CameraProfilesProfileName',
    ['xmpNote:HasExtendedXMP'] = 'XMP-xmpNote:HasExtendedXMP',
}

local function qualified(name, namespace)
    local prefix = namespaces[namespace]
    if not prefix or type(name) ~= 'string' then return nil end
    return prefix .. ':' .. (name:match('([^:]+)$') or '')
end

local function fail(reason)
    error({ code = 'InvalidXmp', message = reason }, 0)
end

local function utf8(code)
    if code < 128 then return string.char(code) end
    local last = 128 + code % 64
    if code < 2048 then return string.char(192 + math.floor(code / 64), last) end
    local third = 128 + math.floor(code / 64) % 64
    if code < 65536 then return string.char(224 + math.floor(code / 4096), third, last) end
    return string.char(240 + math.floor(code / 262144), 128 + math.floor(code / 4096) % 64, third, last)
end

-- 古い JPEG には BOM のない UTF-16 の XMP もある。宣言と外部実体の検査前に復号する。
local function normalizeEncoding(packet)
    local first = packet:sub(1, 2)
    local little = first == '\255\254' or first == '<\0'
    local wide = little or first == '\254\255' or first == '\0<'
    if wide then
        if #packet % 2 ~= 0 then fail('UTF-16 の XMP が途中で終わっています。') end
        local high
        packet = packet:gsub('..', function(unit)
            local a, b = unit:byte(1, 2)
            local code = little and b * 256 + a or a * 256 + b
            if high then
                if code < 0xdc00 or code > 0xdfff then fail('UTF-16 のサロゲートペアが不正です。') end
                code = 0x10000 + (high - 0xd800) * 1024 + code - 0xdc00
                high = nil
            elseif code >= 0xd800 and code <= 0xdbff then
                high = code
                return ''
            elseif code >= 0xdc00 and code <= 0xdfff then
                fail('UTF-16 のサロゲートペアが不正です。')
            end
            return utf8(code)
        end)
        if high then fail('UTF-16 のサロゲートペアが途中で終わっています。') end
    end
    if packet:sub(1, 3) == '\239\187\191' then packet = packet:sub(4) end
    if wide then
        packet = packet:gsub('^(<%?xml%s+[^?]-encoding%s*=%s*["\'])[Uu][Tt][Ff]%-16[%a]*', '%1UTF-8', 1)
    end
    -- 一部の旧式パケットでは begin の BOM が SUB に置換されている。本文の制御文字は許可しない。
    return (packet:gsub('^(<%?xpacket%s+begin=)(["\'])\026%2', '%1%2%2', 1))
end

local function store(emit, tag, text)
    if type(text) ~= 'string' or not text:find('%S') then return end
    if #text > 65536 then fail('XMP の項目が長すぎます。') end
    if tag == 'XMP-exif:DateTimeOriginal' then
        -- 既存の EXIF 形式に統一し、時差・小数秒は原文のまま保持する。
        text = text:gsub('^(%d%d%d%d)%-(%d%d)%-(%d%d)T', '%1:%2:%3 ')
    elseif tag == 'XMP-exif:FocalLength' then
        local a, b = text:match('^%s*(%d+)/(%d+)%s*$')
        if a then
            if tonumber(b) == 0 then fail('XMP の焦点距離の分母が 0 です。') end
            text = tonumber(a) / tonumber(b)
        end
    end
    emit(tag, text)
end

local containers = { ['rdf:Seq'] = true, ['rdf:Bag'] = true, ['rdf:Alt'] = true, ['rdf:li'] = true,
    ['rdf:Description'] = true, ['rdf:value'] = true }
local function property(scope, key)
    if scope == 'main' then return properties[key] end
    if scope == 'look' and key == 'crs:Name' then return 'XMP-crs:LookName' end
    if scope == 'profiles' and key == 'stCamera:ProfileName' then return 'XMP-crs:CameraProfilesProfileName' end
end

function Xmp.read(packet, emit)
    if #packet > Xmp.maxBytes then fail('XMP が 16 MiB を超えています。') end
    packet = normalizeEncoding(packet)
    if #packet > Xmp.maxBytes then fail('復号後の XMP が 16 MiB を超えています。') end
    -- Plain search avoids Lua pattern matching across every byte of a large XMP.
    local zero = packet:find('\0', 1, true)
    local embeddedZero = zero and packet:find('[^%z]', zero)
    if zero and not embeddedZero then packet = packet:sub(1, zero - 1) end
    -- 外部実体・エンティティ展開を DOM へ渡さない。
    if embeddedZero or packet:find('<!DOCTYPE', 1, true) or packet:find('<!ENTITY', 1, true) then
        fail('DTD、実体宣言、NUL を含む XMP は読み取れません。')
    end
    local ok, root = pcall(xml.parseXml, packet)
    if not ok or not root then fail('XMP の XML を解析できません。') end
    local budget, foundRdf = 100000, false
    local function visit(node, scope, tag, depth)
        budget = budget - 1
        if budget < 0 or depth > 32 then fail('XMP の構造が複雑すぎます。') end
        if node:type() ~= 'element' then return end
        local key = qualified(node:name())
        if scope == 'root' and (key == 'x:xmpmeta' or key == 'x:xapmeta') then
            scope = 'packet'
        elseif (scope == 'root' or scope == 'packet') and key == 'rdf:RDF' then
            foundRdf, scope = true, 'rdf'
        elseif scope == 'rdf' and key == 'rdf:Description' then
            scope = 'main'
        elseif scope == 'main' and key == 'crs:Look' then
            scope = 'look'
        elseif scope == 'main' and key == 'crs:CameraProfiles' then
            scope = 'profiles'
        elseif (scope == 'look' or scope == 'profiles' or scope == 'value') and containers[key] then
            -- RDF の構造化プロパティをたどる。別の現像履歴やマスク内部には降りない。
        else
            tag = property(scope, key)
            if not tag then return end
            scope = 'value'
        end
        if scope == 'main' or scope == 'look' or scope == 'profiles' then
            for name, attr in pairs(node:attributes() or {}) do
                local field = property(scope, qualified(attr.name or name, attr.namespace))
                if field then store(emit, field, attr.value) end
            end
        end
        local hasElements = false
        for i = 1, node:childCount() do
            local child = node:childAtIndex(i)
            if child:type() == 'element' then
                hasElements = true
                visit(child, scope, tag, depth + 1)
            end
        end
        if tag and not hasElements then store(emit, tag, node:text()) end
    end
    visit(root, 'root', nil, 1)
    if not foundRdf then fail('XMP の RDF 名前空間またはルートを認識できません。') end
end

return Xmp
