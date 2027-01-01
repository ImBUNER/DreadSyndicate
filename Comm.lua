-- DreadSyndicate: Secret-Safe Addon Network Layer (GUILD & WHISPER, chunking, audit)

local _, DS = ...
DS.Comm = {}

local handlers = {}
local chunkBuffer = {}
local lastSent = {}
local MAX_PAYLOAD = 225

local function EscapeField(val)
    local s = DS.SafeStr(val, "")
    s = s:gsub("%%", "%%P")
    s = s:gsub("|", "%%B")
    s = s:gsub("\n", "%%N")
    s = s:gsub("\r", "")
    return s
end

local function UnescapeField(s)
    s = DS.SafeStr(s, "")
    s = s:gsub("%%N", "\n")
    s = s:gsub("%%B", "|")
    s = s:gsub("%%P", "%%")
    return s
end

function DS.Comm.Serialize(opcode, fields)
    local parts = { EscapeField(opcode) }
    if fields then
        for i = 1, #fields do
            parts[#parts + 1] = EscapeField(fields[i])
        end
    end
    return table.concat(parts, "|")
end

function DS.Comm.Deserialize(msg)
    msg = DS.SafeStr(msg, "")
    if msg == "" then return nil, {} end
    local parts = {}
    local start = 1
    while true do
        local sep = msg:find("|", start, true)
        if not sep then
            parts[#parts + 1] = UnescapeField(msg:sub(start))
            break
        end
        parts[#parts + 1] = UnescapeField(msg:sub(start, sep - 1))
        start = sep + 1
    end
    local opcode = parts[1]
    local fields = {}
    for i = 2, #parts do
        fields[#fields + 1] = parts[i]
    end
    return opcode, fields
end

function DS.Comm.Register(opcode, fn)
    handlers[opcode] = fn
end

local function RawSend(text, channel, target)
    -- Double-guard against Secret Values before calling SendAddonMessage
    text = DS.SafeStr(text, "")
    channel = DS.SafeStr(channel, "GUILD")
    if text == "" then return false end
    if channel == "GUILD" and not DS.IsMember() then return false end

    local sendFn = (_G.C_ChatInfo and _G.C_ChatInfo.SendAddonMessage) or _G.SendAddonMessage
    if not sendFn then return false end

    if channel == "WHISPER" then
        target = DS.NormalizeName(DS.SafeStr(target, ""))
        if target == "" then return false end
        local ok = pcall(sendFn, DS.PREFIX, text, "WHISPER", target)
        return ok
    else
        local ok = pcall(sendFn, DS.PREFIX, text, channel)
        return ok
    end
end

function DS.Comm.Send(opcode, fields, channel, target, cooldownSec)
    channel = channel or "GUILD"
    if cooldownSec and cooldownSec > 0 then
        local key = opcode .. ":" .. channel .. ":" .. DS.SafeStr(target, "")
        local now = DS.Now()
        if lastSent[key] and (now - lastSent[key]) < cooldownSec then
            return false
        end
        lastSent[key] = now
    end

    local body = DS.Comm.Serialize(opcode, fields)
    if #body <= MAX_PAYLOAD then
        return RawSend("S|" .. body, channel, target)
    end

    -- Multi-part chunking for large payloads (e.g. broadcasts, bug reports, contracts)
    local msgId = tostring(DS.Now() % 100000) .. tostring(math.random(10, 99))
    local chunkSize = MAX_PAYLOAD - 24
    local total = math.ceil(#body / chunkSize)
    for idx = 1, total do
        local slice = body:sub((idx - 1) * chunkSize + 1, idx * chunkSize)
        local packet = string.format("M|%s|%d|%d|%s", msgId, idx, total, slice)
        RawSend(packet, channel, target)
    end
    return true
end

function DS.Comm.SendGuild(opcode, fields, cooldownSec)
    return DS.Comm.Send(opcode, fields, "GUILD", nil, cooldownSec)
end

function DS.Comm.SendWhisper(target, opcode, fields, cooldownSec)
    return DS.Comm.Send(opcode, fields, "WHISPER", target, cooldownSec)
end

local function DispatchDecoded(payload, channel, sender)
    local opcode, fields = DS.Comm.Deserialize(payload)
    if not opcode then return end
    local fn = handlers[opcode]
    if fn then
        local ok, err = pcall(fn, fields, sender, channel)
        if not ok then
            DS.Debug("Comm handler error [" .. tostring(opcode) .. "]: " .. tostring(err))
        end
    end
end

local function OnAddonMessage(prefix, message, channel, sender)
    if DS.SafeStr(prefix, "") ~= DS.PREFIX then return end
    local raw = DS.SafeStr(message, "")
    local cleanSender = DS.NormalizeName(DS.SafeStr(sender, ""))
    local cleanChan = DS.SafeStr(channel, "")
    if raw == "" or cleanSender == "" then return end

    local kind = raw:sub(1, 2)
    if kind == "S|" then
        DispatchDecoded(raw:sub(3), cleanChan, cleanSender)
    elseif kind == "M|" then
        local msgId, idxStr, totalStr, slice = raw:match("^M|([^|]+)|(%d+)|(%d+)|(.*)$")
        local idx, total = tonumber(idxStr), tonumber(totalStr)
        if not msgId or not idx or not total or total > 20 then return end
        local key = cleanSender .. ":" .. msgId
        if not chunkBuffer[key] then
            chunkBuffer[key] = { parts = {}, count = 0, total = total, ts = DS.Now() }
        end
        local buf = chunkBuffer[key]
        if not buf.parts[idx] then
            buf.parts[idx] = slice
            buf.count = buf.count + 1
        end
        if buf.count >= buf.total then
            local full = table.concat(buf.parts, "")
            chunkBuffer[key] = nil
            DispatchDecoded(full, cleanChan, cleanSender)
        end
    end
end

-- ============================================================================
-- Addon Audit, Version Handshake & GM-Only Install / Offline Catch-Up Tracker
-- ============================================================================

local function PlayGMChime()
    if DS.db and DS.db.config and DS.db.config.playSounds and _G.PlaySound then
        pcall(_G.PlaySound, 8959, "Master")
    end
end

function DS.Comm.NotifyGMInstall(rec, ver, oathSigned, relayedBy)
    if not DS.IsGM() or not DS.db or not rec then return false end
    if DS.IsSamePlayer(rec.name, DS.player.name) then return false end
    ver = DS.Trim(DS.SafeStr(ver, ""))
    if ver == "" then return false end

    local notifiedInstall = false
    local rName = DS.GetRankInfo(rec.rankLvl).name

    if not rec.gmInstallNotified then
        rec.gmInstallNotified = true
        rec.firstAddonSeenAt = rec.firstAddonSeenAt or DS.Now()
        if oathSigned then
            rec.oathSigned = true
            rec.gmOathNotified = true
        end

        local oathNote = oathSigned and DS.T(" · Pacto de Sangre sellado", " · Blood Oath sealed") or ""
        local viaNote = relayedBy
            and DS.T(" mientras estabas offline (vía " .. relayedBy .. ")", " while you were offline (via " .. relayedBy .. ")")
            or ""
        local msgText = DS.T(
            rec.name .. " ha instalado DreadSyndicate (v" .. ver .. ")" .. viaNote .. oathNote .. ".",
            rec.name .. " installed DreadSyndicate (v" .. ver .. ")" .. viaNote .. oathNote .. "."
        )

        DS.db.gmInbox = DS.db.gmInbox or {}
        table.insert(DS.db.gmInbox, 1, {
            id = DS.GenID("INST"),
            category = "INSTALL",
            sender = rec.name,
            senderRank = rec.rankLvl or 7,
            text = msgText,
            diag = string.format("v%s | %s%s", ver, rName, oathNote),
            status = "NEW",
            archived = false,
            gmNote = "",
            ts = DS.Now(),
        })

        DS.Print("|cFFC49B3E[GM]|r " .. msgText .. DS.T(" (guardado en Buzón GM)", " (saved in GM Vault)"))
        PlayGMChime()
        DS.FireCallback("COMMAND_UPDATED")
        DS.FireCallback("GM_VAULT_ALERT", { title = rec.name, body = msgText })
        notifiedInstall = true
    elseif oathSigned and not rec.gmOathNotified then
        rec.oathSigned = true
        rec.gmOathNotified = true
        local msgText = DS.T(
            rec.name .. " ha sellado el Pacto de Sangre (v" .. ver .. ").",
            rec.name .. " sealed the Blood Oath (v" .. ver .. ")."
        )
        DS.db.gmInbox = DS.db.gmInbox or {}
        table.insert(DS.db.gmInbox, 1, {
            id = DS.GenID("OATH"),
            category = "OATH",
            sender = rec.name,
            senderRank = rec.rankLvl or 7,
            text = msgText,
            diag = string.format("v%s | %s", ver, rName),
            status = "NEW",
            archived = false,
            gmNote = "",
            ts = DS.Now(),
        })
        DS.Print("|cFFC49B3E[GM]|r " .. msgText)
        PlayGMChime()
        DS.FireCallback("COMMAND_UPDATED")
        DS.FireCallback("GM_VAULT_ALERT", { title = rec.name, body = msgText })
    end

    return notifiedInstall
end

DS.Comm.Register("AUD_REQ", function(fields, sender, channel)
    if not DS.IsMember() then return end
    local inInst, instType = false, "none"
    if _G.IsInInstance then
        local a, b = _G.IsInInstance()
        inInst = DS.SafeBool(a, false)
        instType = DS.SafeStr(b, "none")
    end
    local mapID, x, y = DS.Data.GetCurrentPlayerLocation()
    local oathFlag = (DS.char and DS.char.oathSigned) and "1" or "0"
    DS.Comm.SendGuild("AUD_ACK", {
        DS.VERSION,
        tostring(DS.player.rankLvl),
        tostring(DS.player.level),
        DS.player.class,
        inInst and DS.SafeStr(instType, "inst") or "none",
        tostring(DS.player.layerID or 0),
        tostring(mapID),
        tostring(x),
        tostring(y),
        oathFlag,
    })
end)

DS.Comm.lastAuditAt = 0

DS.Comm.Register("AUD_ACK", function(fields, sender, channel)
    if not DS.db then return end
    local ver = DS.Trim(DS.SafeStr(fields[1], ""))
    local rLvl = tonumber(fields[2])
    local lvl = tonumber(fields[3])
    local cls = fields[4] or ""
    local inst = fields[5] or "none"
    local layer = tonumber(fields[6]) or 0
    local mapID = tonumber(fields[7]) or 0
    local oathSigned = (fields[10] == "1")

    local rec = DS.EnsureMemberRecord(sender, cls, lvl, rLvl)
    if rec then
        if ver ~= "" then rec.version = ver end
        rec.online = true
        rec.lastSeen = DS.Now()
        rec.lastAuditAck = DS.Now()
        rec.inInstance = inst ~= "none"
        rec.layerID = layer > 0 and layer or rec.layerID
        if oathSigned then rec.oathSigned = true end
        if mapID > 0 and DS.CanSeeOnMap(DS.player.rankLvl, rec.rankLvl) then
            rec.zoneID = mapID
        end
        DS.Comm.NotifyGMInstall(rec, ver, oathSigned, nil)
    end
    DS.FireCallback("AUDIT_UPDATED", sender)
end)

DS.Comm.Register("OATH_ACK", function(fields, sender)
    if not DS.db then return end
    local ver = DS.Trim(DS.SafeStr(fields[1], ""))
    local rLvl = tonumber(fields[2])
    local lvl = tonumber(fields[3])
    local cls = fields[4] or ""
    local rec = DS.EnsureMemberRecord(sender, cls, lvl, rLvl)
    if rec then
        if ver ~= "" then rec.version = ver end
        rec.oathSigned = true
        rec.online = true
        rec.lastSeen = DS.Now()
        DS.Comm.NotifyGMInstall(rec, rec.version ~= "" and rec.version or ver, true, nil)
    end
    DS.FireCallback("AUDIT_UPDATED", sender)
end)

-- Offline catch-up relay: when GM logs in, online guildmates silently share observed addon installs
DS.Comm.Register("GM_SYNC_REQ", function(fields, sender)
    if not DS.IsMember() or not DS.db or DS.IsSamePlayer(sender, DS.player.name) then return end
    local entries = {}
    for name, rec in pairs(DS.db.members or {}) do
        local v = DS.Trim(DS.SafeStr(rec.version, ""))
        if v ~= "" and not DS.IsSamePlayer(name, sender) then
            entries[#entries + 1] = string.format("%s~%s~%s~%d", name, v, rec.oathSigned and "1" or "0", rec.rankLvl or 7)
            if #entries >= 25 then break end
        end
    end
    if #entries > 0 then
        DS.Comm.SendWhisper(sender, "GM_SYNC_RES", { table.concat(entries, ";") }, 10)
    end
end)

DS.Comm.Register("GM_SYNC_RES", function(fields, sender)
    if not DS.IsGM() or not DS.db then return end
    local blob = DS.SafeStr(fields[1], "")
    if blob == "" then return end
    for token in blob:gmatch("[^;]+") do
        local name, ver, oathStr, rStr = token:match("^([^~]+)~([^~]+)~([01])~(%d+)$")
        if name and ver and ver ~= "" then
            local rec = DS.EnsureMemberRecord(name, nil, nil, tonumber(rStr))
            if rec then
                if rec.version == "" or DS.CompareVersions(ver, rec.version) > 0 then
                    rec.version = ver
                end
                local oathSigned = (oathStr == "1")
                if oathSigned then rec.oathSigned = true end
                DS.Comm.NotifyGMInstall(rec, ver, oathSigned, sender)
            end
        end
    end
    DS.FireCallback("AUDIT_UPDATED", sender)
end)

function DS.Comm.RequestAudit()
    if not DS.IsCommand() then return false end
    DS.Comm.lastAuditAt = DS.Now()
    if DS.RequestGuildRoster then DS.RequestGuildRoster() end
    if DS.db and DS.db.members and DS.db.members[DS.player.name] then
        DS.db.members[DS.player.name].version = DS.VERSION
        DS.db.members[DS.player.name].lastAuditAck = DS.Comm.lastAuditAt
    end
    local ok = DS.Comm.SendGuild("AUD_REQ", { DS.VERSION }, 5)
    DS.FireCallback("AUDIT_UPDATED", DS.player.name)
    return ok
end

-- Event frame registration
local commFrame = _G.CreateFrame("Frame", "DreadSyndicateCommFrame")
commFrame:RegisterEvent("CHAT_MSG_ADDON")
commFrame:SetScript("OnEvent", function(_, event, prefix, msg, channel, sender)
    if event == "CHAT_MSG_ADDON" then
        OnAddonMessage(prefix, msg, channel, sender)
    end
end)

local didMemberAnnounce = false
local didGMCatchup = false

local function TryMemberLoginSync()
    if not DS.IsMember() then return end
    if not didMemberAnnounce then
        didMemberAnnounce = true
        local mapID, x, y = DS.Data.GetCurrentPlayerLocation()
        local oathFlag = (DS.char and DS.char.oathSigned) and "1" or "0"
        DS.Comm.SendGuild("AUD_ACK", {
            DS.VERSION,
            tostring(DS.player.rankLvl),
            tostring(DS.player.level),
            DS.player.class,
            "none",
            tostring(DS.player.layerID or 0),
            tostring(mapID),
            tostring(x),
            tostring(y),
            oathFlag,
        }, 2)
    end
    if DS.IsGM() and not didGMCatchup then
        didGMCatchup = true
        if _G.C_Timer and _G.C_Timer.After then
            _G.C_Timer.After(4, function()
                if DS.IsGM() then
                    DS.Comm.SendGuild("AUD_REQ", { DS.VERSION }, 5)
                    DS.Comm.SendGuild("GM_SYNC_REQ", { DS.VERSION }, 15)
                end
            end)
        end
    end
end

DS.RegisterCallback("CORE_LOGIN", function()
    if _G.C_ChatInfo and _G.C_ChatInfo.RegisterAddonMessagePrefix then
        pcall(_G.C_ChatInfo.RegisterAddonMessagePrefix, DS.PREFIX)
    elseif _G.RegisterAddonMessagePrefix then
        pcall(_G.RegisterAddonMessagePrefix, DS.PREFIX)
    end
    TryMemberLoginSync()
end)

DS.RegisterCallback("ROSTER_UPDATED", TryMemberLoginSync)
DS.RegisterCallback("PLAYER_INFO_UPDATED", TryMemberLoginSync)
