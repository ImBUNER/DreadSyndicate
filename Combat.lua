-- DreadSyndicate: WoW Forever 16001 Compliant Open-World PvP Combat Engine
-- ZERO COMBAT_LOG_EVENT_UNFILTERED (forbidden in 16001 / 12.0 Midnight engine).
-- Uses strict IsInInstance() isolation, Secret-Value guards, PLAYER_PVP_KILLS_CHANGED,
-- hostile unit state tracking, Layer ID extraction, multi-kill streaks & auto-Vendetta.

local _, DS = ...
DS.Combat = {}

local recentEnemies = {}   -- [name] = { name, guid, class, race, level, isTrivial, faction, lastSeen, engagedAt, wasAlive, deadReportedAt }
local recentKillDedupe = {} -- [name] = timestamp (prevents 3s duplicate triggers)
local enemyMetaByName = {}  -- [lowerName] = { name, guid, class, race, level, isTrivial, updatedAt }
local enemyMetaByGUID = {}  -- [guid] = same record
local enemyMetaCount = 0
local ENEMY_CACHE_MAX = 250
local ENEMY_CACHE_TTL = 1800
local lastDeathAt = 0
local deathLocked = false  -- Prevents double PLAYER_DEAD (e.g. on spirit release) until PLAYER_ALIVE / PLAYER_UNGHOST
local lastLifetimeHK = 0
local lastHonorGainAt = 0
local lastPlayerActionAt = 0
local duelGraceUntil = 0
local inCombat = false
local teammateKilledGUID = {} -- [guid] = timestamp (prevents crediting kills landed by party/raid teammates)
local teammateKilledName = {} -- [lowerName] = timestamp

-- Active local multi-kill streak state (45s window, extended to 60s if still in PvP combat)
local streakState = {
    count = 0,
    lastKillAt = 0,
}

local function WasTeammateKill(info)
    if not info then return false end
    local now = DS.Now()
    if info.guid and info.guid ~= "" and teammateKilledGUID[info.guid] and (now - teammateKilledGUID[info.guid]) <= 8 then
        return true
    end
    local low = DS.NormalizeName(info.name or ""):lower()
    if low ~= "" and teammateKilledName[low] and (now - teammateKilledName[low]) <= 8 then
        return true
    end
    return false
end

local function IsGroupTeammateGUID(guid)
    if not guid or guid == "" or not _G.UnitGUID then return false end
    local inRaid = _G.IsInRaid and DS.SafeBool(_G.IsInRaid(), false) or false
    if inRaid then
        for i = 1, 40 do
            local u = "raid" .. i
            if not (_G.UnitIsUnit and DS.SafeBool(_G.UnitIsUnit(u, "player"), false)) then
                local g = DS.SafeStr(_G.UnitGUID(u), "")
                if g ~= "" and g == guid then return true end
                local pg = DS.SafeStr(_G.UnitGUID("raidpet" .. i), "")
                if pg ~= "" and pg == guid then return true end
            end
        end
    else
        for i = 1, 4 do
            local g = DS.SafeStr(_G.UnitGUID("party" .. i), "")
            if g ~= "" and g == guid then return true end
            local pg = DS.SafeStr(_G.UnitGUID("partypet" .. i), "")
            if pg ~= "" and pg == guid then return true end
        end
    end
    return false
end

local function PruneEnemyMetaCache(now)
    if enemyMetaCount < ENEMY_CACHE_MAX then return end
    local oldestKey, oldestTs = nil, now + 1
    for k, rec in pairs(enemyMetaByName) do
        if (now - (rec.updatedAt or 0)) > ENEMY_CACHE_TTL then
            if rec.guid and rec.guid ~= "" then enemyMetaByGUID[rec.guid] = nil end
            enemyMetaByName[k] = nil
            enemyMetaCount = math.max(0, enemyMetaCount - 1)
        elseif (rec.updatedAt or 0) < oldestTs then
            oldestTs = rec.updatedAt or 0
            oldestKey = k
        end
    end
    if enemyMetaCount >= ENEMY_CACHE_MAX and oldestKey and enemyMetaByName[oldestKey] then
        local old = enemyMetaByName[oldestKey]
        if old.guid and old.guid ~= "" then enemyMetaByGUID[old.guid] = nil end
        enemyMetaByName[oldestKey] = nil
        enemyMetaCount = math.max(0, enemyMetaCount - 1)
    end
end

