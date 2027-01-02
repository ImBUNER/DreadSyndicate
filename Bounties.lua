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

local function MarkBountySeen(bountyId)
    if not DS.char or not bountyId or bountyId == "" then return end
    DS.char.seenBountyIds = DS.char.seenBountyIds or {}
    local now = DS.Now()
    DS.char.seenBountyIds[bountyId] = now
    for k, ts in pairs(DS.char.seenBountyIds) do
        if (now - (tonumber(ts) or 0)) > (14 * 86400) then
            DS.char.seenBountyIds[k] = nil
        end
    end
end

function DS.Bounties.GetActiveGoldContractSummary()
    local sum = { active = 0, unseen = 0, totalGold = 0 }
    if not DS.db or not DS.db.bounties then return sum end
    CleanupExpired()
    local seen = (DS.char and DS.char.seenBountyIds) or {}
    for i = 1, #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b and b.kind == "BOUNTY" and b.status == "ACTIVE" then
            sum.active = sum.active + 1
            sum.totalGold = sum.totalGold + (tonumber(b.gold) or 0)
            if not seen[b.id] then
                sum.unseen = sum.unseen + 1
            end
        end
    end
    return sum
end

function DS.Bounties.MarkAllActiveSeen()
    if not DS.db or not DS.db.bounties or not DS.char then return 0 end
    local marked = 0
    DS.char.seenBountyIds = DS.char.seenBountyIds or {}
    for i = 1, #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b and b.kind == "BOUNTY" and b.status == "ACTIVE" and b.id and not DS.char.seenBountyIds[b.id] then
            MarkBountySeen(b.id)
            marked = marked + 1
        end
    end
    return marked
end

local function AnnounceNewGoldContract(entry, isPublisher)
    if not entry or entry.kind ~= "BOUNTY" then return end
    MarkBountySeen(entry.id)
    -- Strict rank isolation: external players & Prospects never receive guild contract alerts
    if not DS.IsMember() or DS.IsProspect() then return end

    local gold = tonumber(entry.gold) or 0
    local hunterGold = DS.Bounties.GetSplit(gold, DS.player.rankLvl)
    local isVIP = DS.Bounties.IsVIPContract(entry)
    local zName = DS.Data.GetZoneName(entry.mapID, entry.zoneText)

    if isPublisher then
        DS.Print("|cFFF0C759" .. DS.T(
            "¡Contrato sobre " .. entry.target .. " (" .. gold .. "g) publicado y anunciado en pantalla a todo el Sindicato!",
            "Contract on " .. entry.target .. " (" .. gold .. "g) published and announced on screen to the entire Syndicate!"
        ) .. "|r")
        if DS.Overlays and DS.Overlays.ShowBanner then
            DS.Overlays.ShowBanner(
                DS.T("CONTRATO PUBLICADO AL SINDICATO", "CONTRACT BROADCAST TO SYNDICATE"),
                string.format("%s  —  %dg", entry.target, gold),
                DS.T("Todos los miembros conectados acaban de recibir el aviso · ", "All online members just received the alert · ") .. zName,
                DS.COLORS.GOLD_BRIGHT,
                DS.T("Ver Tablón", "View Board"),
                function() DS.FireCallback("OPEN_BOUNTIES_TAB", "BOUNTY") end,
                nil, nil, 8.0
            )
        end
        return
    end

    if DS.db and DS.db.config and DS.db.config.playSounds and _G.PlaySound then
        pcall(_G.PlaySound, 8959, "Master")
    end

    DS.Print("|cFFF0C759" .. DS.T("¡NUEVO CONTRATO DE ORO! ", "NEW GOLD CONTRACT! ") .. "|r"
        .. entry.target .. " · |cFFF0C759" .. gold .. "g|r ("
        .. DS.T("Tu parte: ", "Your cut: ") .. hunterGold .. "g) · " .. zName)

    if DS.Overlays and DS.Overlays.ShowBanner then
        local cat = isVIP
            and DS.T("NUEVO CONTRATO VIP · REAPER+", "NEW VIP CONTRACT · REAPER+")
            or  DS.T("NUEVO CONTRATO DEL SINDICATO", "NEW SYNDICATE CONTRACT")
        local title = string.format("%s  —  %dg  (%s %dg)",
            entry.target, gold, DS.T("Tu parte:", "Your cut:"), hunterGold)
        local sub = string.format("%s: %s  ·  %s: %s",
            DS.T("Zona", "Zone"), zName, DS.T("Cliente", "Client"), entry.client or "—")
        DS.Overlays.ShowBanner(
            cat,
            title,
            sub,
            DS.COLORS.GOLD_BRIGHT,
            DS.T("Ver Contrato", "View Contract"),
            function() DS.FireCallback("OPEN_BOUNTIES_TAB", "BOUNTY") end,
            nil, nil, 10.0
        )
    end
end

function DS.Bounties.PublishContract(data)
    if not DS.IsCommand() then return nil, "NO_PERM" end
    local targetName = DS.NormalizeName(data.target or "")
    local clientName = DS.NormalizeName(data.client or "")
    if targetName == "" or clientName == "" then return nil, "INVALID" end
    if DS.Bounties.IsDefaulter(clientName) then return nil, "DEFAULTER" end

    local entry = {
        id = DS.GenID("BNT"),
        reqId = data.reqId or "",
        kind = "BOUNTY",
        service = data.service or "KILL",
        status = "ACTIVE",
        paymentStatus = "NA",
        target = targetName,
        targetClass = data.targetClass or "",
        targetLevel = tonumber(data.targetLevel) or 60,
        targetRace = data.targetRace or "",
        gold = math.max(0, math.floor(tonumber(data.gold) or 0)),
        client = clientName,
        postedBy = DS.player.name,
        mapID = tonumber(data.mapID) or 0,
        zoneText = DS.SafeStr(data.zoneText, ""),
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
        tostring(entry.layerID), entry.notes, entry.targetRace, entry.reqId, entry.zoneText, tostring(entry.expiresAt),
    })
    -- Notify external client that their contract is now live & being hunted
    if clientName ~= "" and not DS.IsSamePlayer(clientName, DS.player.name) then
        DS.Comm.SendWhisper(clientName, "BNT_APR", {
            entry.id, entry.reqId or "", entry.target, tostring(entry.gold), DS.player.name,
        })
        if DS.Command and DS.Command.SendOfficerListToClient then
            DS.Command.SendOfficerListToClient(clientName)
        end
    end
    DS.FireCallback("BOUNTIES_UPDATED")
    AnnounceNewGoldContract(entry, true)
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

function DS.Bounties.Unclaim(bountyId)
    if not DS.db then return false end
    for i = 1, #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b.id == bountyId and b.hunters then
            for j = #b.hunters, 1, -1 do
                if DS.IsSamePlayer(b.hunters[j].name, DS.player.name) then
                    table.remove(b.hunters, j)
                    DS.Comm.SendGuild("BNT_UCL", { b.id, DS.player.name })
                    DS.FireCallback("BOUNTIES_UPDATED")
                    return true
                end
            end
        end
    end
    return false
end

