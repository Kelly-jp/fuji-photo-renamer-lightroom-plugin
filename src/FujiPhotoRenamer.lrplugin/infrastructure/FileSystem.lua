local context = assert(..., 'FileSystem requires SDK and core dependencies')
local LrFileUtils, LrPathUtils = assert(context.fileUtils), assert(context.pathUtils)
local collisions = assert(context.collisions)
local FileSystem = {}

local function resolveOutputDirectory(destination, originalPath)
    local directory
    if destination.kind == 'sourceFolder' then
        directory = LrPathUtils.parent(originalPath)
    elseif destination.kind == 'specificFolder' then
        directory = destination.path
    elseif destination.kind == 'desktop' or destination.kind == 'documents'
        or destination.kind == 'home' or destination.kind == 'pictures' then
        directory = LrPathUtils.getStandardFilePath(destination.kind)
    else
        return nil, '対応していない保存先設定です：' .. tostring(destination.kind)
    end
    if type(directory) ~= 'string' or not LrPathUtils.isAbsolute(directory)
        or LrFileUtils.exists(directory) ~= 'directory' then
        return nil, '保存先フォルダーが存在しないか、絶対パスではありません。'
    end
    if destination.useSubfolder then
        local name = destination.subfolder
        if type(name) ~= 'string' or name == '' or name == '.' or name == '..'
            or name:find('[%c<>:"/\\|?*]') or name:find('[ .]$') then
            return nil, 'サブフォルダーにはパス区切りや禁止文字を含まないフォルダー名を指定してください。'
        end
        local deviceName = (name:match('^[^.]+') or name):gsub(' +$', ''):upper()
        if deviceName == 'CON' or deviceName == 'PRN' or deviceName == 'AUX' or deviceName == 'NUL'
            or deviceName:match('^COM[1-9]$') or deviceName:match('^LPT[1-9]$')
            or deviceName == 'COM¹' or deviceName == 'COM²' or deviceName == 'COM³'
            or deviceName == 'LPT¹' or deviceName == 'LPT²' or deviceName == 'LPT³' then
            return nil, 'サブフォルダーに予約名は使用できません。'
        end
        directory = LrPathUtils.child(directory, name)
        local existing = LrFileUtils.exists(directory)
        if existing and existing ~= 'directory' then
            return nil, 'サブフォルダーと同名のファイルが存在します。'
        end
    end
    return directory
end

function FileSystem.save(renderedPath, filename, destination, originalPath, sourcePaths, progress, session, measure)
    local directory, directoryError = resolveOutputDirectory(destination, originalPath)
    if not directory then return nil, directoryError end
    local renderPath = LrPathUtils.standardizePath(LrFileUtils.resolveAllAliases(renderedPath))
    local protected = { originalPath }
    for _, path in pairs(sourcePaths) do protected[#protected + 1] = path end
    for _, path in ipairs(protected) do
        local canonical = LrPathUtils.standardizePath(LrFileUtils.resolveAllAliases(path))
        if canonical:lower() == renderPath:lower() then return nil, 'レンダリング結果が入力画像と同じパスのため保存しません。' end
    end
    if progress:isCanceled() then return nil, '書き出しがキャンセルされました。' end
    if LrFileUtils.exists(directory) ~= 'directory' then
        if not destination.useSubfolder or LrFileUtils.exists(LrPathUtils.parent(directory)) ~= 'directory' then
            return nil, '保存先または親フォルダーが失われました。'
        end
        local created, message = LrFileUtils.createAllDirectories(directory)
        if not created or LrFileUtils.exists(directory) ~= 'directory' then return nil, 'サブフォルダーを作成できません：' .. tostring(message) end
    end
    session[directory] = session[directory] or { reserved = {}, nextByName = {} }
    local state = session[directory]
    local candidateAt, sequenceError = collisions.sequence(filename)
    if not candidateAt then return nil, sequenceError.code .. '：' .. sequenceError.message end
    local start = measure and measure.start()
    local first = state.nextByName[filename] or 0
    local externallyOccupied = false
    local skippedReserved = first > 0
    local function reserve(name, number)
        state.reserved[name] = true
        -- Only skip a contiguous prefix of names reserved in our own session.
        -- A previously existing external file may have been removed in the meantime.
        if not externallyOccupied then state.nextByName[filename] = number + 1 end
    end
    for number = first, 9999 do
        if progress:isCanceled() then return nil, '書き出しがキャンセルされました。' end
        local candidate, candidateError = candidateAt(number)
        if not candidate then return nil, candidateError.code .. '：' .. candidateError.message end
        if state.reserved[candidate.filename] then
            skippedReserved = true
        else
            local path = LrPathUtils.child(directory, candidate.filename)
            -- Ask the destination filesystem about every candidate; do not approximate Unicode equivalence in Lua.
            local existing = LrFileUtils.exists(path)
            if existing == 'file' and LrPathUtils.standardizePath(LrFileUtils.resolveAllAliases(path)) == renderPath then
                if measure then measure.finish('name_search', start) end
                -- The SDK may have rendered directly to the final name when using Export With Previous.
                reserve(candidate.filename, number)
                return path
            elseif existing then
                externallyOccupied = true
            else
                if measure then measure.finish('name_search', start) end
                -- Transfer only the validated SDK rendition. Copying would leave a second JPEG outside temp.
                local moveStart = measure and measure.start()
                local moved, message = LrFileUtils.move(renderedPath, path)
                if measure then measure.finish('move', moveStart) end
                if not moved then return nil, 'JPEG を保存できません：' .. path .. '\n' .. tostring(message or '原因不明') end
                reserve(candidate.filename, number)
                return path
            end
        end
    end
    local message = '衝突回避の候補数上限に達しました。'
    -- Preserve the original distinction between an exhausted resolver (some
    -- session reservations) and 10,000 unsuccessful external probes.
    return nil, (skippedReserved and 'CollisionLimitReached：' or '') .. message
end
return FileSystem
