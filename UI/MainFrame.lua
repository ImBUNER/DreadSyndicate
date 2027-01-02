-- DreadSyndicate: Main 860x580 Fixed-Height Window (9 Member Views + Public Portal)
-- Strict pagination, Prospect lockouts, first-visit guides, fixed ES/EN switch above Report button.

local _, DS = ...
DS.MainFrame = {}

local frame
local activeTab = "OVERVIEW"
local subState = {
    overviewMode = "PROSPECT", -- PROSPECT or REAPER
    ledgerPage = 1, ledgerFilter = "ALL", ledgerSearch = "",
    bountyPage = 1, bountyFilter = "ALL", bountyHistMode = "ALL", bountyMinGold = "", bountySearch = "",
    warGuildInput = "", warReasonInput = "",
    bgPage = 1, bgFilter = "ALL", bgSearch = "",
    opsSub = "SQUADS", opsPage = 1,
    mapPage = 1, mapSort = "ZONE", mapSearch = "", mapLegendOpen = false,
    rankPage = 1,
    infamyPage = 1, infamyCat = "ALL",
    cmdSub = "INBOX", cmdPage = 1, inboxFilter = "PENDING", auditFilter = "ALL", gmFolder = "ACTIVE", gmCat = "ALL",
    recruitDraftES = nil, recruitDraftEN = nil,
    publicTab = "HIRE", clientHistPage = 1,
    showGuide = false,
}

local MEMBER_TABS = {
    { id = "OVERVIEW", label = "TAB_OVERVIEW", prospectAllowed = true  },
    { id = "LEDGER",   label = "TAB_LEDGER",   prospectAllowed = false },
    { id = "BOUNTIES", label = "TAB_BOUNTIES", prospectAllowed = false },
    { id = "BGS",      label = "TAB_BGS",      prospectAllowed = false },
    { id = "OPS",      label = "TAB_OPS",      prospectAllowed = false },
    { id = "MAP",      label = "TAB_MAP",      prospectAllowed = false },
    { id = "RANKINGS", label = "TAB_RANKINGS", prospectAllowed = false },
    { id = "INFAMY",   label = "TAB_INFAMY",   prospectAllowed = false },
    { id = "COMMAND",  label = "TAB_COMMAND",  prospectAllowed = false, commandOnly = true },
}

-- ============================================================================
-- Helper: Paginator Bar & First-Visit Guide
-- ============================================================================

local function AddPaginator(parent, track, curPage, totalPages, onPage)
    local bar = track(DS.UI.CreatePanel(nil, parent, 632, 26, DS.COLORS.OBSIDIAN_CARD, DS.COLORS.BORDER, 1))
    bar:SetPoint("BOTTOMLEFT", 0, 0)

    local prev = DS.UI.CreateButton(bar, DS.L("PREV"), 76, 20, "ghost", function()
        if curPage > 1 then onPage(curPage - 1) end
    end)
    prev:SetPoint("LEFT", 6, 0)

    local lbl = DS.UI.CreateLabel(bar, DS.L("PAGE_OF", curPage, totalPages), 11, DS.COLORS.STEEL_DIM, "CENTER")
    lbl:SetPoint("CENTER", 0, 0)

    local nxt = DS.UI.CreateButton(bar, DS.L("NEXT"), 76, 20, "ghost", function()
        if curPage < totalPages then onPage(curPage + 1) end
    end)
    nxt:SetPoint("RIGHT", -6, 0)
    return bar
end

local function RenderTabGuide(c, track, tabId, yTop)
    local guide = DS.TAB_GUIDES[tabId]
    if not guide or DS.IsProspect() then return yTop end
    local unseen = DS.char and DS.char.seenGuides and not DS.char.seenGuides[tabId]
    if not unseen and not subState.showGuide then return yTop end

    local box = track(DS.UI.CreateCard(c, 632, 44, DS.COLORS.GOLD))
    box:SetPoint("TOPLEFT", 0, yTop)
    local txt = DS.UI.CreateLabel(box, guide[DS.GetLang()] or guide.EN, 10, DS.COLORS.BONE, "LEFT")
    txt:SetWidth(545)
    txt:SetPoint("LEFT", 10, 0)
    local okBtn = DS.UI.CreateButton(box, "OK", 54, 22, "gold", function()
        if DS.char then DS.char.seenGuides[tabId] = true end
        subState.showGuide = false
        DS.MainFrame.Refresh()
    end)
    okBtn:SetPoint("RIGHT", -8, 0)
    return yTop - 52
end

-- ============================================================================
-- View 1: Overview & Trials (Prospect->Slayer 40+ & Slayer->Reaper 60+30d)
-- ============================================================================

