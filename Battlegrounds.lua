-- DreadSyndicate: Battlegrounds Archive (Strictly isolated from World PvP Blood Ledger)
-- 100% WoW Forever 16001 Secret-Value safe scoreboard capture with post-match retry.

local _, DS = ...
DS.Battlegrounds = {}

local activeBG = nil
local retryCount = 0

local function IsInBattleground()
    if not _G.IsInInstance then return false end
    local inInst, instType = _G.IsInInstance()
    if DS.IsSecret(inInst) or DS.IsSecret(instType) then return false end
    return inInst and instType == "pvp"
end

local function CollectGuildmatesInGroup()
    local mates = {}
    if not _G.GetNumGroupMembers or not DS.db then return mates end
    local n = DS.SafeNum(_G.GetNumGroupMembers(), 0)
    local prefix = (_G.IsInRaid and DS.SafeBool(_G.IsInRaid(), false)) and "raid" or "party"
    for i = 1, n do
        local unit = prefix .. i
        if _G.UnitExists and DS.SafeBool(_G.UnitExists(unit), false) then
            local name = DS.ResolveCanonicalMemberName(DS.GetUnitFullName(unit))
            if name ~= "" and not DS.IsSamePlayer(name, DS.player.name) and DS.db.members[name] then
                mates[#mates + 1] = name
            end
        end
    end
    return mates
end

local function ReadScoreboardSafely()
    local rows = {}
    -- Support 12.0 C_PvP.GetScoreInfo AND classic GetBattlefieldScore fallback
    local numScores = _G.GetNumBattlefieldScores and DS.SafeNum(_G.GetNumBattlefieldScores(), 0) or 0
    if numScores <= 0 then return nil, false end

    local sawSecret = false
    for i = 1, numScores do
        local name, kb, hk, deaths, honor, faction, classToken, dmg, heal
        if _G.C_PvP and _G.C_PvP.GetScoreInfo then
            local info = _G.C_PvP.GetScoreInfo(i)
            if info then
                if DS.IsSecret(info.name) or DS.IsSecret(info.damageDone) or DS.IsSecret(info.healingDone) then
                    sawSecret = true
                else
                    name = DS.NormalizeName(info.name)
                    kb = DS.SafeNum(info.killingBlows, 0)
                    hk = DS.SafeNum(info.honorableKills, 0)
                    deaths = DS.SafeNum(info.deaths, 0)
                    honor = DS.SafeNum(info.honorGained, 0)
                    faction = DS.SafeNum(info.faction, 0)
                    classToken = DS.SafeStr(info.classToken, "WARRIOR")
                    dmg = DS.SafeNum(info.damageDone, 0)
                    heal = DS.SafeNum(info.healingDone, 0)
                end
            end
        elseif _G.GetBattlefieldScore then
            local sName, sKB, sHK, sD, sHonor, sFac, _, _, _, sClass, sDmg, sHeal = _G.GetBattlefieldScore(i)
            if DS.IsSecret(sName) or DS.IsSecret(sDmg) or DS.IsSecret(sHeal) then
                sawSecret = true
            else
                name = DS.NormalizeName(sName)
                kb = DS.SafeNum(sKB, 0)
                hk = DS.SafeNum(sHK, 0)
                deaths = DS.SafeNum(sD, 0)
                honor = DS.SafeNum(sHonor, 0)
                faction = DS.SafeNum(sFac, 0)
                classToken = DS.SafeStr(sClass, "WARRIOR")
                dmg = DS.SafeNum(sDmg, 0)
                heal = DS.SafeNum(sHeal, 0)
            end
        end

        if name and name ~= "" then
            rows[#rows + 1] = {
                name = name,
                kb = kb,
                hk = hk,
                deaths = deaths,
                honor = honor,
                faction = faction, -- 0 = Horde, 1 = Alliance
                class = classToken,
                damage = dmg,
                healing = heal,
            }
        end
    end

    return rows, sawSecret
end

function DS.Battlegrounds.FinalizeMatch(winnerFaction, forcedRows)
    if not activeBG or activeBG.finalized or not DS.db then return end

    local rows, sawSecret = forcedRows, false
    if not rows then
        rows, sawSecret = ReadScoreboardSafely()
        if (not rows or #rows == 0 or sawSecret) and retryCount < 4 then
            retryCount = retryCount + 1
            if _G.C_Timer and _G.C_Timer.After then
                _G.C_Timer.After(0.5, function()
                    DS.Battlegrounds.FinalizeMatch(winnerFaction)
                end)
                return
            end
        end
    end

    activeBG.finalized = true
    rows = rows or {}

    local playerRow = nil
    local playerFactionId = (DS.player.faction == "Horde") and 0 or 1
    local won = (winnerFaction ~= nil) and (winnerFaction == playerFactionId) or false

    -- Rank healing & damage for Top-2 Match Healing / #1 Team Healing / Top Damage medals
    local allHeals, teamHeals, teamDmgs = {}, {}, {}
    for i = 1, #rows do
        local r = rows[i]
        allHeals[#allHeals + 1] = r.healing
        if r.faction == playerFactionId then
            teamHeals[#teamHeals + 1] = r.healing
            teamDmgs[#teamDmgs + 1] = r.damage
        end
        if r.name == DS.player.name then
            playerRow = r
        end
    end
    table.sort(allHeals, function(a, b) return a > b end)
    table.sort(teamHeals, function(a, b) return a > b end)
    table.sort(teamDmgs, function(a, b) return a > b end)

    local myHeal = playerRow and playerRow.healing or 0
    local myDmg = playerRow and playerRow.damage or 0
    local isTop2MatchHeal = (myHeal > 0) and (#allHeals >= 1) and (myHeal >= (allHeals[math.min(2, #allHeals)] or 0))
    local isTop1TeamHeal = (myHeal > 0) and (#teamHeals >= 1) and (myHeal >= teamHeals[1])
    local isTopDmg = (myDmg > 0) and (#teamDmgs >= 1) and (myDmg >= teamDmgs[1])

    local medals = {}
    if isTop2MatchHeal or isTop1TeamHeal then medals[#medals + 1] = "TOP_HEAL" end
    if isTopDmg then medals[#medals + 1] = "TOP_DMG" end
    if won then medals[#medals + 1] = "VICTORY" end

    local guildmates = CollectGuildmatesInGroup()
    local duration = math.max(60, DS.Now() - (activeBG.startedAt or DS.Now()))

    local pts = 0
    local cfgPts = DS.db.config.points
    if #guildmates > 0 then
        pts = won and (cfgPts.bgWin or 15) or (cfgPts.bgLoss or 5)
        if isTop2MatchHeal or isTop1TeamHeal or isTopDmg then
            pts = pts + (cfgPts.bgMvp or 5)
        end
    end

    local record = {
        id = DS.GenID("BG"),
        ts = DS.Now(),
        bgKey = activeBG.bgKey,
        bgName = activeBG.bgName,
        won = won,
        deserted = false,
        duration = duration,
        kb = playerRow and playerRow.kb or 0,
        deaths = playerRow and playerRow.deaths or 0,
        hk = playerRow and playerRow.hk or 0,
        damage = myDmg,
        healing = myHeal,
        honor = playerRow and playerRow.honor or 0,
        isTop2Heal = isTop2MatchHeal or isTop1TeamHeal,
        isTopDmg = isTopDmg,
        medals = medals,
        guildmates = guildmates,
        pts = pts,
        scoreboard = rows,
    }

    table.insert(DS.db.bgHistory, 1, record)
    local maxBG = DS.db.config.maxBGLog or 100
    while #DS.db.bgHistory > maxBG do
        table.remove(DS.db.bgHistory)
    end

    -- Eternal Totals Update
    if DS.IsMember() then
        local rec = DS.EnsureMemberRecord(DS.player.name, DS.player.class, DS.player.level, DS.player.rankLvl)
        if rec then
            rec.bgPlayed = (rec.bgPlayed or 0) + 1
            if won then rec.bgWins = (rec.bgWins or 0) + 1 end
            if record.isTop2Heal then rec.bgTopHeal = (rec.bgTopHeal or 0) + 1 end
            rec.pts = (rec.pts or 0) + pts
        end
        if DS.Trials and DS.Trials.OnBGComplete then
            DS.Trials.OnBGComplete(record)
        end
        if DS.Infamy and DS.Infamy.Recalculate then
            DS.Infamy.Recalculate()
        end
    end

    DS.FireCallback("BG_HISTORY_UPDATED", record)
    activeBG = nil
    retryCount = 0
end

local function CheckBGState()
    if IsInBattleground() then
        if not activeBG then
            local zone = ""
            if _G.GetInstanceInfo then
                local okI, instName = pcall(_G.GetInstanceInfo)
                if okI then zone = DS.Trim(DS.SafeStr(instName, "")) end
            end
            if zone == "" and _G.GetRealZoneText then
                zone = DS.Trim(DS.SafeStr(_G.GetRealZoneText(), ""))
            end
            if zone == "" then zone = "Warsong Gulch" end
            activeBG = {
                bgKey = DS.Data.ResolveBGKey(zone),
                bgName = zone,
                startedAt = DS.Now(),
                finalized = false,
            }
            retryCount = 0
        end
        local winner = _G.GetBattlefieldWinner and _G.GetBattlefieldWinner()
        if winner ~= nil and not DS.IsSecret(winner) then
            DS.Battlegrounds.FinalizeMatch(DS.SafeNum(winner, -1))
        end
    else
        -- Left BG early without finalizing -> Anti-desertion check
        if activeBG and not activeBG.finalized and (DS.Now() - activeBG.startedAt) > 60 then
            local mates = CollectGuildmatesInGroup()
            if #mates > 0 and DS.IsMember() then
                table.insert(DS.db.auditAlerts, 1, {
                    id = DS.GenID("DESERT"),
                    ts = DS.Now(),
                    player = DS.player.name,
                    reason = "BG_DESERTION",
                    bgKey = activeBG.bgKey,
                })
                DS.Comm.SendGuild("DESERT", { DS.player.name, activeBG.bgKey })
            end
        end
        activeBG = nil
    end
end

DS.Comm.Register("DESERT", function(fields, sender)
    if not DS.db or not DS.IsCommand() then return end
    table.insert(DS.db.auditAlerts, 1, {
        id = DS.GenID("RDESERT"),
        ts = DS.Now(),
        player = DS.NormalizeName(fields[1] or sender),
        reason = "BG_DESERTION",
        bgKey = fields[2] or "WSG",
    })
    DS.FireCallback("COMMAND_UPDATED")
end)

local bgFrame = _G.CreateFrame("Frame", "DreadSyndicateBGFrame")
bgFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
bgFrame:RegisterEvent("UPDATE_BATTLEFIELD_STATUS")
bgFrame:RegisterEvent("UPDATE_BATTLEFIELD_SCORE")
bgFrame:RegisterEvent("PVP_MATCH_COMPLETE")
bgFrame:SetScript("OnEvent", function(_, event, winner)
    if event == "PVP_MATCH_COMPLETE" then
        if activeBG and not activeBG.finalized then
            DS.Battlegrounds.FinalizeMatch(DS.SafeNum(winner, -1))
        end
    else
        CheckBGState()
    end
end)
