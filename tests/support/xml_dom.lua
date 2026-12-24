-- Test-only DOM. Native tests run from the repository root on macOS.
local function transform(mode, data)
    local filename = os.tmpname()
    assert(filename:match('^/tmp/[%w_%-]+$'))
    local f = assert(io.open(filename, 'wb'))
    assert(f:write(data)); assert(f:close())
    local pipe = assert(io.popen('python3 tests/support/xml_dom.py ' .. mode .. ' ' .. filename))
    local text = pipe:read('*a')
    local ok = pipe:close()
    assert(os.remove(filename)); assert(ok)
    return text
end
local function unhex(s)
    return (s:gsub('..', function(pair) return string.char(tonumber(pair, 16)) end))
end
local Node = {}
Node.__index = Node
function Node:name() return self.localName, self.namespace end
function Node:type() return 'element' end
function Node:childCount() return #self end
function Node:childAtIndex(index) return self[index] end
function Node:attributes() return self.attrs end
function Node:text() return self.value end
local function fromText(text)
    local stack, root = {}
    for line in text:gmatch('[^\n]+') do
        -- Python の標準出力は Windows では CRLF になる。
        line = line:gsub('\r$', '')
        local parent = stack[#stack]
        if line == '/' then
            table.remove(stack)
        else
            local kind, ns, key, text = line:match('^([EA]) (%x*) (%x+) (%x*)$')
            assert(kind, 'Invalid XML')
            local name, namespace, value = unhex(key), unhex(ns), unhex(text)
            if kind == 'A' then
                parent.attrs[namespace .. name] = { namespace = namespace, name = name, value = value }
            else
                local node = setmetatable({ namespace = namespace, localName = name, value = value, attrs = {} }, Node)
                stack[#stack + 1] = node
                if parent then parent[#parent + 1] = node else root = node end
            end
        end
    end
    assert(root and #stack == 0)
    return root
end
return {
    fromText = fromText,
    parseXml = function(data) return fromText(transform('xml', data)) end,
    digest = function(data) return (transform('digest', data):gsub('%s', '')) end,
}
