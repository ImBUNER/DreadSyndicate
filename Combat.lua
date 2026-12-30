-- DreadSyndicate: WoW Forever 16001 Compliant Open-World PvP Combat Engine
-- ZERO COMBAT_LOG_EVENT_UNFILTERED (forbidden in 16001 / 12.0 Midnight engine).
-- Uses strict IsInInstance() isolation, Secret-Value guards, PLAYER_PVP_KILLS_CHANGED,
-- hostile unit state tracking, Layer ID extraction, multi-kill streaks & auto-Vendetta.

local _, DS = ...
DS.Combat = {}

local recentEnemies = {}   -- [name] = { name, guid, class, level, faction, lastSeen, engagedAt, wasAlive, deadReportedAt }
local recentKillDedupe = {} -- [name] = timestamp (prevents 3s duplicate triggers)
local lastDeathAt = 0
local deathLocked = false  -- Prevents double PLAYER_DEAD (e.g. on spirit release) until PLAYER_ALIVE / PLAYER_UNGHOST
local lastLifetimeHK = 0
local duelGraceUntil = 0
local inCombat = false

-- Active local multi-kill streak state (45s window, extended to 60s if still in PvP combat)
local streakState = {
    count = 0,
    lastKillAt = 0,
}

-- ============================================================================
-- Environment & Group Helpers
-- ============================================================================

function DS.Combat.IsOpenWorld()
    if not _G.IsInInstance then return true end
    local inInst, instType = _G.IsInInstance()
    if DS.IsSecret(inInst) or DS.IsSecret(instType) then return false end
    return (not inInst) or (instType == "none")
end

function DS.Combat.GetGroupMode()
    local inRaid = _G.IsInRaid and DS.SafeBool(_G.IsInRaid(), false) or false
    if inRaid then return "RAID", DS.SafeNum(_G.GetNumGroupMembers and _G.GetNumGroupMembers(), 5) end
    local inGroup = _G.IsInGroup and DS.SafeBool(_G.IsInGroup(), false) or false
    if not inGroup then return "SOLO", 1 end
    local size = DS.SafeNum(_G.GetNumGroupMembers and _G.GetNumGroupMembers(), 2)
    if size <= 1 then return "SOLO", 1 end
    if size == 2 then return "DUO", 2 end
    return "PARTY", size
end

function DS.Combat.IsInDuel()
    return DS.player.inDuel or (DS.Now() < duelGraceUntil)
end

-- Extract WoW Server Layer / ZoneUID from Creature/Vehicle NPC GUID (Plan B Layer Net)
-- Format: "Creature-0-ServerID-InstanceID-ZoneUID-NpcID-SpawnUID"
function DS.Combat.InspectLayerFromUnit(unit)
    if not _G.UnitGUID then return end
    local guid = _G.UnitGUID(unit)
    if not guid or DS.IsSecret(guid) then return end
    local s = DS.SafeStr(guid, "")
    local unitType, _, _, _, zoneUID = s:match("^([^%-]+)%-(%d+)%-(%d+)%-(%d+)%-(%d+)")
    if (unitType == "Creature" or unitType == "Vehicle") and zoneUID then
        local lid = tonumber(zoneUID)
        if lid and lid > 0 then
            local shortLayer = (lid % 99) + 1
            if DS.player.layerID ~= shortLayer then
                DS.player.layerID = shortLayer
                DS.player.rawLayerUID = lid
                if DS.db and DS.IsMember() then
                    local rec = DS.EnsureMemberRecord(DS.player.name)
                    if rec then rec.layerID = shortLayer end
                end
                DS.FireCallback("LAYER_UPDATED", shortLayer, lid)
            end
        end
    end
end

