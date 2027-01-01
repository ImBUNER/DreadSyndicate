-- DreadSyndicate: Hall of Infamy (9 Bilingual Titles, Cumulative Reign Time, Fresh Blood & Throne Seized Alerts)

local _, DS = ...
DS.Infamy = {}

local CONSOLIDATION_SEC = 3600 -- 1h minimum reign before logging to written chronicle

local function HasFreshBlood(rec, now)
    local cfg = DS.db.config
    local need = cfg.freshBloodKills or 3
    local windowSec = (cfg.freshBloodDays or 7) * 86400
    local kills = rec.recentSoloKills or {}
    local valid = 0
    for i = #kills, 1, -1 do
        if (now - kills[i]) <= windowSec then
            valid = valid + 1
        else
            table.remove(kills, i)
        end
    end
    return valid >= need, valid
end

function DS.Infamy.EnsureInit()
    if not DS.db then return end
    DS.db.infamy = DS.db.infamy or {}
    for i = 1, #DS.INFAMY_TITLES do
        local def = DS.INFAMY_TITLES[i]
        if not DS.db.infamy[def.id] then
            DS.db.infamy[def.id] = {
                holder = nil,
                value = 0,
                since = 0,
                hibernating = false,
                totals = {},   -- [playerName] = { seconds = 0, reconquests = 0 }
                history = {},  -- { holder, dethroned, value, ts }
            }
        end
    end
end

function DS.Infamy.GetTitleLabel(titleId)
    local lang = DS.GetLang()
    for i = 1, #DS.INFAMY_TITLES do
        local def = DS.INFAMY_TITLES[i]
        if def.id == titleId then
            return lang == "ES" and def.es or def.en
        end
    end
    return titleId
end

function DS.Infamy.GetPlayerTitles(playerName)
    DS.Infamy.EnsureInit()
    playerName = DS.NormalizeName(playerName)
    local out = {}
    if playerName == "" or not DS.db then return out end
    for i = 1, #DS.INFAMY_TITLES do
        local def = DS.INFAMY_TITLES[i]
        local st = DS.db.infamy[def.id]
        if st and st.holder and DS.IsSamePlayer(st.holder, playerName) and not st.hibernating then
            out[#out + 1] = DS.Infamy.GetTitleLabel(def.id)
        end
    end
    return out
end

-- Returns highest-priority active Hall of Infamy throne definition + count of additional thrones
function DS.Infamy.GetPrimaryTitleDef(playerName)
    DS.Infamy.EnsureInit()
    playerName = DS.NormalizeName(playerName)
    if playerName == "" or not DS.db then return nil, 0, "" end
    local primaryDef = nil
    local count = 0
    for i = 1, #DS.INFAMY_TITLES do
        local def = DS.INFAMY_TITLES[i]
        local st = DS.db.infamy[def.id]
        if st and st.holder and DS.IsSamePlayer(st.holder, playerName) and not st.hibernating then
            if not primaryDef then primaryDef = def end
            count = count + 1
        end
    end
    if not primaryDef then return nil, 0, "" end
    local label = DS.GetLang() == "ES" and primaryDef.es or primaryDef.en
    return primaryDef, math.max(0, count - 1), label
end

function DS.Infamy.GetReignSummary(titleId)
    DS.Infamy.EnsureInit()
    local st = DS.db.infamy[titleId]
    if not st or not st.holder then
        return 0, 0, 0
    end
    local now = DS.Now()
    local curSec = st.hibernating and 0 or math.max(0, now - (st.since or now))
    local tot = st.totals[st.holder] or { seconds = 0, reconquests = 1 }
    local totalSec = (tot.seconds or 0) + curSec
    return curSec, totalSec, tot.reconquests or 1
end

function DS.Infamy.Recalculate(silent)
    if not DS.db then return end
    if DS.DeduplicateMembers then DS.DeduplicateMembers() end
    DS.Infamy.EnsureInit()
    local now = DS.Now()

    for i = 1, #DS.INFAMY_TITLES do
        local def = DS.INFAMY_TITLES[i]
        local st = DS.db.infamy[def.id]
        local bestName, bestVal = nil, 0

        for name, rec in pairs(DS.db.members) do
            local val = DS.SafeNum(rec[def.metric], 0)
            local eligible = val >= (def.minVal or 1)
            if eligible and def.id == "PHANTOM" then
                eligible = HasFreshBlood(rec, now)
            end
            if eligible and val > bestVal then
                bestVal = val
                bestName = name
            end
        end

        -- Check if current Phantom holder hibernated
        if def.id == "PHANTOM" and st.holder and DS.db.members[st.holder] then
            local fresh = HasFreshBlood(DS.db.members[st.holder], now)
            st.hibernating = not fresh
        end

        -- Strict ">" tie-breaker: challenger must strictly exceed current holder's mark
        local currentVal = (st.holder and DS.db.members[st.holder]) and DS.SafeNum(DS.db.members[st.holder][def.metric], 0) or 0
        local shouldSwitch = false
        if bestName and bestName ~= st.holder then
            if not st.holder or st.hibernating or bestVal > currentVal then
                shouldSwitch = true
            end
        elseif bestName and bestName == st.holder then
            st.value = bestVal
            st.hibernating = false
        end

        if shouldSwitch then
            local prevHolder = st.holder
            if prevHolder and st.since > 0 then
                local reigned = math.max(0, now - st.since)
                st.totals[prevHolder] = st.totals[prevHolder] or { seconds = 0, reconquests = 1 }
                st.totals[prevHolder].seconds = st.totals[prevHolder].seconds + reigned
                if reigned >= CONSOLIDATION_SEC then
                    table.insert(st.history, 1, {
                        holder = bestName,
                        dethroned = prevHolder,
                        value = bestVal,
                        ts = now,
                    })
                    while #st.history > 30 do table.remove(st.history) end
                end
            end

            st.holder = bestName
            st.value = bestVal
            st.since = now
            st.hibernating = false
            st.totals[bestName] = st.totals[bestName] or { seconds = 0, reconquests = 0 }
            st.totals[bestName].reconquests = (st.totals[bestName].reconquests or 0) + 1

            if not silent then
                local alert = {
                    id = DS.GenID("THRONE"),
                    kind = "THRONE",
                    titleId = def.id,
                    newHolder = bestName,
                    prevHolder = prevHolder or "",
                    value = bestVal,
                    ts = now,
                }
                table.insert(DS.db.pendingAlerts, alert)
                DS.Comm.SendGuild("THRONE", { def.id, bestName, prevHolder or "", tostring(bestVal) })
                DS.FireCallback("THRONE_SEIZED", alert)
            end
        end
    end

    DS.FireCallback("INFAMY_UPDATED")
end

DS.Comm.Register("THRONE", function(fields, sender)
    if not DS.db or sender == DS.player.name then return end
    local alert = {
        id = DS.GenID("RTHRONE"),
        kind = "THRONE",
        titleId = fields[1] or "CHAMPION",
        newHolder = fields[2] or sender,
        prevHolder = fields[3] or "",
        value = tonumber(fields[4]) or 0,
        ts = DS.Now(),
    }
    table.insert(DS.db.pendingAlerts, alert)
    DS.FireCallback("THRONE_SEIZED", alert)
    DS.FireCallback("INFAMY_UPDATED")
end)

DS.RegisterCallback("DB_READY", function() DS.Infamy.EnsureInit() end)
DS.RegisterCallback("CORE_LOGIN", function() DS.Infamy.Recalculate(true) end)
