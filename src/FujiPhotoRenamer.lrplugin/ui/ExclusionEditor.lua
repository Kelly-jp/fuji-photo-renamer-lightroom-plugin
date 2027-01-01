local dependencies = assert(...)
local exclusions = assert(dependencies.exclusions)
local Editor = {}
local example = 'DSCF1234-DxO_DeepPRIME XD2s_XD_NIK'

local function serialize(rows)
    local parts = {}
    for i, row in ipairs(rows) do parts[i] = row.text end
    return table.concat(parts, '\n')
end

local function find(rows, id)
    for i, row in ipairs(rows) do if row.id == id then return i, row end end
end

function Editor.new(original)
    local rules = exclusions.editableRules(original)
    local state = { original = original, rows = {}, input = '', editing = nil, selected = nil,
        nextId = 1, dirty = false, unreadable = rules == nil }
    for _, value in ipairs(rules or {}) do
        state.rows[#state.rows + 1] = { id = state.nextId, text = value }
        state.nextId = state.nextId + 1
    end

    local initialEncoding = serialize(state.rows)
    local originalValid = exclusions.rules(original) ~= nil

    function state:value()
        if not self.dirty then return self.original end
        local encoding = serialize(self.rows)
        -- Edits that restore the original list are a no-op. Retain the
        -- original line endings, whitespace and empty lines of valid presets.
        if originalValid and encoding == initialEncoding then return self.original end
        return encoding
    end

    function state:select(id)
        if self.editing or self.input ~= '' or self.unreadable then return end
        self.selected = find(self.rows, id) and id or nil
    end

    function state:setInput(value)
        if self.unreadable then return end
        self.input = value
    end

    function state:inputRule()
        local input = self.input
        if self.unreadable or type(input) ~= 'string' then return nil, '文字列を入力してください。' end
        if input == '' then return nil end
        if input:find('[\r\n]') then return nil, '1行で入力してください。' end
        local rules, err = exclusions.rules(input)
        if not rules then return nil, err.message end
        local rule = rules[1]
        if not rule then return nil, '文字列を入力してください。' end
        local index, row = find(self.rows, self.editing)
        if self.editing and not index then return nil, '編集対象が見つかりません。' end
        if row and row.text == rule then return rule end
        for _, entry in ipairs(self.rows) do
            if entry.id ~= self.editing and entry.text == rule then return nil, '登録済みの文字列です。' end
        end
        local encoded = serialize(self.rows)
        local count = #self.rows
        local size = #encoded
        if row then size = size - #row.text + #rule
        else size = size + (count > 0 and 1 or 0) + #rule; count = count + 1 end
        -- Invalid old values remain editable. A change cannot make the
        -- excess worse; deletions or shorter replacements can repair them.
        if count > 128 and (not row or count > #self.rows) then return nil, '除外文字列は128件以内で指定してください。' end
        if size > 16384 and (not row or size > #encoded) then return nil, '除外文字列は16 KiB以内で指定してください。' end
        return rule
    end

    function state:edit()
        if self.editing or self.input ~= '' or self.unreadable then return false end
        local _, row = find(self.rows, self.selected)
        if not row then return false end
        self.editing, self.input = row.id, row.text
        return true
    end

    function state:finishInput()
        local rule = self:inputRule()
        if not rule then return false end
        if self.editing then
            local _, row = find(self.rows, self.editing)
            if row.text ~= rule then row.text = rule; self.dirty = true end
        else
            self.rows[#self.rows + 1] = { id = self.nextId, text = rule }
            self.nextId, self.dirty = self.nextId + 1, true
        end
        self.input, self.editing, self.selected = '', nil, nil
        return true
    end

    function state:cancelEdit()
        if not self.editing then return false end
        self.input, self.editing = '', nil
        return true
    end

    function state:delete()
        if self.editing or self.input ~= '' or self.unreadable then return false end
        local index = find(self.rows, self.selected)
        if not index then return false end
        table.remove(self.rows, index)
        self.selected, self.dirty = nil, true
        return true
    end

    function state:resetInvalid()
        if not self.unreadable and exclusions.rules(self:value()) then return false end
        self.rows, self.unreadable, self.dirty = {}, false, true
        self.input, self.selected, self.editing = '', nil, nil
        return true
    end

    function state:status()
        local _, errorValue = exclusions.rules(self:value())
        local rule, inputError = self:inputRule()
        local ready = not self.unreadable and not self.editing and self.input == ''
        local sample, sampleError = exclusions.apply(example, self:value())
        return {
            canOk = ready and not errorValue,
            canInput = not self.unreadable,
            canAdd = rule ~= nil,
            canEdit = ready and find(self.rows, self.selected) ~= nil,
            canSelect = ready,
            editing = self.editing ~= nil,
            canReset = self.unreadable or errorValue ~= nil,
            message = self.unreadable and '登録済みの値を表示できません。' or inputError or (errorValue and errorValue.message) or '',
            before = example,
            after = sample or (sampleError and '確認できません。' or ''),
        }
    end

    function state:result()
        if not self:status().canOk then return false end
        return true, self:value()
    end
    return state
end

-- Use the SDK only for the modal view. All edits are made on the local state.
function Editor.open(original, context)
    assert(context, 'Exclusion modal requires its cooperative task context')
    local bind, dialogs = dependencies.bind, dependencies.dialogs
    local f = dependencies.osFactory()
    local p = dependencies.binding.makePropertyTable(context)
    local state = Editor.new(original)
    local owner, syncing = {}, false

    local function refresh(rowsChanged, resetSelection)
        syncing = true
        if rowsChanged then
            local items = {}
            for _, row in ipairs(state.rows) do items[#items + 1] = { title = row.text, value = row.id } end
            p.items = items
        end
        if resetSelection then p.selection = state.selected and { state.selected } or {} end
        if p.input ~= state.input then p.input = state.input end
        local status = state:status()
        p.addTitle = status.editing and '更新' or '追加'
        p.canAdd, p.canEdit, p.canSelect, p.canOk = status.canAdd, status.canEdit, status.canSelect, status.canOk
        p.canInput, p.editing, p.canReset = status.canInput, status.editing, status.canReset
        p.message, p.after = status.message, status.after
        p.note = status.message ~= '' and status.message or '大文字・小文字を区別します。'
        syncing = false
    end

    refresh(true, true)
    p:addObserver('input', owner, function()
        if not syncing then state:setInput(p.input); refresh(false, false) end
    end)
    p:addObserver('selection', owner, function()
        if not syncing then
            local requested = type(p.selection) == 'table' and #p.selection == 1 and p.selection[1] or nil
            state:select(requested)
            -- A native selection notification can arrive after we disable
            -- the list for editing. Keep the bound list and state aligned.
            local actual = state.selected
            local matches = type(p.selection) == 'table' and
                ((actual == nil and #p.selection == 0) or (#p.selection == 1 and p.selection[1] == actual))
            refresh(false, not matches)
        end
    end)

    local function action(callback, rowsChanged)
        return function()
            if callback(state) then refresh(rowsChanged, true) end
        end
    end
    local result = dialogs.presentModalDialog {
        title = '削除する文字列',
        contents = f:column {
            bind_to_object = p, spacing = f:control_spacing(),
            f:static_text { title = '削除する文字列' },
            f:row {
                spacing = f:control_spacing(), fill_horizontal = 1,
                f:edit_field { value = bind 'input', enabled = bind 'canInput', immediate = true,
                    width_in_chars = 36, fill_horizontal = 1 },
                f:push_button { title = bind 'addTitle', enabled = bind 'canAdd', action = action(state.finishInput, true) },
                f:push_button { title = '編集を取り消す', enabled = bind 'editing', visible = bind 'editing', action = action(state.cancelEdit, false) },
            },
            f:static_text { title = '登録済み' },
            f:row {
                fill_horizontal = 1, spacing = f:control_spacing(),
                f:simple_list { value = bind 'selection', items = bind 'items', enabled = bind 'canSelect',
                    allows_multiple_selection = false, width = 340, height = 112, fill_horizontal = 1 },
                f:column {
                    spacing = f:control_spacing(),
                    f:push_button { title = '編集…', enabled = bind 'canEdit', action = action(state.edit, false) },
                    f:push_button { title = '削除', enabled = bind 'canEdit', action = action(state.delete, true) },
                },
            },
            f:row {
                f:static_text { title = bind 'note', width_in_chars = 54, height_in_lines = -1, fill_horizontal = 1 },
                f:push_button { title = '空にして編集', enabled = bind 'canReset', visible = bind 'canReset', action = function()
                    if state:status().canReset and dialogs.confirm('登録済みの値を空にしますか？',
                        'OKで確定するまでは元の設定を変更しません。', '空にする', 'キャンセル') == 'ok' then
                        state:resetInvalid(); refresh(true, true)
                    end
                end },
            },
            f:separator { fill_horizontal = 1 },
            f:static_text { title = '削除前（例）' },
            f:static_text { title = example, width_in_chars = 64, height_in_lines = -1 },
            f:static_text { title = '削除後' },
            f:static_text { title = bind 'after', width_in_chars = 64, height_in_lines = -1 },
        },
        actionVerb = 'OK', cancelVerb = 'キャンセル',
        actionBinding = { enabled = { key = 'canOk', bind_to_object = p } },
    }
    p:removeObserver('input', owner)
    p:removeObserver('selection', owner)
    -- Immediate bindings normally notify before dismissal; reject a late
    -- unconfirmed input rather than commit a stale working list.
    if result == 'ok' and p.input == state.input then return state:result() end
    return false
end
return Editor