function DS.Bounties.CancelOrDelete(bountyId)
    if not DS.IsCommand() or not DS.db then return false end
    for i = #DS.db.bounties, 1, -1 do
        local b = DS.db.bounties[i]
        if b.id == bountyId then
            local clientName = DS.NormalizeName(b.client or "")
            local wasActiveBounty = (b.kind == "BOUNTY" and b.status == "ACTIVE")
            table.remove(DS.db.bounties, i)
            DS.Comm.SendGuild("BNT_DEL", { b.id, DS.player.name })
            if wasActiveBounty and clientName ~= "" and not DS.IsSamePlayer(clientName, DS.player.name) then
                DS.Comm.SendWhisper(clientName, "BNT_CXL", { b.id, b.reqId or "", b.target or "", DS.player.name })
            end
            DS.FireCallback("BOUNTIES_UPDATED")
            return true
        end
    end
    return false
end

function DS.Bounties.DeleteClientContract(reqId)
    if not DS.db or not DS.db.clientContracts then return false end
    for i = #DS.db.clientContracts, 1, -1 do
        local c = DS.db.clientContracts[i]
        if c.reqId == reqId or c.bountyId == reqId then
            table.remove(DS.db.clientContracts, i)
            DS.FireCallback("BOUNTIES_UPDATED")
            return true
        end
    end
    return false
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
                    "Plan B difundido al Sindicato buscando aliado en " .. zName .. ".",
                    "Plan B broadcast to the Syndicate searching for an ally in " .. zName .. "."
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

local enemyGuildAlertCD = {} -- [lowerPlayerName] = lastAlertTimestamp (90s anti-spam)
local lastTrophyShotAt = 0

function DS.Bounties.ResetSpottedCooldowns()
    spottedAlertCD = {}
    enemyGuildAlertCD = {}
    lastTrophyShotAt = 0
end

local function ScheduleContractTrophyScreenshot(targetName)
    if not DS.db or not DS.db.config or DS.db.config.autoContractScreenshot == false then return false end
    if DS.Combat and DS.Combat.IsOpenWorld and not DS.Combat.IsOpenWorld() then return false end
    local now = DS.Now()
    if lastTrophyShotAt > 0 and (now - lastTrophyShotAt) < 10 then return false end
    lastTrophyShotAt = now

    local function FireShot()
        if type(_G.Screenshot) == "function" then
            local ok = pcall(_G.Screenshot)
            if ok then
                DS.Print("|cFFF0C759" .. DS.T(
                    "Foto Trofeo guardada automáticamente en Screenshots (Contrato: " .. tostring(targetName or "") .. ").",
                    "Trophy Screenshot auto-saved in Screenshots (Contract: " .. tostring(targetName or "") .. ")."
                ) .. "|r")
            end
        end
    end

    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0.65, FireShot)
    else
        FireShot()
    end
    return true
end

function DS.Bounties.OnTargetSpotted(targetName, classFile, level, raceFile, enemyGuild)
    -- Prospects are completely isolated from Bounties, Vendettas & Guild Wars
    if not DS.IsSlayerOrHigher() then return end
    local b = DS.Bounties.FindActiveTarget(targetName)
    if b then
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
        return
    end

    -- Secondary check: Alliance Guild Declared at War (Guild-Wide KOS)
    local cleanGuild = DS.Trim(DS.SafeStr(enemyGuild, ""))
    if cleanGuild ~= "" and DS.Bounties.FindEnemyGuild then
        local kos = DS.Bounties.FindEnemyGuild(cleanGuild)
        if kos then
            local now = DS.Now()
            local mapID, x, y, zoneText = DS.Data.GetCurrentPlayerLocation()
            local pKey = DS.NormalizeName(targetName):lower()
            kos.lastSeenAt = now
            if zoneText and zoneText ~= "" then kos.lastZone = zoneText end
            if pKey ~= "" and (now - (enemyGuildAlertCD[pKey] or 0)) >= SPOTTED_ALERT_COOLDOWN then
                enemyGuildAlertCD[pKey] = now
                kos.sightings = (kos.sightings or 0) + 1
                DS.FireCallback("ENEMY_GUILD_SPOTTED_ALERT", {
                    kos = kos,
                    target = DS.NormalizeName(targetName),
                    targetClass = classFile or "",
                    targetLevel = level or 60,
                    targetRace = raceFile or "",
                    spotter = DS.player.name,
                    isLocal = true,
                    mapID = mapID or 0,
                    x = x or 0,
                    y = y or 0,
                    zoneText = zoneText or "",
                })
                DS.FireCallback("KOS_GUILDS_UPDATED")
            end
        end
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
    entry.durationSec = math.max(1, (entry.executedAt or DS.Now()) - (entry.createdAt or DS.Now()))
    entry.paymentStatus = (entry.kind == "BOUNTY" and (entry.gold or 0) > 0) and "PENDING" or "NA"

    local killerRank = DS.player.rankLvl
    if not DS.IsSamePlayer(entry.executedBy, DS.player.name) and DS.db and DS.db.members then
        for mName, mRec in pairs(DS.db.members) do
            if DS.IsSamePlayer(mName, entry.executedBy) and mRec.rankLvl ~= nil then
                killerRank = mRec.rankLvl
                break
            end
        end
    end
    local hunterGold, treasuryGold, pct = DS.Bounties.GetSplit(entry.gold or 0, killerRank)
    entry.hunterGold = hunterGold
    entry.treasuryGold = treasuryGold
    entry.hunterPct = pct
    local treasurer = (DS.db.config and DS.db.config.treasurer) or "Indulgencio Diezmos"

    if entry.kind == "BOUNTY" and (treasuryGold or 0) > 0 then
        local isSelfTreasurer = DS.IsSamePlayer(entry.executedBy, treasurer)
            or (DS.IsSamePlayer(entry.executedBy, DS.player.name) and DS.IsGM())
        entry.titheStatus = isSelfTreasurer and "VERIFIED" or "PENDING"
    else
        entry.titheStatus = "NA"
    end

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
        reqId = entry.reqId or "",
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
        durationSec = entry.durationSec,
        paymentStatus = entry.paymentStatus,
        titheStatus = entry.titheStatus,
        ts = entry.executedAt,
    }

    -- Automatically notify guild/Command + external client via addon channel
    DS.Comm.SendGuild("BNT_EXE", {
        entry.id, entry.executedBy, tostring(entry.gold or 0), tostring(treasuryGold),
        entry.client or "", treasurer, tostring(entry.mapID or 0), tostring(entry.x or 0), tostring(entry.y or 0),
        tostring(entry.durationSec or 0), tostring(hunterGold), entry.executedDuo and "1" or "0",
        entry.titheStatus or "NA",
    })
    if entry.kind == "BOUNTY" and entry.client and entry.client ~= "" and not DS.IsSamePlayer(entry.client, DS.player.name) then
        DS.Comm.SendWhisper(entry.client, "CERT_CL", {
            entry.id, entry.target, entry.executedBy, tostring(entry.gold or 0), treasurer,
            tostring(entry.mapID or 0), tostring(entry.durationSec or 0), entry.reqId or "",
        })
    end

    DS.FireCallback("EXECUTION_CERTIFICATE", cert)
    if entry.kind == "BOUNTY" and DS.IsSamePlayer(entry.executedBy, DS.player.name) then
        ScheduleContractTrophyScreenshot(entry.target)
    end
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
    local newEntry = {
        id = id,
        reqId = fields[16] or "",
        kind = kind,
        service = fields[3] or "KILL",
        status = "ACTIVE",
        paymentStatus = "NA",
        target = target,
        targetClass = fields[5] or "",
        targetLevel = tonumber(fields[6]) or 60,
        targetRace = fields[15] or "",
        gold = tonumber(fields[7]) or 0,
        client = fields[8] or sender,
        postedBy = fields[9] or sender,
        mapID = tonumber(fields[10]) or 0,
        zoneText = fields[17] or "",
        x = tonumber(fields[11]) or 0,
        y = tonumber(fields[12]) or 0,
        layerID = tonumber(fields[13]) or 0,
        notes = fields[14] or "",
        createdAt = DS.Now(),
        spottedAt = (kind == "VENDETTA") and DS.Now() or 0,
        expiresAt = tonumber(fields[18]) or (DS.Now() + 48 * 3600),
        hunters = {},
    }
    table.insert(DS.db.bounties, 1, newEntry)
    DS.FireCallback("BOUNTIES_UPDATED")
    if kind == "BOUNTY" then
        AnnounceNewGoldContract(newEntry, false)
    end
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