local function RenderOverview(c, track)
    local y = 0

    -- 1-line compact Event banner if any official event is scheduled (gold border if Dread Lord)
    local latestEv = DS.Ops and DS.Ops.GetLatestUnreadEvent and DS.Ops.GetLatestUnreadEvent() or nil
    if latestEv and not DS.IsProspect() then
        local isLord = (latestEv.authorRank == 0)
        local strip = track(DS.UI.CreateCard(c, 632, 30, isLord and DS.COLORS.GOLD_BRIGHT or DS.COLORS.CRIMSON_BORDER))
        strip:SetPoint("TOPLEFT", 0, y)
        local evTxt = DS.UI.CreateLabel(strip,
            string.format("|c%s[%s]|r %s  ·  %s%s",
                isLord and DS.COLORS.HEX_GOLD or DS.COLORS.HEX_BRIGHT,
                DS.T("EVENTO", "EVENT"),
                latestEv.title, latestEv.whenText,
                latestEv.prizeGold > 0 and (" · " .. latestEv.prizeGold .. "g") or ""),
            11, DS.COLORS.BONE, "LEFT")
        evTxt:SetPoint("LEFT", 10, 0)
        local goBtn = DS.UI.CreateButton(strip, DS.T("Ver Eventos >", "Events >"), 102, 20, isLord and "gold" or "crimson", function()
            latestEv.unread = false
            activeTab = "OPS"
            subState.opsSub = "EVENTS"
            DS.MainFrame.Refresh()
        end)
        goBtn:SetPoint("RIGHT", -6, 0)
        y = y - 38
    end

    -- Top KPI Summary Strip (4 compact cards)
    local me = DS.EnsureMemberRecord(DS.player.name, DS.player.class, DS.player.level, DS.player.rankLvl) or {}
    local kpis = {
        { label = DS.T("Crédito Sindicato", "Syndicate Credit"), val = tostring(me.pts or 0) .. " pts", col = DS.COLORS.GOLD_BRIGHT },
        { label = DS.T("Solo Kills", "Solo Kills"),               val = tostring(me.soloKills or 0),    col = DS.COLORS.CRIMSON_BRIGHT },
        { label = DS.T("Racha Viva", "Live Streak"),              val = tostring(me.currentStreak or 0), col = DS.COLORS.BONE },
        { label = DS.T("BGs Ganadas", "BG Wins"),                 val = tostring(me.bgWins or 0) .. "/" .. tostring(me.bgPlayed or 0), col = DS.COLORS.GREEN },
    }
    for i = 1, 4 do
        local k = track(DS.UI.CreateCard(c, 152, 54, DS.COLORS.BORDER))
        k:SetPoint("TOPLEFT", (i - 1) * 160, y)
        local kl = DS.UI.CreateLabel(k, kpis[i].label, 10, DS.COLORS.STEEL_DIM, "LEFT")
        kl:SetPoint("TOPLEFT", 10, -8)
        local kv = DS.UI.CreateLabel(k, kpis[i].val, 15, kpis[i].col, "LEFT")
        kv:SetPoint("BOTTOMLEFT", 10, 8)
    end
    y = y - 64

    -- Reaper+ (rankLvl 0..4: Dread Lord, Consul, Commander, Warden, Reaper) see Executive Syndicate Dashboard (NO trials!)
    if DS.IsReaperOrHigher() then
        local rInfo = DS.GetRankInfo(DS.player.rankLvl)
        local recog = DS.RANK_RECOGNITION[DS.player.rankLvl] or DS.RANK_RECOGNITION[4]
        local lang = DS.GetLang()
        local titles = DS.Infamy and DS.Infamy.GetPlayerTitles and DS.Infamy.GetPlayerTitles(DS.player.name) or {}

        -- 1. Rank & Privileges Prestige Card
        local pCard = track(DS.UI.CreateCard(c, 632, 118, DS.IsGM() and DS.COLORS.GOLD or DS.COLORS.CRIMSON_BORDER))
        pCard:SetPoint("TOPLEFT", 0, y)
        pCard._isExecutiveOverview = true

        local pHead = DS.UI.CreateLabel(pCard,
            string.format("|c%s%s|r  ·  %s", rInfo.hex, rInfo.name, recog.epithet[lang] or ""),
            13, DS.COLORS.GOLD_BRIGHT, "LEFT")
        pHead:SetPoint("TOPLEFT", 14, -12)

        local titleLine = (#titles > 0)
            and (DS.T("Títulos activos: ", "Active titles: ") .. "|cFFC49B3E" .. table.concat(titles, " · ") .. "|r")
            or  DS.T("Sin trono activo aún — compite en el Salón de la Infamia", "No active throne yet — compete in the Hall of Infamy")
        local tLbl = DS.UI.CreateLabel(pCard, titleLine, 10, DS.COLORS.BONE, "LEFT")
        tLbl:SetPoint("TOPLEFT", 14, -34)

        local perkLbl = DS.UI.CreateLabel(pCard, recog.perks[lang] or "", 10, DS.COLORS.STEEL_DIM, "LEFT")
        perkLbl:SetWidth(600)
        perkLbl:SetPoint("TOPLEFT", 14, -54)

        local trLine = DS.T("Tesorero Oficial (Correo): ", "Official Mail Treasurer: ") .. "|cFFC49B3E" .. ((DS.db.config and DS.db.config.treasurer) or "Indulgencio Diezmos") .. "|r"
        local trLbl = DS.UI.CreateLabel(pCard, trLine, 10, DS.COLORS.BONE, "LEFT")
        trLbl:SetPoint("BOTTOMLEFT", 14, 12)
        y = y - 128

        -- 2. Live Syndicate Pulse (4 compact status cards)
        DS.DeduplicateMembers()
        local onlineCnt, activeBnt, prospectCnt, pendingCmd = 0, 0, 0, 0
        for _, m in pairs(DS.db.members or {}) do if m.online then onlineCnt = onlineCnt + 1 end end
        for i = 1, #(DS.db.bounties or {}) do if DS.db.bounties[i].status == "ACTIVE" then activeBnt = activeBnt + 1 end end
        for _ in pairs(DS.db.prospectQueue or {}) do prospectCnt = prospectCnt + 1 end
        if DS.IsCommand() then
            for i = 1, #(DS.db.applications or {}) do if not DS.db.applications[i].archived then pendingCmd = pendingCmd + 1 end end
            if DS.IsGM() then
                for i = 1, #(DS.db.gmInbox or {}) do if not DS.db.gmInbox[i].archived and DS.db.gmInbox[i].status ~= "RESOLVED" then pendingCmd = pendingCmd + 1 end end
            end
        end

        local pulse = {
            { lbl = DS.T("Conectados", "Online Now"),           val = tostring(onlineCnt),                   col = DS.COLORS.GREEN },
            { lbl = DS.T("Contratos / Vendettas", "Active Hunts"), val = tostring(activeBnt),                col = DS.COLORS.GOLD_BRIGHT },
            { lbl = DS.T("Prospects en Cola BG", "Prospects BG"),  val = tostring(prospectCnt),              col = DS.COLORS.BONE },
            DS.IsCommand()
                and { lbl = DS.IsGM() and DS.T("Bandeja Mando + GM", "Command + GM") or DS.T("Pendientes Mando", "Command Inbox"), val = tostring(pendingCmd), col = pendingCmd > 0 and DS.COLORS.CRIMSON_BRIGHT or DS.COLORS.STEEL_DIM }
                or  { lbl = DS.T("Escuadras / Eventos", "Squads / Events"), val = tostring(#(DS.db.squads or {})) .. " / " .. tostring(#(DS.db.events or {})), col = DS.COLORS.GOLD },
        }
        for i = 1, 4 do
            local pc = track(DS.UI.CreateCard(c, 152, 56, DS.COLORS.BORDER))
            pc:SetPoint("TOPLEFT", (i - 1) * 160, y)
            local l1 = DS.UI.CreateLabel(pc, pulse[i].lbl, 10, DS.COLORS.STEEL_DIM, "LEFT")
            l1:SetPoint("TOPLEFT", 10, -8)
            local l2 = DS.UI.CreateLabel(pc, pulse[i].val, 15, pulse[i].col, "LEFT")
            l2:SetPoint("BOTTOMLEFT", 10, 8)
        end
        y = y - 68

        -- 3. Recent Activity Card (last 3 Blood Ledger entries) + Quick Actions
        local actCard = track(DS.UI.CreateCard(c, 632, 162, DS.COLORS.BORDER))
        actCard:SetPoint("TOPLEFT", 0, y)
        local aTitle = DS.UI.CreateLabel(actCard, DS.T("ACTIVIDAD RECIENTE DEL SINDICATO", "RECENT SYNDICATE ACTIVITY"), 11, DS.COLORS.GOLD, "LEFT")
        aTitle:SetPoint("TOPLEFT", 14, -10)

        local shown = math.min(3, #(DS.db.bloodLedger or {}))
        if shown == 0 then
            local none = DS.UI.CreateLabel(actCard, DS.T("Aún no hay bajas registradas en el Libro de Sangre.", "No open-world kills or falls logged yet."), 11, DS.COLORS.STEEL_DIM, "LEFT")
            none:SetPoint("TOPLEFT", 14, -36)
        else
            for i = 1, shown do
                local e = DS.db.bloodLedger[i]
                local zName = DS.Data.GetZoneName(e.mapID, e.zoneText)
                local line = string.format("[%s]  %s -> %s  ·  %s  (%s)",
                    DS.L("TYPE_" .. (e.killType or "SOLO")), e.killer or "", e.victim or "", zName, DS.FormatTimeAgo(e.ts))
                local l = DS.UI.CreateLabel(actCard, line, 10, e.killType == "LOSS" and DS.COLORS.ASH or DS.COLORS.BONE, "LEFT")
                l:SetPoint("TOPLEFT", 14, -32 - (i - 1) * 22)
            end
        end

        -- Quick Action Buttons inside bottom of Activity Card
        local qa1 = DS.UI.CreateButton(actCard, DS.L("TAB_BOUNTIES"), 144, 26, "crimson", function() activeTab = "BOUNTIES"; DS.MainFrame.Refresh() end)
        qa1:SetPoint("BOTTOMLEFT", 14, 12)
        local qa2 = DS.UI.CreateButton(actCard, DS.L("TAB_MAP"), 144, 26, "ghost", function() activeTab = "MAP"; DS.MainFrame.Refresh() end)
        qa2:SetPoint("LEFT", qa1, "RIGHT", 8, 0)
        local qa3 = DS.UI.CreateButton(actCard, DS.L("TAB_INFAMY"), 144, 26, "ghost", function() activeTab = "INFAMY"; DS.MainFrame.Refresh() end)
        qa3:SetPoint("LEFT", qa2, "RIGHT", 8, 0)
        if DS.IsCommand() then
            local qa4 = DS.UI.CreateButton(actCard, DS.IsGM() and DS.L("CMD_GM_VAULT") or DS.L("TAB_COMMAND"), 144, 26, "gold", function()
                activeTab = "COMMAND"
                if DS.IsGM() then subState.cmdSub = "GM_VAULT" end
                DS.MainFrame.Refresh()
            end)
            qa4:SetPoint("LEFT", qa3, "RIGHT", 8, 0)
        end
        return
    end

    -- Slayer / Associate (rankLvl 5..6) -> Elite Trials (Slayer -> Reaper)
    -- Prospect (rankLvl 7) -> Initiation Trials (Prospect -> Slayer)
    local showReaper = not DS.IsProspect()

    -- Branch Switcher (Combat DPS/Tank vs Healer)
    local br = DS.char.trialBranch or "COMBAT"
    local brC = track(DS.UI.CreateButton(c, DS.L("TRIAL_BRANCH_COMBAT"), 210, 24, br == "COMBAT" and "crimson" or "ghost", function()
        DS.Trials.SetBranch("COMBAT")
    end))
    brC:SetPoint("TOPLEFT", 0, y)
    local brH = track(DS.UI.CreateButton(c, DS.L("TRIAL_BRANCH_HEALER"), 175, 24, br == "HEALER" and "crimson" or "ghost", function()
        DS.Trials.SetBranch("HEALER")
    end))
    brH:SetPoint("LEFT", brC, "RIGHT", 8, 0)

    -- Silent Prospect BG Queue Toggle (ONLY visible to Prospects)
    if DS.IsProspect() then
        local seeking = DS.char.prospect.seekingBG
        local seekBtn = track(DS.UI.CreateButton(c, seeking and DS.L("PROSPECT_SEEK_OFF") or DS.L("PROSPECT_SEEK_ON"),
            210, 24, seeking and "gold" or "crimson", function()
                DS.Trials.ToggleProspectBGQueue()
            end))
        seekBtn:SetPoint("TOPRIGHT", 0, y)
    end
    y = y - 32

    -- Trials Card
    local prog = showReaper and DS.Trials.GetReaperProgress() or DS.Trials.GetProspectProgress()
    local card = track(DS.UI.CreateCard(c, 632, 340, showReaper and DS.COLORS.GOLD or DS.COLORS.CRIMSON_BORDER))
    card:SetPoint("TOPLEFT", 0, y)

    local tTitle = DS.UI.CreateLabel(card, showReaper and DS.L("TRIAL_REAPER_TITLE") or DS.L("TRIAL_PROSPECT_TITLE"),
        13, showReaper and DS.COLORS.GOLD_BRIGHT or DS.COLORS.CRIMSON_BRIGHT, "LEFT")
    tTitle:SetPoint("TOPLEFT", 14, -12)

    local rightMeta = showReaper
        and (DS.L("TENURE_DAYS", prog.tenureDays, prog.minTenure) .. " · " .. DS.L("NO_DEADLINE"))
        or  DS.L("DAYS_LEFT", prog.daysLeft)
    local metaLbl = DS.UI.CreateLabel(card, rightMeta, 11, DS.COLORS.GOLD, "RIGHT")
    metaLbl:SetPoint("TOPRIGHT", -14, -14)

    local innerY = -40
    if not prog.active then
        local pauseBox = DS.UI.CreateCard(card, 604, 42, DS.COLORS.GOLD)
        pauseBox:SetPoint("TOPLEFT", 14, innerY)
        local pMsg = showReaper
            and DS.L("TRIAL_BELOW_60", DS.player.level)
            or  DS.L("TRIAL_BELOW_40", DS.player.level)
        local pl = DS.UI.CreateLabel(pauseBox, pMsg, 11, DS.COLORS.GOLD_BRIGHT, "CENTER")
        pl:SetWidth(580)
        pl:SetPoint("CENTER", 0, 0)
        innerY = innerY - 52
    end

    for i = 1, #prog.reqs do
        local r = prog.reqs[i]
        local rLbl = DS.UI.CreateLabel(card, r.label, 11, r.done and DS.COLORS.GREEN or DS.COLORS.BONE, "LEFT")
        rLbl:SetPoint("TOPLEFT", 14, innerY)
        local bar = DS.UI.CreateProgressBar(card, 604, 15, r.done and DS.COLORS.GREEN or (showReaper and DS.COLORS.GOLD or DS.COLORS.CRIMSON))
        bar:SetPoint("TOPLEFT", 14, innerY - 16)
        bar:SetProgress(r.cur, r.goal)
        innerY = innerY - 40
    end
end

-- ============================================================================
-- View 2: Blood Ledger (Open-World PvP Only, Search + Type Filter + Pagination)
-- ============================================================================

local function RenderLedger(c, track)
    local y = RenderTabGuide(c, track, "LEDGER", 0)

    local search = track(DS.UI.CreateInput(c, 168, 24, DS.L("SEARCH")))
    search:SetPoint("TOPLEFT", 0, y)
    search:SetText(subState.ledgerSearch)
    search._onChange = function(t) subState.ledgerSearch = t end
    search._onSubmit = function(t) subState.ledgerSearch = t; subState.ledgerPage = 1; DS.MainFrame.Refresh() end

    local types = {
        { id = "ALL",      w = 56 },
        { id = "SOLO",     w = 56 },
        { id = "SQUAD",    w = 82 },
        { id = "BOUNTY",   w = 84 },
        { id = "VENDETTA", w = 84 },
        { id = "LOSS",     w = 58 },
    }
    local xOff = 176
    for i = 1, #types do
        local tp = types[i].id
        local bw = types[i].w
        local lbl = tp == "ALL" and DS.L("ALL") or DS.L("TYPE_" .. tp)
        local btn = track(DS.UI.CreateButton(c, lbl, bw, 24, subState.ledgerFilter == tp and "crimson" or "ghost", function()
            subState.ledgerFilter = tp; subState.ledgerPage = 1; DS.MainFrame.Refresh()
        end))
        btn:SetPoint("TOPLEFT", xOff, y)
        xOff = xOff + bw + 5
    end
    y = y - 34

    -- Filter entries
    local filtered = {}
    local q = DS.Trim(subState.ledgerSearch):lower()
    for i = 1, #DS.db.bloodLedger do
        local e = DS.db.bloodLedger[i]
        local okType = (subState.ledgerFilter == "ALL") or (e.killType == subState.ledgerFilter)
        local okSearch = (q == "")
            or (e.killer or ""):lower():find(q, 1, true)
            or (e.victim or ""):lower():find(q, 1, true)
            or DS.Data.ZoneMatchesSearch(e.mapID, e.zoneText, q)
        if okType and okSearch then filtered[#filtered + 1] = e end
    end

    local pageItems, curP, totP = DS.UI.Paginate(filtered, subState.ledgerPage, 8)
    subState.ledgerPage = curP

    if #pageItems == 0 then
        local empty = track(DS.UI.CreateLabel(c, DS.T("Sin combates registrados con estos filtros.", "No open-world kills matching these filters."), 12, DS.COLORS.STEEL_DIM, "CENTER"))
        empty:SetPoint("CENTER", 0, 20)
    else
        for i = 1, #pageItems do
            local e = pageItems[i]
            local isLoss = (e.killType == "LOSS")
            local row = track(DS.UI.CreateCard(c, 632, 42, isLoss and DS.COLORS.ASH or DS.COLORS.BORDER))
            row:SetPoint("TOPLEFT", 0, y)

            local badge = DS.UI.CreateLabel(row, "[" .. DS.L("TYPE_" .. (e.killType or "SOLO")) .. "]", 10,
                isLoss and DS.COLORS.ASH or (e.killType == "BOUNTY" and DS.COLORS.GOLD_BRIGHT or DS.COLORS.CRIMSON_BRIGHT), "LEFT")
            badge:SetPoint("TOPLEFT", 10, -7)

            local zName = DS.Data.GetZoneName(e.mapID, e.zoneText)
            local sub = DS.UI.CreateLabel(row, string.format("%s (%.1f, %.1f)  ·  %s", zName, e.x or 0, e.y or 0, DS.FormatTimeAgo(e.ts)), 10, DS.COLORS.STEEL_DIM, "LEFT")
            sub:SetPoint("LEFT", badge, "RIGHT", 8, 0)

            local enemyMeta = isLoss
                and DS.Data.FormatUnitMeta(e.killerLevel, e.killerClass, e.killerRace)
                or  DS.Data.FormatUnitMeta(e.victimLevel, e.victimClass, e.victimRace)
            local metaSuffix = (enemyMeta ~= "") and ("  (" .. enemyMeta .. ")") or ""
            local rowLine = isLoss
                and string.format("%s%s  ->  %s", e.killer or "", metaSuffix, e.victim or "")
                or  string.format("%s  ->  %s%s", e.killer or "", e.victim or "", metaSuffix)
            local names = DS.UI.CreateLabel(row, rowLine, 11, DS.COLORS.BONE, "LEFT")
            names:SetWidth(548)
            names:SetPoint("BOTTOMLEFT", 10, 6)

            local ptsLbl = DS.UI.CreateLabel(row, e.pts > 0 and ("+" .. e.pts .. " pts") or "", 10, DS.COLORS.GOLD, "RIGHT")
            ptsLbl:SetPoint("TOPRIGHT", -74, -7)

            local pinBtn = DS.UI.CreateButton(row, DS.T("Mapa", "Map"), 58, 22, "ghost", function()
                DS.Map.FocusLocation(e.mapID, e.x, e.y, (e.killer or "") .. " -> " .. (e.victim or ""), isLoss)
            end)
            pinBtn:SetPoint("RIGHT", -8, 0)
            y = y - 48
        end
    end

    AddPaginator(c, track, curP, totP, function(p) subState.ledgerPage = p; DS.MainFrame.Refresh() end)
end

-- ============================================================================
-- View 3: Bounties & Vendetta (2x2 Paginated Grid, Free Min Gold, 40/60/70, Plan A/B)
-- ============================================================================

local function FormatPaymentPill(pStat, gold)
    if (tonumber(gold) or 0) <= 0 or pStat == "NA" then return "" end
    if pStat == "PAID" then
        return "  |cFF4ADE80[" .. DS.T("PAGADO", "PAID") .. "]|r"
    elseif pStat == "UNPAID" then
        return "  |cFFE03540[" .. DS.T("IMPAGO", "UNPAID") .. "]|r"
    else
        return "  |cFFF0C759[" .. DS.T("PAGO PEND.", "PAY PENDING") .. "]|r"
    end
end

local function CreateMiniKPI(parent, w, h, topColor, title, value, subText)
    local box = _G.CreateFrame("Frame", nil, parent)
    box:SetSize(w, h)
    local bg = box:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetTexture(DS.MEDIA.FLAT)
    bg:SetVertexColor(0.08, 0.07, 0.09, 0.90)
    local bar = box:CreateTexture(nil, "ARTWORK")
    bar:SetPoint("TOPLEFT", 0, 0); bar:SetPoint("TOPRIGHT", 0, 0); bar:SetHeight(2)
    bar:SetTexture(DS.MEDIA.FLAT)
    local tc = topColor or DS.COLORS.GOLD
    bar:SetVertexColor(tc[1], tc[2], tc[3], 0.95)
    local tLbl = DS.UI.CreateLabel(box, title, 9, DS.COLORS.STEEL_DIM, "LEFT")
    tLbl:SetPoint("TOPLEFT", 8, -6)
    local vLbl = DS.UI.CreateLabel(box, value, 12, tc, "LEFT")
    vLbl:SetPoint("TOPLEFT", 8, -19)
    if subText and subText ~= "" then
        local sLbl = DS.UI.CreateLabel(box, subText, 9, DS.COLORS.STEEL_DIM, "LEFT")
        sLbl:SetPoint("TOPLEFT", 8, -34)
    end
    return box
end

local function RenderBounties(c, track)
    local y = RenderTabGuide(c, track, "BOUNTIES", 0)
    if subState.bountyFilter ~= "BOUNTY" and subState.bountyFilter ~= "VENDETTA"
        and subState.bountyFilter ~= "WAR" and subState.bountyFilter ~= "HISTORY" then
        subState.bountyFilter = "BOUNTY"
    end

    if DS.Bounties and DS.Bounties.DeduplicateVendettas then DS.Bounties.DeduplicateVendettas() end
    if subState.bountyFilter == "BOUNTY" and DS.Bounties and DS.Bounties.MarkAllActiveSeen then
        DS.Bounties.MarkAllActiveSeen()
    end
    -- Count active contracts, vendettas, enemy guilds at war, and executed history for subtab badges
    local cntBnt, cntVend, cntHist = 0, 0, 0
    for i = 1, #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b.status == "ACTIVE" then
            if b.kind == "BOUNTY" then cntBnt = cntBnt + 1 else cntVend = cntVend + 1 end
        elseif b.status == "EXECUTED" then
            cntHist = cntHist + 1
        end
    end
    local warGuilds = (DS.Bounties and DS.Bounties.GetEnemyGuilds and DS.Bounties.GetEnemyGuilds()) or {}
    local cntWar = #warGuilds

    -- Row 1: Dedicated Subtabs — Gold Contracts, Vendettas (48h), Blood War Guilds, and History
    local tabB = track(DS.UI.CreateButton(c,
        DS.T("Contratos (" .. cntBnt .. ")", "Contracts (" .. cntBnt .. ")"),
        124, 26, subState.bountyFilter == "BOUNTY" and "gold" or "ghost", function()
            subState.bountyFilter = "BOUNTY"; subState.bountyPage = 1; DS.MainFrame.Refresh()
        end))
    tabB:SetPoint("TOPLEFT", 0, y)

    local tabV = track(DS.UI.CreateButton(c,
        "Vendettas (" .. cntVend .. ")",
        116, 26, subState.bountyFilter == "VENDETTA" and "crimson" or "ghost", function()
            subState.bountyFilter = "VENDETTA"; subState.bountyPage = 1; DS.MainFrame.Refresh()
        end))
    tabV:SetPoint("LEFT", tabB, "RIGHT", 6, 0)

    local tabW = track(DS.UI.CreateButton(c,
        DS.T("Guerra (" .. cntWar .. ")", "Blood War (" .. cntWar .. ")"),
        112, 26, subState.bountyFilter == "WAR" and "crimson" or "ghost", function()
            subState.bountyFilter = "WAR"; subState.bountyPage = 1; DS.MainFrame.Refresh()
        end))
    tabW:SetPoint("LEFT", tabV, "RIGHT", 6, 0)

    local tabH = track(DS.UI.CreateButton(c,
        DS.T("Historial (" .. cntHist .. ")", "History (" .. cntHist .. ")"),
        112, 26, subState.bountyFilter == "HISTORY" and "gold" or "ghost", function()
            subState.bountyFilter = "HISTORY"; subState.bountyPage = 1; DS.MainFrame.Refresh()
        end))
    tabH:SetPoint("LEFT", tabW, "RIGHT", 6, 0)

    -- Manual Weekly Vendetta Quick Button (uses full First+Surname, enemy players only)
    local quota, rem = DS.Bounties.GetWeeklyVendettaInfo()
    local qText = (quota == nil) and "∞" or (rem .. "/" .. quota)
    local vBtn = track(DS.UI.CreateButton(c, "+ Vendetta (" .. qText .. ")", 132, 26, "gold", function()
        local isPlayer = _G.UnitExists and _G.UnitIsPlayer and DS.SafeBool(_G.UnitIsPlayer("target"), false)
        local isEnemy = _G.UnitIsEnemy and DS.SafeBool(_G.UnitIsEnemy("player", "target"), false)
        local target = (isPlayer and isEnemy) and DS.GetUnitFullName("target") or ""
        if target == "" then
            DS.Print(DS.T("Selecciona un jugador enemigo (Alianza) en target para marcar Vendetta manual.", "Target an enemy (Alliance) player to place a manual Vendetta."))
            return
        end
        local tClass, tRace = "", ""
        if _G.UnitClass then
            local _, cl = _G.UnitClass("target")
            tClass = DS.SafeStr(cl, "")
        end
        if _G.UnitRace then
            local _, rc = _G.UnitRace("target")
            tRace = DS.SafeStr(rc, "")
        end
        local tLvl = _G.UnitLevel and DS.SafeNum(_G.UnitLevel("target"), 60) or 60
        if tLvl < 0 then tLvl = 60 end
        DS.Bounties.PublishManualVendetta(target, tClass, 0, "Manual", tLvl, tRace)
        subState.bountyFilter = "VENDETTA"
        DS.MainFrame.Refresh()
    end))
    vBtn:SetPoint("TOPRIGHT", 0, y)
    vBtn:SetScript("OnEnter", function(self)
        if not _G.GameTooltip then return end
        _G.GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        _G.GameTooltip:SetText(DS.T("Marcar Vendetta Manual (48h)", "Place Manual Vendetta (48h)"), 0.94, 0.78, 0.35)
        _G.GameTooltip:AddLine(DS.T(
            "Marca al jugador enemigo que tengas en objetivo (target) sin esperar a que te mate.",
            "Marks your current enemy target as a 48h Vendetta without waiting to be slain."
        ), 0.85, 0.82, 0.77, true)
        _G.GameTooltip:AddLine(
            quota == nil
                and DS.T("Tu cuota semanal: Ilimitada (∞) por rango de Mando.", "Your weekly quota: Unlimited (∞) as Command rank.")
                or  DS.T("Tu cuota semanal restante: " .. rem .. " de " .. quota .. ".", "Your remaining weekly quota: " .. rem .. " of " .. quota .. "."),
            0.54, 0.52, 0.50, true)
        _G.GameTooltip:Show()
    end)
    vBtn:SetScript("OnLeave", function()
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)
    y = y - 34

    -- ========================================================================
    -- Subtab: Blood War Against Entire Alliance Guilds (Guild-Wide KOS)
    -- ========================================================================
    if subState.bountyFilter == "WAR" then
        if DS.IsCommand() then
            local gIn = track(DS.UI.CreateInput(c, 186, 24, DS.T("Hermandad Alianza...", "Alliance guild...")))
            gIn:SetPoint("TOPLEFT", 0, y)
            gIn:SetText(subState.warGuildInput or "")
            gIn._onChange = function(t) subState.warGuildInput = t end

            local rIn = track(DS.UI.CreateInput(c, 214, 24, DS.T("Motivo de guerra (opcional)...", "Casus belli (optional)...")))
            rIn:SetPoint("LEFT", gIn, "RIGHT", 6, 0)
            rIn:SetText(subState.warReasonInput or "")
            rIn._onChange = function(t) subState.warReasonInput = t end

            local addWarBtn = track(DS.UI.CreateButton(c, DS.T("Declarar Guerra", "Declare War"), 118, 24, "crimson", function()
                local gText = DS.Trim(gIn:GetText() or "")
                local rText = DS.Trim(rIn:GetText() or "")
                if gText == "" then
                    DS.Print(DS.T("Escribe el nombre de la hermandad enemiga o usa '+ Target'.", "Enter the enemy guild name or click '+ Target'."))
                    return
                end
                local entry = DS.Bounties.AddEnemyGuild(gText, rText)
                if entry then
                    subState.warGuildInput = ""
                    subState.warReasonInput = ""
                    DS.MainFrame.Refresh()
                end
            end))
            addWarBtn:SetPoint("LEFT", rIn, "RIGHT", 6, 0)

            local tgtWarBtn = track(DS.UI.CreateButton(c, DS.T("+ Target", "+ Target"), 96, 24, "gold", function()
                local rText = DS.Trim(rIn:GetText() or "")
                local entry, err = DS.Bounties.AddEnemyGuildFromTarget(rText)
                if entry then
                    subState.warGuildInput = ""
                    subState.warReasonInput = ""
                    DS.MainFrame.Refresh()
                elseif err == "NO_GUILD" then
                    DS.Print(DS.T("El jugador enemigo en target no pertenece a ninguna hermandad.", "Your enemy target does not belong to any guild."))
                else
                    DS.Print(DS.T("Selecciona un jugador enemigo (Alianza) con hermandad en target.", "Target an enemy (Alliance) player who is in a guild."))
                end
            end))
            tgtWarBtn:SetPoint("TOPRIGHT", 0, y)
            y = y - 32
        else
            local warInfo = track(DS.UI.CreateLabel(c,
                DS.T("Hermandades Alianza en Guerra de Sangre: alerta de radar, icono 2D en placa de vida y marca en tooltip.",
                     "Alliance Guilds under Blood War: automatic proximity alert, 2D nameplate badge, and tooltip mark."),
                10, DS.COLORS.GOLD, "LEFT"))
            warInfo:SetPoint("TOPLEFT", 2, y - 4)
            y = y - 24
        end

        local pageItems, curP, totP = DS.UI.Paginate(warGuilds, subState.bountyPage, 4)
        subState.bountyPage = curP
        if #pageItems == 0 then
            local empty = track(DS.UI.CreateLabel(c,
                DS.T("No hay hermandades enemigas declaradas en Guerra de Sangre actualmente.",
                     "No enemy Alliance guilds are currently under Blood War."),
                12, DS.COLORS.STEEL_DIM, "CENTER"))
            empty:SetPoint("CENTER", 0, -10)
        else
            for idx = 1, #pageItems do
                local g = pageItems[idx]
                local card = track(DS.UI.CreateCard(c, 632, 64, DS.COLORS.CRIMSON_BRIGHT))
                card:SetPoint("TOPLEFT", 0, y)

                local line1 = DS.UI.CreateLabel(card,
                    string.format("|cFFE03540[%s]|r  |cFFF0C759<%s>|r   ·   |cFFD8D2C5%s %d   ·   %s %d|r",
                        DS.T("GUERRA DE SANGRE", "BLOOD WAR"),
                        g.guild or "Alliance",
                        DS.T("Bajas:", "Kills:"), tonumber(g.kills) or 0,
                        DS.T("Avistados:", "Sightings:"), tonumber(g.sightings) or 0),
                    11, DS.COLORS.BONE, "LEFT")
                line1:SetPoint("TOPLEFT", 10, -9)

                local refTs = ((tonumber(g.lastSeenAt) or 0) > 0) and g.lastSeenAt or g.ts
                if refTs and refTs > 0 then
                    local ago = DS.UI.CreateLabel(card, DS.FormatTimeAgo(refTs), 10, DS.COLORS.STEEL_DIM, "RIGHT")
                    ago:SetPoint("TOPRIGHT", DS.IsCommand() and -94 or -10, -10)
                end

                if DS.IsCommand() then
                    local endBtn = DS.UI.CreateButton(card, DS.T("Fin Guerra", "End War"), 78, 20, "ghost", function()
                        DS.Bounties.RemoveEnemyGuild(g.guild)
                    end)
                    endBtn:SetPoint("TOPRIGHT", -8, -8)
                end

                local reasonTxt = (g.reason and g.reason ~= "") and g.reason
                    or DS.T("Caza a la vista decretada por el Mando del Sindicato", "Kill-on-sight decreed by Syndicate Command")
                local zonePart = (g.lastZone and g.lastZone ~= "") and ("  ·  " .. g.lastZone) or ""
                local byPart = (g.addedBy and g.addedBy ~= "") and ("  ·  " .. DS.T("Mando: ", "By: ") .. g.addedBy) or ""
                local line2 = DS.UI.CreateLabel(card, reasonTxt .. byPart .. zonePart, 10, DS.COLORS.STEEL_DIM, "LEFT")
                line2:SetWidth(608)
                line2:SetPoint("TOPLEFT", 10, -35)

                y = y - 70
            end
        end
        AddPaginator(c, track, curP, totP, function(p) subState.bountyPage = p; DS.MainFrame.Refresh() end)
        return
    end

    -- ========================================================================
    -- Subtab 3: Guild Contract History, Analytics, Payment & 30% Tithe Control
    -- ========================================================================
    if subState.bountyFilter == "HISTORY" then
        local hModes = {
            { id = "ALL",      lbl = DS.T("Todos", "All"),          w = 64 },
            { id = "MINE",     lbl = DS.T("Míos", "Mine"),          w = 64 },
            { id = "BOUNTY",   lbl = DS.T("Oro", "Gold"),           w = 64 },
            { id = "VENDETTA", lbl = "Vendettas",                   w = 88 },
        }
        local fx = 0
        for i = 1, #hModes do
            local hm = hModes[i]
            local fb = track(DS.UI.CreateButton(c, hm.lbl, hm.w, 22, subState.bountyHistMode == hm.id and "crimson" or "ghost", function()
                subState.bountyHistMode = hm.id; subState.bountyPage = 1; DS.MainFrame.Refresh()
            end))
            fb:SetPoint("TOPLEFT", fx, y)
            fx = fx + hm.w + 6
        end

        local hSearch = track(DS.UI.CreateInput(c, 220, 22, DS.L("SEARCH")))
        hSearch:SetPoint("TOPRIGHT", 0, y)
        hSearch:SetText(subState.bountySearch)
        hSearch._onChange = function(t) subState.bountySearch = t end
        hSearch._onSubmit = function(t) subState.bountySearch = t; subState.bountyPage = 1; DS.MainFrame.Refresh() end
        y = y - 30

        local st = DS.Bounties.GetGuildHistoryAnalytics(subState.bountyHistMode, subState.bountySearch)
        local kpiW = 152
        local avgStr = (st.avgDurationSec > 0) and DS.FormatDuration(st.avgDurationSec) or "—"
        local fastShort = (st.fastestHunter ~= "") and (st.fastestHunter:match("^([^%s]+)") or st.fastestHunter) or ""
        local fastStr = (st.fastestSec > 0) and DS.FormatDuration(st.fastestSec) or "—"
        local goldMain = (subState.bountyHistMode == "MINE") and (st.myGold .. "g") or (st.totalGold .. "g")
        local goldSub = DS.T("Pag: " .. st.paidGold .. "g · Pend: " .. st.pendingGold .. "g", "Paid: " .. st.paidGold .. "g · Pend: " .. st.pendingGold .. "g")

        local k1 = track(CreateMiniKPI(c, kpiW, 48, DS.COLORS.BONE, DS.T("COMPLETADOS", "COMPLETED"), tostring(st.count), DS.T("Ejecuciones verificadas", "Verified executions")))
        k1:SetPoint("TOPLEFT", 0, y)
        local k2 = track(CreateMiniKPI(c, kpiW, 48, DS.COLORS.GOLD_BRIGHT, DS.T("TIEMPO MEDIO", "AVG TIME"), avgStr, DS.T("Desde encargo a baja", "Contract to kill")))
        k2:SetPoint("TOPLEFT", (kpiW + 8) * 1, y)
        local k3 = track(CreateMiniKPI(c, kpiW, 48, DS.COLORS.GREEN, DS.T("RÉCORD VELOCIDAD", "FASTEST KILL"), fastStr, fastShort))
        k3:SetPoint("TOPLEFT", (kpiW + 8) * 2, y)
        local k4 = track(CreateMiniKPI(c, kpiW, 48, DS.COLORS.GOLD, (subState.bountyHistMode == "MINE") and DS.T("TU ORO GANADO", "YOUR EARNED GOLD") or DS.T("ORO / PAGOS", "GOLD / PAYMENTS"), goldMain, goldSub))
        k4:SetPoint("TOPLEFT", (kpiW + 8) * 3, y)
        y = y - 56

        local pageItems, curP, totP = DS.UI.Paginate(st.items, subState.bountyPage, 4)
        subState.bountyPage = curP
        if #pageItems == 0 then
            local empty = track(DS.UI.CreateLabel(c, DS.T("Aún no hay contratos completados con estos filtros.", "No completed contracts matching these filters yet."), 12, DS.COLORS.STEEL_DIM, "CENTER"))
            empty:SetPoint("CENTER", 0, -20)
        else
            local canVerifyTithe = (DS.Command and DS.Command.IsTreasurerOrCommand and DS.Command.IsTreasurerOrCommand()) or DS.IsCommand()
            local mailOpen = (_G.MailFrame and _G.MailFrame.IsShown and _G.MailFrame:IsShown()) and true or false
            for idx = 1, #pageItems do
                local b = pageItems[idx]
                local isBnt = (b.kind == "BOUNTY")
                local card = track(DS.UI.CreateCard(c, 632, 64, isBnt and DS.COLORS.GOLD or DS.COLORS.BORDER))
                card:SetPoint("TOPLEFT", 0, y)

                local tag = isBnt
                    and ("|cFFF0C759[" .. DS.T("CONTRATO", "BOUNTY") .. " " .. (b.gold or 0) .. "g]|r")
                    or  "|cFFE03540[VENDETTA]|r"
                local dur = tonumber(b.durationSec) or ((b.executedAt and b.createdAt) and math.max(1, b.executedAt - b.createdAt) or 0)
                local durTxt = (dur > 0) and ("  |cFF8E8A84·  " .. DS.T("Tardó ", "Took ") .. DS.FormatDuration(dur) .. "|r") or ""
                local payPill = isBnt and FormatPaymentPill(b.paymentStatus or "PENDING", b.gold) or ""

                local tG = isBnt and tonumber(b.treasuryGold) or 0
                local tStat = b.titheStatus or ((tG and tG > 0) and "PENDING" or "NA")
                local tithePill = ""
                if isBnt and (tG or 0) > 0 and tStat ~= "NA" then
                    if tStat == "VERIFIED" then
                        tithePill = "  |cFF4ADE80[" .. DS.T("Diezmo OK", "Tithe OK") .. "]|r"
                    elseif tStat == "SENT" then
                        tithePill = "  |cFF60A5FA[" .. DS.T("Diezmo Enviado", "Tithe Sent") .. "]|r"
                    else
                        tithePill = "  |cFFF0C759[" .. DS.T("Diezmo ", "Tithe ") .. tostring(tG) .. "g]|r"
                    end
                end

                local line1 = DS.UI.CreateLabel(card,
                    string.format("%s  |c%s%s|r%s%s%s", tag, DS.Data.GetClassHex(b.targetClass), b.target or "", durTxt, payPill, tithePill),
                    11, DS.COLORS.BONE, "LEFT")
                line1:SetPoint("TOPLEFT", 10, -8)

                local ago = DS.UI.CreateLabel(card, DS.FormatTimeAgo(b.executedAt or b.createdAt), 10, DS.COLORS.STEEL_DIM, "RIGHT")
                ago:SetPoint("TOPRIGHT", DS.IsCommand() and -34 or -10, -8)

                if DS.IsCommand() then
                    local delH = DS.UI.CreateButton(card, "X", 20, 18, "crimson", function()
                        DS.Bounties.CancelOrDelete(b.id)
                    end)
                    delH:SetPoint("TOPRIGHT", -8, -6)
                end

                local duoTag = b.executedDuo and " (Dúo)" or ""
                local zName = DS.Data.GetZoneName(b.mapID, b.zoneText)
                local splitTxt = ""
                if isBnt and (b.gold or 0) > 0 then
                    local hG = tonumber(b.hunterGold)
                    if not hG then hG, tG = DS.Bounties.GetSplit(b.gold, DS.player.rankLvl) end
                    splitTxt = string.format("  ·  |cFFC49B3E%dg / %dg|r", hG, tG or 0)
                end
                local line2 = DS.UI.CreateLabel(card,
                    string.format("%s: |cFFD8D2C5%s%s|r  ·  %s: %s  ·  %s%s",
                        DS.T("Cazador", "Hunter"), b.executedBy or "—", duoTag,
                        DS.T("Cliente", "Client"), b.client or "—",
                        zName, splitTxt),
                    10, DS.COLORS.STEEL_DIM, "LEFT")
                line2:SetWidth(386)
                line2:SetPoint("TOPLEFT", 10, -34)

                -- Command-only 1-click Payment Control + Syndicate Treasury Tithe Verification
                local leftAnchorBtn = nil
                if DS.IsCommand() and isBnt and (b.gold or 0) > 0 then
                    local pStat = b.paymentStatus or "PENDING"
                    if pStat == "PENDING" then
                        local unpBtn = DS.UI.CreateButton(card, DS.T("Impago", "Unpaid"), 62, 20, "crimson", function()
                            DS.Bounties.SetPaymentStatus(b.id, "UNPAID")
                        end)
                        unpBtn:SetPoint("BOTTOMRIGHT", -8, 8)
                        local paidBtn = DS.UI.CreateButton(card, DS.T("Pagado", "Paid"), 62, 20, "gold", function()
                            DS.Bounties.SetPaymentStatus(b.id, "PAID")
                        end)
                        paidBtn:SetPoint("RIGHT", unpBtn, "LEFT", -5, 0)
                        leftAnchorBtn = paidBtn
                    else
                        local revBtn = DS.UI.CreateButton(card, DS.T("Pendiente", "Set Pending"), 80, 20, "ghost", function()
                            DS.Bounties.SetPaymentStatus(b.id, "PENDING")
                        end)
                        revBtn:SetPoint("BOTTOMRIGHT", -8, 8)
                        leftAnchorBtn = revBtn
                    end
                end

                if isBnt and (tG or 0) > 0 and tStat ~= "NA" then
                    if canVerifyTithe and tStat ~= "VERIFIED" then
                        local vTitheBtn = DS.UI.CreateButton(card, DS.T("Diezmo OK", "Tithe OK"), 72, 20, "gold", function()
                            DS.Bounties.SetTitheStatus(b.id, "VERIFIED", "MANUAL", DS.player.name)
                        end)
                        if leftAnchorBtn then
                            vTitheBtn:SetPoint("RIGHT", leftAnchorBtn, "LEFT", -5, 0)
                        else
                            vTitheBtn:SetPoint("BOTTOMRIGHT", -8, 8)
                        end
                    elseif not canVerifyTithe and mailOpen and tStat == "PENDING"
                        and DS.IsSamePlayer(b.executedBy or "", DS.player.name)
                        and DS.Command and DS.Command.FillTreasuryTitheMail then
                        local sendTitheBtn = DS.UI.CreateButton(card, DS.T("Enviar Diezmo", "Send Tithe"), 92, 20, "gold", function()
                            DS.Command.FillTreasuryTitheMail(b.id)
                        end)
                        sendTitheBtn:SetPoint("BOTTOMRIGHT", -8, 8)
                    end
                end
                y = y - 70
            end
        end
        AddPaginator(c, track, curP, totP, function(p) subState.bountyPage = p; DS.MainFrame.Refresh() end)
        return
    end

    -- Row 2: Search + (Min Gold & Trophy Screenshot toggle on Contracts | Open-Season Note on Vendettas)
    local isVend = (subState.bountyFilter == "VENDETTA")
    local search = track(DS.UI.CreateInput(c, 190, 24, DS.L("SEARCH")))
    search:SetPoint("TOPLEFT", 0, y)
    search:SetText(subState.bountySearch)
    search._onChange = function(t) subState.bountySearch = t end
    search._onSubmit = function(t) subState.bountySearch = t; subState.bountyPage = 1; DS.MainFrame.Refresh() end

    if not isVend then
        local minLbl = track(DS.UI.CreateLabel(c, DS.T("Oro mín.:", "Min gold:"), 10, DS.COLORS.GOLD, "LEFT"))
        minLbl:SetPoint("LEFT", search, "RIGHT", 12, 0)
        local minIn = track(DS.UI.CreateInput(c, 58, 24, "0g"))
        minIn:SetPoint("LEFT", minLbl, "RIGHT", 6, 0)
        minIn:SetText(subState.bountyMinGold)
        minIn._onChange = function(t) subState.bountyMinGold = t end
        minIn._onSubmit = function(t) subState.bountyMinGold = t; subState.bountyPage = 1; DS.MainFrame.Refresh() end

        local shotOn = (DS.db.config.autoContractScreenshot ~= false)
        local shotBtn = track(DS.UI.CreateButton(c,
            DS.T("Foto Trofeo: ", "Trophy Shot: ") .. (shotOn and "ON" or "OFF"),
            142, 24, shotOn and "gold" or "ghost", function()
                DS.db.config.autoContractScreenshot = not shotOn
                DS.MainFrame.Refresh()
            end))
        shotBtn:SetPoint("TOPRIGHT", 0, y)
        shotBtn:SetScript("OnEnter", function(self)
            if not _G.GameTooltip then return end
            _G.GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
            _G.GameTooltip:SetText(DS.T("Captura de Pantalla Automática de Contrato", "Automatic Contract Trophy Screenshot"), 0.94, 0.78, 0.35)
            _G.GameTooltip:AddLine(DS.T(
                "Guarda automáticamente una foto (Screenshot) 0.65s después de ejecutar un Contrato en oro como prueba del cobro (/ds shots).",
                "Automatically saves a game Screenshot 0.65s after executing a Gold Contract as proof of kill (/ds shots)."
            ), 0.85, 0.82, 0.77, true)
            _G.GameTooltip:Show()
        end)
        shotBtn:SetScript("OnLeave", function()
            if _G.GameTooltip then _G.GameTooltip:Hide() end
        end)
    else
        local infoTxt = track(DS.UI.CreateLabel(c,
            DS.T("Caza abierta (sin aceptar): quien le mate recibe aviso y +25 pts automáticos.",
                 "Open season (no claiming): whoever slays them gets auto alert & +25 pts."),
            10, DS.COLORS.GOLD, "LEFT"))
        infoTxt:SetPoint("LEFT", search, "RIGHT", 12, 0)
    end
    y = y - 34

    -- Filter active items for current subtab
    local minG = (not isVend) and (tonumber(subState.bountyMinGold) or 0) or 0
    local q = DS.Trim(subState.bountySearch):lower()
    local list = {}
    for i = 1, #DS.db.bounties do
        local b = DS.db.bounties[i]
        if b.status == "ACTIVE" and b.kind == subState.bountyFilter then
            local okG = (b.gold or 0) >= minG
            local okS = (q == "") or (b.target or ""):lower():find(q, 1, true)
                or (b.client or ""):lower():find(q, 1, true)
                or DS.Data.ZoneMatchesSearch(b.mapID, "", q)
            if okG and okS then list[#list + 1] = b end
        end
    end

    local pageItems, curP, totP = DS.UI.Paginate(list, subState.bountyPage, 4)
    subState.bountyPage = curP

    if #pageItems == 0 then
        local emptyMsg = isVend
            and DS.T("No hay Vendettas activas en este momento.", "No active Vendettas right now.")
            or  DS.T("No hay Contratos en oro activos con estos filtros.", "No active gold Contracts matching these filters.")
        local empty = track(DS.UI.CreateLabel(c, emptyMsg, 12, DS.COLORS.STEEL_DIM, "CENTER"))
        empty:SetPoint("CENTER", 0, 10)
    else
        for idx = 1, #pageItems do
            local b = pageItems[idx]
            local col = (idx - 1) % 2
            local row = math.floor((idx - 1) / 2)
            local isVip = DS.Bounties.IsVIPContract(b)
            local cardH = isVend and 138 or 182
            local cardBorder = isVip and DS.COLORS.GOLD or (b.kind == "BOUNTY" and DS.COLORS.GOLD or DS.COLORS.CRIMSON_BORDER)
            local card = track(DS.UI.CreateCard(c, 310, cardH, cardBorder))
            card:SetPoint("TOPLEFT", col * 322, y - row * (cardH + 10))

            local tag = b.kind == "BOUNTY" and (isVip and "[VIP BOUNTY]" or "[BOUNTY]") or "[VENDETTA 48H]"
            local tLbl = DS.UI.CreateLabel(card, tag .. "  " .. b.target, 12, isVip and DS.COLORS.GOLD_BRIGHT or DS.COLORS.BONE, "LEFT")
            tLbl:SetPoint("TOPLEFT", 10, -10)

            local goldLbl = DS.UI.CreateLabel(card, b.gold > 0 and (b.gold .. "g") or "+25 pts", 13, DS.COLORS.GOLD_BRIGHT, "RIGHT")
            goldLbl:SetPoint("TOPRIGHT", (isVend and DS.IsCommand()) and -34 or -10, -10)

            if isVend and DS.IsCommand() then
                local delV = DS.UI.CreateButton(card, "X", 20, 18, "crimson", function()
                    DS.Bounties.CancelOrDelete(b.id)
                end)
                delV:SetPoint("TOPRIGHT", -8, -8)
            end

            local metaStr = DS.Data.FormatUnitMeta(b.targetLevel, b.targetClass, b.targetRace)
            local metaLbl = DS.UI.CreateLabel(card, metaStr ~= "" and metaStr or DS.T("Nivel / Clase desconocidos", "Unknown Level / Class"), 10, DS.COLORS.BONE, "LEFT")
            metaLbl:SetPoint("TOPLEFT", 10, -28)

            local zName = DS.Data.GetZoneName(b.mapID, b.zoneText)
            local coords = (b.x and b.x > 0) and string.format(" (%.1f, %.1f)", b.x, b.y) or ""
            local locLbl = DS.UI.CreateLabel(card, zName .. coords, 10, DS.COLORS.STEEL_DIM, "LEFT")
            locLbl:SetPoint("TOPLEFT", 10, -45)

            if b.kind == "BOUNTY" then
                local clStat = DS.Bounties.GetClientStatus(b.client)
                local clLbl = DS.UI.CreateLabel(card, DS.T("Cliente: ", "Client: ") .. (b.client or "-") .. " [" .. clStat .. "]", 10, DS.COLORS.BONE, "LEFT")
                clLbl:SetPoint("TOPLEFT", 10, -62)
                if b.gold > 0 then
                    local hCut, tCut, pct = DS.Bounties.GetSplit(b.gold, DS.player.rankLvl)
                    local splitLbl = DS.UI.CreateLabel(card, DS.L("HUNTER_CUT", pct, hCut, tCut), 10, DS.COLORS.GOLD, "LEFT")
                    splitLbl:SetPoint("TOPLEFT", 10, -78)
                end

                local hunters = b.hunters or {}
                local hNames = {}
                local iClaimed = false
                for j = 1, #hunters do
                    hNames[#hNames + 1] = hunters[j].name
                    if DS.IsSamePlayer(hunters[j].name, DS.player.name) then iClaimed = true end
                end
                local hLbl = DS.UI.CreateLabel(card, DS.T("Cazadores (" .. #hunters .. "/2): ", "Hunters (" .. #hunters .. "/2): ") .. (#hNames > 0 and table.concat(hNames, ", ") or "-"), 10, DS.COLORS.STEEL_DIM, "LEFT")
                hLbl:SetPoint("TOPLEFT", 10, -96)

                local canClaim, reason = DS.Bounties.CanClaim(b)
                local claimText = iClaimed and DS.T("Soltar Caza", "Leave Hunt")
                    or (reason == "VIP_ONLY" and DS.L("VIP_LOCKED"))
                    or (reason == "FULL" and DS.L("HUNTERS_FULL"))
                    or DS.L("CLAIM_HUNT", #hunters)
                local claimBtn = DS.UI.CreateButton(card, claimText, 138, 24, (canClaim or iClaimed) and "crimson" or "ghost", function()
                    if iClaimed then
                        DS.Bounties.Unclaim(b.id)
                    elseif canClaim then
                        DS.Bounties.Claim(b.id)
                    end
                end)
                claimBtn:SetPoint("BOTTOMLEFT", 10, 38)

                if DS.IsCommand() then
                    local cxlBtn = DS.UI.CreateButton(card, DS.T("Cancelar / Borrar", "Cancel / Delete"), 138, 24, "ghost", function()
                        DS.Bounties.CancelOrDelete(b.id)
                    end)
                    cxlBtn:SetPoint("BOTTOMRIGHT", -10, 38)
                end

                local planABtn = DS.UI.CreateButton(card, "Plan A (Cliente)", 142, 22, "gold", function()
                    DS.Bounties.RequestPlanALayer(b.id)
                end)
                planABtn:SetPoint("BOTTOMLEFT", 10, 10)
            else
                -- Open-Season Vendetta (NO claiming, NO hunter cap!)
                local vLbl = DS.UI.CreateLabel(card, DS.T("Víctima: ", "Victim: ") .. (b.client or "-"), 10, DS.COLORS.STEEL_DIM, "LEFT")
                vLbl:SetPoint("TOPLEFT", 10, -64)

                local openTag = DS.UI.CreateLabel(card, DS.T("Caza libre · +25 pts al golpe de gracia", "Open hunt · +25 pts on kill"), 10, DS.COLORS.GOLD, "LEFT")
                openTag:SetPoint("TOPLEFT", 10, -82)

                local mapBtn = DS.UI.CreateButton(card, DS.T("Ver en Mapa (M)", "Show on Map (M)"), 142, 22, "gold", function()
                    DS.Map.FocusLocation(b.mapID, b.x, b.y, "[VENDETTA] " .. b.target, false)
                end)
                mapBtn:SetPoint("BOTTOMLEFT", 10, 10)
            end

            local planBBtn = DS.UI.CreateButton(card, "Plan B (Guild)", 138, 22, "ghost", function()
                DS.Bounties.RequestPlanBLayer(b.id)
            end)
            planBBtn:SetPoint("BOTTOMRIGHT", -10, 10)
        end
    end

    AddPaginator(c, track, curP, totP, function(p) subState.bountyPage = p; DS.MainFrame.Refresh() end)
end

-- ============================================================================
-- View 4: BG History (LoL Style, Strictly Isolated from Blood Ledger)
-- ============================================================================

local function RenderBGs(c, track)
    local y = RenderTabGuide(c, track, "BGS", 0)

    local search = track(DS.UI.CreateInput(c, 220, 24, DS.L("SEARCH")))
    search:SetPoint("TOPLEFT", 0, y)
    search:SetText(subState.bgSearch)
    search._onChange = function(t) subState.bgSearch = t end
    search._onSubmit = function(t) subState.bgSearch = t; subState.bgPage = 1; DS.MainFrame.Refresh() end

    local maps = { "ALL", "WSG", "AB", "DSI", "AV" }
    local mx = 230
    for i = 1, #maps do
        local mk = maps[i]
        local btn = track(DS.UI.CreateButton(c, mk == "ALL" and DS.L("ALL") or mk, 64, 24, subState.bgFilter == mk and "crimson" or "ghost", function()
            subState.bgFilter = mk; subState.bgPage = 1; DS.MainFrame.Refresh()
        end))
        btn:SetPoint("TOPLEFT", mx, y)
        mx = mx + 68
    end
    y = y - 34

    local q = DS.Trim(subState.bgSearch):lower()
    local list = {}
    for i = 1, #DS.db.bgHistory do
        local m = DS.db.bgHistory[i]
        local okM = (subState.bgFilter == "ALL") or (m.bgKey == subState.bgFilter)
        local bgLabel = DS.Data.GetBGName(m.bgKey):lower()
        local okS = (q == "") or bgLabel:find(q, 1, true)
        if not okS and m.guildmates then
            for j = 1, #m.guildmates do
                if m.guildmates[j]:lower():find(q, 1, true) then okS = true; break end
            end
        end
        if okM and okS then list[#list + 1] = m end
    end

    local pageItems, curP, totP = DS.UI.Paginate(list, subState.bgPage, 6)
    subState.bgPage = curP

    if #pageItems == 0 then
        local empty = track(DS.UI.CreateLabel(c, DS.T("Aún no hay Battlegrounds registradas.", "No Battlegrounds recorded yet."), 12, DS.COLORS.STEEL_DIM, "CENTER"))
        empty:SetPoint("CENTER", 0, 20)
    else
        for i = 1, #pageItems do
            local m = pageItems[i]
            local card = track(DS.UI.CreateCard(c, 632, 54, m.won and DS.COLORS.GREEN or DS.COLORS.CRIMSON_BORDER))
            card:SetPoint("TOPLEFT", 0, y)

            local res = m.won and DS.T("VICTORIA", "VICTORY") or DS.T("DERROTA", "DEFEAT")
            local l1 = DS.UI.CreateLabel(card, string.format("[%s]  %s  ·  KB:%d / D:%d / HK:%d",
                res, DS.Data.GetBGName(m.bgKey), m.kb or 0, m.deaths or 0, m.hk or 0),
                12, m.won and DS.COLORS.GREEN or DS.COLORS.CRIMSON_BRIGHT, "LEFT")
            l1:SetPoint("TOPLEFT", 10, -8)

            local matesStr = (m.guildmates and #m.guildmates > 0) and table.concat(m.guildmates, ", ") or DS.T("Solo", "Solo")
            local l2 = DS.UI.CreateLabel(card, string.format("DMG: %d · HEAL: %d · %s: %s · %s",
                m.damage or 0, m.healing or 0, DS.T("Escuadra", "Squad"), matesStr, DS.FormatTimeAgo(m.ts)),
                10, DS.COLORS.STEEL_DIM, "LEFT")
            l2:SetPoint("BOTTOMLEFT", 10, 8)

            if m.guildmates and #m.guildmates > 0 and DS.IsSlayerOrHigher() then
                local vouchBtn = DS.UI.CreateButton(card, "Vouch " .. m.guildmates[1], 116, 22, "gold", function()
                    DS.Trials.GiveVouch(m.guildmates[1], m.id)
                end)
                vouchBtn:SetPoint("RIGHT", -10, 0)
            end
            y = y - 60
        end
    end

    AddPaginator(c, track, curP, totP, function(p) subState.bgPage = p; DS.MainFrame.Refresh() end)
end

-- ============================================================================
-- View 5: Squads & Events (Internal LFG + Prospect Queue + Command Events)
-- ============================================================================

local function RenderOps(c, track)
    local y = RenderTabGuide(c, track, "OPS", 0)

    local sBtn = track(DS.UI.CreateButton(c, DS.L("SUB_SQUADS"), 180, 26, subState.opsSub == "SQUADS" and "crimson" or "ghost", function()
        subState.opsSub = "SQUADS"; subState.opsPage = 1; DS.MainFrame.Refresh()
    end))
    sBtn:SetPoint("TOPLEFT", 0, y)
    local eBtn = track(DS.UI.CreateButton(c, DS.L("SUB_EVENTS"), 180, 26, subState.opsSub == "EVENTS" and "gold" or "ghost", function()
        subState.opsSub = "EVENTS"; subState.opsPage = 1; DS.MainFrame.Refresh()
    end))
    eBtn:SetPoint("LEFT", sBtn, "RIGHT", 8, 0)

    if subState.opsSub == "SQUADS" then
        local q = DS.char.quickQueue
        local qqBtn = track(DS.UI.CreateButton(c, (q.active and "[ON] " or "") .. DS.L("QUICK_QUEUE"), 145, 26, q.active and "gold" or "ghost", function()
            DS.Ops.ToggleQuickQueue(q.role, q.autoAccept)
        end))
        qqBtn:SetPoint("TOPRIGHT", 0, y)
        y = y - 34

        -- Quick Create Squad Strip
        local titleIn = track(DS.UI.CreateInput(c, 260, 24, DS.T("Ej: WSG Premade / Caza Estepas...", "e.g. WSG Premade / World Hunt...")))
        titleIn:SetPoint("TOPLEFT", 0, y)
        local mkBtn = track(DS.UI.CreateButton(c, DS.L("CREATE_SQUAD"), 140, 24, "crimson", function()
            local t = titleIn:GetText()
            if t ~= "" then DS.Ops.CreateSquad("BG_PREMADE", t, 5, "ANY", "") end
        end))
        mkBtn:SetPoint("LEFT", titleIn, "RIGHT", 8, 0)
        y = y - 34

        -- Prospects silently waiting for BG Help
        local pCount = 0
        for pName, pq in pairs(DS.db.prospectQueue or {}) do
            pCount = pCount + 1
            if pCount == 1 then
                local pBox = track(DS.UI.CreateCard(c, 632, 34, DS.COLORS.GOLD))
                pBox:SetPoint("TOPLEFT", 0, y)
                local pLbl = DS.UI.CreateLabel(pBox, DS.T("Prospect buscando BG de prueba: ", "Prospect seeking trial BG: ") .. pName .. " (Lv" .. (pq.level or 40) .. ")", 11, DS.COLORS.GOLD_BRIGHT, "LEFT")
                pLbl:SetPoint("LEFT", 10, 0)
                local inv = DS.UI.CreateButton(pBox, DS.T("Invitar", "Invite"), 86, 22, "crimson", function()
                    DS.Ops.InvitePlayer(pName)
                end)
                inv:SetPoint("RIGHT", -8, 0)
                y = y - 40
            end
        end

        local pageItems, curP, totP = DS.UI.Paginate(DS.db.squads, subState.opsPage, 5)
        subState.opsPage = curP
        for i = 1, #pageItems do
            local sq = pageItems[i]
            local isReaperSq = (sq.leaderRank or 5) <= 4
            local card = track(DS.UI.CreateCard(c, 632, 54, isReaperSq and DS.COLORS.CRIMSON_BRIGHT or DS.COLORS.BORDER))
            card:SetPoint("TOPLEFT", 0, y)
            local prefix = isReaperSq and "[REAPER SQUAD] " or ""
            local l1 = DS.UI.CreateLabel(card, prefix .. sq.title .. string.format(" (%d/%d)", #sq.members, sq.maxSize), 12, DS.COLORS.BONE, "LEFT")
            l1:SetPoint("TOPLEFT", 10, -8)
            local l2 = DS.UI.CreateLabel(card, DS.T("Líder: ", "Leader: ") .. sq.leader .. " · " .. sq.kind, 10, DS.COLORS.STEEL_DIM, "LEFT")
            l2:SetPoint("BOTTOMLEFT", 10, 8)

            if sq.leader == DS.player.name then
                local delBtn = DS.UI.CreateButton(card, DS.T("Cerrar", "Close"), 80, 22, "ghost", function() DS.Ops.CloseSquad(sq.id) end)
                delBtn:SetPoint("RIGHT", -10, 0)
            else
                local jBtn = DS.UI.CreateButton(card, DS.T("Unirme", "Join"), 84, 22, "crimson", function() DS.Ops.JoinSquad(sq.id) end)
                jBtn:SetPoint("RIGHT", -10, 0)
            end
            y = y - 60
        end
        AddPaginator(c, track, curP, totP, function(p) subState.opsPage = p; DS.MainFrame.Refresh() end)
    else
        -- Events & Tournaments
        y = y - 34
        if DS.IsCommand() then
            local evIn = track(DS.UI.CreateInput(c, 220, 24, DS.T("Título del torneo / evento", "Event / tournament title")))
            evIn:SetPoint("TOPLEFT", 0, y)
            local prIn = track(DS.UI.CreateInput(c, 74, 24, "0g"))
            prIn:SetPoint("LEFT", evIn, "RIGHT", 6, 0)
            local dtIn = track(DS.UI.CreateInput(c, 120, 24, "21:00 ST"))
            dtIn:SetPoint("LEFT", prIn, "RIGHT", 6, 0)
            local mkEv = track(DS.UI.CreateButton(c, DS.L("CREATE_EVENT"), 142, 24, "gold", function()
                if evIn:GetText() ~= "" then
                    DS.Ops.CreateEvent("TOURNAMENT_1V1", evIn:GetText(), dtIn:GetText(), tonumber(prIn:GetText()) or 0, "")
                end
            end))
            mkEv:SetPoint("LEFT", dtIn, "RIGHT", 6, 0)
            y = y - 34
        end

        local pageItems, curP, totP = DS.UI.Paginate(DS.db.events, subState.opsPage, 4)
        subState.opsPage = curP
        for i = 1, #pageItems do
            local ev = pageItems[i]
            local card = track(DS.UI.CreateCard(c, 632, 74, ev.authorRank == 0 and DS.COLORS.GOLD_BRIGHT or DS.COLORS.CRIMSON_BORDER))
            card:SetPoint("TOPLEFT", 0, y)
            local prizeTxt = (ev.prizeGold or 0) > 0 and (ev.prizeGold .. "g") or DS.L("NO_PRIZE")
            local l1 = DS.UI.CreateLabel(card, ev.title .. "  ·  " .. ev.whenText, 12, DS.COLORS.GOLD_BRIGHT, "LEFT")
            l1:SetPoint("TOPLEFT", 10, -8)
            local l2 = DS.UI.CreateLabel(card, DS.L("PRIZE_LABEL") .. " " .. prizeTxt .. "  ·  " .. ev.author, 10, DS.COLORS.BONE, "LEFT")
            l2:SetPoint("TOPLEFT", 10, -28)

            local myRsvp = ev.rsvp and ev.rsvp[DS.player.name] or ""
            local yBtn = DS.UI.CreateButton(card, DS.L("RSVP_YES"), 64, 22, myRsvp == "YES" and "crimson" or "ghost", function() DS.Ops.SetRSVP(ev.id, "YES") end)
            yBtn:SetPoint("BOTTOMLEFT", 10, 8)
            local mBtn = DS.UI.CreateButton(card, DS.L("RSVP_MAYBE"), 68, 22, myRsvp == "MAYBE" and "gold" or "ghost", function() DS.Ops.SetRSVP(ev.id, "MAYBE") end)
            mBtn:SetPoint("LEFT", yBtn, "RIGHT", 6, 0)
            local nBtn = DS.UI.CreateButton(card, DS.L("RSVP_NO"), 64, 22, myRsvp == "NO" and "crimson" or "ghost", function() DS.Ops.SetRSVP(ev.id, "NO") end)
            nBtn:SetPoint("LEFT", mBtn, "RIGHT", 6, 0)
            y = y - 80
        end
        AddPaginator(c, track, curP, totP, function(p) subState.opsPage = p; DS.MainFrame.Refresh() end)
    end
end

-- ============================================================================
-- View 6: Deployment & Hierarchical Map (2-Col 4x2 Grid + Collapsible Legend)
-- ============================================================================

local function RenderMap(c, track)
    local y = RenderTabGuide(c, track, "MAP", 0)

    local search = track(DS.UI.CreateInput(c, 164, 24, DS.L("SEARCH")))
    search:SetPoint("TOPLEFT", 0, y)
    search:SetText(subState.mapSearch)
    search._onChange = function(t) subState.mapSearch = t end
    search._onSubmit = function(t) subState.mapSearch = t; subState.mapPage = 1; DS.MainFrame.Refresh() end

    local sZone = track(DS.UI.CreateButton(c, DS.T("Por Zona", "By Zone"), 82, 24, subState.mapSort == "ZONE" and "crimson" or "ghost", function()
        subState.mapSort = "ZONE"; DS.MainFrame.Refresh()
    end))
    sZone:SetPoint("LEFT", search, "RIGHT", 6, 0)

    local sRank = track(DS.UI.CreateButton(c, DS.T("Por Rango", "By Rank"), 82, 24, subState.mapSort == "RANK" and "crimson" or "ghost", function()
        subState.mapSort = "RANK"; DS.MainFrame.Refresh()
    end))
    sRank:SetPoint("LEFT", sZone, "RIGHT", 6, 0)

    local hostOn = (DS.db and DS.db.config and DS.db.config.autoHostLayerHop == true) or false
    local hopHostBtn = track(DS.UI.CreateButton(c,
        DS.T("Auto-Capa: ", "Auto-Host: ") .. (hostOn and "ON" or "OFF"),
        146, 24, hostOn and "gold" or "ghost", function()
            DS.db.config.autoHostLayerHop = not hostOn
            DS.MainFrame.Refresh()
        end))
    hopHostBtn:SetPoint("LEFT", sRank, "RIGHT", 6, 0)
    hopHostBtn:SetScript("OnEnter", function(self)
        if not _G.GameTooltip then return end
        _G.GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        _G.GameTooltip:SetText(DS.T("Anfitrión de Capas del Sindicato", "Syndicate Layer Host"), 0.94, 0.78, 0.35)
        _G.GameTooltip:AddLine(DS.T(
            "OFF (por defecto): muestra aviso de 1 clic cuando un compañero pide saltar a tu capa.\nON: invita automáticamente si estás libre en mundo abierto (/ds hop).",
            "OFF (default): shows a 1-click prompt when a guildmate requests a layer hop.\nON: auto-invites them if you are free in the open world (/ds hop)."
        ), 0.85, 0.82, 0.77, true)
        _G.GameTooltip:Show()
    end)
    hopHostBtn:SetScript("OnLeave", function()
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)

    local legBtn = track(DS.UI.CreateButton(c, subState.mapLegendOpen and DS.T("Ocultar [-]", "Hide [-]") or DS.T("Pines Rango [+]", "Rank Pins [+]"),
        132, 24, "ghost", function()
            subState.mapLegendOpen = not subState.mapLegendOpen; DS.MainFrame.Refresh()
        end))
    legBtn:SetPoint("TOPRIGHT", 0, y)
    y = y - 32

    if subState.mapLegendOpen then
        local leg = track(DS.UI.CreateCard(c, 632, 34, DS.COLORS.BORDER))
        leg:SetPoint("TOPLEFT", 0, y)
        local txt = DS.UI.CreateLabel(leg,
            DS.T("Visibilidad estricta de arriba hacia abajo: solo ves tu rango (" .. DS.player.rankName .. ") e inferiores en el Mapa (M).",
                 "Strict top-down visibility: you only see your rank (" .. DS.player.rankName .. ") and below on the World Map (M)."),
            10, DS.COLORS.GOLD, "LEFT")
        txt:SetPoint("LEFT", 10, 0)
        y = y - 40
    end

    DS.DeduplicateMembers()
    if DS.IsMember() and DS.Map.liveCoords and not DS.Map.liveCoords[DS.player.name] then
        DS.Map.BroadcastPosition()
    end
    local vis = DS.Map.GetVisibleDeployment()
    local q = DS.Trim(subState.mapSearch):lower()
    local list = {}
    for i = 1, #vis do
        local m = vis[i]
        local instTag = DS.Data.GetInstanceTag(m.instanceType):lower()
        local clsES = (DS.Data.CLASSES[(m.class or ""):upper()] and DS.Data.CLASSES[(m.class or ""):upper()].es or ""):lower()
        local clsEN = (DS.Data.CLASSES[(m.class or ""):upper()] and DS.Data.CLASSES[(m.class or ""):upper()].en or ""):lower()
        if q == "" or m.name:lower():find(q, 1, true)
            or DS.Data.ZoneMatchesSearch(m.mapID, m.zoneText or "", q)
            or (instTag ~= "" and instTag:find(q, 1, true))
            or (clsES ~= "" and clsES:find(q, 1, true))
            or (clsEN ~= "" and clsEN:find(q, 1, true)) then
            list[#list + 1] = m
        end
    end
    table.sort(list, function(a, b)
        if subState.mapSort == "RANK" then
            if a.rankLvl ~= b.rankLvl then return a.rankLvl < b.rankLvl end
            return a.name < b.name
        else
            local za, zb = DS.Data.GetZoneName(a.mapID, a.zoneText), DS.Data.GetZoneName(b.mapID, b.zoneText)
            if za ~= zb then return za < zb end
            return a.rankLvl < b.rankLvl
        end
    end)

    local pageItems, curP, totP = DS.UI.Paginate(list, subState.mapPage, 8)
    subState.mapPage = curP

    for idx = 1, #pageItems do
        local m = pageItems[idx]
        local col = (idx - 1) % 2
        local row = math.floor((idx - 1) / 2)
        local rInfo = DS.GetRankInfo(m.rankLvl)
        local clsHex = DS.Data.GetClassHex(m.class)
        local clsName = DS.Data.GetClassName(m.class)
        local isInstanced = (m.instanceType and m.instanceType ~= "" and m.instanceType ~= "none")
        local canFocusMap = (not isInstanced) and ((m.mapID or 0) > 0)
        local layerCmp, layerLetter = "UNKNOWN", ""
        if canFocusMap and DS.Map and DS.Map.CompareWithMyLayer then
            layerCmp, layerLetter = DS.Map.CompareWithMyLayer(m)
        end

        local card = track(DS.UI.CreateCard(c, 310, 70, m.inCombat and DS.COLORS.CRIMSON_BRIGHT or DS.COLORS.BORDER))
        card:SetPoint("TOPLEFT", col * 322, y - row * 76)

        local isSelf = DS.IsSamePlayer(m.name, DS.player.name)
        local rIcon = DS.GetRankIconMarkup(m.rankLvl, 14)
        local nLbl = DS.UI.CreateLabel(card, string.format("%s  |c%s%s|r", rIcon, clsHex, m.name), 11, DS.COLORS.BONE, "LEFT")
        nLbl:SetWidth((canFocusMap and not isSelf) and 176 or 214)
        nLbl:SetPoint("TOPLEFT", 10, -9)

        if canFocusMap then
            local mBtn = DS.UI.CreateButton(card, "Map", 44, 20, "ghost", function()
                DS.Map.FocusLocation(m.mapID, m.x, m.y, m.name, false)
            end)
            mBtn:SetPoint("TOPRIGHT", -8, -8)
            if not isSelf then
                local isDiffLayer = (layerCmp == "DIFF")
                local btnLabel = isDiffLayer and DS.T("Saltar", "Hop") or DS.T("Unirme", "Join")
                local btnStyle = isDiffLayer and "gold" or "crimson"
                local reqReason = isDiffLayer and "HOP" or "RADAR"
                local jBtn = DS.UI.CreateButton(card, btnLabel, 54, 20, btnStyle, function()
                    DS.Map.RequestJoinMember(m.name, reqReason)
                end)
                jBtn:SetPoint("RIGHT", mBtn, "LEFT", -4, 0)
            end
        else
            local tag = DS.Data.GetInstanceTag(m.instanceType)
            if tag == "" then tag = DS.T("Instancia", "Instance") end
            local iLbl = DS.UI.CreateLabel(card, "[" .. tag .. "]", 10, DS.COLORS.PURPLE, "RIGHT")
            iLbl:SetPoint("TOPRIGHT", -10, -10)
        end

        local clsPart = (clsName ~= "") and ("  ·  |c" .. clsHex .. clsName .. "|r") or ""
        local metaLbl = DS.UI.CreateLabel(card, string.format("|c%s[%s]|r%s", rInfo.hex, rInfo.name, clsPart), 10, DS.COLORS.STEEL_DIM, "LEFT")
        metaLbl:SetWidth(290)
        metaLbl:SetPoint("TOPLEFT", 10, -29)

        local hasCoords = canFocusMap and (((m.x or 0) > 0) or ((m.y or 0) > 0))
        local coordStr = hasCoords and string.format(" (%.1f, %.1f)", m.x or 0, m.y or 0) or ""
        local zoneDisplay = DS.Data.GetZoneName(m.mapID, m.zoneText)
        local layerTag = ""
        if canFocusMap then
            if layerCmp == "SAME" then
                layerTag = "  ·  |cFF4ADE80[" .. DS.T("Misma Capa", "Same Layer") .. (layerLetter ~= "" and (" · " .. layerLetter) or "") .. "]|r"
            elseif layerCmp == "DIFF" then
                layerTag = "  ·  |cFFF0C759[" .. DS.T("Otra Capa", "Other Layer") .. (layerLetter ~= "" and (" · " .. layerLetter) or "") .. "]|r"
            elseif layerLetter ~= "" then
                layerTag = "  ·  |cFF8E8A84[" .. DS.T("Capa ", "Layer ") .. layerLetter .. "]|r"
            end
        end
        local zLbl = DS.UI.CreateLabel(card, zoneDisplay .. coordStr .. layerTag, 10, DS.COLORS.STEEL_DIM, "LEFT")
        zLbl:SetWidth(290)
        zLbl:SetPoint("BOTTOMLEFT", 10, 9)
    end

    AddPaginator(c, track, curP, totP, function(p) subState.mapPage = p; DS.MainFrame.Refresh() end)
end

-- ============================================================================
-- View 7: Rankings (Syndicate Credit Leaderboard)
-- ============================================================================

local function RenderRankings(c, track)
    local y = RenderTabGuide(c, track, "RANKINGS", 0)
    DS.DeduplicateMembers()

    local list = {}
    for _, rec in pairs(DS.db.members) do list[#list + 1] = rec end
    table.sort(list, function(a, b)
        if (a.pts or 0) ~= (b.pts or 0) then return (a.pts or 0) > (b.pts or 0) end
        if (a.rankLvl or 7) ~= (b.rankLvl or 7) then return (a.rankLvl or 7) < (b.rankLvl or 7) end
        return (a.name or "") < (b.name or "")
    end)

    local pageItems, curP, totP = DS.UI.Paginate(list, subState.rankPage, 9)
    subState.rankPage = curP

    for i = 1, #pageItems do
        local m = pageItems[i]
        local rankNum = (curP - 1) * 9 + i
        local rInfo = DS.GetRankInfo(m.rankLvl)
        local row = track(DS.UI.CreateCard(c, 632, 40, rankNum == 1 and DS.COLORS.GOLD_BRIGHT or DS.COLORS.BORDER))
        row:SetPoint("TOPLEFT", 0, y)

        local rIcon = DS.GetRankIconMarkup(m.rankLvl, 14)
        local left = DS.UI.CreateLabel(row, string.format("#%d  %s  |c%s%s|r", rankNum, rIcon, DS.Data.GetClassHex(m.class), m.name), 11, DS.COLORS.BONE, "LEFT")
        left:SetPoint("LEFT", 10, 0)

        local titles = DS.Infamy.GetPlayerTitles(m.name)
        local tBadge = (#titles > 0) and ("  |cFFC49B3E· " .. titles[1] .. "|r") or ""
        local mid = DS.UI.CreateLabel(row, string.format("|c%s[%s]|r%s", rInfo.hex, rInfo.name, tBadge), 10, DS.COLORS.STEEL_DIM, "LEFT")
        mid:SetPoint("LEFT", 258, 0)

        local right = DS.UI.CreateLabel(row, string.format("Solo:%d  BG:%dW  |cFFC49B3E%d pts|r", m.soloKills or 0, m.bgWins or 0, m.pts or 0), 11, DS.COLORS.STEEL_DIM, "RIGHT")
        right:SetPoint("RIGHT", -10, 0)
        y = y - 44
    end

    AddPaginator(c, track, curP, totP, function(p) subState.rankPage = p; DS.MainFrame.Refresh() end)
end

-- ============================================================================
-- View 8: Hall of Infamy (Supreme Crown Strip + 2x2 Paginated Thrones)
-- ============================================================================

local function RenderInfamy(c, track)
    DS.Infamy.EnsureInit()
    local y = RenderTabGuide(c, track, "INFAMY", 0)

    -- Supreme Crown Strip (#1 Champion of Dread)
    local champDef = DS.INFAMY_TITLES[1]
    local champSt = DS.db.infamy[champDef.id] or {}
    local curS, totS, reconq = DS.Infamy.GetReignSummary(champDef.id)
    local crown = track(DS.UI.CreateCard(c, 632, 56, DS.COLORS.GOLD_BRIGHT))
    crown:SetPoint("TOPLEFT", 0, y)
    local cTitle = DS.UI.CreateLabel(crown, "[#1] " .. DS.Infamy.GetTitleLabel("CHAMPION") .. "  —  " .. (champSt.holder or DS.T("Trono Vacante", "Vacant Throne")), 13, DS.COLORS.GOLD_BRIGHT, "LEFT")
    cTitle:SetPoint("TOPLEFT", 12, -10)
    local cSub = DS.UI.CreateLabel(crown, string.format("%s · %s: %s · Total: %s (%dx)",
        DS.GetLang() == "ES" and champDef.descES or champDef.descEN,
        DS.T("Reinado", "Reign"), DS.FormatDuration(curS), DS.FormatDuration(totS), reconq), 10, DS.COLORS.BONE, "LEFT")
    cSub:SetPoint("BOTTOMLEFT", 12, 10)
    y = y - 64

    -- Category filter buttons
    local cats = {
        { id = "ALL",   es = "Todos los Tronos",        en = "All Thrones",        w = 130 },
        { id = "WORLD", es = "Mundo Abierto & Contratos",en = "World PvP & Bounties",w = 175 },
        { id = "BG",    es = "BGs & Mentoría",          en = "BGs & Mentorship",   w = 140 },
    }
    local cx = 0
    for i = 1, #cats do
        local ct = cats[i]
        local b = track(DS.UI.CreateButton(c, DS.GetLang() == "ES" and ct.es or ct.en, ct.w, 22, subState.infamyCat == ct.id and "gold" or "ghost", function()
            subState.infamyCat = ct.id; subState.infamyPage = 1; DS.MainFrame.Refresh()
        end))
        b:SetPoint("TOPLEFT", cx, y)
        cx = cx + ct.w + 6
    end
    y = y - 30

    local list = {}
    for i = 2, #DS.INFAMY_TITLES do
        local def = DS.INFAMY_TITLES[i]
        if subState.infamyCat == "ALL" or def.cat == subState.infamyCat then
            list[#list + 1] = def
        end
    end

    local pageItems, curP, totP = DS.UI.Paginate(list, subState.infamyPage, 4)
    subState.infamyPage = curP

    for idx = 1, #pageItems do
        local def = pageItems[idx]
        local st = DS.db.infamy[def.id] or {}
        local rCur, rTot, rCnt = DS.Infamy.GetReignSummary(def.id)
        local col = (idx - 1) % 2
        local row = math.floor((idx - 1) / 2)
        local card = track(DS.UI.CreateCard(c, 310, 142, DS.COLORS.CRIMSON_BORDER))
        card:SetPoint("TOPLEFT", col * 322, y - row * 150)

        local tLbl = DS.UI.CreateLabel(card, DS.Infamy.GetTitleLabel(def.id), 12, DS.COLORS.GOLD_BRIGHT, "LEFT")
        tLbl:SetPoint("TOPLEFT", 10, -10)
        local dLbl = DS.UI.CreateLabel(card, DS.GetLang() == "ES" and def.descES or def.descEN, 10, DS.COLORS.STEEL_DIM, "LEFT")
        dLbl:SetWidth(290)
        dLbl:SetPoint("TOPLEFT", 10, -28)
        local hLbl = DS.UI.CreateLabel(card, (st.holder or DS.T("Vacante", "Vacant")) .. (st.value and st.value > 0 and (" (" .. st.value .. ")") or ""), 12, DS.COLORS.BONE, "LEFT")
        hLbl:SetPoint("TOPLEFT", 10, -64)
        local rLbl = DS.UI.CreateLabel(card, string.format("%s: %s · Total: %s (%dx)", DS.T("Actual", "Current"), DS.FormatDuration(rCur), DS.FormatDuration(rTot), rCnt), 10, DS.COLORS.GOLD, "LEFT")
        rLbl:SetPoint("BOTTOMLEFT", 10, 12)
    end

    AddPaginator(c, track, curP, totP, function(p) subState.infamyPage = p; DS.MainFrame.Refresh() end)
end

-- ============================================================================
-- View 9: Command & Discipline (4 Compact Subtabs incl. Private GM Vault)
-- ============================================================================

local function RenderCommand(c, track)
    local y = 0
    local sum = (DS.Command and DS.Command.GetInboxSummary and DS.Command.GetInboxSummary())
        or { unreadApps = 0, pendingApplies = 0, pendingHires = 0, unreadGM = 0, totalPending = 0, totalUnread = 0, hasNewWoWMail = false }
    local pendingInboxCnt = (sum.pendingApplies or 0) + (sum.pendingHires or 0)
    local inboxTabLbl = DS.L("CMD_INBOX") .. (pendingInboxCnt > 0 and (" |cFFF0C759(" .. pendingInboxCnt .. ")|r") or "")
    local gmTabLbl = DS.L("CMD_GM_VAULT") .. ((sum.unreadGM or 0) > 0 and (" |cFFF0C759(" .. sum.unreadGM .. ")|r") or "")

    local subs = {
        { id = "INBOX",     lbl = inboxTabLbl,                        w = 152 },
        { id = "AUDIT",     lbl = DS.L("CMD_AUDIT"),                  w = 114 },
        { id = "BROADCAST", lbl = DS.L("CMD_BROADCAST"),              w = 104 },
        { id = "RECRUIT",   lbl = DS.T("Reclutar", "Recruit"),        w = 110 },
    }
    if DS.IsGM() then
        subs[#subs + 1] = { id = "GM_VAULT", lbl = gmTabLbl, w = 124 }
    end

    local sx = 0
    for i = 1, #subs do
        local s = subs[i]
        local b = track(DS.UI.CreateButton(c, s.lbl, s.w, 24, subState.cmdSub == s.id and "crimson" or "ghost", function()
            subState.cmdSub = s.id; subState.cmdPage = 1
            if s.id == "AUDIT" and DS.RequestGuildRoster then DS.RequestGuildRoster() end
            DS.MainFrame.Refresh()
        end))
        b:SetPoint("TOPLEFT", sx, y)
        sx = sx + s.w + 6
    end
    y = y - 32

    if subState.cmdSub == "INBOX" then
        -- Official Mail Treasurer Config (Indulgencio Diezmos) + 30% Syndicate Treasury Summary
        local tBox = track(DS.UI.CreateCard(c, 632, 30, DS.COLORS.GOLD))
        tBox:SetPoint("TOPLEFT", 0, y)
        local tSum = (DS.Bounties and DS.Bounties.GetTreasurySummary and DS.Bounties.GetTreasurySummary())
            or { verifiedGold = 0, pendingGold = 0, sentGold = 0 }
        local dueTithe = (tonumber(tSum.pendingGold) or 0) + (tonumber(tSum.sentGold) or 0)
        local titheSummaryTxt = string.format("   |cFF4ADE80·  %s: %dg|r  |cFFF0C759·  %s: %dg|r",
            DS.T("Diezmos OK", "Tithes OK"), tonumber(tSum.verifiedGold) or 0, DS.T("Pend", "Due"), dueTithe)
        local tLbl = DS.UI.CreateLabel(tBox,
            DS.T("Tesorero: ", "Treasurer: ") .. (DS.db.config.treasurer or "Indulgencio Diezmos") .. titheSummaryTxt,
            11, DS.COLORS.GOLD_BRIGHT, "LEFT")
        tLbl:SetWidth(DS.IsGM() and 386 or 610)
        tLbl:SetPoint("LEFT", 10, 0)
        if DS.IsGM() then
            local tIn = DS.UI.CreateInput(tBox, 152, 20, DS.db.config.treasurer)
            tIn:SetPoint("RIGHT", -74, 0)
            local sv = DS.UI.CreateButton(tBox, DS.T("Guardar", "Save"), 62, 20, "gold", function()
                if tIn:GetText() ~= "" then DS.Command.SetTreasurer(tIn:GetText()) end
            end)
            sv:SetPoint("RIGHT", -6, 0)
        end
        y = y - 36

        -- Leader Inbox Filter Pills + Mark Read
        local archivedCnt = 0
        for i = 1, #(DS.db.applications or {}) do
            if DS.db.applications[i].archived then archivedCnt = archivedCnt + 1 end
        end
        local filters = {
            { id = "PENDING",  lbl = DS.T("Pendientes", "Pending") .. " (" .. pendingInboxCnt .. ")", w = 116 },
            { id = "APPLY",    lbl = DS.T("Postulaciones", "Applications") .. " (" .. (sum.pendingApplies or 0) .. ")", w = 136 },
            { id = "HIRE",     lbl = DS.T("Contratos", "Contracts") .. " (" .. (sum.pendingHires or 0) .. ")", w = 114 },
            { id = "ARCHIVED", lbl = DS.T("Archivados", "Archived") .. (archivedCnt > 0 and (" (" .. archivedCnt .. ")") or ""), w = 110 },
        }
        local fx = 0
        for i = 1, #filters do
            local flt = filters[i]
            local fb = track(DS.UI.CreateButton(c, flt.lbl, flt.w, 22, subState.inboxFilter == flt.id and "gold" or "ghost", function()
                subState.inboxFilter = flt.id
                subState.cmdPage = 1
                DS.MainFrame.Refresh()
            end))
            fb:SetPoint("TOPLEFT", fx, y)
            fx = fx + flt.w + 5
        end
        if (sum.unreadApps or 0) > 0 then
            local mrBtn = track(DS.UI.CreateButton(c, DS.T("✓ Marcar leídos", "✓ Mark read"), 118, 22, "crimson", function()
                DS.Command.MarkAllAppsRead()
            end))
            mrBtn:SetPoint("TOPRIGHT", -4, y)
        end
        y = y - 28

        local filtered = {}
        local mode = subState.inboxFilter or "PENDING"
        for i = 1, #(DS.db.applications or {}) do
            local a = DS.db.applications[i]
            if a then
                if mode == "ARCHIVED" then
                    if a.archived then filtered[#filtered + 1] = a end
                elseif not a.archived then
                    if mode == "PENDING" or (mode == "APPLY" and a.kind ~= "HIRE") or (mode == "HIRE" and a.kind == "HIRE") then
                        filtered[#filtered + 1] = a
                    end
                end
            end
        end

        local pageItems, curP, totP = DS.UI.Paginate(filtered, subState.cmdPage, 4)
        subState.cmdPage = curP

        if #pageItems == 0 then
            local emptyCard = track(DS.UI.CreateCard(c, 632, 96, sum.hasNewWoWMail and DS.COLORS.GOLD_BRIGHT or DS.COLORS.BORDER))
            emptyCard:SetPoint("TOPLEFT", 0, y - 8)
            local eTitle = DS.UI.CreateLabel(emptyCard,
                mode == "ARCHIVED"
                    and DS.T("No hay solicitudes archivadas.", "No archived submissions.")
                    or  DS.T("Tu Bandeja de Líder está al día — 0 solicitudes pendientes.", "Your Leader Inbox is clear — 0 pending submissions."),
                12, DS.COLORS.BONE, "CENTER")
            eTitle:SetPoint("TOP", 0, -24)
            local eSubText = sum.hasNewWoWMail
                and DS.T("Tienes correo sin leer en el buzón de WoW — ábrelo por si hay postulaciones o contratos offline.", "You have unread mail at a WoW mailbox — open it to auto-import any offline applications or contracts.")
                or  DS.T("Las nuevas postulaciones y contratos aparecerán aquí con aviso automático en pantalla.", "New guild applications and contracts will appear here with an automatic on-screen alert.")
            local eSub = DS.UI.CreateLabel(emptyCard, eSubText, 10, sum.hasNewWoWMail and DS.COLORS.GOLD_BRIGHT or DS.COLORS.STEEL_DIM, "CENTER")
            eSub:SetWidth(580)
            eSub:SetPoint("TOP", 0, -48)
        else
            for i = 1, #pageItems do
                local app = pageItems[i]
                local borderCol = app.archived and DS.COLORS.BORDER or (app.unread and DS.COLORS.GOLD_BRIGHT or DS.COLORS.CRIMSON_BORDER)
                local card = track(DS.UI.CreateCard(c, 632, 78, borderCol))
                card:SetPoint("TOPLEFT", 0, y)

                local newTag = (app.unread and not app.archived) and DS.T("|cFFF0C759[NUEVO]|r ", "|cFFF0C759[NEW]|r ") or ""
                local kindTag = (app.kind == "HIRE")
                    and DS.T("|cFFF0C759[CONTRATO]|r", "|cFFF0C759[CONTRACT]|r")
                    or  DS.T("|cFF4ADE80[POSTULACIÓN]|r", "|cFF4ADE80[APPLICATION]|r")
                local meta = DS.Data.FormatUnitMeta(app.senderLevel, app.senderClass, app.senderRace)
                local metaPart = (meta ~= "") and (" (" .. meta .. ")") or ""
                local targetPart = (app.kind == "HIRE")
                    and (app.target ~= "" and app.target or app.service)
                    or  ((app.service == "HEALER") and DS.T("Sanador", "Healer") or DS.T("Combate", "Combat"))
                local zonePart = (app.zoneText and app.zoneText ~= "") and (" · " .. app.zoneText) or ""

                local hdr = DS.UI.CreateLabel(card, string.format("%s%s  %s%s  ->  %s%s%s",
                    newTag, kindTag, app.sender or "", metaPart, targetPart,
                    (app.gold or 0) > 0 and (" · |cFFC49B3E" .. tostring(app.gold) .. "g|r") or "", zonePart), 11, DS.COLORS.BONE, "LEFT")
                hdr:SetPoint("TOPLEFT", 10, -8)
                hdr:SetWidth(546)

                if app.ts and app.ts > 0 then
                    local agoLbl = DS.UI.CreateLabel(card, DS.FormatTimeAgo(app.ts), 9, DS.COLORS.STEEL_DIM, "RIGHT")
                    agoLbl:SetPoint("TOPRIGHT", -10, -9)
                end

                local noteText = (app.notes and app.notes ~= "") and app.notes or DS.T("(Sin nota adicional)", "(No additional note)")
                local nLbl = DS.UI.CreateLabel(card, noteText, 10, DS.COLORS.STEEL_DIM, "LEFT")
                nLbl:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 0, -4)
                nLbl:SetWidth(612)

                if app.kind == "HIRE" and not app.archived then
                    local pub = DS.UI.CreateButton(card, DS.T("Publicar", "Publish"), 76, 20, "gold", function() DS.Command.ApproveHireToBoard(app.id) end)
                    pub:SetPoint("BOTTOMLEFT", 10, 7)
                    if app.unread then
                        local rdBtn = DS.UI.CreateButton(card, DS.T("Leído", "Read"), 58, 20, "ghost", function()
                            DS.Command.MarkAppRead(app.id)
                        end)
                        rdBtn:SetPoint("BOTTOMLEFT", 92, 7)
                    end
                elseif app.kind == "APPLY" and not app.archived then
                    local discLbl = (app.discordDeliveredOnline or app.discordMailedAt)
                        and DS.T("Reenviar Discord", "Resend Discord")
                        or  DS.T("Aceptar + Discord", "Accept + Discord")
                    local accBtn = DS.UI.CreateButton(card, discLbl, 128, 20, "discord", function()
                        DS.Command.AcceptApplicantWithDiscord(app.id)
                    end)
                    accBtn:SetPoint("BOTTOMLEFT", 10, 7)

                    local onBtn = DS.UI.CreateButton(card, DS.T("¿Online?", "Online?"), 72, 20, "gold", function()
                        DS.Command.CheckApplicantOnline(app.id, false)
                    end)
                    onBtn:SetPoint("BOTTOMLEFT", 144, 7)

                    -- Status pill combining Online check + Discord delivery state
                    local stParts = {}
                    local onInfo = DS.Command.GetApplicantOnlineStatus and DS.Command.GetApplicantOnlineStatus(app.sender)
                    if onInfo then
                        if onInfo.state == "ONLINE" then
                            stParts[#stParts + 1] = "|cFF4ADE80● ONLINE|r"
                        elseif onInfo.state == "OFFLINE" then
                            stParts[#stParts + 1] = "|cFF8A8680○ Offline|r"
                        else
                            stParts[#stParts + 1] = DS.T("|cFFF0C759Comprobando...|r", "|cFFF0C759Checking...|r")
                        end
                    end
                    if app.discordDeliveredOnline then
                        stParts[#stParts + 1] = DS.T("|cFF5865F2Discord OK|r", "|cFF5865F2Discord OK|r")
                    elseif app.discordMailedAt then
                        stParts[#stParts + 1] = DS.T("|cFF60A5FAEnviado buzón|r", "|cFF60A5FAMailed|r")
                    elseif app.acceptedAt then
                        stParts[#stParts + 1] = DS.T("|cFF5865F2Pend. buzón|r", "|cFF5865F2Mail queued|r")
                    end
                    if #stParts > 0 then
                        local stLbl = DS.UI.CreateLabel(card, table.concat(stParts, " · "), 9, DS.COLORS.BONE, "LEFT")
                        stLbl:SetPoint("BOTTOMLEFT", 222, 11)
                        stLbl:SetWidth(164)
                    elseif app.unread then
                        local rdBtn = DS.UI.CreateButton(card, DS.T("Leído", "Read"), 58, 20, "ghost", function()
                            DS.Command.MarkAppRead(app.id)
                        end)
                        rdBtn:SetPoint("BOTTOMLEFT", 222, 7)
                    end
                end

                if app.kind == "APPLY" then
                    local cpy = DS.UI.CreateButton(card, DS.T("Copiar", "Copy"), 74, 20, "ghost", function()
                        DS.Command.MarkAppRead(app.id)
                        if DS.Overlays and DS.Overlays.ShowCopyNameModal then
                            DS.Overlays.ShowCopyNameModal(app.sender or "")
                        end
                    end)
                    cpy:SetPoint("BOTTOMRIGHT", -166, 7)
                else
                    local blk = DS.UI.CreateButton(card, DS.T("Moroso", "Blacklist"), 74, 20, "crimson", function()
                        DS.Command.MarkAppRead(app.id)
                        DS.Bounties.SetClientStatus(app.sender, "DEFAULTER", "Unpaid")
                    end)
                    blk:SetPoint("BOTTOMRIGHT", -166, 7)
                end
                local arc = DS.UI.CreateButton(card, app.archived and DS.T("Restaurar", "Restore") or DS.T("Archivar", "Archive"), 74, 20, "ghost", function() DS.Command.ToggleArchiveApp(app.id) end)
                arc:SetPoint("BOTTOMRIGHT", -86, 7)
                local del = DS.UI.CreateButton(card, DS.T("Quitar", "Delete"), 68, 20, "ghost", function() DS.Command.DeleteApp(app.id) end)
                del:SetPoint("BOTTOMRIGHT", -10, 7)
                y = y - 82
            end
        end
        AddPaginator(c, track, curP, totP, function(p) subState.cmdPage = p; DS.MainFrame.Refresh() end)

    elseif subState.cmdSub == "AUDIT" then
        DS.DeduplicateMembers()
        local allList, onlineCnt, issueCnt = {}, 0, 0
        local lastPing = (DS.Comm and DS.Comm.lastAuditAt) or 0

        local function ClassifyAuditMember(m)
            local isSelf = DS.IsSamePlayer(m.name, DS.player.name)
            local ver = isSelf and DS.VERSION or DS.Trim(DS.SafeStr(m.version, ""))
            local hasVer = (ver ~= "")
            local cmp = hasVer and DS.CompareVersions(ver, DS.VERSION) or -2
            local ackTs = isSelf and math.max(lastPing, DS.Now()) or (m.lastAuditAck or 0)
            local missedPing = (not isSelf) and m.online and (lastPing > 0) and (ackTs < lastPing)

            if m.online then
                if missedPing then
                    return "NO_REPLY", DS.T("Sin respuesta (Sin addon)", "No reply (No addon)"), DS.COLORS.CRIMSON_BRIGHT, DS.COLORS.CRIMSON_BRIGHT, true
                elseif not hasVer then
                    return "UNAUDITED_ON", DS.T("Sin auditar (Online)", "Not audited (Online)"), DS.COLORS.GOLD, DS.COLORS.GOLD, true
                elseif cmp == 0 then
                    return "OK_ON", "v" .. ver .. " · OK", DS.COLORS.GREEN, DS.COLORS.GREEN, false
                elseif cmp > 0 then
                    return "NEWER_ON", "v" .. ver .. DS.T(" (Nueva)", " (Newer)"), DS.COLORS.GREEN, DS.COLORS.GREEN, false
                else
                    return "OLD_ON", "v" .. ver .. DS.T(" · Vieja", " · Outdated"), DS.COLORS.GOLD_BRIGHT, DS.COLORS.GOLD, true
                end
            else
                if not hasVer then
                    return "UNAUDITED_OFF", DS.T("Offline · Sin auditar", "Offline · Unaudited"), DS.COLORS.ASH, DS.COLORS.BORDER, true
                elseif cmp >= 0 then
                    return "OK_OFF", "Offline · v" .. ver, { 0.36, 0.56, 0.44, 1.0 }, DS.COLORS.BORDER, false
                else
                    return "OLD_OFF", "Offline · v" .. ver .. DS.T(" (Vieja)", " (Old)"), { 0.68, 0.54, 0.24, 1.0 }, { 0.36, 0.28, 0.14, 0.85 }, true
                end
            end
        end

        for _, m in pairs(DS.db.members) do
            local _, _, _, _, isIssue = ClassifyAuditMember(m)
            if m.online then onlineCnt = onlineCnt + 1 end
            if isIssue then issueCnt = issueCnt + 1 end
            allList[#allList + 1] = m
        end

        local ping = track(DS.UI.CreateButton(c, DS.T("Lanzar Auditoría", "Run Audit Ping"), 148, 26, "crimson", function()
            DS.Comm.RequestAudit()
            DS.Print(DS.T("Auditoría enviada a todos los conectados.", "Audit ping sent to all online members."))
        end))
        ping:SetPoint("TOPLEFT", 0, y)

        local fDefs = {
            { id = "ALL",    lbl = DS.T("Todos (" .. #allList .. ")", "All (" .. #allList .. ")"),            w = 114 },
            { id = "ONLINE", lbl = DS.T("Online (" .. onlineCnt .. ")", "Online (" .. onlineCnt .. ")"),       w = 114 },
            { id = "ISSUES", lbl = DS.T("Alertas (" .. issueCnt .. ")", "Issues (" .. issueCnt .. ")"),        w = 122 },
        }
        local fx = 158
        for i = 1, #fDefs do
            local fd = fDefs[i]
            local fb = track(DS.UI.CreateButton(c, fd.lbl, fd.w, 24, subState.auditFilter == fd.id and "gold" or "ghost", function()
                subState.auditFilter = fd.id; subState.cmdPage = 1; DS.MainFrame.Refresh()
            end))
            fb:SetPoint("TOPLEFT", fx, y - 1)
            fx = fx + fd.w + 6
        end
        y = y - 36

        local list = {}
        for i = 1, #allList do
            local m = allList[i]
            local _, _, _, _, isIssue = ClassifyAuditMember(m)
            local keep = (subState.auditFilter == "ALL")
                or (subState.auditFilter == "ONLINE" and m.online)
                or (subState.auditFilter == "ISSUES" and isIssue)
            if keep then list[#list + 1] = m end
        end

        table.sort(list, function(a, b)
            if (a.online and true or false) ~= (b.online and true or false) then
                return a.online and true or false
            end
            if (a.rankLvl or 7) ~= (b.rankLvl or 7) then return (a.rankLvl or 7) < (b.rankLvl or 7) end
            return (a.name or "") < (b.name or "")
        end)

        local pageItems, curP, totP = DS.UI.Paginate(list, subState.cmdPage, 7)
        subState.cmdPage = curP
        for i = 1, #pageItems do
            local m = pageItems[i]
            local rInfo = DS.GetRankInfo(m.rankLvl)
            local rIcon = DS.GetRankIconMarkup(m.rankLvl, 14)
            local _, statusText, statusCol, borderCol = ClassifyAuditMember(m)

            local row = track(DS.UI.CreatePanel(nil, c, 632, 40,
                m.online and DS.COLORS.OBSIDIAN_CARD or DS.COLORS.ASH_DARK, borderCol, 1))
            row:SetPoint("TOPLEFT", 0, y)

            local stateTag = m.online and "|cFF3DBD6B[ON]|r" or "|cFF6A6662[OFF]|r"
            local nameHex = m.online and DS.Data.GetClassHex(m.class) or "FF8A8680"
            local l = DS.UI.CreateLabel(row, string.format("%s  %s  |c%s%s|r", stateTag, rIcon, nameHex, m.name), 11, DS.COLORS.BONE, "LEFT")
            l:SetPoint("LEFT", 10, 0)

            local rankHex = m.online and rInfo.hex or "FF726E68"
            local mid = DS.UI.CreateLabel(row, string.format("|c%s[%s]|r", rankHex, rInfo.name), 10, DS.COLORS.STEEL_DIM, "LEFT")
            mid:SetPoint("LEFT", 276, 0)

            local r = DS.UI.CreateLabel(row, statusText, 10, statusCol, "RIGHT")
            r:SetPoint("RIGHT", -10, 0)
            y = y - 46
        end
        AddPaginator(c, track, curP, totP, function(p) subState.cmdPage = p; DS.MainFrame.Refresh() end)

    elseif subState.cmdSub == "BROADCAST" then
        local tIn = track(DS.UI.CreateInput(c, 220, 24, DS.T("Título del aviso oficial", "Official broadcast title")))
        tIn:SetPoint("TOPLEFT", 0, y)
        local bIn = track(DS.UI.CreateInput(c, 290, 24, DS.T("Mensaje para todo el Sindicato...", "Message for the Syndicate...")))
        bIn:SetPoint("LEFT", tIn, "RIGHT", 6, 0)
        local sendB = track(DS.UI.CreateButton(c, DS.L("SEND"), 108, 24, "crimson", function()
            if DS.Command.SendBroadcast("DECREE", tIn:GetText(), bIn:GetText()) then
                tIn:SetText(""); bIn:SetText("")
            end
        end))
        sendB:SetPoint("LEFT", bIn, "RIGHT", 6, 0)
        y = y - 36

        local pageItems, curP, totP = DS.UI.Paginate(DS.db.broadcasts, subState.cmdPage, 4)
        subState.cmdPage = curP
        for i = 1, #pageItems do
            local bc = pageItems[i]
            local bcCatLbl = (bc.category == "CALL_TO_ARMS" and DS.T("LLAMADA A LAS ARMAS", "CALL TO ARMS"))
                or (bc.category == "DISCIPLINE" and DS.T("DISCIPLINA", "DISCIPLINE"))
                or DS.T("DECRETO", "DECREE")
            local card = track(DS.UI.CreateCard(c, 632, 74, DS.COLORS.GOLD))
            card:SetPoint("TOPLEFT", 0, y)
            local h = DS.UI.CreateLabel(card, "[" .. bcCatLbl .. "] " .. bc.title .. " · " .. bc.author, 11, DS.COLORS.GOLD_BRIGHT, "LEFT")
            h:SetPoint("TOPLEFT", 10, -8)
            local b = DS.UI.CreateLabel(card, bc.body, 10, DS.COLORS.BONE, "LEFT")
            b:SetWidth(520)
            b:SetPoint("TOPLEFT", 10, -28)
            local del = DS.UI.CreateButton(card, DS.T("Borrar", "Delete"), 68, 20, "ghost", function() DS.Command.DeleteBroadcast(bc.id) end)
            del:SetPoint("RIGHT", -10, 0)
            y = y - 80
        end
        AddPaginator(c, track, curP, totP, function(p) subState.cmdPage = p; DS.MainFrame.Refresh() end)

    elseif subState.cmdSub == "RECRUIT" then
        local cfg = DS.db.config
        local curChan = (cfg.recruitChannel or "TRADE"):upper()
        local curLang = (cfg.recruitLang or DS.GetLang()):upper()
        local cdMin = math.max(10, math.min(60, tonumber(cfg.recruitCooldownMin) or 15))
        local remSec, lastOfficer, lastChan = 0, "", ""
        if DS.Command and DS.Command.GetRecruitCooldownStatus then
            remSec, lastOfficer, lastChan = DS.Command.GetRecruitCooldownStatus(curChan)
        end
        local detId, detName = 0, ""
        if DS.Command and DS.Command.FindPublicChannelNumber then
            detId, detName = DS.Command.FindPublicChannelNumber(curChan)
        end

        -- Status Banner Card: Live Shared Syndicate Cooldown & Channel Detection
        local stBorder = (remSec > 0) and DS.COLORS.GOLD or ((detId > 0) and DS.COLORS.GREEN or DS.COLORS.BORDER)
        local stCard = track(DS.UI.CreateCard(c, 632, 60, stBorder))
        stCard:SetPoint("TOPLEFT", 0, y)

        local stHead, stCol
        if remSec > 0 then
            stCol = DS.COLORS.GOLD_BRIGHT
            stHead = DS.T(
                "Enfriamiento compartido activo: " .. DS.FormatDuration(remSec) .. " (publicado por " .. (lastOfficer ~= "" and lastOfficer or "Oficial") .. (lastChan ~= "" and (" en " .. lastChan) or "") .. ")",
                "Shared officer cooldown active: " .. DS.FormatDuration(remSec) .. " (posted by " .. (lastOfficer ~= "" and lastOfficer or "Officer") .. (lastChan ~= "" and (" in " .. lastChan) or "") .. ")"
            )
        elseif detId > 0 then
            stCol = DS.COLORS.GREEN
            stHead = DS.T(
                "Listo para publicar en [" .. tostring(detId) .. ". " .. (detName ~= "" and detName or curChan) .. "] — Sin anuncios recientes del Sindicato",
                "Ready to post in [" .. tostring(detId) .. ". " .. (detName ~= "" and detName or curChan) .. "] — No recent Syndicate posts"
            )
        else
            stCol = DS.COLORS.STEEL_DIM
            stHead = DS.T(
                "Canal público (" .. (curChan == "TRADE" and "Comercio" or "General") .. ") no activo aquí — entra en ciudad (p. ej. Orgrimmar) o cambia a General",
                "Public channel (" .. curChan .. ") not active here — enter a capital city (e.g. Orgrimmar) or switch to General"
            )
        end
        local stLbl1 = DS.UI.CreateLabel(stCard, stHead, 11, stCol, "LEFT")
        stLbl1:SetWidth(608)
        stLbl1:SetPoint("TOPLEFT", 12, -10)

        local stLbl2 = DS.UI.CreateLabel(stCard,
            DS.T("Sincronización anti-spam entre oficiales: al publicar un anuncio, bloquea duplicados en esa zona/canal durante " .. cdMin .. " min.",
                 "Anti-spam officer sync: posting locks duplicate recruitment posts in that zone/channel for " .. cdMin .. " min."),
            10, DS.COLORS.STEEL_DIM, "LEFT")
        stLbl2:SetWidth(608)
        stLbl2:SetPoint("TOPLEFT", 12, -32)
        y = y - 68

        -- Controls Row: Language [ES / EN], Channel [Comercio / General], GM Cooldown [10m / 15m / 30m]
        local langLbl = track(DS.UI.CreateLabel(c, DS.T("Idioma anuncio:", "Ad language:"), 10, DS.COLORS.GOLD, "LEFT"))
        langLbl:SetPoint("TOPLEFT", 2, y - 6)

        local btnES = track(DS.UI.CreateButton(c, "ES", 42, 22, curLang == "ES" and "gold" or "ghost", function()
            cfg.recruitLang = "ES"; DS.MainFrame.Refresh()
        end))
        btnES:SetPoint("LEFT", langLbl, "RIGHT", 6, 0)

        local btnEN = track(DS.UI.CreateButton(c, "EN", 42, 22, curLang == "EN" and "gold" or "ghost", function()
            cfg.recruitLang = "EN"; DS.MainFrame.Refresh()
        end))
        btnEN:SetPoint("LEFT", btnES, "RIGHT", 4, 0)

        local chanLbl = track(DS.UI.CreateLabel(c, DS.T("Canal:", "Channel:"), 10, DS.COLORS.GOLD, "LEFT"))
        chanLbl:SetPoint("LEFT", btnEN, "RIGHT", 14, 0)

        local btnTrade = track(DS.UI.CreateButton(c, DS.T("Comercio (/2)", "Trade (/2)"), 98, 22, curChan == "TRADE" and "crimson" or "ghost", function()
            cfg.recruitChannel = "TRADE"; DS.MainFrame.Refresh()
        end))
        btnTrade:SetPoint("LEFT", chanLbl, "RIGHT", 6, 0)

        local btnGen = track(DS.UI.CreateButton(c, "General (/1)", 92, 22, curChan == "GENERAL" and "crimson" or "ghost", function()
            cfg.recruitChannel = "GENERAL"; DS.MainFrame.Refresh()
        end))
        btnGen:SetPoint("LEFT", btnTrade, "RIGHT", 4, 0)

        if DS.IsGM() then
            local cdOpts = { 10, 15, 30 }
            local prevBtn = nil
            for idx = #cdOpts, 1, -1 do
                local mVal = cdOpts[idx]
                local cb = track(DS.UI.CreateButton(c, mVal .. "m", 42, 22, cdMin == mVal and "gold" or "ghost", function()
                    cfg.recruitCooldownMin = mVal; DS.MainFrame.Refresh()
                end))
                if not prevBtn then
                    cb:SetPoint("TOPRIGHT", 0, y - 1)
                else
                    cb:SetPoint("RIGHT", prevBtn, "LEFT", -4, 0)
                end
                prevBtn = cb
            end
        end
        y = y - 32

        -- Message Editor & 1-Click Hardware Publish Card
        local defaultES = "<Dread Syndicate> Sindicato PvP Horda recluta y acepta Contratos de Caza. Descarga 'Dread Syndicate' en CurseForge para postular o encargar un objetivo en /ds"
        local defaultEN = "<Dread Syndicate> Horde PvP Syndicate recruiting & taking Bounty Contracts. Download 'Dread Syndicate' on CurseForge to apply or place a bounty via /ds"
        local savedMsg = (curLang == "EN") and (cfg.recruitMsgEN or defaultEN) or (cfg.recruitMsgES or defaultES)
        local curDraft = (curLang == "EN") and subState.recruitDraftEN or subState.recruitDraftES
        if curDraft == nil then curDraft = savedMsg end

        local edCard = track(DS.UI.CreateCard(c, 632, 168, DS.COLORS.GOLD))
        edCard:SetPoint("TOPLEFT", 0, y)

        local edHdr = DS.UI.CreateLabel(edCard,
            DS.T("Mensaje de Reclutamiento (" .. curLang .. ") — máx. 255 caracteres de chat WoW:",
                 "Recruitment Message (" .. curLang .. ") — max 255 WoW chat bytes:"),
            11, DS.COLORS.GOLD_BRIGHT, "LEFT")
        edHdr:SetPoint("TOPLEFT", 12, -10)

        local bytesLbl = DS.UI.CreateLabel(edCard, tostring(#curDraft) .. " / 255", 10, (#curDraft > 255) and DS.COLORS.CRIMSON_BRIGHT or DS.COLORS.STEEL_DIM, "RIGHT")
        bytesLbl:SetPoint("TOPRIGHT", -12, -10)

        local msgIn = DS.UI.CreateInput(edCard, 608, 26, DS.T("Texto del anuncio...", "Recruitment text..."))
        msgIn:SetPoint("TOPLEFT", 12, -30)
        if msgIn.SetMaxLetters then pcall(msgIn.SetMaxLetters, msgIn, 255) end
        msgIn:SetText(curDraft)

        local prevTitle = DS.UI.CreateLabel(edCard, DS.T("Vista previa completa:", "Full wrapped preview:"), 10, DS.COLORS.STEEL_DIM, "LEFT")
        prevTitle:SetPoint("TOPLEFT", 12, -64)

        local prevBody = DS.UI.CreateLabel(edCard, curDraft, 10, DS.COLORS.BONE, "LEFT")
        prevBody:SetWidth(608)
        prevBody:SetPoint("TOPLEFT", 12, -80)

        msgIn._onChange = function(t)
            if curLang == "EN" then
                subState.recruitDraftEN = t
            else
                subState.recruitDraftES = t
            end
            bytesLbl:SetText(tostring(#t) .. " / 255")
            prevBody:SetText(t)
        end

        local saveBtn = DS.UI.CreateButton(edCard, DS.T("Guardar texto", "Save text"), 116, 24, "ghost", function()
            local txt = DS.Trim(msgIn:GetText() or ""):sub(1, 255)
            if curLang == "EN" then
                cfg.recruitMsgEN = txt
                subState.recruitDraftEN = nil
            else
                cfg.recruitMsgES = txt
                subState.recruitDraftES = nil
            end
            DS.Print(DS.T("Mensaje de reclutamiento (" .. curLang .. ") guardado.", "Recruitment message (" .. curLang .. ") saved."))
            DS.MainFrame.Refresh()
        end)
        saveBtn:SetPoint("BOTTOMLEFT", 12, 10)

        local rstBtn = DS.UI.CreateButton(edCard, DS.T("Texto oficial", "Default text"), 116, 24, "ghost", function()
            if curLang == "EN" then
                cfg.recruitMsgEN = defaultEN
                subState.recruitDraftEN = nil
            else
                cfg.recruitMsgES = defaultES
                subState.recruitDraftES = nil
            end
            DS.MainFrame.Refresh()
        end)
        rstBtn:SetPoint("LEFT", saveBtn, "RIGHT", 6, 0)

        local pubLbl = (remSec > 0)
            and DS.T("En enfriamiento (" .. DS.FormatDuration(remSec) .. ")", "Cooldown (" .. DS.FormatDuration(remSec) .. ")")
            or  DS.T("Publicar Anuncio (1 clic)", "Post Recruitment (1-Click)")
        local pubBtn = DS.UI.CreateButton(edCard, pubLbl, 206, 26, (remSec > 0) and "ghost" or "gold", function()
            local txt = DS.Trim(msgIn:GetText() or "")
            local ok, code, ex1, ex2 = DS.Command.PostRecruitmentMessage(txt, curChan, curLang)
            if ok then
                if curLang == "EN" then subState.recruitDraftEN = nil else subState.recruitDraftES = nil end
            else
                if code == "COOLDOWN" then
                    DS.Print(DS.T(
                        "Ya se publicó recientemente por " .. tostring(ex2 or "Oficial") .. " — espera " .. DS.FormatDuration(ex1 or 60) .. ".",
                        "Already posted recently by " .. tostring(ex2 or "Officer") .. " — wait " .. DS.FormatDuration(ex1 or 60) .. "."
                    ))
                elseif code == "NO_CHANNEL" then
                    DS.Print(DS.T(
                        "No estás en el canal público seleccionado. Entra en una capital (Comercio) o cambia a General (/1).",
                        "You are not in the selected public channel. Enter a capital city (Trade) or switch to General (/1)."
                    ))
                elseif code == "IN_COMBAT" then
                    DS.Print(DS.T("Espera a salir de combate para publicar el anuncio.", "Leave combat before posting recruitment."))
                elseif code == "IN_INSTANCE" then
                    DS.Print(DS.T("El anuncio de reclutamiento solo se envía en mundo abierto / ciudades.", "Recruitment ads can only be posted in open world / cities."))
                end
            end
            DS.MainFrame.Refresh()
        end)
        pubBtn:SetPoint("BOTTOMRIGHT", -12, 10)

    elseif subState.cmdSub == "GM_VAULT" and DS.IsGM() then
        local aBtn = track(DS.UI.CreateButton(c, DS.L("GM_ACTIVE"), 130, 22, subState.gmFolder == "ACTIVE" and "gold" or "ghost", function()
            subState.gmFolder = "ACTIVE"; subState.cmdPage = 1; DS.MainFrame.Refresh()
        end))
        aBtn:SetPoint("TOPLEFT", 0, y)
        local arBtn = track(DS.UI.CreateButton(c, DS.L("GM_ARCHIVED"), 110, 22, subState.gmFolder == "ARCHIVED" and "gold" or "ghost", function()
            subState.gmFolder = "ARCHIVED"; subState.cmdPage = 1; DS.MainFrame.Refresh()
        end))
        arBtn:SetPoint("LEFT", aBtn, "RIGHT", 6, 0)
        local batchBtn = track(DS.UI.CreateButton(c, DS.T("Archivar resueltos", "Archive resolved"), 140, 22, "ghost", function()
            DS.Command.ArchiveAllResolvedGM()
        end))
        batchBtn:SetPoint("TOPRIGHT", 0, y)
        y = y - 32

        local list = {}
        for i = 1, #DS.db.gmInbox do
            local it = DS.db.gmInbox[i]
            local matchFolder = (subState.gmFolder == "ACTIVE" and not it.archived) or (subState.gmFolder == "ARCHIVED" and it.archived)
            if matchFolder then list[#list + 1] = it end
        end

        local pageItems, curP, totP = DS.UI.Paginate(list, subState.cmdPage, 3)
        subState.cmdPage = curP
        for i = 1, #pageItems do
            local it = pageItems[i]
            local catLbl = (it.category == "INSTALL" and DS.T("INSTALACIÓN", "INSTALL"))
                or (it.category == "OATH" and DS.T("PACTO", "OATH"))
                or (it.category == "BUG" and DS.T("ERROR", "BUG"))
                or DS.T("IDEA", "IDEA")
            local stLbl = (it.status == "RESOLVED" and DS.T("RESUELTO", "RESOLVED"))
                or (it.status == "READ" and DS.T("LEÍDO", "READ"))
                or DS.T("NUEVO", "NEW")
            local card = track(DS.UI.CreateCard(c, 632, 108, it.status == "RESOLVED" and DS.COLORS.GREEN or DS.COLORS.CRIMSON_BORDER))
            card:SetPoint("TOPLEFT", 0, y)
            local h = DS.UI.CreateLabel(card, string.format("[%s · %s] %s  ·  %s", catLbl, stLbl, it.sender, it.diag or ""), 11, DS.COLORS.GOLD_BRIGHT, "LEFT")
            h:SetPoint("TOPLEFT", 10, -8)
            local body = DS.UI.CreateLabel(card, it.text, 11, DS.COLORS.BONE, "LEFT")
            body:SetWidth(600)
            body:SetPoint("TOPLEFT", 10, -28)

            local r1 = DS.UI.CreateButton(card, DS.T("Leído", "Read"), 68, 20, "ghost", function() DS.Command.UpdateGMItem(it.id, "READ") end)
            r1:SetPoint("BOTTOMLEFT", 10, 8)
            local r2 = DS.UI.CreateButton(card, DS.T("Resolver", "Resolve"), 78, 20, "gold", function() DS.Command.UpdateGMItem(it.id, "RESOLVE") end)
            r2:SetPoint("LEFT", r1, "RIGHT", 6, 0)
            local r3 = DS.UI.CreateButton(card, it.archived and DS.T("Restaurar", "Restore") or DS.T("Archivar", "Archive"), 78, 20, "ghost", function()
                DS.Command.UpdateGMItem(it.id, it.archived and "RESTORE" or "ARCHIVE")
            end)
            r3:SetPoint("LEFT", r2, "RIGHT", 6, 0)
            local r4 = DS.UI.CreateButton(card, DS.T("Quitar", "Delete"), 68, 20, "crimson", function() DS.Command.UpdateGMItem(it.id, "DELETE") end)
            r4:SetPoint("BOTTOMRIGHT", -10, 8)
            y = y - 116
        end
        AddPaginator(c, track, curP, totP, function(p) subState.cmdPage = p; DS.MainFrame.Refresh() end)
    end
end

-- ============================================================================
-- Public Portal (Outsiders: Hire the Syndicate & Apply to the Guild)
-- ============================================================================

local portalPending = nil -- { reqId = ..., dest = ..., onAck = fn, statusLbl = ... }

DS.RegisterCallback("PORTAL_DELIVERED", function(info)
    if not info then return end
    if portalPending and (info.reqId == "" or info.reqId == portalPending.reqId) then
        local p = portalPending
        portalPending = nil
        local offName = (info.officer and info.officer ~= "") and info.officer or p.dest
        if p.onAck then pcall(p.onAck, offName) end
        DS.Print(DS.L("PORTAL_ACK_OK", offName))
    end
end)

local function CreateAccentInfoBlock(parent, w, h, topColor)
    -- Deliberately borderless dark card with a colored top bar so it NEVER looks like a clickable button
    local box = _G.CreateFrame("Frame", nil, parent)
    box:SetSize(w, h)
    local bg = box:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetTexture(DS.MEDIA.FLAT)
    bg:SetVertexColor(0.08, 0.07, 0.09, 0.88)

    local bar = box:CreateTexture(nil, "ARTWORK")
    bar:SetPoint("TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", 0, 0)
    bar:SetHeight(2)
    bar:SetTexture(DS.MEDIA.FLAT)
    local tc = topColor or DS.COLORS.GOLD
    bar:SetVertexColor(tc[1], tc[2], tc[3], 0.95)
    return box
end

local function CreateSectionDivider(parent, w, titleText)
    local wrap = _G.CreateFrame("Frame", nil, parent)
    wrap:SetSize(w, 18)
    local lbl = DS.UI.CreateLabel(wrap, titleText, 11, DS.COLORS.GOLD_BRIGHT, "LEFT")
    lbl:SetPoint("LEFT", 0, 0)
    local line = wrap:CreateTexture(nil, "ARTWORK")
    line:SetPoint("LEFT", lbl, "RIGHT", 10, 0)
    line:SetPoint("RIGHT", 0, 0)
    line:SetHeight(1)
    line:SetTexture(DS.MEDIA.FLAT)
    line:SetVertexColor(DS.COLORS.GOLD[1], DS.COLORS.GOLD[2], DS.COLORS.GOLD[3], 0.35)
    return wrap
end

local function RenderPublicPortal(c, track)
    local y = 0
    local W = 616 -- Cleanly fits inside 636px content frame with zero right-edge clipping
    local defaultOfficer = (DS.Command and DS.Command.GetDefaultOfficerTarget and DS.Command.GetDefaultOfficerTarget()) or "Discarded Namtar"
    local outbox = (DS.Command and DS.Command.GetOutbox and DS.Command.GetOutbox()) or {}

    -- Prominent notice if an Alliance player opens the Public Portal
    if DS.player and DS.player.faction == "Alliance" then
        local alBox = track(CreateAccentInfoBlock(c, W, 44, DS.COLORS.CRIMSON_BRIGHT))
        alBox:SetPoint("TOPLEFT", 0, y)
        local alTxt = DS.UI.CreateLabel(alBox, DS.T(
            "|cFFE03540[SOLO HORDA ACTUALMENTE]|r  <Dread Syndicate> opera en la Horda (WoW bloquea susurros/correo entre facciones). Estamos trabajando para abrir soporte a todos muy pronto.",
            "|cFFE03540[HORDE ONLY FOR NOW]|r  <Dread Syndicate> currently operates on Horde (WoW blocks cross-faction whispers/mail). We are working on expanding support to everyone soon!"
        ), 10, DS.COLORS.BONE, "LEFT")
        alTxt:SetWidth(W - 20)
        alTxt:SetPoint("LEFT", 10, 0)
        y = y - 52
    end

    local function FindOutboxIdByKind(kind)
        for i = 1, #outbox do
            if outbox[i] and outbox[i].kind == kind then return outbox[i].id end
        end
        return nil
    end

    local function ShowOutboxMailAction(statusLbl, reqId, destName)
        local okM, arg2, arg3 = DS.Command.FillMailboxFromOutbox(reqId)
        if okM then
            local finalDest = (arg2 and arg2 ~= "") and arg2 or destName
            statusLbl:SetTextColor(unpack(DS.COLORS.GREEN))
            statusLbl:SetText(DS.T(
                "¡Correo rellenado para " .. tostring(finalDest) .. "! Pulsa 'Enviar' en el buzón (entrega offline 100% garantizada).",
                "Mail pre-filled for " .. tostring(finalDest) .. "! Click 'Send' in the mailbox (100% guaranteed offline delivery)."
            ))
        elseif arg2 == "NO_MAILBOX" then
            local finalDest = (arg3 and arg3 ~= "") and arg3 or destName
            statusLbl:SetTextColor(unpack(DS.COLORS.GOLD_BRIGHT))
            statusLbl:SetText(DS.T(
                "Guardado en tu cola. Abre cualquier buzón de WoW y verás el botón de 1 clic para enviarlo a " .. tostring(finalDest) .. ".",
                "Saved in your queue. Open any WoW mailbox and you'll see a 1-click button to mail it to " .. tostring(finalDest) .. "."
            ))
        else
            statusLbl:SetTextColor(unpack(DS.COLORS.STEEL_DIM))
            statusLbl:SetText(DS.T(
                "Primero pulsa el botón rojo para preparar tu solicitud.",
                "Click the crimson button first to prepare your submission."
            ))
        end
    end

    if subState.publicTab == "HIRE" then
        -- 1. Hero Banner (Emblem + Gold Top Trim + Pitch)
        local hero = track(CreateAccentInfoBlock(c, W, 72, DS.COLORS.GOLD))
        hero:SetPoint("TOPLEFT", 0, y)
        local emb = DS.UI.CreateEmblem(hero, 48, false)
        emb:SetPoint("LEFT", 12, -1)
        local hTitle = DS.UI.CreateLabel(hero, DS.T(
            "|cFFF0C759CONTRATAR AL SINDICATO|r  |cFF8E8A84·  CAZARRECOMPENSAS WORLD PVP|r",
            "|cFFF0C759HIRE THE SYNDICATE|r  |cFF8E8A84·  WORLD PVP BOUNTY HUNTERS|r"
        ), 13, DS.COLORS.GOLD_BRIGHT, "LEFT")
        hTitle:SetPoint("TOPLEFT", emb, "TOPRIGHT", 12, -4)
        local hSub = DS.UI.CreateLabel(hero, DS.L("HIRE_PAY_NOTE", DS.db.config.treasurer or "Indulgencio Diezmos"), 10, DS.COLORS.BONE, "LEFT")
        hSub:SetWidth(W - 86)
        hSub:SetPoint("TOPLEFT", hTitle, "BOTTOMLEFT", 0, -5)
        y = y - 82

        -- 2. 3-Step Flow (Borderless top-accent info columns + chevrons — NOT buttons!)
        local steps = {
            {
                color = DS.COLORS.CRIMSON_BRIGHT,
                title = DS.T("PASO 1 · ENCARGO", "STEP 1 · CONTRACT"),
                desc  = DS.T("Indica enemigo, zona y oro.\nSin pagos por adelantado.", "Set target, zone & gold.\nZero upfront payment."),
            },
            {
                color = DS.COLORS.GOLD_BRIGHT,
                title = DS.T("PASO 2 · EJECUCIÓN", "STEP 2 · EXECUTION"),
                desc  = DS.T("Slayers y Reapers cazan en\ntu capa hasta abatirlo.", "Slayers & Reapers hunt on\nyour layer until eliminated."),
            },
            {
                color = DS.COLORS.GREEN,
                title = DS.T("PASO 3 · CERTIFICADO", "STEP 3 · PROOF"),
                desc  = DS.T("Recibes prueba automática.\nPagas en 24h (Trade/Buzón).", "Receive auto proof.\nPay in 24h (Trade/Mail)."),
            },
        }
        local colW = 192
        for i = 1, 3 do
            local st = steps[i]
            local box = track(CreateAccentInfoBlock(c, colW, 60, st.color))
            box:SetPoint("TOPLEFT", (i - 1) * (colW + 20), y)
            local stT = DS.UI.CreateLabel(box, st.title, 10, st.color, "LEFT")
            stT:SetPoint("TOPLEFT", 10, -8)
            local stD = DS.UI.CreateLabel(box, st.desc, 10, DS.COLORS.STEEL_DIM, "LEFT")
            stD:SetWidth(colW - 18)
            stD:SetPoint("TOPLEFT", 10, -24)
            if i < 3 then
                local chev = track(DS.UI.CreateLabel(c, "›", 18, DS.COLORS.GOLD, "CENTER"))
                chev:SetPoint("TOPLEFT", (i - 1) * (colW + 20) + colW + 4, y - 20)
            end
        end
        y = y - 70

        -- 3. Form Section
        local div = track(CreateSectionDivider(c, W, DS.T("DETALLES DEL CONTRATO", "CONTRACT DETAILS")))
        div:SetPoint("TOPLEFT", 0, y)
        y = y - 24

        local l1 = track(DS.UI.CreateLabel(c, DS.L("HIRE_TARGET"), 10, DS.COLORS.BONE, "LEFT"))
        l1:SetPoint("TOPLEFT", 0, y)
        local tIn = track(DS.UI.CreateInput(c, 272, 24, DS.T("Nombre Apellido (Alianza)", "First Last (Alliance)")))
        tIn:SetPoint("TOPLEFT", 0, y - 16)

        local l2 = track(DS.UI.CreateLabel(c, DS.L("HIRE_GOLD"), 10, DS.COLORS.GOLD, "LEFT"))
        l2:SetPoint("TOPLEFT", 286, y)
        local gIn = track(DS.UI.CreateInput(c, 104, 24, "25"))
        gIn:SetPoint("TOPLEFT", 286, y - 16)

        local l3 = track(DS.UI.CreateLabel(c, DS.L("HIRE_ZONE"), 10, DS.COLORS.BONE, "LEFT"))
        l3:SetPoint("TOPLEFT", 404, y)
        local zIn = track(DS.UI.CreateInput(c, 212, 24, DS.T("Estepas Ardientes", "Burning Steppes")))
        zIn:SetPoint("TOPLEFT", 404, y - 16)
        y = y - 50

        local lOff = track(DS.UI.CreateLabel(c, DS.L("HIRE_OFFICER"), 10, DS.COLORS.GOLD, "LEFT"))
        lOff:SetPoint("TOPLEFT", 0, y)
        local oIn = track(DS.UI.CreateInput(c, 260, 24, DS.L("HIRE_OFFICER_AUTO")))
        oIn:SetPoint("TOPLEFT", 0, y - 16)

        local l4 = track(DS.UI.CreateLabel(c, DS.L("HIRE_NOTES"), 10, DS.COLORS.BONE, "LEFT"))
        l4:SetPoint("TOPLEFT", 276, y)
        local nIn = track(DS.UI.CreateInput(c, 340, 24, DS.T("Clase, nivel, escolta...", "Class, level, escort...")))
        nIn:SetPoint("TOPLEFT", 276, y - 16)
        y = y - 54

        local lastReqId = FindOutboxIdByKind("HIRE")
        local lastHireSig = nil
        local statusLbl = track(DS.UI.CreateLabel(c, "", 10, DS.COLORS.GOLD, "LEFT"))
        statusLbl:SetWidth(W)
        statusLbl:SetPoint("TOPLEFT", 0, y - 42)

        if #outbox > 0 then
            statusLbl:SetTextColor(unpack(DS.COLORS.GOLD_BRIGHT))
            statusLbl:SetText(DS.T(
                "Tienes " .. #outbox .. " solicitud(es) en cola offline -> se reenvía sola al primer oficial que conecte o en 1 clic en un buzón.",
                "You have " .. #outbox .. " submission(s) in offline queue -> auto-delivers to first online officer or 1-click at any mailbox."
            ))
        end

        local mailBtn = track(DS.UI.CreateButton(c, DS.T("Enviar por Buzón (Offline)", "Send via Mail (Offline)"), 210, 32, "gold", function()
            local officerName = DS.Trim(oIn:GetText() or "")
            local tgt = DS.Trim(tIn:GetText() or "")
            local curSig = tgt .. "|" .. (gIn:GetText() or "") .. "|" .. (zIn:GetText() or "") .. "|" .. (nIn:GetText() or "") .. "|" .. officerName
            if tgt ~= "" and (not lastReqId or lastHireSig ~= curSig) then
                local okQ, _, newId = DS.Command.SubmitPublicHire("KILL", tgt, zIn:GetText(), gIn:GetText(), nIn:GetText(), officerName)
                if okQ then
                    lastReqId = newId
                    lastHireSig = curSig
                end
            end
            ShowOutboxMailAction(statusLbl, lastReqId, officerName ~= "" and officerName or defaultOfficer)
        end))

        local subBtn = track(DS.UI.CreateButton(c, DS.L("HIRE_SUBMIT"), 240, 32, "crimson", function()
            local officerName = DS.Trim(oIn:GetText() or "")
            local tgt = DS.Trim(tIn:GetText() or "")
            local ok, info, reqId = DS.Command.SubmitPublicHire("KILL", tgt, zIn:GetText(), gIn:GetText(), nIn:GetText(), officerName)
            if not ok then
                local errMsg = (info == "EMPTY_TARGET") and DS.T("Escribe el nombre del objetivo primero.", "Enter the target name first.")
                    or DS.T("Tu personaje figura en la Lista Negra del Sindicato.", "Your character is on the Syndicate Blacklist.")
                statusLbl:SetTextColor(unpack(DS.COLORS.CRIMSON_BRIGHT))
                statusLbl:SetText(errMsg)
                return
            end
            lastReqId = reqId
            lastHireSig = tgt .. "|" .. (gIn:GetText() or "") .. "|" .. (zIn:GetText() or "") .. "|" .. (nIn:GetText() or "") .. "|" .. officerName
            if DS.IsMember() then
                statusLbl:SetTextColor(unpack(DS.COLORS.GREEN))
                statusLbl:SetText(DS.L("PORTAL_ACK_OK", info))
                tIn:SetText(""); nIn:SetText("")
                return
            end
            statusLbl:SetTextColor(unpack(DS.COLORS.GOLD))
            statusLbl:SetText(officerName ~= ""
                and DS.L("PORTAL_SENDING", officerName)
                or  DS.T("Buscando oficiales de Mando conectados... esperando confirmación...", "Reaching online Command officers... awaiting confirmation..."))
            portalPending = {
                reqId = reqId,
                dest = info,
                onAck = function(offName)
                    if statusLbl and statusLbl.SetText then
                        statusLbl:SetTextColor(unpack(DS.COLORS.GREEN))
                        statusLbl:SetText(DS.L("PORTAL_ACK_OK", offName))
                    end
                    if tIn and tIn.SetText then tIn:SetText("") end
                    if nIn and nIn.SetText then nIn:SetText("") end
                end,
            }
            if _G.C_Timer and _G.C_Timer.After then
                local expectedId = reqId
                _G.C_Timer.After(4, function()
                    if portalPending and portalPending.reqId == expectedId then
                        local destName = portalPending.dest
                        portalPending = nil
                        if statusLbl and statusLbl.SetText then
                            statusLbl:SetTextColor(unpack(DS.COLORS.GOLD_BRIGHT))
                            statusLbl:SetText(DS.T(
                                "Ningún oficial conectado ahora. Guardado en tu cola automática — o pulsa 'Enviar por Buzón (Offline)' en un buzón para enviarlo a " .. destName .. ".",
                                "No officers online right now. Saved in auto-retry queue — or click 'Send via Mail (Offline)' at a mailbox to mail " .. destName .. "."
                            ))
                        end
                    end
                end)
            end
        end))
        subBtn:SetPoint("TOPLEFT", 0, y)
        mailBtn:SetPoint("LEFT", subBtn, "RIGHT", 10, 0)
    elseif subState.publicTab == "HISTORY" then
        -- ====================================================================
        -- External Client: My Contracts History, Speed Analytics & Payments
        -- ====================================================================
        local st = DS.Bounties and DS.Bounties.GetClientAnalytics and DS.Bounties.GetClientAnalytics()
            or { total = 0, executed = 0, active = 0, expired = 0, successPct = 0, avgDurationSec = 0, fastestSec = 0, totalGold = 0, paidGold = 0, pendingGold = 0, unpaidGold = 0 }
        local list = DS.Bounties and DS.Bounties.GetClientContracts and DS.Bounties.GetClientContracts() or {}

        local hdr = track(DS.UI.CreateLabel(c, DS.T("MIS CONTRATOS Y ANALÍTICA", "MY CONTRACTS & ANALYTICS"), 14, DS.COLORS.GOLD_BRIGHT, "LEFT"))
        hdr:SetPoint("TOPLEFT", 0, y)
        local hdrSub = track(DS.UI.CreateLabel(c,
            DS.T("Seguimiento en vivo, tiempos de caza y control de pagos con <Dread Syndicate>.",
                 "Live status tracking, hunt durations & payment status with <Dread Syndicate>."),
            10, DS.COLORS.STEEL_DIM, "LEFT"))
        hdrSub:SetPoint("TOPLEFT", 0, y - 18)
        y = y - 38

        -- 4 Sleek KPI Cards (fit cleanly inside W=616: 4 x 148 + 3 x 8 = 616)
        local kw = 148
        local avgStr = (st.avgDurationSec > 0) and DS.FormatDuration(st.avgDurationSec) or "—"
        local fastStr = (st.fastestSec > 0) and (DS.T("Récord: ", "Best: ") .. DS.FormatDuration(st.fastestSec)) or DS.T("Sin ejecuciones", "No kills yet")
        local compVal = string.format("%d / %d (%d%%)", st.executed, st.total, st.successPct)
        local compSub = DS.T("Activos: " .. st.active .. " · Exp.: " .. st.expired, "Active: " .. st.active .. " · Exp.: " .. st.expired)
        local payVal = DS.T("Pag: " .. st.paidGold .. "g", "Paid: " .. st.paidGold .. "g")
        local paySub = DS.T("Pend: " .. st.pendingGold .. "g", "Pend: " .. st.pendingGold .. "g") .. ((st.unpaidGold > 0) and (" · Imp: " .. st.unpaidGold .. "g") or "")

        local k1 = track(CreateMiniKPI(c, kw, 48, DS.COLORS.GREEN, DS.T("CUMPLIDOS", "COMPLETED"), compVal, compSub))
        k1:SetPoint("TOPLEFT", 0, y)
        local k2 = track(CreateMiniKPI(c, kw, 48, DS.COLORS.GOLD_BRIGHT, DS.T("TIEMPO MEDIO", "AVG HUNT TIME"), avgStr, fastStr))
        k2:SetPoint("TOPLEFT", (kw + 8) * 1, y)
        local k3 = track(CreateMiniKPI(c, kw, 48, DS.COLORS.GOLD, DS.T("ORO INVERTIDO", "GOLD INVESTED"), st.totalGold .. "g", DS.T("Contratos ejecutados", "Executed contracts")))
        k3:SetPoint("TOPLEFT", (kw + 8) * 2, y)
        local k4 = track(CreateMiniKPI(c, kw, 48, st.pendingGold > 0 and DS.COLORS.GOLD_BRIGHT or DS.COLORS.BONE, DS.T("ESTADO DE PAGOS", "PAYMENTS"), payVal, paySub))
        k4:SetPoint("TOPLEFT", (kw + 8) * 3, y)
        y = y - 58

        local pageItems, curP, totP = DS.UI.Paginate(list, subState.clientHistPage or 1, 4)
        subState.clientHistPage = curP

        if #pageItems == 0 then
            local emptyBox = track(CreateAccentInfoBlock(c, W, 92, DS.COLORS.GOLD))
            emptyBox:SetPoint("TOPLEFT", 0, y - 10)
            local e1 = DS.UI.CreateLabel(emptyBox, DS.T("Todavía no has encargado ningún contrato.", "You haven't commissioned any contracts yet."), 12, DS.COLORS.BONE, "CENTER")
            e1:SetPoint("TOP", 0, -24)
            local e2 = DS.UI.CreateLabel(emptyBox, DS.T("Cuando envíes un contrato desde 'Contratar al Sindicato', aquí verás su estado, verdugo, duración y pagos.", "When you send a contract from 'Hire the Syndicate', you'll track its status, hunter, duration & payments here."), 10, DS.COLORS.STEEL_DIM, "CENTER")
            e2:SetWidth(W - 40)
            e2:SetPoint("TOP", 0, -48)
        else
            local STATUS_META = {
                QUEUED    = { hex = "FFC49B3E", es = "EN COLA",          en = "QUEUED"    },
                MAILED    = { hex = "FF60A5FA", es = "ENVIADO · CORREO", en = "MAILED"    },
                RECEIVED  = { hex = "FF60A5FA", es = "RECIBIDO",         en = "RECEIVED"  },
                HUNTING   = { hex = "FFE03540", es = "EN CAZA",          en = "HUNTING"   },
                EXECUTED  = { hex = "FF4ADE80", es = "EJECUTADO",        en = "EXECUTED"  },
                EXPIRED   = { hex = "FF8E8A84", es = "EXPIRADO",         en = "EXPIRED"   },
                CANCELLED = { hex = "FF9E8A84", es = "CANCELADO",        en = "CANCELLED" },
            }
            for idx = 1, #pageItems do
                local item = pageItems[idx]
                local sm = STATUS_META[item.status] or STATUS_META.QUEUED
                local stTag = "|c" .. sm.hex .. "[" .. (DS.GetLang() == "ES" and sm.es or sm.en) .. "]|r"
                local payPill = (item.status == "EXECUTED") and FormatPaymentPill(item.paymentStatus or "PENDING", item.gold) or ""
                local card = track(DS.UI.CreateCard(c, W, 72, item.status == "EXECUTED" and DS.COLORS.GOLD or DS.COLORS.BORDER))
                card:SetPoint("TOPLEFT", 0, y)

                local l1 = DS.UI.CreateLabel(card,
                    string.format("%s  |cFFF0C759%s|r  ·  |cFFC49B3E%dg|r%s", stTag, item.target or "—", item.gold or 0, payPill),
                    11, DS.COLORS.BONE, "LEFT")
                l1:SetPoint("TOPLEFT", 10, -9)

                local ago = DS.UI.CreateLabel(card, DS.FormatTimeAgo(item.executedAt > 0 and item.executedAt or item.createdAt), 10, DS.COLORS.STEEL_DIM, "RIGHT")
                ago:SetPoint("TOPRIGHT", -34, -9)

                local delC = DS.UI.CreateButton(card, "X", 20, 18, "ghost", function()
                    DS.Bounties.DeleteClientContract(item.reqId)
                end)
                delC:SetPoint("TOPRIGHT", -8, -7)

                local zName = DS.Data.GetZoneName(item.mapID, item.zoneText)
                if item.status == "EXECUTED" then
                    local dur = tonumber(item.durationSec) or ((item.executedAt > 0 and item.createdAt > 0) and math.max(1, item.executedAt - item.createdAt) or 0)
                    local durStr = (dur > 0) and DS.FormatDuration(dur) or "—"
                    local l2 = DS.UI.CreateLabel(card,
                        string.format("%s: |cFFD8D2C5%s|r  ·  %s: %s  ·  %s: |cFFF0C759%s|r",
                            DS.T("Verdugo", "Slayer"), item.executedBy or "—",
                            DS.T("Zona", "Zone"), zName,
                            DS.T("Tardó", "Time"), durStr),
                        10, DS.COLORS.STEEL_DIM, "LEFT")
                    l2:SetPoint("TOPLEFT", 10, -32)

                    local l3 = DS.UI.CreateLabel(card,
                        DS.T("Tesorero de pago: ", "Payment Treasurer: ") .. "|cFFC49B3E" .. (item.treasurer or "Indulgencio Diezmos") .. "|r",
                        9, DS.COLORS.STEEL_DIM, "LEFT")
                    l3:SetPoint("TOPLEFT", 10, -51)

                    local certBtn = DS.UI.CreateButton(card, DS.T("Ver Certificado", "Certificate"), 114, 22, "gold", function()
                        DS.FireCallback("EXECUTION_CERTIFICATE", {
                            id = item.bountyId ~= "" and item.bountyId or item.reqId,
                            kind = "BOUNTY",
                            target = item.target or "",
                            killer = item.executedBy or "",
                            gold = item.gold or 0,
                            treasurer = item.treasurer or "Indulgencio Diezmos",
                            mapID = item.mapID or 0,
                            durationSec = dur,
                            isClientView = true,
                            ts = item.executedAt or item.createdAt,
                        })
                    end)
                    certBtn:SetPoint("BOTTOMRIGHT", -10, 10)
                else
                    local l2 = DS.UI.CreateLabel(card,
                        string.format("%s: |cFFD8D2C5%s|r  ·  %s: %s",
                            DS.T("Oficial", "Officer"), item.officer ~= "" and item.officer or defaultOfficer,
                            DS.T("Zona", "Zone"), zName),
                        10, DS.COLORS.STEEL_DIM, "LEFT")
                    l2:SetPoint("TOPLEFT", 10, -32)
                    if item.notes and item.notes ~= "" then
                        local l3 = DS.UI.CreateLabel(card, item.notes, 9, DS.COLORS.STEEL_DIM, "LEFT")
                        l3:SetWidth(W - 24)
                        l3:SetPoint("TOPLEFT", 10, -50)
                    end
                end
                y = y - 78
            end
        end
        AddPaginator(c, track, curP, totP, function(p) subState.clientHistPage = p; DS.MainFrame.Refresh() end)
    else
        -- ====================================================================
        -- Apply to the Guild — High-Craft Recruitment Dossier (Fits 616x502!)
        -- ====================================================================
        -- 1. Hero Banner with Emblem & Oath
        local hero = track(CreateAccentInfoBlock(c, W, 76, DS.COLORS.CRIMSON_BRIGHT))
        hero:SetPoint("TOPLEFT", 0, y)
        local emb = DS.UI.CreateEmblem(hero, 52, false)
        emb:SetPoint("LEFT", 12, -1)

        local hTitle = DS.UI.CreateLabel(hero, DS.T(
            "|cFFE03540<DREAD SYNDICATE>|r  |cFFF0C759·  SINDICATO WORLD PVP (HORDA)|r",
            "|cFFE03540<DREAD SYNDICATE>|r  |cFFF0C759·  HORDE WORLD PVP SYNDICATE|r"
        ), 13, DS.COLORS.BONE, "LEFT")
        hTitle:SetPoint("TOPLEFT", emb, "TOPRIGHT", 12, -4)

        local qTxt = DS.UI.CreateLabel(hero, DS.L("PUBLIC_OATH_QUOTE"), 11, DS.COLORS.GOLD_BRIGHT, "LEFT")
        qTxt:SetWidth(W - 86)
        qTxt:SetPoint("TOPLEFT", hTitle, "BOTTOMLEFT", 0, -5)
        y = y - 86

        -- 2. Visual Career Progression (Borderless accent cards with real Rank TGA Icons + Chevrons — NOT buttons!)
        local stages = {
            {
                rankLvl = 7,
                color   = DS.COLORS.STEEL,
                title   = DS.T("PROSPECT · Nv. 40+", "PROSPECT · Lv. 40+"),
                desc    = DS.T("Entras hoy mismo.\n30 días para completar\ntus pruebas PvP o Healer.", "Join today.\n30 days to complete\nPvP or Healer trials."),
            },
            {
                rankLvl = 5,
                color   = DS.COLORS.CRIMSON_BRIGHT,
                title   = DS.T("SLAYER · MIEMBRO", "SLAYER · FULL MEMBER"),
                desc    = DS.T("Radar en vivo y mapa,\nContratos (40% oro),\nVendettas 48h y Discord.", "Live Radar & Map pins,\nBounties (40% gold),\n48h Vendettas & Discord."),
            },
            {
                rankLvl = 4,
                color   = DS.COLORS.GOLD_BRIGHT,
                title   = DS.T("REAPER · ÉLITE 60", "REAPER · ELITE 60"),
                desc    = DS.T("Contratos VIP (60% oro),\n3 Vendettas/semana y\nSalón de la Infamia.", "VIP Bounties (60% gold),\n3 Vendettas/week &\nHall of Infamy titles."),
            },
        }
        local colW = 192
        for i = 1, 3 do
            local st = stages[i]
            local box = track(CreateAccentInfoBlock(c, colW, 78, st.color))
            box:SetPoint("TOPLEFT", (i - 1) * (colW + 20), y)
            local icon = DS.GetRankIconMarkup(st.rankLvl, 16)
            local stT = DS.UI.CreateLabel(box, icon .. "  " .. st.title, 10, st.color, "LEFT")
            stT:SetPoint("TOPLEFT", 9, -9)
            local stD = DS.UI.CreateLabel(box, st.desc, 10, DS.COLORS.BONE, "LEFT")
            stD:SetWidth(colW - 18)
            stD:SetPoint("TOPLEFT", 9, -28)
            if i < 3 then
                local chev = track(DS.UI.CreateLabel(c, "›", 20, DS.COLORS.GOLD, "CENTER"))
                chev:SetPoint("TOPLEFT", (i - 1) * (colW + 20) + colW + 4, y - 28)
            end
        end
        y = y - 86

        -- 3. Guild Highlights Strip (Clean gilded line, zero boxes)
        local perks = track(DS.UI.CreateLabel(c, DS.T(
            "|cFFF0C759✦|r Addon propio (Radar + Spy)     |cFFF0C759✦|r Contratos con oro real     |cFFF0C759✦|r Vendettas 48h     |cFFF0C759✦|r Comunidad EN / ES",
            "|cFFF0C759✦|r Custom Addon (Radar + Spy)     |cFFF0C759✦|r Real Gold Bounties     |cFFF0C759✦|r 48h Vendettas     |cFFF0C759✦|r EN / ES Community"
        ), 10, DS.COLORS.STEEL, "CENTER"))
        perks:SetWidth(W)
        perks:SetPoint("TOPLEFT", 0, y)
        y = y - 24

        -- 4. Application Form
        local div = track(CreateSectionDivider(c, W, DS.T("TU POSTULACIÓN AL SINDICATO", "YOUR SYNDICATE APPLICATION")))
        div:SetPoint("TOPLEFT", 0, y)
        y = y - 24

        local brLbl = track(DS.UI.CreateLabel(c, DS.T("Elige tu rama de pruebas:", "Choose your trial branch:"), 10, DS.COLORS.BONE, "LEFT"))
        brLbl:SetPoint("TOPLEFT", 0, y)
        local lOffA = track(DS.UI.CreateLabel(c, DS.L("HIRE_OFFICER"), 10, DS.COLORS.GOLD, "LEFT"))
        lOffA:SetPoint("TOPLEFT", 360, y)

        local selBr = "COMBAT"
        local bC, bH
        bC = track(DS.UI.CreateButton(c, DS.L("TRIAL_BRANCH_COMBAT"), 178, 25, "crimson", function()
            selBr = "COMBAT"
            bC._baseBg = DS.COLORS.CRIMSON; bC._baseBd = DS.COLORS.GOLD
            bH._baseBg = DS.COLORS.OBSIDIAN_LITE; bH._baseBd = DS.COLORS.BORDER
            DS.UI.ApplyBackdrop(bC, DS.COLORS.CRIMSON, DS.COLORS.GOLD, 1)
            DS.UI.ApplyBackdrop(bH, DS.COLORS.OBSIDIAN_LITE, DS.COLORS.BORDER, 1)
        end))
        bC:SetPoint("TOPLEFT", 0, y - 16)
        bH = track(DS.UI.CreateButton(c, DS.L("TRIAL_BRANCH_HEALER"), 160, 25, "ghost", function()
            selBr = "HEALER"
            bH._baseBg = DS.COLORS.CRIMSON; bH._baseBd = DS.COLORS.GOLD
            bC._baseBg = DS.COLORS.OBSIDIAN_LITE; bC._baseBd = DS.COLORS.BORDER
            DS.UI.ApplyBackdrop(bH, DS.COLORS.CRIMSON, DS.COLORS.GOLD, 1)
            DS.UI.ApplyBackdrop(bC, DS.COLORS.OBSIDIAN_LITE, DS.COLORS.BORDER, 1)
        end))
        bH:SetPoint("LEFT", bC, "RIGHT", 8, 0)

        local oInA = track(DS.UI.CreateInput(c, 256, 25, DS.L("HIRE_OFFICER_AUTO")))
        oInA:SetPoint("TOPLEFT", 360, y - 16)
        y = y - 52

        local nLbl = track(DS.UI.CreateLabel(c, DS.L("APPLY_NOTE"), 10, DS.COLORS.BONE, "LEFT"))
        nLbl:SetPoint("TOPLEFT", 0, y)
        local nIn = track(DS.UI.CreateInput(c, W, 56, DS.T("Cuéntanos tu clase, experiencia PvP y horario...", "Tell us your class, PvP experience & schedule...")))
        nIn:SetPoint("TOPLEFT", 0, y - 16)
        y = y - 84

        local lastReqIdA = FindOutboxIdByKind("APPLY")
        local lastApplySig = nil
        local statusLblA = track(DS.UI.CreateLabel(c, "", 10, DS.COLORS.GOLD, "LEFT"))
        statusLblA:SetWidth(W)
        statusLblA:SetPoint("TOPLEFT", 0, y - 42)

        if #outbox > 0 then
            statusLblA:SetTextColor(unpack(DS.COLORS.GOLD_BRIGHT))
            statusLblA:SetText(DS.T(
                "Tienes " .. #outbox .. " solicitud(es) en cola offline -> se reenvía sola al primer oficial que conecte o en 1 clic desde cualquier buzón.",
                "You have " .. #outbox .. " submission(s) in offline queue -> auto-delivers to first online officer or 1-click from any mailbox."
            ))
        end

        local mailBtnA = track(DS.UI.CreateButton(c, DS.T("Enviar por Buzón (Offline)", "Send via Mail (Offline)"), 210, 32, "gold", function()
            local officerName = DS.Trim(oInA:GetText() or "")
            local noteTxt = DS.Trim(nIn:GetText() or "")
            local curSig = selBr .. "|" .. noteTxt .. "|" .. officerName
            if not lastReqIdA or (noteTxt ~= "" and lastApplySig ~= curSig) then
                local okQ, _, newId = DS.Command.SubmitPublicApplication(selBr, noteTxt, officerName)
                if okQ then
                    lastReqIdA = newId
                    lastApplySig = curSig
                end
            end
            ShowOutboxMailAction(statusLblA, lastReqIdA, officerName ~= "" and officerName or defaultOfficer)
        end))

        local sendA = track(DS.UI.CreateButton(c, DS.L("APPLY_SUBMIT"), 240, 32, "crimson", function()
            local officerName = DS.Trim(oInA:GetText() or "")
            local noteTxt = DS.Trim(nIn:GetText() or "")
            local ok, info, reqId = DS.Command.SubmitPublicApplication(selBr, noteTxt, officerName)
            if not ok then
                statusLblA:SetTextColor(unpack(DS.COLORS.CRIMSON_BRIGHT))
                statusLblA:SetText(DS.T("Tu personaje figura en la Lista Negra del Sindicato.", "Your character is on the Syndicate Blacklist."))
                return
            end
            lastReqIdA = reqId
            lastApplySig = selBr .. "|" .. noteTxt .. "|" .. officerName
            if DS.IsMember() then
                statusLblA:SetTextColor(unpack(DS.COLORS.GREEN))
                statusLblA:SetText(DS.L("PORTAL_ACK_OK", info))
                nIn:SetText("")
                return
            end
            statusLblA:SetTextColor(unpack(DS.COLORS.GOLD))
            statusLblA:SetText(officerName ~= ""
                and DS.L("PORTAL_SENDING", officerName)
                or  DS.T("Buscando oficiales de Mando conectados... esperando confirmación...", "Reaching online Command officers... awaiting confirmation..."))
            portalPending = {
                reqId = reqId,
                dest = info,
                onAck = function(offName)
                    if statusLblA and statusLblA.SetText then
                        statusLblA:SetTextColor(unpack(DS.COLORS.GREEN))
                        statusLblA:SetText(DS.L("PORTAL_ACK_OK", offName))
                    end
                    if nIn and nIn.SetText then nIn:SetText("") end
                end,
            }
            if _G.C_Timer and _G.C_Timer.After then
                local expectedId = reqId
                _G.C_Timer.After(4, function()
                    if portalPending and portalPending.reqId == expectedId then
                        local destName = portalPending.dest
                        portalPending = nil
                        if statusLblA and statusLblA.SetText then
                            statusLblA:SetTextColor(unpack(DS.COLORS.GOLD_BRIGHT))
                            statusLblA:SetText(DS.T(
                                "Ningún oficial conectado ahora. Guardado en tu cola automática — o pulsa 'Enviar por Buzón (Offline)' en un buzón para enviarlo a " .. destName .. ".",
                                "No officers online right now. Saved in auto-retry queue — or click 'Send via Mail (Offline)' at a mailbox to mail " .. destName .. "."
                            ))
                        end
                    end
                end)
            end
        end))
        sendA:SetPoint("TOPLEFT", 0, y)
        mailBtnA:SetPoint("LEFT", sendA, "RIGHT", 10, 0)

        -- Persistent Application Delivery Status Strip (eliminates doubt & repeat spam for recruits)
        local lastApp = DS.char and DS.char.lastApplication
        if lastApp and lastApp.id then
            local stCol = DS.COLORS.GOLD
            local stLine = ""
            local brName = (lastApp.branch == "HEALER") and DS.T("Sanador", "Healer") or DS.T("Combate", "Combat")
            local offName = (lastApp.officer and lastApp.officer ~= "") and lastApp.officer or defaultOfficer
            local agoStr = (lastApp.ts and lastApp.ts > 0) and (" · " .. DS.FormatTimeAgo(lastApp.ts)) or ""
            local isAccepted = (lastApp.status == "ACCEPTED")
            if isAccepted then
                stCol = DS.COLORS.DISCORD
                stLine = DS.T(
                    "|cFF4ADE80[¡ACEPTADA!]|r  " .. offName .. " aceptó tu solicitud — entra a Discord para cuadrar tu invite.",
                    "|cFF4ADE80[ACCEPTED!]|r  " .. offName .. " accepted your application — join Discord for your guild invite."
                )
            elseif lastApp.status == "RECEIVED" then
                stCol = DS.COLORS.GREEN
                stLine = DS.T(
                    "|cFF4ADE80[RECIBIDA]|r  Tu postulación (" .. brName .. ") ya está en la bandeja de " .. offName .. agoStr .. ".",
                    "|cFF4ADE80[RECEIVED]|r  Your application (" .. brName .. ") is in " .. offName .. "'s inbox" .. agoStr .. "."
                )
            elseif lastApp.status == "MAILED" then
                stCol = DS.COLORS.GOLD_BRIGHT
                stLine = DS.T(
                    "|cFF60A5FA[ENVIADA POR CORREO]|r  Postulación (" .. brName .. ") enviada al buzón de " .. offName .. agoStr .. ".",
                    "|cFF60A5FA[MAILED]|r  Application (" .. brName .. ") sent to " .. offName .. "'s mailbox" .. agoStr .. "."
                )
            else
                stCol = DS.COLORS.GOLD
                stLine = DS.T(
                    "|cFFC49B3E[EN COLA AUTOMÁTICA]|r  Postulación (" .. brName .. ") pendiente de entrega a " .. offName .. agoStr .. ".",
                    "|cFFC49B3E[QUEUED]|r  Application (" .. brName .. ") awaiting delivery to " .. offName .. agoStr .. "."
                )
            end
            local stBox = track(CreateAccentInfoBlock(c, W, 28, stCol))
            stBox:SetPoint("TOPLEFT", 0, y - 64)
            local stTxt = DS.UI.CreateLabel(stBox, stLine, 10, DS.COLORS.BONE, "LEFT")
            stTxt:SetWidth(isAccepted and (W - 134) or (W - 18))
            stTxt:SetPoint("LEFT", 10, -1)
            if isAccepted then
                local discBtn = DS.UI.CreateButton(stBox, "Discord", 112, 22, "discord", function()
                    if DS.Overlays and DS.Overlays.ShowDiscordModal then
                        DS.Overlays.ShowDiscordModal(true, offName, lastApp.discord)
                    end
                end)
                discBtn:SetPoint("RIGHT", -6, 0)
            end
        end
    end
end

-- ============================================================================
-- Main Window Shell Builder (860x580 Fixed Height)
-- ============================================================================

local function BuildMainFrame()
    if frame then return frame end
    local f = DS.UI.CreatePanel("DreadSyndicateMainFrame", _G.UIParent, 860, 580, DS.COLORS.OBSIDIAN, DS.COLORS.CRIMSON_BORDER, 1)
    f:SetPoint("CENTER")
    f:SetFrameStrata("MEDIUM")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    if _G.UISpecialFrames then
        table.insert(_G.UISpecialFrames, "DreadSyndicateMainFrame")
    end

    -- Prestige Header (56px height)
    f.header = DS.UI.CreatePanel(nil, f, 856, 56, DS.COLORS.OBSIDIAN_CARD, DS.COLORS.BORDER, 1)
    f.header:SetPoint("TOP", 0, -2)

    f.emblem = DS.UI.CreateEmblem(f.header, 38, false)
    f.emblem:SetPoint("LEFT", 12, 0)

    f.brand = DS.UI.CreateLabel(f.header, "|cFF9E121BDREAD|r |cFFD8D2C5SYNDICATE|r", 15, DS.COLORS.BONE, "LEFT")
    f.brand:SetPoint("TOPLEFT", f.emblem, "TOPRIGHT", 10, -2)

    f.subInfo = DS.UI.CreateLabel(f.header, "", 11, DS.COLORS.GOLD, "LEFT")
    f.subInfo:SetPoint("BOTTOMLEFT", f.emblem, "BOTTOMRIGHT", 10, 2)

    f.layerBadge = DS.UI.CreateLabel(f.header, "", 11, DS.COLORS.STEEL_DIM, "RIGHT")
    f.layerBadge:SetPoint("RIGHT", -68, 0)

    f.helpBtn = DS.UI.CreateButton(f.header, "?", 24, 24, "ghost", function()
        subState.showGuide = not subState.showGuide
        DS.MainFrame.Refresh()
    end)
    f.helpBtn:SetPoint("RIGHT", -36, 0)

    f.closeBtn = DS.UI.CreateButton(f.header, "X", 24, 24, "crimson", function() f:Hide() end)
    f.closeBtn:SetPoint("RIGHT", -8, 0)

    -- Left Sidebar (196px width)
    f.sidebar = DS.UI.CreatePanel(nil, f, 196, 518, DS.COLORS.OBSIDIAN_CARD, DS.COLORS.BORDER, 1)
    f.sidebar:SetPoint("TOPLEFT", 2, -60)

    -- Right Content Area (652px width)
    f.content = _G.CreateFrame("Frame", nil, f)
    f.content:SetPoint("TOPLEFT", 208, -68)
    f.content:SetSize(636, 502)

    frame = f
    return f
end

function DS.MainFrame.Refresh()
    if not DS.db then return end
    local f = BuildMainFrame()

    -- Header Identity + Active Hall of Infamy Titles
    local rInfo = DS.GetRankInfo(DS.player.rankLvl)
    local titles = DS.IsMember() and DS.Infamy and DS.Infamy.GetPlayerTitles(DS.player.name) or {}
    local titleStr = (#titles > 0) and ("  ·  |cFFC49B3E" .. table.concat(titles, " · ") .. "|r") or ""
    if DS.IsMember() then
        local rIcon = DS.GetRankIconMarkup(DS.player.rankLvl, 13)
        f.subInfo:SetText(string.format("%s  |c%s%s|r  |cFF6A6662—|r  |c%s[%s]|r%s",
            rIcon, DS.Data.GetClassHex(DS.player.class), DS.player.name, rInfo.hex, rInfo.name, titleStr))
    else
        f.subInfo:SetText(DS.T("Portal Público Externo · ", "External Public Portal · ") .. DS.player.name)
    end
    f.layerBadge:SetText("v" .. DS.VERSION)

    -- Rebuild Sidebar
    DS.UI.ClearChildren(f.sidebar)
    local sTrack = function(w) return DS.UI.TrackChild(f.sidebar, w) end
    local sy = -10

    if DS.IsMember() then
        local cmdSum = (DS.IsCommand() and DS.Command and DS.Command.GetInboxSummary and DS.Command.GetInboxSummary()) or nil
        local bntSum = (not DS.IsProspect() and DS.Bounties and DS.Bounties.GetActiveGoldContractSummary and DS.Bounties.GetActiveGoldContractSummary()) or nil
        for i = 1, #MEMBER_TABS do
            local tab = MEMBER_TABS[i]
            if not tab.commandOnly or DS.IsCommand() then
                local locked = DS.IsProspect() and not tab.prospectAllowed
                local baseLbl = (tab.id == "OVERVIEW" and DS.IsReaperOrHigher()) and DS.T("Resumen", "Overview") or DS.L(tab.label)
                if tab.id == "COMMAND" and cmdSum and (cmdSum.totalPending or 0) > 0 then
                    baseLbl = baseLbl .. " |cFFF0C759(" .. tostring(cmdSum.totalPending) .. ")|r"
                elseif tab.id == "BOUNTIES" and not locked and bntSum and (bntSum.active or 0) > 0 then
                    baseLbl = baseLbl .. " |cFFF0C759(" .. tostring(bntSum.active) .. ")|r"
                end
                local lbl = (locked and "[X] " or "") .. baseLbl
                local style = (activeTab == tab.id) and "crimson" or "ghost"
                if tab.id == "COMMAND" and activeTab ~= "COMMAND" and cmdSum and (cmdSum.totalUnread or 0) > 0 then
                    style = "gold"
                elseif tab.id == "BOUNTIES" and not locked and activeTab ~= "BOUNTIES" and bntSum and (bntSum.unseen or 0) > 0 then
                    style = "gold"
                end
                local btn = sTrack(DS.UI.CreateButton(f.sidebar, lbl, 180, 28, style, function()
                    if locked then
                        DS.Print(DS.L("LOCKED_PROSPECT"))
                        return
                    end
                    activeTab = tab.id
                    subState.showGuide = false
                    DS.MainFrame.Refresh()
                end))
                btn:SetPoint("TOP", 0, sy)
                sy = sy - 33
            end
        end

        -- Bottom-left Sealed Blood Oath Badge (single clean location)
        if DS.char and DS.char.oathSigned then
            local sealBtn = sTrack(DS.UI.CreateButton(f.sidebar, DS.L("OATH_SEALED"), 180, 24, "gold", function()
                DS.Overlays.ShowOnboarding(3, true)
            end))
            sealBtn:SetPoint("BOTTOM", 0, 96)
        end

        -- Member-only Discord Invite Button right ABOVE the ES | EN language switcher (hidden from outsiders)
        local discBtn = sTrack(DS.UI.CreateButton(f.sidebar, DS.L("DISCORD_BTN"), 180, 24, "discord", function()
            DS.Overlays.ShowDiscordModal()
        end))
        discBtn:SetPoint("BOTTOM", 0, 66)
        discBtn._isDiscordBtn = true
        local dIcon = discBtn:CreateTexture(nil, "ARTWORK")
        dIcon:SetSize(16, 16)
        dIcon:SetTexture(DS.MEDIA.DISCORD)
        dIcon:SetPoint("LEFT", 8, 0)
        discBtn.label:ClearAllPoints()
        discBtn.label:SetPoint("LEFT", dIcon, "RIGHT", 6, 0)
    else
        local clCnt = (DS.Bounties and DS.Bounties.GetClientContracts and #DS.Bounties.GetClientContracts()) or 0
        local histLbl = DS.T("Mis Contratos", "My Contracts") .. (clCnt > 0 and (" (" .. clCnt .. ")") or "")
        local lastApp = DS.char and DS.char.lastApplication
        local appBadge = (lastApp and lastApp.status == "RECEIVED") and " |cFF4ADE80(OK)|r" or ""
        local pTabs = {
            { id = "HIRE",    lbl = DS.L("TAB_HIRE") },
            { id = "HISTORY", lbl = histLbl },
            { id = "APPLY",   lbl = DS.L("TAB_APPLY") .. appBadge },
        }
        for i = 1, #pTabs do
            local pt = pTabs[i]
            local btn = sTrack(DS.UI.CreateButton(f.sidebar, pt.lbl, 180, 32, subState.publicTab == pt.id and "crimson" or "ghost", function()
                subState.publicTab = pt.id
                DS.MainFrame.Refresh()
            end))
            btn:SetPoint("TOP", 0, sy)
            sy = sy - 38
        end
    end

    -- Fixed ES | EN Language Switcher right ABOVE Report Bug/Idea (never moves top header)
    local esBtn = sTrack(DS.UI.CreateButton(f.sidebar, "ES", 86, 22, DS.GetLang() == "ES" and "crimson" or "ghost", function()
        DS.SetLang("ES")
    end))
    esBtn:SetPoint("BOTTOMLEFT", 8, 38)

    local enBtn = sTrack(DS.UI.CreateButton(f.sidebar, "EN", 86, 22, DS.GetLang() == "EN" and "crimson" or "ghost", function()
        DS.SetLang("EN")
    end))
    enBtn:SetPoint("BOTTOMRIGHT", -8, 38)

    -- Bottom Report Bug / Idea Button (private GM Vault)
    local repBtn = sTrack(DS.UI.CreateButton(f.sidebar, DS.L("REPORT_BTN"), 180, 24, "ghost", function()
        DS.Overlays.ShowFeedbackModal()
    end))
    repBtn:SetPoint("BOTTOM", 0, 8)

    -- Rebuild Main Content Panel
    DS.UI.ClearChildren(f.content)
    local cTrack = function(w) return DS.UI.TrackChild(f.content, w) end

    if not DS.IsMember() then
        RenderPublicPortal(f.content, cTrack)
    elseif activeTab == "OVERVIEW" then
        RenderOverview(f.content, cTrack)
    elseif activeTab == "LEDGER" then
        RenderLedger(f.content, cTrack)
    elseif activeTab == "BOUNTIES" then
        RenderBounties(f.content, cTrack)
    elseif activeTab == "BGS" then
        RenderBGs(f.content, cTrack)
    elseif activeTab == "OPS" then
        RenderOps(f.content, cTrack)
    elseif activeTab == "MAP" then
        RenderMap(f.content, cTrack)
    elseif activeTab == "RANKINGS" then
        RenderRankings(f.content, cTrack)
    elseif activeTab == "INFAMY" then
        RenderInfamy(f.content, cTrack)
    elseif activeTab == "COMMAND" and DS.IsCommand() then
        RenderCommand(f.content, cTrack)
    else
        activeTab = "OVERVIEW"
        RenderOverview(f.content, cTrack)
    end
end

function DS.MainFrame.Open()
    if not DS.db or not DS.char then return end
    -- First-Launch Flow: Step 1 Language -> Step 2 Rank Recognition -> Step 3 Blood Oath
    if not DS.db.lang then
        DS.Overlays.ShowOnboarding(1, false)
        return
    end
    if DS.IsMember() and not DS.char.oathSigned then
        DS.Overlays.ShowOnboarding(2, false)
        return
    end

    local f = BuildMainFrame()
    DS.MainFrame.Refresh()
    f:Show()
    -- Display any offline alerts queued while player was logged off
    if DS.Overlays and DS.Overlays.FlushPendingAlerts then
        DS.Overlays.FlushPendingAlerts()
    end
end

function DS.MainFrame.OpenCommandInbox(subTab)
    if not DS.IsCommand() then return end
    activeTab = "COMMAND"
    if subTab == "GM_VAULT" and DS.IsGM() then
        subState.cmdSub = "GM_VAULT"
    elseif subTab == "RECRUIT" or subTab == "AUDIT" or subTab == "BROADCAST" then
        subState.cmdSub = subTab
    else
        subState.cmdSub = "INBOX"
    end
    subState.inboxFilter = "PENDING"
    subState.cmdPage = 1
    subState.showGuide = false
    DS.MainFrame.Open()
end

function DS.MainFrame.OpenBountiesTab(filterId)
    if not DS.IsMember() or DS.IsProspect() then return end
    activeTab = "BOUNTIES"
    if filterId == "BOUNTY" or filterId == "VENDETTA" or filterId == "WAR" or filterId == "HISTORY" then
        subState.bountyFilter = filterId
    else
        subState.bountyFilter = "BOUNTY"
    end
    subState.bountyPage = 1
    subState.showGuide = false
    DS.MainFrame.Open()
end

function DS.MainFrame.OpenPublicTab(tabId)
    if DS.IsMember() then
        DS.MainFrame.Open()
        return
    end
    if tabId == "HIRE" or tabId == "APPLY" or tabId == "HISTORY" then
        subState.publicTab = tabId
    end
    DS.MainFrame.Open()
end

function DS.MainFrame.Toggle()
    if frame and frame:IsShown() then
        frame:Hide()
    else
        DS.MainFrame.Open()
    end
end

-- Event Subscriptions
DS.RegisterCallback("TOGGLE_MAIN_FRAME", function() DS.MainFrame.Toggle() end)
DS.RegisterCallback("OPEN_MAIN_FRAME", function() DS.MainFrame.Open() end)
DS.RegisterCallback("OPEN_COMMAND_INBOX", function(subTab) DS.MainFrame.OpenCommandInbox(subTab) end)
DS.RegisterCallback("OPEN_BOUNTIES_TAB", function(filterId) DS.MainFrame.OpenBountiesTab(filterId) end)
DS.RegisterCallback("OPEN_PUBLIC_TAB", function(tabId) DS.MainFrame.OpenPublicTab(tabId) end)

local refreshEvents = {
    "LANG_CHANGED", "PLAYER_INFO_UPDATED", "TRIALS_UPDATED", "LEDGER_UPDATED",
    "BOUNTIES_UPDATED", "KOS_GUILDS_UPDATED", "BG_HISTORY_UPDATED", "OPS_UPDATED", "MAP_UPDATED",
    "INFAMY_UPDATED", "COMMAND_UPDATED", "ROSTER_UPDATED", "LAYER_UPDATED",
}
for i = 1, #refreshEvents do
    DS.RegisterCallback(refreshEvents[i], function()
        if frame and frame:IsShown() then DS.MainFrame.Refresh() end
    end)
end
