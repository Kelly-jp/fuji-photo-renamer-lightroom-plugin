local Exclusions = {}
local function failure(message) return nil, { code = 'InvalidExclusions', message = message } end

local function removeLiteral(text, pattern)
    local pieces, position = {}, 1
    while true do
        local first, last = text:find(pattern, position, true)
        if not first then pieces[#pieces + 1] = text:sub(position); break end
        pieces[#pieces + 1] = text:sub(position, first - 1); position = last + 1
    end
    return table.concat(pieces)
end

local function validStem(stem) return type(stem) == 'string' and #stem <= 65536 end

local function splitRules(text)
    local rules = {}
    text = text:gsub('\r\n', '\n'):gsub('\r', '\n')
    for line in (text .. '\n'):gmatch('(.-)\n') do
        local pattern = line:match('^%s*(.-)%s*$')
        if pattern ~= '' then rules[#rules + 1] = pattern end
    end
    return rules
end

local function safeText(text)
    return type(text) == 'string' and not text:find('[%z\1-\8\11\12\14-\31\127]')
end

function Exclusions.rules(text)
    if text == nil then text = '' end
    if not safeText(text) or #text > 16384 then
        return failure('除外文字列は16 KiB以内のテキストで、1行に1件指定してください。')
    end
    local rules = splitRules(text)
    if #rules > 128 then return failure('除外文字列は128件以内で指定してください。') end
    return rules
end

-- Bounded recovery for an old invalid preset. Never use these rules to export
-- until rules() accepts the newly committed value.
function Exclusions.editableRules(text)
    if text == nil then return {} end
    if not safeText(text) or #text > 65536 then return failure('登録済みの文字列を表示できません。') end
    local rules = splitRules(text)
    if #rules > 512 then return failure('登録済みの文字列を表示できません。') end
    return rules
end

function Exclusions.compile(text)
    local rules, err = Exclusions.rules(text)
    if not rules then return nil, err end
    local patterns, seen = {}, {}
    for _, pattern in ipairs(rules) do
        -- Also accept an already hyphenated source name; template literals are never filtered.
        for _, value in ipairs { pattern, (pattern:gsub('[ \t]+', '-')) } do
            if not seen[value] then patterns[#patterns + 1] = value; seen[value] = true end
        end
    end
    return function(stem)
        if not validStem(stem) then return failure('元ファイル名の形式または長さが不正です。') end
        if #patterns == 0 then return stem end
        -- Every change shortens the stem, so newly joined matches can be removed without a cycle.
        local before
        repeat
            before = stem
            for _, pattern in ipairs(patterns) do stem = removeLiteral(stem, pattern) end
        until stem == before
        return stem
    end
end

function Exclusions.apply(originalStem, text)
    if not validStem(originalStem) then return failure('元ファイル名の形式または長さが不正です。') end
    local apply, err = Exclusions.compile(text)
    if not apply then return nil, err end
    return apply(originalStem)
end

return Exclusions
