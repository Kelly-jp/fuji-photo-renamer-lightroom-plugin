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
    { key = 'fprMeasurePerformance', default = false },
}
local modes = { same_directory = true, parent_directory = true, same_then_parent = true }
local observedKeys = { 'fprTemplate', 'fprRawSearchMode', 'fprOmitDuplicateManufacturer', 'fprRemoveC2pa',
    'fprExcludedStrings', 'fprPostProcessing', 'fprPostProcessingApplication', 'fprUseCatalogMetadata', 'fprMeasurePerformance' }
local sessions = setmetatable({}, { __mode = 'k' })
local sample = { captureDateTime = '2026:10:08 12:34:56', cameraMaker = 'FUJIFILM', camera = 'X-H2S',
    lensMaker = 'FUJIFILM Corporation', lens = 'XF100-400mm', filmSim = 'PROVIA' }

local function setting(properties, key)
    if properties[key] ~= nil then return properties[key] end
    for _, field in ipairs(Dialog.exportPresetFields) do if field.key == key then return field.default end end
end

function Dialog.preview(properties, photo, validateSettingsOnly)
    local parsed, err = parser.parse(setting(properties, 'fprTemplate'))
    if not parsed then return nil, err.message end
    if not modes[setting(properties, 'fprRawSearchMode')] then return nil, 'RAW 探索方法を選択してください。' end
    if type(setting(properties, 'fprOmitDuplicateManufacturer')) ~= 'boolean'
        or type(setting(properties, 'fprUseCatalogMetadata')) ~= 'boolean'
        or type(setting(properties, 'fprMeasurePerformance')) ~= 'boolean'
        or type(setting(properties, 'fprRemoveC2pa')) ~= 'boolean' then return nil, 'チェックボックスの設定値が不正です。' end
    local valid, postError = postProcessing.validate(setting(properties, 'fprPostProcessing'), setting(properties, 'fprPostProcessingApplication'))
    if not valid then return nil, postError end
    local original = photo and photo.original or 'DSCF1234'
    local cleaned, filterError = exclusions.apply(original, setting(properties, 'fprExcludedStrings'))
    if not cleaned then return nil, filterError.message end
    if not validateSettingsOnly and parsed.tokens.Original and not cleaned:find('%S') then
        return nil, '除外文字列の削除後、{Original}に使う元ファイル名が空になりました。'
    end
    local candidate, tokenError = tokens.resolve(parsed, photo and photo.metadata or sample, {
        -- A sample name fully removed by a rule must not prevent exporting different real photos.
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
    if owner and owner.editingExclusions then
        return '除外文字列を編集中です。「編集を完了」を押してから書き出してください。'
    end
    local filename, message, _, parsed = Dialog.preview(properties, nil, true)
    if not filename then return message end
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

local function refresh(properties)
    migrateTemplate(properties)
    local owner = sessions[properties]
    local reason, parsed = Dialog.cannotExportBecause(properties)
    local plan = parsed and tokens.metadataPlan(parsed, properties.fprUseCatalogMetadata)
    -- 未取得の項目が必要になったら、取得中の古い結果も破棄する。
    if plan and owner and owner.previewPlan then
        local stale = plan.files and not owner.previewPlan.files
        for field in pairs(plan.catalog) do
            if not owner.previewPlan.catalog[field] then stale = true end
        end
        if stale then
            owner.generation = owner.generation + 1
            owner.photo, owner.readError, owner.previewPlan = nil, nil, nil
            owner.source = 'サンプル情報：選択中の写真でプレビューを更新してください。'
        end
    end
    properties.fprExclusionsEditing = owner and owner.editingExclusions == true or false
    properties.fprExclusionsEditButtonTitle = properties.fprExclusionsEditing and '編集を完了' or '除外文字列を編集…'
    properties.fprPostProcessingApplicationEnabled = properties.fprPostProcessing == 'open_application'
    local filename, message, details = Dialog.preview(properties, owner and owner.photo)
    properties.fprPreview = filename or 'プレビューを作成できません。'
    properties.fprPreviewSource = owner and owner.source or 'ファイル名プレビュー（サンプル情報）'
    properties.fprPreviewStatus = (owner and owner.photo and owner.photo.warnings and owner.photo.warnings ~= '' and owner.photo.warnings .. '\n' or '') .. (owner and owner.readError and owner.readError .. '\n' or '') .. (message or ('空欄：' .. (#details.missingTokens > 0 and table.concat(details.missingTokens, ', ') or 'なし')
        .. ' / 省略：' .. (#details.omittedTokens > 0 and table.concat(details.omittedTokens, ', ') or 'なし')))
    properties.LR_cantExportBecause = reason
    if owner then owner.reason = properties.LR_cantExportBecause end
    local source = '固定文字と元のファイル名'
    if plan and next(plan.catalog) then
        source = plan.files and 'カタログとファイルの情報' or 'カタログの情報'
    elseif plan and plan.files then
        source = 'ファイルの情報（XMP → RAW → JPG）'
    end
    properties.fprExportStatus = reason or (source .. 'を使って、このテンプレートで保存します。同名時だけ番号を付けます。')
end

function Dialog.endDialog(properties)
    local owner = sessions[properties]
    if owner then
        for _, key in ipairs(observedKeys) do properties:removeObserver(key, owner) end
        if owner.reason and properties.LR_cantExportBecause == owner.reason then properties.LR_cantExportBecause = nil end
        sessions[properties] = nil
    end
    properties.fprExclusionsEditing = false
    properties.fprPostProcessingApplicationEnabled = false
end

function Dialog.startDialog(properties)
    Dialog.endDialog(properties)
    for _, field in ipairs(Dialog.exportPresetFields) do
        if properties[field.key] == nil then properties[field.key] = field.default end
    end
    migrateTemplate(properties)
    local owner = { generation = 0, source = 'ファイル名プレビュー（サンプル情報）' }
    sessions[properties] = owner
    for _, key in ipairs(observedKeys) do
        properties:addObserver(key, owner, function(_, propertyTable, changedKey)
            if changedKey == 'fprRawSearchMode' or changedKey == 'fprUseCatalogMetadata' then
                owner.generation = owner.generation + 1
                owner.photo, owner.readError, owner.previewPlan = nil, nil, nil
                owner.source = 'ファイル名プレビュー（サンプル情報）：取得設定を変更しました。'
            end
            refresh(propertyTable)
        end)
    end
    refresh(properties)
end

function Dialog.requestPreview(properties)
    local owner = sessions[properties]
    if not owner or not dependencies.readPreview then return end
    owner.generation = owner.generation + 1
    local reason, parsed = Dialog.cannotExportBecause(properties)
    if reason then return end
    local plan = tokens.metadataPlan(parsed, properties.fprUseCatalogMetadata)
    owner.previewPlan = plan
    local generation, mode = owner.generation, properties.fprRawSearchMode
    owner.source = '選択中の写真を取得中…（下の候補は取得前の情報です）'
    refresh(properties)
    dependencies.tasks.startAsyncTask(function()
        local function isCanceled()
            return sessions[properties] ~= owner or owner.generation ~= generation
        end
        if isCanceled() then return end
        local ok, photo, message = dependencies.tasks.pcall(function() return dependencies.readPreview(mode, plan, isCanceled) end)
        if isCanceled() then return end
        if not ok then message, photo = tostring(photo), nil end
        owner.photo = photo
        owner.readError = not photo and (message or '写真情報を取得できません。') or nil
        owner.source = photo and ('ファイル名プレビュー：' .. photo.original .. '（衝突時の番号は保存時に確定）')
            or '写真情報の取得失敗（サンプル情報を表示）'
        refresh(properties)
    end)
end

function Dialog.sections(f, properties)
    local tokenButtons = {}
    local names = { 'Date', 'Time', 'DateTime', 'Original', 'CameraMaker', 'Camera', 'LensMaker', 'Lens', 'FilmSim' }
    for _, name in ipairs(names) do
        local token = '{' .. name .. '}'
        tokenButtons[#tokenButtons + 1] = f:push_button {
            title = token,
            action = function()
                local template = properties.fprTemplate
                if type(template) ~= 'string' then template = '' end
                properties.fprTemplate = template .. token
            end,
        }
    end
    return {
        {
            title = 'Fuji Photo Renamer：ファイル名の設定',
            bind_to_object = properties,
            f:static_text { title = '保存先・元の写真と同じフォルダー・サブフォルダーは下の「書き出し場所」で指定します。', width_in_chars = 65, height_in_lines = -1 },
            f:static_text { title = 'ファイル名テンプレート', width_in_chars = 65 },
            f:edit_field { value = bind 'fprTemplate', immediate = true, width_in_chars = 65 },
            f:static_text { title = 'トークンをクリックするとテンプレート末尾へ追加します。区切りの _ や - は入力欄で編集してください。拡張子は出力形式から自動で付きます。', width_in_chars = 65, height_in_lines = -1 },
            f:row(tokenButtons),
            f:static_text { title = '元ファイル名から削除する文字列（1行に1件、複数指定可）', width_in_chars = 65 },
            f:push_button { title = bind 'fprExclusionsEditButtonTitle', action = function()
                local owner = sessions[properties]
                if owner then owner.editingExclusions = not owner.editingExclusions; refresh(properties) end
            end },
            f:edit_field { value = bind 'fprExcludedStrings', enabled = bind 'fprExclusionsEditing', immediate = true, width_in_chars = 65, height_in_lines = 4, wraps = true },
            f:static_text { title = '改行：MacはOption＋Return、WindowsはCtrl＋J。入力後に「編集を完了」を押してください。', width_in_chars = 65, height_in_lines = -1 },
            f:static_text { title = '例：-DxO_DeepPRIME XD2s_XD。元名の拡張子を除いた部分から文字列をすべて削除し、その後でテンプレートを適用します。英字の大小文字は区別します。テンプレートの固定文字や他のメタデータは削除しません。', width_in_chars = 65, height_in_lines = -1 },
            f:static_text { title = bind 'fprPreviewSource', width_in_chars = 65 },
            f:edit_field { value = bind 'fprPreview', enabled = false, width_in_chars = 65, height_in_lines = 3 },
            f:static_text { title = '初期サンプル：撮影日時 2026-10-08 12:34:56、FUJIFILM / X-H2S / FUJIFILM / XF100-400mm、PROVIA、元名 DSCF1234、JPEG。仮想コピーの FilmSim や衝突番号は書き出し時に変わる場合があります。', width_in_chars = 65, height_in_lines = -1 },
            f:push_button { title = '選択中の写真でプレビューを更新', action = function() Dialog.requestPreview(properties) end },
            f:static_text { title = bind 'fprPreviewStatus', width_in_chars = 65, height_in_lines = -1 },
            f:checkbox { title = '撮影日時・カメラメーカー・機種・レンズ名にカタログの値を使う', value = bind 'fprUseCatalogMetadata' },
            f:static_text { title = 'カタログとファイルで値が異なる場合があります。レンズメーカーと FilmSim は引き続きファイルから取得します。', width_in_chars = 65, height_in_lines = -1 },
            f:static_text { title = 'JPG に対応する RAW の探索方法', width_in_chars = 65 },
            f:popup_menu { value = bind 'fprRawSearchMode', items = {
                { title = 'JPG と同じフォルダー', value = 'same_directory' },
                { title = 'JPG の 1 つ上のフォルダー', value = 'parent_directory' },
                { title = '同じフォルダー → 見つからなければ 1 つ上', value = 'same_then_parent' },
            } },
            f:checkbox { title = 'カメラメーカーとレンズメーカーが同じ場合は、レンズメーカーを省略する', value = bind 'fprOmitDuplicateManufacturer' },
            f:checkbox { title = '書き出し JPEG の C2PA / Content Credentials を削除する', value = bind 'fprRemoveC2pa' },
            f:static_text { title = 'ON の場合、新しい書き出し JPEG の作業コピーから来歴と他の JUMBF 情報を除去します。元 RAW / JPG / XMP は変更しません。削除・画像保持の検証に失敗した写真は保存しません。', width_in_chars = 65, height_in_lines = -1 },
            f:checkbox { title = '性能計測ログを記録する（診断用）', value = bind 'fprMeasurePerformance' },
            f:static_text { title = bind 'fprExportStatus', width_in_chars = 65, height_in_lines = -1 },
            f:static_text { title = '同名時は _001、_002 を付加し、既存ファイルを上書きしません。「このカタログに追加」とスタックへの追加は適用しません。', width_in_chars = 65, height_in_lines = -1 },
        },
    }
end

function Dialog.postProcessingSections(f, properties)
    return {
        {
            title = '後処理', bind_to_object = properties,
            f:popup_menu { value = bind 'fprPostProcessing', items = {
                { title = '何もしない', value = 'none' },
                { title = 'Finder / Explorerで保存先を表示', value = 'reveal' },
                { title = '指定したアプリケーションで開く', value = 'open_application' },
            } },
            f:row {
                fill_horizontal = 1,
                spacing = f:control_spacing(),
                f:edit_field {
                    value = bind 'fprPostProcessingApplication',
                    enabled = bind 'fprPostProcessingApplicationEnabled',
                    immediate = true,
                    width_in_chars = 40,
                    fill_horizontal = 1,
                },
                f:push_button {
                    title = '選択…',
                    enabled = bind 'fprPostProcessingApplicationEnabled',
                    action = function()
                        if not properties.fprPostProcessingApplicationEnabled then return end
                        local paths = dependencies.dialogs.runOpenPanel { title = '書き出したJPEGを開くアプリケーション',
                            canChooseFiles = true, canChooseDirectories = false, allowsMultipleSelection = false,
                            fileTypes = { 'app', 'exe' } }
                        if paths and paths[1] then properties.fprPostProcessingApplication = paths[1] end
                    end,
                },
            },
            f:static_text { title = '保存とC2PA処理に成功した最終JPEGだけを渡します。保存先の表示はフォルダーごとに1回です。キャンセル時は後処理を実行しません。', width_in_chars = 65, height_in_lines = -1 },
        },
    }
end

return Dialog
