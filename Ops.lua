-- DreadSyndicate: Internal PvP Squad Finder (LFG) & Command Events / Tournaments
-- 100% ToS-safe: automatic matching/notifications, 1 real button click for InviteUnit.

local _, DS = ...
DS.Ops = {}

-- ============================================================================
-- Squad Finder (Slayer+ / Associate only; Prospects use silent BG queue button)
-- ============================================================================

function DS.Ops.CreateSquad(kind, title, maxSize, needRole, notes)
    if not DS.IsSlayerOrHigher() then return nil, "LOCKED" end
    local squad = {
        id = DS.GenID("SQD"),
        kind = kind or "BG_PREMADE", -- BG_PREMADE, WORLD_HUNT, PROSPECT_VOUCH
        title = DS.Trim(DS.SafeStr(title, "PvP Squad")),
        leader = DS.player.name,
        leaderRank = DS.player.rankLvl,
        maxSize = math.max(2, math.min(40, tonumber(maxSize) or 5)),
        needRole = needRole or "ANY",
        notes = DS.SafeStr(notes, ""),
        members = { { name = DS.player.name, class = DS.player.class, role = DS.char.quickQueue.role or "DPS", rankLvl = DS.player.rankLvl } },
        createdAt = DS.Now(),
    }
    table.insert(DS.db.squads, 1, squad)
    DS.Comm.SendGuild("SQD_ADD", {
        squad.id, squad.kind, squad.title, squad.leader, tostring(squad.leaderRank),
        tostring(squad.maxSize), squad.needRole, squad.notes, DS.player.class,
    })
    DS.FireCallback("OPS_UPDATED")
    return squad
end

function DS.Ops.JoinSquad(squadId, role)
    if not DS.IsSlayerOrHigher() then return false end
    role = role or (DS.char.quickQueue.role or "DPS")
    for i = 1, #DS.db.squads do
        local s = DS.db.squads[i]
        if s.id == squadId then
            for j = 1, #s.members do
                if s.members[j].name == DS.player.name then return false end
            end
            if #s.members >= s.maxSize then return false end
            table.insert(s.members, { name = DS.player.name, class = DS.player.class, role = role, rankLvl = DS.player.rankLvl })
            DS.Comm.SendGuild("SQD_JOIN", { s.id, DS.player.name, DS.player.class, role, tostring(DS.player.rankLvl) })
            DS.FireCallback("OPS_UPDATED")
            return true
        end
    end
    return false
end

function DS.Ops.CloseSquad(squadId)
    for i = #DS.db.squads, 1, -1 do
        local s = DS.db.squads[i]
        if s.id == squadId and (s.leader == DS.player.name or DS.IsCommand()) then
            table.remove(DS.db.squads, i)
            DS.Comm.SendGuild("SQD_DEL", { squadId })
            DS.FireCallback("OPS_UPDATED")
            return true
        end
    end
    return false
end

-- Real hardware-click invite helper (100% ToS-safe)
function DS.Ops.InvitePlayer(playerName)
    playerName = DS.NormalizeName(playerName)
    if playerName == "" or playerName == DS.player.name then return false end
    if _G.C_PartyInfo and _G.C_PartyInfo.InviteUnit then
        pcall(_G.C_PartyInfo.InviteUnit, playerName)
        return true
    elseif _G.InviteUnit then
        pcall(_G.InviteUnit, playerName)
        return true
    end
    return false
end

function DS.Ops.ToggleQuickQueue(role, autoAccept)
    if not DS.IsSlayerOrHigher() then return false end
    local q = DS.char.quickQueue
    if role then q.role = role end
    if autoAccept ~= nil then q.autoAccept = autoAccept and true or false end
    q.active = not q.active
    DS.FireCallback("OPS_UPDATED")
    return q.active
end

-- ============================================================================
-- Guild Events & Tournaments (Command Only: Dread Lord, Consul, Commander)
-- ============================================================================

function DS.Ops.CreateEvent(kind, title, whenText, prizeGold, description)
    if not DS.IsCommand() then return nil, "NO_PERM" end
    local ev = {
        id = DS.GenID("EVT"),
        kind = kind or "TOURNAMENT_1V1", -- TOURNAMENT_1V1, TOURNAMENT_2V2, MASS_HUNT, BG_NIGHT
        title = DS.Trim(DS.SafeStr(title, "Syndicate Event")),
        whenText = DS.Trim(DS.SafeStr(whenText, "Tonight 21:00 ST")),
        prizeGold = math.max(0, math.floor(tonumber(prizeGold) or 0)),
        description = DS.SafeStr(description, ""),
        author = DS.player.name,
        authorRank = DS.player.rankLvl,
        rsvp = { [DS.player.name] = "YES" },
        bracket = {},
        createdAt = DS.Now(),
        unread = false,
    }
    table.insert(DS.db.events, 1, ev)
    DS.Comm.SendGuild("EVT_ADD", {
        ev.id, ev.kind, ev.title, ev.whenText, tostring(ev.prizeGold),
        ev.description, ev.author, tostring(ev.authorRank),
    })
    DS.FireCallback("EVENT_ANNOUNCED", ev)
    DS.FireCallback("OPS_UPDATED")
    return ev
end

function DS.Ops.SetRSVP(eventId, status)
    if not DS.IsSlayerOrHigher() then return false end
    if status ~= "YES" and status ~= "MAYBE" and status ~= "NO" then return false end
    for i = 1, #DS.db.events do
        local ev = DS.db.events[i]
        if ev.id == eventId then
            ev.rsvp = ev.rsvp or {}
            ev.rsvp[DS.player.name] = status
            ev.unread = false
            DS.Comm.SendGuild("EVT_RSVP", { ev.id, DS.player.name, status })
            DS.FireCallback("OPS_UPDATED")
            return true
        end
    end
    return false
