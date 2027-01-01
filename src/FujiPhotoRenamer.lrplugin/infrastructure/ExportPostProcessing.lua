local context = assert(..., 'ExportPostProcessing requires SDK dependencies')
local files, paths, shell = assert(context.fileUtils), assert(context.pathUtils), assert(context.shell)
local Processing = {}
local isWindows = context.isWindows == true

local function safeAbsolute(path)
    return type(path) == 'string' and not path:find('[%z\r\n]') and paths.isAbsolute(path)
end

-- SDK headings document openPathsViaCommandLine (since 3.0); unlike the
-- application-opening API it returns an SDK process status. macOS may
-- return an encoded wait status rather than the script's exit code. Pass each file
-- as a distinct argument, never construct a shell command or chmod a script.
local function runCommand(application, arguments)
    if type(shell.openPathsViaCommandLine) ~= 'function' then
        error('このLightroomではコマンドを実行できません。')
    end
    local status = shell.openPathsViaCommandLine(arguments, application)
    if status ~= 0 then error('コマンドの実行に失敗しました（SDK戻り値：' .. tostring(status) .. '）。') end
end

-- This is an immediate UI operation, not an export action. Create only the
-- standard child directory on explicit selection; never scan or run its files.
function Processing.openExportActionsFolder()
    -- Adobe documents these platform locations explicitly. appPrefs only
    -- promises a Lightroom preferences root, not this specific folder.
    local root
    if isWindows then
        root = context.getEnvironment and context.getEnvironment('APPDATA')
        if not safeAbsolute(root) then error('Lightroomの設定フォルダーを特定できません。') end
    else
        root = paths.getStandardFilePath('home')
        if not safeAbsolute(root) then error('Lightroomの設定フォルダーを特定できません。') end
        root = paths.child(paths.child(root, 'Library'), 'Application Support')
    end
    root = paths.child(paths.child(root, 'Adobe'), 'Lightroom')
    if files.exists(root) ~= 'directory' then error('Lightroomの設定フォルダーが見つかりません。') end
    local folder = paths.child(root, 'Export Actions')
    local kind = files.exists(folder)
    if kind and kind ~= 'directory' then error('Export Actionsと同じ名前のファイルが存在します。') end
    if not kind then
        local ok, message = files.createAllDirectories(folder)
        if not ok or files.exists(folder) ~= 'directory' then
            error('Export Actionsフォルダーを作成できません：' .. tostring(message or '原因不明'))
        end
    end
    -- revealInShell highlights an item, not the contents of an empty folder.
    -- On Windows Explorer is itself the application receiving the folder path.
    if isWindows then
        local getEnvironment = context.getEnvironment
        local systemRoot = getEnvironment and (getEnvironment('SystemRoot') or getEnvironment('WINDIR'))
        if not safeAbsolute(systemRoot) then error('エクスプローラーの場所を取得できません。') end
        local explorer = paths.child(systemRoot, 'explorer.exe')
        if files.exists(explorer) ~= 'file' then error('エクスプローラーが見つかりません。') end
        shell.openFilesInApp({ folder }, explorer)
    else
        runCommand('/usr/bin/open', { folder })
    end
end
function Processing.validate(action, application)
    if application ~= nil and type(application) ~= 'string' then return nil, 'アプリケーションのパスは文字列で指定してください。' end
    if action == nil or action == 'none' or action == 'reveal' then return true end
    if action ~= 'open_application' then return nil, '書き出し後の処理を選択してください。' end
    if not safeAbsolute(application) then
        return nil, '書き出し後に開くアプリケーションの絶対パスを指定してください。'
    end
    local kind = files.exists(application)
    if kind ~= 'file' and not (kind == 'directory' and paths.extension(application):lower() == 'app') then
        return nil, '指定したアプリケーションが見つかりません。'
    end
    return true
end

function Processing.run(action, application, savedPaths)
    local valid, message = Processing.validate(action, application)
    if not valid then error(message) end
    if not action or action == 'none' or #savedPaths == 0 then return end
    local unique, seen = {}, {}
    for _, filename in ipairs(savedPaths) do
        if not safeAbsolute(filename) or files.exists(filename) ~= 'file' then
            error('後処理に渡す最終JPEGが見つかりません。')
        end
        if not seen[filename] then unique[#unique + 1] = filename; seen[filename] = true end
    end
    if action == 'open_application' then
        if not isWindows and paths.extension(application):lower() == 'command' then
            runCommand(application, unique)
        else
            shell.openFilesInApp(unique, application)
        end
    else
        local folders = {}
        for _, filename in ipairs(unique) do
            local parent = paths.parent(filename)
            if not folders[parent] then shell.revealInShell(filename); folders[parent] = true end
        end
    end
end
return Processing
