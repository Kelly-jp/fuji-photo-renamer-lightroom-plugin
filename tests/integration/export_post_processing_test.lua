local count = 0
local function test(name, callback) callback(); count = count + 1; print('PASS ' .. name) end
local function harness(windows)
    local h = { existing = { ['/Applications/Editor.app'] = 'directory', ['C:/Editor.exe'] = 'file',
        ['/out/a.jpg'] = 'file', ['/out/b.jpg'] = 'file', ['/other/c.jpg'] = 'file',
        ["/Scripts/日本語 & test.COMMAND"] = 'file', ["/out/日本語 a'b;$.jpg"] = 'file',
        ['/fixture/user/Library/Application Support/Adobe/Lightroom'] = 'directory', ['C:/Windows/explorer.exe'] = 'file' },
        revealed = {}, created = {}, commandStatus = 0, home = '/fixture/user', systemRoot = 'C:/Windows' }
    h.processing = assert(loadfile('src/FujiPhotoRenamer.lrplugin/infrastructure/ExportPostProcessing.lua')) {
        fileUtils = { exists = function(path) return h.existing[path] end,
            createAllDirectories = function(path)
                h.created[#h.created + 1] = path
                if h.createFailure then return false, 'Permission denied' end
                if not h.createNoDirectory then h.existing[path] = 'directory' end
                return true
            end },
        pathUtils = { isAbsolute = function(path) return path:sub(1, 1) == '/' or path:match('^%a:/') end,
            child = function(parent, leaf) return parent .. '/' .. leaf end,
            getStandardFilePath = function(which) assert(which == 'home'); return h.home end,
            extension = function(path) return path:match('%.([^.]*)$') or '' end, parent = function(path) return path:match('^(.*)/[^/]+$') end },
        shell = { revealInShell = function(path) h.revealed[#h.revealed + 1] = path end,
            openFilesInApp = function(paths, application) h.opened, h.application = paths, application; if h.fail then error('Cannot open app') end end,
            openPathsViaCommandLine = function(paths, application, extraArgs)
                assert(extraArgs == nil, 'No shell/extra argument string')
                h.commandPaths, h.commandPath = paths, application
                if h.fail then error('Cannot execute command') end
                return h.commandStatus
            end },
        isWindows = windows == true, getEnvironment = function(name)
            if name == 'SystemRoot' then return h.systemRoot elseif name == 'WINDIR' then return h.windir elseif name == 'APPDATA' then return h.appData end
        end,
    }
    return h
end
test('none and empty results do not open anything', function()
    local h = harness(); h.processing.run('none', '', { '/out/a.jpg' }); h.processing.run('reveal', '', {})
    assert(not h.opened and #h.revealed == 0)
end)
test('reveals the first saved file once per folder', function()
    local h = harness(); h.processing.run('reveal', '', { '/out/a.jpg', '/out/b.jpg', '/other/c.jpg' })
    assert(#h.revealed == 2 and h.revealed[1] == '/out/a.jpg' and h.revealed[2] == '/other/c.jpg')
end)
for _, application in ipairs { '/Applications/Editor.app', 'C:/Editor.exe' } do
    test('opens unique saved paths with the chosen application: ' .. application, function()
        local h = harness(); h.processing.run('open_application', application, { '/out/a.jpg', '/out/a.jpg', '/out/b.jpg' })
        assert(h.application == application and #h.opened == 2 and h.opened[2] == '/out/b.jpg')
    end)
end
for _, application in ipairs { '', 'relative.exe', '/missing.app', '/folder', '/Applications/Bad\n.app' } do
    test('rejects an invalid application', function()
        local h = harness(); assert(not h.processing.validate('open_application', application)); assert(not h.opened)
    end)
end
test('rejects unknown actions', function() assert(not harness().processing.validate('unknown', '')) end)
test('rejects disappeared outputs before opening an application', function()
    local h = harness(); assert(not pcall(h.processing.run, 'open_application', '/Applications/Editor.app', { '/out/a.jpg', '/missing.jpg' }))
    assert(not h.opened)
end)
test('surfaces shell errors rather than reporting success', function()
    local h = harness(); h.fail = true
    assert(not pcall(h.processing.run, 'open_application', '/Applications/Editor.app', { '/out/a.jpg' }))
end)
local script = '/Scripts/日本語 & test.COMMAND'
local jpeg = "/out/日本語 a'b;$.jpg"
local root = '/fixture/user/Library/Application Support/Adobe/Lightroom'
local folder = root .. '/Export Actions'
test('macOS command gets each exact unique JPEG as a structured argument', function()
    local h = harness(); assert(h.processing.validate('open_application', script))
    h.processing.run('open_application', script, { jpeg, '/out/a.jpg', jpeg })
    assert(h.commandPath == script and #h.commandPaths == 2 and h.commandPaths[1] == jpeg and h.commandPaths[2] == '/out/a.jpg')
    assert(not h.opened and #h.revealed == 0)
end)
test('Windows never dispatches command files through the macOS command route', function()
    local h = harness(true)
    h.processing.run('open_application', script, { jpeg })
    assert(h.application == script and h.opened[1] == jpeg and not h.commandPath)
end)
test('command nonzero exit and absent return are errors without app fallback', function()
    for _, status in ipairs { 1, 7, 127, 1792, false } do
        local h = harness(); h.commandStatus = status
        local ok, err = pcall(h.processing.run, 'open_application', script, { jpeg })
        assert(not ok and err:find('SDK戻り値：' .. tostring(status), 1, true) and not h.opened and h.existing[jpeg] == 'file')
    end
    local h = harness(); h.commandStatus = nil
    assert(not pcall(h.processing.run, 'open_application', script, { jpeg }))
end)
test('command throws and never falls back to another launcher', function()
    local h = harness(); h.fail = true
    assert(not pcall(h.processing.run, 'open_application', script, { jpeg }))
    assert(not h.opened)
end)
test('command receives no empty or disappeared output paths', function()
    local h = harness(); h.processing.run('open_application', script, {})
    assert(not h.commandPath)
    assert(not pcall(h.processing.run, 'open_application', script, { jpeg, '/missing.jpg' }))
    assert(not h.commandPath)
    h.existing[script] = nil
    assert(not pcall(h.processing.run, 'open_application', script, { jpeg }))
    assert(not h.commandPath)
end)
test('folder entry can never be used as a saved export action', function()
    local h = harness(); assert(not h.processing.validate('<open-export-actions-folder>', ''))
    assert(not pcall(h.processing.run, '<open-export-actions-folder>', '', { jpeg }))
    assert(not h.commandPath and not h.opened and #h.created == 0)
end)
test('macOS opens an existing empty Export Actions folder, not its parent', function()
    local h = harness(); h.existing[folder] = 'directory'
    h.processing.openExportActionsFolder()
    assert(h.commandPath == '/usr/bin/open' and #h.commandPaths == 1 and h.commandPaths[1] == folder)
    assert(#h.created == 0 and #h.revealed == 0 and not h.opened)
end)
test('creates only the missing standard child folder and opens it', function()
    local h = harness(); h.processing.openExportActionsFolder()
    assert(#h.created == 1 and h.created[1] == folder and h.existing[folder] == 'directory')
    assert(h.commandPaths[1] == folder)
end)
test('refuses missing or unsafe Lightroom root without creating any directory', function()
    local h = harness()
    for _, root in ipairs { 'relative', '/missing', '/unsafe\npath' } do
        h.home = root; assert(not pcall(h.processing.openExportActionsFolder))
    end
    h.home = nil; assert(not pcall(h.processing.openExportActionsFolder))
    assert(#h.created == 0 and not h.commandPath)
end)
test('never replaces a same-named ordinary file', function()
    local h = harness(); h.existing[folder] = 'file'
    local ok = pcall(h.processing.openExportActionsFolder)
    assert(not ok and h.existing[folder] == 'file' and #h.created == 0 and not h.commandPath)
end)
test('folder creation failure and vanished folder do not launch anything', function()
    for _, option in ipairs { 'createFailure', 'createNoDirectory' } do
        local h = harness(); h[option] = true
        assert(not pcall(h.processing.openExportActionsFolder)); assert(not h.commandPath and not h.opened)
    end
end)
test('folder open nonzero exit or exception does not retry another launcher', function()
    local h = harness(); h.commandStatus = 1
    assert(not pcall(h.processing.openExportActionsFolder)); assert(not h.opened and #h.revealed == 0)
    h.commandStatus = 0; h.fail = true
    assert(not pcall(h.processing.openExportActionsFolder)); assert(not h.opened)
end)
test('Windows opens Export Actions with the system Explorer and one folder argument', function()
    local h = harness(true); h.appData = 'C:/Users/Test/AppData/Roaming'; local windowsRoot = h.appData .. '/Adobe/Lightroom'; h.existing[windowsRoot] = 'directory'
    h.processing.openExportActionsFolder()
    assert(h.application == 'C:/Windows/explorer.exe' and #h.opened == 1 and h.opened[1] == windowsRoot .. '/Export Actions')
    assert(not h.commandPath and #h.revealed == 0)
end)
local function windowsHarness()
    local h = harness(true); h.appData = 'D:/Redirected Roaming'; h.existing[h.appData .. '/Adobe/Lightroom'] = 'directory'; return h
end
test('Windows uses the roaming app-data directory and never guesses a missing path', function()
    local h = windowsHarness(); h.processing.openExportActionsFolder()
    assert(h.opened[1] == h.appData .. '/Adobe/Lightroom/Export Actions')
    h = windowsHarness(); h.appData = nil
    assert(not pcall(h.processing.openExportActionsFolder) and #h.created == 0 and not h.opened)
    h = windowsHarness(); h.appData = 'relative'
    assert(not pcall(h.processing.openExportActionsFolder) and #h.created == 0 and not h.opened)
end)
test('Windows Explorer path falls back to WINDIR but not a shell path', function()
    local h = windowsHarness(); h.systemRoot = nil; h.windir = 'C:/Windows'
    h.processing.openExportActionsFolder(); assert(h.application == 'C:/Windows/explorer.exe')
    h = windowsHarness(); h.systemRoot = nil; assert(not pcall(h.processing.openExportActionsFolder)); assert(not h.opened)
    h = windowsHarness(); h.systemRoot = 'relative'; assert(not pcall(h.processing.openExportActionsFolder)); assert(not h.opened)
    h = windowsHarness(); h.existing['C:/Windows/explorer.exe'] = nil
    assert(not pcall(h.processing.openExportActionsFolder)); assert(not h.opened)
end)
print(string.format('%d export-post-processing boundary tests passed.', count))
