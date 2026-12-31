-- Assert work bounds rather than machine-dependent elapsed-time thresholds.
local root = 'src/FujiPhotoRenamer.lrplugin/'
local function loadModule(path, dependencies) return assert(loadfile(root .. path .. '.lua'))(dependencies) end
local count = 0
local function equal(actual, expected) assert(actual == expected, tostring(actual) .. ' ~= ' .. tostring(expected)) end
local function test(name, callback) callback(); count = count + 1; print('PASS ' .. name) end
local function fileSystem(insensitive)
    local files, stats, session = {}, { probes = 0, sanitizes = 0, moves = 0 }, {}
    local sanitizer = loadModule('core/FilenameSanitizer')
    local originalSanitize = sanitizer.sanitize
    sanitizer.sanitize = function(...) stats.sanitizes = stats.sanitizes + 1; return originalSanitize(...) end
    local function key(path) return insensitive and path:lower() or path end
    files['/out'] = 'directory'
    local sdk = {
        exists = function(path)
            if path:sub(1, 5) == '/out/' then stats.probes = stats.probes + 1 end
            return files[key(path)]
        end,
        resolveAllAliases = function(path) return path end,
        move = function(_, target)
            stats.moves = stats.moves + 1
            assert(not files[key(target)], 'Overwrite')
            if stats.failMove then return false, 'Destination exists' end
            files[key(target)] = 'file'; return true
        end,
    }
    local paths = {
        isAbsolute = function(path) return path:sub(1, 1) == '/' end,
        parent = function(path) return path:match('^(.*)/[^/]+$') end,
        child = function(parent, leaf) return parent .. '/' .. leaf end,
        standardizePath = function(path) return path end,
    }
    local fs = loadModule('infrastructure/FileSystem', { fileUtils = sdk, pathUtils = paths,
        collisions = loadModule('core/CollisionResolver', { sanitizer = sanitizer }) })
    local progress = { isCanceled = function() return stats.canceled end }
    local function save(name)
        return fs.save('/temp/render.jpg', name, { kind = 'specificFolder', path = '/out' },
            '/input/source.RAF', { raw = '/input/source.RAF' }, progress, session)
    end
    return files, stats, save
end

test('500 existing collision candidates are tested once each, not regenerated', function()
    local files, stats, save = fileSystem(false)
    files['/out/DSCF.jpg'] = 'file'
    for i = 1, 499 do files[string.format('/out/DSCF_%03d.jpg', i)] = 'file' end
    equal(save('DSCF.jpg'), '/out/DSCF_500.jpg')
    equal(stats.probes, 501); equal(stats.sanitizes, 501); equal(stats.moves, 1)
end)

test('the per-session index avoids previous reserved names across 1000 renditions', function()
    local _, stats, save = fileSystem(false)
    for i = 1, 1000 do
        equal(save('DSCF.jpg'), i == 1 and '/out/DSCF.jpg' or string.format('/out/DSCF_%03d.jpg', i - 1))
    end
    equal(stats.probes, 1000); assert(stats.sanitizes <= 2000); equal(stats.moves, 1000)
end)

test('1000 distinct names require only one sanitizer and probe each', function()
    local _, stats, save = fileSystem(false)
    for i = 1, 1000 do equal(save('DSCF' .. i .. '.jpg'), '/out/DSCF' .. i .. '.jpg') end
    equal(stats.probes, 1000); equal(stats.sanitizes, 1000); equal(stats.moves, 1000)
end)

test('external occupation is not cached after an output is saved', function()
    local files, _, save = fileSystem(false)
    files['/out/DSCF.jpg'] = 'directory'
    equal(save('DSCF.jpg'), '/out/DSCF_001.jpg')
    files['/out/DSCF.jpg'] = nil
    equal(save('DSCF.jpg'), '/out/DSCF.jpg')
    files['/out/DSCF_001.jpg'] = nil
    -- Names allocated by this session remain reserved even if deleted afterwards.
    equal(save('DSCF.jpg'), '/out/DSCF_002.jpg')
end)

test('names with overlapping suffixes and case variants use actual filesystem semantics', function()
    local files, _, save = fileSystem(true)
    files['/out/雪.jpg'] = 'file'
    equal(save('雪_001.jpg'), '/out/雪_001.jpg')
    equal(save('雪.jpg'), '/out/雪_002.jpg')
    equal(save('DSCF.jpg'), '/out/DSCF.jpg')
    equal(save('dscf.jpg'), '/out/dscf_001.jpg')
end)

test('failure or cancellation never reserves a name that was not saved', function()
    local _, stats, save = fileSystem(false)
    stats.failMove = true; equal(save('DSCF.jpg'), nil)
    stats.failMove = false; stats.canceled = true; equal(save('DSCF.jpg'), nil)
    stats.canceled = false; equal(save('DSCF.jpg'), '/out/DSCF.jpg')
end)