-- Safely inspect a unit token for enemy player tracking (100% Secret-Value guarded)
function DS.Combat.InspectUnit(unit, markEngaged)
    if not unit or not DS.Combat.IsOpenWorld() then return nil end
    if not _G.UnitExists or not DS.SafeBool(_G.UnitExists(unit), false) then return nil end

    -- Also grab Layer ID from nearby NPCs
    DS.Combat.InspectLayerFromUnit(unit)

    if not _G.UnitIsPlayer or not DS.SafeBool(_G.UnitIsPlayer(unit), false) then return nil end

    -- Must be opposing faction (excludes same-faction duels and Gurubashi FFA)
    local unitFaction = _G.UnitFactionGroup and DS.SafeStr(_G.UnitFactionGroup(unit), "") or ""
    if unitFaction == "" or unitFaction == DS.player.faction then return nil end

    local isEnemy = _G.UnitIsEnemy and DS.SafeBool(_G.UnitIsEnemy("player", unit), false) or false
    if not isEnemy then return nil end

    local rawName = _G.UnitName and _G.UnitName(unit)
    if not rawName or DS.IsSecret(rawName) then return nil end
    local name = DS.NormalizeName(rawName)
    if name == "" or name == DS.player.name then return nil end

    local _, classFile = _G.UnitClass and _G.UnitClass(unit) or nil, nil
    classFile = DS.SafeStr(classFile, "WARRIOR")
    local _, raceFile = _G.UnitRace and _G.UnitRace(unit) or nil, nil
    raceFile = DS.SafeStr(raceFile, "")
    local level = _G.UnitLevel and DS.SafeNum(_G.UnitLevel(unit), 0) or 0
    if level < 0 then level = 60 end -- Skull/boss-level enemy player
    local guid = _G.UnitGUID and DS.SafeStr(_G.UnitGUID(unit), "") or ""
    local isDead = _G.UnitIsDeadOrGhost and DS.SafeBool(_G.UnitIsDeadOrGhost(unit), false) or false
    local isFeign = _G.UnitIsFeignDeath and DS.SafeBool(_G.UnitIsFeignDeath(unit), false) or false

    local now = DS.Now()
    local info = recentEnemies[name]
    if not info then
        info = {
            name = name,
            guid = guid,
            class = classFile,
            race = raceFile,
            level = level,
            faction = unitFaction,
            lastSeen = now,
            engagedAt = markEngaged and now or 0,
            wasAlive = not isDead,
            deadReportedAt = 0,
        }
        recentEnemies[name] = info
    else
        info.lastSeen = now
        if guid ~= "" then info.guid = guid end
        if classFile ~= "" then info.class = classFile end
        if raceFile ~= "" then info.race = raceFile end
        if level > 0 then info.level = level end
        if markEngaged then info.engagedAt = now end
    end

    -- Spot active bounty/vendetta target automatically
    if DS.Bounties and DS.Bounties.OnTargetSpotted then
        DS.Bounties.OnTargetSpotted(name, classFile, level, raceFile)
    end

    -- Detect alive -> dead transition on engaged hostile player (Feign Death safe)
    if isDead and not isFeign and info.wasAlive and (now - (info.engagedAt or 0)) <= 15 then
        info.wasAlive = false
        DS.Combat.RecordOpenWorldKill(info)
    elseif not isDead then
        info.wasAlive = true
    end

    return info
end

-- ============================================================================
-- Core Kill Processing, Anti-Farm, Streak & Blood Ledger
-- ============================================================================

local function UpdateStreak()
    local now = DS.Now()
    local cfg = DS.db.config
    local window = inCombat and (cfg.streakCombatExtendSec or 60) or (cfg.streakWindowSec or 45)
    if (now - streakState.lastKillAt) <= window then
        streakState.count = streakState.count + 1
    else
        streakState.count = 1
    end
    streakState.lastKillAt = now
    return streakState.count
end

local function GetStreakBonus(streak)
    local p = DS.db.config.points
    if streak >= 5 then return p.streak5 or 50 end
    if streak == 4 then return p.streak4 or 30 end
    if streak == 3 then return p.streak3 or 15 end
    if streak == 2 then return p.streak2 or 5 end
    return 0
end

