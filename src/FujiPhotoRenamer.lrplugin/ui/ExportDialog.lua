local dependencies = assert(..., 'ExportDialog requires UI and core dependencies')
local bind = assert(dependencies.bind)
local parser = assert(dependencies.parser)
local tokens = assert(dependencies.tokens)
local sanitizer = assert(dependencies.sanitizer)
local exclusions = assert(dependencies.exclusions)
local postProcessing = assert(dependencies.postProcessing)
local Dialog = {}
Dialog.exportPresetFields = {
    { key = 'fprTemplate', default = '{DateTime}_{Original}' },
    { key = 'fprRawSearchMode', default = 'same_then_parent' },
    { key = 'fprOmitDuplicateManufacturer', default = true },
    { key = 'fprRemoveC2pa', default = false },
    { key = 'fprExcludedStrings', default = '' },
    { key = 'fprPostProcessing', default = 'none' },
    { key = 'fprPostProcessingApplication', default = '' },
    { key = 'fprUseCatalogMetadata', default = false },
}
local modes = { same_directory = true, parent_directory = true, same_then_parent = true }
local observedKeys = { 'fprTemplate', 'fprRawSearchMode', 'fprOmitDuplicateManufacturer', 'fprRemoveC2pa',
    'fprExcludedStrings', 'fprPostProcessing', 'fprPostProcessingApplication', 'fprUseCatalogMetadata',
    'fprTokenToAdd', 'fprOpenActionsRequest', 'LR_reimportExportedPhoto', 'LR_reimport_stackWithOriginal' }
local sessions = setmetatable({}, { __mode = 'k' })
local sample = { captureDateTime = '2026:10:08 12:34:56', cameraMaker = 'FUJIFILM', camera = 'X-H2S',
    lensMaker = 'FUJIFILM Corporation', lens = 'XF100-400mm', filmSim = 'PROVIA' }
