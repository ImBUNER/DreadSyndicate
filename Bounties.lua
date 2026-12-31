-- DreadSyndicate: Bounties, Vendettas, 40/60/70 Economy, VIP Lock, Dual Layer Hopping,
-- Execution Certificates (Indulgencio Diezmos), Defaulter Blacklist & SOS Anti-Panic Beacon

local _, DS = ...
DS.Bounties = {}

local lastSosAt = 0
local sosMutedUntil = 0

-- ============================================================================
-- Economy & Quota Helpers
-- ============================================================================

function DS.Bounties.GetSplit(gold, rankLvl)
    gold = math.max(0, math.floor(DS.SafeNum(gold, 0)))
    local info = DS.GetRankInfo(rankLvl ~= nil and rankLvl or DS.player.rankLvl)
    local share = info.bountyShare or 0
    local hunterGold = math.floor(gold * share + 0.5)
    local treasuryGold = math.max(0, gold - hunterGold)
    return hunterGold, treasuryGold, math.floor(share * 100 + 0.5)
end

function DS.Bounties.IsVIPContract(entry)
    if not entry or entry.kind ~= "BOUNTY" then return false end
    local threshold = (DS.db and DS.db.config and DS.db.config.vipThresholdGold) or 25
    return (entry.gold or 0) >= threshold or entry.service == "ESCORT" or entry.service == "MERC"
end