function DS.Combat.RecordOpenWorldKill(victimInfo, forcedType)
    if not DS.db or not DS.IsMember() then return false end
    if not DS.Combat.IsOpenWorld() or DS.Combat.IsInDuel() then return false end

    local vName = DS.NormalizeName(victimInfo and victimInfo.name or "")
    if vName == "" then return false end

    local now = DS.Now()
    -- 3-second dedupe between PLAYER_PVP_KILLS_CHANGED & UNIT_HEALTH detectors
    if recentKillDedupe[vName] and (now - recentKillDedupe[vName]) < 3 then
        return false
    end
    recentKillDedupe[vName] = now

    local vClass = DS.SafeStr(victimInfo.class, "WARRIOR")
    local vLevel = DS.SafeNum(victimInfo.level, DS.player.level)
    local mapID, x, y, zoneText = DS.Data.GetCurrentPlayerLocation()
    local groupMode, groupSize = DS.Combat.GetGroupMode()

    -- Anti-farm check: max 1 credited kill per same victim every 24h
    local lastFarm = DS.db.antiFarm[vName] or 0
    local isFarmDuplicate = (now - lastFarm) < 86400
    -- Level fairness: rival must be >= playerLevel - 2 (at 60: 58-60)
    local levelValid = (vLevel == 0) or (vLevel >= (DS.player.level - 2))

    -- Determine Kill Type (BOUNTY / VENDETTA / SOLO / SQUAD)
    local killType = forcedType
    local bountyMatch = DS.Bounties and DS.Bounties.FindActiveTarget and DS.Bounties.FindActiveTarget(vName) or nil
    if not killType then
        if bountyMatch and bountyMatch.kind == "BOUNTY" then
            killType = "BOUNTY"
        elseif bountyMatch and bountyMatch.kind == "VENDETTA" then
            killType = "VENDETTA"
        elseif groupMode == "SOLO" then
            killType = "SOLO"
        else
            killType = "SQUAD"
        end
    end

    local streak = UpdateStreak()
    local pts = 0
    local cfgPts = DS.db.config.points
    if levelValid and not isFarmDuplicate then
        DS.db.antiFarm[vName] = now
        if killType == "BOUNTY" then
            pts = cfgPts.bounty or 40
        elseif killType == "VENDETTA" then
            pts = cfgPts.vendetta or 25
        elseif killType == "SOLO" then
            pts = cfgPts.solo or 20
            if vLevel > DS.player.level then
                pts = pts + (cfgPts.soloHigherBonus or 5)
            end
        else
            pts = cfgPts.squad or 8
        end
        pts = pts + GetStreakBonus(streak)
    end

    -- Save to Blood Ledger (rolling cap)
    local entry = {
        id = DS.GenID("KILL"),
        ts = now,
        killer = DS.player.name,
        killerRank = DS.player.rankLvl,
        killerClass = DS.player.class,
        victim = vName,
        victimClass = vClass,
        victimRace = DS.SafeStr(victimInfo.race, ""),
        victimLevel = vLevel,
        killType = killType,
        groupMode = groupMode,
        groupSize = groupSize,
        streak = streak,
        pts = pts,
        mapID = mapID,
        zoneText = zoneText,
        x = x,
        y = y,
        valid = levelValid and not isFarmDuplicate,
    }
    table.insert(DS.db.bloodLedger, 1, entry)
    local maxLog = DS.db.config.maxKillLog or 500
    while #DS.db.bloodLedger > maxLog do
        table.remove(DS.db.bloodLedger)
    end

    -- Update Eternal Totals
    local rec = DS.EnsureMemberRecord(DS.player.name, DS.player.class, DS.player.level, DS.player.rankLvl)
    if rec then
        rec.pts = (rec.pts or 0) + pts
        if killType == "SOLO" and entry.valid then
            rec.soloKills = (rec.soloKills or 0) + 1
            rec.currentStreak = (rec.currentStreak or 0) + 1
            if rec.currentStreak > (rec.bestStreak or 0) then
                rec.bestStreak = rec.currentStreak
            end
            rec.recentSoloKills = rec.recentSoloKills or {}
            table.insert(rec.recentSoloKills, now)
        elseif killType == "SQUAD" and entry.valid then
            rec.squadKills = (rec.squadKills or 0) + 1
        elseif killType == "VENDETTA" then
            rec.vendettas = (rec.vendettas or 0) + 1
        elseif killType == "BOUNTY" then
            rec.bounties = (rec.bounties or 0) + 1
        end
    end

    -- Auto-complete Contract / Vendetta + Dispatch Execution Certificate
    if bountyMatch and DS.Bounties and DS.Bounties.CompleteTarget then
        DS.Bounties.CompleteTarget(bountyMatch.id, DS.player.name, groupMode == "DUO", mapID, x, y)
    end

    -- Credit Prospect & Reaper Trials
    if DS.Trials and DS.Trials.OnWorldKill then
        DS.Trials.OnWorldKill(entry)
    end

    -- Recalculate Hall of Infamy
    if DS.Infamy and DS.Infamy.Recalculate then
        DS.Infamy.Recalculate()
    end

    -- Broadcast to Guild (compact LoL-style banner with rank insignia + clickable map pin)
    DS.Comm.SendGuild("KILL", {
        entry.killer,
        tostring(entry.killerRank),
        entry.victim,
        entry.victimClass,
        tostring(entry.victimLevel),
        entry.killType,
        tostring(entry.streak),
        tostring(entry.pts),
        tostring(entry.mapID),
        tostring(entry.x),
        tostring(entry.y),
        entry.zoneText,
    })

    DS.FireCallback("KILL_BANNER", entry)
    DS.FireCallback("LEDGER_UPDATED")
    return true
