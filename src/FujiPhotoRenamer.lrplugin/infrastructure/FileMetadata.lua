local context = assert(...)
local files, paths, tasks = assert(context.fileUtils), assert(context.pathUtils), assert(context.tasks)
local tags, xmp = assert(context.tags), assert(context.xmp)
local jpeg, tiff = assert(context.jpeg), assert(context.tiff)
local Metadata = {}
local supported = { jpg = true, jpeg = true, raf = true, dng = true, xmp = true }

local function fail(code, message)
    error({ code = code, message = message }, 0)
end

-- オフセットは全形式で 0 始まり。RAW の画像本体を展開せず、必要な範囲だけを読む。
local function source(handle, size, canceled)
    local budget, operations = 32 * 1024 * 1024, 0
    local position, page = 0, ''
    local function read(offset, length)
        operations = operations + 1
        budget = budget - length
        if budget < 0 or operations > 50000 then fail('MetadataLimit', 'メタデータの読取上限を超えました。') end
        if operations % 256 == 0 and tasks.canYield and tasks.canYield() then tasks.yield() end
        if canceled and canceled() then fail('Canceled', 'キャンセルされました。') end
        if offset < position or offset + length > position + #page then
            local count = math.min(size - offset, math.max(8192, length))
            if handle:seek('set', offset) ~= offset then fail('SourceReadError', '読み取り位置を設定できません。') end
            position, page = offset, handle:read(count)
            if not page or #page ~= count then fail('SourceReadError', 'ファイルの一部を読み取れません。') end
        end
        return page:sub(offset - position + 1, offset - position + length)
    end
    local function view(start, bytes)
        local function check(offset, length)
            if offset < 0 or length < 0 or offset > bytes - length then
                fail('InvalidMetadata', 'メタデータが格納範囲を超えています。')
            end
        end
        return {
            size = bytes,
            read = function(offset, length)
                check(offset, length)
                return read(start + offset, length)
            end,
            slice = function(offset, length)
                check(offset, length)
                return view(start + offset, length)
            end,
        }
    end
    return view(0, size)
end

local function parse(inputPath, extension, handle, size, canceled)
    local input = source(handle, size, canceled)
    local values, warnings = {}, {}
    local function emit(tag, value)
        if values[tag] ~= nil and values[tag] ~= value then
            if tag == 'XMP-crs:CameraProfilesProfileName' or tag == 'XMP-exif:ISO' then
                if values[tag] ~= false then warnings[#warnings + 1] = tag .. ' の値が複数あるため採用しません。' end
                values[tag] = false
                return
            end
            fail('AmbiguousMetadata', '異なる値が重複しています：' .. tag)
        end
        values[tag] = value
    end
    if extension == 'xmp' then
        if size > xmp.maxBytes then fail('MetadataLimit', 'XMP が 16 MiB を超えています。') end
        xmp.read(input.read(0, size), emit)
    elseif extension == 'dng' then
        tiff.read(input, emit, true)
    else
        if extension == 'raf' then input = jpeg.rafPreview(input) end
        jpeg.read(input, emit)
    end
    if canceled and canceled() then fail('Canceled', 'キャンセルされました。') end
    return tags.resolve(values, inputPath, extension, warnings)
end

local function read(inputPath, canceled)
    if type(inputPath) ~= 'string' or inputPath:find('[%z\r\n]') or not paths.isAbsolute(inputPath) then
        fail('InvalidInputPath', '読み取り可能な絶対パスが必要です。')
    end
    local extension = paths.extension(inputPath):lower()
    if not supported[extension] then fail('UnsupportedInput', 'RAF / DNG / JPG / JPEG / XMP のみ読み取れます。') end
    if files.exists(inputPath) ~= 'file' or not files.isReadable(inputPath) then
        fail('InputUnreadable', '入力ファイルが存在しないか、読み取れません。')
    end
    local size = files.fileAttributes(inputPath).fileSize
    if type(size) ~= 'number' or size <= 0 or size ~= math.floor(size) or size > 9007199254740991 then
        fail('SourceReadError', '入力ファイルのサイズが不正です。')
    end
    local handle, message = io.open(inputPath, 'rb')
    if not handle then fail('InputUnreadable', tostring(message)) end
    local ok, result = tasks.pcall(parse, inputPath, extension, handle, size, canceled)
    local closed, closeError = handle:close()
    if not ok then error(result, 0) end
    if not closed then fail('SourceReadError', tostring(closeError)) end
    return result
end

function Metadata.readMetadata(inputPath, canceled)
    local ok, result = tasks.pcall(read, inputPath, canceled)
    if ok then return result end
    if type(result) == 'table' and result.code then return nil, result end
    return nil, { code = 'SourceReadError', message = 'メタデータを取得できません：' .. tostring(result) }
end

return Metadata