function DS.Bounties.CanClaim(entry)
    if not entry or entry.status ~= "ACTIVE" then return false, "INACTIVE" end
    if entry.kind == "VENDETTA" then return false, "VENDETTA_OPEN" end
    if DS.IsProspect() then return false, "PROSPECT_LOCKED" end
    if DS.Bounties.IsVIPContract(entry) and not DS.IsReaperOrHigher() then
        return false, "VIP_ONLY"
    end
    entry.hunters = entry.hunters or {}
    -- Purge expired 30-min reservations
    local now = DS.Now()
    local active = {}
    for i = 1, #entry.hunters do
        local h = entry.hunters[i]
        if (now - (h.claimedAt or 0)) < 1800 then
            active[#active + 1] = h
            if h.name == DS.player.name then
                return false, "ALREADY_CLAIMED"
            end
        end
    end
    entry.hunters = active
    if #entry.hunters >= 2 then
        return false, "FULL"
    end
    return true, "OK"
end

function DS.Bounties.GetWeeklyVendettaInfo()
    local info = DS.GetRankInfo(DS.player.rankLvl)
    local quota = info.vendettaQuota
    if quota == nil then
        return nil, 0, true -- Unlimited (Command)
    end
    local curWeek = DS.WeekKey()
    if DS.char.vendettaWeek ~= curWeek then
        DS.char.vendettaWeek = curWeek
        DS.char.vendettaUsed = 0
    end
    local used = DS.char.vendettaUsed or 0
    local rem = math.max(0, quota - used)
    return quota, rem, rem > 0
end

-- ============================================================================
-- Client Reputation & Permanent Defaulter Blacklist
-- ============================================================================

function DS.Bounties.GetClientStatus(clientName)
    clientName = DS.NormalizeName(clientName)
    if clientName == "" or not DS.db then return "NEW" end
    local rec = DS.db.clients[clientName]
    return rec and rec.status or "NEW"
end

function DS.Bounties.IsDefaulter(clientName)
    return DS.Bounties.GetClientStatus(clientName) == "DEFAULTER"
end

function DS.Bounties.SetClientStatus(clientName, status, note)
    if not DS.IsCommand() then return false end
    clientName = DS.NormalizeName(clientName)
    if clientName == "" then return false end
    local rec = DS.db.clients[clientName] or { status = "NEW", paidCount = 0, totalGold = 0 }
    rec.status = status
    if note then rec.notes = note end
    rec.flaggedAt = DS.Now()
    rec.flaggedBy = DS.player.name
    DS.db.clients[clientName] = rec
    DS.Comm.SendGuild("CL_STAT", { clientName, status, DS.player.name, note or "" })
    DS.FireCallback("BOUNTIES_UPDATED")
    DS.FireCallback("COMMAND_UPDATED")
    return true
end

-- ============================================================================
-- Publishing Bounties & Vendettas (Automatic 48h & Manual Weekly Quota)
-- ============================================================================

local function CleanupExpired()
    if not DS.db then return end
    local now = DS.Now()
    for i = #DS.db.bounties, 1, -1 do
        local b = DS.db.bounties[i]
        if b.status == "ACTIVE" and b.expiresAt and now > b.expiresAt then
            b.status = "EXPIRED"
        end
    end
end

function DS.Bounties.DeduplicateVendettas()
    if not DS.db or not DS.db.bounties then return 0 end
    CleanupExpired()
    local seen = {}
    local removed = 0
    local i = 1
    while i <= #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b.status == "ACTIVE" and b.kind == "VENDETTA" then
            local key = DS.NormalizeName(b.target or ""):lower()
            local first = key:match("^([^%s]+)") or key
            local existing = seen[key] or seen[first]
            if existing and DS.IsSamePlayer(existing.target, b.target) then
                -- Keep richer full name / metadata on the surviving entry
                if #(b.target or "") > #(existing.target or "") then existing.target = b.target end
                if (b.spottedAt or 0) > (existing.spottedAt or 0) then
                    existing.spottedAt = b.spottedAt
                    if (b.mapID or 0) > 0 then existing.mapID = b.mapID; existing.x = b.x; existing.y = b.y end
                end
                if (b.expiresAt or 0) > (existing.expiresAt or 0) then existing.expiresAt = b.expiresAt end
                table.remove(DS.db.bounties, i)
                removed = removed + 1
            else
                if key ~= "" then seen[key] = b end
                if first ~= "" and not seen[first] then seen[first] = b end
                i = i + 1
            end
        else
            i = i + 1
        end
    end
    return removed
end

function DS.Bounties.FindActiveTarget(targetName)
    if not DS.db then return nil end
    CleanupExpired()
    targetName = DS.NormalizeName(targetName)
    if targetName == "" then return nil end
    for i = 1, #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b.status == "ACTIVE" and DS.IsSamePlayer(b.target, targetName) then
            return b
        end
    end
    return nil
end

function DS.Bounties.PublishAutoVendetta(targetName, targetClass, targetLevel, mapID, x, y, victimName, fromNetwork, targetRace)
    if not DS.db then return nil end
    targetName = DS.NormalizeName(targetName)
    if targetName == "" then return nil end

    -- Avoid duplicating an already active vendetta on the same target
    local existing = DS.Bounties.FindActiveTarget(targetName)
    if existing then
        if #targetName > #(existing.target or "") then existing.target = targetName end
        existing.mapID = (mapID and mapID > 0) and mapID or existing.mapID
        existing.x = (x and x > 0) and x or existing.x
        existing.y = (y and y > 0) and y or existing.y
        if targetClass and targetClass ~= "" then existing.targetClass = targetClass end
        if targetLevel and targetLevel > 0 then existing.targetLevel = targetLevel end
        if targetRace and targetRace ~= "" then existing.targetRace = targetRace end
        existing.spottedAt = DS.Now()
        existing.expiresAt = DS.Now() + 48 * 3600
        DS.FireCallback("BOUNTIES_UPDATED")
        return existing
    end

    local entry = {
        id = DS.GenID("VEND"),
        kind = "VENDETTA",
        service = "KILL",
        status = "ACTIVE",
        target = targetName,
        targetClass = targetClass or "",
        targetLevel = targetLevel or 60,
        targetRace = targetRace or "",
        gold = 0,
        client = victimName or DS.player.name,
        postedBy = victimName or DS.player.name,
        mapID = mapID or 0,
        x = x or 0,
        y = y or 0,
        layerID = 0,
        createdAt = DS.Now(),
        spottedAt = DS.Now(),
        expiresAt = DS.Now() + 48 * 3600,
        hunters = {},
        auto = true,
    }
    table.insert(DS.db.bounties, 1, entry)
    if not fromNetwork then
        DS.Comm.SendGuild("BNT_ADD", {
            entry.id, "VENDETTA", "KILL", entry.target, entry.targetClass, tostring(entry.targetLevel),
            "0", entry.client, entry.postedBy, tostring(entry.mapID), tostring(entry.x), tostring(entry.y),
            "0", "", entry.targetRace,
        })
    end
    DS.FireCallback("BOUNTIES_UPDATED")
    return entry
end

function DS.Bounties.PublishManualVendetta(targetName, targetClass, mapID, notes, targetLevel, targetRace)
    targetName = DS.NormalizeName(targetName)
    if targetName == "" then return nil, "EMPTY" end

    -- Never duplicate an already active Vendetta/Bounty on the same target (and don't waste weekly quota!)
    local existing = DS.Bounties.FindActiveTarget(targetName)
    if existing then
        local curMap, cx, cy = DS.Data.GetCurrentPlayerLocation()
        if #targetName > #(existing.target or "") then existing.target = targetName end
        if (mapID and mapID > 0) then existing.mapID = mapID elseif curMap > 0 then existing.mapID = curMap; existing.x = cx; existing.y = cy end
        if targetClass and targetClass ~= "" then existing.targetClass = targetClass end
        if targetLevel and tonumber(targetLevel) and tonumber(targetLevel) > 0 then existing.targetLevel = tonumber(targetLevel) end
        if targetRace and targetRace ~= "" then existing.targetRace = targetRace end
        existing.spottedAt = DS.Now()
        if existing.kind == "VENDETTA" then
            existing.expiresAt = DS.Now() + 48 * 3600
        end
        DS.Print(DS.T(
            targetName .. " ya tiene una Vendetta activa (ubicación y contador de 48h actualizados, sin duplicar).",
            targetName .. " already has an active Vendetta (location & 48h timer refreshed, no duplicate added)."
        ))
        DS.FireCallback("BOUNTIES_UPDATED")
        return existing, "ALREADY_ACTIVE"
    end

    local quota, rem, allowed = DS.Bounties.GetWeeklyVendettaInfo()
    if not allowed then
        DS.Print(DS.T("Has agotado tu cuota semanal de Vendettas manuales.", "You have exhausted your weekly manual Vendetta quota."))
        return nil, "QUOTA"
    end

    if quota ~= nil then
        DS.char.vendettaUsed = (DS.char.vendettaUsed or 0) + 1
    end

    local curMap, x, y = DS.Data.GetCurrentPlayerLocation()
    local entry = {
        id = DS.GenID("MVEND"),
        kind = "VENDETTA",
        service = "KILL",
        status = "ACTIVE",
        target = targetName,
        targetClass = targetClass or "",
        targetLevel = tonumber(targetLevel) or 60,
        targetRace = targetRace or "",
        gold = 0,
        client = DS.player.name,
        postedBy = DS.player.name,
        mapID = (mapID and mapID > 0) and mapID or curMap,
        x = x,
        y = y,
        layerID = 0,
        notes = DS.SafeStr(notes, ""),
        createdAt = DS.Now(),
        spottedAt = DS.Now(),
        expiresAt = DS.Now() + 48 * 3600,
        hunters = {},
        auto = false,
    }
    table.insert(DS.db.bounties, 1, entry)
    DS.Comm.SendGuild("BNT_ADD", {
        entry.id, "VENDETTA", "KILL", entry.target, entry.targetClass, tostring(entry.targetLevel),
        "0", entry.client, entry.postedBy, tostring(entry.mapID), tostring(entry.x), tostring(entry.y),
        "0", entry.notes, entry.targetRace,
    })
    DS.FireCallback("BOUNTIES_UPDATED")
    return entry
end

function DS.Bounties.PublishContract(data)
    if not DS.IsCommand() then return nil, "NO_PERM" end
    local targetName = DS.NormalizeName(data.target or "")
    local clientName = DS.NormalizeName(data.client or "")
    if targetName == "" or clientName == "" then return nil, "INVALID" end
    if DS.Bounties.IsDefaulter(clientName) then return nil, "DEFAULTER" end

    local entry = {
        id = DS.GenID("BNT"),
        kind = "BOUNTY",
        service = data.service or "KILL",
        status = "ACTIVE",
        target = targetName,
        targetClass = data.targetClass or "",
        targetLevel = tonumber(data.targetLevel) or 60,
        targetRace = data.targetRace or "",
        gold = math.max(0, math.floor(tonumber(data.gold) or 0)),
        client = clientName,
        postedBy = DS.player.name,
        mapID = tonumber(data.mapID) or 0,
        x = tonumber(data.x) or 0,
        y = tonumber(data.y) or 0,
        layerID = tonumber(data.layerID) or 0,
        notes = DS.SafeStr(data.notes, ""),
        createdAt = DS.Now(),
        spottedAt = 0,
        expiresAt = DS.Now() + 48 * 3600,
        hunters = {},
    }
    table.insert(DS.db.bounties, 1, entry)
    DS.Comm.SendGuild("BNT_ADD", {
        entry.id, "BOUNTY", entry.service, entry.target, entry.targetClass, tostring(entry.targetLevel),
        tostring(entry.gold), entry.client, entry.postedBy, tostring(entry.mapID), tostring(entry.x), tostring(entry.y),
        tostring(entry.layerID), entry.notes, entry.targetRace,
    })
    DS.FireCallback("BOUNTIES_UPDATED")
    return entry
end

-- ============================================================================
-- Claiming Hunts (Max 2 Hunters) & Dual Layer Hopping (Plan A / Plan B)
-- ============================================================================

function DS.Bounties.Claim(bountyId)
    local entry = nil
    for i = 1, #DS.db.bounties do
        if DS.db.bounties[i].id == bountyId then entry = DS.db.bounties[i]; break end
    end
    local ok, reason = DS.Bounties.CanClaim(entry)
    if not ok then return false, reason end

    table.insert(entry.hunters, {
        name = DS.player.name,
        rankLvl = DS.player.rankLvl,
        claimedAt = DS.Now(),
    })

    DS.Comm.SendGuild("BNT_CLM", { entry.id, DS.player.name, tostring(DS.player.rankLvl) })

    -- Automatically offer Plan A layer ping to external client if it's a gold contract
    if entry.kind == "BOUNTY" and entry.client and entry.client ~= "" and entry.client ~= DS.player.name then
        DS.Bounties.RequestPlanALayer(entry.id)
    end

    DS.FireCallback("BOUNTIES_UPDATED")
    return true
end

function DS.Bounties.RequestPlanALayer(bountyId)
    for i = 1, #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b.id == bountyId and b.client and b.client ~= "" then
            DS.Comm.SendWhisper(b.client, "LAY_REQ", { b.id, DS.player.name, b.target }, 10)
            DS.Print(DS.T(
                "Plan A enviado a " .. b.client .. " para invitarte a su capa.",
                "Plan A sent to " .. b.client .. " to invite you to their layer."
            ))
            return true
        end
    end
    return false
end

function DS.Bounties.FindGuildmateInZone(mapID)
    if not mapID or mapID <= 0 or not DS.db then return nil end
    -- Check live Radar coords first, then member roster fallback
    if DS.Map and DS.Map.liveCoords then
        for name, info in pairs(DS.Map.liveCoords) do
            if not DS.IsSamePlayer(name, DS.player.name) and info.mapID == mapID then
                return name
            end
        end
    end
    for name, rec in pairs(DS.db.members) do
        if not DS.IsSamePlayer(name, DS.player.name) and rec.online and rec.zoneID == mapID then
            return name
        end
    end
    return nil
end

function DS.Bounties.FindGuildmateOnLayer(layerID)
    return DS.Bounties.FindGuildmateInZone(layerID)
end

function DS.Bounties.RequestPlanBLayer(bountyId)
    for i = 1, #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b.id == bountyId then
            local targetMap = b.mapID or 0
            local zName = DS.Data.GetZoneName(targetMap)
            local helper = DS.Bounties.FindGuildmateInZone(targetMap)
            DS.Comm.SendGuild("LAY_GLD", { b.id, DS.player.name, tostring(targetMap), helper or "" }, 10)
            if helper then
                DS.Print(DS.T(
                    "Plan B: invitación de capa en " .. zName .. " solicitada a " .. helper .. ".",
                    "Plan B: layer invite in " .. zName .. " requested from " .. helper .. "."
                ))
            else
                DS.Print(DS.T(
                    "Plan B difundido a la hermandad buscando hermano en " .. zName .. ".",
                    "Plan B broadcast to guild searching for a guildmate in " .. zName .. "."
                ))
            end
            return true, helper
        end
    end
    return false
end

local spottedAlertCD = {} -- [bountyId] = lastAlertTimestamp (90s anti-spam)
local SPOTTED_ALERT_COOLDOWN = 90

local function IsAssignedHunter(entry, playerName)
    if not entry or not entry.hunters then return false end
    for i = 1, #entry.hunters do
        if DS.IsSamePlayer(entry.hunters[i].name, playerName) then
            return true
        end
    end
    return false
end

function DS.Bounties.ResetSpottedCooldowns()
    spottedAlertCD = {}
end

function DS.Bounties.OnTargetSpotted(targetName, classFile, level, raceFile)
    -- Prospects are completely isolated from Bounties & Vendettas
    if not DS.IsSlayerOrHigher() then return end
    local b = DS.Bounties.FindActiveTarget(targetName)
    if not b then return end

    if classFile and classFile ~= "" then b.targetClass = classFile end
    if level and level > 0 then b.targetLevel = level end
    if raceFile and raceFile ~= "" then b.targetRace = raceFile end

    local now = DS.Now()
    local mapID, x, y, zoneText = DS.Data.GetCurrentPlayerLocation()
    if mapID and mapID > 0 then
        b.mapID = mapID
        b.x = x
        b.y = y
    end

    -- Local Spy-style alert for the member who just spotted the marked target (90s cooldown)
    if (now - (spottedAlertCD[b.id] or 0)) >= SPOTTED_ALERT_COOLDOWN then
        spottedAlertCD[b.id] = now
        DS.FireCallback("TARGET_SPOTTED_ALERT", {
            entry = b,
            spotter = DS.player.name,
            isLocal = true,
            mapID = b.mapID or mapID or 0,
            x = b.x or x or 0,
            y = b.y or y or 0,
            zoneText = zoneText or "",
        })
    end

    -- Relay sighting to guild (throttled every 20s per target)
    if (now - (b.spottedAt or 0)) >= 20 then
        b.spottedAt = now
        DS.Comm.SendGuild("BNT_SPT", {
            b.id, tostring(b.mapID or 0), tostring(b.x or 0), tostring(b.y or 0),
            "0", DS.player.name, zoneText or "",
        }, 15)
        DS.FireCallback("BOUNTIES_UPDATED")
    end
end

-- ============================================================================
-- Automatic Execution Certificate (Zero Extra Clicks, Indulgencio Diezmos Invoice)
-- ============================================================================

function DS.Bounties.CompleteTarget(bountyId, killerName, isDuo, mapID, x, y)
    local entry = nil
    for i = 1, #DS.db.bounties do
        if DS.db.bounties[i].id == bountyId then entry = DS.db.bounties[i]; break end
    end
    if not entry or entry.status ~= "ACTIVE" then return nil end

    entry.status = "EXECUTED"
    entry.executedAt = DS.Now()
    entry.executedBy = killerName or DS.player.name
    entry.executedDuo = isDuo and true or false
    entry.mapID = mapID or entry.mapID
    entry.x = x or entry.x
    entry.y = y or entry.y

    local hunterGold, treasuryGold, pct = DS.Bounties.GetSplit(entry.gold or 0, DS.player.rankLvl)
    local treasurer = (DS.db.config and DS.db.config.treasurer) or "Indulgencio Diezmos"

    if entry.kind == "BOUNTY" and (entry.gold or 0) > 0 then
        local rec = DS.EnsureMemberRecord(entry.executedBy)
        if rec then
            rec.goldRaised = (rec.goldRaised or 0) + entry.gold
        end
    end

    -- Reaper service trial credit
    if DS.Trials and DS.Trials.OnContractCompleted then
        DS.Trials.OnContractCompleted()
    end

    local cert = {
        id = entry.id,
        kind = entry.kind,
        target = entry.target,
        killer = entry.executedBy,
        client = entry.client,
        gold = entry.gold or 0,
        hunterGold = hunterGold,
        treasuryGold = treasuryGold,
        hunterPct = pct,
        duoSplit = entry.executedDuo,
        treasurer = treasurer,
        mapID = entry.mapID,
        x = entry.x,
        y = entry.y,
        ts = entry.executedAt,
    }

    -- Automatically notify guild/Command + external client via addon channel
    DS.Comm.SendGuild("BNT_EXE", {
        entry.id, entry.executedBy, tostring(entry.gold or 0), tostring(treasuryGold),
        entry.client or "", treasurer, tostring(entry.mapID or 0), tostring(entry.x or 0), tostring(entry.y or 0),
    })
    if entry.kind == "BOUNTY" and entry.client and entry.client ~= "" and entry.client ~= DS.player.name then
        DS.Comm.SendWhisper(entry.client, "CERT_CL", {
            entry.id, entry.target, entry.executedBy, tostring(entry.gold or 0), treasurer, tostring(entry.mapID or 0),
        })
    end

    DS.FireCallback("EXECUTION_CERTIFICATE", cert)
    DS.FireCallback("BOUNTIES_UPDATED")
    return cert
end

-- ============================================================================
-- SOS Open-World Beacon (Anytime in Open World; Blocked in Capitals & Instances)
-- ============================================================================

local SAFE_CAPITAL_MAPS = {
    [1453] = true, -- Stormwind
    [1454] = true, -- Orgrimmar
    [1455] = true, -- Ironforge
    [1456] = true, -- Thunder Bluff
    [1457] = true, -- Darnassus
    [1458] = true, -- Undercity
}

function DS.Bounties.GetSOSCooldownRemaining()
    local cd = (DS.db and DS.db.config and DS.db.config.sosCooldownSec) or 300
    local elapsed = DS.Now() - (lastSosAt or 0)
    if lastSosAt > 0 and elapsed < cd then
        return math.max(0, cd - elapsed)
    end
    return 0
end

function DS.Bounties.TriggerSOS()
    if not DS.IsMember() then return false end
    local now = DS.Now()
    local rem = DS.Bounties.GetSOSCooldownRemaining()
    if rem > 0 then
        DS.Print(DS.T("SOS en enfriamiento (" .. rem .. "s).", "SOS on cooldown (" .. rem .. "s)."))
        return false
    end

    local inCombat = _G.InCombatLockdown and DS.SafeBool(_G.InCombatLockdown(), false) or false
    local isDebug = DS.db and DS.db.config and DS.db.config.debug
    local mapID, x, y, zoneText, instanceType = DS.Data.GetCurrentPlayerLocation()

    -- Block inside dungeons, raids, BGs, arenas
    if (instanceType and instanceType ~= "" and instanceType ~= "none") and not isDebug then
        DS.Print(DS.T(
            "SOS solo está disponible en Mundo Abierto (no en mazmorras ni BGs).",
            "SOS is only available in the Open World (not in dungeons or BGs)."
        ))
        return false
    end

    -- Block in safe sanctuary / capital cities unless actively in combat (e.g., city defense)
    local pvpType = _G.GetZonePVPInfo and DS.SafeStr(_G.GetZonePVPInfo(), ""):lower() or ""
    local isSafeCity = (pvpType == "sanctuary") or (SAFE_CAPITAL_MAPS[mapID] == true)
    if isSafeCity and not inCombat and not isDebug then
        DS.Print(DS.T(
            "SOS desactivado en ciudades capitales/zonas seguras fuera de combate.",
            "SOS is disabled in safe capital cities/sanctuaries while out of combat."
        ))
        return false
    end

    lastSosAt = now
    DS.Comm.SendGuild("SOS", {
        DS.player.name, tostring(DS.player.rankLvl), tostring(mapID), tostring(x), tostring(y),
        "0", zoneText,
    })
    DS.Print(DS.T("¡BALIZA SOS ENVIADA AL SINDICATO!", "SOS BEACON SENT TO THE SYNDICATE!"))
    return true
end

function DS.Bounties.MuteSOS(minutes)
    if not DS.IsCommand() then return end
    sosMutedUntil = DS.Now() + (minutes or 15) * 60
end

-- ============================================================================
-- Network Handlers
-- ============================================================================

DS.Comm.Register("BNT_ADD", function(fields, sender)
    if not DS.db or DS.IsSamePlayer(sender, DS.player.name) then return end
    local id = fields[1]
    local kind = fields[2] or "BOUNTY"
    local target = DS.NormalizeName(fields[4] or "")
    for i = 1, #DS.db.bounties do
        if DS.db.bounties[i].id == id then return end
    end
    if kind == "VENDETTA" and target ~= "" then
        local existing = DS.Bounties.FindActiveTarget(target)
        if existing then
            if #target > #(existing.target or "") then existing.target = target end
            local mID, bx, by = tonumber(fields[10]) or 0, tonumber(fields[11]) or 0, tonumber(fields[12]) or 0
            if mID > 0 then existing.mapID = mID; existing.x = bx; existing.y = by end
            if fields[5] and fields[5] ~= "" then existing.targetClass = fields[5] end
            if tonumber(fields[6]) and tonumber(fields[6]) > 0 then existing.targetLevel = tonumber(fields[6]) end
            if fields[15] and fields[15] ~= "" then existing.targetRace = fields[15] end
            existing.spottedAt = DS.Now()
            if existing.kind == "VENDETTA" then existing.expiresAt = DS.Now() + 48 * 3600 end
            DS.FireCallback("BOUNTIES_UPDATED")
            return
        end
    end
    table.insert(DS.db.bounties, 1, {
        id = id,
        kind = kind,
        service = fields[3] or "KILL",
        status = "ACTIVE",
        target = target,
        targetClass = fields[5] or "",
        targetLevel = tonumber(fields[6]) or 60,
        targetRace = fields[15] or "",
        gold = tonumber(fields[7]) or 0,
        client = fields[8] or sender,
        postedBy = fields[9] or sender,
        mapID = tonumber(fields[10]) or 0,
        x = tonumber(fields[11]) or 0,
        y = tonumber(fields[12]) or 0,
        layerID = 0,
        notes = fields[14] or "",
        createdAt = DS.Now(),
        spottedAt = DS.Now(),
        expiresAt = DS.Now() + ((kind == "BOUNTY") and (7 * 86400) or (48 * 3600)),
        hunters = {},
    })
    DS.FireCallback("BOUNTIES_UPDATED")
end)

DS.Comm.Register("BNT_CLM", function(fields, sender)
    if not DS.db then return end
    local id, hunter, rLvl = fields[1], fields[2] or sender, tonumber(fields[3]) or 5
    for i = 1, #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b.id == id then
            b.hunters = b.hunters or {}
            for j = 1, #b.hunters do
                if b.hunters[j].name == hunter then return end
            end
            if #b.hunters < 2 then
                table.insert(b.hunters, { name = hunter, rankLvl = rLvl, claimedAt = DS.Now() })
                DS.FireCallback("BOUNTIES_UPDATED")
            end
            return
        end
    end
end)

DS.Comm.Register("BNT_SPT", function(fields, sender)
    if not DS.db then return end
    local id = fields[1]
    local spotter = (fields[6] and fields[6] ~= "") and fields[6] or sender
    local zoneText = fields[7] or ""
    for i = 1, #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b.id == id and b.status == "ACTIVE" then
            local now = DS.Now()
            b.mapID = tonumber(fields[2]) or b.mapID
            b.x = tonumber(fields[3]) or b.x
            b.y = tonumber(fields[4]) or b.y
            b.layerID = tonumber(fields[5]) or b.layerID
            b.spottedAt = now
            DS.FireCallback("BOUNTIES_UPDATED")

            -- Option A Remote Sighting Alert (Slayer+ only; Prospects completely isolated):
            -- Alert ONLY guildmates in the same zone OR assigned hunters on that Gold Contract.
            if DS.IsSlayerOrHigher() and not DS.IsSamePlayer(spotter, DS.player.name) then
                local myMap = DS.Data.GetCurrentPlayerLocation()
                local sameZone = (myMap and myMap > 0 and myMap == (b.mapID or 0))
                local assigned = IsAssignedHunter(b, DS.player.name)
                if (sameZone or assigned) and (now - (spottedAlertCD[b.id] or 0)) >= SPOTTED_ALERT_COOLDOWN then
                    spottedAlertCD[b.id] = now
                    DS.FireCallback("TARGET_SPOTTED_ALERT", {
                        entry = b,
                        spotter = spotter,
                        isLocal = false,
                        mapID = b.mapID or 0,
                        x = b.x or 0,
                        y = b.y or 0,
                        zoneText = zoneText,
                    })
                end
            end
            return
        end
    end
end)

DS.Comm.Register("BNT_EXE", function(fields, sender)
    if not DS.db or sender == DS.player.name then return end
    local id, killer, gold = fields[1], fields[2] or sender, tonumber(fields[3]) or 0
    for i = 1, #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b.id == id then
            b.status = "EXECUTED"
            b.executedBy = killer
            b.executedAt = DS.Now()
            break
        end
    end
    local rec = DS.EnsureMemberRecord(killer)
    if rec and gold > 0 then
        rec.goldRaised = (rec.goldRaised or 0) + gold
    end
    DS.FireCallback("BOUNTIES_UPDATED")
end)

-- External Client receives Plan A layer invite prompt or Execution Certificate
DS.Comm.Register("LAY_REQ", function(fields, sender)
    DS.FireCallback("LAYER_INVITE_PROMPT", {
        bountyId = fields[1],
        hunter = fields[2] or sender,
        target = fields[3] or "",
        plan = "A",
    })
end)

DS.Comm.Register("LAY_GLD", function(fields, sender)
    local reqHunter = fields[2] or sender
    local targetMap = tonumber(fields[3]) or 0
    local preferred = fields[4] or ""
    if DS.IsSamePlayer(reqHunter, DS.player.name) then return end
    local myMap = DS.Data.GetCurrentPlayerLocation()
    if (preferred ~= "" and DS.IsSamePlayer(preferred, DS.player.name)) or (targetMap > 0 and myMap == targetMap) then
        DS.FireCallback("LAYER_INVITE_PROMPT", {
            bountyId = fields[1],
            hunter = reqHunter,
            mapID = targetMap,
            plan = "B",
        })
    end
end)

DS.Comm.Register("CERT_CL", function(fields, sender)
    DS.FireCallback("EXECUTION_CERTIFICATE", {
        id = fields[1],
        kind = "BOUNTY",
        target = fields[2] or "",
        killer = fields[3] or sender,
        gold = tonumber(fields[4]) or 0,
        treasurer = fields[5] or "Indulgencio Diezmos",
        mapID = tonumber(fields[6]) or 0,
        isClientView = true,
        ts = DS.Now(),
    })
end)

DS.Comm.Register("CL_STAT", function(fields)
    if not DS.db then return end
    local name, status, by, note = fields[1], fields[2], fields[3], fields[4]
    if name and name ~= "" then
        local rec = DS.db.clients[name] or { paidCount = 0, totalGold = 0 }
        rec.status = status
        rec.flaggedBy = by
        rec.notes = note
        rec.flaggedAt = DS.Now()
        DS.db.clients[name] = rec
        DS.FireCallback("COMMAND_UPDATED")
    end
end)

DS.Comm.Register("SOS", function(fields, sender)
    if not DS.IsMember() or DS.IsSamePlayer(sender, DS.player.name) then return end
    if DS.Now() < sosMutedUntil then return end
    local sos = {
        player = fields[1] or sender,
        rankLvl = tonumber(fields[2]) or 5,
        mapID = tonumber(fields[3]) or 0,
        x = tonumber(fields[4]) or 0,
        y = tonumber(fields[5]) or 0,
        layerID = 0,
        zoneText = fields[7] or "",
        ts = DS.Now(),
    }
    DS.FireCallback("SOS_ALERT", sos)
end)

DS.RegisterCallback("DB_READY", function()
    DS.Bounties.DeduplicateVendettas()
end)

