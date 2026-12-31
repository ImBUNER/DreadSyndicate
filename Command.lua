-- DreadSyndicate: Command & Discipline, Public Portal Inbox, Officer Visual Broadcasts & Private GM Vault
-- Zero /w chat noise: all GM feedback & portal submissions travel over silent AddonMessage channels.

local _, DS = ...
DS.Command = {}

local MAX_BUG_REPORTS_24H = 3

-- ============================================================================
-- Treasurer Management (Default: Indulgencio Diezmos)
-- ============================================================================

function DS.Command.SetTreasurer(name)
    if not DS.IsGM() then return false end
    name = DS.NormalizeName(name)
    if name == "" then return false end
    DS.db.config.treasurer = name
    DS.Comm.SendGuild("CFG_TR", { name })
    DS.FireCallback("COMMAND_UPDATED")
    return true
end

-- ============================================================================
-- Officer Visual Broadcasts (Dread Lord, Dread Consul, Dread Commander)
-- ============================================================================

function DS.Command.SendBroadcast(category, title, body)
    if not DS.IsCommand() then return nil, "NO_PERM" end
    title = DS.Trim(DS.SafeStr(title, ""))
    body = DS.Trim(DS.SafeStr(body, ""))
    if title == "" or body == "" then return nil, "EMPTY" end

    local bc = {
        id = DS.GenID("BC"),
        category = category or "DECREE", -- DECREE, CALL_TO_ARMS, DISCIPLINE
        title = title,
        body = body,
        author = DS.player.name,
        authorRank = DS.player.rankLvl,
        ts = DS.Now(),
    }
    table.insert(DS.db.broadcasts, 1, bc)
    while #DS.db.broadcasts > 40 do table.remove(DS.db.broadcasts) end

    DS.Comm.SendGuild("BCAST", {
        bc.id, bc.category, bc.title, bc.body, bc.author, tostring(bc.authorRank),
    })
    DS.FireCallback("OFFICER_BROADCAST", bc)
    DS.FireCallback("COMMAND_UPDATED")
    return bc
end

function DS.Command.DeleteBroadcast(id)
    if not DS.IsCommand() then return false end
    for i = #DS.db.broadcasts, 1, -1 do
        if DS.db.broadcasts[i].id == id then
            table.remove(DS.db.broadcasts, i)
            DS.FireCallback("COMMAND_UPDATED")
            return true
        end
    end
    return false
end

-- ============================================================================
-- Public Portal Submissions (Verified WoW Sender, Zero Anonymous Requests)
-- ============================================================================

local function FindOnlineOfficerTarget()
    if DS.db and DS.db.members then
        for name, rec in pairs(DS.db.members) do
            if rec.online and rec.rankLvl and rec.rankLvl <= 2 then
                return name
            end
        end
    end
    return DS.GetGMName and DS.GetGMName() or "Discarded Namtar"
end

function DS.Command.GetDefaultOfficerTarget()
    return FindOnlineOfficerTarget()
end

function DS.Command.SubmitPublicHire(service, target, zoneText, gold, notes, officerTarget)
    target = DS.NormalizeName(target)
    if target == "" then return false, "EMPTY_TARGET" end
    if DS.Bounties and DS.Bounties.IsDefaulter(DS.player.name) then
        return false, "BLACKLISTED"
    end
    local dest = DS.NormalizeName(officerTarget or "")
    if dest == "" then dest = FindOnlineOfficerTarget() end

    local reqId = DS.GenID("APP")
    local mapID = DS.Data.ZONE_BY_NAME[DS.Trim(zoneText or ""):lower()] or 0
    local payload = {
        "HIRE",
        service or "KILL",
        target,
        tostring(mapID),
        DS.SafeStr(zoneText, ""),
        tostring(math.max(0, math.floor(tonumber(gold) or 0))),
        DS.SafeStr(notes, ""),
        DS.player.class,
        tostring(DS.player.level),
        tostring(DS.player.layerID or 0),
        reqId,
    }

    if DS.IsMember() then
        -- Guild member submitting on behalf of client or self-test: deliver locally + guild officers
        DS.Command._ReceivePortalSubmission(payload, DS.player.name, "GUILD")
        DS.Comm.SendGuild("PORTAL", payload, 3)
        DS.FireCallback("PORTAL_DELIVERED", { reqId = reqId, officer = DS.player.name })
    else
        local sent = DS.Comm.SendWhisper(dest, "PORTAL", payload, 3)
        if not sent then return false, "COOLDOWN" end
    end
    return true, dest, reqId
end

