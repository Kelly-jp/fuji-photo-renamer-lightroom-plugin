-- Lua 5.1 CPU microbenchmarks with deterministic SDK doubles. Run from repository root.
local root = 'src/FujiPhotoRenamer.lrplugin/'
local function loadModule(path, dependencies) return assert(loadfile(root .. path .. '.lua'))(dependencies) end
local function pathUtils()
    return {
        extension = function(path) return path:match('%.([^./]+)$') or '' end,
        isAbsolute = function(path) return path:sub(1, 1) == '/' end,
        child = function(folder, name) return folder .. '/' .. name end,
        leafName = function(path) return path:match('[^/]+$') end,
        removeExtension = function(path) return (path:gsub('%.[^.]*$', '')) end,
        parent = function(path) return path:match('(.+)/[^/]+$') end,
        standardizePath = function(path) return path end,
    }
end

local function scanner(stems, photos)
    local files, entries, scans = {}, {}, 0
    for i = 1, stems do
        local stem = ('/photos/DSCF%05d'):format(i)
        for _, ext in ipairs { 'JPG', 'RAF', 'XMP' } do
            local path = stem .. '.' .. ext
            files[path] = 'file'; entries[#entries + 1] = path
        end
    end
    files['/photos'] = 'directory'
    local sdk = {
        exists = function(path) return files[path] end,
        isReadable = function() return true end,
        resolveAllAliases = function(path) return path end,
        directoryEntries = function()
            scans = scans + 1
            local i = 0
            return function() i = i + 1; return entries[i] end
        end,
    }
    local resolver = loadModule('infrastructure/MetadataSourceResolver',
        { fileUtils = sdk, pathUtils = pathUtils(), tasks = { pcall = pcall } })
    collectgarbage('collect')
    local start = os.clock()
    for i = 1, photos do
        local stem = ('/photos/DSCF%05d'):format(i)
        local value = assert(resolver.resolve(stem .. '.RAF', 'same_directory'))
        assert(value.raw == stem .. '.RAF' and value.jpeg == stem .. '.JPG' and value.xmp == stem .. '.XMP')
    end
    return os.clock() - start, string.format('scans=%d entries=%d', scans, scans * #entries)
end

local function save(photos, existing, distinct)
    local sanitizer = loadModule('core/FilenameSanitizer')
    local collisions = loadModule('core/CollisionResolver', { sanitizer = sanitizer })
    local disk, probes = { ['/out'] = 'directory' }, 0
    for i = 0, existing - 1 do
        disk['/out/' .. (i == 0 and 'same' or ('same_%03d'):format(i)) .. '.jpg'] = 'file'
    end
    local sdk = {
        exists = function(path)
            if path:sub(1, 5) == '/out/' then probes = probes + 1 end
            return disk[path]
        end,
        resolveAllAliases = function(path) return path end,
        move = function(_, destination) assert(not disk[destination]); disk[destination] = 'file'; return true end,
    }
    local fs = loadModule('infrastructure/FileSystem', { fileUtils = sdk, pathUtils = pathUtils(), collisions = collisions })
    local session = {}
    collectgarbage('collect')
    local start = os.clock()
    for i = 1, photos do
        local raw = '/input/' .. i .. '.raf'
        local result = assert(fs.save('/temp/' .. i .. '.jpg', distinct and i .. '.jpg' or 'same.jpg',
            { kind = 'specificFolder', path = '/out' }, raw, { raw = raw }, { isCanceled = function() return false end }, session))
        local name = distinct and tostring(i) or (existing + i == 1 and 'same' or ('same_%03d'):format(existing + i - 1))
        assert(result == '/out/' .. name .. '.jpg')
    end
    return os.clock() - start, string.format('probes=%d', probes)
end

local function entry(case, photos)
    local harness = assert(loadfile('tests/support/export_harness.lua'))()
    local options = { repeatCount = photos }
    if case == 'unique' then
        options.originalPaths = {}
        for i = 1, photos do options.originalPaths[i] = ('/original/DSCF%05d.RAF'):format(i) end
    elseif case == 'FilmSim' then
        options.renderTag, options.renderFilm = 'XMP-crs:LookName', 'FORTE_CHROME'
    end
    local h = harness(options)
    h.settings.fprTemplate = case == 'FilmSim' and '{FilmSim}_{Original}' or '{Original}'
    collectgarbage('collect')
    local start = os.clock()
    h.run()
    local elapsed = os.clock() - start
    assert(#h.errors == 0 and #h.copies == photos)
    return elapsed, string.format('waits=%d scans=%d fileReads=%d renderReads=%d last=%s',
        h.waits, h.reads, h.fileReads or 0, h.renderReads or 0, h.copies[photos][2])
end

local function xmpScan(mebibytes)
    local rootNode = {
        type = function() return 'element' end,
        name = function() return 'RDF', 'http://www.w3.org/1999/02/22-rdf-syntax-ns#' end,
        childCount = function() return 0 end,
    }
    local fixture = '<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"></rdf:RDF>'
    local packet = fixture .. string.rep(' ', mebibytes * 1024 * 1024 - #fixture)
    local actual = 0
    local xmp = loadModule('infrastructure/XmpReader', { parseXml = function(value)
        assert(value == packet); actual = actual + 1; return rootNode
    end })
    collectgarbage('collect')
    local start = os.clock()
    for _ = 1, 3 do xmp.read(packet, function() error('Unexpected property') end) end
    assert(actual == 3)
    return os.clock() - start, string.format('packet_bytes=%d reads=%d DOM=stub', #packet, actual)
end

local function measure(label, run)
    local timings, metrics = {}
    for i = 1, 3 do timings[i], metrics = run() end
    table.sort(timings)
    print(string.format('%s | cpu_s=%.5f [%.5f, %.5f] | %s', label, timings[2], timings[1], timings[3], metrics))
    io.stdout:flush()
end

for _, condition in ipairs { { 100, 100 }, { 1000, 100 }, { 1000, 300 } } do
    measure(string.format('scan directory=%d photos=%d', condition[1] * 3, condition[2]),
        function() return scanner(unpack(condition)) end)
end
for _, condition in ipairs { { 100, 0, true }, { 500, 0, true }, { 1000, 0, true },
    { 100, 0, false }, { 500, 0, false }, { 1, 100, false }, { 1, 500, false } } do
    measure(string.format('save photos=%d existing=%d distinct=%s', condition[1], condition[2], tostring(condition[3])),
        function() return save(unpack(condition)) end)
end
for _, case in ipairs { 'unique', 'same', 'FilmSim' } do
    measure('entry ' .. case .. ' photos=500', function() return entry(case, 500) end)
end
for _, size in ipairs { 1, 16 } do
    measure('XMP safety scan MiB=' .. size, function() return xmpScan(size) end)
end