end

function DS.Ops.BuildBracket(eventId)
    if not DS.IsCommand() then return nil end
    for i = 1, #DS.db.events do
        local ev = DS.db.events[i]
        if ev.id == eventId then
            local players = {}
            for name, st in pairs(ev.rsvp or {}) do
                if st == "YES" then players[#players + 1] = name end
            end
            table.sort(players)
            local pairsList = {}
            for idx = 1, #players, 2 do
                pairsList[#pairsList + 1] = { p1 = players[idx], p2 = players[idx + 1] or "BYE", winner = nil }
            end
            ev.bracket = pairsList
            DS.FireCallback("OPS_UPDATED")
            return pairsList
        end
    end
    return nil
end

function DS.Ops.GetLatestUnreadEvent()
    if not DS.db then return nil end
    for i = 1, #DS.db.events do
        if DS.db.events[i].unread then return DS.db.events[i] end
    end
    return DS.db.events[1]
end

-- ============================================================================
-- Network Handlers + Opt-in Auto-Accept Guild Squad Invite
-- ============================================================================

DS.Comm.Register("SQD_ADD", function(fields, sender)
    if not DS.db or sender == DS.player.name then return end
    local sq = {
        id = fields[1],
        kind = fields[2] or "BG_PREMADE",
        title = fields[3] or "PvP Squad",
        leader = fields[4] or sender,
        leaderRank = tonumber(fields[5]) or 5,
        maxSize = tonumber(fields[6]) or 5,
        needRole = fields[7] or "ANY",
        notes = fields[8] or "",
        members = { { name = fields[4] or sender, class = fields[9] or "WARRIOR", role = "DPS", rankLvl = tonumber(fields[5]) or 5 } },
        createdAt = DS.Now(),
    }
    table.insert(DS.db.squads, 1, sq)
    -- Quick Queue match alert
    local q = DS.char and DS.char.quickQueue
    if q and q.active and (sq.needRole == "ANY" or sq.needRole == q.role) then
        DS.Print(DS.T(
            "Cola Rápida: nueva escuadra buscando " .. q.role .. " — " .. sq.title .. " (" .. sq.leader .. ")",
            "Quick Queue: new squad seeking " .. q.role .. " — " .. sq.title .. " (" .. sq.leader .. ")"
        ))
    end
    DS.FireCallback("OPS_UPDATED")
end)

DS.Comm.Register("SQD_JOIN", function(fields, sender)
    if not DS.db or sender == DS.player.name then return end
    local id, name, cls, role, rLvl = fields[1], fields[2] or sender, fields[3] or "WARRIOR", fields[4] or "DPS", tonumber(fields[5]) or 5
    for i = 1, #DS.db.squads do
        local s = DS.db.squads[i]
        if s.id == id then
            for j = 1, #s.members do
                if s.members[j].name == name then return end
            end
            table.insert(s.members, { name = name, class = cls, role = role, rankLvl = rLvl })
            DS.FireCallback("OPS_UPDATED")
            return
        end
    end
end)

DS.Comm.Register("SQD_DEL", function(fields)
    if not DS.db then return end
    for i = #DS.db.squads, 1, -1 do
        if DS.db.squads[i].id == fields[1] then
            table.remove(DS.db.squads, i)
            DS.FireCallback("OPS_UPDATED")
            return
        end
    end
end)

DS.Comm.Register("EVT_ADD", function(fields, sender)
    if not DS.db or sender == DS.player.name then return end
    local ev = {
        id = fields[1],
        kind = fields[2] or "MASS_HUNT",
        title = fields[3] or "Syndicate Event",
        whenText = fields[4] or "",
        prizeGold = tonumber(fields[5]) or 0,
        description = fields[6] or "",
        author = fields[7] or sender,
        authorRank = tonumber(fields[8]) or 0,
        rsvp = { [fields[7] or sender] = "YES" },
        bracket = {},
        createdAt = DS.Now(),
        unread = true,
    }
    table.insert(DS.db.events, 1, ev)
    table.insert(DS.db.pendingAlerts, { id = ev.id, kind = "EVENT", event = ev, ts = DS.Now() })
    DS.FireCallback("EVENT_ANNOUNCED", ev)
    DS.FireCallback("OPS_UPDATED")
end)

DS.Comm.Register("EVT_RSVP", function(fields, sender)
    if not DS.db then return end
    local id, name, status = fields[1], fields[2] or sender, fields[3] or "YES"
    for i = 1, #DS.db.events do
        local ev = DS.db.events[i]
        if ev.id == id then
            ev.rsvp = ev.rsvp or {}
            ev.rsvp[name] = status
            DS.FireCallback("OPS_UPDATED")
            return
        end
    end
end)

-- Opt-in Auto-Accept guildmate group invite when Quick Queue is active
local inviteFrame = _G.CreateFrame("Frame", "DreadSyndicateOpsInviteFrame")
inviteFrame:RegisterEvent("PARTY_INVITE_REQUEST")
inviteFrame:SetScript("OnEvent", function(_, event, inviter)
    if event ~= "PARTY_INVITE_REQUEST" then return end
    local q = DS.char and DS.char.quickQueue
    if not (q and q.active and q.autoAccept and DS.db) then return end
    local clean = DS.ResolveCanonicalMemberName(DS.SafeStr(inviter, ""))
    if clean ~= "" and DS.db.members[clean] then
        if _G.AcceptGroup then pcall(_G.AcceptGroup) end
        if _G.StaticPopup_Hide then pcall(_G.StaticPopup_Hide, "PARTY_INVITE") end
    end
end)
