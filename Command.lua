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
-- Public Portal Submissions (Auto Multi-Officer Routing: Lord, Consul, Commander)
-- ============================================================================

local silentRetryUntil = {} -- [lowerDest] = expiryTimestamp
local sysFilterInstalled = false

local function InstallOfflineWhisperFilter()
    if sysFilterInstalled then return end
    local addFilter = (_G.ChatFrameUtil and _G.ChatFrameUtil.AddMessageEventFilter) or _G.ChatFrame_AddMessageEventFilter
    if not addFilter then return end
    sysFilterInstalled = true
    pcall(addFilter, "CHAT_MSG_SYSTEM", function(_, _, msg)
        if not msg or DS.IsSecret(msg) then return false end
        local now = DS.Now()
        local lowerMsg = tostring(msg):lower()
        for destLower, untilTs in pairs(silentRetryUntil) do
            if now <= untilTs and lowerMsg:find(destLower, 1, true) then
                return true -- Suppress offline whisper error during silent multi-officer fanout / outbox retry
            elseif now > untilTs then
                silentRetryUntil[destLower] = nil
            end
        end
        return false
    end)
end

function DS.Command.SyncKnownOfficersFromRoster()
    if not DS.db or not DS.IsMember() or not DS.db.members then return end
    local gmName = (DS.GetGMName and DS.GetGMName()) or "Discarded Namtar"
    local officers = {}
    local seen = {}

    local function AddOfficer(name)
        name = DS.NormalizeName(name or "")
        if name == "" then return end
        local key = name:lower()
        if not seen[key] then
            seen[key] = true
            officers[#officers + 1] = name
        end
    end

    -- Collect all Command ranks (0=Dread Lord, 1=Dread Consul, 2=Dread Commander), ordered by rank
    local ranked = {}
    for name, rec in pairs(DS.db.members) do
        if rec and rec.rankLvl ~= nil and rec.rankLvl <= 2 then
            ranked[#ranked + 1] = { name = DS.NormalizeName(rec.name or name), rankLvl = rec.rankLvl }
        end
    end
    table.sort(ranked, function(a, b)
        if a.rankLvl ~= b.rankLvl then return a.rankLvl < b.rankLvl end
        return a.name < b.name
    end)
    for i = 1, #ranked do
        AddOfficer(ranked[i].name)
    end
    AddOfficer(gmName)
    DS.db.knownOfficers = officers
end

function DS.Command.GetKnownOfficers(explicitOfficer)
    local gmName = (DS.GetGMName and DS.GetGMName()) or "Discarded Namtar"
    local list = {}
    local seen = {}
    local function Push(name)
        name = DS.NormalizeName(name or "")
        if name == "" then return end
        local key = name:lower()
        if not seen[key] then
            seen[key] = true
            list[#list + 1] = name
        end
    end

    if explicitOfficer and explicitOfficer ~= "" then
        Push(explicitOfficer)
    end
    if DS.db and DS.db.knownOfficers then
        for i = 1, #DS.db.knownOfficers do
            Push(DS.db.knownOfficers[i])
        end
    end
    if DS.db and DS.db.members then
        for name, rec in pairs(DS.db.members) do
            if rec and rec.rankLvl ~= nil and rec.rankLvl <= 2 then
                Push(rec.name or name)
            end
        end
    end
    Push(gmName)
    return list
end

function DS.Command.SendOfficerListToClient(clientName)
    if not DS.IsCommand() then return end
    clientName = DS.NormalizeName(clientName or "")
    if clientName == "" or DS.IsSamePlayer(clientName, DS.player.name) then return end
    DS.Command.SyncKnownOfficersFromRoster()
    local officers = DS.Command.GetKnownOfficers()
    local fields = {}
    for i = 1, math.min(#officers, 12) do
        fields[#fields + 1] = officers[i]
    end
    if #fields > 0 then
        DS.Comm.SendWhisper(clientName, "CMD_LIST", fields, 5)
    end
end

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

local function SendPortalFanout(targets, payload)
    InstallOfflineWhisperFilter()
    local now = DS.Now()
    for i = 1, #targets do
        local dest = targets[i]
        if dest and dest ~= "" then
            silentRetryUntil[dest:lower()] = now + 2
            DS.Comm.SendWhisper(dest, "PORTAL", payload, 1)
        end
    end
end

local function EnqueueOutbox(reqId, dest, payload, sender)
    if not DS.db then return end
    DS.db.outbox = DS.db.outbox or {}
    local now = DS.Now()
    -- Purge expired entries (>14 days)
    for i = #DS.db.outbox, 1, -1 do
        if (now - (DS.db.outbox[i].createdAt or 0)) > (14 * 86400) then
            table.remove(DS.db.outbox, i)
        end
    end
    for i = 1, #DS.db.outbox do
        if DS.db.outbox[i].id == reqId then return end
    end
    table.insert(DS.db.outbox, 1, {
        id = reqId,
        dest = dest,
        kind = payload[1] or "APPLY",
        payload = payload,
        sender = DS.NormalizeName(sender or DS.player.name),
        createdAt = now,
        lastTry = now,
        mailFilled = false,
    })
    while #DS.db.outbox > 15 do table.remove(DS.db.outbox) end
    DS.FireCallback("OUTBOX_UPDATED")
end

function DS.Command.RemoveFromOutbox(reqId)
    if not DS.db or not DS.db.outbox or not reqId or reqId == "" then return false end
    local removed = false
    for i = #DS.db.outbox, 1, -1 do
        if DS.db.outbox[i].id == reqId then
            table.remove(DS.db.outbox, i)
            removed = true
        end
    end
    if removed then DS.FireCallback("OUTBOX_UPDATED") end
    return removed
end

function DS.Command.GetOutbox()
    if not DS.db or not DS.db.outbox then return {} end
    return DS.db.outbox
end

local function GetSafePlayerRace()
    if DS.player and DS.player.race and DS.player.race ~= "" then
        return DS.player.race
    end
    if _G.UnitRace then
        local locRace, raceFile = _G.UnitRace("player")
        local r = DS.SafeStr(raceFile, "")
        if r == "" then r = DS.SafeStr(locRace, "") end
        if r ~= "" then
            if DS.player then DS.player.race = r end
            return r
        end
    end
    return ""
end

function DS.Command.SubmitPublicHire(service, target, zoneText, gold, notes, officerTarget)
    target = DS.NormalizeName(target)
    if target == "" then return false, "EMPTY_TARGET" end
    if DS.Bounties and DS.Bounties.IsDefaulter(DS.player.name) then
        return false, "BLACKLISTED"
    end
    local explicit = DS.NormalizeName(officerTarget or "")
    local targets = DS.Command.GetKnownOfficers(explicit)
    local primaryDest = (explicit ~= "") and explicit or ((DS.GetGMName and DS.GetGMName()) or targets[1] or "Discarded Namtar")

    local reqId = DS.GenID("APP")
    local mapID = DS.Data.ZONE_BY_NAME[DS.Trim(zoneText or ""):lower()] or 0
    local playerRace = GetSafePlayerRace()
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
        "",
        playerRace,
    }

    if DS.IsMember() then
        -- Guild member submitting on behalf of client or self-test: deliver locally + guild officers
        DS.Command._ReceivePortalSubmission(payload, DS.player.name, "GUILD")
        DS.Comm.SendGuild("PORTAL", payload, 3)
        DS.FireCallback("PORTAL_DELIVERED", { reqId = reqId, officer = DS.player.name })
    else
        -- Always save to persistent Outbox + Client Contract History, then fanout to all Command officers
        EnqueueOutbox(reqId, primaryDest, payload, DS.player.name)
        if DS.Bounties and DS.Bounties.RecordClientContract then
            DS.Bounties.RecordClientContract({
                reqId = reqId,
                target = target,
                gold = math.max(0, math.floor(tonumber(gold) or 0)),
                zoneText = DS.SafeStr(zoneText, ""),
                mapID = mapID,
                notes = DS.SafeStr(notes, ""),
                officer = primaryDest,
                status = "QUEUED",
            })
        end
        SendPortalFanout(targets, payload)
    end
    return true, primaryDest, reqId, #targets
end

function DS.Command.SubmitPublicApplication(branch, notes, officerTarget)
    if DS.Bounties and DS.Bounties.IsDefaulter(DS.player.name) then
        return false, "BLACKLISTED"
    end
    local explicit = DS.NormalizeName(officerTarget or "")
    local targets = DS.Command.GetKnownOfficers(explicit)
    local primaryDest = (explicit ~= "") and explicit or ((DS.GetGMName and DS.GetGMName()) or targets[1] or "Discarded Namtar")

    local reqId = DS.GenID("APP")
    local playerRace = GetSafePlayerRace()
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
        "",
        playerRace,
    }
    if DS.IsMember() then
        DS.Command._ReceivePortalSubmission(payload, DS.player.name, "GUILD")
        DS.Comm.SendGuild("PORTAL", payload, 3)
        DS.FireCallback("PORTAL_DELIVERED", { reqId = reqId, officer = DS.player.name })
    else
        EnqueueOutbox(reqId, primaryDest, payload, DS.player.name)
        SendPortalFanout(targets, payload)
    end
    return true, primaryDest, reqId, #targets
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
        senderRace = fields[13] or "",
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
                reqId = app.id,
                target = app.target,
                client = app.sender,
                service = app.service,
                gold = app.gold,
                mapID = app.mapID,
                zoneText = app.zoneText,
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

function DS.Command.InviteApplicant(id)
    if not DS.IsCommand() or not DS.db then return false end
    for i = 1, #DS.db.applications do
        local app = DS.db.applications[i]
        if app.id == id and app.kind == "APPLY" and app.sender and app.sender ~= "" then
            local target = DS.NormalizeName(app.sender)
            if _G.C_GuildInfo and _G.C_GuildInfo.Invite then
                pcall(_G.C_GuildInfo.Invite, target)
            elseif _G.GuildInvite then
                pcall(_G.GuildInvite, target)
            end
            app.invitedAt = DS.Now()
            DS.Print(DS.T(
                "Invitación de hermandad enviada a " .. target .. ".",
                "Guild invitation sent to " .. target .. "."
            ))
            DS.FireCallback("COMMAND_UPDATED")
            return true, target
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
        -- Send instant delivery ACK + up-to-date Command officer roster back to the external client
        DS.Comm.SendWhisper(sender, "PORTAL_ACK", { reqId or "", DS.player.name })
        DS.Command.SendOfficerListToClient(sender)
        -- Relay to other online Command officers via guild channel
        local relay = {}
        for i = 1, 11 do relay[i] = fields[i] or "" end
        relay[12] = DS.NormalizeName(sender)
        relay[13] = fields[13] or ""
        DS.Comm.SendGuild("PORTAL_SYNC", relay)
    end
end)

DS.Comm.Register("CMD_LIST", function(fields)
    if not DS.db or not fields or #fields == 0 then return end
    local updated = {}
    local seen = {}
    for i = 1, #fields do
        local name = DS.NormalizeName(fields[i] or "")
        if name ~= "" then
            local k = name:lower()
            if not seen[k] then
                seen[k] = true
                updated[#updated + 1] = name
            end
        end
    end
    if #updated > 0 then
        DS.db.knownOfficers = updated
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
    if reqId ~= "" then
        DS.Command.RemoveFromOutbox(reqId)
        if DS.Bounties and DS.Bounties.UpdateClientContractOnAck then
            DS.Bounties.UpdateClientContractOnAck(reqId, officer)
        end
    end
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

-- ============================================================================
-- 3-Layer Offline Delivery Engine (Account Sync + Silent Retry + WoW Mailbox Bridge)
-- ============================================================================

local function SanitizeMailField(s, maxLen)
    s = DS.SafeStr(s, "")
    -- Blizzard's mail server rejects unescaped '|' (pipe) with "Internal mail database error"
    s = s:gsub("[\r\n|]", " ")
    s = DS.Trim(s)
    if maxLen and #s > maxLen then
        s = s:sub(1, maxLen)
    end
    return s
end

local function FormatBranchForMail(branch, isES)
    local b = DS.Trim(DS.SafeStr(branch, "COMBAT")):upper()
    if b == "HEALER" or b == "SANADOR" then
        return isES and "Sanador" or "Healer"
    elseif b == "COMBAT" or b == "COMBATE" then
        return isES and "Combate" or "Combat"
    end
    return DS.Trim(DS.SafeStr(branch, isES and "Combate" or "Combat"))
end

local function ParseBranchFromMail(label)
    local low = DS.Trim(DS.SafeStr(label, "")):lower()
    if low == "sanador" or low == "healer" then return "HEALER" end
    if low == "combate" or low == "combat" then return "COMBAT" end
    if low == "" then return "COMBAT" end
    return low:upper()
end

function DS.Command.BuildMailContent(item)
    if not item or not item.payload then return nil end
    local p = item.payload
    local isES = (DS.GetLang() == "ES")
    local kind = SanitizeMailField(p[1] or "APPLY", 12):upper()
    local service = SanitizeMailField(p[2] or (kind == "HIRE" and "KILL" or "COMBAT"), 20)
    local target = SanitizeMailField(p[3] or "", 40)
    local zone = SanitizeMailField(p[5] or "", 40)
    local gold = SanitizeMailField(p[6] or "0", 10)
    local notes = SanitizeMailField(p[7] or "", 180)
    local clsToken = SanitizeMailField(p[8] or DS.player.class, 20)
    local lvl = SanitizeMailField(p[9] or tostring(DS.player.level), 6)
    local raceToken = SanitizeMailField(p[13] or item.senderRace or GetSafePlayerRace(), 24)
    local senderName = SanitizeMailField(item.sender or DS.player.name, 40)
    local reqId = SanitizeMailField(item.id or p[11] or DS.GenID("APP"), 32)
    local dest = DS.NormalizeName(item.dest or FindOnlineOfficerTarget())

    local clsDisplay = (DS.Data and DS.Data.GetClassName and DS.Data.GetClassName(clsToken)) or clsToken
    if clsDisplay == "" then clsDisplay = clsToken end
    local raceDisplay = (DS.Data and DS.Data.GetRaceName and DS.Data.GetRaceName(raceToken)) or raceToken
    local branchDisplay = FormatBranchForMail(service, isES)

    local subject
    if kind == "HIRE" then
        subject = "[DS-HIRE] " .. (target ~= "" and target or (isES and "Contrato" or "Contract"))
    else
        subject = "[DS-APPLY] " .. branchDisplay
    end
    subject = SanitizeMailField(subject, 60)

    local function AssembleBody(noteText)
        local lines = {}
        lines[#lines + 1] = "DREAD SYNDICATE"
        if kind == "HIRE" then
            lines[#lines + 1] = isES and "Encargo de contrato" or "Bounty Contract"
            lines[#lines + 1] = ""
            if senderName ~= "" then
                lines[#lines + 1] = (isES and "Cliente: " or "Client: ") .. senderName
            end
            if lvl ~= "" then
                lines[#lines + 1] = (isES and "Nivel: " or "Level: ") .. lvl
            end
            if clsDisplay ~= "" then
                lines[#lines + 1] = (isES and "Clase: " or "Class: ") .. clsDisplay
            end
            if raceDisplay ~= "" then
                lines[#lines + 1] = (isES and "Raza: " or "Race: ") .. raceDisplay
            end
            lines[#lines + 1] = ""
            lines[#lines + 1] = (isES and "Objetivo: " or "Target: ") .. target
            lines[#lines + 1] = (isES and "Oro ofrecido: " or "Gold reward: ") .. gold .. "g"
            if zone ~= "" then
                lines[#lines + 1] = (isES and "Zona: " or "Zone: ") .. zone
            end
            if noteText ~= "" then
                lines[#lines + 1] = ""
                lines[#lines + 1] = isES and "Detalles:" or "Details:"
                lines[#lines + 1] = noteText
            end
        else
            lines[#lines + 1] = isES and "Solicitud de ingreso" or "Guild Application"
            lines[#lines + 1] = ""
            if senderName ~= "" then
                lines[#lines + 1] = (isES and "Solicitante: " or "Applicant: ") .. senderName
            end
            if lvl ~= "" then
                lines[#lines + 1] = (isES and "Nivel: " or "Level: ") .. lvl
            end
            if clsDisplay ~= "" then
                lines[#lines + 1] = (isES and "Clase: " or "Class: ") .. clsDisplay
            end
            if raceDisplay ~= "" then
                lines[#lines + 1] = (isES and "Raza: " or "Race: ") .. raceDisplay
            end
            lines[#lines + 1] = (isES and "Rama PvP: " or "PvP Branch: ") .. branchDisplay
            if noteText ~= "" then
                lines[#lines + 1] = ""
                lines[#lines + 1] = isES and "Mensaje:" or "Message:"
                lines[#lines + 1] = noteText
            end
        end
        lines[#lines + 1] = ""
        lines[#lines + 1] = "Ref: " .. reqId
        return table.concat(lines, "\n")
    end

    local body = AssembleBody(notes)
    if #body > 450 and notes ~= "" then
        local baseLen = #AssembleBody("")
        local avail = 450 - baseLen - 16
        if avail > 12 then
            body = AssembleBody(notes:sub(1, avail) .. "...")
        else
            body = AssembleBody("")
        end
    end
    if #body > 450 then
        body = body:sub(1, 450)
    end
    return dest, subject, body
end

function DS.Command.ParseMailToPayload(subject, body, mailSender)
    local subj = DS.SafeStr(subject, "")
    local isHire = subj:sub(1, 9) == "[DS-HIRE]"
    local isApply = subj:sub(1, 10) == "[DS-APPLY]"
    if not isHire and not isApply then return nil end

    local text = DS.SafeStr(body, "")
    -- 1) Backwards-compatible parser for legacy [DS~v1~...] or [DS|v1|...] mails already in mailbox
    local sepChar = "~"
    local tag = text:match("%[DS~v1~([^%]]+)%]")
    if not tag then
        tag = text:match("%[DS|v1|([^%]]+)%]")
        sepChar = "|"
    end
    if tag then
        local parts = {}
        local start = 1
        while true do
            local sep = tag:find(sepChar, start, true)
            if not sep then
                parts[#parts + 1] = tag:sub(start)
                break
            end
            parts[#parts + 1] = tag:sub(start, sep - 1)
            start = sep + 1
        end
        local reqId   = parts[1] or DS.GenID("MAIL")
        local kind    = parts[2] or (isHire and "HIRE" or "APPLY")
        local service = parts[3] or (kind == "HIRE" and "KILL" or "COMBAT")
        local target  = parts[4] or ""
        local gold    = parts[5] or "0"
        local zone    = parts[6] or ""
        local cls     = parts[7] or ""
        local lvl     = parts[8] or "60"
        local notes   = parts[9] or ""
        local race    = parts[10] or ""
        local mapID   = DS.Data.ZONE_BY_NAME[DS.Trim(zone):lower()] or 0
        return {
            kind, service, target, tostring(mapID), zone, gold, notes, cls, lvl, "0", reqId, "", race
        }
    end

    -- 2) Clean human-readable parchment format (ES & EN, v1.0.30+)
    local kind = isHire and "HIRE" or "APPLY"
    local service = isHire and "KILL" or ParseBranchFromMail(DS.Trim(subj:sub(11)))
    local target = isHire and DS.Trim(subj:sub(10)) or ""
    local zone, gold, cls, race, lvl, reqId = "", "0", "", "", "60", ""
    local notesLines = {}
    local inNotes = false
    local matchedFields = 0

    local norm = text:gsub("\r\n", "\n"):gsub("\r", "\n")
    for rawLine in (norm .. "\n"):gmatch("([^\n]*)\n") do
        local line = DS.Trim(rawLine)
        local key, val = line:match("^([^:]+):%s*(.*)$")
        local lowKey = key and DS.Trim(key):lower() or nil

        if lowKey == "ref" then
            inNotes = false
            if val ~= "" then reqId = val end
            matchedFields = matchedFields + 1
        elseif inNotes then
            if line == "" then
                inNotes = false
            else
                notesLines[#notesLines + 1] = line
            end
        elseif lowKey then
            val = DS.Trim(val or "")
            if lowKey == "nivel" or lowKey == "level" then
                local n = val:match("(%d+)")
                if n then lvl = n end
                matchedFields = matchedFields + 1
            elseif lowKey == "clase" or lowKey == "class" then
                cls = (DS.Data and DS.Data.FindClassToken) and DS.Data.FindClassToken(val) or val:upper()
                matchedFields = matchedFields + 1
            elseif lowKey == "raza" or lowKey == "race" then
                race = (DS.Data and DS.Data.FindRaceToken) and DS.Data.FindRaceToken(val) or val
                matchedFields = matchedFields + 1
            elseif lowKey == "rama pvp" or lowKey == "pvp branch" then
                service = ParseBranchFromMail(val)
                matchedFields = matchedFields + 1
            elseif lowKey == "objetivo" or lowKey == "target" then
                if val ~= "" then target = val end
                matchedFields = matchedFields + 1
            elseif lowKey == "oro ofrecido" or lowKey == "recompensa" or lowKey == "gold reward" or lowKey == "reward" then
                local g = val:match("(%d+)")
                if g then gold = g end
                matchedFields = matchedFields + 1
            elseif lowKey == "zona" or lowKey == "zone" then
                zone = val
                matchedFields = matchedFields + 1
            elseif lowKey == "mensaje" or lowKey == "message" or lowKey == "detalles" or lowKey == "details" or lowKey == "notas" or lowKey == "notes" then
                inNotes = true
                if val ~= "" then notesLines[#notesLines + 1] = val end
                matchedFields = matchedFields + 1
            elseif lowKey == "solicitante" or lowKey == "applicant" or lowKey == "cliente" or lowKey == "client" then
                matchedFields = matchedFields + 1
            end
        end
    end

    if matchedFields > 0 then
        local notes = DS.Trim(table.concat(notesLines, " "))
        if reqId == "" then
            reqId = "MAIL-" .. DS.NormalizeName(mailSender or ""):gsub("%s+", "") .. "-" .. tostring(#subj) .. "-" .. tostring(#notes)
        end
        local mapID = DS.Data.ZONE_BY_NAME[DS.Trim(zone):lower()] or 0
        return {
            kind, service, target, tostring(mapID), zone, gold, notes, cls, lvl, "0", reqId, "", race
        }
    end

    -- 3) Freeform fallback if a player typed [DS-HIRE] / [DS-APPLY] manually
    local cleanNotes = DS.Trim(text:gsub("[\r\n]+", " "))
    local fallbackId = "MAIL-" .. DS.NormalizeName(mailSender or ""):gsub("%s+", "") .. "-" .. tostring(#subj) .. "-" .. tostring(#cleanNotes)
    return {
        kind, service, target, "0", "", "0", cleanNotes, "", "60", "0", fallbackId, "", ""
    }
end

function DS.Command.FillMailboxFromOutbox(reqId)
    if not DS.db or not DS.db.outbox or #DS.db.outbox == 0 then
        return false, "EMPTY_OUTBOX"
    end
    local item = nil
    if reqId and reqId ~= "" then
        for i = 1, #DS.db.outbox do
            if DS.db.outbox[i].id == reqId then item = DS.db.outbox[i]; break end
        end
    end
    item = item or DS.db.outbox[1]
    if not item then return false, "EMPTY_OUTBOX" end

    if not (_G.MailFrame and _G.MailFrame:IsShown()) then
        return false, "NO_MAILBOX", item.dest
    end

    local dest, subject, body = DS.Command.BuildMailContent(item)
    if not dest then return false, "INVALID" end

    local function ApplyFields()
        if not (_G.MailFrame and _G.MailFrame:IsShown()) then return end
        if _G.SendMailNameEditBox and _G.SendMailNameEditBox.SetText then
            pcall(_G.SendMailNameEditBox.SetText, _G.SendMailNameEditBox, dest)
        end
        if _G.SendMailSubjectEditBox and _G.SendMailSubjectEditBox.SetText then
            pcall(_G.SendMailSubjectEditBox.SetText, _G.SendMailSubjectEditBox, subject)
        end
        local bodyBox = _G.SendMailBodyEditBox
            or _G.MailEditBox
            or (_G.SendMailScrollFrame and _G.SendMailScrollFrame.GetScrollChild and _G.SendMailScrollFrame:GetScrollChild())
        if bodyBox and bodyBox.SetText then
            pcall(bodyBox.SetText, bodyBox, body)
            if bodyBox.SetCursorPosition then pcall(bodyBox.SetCursorPosition, bodyBox, 0) end
        end
        if _G.SendMailFrame_CanSend then
            pcall(_G.SendMailFrame_CanSend)
        end
    end

    if _G.MailFrameTab_OnClick then
        pcall(_G.MailFrameTab_OnClick, nil, 2)
    end
    ApplyFields()
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0.05, ApplyFields)
    end

    item.mailFilled = true
    DS.FireCallback("OUTBOX_UPDATED")
    return true, dest, subject
end

function DS.Command.ScanMailboxForPortalItems()
    if not DS.db or not DS.IsCommand() then return 0 end
    if not (_G.GetInboxNumItems and _G.GetInboxHeaderInfo and _G.GetInboxText) then return 0 end

    local numItems = DS.SafeNum(_G.GetInboxNumItems(), 0)
    if numItems <= 0 then return 0 end

    local imported = 0
    for i = 1, numItems do
        local okH, _, _, sender, subject = pcall(_G.GetInboxHeaderInfo, i)
        if okH and subject and not DS.IsSecret(subject) then
            local subjStr = tostring(subject)
            if subjStr:sub(1, 9) == "[DS-HIRE]" or subjStr:sub(1, 10) == "[DS-APPLY]" then
                local cleanSender = DS.NormalizeName(DS.SafeStr(sender, ""))
                local okT, bodyText = pcall(_G.GetInboxText, i)
                if okT and bodyText and not DS.IsSecret(bodyText) then
                    local payload = DS.Command.ParseMailToPayload(subjStr, tostring(bodyText), cleanSender)
                    if payload then
                        local reqId = payload[11]
                        local already = false
                        DS.db.applications = DS.db.applications or {}
                        for j = 1, #DS.db.applications do
                            if DS.db.applications[j].id == reqId then already = true; break end
                        end
                        if not already then
                            local okRec = DS.Command._ReceivePortalSubmission(payload, cleanSender, "MAIL")
                            if okRec then
                                imported = imported + 1
                                local relay = {}
                                for k = 1, 11 do relay[k] = payload[k] or "" end
                                relay[12] = cleanSender
                                relay[13] = payload[13] or ""
                                DS.Comm.SendGuild("PORTAL_SYNC", relay)
                            end
                        end
                    end
                end
            end
        end
    end

    if imported > 0 then
        local msg = DS.T(
            "¡Importadas " .. imported .. " solicitud(es) offline desde tu buzón a Mando & Disciplina!",
            "Imported " .. imported .. " offline submission(s) from your mailbox into Command & Discipline!"
        )
        DS.Print(msg)
        if DS.Overlays and DS.Overlays.ShowBanner then
            DS.Overlays.ShowBanner(
                DS.T("BUZÓN OFFLINE IMPORTADO", "OFFLINE MAILBOX IMPORTED"),
                DS.T(imported .. " solicitud(es) nuevas", imported .. " new submission(s)"),
                DS.T("Disponibles en Mando & Disciplina", "Ready in Command & Discipline"),
                DS.COLORS.GOLD_BRIGHT
            )
        end
    end
    return imported
end

function DS.Command.ProcessAccountOutbox()
    if not DS.db or not DS.db.outbox or #DS.db.outbox == 0 then return 0 end
    if not DS.IsCommand() then return 0 end

    local delivered = 0
    for i = #DS.db.outbox, 1, -1 do
        local item = DS.db.outbox[i]
        if item and item.payload then
            local origSender = item.sender or DS.player.name
            local okRec = DS.Command._ReceivePortalSubmission(item.payload, origSender, "ACCOUNT")
            if okRec then
                local relay = {}
                for k = 1, 11 do relay[k] = item.payload[k] or "" end
                relay[12] = origSender
                relay[13] = item.payload[13] or ""
                DS.Comm.SendGuild("PORTAL_SYNC", relay)
                table.remove(DS.db.outbox, i)
                delivered = delivered + 1
            end
        end
    end
    if delivered > 0 then
        DS.FireCallback("OUTBOX_UPDATED")
        if DS.Overlays and DS.Overlays.ShowBanner then
            DS.Overlays.ShowBanner(
                DS.T("SOLICITUD OFFLINE RECIBIDA", "OFFLINE SUBMISSION RECEIVED"),
                DS.T(delivered .. " solicitud(es) en Mando & Disciplina", delivered .. " submission(s) in Command & Discipline"),
                DS.T("Sincronizado desde tu cola offline", "Synced from offline queue"),
                DS.COLORS.GOLD_BRIGHT
            )
        end
    end
    return delivered
end

function DS.Command.RetryOutbox()
    if not DS.db or not DS.db.outbox or #DS.db.outbox == 0 then return 0 end
    if DS.IsMember() then return 0 end
    local now = DS.Now()
    local tried = 0
    for i = #DS.db.outbox, 1, -1 do
        local item = DS.db.outbox[i]
        if (now - (item.createdAt or 0)) > (14 * 86400) then
            table.remove(DS.db.outbox, i)
        elseif item.payload and (now - (item.lastTry or 0)) >= 120 then
            item.lastTry = now
            local targets = DS.Command.GetKnownOfficers(item.dest)
            SendPortalFanout(targets, item.payload)
            tried = tried + #targets
        end
    end
    return tried
end

-- Floating helper bar on WoW's Mailbox for external players with pending offline submissions
local mailHelperBar = nil
local function UpdateMailboxHelperBar()
    if not (_G.MailFrame and _G.MailFrame:IsShown()) then
        if mailHelperBar then mailHelperBar:Hide() end
        return
    end
    if DS.IsMember() or not DS.db or not DS.db.outbox or #DS.db.outbox == 0 then
        if mailHelperBar then mailHelperBar:Hide() end
        return
    end
    if not mailHelperBar and DS.UI and DS.UI.CreatePanel then
        mailHelperBar = DS.UI.CreatePanel("DreadSyndicateMailHelperBar", _G.MailFrame, 336, 42, DS.COLORS.OBSIDIAN_CARD, DS.COLORS.GOLD, 1)
        mailHelperBar:SetPoint("BOTTOMLEFT", _G.MailFrame, "TOPLEFT", 0, 4)
        mailHelperBar.lbl = DS.UI.CreateLabel(mailHelperBar, "", 10, DS.COLORS.GOLD_BRIGHT, "LEFT")
        mailHelperBar.lbl:SetPoint("LEFT", 10, 0)
        mailHelperBar.lbl:SetWidth(186)
        mailHelperBar.btn = DS.UI.CreateButton(mailHelperBar, DS.T("Rellenar Correo", "Fill Mail"), 126, 26, "crimson", function()
            local ok, dest = DS.Command.FillMailboxFromOutbox()
            if ok then
                DS.Print(DS.T(
                    "Correo rellenado para " .. dest .. ". Pulsa 'Enviar' en el buzón para entregarlo offline.",
                    "Mail pre-filled for " .. dest .. ". Click 'Send' in the mailbox for guaranteed offline delivery."
                ))
            end
        end)
        mailHelperBar.btn:SetPoint("RIGHT", -8, 0)
    end
    if mailHelperBar then
        local n = #DS.db.outbox
        local dest = DS.db.outbox[1].dest or "Discarded Namtar"
        mailHelperBar.lbl:SetText(DS.T(
            "Dread Syndicate (" .. n .. " pend.) -> " .. dest,
            "Dread Syndicate (" .. n .. " pending) -> " .. dest
        ))
        mailHelperBar:Show()
    end
end

DS.RegisterCallback("OUTBOX_UPDATED", UpdateMailboxHelperBar)

local mailFrameEvt = _G.CreateFrame("Frame")
mailFrameEvt:RegisterEvent("MAIL_SHOW")
mailFrameEvt:RegisterEvent("MAIL_INBOX_UPDATE")
mailFrameEvt:RegisterEvent("MAIL_CLOSED")
mailFrameEvt:SetScript("OnEvent", function(_, event)
    if event == "MAIL_CLOSED" then
        if mailHelperBar then mailHelperBar:Hide() end
        return
    end
    if DS.IsCommand() then
        DS.Command.ScanMailboxForPortalItems()
    else
        UpdateMailboxHelperBar()
    end
end)

-- Remove mail-filled outbox item once player actually clicks WoW's SendMail
if _G.hooksecurefunc then
    pcall(_G.hooksecurefunc, "SendMail", function(recipient, subject)
        if not DS.db or not DS.db.outbox or #DS.db.outbox == 0 then return end
        local subj = DS.SafeStr(subject, "")
        local isHire = subj:sub(1, 9) == "[DS-HIRE]"
        local isApply = subj:sub(1, 10) == "[DS-APPLY]"
        if isHire or isApply then
            local wantKind = isHire and "HIRE" or "APPLY"
            for i = #DS.db.outbox, 1, -1 do
                local it = DS.db.outbox[i]
                if it.mailFilled and (it.kind == wantKind) then
                    local sentId = it.id
                    table.remove(DS.db.outbox, i)
                    if isHire and DS.db.clientContracts then
                        for j = 1, #DS.db.clientContracts do
                            local cc = DS.db.clientContracts[j]
                            if cc.reqId == sentId and cc.status == "QUEUED" then
                                cc.status = "MAILED"
                                if recipient and recipient ~= "" then cc.officer = DS.NormalizeName(recipient) end
                                DS.FireCallback("BOUNTIES_UPDATED")
                                break
                            end
                        end
                    end
                    DS.FireCallback("OUTBOX_UPDATED")
                    UpdateMailboxHelperBar()
                    DS.Print(DS.T(
                        "¡Solicitud offline enviada por correo! Se importará automáticamente al addon del oficial al abrir su buzón.",
                        "Offline submission mailed! It will auto-import into the officer's addon when they open their mailbox."
                    ))
                    break
                end
            end
        end
    end)
end

DS.RegisterCallback("CORE_LOGIN", function()
    InstallOfflineWhisperFilter()
    if DS.IsMember() then
        DS.Command.SyncKnownOfficersFromRoster()
    end
    if DS.IsCommand() then
        DS.Command.ProcessAccountOutbox()
    elseif not DS.IsMember() then
        if _G.C_Timer and _G.C_Timer.After then
            _G.C_Timer.After(6, function() DS.Command.RetryOutbox() end)
        end
        if _G.C_Timer and _G.C_Timer.NewTicker then
            _G.C_Timer.NewTicker(180, function() DS.Command.RetryOutbox() end)
        end
    end
end)

DS.RegisterCallback("ROSTER_UPDATED", function()
    if DS.IsMember() then
        DS.Command.SyncKnownOfficersFromRoster()
    end
    if DS.IsCommand() then
        DS.Command.ProcessAccountOutbox()
    end
end)
