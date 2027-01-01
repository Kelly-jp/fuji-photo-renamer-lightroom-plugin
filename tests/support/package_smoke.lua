-- Cross-platform smoke test for an extracted release. Only disposable fixtures live under work.
local plugin, work = assert(arg[1]), assert(arg[2])
local source, sidecar = work .. '/写真 1.jpg', work .. '/写真 1.xmp'
local render, output = work .. '/render.jpg', work .. '/output'
local function read(file)
    local f = assert(io.open(file, 'rb')); local bytes = assert(f:read('*a')); assert(f:close()); return bytes
end
local function write(file, bytes)
    local f = assert(io.open(file, 'wbx')); assert(f:write(bytes)); assert(f:close())
end
local function exists(file)
    if file == work or file == output then return 'directory' end
    local f = io.open(file, 'rb')
    if not f then return false end
    f:close(); return 'file'
end
local paths = {
    extension = function(p) return p:match('%.([^./]*)$') or '' end,
    parent = function(p) return p:match('^(.*)/[^/]+$') end,
    leafName = function(p) return p:match('[^/]+$') end,
    removeExtension = function(p) return (p:gsub('%.[^.]*$', '')) end,
    isAbsolute = function(p) return p:sub(1, 1) == '/' or p:match('^%a:/') ~= nil end,
    child = function(parent, child) return parent .. '/' .. child end,
    standardizePath = function(p) return p end,
    getStandardFilePath = function(key) assert(key == 'temp'); return work end,
}
local files = {
    exists = exists, isReadable = function(p) return exists(p) == 'file' end,
    resolveAllAliases = function(p) return p end,
    fileAttributes = function(p) return { fileSize = #read(p) } end,
    directoryEntries = function(folder)
        assert(folder == work)
        local entries, i = { source, sidecar, render }, 0
        return function() i = i + 1; return entries[i] end
    end,
    delete = function(p)
        assert(p == render or paths.parent(p) == work and paths.leafName(p):match('^fuji%-jumbf%-.+%.jpg$'))
        return os.remove(p)
    end,
    move = function(from, to)
        assert(paths.parent(from) == work and paths.parent(to) == output and not exists(to))
        assert(from == render or paths.leafName(from):match('^fuji%-jumbf%-.+%.jpg$'))
        return os.rename(from, to)
    end,
}
local function forbidden() error('unexpected process or UI') end
local captured = read(source)
local xml = assert(loadfile('tests/support/xml_dom.lua'))()
local domText = read(work .. '/dom.txt')
local sdk = {
    LrTasks = { pcall = pcall, execute = forbidden },
    LrDialogs = { message = forbidden }, LrShell = {}, LrBinding = {}, LrFunctionContext = {},
    LrView = { bind = function(key) return key end },
    LrPathUtils = paths, LrFileUtils = files,
    LrLogger = function() return { enable = function() end, warn = forbidden } end,
    LrXml = { parseXml = function(data)
        assert(data == read(sidecar)); return xml.fromText(domText)
    end },
    LrMD5 = { digest = forbidden },
}
_G._PLUGIN = { path = plugin }
_G.import = function(name) return assert(sdk[name], name) end
local info = assert(loadfile(plugin .. '/Info.lua'))()
assert(info.LrSdkVersion == 16.1 and info.LrSdkMinimumVersion == 11.0)
local provider = assert(loadfile(plugin .. '/' .. info.LrExportServiceProvider.file))()
local fixture = assert(loadfile('tests/support/jumbf_fixture.lua'))()
local sourcePhoto = { getRawMetadata = function(_, key) assert(key == 'path'); return source end }
local function export(clean)
    local props = { LR_export_destinationType = 'specificFolder', LR_export_destinationPathPrefix = output,
        fprTemplate = '{Camera}_{FilmSim}_{Original}', fprRemoveC2pa = clean, fprRawSearchMode = 'same_directory',
        fprExifToolPath = 'obsolete', fprMeasurePerformance = true }
    provider.updateExportSettings(props)
    write(render, fixture.add(captured, true))
    local failures = {}
    provider.processRenderedPhotos({}, {
        propertyTable = props, exportSession = { countRenditions = function() return 1 end },
        configureProgress = function() return { isCanceled = function() return false end, cancel = forbidden } end,
        renditions = function()
            return ipairs { {
                type = function() return 'LrExportRendition' end,
                photo = sourcePhoto, destinationPath = render, waitForRender = function() return true, render end,
                uploadFailed = function(_, reason) failures[#failures + 1] = reason end,
            } }
        end,
    })
    assert(#failures == 0, table.concat(failures, '\n'))
    assert(not exists(render))
end
export(false)
-- Exercise both line endings in the same integration test, regardless of the host.
local lfDom = domText:gsub('\r\n', '\n')
domText = domText == lfDom and lfDom:gsub('\n', '\r\n') or lfDom
export(true)
local base = output .. '/X-H2S_CLASSIC-Neg_写真-1'
assert(read(base .. '.jpg') == fixture.add(captured, true))
assert(read(base .. '_001.jpg') == captured)
assert(read(source) == captured)
print('PASS Lua-only package: JPEG, XMP, JUMBF, Unicode, collision, original bytes')