end

-- ============================================================================
-- Open-World Death Detection -> Ally Slain + Automatic 48h Vendetta
-- ============================================================================

local function FindMostRecentAttacker()
    local now = DS.Now()
    local best, bestTime = nil, 0
    for _, info in pairs(recentEnemies) do
        local t = math.max(info.engagedAt or 0, info.lastSeen or 0)
        if (now - t) <= 20 and t > bestTime then
            best = info
            bestTime = t
        end
    end
    return best
end

function DS.Combat.RecordOpenWorldDeath(attackerInfo)
    if not DS.db or not DS.IsMember() then return false end
    if not DS.Combat.IsOpenWorld() or DS.Combat.IsInDuel() then return false end
    if not attackerInfo then return false end

    local now = DS.Now()
    if deathLocked or (now - lastDeathAt) < 10 then
        return false
    end
    deathLocked = true
    lastDeathAt = now

    local mapID, x, y, zoneText = DS.Data.GetCurrentPlayerLocation()
    streakState.count = 0

    local rec = DS.EnsureMemberRecord(DS.player.name, DS.player.class, DS.player.level, DS.player.rankLvl)
    if rec then
        rec.deaths = (rec.deaths or 0) + 1
        rec.currentStreak = 0
    end

    local entry = {
        id = DS.GenID("FALL"),
        ts = now,
        killer = attackerInfo.name,
        killerClass = attackerInfo.class or "WARRIOR",
        killerRace = attackerInfo.race or "",
        killerLevel = attackerInfo.level or 60,
        victim = DS.player.name,
        victimRank = DS.player.rankLvl,
        victimClass = DS.player.class,
        victimLevel = DS.player.level,
        killType = "LOSS",
        pts = 0,
        mapID = mapID,
        zoneText = zoneText,
        x = x,
        y = y,
    }
    table.insert(DS.db.bloodLedger, 1, entry)
    local maxLog = DS.db.config.maxKillLog or 500
    while #DS.db.bloodLedger > maxLog do
        table.remove(DS.db.bloodLedger)
    end

    -- Auto-publish 48h Vendetta
    if DS.Bounties and DS.Bounties.PublishAutoVendetta then
        DS.Bounties.PublishAutoVendetta(attackerInfo.name, attackerInfo.class, attackerInfo.level, mapID, x, y, DS.player.name, false, attackerInfo.race)
    end

    if DS.Infamy and DS.Infamy.Recalculate then
        DS.Infamy.Recalculate()
    end

    DS.Comm.SendGuild("FALL", {
        DS.player.name,
        tostring(DS.player.rankLvl),
        attackerInfo.name,
        attackerInfo.class or "WARRIOR",
        tostring(attackerInfo.level or 60),
        tostring(mapID),
        tostring(x),
        tostring(y),
        zoneText,
        attackerInfo.race or "",
    })

    DS.FireCallback("FALL_BANNER", entry)
    DS.FireCallback("LEDGER_UPDATED")
    return true
