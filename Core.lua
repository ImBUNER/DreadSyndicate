-- DreadSyndicate: Core namespace, Secret-Value guards, DB initialization, ranks & EventBus
-- Target client: World of Warcraft: Forever (1.60.1 / Interface: 16001 / 12.0 engine)

local ADDON_NAME, DS = ...
_G.DreadSyndicate = DS

DS.ADDON_NAME = ADDON_NAME or "DreadSyndicate"
DS.VERSION = "1.0.36"
DS.OATH_VERSION = "1.0"
DS.GUILD_NAME = "Dread Syndicate"
DS.PREFIX = "DreadSyn"

_G.BINDING_HEADER_DREADSYNDICATE = "Dread Syndicate"
_G.BINDING_NAME_DREADSYNDICATE_TOGGLE = "Abrir / Cerrar Panel (Toggle Window)"
_G.BINDING_NAME_DREADSYNDICATE_SOS = "Baliza SOS (Open-World SOS Beacon)"

function DS.CompareVersions(vA, vB)
    local a = DS.Trim(DS.SafeStr(vA, ""))
    local b = DS.Trim(DS.SafeStr(vB, ""))
    if a == b then return 0 end
    if a == "" then return -1 end
    if b == "" then return 1 end
    local pa, pb = {}, {}
    for n in a:gmatch("(%d+)") do pa[#pa + 1] = tonumber(n) or 0 end
    for n in b:gmatch("(%d+)") do pb[#pb + 1] = tonumber(n) or 0 end
    local maxLen = math.max(#pa, #pb)
    for i = 1, maxLen do
        local na, nb = pa[i] or 0, pb[i] or 0
        if na < nb then return -1 end
        if na > nb then return 1 end
    end
    return 0
end

DS.MEDIA = {
    EMBLEM      = "Interface\\AddOns\\DreadSyndicate\\Media\\emblem",
    EMBLEM_GRAY = "Interface\\AddOns\\DreadSyndicate\\Media\\emblem_gray",
    MINIMAP     = "Interface\\AddOns\\DreadSyndicate\\Media\\minimap",
    DISCORD     = "Interface\\AddOns\\DreadSyndicate\\Media\\discord",
    FLAT        = "Interface\\Buttons\\WHITE8x8",
}

function DS.GetRankIconPath(rankLvl)
    local lvl = tonumber(rankLvl) or 7
    if lvl < 0 then lvl = 0 elseif lvl > 7 then lvl = 7 end
    return "Interface\\AddOns\\DreadSyndicate\\Media\\rank_" .. tostring(lvl)
end

function DS.GetRankIconMarkup(rankLvl, size)
    local sz = tonumber(size) or 14
    return string.format("|T%s:%d:%d:0:0|t", DS.GetRankIconPath(rankLvl), sz, sz)
end

-- Heraldic Brand Palette (muted dried-blood oxblood for eye comfort)
DS.COLORS = {
    OBSIDIAN      = { 0.043, 0.043, 0.055, 0.96 }, -- #0B0B0E
    OBSIDIAN_CARD = { 0.075, 0.075, 0.095, 0.95 }, -- #131318
    OBSIDIAN_LITE = { 0.110, 0.110, 0.140, 0.95 }, -- #1C1C24
    CRIMSON       = { 0.460, 0.085, 0.110, 1.00 }, -- Deep dried blood
    CRIMSON_BRIGHT= { 0.680, 0.165, 0.205, 1.00 }, -- Soft crimson highlight
    CRIMSON_BORDER= { 0.340, 0.085, 0.105, 0.92 }, -- Muted oxblood frame border
    CRIMSON_DARK  = { 0.240, 0.055, 0.070, 0.92 },
    BONE          = { 0.847, 0.824, 0.773, 1.00 }, -- #D8D2C5
    STEEL_DIM     = { 0.540, 0.525, 0.500, 1.00 }, -- #8A8680
    GOLD          = { 0.769, 0.608, 0.243, 1.00 }, -- #C49B3E
    GOLD_BRIGHT   = { 0.940, 0.780, 0.350, 1.00 },
    BORDER        = { 0.220, 0.200, 0.220, 0.90 },
    GREEN         = { 0.240, 0.740, 0.420, 1.00 },
    ASH           = { 0.460, 0.470, 0.500, 1.00 },
    ASH_DARK      = { 0.120, 0.125, 0.140, 0.94 },
    PURPLE        = { 0.640, 0.420, 0.880, 1.00 },
    DISCORD       = { 0.345, 0.396, 0.949, 1.00 }, -- #5865F2
    DISCORD_BG    = { 0.120, 0.135, 0.300, 0.96 },
    HEX_CRIMSON   = "FF9E121B",
    HEX_BRIGHT    = "FFE03540",
    HEX_BONE      = "FFD8D2C5",
    HEX_GOLD      = "FFC49B3E",
    HEX_DIM       = "FF8A8680",
    HEX_GREEN     = "FF3DBD6B",
}

-- ============================================================================
-- WoW Forever 16001 (12.0 Engine) Secret-Value Safe Helpers
-- NEVER compare, index, concatenate, or pass Secret Values to SendAddonMessage.
-- ============================================================================

function DS.IsSecret(val)
    if val == nil then return false end
    if _G.issecretvalue then
        local ok, res = pcall(_G.issecretvalue, val)
        if ok and res then return true end
    end
    if _G.canaccessvalue then
        local ok, canAccess = pcall(_G.canaccessvalue, val)
        if ok and not canAccess then return true end
    end
    return false
end

function DS.SafeStr(val, fallback)
    if val == nil or DS.IsSecret(val) then
        return fallback or ""
    end
    local t = type(val)
    if t == "string" then
        return val
    elseif t == "number" or t == "boolean" then
        return tostring(val)
    end
    return fallback or ""
end

function DS.SafeNum(val, fallback)
    if val == nil or DS.IsSecret(val) then
        return fallback or 0
    end
    local n = tonumber(val)
    if not n then return fallback or 0 end
    return n
end

function DS.SafeBool(val, fallback)
    if val == nil or DS.IsSecret(val) then
        return fallback and true or false
    end
    return val and true or false
end

function DS.Trim(s)
    s = DS.SafeStr(s, "")
    return (s:gsub("^%s*(.-)%s*$", "%1"))
end

-- WoW Forever supports First + Surname (spaces inside names, e.g. "Discarded Namtar").
-- Strip only "-RealmName" or " (*)" suffix if present, never split on whitespace.
function DS.NormalizeName(name)
    local s = DS.Trim(DS.SafeStr(name, ""))
    if s == "" then return "" end
    s = s:gsub("%s*%(%*%)$", "")
    s = s:gsub("%-[^%-]+$", "")
    return DS.Trim(s)
end

-- WoW Forever 16001:
--  * GetUnitName(unit, false) returns "First Surname" directly
--  * UnitFullName(unit) and UnitName(unit) return (firstName, surname) as 2 values!
--  * UnitNameUnmodified(unit) often returns ONLY firstName as 1st return (never return early on 1-word!).
local function JoinFirstAndSurname(first, second)
    if not first or DS.IsSecret(first) then return "" end
    local f = DS.NormalizeName(first)
    local s = (second and not DS.IsSecret(second)) and DS.NormalizeName(second) or ""
    if f ~= "" and s ~= "" and not f:find(" ", 1, true) then
        local sep = (_G.CHARACTERNAME_SURNAME_SEPARATOR and not DS.IsSecret(_G.CHARACTERNAME_SURNAME_SEPARATOR))
            and DS.SafeStr(_G.CHARACTERNAME_SURNAME_SEPARATOR, " ") or " "
        if sep == "" then sep = " " end
        return f .. sep .. s
    end
    return f
end

function DS.GetUnitFullName(unit)
    if not unit then return "" end
    local fallbackSingle = ""

    -- 1. GetUnitName(unit, false) returns "First Surname" on WoW Forever
    if _G.GetUnitName then
        local ok, raw = pcall(_G.GetUnitName, unit, false)
        if ok and raw and not DS.IsSecret(raw) then
            local clean = DS.NormalizeName(raw)
            if clean:find(" ", 1, true) then return clean end
            if clean ~= "" and fallbackSingle == "" then fallbackSingle = clean end
        end
    end

    -- 2. UnitFullName(unit) returns (firstName, surname) on WoW Forever
    if _G.UnitFullName then
        local ok, first, second = pcall(_G.UnitFullName, unit)
        if ok then
            local joined = JoinFirstAndSurname(first, second)
            if joined:find(" ", 1, true) then return joined end
            if joined ~= "" and fallbackSingle == "" then fallbackSingle = joined end
        end
    end

    -- 3. UnitName(unit) returns (firstName, surname) on WoW Forever
    if _G.UnitName then
        local ok, first, second = pcall(_G.UnitName, unit)
        if ok then
            local joined = JoinFirstAndSurname(first, second)
            if joined:find(" ", 1, true) then return joined end
            if joined ~= "" and fallbackSingle == "" then fallbackSingle = joined end
        end
    end

    -- 4. UnitNameUnmodified(unit) fallback (checking both returns)
    if _G.UnitNameUnmodified then
        local ok, first, second = pcall(_G.UnitNameUnmodified, unit)
        if ok then
            local joined = JoinFirstAndSurname(first, second)
            if joined:find(" ", 1, true) then return joined end
            if joined ~= "" and fallbackSingle == "" then fallbackSingle = joined end
        end
    end

    return fallbackSingle
end

function DS.IsSamePlayer(a, b)
    local na = DS.NormalizeName(a):lower()
    local nb = DS.NormalizeName(b):lower()
    if na == "" or nb == "" then return false end
    if na == nb then return true end
    -- Also match legacy first-name-only record against full "First Last"
    local fa = na:match("^([^%s]+)") or na
    local fb = nb:match("^([^%s]+)") or nb
    if (na == fa or nb == fb) and fa == fb then
        return true
    end
    return false
end

function DS.Now()
    if _G.GetServerTime then
        local t = DS.SafeNum(_G.GetServerTime(), 0)
        if t > 0 then return t end
    end
    return _G.time and _G.time() or 0
end

function DS.WeekKey(ts)
    ts = ts or DS.Now()
    -- ISO-like rolling 7-day Monday bucket (UTC)
    return math.floor((ts + 3 * 86400) / (7 * 86400))
end

function DS.FormatDuration(seconds)
    seconds = math.max(0, math.floor(DS.SafeNum(seconds, 0)))
    local d = math.floor(seconds / 86400)
    local h = math.floor((seconds % 86400) / 3600)
    local m = math.floor((seconds % 3600) / 60)
    if d > 0 then
        return string.format("%dd %dh", d, h)
    elseif h > 0 then
        return string.format("%dh %dm", h, m)
    elseif m > 0 then
        return string.format("%dm", m)
    else
        return string.format("%ds", math.max(1, seconds))
    end
end

function DS.FormatTimeAgo(ts)
    local diff = math.max(0, DS.Now() - DS.SafeNum(ts, 0))
    local lang = DS.GetLang()
    if diff < 60 then
        return lang == "ES" and "ahora" or "just now"
    elseif diff < 3600 then
        local m = math.floor(diff / 60)
        return lang == "ES" and ("hace " .. m .. "m") or (m .. "m ago")
    elseif diff < 86400 then
        local h = math.floor(diff / 3600)
        return lang == "ES" and ("hace " .. h .. "h") or (h .. "h ago")
    else
        local d = math.floor(diff / 86400)
        return lang == "ES" and ("hace " .. d .. "d") or (d .. "d ago")
    end
end

function DS.GenID(prefix)
    DS._idSeq = (DS._idSeq or 0) + 1
    return string.format("%s_%d_%d", prefix or "DS", DS.Now(), DS._idSeq)
end

-- ============================================================================
-- Internal Lightweight EventBus
-- ============================================================================

DS._callbacks = {}

function DS.RegisterCallback(event, fn)
    if not DS._callbacks[event] then
        DS._callbacks[event] = {}
    end
    table.insert(DS._callbacks[event], fn)
end

function DS.FireCallback(event, ...)
    local list = DS._callbacks[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then
            DS.Debug("Callback error [" .. tostring(event) .. "]: " .. tostring(err))
        end
    end
end

function DS.Print(msg)
    local text = "|cFF9E121B[Dread Syndicate]|r |cFFD8D2C5" .. DS.SafeStr(msg, "") .. "|r"
    if _G.DEFAULT_CHAT_FRAME and _G.DEFAULT_CHAT_FRAME.AddMessage then
        _G.DEFAULT_CHAT_FRAME:AddMessage(text)
    else
        print(text)
    end
end

function DS.Debug(msg)
    if DS.db and DS.db.config and DS.db.config.debug then
        DS.Print("|cFF8A8680[DBG]|r " .. DS.SafeStr(msg, ""))
    end
end

-- ============================================================================
-- Guild Hierarchy (8 Fixed English Ranks, Strict Top-Down Control)
-- ============================================================================

DS.RANKS = {
    [0] = { id = 0, name = "Dread Lord",      short = "DL",  tag = "[LORD]",   color = { 0.94, 0.78, 0.35 }, hex = "FFF0C759", bountyShare = 0.70, vipAccess = true,  vendettaQuota = nil, canCommand = true,  isGM = true,  canEvent = true,  canBroadcast = true  },
    [1] = { id = 1, name = "Dread Consul",    short = "DC",  tag = "[CONSUL]", color = { 0.86, 0.24, 0.28 }, hex = "FFDB3D47", bountyShare = 0.70, vipAccess = true,  vendettaQuota = nil, canCommand = true,  isGM = false, canEvent = true,  canBroadcast = true  },
    [2] = { id = 2, name = "Dread Commander", short = "CMD", tag = "[CMD]",    color = { 0.82, 0.44, 0.22 }, hex = "FFD17038", bountyShare = 0.70, vipAccess = true,  vendettaQuota = nil, canCommand = true,  isGM = false, canEvent = true,  canBroadcast = true  },
    [3] = { id = 3, name = "Warden",          short = "WRD", tag = "[WARDEN]", color = { 0.52, 0.68, 0.88 }, hex = "FF85ADE0", bountyShare = 0.70, vipAccess = true,  vendettaQuota = 5,   canCommand = false, isGM = false, canEvent = false, canBroadcast = false },
    [4] = { id = 4, name = "Reaper",          short = "RPR", tag = "[REAPER]", color = { 0.76, 0.14, 0.20 }, hex = "FFC22433", bountyShare = 0.60, vipAccess = true,  vendettaQuota = 3,   canCommand = false, isGM = false, canEvent = false, canBroadcast = false },
    [5] = { id = 5, name = "Slayer",          short = "SLY", tag = "[SLAYER]", color = { 0.85, 0.82, 0.77 }, hex = "FFD8D2C5", bountyShare = 0.40, vipAccess = false, vendettaQuota = 1,   canCommand = false, isGM = false, canEvent = false, canBroadcast = false },
    [6] = { id = 6, name = "Associate",       short = "ASC", tag = "[ASSOC]",  color = { 0.64, 0.62, 0.60 }, hex = "FFA39E99", bountyShare = 0.40, vipAccess = false, vendettaQuota = 1,   canCommand = false, isGM = false, canEvent = false, canBroadcast = false },
    [7] = { id = 7, name = "Prospect",        short = "PRS", tag = "[PROSP]",  color = { 0.52, 0.50, 0.48 }, hex = "FF85807A", bountyShare = 0.00, vipAccess = false, vendettaQuota = 0,   canCommand = false, isGM = false, canEvent = false, canBroadcast = false },
}

DS.RANK_BY_NAME = {}
for lvl, info in pairs(DS.RANKS) do
    DS.RANK_BY_NAME[info.name:lower()] = lvl
end

function DS.GetRankInfo(level)
    return DS.RANKS[level] or DS.RANKS[7]
end

function DS.RankNameToLevel(rankName, fallbackIndex)
    local clean = DS.Trim(DS.SafeStr(rankName, "")):lower()
    if DS.RANK_BY_NAME[clean] ~= nil then
        return DS.RANK_BY_NAME[clean]
    end
    -- Partial match resilience if guild officers slightly vary spacing/case
    if clean:find("lord") then return 0 end
    if clean:find("consul") then return 1 end
    if clean:find("command") then return 2 end
    if clean:find("warden") then return 3 end
    if clean:find("reaper") then return 4 end
    if clean:find("slayer") then return 5 end
    if clean:find("assoc") then return 6 end
    if clean:find("prospect") then return 7 end
    local idx = DS.SafeNum(fallbackIndex, 7)
    if idx < 0 then idx = 0 elseif idx > 7 then idx = 7 end
    return idx
end

-- ============================================================================
-- Default SavedVariables Schema (2-Layer Storage: Eternal Totals + Rolling Log)
-- ============================================================================

local function CopyDefaults(dst, src)
    if type(dst) ~= "table" then dst = {} end
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = CopyDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end

DS.DEFAULTS_GLOBAL = {
    lang = nil, -- nil triggers Step 1 Language Selection on first open
    config = {
        debug = false,
        treasurer = "Indulgencio Diezmos",
        discordInvite = "https://discord.gg/hGAb8NZRvh",
        vipThresholdGold = 25,
        prospectMinLevel = 40,
        prospectDeadlineDays = 30,
        prospectCombatKills = 20,
        prospectCombatBGs = 5,
        prospectCombatBGWins = 3,
        prospectHealerBGs = 8,
        prospectHealerGuildBGs = 4,
        prospectHealerTop2 = 4,
        reaperMinLevel = 60,
        reaperMinTenureDays = 30,
        reaperCombatKills = 100,
        reaperCombatBGs = 25,
        reaperCombatBGWins = 15,
        reaperHealerBGs = 40,
        reaperHealerGuildBGs = 20,
        reaperHealerWins = 20,
        reaperHealerDuoKills = 25,
        reaperServiceContracts = 3,
        reaperServiceVouches = 2,
        excludeAlteracValley = false,
        maxKillLog = 500,
        maxBGLog = 100,
        sosCooldownSec = 300,
        streakWindowSec = 45,
        streakCombatExtendSec = 60,
        freshBloodKills = 3,
        freshBloodDays = 7,
        points = {
            solo = 20,
            soloHigherBonus = 5,
            squad = 8,
            vendetta = 25,
            bounty = 40,
            bgWin = 15,
            bgLoss = 5,
            bgMvp = 5,
            vouch = 5,
            streak2 = 5,
            streak3 = 15,
            streak4 = 30,
            streak5 = 50,
        },
        showHud = true,
        showKillBanners = true,
        showNameplateBadges = true,
        showInfamyPlates = true,
        autoContractScreenshot = true,
        autoHostLayerHop = false,
        recruitCooldownMin = 15,
        recruitChannel = "TRADE",
        recruitLang = "ES",
        recruitMsgES = "<Dread Syndicate> Sindicato PvP Horda recluta y acepta Contratos de Caza. Descarga 'Dread Syndicate' en CurseForge para postular o encargar un objetivo en /ds",
        recruitMsgEN = "<Dread Syndicate> Horde PvP Syndicate recruiting & taking Bounty Contracts. Download 'Dread Syndicate' on CurseForge to apply or place a bounty via /ds",
        playSounds = true,
        minimapAngle = 225,
        prospectsSeeProspects = false,
    },
    -- Eternal Totals (never purged)
    members = {},       -- [name] = { name, class, level, rankLvl, pts, soloKills, squadKills, deaths, bounties, vendettas, goldRaised, bgPlayed, bgWins, bgTopHeal, vouchesGiven, currentStreak, bestStreak, recentSoloKills = {}, slayerSince, reaperPromotedAt, version, lastSeen, online }
    -- Rolling Logs
    bloodLedger = {},   -- newest first, capped at maxKillLog
    bgHistory = {},     -- newest first, capped at maxBGLog
    -- Active Systems
    bounties = {},      -- contracts + vendettas (id keyed list)
    kosGuilds = {},     -- Alliance guilds declared at war by Command: { { guild, reason, addedBy, ts, sightings, kills } }
    treasuryLedger = {}, -- Verified 30% Syndicate tithe payments: { { id, bountyId, target, hunter, gold, method, verifiedBy, ts } }
    recruitCooldowns = {}, -- Shared officer recruitment cooldowns: [zoneKey] = { officer, ts, cdSec, channel }
    clients = {},       -- [clientName] = { status = "NEW"|"VERIFIED"|"DEFAULTER", paidCount, totalGold, notes, flaggedAt, flaggedBy }
    squads = {},        -- active internal LFG squads
    prospectQueue = {}, -- [name] = { name, class, level, spec, since }
    events = {},        -- scheduled tournaments & guild events
    broadcasts = {},    -- officer broadcast history
    applications = {},  -- incoming public portal apps & hire requests
    outbox = {},        -- persistent offline queue for external portal submissions
    welcomeOutbox = {}, -- officer queue of accepted recruits for 1-click [DS-WELCOME] Discord mails
    clientContracts = {}, -- external client personal contract history & analytics
    knownOfficers = { "Discarded Namtar" }, -- auto-synced Dread Lord / Consul / Commander roster
    auditAlerts = {},   -- anti-fraud & addon audit entries
    gmInbox = {},       -- private GM Vault (Discarded / Dread Lord only)
    infamy = {},        -- 9 Hall of Infamy titles + reign histories
    pendingAlerts = {}, -- offline alerts to display on next open (graduations, thrones, broadcasts, events)
    antiFarm = {},      -- [victimName] = lastValidKillTimestamp
}

DS.DEFAULTS_CHAR = {
    fullName = "",
    onboardingDone = false,
    oathSigned = false,
    oathSignedAt = 0,
    oathVersion = "",
    seenGuides = {},        -- [tabKey] = true
    seenBountyIds = {},     -- [bountyId] = seenTimestamp (tracks unseen gold contracts for login/sidebar alerts)
    trialBranch = "COMBAT", -- "COMBAT" or "HEALER"
    lastApplication = nil,  -- { id, branch, officer, status = "QUEUED"|"MAILED"|"RECEIVED", ts }
    prospect = {
        activatedAt = 0,
        soloKills = 0,
        guildBGs = 0,
        guildBGWins = 0,
        totalBGs = 0,
        top2Heals = 0,
        vouchedBy = nil,
        completed = false,
        completedAt = 0,
        seekingBG = false,
    },
    reaper = {
        slayerSince = 0,
        startedAt = 0,
        worldKills = 0, -- supports 0.5 increments for Duo
        guildBGs = 0,
        guildBGWins = 0,
        totalBGs = 0,
        duoKills = 0,
        serviceContracts = 0,
        serviceVouches = 0,
        readyNotified = false,
        completed = false,
        completedAt = 0,
    },
    vendettaWeek = 0,
    vendettaUsed = 0,
    bugReports = {}, -- timestamps for 3/24h anti-spam
    quickQueue = {
        active = false,
        role = "DPS",
        autoAccept = false,
    },
    hudPos = { point = "TOP", x = 0, y = -6 },
    bannerPos = nil,
    broadcastPos = nil,
}

-- ============================================================================
-- Player State & Guild/Rank Detection
-- ============================================================================

DS.player = {
    name = "Unknown",
    class = "ROGUE",
    race = "",
    level = 1,
    faction = "Horde",
    guildName = nil,
    inGuild = false,
    rankLvl = 7,
    rankName = "Prospect",
    layerID = nil,
    layerToken = "",
    inDuel = false,
    simMode = nil, -- optional preview/simulation override
}

function DS.GetLang()
    if DS.db and DS.db.lang then
        return DS.db.lang
    end
    local loc = _G.GetLocale and DS.SafeStr(_G.GetLocale(), "enUS") or "enUS"
    if loc == "esES" or loc == "esMX" then return "ES" end
    return "EN"
end

function DS.SetLang(lang)
    if lang ~= "ES" and lang ~= "EN" then return end
    if DS.db then DS.db.lang = lang end
    DS.FireCallback("LANG_CHANGED", lang)
end

function DS.IsMember()
    return DS.player.inGuild == true
end

function DS.IsProspect()
    return DS.IsMember() and DS.player.rankLvl == 7
end

function DS.IsSlayerOrHigher()
    return DS.IsMember() and DS.player.rankLvl <= 6
end

function DS.IsReaperOrHigher()
    return DS.IsMember() and DS.player.rankLvl <= 4
end

function DS.IsCommand()
    return DS.IsMember() and DS.player.rankLvl <= 2
end

function DS.IsGM()
    if not DS.IsMember() then return false end
    return DS.player.rankLvl == 0 or DS.player.name:lower():sub(1, 9) == "discarded"
end

function DS.GetGMName()
    if DS.IsGM() and DS.player and DS.player.name and DS.player.name ~= "Unknown" then
        return DS.player.name
    end
    if DS.db and DS.db.members then
        for name, rec in pairs(DS.db.members) do
            if rec.rankLvl == 0 then return name end
        end
    end
    return "Discarded Namtar"
end

function DS.CanSeeOnMap(viewerRank, targetRank)
    if viewerRank == nil or targetRank == nil then return false end
    if viewerRank == 7 and targetRank == 7 then
        return DS.db and DS.db.config and DS.db.config.prospectsSeeProspects
    end
    return viewerRank <= targetRank
end

function DS.ResolveCanonicalMemberName(name)
    name = DS.NormalizeName(name)
    if name == "" then return "" end
    -- If this is a first-name-only string (no space), check if we already know the full "First Last"
    if not name:find(" ", 1, true) then
        if DS.player and DS.player.name and DS.player.name:find(" ", 1, true) and DS.IsSamePlayer(name, DS.player.name) then
            return DS.player.name
        end
        if DS.db and DS.db.members then
            local low = name:lower() .. " "
            for k in pairs(DS.db.members) do
                if k:lower():sub(1, #low) == low then
                    return k
                end
            end
        end
    end
    return name
end

local function MergeMemberStats(dst, src)
    if not dst or not src or dst == src then return end
    dst.pts = math.max(dst.pts or 0, src.pts or 0)
    dst.soloKills = math.max(dst.soloKills or 0, src.soloKills or 0)
    dst.squadKills = math.max(dst.squadKills or 0, src.squadKills or 0)
    dst.deaths = math.max(dst.deaths or 0, src.deaths or 0)
    dst.bounties = math.max(dst.bounties or 0, src.bounties or 0)
    dst.vendettas = math.max(dst.vendettas or 0, src.vendettas or 0)
    dst.goldRaised = math.max(dst.goldRaised or 0, src.goldRaised or 0)
    dst.bgPlayed = math.max(dst.bgPlayed or 0, src.bgPlayed or 0)
    dst.bgWins = math.max(dst.bgWins or 0, src.bgWins or 0)
    dst.bgTopHeal = math.max(dst.bgTopHeal or 0, src.bgTopHeal or 0)
    dst.vouchesGiven = math.max(dst.vouchesGiven or 0, src.vouchesGiven or 0)
    dst.currentStreak = math.max(dst.currentStreak or 0, src.currentStreak or 0)
    dst.bestStreak = math.max(dst.bestStreak or 0, src.bestStreak or 0)
    if (dst.version or "") == "" and (src.version or "") ~= "" then dst.version = src.version end
    if src.online then dst.online = true end
    if (src.lastSeen or 0) > (dst.lastSeen or 0) then dst.lastSeen = src.lastSeen end
    if (src.lastAuditAck or 0) > (dst.lastAuditAck or 0) then dst.lastAuditAck = src.lastAuditAck end
    if src.gmInstallNotified then dst.gmInstallNotified = true end
    if src.gmOathNotified then dst.gmOathNotified = true end
    if src.oathSigned then dst.oathSigned = true end
    if src.firstAddonSeenAt and (not dst.firstAddonSeenAt or src.firstAddonSeenAt < dst.firstAddonSeenAt) then
        dst.firstAddonSeenAt = src.firstAddonSeenAt
    end
end

function DS.DeduplicateMembers()
    if not DS.db or not DS.db.members then return end
    -- Index all full "First Last" names by their lowercase first name
    local fullByFirst = {}
    for k in pairs(DS.db.members) do
        if k:find(" ", 1, true) then
            local first = k:match("^([^%s]+)")
            if first then fullByFirst[first:lower()] = k end
        end
    end
    if DS.player and DS.player.name and DS.player.name:find(" ", 1, true) then
        local first = DS.player.name:match("^([^%s]+)")
        if first then fullByFirst[first:lower()] = DS.player.name end
    end

    -- Merge & delete any first-name-only duplicate when a full "First Last" exists
    local toDelete = {}
    for k, rec in pairs(DS.db.members) do
        if not k:find(" ", 1, true) then
            local fullKey = fullByFirst[k:lower()]
            if fullKey and fullKey ~= k then
                local dst = DS.db.members[fullKey]
                if not dst then
                    rec.name = fullKey
                    DS.db.members[fullKey] = rec
                else
                    MergeMemberStats(dst, rec)
                end
                toDelete[#toDelete + 1] = k
            end
        end
    end
    for i = 1, #toDelete do
        DS.db.members[toDelete[i]] = nil
    end

    -- Also clean any matching short-name duplicates in live Map coords
    if DS.Map and DS.Map.liveCoords then
        local delMap = {}
        for k in pairs(DS.Map.liveCoords) do
            if not k:find(" ", 1, true) and fullByFirst[k:lower()] then
                delMap[#delMap + 1] = k
            end
        end
        for i = 1, #delMap do
            DS.Map.liveCoords[delMap[i]] = nil
        end
    end

    -- Also clean matching short-name duplicates in Prospect BG queue
    if DS.db.prospectQueue then
        local delPQ = {}
        for k, pq in pairs(DS.db.prospectQueue) do
            if not k:find(" ", 1, true) then
                local fullKey = fullByFirst[k:lower()]
                if fullKey and fullKey ~= k then
                    if not DS.db.prospectQueue[fullKey] then
                        pq.name = fullKey
                        DS.db.prospectQueue[fullKey] = pq
                    end
                    delPQ[#delPQ + 1] = k
                end
            end
        end
        for i = 1, #delPQ do
            DS.db.prospectQueue[delPQ[i]] = nil
        end
    end

    -- Migrate any Hall of Infamy holders/totals from first-name-only to full "First Surname"
    if DS.db.infamy then
        for _, st in pairs(DS.db.infamy) do
            if type(st) == "table" then
                if st.holder and not st.holder:find(" ", 1, true) then
                    local fullKey = fullByFirst[st.holder:lower()]
                    if fullKey then st.holder = fullKey end
                end
                if type(st.totals) == "table" then
                    local delTot = {}
                    for k, tot in pairs(st.totals) do
                        if not k:find(" ", 1, true) then
                            local fullKey = fullByFirst[k:lower()]
                            if fullKey and fullKey ~= k then
                                local dst = st.totals[fullKey]
                                if not dst then
                                    st.totals[fullKey] = tot
                                else
                                    dst.seconds = math.max(dst.seconds or 0, tot.seconds or 0)
                                    dst.reconquests = math.max(dst.reconquests or 0, tot.reconquests or 0)
                                end
                                delTot[#delTot + 1] = k
                            end
                        end
                    end
                    for i = 1, #delTot do
                        st.totals[delTot[i]] = nil
                    end
                end
            end
        end
    end
end

function DS.EnsureMemberRecord(name, class, level, rankLvl)
    name = DS.ResolveCanonicalMemberName(name)
    if name == "" then return nil end
    local rec = DS.db.members[name]
    if not rec then
        rec = {
            name = name,
            class = class or "WARRIOR",
            level = level or 1,
            rankLvl = rankLvl ~= nil and rankLvl or 7,
            pts = 0,
            soloKills = 0,
            squadKills = 0,
            deaths = 0,
            bounties = 0,
            vendettas = 0,
            goldRaised = 0,
            bgPlayed = 0,
            bgWins = 0,
            bgTopHeal = 0,
            vouchesGiven = 0,
            currentStreak = 0,
            bestStreak = 0,
            recentSoloKills = {},
            slayerSince = 0,
            reaperPromotedAt = 0,
            version = "",
            lastSeen = DS.Now(),
            online = false,
            zoneID = 0,
        }
        DS.db.members[name] = rec
    else
        rec.name = name
        if class and class ~= "" then rec.class = class end
        if level and level > 0 then rec.level = level end
        if rankLvl ~= nil then rec.rankLvl = rankLvl end
    end
    return rec
end

function DS.RefreshPlayerInfo()
    local full = DS.GetUnitFullName("player")
    if full ~= "" then
        -- Prefer cached full "First Surname" from Guild Roster if UnitName only returned first name
        if not full:find(" ", 1, true) then
            if DS.char and DS.char.fullName and DS.char.fullName:find(" ", 1, true) and DS.IsSamePlayer(full, DS.char.fullName) then
                full = DS.char.fullName
            elseif DS.db and DS.db.members then
                local resolved = DS.ResolveCanonicalMemberName(full)
                if resolved:find(" ", 1, true) then full = resolved end
            end
        elseif DS.char then
            DS.char.fullName = full
        end
        DS.player.name = full
    end

    if _G.UnitClass then
        local _, classFile = _G.UnitClass("player")
        local c = DS.SafeStr(classFile, "")
        if c ~= "" then DS.player.class = c end
    end

    if _G.UnitRace then
        local locRace, raceFile = _G.UnitRace("player")
        local r = DS.SafeStr(raceFile, "")
        if r == "" then r = DS.SafeStr(locRace, "") end
        if r ~= "" then DS.player.race = r end
    end

    if _G.UnitLevel then
        local lvl = DS.SafeNum(_G.UnitLevel("player"), 0)
        if lvl > 0 then DS.player.level = lvl end
    end

    if _G.UnitFactionGroup then
        local fac = DS.SafeStr(_G.UnitFactionGroup("player"), "")
        if fac ~= "" then DS.player.faction = fac end
    end

    if _G.GetGuildInfo then
        local gName, gRankName, gRankIndex = _G.GetGuildInfo("player")
        gName = DS.Trim(DS.SafeStr(gName, ""))
        gRankName = DS.Trim(DS.SafeStr(gRankName, ""))
        gRankIndex = DS.SafeNum(gRankIndex, 7)

        DS.player.guildName = gName ~= "" and gName or nil
        if gName:lower() == DS.GUILD_NAME:lower() then
            DS.player.inGuild = true
            DS.player.rankLvl = DS.RankNameToLevel(gRankName, gRankIndex)
            DS.player.rankName = DS.GetRankInfo(DS.player.rankLvl).name
        else
            DS.player.inGuild = false
            DS.player.rankLvl = 7
            DS.player.rankName = "Outsider"
        end
    end

    if DS.player.inGuild and DS.db then
        DS.DeduplicateMembers()
        local rec = DS.EnsureMemberRecord(DS.player.name, DS.player.class, DS.player.level, DS.player.rankLvl)
        if rec then
            rec.version = DS.VERSION
            rec.online = true
            rec.lastSeen = DS.Now()
            rec.lastAuditAck = DS.Now()
            if DS.player.rankLvl <= 5 and DS.char and DS.char.reaper.slayerSince == 0 then
                DS.char.reaper.slayerSince = DS.Now()
                rec.slayerSince = DS.char.reaper.slayerSince
            end
        end
    end

    DS.FireCallback("PLAYER_INFO_UPDATED", DS.player)
end

function DS.RequestGuildRoster()
    if _G.SetGuildRosterShowOffline then
        pcall(_G.SetGuildRosterShowOffline, true)
    end
    if _G.C_GuildInfo and _G.C_GuildInfo.GuildRoster then
        pcall(_G.C_GuildInfo.GuildRoster)
    elseif _G.GuildRoster then
        pcall(_G.GuildRoster)
    end
end

function DS.SyncGuildRoster()
    if not DS.db or not _G.GetNumGuildMembers then return end
    local numTotal = DS.SafeNum(_G.GetNumGuildMembers(), 0)
    if numTotal <= 0 then return end

    local myGUID = _G.UnitGUID and DS.SafeStr(_G.UnitGUID("player"), "") or ""
    local discoveredMyFullName = nil

    for i = 1, numTotal do
        local name, rankName, rankIndex, level, _, zone, _, _, online, _, classFile, _, _, _, _, _, guid = _G.GetGuildRosterInfo(i)
        local cleanName = DS.NormalizeName(DS.SafeStr(name, ""))
        if cleanName ~= "" then
            local cleanGuid = DS.SafeStr(guid, "")
            -- Discover our exact full "First Surname" directly from the guild roster!
            if (myGUID ~= "" and cleanGuid == myGUID) or (cleanName:find(" ", 1, true) and DS.IsSamePlayer(cleanName, DS.player.name)) then
                discoveredMyFullName = cleanName
            end

            local rLvl = DS.RankNameToLevel(rankName, rankIndex)
            local rec = DS.EnsureMemberRecord(cleanName, DS.SafeStr(classFile, "WARRIOR"), DS.SafeNum(level, 1), rLvl)
            if rec then
                rec.online = DS.SafeBool(online, false)
                rec.zoneName = DS.SafeStr(zone, "")
                if rec.online then
                    rec.lastSeen = DS.Now()
                end
            end
        end
    end

    if discoveredMyFullName and discoveredMyFullName ~= DS.player.name then
        DS.player.name = discoveredMyFullName
        if DS.char then DS.char.fullName = discoveredMyFullName end
        local myRec = DS.EnsureMemberRecord(DS.player.name, DS.player.class, DS.player.level, DS.player.rankLvl)
        if myRec then
            myRec.version = DS.VERSION
            myRec.online = true
        end
    end

    DS.DeduplicateMembers()
    if DS.Map and DS.Map.BroadcastPosition then
        DS.Map.BroadcastPosition()
    end
    DS.FireCallback("PLAYER_INFO_UPDATED", DS.player)
    DS.FireCallback("ROSTER_UPDATED")
end

-- ============================================================================
-- Addon Frame Bootstrap & Core WoW Events
-- ============================================================================

DS.frame = _G.CreateFrame("Frame", "DreadSyndicateCoreFrame")
DS.frame:RegisterEvent("ADDON_LOADED")
DS.frame:RegisterEvent("PLAYER_LOGIN")
DS.frame:RegisterEvent("PLAYER_GUILD_UPDATE")
DS.frame:RegisterEvent("GUILD_ROSTER_UPDATE")
DS.frame:RegisterEvent("PLAYER_LEVEL_UP")
DS.frame:RegisterEvent("PLAYER_ENTERING_WORLD")

DS.frame:SetScript("OnEvent", function(_, event, arg1, ...)
    if event == "ADDON_LOADED" then
        if DS.SafeStr(arg1, "") ~= DS.ADDON_NAME then return end
        _G.DreadSyndicateDB = CopyDefaults(_G.DreadSyndicateDB, DS.DEFAULTS_GLOBAL)
        _G.DreadSyndicateCharDB = CopyDefaults(_G.DreadSyndicateCharDB, DS.DEFAULTS_CHAR)
        DS.db = _G.DreadSyndicateDB
        DS.char = _G.DreadSyndicateCharDB
        DS.DeduplicateMembers()

        DS.FireCallback("DB_READY")
    elseif event == "PLAYER_LOGIN" then
        DS.RefreshPlayerInfo()
        DS.RequestGuildRoster()
        DS.FireCallback("CORE_LOGIN")

        local greet = DS.GetLang() == "ES"
            and ("v" .. DS.VERSION .. " cargado. Usa |cFFC49B3E/ds|r para abrir el panel.")
            or  ("v" .. DS.VERSION .. " loaded. Type |cFFC49B3E/ds|r to open.")
        DS.Print(greet)
    elseif event == "PLAYER_GUILD_UPDATE" then
        DS.RefreshPlayerInfo()
        DS.RequestGuildRoster()
    elseif event == "GUILD_ROSTER_UPDATE" then
        DS.RefreshPlayerInfo()
        DS.SyncGuildRoster()
    elseif event == "PLAYER_LEVEL_UP" then
        local newLevel = DS.SafeNum(arg1, DS.player.level)
        if newLevel > DS.player.level then
            DS.player.level = newLevel
        end
        DS.RefreshPlayerInfo()
        DS.FireCallback("LEVEL_UP", DS.player.level)
    elseif event == "PLAYER_ENTERING_WORLD" then
        DS.RefreshPlayerInfo()
        DS.FireCallback("ENTERING_WORLD")
    end
end)

-- ============================================================================
-- Slash Commands (/ds, /dread)
-- ============================================================================

_G.SLASH_DREADSYNDICATE1 = "/ds"
_G.SLASH_DREADSYNDICATE2 = "/dread"
_G.SlashCmdList["DREADSYNDICATE"] = function(msg)
    local cmd = DS.Trim(msg or ""):lower()
    if cmd == "" then
        DS.FireCallback("TOGGLE_MAIN_FRAME")
    elseif cmd == "sos" then
        if DS.Bounties and DS.Bounties.TriggerSOS then
            DS.Bounties.TriggerSOS()
        end
    elseif cmd == "hud" then
        DS.db.config.showHud = not DS.db.config.showHud
        DS.FireCallback("HUD_TOGGLE", DS.db.config.showHud)
    elseif cmd == "plates" or cmd == "nameplates" then
        DS.db.config.showNameplateBadges = not DS.db.config.showNameplateBadges
        DS.db.config.showInfamyPlates = DS.db.config.showNameplateBadges
        DS.FireCallback("NAMEPLATES_TOGGLE", DS.db.config.showNameplateBadges)
        DS.Print(DS.db.config.showNameplateBadges
            and DS.T("Insignias en barras de vida (Contratos / Infamia): ACTIVADAS.", "Nameplate badges (Bounties / Infamy): ENABLED.")
            or  DS.T("Insignias en barras de vida (Contratos / Infamia): DESACTIVADAS.", "Nameplate badges (Bounties / Infamy): DISABLED."))
    elseif cmd == "shots" or cmd == "screenshots" or cmd == "foto" then
        DS.db.config.autoContractScreenshot = not (DS.db.config.autoContractScreenshot ~= false)
        DS.Print(DS.db.config.autoContractScreenshot
            and DS.T("Foto automática al ejecutar Contrato: ACTIVADA.", "Auto-screenshot on Contract execution: ENABLED.")
            or  DS.T("Foto automática al ejecutar Contrato: DESACTIVADA.", "Auto-screenshot on Contract execution: DISABLED."))
    elseif cmd == "hop" or cmd == "layerhop" then
        DS.db.config.autoHostLayerHop = not (DS.db.config.autoHostLayerHop == true)
        DS.Print(DS.db.config.autoHostLayerHop
            and DS.T("Auto-invitar hermanos al pedir Salto de Capa: ACTIVADO.", "Auto-invite guildmates requesting Layer Hop: ENABLED.")
            or  DS.T("Auto-invitar hermanos al pedir Salto de Capa: MANUAL (confirmación).", "Auto-invite guildmates requesting Layer Hop: MANUAL (prompt)."))
    elseif cmd == "lang" or cmd == "es" or cmd == "en" then
        local nextLang = (cmd == "es" and "ES") or (cmd == "en" and "EN") or (DS.GetLang() == "ES" and "EN" or "ES")
        DS.SetLang(nextLang)
        DS.Print("Language / Idioma: " .. nextLang)
    elseif cmd == "testkill" then
        if DS.Combat and DS.Combat.SimulateKill then DS.Combat.SimulateKill() end
    elseif cmd == "testfall" then
        if DS.Combat and DS.Combat.SimulateFall then DS.Combat.SimulateFall() end
    elseif cmd == "testslayer" then
        DS.FireCallback("SHOW_GRADUATION", { name = DS.player.name, rank = "Slayer", branch = DS.char.trialBranch })
    elseif cmd == "testreaper" then
        DS.FireCallback("SHOW_GRADUATION", { name = DS.player.name, rank = "Reaper", branch = DS.char.trialBranch })
    elseif cmd == "testoath" then
        DS.FireCallback("OPEN_ONBOARDING", true)
    elseif cmd == "resetpos" then
        if DS.char then
            DS.char.hudPos = { point = "TOP", x = 0, y = -6 }
            DS.char.bannerPos = nil
            DS.char.broadcastPos = nil
        end
        DS.FireCallback("RESET_OVERLAY_POS")
        DS.Print(DS.T("Posiciones del HUD y avisos restablecidas.", "HUD and alert banner positions reset."))
    elseif cmd == "debug" then
        DS.db.config.debug = not DS.db.config.debug
        DS.Print("Debug: " .. tostring(DS.db.config.debug))
    else
        DS.Print("/ds | /ds sos | /ds hud | /ds plates | /ds shots | /ds hop | /ds resetpos | /ds es | /ds en")
    end
end
