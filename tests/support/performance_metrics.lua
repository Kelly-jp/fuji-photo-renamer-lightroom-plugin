-- Optional aggregate timings with an injected wall clock. Never capture file names or metadata.
local Metrics = {}
local stages = { 'render_wait', 'source_search', 'source_xmp', 'source_raw', 'source_jpeg',
    'catalog', 'render_metadata', 'name_prepare', 'naming', 'c2pa', 'save', 'name_search', 'move', 'post_processing', 'total' }

function Metrics.new(clock)
    local values = {}
    local record = {}
    for _, stage in ipairs(stages) do values[stage] = { count = 0, seconds = 0 } end

    function record.start()
        local ok, result = pcall(clock)
        if ok and type(result) == 'number' and result == result and math.abs(result) < math.huge then return result end
    end

    function record.finish(stage, start)
        local value = values[stage]
        if not value or start == nil then return end
        local stop = record.start()
        if stop and stop >= start then
            value.count = value.count + 1
            value.seconds = value.seconds + (stop - start)
        end
    end

    function record.summary(total, saved, failed, skipped, canceled, c2pa)
        local parts = { string.format('FPR performance: selected=%d saved=%d failed=%d skipped=%d canceled=%s c2pa_enabled=%s',
            total, saved, failed, skipped, tostring(not not canceled), tostring(not not c2pa)) }
        for _, stage in ipairs(stages) do
            local value = values[stage]
            parts[#parts + 1] = string.format('%s=%d/%.3fs', stage, value.count, value.seconds)
        end
        return table.concat(parts, ' ')
    end

    return record
end

return Metrics