end

-- ============================================================================
-- Network Receivers (Guildmates' Open-World Kills & Falls)
-- ============================================================================

local remoteEventDedupe = {}

DS.Comm.Register("KILL", function(fields, sender)
    if not DS.db or not DS.IsMember() then return end
    local killerName = DS.NormalizeName(fields[1] or sender)
    local me = DS.player.name:lower()
    if sender:lower() == me or killerName:lower() == me then return end

    local victimName = DS.NormalizeName(fields[3] or "Alliance")
    local now = DS.Now()
    local dKey = "K:" .. killerName:lower() .. ":" .. victimName:lower()
    if remoteEventDedupe[dKey] and (now - remoteEventDedupe[dKey]) < 10 then return end
    remoteEventDedupe[dKey] = now

    local entry = {
        id = DS.GenID("RKILL"),
        ts = now,
        killer = killerName,
        killerRank = tonumber(fields[2]) or 5,
        victim = victimName,
        victimClass = fields[4] or "WARRIOR",
        victimLevel = tonumber(fields[5]) or 60,
        killType = fields[6] or "SOLO",
        streak = tonumber(fields[7]) or 1,
        pts = tonumber(fields[8]) or 0,
        mapID = tonumber(fields[9]) or 0,
        x = tonumber(fields[10]) or 0,
        y = tonumber(fields[11]) or 0,
        zoneText = fields[12] or "",
        valid = true,
    }
    table.insert(DS.db.bloodLedger, 1, entry)
    local maxLog = DS.db.config.maxKillLog or 500
    while #DS.db.bloodLedger > maxLog do
        table.remove(DS.db.bloodLedger)
    end

    local rec = DS.EnsureMemberRecord(entry.killer, nil, nil, entry.killerRank)
    if rec then
        rec.pts = (rec.pts or 0) + entry.pts
        if entry.killType == "SOLO" then
            rec.soloKills = (rec.soloKills or 0) + 1
            rec.currentStreak = (rec.currentStreak or 0) + 1
            if rec.currentStreak > (rec.bestStreak or 0) then rec.bestStreak = rec.currentStreak end
        elseif entry.killType == "SQUAD" then
            rec.squadKills = (rec.squadKills or 0) + 1
        elseif entry.killType == "VENDETTA" then
            rec.vendettas = (rec.vendettas or 0) + 1
        elseif entry.killType == "BOUNTY" then
            rec.bounties = (rec.bounties or 0) + 1
        end
    end

    DS.FireCallback("KILL_BANNER", entry)
    DS.FireCallback("LEDGER_UPDATED")
end)

DS.Comm.Register("FALL", function(fields, sender)
    if not DS.db or not DS.IsMember() then return end
    local victimName = DS.NormalizeName(fields[1] or sender)
    local me = DS.player.name:lower()
    if sender:lower() == me or victimName:lower() == me then return end

    local killerName = DS.NormalizeName(fields[3] or "Alliance")
    local now = DS.Now()
    local dKey = "F:" .. killerName:lower() .. ":" .. victimName:lower()
    if remoteEventDedupe[dKey] and (now - remoteEventDedupe[dKey]) < 10 then return end
    remoteEventDedupe[dKey] = now

    local entry = {
        id = DS.GenID("RFALL"),
        ts = now,
        victim = victimName,
        victimRank = tonumber(fields[2]) or 5,
        killer = killerName,
        killerClass = fields[4] or "WARRIOR",
        killerLevel = tonumber(fields[5]) or 60,
        killType = "LOSS",
        pts = 0,
        mapID = tonumber(fields[6]) or 0,
        x = tonumber(fields[7]) or 0,
        y = tonumber(fields[8]) or 0,
        zoneText = fields[9] or "",
    }
    table.insert(DS.db.bloodLedger, 1, entry)
    local rec = DS.EnsureMemberRecord(entry.victim, nil, nil, entry.victimRank)
    if rec then
        rec.deaths = (rec.deaths or 0) + 1
        rec.currentStreak = 0
    end

    if DS.Bounties and DS.Bounties.PublishAutoVendetta then
        DS.Bounties.PublishAutoVendetta(entry.killer, entry.killerClass, entry.killerLevel, entry.mapID, entry.x, entry.y, entry.victim, true)
    end

    DS.FireCallback("FALL_BANNER", entry)
    DS.FireCallback("LEDGER_UPDATED")
end)

-- ============================================================================
-- Test Simulations (/ds testkill & /ds testfall)
-- ============================================================================

function DS.Combat.SimulateKill()
    local mapID, x, y, zoneText = DS.Data.GetCurrentPlayerLocation()
    if mapID == 0 then mapID, x, y, zoneText = 1428, 46.2, 51.8, "Burning Steppes" end
    local streak = UpdateStreak()
    local entry = {
        id = DS.GenID("SIMK"),
        ts = DS.Now(),
        killer = DS.player.name,
        killerRank = DS.player.rankLvl,
        victim = "Alliance Scout",
        victimClass = "PALADIN",
        victimLevel = 60,
        killType = "SOLO",
        streak = streak,
        pts = 20 + GetStreakBonus(streak),
        mapID = mapID,
        x = x,
        y = y,
        zoneText = zoneText,
        isTest = true,
    }
    DS.FireCallback("KILL_BANNER", entry)
end

function DS.Combat.SimulateFall()
    local mapID, x, y, zoneText = DS.Data.GetCurrentPlayerLocation()
    if mapID == 0 then mapID, x, y, zoneText = 1434, 38.4, 42.1, "Stranglethorn Vale" end
    local entry = {
        id = DS.GenID("SIMF"),
        ts = DS.Now(),
        victim = DS.player.name,
        victimRank = DS.player.rankLvl,
        killer = "Valerius Dawn",
        killerClass = "PALADIN",
        killerLevel = 60,
        killType = "LOSS",
        mapID = mapID,
        x = x,
        y = y,
        zoneText = zoneText,
        isTest = true,
    }
    DS.FireCallback("FALL_BANNER", entry)
end

-- ============================================================================
-- WoW Forever 16001 Safe Event Listener (NO COMBAT_LOG_EVENT_UNFILTERED)
-- ============================================================================

local combatFrame = _G.CreateFrame("Frame", "DreadSyndicateCombatFrame")
combatFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
combatFrame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
combatFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
combatFrame:RegisterEvent("UNIT_TARGET")
combatFrame:RegisterEvent("UNIT_HEALTH")
combatFrame:RegisterEvent("UNIT_FLAGS")
combatFrame:RegisterEvent("PLAYER_PVP_KILLS_CHANGED")
combatFrame:RegisterEvent("CHAT_MSG_COMBAT_HONOR_GAIN")
combatFrame:RegisterEvent("PLAYER_DEAD")
combatFrame:RegisterEvent("PLAYER_ALIVE")
combatFrame:RegisterEvent("PLAYER_UNGHOST")
combatFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
combatFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
combatFrame:RegisterEvent("DUEL_REQUESTED")
combatFrame:RegisterEvent("DUEL_INBOUNDS")
combatFrame:RegisterEvent("DUEL_FINISHED")

combatFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        if not (_G.UnitIsDeadOrGhost and DS.SafeBool(_G.UnitIsDeadOrGhost("player"), false)) then
            deathLocked = false
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        inCombat = true
        DS.Combat.InspectUnit("target", true)
    elseif event == "PLAYER_REGEN_ENABLED" then
        inCombat = false
    elseif event == "DUEL_REQUESTED" or event == "DUEL_INBOUNDS" then
        DS.player.inDuel = true
    elseif event == "DUEL_FINISHED" then
        DS.player.inDuel = false
        duelGraceUntil = DS.Now() + 5
    elseif event == "PLAYER_TARGET_CHANGED" then
        DS.Combat.InspectUnit("target", inCombat)
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        DS.Combat.InspectUnit("mouseover", false)
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        local unit = DS.SafeStr(arg1, "")
        if unit ~= "" then DS.Combat.InspectUnit(unit, false) end
    elseif event == "UNIT_TARGET" then
        local unit = DS.SafeStr(arg1, "")
        if unit ~= "" then
            DS.Combat.InspectUnit(unit, inCombat)
            DS.Combat.InspectUnit(unit .. "target", inCombat)
        end
    elseif event == "UNIT_HEALTH" or event == "UNIT_FLAGS" then
        local unit = DS.SafeStr(arg1, "")
        if unit == "target" or unit == "mouseover" or unit:sub(1, 9) == "nameplate" then
            DS.Combat.InspectUnit(unit, inCombat)
        end
    elseif event == "PLAYER_PVP_KILLS_CHANGED" then
        if not DS.Combat.IsOpenWorld() or DS.Combat.IsInDuel() then return end
        local hk = _G.GetPVPLifetimeStats and DS.SafeNum(_G.GetPVPLifetimeStats(), lastLifetimeHK) or lastLifetimeHK
        if hk > lastLifetimeHK then
            lastLifetimeHK = hk
            local victim = FindMostRecentAttacker()
            if victim then
                DS.Combat.RecordOpenWorldKill(victim)
            end
        end
    elseif event == "CHAT_MSG_COMBAT_HONOR_GAIN" then
        if not DS.Combat.IsOpenWorld() or DS.Combat.IsInDuel() then return end
        if DS.IsSecret(arg1) then return end
        local msg = DS.SafeStr(arg1, "")
        -- Parse English ("<Name> dies, honorable kill...") or Spanish ("<Name> muere, muerte con honor...")
        local vName = msg:match("^(.+) dies,") or msg:match("^(.+) muere,")
        if vName then
            vName = DS.NormalizeName(vName)
            local cached = recentEnemies[vName] or { name = vName, class = "WARRIOR", level = DS.player.level }
            DS.Combat.RecordOpenWorldKill(cached)
        end
    elseif event == "PLAYER_DEAD" then
        if not DS.Combat.IsOpenWorld() or DS.Combat.IsInDuel() then return end
        local attacker = FindMostRecentAttacker()
        if attacker then
            DS.Combat.RecordOpenWorldDeath(attacker)
        end
    end
end)

