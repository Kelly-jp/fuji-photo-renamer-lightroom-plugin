local function properties(initial, options)
    local values, observers, deferred = {}, {}, {}
    options = options or {}
    for key, value in pairs(initial or {}) do values[key] = value end
    local methods = {}
    function methods:addObserver(key, owner, callback)
        observers[key] = observers[key] or {}
        observers[key][owner] = callback
    end
    function methods:removeObserver(key, owner) if observers[key] then observers[key][owner] = nil end end
    local proxy
    proxy = setmetatable({}, {
        __index = function(_, key) return methods[key] or values[key] end,
        __newindex = function(_, key, value)
            if values[key] == value then return end
            if options.beforeWrite then options.beforeWrite(key, value) end
            values[key] = value
            for owner, callback in pairs(observers[key] or {}) do
                if options.defer and options.defer(key) then
                    local o, fn = owner, callback
                    deferred[#deferred + 1] = function() fn(o, proxy, key, value) end
                else callback(owner, proxy, key, value) end
            end
            if options.afterWrite then options.afterWrite(key, value) end
        end,
    })
    return proxy, function()
        local total = 0
        for _, entries in pairs(observers) do for _ in pairs(entries) do total = total + 1 end end
        return total
    end, function()
        local pending = deferred
        deferred = {}
        for _, call in ipairs(pending) do call() end
    end
end
return properties
