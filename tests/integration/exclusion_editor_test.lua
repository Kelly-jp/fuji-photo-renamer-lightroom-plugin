local root = 'src/FujiPhotoRenamer.lrplugin/'
local exclusions = assert(loadfile(root .. 'core/FilenameExclusions.lua'))()
local count = 0
local function equal(actual, expected) assert(actual == expected, tostring(actual) .. ' ~= ' .. tostring(expected)) end
local function test(name, callback) callback(); count = count + 1; print('PASS ' .. name) end
local Editor = assert(loadfile(root .. 'ui/ExclusionEditor.lua')) { exclusions = exclusions }
local function state(value) return Editor.new(value) end

test('an empty editor accepts only explicit additions', function()
    local s = state('')
    equal(s:status().canOk, true); equal(s:status().canAdd, false); equal(s:status().canEdit, false)
    s:setInput('_NIK'); equal(s:status().canOk, false); equal(s:status().canAdd, true)
    equal(s:result(), false); equal(#s.rows, 0)
    assert(s:finishInput()); equal(s:status().canOk, true)
    local ok, value = s:result(); equal(ok, true); equal(value, '_NIK')
end)
test('selects one row by stable ID and preserves ordering on update', function()
    local s = state('foo\r\n_NIK\rbar')
    s:select(s.rows[2].id); assert(s:edit())
    equal(s.input, '_NIK'); equal(s:status().editing, true); equal(s:status().canSelect, false)
    s:setInput('_Nik'); equal(s:status().canOk, false)
    s:select(s.rows[1].id); equal(s.selected, s.rows[2].id)
    equal(s:delete(), false); assert(s:finishInput())
    equal(s:status().editing, false); equal(s:status().canOk, true)
    local ok, value = s:result(); equal(ok, true); equal(value, 'foo\n_Nik\nbar')
end)
test('cancel edit discards input and leaves committed rows unchanged', function()
    local s = state('_NIK\r\nfoo')
    s:select(s.rows[1].id); assert(s:edit()); s:setInput('changed')
    assert(s:cancelEdit()); equal(s.input, ''); equal(s.rows[1].text, '_NIK')
    local ok, value = s:result(); equal(ok, true); equal(value, '_NIK\r\nfoo')
end)
test('unchanged legacy values preserve whitespace line feeds duplicates and order exactly', function()
    local old = '  Foo \r\n\r\nFoo\rbar\t'
    local s = state(old); equal(#s.rows, 3); equal(s.rows[1].text, 'Foo'); equal(s.rows[2].text, 'Foo')
    s:select(s.rows[2].id); assert(s:edit()); assert(s:finishInput())
    local ok, value = s:result(); equal(ok, true); equal(value, old)
    s:select(s.rows[2].id); assert(s:delete()); equal(#s.rows, 2)
    ok, value = s:result(); equal(ok, true); equal(value, 'Foo\nbar')
end)
test('duplicate additions and duplicate replacement are denied, case variants allowed', function()
    local s = state('foo\nBar')
    s:setInput(' foo '); equal(s:status().canAdd, false); equal(s:finishInput(), false)
    s:setInput('FOO'); assert(s:finishInput()); equal(s.rows[3].text, 'FOO')
    s:select(s.rows[1].id); assert(s:edit()); s:setInput('Bar')
    equal(s:status().canAdd, false); equal(s:finishInput(), false); equal(s.rows[1].text, 'foo')
end)
test('legacy duplicate entries are individually identifiable', function()
    local s = state('one\none\ntwo')
    local first, second = s.rows[1].id, s.rows[2].id
    assert(first ~= second); s:select(second); assert(s:edit()); s:setInput('three'); assert(s:finishInput())
    equal(s.rows[1].id, first); equal(s.rows[1].text, 'one')
    equal(s.rows[2].id, second); equal(s.rows[2].text, 'three')
end)
test('example updates from registered rows, never uncommitted text', function()
    local s = state('-DxO_DeepPRIME XD2s_XD')
    equal(s:status().before, 'DSCF1234-DxO_DeepPRIME XD2s_XD_NIK')
    equal(s:status().after, 'DSCF1234_NIK')
    s:setInput('_NIK')
    equal(s:status().after, 'DSCF1234_NIK')
    assert(s:finishInput()); equal(s:status().after, 'DSCF1234')
    s:select(s.rows[1].id); s:edit(); s:setInput('absent')
    equal(s:status().after, 'DSCF1234')
    assert(s:cancelEdit()); equal(s:status().after, 'DSCF1234')
    s:select(s.rows[1].id); assert(s:delete()); equal(s:status().after, 'DSCF1234-DxO_DeepPRIME XD2s_XD')
end)
for _, invalid in ipairs { ' ', '\t', 'a\nb', 'a\rb', 'a\0b', 'a\1b', string.rep('x', 16385), false, {} } do
    test('rejects nonempty invalid input of type ' .. type(invalid) .. ' length ' .. tostring(type(invalid)=='string' and #invalid or '-'), function()
        local s = state(''); s:setInput(invalid)
        equal(s:status().canOk, false); equal(s:finishInput(), false); equal(#s.rows, 0)
        s:setInput(''); equal(s:status().canOk, true)
    end)
end
test('accepts Japanese, spaces and interior tabs with unchanged naming rules', function()
    local s = state(''); s:setInput('  雪 写真\t版  '); assert(s:finishInput())
    local ok, text = s:result(); equal(ok, true); equal(text, '雪 写真\t版')
    equal(exclusions.apply('a雪 写真\t版b雪-写真-版', text), 'ab')
end)
test('enforces 128 nonempty entries, including legacy duplicates', function()
    local parts = {}
    for i = 1, 127 do parts[i] = 'a' end
    local s = state(table.concat(parts, '\n')); s:setInput('unique')
    assert(s:finishInput()); equal(#s.rows, 128)
    s:setInput('overflow'); equal(s:finishInput(), false)
    s:setInput(''); equal(s:status().canOk, true)
end)
test('old over-limit entry count can be recovered by deleting a row', function()
    local old = string.rep('foo\n', 129)
    local s = state(old); equal(#s.rows, 129); equal(s:status().canOk, false)
    s:select(s.rows[129].id); assert(s:delete()); equal(s:status().canOk, true)
    equal(#assert(exclusions.rules(select(2, s:result()))), 128)
end)
test('enforces the precise 16 KiB serialized byte boundary', function()
    local s = state('x'); s:setInput(string.rep('A', 16382)); assert(s:finishInput())
    local ok, value = s:result(); equal(ok, true); equal(#value, 16384)
    s:setInput('another'); equal(s:finishInput(), false)
end)
test('legacy large text can be shortened and bad all-spaces value can be explicitly reset', function()
    local s = state(string.rep('a', 16384) .. '\nb')
    equal(s:status().canOk, false); s:select(s.rows[1].id); assert(s:edit())
    s:setInput('a'); assert(s:finishInput()); equal(s:status().canOk, true)
    local spaceOnly = state(string.rep(' ', 16385)); equal(spaceOnly:status().canOk, false)
    assert(spaceOnly:resetInvalid()); equal(spaceOnly:status().canOk, true)
end)
for _, old in ipairs { false, {}, 'a\0b', string.rep('x', 65537), string.rep('x\n', 513) } do
    test('old unsafe values need an explicit reset', function()
        local s = state(old); equal(s:status().canReset, true); equal(s:status().canOk, false)
        equal(s:result(), false); equal(s:value(), old)
        assert(s:resetInvalid()); local ok, value = s:result(); equal(ok, true); equal(value, '')
    end)
end
test('invalid selection, edit and delete are safe no-ops', function()
    local s = state('x'); s:select(999); equal(s:edit(), false); equal(s:delete(), false)
    s:select(s.rows[1].id); s:setInput('unconfirmed'); equal(s:edit(), false); equal(s:delete(), false)
end)
test('nil is accepted without writing an alternate legacy value', function()
    local s = state(nil); local ok, value = s:result(); equal(ok, true); equal(value, nil)
end)

-- Drive the actual modal's callbacks with an SDK double that models single-selection
-- lists as arrays. This does not substitute for native list behavior.
local props = assert(loadfile('tests/support/observable_properties.lua'))()
local factory = {}
function factory:control_spacing() return 6 end
for _, kind in ipairs { 'static_text','edit_field','push_button','row','column','simple_list','separator' } do
    factory[kind] = function(_, spec) spec.kind = kind; return spec end
end
local function lookup(node, predicate)
    if predicate(node) then return node end
    for _, child in ipairs(node) do local found = lookup(child, predicate); if found then return found end end
end
local function button(root, title)
    return assert(lookup(root, function(c) return c.kind == 'push_button' and c.title == title end))
end
local function binding(root, key)
    return assert(lookup(root, function(c)
        local value = c.value or c.title
        return type(value) == 'table' and value.key == key
    end))
end
local function modal(callback, initial, confirm, options)
    local observed
    local editor = assert(loadfile(root .. 'ui/ExclusionEditor.lua')) {
        exclusions = exclusions,
        bind = function(key) return type(key) == 'table' and key or { key = key } end,
        dialogs = { presentModalDialog = callback, confirm = function() return confirm end },
        osFactory = function() return factory end,
        binding = { makePropertyTable = function() local p; p, observed = props(nil, options); return p end },
    }
    local ok, value = editor.open(initial, {})
    equal(observed(), 0)
    return ok, value
end
test('native modal binding connects array selection, edit buttons and action enabled', function()
    local ok, value = modal(function(spec)
        local p = spec.contents.bind_to_object
        local list = binding(spec.contents, 'selection')
        equal(list.kind, 'simple_list'); equal(list.allows_multiple_selection, false)
        equal(spec.actionBinding.enabled.key, 'canOk'); equal(spec.actionBinding.enabled.bind_to_object, p)
        p.selection = { p.items[2].value }
        assert(p.canEdit)
        button(spec.contents, '編集…').action()
        equal(p.input, '_NIK'); equal(p.addTitle, '更新'); equal(p.canOk, false); equal(p.canSelect, false)
        p.input = 'new'; button(spec.contents, '編集を取り消す').action(); equal(p.addTitle, '追加'); equal(p.canOk, true)
        p.selection = { p.items[2].value }; button(spec.contents, '編集…').action()
        p.input = 'changed'; binding(spec.contents, 'addTitle').action()
        equal(p.items[2].title, 'changed'); equal(p.canOk, true)
        p.selection = { p.items[1].value }; button(spec.contents, '削除').action()
        equal(#p.items, 1); return 'ok'
    end, 'foo\n_NIK')
    equal(ok, true); equal(value, 'changed')
end)
test('modal explicit recovery is local and cancel discards it', function()
    local ok, value = modal(function(spec)
        local p = spec.contents.bind_to_object; equal(p.canReset, true)
        button(spec.contents, '空にして編集').action()
        equal(p.canReset, false); equal(p.canOk, true)
        return 'cancel'
    end, false, 'ok')
    equal(ok, false); equal(value, nil)
end)
test('invalid legacy reset confirmation cannot accidentally accept a new value', function()
    local ok = modal(function(spec)
        local p = spec.contents.bind_to_object
        button(spec.contents, '空にして編集').action(); equal(p.canReset, true)
        return 'ok'
    end, false, 'cancel')
    equal(ok, false)
end)
test('a delayed selection notification while editing cannot switch rows or desynchronize the list', function()
    local ok, value = modal(function(spec)
        local p = spec.contents.bind_to_object
        local first, second = p.items[1].value, p.items[2].value
        p.selection = { second }; button(spec.contents, '編集…').action()
        equal(p.input, 'second')
        p.selection = { first }  -- Late notification from the previously enabled list.
        equal(p.selection[1], second); equal(p.input, 'second')
        p.input = 'changed'; binding(spec.contents, 'addTitle').action()
        equal(p.items[1].title, 'first'); equal(p.items[2].title, 'changed')
        return 'ok'
    end, 'first\nsecond')
    equal(ok, true); equal(value, 'first\nchanged')
end)
test('reverting staged list changes retains the original valid preset bytes', function()
    local original = '  _NIK \r\n\r\nfoo\r'
    local s = state(original)
    s:setInput('temporary'); assert(s:finishInput())
    s:select(s.rows[3].id); assert(s:delete())
    local ok, value = s:result(); equal(ok, true); equal(value, original)
    s:select(s.rows[2].id); assert(s:edit()); s:setInput('changed'); assert(s:finishInput())
    s:select(s.rows[2].id); assert(s:edit()); s:setInput('foo'); assert(s:finishInput())
    ok, value = s:result(); equal(ok, true); equal(value, original)
end)
test('modal dismiss rejects an input whose immediate observer notification was delayed', function()
    local ok, value = modal(function(spec)
        local p = spec.contents.bind_to_object
        p.input = 'not-added'
        equal(p.canOk, true)  -- The stored binding has changed, notification not yet delivered.
        return 'ok'
    end, 'original', nil, { defer = function(key) return key == 'input' end })
    equal(ok, false); equal(value, nil)
end)
print(string.format('%d exclusion editor tests passed.', count))
