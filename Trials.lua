-- DreadSyndicate: Prospect -> Slayer (Level 40+, 30d) & Slayer -> Reaper (Level 60, 30d tenure) Trials

local _, DS = ...
DS.Trials = {}

-- ============================================================================
-- Prospect -> Slayer State & Helpers
-- ============================================================================

function DS.Trials.CheckActivation()
    if not DS.db or not DS.char then return end
    local cfg = DS.db.config
    local p = DS.char.prospect
    local r = DS.char.reaper

    -- Prospect trial activates automatically once reaching Level 40+
    if DS.IsProspect() and DS.player.level >= (cfg.prospectMinLevel or 40) then
        if (p.activatedAt or 0) == 0 then
            p.activatedAt = DS.Now()
            DS.Print(DS.T(
                "¡Has alcanzado Nivel 40! Tus Pruebas de Iniciación (30 días) han comenzado.",
                "You reached Level 40! Your 30-day Initiation Trials have begun."
            ))
        end
    end

    -- Reaper trial activates automatically for Slayers reaching Level 60
    if DS.player.rankLvl == 5 then
        if (r.slayerSince or 0) == 0 then
            r.slayerSince = DS.Now()
        end
        if DS.player.level >= (cfg.reaperMinLevel or 60) and (r.startedAt or 0) == 0 then
            r.startedAt = DS.Now()
        end
    end
end

function DS.Trials.SetBranch(branch)
    if branch ~= "COMBAT" and branch ~= "HEALER" then return end
    if DS.char then
        DS.char.trialBranch = branch
        DS.FireCallback("TRIALS_UPDATED")
    end
end