function DS.Command.SubmitPublicApplication(branch, notes, officerTarget)
    if DS.Bounties and DS.Bounties.IsDefaulter(DS.player.name) then
        return false, "BLACKLISTED"
    end
    local dest = DS.NormalizeName(officerTarget or "")
    if dest == "" then dest = FindOnlineOfficerTarget() end

    local reqId = DS.GenID("APP")
    local payload = {
        "APPLY",
        branch or "COMBAT",
        "",
        "0",
        "",
        "0",
        DS.SafeStr(notes, ""),
        DS.player.class,
        tostring(DS.player.level),
        tostring(DS.player.layerID or 0),
        reqId,
    }
    if DS.IsMember() then
        DS.Command._ReceivePortalSubmission(payload, DS.player.name, "GUILD")
        DS.Comm.SendGuild("PORTAL", payload, 3)
        DS.FireCallback("PORTAL_DELIVERED", { reqId = reqId, officer = DS.player.name })
    else
        local sent = DS.Comm.SendWhisper(dest, "PORTAL", payload, 3)
        if not sent then return false, "COOLDOWN" end
    end
    return true, dest, reqId
end

function DS.Command._ReceivePortalSubmission(fields, sender, channel)
    if not DS.db then return false end
    sender = DS.NormalizeName(sender)
    if sender == "" then return false end
    if DS.Bounties and DS.Bounties.IsDefaulter(sender) then
        DS.Debug("Rejected portal submission from blacklisted defaulter: " .. sender)
        return false
    end

    local reqId = (fields[11] and fields[11] ~= "") and fields[11] or DS.GenID("APP")
    DS.db.applications = DS.db.applications or {}
    for i = 1, #DS.db.applications do
        if DS.db.applications[i].id == reqId then
            return true -- Already recorded (deduped)
        end
    end

    local app = {
        id = reqId,
        kind = fields[1] or "APPLY", -- HIRE or APPLY
        service = fields[2] or "COMBAT",
        target = fields[3] or "",
        mapID = tonumber(fields[4]) or 0,
        zoneText = fields[5] or "",
        gold = tonumber(fields[6]) or 0,
        notes = fields[7] or "",
        sender = sender, -- Server-verified WoW sender (cannot be anonymous)
        senderClass = fields[8] or "",
        senderLevel = tonumber(fields[9]) or 60,
        layerID = tonumber(fields[10]) or 0,
        archived = false,
        ts = DS.Now(),
    }
    table.insert(DS.db.applications, 1, app)
    DS.FireCallback("COMMAND_UPDATED")
    if DS.IsCommand() then
        if DS.db.config and DS.db.config.playSounds and _G.PlaySound then
            pcall(_G.PlaySound, 8959, "Master")
        end
        DS.Print(DS.T(
            "Nueva solicitud verificada de " .. sender .. " en Mando & Disciplina.",
            "New verified submission from " .. sender .. " in Command & Discipline."
        ))
    end
    return true, reqId
end

function DS.Command.ToggleArchiveApp(id)
    if not DS.IsCommand() then return false end
    for i = 1, #DS.db.applications do
        if DS.db.applications[i].id == id then
            DS.db.applications[i].archived = not DS.db.applications[i].archived
            DS.FireCallback("COMMAND_UPDATED")
            return true
        end
    end
    return false
end

function DS.Command.DeleteApp(id)
    if not DS.IsCommand() then return false end
    for i = #DS.db.applications, 1, -1 do
        if DS.db.applications[i].id == id then
            table.remove(DS.db.applications, i)
            DS.FireCallback("COMMAND_UPDATED")
            return true
        end
    end
    return false
end

function DS.Command.ApproveHireToBoard(id)
    if not DS.IsCommand() then return false end
    for i = 1, #DS.db.applications do
        local app = DS.db.applications[i]
        if app.id == id and app.kind == "HIRE" then
            local b = DS.Bounties.PublishContract({
                target = app.target,
                client = app.sender,
                service = app.service,
                gold = app.gold,
                mapID = app.mapID,
                layerID = app.layerID,
                notes = app.notes,
            })
            if b then
                app.archived = true
                DS.FireCallback("COMMAND_UPDATED")
                return true
            end
        end
    end
    return false
end

-- ============================================================================
-- Private GM Vault (Discarded / Dread Lord ONLY — Zero /w Chat Noise)
-- ============================================================================

function DS.Command.SubmitFeedback(category, text)
    text = DS.Trim(DS.SafeStr(text, ""))
    if text == "" then return false, "EMPTY" end

    local now = DS.Now()
    local recent = DS.char.bugReports or {}
    local count24 = 0
    for i = #recent, 1, -1 do
        if (now - recent[i]) <= 86400 then
            count24 = count24 + 1
        else
            table.remove(recent, i)
        end
    end
    if count24 >= MAX_BUG_REPORTS_24H and not DS.IsGM() then
        return false, "RATE_LIMIT"
    end
    table.insert(recent, now)
    DS.char.bugReports = recent

    local mapID, _, _, zoneText = DS.Data.GetCurrentPlayerLocation()
    local diag = string.format("v%s | %s | %s (%d) | %s",
        DS.VERSION, DS.GetLang(), DS.player.rankName, DS.player.level, DS.Data.GetZoneName(mapID, zoneText))

    local item = {
        id = DS.GenID("GM"),
        category = category or "BUG", -- BUG or IDEA
        sender = DS.player.name,
        senderRank = DS.player.rankLvl,
        text = text,
        diag = diag,
        status = "NEW", -- NEW, READ, RESOLVED
        archived = false,
        gmNote = "",
        ts = now,
    }

    if DS.IsGM() then
        table.insert(DS.db.gmInbox, 1, item)
        DS.FireCallback("COMMAND_UPDATED")
    else
        -- Silent addon WHISPER directly to Dread Lord (zero /w chat message)
        DS.Comm.SendWhisper(DS.GetGMName(), "GM_FB", {
            item.id, item.category, item.sender, tostring(item.senderRank), item.text, item.diag,
        })
    end
    return true