-- ============================================================================
-- Payment Control (PAID / PENDING / UNPAID) & Client/Guild Contract Analytics
-- ============================================================================

function DS.Bounties.SetPaymentStatus(bountyId, status)
    if not DS.IsCommand() or not DS.db then return false end
    if status ~= "PAID" and status ~= "PENDING" and status ~= "UNPAID" then return false end
    local entry = nil
    for i = 1, #DS.db.bounties do
        if DS.db.bounties[i].id == bountyId then entry = DS.db.bounties[i]; break end
    end
    if not entry or entry.kind ~= "BOUNTY" or (entry.gold or 0) <= 0 then return false end

    local prevStatus = entry.paymentStatus or "PENDING"
    entry.paymentStatus = status
    entry.paidAt = (status == "PAID") and DS.Now() or 0
    entry.paidMarkedBy = DS.player.name

    -- Update client reputation automatically
    local clientName = DS.NormalizeName(entry.client or "")
    if clientName ~= "" then
        local rec = DS.db.clients[clientName] or { status = "NEW", paidCount = 0, totalGold = 0 }
        if status == "PAID" and prevStatus ~= "PAID" then
            rec.paidCount = (rec.paidCount or 0) + 1
            rec.totalGold = (rec.totalGold or 0) + (entry.gold or 0)
            if rec.status ~= "DEFAULTER" then rec.status = "VERIFIED" end
        elseif status == "UNPAID" then
            rec.status = "DEFAULTER"
            rec.flaggedAt = DS.Now()
            rec.flaggedBy = DS.player.name
        end
        DS.db.clients[clientName] = rec
    end

    DS.Comm.SendGuild("BNT_PAY", { entry.id, status, DS.player.name, tostring(entry.paidAt or 0) })
    if clientName ~= "" and not DS.IsSamePlayer(clientName, DS.player.name) then
        DS.Comm.SendWhisper(clientName, "PAY_CL", {
            entry.id, entry.reqId or "", entry.target or "", status, DS.player.name,
        })
        if DS.Command and DS.Command.SendOfficerListToClient then
            DS.Command.SendOfficerListToClient(clientName)
        end
    end

    DS.FireCallback("BOUNTIES_UPDATED")
    DS.FireCallback("COMMAND_UPDATED")
    return true
end

function DS.Bounties.RecordClientContract(data)
    if not DS.db or not data then return nil end
    DS.db.clientContracts = DS.db.clientContracts or {}
    local reqId = data.reqId or DS.GenID("CL")
    for i = 1, #DS.db.clientContracts do
        if DS.db.clientContracts[i].reqId == reqId then
            return DS.db.clientContracts[i]
        end
    end
    local rec = {
        reqId = reqId,
        bountyId = data.bountyId or "",
        target = DS.NormalizeName(data.target or ""),
        gold = math.max(0, math.floor(tonumber(data.gold) or 0)),
        zoneText = DS.SafeStr(data.zoneText, ""),
        mapID = tonumber(data.mapID) or 0,
        notes = DS.SafeStr(data.notes, ""),
        officer = DS.NormalizeName(data.officer or ""),
        status = data.status or "QUEUED", -- QUEUED | RECEIVED | HUNTING | EXECUTED | EXPIRED
        paymentStatus = "NA",              -- NA | PENDING | PAID | UNPAID
        createdAt = data.createdAt or DS.Now(),
        approvedAt = 0,
        executedAt = 0,
        executedBy = "",
        durationSec = 0,
        treasurer = (DS.db.config and DS.db.config.treasurer) or "Indulgencio Diezmos",
        paidAt = 0,
    }
    table.insert(DS.db.clientContracts, 1, rec)
    while #DS.db.clientContracts > 60 do table.remove(DS.db.clientContracts) end
    DS.FireCallback("BOUNTIES_UPDATED")
    return rec
end

local function FindClientContract(bountyId, reqId, targetName)
    if not DS.db or not DS.db.clientContracts then return nil end
    for i = 1, #DS.db.clientContracts do
        local c = DS.db.clientContracts[i]
        if (bountyId and bountyId ~= "" and c.bountyId == bountyId)
            or (reqId and reqId ~= "" and c.reqId == reqId) then
            return c
        end
    end
    if targetName and targetName ~= "" then
        for i = 1, #DS.db.clientContracts do
            local c = DS.db.clientContracts[i]
            if c.status ~= "EXECUTED" and c.status ~= "EXPIRED" and DS.IsSamePlayer(c.target, targetName) then
                return c
            end
        end
    end
    return nil
end

function DS.Bounties.UpdateClientContractOnAck(reqId, officer)
    if not DS.db or not DS.db.clientContracts then return false end
    local c = FindClientContract("", reqId, "")
    if c and c.status == "QUEUED" then
        c.status = "RECEIVED"
        if officer and officer ~= "" then c.officer = DS.NormalizeName(officer) end
        DS.FireCallback("BOUNTIES_UPDATED")
        return true
    end
    return false
end

function DS.Bounties.GetClientContracts()
    if not DS.db then return {} end
    DS.db.clientContracts = DS.db.clientContracts or {}
    local now = DS.Now()
    for i = 1, #DS.db.clientContracts do
        local c = DS.db.clientContracts[i]
        if (c.status == "HUNTING" or c.status == "RECEIVED") and c.createdAt and (now - c.createdAt) > (48 * 3600) then
            c.status = "EXPIRED"
        end
    end
    return DS.db.clientContracts
end

