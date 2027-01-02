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

local silentRetryUntil = {}     -- [lowerDest] = expiryTimestamp
local onlineStatusBySender = {} -- [lowerDest] = { state = "CHECKING"|"ONLINE"|"OFFLINE", hasAddon = bool, ts = number }
local onlineProbeTimers = {}    -- [lowerDest] = token
local probeNotify = {}          -- [lowerDest] = true when manual check requested chat feedback
local probeDisplayNames = {}    -- [lowerDest] = normalized full name
local probeSeq = 0
local sysFilterInstalled = false

local function MarkSenderOnline(senderName, hasAddon)
    local clean = DS.NormalizeName(DS.SafeStr(senderName, ""))
    if clean == "" then return end
    local key = clean:lower()
    local wasNotify = probeNotify[key]
    onlineProbeTimers[key] = nil
    probeNotify[key] = nil
    onlineStatusBySender[key] = { state = "ONLINE", hasAddon = (hasAddon == true), ts = DS.Now() }
    if wasNotify then
        DS.Print("|cFF4ADE80" .. DS.T(
            "● " .. clean .. " está CONECTADO ahora mismo.",
            "● " .. clean .. " is ONLINE right now."
        ) .. "|r")
    end
end

local function HandleOfflineSystemMessage(msg)
    if not msg or DS.IsSecret(msg) then return false end
    local now = DS.Now()
    local lowerMsg = tostring(msg):lower()
    local matched = false
    for destLower, untilTs in pairs(silentRetryUntil) do
        if now <= untilTs and lowerMsg:find(destLower, 1, true) then
            matched = true
            if onlineProbeTimers[destLower] then
                onlineProbeTimers[destLower] = nil
                onlineStatusBySender[destLower] = { state = "OFFLINE", hasAddon = false, ts = now }
                if probeNotify[destLower] then
                    probeNotify[destLower] = nil
                    local disp = probeDisplayNames[destLower] or destLower
                    DS.Print("|cFF8A8680" .. DS.T(
                        "○ " .. disp .. " está desconectado ahora mismo (puedes enviarle el Discord por buzón).",
                        "○ " .. disp .. " is currently offline (you can send the Discord invite via mailbox)."
                    ) .. "|r")
                end
                DS.FireCallback("COMMAND_UPDATED")
            end
        elseif now > untilTs then
            silentRetryUntil[destLower] = nil
        end
    end
    return matched
end

local function InstallOfflineWhisperFilter()
    if sysFilterInstalled then return end
    local addFilter = (_G.ChatFrameUtil and _G.ChatFrameUtil.AddMessageEventFilter) or _G.ChatFrame_AddMessageEventFilter
    if not addFilter then return end
    sysFilterInstalled = true
    pcall(addFilter, "CHAT_MSG_SYSTEM", function(_, _, msg)
        return HandleOfflineSystemMessage(msg)
    end)
end

local sysOfflineEvt = _G.CreateFrame("Frame")
sysOfflineEvt:RegisterEvent("CHAT_MSG_SYSTEM")
sysOfflineEvt:SetScript("OnEvent", function(_, _, msg)
    HandleOfflineSystemMessage(msg)
end)

local function StartOnlineProbe(targetName, notifyInChat)
    local target = DS.NormalizeName(DS.SafeStr(targetName, ""))
    if target == "" then return false end
    local key = target:lower()
    local now = DS.Now()
    probeSeq = probeSeq + 1
    local token = probeSeq

    InstallOfflineWhisperFilter()
    probeDisplayNames[key] = target
    onlineProbeTimers[key] = token
    if notifyInChat then probeNotify[key] = true end
    onlineStatusBySender[key] = { state = "CHECKING", hasAddon = false, ts = now }
    silentRetryUntil[key] = now + 3

    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(1.6, function()
            if onlineProbeTimers[key] == token then
                -- WoW server accepted the whisper without returning ERR_CHAT_PLAYER_NOT_FOUND_S -> Player is ONLINE!
                MarkSenderOnline(target, false)
                DS.FireCallback("COMMAND_UPDATED")
            end
        end)
    end
    return true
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
    local cleanBranch = branch or "COMBAT"
    local payload = {
        "APPLY",
        cleanBranch,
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
        if DS.char then
            DS.char.lastApplication = {
                id = reqId,
                branch = cleanBranch,
                officer = primaryDest,
                status = "QUEUED",
                ts = DS.Now(),
            }
        end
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
            return true, reqId, false -- Already recorded (deduped)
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
        unread = true,
        archived = false,
        ts = tonumber(fields[15]) or DS.Now(),
    }
    table.insert(DS.db.applications, 1, app)
    DS.FireCallback("COMMAND_UPDATED")

    if DS.IsCommand() then
        if DS.db.config and DS.db.config.playSounds and _G.PlaySound then
            pcall(_G.PlaySound, 8959, "Master")
        end
        local isHire = (app.kind == "HIRE")
        DS.Print(isHire
            and DS.T("Nuevo CONTRATO recibido de " .. sender .. " (" .. (app.target or "") .. " · " .. tostring(app.gold) .. "g) en tu Bandeja.", "New CONTRACT received from " .. sender .. " (" .. (app.target or "") .. " · " .. tostring(app.gold) .. "g) in your Inbox.")
            or  DS.T("Nueva POSTULACIÓN al Sindicato de " .. sender .. " en tu Bandeja.", "New SYNDICATE APPLICATION from " .. sender .. " in your Inbox."))

        -- For live single arrivals (WHISPER / GUILD), show immediate on-screen banner with 1-click Open Inbox
        -- (Batch channels MAIL / ACCOUNT / CATCHUP display their own consolidated summary banner)
        if channel ~= "MAIL" and channel ~= "ACCOUNT" and channel ~= "CATCHUP" and DS.Overlays and DS.Overlays.ShowBanner then
            local catText = isHire
                and DS.T("NUEVO CONTRATO RECIBIDO", "NEW CONTRACT RECEIVED")
                or  DS.T("NUEVA POSTULACIÓN AL SINDICATO", "NEW SYNDICATE APPLICATION")
            local meta = (DS.Data and DS.Data.FormatUnitMeta and DS.Data.FormatUnitMeta(app.senderLevel, app.senderClass, app.senderRace)) or ""
            local titleText = sender .. (meta ~= "" and ("  (" .. meta .. ")") or "")
            local branchLbl = (app.service == "HEALER") and DS.T("Sanador", "Healer") or DS.T("Combate", "Combat")
            local bodyText = isHire
                and (DS.T("Objetivo: ", "Target: ") .. (app.target or "—") .. " · " .. tostring(app.gold or 0) .. "g")
                or  (DS.T("Rama PvP: ", "PvP Branch: ") .. branchLbl)
            DS.Overlays.ShowBanner(
                catText,
                titleText,
                bodyText,
                isHire and DS.COLORS.GOLD_BRIGHT or DS.COLORS.CRIMSON_BRIGHT,
                DS.T("Abrir Bandeja", "Open Inbox"),
                function() DS.FireCallback("OPEN_COMMAND_INBOX", "INBOX") end,
                nil, nil, 9.0
            )
        end
    end
    return true, reqId, true
end

function DS.Command.GetInboxSummary()
    local sum = {
        unreadApps = 0,
        unreadApplies = 0,
        unreadHires = 0,
        pendingApplies = 0,
        pendingHires = 0,
        unreadGM = 0,
        totalPending = 0,
        totalUnread = 0,
        hasNewWoWMail = (_G.HasNewMail and DS.SafeBool(_G.HasNewMail(), false)) or false,
    }
    if not DS.db then return sum end
    local apps = DS.db.applications or {}
    for i = 1, #apps do
        local a = apps[i]
        if a and not a.archived then
            if a.kind == "HIRE" then
                sum.pendingHires = sum.pendingHires + 1
                if a.unread then
                    sum.unreadApps = sum.unreadApps + 1
                    sum.unreadHires = sum.unreadHires + 1
                end
            else
                sum.pendingApplies = sum.pendingApplies + 1
                if a.unread then
                    sum.unreadApps = sum.unreadApps + 1
                    sum.unreadApplies = sum.unreadApplies + 1
                end
            end
        end
    end
    if DS.IsGM() and DS.db.gmInbox then
        for i = 1, #DS.db.gmInbox do
            local it = DS.db.gmInbox[i]
            if it and not it.archived and it.status == "NEW" then
                sum.unreadGM = sum.unreadGM + 1
            end
        end
    end
    sum.totalPending = sum.pendingApplies + sum.pendingHires + sum.unreadGM
    sum.totalUnread = sum.unreadApps + sum.unreadGM
    return sum
end

function DS.Command.MarkAppRead(id)
    if not DS.IsCommand() or not DS.db or not DS.db.applications then return false end
    for i = 1, #DS.db.applications do
        local app = DS.db.applications[i]
        if app.id == id and app.unread then
            app.unread = false
            DS.FireCallback("COMMAND_UPDATED")
            return true
        end
    end
    return false
end

function DS.Command.MarkAllAppsRead()
    if not DS.IsCommand() or not DS.db or not DS.db.applications then return 0 end
    local n = 0
    for i = 1, #DS.db.applications do
        local app = DS.db.applications[i]
        if app and app.unread then
            app.unread = false
            n = n + 1
        end
    end
    if n > 0 then DS.FireCallback("COMMAND_UPDATED") end
    return n
end

function DS.Command.ToggleArchiveApp(id)
    if not DS.IsCommand() then return false end
    for i = 1, #DS.db.applications do
        if DS.db.applications[i].id == id then
            DS.db.applications[i].archived = not DS.db.applications[i].archived
            DS.db.applications[i].unread = false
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
                app.unread = false
                DS.FireCallback("COMMAND_UPDATED")
                return true
            end
        end
    end
    return false
end

function DS.Command.GetApplicantOnlineStatus(senderName)
    local clean = DS.NormalizeName(DS.SafeStr(senderName, ""))
    if clean == "" then return nil end
    local rec = onlineStatusBySender[clean:lower()]
    if rec and (DS.Now() - (rec.ts or 0)) <= 180 then
        return rec
    end
    return nil
end

function DS.Command.CheckApplicantOnline(id, silent)
    if not DS.IsCommand() or not DS.db or not DS.db.applications then return false end
    for i = 1, #DS.db.applications do
        local app = DS.db.applications[i]
        if app.id == id and app.sender and app.sender ~= "" then
            local target = DS.NormalizeName(app.sender)
            if not silent then app.unread = false end
            StartOnlineProbe(target, not silent)
            DS.Comm.SendWhisper(target, "PING_ON", { app.id }, 1)
            DS.FireCallback("COMMAND_UPDATED")
            return true, target
        end
    end
    return false
end