local function CacheEnemyMeta(name, guid, classFile, raceFile, level, isTrivial, guildName)
    name = DS.NormalizeName(name)
    if name == "" then return nil end
    local now = DS.Now()
    local key = name:lower()
    local rec = enemyMetaByName[key]
    if not rec then
        PruneEnemyMetaCache(now)
        rec = {
            name = name,
            guid = "",
            class = "",
            race = "",
            level = 0,
            guild = "",
            isTrivial = false,
            updatedAt = now,
        }
        enemyMetaByName[key] = rec
        enemyMetaCount = enemyMetaCount + 1
    end
    -- Prefer full "First Last" name if newer sighting has surname
    if name:find(" ", 1, true) or not rec.name:find(" ", 1, true) then
        rec.name = name
    end
    if guid and guid ~= "" then
        rec.guid = guid
        enemyMetaByGUID[guid] = rec
    end
    if classFile and classFile ~= "" then rec.class = classFile end
    if raceFile and raceFile ~= "" then rec.race = raceFile end
    if level and level > 0 then rec.level = level end
    if guildName and guildName ~= "" then rec.guild = guildName end
    if isTrivial ~= nil then rec.isTrivial = isTrivial and true or false end
    rec.updatedAt = now
    return rec
end

function DS.Combat.GetCachedEnemyInfo(nameOrGuid)
    local raw = DS.Trim(DS.SafeStr(nameOrGuid, ""))
    if raw == "" then return nil end
    local now = DS.Now()
    local byG = enemyMetaByGUID[raw]
    if byG and (now - (byG.updatedAt or 0)) <= ENEMY_CACHE_TTL then
        return byG
    end
    local low = raw:lower()
    local byN = enemyMetaByName[low]
    if byN and (now - (byN.updatedAt or 0)) <= ENEMY_CACHE_TTL then
        return byN
    end
    for _, rec in pairs(enemyMetaByName) do
        if (now - (rec.updatedAt or 0)) <= ENEMY_CACHE_TTL and DS.IsSamePlayer(rec.name, raw) then
            return rec
        end
    end
    return nil
end

function DS.Combat.EnrichEnemyInfo(info)
    if not info then return nil end
    local cached = (info.guid and info.guid ~= "" and DS.Combat.GetCachedEnemyInfo(info.guid))
        or (info.name and info.name ~= "" and DS.Combat.GetCachedEnemyInfo(info.name))
    if cached then
        if (not info.name or info.name == "" or not info.name:find(" ", 1, true)) and cached.name and cached.name:find(" ", 1, true) then
            info.name = cached.name
        end
        if (not info.guid or info.guid == "") and cached.guid and cached.guid ~= "" then info.guid = cached.guid end
        if (not info.class or info.class == "") and cached.class and cached.class ~= "" then info.class = cached.class end
        if (not info.race or info.race == "") and cached.race and cached.race ~= "" then info.race = cached.race end
        if (not info.guild or info.guild == "") and cached.guild and cached.guild ~= "" then info.guild = cached.guild end
        if ((tonumber(info.level) or 0) <= 0) and (cached.level or 0) > 0 then info.level = cached.level end
        if info.isTrivial == nil and cached.isTrivial then info.isTrivial = true end
    end
    return info
end

-- ============================================================================
-- Environment, Stable Anti-Flicker Layer Detection & Group Helpers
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

-- Stable Anti-Flicker Layer Detector (LayerAnarchy pattern for WoW Forever 16001):
--   * Strictly accepts ONLY non-player-controlled Creature & Vehicle GUIDs (ignores Pets, Players, GameObjects)
--   * Requires >= 2 distinct NPCs sharing a server-zone token before initial lock
--   * Prevents city sub-phase flickering: once settled in a zone, refuses to switch unless a new token
--     is confirmed by >= 3 distinct NPCs AND the settled layer hasn't been seen for >= 12s (or after UNIT_PHASE)
local LAYER_GUID_PATTERN = "^(%a+)%-%d+%-(%d+)%-%d+%-(%d+)%-(%d+)%-"
local LAYER_INITIAL_MIN = 2
local LAYER_SWITCH_MIN = 3
local LAYER_SETTLE_HOLD_SEC = 12

local layerState = {
    mapID = 0,
    settledToken = "",
    settledZoneNum = 0,
    lastConfirmedAt = 0,
    candidates = {}, -- [token] = { count = N, zoneNum = num, guids = { [guid] = true } }
}

function DS.Combat.ResetLayerState(keepMap)
    if not keepMap then layerState.mapID = 0 end
    layerState.settledToken = ""
    layerState.settledZoneNum = 0
    layerState.lastConfirmedAt = 0
    layerState.candidates = {}
    DS.player.layerToken = ""
    DS.player.layerID = nil
end

