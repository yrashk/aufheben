local json = require "dkjson"
local run = require "protocol"

local function same(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" or a == json.null or b == json.null then return false end
    for k,v in pairs(a) do if not same(v,b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

local generated, replayed, skipped = 0, 0, 0
for _, name in ipairs{"fixtures", "extra"} do
    local file <close> = assert(io.open("../../fixtures/"..name..".json"))
    local data = assert(json.decode(file:read("a"), 1, json.null))
    for i, row in ipairs(data.runs) do
        local p = row.program
        if p.kind == "list" and row.result.status == "fail" then
            local replay = run{op="replay", program=p, blob=row.result.blob}
            assert(replay.blob == row.result.blob and same(replay.event, row.trace[#row.trace]), i)
            replayed, skipped = replayed+1, skipped+1
        elseif p.kind == "integer" or p.kind == "boolean" or p.kind == "dependent" or p.kind == "list" then
            local actual = run{program=p,seed=row.seed,budget=data.settings.test_cases}
            assert(same(actual.trace,row.trace) and same(actual.result,row.result), name.." "..i)
            generated = generated+1
            if row.result.status == "fail" then
                local replay = run{op="replay", program=p, blob=actual.result.blob}
                assert(replay.blob == row.result.blob and same(replay.event, row.trace[#row.trace]), i)
                replayed = replayed+1
            end
        else
            skipped = skipped+1
        end
    end
end
print(generated, "generation traces", replayed, "final replays", skipped, "generation traces skipped")

local packet = {kind="counted-sum", lo=0, hi=11, fail_at=1, shrink=false}
local first = run({program=packet, seed=0, budget=32})
assert(#first.trace == 7 and first.result.blob == "AXicVcu5DQAwCARBY1nm679fkJaEC26ijdML6XO4IKDwwOAvpssCGfsAuA==")
for i=3,6 do
    assert(first.trace[i].phase == "unreported" and first.trace[i].choice_nodes == json.null)
end
assert(first.trace[7].phase == "final" and first.trace[7].verdict == "fail")
packet.fail_at = 122
assert(run({program=packet, op="replay", blob=first.result.blob}).event.verdict == "pass")
assert(#run({program=packet, seed=0, budget=32}).trace == 32)