function DS.Command.BuildWelcomeMailContent(entry)
    if not entry or not entry.recipient or entry.recipient == "" then return nil end
    local isES = (DS.GetLang() == "ES")
    local dest = DS.NormalizeName(entry.recipient)
    local officer = DS.NormalizeName(entry.officer or DS.player.name or "Discarded Namtar")
    local inviteUrl = DS.SafeStr(entry.discord, (DS.db and DS.db.config and DS.db.config.discordInvite) or "https://discord.gg/hGAb8NZRvh")
    inviteUrl = inviteUrl:gsub("[\r\n|]", "")
    local subject = "[DS-WELCOME] Dread Syndicate"

    local lines = {}
    lines[#lines + 1] = "DREAD SYNDICATE"
    lines[#lines + 1] = isES and "Postulación aceptada" or "Application accepted"
    lines[#lines + 1] = ""
    lines[#lines + 1] = isES and ("¡Buenas, " .. dest .. "!") or ("Greetings, " .. dest .. "!")
    lines[#lines + 1] = ""
    lines[#lines + 1] = isES
        and "Hemos aceptado tu postulación en Dread Syndicate."
        or  "Your application to join Dread Syndicate has been accepted."
    lines[#lines + 1] = ""
    lines[#lines + 1] = isES
        and "Entra a nuestro Discord oficial para hablar y cuadrar hora para invitarte al Sindicato:"
        or  "Join our official Discord so we can chat and meet in-game for your Syndicate invite:"
    lines[#lines + 1] = inviteUrl
    lines[#lines + 1] = ""
    lines[#lines + 1] = isES and "¡Te esperamos!" or "See you inside!"
    lines[#lines + 1] = "— " .. officer

    local body = table.concat(lines, "\n"):gsub("|", " ")
    if #body > 450 then body = body:sub(1, 450) end
    return dest, subject, body
end

function DS.Command.FillWelcomeMailFromQueue(appId)
    if not DS.IsCommand() or not DS.db or not DS.db.welcomeOutbox or #DS.db.welcomeOutbox == 0 then
        return false, "EMPTY_WELCOME"
    end
    local entry = nil
    if appId and appId ~= "" then
        for i = 1, #DS.db.welcomeOutbox do
            if DS.db.welcomeOutbox[i].id == appId then entry = DS.db.welcomeOutbox[i]; break end
        end
    end
    entry = entry or DS.db.welcomeOutbox[1]
    if not entry then return false, "EMPTY_WELCOME" end

    if not (_G.MailFrame and _G.MailFrame:IsShown()) then
        return false, "NO_MAILBOX", entry.recipient
    end

    local dest, subject, body = DS.Command.BuildWelcomeMailContent(entry)
    if not dest then return false, "INVALID" end

    local function ApplyWelcomeFields()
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
    ApplyWelcomeFields()
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0.05, ApplyWelcomeFields)
    end

    entry.mailFilled = true
    DS.FireCallback("OUTBOX_UPDATED")
    return true, dest, subject
end

function DS.Command.AcceptApplicantWithDiscord(id)
    if not DS.IsCommand() or not DS.db then return false end
    for i = 1, #DS.db.applications do
        local app = DS.db.applications[i]
        if app.id == id and app.kind == "APPLY" and app.sender and app.sender ~= "" then
            local target = DS.NormalizeName(app.sender)
            local now = DS.Now()
            local inviteUrl = (DS.db.config and DS.db.config.discordInvite) or "https://discord.gg/hGAb8NZRvh"

            app.acceptedAt = now
            app.unread = false

            -- Queue for 1-click offline WoW Mail delivery (auto-removed if online whisper ACK arrives!)
            DS.db.welcomeOutbox = DS.db.welcomeOutbox or {}
            local foundQ = false
            for j = 1, #DS.db.welcomeOutbox do
                if DS.db.welcomeOutbox[j].id == app.id or DS.IsSamePlayer(DS.db.welcomeOutbox[j].recipient, target) then
                    DS.db.welcomeOutbox[j].id = app.id
                    DS.db.welcomeOutbox[j].recipient = target
                    DS.db.welcomeOutbox[j].officer = DS.player.name
                    DS.db.welcomeOutbox[j].discord = inviteUrl
                    DS.db.welcomeOutbox[j].createdAt = now
                    foundQ = true
                    break
                end
            end
            if not foundQ then
                table.insert(DS.db.welcomeOutbox, 1, {
                    id = app.id,
                    recipient = target,
                    officer = DS.player.name,
                    discord = inviteUrl,
                    createdAt = now,
                    mailFilled = false,
                })
            end

            -- 1) Probe online state & attempt instant silent whisper in case the recruit is online right now
            StartOnlineProbe(target, false)
            DS.Comm.SendWhisper(target, "APP_WELCOME", { app.id, DS.player.name, inviteUrl }, 1)

            -- 2) If Officer is standing at a Mailbox right now, pre-fill the Discord welcome letter immediately!
            local mailFilledNow = false
            if _G.MailFrame and _G.MailFrame:IsShown() then
                mailFilledNow = DS.Command.FillWelcomeMailFromQueue(app.id)
            end

            if mailFilledNow then
                DS.Print(DS.T(
                    "Correo con invitación a Discord rellenado para " .. target .. " — pulsa 'Enviar' en el buzón.",
                    "Discord welcome mail pre-filled for " .. target .. " — click 'Send' in the mailbox."
                ))
            else
                DS.Print(DS.T(
                    "Invitación a Discord enviada a " .. target .. ". Si está offline, abre cualquier buzón para mandársela por correo en 1 clic.",
                    "Discord invite sent to " .. target .. ". If offline, open any mailbox to mail it in 1 click."
                ))
            end

            DS.FireCallback("OUTBOX_UPDATED")
            DS.FireCallback("COMMAND_UPDATED")
            return true, target, mailFilledNow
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
        -- Silent addon WHISPER directly to Dread Lord (suppress offline system chat error if GM is offline)
        InstallOfflineWhisperFilter()
        local gmDest = DS.GetGMName()
        if gmDest and gmDest ~= "" then
            silentRetryUntil[gmDest:lower()] = now + 2
            DS.Comm.SendWhisper(gmDest, "GM_FB", {
                item.id, item.category, item.sender, tostring(item.senderRank), item.text, item.diag,
            })
        end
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
    if channel == "WHISPER" then
        MarkSenderOnline(sender, true)
    end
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

DS.Comm.Register("PING_ON", function(fields, sender)
    if not sender or sender == "" then return end
    DS.Comm.SendWhisper(sender, "PONG_ON", { fields and fields[1] or "", DS.player.name }, 1)
end)

DS.Comm.Register("PONG_ON", function(fields, sender)
    if not DS.IsCommand() then return end
    local who = (fields and fields[2] and fields[2] ~= "") and fields[2] or sender
    MarkSenderOnline(who, true)
    DS.FireCallback("COMMAND_UPDATED")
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
        if DS.char and DS.char.lastApplication and DS.char.lastApplication.id == reqId then
            if DS.char.lastApplication.status ~= "ACCEPTED" then
                DS.char.lastApplication.status = "RECEIVED"
            end
            if officer ~= "" then DS.char.lastApplication.officer = officer end
        end
    end
    DS.FireCallback("PORTAL_DELIVERED", { reqId = reqId, officer = officer })
    DS.FireCallback("COMMAND_UPDATED")
end)

DS.Comm.Register("APP_WELCOME", function(fields, sender)
    if not DS.db or not DS.char then return end
    local appId = fields[1] or ""
    local officer = DS.NormalizeName((fields[2] and fields[2] ~= "") and fields[2] or sender)
    local inviteUrl = DS.SafeStr(fields[3], (DS.db.config and DS.db.config.discordInvite) or "https://discord.gg/hGAb8NZRvh")
    inviteUrl = inviteUrl:gsub("[\r\n|]", "")
    if inviteUrl == "" then inviteUrl = "https://discord.gg/hGAb8NZRvh" end

    local prev = DS.char.lastApplication
    DS.char.lastApplication = {
        id = (appId ~= "") and appId or ((prev and prev.id) or DS.GenID("APP")),
        branch = (prev and prev.branch) or "COMBAT",
        officer = (officer ~= "") and officer or "Discarded Namtar",
        discord = inviteUrl,
        status = "ACCEPTED",
        ts = DS.Now(),
    }
    if appId ~= "" then
        DS.Command.RemoveFromOutbox(appId)
    end

    local replyTo = (sender and sender ~= "") and DS.NormalizeName(sender) or officer
    if replyTo ~= "" then
        DS.Comm.SendWhisper(replyTo, "APP_WELCOME_ACK", { appId, DS.player.name })
    end

    if DS.db.config and DS.db.config.playSounds and _G.PlaySound then
        pcall(_G.PlaySound, 8959, "Master")
    end
    DS.Print("|cFF4ADE80" .. DS.T(
        "¡Tu postulación a <Dread Syndicate> ha sido aceptada por " .. officer .. "! Entra a nuestro Discord oficial para coordinar tu invitación al Sindicato.",
        "Your application to <Dread Syndicate> has been accepted by " .. officer .. "! Join our official Discord to coordinate your Syndicate invite."
    ) .. "|r")
    if DS.Overlays and DS.Overlays.ShowDiscordModal then
        DS.Overlays.ShowDiscordModal(true, officer, inviteUrl)
    end
    DS.FireCallback("COMMAND_UPDATED")
end)

DS.Comm.Register("APP_WELCOME_ACK", function(fields, sender)
    if not DS.IsCommand() or not DS.db then return end
    local appId = fields[1] or ""
    local recruitName = DS.NormalizeName((fields[2] and fields[2] ~= "") and fields[2] or sender)
    MarkSenderOnline(recruitName, true)

    if DS.db.welcomeOutbox then
        for i = #DS.db.welcomeOutbox, 1, -1 do
            local w = DS.db.welcomeOutbox[i]
            if (appId ~= "" and w.id == appId) or (recruitName ~= "" and DS.IsSamePlayer(w.recipient, recruitName)) then
                table.remove(DS.db.welcomeOutbox, i)
            end
        end
    end

    if DS.db.applications then
        for i = 1, #DS.db.applications do
            local a = DS.db.applications[i]
            if (appId ~= "" and a.id == appId) or (recruitName ~= "" and a.kind == "APPLY" and DS.IsSamePlayer(a.sender, recruitName)) then
                a.discordDeliveredOnline = true
                a.acceptedAt = a.acceptedAt or DS.Now()
                a.unread = false
            end
        end
    end

    DS.Print("|cFF4ADE80" .. DS.T(
        "¡" .. recruitName .. " está conectado y ya ha recibido la invitación a Discord en pantalla! (No hace falta enviarle correo).",
        recruitName .. " is online and received the Discord invite on screen! (No mailbox letter needed)."
    ) .. "|r")
    DS.FireCallback("OUTBOX_UPDATED")
    DS.FireCallback("COMMAND_UPDATED")
end)

DS.Comm.Register("GM_FB", function(fields, sender)
    if not DS.IsGM() or not DS.db then return end
    local cleanFrom = DS.NormalizeName(fields[3] or sender)
    local cat = fields[2] or "BUG"
    local catLbl = (cat == "BUG" and DS.T("ERROR", "BUG"))
        or (cat == "INSTALL" and DS.T("INSTALACIÓN", "INSTALL"))
        or (cat == "OATH" and DS.T("PACTO", "OATH"))
        or DS.T("IDEA", "IDEA")
    local txt = fields[5] or ""
    table.insert(DS.db.gmInbox, 1, {
        id = fields[1] or DS.GenID("RGM"),
        category = cat,
        sender = cleanFrom,
        senderRank = tonumber(fields[4]) or 5,
        text = txt,
        diag = fields[6] or "",
        status = "NEW",
        archived = false,
        gmNote = "",
        ts = DS.Now(),
    })
    DS.FireCallback("COMMAND_UPDATED")
    if DS.db.config and DS.db.config.playSounds and _G.PlaySound then
        pcall(_G.PlaySound, 8959, "Master")
    end
    DS.Print(DS.T(
        "Nuevo mensaje en tu Buzón GM privado de " .. cleanFrom .. ".",
        "New message in your private GM Vault from " .. cleanFrom .. "."
    ))
    if DS.Overlays and DS.Overlays.ShowBanner then
        DS.Overlays.ShowBanner(
            DS.T("BUZÓN GM PRIVADO · ", "PRIVATE GM VAULT · ") .. catLbl,
            cleanFrom,
            txt,
            DS.COLORS.GOLD_BRIGHT,
            DS.T("Abrir Buzón GM", "Open GM Vault"),
            function() DS.FireCallback("OPEN_COMMAND_INBOX", "GM_VAULT") end,
            nil, nil, 9.0
        )
    end
end)

-- Multi-Officer Offline Catch-Up: ensures Dread Lord / Command receives apps caught by another officer while offline
DS.Comm.Register("PORTAL_CATCHUP_REQ", function(_, sender)
    if not DS.IsCommand() or not DS.db or not DS.db.applications or DS.IsSamePlayer(sender, DS.player.name) then return end
    local now = DS.Now()
    local sent = 0
    for i = 1, #DS.db.applications do
        local a = DS.db.applications[i]
        if a and not a.archived and (now - (a.ts or 0)) <= (7 * 86400) then
            DS.Comm.SendWhisper(sender, "PORTAL_CATCHUP_RES", {
                a.kind or "APPLY",
                a.service or "COMBAT",
                a.target or "",
                tostring(a.mapID or 0),
                a.zoneText or "",
                tostring(a.gold or 0),
                a.notes or "",
                a.senderClass or "",
                tostring(a.senderLevel or 60),
                tostring(a.layerID or 0),
                a.id or "",
                a.sender or "",
                a.senderRace or "",
                "",
                tostring(a.ts or now),
            })
            sent = sent + 1
            if sent >= 6 then break end
        end
    end
end)

DS.Comm.Register("PORTAL_CATCHUP_RES", function(fields, sender)
    if not DS.IsCommand() or not DS.db or DS.IsSamePlayer(sender, DS.player.name) then return end
    local origSender = (fields[12] and fields[12] ~= "") and fields[12] or sender
    local ok, _, isNew = DS.Command._ReceivePortalSubmission(fields, origSender, "CATCHUP")
    if ok and isNew and DS.Command.CheckLeaderLoginAlert then
        DS.Command.CheckLeaderLoginAlert(true)
    end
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
            kind, service, target, tostring(mapID), zone, gold, notes, cls, lvl, "0", reqId, "", race, ""
        }
    end

    -- 2) Clean human-readable parchment format (ES & EN, v1.0.30+)
    local kind = isHire and "HIRE" or "APPLY"
    local service = isHire and "KILL" or ParseBranchFromMail(DS.Trim(subj:sub(11)))
    local target = isHire and DS.Trim(subj:sub(10)) or ""
    local zone, gold, cls, race, lvl, reqId, bodySender = "", "0", "", "", "60", "", ""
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
            if val ~= "" then reqId = DS.Trim(val) end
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
            elseif lowKey == "solicitante" or lowKey == "applicant" or lowKey == "cliente" or lowKey == "client" or lowKey == "remitente" then
                if val ~= "" then bodySender = DS.NormalizeName(val) end
                matchedFields = matchedFields + 1
            end
        end
    end

    if matchedFields > 0 then
        local notes = DS.Trim(table.concat(notesLines, " "))
        if reqId == "" then
            reqId = "MAIL-" .. DS.NormalizeName(mailSender or bodySender or ""):gsub("%s+", "") .. "-" .. tostring(#subj) .. "-" .. tostring(#notes)
        end
        local mapID = DS.Data.ZONE_BY_NAME[DS.Trim(zone):lower()] or 0
        return {
            kind, service, target, tostring(mapID), zone, gold, notes, cls, lvl, "0", reqId, "", race, bodySender
        }
    end

    -- 3) Freeform fallback if a player typed [DS-HIRE] / [DS-APPLY] manually
    local cleanNotes = DS.Trim(text:gsub("[\r\n]+", " "))
    local fallbackId = "MAIL-" .. DS.NormalizeName(mailSender or ""):gsub("%s+", "") .. "-" .. tostring(#subj) .. "-" .. tostring(#cleanNotes)
    return {
        kind, service, target, "0", "", "0", cleanNotes, "", "60", "0", fallbackId, "", "", ""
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

local mailBodyRetries = {}
local mailRetryPending = false
local mailClosedExplicitly = false
local mailCleanupTimerPending = false
local mailDeleteAttempts = {}
local mailReadSettled = {}
local mailInFlightKey = nil
local mailAttachmentWarned = {}

local function IsMailCommandBusy()
    if _G.C_Mail and type(_G.C_Mail.IsCommandPending) == "function" then
        local ok, pending = pcall(_G.C_Mail.IsCommandPending)
        if ok and pending == true then return true end
    end
    return false
end

local function MailHasAttachmentsOrMoney(money, codAmount, itemCount)
    if DS.IsSecret(money) or DS.SafeNum(money, 0) > 0 then return true end
    if DS.IsSecret(codAmount) or DS.SafeNum(codAmount, 0) > 0 then return true end
    if DS.IsSecret(itemCount) then return true end
    if type(itemCount) == "boolean" then
        if itemCount then return true end
    elseif itemCount ~= nil and (tonumber(itemCount) or 0) > 0 then
        return true
    end
    return false
end

local function CanSafelyAutoDeleteAddonMail(index, money, codAmount, itemCount)
    if type(_G.DeleteInboxItem) ~= "function" then return false end
    if MailHasAttachmentsOrMoney(money, codAmount, itemCount) then return false end
    if type(_G.InboxItemCanDelete) == "function" then
        local okCan, canDel = pcall(_G.InboxItemCanDelete, index)
        if okCan and canDel == false then return false end
    end
    return true
end

local function IsExpectedAddonSubject(subjStr, mode)
    if mode == "WELCOME" then
        return subjStr:sub(1, 12) == "[DS-WELCOME]"
    elseif mode == "TAX" then
        return subjStr:sub(1, 8) == "[DS-TAX]"
    end
    return subjStr:sub(1, 9) == "[DS-HIRE]" or subjStr:sub(1, 10) == "[DS-APPLY]"
end

local function ScheduleAddonMailCleanup(mode, delaySec)
    if mailCleanupTimerPending or not (_G.C_Timer and _G.C_Timer.After) then return end
    mailCleanupTimerPending = true
    _G.C_Timer.After(delaySec or 0.28, function()
        mailCleanupTimerPending = false
        mailInFlightKey = nil
        if mailClosedExplicitly then return end
        if mode == "WELCOME" then
            DS.Command.ScanMailboxForWelcomeMail()
        elseif mode == "TAX" then
            if DS.Command.ScanMailboxForTreasuryPayments then
                DS.Command.ScanMailboxForTreasuryPayments()
            end
        else
            DS.Command.ScanMailboxForPortalItems()
        end
    end)
end

local function ExecuteSafeAddonMailDelete(deleteIdx, deleteKey, mode)
    if not deleteIdx or not deleteKey then return false end
    if IsMailCommandBusy() then
        ScheduleAddonMailCleanup(mode, 0.20)
        return false
    end
    if mailInFlightKey and mailInFlightKey == deleteKey then
        ScheduleAddonMailCleanup(mode, 0.28)
        return false
    end
    local okV, _, _, _, vSubj, vMoney, vCod, _, vItems = pcall(_G.GetInboxHeaderInfo, deleteIdx)
    local vStr = (okV and vSubj and not DS.IsSecret(vSubj)) and tostring(vSubj) or ""
    if not IsExpectedAddonSubject(vStr, mode) or not CanSafelyAutoDeleteAddonMail(deleteIdx, vMoney, vCod, vItems) then
        return false
    end

    mailDeleteAttempts[deleteKey] = (mailDeleteAttempts[deleteKey] or 0) + 1
    mailInFlightKey = deleteKey
    if _G.InboxFrame and _G.InboxFrame.openMailID == deleteIdx then
        _G.InboxFrame.openMailID = nil
        if _G.OpenMailFrame and _G.OpenMailFrame.IsShown and _G.OpenMailFrame:IsShown() and _G.HideUIPanel then
            pcall(_G.HideUIPanel, _G.OpenMailFrame)
        end
    end
    pcall(_G.DeleteInboxItem, deleteIdx)
    ScheduleAddonMailCleanup(mode, 0.30)
    return true
end

function DS.Command.ScanMailboxForPortalItems()
    if not DS.db or not DS.IsCommand() then return 0 end
    if not (_G.GetInboxNumItems and _G.GetInboxHeaderInfo and _G.GetInboxText) then return 0 end

    local numItems = DS.SafeNum(_G.GetInboxNumItems(), 0)
    if numItems <= 0 then
        mailInFlightKey = nil
        return 0
    end

    local imported = 0
    local needDelayedRetry = false
    local deleteIdx, deleteKey = nil, nil
    local deferDeleteForRead = false
    local sawInFlight = false

    for i = 1, numItems do
        local okH, _, _, sender, subject, money, codAmount, _, itemCount, wasRead = pcall(_G.GetInboxHeaderInfo, i)
        if okH and subject and not DS.IsSecret(subject) then
            local subjStr = tostring(subject)
            if subjStr:sub(1, 9) == "[DS-HIRE]" or subjStr:sub(1, 10) == "[DS-APPLY]" then
                local cleanSender = DS.NormalizeName(DS.SafeStr(sender, ""))
                local okT, bodyText = pcall(_G.GetInboxText, i)
                local rawBody = (okT and bodyText and not DS.IsSecret(bodyText)) and tostring(bodyText) or ""
                local retryKey = tostring(i) .. ":" .. subjStr .. ":" .. cleanSender

                -- Guard against WoW's async mail body download on initial MAIL_SHOW (empty bodyText on 1st tick)
                if DS.Trim(rawBody) == "" and _G.C_Timer and _G.C_Timer.After and (mailBodyRetries[retryKey] or 0) < 2 then
                    mailBodyRetries[retryKey] = (mailBodyRetries[retryKey] or 0) + 1
                    needDelayedRetry = true
                else
                    mailBodyRetries[retryKey] = nil
                    local payload = DS.Command.ParseMailToPayload(subjStr, rawBody, cleanSender)
                    if payload then
                        local bodySender = DS.NormalizeName(payload[14] or "")
                        if bodySender ~= "" and (cleanSender == "" or cleanSender:lower() == "unknown"
                            or (not cleanSender:find(" ", 1, true) and bodySender:find(" ", 1, true) and DS.IsSamePlayer(cleanSender, bodySender))) then
                            cleanSender = bodySender
                        end
                        if cleanSender ~= "" and cleanSender:lower() ~= "unknown" then
                            local reqId = payload[11]
                            local storedInDb = false
                            DS.db.applications = DS.db.applications or {}
                            for j = 1, #DS.db.applications do
                                if DS.db.applications[j].id == reqId then storedInDb = true; break end
                            end
                            if not storedInDb then
                                local okRec, savedId, isNew = DS.Command._ReceivePortalSubmission(payload, cleanSender, "MAIL")
                                if okRec then
                                    storedInDb = true
                                    if isNew ~= false then
                                        imported = imported + 1
                                        -- Silent ACK back to sender if they happen to be online right now
                                        InstallOfflineWhisperFilter()
                                        silentRetryUntil[cleanSender:lower()] = DS.Now() + 2
                                        DS.Comm.SendWhisper(cleanSender, "PORTAL_ACK", { savedId or reqId or "", DS.player.name })

                                        local relay = {}
                                        for k = 1, 11 do relay[k] = payload[k] or "" end
                                        relay[12] = cleanSender
                                        relay[13] = payload[13] or ""
                                        DS.Comm.SendGuild("PORTAL_SYNC", relay)
                                    end
                                end
                            end

                            -- Auto-delete physical WoW mail envelope ONLY after confirming entry is stored in DS.db.applications
                            if storedInDb and type(_G.DeleteInboxItem) == "function" then
                                local mKey = tostring(reqId or "") .. "|" .. cleanSender .. "|" .. subjStr
                                if mailInFlightKey and mailInFlightKey == mKey then
                                    sawInFlight = true
                                end
                                if MailHasAttachmentsOrMoney(money, codAmount, itemCount) then
                                    if not mailAttachmentWarned[mKey] then
                                        mailAttachmentWarned[mKey] = true
                                        DS.Print(DS.T(
                                            "Solicitud de " .. cleanSender .. " guardada en el addon. El correo trae oro/objetos adjuntos: recógelos y se borrará solo.",
                                            "Submission from " .. cleanSender .. " saved in addon. Mail has gold/items attached: collect them and it will auto-delete."
                                        ))
                                    end
                                elseif CanSafelyAutoDeleteAddonMail(i, money, codAmount, itemCount) then
                                    if wasRead == false and not mailReadSettled[mKey] then
                                        -- GetInboxText just triggered server MarkAsRead; wait 0.25s before DeleteInboxItem
                                        mailReadSettled[mKey] = true
                                        deferDeleteForRead = true
                                    elseif (mailDeleteAttempts[mKey] or 0) < 3 then
                                        mailReadSettled[mKey] = true
                                        deleteIdx = i
                                        deleteKey = mKey
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if not sawInFlight then
        mailInFlightKey = nil
    end

    if needDelayedRetry and not mailRetryPending and _G.C_Timer and _G.C_Timer.After then
        mailRetryPending = true
        _G.C_Timer.After(0.45, function()
            mailRetryPending = false
            if not mailClosedExplicitly then
                DS.Command.ScanMailboxForPortalItems()
            end
        end)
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
                DS.T(imported .. " solicitud(es) nuevas en tu Bandeja", imported .. " new submission(s) in your Inbox"),
                DS.T("Disponibles en Mando & Disciplina", "Ready in Command & Discipline"),
                DS.COLORS.GOLD_BRIGHT,
                DS.T("Abrir Bandeja", "Open Inbox"),
                function() DS.FireCallback("OPEN_COMMAND_INBOX", "INBOX") end,
                nil, nil, 10.0
            )
        end
    end

    if deleteIdx and deleteKey then
        ExecuteSafeAddonMailDelete(deleteIdx, deleteKey, "PORTAL")
    elseif deferDeleteForRead then
        ScheduleAddonMailCleanup("PORTAL", 0.25)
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
                DS.T(delivered .. " solicitud(es) en tu Bandeja de Líder", delivered .. " submission(s) in your Leader Inbox"),
                DS.T("Sincronizado desde tu cola offline", "Synced from offline queue"),
                DS.COLORS.GOLD_BRIGHT,
                DS.T("Abrir Bandeja", "Open Inbox"),
                function() DS.FireCallback("OPEN_COMMAND_INBOX", "INBOX") end,
                nil, nil, 10.0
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

local welcomeRetryPending = false

function DS.Command.ScanMailboxForWelcomeMail()
    if DS.IsMember() or not DS.db or not DS.char then return false end
    if not (_G.GetInboxNumItems and _G.GetInboxHeaderInfo and _G.GetInboxText) then return false end

    local numItems = DS.SafeNum(_G.GetInboxNumItems(), 0)
    if numItems <= 0 then
        mailInFlightKey = nil
        return false
    end

    local foundWelcome = false
    local needRetry = false
    local deleteIdx, deleteKey = nil, nil
    local deferDeleteForRead = false
    local sawInFlight = false

    for i = 1, numItems do
        local okH, _, _, sender, subject, money, codAmount, _, itemCount, wasRead = pcall(_G.GetInboxHeaderInfo, i)
        if okH and subject and not DS.IsSecret(subject) then
            local subjStr = tostring(subject)
            if subjStr:sub(1, 12) == "[DS-WELCOME]" then
                local cleanSender = DS.NormalizeName(DS.SafeStr(sender, ""))
                local okT, bodyText = pcall(_G.GetInboxText, i)
                local rawBody = (okT and bodyText and not DS.IsSecret(bodyText)) and tostring(bodyText) or ""
                local retryKey = "W:" .. tostring(i) .. ":" .. cleanSender

                if DS.Trim(rawBody) == "" and _G.C_Timer and _G.C_Timer.After and (mailBodyRetries[retryKey] or 0) < 2 then
                    mailBodyRetries[retryKey] = (mailBodyRetries[retryKey] or 0) + 1
                    needRetry = true
                else
                    mailBodyRetries[retryKey] = nil
                    local url = rawBody:match("(https?://discord%.gg/[%w%-_]+)")
                        or rawBody:match("(https?://discord%.com/invite/[%w%-_]+)")
                        or ((DS.db.config and DS.db.config.discordInvite) or "https://discord.gg/hGAb8NZRvh")
                    local sigOfficer = rawBody:match("—%s*([^\r\n]+)")
                    if sigOfficer then sigOfficer = DS.NormalizeName(DS.Trim(sigOfficer)) end
                    if sigOfficer and sigOfficer ~= "" and (cleanSender == "" or cleanSender:lower() == "unknown"
                        or (not cleanSender:find(" ", 1, true) and sigOfficer:find(" ", 1, true) and DS.IsSamePlayer(cleanSender, sigOfficer))) then
                        cleanSender = sigOfficer
                    end
                    if cleanSender == "" or cleanSender:lower() == "unknown" then
                        cleanSender = "Discarded Namtar"
                    end

                    local prev = DS.char.lastApplication
                    DS.char.lastApplication = {
                        id = (prev and prev.id) or ("WELCOME-" .. tostring(i)),
                        branch = (prev and prev.branch) or "COMBAT",
                        officer = cleanSender,
                        discord = url,
                        status = "ACCEPTED",
                        ts = (prev and prev.status == "ACCEPTED" and prev.ts) or DS.Now(),
                    }
                    if prev and prev.id then
                        DS.Command.RemoveFromOutbox(prev.id)
                    end

                    local seenKey = cleanSender .. "|" .. subjStr .. "|" .. url
                    if DS.char.welcomeMailSeenKey ~= seenKey then
                        DS.char.welcomeMailSeenKey = seenKey
                        if DS.db.config and DS.db.config.playSounds and _G.PlaySound then
                            pcall(_G.PlaySound, 8959, "Master")
                        end
                        DS.Print("|cFF4ADE80" .. DS.T(
                            "¡Tu postulación a <Dread Syndicate> ha sido aceptada por " .. cleanSender .. "! Copia el enlace de Discord para coordinar tu invite.",
                            "Your application to <Dread Syndicate> has been accepted by " .. cleanSender .. "! Copy the Discord link to coordinate your invite."
                        ) .. "|r")
                        if DS.Overlays and DS.Overlays.ShowDiscordModal then
                            DS.Overlays.ShowDiscordModal(true, cleanSender, url)
                        end
                    end
                    DS.FireCallback("COMMAND_UPDATED")
                    foundWelcome = true

                    if DS.char.lastApplication and DS.char.lastApplication.status == "ACCEPTED" and type(_G.DeleteInboxItem) == "function" then
                        local wKey = "WELCOME|" .. seenKey
                        if mailInFlightKey and mailInFlightKey == wKey then
                            sawInFlight = true
                        end
                        if CanSafelyAutoDeleteAddonMail(i, money, codAmount, itemCount) then
                            if wasRead == false and not mailReadSettled[wKey] then
                                mailReadSettled[wKey] = true
                                deferDeleteForRead = true
                            elseif (mailDeleteAttempts[wKey] or 0) < 3 then
                                mailReadSettled[wKey] = true
                                deleteIdx = i
                                deleteKey = wKey
                            end
                        end
                    end
                end
            end
        end
    end

    if not sawInFlight then
        mailInFlightKey = nil
    end

    if needRetry and not welcomeRetryPending and _G.C_Timer and _G.C_Timer.After then
        welcomeRetryPending = true
        _G.C_Timer.After(0.45, function()
            welcomeRetryPending = false
            if not mailClosedExplicitly then
                DS.Command.ScanMailboxForWelcomeMail()
            end
        end)
    end

    if deleteIdx and deleteKey then
        ExecuteSafeAddonMailDelete(deleteIdx, deleteKey, "WELCOME")
    elseif deferDeleteForRead then
        ScheduleAddonMailCleanup("WELCOME", 0.25)
    end

    return foundWelcome
end

function DS.Command.ProcessAccountWelcomeOutbox()
    if DS.IsMember() or not DS.db or not DS.char or not DS.db.welcomeOutbox or #DS.db.welcomeOutbox == 0 then
        return false
    end
    for i = #DS.db.welcomeOutbox, 1, -1 do
        local w = DS.db.welcomeOutbox[i]
        if w and DS.IsSamePlayer(w.recipient, DS.player.name) then
            local officer = DS.NormalizeName(w.officer or "Discarded Namtar")
            local url = DS.SafeStr(w.discord, (DS.db.config and DS.db.config.discordInvite) or "https://discord.gg/hGAb8NZRvh")
            local prev = DS.char.lastApplication
            DS.char.lastApplication = {
                id = w.id or (prev and prev.id) or DS.GenID("APP"),
                branch = (prev and prev.branch) or "COMBAT",
                officer = officer,
                discord = url,
                status = "ACCEPTED",
                ts = DS.Now(),
            }
            if DS.db.applications then
                for j = 1, #DS.db.applications do
                    local a = DS.db.applications[j]
                    if (w.id and a.id == w.id) or (a.kind == "APPLY" and DS.IsSamePlayer(a.sender, DS.player.name)) then
                        a.discordDeliveredOnline = true
                    end
                end
            end
            table.remove(DS.db.welcomeOutbox, i)
            DS.FireCallback("OUTBOX_UPDATED")
            DS.FireCallback("COMMAND_UPDATED")
            if DS.Overlays and DS.Overlays.ShowDiscordModal then
                DS.Overlays.ShowDiscordModal(true, officer, url)
            end
            return true
        end
    end
    return false
end

-- ============================================================================
-- 30% Syndicate Treasury Tithe Mail/Trade Verification & Synced Recruitment
-- ============================================================================

local preparedTitheMail = nil
local observedTaxInbox = {} -- [bountyId] = { sender, gold, copper, sawMoney = true }
local activeTradeWatch = { partner = "", myCopper = 0, theirCopper = 0, pAcc = 0, tAcc = 0 }
local lastSetSendMailCopper = nil

function DS.Command.IsTreasurerOrCommand()
    if not DS.db then return false end
    if DS.IsCommand() then return true end
    local treasurer = (DS.db.config and DS.db.config.treasurer) or "Indulgencio Diezmos"
    return treasurer ~= "" and DS.IsSamePlayer(DS.player.name, treasurer)
end

local function GetCurrentSendMailCopper()
    if lastSetSendMailCopper ~= nil then
        return lastSetSendMailCopper
    end
    if _G.GetSendMailMoney then
        local ok, c = pcall(_G.GetSendMailMoney)
        if ok and tonumber(c) and tonumber(c) > 0 then return tonumber(c) end
    end
    if _G.MoneyInputFrame_GetCopper and _G.SendMailMoney then
        local ok, c = pcall(_G.MoneyInputFrame_GetCopper, _G.SendMailMoney)
        if ok and tonumber(c) and tonumber(c) > 0 then return tonumber(c) end
    end
    return preparedTitheMail and preparedTitheMail.copper or 0
end

function DS.Command.FillTreasuryTitheMail(bountyId)
    if not DS.db or not DS.Bounties or not DS.Bounties.GetPendingTithesForHunter then
        return false, "NO_DATA"
    end
    if not (_G.MailFrame and _G.MailFrame:IsShown()) then
        return false, "MAIL_CLOSED"
    end
    local pending = DS.Bounties.GetPendingTithesForHunter(DS.player.name)
    local entry = nil
    if bountyId and bountyId ~= "" then
        for i = 1, #pending do
            if pending[i].id == bountyId then entry = pending[i]; break end
        end
    else
        entry = pending[1]
    end
    if not entry then return false, "NO_PENDING_TITHE" end

    local treasurer = DS.NormalizeName((DS.db.config and DS.db.config.treasurer) or "Indulgencio Diezmos")
    local goldAmt = math.max(1, math.floor(tonumber(entry.treasuryGold) or 0))
    local copper = goldAmt * 10000
    local isES = (DS.GetLang() == "ES")
    local subject = SanitizeMailField("[DS-TAX] " .. (entry.target or "Contrato"), 60)
    local body = table.concat({
        "DREAD SYNDICATE",
        isES and "Comisión de Tesorería (30%)" or "Syndicate Treasury Tithe (30%)",
        "",
        (isES and "Cazador: " or "Hunter: ") .. (DS.player.name or ""),
        (isES and "Contrato: " or "Contract: ") .. (entry.target or ""),
        (isES and "Diezmo: " or "Tithe: ") .. tostring(goldAmt) .. "g",
        "Ref: " .. tostring(entry.id or ""),
    }, "\n")

    local function ApplyTitheFields()
        if _G.SendMailNameEditBox and _G.SendMailNameEditBox.SetText then
            pcall(_G.SendMailNameEditBox.SetText, _G.SendMailNameEditBox, treasurer)
        end
        if _G.SendMailSubjectEditBox and _G.SendMailSubjectEditBox.SetText then
            pcall(_G.SendMailSubjectEditBox.SetText, _G.SendMailSubjectEditBox, subject)
        end
        local bodyBox = _G.SendMailBodyEditBox
            or _G.MailEditBox
            or (_G.SendMailScrollFrame and _G.SendMailScrollFrame.GetScrollChild and _G.SendMailScrollFrame:GetScrollChild())
        if bodyBox and bodyBox.SetText then
            pcall(bodyBox.SetText, bodyBox, body)
        end
        if _G.SendMailRadioButton_OnClick then
            pcall(_G.SendMailRadioButton_OnClick, 1)
        end
        if _G.MoneyInputFrame_SetCopper and _G.SendMailMoney then
            pcall(_G.MoneyInputFrame_SetCopper, _G.SendMailMoney, copper)
        end
        if _G.SetSendMailMoney then
            pcall(_G.SetSendMailMoney, copper)
        end
        if _G.SendMailFrame_CanSend then
            pcall(_G.SendMailFrame_CanSend)
        end
    end

    if _G.MailFrameTab_OnClick then
        pcall(_G.MailFrameTab_OnClick, nil, 2)
    end
    ApplyTitheFields()
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0.05, ApplyTitheFields)
    end

    preparedTitheMail = {
        bountyId = entry.id,
        recipient = treasurer,
        subject = subject,
        gold = goldAmt,
        copper = copper,
    }
    return true, treasurer, goldAmt, entry.id
end

local function MatchBountyForTaxMail(subjStr, rawBody, cleanSender, copperAmt)
    if not DS.db or not DS.db.bounties then return nil end
    local refId = rawBody:match("[Rr][Ee][Ff]:%s*([%w_%-]+)")
    if refId and refId ~= "" then
        for i = 1, #DS.db.bounties do
            if DS.db.bounties[i].id == refId then return DS.db.bounties[i] end
        end
    end
    local targetHint = DS.Trim(subjStr:sub(9)):lower()
    for i = 1, #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b and b.kind == "BOUNTY" and b.status == "EXECUTED" and b.titheStatus ~= "VERIFIED" then
            local matchHunter = (cleanSender ~= "") and DS.IsSamePlayer(b.executedBy or "", cleanSender)
            local matchTarget = (targetHint ~= "") and (b.target or ""):lower():find(targetHint, 1, true)
            local expCopper = (tonumber(b.treasuryGold) or 0) * 10000
            if (matchHunter and matchTarget) or (matchHunter and copperAmt > 0 and copperAmt >= expCopper) then
                return b
            end
        end
    end
    return nil
end

function DS.Command.ScanMailboxForTreasuryPayments()
    if not DS.db or not DS.Command.IsTreasurerOrCommand() then return 0 end
    if not (_G.GetInboxNumItems and _G.GetInboxHeaderInfo and _G.GetInboxText) then return 0 end

    local numItems = DS.SafeNum(_G.GetInboxNumItems(), 0)
    local verifiedNow = 0
    local stillInInboxWithGold = {}
    local deleteIdx, deleteKey = nil, nil
    local deferDeleteForRead = false

    for i = 1, numItems do
        local okH, _, _, sender, subject, money, codAmount, _, itemCount, wasRead = pcall(_G.GetInboxHeaderInfo, i)
        if okH and subject and not DS.IsSecret(subject) then
            local subjStr = tostring(subject)
            if subjStr:sub(1, 8) == "[DS-TAX]" and DS.SafeNum(codAmount, 0) == 0 then
                local cleanSender = DS.NormalizeName(DS.SafeStr(sender, ""))
                local okT, bodyText = pcall(_G.GetInboxText, i)
                local rawBody = (okT and bodyText and not DS.IsSecret(bodyText)) and tostring(bodyText) or ""
                local copper = DS.SafeNum(money, 0)
                local b = MatchBountyForTaxMail(subjStr, rawBody, cleanSender, copper)

                if b then
                    local reqCopper = math.max(10000, (tonumber(b.treasuryGold) or 1) * 10000)
                    if copper > 0 then
                        stillInInboxWithGold[b.id] = true
                        if copper >= reqCopper and not observedTaxInbox[b.id] then
                            observedTaxInbox[b.id] = {
                                sender = cleanSender ~= "" and cleanSender or (b.executedBy or ""),
                                gold = math.floor(copper / 10000),
                                copper = copper,
                                sawMoney = true,
                            }
                            DS.Print("|cFFF0C759" .. DS.T(
                                "Tesorería: recibido diezmo de " .. math.floor(copper / 10000) .. "g de " .. (cleanSender ~= "" and cleanSender or b.executedBy or "") .. " — recoge el oro del correo para verificarlo automáticamente.",
                                "Treasury: received " .. math.floor(copper / 10000) .. "g tithe from " .. (cleanSender ~= "" and cleanSender or b.executedBy or "") .. " — loot the mail gold to auto-verify."
                            ) .. "|r")
                        end
                    else
                        -- Empty [DS-TAX] envelope: ONLY auto-verify if our mailbox observed the full gold attached first!
                        local obs = observedTaxInbox[b.id]
                        if obs and obs.sawMoney then
                            observedTaxInbox[b.id] = nil
                            if b.titheStatus ~= "VERIFIED" and DS.Bounties and DS.Bounties.SetTitheStatus then
                                DS.Bounties.SetTitheStatus(b.id, "VERIFIED", "MAIL", DS.player.name)
                                verifiedNow = verifiedNow + 1
                                DS.Print("|cFF4ADE80" .. DS.T(
                                    "Tesorería verificada automáticamente: " .. tostring(b.treasuryGold or 0) .. "g de " .. tostring(b.executedBy or cleanSender) .. " (Contrato: " .. tostring(b.target or "") .. ").",
                                    "Treasury tithe auto-verified: " .. tostring(b.treasuryGold or 0) .. "g from " .. tostring(b.executedBy or cleanSender) .. " (Contract: " .. tostring(b.target or "") .. ")."
                                ) .. "|r")
                            end
                        end
                        if b.titheStatus == "VERIFIED" and CanSafelyAutoDeleteAddonMail(i, money, codAmount, itemCount) then
                            local tKey = "TAX|" .. tostring(b.id) .. "|" .. subjStr
                            if wasRead == false and not mailReadSettled[tKey] then
                                mailReadSettled[tKey] = true
                                deferDeleteForRead = true
                            elseif (mailDeleteAttempts[tKey] or 0) < 3 then
                                mailReadSettled[tKey] = true
                                deleteIdx = i
                                deleteKey = tKey
                            end
                        end
                    end
                end
            end
        end
    end

    -- Also handle AutoLootMailItem where WoW deletes the [DS-TAX] letter immediately upon looting its gold!
    for bountyId, obs in pairs(observedTaxInbox) do
        if obs and obs.sawMoney and not stillInInboxWithGold[bountyId] then
            observedTaxInbox[bountyId] = nil
            if DS.Bounties and DS.Bounties.SetTitheStatus then
                for i = 1, #(DS.db.bounties or {}) do
                    local b = DS.db.bounties[i]
                    if b and b.id == bountyId and b.titheStatus ~= "VERIFIED" then
                        DS.Bounties.SetTitheStatus(b.id, "VERIFIED", "MAIL", DS.player.name)
                        verifiedNow = verifiedNow + 1
                        DS.Print("|cFF4ADE80" .. DS.T(
                            "Tesorería verificada automáticamente: " .. tostring(b.treasuryGold or obs.gold or 0) .. "g de " .. tostring(b.executedBy or obs.sender) .. " (Contrato: " .. tostring(b.target or "") .. ").",
                            "Treasury tithe auto-verified: " .. tostring(b.treasuryGold or obs.gold or 0) .. "g from " .. tostring(b.executedBy or obs.sender) .. " (Contract: " .. tostring(b.target or "") .. ")."
                        ) .. "|r")
                        break
                    end
                end
            end
        end
    end

    if deleteIdx and deleteKey then
        ExecuteSafeAddonMailDelete(deleteIdx, deleteKey, "TAX")
    elseif deferDeleteForRead then
        ScheduleAddonMailCleanup("TAX", 0.25)
    end

    return verifiedNow
end

-- Face-to-face Trade Tithe Auto-Verification between Hunter and Official Treasurer / Command
local tradeFrameEvt = _G.CreateFrame("Frame")
pcall(tradeFrameEvt.RegisterEvent, tradeFrameEvt, "TRADE_SHOW")
pcall(tradeFrameEvt.RegisterEvent, tradeFrameEvt, "TRADE_MONEY_CHANGED")
pcall(tradeFrameEvt.RegisterEvent, tradeFrameEvt, "TRADE_ACCEPT_UPDATE")
pcall(tradeFrameEvt.RegisterEvent, tradeFrameEvt, "TRADE_CLOSED")
tradeFrameEvt:SetScript("OnEvent", function(_, event, arg1, arg2)
    if not DS.db or not DS.Bounties then return end
    if event == "TRADE_SHOW" then
        local npc = _G.UnitName and DS.GetUnitFullName("NPC") or ""
        activeTradeWatch = { partner = DS.NormalizeName(npc), myCopper = 0, theirCopper = 0, pAcc = 0, tAcc = 0 }
    elseif event == "TRADE_MONEY_CHANGED" then
        activeTradeWatch.myCopper = _G.GetPlayerTradeMoney and DS.SafeNum(_G.GetPlayerTradeMoney(), 0) or activeTradeWatch.myCopper
        activeTradeWatch.theirCopper = _G.GetTargetTradeMoney and DS.SafeNum(_G.GetTargetTradeMoney(), 0) or activeTradeWatch.theirCopper
    elseif event == "TRADE_ACCEPT_UPDATE" then
        activeTradeWatch.myCopper = _G.GetPlayerTradeMoney and DS.SafeNum(_G.GetPlayerTradeMoney(), activeTradeWatch.myCopper) or activeTradeWatch.myCopper
        activeTradeWatch.theirCopper = _G.GetTargetTradeMoney and DS.SafeNum(_G.GetTargetTradeMoney(), activeTradeWatch.theirCopper) or activeTradeWatch.theirCopper
        activeTradeWatch.pAcc = DS.SafeNum(arg1, 0)
        activeTradeWatch.tAcc = DS.SafeNum(arg2, 0)
    elseif event == "TRADE_CLOSED" then
        if activeTradeWatch.pAcc == 1 and activeTradeWatch.tAcc == 1 and activeTradeWatch.partner ~= "" then
            -- Treasurer/Command receiving gold from Hunter in trade
            if DS.Command.IsTreasurerOrCommand() and activeTradeWatch.theirCopper >= 10000 then
                local recGold = math.floor(activeTradeWatch.theirCopper / 10000)
                for i = 1, #(DS.db.bounties or {}) do
                    local b = DS.db.bounties[i]
                    if b and b.kind == "BOUNTY" and b.status == "EXECUTED" and b.titheStatus ~= "VERIFIED"
                        and DS.IsSamePlayer(b.executedBy or "", activeTradeWatch.partner)
                        and recGold >= (tonumber(b.treasuryGold) or 1) then
                        DS.Bounties.SetTitheStatus(b.id, "VERIFIED", "TRADE", DS.player.name)
                        DS.Print("|cFF4ADE80" .. DS.T(
                            "Tesorería verificada en mano (Comercio): " .. tostring(b.treasuryGold) .. "g de " .. activeTradeWatch.partner .. ".",
                            "Treasury verified via Trade: " .. tostring(b.treasuryGold) .. "g from " .. activeTradeWatch.partner .. "."
                        ) .. "|r")
                        break
                    end
                end
            end
        end
        activeTradeWatch = { partner = "", myCopper = 0, theirCopper = 0, pAcc = 0, tAcc = 0 }
    end
end)

-- ============================================================================
-- 1-Click Synced Officer Recruitment (Guild Herald pattern — Zero Double-Spam)
-- ============================================================================

local CAPITAL_MAP_IDS = { [1454] = true, [1456] = true, [1458] = true, [1453] = true, [1455] = true, [1457] = true }

function DS.Command.GetRecruitZoneKey(channelPref)
    local pref = (channelPref or (DS.db and DS.db.config and DS.db.config.recruitChannel) or "TRADE"):upper()
    local mapID, _, _, zoneText = DS.Data.GetCurrentPlayerLocation()
    if pref == "TRADE" or CAPITAL_MAP_IDS[mapID] then
        return "CITIES_" .. pref
    end
    if mapID and mapID > 0 then
        return "MAP_" .. tostring(mapID) .. "_" .. pref
    end
    return "ZONE_" .. DS.Trim(DS.SafeStr(zoneText, "WORLD")):upper() .. "_" .. pref
end

function DS.Command.FindPublicChannelNumber(channelPref)
    if type(_G.GetChannelList) ~= "function" then return 0, "" end
    local pref = (channelPref or "TRADE"):upper()
    local raw = { _G.GetChannelList() }
    if #raw == 0 then return 0, "" end

    -- Detect 3-tuple (id, name, disabled) vs 2-tuple (id, name) stride
    local stride = (type(raw[3]) == "boolean") and 3 or 2
    local fallbackId, fallbackName = 0, ""
    for i = 1, #raw, stride do
        local id = DS.SafeNum(raw[i], 0)
        local cname = DS.Trim(DS.SafeStr(raw[i + 1], ""))
        local disabled = (stride == 3) and DS.SafeBool(raw[i + 2], false) or false
        if id > 0 and cname ~= "" and not disabled then
            local low = cname:lower()
            if pref == "TRADE" and (low:find("comercio", 1, true) or low:find("trade", 1, true)) then
                return id, cname
            elseif pref == "GENERAL" and low:find("general", 1, true) then
                return id, cname
            elseif fallbackId == 0 and (low:find("general", 1, true) or low:find("comercio", 1, true) or low:find("trade", 1, true)) then
                fallbackId, fallbackName = id, cname
            end
        end
    end
    return fallbackId, fallbackName
end

function DS.Command.GetRecruitCooldownStatus(channelPref)
    if not DS.db then return 0, "", "" end
    DS.db.recruitCooldowns = DS.db.recruitCooldowns or {}
    local zKey = DS.Command.GetRecruitZoneKey(channelPref)
    local rec = DS.db.recruitCooldowns[zKey]
    if not rec then return 0, "", "" end
    local cdSec = math.max(60, tonumber(rec.cdSec) or 900)
    local elapsed = DS.Now() - (tonumber(rec.ts) or 0)
    if elapsed < cdSec then
        return math.max(1, cdSec - elapsed), rec.officer or "", rec.channel or ""
    end
    return 0, "", ""
end

function DS.Command.PostRecruitmentMessage(customMsg, channelPref, langOverride)
    if not DS.IsCommand() or not DS.db then return false, "NO_PERM" end
    if DS.Combat and DS.Combat.IsOpenWorld and not DS.Combat.IsOpenWorld() then
        return false, "IN_INSTANCE"
    end
    if _G.InCombatLockdown and DS.SafeBool(_G.InCombatLockdown(), false) then
        return false, "IN_COMBAT"
    end

    local pref = (channelPref or DS.db.config.recruitChannel or "TRADE"):upper()
    local remSec, lastOfficer = DS.Command.GetRecruitCooldownStatus(pref)
    if remSec > 0 then
        return false, "COOLDOWN", remSec, lastOfficer
    end

    local useLang = (langOverride or DS.db.config.recruitLang or DS.GetLang()):upper()
    local msg = DS.Trim(DS.SafeStr(customMsg, ""))
    if msg == "" then
        msg = (useLang == "EN") and DS.db.config.recruitMsgEN or DS.db.config.recruitMsgES
    end
    msg = DS.Trim(DS.SafeStr(msg, "")):gsub("[\r\n]+", " ")
    if msg == "" then return false, "EMPTY_MSG" end
    if #msg > 255 then msg = msg:sub(1, 255) end

    if useLang == "EN" then
        DS.db.config.recruitMsgEN = msg
    else
        DS.db.config.recruitMsgES = msg
    end
    DS.db.config.recruitChannel = pref
    DS.db.config.recruitLang = useLang

    local chanId, chanName = DS.Command.FindPublicChannelNumber(pref)
    if chanId <= 0 then
        return false, "NO_CHANNEL"
    end

    local sendFn = (_G.C_ChatInfo and _G.C_ChatInfo.SendChatMessage) or _G.SendChatMessage
    if type(sendFn) ~= "function" then
        return false, "NO_SEND_API"
    end
    local okSend = pcall(sendFn, msg, "CHANNEL", nil, chanId)
    if not okSend then
        return false, "SEND_FAILED"
    end

    local cdMin = math.max(10, math.min(60, tonumber(DS.db.config.recruitCooldownMin) or 15))
    local cdSec = cdMin * 60
    local zKey = DS.Command.GetRecruitZoneKey(pref)
    local now = DS.Now()
    DS.db.recruitCooldowns = DS.db.recruitCooldowns or {}
    DS.db.recruitCooldowns[zKey] = {
        officer = DS.player.name,
        ts = now,
        cdSec = cdSec,
        channel = chanName ~= "" and chanName or pref,
    }
    DS.Comm.SendGuild("RECRUIT_CD", {
        zKey,
        DS.player.name,
        tostring(now),
        tostring(cdSec),
        chanName ~= "" and chanName or pref,
    })
    DS.Print("|cFF4ADE80" .. DS.T(
        "Anuncio de reclutamiento publicado en [" .. tostring(chanId) .. ". " .. (chanName ~= "" and chanName or pref) .. "] · Enfriamiento de oficiales: " .. cdMin .. " min.",
        "Recruitment message posted in [" .. tostring(chanId) .. ". " .. (chanName ~= "" and chanName or pref) .. "] · Shared officer cooldown: " .. cdMin .. " min."
    ) .. "|r")
    DS.FireCallback("COMMAND_UPDATED")
    return true, chanId, chanName
end

DS.Comm.Register("RECRUIT_CD", function(fields, sender)
    if not DS.IsMember() or not DS.db or DS.IsSamePlayer(sender, DS.player.name) then return end
    local zKey = DS.SafeStr(fields[1], "")
    if zKey == "" then return end
    local officer = DS.NormalizeName(fields[2] or sender)
    local ts = tonumber(fields[3]) or DS.Now()
    local cdSec = math.max(60, tonumber(fields[4]) or 900)
    local chan = DS.SafeStr(fields[5], "")
    DS.db.recruitCooldowns = DS.db.recruitCooldowns or {}
    DS.db.recruitCooldowns[zKey] = {
        officer = officer,
        ts = ts,
        cdSec = cdSec,
        channel = chan,
    }
    DS.FireCallback("COMMAND_UPDATED")
end)

-- Floating helper bar on WoW's Mailbox (Officer Discord Welcome Queue | Hunter 30% Tithe | External Outbox)
local mailHelperBar = nil
local function UpdateMailboxHelperBar()
    if not (_G.MailFrame and _G.MailFrame:IsShown()) then
        if mailHelperBar then mailHelperBar:Hide() end
        return
    end
    if not DS.db then
        if mailHelperBar then mailHelperBar:Hide() end
        return
    end

    local isCmdWelcome = DS.IsCommand() and DS.db.welcomeOutbox and #DS.db.welcomeOutbox > 0
    local pendingTithes, totalTitheGold = {}, 0
    if DS.IsMember() and DS.Bounties and DS.Bounties.GetPendingTithesForHunter then
        pendingTithes, totalTitheGold = DS.Bounties.GetPendingTithesForHunter(DS.player.name)
    end
    local isMemberTithe = (not isCmdWelcome) and DS.IsMember() and #pendingTithes > 0
    local isExtOutbox = (not DS.IsMember()) and DS.db.outbox and #DS.db.outbox > 0
    if not isCmdWelcome and not isMemberTithe and not isExtOutbox then
        if mailHelperBar then mailHelperBar:Hide() end
        return
    end

    if not mailHelperBar and DS.UI and DS.UI.CreatePanel then
        mailHelperBar = DS.UI.CreatePanel("DreadSyndicateMailHelperBar", _G.MailFrame, 352, 42, DS.COLORS.OBSIDIAN_CARD, DS.COLORS.GOLD, 1)
        mailHelperBar:SetPoint("BOTTOMLEFT", _G.MailFrame, "TOPLEFT", 0, 4)
        mailHelperBar.lbl = DS.UI.CreateLabel(mailHelperBar, "", 10, DS.COLORS.GOLD_BRIGHT, "LEFT")
        mailHelperBar.lbl:SetPoint("LEFT", 10, 0)
        mailHelperBar.lbl:SetWidth(202)
        mailHelperBar.btn = DS.UI.CreateButton(mailHelperBar, DS.T("Rellenar Correo", "Fill Mail"), 130, 26, "crimson", function()
            if mailHelperBar._mode == "WELCOME" then
                local ok, dest = DS.Command.FillWelcomeMailFromQueue()
                if ok then
                    DS.Print(DS.T(
                        "Correo con invitación a Discord rellenado para " .. dest .. " — pulsa 'Enviar' en el buzón.",
                        "Discord welcome mail pre-filled for " .. dest .. " — click 'Send' in the mailbox."
                    ))
                end
            elseif mailHelperBar._mode == "TITHE" then
                local ok, dest, gAmt = DS.Command.FillTreasuryTitheMail()
                if ok then
                    DS.Print(DS.T(
                        "Diezmo del 30% (" .. tostring(gAmt) .. "g) preparado para " .. dest .. " — revisa el oro y pulsa 'Enviar'.",
                        "30% Treasury tithe (" .. tostring(gAmt) .. "g) prepared for " .. dest .. " — verify gold and click 'Send'."
                    ))
                end
            else
                local ok, dest = DS.Command.FillMailboxFromOutbox()
                if ok then
                    DS.Print(DS.T(
                        "Correo rellenado para " .. dest .. ". Pulsa 'Enviar' en el buzón para entregarlo offline.",
                        "Mail pre-filled for " .. dest .. ". Click 'Send' in the mailbox for guaranteed offline delivery."
                    ))
                end
            end
        end)
        mailHelperBar.btn:SetPoint("RIGHT", -8, 0)
    end

    if mailHelperBar then
        if isCmdWelcome then
            mailHelperBar._mode = "WELCOME"
            local n = #DS.db.welcomeOutbox
            local top = DS.db.welcomeOutbox[1]
            local dest = (top and top.recipient) or "Recluta"
            DS.UI.ApplyBackdrop(mailHelperBar, DS.COLORS.OBSIDIAN_CARD, DS.COLORS.DISCORD, 1)
            mailHelperBar.btn._baseBg = DS.COLORS.DISCORD_BG
            mailHelperBar.btn._baseBd = DS.COLORS.DISCORD
            DS.UI.ApplyBackdrop(mailHelperBar.btn, DS.COLORS.DISCORD_BG, DS.COLORS.DISCORD, 1)
            if mailHelperBar.btn.SetLabel then
                mailHelperBar.btn:SetLabel(DS.T("Rellenar Discord", "Fill Discord"))
            end
            mailHelperBar.lbl:SetText(string.format("DS (%d) · Discord -> %s", n, dest))
        elseif isMemberTithe then
            mailHelperBar._mode = "TITHE"
            local top = pendingTithes[1]
            local dest = (DS.db.config and DS.db.config.treasurer) or "Indulgencio Diezmos"
            DS.UI.ApplyBackdrop(mailHelperBar, DS.COLORS.OBSIDIAN_CARD, DS.COLORS.GOLD, 1)
            mailHelperBar.btn._baseBg = DS.COLORS.CRIMSON
            mailHelperBar.btn._baseBd = DS.COLORS.GOLD_BRIGHT
            DS.UI.ApplyBackdrop(mailHelperBar.btn, DS.COLORS.CRIMSON, DS.COLORS.GOLD_BRIGHT, 1)
            if mailHelperBar.btn.SetLabel then
                mailHelperBar.btn:SetLabel(DS.T("Preparar 30%", "Prepare 30%"))
            end
            mailHelperBar.lbl:SetText(string.format("DS (%d) · %dg -> %s", #pendingTithes, tonumber(top.treasuryGold) or totalTitheGold, dest))
        else
            mailHelperBar._mode = "OUTBOX"
            local n = #DS.db.outbox
            local top = DS.db.outbox[1]
            local dest = (top and top.dest) or "Discarded Namtar"
            local kindLbl = (top and top.kind == "HIRE")
                and DS.T("Contrato", "Contract")
                or  DS.T("Postulación", "Application")
            DS.UI.ApplyBackdrop(mailHelperBar, DS.COLORS.OBSIDIAN_CARD, DS.COLORS.GOLD, 1)
            mailHelperBar.btn._baseBg = DS.COLORS.CRIMSON
            mailHelperBar.btn._baseBd = DS.COLORS.CRIMSON_BRIGHT
            DS.UI.ApplyBackdrop(mailHelperBar.btn, DS.COLORS.CRIMSON, DS.COLORS.CRIMSON_BRIGHT, 1)
            if mailHelperBar.btn.SetLabel then
                mailHelperBar.btn:SetLabel(DS.T("Rellenar Correo", "Fill Mail"))
            end
            mailHelperBar.lbl:SetText(string.format("%s (%d) · %s -> %s", "DS", n, kindLbl, dest))
        end
        mailHelperBar:Show()
    end
end

DS.RegisterCallback("OUTBOX_UPDATED", UpdateMailboxHelperBar)
DS.RegisterCallback("BOUNTIES_UPDATED", UpdateMailboxHelperBar)

DS.RegisterCallback("LANG_CHANGED", function()
    UpdateMailboxHelperBar()
    if not (_G.MailFrame and _G.MailFrame:IsShown()) or not DS.db then return end
    local curSubj = ""
    if _G.SendMailSubjectEditBox and _G.SendMailSubjectEditBox.GetText then
        local ok, txt = pcall(_G.SendMailSubjectEditBox.GetText, _G.SendMailSubjectEditBox)
        if ok then curSubj = DS.SafeStr(txt, "") end
    end
    if curSubj:sub(1, 12) == "[DS-WELCOME]" and DS.IsCommand() and DS.db.welcomeOutbox and #DS.db.welcomeOutbox > 0 then
        local targetId = nil
        for i = 1, #DS.db.welcomeOutbox do
            if DS.db.welcomeOutbox[i].mailFilled then targetId = DS.db.welcomeOutbox[i].id; break end
        end
        DS.Command.FillWelcomeMailFromQueue(targetId)
    elseif curSubj:sub(1, 8) == "[DS-TAX]" and preparedTitheMail and preparedTitheMail.bountyId then
        DS.Command.FillTreasuryTitheMail(preparedTitheMail.bountyId)
    elseif (curSubj:sub(1, 10) == "[DS-APPLY]" or curSubj:sub(1, 9) == "[DS-HIRE]")
        and not DS.IsMember() and DS.db.outbox and #DS.db.outbox > 0 then
        local targetId = nil
        for i = 1, #DS.db.outbox do
            if DS.db.outbox[i].mailFilled then targetId = DS.db.outbox[i].id; break end
        end
        DS.Command.FillMailboxFromOutbox(targetId)
    end
end)

local mailFrameEvt = _G.CreateFrame("Frame")
mailFrameEvt:RegisterEvent("MAIL_SHOW")
mailFrameEvt:RegisterEvent("MAIL_INBOX_UPDATE")
mailFrameEvt:RegisterEvent("MAIL_CLOSED")
mailFrameEvt:SetScript("OnEvent", function(_, event)
    if event == "MAIL_CLOSED" then
        mailClosedExplicitly = true
        mailBodyRetries = {}
        mailDeleteAttempts = {}
        mailReadSettled = {}
        mailInFlightKey = nil
        mailAttachmentWarned = {}
        preparedTitheMail = nil
        observedTaxInbox = {}
        if mailHelperBar then mailHelperBar:Hide() end
        return
    end
    mailClosedExplicitly = false
    if DS.IsCommand() then
        DS.Command.ScanMailboxForPortalItems()
    elseif not DS.IsMember() then
        DS.Command.ScanMailboxForWelcomeMail()
    end
    if DS.Command.IsTreasurerOrCommand() then
        DS.Command.ScanMailboxForTreasuryPayments()
    end
    UpdateMailboxHelperBar()
end)

-- Remove mail-filled outbox / welcomeOutbox / [DS-TAX] item once player actually clicks WoW's SendMail
if _G.hooksecurefunc then
    pcall(_G.hooksecurefunc, "SetSendMailMoney", function(copper)
        if tonumber(copper) then
            lastSetSendMailCopper = tonumber(copper)
        end
    end)

    pcall(_G.hooksecurefunc, "SendMail", function(recipient, subject)
        if not DS.db then return end
        local subj = DS.SafeStr(subject, "")

        if subj:sub(1, 8) == "[DS-TAX]" and DS.Bounties and DS.Bounties.SetTitheStatus then
            local treasurer = (DS.db.config and DS.db.config.treasurer) or "Indulgencio Diezmos"
            local recClean = DS.NormalizeName(recipient or "")
            if preparedTitheMail and preparedTitheMail.bountyId and DS.IsSamePlayer(recClean, treasurer) then
                local sentCopper = GetCurrentSendMailCopper()
                lastSetSendMailCopper = nil
                if sentCopper >= (preparedTitheMail.copper or 10000) then
                    local bId = preparedTitheMail.bountyId
                    local gAmt = preparedTitheMail.gold or 0
                    preparedTitheMail = nil
                    DS.Bounties.SetTitheStatus(bId, "SENT", "MAIL", DS.player.name)
                    UpdateMailboxHelperBar()
                    DS.Print("|cFF4ADE80" .. DS.T(
                        "¡Diezmo del 30% (" .. tostring(gAmt) .. "g) enviado por correo a " .. treasurer .. "!",
                        "30% Treasury tithe (" .. tostring(gAmt) .. "g) mailed to " .. treasurer .. "!"
                    ) .. "|r")
                end
            else
                lastSetSendMailCopper = nil
            end
            return
        end
        lastSetSendMailCopper = nil

        if subj:sub(1, 12) == "[DS-WELCOME]" and DS.db.welcomeOutbox and #DS.db.welcomeOutbox > 0 then
            for i = #DS.db.welcomeOutbox, 1, -1 do
                local w = DS.db.welcomeOutbox[i]
                if w.mailFilled or (recipient and recipient ~= "" and DS.IsSamePlayer(w.recipient, recipient)) then
                    local sentId = w.id
                    local recName = DS.NormalizeName(recipient or w.recipient or "")
                    table.remove(DS.db.welcomeOutbox, i)
                    if DS.db.applications then
                        for j = 1, #DS.db.applications do
                            local a = DS.db.applications[j]
                            if (sentId and a.id == sentId) or (recName ~= "" and a.kind == "APPLY" and DS.IsSamePlayer(a.sender, recName)) then
                                a.discordMailedAt = DS.Now()
                                a.unread = false
                            end
                        end
                    end
                    DS.FireCallback("OUTBOX_UPDATED")
                    DS.FireCallback("COMMAND_UPDATED")
                    UpdateMailboxHelperBar()
                    DS.Print(DS.T(
                        "¡Invitación a Discord enviada por correo a " .. recName .. "!",
                        "Discord invite mailed to " .. recName .. "!"
                    ))
                    break
                end
            end
            return
        end

        if not DS.db.outbox or #DS.db.outbox == 0 then return end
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
                    elseif isApply and DS.char and DS.char.lastApplication and DS.char.lastApplication.id == sentId then
                        if DS.char.lastApplication.status == "QUEUED" then
                            DS.char.lastApplication.status = "MAILED"
                            if recipient and recipient ~= "" then
                                DS.char.lastApplication.officer = DS.NormalizeName(recipient)
                            end
                        end
                    end
                    DS.FireCallback("OUTBOX_UPDATED")
                    DS.FireCallback("COMMAND_UPDATED")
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

-- ============================================================================
-- Leader / Command Automatic On-Screen Login Inbox Alert
-- ============================================================================

local loginAlertShown = false
local loginAlertDeferredCombat = false
local lastAlertedTotal = 0
local didCommandCatchupReq = false
local loginReadyAt = 0

function DS.Command.CheckLeaderLoginAlert(force)
    if not DS.db or not DS.IsCommand() then return false end
    if loginAlertShown and not force then return false end

    local inCombat = _G.InCombatLockdown and DS.SafeBool(_G.InCombatLockdown(), false) or false
    if inCombat then
        loginAlertDeferredCombat = true
        return false
    end
    loginAlertDeferredCombat = false

    local sum = DS.Command.GetInboxSummary()
    if sum.totalPending <= 0 and not sum.hasNewWoWMail then
        return false
    end
    if loginAlertShown and force and sum.totalPending <= lastAlertedTotal then
        return false
    end

    loginAlertShown = true
    lastAlertedTotal = sum.totalPending

    if sum.totalPending > 0 then
        local parts = {}
        if sum.pendingApplies > 0 then
            parts[#parts + 1] = sum.pendingApplies .. " " .. (sum.pendingApplies == 1
                and DS.T("postulación", "application")
                or  DS.T("postulaciones", "applications"))
        end
        if sum.pendingHires > 0 then
            parts[#parts + 1] = sum.pendingHires .. " " .. (sum.pendingHires == 1
                and DS.T("contrato", "contract")
                or  DS.T("contratos", "contracts"))
        end
        if sum.unreadGM > 0 then
            parts[#parts + 1] = sum.unreadGM .. " " .. DS.T("buzón GM", "GM vault")
        end
        local summaryTitle = table.concat(parts, "  ·  ")
        local subLine = sum.hasNewWoWMail
            and DS.T("Además tienes correo nuevo en el buzón de WoW", "Plus unread mail waiting in your WoW mailbox")
            or  DS.T("Pendientes de revisar en tu Bandeja de Líder", "Waiting for review in your Leader Inbox")
        local targetSub = (sum.pendingApplies == 0 and sum.pendingHires == 0 and sum.unreadGM > 0) and "GM_VAULT" or "INBOX"

        if DS.db.config and DS.db.config.playSounds and _G.PlaySound then
            pcall(_G.PlaySound, 8959, "Master")
        end
        DS.Print("|cFFF0C759" .. DS.T("Bandeja de Líder: ", "Leader Inbox: ") .. "|r" .. summaryTitle)
        if DS.Overlays and DS.Overlays.ShowBanner then
            DS.Overlays.ShowBanner(
                DS.T("BANDEJA DE LÍDER · NOTIFICACIONES", "LEADER INBOX · NOTIFICATIONS"),
                summaryTitle,
                subLine,
                DS.COLORS.GOLD_BRIGHT,
                DS.T("Abrir Bandeja", "Open Inbox"),
                function() DS.FireCallback("OPEN_COMMAND_INBOX", targetSub) end,
                nil, nil, 12.0
            )
        end
        return true
    elseif sum.hasNewWoWMail then
        if DS.Overlays and DS.Overlays.ShowBanner then
            DS.Overlays.ShowBanner(
                DS.T("CORREO NUEVO DETECTADO", "NEW WOW MAIL DETECTED"),
                DS.T("Tienes correo sin leer en tu buzón", "You have unread mail at the mailbox"),
                DS.T("Si hay postulaciones o contratos offline se importarán solos.", "Offline applications & contracts auto-import on open."),
                DS.COLORS.GOLD,
                nil, nil, nil, nil, 9.0
            )
        end
        return true
    end
    return false
end

local loginCombatEvt = _G.CreateFrame("Frame")
loginCombatEvt:RegisterEvent("PLAYER_REGEN_ENABLED")
loginCombatEvt:SetScript("OnEvent", function()
    if loginAlertDeferredCombat then
        DS.Command.CheckLeaderLoginAlert(true)
    end
end)

-- Live on-screen banner for GM install/oath notifications that arrive after initial login window
DS.RegisterCallback("GM_VAULT_ALERT", function(info)
    if not DS.IsGM() or not info then return end
    if loginReadyAt == 0 or (DS.Now() - loginReadyAt) < 8 then
        -- Let the consolidated 3.5s/5s login alert cover startup notifications
        if DS.Command.CheckLeaderLoginAlert then
            if _G.C_Timer and _G.C_Timer.After then
                _G.C_Timer.After(1.0, function() DS.Command.CheckLeaderLoginAlert(true) end)
            end
        end
        return
    end
    if DS.Overlays and DS.Overlays.ShowBanner then
        DS.Overlays.ShowBanner(
            DS.T("BUZÓN GM · NUEVO AVISO", "GM VAULT · NEW ALERT"),
            info.title or "Dread Syndicate",
            info.body or "",
            DS.COLORS.GOLD_BRIGHT,
            DS.T("Abrir Buzón GM", "Open GM Vault"),
            function() DS.FireCallback("OPEN_COMMAND_INBOX", "GM_VAULT") end,
            nil, nil, 9.0
        )
    end
end)

local function ScheduleCommandLoginChecks()
    if not DS.IsCommand() then return end
    DS.Command.ProcessAccountOutbox()
    if not didCommandCatchupReq then
        didCommandCatchupReq = true
        if _G.C_Timer and _G.C_Timer.After then
            _G.C_Timer.After(3.2, function()
                DS.Command.CheckLeaderLoginAlert(false)
            end)
            _G.C_Timer.After(4.2, function()
                if DS.IsCommand() then
                    DS.Comm.SendGuild("PORTAL_CATCHUP_REQ", { DS.VERSION }, 15)
                end
            end)
        else
            DS.Command.CheckLeaderLoginAlert(false)
        end
    end
end

local outboxTickerStarted = false

DS.RegisterCallback("CORE_LOGIN", function()
    loginReadyAt = DS.Now()
    InstallOfflineWhisperFilter()
    if DS.IsMember() then
        DS.Command.SyncKnownOfficersFromRoster()
    end
    if DS.IsCommand() then
        ScheduleCommandLoginChecks()
    elseif not DS.IsMember() then
        if _G.C_Timer and _G.C_Timer.After then
            _G.C_Timer.After(2.0, function() DS.Command.ProcessAccountWelcomeOutbox() end)
        else
            DS.Command.ProcessAccountWelcomeOutbox()
        end
        if not outboxTickerStarted then
            outboxTickerStarted = true
            if _G.C_Timer and _G.C_Timer.After then
                _G.C_Timer.After(6, function() DS.Command.RetryOutbox() end)
            end
            if _G.C_Timer and _G.C_Timer.NewTicker then
                _G.C_Timer.NewTicker(180, function() DS.Command.RetryOutbox() end)
            end
        end
    end
end)

DS.RegisterCallback("ROSTER_UPDATED", function()
    if DS.IsMember() then
        DS.Command.SyncKnownOfficersFromRoster()
    end
    if DS.IsCommand() then
        ScheduleCommandLoginChecks()
    end
end)

DS.RegisterCallback("PLAYER_INFO_UPDATED", function()
    if DS.IsCommand() then
        ScheduleCommandLoginChecks()
    end
end)