function DS.Combat.InspectLayerFromUnit(unit)
    if not unit or not DS.Combat.IsOpenWorld() then return nil end
    if not _G.UnitExists or not DS.SafeBool(_G.UnitExists(unit), false) then return nil end
    if _G.UnitIsPlayer and DS.SafeBool(_G.UnitIsPlayer(unit), false) then return nil end
    if _G.UnitPlayerControlled and DS.SafeBool(_G.UnitPlayerControlled(unit), false) then return nil end
    if not _G.UnitGUID then return nil end

    local guid = DS.SafeStr(_G.UnitGUID(unit), "")
    if guid == "" then return nil end
    local kind, server, zoneUID = guid:match(LAYER_GUID_PATTERN)
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
    local zoneNum = tonumber(zoneUID) or 0
    if zoneNum <= 0 then return nil end

    local curMap = DS.Data.GetCurrentPlayerLocation()
    if curMap > 0 and layerState.mapID ~= curMap then
        DS.Combat.ResetLayerState(true)
        layerState.mapID = curMap
    end

    local now = DS.Now()
    local token = tostring(server) .. "-" .. tostring(zoneUID)

    if layerState.settledToken == token then
        layerState.lastConfirmedAt = now
        return token
    end

    local cand = layerState.candidates[token]
    if not cand then
        cand = { count = 0, zoneNum = zoneNum, guids = {} }
        layerState.candidates[token] = cand
    end
    if not cand.guids[guid] then
        cand.guids[guid] = true
        cand.count = cand.count + 1
    end

    local shouldAdopt = false
    if layerState.settledToken == "" then
        shouldAdopt = (cand.count >= LAYER_INITIAL_MIN)
    else
        shouldAdopt = (cand.count >= LAYER_SWITCH_MIN) and ((now - (layerState.lastConfirmedAt or 0)) >= LAYER_SETTLE_HOLD_SEC)
    end

    if shouldAdopt then
        layerState.settledToken = token
        layerState.settledZoneNum = zoneNum
        layerState.lastConfirmedAt = now
        layerState.candidates = { [token] = cand }
        local changed = (DS.player.layerToken ~= token)
        DS.player.layerToken = token
        DS.player.layerID = zoneNum
        if changed then
            DS.FireCallback("LAYER_UPDATED", token, zoneNum)
        end
        return token
    end

    return layerState.settledToken ~= "" and layerState.settledToken or nil
end

-- Safely inspect a unit token for enemy player tracking (100% Secret-Value guarded)
function DS.Combat.InspectUnit(unit, markEngaged)
    if not unit or not DS.Combat.IsOpenWorld() then return nil end
    if not _G.UnitExists or not DS.SafeBool(_G.UnitExists(unit), false) then return nil end

    -- Also grab settled Layer token from nearby non-pet Creatures/Vehicles
    DS.Combat.InspectLayerFromUnit(unit)

    if not _G.UnitIsPlayer or not DS.SafeBool(_G.UnitIsPlayer(unit), false) then return nil end

    -- Must be opposing faction (excludes same-faction duels and Gurubashi FFA)
    local unitFaction = _G.UnitFactionGroup and DS.SafeStr(_G.UnitFactionGroup(unit), "") or ""
    if unitFaction == "" or unitFaction == DS.player.faction then return nil end

    local isEnemy = _G.UnitIsEnemy and DS.SafeBool(_G.UnitIsEnemy("player", unit), false) or false
    if not isEnemy then return nil end

    local name = DS.GetUnitFullName(unit)
    if name == "" or DS.IsSamePlayer(name, DS.player.name) then return nil end

    local classFile, raceFile = "", ""
    if _G.UnitClass then
        local _, c = _G.UnitClass(unit)
        classFile = DS.SafeStr(c, "")
    end
    if _G.UnitRace then
        local _, r = _G.UnitRace(unit)
        raceFile = DS.SafeStr(r, "")
    end
    local enemyGuild = ""
    if _G.GetGuildInfo then
        local okG, gName = pcall(_G.GetGuildInfo, unit)
        if okG then enemyGuild = DS.Trim(DS.SafeStr(gName, "")) end
    end
    local level = _G.UnitLevel and DS.SafeNum(_G.UnitLevel(unit), 0) or 0
    if level < 0 then level = 60 end -- Skull/boss-level enemy player
    local isTrivial = _G.UnitIsTrivial and DS.SafeBool(_G.UnitIsTrivial(unit), false) or false
    local guid = _G.UnitGUID and DS.SafeStr(_G.UnitGUID(unit), "") or ""
    local isDead = _G.UnitIsDeadOrGhost and DS.SafeBool(_G.UnitIsDeadOrGhost(unit), false) or false
    local isFeign = _G.UnitIsFeignDeath and DS.SafeBool(_G.UnitIsFeignDeath(unit), false) or false

    -- Only the player's own "target" may ever be stamped engagedAt (never party1target, mouseover, or nameplates!)
    local canEngage = (markEngaged == true) and (unit == "target")
    local isTargetingMe = (_G.UnitIsUnit and DS.SafeBool(_G.UnitIsUnit(unit .. "target", "player"), false)) or false

    -- Always populate persistent in-memory GUID/Name cache so kills/deaths retain class, race, level & guild
    CacheEnemyMeta(name, guid, classFile, raceFile, level, isTrivial, enemyGuild)

    local now = DS.Now()
    local info = recentEnemies[name]
    if not info then
        info = {
            name = name,
            guid = guid,
            class = classFile,
            race = raceFile,
            guild = enemyGuild,
            level = level,
            isTrivial = isTrivial,
            faction = unitFaction,
            lastSeen = now,
            engagedAt = canEngage and now or 0,
            targetedMeAt = isTargetingMe and now or 0,
            wasAlive = not isDead,
            deadReportedAt = 0,
        }
        recentEnemies[name] = info
    else
        info.lastSeen = now
        if guid ~= "" then info.guid = guid end
        if classFile ~= "" then info.class = classFile end
        if raceFile ~= "" then info.race = raceFile end
        if enemyGuild ~= "" then info.guild = enemyGuild end
        if level > 0 then info.level = level end
        info.isTrivial = isTrivial
        if canEngage then info.engagedAt = now end
        if isTargetingMe then info.targetedMeAt = now end
    end

    -- Spot active bounty/vendetta target OR enemy guild at war automatically (only while alive)
    if not isDead and DS.Bounties and DS.Bounties.OnTargetSpotted then
        DS.Bounties.OnTargetSpotted(name, classFile, level, raceFile, enemyGuild)
    end

    -- Detect alive -> dead transition ONLY when SOLO (in groups, PARTY_KILL strictly verifies who landed the killing blow)
    if isDead and not isFeign and info.wasAlive and (now - (info.engagedAt or 0)) <= 15 then
        info.wasAlive = false
        if DS.Combat.GetGroupMode() == "SOLO" and not WasTeammateKill(info) then
            DS.Combat.RecordOpenWorldKill(info)
        end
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