function DS.Trials.GetProspectProgress()
    local cfg = DS.db.config
    local p = DS.char.prospect
    local branch = DS.char.trialBranch or "COMBAT"
    local minLvl = cfg.prospectMinLevel or 40
    local active = DS.player.level >= minLvl
    local daysTotal = cfg.prospectDeadlineDays or 30
    local daysLeft = daysTotal
    if active and (p.activatedAt or 0) > 0 then
        local elapsed = math.floor((DS.Now() - p.activatedAt) / 86400)
        daysLeft = math.max(0, daysTotal - elapsed)
    end

    local reqs = {}
    if branch == "COMBAT" then
        reqs = {
            { key = "soloKills",   label = DS.L("REQ_SOLO_KILLS"), cur = p.soloKills or 0,   goal = cfg.prospectCombatKills or 20 },
            { key = "guildBGs",    label = DS.L("REQ_GUILD_BGS"),  cur = p.guildBGs or 0,    goal = cfg.prospectCombatBGs or 5 },
            { key = "guildBGWins", label = DS.L("REQ_BG_WINS"),    cur = p.guildBGWins or 0, goal = cfg.prospectCombatBGWins or 3 },
            { key = "vouch",       label = DS.L("REQ_VOUCH"),      cur = p.vouchedBy and 1 or 0, goal = 1 },
        }
    else
        reqs = {
            { key = "totalBGs",  label = DS.L("REQ_TOTAL_BGS"), cur = p.totalBGs or 0,  goal = cfg.prospectHealerBGs or 8 },
            { key = "guildBGs",  label = DS.L("REQ_GUILD_BGS"), cur = p.guildBGs or 0,  goal = cfg.prospectHealerGuildBGs or 4 },
            { key = "top2Heals", label = DS.L("REQ_TOP2_HEAL"), cur = p.top2Heals or 0, goal = cfg.prospectHealerTop2 or 4 },
            { key = "vouch",     label = DS.L("REQ_VOUCH"),     cur = p.vouchedBy and 1 or 0, goal = 1 },
        }
    end

    local doneCount = 0
    for i = 1, #reqs do
        reqs[i].done = reqs[i].cur >= reqs[i].goal
        if reqs[i].done then doneCount = doneCount + 1 end
    end

    return {
        active = active,
        minLevel = minLvl,
        branch = branch,
        daysLeft = daysLeft,
        expired = active and daysLeft == 0 and not p.completed,
        completed = p.completed or (active and doneCount == #reqs),
        reqs = reqs,
        pct = math.floor((doneCount / #reqs) * 100),
    }
end

function DS.Trials.GetReaperProgress()
    local cfg = DS.db.config
    local r = DS.char.reaper
    local branch = DS.char.trialBranch or "COMBAT"
    local minLvl = cfg.reaperMinLevel or 60
    local active = DS.player.level >= minLvl
    local minTenure = cfg.reaperMinTenureDays or 30
    local tenureDays = 0
    if (r.slayerSince or 0) > 0 then
        tenureDays = math.floor((DS.Now() - r.slayerSince) / 86400)
    end

    local reqs = {}
    if branch == "COMBAT" then
        reqs = {
            { key = "worldKills", label = DS.L("REQ_REAPER_KILLS"), cur = r.worldKills or 0,       goal = cfg.reaperCombatKills or 100 },
            { key = "guildBGs",   label = DS.L("REQ_GUILD_BGS"),    cur = r.guildBGs or 0,         goal = cfg.reaperCombatBGs or 25 },
            { key = "guildWins",  label = DS.L("REQ_BG_WINS"),      cur = r.guildBGWins or 0,      goal = cfg.reaperCombatBGWins or 15 },
            { key = "contracts",  label = DS.L("REQ_SERVICE_CONTRACTS"), cur = r.serviceContracts or 0, goal = cfg.reaperServiceContracts or 3 },
            { key = "vouches",    label = DS.L("REQ_SERVICE_VOUCHES"),   cur = r.serviceVouches or 0,   goal = cfg.reaperServiceVouches or 2 },
        }
    else
        reqs = {
            { key = "totalBGs",   label = DS.L("REQ_TOTAL_BGS"),    cur = r.totalBGs or 0,         goal = cfg.reaperHealerBGs or 40 },
            { key = "guildBGs",   label = DS.L("REQ_GUILD_BGS"),    cur = r.guildBGs or 0,         goal = cfg.reaperHealerGuildBGs or 20 },
            { key = "bgWins",     label = DS.L("REQ_BG_WINS"),      cur = r.guildBGWins or 0,      goal = cfg.reaperHealerWins or 20 },
            { key = "duoKills",   label = DS.L("REQ_REAPER_DUO"),   cur = r.duoKills or 0,         goal = cfg.reaperHealerDuoKills or 25 },
            { key = "contracts",  label = DS.L("REQ_SERVICE_CONTRACTS"), cur = r.serviceContracts or 0, goal = cfg.reaperServiceContracts or 3 },
            { key = "vouches",    label = DS.L("REQ_SERVICE_VOUCHES"),   cur = r.serviceVouches or 0,   goal = cfg.reaperServiceVouches or 2 },
        }
    end

    local doneCount = 0
    for i = 1, #reqs do
        reqs[i].done = reqs[i].cur >= reqs[i].goal
        if reqs[i].done then doneCount = doneCount + 1 end
    end
    local tenureMet = tenureDays >= minTenure

    return {
        active = active,
        minLevel = minLvl,
        branch = branch,
        tenureDays = tenureDays,
        minTenure = minTenure,
        tenureMet = tenureMet,
        ready = active and tenureMet and doneCount == #reqs,
        completed = r.completed,
        reqs = reqs,
        pct = math.floor((doneCount / #reqs) * 100),
    }
end

-- ============================================================================
-- Trial Event Credit Hooks
-- ============================================================================

local function EvaluateCompletion()
    if DS.IsProspect() and not DS.char.prospect.completed then
        local prog = DS.Trials.GetProspectProgress()
        if prog.active and prog.completed then
            DS.char.prospect.completed = true
            DS.char.prospect.completedAt = DS.Now()
            DS.char.prospect.seekingBG = false
            DS.Comm.SendGuild("GRAD", { DS.player.name, "Slayer", DS.char.trialBranch })
            DS.FireCallback("SHOW_GRADUATION", { name = DS.player.name, rank = "Slayer", branch = DS.char.trialBranch })
        end
    elseif DS.player.rankLvl == 5 and not DS.char.reaper.readyNotified then
        local prog = DS.Trials.GetReaperProgress()
        if prog.ready then
            DS.char.reaper.readyNotified = true
            DS.char.reaper.completed = true
            DS.char.reaper.completedAt = DS.Now()
            DS.Comm.SendGuild("GRAD", { DS.player.name, "Reaper", DS.char.trialBranch })
            DS.FireCallback("SHOW_GRADUATION", { name = DS.player.name, rank = "Reaper", branch = DS.char.trialBranch })
        end
    end
    DS.FireCallback("TRIALS_UPDATED")
end

function DS.Trials.OnWorldKill(entry)
    if not entry or not entry.valid then return end
    DS.Trials.CheckActivation()

    -- Prospect Combat: Solo Kills only, level >= 40
    if DS.IsProspect() and DS.player.level >= (DS.db.config.prospectMinLevel or 40) then
        if entry.killType == "SOLO" and entry.groupMode == "SOLO" then
            DS.char.prospect.soloKills = (DS.char.prospect.soloKills or 0) + 1
            EvaluateCompletion()
        end
        return
    end

    -- Slayer -> Reaper: Level 60 only, victim 58-60
    if DS.player.rankLvl == 5 and DS.player.level >= (DS.db.config.reaperMinLevel or 60) then
        local vLvl = entry.victimLevel or 60
        if vLvl >= 58 then
            if DS.char.trialBranch == "COMBAT" then
                if entry.groupMode == "SOLO" then
                    DS.char.reaper.worldKills = (DS.char.reaper.worldKills or 0) + 1.0
                elseif entry.groupMode == "DUO" then
                    DS.char.reaper.worldKills = (DS.char.reaper.worldKills or 0) + 0.5
                end
            else
                -- Healer branch: Duo (max 2) or Solo kills
                if entry.groupMode == "DUO" or entry.groupMode == "SOLO" then
                    DS.char.reaper.duoKills = (DS.char.reaper.duoKills or 0) + 1
                end
            end
            EvaluateCompletion()
        end
    end
end

function DS.Trials.OnBGComplete(match)
    if not match or match.deserted then return end
    if DS.db.config.excludeAlteracValley and match.bgKey == "AV" then return end
    DS.Trials.CheckActivation()

    local hasGuild = (match.guildmates and #match.guildmates > 0)

    if DS.IsProspect() and DS.player.level >= (DS.db.config.prospectMinLevel or 40) then
        local p = DS.char.prospect
        p.totalBGs = (p.totalBGs or 0) + 1
        if hasGuild then
            p.guildBGs = (p.guildBGs or 0) + 1
            if match.won then
                p.guildBGWins = (p.guildBGWins or 0) + 1
            end
        end
        if match.isTop2Heal then
            p.top2Heals = (p.top2Heals or 0) + 1
        end
        EvaluateCompletion()
        return
    end

    if DS.player.rankLvl == 5 and DS.player.level >= (DS.db.config.reaperMinLevel or 60) then
        local r = DS.char.reaper
        r.totalBGs = (r.totalBGs or 0) + 1
        if hasGuild then
            r.guildBGs = (r.guildBGs or 0) + 1
        end
        if match.won and (DS.char.trialBranch == "HEALER" or hasGuild) then
            r.guildBGWins = (r.guildBGWins or 0) + 1
        end
        EvaluateCompletion()
    end
end

function DS.Trials.OnContractCompleted()
    if DS.player.rankLvl == 5 and DS.player.level >= (DS.db.config.reaperMinLevel or 60) then
        DS.char.reaper.serviceContracts = (DS.char.reaper.serviceContracts or 0) + 1
        EvaluateCompletion()
    end
end

-- ============================================================================
-- Prospect Silent BG Queue Toggle (no access to Squads/Events tab)
-- ============================================================================

function DS.Trials.ToggleProspectBGQueue()
    if not DS.IsProspect() then return false end
    local p = DS.char.prospect
    p.seekingBG = not p.seekingBG
    local state = p.seekingBG and "ON" or "OFF"

    if p.seekingBG then
        DS.db.prospectQueue[DS.player.name] = {
            name = DS.player.name,
            class = DS.player.class,
            level = DS.player.level,
            branch = DS.char.trialBranch,
            since = DS.Now(),
        }
    else
        DS.db.prospectQueue[DS.player.name] = nil
    end

    DS.Comm.SendGuild("PBGQ", {
        DS.player.name,
        state,
        DS.player.class,
        tostring(DS.player.level),
        DS.char.trialBranch,
    })
    DS.FireCallback("TRIALS_UPDATED")
    DS.FireCallback("OPS_UPDATED")
    return p.seekingBG
end

-- ============================================================================
-- Vouch System & Random /g Congratulation
-- ============================================================================

function DS.Trials.GiveVouch(targetName, bgId)
    if not DS.IsSlayerOrHigher() then return false end
    targetName = DS.NormalizeName(targetName)
    if targetName == "" or targetName == DS.player.name then return false end

    local rec = DS.EnsureMemberRecord(DS.player.name)
    if rec then
        rec.vouchesGiven = (rec.vouchesGiven or 0) + 1
        rec.pts = (rec.pts or 0) + (DS.db.config.points.vouch or 5)
    end
    if DS.player.rankLvl == 5 and DS.player.level >= (DS.db.config.reaperMinLevel or 60) then
        DS.char.reaper.serviceVouches = (DS.char.reaper.serviceVouches or 0) + 1
        EvaluateCompletion()
    end

    DS.Comm.SendGuild("VOUCH", { targetName, DS.player.name, bgId or "" })
    if DS.Infamy and DS.Infamy.Recalculate then DS.Infamy.Recalculate() end
    DS.Print(DS.T(
        "Aval (Vouch) entregado a " .. targetName .. " (+5 pts).",
        "Vouch granted to " .. targetName .. " (+5 pts)."
    ))
    return true
end

function DS.Trials.SendCongratulation(targetName, rank)
    local msg = DS.GetRandomCongrats(targetName, rank)
    if _G.SendChatMessage then
        pcall(_G.SendChatMessage, msg, "GUILD")
    else
        DS.Print("[/g] " .. msg)
    end
end

-- ============================================================================
-- Network Handlers
-- ============================================================================

DS.Comm.Register("PBGQ", function(fields, sender)
    if not DS.db then return end
    local name = DS.NormalizeName(fields[1] or sender)
    local state = fields[2] or "OFF"
    if state == "ON" then
        DS.db.prospectQueue[name] = {
            name = name,
            class = fields[3] or "WARRIOR",
            level = tonumber(fields[4]) or 40,
            branch = fields[5] or "COMBAT",
            since = DS.Now(),
        }
    else
        DS.db.prospectQueue[name] = nil
    end
    DS.FireCallback("OPS_UPDATED")
end)

DS.Comm.Register("VOUCH", function(fields, sender)
    local target = DS.NormalizeName(fields[1] or "")
    local voucher = DS.NormalizeName(fields[2] or sender)
    local rec = DS.EnsureMemberRecord(voucher)
    if rec and voucher ~= DS.player.name then
        rec.vouchesGiven = (rec.vouchesGiven or 0) + 1
    end
    if target == DS.player.name and DS.IsProspect() then
        DS.char.prospect.vouchedBy = voucher
        DS.Print(DS.T(
            "¡Has recibido el Aval (Vouch) de " .. voucher .. "!",
            "You received a Vouch from " .. voucher .. "!"
        ))
        EvaluateCompletion()
    end
end)

DS.Comm.Register("GRAD", function(fields, sender)
    if not DS.db then return end
    local name = DS.NormalizeName(fields[1] or sender)
    local rank = fields[2] or "Slayer"
    local branch = fields[3] or "COMBAT"
    if name == DS.player.name then return end

    local alert = {
        id = DS.GenID("GRAD"),
        kind = "GRADUATION",
        name = name,
        rank = rank,
        branch = branch,
        ts = DS.Now(),
    }
    table.insert(DS.db.pendingAlerts, alert)
    DS.FireCallback("GUILD_GRADUATION_ALERT", alert)
end)

DS.RegisterCallback("LEVEL_UP", function() DS.Trials.CheckActivation() end)
DS.RegisterCallback("CORE_LOGIN", function() DS.Trials.CheckActivation() end)
