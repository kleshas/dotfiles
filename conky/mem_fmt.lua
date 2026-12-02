local mem_fmt = {}

local function trim(s)
    return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

function mem_fmt.top_mem(rank)
    local idx = tonumber(rank) or 1
    local res = trim(conky_parse("${top_mem mem_res " .. idx .. "}"))
    if res == "" then
        return "n/a"
    end
    return res
end

conky_top_mem = mem_fmt.top_mem

return mem_fmt