function DS.Combat.RecordOpenWorldKill(victimInfo, forcedType, honorConfirmed)
    if not DS.db or not DS.IsMember() then return false end
    if not DS.Combat.IsOpenWorld() or DS.Combat.IsInDuel() then return false end
    if not victimInfo then return false end

    DS.Combat.EnrichEnemyInfo(victimInfo)
    local vName = DS.NormalizeName(victimInfo.name or "")
    if vName == "" then return false end

    local now = DS.Now()
    -- 3-second dedupe between PARTY_KILL, PLAYER_PVP_KILLS_CHANGED & UNIT_HEALTH detectors
    if recentKillDedupe[vName] and (now - recentKillDedupe[vName]) < 3 then
        -- Still retroactively mark honorVerified if honor confirmation just arrived
        if honorConfirmed and DS.db.bloodLedger and DS.db.bloodLedger[1] and DS.db.bloodLedger[1].victim == vName then
            DS.db.bloodLedger[1].honorVerified = true
        end
        return false
    end
    recentKillDedupe[vName] = now

    local vClass = DS.SafeStr(victimInfo.class, "")
    local vRace = DS.SafeStr(victimInfo.race, "")
    local vLevel = DS.SafeNum(victimInfo.level, DS.player.level)
    local isTrivial = victimInfo.isTrivial == true
    local mapID, x, y, zoneText = DS.Data.GetCurrentPlayerLocation()
    local groupMode, groupSize = DS.Combat.GetGroupMode()

    -- Anti-farm check: max 1 credited kill per same victim every 24h
    local lastFarm = DS.db.antiFarm[vName] or 0
    local isFarmDuplicate = (now - lastFarm) < 86400
    -- Level fairness + anti-grey: trivial/grey enemies NEVER award PvP credit points (bounties/vendettas still complete)
    local levelValid = (not isTrivial) and ((vLevel == 0) or (vLevel >= (DS.player.level - 2)))
    local honorVerified = (honorConfirmed == true) or ((now - lastHonorGainAt) <= 5)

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
        victimRace = vRace,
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
        honorVerified = honorVerified,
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

    -- Tally Enemy Guild War kill if victim belongs to an Alliance guild declared at war
    if entry.valid and victimInfo.guild and victimInfo.guild ~= "" and DS.Bounties and DS.Bounties.RecordEnemyGuildKill then
        DS.Bounties.RecordEnemyGuildKill(victimInfo.guild, DS.player.name)
    end

    -- Credit Prospect & Reaper Trials
    if DS.Trials and DS.Trials.OnWorldKill then
        DS.Trials.OnWorldKill(entry)
    end

    -- Recalculate Hall of Infamy
    if DS.Infamy and DS.Infamy.Recalculate then
        DS.Infamy.Recalculate()
    end

    -- Broadcast to Guild (compact LoL-style banner with rank insignia + clickable map pin + race)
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
        entry.victimRace,
    })

    DS.FireCallback("KILL_BANNER", entry)
    DS.FireCallback("LEDGER_UPDATED")
    return true
end

-- ============================================================================
-- Open-World Death Detection -> C_DeathRecap Exact Killer + Auto 48h Vendetta
-- ============================================================================

local function FindMostRecentEngagedVictim()
    local now = DS.Now()
    local best, bestTime = nil, 0
    for _, info in pairs(recentEnemies) do
        local t = info.engagedAt or 0
        if t > 0 and (now - t) <= 15 and not WasTeammateKill(info) and t > bestTime then
            best = info
            bestTime = t
        end
    end
    return best