-- Deduplicate any legacy back-to-back duplicate entries (within 15s) on load
DS.RegisterCallback("DB_READY", function()
    if not DS.db or not DS.db.bloodLedger then return end
    local cleaned = {}
    for i = 1, #DS.db.bloodLedger do
        local cur = DS.db.bloodLedger[i]
        local prev = cleaned[#cleaned]
        local isDup = prev
            and prev.killType == cur.killType
            and prev.killer == cur.killer
            and prev.victim == cur.victim
            and math.abs((prev.ts or 0) - (cur.ts or 0)) <= 15
        if isDup then
            if cur.killType == "LOSS" and cur.victim and DS.db.members[cur.victim] then
                DS.db.members[cur.victim].deaths = math.max(1, (DS.db.members[cur.victim].deaths or 1) - 1)
            end
        else
            cleaned[#cleaned + 1] = cur
        end
    end
    DS.db.bloodLedger = cleaned
end)

DS.RegisterCallback("CORE_LOGIN", function()
    if _G.GetPVPLifetimeStats then
        lastLifetimeHK = DS.SafeNum(_G.GetPVPLifetimeStats(), 0)
    end
    deathLocked = _G.UnitIsDeadOrGhost and DS.SafeBool(_G.UnitIsDeadOrGhost("player"), false) or false
end)