function DS.Bounties.GetClientAnalytics()
    local list = DS.Bounties.GetClientContracts()
    local st = {
        total = #list,
        executed = 0,
        active = 0,
        expired = 0,
        successPct = 0,
        avgDurationSec = 0,
        fastestSec = 0,
        totalGold = 0,
        paidGold = 0,
        pendingGold = 0,
        unpaidGold = 0,
    }
    local durSum, durCnt = 0, 0
    for i = 1, #list do
        local c = list[i]
        local g = tonumber(c.gold) or 0
        if c.status == "EXECUTED" then
            st.executed = st.executed + 1
            st.totalGold = st.totalGold + g
            local pStat = c.paymentStatus or (g > 0 and "PENDING" or "NA")
            if pStat == "PAID" then st.paidGold = st.paidGold + g
            elseif pStat == "UNPAID" then st.unpaidGold = st.unpaidGold + g
            elseif pStat == "PENDING" then st.pendingGold = st.pendingGold + g end
            local dur = tonumber(c.durationSec) or 0
            if dur <= 0 and (c.executedAt or 0) > 0 and (c.createdAt or 0) > 0 then
                dur = math.max(1, c.executedAt - c.createdAt)
            end
            if dur > 0 then
                durSum = durSum + dur
                durCnt = durCnt + 1
                if st.fastestSec == 0 or dur < st.fastestSec then st.fastestSec = dur end
            end
        elseif c.status == "EXPIRED" then
            st.expired = st.expired + 1
        else
            st.active = st.active + 1
        end
    end
    local resolved = st.executed + st.expired
    if resolved > 0 then
        st.successPct = math.floor((st.executed / resolved) * 100 + 0.5)
    elseif st.executed > 0 then
        st.successPct = 100
    end
    if durCnt > 0 then
        st.avgDurationSec = math.floor(durSum / durCnt + 0.5)
    end
    return st
end

function DS.Bounties.GetGuildHistoryAnalytics(filterMode, searchQuery)
    local st = {
        items = {},
        count = 0,
        avgDurationSec = 0,
        fastestSec = 0,
        fastestHunter = "",
        totalGold = 0,
        myGold = 0,
        paidGold = 0,
        pendingGold = 0,
        unpaidGold = 0,
    }
    if not DS.db or not DS.db.bounties then return st end
    local q = DS.Trim(searchQuery or ""):lower()
    local durSum, durCnt = 0, 0

    for i = 1, #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b.status == "EXECUTED" then
            local okMode = (filterMode == "ALL")
                or (filterMode == "MINE" and DS.IsSamePlayer(b.executedBy or "", DS.player.name))
                or (filterMode == "BOUNTY" and b.kind == "BOUNTY")
                or (filterMode == "VENDETTA" and b.kind == "VENDETTA")
            local okQ = (q == "")
                or (b.target or ""):lower():find(q, 1, true)
                or (b.executedBy or ""):lower():find(q, 1, true)
                or (b.client or ""):lower():find(q, 1, true)
                or DS.Data.ZoneMatchesSearch(b.mapID, b.zoneText or "", q)
            if okMode and okQ then
                st.items[#st.items + 1] = b
                st.count = st.count + 1
                local dur = tonumber(b.durationSec) or 0
                if dur <= 0 and (b.executedAt or 0) > 0 and (b.createdAt or 0) > 0 then
                    dur = math.max(1, b.executedAt - b.createdAt)
                end
                if dur > 0 then
                    durSum = durSum + dur
                    durCnt = durCnt + 1
                    if st.fastestSec == 0 or dur < st.fastestSec then
                        st.fastestSec = dur
                        st.fastestHunter = b.executedBy or ""
                    end
                end
                if b.kind == "BOUNTY" and (b.gold or 0) > 0 then
                    local g = b.gold or 0
                    st.totalGold = st.totalGold + g
                    local pStat = b.paymentStatus or "PENDING"
                    if pStat == "PAID" then st.paidGold = st.paidGold + g
                    elseif pStat == "UNPAID" then st.unpaidGold = st.unpaidGold + g
                    else st.pendingGold = st.pendingGold + g end
                    if DS.IsSamePlayer(b.executedBy or "", DS.player.name) then
                        local hG = tonumber(b.hunterGold)
                        if not hG then hG = DS.Bounties.GetSplit(g, DS.player.rankLvl) end
                        st.myGold = st.myGold + hG
                    end
                end
            end
        end
    end

    table.sort(st.items, function(a, b) return (a.executedAt or 0) > (b.executedAt or 0) end)
    if durCnt > 0 then st.avgDurationSec = math.floor(durSum / durCnt + 0.5) end
    return st
end

DS.Comm.Register("BNT_EXE", function(fields, sender)
    if not DS.db or DS.IsSamePlayer(sender, DS.player.name) then return end
    local id, killer, gold = fields[1], fields[2] or sender, tonumber(fields[3]) or 0
    local treasGold = tonumber(fields[4]) or 0
    local durSec = tonumber(fields[10]) or 0
    local huntGold = tonumber(fields[11]) or math.max(0, gold - treasGold)
    local isDuo = (fields[12] == "1")
    local titheStat = DS.SafeStr(fields[13], "")
    local treasurer = (DS.db.config and DS.db.config.treasurer) or "Indulgencio Diezmos"
    for i = 1, #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b.id == id then
            b.status = "EXECUTED"
            b.executedBy = killer
            b.executedAt = DS.Now()
            b.executedDuo = isDuo
            b.durationSec = (durSec > 0) and durSec or math.max(1, b.executedAt - (b.createdAt or b.executedAt))
            b.hunterGold = huntGold
            b.treasuryGold = treasGold
            b.paymentStatus = (b.kind == "BOUNTY" and gold > 0) and "PENDING" or "NA"
            if titheStat ~= "" then
                b.titheStatus = titheStat
            elseif b.kind == "BOUNTY" and treasGold > 0 then
                b.titheStatus = DS.IsSamePlayer(killer, treasurer) and "VERIFIED" or "PENDING"
            else
                b.titheStatus = "NA"
            end
            break
        end
    end
    local rec = DS.EnsureMemberRecord(killer)
    if rec and gold > 0 then
        rec.goldRaised = (rec.goldRaised or 0) + gold
    end
    DS.FireCallback("BOUNTIES_UPDATED")
end)

DS.Comm.Register("BNT_PAY", function(fields, sender)
    if not DS.db or DS.IsSamePlayer(sender, DS.player.name) then return end
    local id, status, by, paidAt = fields[1], fields[2], fields[3] or sender, tonumber(fields[4]) or 0
    for i = 1, #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b.id == id then
            b.paymentStatus = status
            b.paidAt = paidAt
            b.paidMarkedBy = by
            break
        end
    end
    DS.FireCallback("BOUNTIES_UPDATED")
end)

-- External Client receives contract approval (HUNTING), Plan A layer prompt, Certificate, or Payment update
DS.Comm.Register("BNT_APR", function(fields, sender)
    if not DS.db then return end
    local bountyId, reqId, target, gold, officer = fields[1] or "", fields[2] or "", fields[3] or "", tonumber(fields[4]) or 0, fields[5] or sender
    local c = FindClientContract(bountyId, reqId, target)
    if not c then
        c = DS.Bounties.RecordClientContract({
            reqId = (reqId ~= "" and reqId or DS.GenID("CL")),
            bountyId = bountyId,
            target = target,
            gold = gold,
            officer = officer,
            status = "HUNTING",
        })
    end
    if c then
        c.bountyId = bountyId
        c.status = "HUNTING"
        c.approvedAt = DS.Now()
        if officer ~= "" then c.officer = DS.NormalizeName(officer) end
        DS.Print(DS.T(
            "¡Contrato aprobado! El Sindicato ya está cazando a " .. (c.target or target) .. ".",
            "Contract approved! The Syndicate is now hunting " .. (c.target or target) .. "."
        ))
        DS.FireCallback("BOUNTIES_UPDATED")
    end
end)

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
    local bountyId = fields[1] or ""
    local target = fields[2] or ""
    local killer = fields[3] or sender
    local gold = tonumber(fields[4]) or 0
    local treasurer = fields[5] or "Indulgencio Diezmos"
    local mapID = tonumber(fields[6]) or 0
    local durSec = tonumber(fields[7]) or 0
    local reqId = fields[8] or ""
    local now = DS.Now()

    if DS.db then
        local c = FindClientContract(bountyId, reqId, target)
        if not c then
            c = DS.Bounties.RecordClientContract({
                reqId = (reqId ~= "" and reqId or DS.GenID("CL")),
                bountyId = bountyId,
                target = target,
                gold = gold,
                mapID = mapID,
                status = "EXECUTED",
            })
        end
        if c then
            c.bountyId = bountyId
            c.status = "EXECUTED"
            c.executedBy = DS.NormalizeName(killer)
            c.executedAt = now
            c.mapID = (mapID > 0) and mapID or c.mapID
            c.treasurer = treasurer
            c.durationSec = (durSec > 0) and durSec or math.max(1, now - (c.createdAt or now))
            c.paymentStatus = (gold > 0) and "PENDING" or "NA"
            DS.FireCallback("BOUNTIES_UPDATED")
        end
    end

    DS.FireCallback("EXECUTION_CERTIFICATE", {
        id = bountyId,
        kind = "BOUNTY",
        target = target,
        killer = killer,
        gold = gold,
        treasurer = treasurer,
        mapID = mapID,
        durationSec = durSec,
        isClientView = true,
        ts = now,
    })
end)