end

local function IsFriendlyOrSelfName(name)
    if name == "" or DS.IsSamePlayer(name, DS.player.name) then return true end
    if DS.db and DS.db.members then
        for mName in pairs(DS.db.members) do
            if DS.IsSamePlayer(mName, name) then return true end
        end
    end
    local inRaid = _G.IsInRaid and DS.SafeBool(_G.IsInRaid(), false) or false
    local maxN = inRaid and 40 or 4
    local prefix = inRaid and "raid" or "party"
    for i = 1, maxN do
        local u = prefix .. i
        if _G.UnitExists and DS.SafeBool(_G.UnitExists(u), false) then
            local pName = DS.GetUnitFullName(u)
            if pName ~= "" and DS.IsSamePlayer(pName, name) then return true end
        end
    end
    return false
end

local function ConfirmRecapSourceIsEnemyPlayer(srcName, srcGuid, explicitIsPlayer)
    if srcGuid ~= "" then
        if not srcGuid:match("^Player%-") then return false end
        local myGuid = _G.UnitGUID and DS.SafeStr(_G.UnitGUID("player"), "") or ""
        if myGuid ~= "" and srcGuid == myGuid then return false end
        if IsGroupTeammateGUID(srcGuid) then return false end
        return true
    end
    if explicitIsPlayer == true then return true end
    if DS.Combat.GetCachedEnemyInfo(srcName) then return true end
    if recentEnemies[srcName] then return true end
    for k in pairs(recentEnemies) do
        if DS.IsSamePlayer(k, srcName) then return true end
    end
    if DS.Bounties and DS.Bounties.FindActiveTarget and DS.Bounties.FindActiveTarget(srcName) then
        return true
    end
    local probes = { "target", "mouseover" }
    for i = 1, 20 do probes[#probes + 1] = "nameplate" .. i end
    for i = 1, #probes do
        local u = probes[i]
        if _G.UnitExists and DS.SafeBool(_G.UnitExists(u), false)
            and _G.UnitIsPlayer and DS.SafeBool(_G.UnitIsPlayer(u), false)
            and _G.UnitIsEnemy and DS.SafeBool(_G.UnitIsEnemy("player", u), false) then
            local uName = DS.GetUnitFullName(u)
            if uName ~= "" and DS.IsSamePlayer(uName, srcName) then
                DS.Combat.InspectUnit(u, false)
                return true
            end
        end
    end
    return false
end

-- Reads WoW Forever 16001 C_DeathRecap.GetRecapEvents() (VoidHonor pattern) to identify the exact
-- enemy player who landed the killing blow (overkill >= 0) or dealt the most fatal PvP damage,
-- even when ambushed from stealth without ever targeting the killer.
function DS.Combat.ReadDeathRecapKiller()
    if not DS.Combat.IsOpenWorld() or DS.Combat.IsInDuel() then return nil end
    local api = _G.C_DeathRecap
    local getFn = (type(api) == "table" and api.GetRecapEvents) or _G.DeathRecap_GetEvents
    if type(getFn) ~= "function" then return nil end

    local ok, events = pcall(getFn)
    if not ok or type(events) ~= "table" or #events == 0 then return nil end

    local dmgBySource = {}
    local metaBySource = {}
    local killingBlowKey = nil

    for i = 1, #events do
        local ev = events[i]
        if type(ev) == "table" then
            local envType = DS.Trim(DS.SafeStr(ev.environmentalType, ""))
            local srcRaw = DS.NormalizeName(DS.SafeStr(ev.sourceName, ""))
            local srcGuid = DS.Trim(DS.SafeStr(ev.sourceGUID, ""))
            if envType == "" and srcRaw ~= "" and not IsFriendlyOrSelfName(srcRaw)
                and ConfirmRecapSourceIsEnemyPlayer(srcRaw, srcGuid, DS.SafeBool(ev.isPlayer, false)) then
                local key = srcRaw:lower()
                local amt = math.max(0, DS.SafeNum(ev.amount, 0))
                dmgBySource[key] = (dmgBySource[key] or 0) + amt
                local spell = DS.Trim(DS.SafeStr(ev.spellName, ""))
                local rec = metaBySource[key]
                if not rec then
                    rec = { name = srcRaw, guid = srcGuid, spell = spell }
                    metaBySource[key] = rec
                else
                    if srcRaw:find(" ", 1, true) then rec.name = srcRaw end
                    if srcGuid ~= "" then rec.guid = srcGuid end
                    if spell ~= "" then rec.spell = spell end
                end
                local rawOk = ev.overkill
                if rawOk ~= nil and not DS.IsSecret(rawOk) then
                    local okNum = tonumber(rawOk)
                    if okNum and okNum >= 0 then
                        killingBlowKey = key
                        if spell ~= "" then rec.killingSpell = spell end
                    end
                end
            end
        end
    end

    local chosenKey = killingBlowKey
    if not chosenKey then
        local bestDmg = -1
        for k, totalDmg in pairs(dmgBySource) do
            if totalDmg > bestDmg then
                bestDmg = totalDmg
                chosenKey = k
            end
        end
    end
    if not chosenKey or not metaBySource[chosenKey] then return nil end

    local m = metaBySource[chosenKey]
    local info = {
        name = m.name,
        guid = m.guid or "",
        class = "",
        race = "",
        level = DS.player.level,
        killingSpell = m.killingSpell or m.spell or "",
        fromDeathRecap = true,
    }
    return DS.Combat.EnrichEnemyInfo(info)
end

local function FindMostRecentAttackerForDeath()
    local now = DS.Now()
    local best, bestTime = nil, 0
    for _, info in pairs(recentEnemies) do
        local t = math.max(info.engagedAt or 0, info.targetedMeAt or 0)
        if t > 0 and (now - t) <= 20 and t > bestTime then
            best = info
            bestTime = t
        end
    end
    if not best and DS.Combat.GetGroupMode() == "SOLO" then
        -- Solo-only fallback for instant stealth one-shots where victim didn't get to target attacker back
        for _, info in pairs(recentEnemies) do
            local t = info.lastSeen or 0
            if t > 0 and (now - t) <= 8 and t > bestTime then
                best = info
                bestTime = t
            end
        end
    end
    return best
end

function DS.Combat.RecordOpenWorldDeath(attackerInfo)
    if not DS.db or not DS.IsMember() then return false end
    if not DS.Combat.IsOpenWorld() or DS.Combat.IsInDuel() then return false end
    if not attackerInfo then return false end

    DS.Combat.EnrichEnemyInfo(attackerInfo)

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
        killerClass = attackerInfo.class or "",
        killerRace = attackerInfo.race or "",
        killerLevel = attackerInfo.level or 60,
        killerGuild = attackerInfo.guild or "",
        killingSpell = attackerInfo.killingSpell or "",
        fromDeathRecap = attackerInfo.fromDeathRecap and true or false,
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
        attackerInfo.class or "",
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
        victimClass = fields[4] or "",
        victimRace = fields[13] or "",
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
        killerClass = fields[4] or "",
        killerRace = fields[10] or "",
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
        DS.Bounties.PublishAutoVendetta(entry.killer, entry.killerClass, entry.killerLevel, entry.mapID, entry.x, entry.y, entry.victim, true, entry.killerRace)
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

local function ResolveEnemyByGUID(targetGUID)
    if not targetGUID or targetGUID == "" then return nil end
    local cached = DS.Combat.GetCachedEnemyInfo(targetGUID)
    if cached then
        return {
            name = cached.name,
            guid = cached.guid,
            class = cached.class,
            race = cached.race,
            level = cached.level,
            isTrivial = cached.isTrivial,
            engagedAt = (recentEnemies[cached.name] and recentEnemies[cached.name].engagedAt) or 0,
        }
    end
    local probes = { "target", "mouseover" }
    for i = 1, 20 do probes[#probes + 1] = "nameplate" .. i end
    for i = 1, 4 do probes[#probes + 1] = "party" .. i .. "target" end
    for i = 1, #probes do
        local u = probes[i]
        if _G.UnitExists and DS.SafeBool(_G.UnitExists(u), false) then
            local ug = _G.UnitGUID and DS.SafeStr(_G.UnitGUID(u), "") or ""
            if ug == targetGUID then
                return DS.Combat.InspectUnit(u, false)
            end
        end
    end
    return nil
end

local combatFrame = _G.CreateFrame("Frame", "DreadSyndicateCombatFrame")
combatFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
combatFrame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
combatFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
combatFrame:RegisterEvent("UNIT_TARGET")
combatFrame:RegisterEvent("UNIT_HEALTH")
combatFrame:RegisterEvent("UNIT_FLAGS")
combatFrame:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
combatFrame:RegisterEvent("PLAYER_ENTER_COMBAT")
combatFrame:RegisterEvent("PARTY_KILL")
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
pcall(combatFrame.RegisterEvent, combatFrame, "UNIT_PHASE")
pcall(combatFrame.RegisterEvent, combatFrame, "ZONE_CHANGED_NEW_AREA")
pcall(combatFrame.RegisterEvent, combatFrame, "UNIT_FACTION")
pcall(combatFrame.RegisterEvent, combatFrame, "UNIT_NAME_UPDATE")

combatFrame:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        if not (_G.UnitIsDeadOrGhost and DS.SafeBool(_G.UnitIsDeadOrGhost("player"), false)) then
            deathLocked = false
        end
    elseif event == "UNIT_PHASE" then
        local u = DS.SafeStr(arg1, "")
        if u == "" or u == "player" then
            DS.Combat.ResetLayerState(true)
            DS.Combat.InspectLayerFromUnit("target")
            DS.Combat.InspectLayerFromUnit("mouseover")
            for i = 1, 20 do DS.Combat.InspectLayerFromUnit("nameplate" .. i) end
        end
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        DS.Combat.ResetLayerState(false)
    elseif event == "PLAYER_REGEN_DISABLED" then
        inCombat = true
        DS.Combat.InspectUnit("target", (DS.Now() - lastPlayerActionAt) <= 6)
    elseif event == "PLAYER_REGEN_ENABLED" then
        inCombat = false
    elseif event == "PLAYER_ENTER_COMBAT" then
        lastPlayerActionAt = DS.Now()
        DS.Combat.InspectUnit("target", true)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local unit = DS.SafeStr(arg1, "")
        if unit == "player" or unit == "pet" then
            lastPlayerActionAt = DS.Now()
            DS.Combat.InspectUnit("target", true)
        end
    elseif event == "DUEL_REQUESTED" or event == "DUEL_INBOUNDS" then
        DS.player.inDuel = true
    elseif event == "DUEL_FINISHED" then
        DS.player.inDuel = false
        duelGraceUntil = DS.Now() + 5
    elseif event == "PLAYER_TARGET_CHANGED" then
        DS.Combat.InspectUnit("target", inCombat and ((DS.Now() - lastPlayerActionAt) <= 6))
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        DS.Combat.InspectUnit("mouseover", false)
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        local unit = DS.SafeStr(arg1, "")
        if unit ~= "" then
            local info = DS.Combat.InspectUnit(unit, false)
            if _G.C_Timer and _G.C_Timer.After and (not info or (info.guild or "") == "") then
                _G.C_Timer.After(0.30, function()
                    if _G.UnitExists and DS.SafeBool(_G.UnitExists(unit), false) then
                        DS.Combat.InspectUnit(unit, false)
                    end
                end)
            end
        end
    elseif event == "UNIT_FACTION" or event == "UNIT_NAME_UPDATE" then
        local unit = DS.SafeStr(arg1, "")
        if unit:sub(1, 9) == "nameplate" then
            DS.Combat.InspectUnit(unit, false)
        end
    elseif event == "UNIT_TARGET" then
        local unit = DS.SafeStr(arg1, "")
        if unit ~= "" then
            -- Never pass markEngaged=true on party1target / raidNtarget / nameplates!
            DS.Combat.InspectUnit(unit, false)
            DS.Combat.InspectUnit(unit .. "target", false)
        end
    elseif event == "UNIT_HEALTH" or event == "UNIT_FLAGS" then
        local unit = DS.SafeStr(arg1, "")
        if unit == "target" then
            DS.Combat.InspectUnit("target", inCombat and ((DS.Now() - lastPlayerActionAt) <= 6))
        elseif unit == "mouseover" or unit:sub(1, 9) == "nameplate" then
            DS.Combat.InspectUnit(unit, false)
        end
    elseif event == "PARTY_KILL" then
        if not DS.Combat.IsOpenWorld() or DS.Combat.IsInDuel() then return end
        local attackerGUID = DS.SafeStr(arg1, "")
        local targetGUID = DS.SafeStr(arg2, "")
        if attackerGUID == "" or targetGUID == "" then return end

        local now = DS.Now()
        local myGUID = _G.UnitGUID and DS.SafeStr(_G.UnitGUID("player"), "") or ""
        local petGUID = _G.UnitGUID and DS.SafeStr(_G.UnitGUID("pet"), "") or ""
        local isMyKill = (myGUID ~= "" and attackerGUID == myGUID)
            or (petGUID ~= "" and attackerGUID == petGUID)
        local isTeammateKill = (not isMyKill) and (IsGroupTeammateGUID(attackerGUID) or (myGUID ~= "" and attackerGUID ~= myGUID))

        local cached = ResolveEnemyByGUID(targetGUID)

        if isTeammateKill then
            -- A party/raid member landed the killing blow — NEVER claim it as our own kill or broadcast a guild banner!
            teammateKilledGUID[targetGUID] = now
            if cached and cached.name and cached.name ~= "" then
                teammateKilledName[DS.NormalizeName(cached.name):lower()] = now
            end
            -- Reaper Healer Duo Trial exception: silently credit active Healer assist in a 2-man Duo without claiming the kill
            local groupMode = DS.Combat.GetGroupMode()
            if groupMode == "DUO" and inCombat and (now - lastPlayerActionAt) <= 12
                and DS.char and DS.char.trialBranch == "HEALER" and cached and DS.Trials and DS.Trials.OnWorldKill then
                local vName = DS.NormalizeName(cached.name or "")
                local vLevel = DS.SafeNum(cached.level, DS.player.level)
                local lastFarm = (DS.db and DS.db.antiFarm and DS.db.antiFarm[vName]) or 0
                local validAssist = (vName ~= "") and (not cached.isTrivial)
                    and ((vLevel == 0) or (vLevel >= (DS.player.level - 2)))
                    and ((now - lastFarm) >= 86400)
                if validAssist and DS.db and DS.db.antiFarm then
                    DS.db.antiFarm[vName] = now
                    DS.Trials.OnWorldKill({
                        valid = true,
                        killType = "SQUAD",
                        groupMode = "DUO",
                        victimLevel = vLevel,
                    })
                end
            end
            return
        end

        if not isMyKill then return end
        if cached then
            DS.Combat.RecordOpenWorldKill(cached, nil, (now - lastHonorGainAt) <= 5)
        end
    elseif event == "PLAYER_PVP_KILLS_CHANGED" then
        if not DS.Combat.IsOpenWorld() or DS.Combat.IsInDuel() then return end
        local hk = _G.GetPVPLifetimeStats and DS.SafeNum(_G.GetPVPLifetimeStats(), lastLifetimeHK) or lastLifetimeHK
        if hk > lastLifetimeHK then
            lastLifetimeHK = hk
            lastHonorGainAt = DS.Now()
            -- Retroactively confirm honor on a kill WE already landed within the last 5 seconds
            if DS.db and DS.db.bloodLedger and DS.db.bloodLedger[1] then
                local top = DS.db.bloodLedger[1]
                if DS.IsSamePlayer(top.killer, DS.player.name) and (lastHonorGainAt - (top.ts or 0)) <= 5 then
                    top.honorVerified = true
                end
            end
            -- CRITICAL: In a Party/Raid, WoW increments HKs for ALL nearby teammates even if they dealt 0 damage!
            -- Never originate a kill from PLAYER_PVP_KILLS_CHANGED when grouped; require PARTY_KILL.
            if DS.Combat.GetGroupMode() == "SOLO" then
                local victim = FindMostRecentEngagedVictim()
                if victim then
                    DS.Combat.RecordOpenWorldKill(victim, nil, true)
                end
            end
        end
    elseif event == "CHAT_MSG_COMBAT_HONOR_GAIN" then
        if not DS.Combat.IsOpenWorld() or DS.Combat.IsInDuel() then return end
        if DS.IsSecret(arg1) then return end
        local msg = DS.SafeStr(arg1, "")
        -- Parse English ("<Name> dies, honorable kill...") or Spanish ("<Name> muere, muerte con honor...")
        local vName = msg:match("^(.+) dies,") or msg:match("^(.+) muere,")
        if vName then
            lastHonorGainAt = DS.Now()
            vName = DS.NormalizeName(vName)
            -- Retroactively confirm honor if PARTY_KILL just recorded our kill
            if DS.db and DS.db.bloodLedger and DS.db.bloodLedger[1] then
                local top = DS.db.bloodLedger[1]
                if DS.IsSamePlayer(top.killer, DS.player.name) and (lastHonorGainAt - (top.ts or 0)) <= 5 then
                    top.honorVerified = true
                end
            end
            -- CRITICAL: In a Party/Raid, WoW sends CHAT_MSG_COMBAT_HONOR_GAIN to ALL nearby party members
            -- whenever ANY party member gets a kill! Only use Honor chat as a kill fallback when SOLO.
            if DS.Combat.GetGroupMode() ~= "SOLO" then return end

            local cached = recentEnemies[vName]
            if not cached then
                for k, info in pairs(recentEnemies) do
                    if DS.IsSamePlayer(k, vName) then cached = info; break end
                end
            end
            if not cached then
                local meta = DS.Combat.GetCachedEnemyInfo(vName)
                if meta then
                    cached = { name = meta.name, guid = meta.guid, class = meta.class, race = meta.race, level = meta.level, isTrivial = meta.isTrivial }
                end
            end
            cached = cached or { name = vName, class = "", race = "", level = DS.player.level }
            if not WasTeammateKill(cached) then
                DS.Combat.RecordOpenWorldKill(cached, nil, true)
            end
        end
    elseif event == "PLAYER_DEAD" then
        if not DS.Combat.IsOpenWorld() or DS.Combat.IsInDuel() then return end
        local fallbackAttacker = FindMostRecentAttackerForDeath()
        local recapKiller = DS.Combat.ReadDeathRecapKiller()
        if recapKiller then
            DS.Combat.RecordOpenWorldDeath(recapKiller)
        elseif _G.C_DeathRecap and type(_G.C_DeathRecap.GetRecapEvents) == "function" and _G.C_Timer and _G.C_Timer.After then
            _G.C_Timer.After(0.85, function()
                if deathLocked or not DS.Combat.IsOpenWorld() or DS.Combat.IsInDuel() then return end
                local delayedKiller = DS.Combat.ReadDeathRecapKiller() or fallbackAttacker
                if delayedKiller then
                    DS.Combat.RecordOpenWorldDeath(delayedKiller)
                end
            end)
        elseif fallbackAttacker then
            DS.Combat.RecordOpenWorldDeath(fallbackAttacker)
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
