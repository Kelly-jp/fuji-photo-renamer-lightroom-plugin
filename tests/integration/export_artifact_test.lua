-- SDK and binary reads are controlled doubles; no mutations reach real input files.
local handle = assert(io.open('fixtures/metadata/phase2-sample.jpg', 'rb'))
local jpeg = handle:read('*a'); assert(handle:close())
local fixture = assert(loadfile('tests/support/jumbf_fixture.lua'))()
local integrity = assert(loadfile('src/FujiPhotoRenamer.lrplugin/core/JpegIntegrity.lua'))()
local count = 0
local function equal(a, b) assert(a == b, tostring(a) .. ' ~= ' .. tostring(b)) end
local function test(name, callback) callback(); count = count + 1; print('PASS ' .. name) end
local function harness()
    local h = { data = { ['/source.jpg'] = jpeg, ['/source.RAF'] = 'RAW fixture',
        ['/source.xmp'] = 'XMP fixture', ['/render.jpg'] = fixture.add(jpeg) }, aliases = {}, sizes = {}, deleted = {} }
    h.original = '/source.jpg'
    local chunk = assert(loadfile('src/FujiPhotoRenamer.lrplugin/infrastructure/ExportArtifact.lua'))
    -- Reads are bounded in the production module. Test data stays entirely in this table.
    local environment = setmetatable({ io = { open = function(path, mode)
        if mode == 'wbx' then
            assert(path:match('^/work/fuji%-jumbf%-%d+%-%d+%-%d+%.jpg$'))
            h.output = path
            if h.race then h.data[path] = 'existing' end
            if h.data[path] then return nil, 'Already exists' end
            h.data[path] = ''
            return {
                write = function(_, data)
                    if h.writeException then error('disk error') end
                    if h.writeError then h.data[path] = 'partial'; return nil, 'disk full' end
                    h.data[path] = h.replace or data
                    return true
                end,
                close = function()
                    h.closed = true
                    if h.closeError then return nil, 'close failed' end
                    return true
                end,
            }
        end
        equal(mode, 'rb')
        if h.unreadable == path then return nil, 'Permission denied' end
        local data = h.data[path]
        if not data then return nil, 'Missing file' end
        return { read = function(_, bytes) return data:sub(1, bytes) end, close = function() return true end }
    end } }, { __index = _G })
    setfenv(chunk, environment)
    h.store = chunk { integrity = integrity, fileUtils = {
        resolveAllAliases = function(path) return h.aliases[path] or path end,
        exists = function(path)
            if path == '/work' or h.directory == path then return 'directory' end
            if h.collisions and path:match('^/work/fuji') then return 'file' end
            return h.data[path] and 'file' or false
        end,
        fileAttributes = function(path) return { fileSize = h.sizes[path] or #h.data[path] } end,
        delete = function(path)
            h.deleted[#h.deleted + 1] = path
            if h.deleteFailure then return false, 'Permission denied' end
            h.data[path] = nil; return true
        end,
    }, pathUtils = {
        getStandardFilePath = function(key) equal(key, 'temp'); return '/work' end,
        standardizePath = function(path) return path end,
        child = function(path, name) return path .. '/' .. name end,
        extension = function(path) return path:match('%.([^.]+)$') or '' end,
    } }
    h.rendition = { destinationPath = '/render.jpg', type = function() return 'LrExportRendition' end,
        photo = { getRawMetadata = function(_, key) equal(key, 'path'); return h.original end } }
    h.capture = function()
        return h.store.capture(h.rendition, '/render.jpg', '/source.jpg',
            { jpeg = '/source.jpg', raw = '/source.RAF', xmp = '/source.xmp' })
    end
    h.stage = function()
        local cap = assert(h.capture())
        local path = assert(h.store.prepare(cap)); equal(h.data[path], jpeg)
        return cap, path
    end
    return h
end
local function rejected(result, err, code)
    equal(result, nil); equal(err.code, code or 'ArtifactRejected')
end
test('only a verified owned render can be committed and source files stay unchanged', function()
    local h = harness(); local cap, path = h.stage()
    equal(assert(h.store.source(cap)), '/render.jpg')
    equal(assert(h.store.commitPath(cap)), path)
    equal(#h.deleted, 1); equal(h.deleted[1], '/render.jpg'); equal(h.data['/render.jpg'], nil)
    equal(h.data['/source.jpg'], jpeg); equal(h.data['/source.RAF'], 'RAW fixture'); equal(h.data['/source.xmp'], 'XMP fixture')
    equal(#h.store.release(cap), 0); equal(h.deleted[2], path); equal(h.data[path], nil)
    rejected(h.store.commitPath(cap))
end)
test('rejects a fabricated or forgotten capability', function()
    local h = harness(); rejected(h.store.source({}))
    local cap = assert(h.capture()); h.store.release(cap); rejected(h.store.prepare(cap))
    rejected(h.store.prepare({})); equal(#h.deleted, 0)
end)
for _, change in ipairs {
    function(h) h.rendition.type = function() return 'LrPhoto' end end,
    function(h) h.rendition.destinationPath = '/other.jpg' end,
    function(h) h.original = '/other.jpg' end,
    function(h) h.rendition.destinationPath = nil end,
} do
    test('rejects inconsistent SDK rendering identity', function()
        local h = harness(); change(h); rejected(h.capture()); equal(#h.deleted, 0)
    end)
end
for _, source in ipairs { '/source.jpg', '/source.RAF', '/source.xmp' } do
    test('rejects a render alias to protected input ' .. source, function()
        local h = harness(); h.aliases['/render.jpg'] = source
        rejected(h.capture()); equal(#h.deleted, 0)
    end)
end
for _, case in ipairs { { 'missing' }, { 'oversized' }, { 'unreadable' }, { 'malformed' } } do
    test('rejects ' .. case[1] .. ' render before deletion', function()
        local h = harness()
        if case[1] == 'missing' then h.data['/render.jpg'] = nil
        elseif case[1] == 'oversized' then h.sizes['/render.jpg'] = 64 * 1024 * 1024 + 1
        elseif case[1] == 'unreadable' then h.unreadable = '/render.jpg'
        else h.data['/render.jpg'] = 'broken' end
        local result, err = h.capture(); rejected(result, err, case[1] == 'malformed' and 'InvalidJpeg' or 'ArtifactRejected')
        equal(#h.deleted, 0)
    end)
end
test('refuses to overwrite an existing or concurrently created file', function()
    local h = harness(); h.collisions = true
    local cap = assert(h.capture()); rejected(h.store.prepare(cap)); equal(h.output, nil)
    h.collisions = false; h.race = true
    cap = assert(h.capture()); rejected(h.store.prepare(cap))
    equal(#h.store.release(cap), 0); equal(h.data[h.output], 'existing'); equal(#h.deleted, 0)
end)
for _, change in ipairs {
    function(h) h.data['/render.jpg'] = jpeg end,
    function(h) h.aliases['/render.jpg'] = '/new-render.jpg' end,
    function(h) h.original = '/render.jpg' end,
    function(h) h.aliases['/source.xmp'] = '/render.jpg' end,
    function(h) h.original = h.output end,
} do
    test('rechecks render and input references before committing', function()
        local h = harness(); local cap = h.stage(); change(h)
        rejected(h.store.commitPath(cap)); equal(#h.deleted, 0)
    end)
end
for _, source in ipairs { '/source.jpg', '/source.RAF', '/source.xmp', '/unowned.jpg' } do
    test('refuses to verify or clean a stage alias to ' .. source, function()
        local h = harness(); local cap, path = h.stage(); h.aliases[path] = source
        rejected(h.store.commitPath(cap)); equal(#h.store.release(cap), 1); equal(#h.deleted, 0)
    end)
end
test('refuses cleanup if the catalog begins referring to the work copy', function()
    local h = harness(); local cap, path = h.stage(); h.original = path
    equal(#h.store.release(cap), 1); equal(#h.deleted, 0)
end)
test('refuses cleanup when a protected sidecar resolves to the work copy', function()
    local h = harness(); local cap, path = h.stage(); h.aliases['/source.xmp'] = path
    rejected(h.store.commitPath(cap)); equal(#h.store.release(cap), 1); equal(#h.deleted, 0)
end)
for _, fault in ipairs { 'writeError', 'writeException', 'closeError' } do
    test('retains an uncertain output on ' .. fault, function()
        local h = harness(); h[fault] = true
        local cap = assert(h.capture()); rejected(h.store.prepare(cap)); equal(h.closed, true)
        rejected(h.store.commitPath(cap)); equal(#h.store.release(cap), 1); equal(#h.deleted, 0)
    end)
end
for _, replace in ipairs { jpeg .. 'trailing change', fixture.add(jpeg) } do
    test('rereads the newly created output to reject corruption or retained JUMBF', function()
        local h = harness(); h.replace = replace
        local cap = assert(h.capture()); rejected(h.store.prepare(cap))
        rejected(h.store.commitPath(cap)); equal(#h.store.release(cap), 1); equal(#h.deleted, 0)
    end)
end
test('rejects an unverified artifact and propagates deletion failure', function()
    local h = harness(); local cap = assert(h.capture()); rejected(h.store.commitPath(cap))
    assert(h.store.prepare(cap)); h.deleteFailure = true; rejected(h.store.commitPath(cap))
    assert(h.data['/render.jpg']); equal(#h.deleted, 1)
end)
test('revalidates processed output after successful verification', function()
    local h = harness(); local cap, path = h.stage()
    h.data[path] = fixture.add(jpeg)
    rejected(h.store.commitPath(cap)); equal(#h.store.release(cap), 1); equal(#h.deleted, 0)
end)
test('never deletes a directory substituted for the work file', function()
    local h = harness(); local cap, path = h.stage(); h.directory = path
    rejected(h.store.commitPath(cap)); equal(#h.store.release(cap), 1); equal(#h.deleted, 0)
end)
test('never deletes a new file at a path that was already moved', function()
    local h = harness(); local cap, path = h.stage(); assert(h.store.commitPath(cap))
    h.data[path] = 'unrelated'
    equal(#h.store.release(cap, true), 0); equal(#h.deleted, 1); equal(h.data[path], 'unrelated')
end)
test('cancellation before creation or before commit protects the SDK JPEG', function()
    local h = harness(); local cap = assert(h.capture())
    rejected(h.store.prepare(cap, function() return true end)); equal(h.output, nil)
    cap = h.stage(); rejected(h.store.commitPath(cap, function() return true end))
    equal(#h.deleted, 0); assert(h.data['/render.jpg'])
    equal(#h.store.release(cap), 0); equal(h.deleted[1], h.output)
end)
test('rejects reusing an artifact for another write', function()
    local h = harness(); local cap = h.stage()
    rejected(h.store.prepare(cap)); equal(#h.store.release(cap), 0)
end)
print(string.format('%d export-artifact boundary tests passed.', count))