test('reservation exhaustion retains the original diagnostic code', function()
    local _, stats, save = fileSystem(false)
    for i = 1, 10000 do assert(save('DSCF.jpg')) end
    local path, message = save('DSCF.jpg')
    equal(path, nil); equal(message, 'CollisionLimitReached：衝突回避の候補数上限に達しました。')
    equal(stats.probes, 10000)
end)

test('all external collisions retain the original diagnostic message', function()
    local files, stats, save = fileSystem(false)
    files['/out/DSCF.jpg'] = 'file'
    for i = 1, 9999 do files[string.format('/out/DSCF_%03d.jpg', i)] = 'file' end
    local path, message = save('DSCF.jpg')
    equal(path, nil); equal(message, '衝突回避の候補数上限に達しました。')
    equal(stats.probes, 10000)
end)

test('mixed reservation and external exhaustion retains the original diagnostic code', function()
    local files, stats, save = fileSystem(false)
    for i = 1, 9999 do assert(save('DSCF.jpg')) end
    files['/out/DSCF_9999.jpg'] = 'file'
    local path, message = save('DSCF.jpg')
    equal(path, nil); equal(message, 'CollisionLimitReached：衝突回避の候補数上限に達しました。')
    equal(stats.probes, 10000)
end)

local function scanner()
    local files, entries, stats = { ['/photos'] = 'directory' }, {}, { scanned = 0, stemCalls = 0 }
    local function add(path, kind) entries[#entries + 1] = path; files[path] = kind or 'file' end
    for i = 1, 3000 do add('/photos/unrelated' .. i .. '.JPG') end
    local original = '/photos/雪.1.RAF'
    add(original); add('/photos/雪.1.JpG'); add('/photos/雪.1.xmp'); add('/photos/雪.1.other.JPG')
    local paths = {
        isAbsolute = function(path) return path:sub(1, 1) == '/' end,
        extension = function(path) return path:match('%.([^./]+)$') or '' end,
        leafName = function(path)
            stats.leafCalls = (stats.leafCalls or 0) + 1
            if path == stats.badLeaf then error('Cannot read leaf') end
            return path:match('[^/]+$')
        end,
        parent = function(path) return path:match('^(.*)/[^/]+$') end,
        removeExtension = function(path) stats.stemCalls = stats.stemCalls + 1; return (path:gsub('%.[^.]*$', '')) end,
        standardizePath = function(path) return path end,
    }
    local sdk = {
        exists = function(path) return files[path] end, isReadable = function() return true end,
        resolveAllAliases = function(path) return path end,
        directoryEntries = function()
            local i = 0
            return function()
                i = i + 1
                if entries[i] then stats.scanned = stats.scanned + 1 else stats.exhausted = true end
                return entries[i]
            end
        end,
    }
    local resolver = loadModule('infrastructure/MetadataSourceResolver', { fileUtils = sdk, pathUtils = paths, tasks = { pcall = pcall } })
    return resolver, original, add, stats
end

test('unrelated names are not revisited and SDK iteration is exhausted', function()
    local resolver, original, _, stats = scanner()
    local result = assert(resolver.resolve(original, 'same_directory'))
    equal(result.jpeg, '/photos/雪.1.JpG'); equal(result.xmp, '/photos/雪.1.xmp')
    equal(stats.scanned, 3004); assert(stats.exhausted); assert(stats.stemCalls < 10)
end)

test('preserves freshly added candidates and reports case conflicts', function()
    local resolver, original, add = scanner()
    assert(resolver.resolve(original, 'same_directory'))
    add('/photos/雪.1.JPEG')
    local result, err = resolver.resolve(original, 'same_directory')
    equal(result, nil); equal(err.code, 'AmbiguousSource')
end)

test('a leaf-name failure drains the iterator and reports SourceReadError', function()
    local resolver, original, _, stats = scanner()
    stats.badLeaf = '/photos/unrelated2.JPG'
    local result, err = resolver.resolve(original, 'same_directory')
    equal(result, nil); equal(err.code, 'SourceReadError'); assert(stats.exhausted)
end)

test('stale source scan drains entries but skips the remaining path lookups', function()
    local resolver, original, _, stats = scanner()
    local result, err = resolver.resolve(original, 'same_directory', function() return stats.scanned >= 256 end)
    equal(result, nil); equal(err.code, 'Canceled'); assert(stats.exhausted)
    equal(stats.scanned, 3004); assert(stats.leafCalls <= 257)
end)
print(string.format('%d performance regression tests passed.', count))
