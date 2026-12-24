local context = assert(..., 'ExportArtifact requires SDK and JPEG dependencies')
local files, paths, integrity = assert(context.fileUtils), assert(context.pathUtils), assert(context.integrity)
local Store, records = {}, setmetatable({}, { __mode = 'k' })
local maxBytes = 64 * 1024 * 1024
local function failure(message) return nil, { code = 'ArtifactRejected', message = message } end
local function canonical(path) return paths.standardizePath(files.resolveAllAliases(path)) end
local function readJpeg(path)
    if files.exists(path) ~= 'file' then return failure('生成 JPEG がありません。') end
    local size = files.fileAttributes(path).fileSize
    if type(size) ~= 'number' or size < 1 or size > maxBytes then return failure('JPEG が検証可能な上限 64 MiB を超えています。') end
    local handle, message = io.open(path, 'rb')
    if not handle then return failure(tostring(message)) end
    local data = handle:read(size + 1)
    local closed, closeError = handle:close()
    if not closed then return failure(tostring(closeError)) end
    if not data or #data ~= size then return failure('JPEG の読み取りサイズが不正です。') end
    return data
end
function Store.capture(rendition, renderedPath, originalPath, sourcePaths)
    if rendition:type() ~= 'LrExportRendition' or type(rendition.destinationPath) ~= 'string'
        or canonical(rendition.destinationPath) ~= canonical(renderedPath)
        or canonical(rendition.photo:getRawMetadata('path')) ~= canonical(originalPath) then
        return failure('SDK のレンダリング由来を確認できません。')
    end
    local extension = paths.extension(renderedPath):lower()
    if extension ~= 'jpg' and extension ~= 'jpeg' then return failure('JPEG 以外は処理しません。') end
    local protected = { originalPath }
    for _, path in pairs(sourcePaths) do protected[#protected + 1] = path end
    local actual = canonical(renderedPath)
    for _, path in ipairs(protected) do
        if canonical(path):lower() == actual:lower() then return failure('入力画像と生成 JPEG が同じです。') end
    end
    local data, readError = readJpeg(renderedPath)
    if not data then return nil, readError end
    local jpeg, jpegError = integrity.inspect(data)
    if not jpeg then return nil, jpegError end
    local cap = {}
    records[cap] = { path = renderedPath, canonical = actual, before = data, expected = jpeg.withoutJumbf,
        original = canonical(originalPath), protected = protected, photo = rendition.photo }
    return cap
end
function Store.source(cap)
    local record = records[cap]
    if not record then return failure('所有する書き出し artifact が必要です。') end
    local currentOriginal = record.photo:getRawMetadata('path')
    if type(currentOriginal) ~= 'string' or canonical(currentOriginal) ~= record.original
        or canonical(currentOriginal):lower() == record.canonical:lower() then
        return failure('カタログ元画像への参照を拒否します。')
    end
    if canonical(record.path) ~= record.canonical then return failure('生成 JPEG の参照先が変わりました。') end
    for _, path in ipairs(record.protected) do
        if canonical(path):lower() == record.canonical:lower() then return failure('入力画像への参照を拒否します。') end
    end
    local data, err = readJpeg(record.path)
    if not data then return nil, err end
    if data ~= record.before then return failure('処理中に生成 JPEG が変更されました。') end
    return record.path
end

local function safeOutput(record)
    if not record.output or files.exists(record.output) ~= 'file'
        or canonical(record.output) ~= record.outputCanonical
        or record.outputCanonical:lower() == record.canonical:lower() then return false end
    local current = record.photo:getRawMetadata('path')
    if type(current) ~= 'string' or canonical(current):lower() == record.outputCanonical:lower() then return false end
    for _, path in ipairs(record.protected) do
        if canonical(path):lower() == record.outputCanonical:lower() then return false end
    end
    return true
end

-- 呼び出し元に書き込み先を指定させない。新規作成に成功したファイルだけ所有する。
local function createOutput(record)
    local root = paths.getStandardFilePath('temp')
    if not root or files.exists(root) ~= 'directory' then return failure('作業フォルダーがありません。') end
    local parent = canonical(root)
    for _ = 1, 10 do
        local name = string.format('fuji-jumbf-%d-%d-%d.jpg', os.time(), math.random(1, 1000000000), math.random(1, 1000000000))
        local path = paths.child(root, name)
        if not files.exists(path) then
            local output = paths.child(parent, name)
            if output:lower() == record.canonical:lower() then return failure('生成 JPEG と同じ作業パスです。') end
            for _, protected in ipairs(record.protected) do
                if canonical(protected):lower() == output:lower() then return failure('入力と同じ作業パスです。') end
            end
            -- C11 の排他作成。作成失敗時に通常の上書きモードへ切り替えない。
            local handle, message = io.open(path, 'wbx')
            if not handle then return failure('作業 JPEG を新規作成できません：' .. tostring(message)) end
            record.output, record.outputCanonical = path, output
            local ok, written, writeError = pcall(handle.write, handle, record.expected)
            local closed, closeError = handle:close()
            if not ok or not written or not closed then
                return failure('作業 JPEG の書き込みに失敗しました：' .. tostring(not ok and written or writeError or closeError))
            end
            record.written = true
            return path
        end
    end
    return failure('固有の作業パスを確保できません。')
end

local function checkOutput(record)
    if not record.written or not safeOutput(record) then return failure('作業コピーの参照先を確認できません。') end
    local data, err = readJpeg(record.output)
    if not data then return nil, err end
    if data ~= record.expected then return failure('処理中に作業 JPEG が変更されました。') end
    return data
end

function Store.prepare(cap, isCanceled)
    local record = records[cap]
    if not record or record.started then return failure('未使用の書き出し artifact が必要です。') end
    record.started = true
    local source, err = Store.source(cap)
    if not source then return nil, err end
    if isCanceled and isCanceled() then return failure('書き出しがキャンセルされました。') end
    local path, createError = createOutput(record)
    if not path then return nil, createError end
    local data, readError = checkOutput(record)
    if not data then return nil, readError end
    local verified, verificationError = integrity.verifyRemoval(record.before, data)
    if not verified then return nil, verificationError end
    record.verified = true
    return path, verified
end

function Store.commitPath(cap, isCanceled)
    local record = records[cap]
    if not record or not record.verified then return failure('未検証の artifact は保存できません。') end
    record.verified = false
    local data, err = checkOutput(record)
    if not data then return nil, err end
    local source, sourceError = Store.source(cap)
    if not source then return nil, sourceError end
    if isCanceled and isCanceled() then return failure('書き出しがキャンセルされました。') end
    -- 所有・内容と保護対象を再照合した今回の SDK 生成ファイルだけを取り除く。
    local removed, message = files.delete(record.path)
    if not removed then return failure('SDK 生成 JPEG の転送準備に失敗しました：' .. tostring(message)) end
    return record.output
end

function Store.release(cap, moved)
    local record = records[cap]
    records[cap] = nil
    if not record or moved or not record.output or not files.exists(record.output) then return {} end
    -- 途中失敗・参照先変更・外部の差し替え時には、所有を推測して削除しない。
    local data, err = checkOutput(record)
    if not data then return { err.message .. ' 清掃せず保持します：' .. record.output } end
    local removed, message = files.delete(record.output)
    if not removed then return { '作業 JPEG の清掃に失敗しました：' .. tostring(message) } end
    return {}
end
return Store