DS.Comm.Register("PAY_CL", function(fields, sender)
    if not DS.db then return end
    local bountyId, reqId, target, status = fields[1] or "", fields[2] or "", fields[3] or "", fields[4] or "PAID"
    local c = FindClientContract(bountyId, reqId, target)
    if c then
        c.paymentStatus = status
        c.paidAt = (status == "PAID") and DS.Now() or 0
        DS.FireCallback("BOUNTIES_UPDATED")
        if status == "PAID" then
            DS.Print(DS.T(
                "Pago confirmado por el Sindicato para el contrato sobre " .. (c.target or target) .. ".",
                "Payment confirmed by the Syndicate for the contract on " .. (c.target or target) .. "."
            ))
        end
    end
end)

DS.Comm.Register("BNT_UCL", function(fields, sender)
    if not DS.db or DS.IsSamePlayer(sender, DS.player.name) then return end
    local id, hunter = fields[1], fields[2] or sender
    for i = 1, #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b.id == id and b.hunters then
            for j = #b.hunters, 1, -1 do
                if DS.IsSamePlayer(b.hunters[j].name, hunter) then
                    table.remove(b.hunters, j)
                    DS.FireCallback("BOUNTIES_UPDATED")
                    return
                end
            end
        end
    end
end)

DS.Comm.Register("BNT_DEL", function(fields, sender)
    if not DS.db or DS.IsSamePlayer(sender, DS.player.name) then return end
    local id = fields[1]
    for i = #DS.db.bounties, 1, -1 do
        if DS.db.bounties[i].id == id then
            table.remove(DS.db.bounties, i)
            DS.FireCallback("BOUNTIES_UPDATED")
            return
        end
    end
end)