end

function DS.Command.UpdateGMItem(id, action, note)
    if not DS.IsGM() then return false end
    for i = #DS.db.gmInbox, 1, -1 do
        local it = DS.db.gmInbox[i]
        if it.id == id then
            if action == "READ" then it.status = "READ"
            elseif action == "RESOLVE" then it.status = "RESOLVED"
            elseif action == "ARCHIVE" then it.archived = true
            elseif action == "RESTORE" then it.archived = false
            elseif action == "NOTE" then it.gmNote = DS.SafeStr(note, "")
            elseif action == "DELETE" then table.remove(DS.db.gmInbox, i)
            end
            DS.FireCallback("COMMAND_UPDATED")
            return true
        end
    end
    return false
end

function DS.Command.ArchiveAllResolvedGM()
    if not DS.IsGM() then return 0 end
    local n = 0
    for i = 1, #DS.db.gmInbox do
        local it = DS.db.gmInbox[i]
        if it.status == "RESOLVED" and not it.archived then
            it.archived = true
            n = n + 1
        end
    end
    DS.FireCallback("COMMAND_UPDATED")
    return n
end

-- ============================================================================
-- Network Handlers
-- ============================================================================

DS.Comm.Register("BCAST", function(fields, sender)
    if not DS.db or sender == DS.player.name then return end
    local bc = {
        id = fields[1] or DS.GenID("RBC"),
        category = fields[2] or "DECREE",
        title = fields[3] or "Decree",
        body = fields[4] or "",
        author = fields[5] or sender,
        authorRank = tonumber(fields[6]) or 0,
        ts = DS.Now(),
    }
    table.insert(DS.db.broadcasts, 1, bc)
    table.insert(DS.db.pendingAlerts, { id = bc.id, kind = "BROADCAST", broadcast = bc, ts = bc.ts })
    DS.FireCallback("OFFICER_BROADCAST", bc)
    DS.FireCallback("COMMAND_UPDATED")
end)

DS.Comm.Register("PORTAL", function(fields, sender, channel)
    if not DS.IsCommand() then return end
    local ok, reqId = DS.Command._ReceivePortalSubmission(fields, sender, channel)
    if ok and channel == "WHISPER" then
        -- Send instant delivery ACK back to the external client
        DS.Comm.SendWhisper(sender, "PORTAL_ACK", { reqId or "", DS.player.name })
        -- Relay to other online Command officers via guild channel
        local relay = {}
        for i = 1, 11 do relay[i] = fields[i] or "" end
        relay[12] = DS.NormalizeName(sender)
        DS.Comm.SendGuild("PORTAL_SYNC", relay)
    end
end)

DS.Comm.Register("PORTAL_SYNC", function(fields, sender)
    if not DS.IsCommand() or DS.IsSamePlayer(sender, DS.player.name) then return end
    local origSender = (fields[12] and fields[12] ~= "") and fields[12] or sender
    DS.Command._ReceivePortalSubmission(fields, origSender, "GUILD")
end)

DS.Comm.Register("PORTAL_ACK", function(fields, sender)
    local reqId = fields[1] or ""
    local officer = (fields[2] and fields[2] ~= "") and DS.NormalizeName(fields[2]) or DS.NormalizeName(sender)
    DS.FireCallback("PORTAL_DELIVERED", { reqId = reqId, officer = officer })
end)

DS.Comm.Register("GM_FB", function(fields, sender)
    if not DS.IsGM() or not DS.db then return end
    table.insert(DS.db.gmInbox, 1, {
        id = fields[1] or DS.GenID("RGM"),
        category = fields[2] or "BUG",
        sender = DS.NormalizeName(fields[3] or sender),
        senderRank = tonumber(fields[4]) or 5,
        text = fields[5] or "",
        diag = fields[6] or "",
        status = "NEW",
        archived = false,
        gmNote = "",
        ts = DS.Now(),
    })
    DS.FireCallback("COMMAND_UPDATED")
    DS.Print(DS.T(
        "Nuevo mensaje en tu Buzón GM privado de " .. sender .. ".",
        "New message in your private GM Vault from " .. sender .. "."
    ))
end)

DS.Comm.Register("CFG_TR", function(fields)
    if DS.db and fields[1] and fields[1] ~= "" then
        DS.db.config.treasurer = DS.NormalizeName(fields[1])
        DS.FireCallback("COMMAND_UPDATED")
    end
end)