local tokenItems = {
    { title = '項目を追加', value = '' },
    { title = '撮影日 {Date}', value = '{Date}' },
    { title = '撮影時刻 {Time}', value = '{Time}' },
    { title = '撮影日時 {DateTime}', value = '{DateTime}' },
    { title = '元ファイル名 {Original}', value = '{Original}' },
    { title = 'カメラメーカー {CameraMaker}', value = '{CameraMaker}' },
    { title = 'カメラ機種 {Camera}', value = '{Camera}' },
    { title = 'レンズメーカー {LensMaker}', value = '{LensMaker}' },
    { title = 'レンズ名 {Lens}', value = '{Lens}' },
    { title = 'フィルムシミュレーション {FilmSim}', value = '{FilmSim}' },
}
local knownTokens = {}
for _, item in ipairs(tokenItems) do if item.value ~= '' then knownTokens[item.value] = true end end
local revealLabel = dependencies.isWindows and 'エクスプローラー で表示' or 'Finder で表示'
local actions = {
    { title = 'なにもしない', value = 'none' },
    { title = revealLabel, value = 'reveal' },
    { title = '他のアプリケーションで開く...', value = 'open_application' },
}
local actionLabels = {}
for _, item in ipairs(actions) do actionLabels[item.value] = item.title end
local openActionsFolder = '<open-export-actions-folder>'
actions[#actions + 1] = { separator = true }
actions[#actions + 1] = { title = '今すぐ Export Actions フォルダーを表示', value = openActionsFolder }

local function postProcessingBinding(properties)
    -- The SDK's multi-key binding writes ordinary menu choices directly to
    -- the preset property. The action entry updates only a transient request;
    -- model-to-view updates always show the actual saved choice.
    return bind {
        keys = { 'fprPostProcessing', 'fprOpenActionsRequest' },
        operation = function(_, values, fromModel)
            if fromModel then return values.fprPostProcessing end
            local owner = sessions[properties]
            if not owner or owner.busy then return end
            local choice = values.value
            if actionLabels[choice] then
                values.fprPostProcessing = choice
            elseif choice == openActionsFolder then
                owner.nextFolderRequest = owner.nextFolderRequest + 1
                -- Even if a transient value was restored unexpectedly,
                -- write a distinct request so the observer is notified.
                if owner.nextFolderRequest == values.fprOpenActionsRequest then
                    owner.nextFolderRequest = owner.nextFolderRequest + 1
                end
                owner.pendingFolderRequests[owner.nextFolderRequest] = true
                values.fprOpenActionsRequest = owner.nextFolderRequest
            end
        end,
    }
end

local function setting(properties, key)
    if properties[key] ~= nil then return properties[key] end
    for _, field in ipairs(Dialog.exportPresetFields) do if field.key == key then return field.default end end
end

function Dialog.preview(properties, validateSettingsOnly)
    local parsed, err = parser.parse(setting(properties, 'fprTemplate'))
    if not parsed then return nil, err.message end
    if not modes[setting(properties, 'fprRawSearchMode')] then return nil, 'RAW 探索方法を選択してください。' end
    if type(setting(properties, 'fprOmitDuplicateManufacturer')) ~= 'boolean'
        or type(setting(properties, 'fprUseCatalogMetadata')) ~= 'boolean'
        or type(setting(properties, 'fprRemoveC2pa')) ~= 'boolean' then return nil, 'チェックボックスの設定値が不正です。' end
    local original = 'DSCF1234'
    local cleaned, filterError = exclusions.apply(original, setting(properties, 'fprExcludedStrings'))
    if not cleaned then return nil, filterError.message end
    if not validateSettingsOnly and parsed.tokens.Original and not cleaned:find('%S') then
        return nil, 'サンプルの元ファイル名が空になりました。'
    end
    local candidate, tokenError = tokens.resolve(parsed, sample, {
        -- A rule removing the sample need not remove the user's actual filenames.
        original = validateSettingsOnly and original or cleaned, extension = 'jpg',
        omitDuplicateManufacturer = setting(properties, 'fprOmitDuplicateManufacturer'),
    })
    if not candidate then return nil, tokenError.message end
    local safe, safetyError = sanitizer.sanitize(candidate.filename)
    if not safe then return nil, safetyError.message end
    return safe.filename, nil, candidate, parsed
end

function Dialog.cannotExportBecause(properties)
    local owner = sessions[properties]
    if owner and owner.busy then return '設定の編集を完了してください。' end
    if owner and owner.commitError then return owner.commitError end
    local filename, message, _, parsed = Dialog.preview(properties, true)
    if not filename then return message end
    local valid, postError = postProcessing.validate(setting(properties, 'fprPostProcessing'), setting(properties, 'fprPostProcessingApplication'))
    if not valid then return postError end
    return nil, parsed
end

local function migrateTemplate(properties)
    local template, suffix = properties.fprTemplate, '.{Extension}'
    if type(template) == 'string' and template:sub(-#suffix) == suffix then
        properties.fprTemplate = template:sub(1, #template - #suffix)
    end
    template = properties.fprTemplate
    if type(template) == 'string' then
        local stem = template:match('^(.-)[_%- ]?{Sequence}$')
        if stem then properties.fprTemplate = stem end
    end
end

-- SDK property writes and application-path validation can fail. A failed
-- refresh must neither silently enable export nor poison subsequent edits.
-- View refresh and token updates use synchronous SDK properties. Only an
-- explicitly scheduled editor task may yield for a modal dialog.
local safeCall = pcall
local function refreshFailure(properties, owner, errorValue)
    local message = '設定を確認できません：' .. tostring(errorValue)
    properties.fprPreview = 'プレビュー不可：設定を確認してください。'
    properties.fprPreviewStatus, properties.fprPreviewTooltip = message, message
    properties.fprEditEnabled = not (owner and owner.busy)
    properties.fprPostProcessingApplicationEnabled = properties.fprPostProcessing == 'open_application'
    properties.LR_cantExportBecause = message
    if owner then owner.reason = message end
end

local function updateApplicationDisplay(properties)
    local path = properties.fprPostProcessingApplication
    if path == nil or path == '' then
        properties.fprApplicationPath = '未選択'
        properties.fprApplicationTooltip = '選択…でファイルを指定します。'
    elseif type(path) ~= 'string' or path:find('[%z\r\n]') then
        -- Do not give a malformed value to a native text control.
        properties.fprApplicationPath = '不正なファイルパス'
        properties.fprApplicationTooltip = '設定を確認してください。'
    else
        -- Keep the full path in the model; the native static-text control
        -- truncates it only for display when there is insufficient width.
        properties.fprApplicationPath = path
        properties.fprApplicationTooltip = path
    end
end

local function updateView(properties, owner)
    updateApplicationDisplay(properties)
    migrateTemplate(properties)
    local reason = Dialog.cannotExportBecause(properties)
    local filename, message = Dialog.preview(properties)
    properties.fprPreview = filename or ('プレビュー不可：' .. (message or '設定を確認してください。'))
    properties.fprPreviewStatus = message or ''
    properties.fprPreviewTooltip = (filename or message or '') ..
        '\n固定サンプルです。実際の情報・FilmSim・衝突番号は書き出し時に確定します。'
    local rules = exclusions.rules(setting(properties, 'fprExcludedStrings'))
    properties.fprExclusionsSummary = rules and (#rules == 0 and 'なし' or tostring(#rules) .. '件') or '設定を確認してください'
    properties.fprEditEnabled = not (owner and owner.busy)
    properties.fprPostProcessingApplicationEnabled = properties.fprPostProcessing == 'open_application'
    properties.fprPostProcessingSynopsis = actionLabels[properties.fprPostProcessing] or '設定を確認してください'
    properties.fprC2paSynopsis = properties.fprRemoveC2pa == true and '削除する' or '削除しない'
    properties.fprCatalogWarning = (properties.LR_reimportExportedPhoto == true or properties.LR_reimport_stackWithOriginal == true)
        and '「このカタログに追加」とスタックへの追加は適用されません。' or ''
    properties.fprCatalogWarningVisible = properties.fprCatalogWarning ~= ''
    properties.LR_cantExportBecause = reason
    if owner then owner.reason = reason end
end

local function refresh(properties)
    local owner = sessions[properties]
    if owner and owner.refreshing then return end
    if owner then owner.refreshing = true end
    local ok, err = safeCall(updateView, properties, owner)
    if owner then owner.refreshing = false end
    if not ok then refreshFailure(properties, owner, err) end
end

function Dialog.endDialog(properties)
    local owner = sessions[properties]
    if owner then
        for _, key in ipairs(observedKeys) do properties:removeObserver(key, owner) end
        if properties.LR_cantExportBecause == owner.reason then properties.LR_cantExportBecause = nil end
        sessions[properties] = nil
    end
    properties.fprTokenToAdd = ''
    properties.fprOpenActionsRequest = nil
    properties.fprEditEnabled = false
    properties.fprPostProcessingApplicationEnabled = false
end

function Dialog.startDialog(properties)
    Dialog.endDialog(properties)
    for _, field in ipairs(Dialog.exportPresetFields) do
        if properties[field.key] == nil then properties[field.key] = field.default end
    end
    migrateTemplate(properties)
    local owner = { nextFolderRequest = 0, pendingFolderRequests = {} }
    properties.fprOpenActionsRequest = 0
    sessions[properties] = owner
    for _, key in ipairs(observedKeys) do
        properties:addObserver(key, owner, function(_, propertyTable, changedKey, newValue)
            if sessions[propertyTable] ~= owner or owner.addingToken then return end
            if changedKey == 'fprOpenActionsRequest' then
                -- A delayed notification carries the originating request
                -- value. Ignore model writes and stale/repeated notices.
                if type(newValue) ~= 'number' or not owner.pendingFolderRequests[newValue] then return end
                owner.pendingFolderRequests[newValue] = nil
                if not owner.busy then Dialog.openExportActionsFolder(propertyTable) end
                return
            elseif changedKey == 'fprTokenToAdd' then
                local token = propertyTable.fprTokenToAdd
                if token ~= '' then
                    owner.addingToken = true
                    local ok, err = safeCall(function()
                        propertyTable.fprTokenToAdd = ''
                        if knownTokens[token] then
                            local template = propertyTable.fprTemplate
                            propertyTable.fprTemplate = (type(template) == 'string' and template or '') .. token
                        end
                    end)
                    owner.addingToken = false
                    if not ok then refreshFailure(propertyTable, owner, err); return end
                end
            end
            refresh(propertyTable)
        end)
    end
    refresh(properties)
end

-- Native button actions return immediately. Use the SDK cooperative context
-- for the modal instead of calling a yieldable dialog from a UI callback.
-- A per-edit token and cleanup handler prevent stale or failed edits from
-- leaving the parent disabled, and complete exactly once on any return path.
local function editSetting(properties, opener, key, errorTitle, isCurrent)
    local owner = sessions[properties]
    if not owner or owner.busy then return end
    local ticket, original = {}, properties[key]
    owner.busy = ticket
    refresh(properties)

    local function finish(ok, accepted, value)
        if sessions[properties] ~= owner or owner.busy ~= ticket then return end
        owner.busy = nil
        local wrote, writeError = true, nil
        if ok and accepted == true and isCurrent then
            local checked, current = pcall(isCurrent, original)
            if not checked then ok, accepted = false, current
            elseif not current then accepted = false end
        end
        if ok and accepted == true then
            wrote, writeError = pcall(function()
                properties[key] = value
                if properties[key] ~= value then error('設定値を保存できませんでした。') end
            end)
            -- A preset/property table may have changed while the SDK was
            -- notifying observers. Never write to an old dialog owner.
            if sessions[properties] ~= owner then return end
            if wrote then owner.commitError = nil
            else
                local restored, matches = pcall(function()
                    if properties[key] ~= original then properties[key] = original end
                    return properties[key] == original
                end)
                if sessions[properties] ~= owner then return end
                if not restored or not matches then
                    owner.commitError = '設定を元に戻せませんでした。編集し直すか書き出し画面を開き直してください。'
                end
            end
        end
        refresh(properties)
        if not ok or not wrote then
            dependencies.dialogs.message(errorTitle or '設定を編集できません', tostring(ok and writeError or accepted), 'critical')
        end
    end

    local scheduled, scheduleError = pcall(dependencies.functionContext.postAsyncTaskWithContext,
        'fpr-edit-' .. key, function(context)
            if sessions[properties] ~= owner or owner.busy ~= ticket then return end
            local registered, registerError = pcall(function()
                context:addCleanupHandler(function(ok, err)
                    -- The success path finishes before context teardown.
                    -- Cleanup covers exceptions, including SDK dialog failures.
                    if ok then finish(true, false) else finish(false, err) end
                end)
            end)
            if not registered then finish(false, registerError); return end
            if isCurrent and not isCurrent(original) then finish(true, false); return end
            local accepted, value = opener(original, context)
            finish(true, accepted, value)
        end)
    if not scheduled then finish(false, scheduleError) end
end

function Dialog.openExportActionsFolder(properties)
    editSetting(properties, function()
        postProcessing.openExportActionsFolder()
        return false -- No property write, irrespective of the current mode.
    end, 'fprPostProcessing', 'Export Actionsフォルダーを開けません')
end

function Dialog.editExclusions(properties)
    if dependencies.exclusionEditor then
        -- A preset can replace the rules while the cooperative task is queued
        -- or the editor is open. Discard stale edits instead of replacing it.
        editSetting(properties, dependencies.exclusionEditor.open, 'fprExcludedStrings', nil, function(original)
            return properties.fprExcludedStrings == original
        end)
    end
end

local function chooseApplication(original)
    local options = {
        title = 'アプリケーションを選択...',
        canChooseFiles = true, canChooseDirectories = false, allowsMultipleSelection = false,
        fileTypes = dependencies.isWindows and { 'exe' } or { 'app', 'command' },
    }
    -- Reopening the chooser starts in the old path's parent when available.
    -- An inaccessible old folder must not prevent choosing a new file.
    if type(original) == 'string' and original ~= '' and not original:find('[%z\r\n]')
        and dependencies.pathUtils and dependencies.fileUtils then
        local ok, directory = pcall(function()
            if not dependencies.pathUtils.isAbsolute(original) then return end
            local parent = dependencies.pathUtils.parent(original)
            if parent and dependencies.fileUtils.exists(parent) == 'directory' then return parent end
        end)
        if ok then options.initialDirectory = directory end
    end
    local selected = dependencies.dialogs.runOpenPanel(options)
    if selected == nil then return false end
    if type(selected) ~= 'table' or type(selected[1]) ~= 'string' or #selected ~= 1 then
        error('ファイルを1つ選択してください。')
    end
    local valid, message = postProcessing.validate('open_application', selected[1])
    if not valid then error(message) end
    return true, selected[1]
end

function Dialog.editApplication(properties)
    if properties.fprPostProcessing ~= 'open_application' then return end
    editSetting(properties, chooseApplication, 'fprPostProcessingApplication', 'ファイルを選択できません', function(original)
        return properties.fprPostProcessing == 'open_application'
            and properties.fprPostProcessingApplication == original
    end)
end

function Dialog.sections(f, properties)
    return {
        {
            title = 'ファイル名', bind_to_object = properties,
            f:static_text { title = 'テンプレート' },
            f:row { fill_horizontal = 1, spacing = f:control_spacing(),
                f:edit_field { value = bind 'fprTemplate', immediate = true, width_in_chars = 36, fill_horizontal = 1,
                    tooltip = '区切り文字と挿入位置は入力欄で編集します。拡張子は自動で付きます。' },
                f:popup_menu { value = bind 'fprTokenToAdd', items = tokenItems },
            },
            f:static_text { title = 'プレビュー（サンプル）' },
            f:static_text { title = bind 'fprPreview', width_in_chars = 60, fill_horizontal = 1,
                truncation = 'middle', selectable = not dependencies.isWindows,
                tooltip = bind 'fprPreviewTooltip' },
            f:row { fill_horizontal = 1, spacing = f:control_spacing(),
                f:static_text { title = '削除する文字列', tooltip = '{Original}に使う元の名前から指定文字列を除きます。' },
                f:static_text { title = bind 'fprExclusionsSummary', fill_horizontal = 1 },
                f:push_button { title = '編集…', enabled = bind 'fprEditEnabled', action = function() Dialog.editExclusions(properties) end },
            },
            f:separator { fill_horizontal = 1 },
            f:row { spacing = f:control_spacing(),
                f:static_text { title = '対応 RAW の探索先' },
                f:popup_menu { value = bind 'fprRawSearchMode', items = {
                    { title = '同じフォルダー', value = 'same_directory' },
                    { title = '1つ上のフォルダー', value = 'parent_directory' },
                    { title = '同じフォルダー → なければ1つ上', value = 'same_then_parent' },
                } },
            },
            f:checkbox { title = '撮影日時・カメラメーカー・機種・レンズ名はカタログから取得',
                value = bind 'fprUseCatalogMetadata', tooltip = 'レンズメーカーとFilmSimはファイルから取得します。' },
            f:checkbox { title = 'カメラと同じレンズメーカー名を省略', value = bind 'fprOmitDuplicateManufacturer' },
            f:static_text { title = bind 'fprCatalogWarning', visible = bind 'fprCatalogWarningVisible',
                width_in_chars = 60, height_in_lines = -1 },
        },
    }
end

function Dialog.postProcessingSections(f, properties)
    return {
        {
            title = 'Content Credentials（C2PA）', synopsis = bind 'fprC2paSynopsis', bind_to_object = properties,
            f:checkbox { title = '書き出し時にC2PAを削除する', value = bind 'fprRemoveC2pa',
                tooltip = '今回書き出すJPEGの来歴と他のJUMBF情報を削除します。検証に失敗した写真は保存しません。' },
        },
        {
            title = '後処理', synopsis = bind 'fprPostProcessingSynopsis', bind_to_object = properties,
            f:row { fill_horizontal = 1, spacing = f:control_spacing(),
                f:static_text { title = '書き出し後：' },
                f:popup_menu { value = postProcessingBinding(properties), items = actions, enabled = bind 'fprEditEnabled' },
            },
            -- Use the SDK's row layout for a native button. Reserve enough
            -- vertical space for its complete bezel; constrain only its width.
            -- The path, not the button, takes the remaining horizontal space.
            f:row { fill_horizontal = 1, spacing = f:control_spacing(), height = 30,
                margin_bottom = f:control_spacing() / 2,
                f:static_text { title = 'ファイルパス :', place_vertical = 0.5,
                    visible = bind 'fprPostProcessingApplicationEnabled' },
                f:static_text { title = bind 'fprApplicationPath', width_in_chars = 12, fill_horizontal = 1,
                    place_vertical = 0.5, visible = bind 'fprPostProcessingApplicationEnabled',
                    truncation = 'middle', selectable = not dependencies.isWindows, tooltip = bind 'fprApplicationTooltip' },
                f:push_button { title = '選択…', width = 88, place_vertical = 0.5,
                    visible = bind 'fprPostProcessingApplicationEnabled', enabled = bind 'fprEditEnabled',
                    action = function() Dialog.editApplication(properties) end },
            },
        },
    }
end

return Dialog