DS.Comm.Register("BNT_CXL", function(fields, sender)
    if not DS.db then return end
    local bountyId, reqId, target = fields[1] or "", fields[2] or "", fields[3] or ""
    local c = FindClientContract(bountyId, reqId, target)
    if c and c.status ~= "EXECUTED" then
        c.status = "CANCELLED"
        DS.FireCallback("BOUNTIES_UPDATED")
        DS.Print(DS.T(
            "El contrato sobre " .. (c.target or target) .. " fue cancelado por el Mando.",
            "The contract on " .. (c.target or target) .. " was cancelled by Command."
        ))
    end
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

-- ============================================================================
-- Offline Guildmate Active Contract Sync & Unseen Contract Login Alert
-- ============================================================================

local unseenAlertDeferredCombat = false
local didBountySyncReq = false

function DS.Bounties.CheckUnseenContractsAlert()
    if not DS.db or not DS.char or not DS.IsMember() or DS.IsProspect() then return false end

    local inCombat = _G.InCombatLockdown and DS.SafeBool(_G.InCombatLockdown(), false) or false
    if inCombat then
        unseenAlertDeferredCombat = true
        return false
    end
    unseenAlertDeferredCombat = false

    -- If a higher-priority banner (e.g. Leader Inbox alert) is currently displayed, wait cleanly
    local activeBanner = _G.DreadSyndicateBroadcastBanner
    if activeBanner and activeBanner.IsShown and activeBanner:IsShown() and _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(9.5, function() DS.Bounties.CheckUnseenContractsAlert() end)
        return false
    end

    CleanupExpired()
    DS.char.seenBountyIds = DS.char.seenBountyIds or {}
    local unseen = {}
    local totalGold = 0
    for i = 1, #(DS.db.bounties or {}) do
        local b = DS.db.bounties[i]
        if b and b.kind == "BOUNTY" and b.status == "ACTIVE" and b.id and not DS.char.seenBountyIds[b.id] then
            unseen[#unseen + 1] = b
            totalGold = totalGold + (tonumber(b.gold) or 0)
        end
    end
    if #unseen == 0 then return false end

    for i = 1, #unseen do
        MarkBountySeen(unseen[i].id)
    end

    if DS.db.config and DS.db.config.playSounds and _G.PlaySound then
        pcall(_G.PlaySound, 8959, "Master")
    end

    if #unseen == 1 then
        local b = unseen[1]
        local gold = tonumber(b.gold) or 0
        local hunterGold = DS.Bounties.GetSplit(gold, DS.player.rankLvl)
        local zName = DS.Data.GetZoneName(b.mapID, b.zoneText)
        local isVIP = DS.Bounties.IsVIPContract(b)
        DS.Print("|cFFF0C759" .. DS.T("Contrato activo disponible: ", "Active contract available: ") .. "|r"
            .. (b.target or "") .. " · |cFFF0C759" .. gold .. "g|r ("
            .. DS.T("Tu parte: ", "Your cut: ") .. hunterGold .. "g) · " .. zName)
        if DS.Overlays and DS.Overlays.ShowBanner then
            DS.Overlays.ShowBanner(
                isVIP and DS.T("CONTRATO VIP ACTIVO · REAPER+", "ACTIVE VIP CONTRACT · REAPER+")
                      or  DS.T("CONTRATO ACTIVO DISPONIBLE", "ACTIVE CONTRACT AVAILABLE"),
                string.format("%s  —  %dg  (%s %dg)", b.target or "", gold, DS.T("Tu parte:", "Your cut:"), hunterGold),
                string.format("%s: %s  ·  %s: %s", DS.T("Zona", "Zone"), zName, DS.T("Cliente", "Client"), b.client or "—"),
                DS.COLORS.GOLD_BRIGHT,
                DS.T("Ver Contrato", "View Contract"),
                function() DS.FireCallback("OPEN_BOUNTIES_TAB", "BOUNTY") end,
                nil, nil, 11.0
            )
        end
    else
        DS.Print("|cFFF0C759" .. DS.T(
            "¡Hay " .. #unseen .. " contratos de oro activos (" .. totalGold .. "g en total) en el Tablón del Sindicato!",
            "There are " .. #unseen .. " active gold contracts (" .. totalGold .. "g total) on the Syndicate Board!"
        ) .. "|r")
        if DS.Overlays and DS.Overlays.ShowBanner then
            DS.Overlays.ShowBanner(
                DS.T(#unseen .. " CONTRATOS DE ORO ACTIVOS", #unseen .. " ACTIVE GOLD CONTRACTS"),
                DS.T("Botín total en juego: " .. totalGold .. "g", "Total bounty pool: " .. totalGold .. "g"),
                DS.T("Publicados mientras estabas desconectado · ¡Reclama tu caza!", "Published while you were offline · Claim your hunt!"),
                DS.COLORS.GOLD_BRIGHT,
                DS.T("Ver Contratos", "View Contracts"),
                function() DS.FireCallback("OPEN_BOUNTIES_TAB", "BOUNTY") end,
                nil, nil, 11.0
            )
        end
    end
    DS.FireCallback("BOUNTIES_UPDATED")
    return true
end

local bntCombatEvt = _G.CreateFrame("Frame")
bntCombatEvt:RegisterEvent("PLAYER_REGEN_ENABLED")
bntCombatEvt:SetScript("OnEvent", function()
    if unseenAlertDeferredCombat then
        DS.Bounties.CheckUnseenContractsAlert()
    end
end)

-- ============================================================================
-- Enemy Alliance Guilds at War (Guild-Wide KOS — Slayer+ Only, Prospects Isolated)
-- ============================================================================

local function CleanGuildTitle(raw)
    local s = DS.Trim(DS.SafeStr(raw, ""))
    s = s:gsub("^<+", ""):gsub(">+$", "")
    s = s:gsub("[~|%c]", "")
    return DS.Trim(s)
end

function DS.Bounties.GetEnemyGuilds()
    if not DS.db then return {} end
    DS.db.kosGuilds = DS.db.kosGuilds or {}
    return DS.db.kosGuilds
end

function DS.Bounties.FindEnemyGuild(guildName)
    if not DS.db or not DS.db.kosGuilds then return nil end
    local clean = CleanGuildTitle(guildName)
    if clean == "" then return nil end
    local low = clean:lower()
    if low == DS.GUILD_NAME:lower() then return nil end
    for i = 1, #DS.db.kosGuilds do
        local g = DS.db.kosGuilds[i]
        if g and g.guild and g.guild:lower() == low then
            return g, i
        end
    end
    return nil
end

function DS.Bounties.AddEnemyGuild(guildName, reason)
    if not DS.IsCommand() or not DS.db then return nil, "NO_PERM" end
    local clean = CleanGuildTitle(guildName)
    if clean == "" then return nil, "EMPTY" end
    if clean:lower() == DS.GUILD_NAME:lower() then return nil, "SELF_GUILD" end

    local cleanReason = DS.Trim(DS.SafeStr(reason, "")):gsub("[~|%c]", ""):sub(1, 100)
    local existing = DS.Bounties.FindEnemyGuild(clean)
    if existing then
        if cleanReason ~= "" then existing.reason = cleanReason end
        existing.updatedAt = DS.Now()
        DS.Comm.SendGuild("KOSG_ADD", { existing.guild, existing.reason or "", DS.player.name, tostring(existing.ts or DS.Now()) })
        DS.FireCallback("KOS_GUILDS_UPDATED")
        return existing
    end

    local entry = {
        guild = clean,
        reason = cleanReason,
        addedBy = DS.player.name,
        ts = DS.Now(),
        sightings = 0,
        kills = 0,
        lastSeenAt = 0,
        lastZone = "",
    }
    DS.db.kosGuilds = DS.db.kosGuilds or {}
    table.insert(DS.db.kosGuilds, 1, entry)

    DS.Comm.SendGuild("KOSG_ADD", { entry.guild, entry.reason, entry.addedBy, tostring(entry.ts) })
    DS.Print("|cFFE03540" .. DS.T(
        "¡Guerra declarada contra la hermandad Alianza <" .. entry.guild .. ">!",
        "Blood War declared against Alliance guild <" .. entry.guild .. ">!"
    ) .. "|r")
    DS.FireCallback("KOS_GUILDS_UPDATED")
    return entry
end

function DS.Bounties.AddEnemyGuildFromTarget(reason)
    if not DS.IsCommand() then return nil, "NO_PERM" end
    if not (_G.UnitExists and DS.SafeBool(_G.UnitExists("target"), false)) then return nil, "NO_TARGET" end
    if not (_G.UnitIsPlayer and DS.SafeBool(_G.UnitIsPlayer("target"), false)) then return nil, "NOT_PLAYER" end
    if not (_G.UnitIsEnemy and DS.SafeBool(_G.UnitIsEnemy("player", "target"), false)) then return nil, "NOT_ENEMY" end
    local gName = ""
    if _G.GetGuildInfo then
        local ok, g = pcall(_G.GetGuildInfo, "target")
        if ok then gName = CleanGuildTitle(g) end
    end
    if gName == "" then return nil, "NO_GUILD" end
    return DS.Bounties.AddEnemyGuild(gName, reason)
end

function DS.Bounties.RemoveEnemyGuild(guildName)
    if not DS.IsCommand() or not DS.db or not DS.db.kosGuilds then return false end
    local _, idx = DS.Bounties.FindEnemyGuild(guildName)
    if not idx then return false end
    local removed = table.remove(DS.db.kosGuilds, idx)
    if removed and removed.guild then
        DS.Comm.SendGuild("KOSG_DEL", { removed.guild, DS.player.name })
        DS.Print(DS.T(
            "Guerra finalizada contra <" .. removed.guild .. ">.",
            "Blood War ended against <" .. removed.guild .. ">."
        ))
    end
    DS.FireCallback("KOS_GUILDS_UPDATED")
    return true
end

function DS.Bounties.RecordEnemyGuildKill(guildName, killerName)
    if not DS.db or not DS.IsSlayerOrHigher() then return false end
    local kos = DS.Bounties.FindEnemyGuild(guildName)
    if not kos then return false end
    kos.kills = (kos.kills or 0) + 1
    kos.lastSeenAt = DS.Now()
    DS.Comm.SendGuild("KOSG_KILL", { kos.guild, killerName or DS.player.name }, 3)
    DS.FireCallback("KOS_GUILDS_UPDATED")
    return true
end

DS.Comm.Register("KOSG_ADD", function(fields, sender)
    if not DS.IsMember() or DS.IsProspect() or not DS.db or DS.IsSamePlayer(sender, DS.player.name) then return end
    local gName = CleanGuildTitle(fields[1])
    if gName == "" or gName:lower() == DS.GUILD_NAME:lower() then return end
    local reason = DS.Trim(DS.SafeStr(fields[2], ""))
    local author = DS.NormalizeName(fields[3] or sender)
    local ts = tonumber(fields[4]) or DS.Now()

    local existing = DS.Bounties.FindEnemyGuild(gName)
    if existing then
        if reason ~= "" then existing.reason = reason end
        DS.FireCallback("KOS_GUILDS_UPDATED")
        return
    end
    DS.db.kosGuilds = DS.db.kosGuilds or {}
    table.insert(DS.db.kosGuilds, 1, {
        guild = gName,
        reason = reason,
        addedBy = author,
        ts = ts,
        sightings = 0,
        kills = 0,
    })
    DS.Print("|cFFE03540" .. DS.T(
        "Mando (" .. author .. ") ha declarado Guerra contra la hermandad Alianza <" .. gName .. ">.",
        "Command (" .. author .. ") declared Blood War against Alliance guild <" .. gName .. ">."
    ) .. "|r")
    DS.FireCallback("KOS_GUILDS_UPDATED")
end)

DS.Comm.Register("KOSG_DEL", function(fields, sender)
    if not DS.IsMember() or not DS.db or not DS.db.kosGuilds or DS.IsSamePlayer(sender, DS.player.name) then return end
    local _, idx = DS.Bounties.FindEnemyGuild(fields[1])
    if idx then
        table.remove(DS.db.kosGuilds, idx)
        DS.FireCallback("KOS_GUILDS_UPDATED")
    end
end)

DS.Comm.Register("KOSG_KILL", function(fields, sender)
    if not DS.IsMember() or DS.IsProspect() or not DS.db or DS.IsSamePlayer(sender, DS.player.name) then return end
    local kos = DS.Bounties.FindEnemyGuild(fields[1])
    if kos then
        kos.kills = (kos.kills or 0) + 1
        kos.lastSeenAt = DS.Now()
        DS.FireCallback("KOS_GUILDS_UPDATED")
    end
end)

DS.Comm.Register("KOSG_SYNC", function(fields, sender)
    if not DS.IsMember() or DS.IsProspect() or not DS.db or DS.IsSamePlayer(sender, DS.player.name) then return end
    local gName = CleanGuildTitle(fields[1])
    if gName == "" or gName:lower() == DS.GUILD_NAME:lower() then return end
    local existing = DS.Bounties.FindEnemyGuild(gName)
    if not existing then
        DS.db.kosGuilds = DS.db.kosGuilds or {}
        table.insert(DS.db.kosGuilds, {
            guild = gName,
            reason = DS.Trim(DS.SafeStr(fields[2], "")),
            addedBy = DS.NormalizeName(fields[3] or sender),
            ts = tonumber(fields[4]) or DS.Now(),
            kills = tonumber(fields[5]) or 0,
            sightings = tonumber(fields[6]) or 0,
        })
        DS.FireCallback("KOS_GUILDS_UPDATED")
    elseif (tonumber(fields[5]) or 0) > (existing.kills or 0) then
        existing.kills = tonumber(fields[5]) or existing.kills
        DS.FireCallback("KOS_GUILDS_UPDATED")
    end
end)

-- ============================================================================
-- 30% Syndicate Treasury Tithe Control & Auto-Verification (GuildBountyForever pattern)
-- ============================================================================

local function RecordTreasuryLedgerEntry(entry, method, verifiedBy)
    if not DS.db or not entry then return end
    DS.db.treasuryLedger = DS.db.treasuryLedger or {}
    for i = 1, #DS.db.treasuryLedger do
        if DS.db.treasuryLedger[i].bountyId == entry.id then
            DS.db.treasuryLedger[i].method = method or DS.db.treasuryLedger[i].method
            DS.db.treasuryLedger[i].verifiedBy = verifiedBy or DS.db.treasuryLedger[i].verifiedBy
            return
        end
    end
    table.insert(DS.db.treasuryLedger, 1, {
        id = DS.GenID("TAX"),
        bountyId = entry.id,
        target = entry.target or "",
        hunter = entry.executedBy or "",
        gold = tonumber(entry.treasuryGold) or 0,
        method = method or "MAIL",
        verifiedBy = verifiedBy or DS.player.name,
        ts = DS.Now(),
    })
    while #DS.db.treasuryLedger > 150 do
        table.remove(DS.db.treasuryLedger)
    end
end

function DS.Bounties.GetPendingTithesForHunter(hunterName)
    if not DS.db or not DS.db.bounties then return {}, 0 end
    local who = DS.NormalizeName(hunterName or DS.player.name)
    local out, totalGold = {}, 0
    for i = 1, #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b and b.kind == "BOUNTY" and b.status == "EXECUTED"
            and (tonumber(b.treasuryGold) or 0) > 0
            and b.titheStatus == "PENDING"
            and DS.IsSamePlayer(b.executedBy or "", who) then
            out[#out + 1] = b
            totalGold = totalGold + (tonumber(b.treasuryGold) or 0)
        end
    end
    return out, totalGold
end

function DS.Bounties.GetTreasurySummary()
    local sum = { verifiedGold = 0, pendingGold = 0, sentGold = 0, verifiedCount = 0, pendingCount = 0 }
    if not DS.db or not DS.db.bounties then return sum end
    for i = 1, #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b and b.kind == "BOUNTY" and b.status == "EXECUTED" and (tonumber(b.treasuryGold) or 0) > 0 then
            local tg = tonumber(b.treasuryGold) or 0
            local st = b.titheStatus or "PENDING"
            if st == "VERIFIED" then
                sum.verifiedGold = sum.verifiedGold + tg
                sum.verifiedCount = sum.verifiedCount + 1
            elseif st == "SENT" then
                sum.sentGold = sum.sentGold + tg
                sum.pendingCount = sum.pendingCount + 1
            elseif st == "PENDING" then
                sum.pendingGold = sum.pendingGold + tg
                sum.pendingCount = sum.pendingCount + 1
            end
        end
    end
    return sum
end

function DS.Bounties.SetTitheStatus(bountyId, status, method, actorName, silentNet)
    if not DS.db or not DS.db.bounties then return false end
    if status ~= "PENDING" and status ~= "SENT" and status ~= "VERIFIED" then return false end
    local entry = nil
    for i = 1, #DS.db.bounties do
        if DS.db.bounties[i].id == bountyId then entry = DS.db.bounties[i]; break end
    end
    if not entry or entry.kind ~= "BOUNTY" then return false end

    local treasurer = (DS.db.config and DS.db.config.treasurer) or "Indulgencio Diezmos"
    local isTreasurerChar = DS.IsSamePlayer(DS.player.name, treasurer)
    local isOwnHunter = DS.IsSamePlayer(entry.executedBy or "", DS.player.name)
    -- Security: only the executing Hunter may mark SENT; only Command or the Official Treasurer character may mark VERIFIED/PENDING
    if not silentNet then
        if status == "SENT" and not (isOwnHunter or DS.IsCommand() or isTreasurerChar) then return false end
        if (status == "VERIFIED" or status == "PENDING") and not (DS.IsCommand() or isTreasurerChar) then return false end
    end

    entry.titheStatus = status
    entry.titheMethod = method or entry.titheMethod or "MAIL"
    entry.titheUpdatedAt = DS.Now()
    entry.titheVerifiedBy = actorName or DS.player.name

    if status == "VERIFIED" then
        RecordTreasuryLedgerEntry(entry, entry.titheMethod, entry.titheVerifiedBy)
    end

    if not silentNet then
        DS.Comm.SendGuild("BNT_TAX", {
            entry.id,
            status,
            entry.titheMethod,
            entry.titheVerifiedBy,
            tostring(entry.treasuryGold or 0),
        })
    end
    DS.FireCallback("BOUNTIES_UPDATED")
    DS.FireCallback("COMMAND_UPDATED")
    return true
end

DS.Comm.Register("BNT_TAX", function(fields, sender)
    if not DS.IsMember() or not DS.db or DS.IsSamePlayer(sender, DS.player.name) then return end
    local id, status, method, actor = fields[1], fields[2], fields[3] or "MAIL", fields[4] or sender
    DS.Bounties.SetTitheStatus(id, status, method, actor, true)
end)

DS.Comm.Register("BNT_SYNC_REQ", function(_, sender)
    if not DS.IsMember() or not DS.db or DS.IsSamePlayer(sender, DS.player.name) then return end
    CleanupExpired()
    local activeList = {}
    for i = 1, #(DS.db.bounties or {}) do
        local b = DS.db.bounties[i]
        if b and b.kind == "BOUNTY" and b.status == "ACTIVE" then
            activeList[#activeList + 1] = b
            if #activeList >= 6 then break end
        end
    end
    local kosList = DS.db.kosGuilds or {}
    if #activeList == 0 and #kosList == 0 then return end

    local function SendActiveSnapshot()
        for i = 1, #activeList do
            local b = activeList[i]
            local hParts = {}
            for j = 1, #(b.hunters or {}) do
                local h = b.hunters[j]
                if h and h.name then
                    hParts[#hParts + 1] = string.format("%s~%d~%d", h.name, tonumber(h.rankLvl) or 5, tonumber(h.claimedAt) or DS.Now())
                end
            end
            DS.Comm.SendWhisper(sender, "BNT_SYNC_RES", {
                b.id or "",
                "BOUNTY",
                b.service or "KILL",
                b.target or "",
                b.targetClass or "",
                tostring(b.targetLevel or 60),
                tostring(b.gold or 0),
                b.client or "",
                b.postedBy or "",
                tostring(b.mapID or 0),
                tostring(b.x or 0),
                tostring(b.y or 0),
                tostring(b.layerID or 0),
                b.notes or "",
                b.targetRace or "",
                b.reqId or "",
                b.zoneText or "",
                tostring(b.expiresAt or (DS.Now() + 48 * 3600)),
                table.concat(hParts, ";"),
                tostring(b.createdAt or DS.Now()),
            })
        end
        for i = 1, math.min(8, #kosList) do
            local g = kosList[i]
            if g and g.guild then
                DS.Comm.SendWhisper(sender, "KOSG_SYNC", {
                    g.guild,
                    g.reason or "",
                    g.addedBy or "",
                    tostring(g.ts or 0),
                    tostring(g.kills or 0),
                    tostring(g.sightings or 0),
                })
            end
        end
    end

    -- Command officers reply fastest; regular members stagger slightly to avoid duplicate whisper bursts
    if not DS.IsCommand() and _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0.9, SendActiveSnapshot)
    else
        SendActiveSnapshot()
    end
end)

DS.Comm.Register("BNT_SYNC_RES", function(fields, sender)
    if not DS.IsMember() or not DS.db or DS.IsSamePlayer(sender, DS.player.name) then return end
    local id = fields[1] or ""
    if id == "" then return end
    DS.db.bounties = DS.db.bounties or {}
    for i = 1, #DS.db.bounties do
        if DS.db.bounties[i].id == id then return end
    end

    local hunters = {}
    local hBlob = DS.SafeStr(fields[19], "")
    for tok in hBlob:gmatch("[^;]+") do
        local hName, rStr, cStr = tok:match("^([^~]+)~(%d+)~(%d+)$")
        if hName and hName ~= "" then
            hunters[#hunters + 1] = {
                name = DS.NormalizeName(hName),
                rankLvl = tonumber(rStr) or 5,
                claimedAt = tonumber(cStr) or DS.Now(),
            }
        end
    end

    table.insert(DS.db.bounties, 1, {
        id = id,
        reqId = fields[16] or "",
        kind = "BOUNTY",
        service = fields[3] or "KILL",
        status = "ACTIVE",
        paymentStatus = "NA",
        target = DS.NormalizeName(fields[4] or ""),
        targetClass = fields[5] or "",
        targetLevel = tonumber(fields[6]) or 60,
        targetRace = fields[15] or "",
        gold = tonumber(fields[7]) or 0,
        client = fields[8] or "",
        postedBy = fields[9] or sender,
        mapID = tonumber(fields[10]) or 0,
        zoneText = fields[17] or "",
        x = tonumber(fields[11]) or 0,
        y = tonumber(fields[12]) or 0,
        layerID = tonumber(fields[13]) or 0,
        notes = fields[14] or "",
        createdAt = tonumber(fields[20]) or DS.Now(),
        spottedAt = 0,
        expiresAt = tonumber(fields[18]) or (DS.Now() + 48 * 3600),
        hunters = hunters,
    })
    DS.FireCallback("BOUNTIES_UPDATED")
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0.5, function() DS.Bounties.CheckUnseenContractsAlert() end)
    else
        DS.Bounties.CheckUnseenContractsAlert()
    end
end)

local function ScheduleMemberBountyLoginSync()
    if not DS.IsMember() or DS.IsProspect() or didBountySyncReq then return end
    didBountySyncReq = true
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(3.8, function()
            if DS.IsMember() and not DS.IsProspect() then
                DS.Comm.SendGuild("BNT_SYNC_REQ", { DS.VERSION }, 20)
            end
        end)
        _G.C_Timer.After(5.2, function()
            DS.Bounties.CheckUnseenContractsAlert()
        end)
    else
        DS.Bounties.CheckUnseenContractsAlert()
    end
end

DS.RegisterCallback("DB_READY", function()
    DS.Bounties.DeduplicateVendettas()
end)

DS.RegisterCallback("CORE_LOGIN", ScheduleMemberBountyLoginSync)
DS.RegisterCallback("ROSTER_UPDATED", ScheduleMemberBountyLoginSync)
DS.RegisterCallback("PLAYER_INFO_UPDATED", ScheduleMemberBountyLoginSync)

