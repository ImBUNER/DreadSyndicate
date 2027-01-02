-- DreadSyndicate: 3-Step First-Launch Onboarding, Compact Kill/Streak & Ally Slain Banners,
-- Officer Broadcasts, Throne Seized Alerts, Execution Certificates, Layer Prompts, Ceremonies & Mini-HUD

local _, DS = ...
DS.Overlays = {}

local onboardingFrame
local killBannerFrame
local broadcastBannerFrame
local certModalFrame
local ceremonyModalFrame
local layerPromptFrame
local feedbackModalFrame
local miniHudFrame

local function PlayDreadSound(soundId)
    if DS.db and DS.db.config and not DS.db.config.playSounds then return end
    if _G.PlaySound and soundId then
        pcall(_G.PlaySound, soundId)
    end
end

-- ============================================================================
-- 1. 3-Step First-Launch Onboarding:
--    Step 1: Welcome + Language (ES / EN)
--    Step 2: Personalized Rank Recognition (all 8 ranks, BEFORE Blood Oath)
--    Step 3: Mandatory Blood Oath (read-only mode supported from sidebar seal)
-- ============================================================================

local function BuildOnboardingFrame()
    if onboardingFrame then return onboardingFrame end
    local f = DS.UI.CreatePanel("DreadSyndicateOnboarding", _G.UIParent, 520, 420, DS.COLORS.OBSIDIAN, DS.COLORS.CRIMSON_BORDER, 1)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()

    f.content = _G.CreateFrame("Frame", nil, f)
    f.content:SetPoint("TOPLEFT", 18, -18)
    f.content:SetPoint("BOTTOMRIGHT", -18, 18)

    onboardingFrame = f
    return f
end

function DS.Overlays.ShowOnboarding(step, readOnlyOath)
    local f = BuildOnboardingFrame()
    DS.UI.ClearChildren(f.content)
    local track = function(w) return DS.UI.TrackChild(f.content, w) end
    local c = f.content

    -- Top-right quick language switch (available on all 3 steps)
    local esBtn = track(DS.UI.CreateButton(c, "ES", 34, 20, DS.GetLang() == "ES" and "crimson" or "ghost", function()
        DS.SetLang("ES")
        DS.Overlays.ShowOnboarding(step, readOnlyOath)
    end))
    esBtn:SetPoint("TOPRIGHT", -38, 0)

    local enBtn = track(DS.UI.CreateButton(c, "EN", 34, 20, DS.GetLang() == "EN" and "crimson" or "ghost", function()
        DS.SetLang("EN")
        DS.Overlays.ShowOnboarding(step, readOnlyOath)
    end))
    enBtn:SetPoint("TOPRIGHT", 0, 0)

    if step == 1 then
        -- STEP 1: Welcome + Language Choice
        local emb = track(DS.UI.CreateEmblem(c, 88, false))
        emb:SetPoint("TOP", 0, -24)

        local title = track(DS.UI.CreateLabel(c, DS.L("SELECT_LANG_TITLE"), 16, DS.COLORS.GOLD_BRIGHT, "CENTER"))
        title:SetPoint("TOP", emb, "BOTTOM", 0, -14)

        local motto = track(DS.UI.CreateLabel(c, DS.L("MOTTO"), 12, DS.COLORS.BONE, "CENTER"))
        motto:SetWidth(440)
        motto:SetPoint("TOP", title, "BOTTOM", 0, -12)

        local subText = DS.IsMember()
            and DS.L("SELECT_LANG_SUB")
            or  DS.T(
                "Portal Público en WoW Forever: encarga Contratos PvP con oro o postula para unirte a <Dread Syndicate>. Elige tu idioma:",
                "Public Portal on WoW Forever: commission gold PvP Bounties or apply to join <Dread Syndicate>. Choose your language:"
            )
        local sub = track(DS.UI.CreateLabel(c, subText, 11, DS.COLORS.STEEL_DIM, "CENTER"))
        sub:SetWidth(440)
        sub:SetPoint("TOP", motto, "BOTTOM", 0, -18)

        local btnES = track(DS.UI.CreateButton(c, "Español (ES)", 170, 38, "crimson", function()
            DS.SetLang("ES")
            if DS.IsMember() then
                DS.Overlays.ShowOnboarding(2, false)
            else
                DS.char.onboardingDone = true
                f:Hide()
                DS.FireCallback("OPEN_MAIN_FRAME")
            end
        end))
        btnES:SetPoint("BOTTOM", -96, 36)

        local btnEN = track(DS.UI.CreateButton(c, "English (EN)", 170, 38, "gold", function()
            DS.SetLang("EN")
            if DS.IsMember() then
                DS.Overlays.ShowOnboarding(2, false)
            else
                DS.char.onboardingDone = true
                f:Hide()
                DS.FireCallback("OPEN_MAIN_FRAME")
            end
        end))
        btnEN:SetPoint("BOTTOM", 96, 36)

    elseif step == 2 then
        -- STEP 2: Personalized Rank Recognition (BEFORE Blood Oath)
        local rInfo = DS.GetRankInfo(DS.player.rankLvl)
        local recog = DS.RANK_RECOGNITION[DS.player.rankLvl] or DS.RANK_RECOGNITION[7]
        local lang = DS.GetLang()
        local titles = DS.Infamy and DS.Infamy.GetPlayerTitles and DS.Infamy.GetPlayerTitles(DS.player.name) or {}

        local emb = track(DS.UI.CreateEmblem(c, 72, false))
        emb:SetPoint("TOP", 0, -12)

        local hdr = track(DS.UI.CreateLabel(c, DS.L("RECOG_HEADER"), 11, DS.COLORS.STEEL_DIM, "CENTER"))
        hdr:SetPoint("TOP", emb, "BOTTOM", 0, -8)

        local pName = track(DS.UI.CreateLabel(c,
            string.format("|c%s%s|r  ·  |c%s%s|r", DS.Data.GetClassHex(DS.player.class), DS.player.name, rInfo.hex, rInfo.name),
            16, DS.COLORS.BONE, "CENTER"))
        pName:SetPoint("TOP", hdr, "BOTTOM", 0, -6)

        local ep = track(DS.UI.CreateLabel(c, "« " .. recog.epithet[lang] .. " »", 12, DS.COLORS.GOLD_BRIGHT, "CENTER"))
        ep:SetPoint("TOP", pName, "BOTTOM", 0, -4)

        local anchor = ep
        if #titles > 0 then
            local tLbl = track(DS.UI.CreateLabel(c, table.concat(titles, "  ·  "), 11, DS.COLORS.CRIMSON_BRIGHT, "CENTER"))
            tLbl:SetPoint("TOP", ep, "BOTTOM", 0, -6)
            anchor = tLbl
        end

        local msgCard = track(DS.UI.CreateCard(c, 464, 96, DS.COLORS.CRIMSON_BORDER))
        msgCard:SetPoint("TOP", anchor, "BOTTOM", 0, -12)
        local greet = DS.UI.CreateLabel(msgCard, string.format(recog.greeting[lang], DS.player.name), 11, DS.COLORS.BONE, "CENTER")
        greet:SetWidth(438)
        greet:SetPoint("CENTER", 0, 0)

        local perksTitle = track(DS.UI.CreateLabel(c, DS.L("RECOG_PERKS"), 10, DS.COLORS.GOLD, "CENTER"))
        perksTitle:SetPoint("TOP", msgCard, "BOTTOM", 0, -12)

        local perksTxt = track(DS.UI.CreateLabel(c, recog.perks[lang], 11, DS.COLORS.STEEL_DIM, "CENTER"))
        perksTxt:SetWidth(450)
        perksTxt:SetPoint("TOP", perksTitle, "BOTTOM", 0, -6)

        local nextBtn = track(DS.UI.CreateButton(c, DS.L("RECOG_NEXT"), 250, 34, "crimson", function()
            DS.Overlays.ShowOnboarding(3, false)
        end))
        nextBtn:SetPoint("BOTTOM", 0, 12)

    elseif step == 3 then
        -- STEP 3: Mandatory Blood Oath (or Read-Only Sealed Review)
        local emb = track(DS.UI.CreateEmblem(c, 44, false))
        emb:SetPoint("TOPLEFT", 4, -4)

        local title = track(DS.UI.CreateLabel(c, DS.L("OATH_TITLE"), 13, DS.COLORS.CRIMSON_BRIGHT, "LEFT"))
        title:SetPoint("LEFT", emb, "RIGHT", 10, 6)

        local intro = track(DS.UI.CreateLabel(c, DS.L("OATH_INTRO"), 10, DS.COLORS.STEEL_DIM, "LEFT"))
        intro:SetWidth(360)
        intro:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)

        local rulesCard = track(DS.UI.CreateCard(c, 476, 195, DS.COLORS.CRIMSON_DARK))
        rulesCard:SetPoint("TOP", 0, -64)

        local rules = DS.LOCALES.OATH_RULES[DS.GetLang()] or DS.LOCALES.OATH_RULES.EN
        local yOff = -12
        for i = 1, #rules do
            local rTxt = DS.UI.CreateLabel(rulesCard, rules[i], 11, DS.COLORS.BONE, "LEFT")
            rTxt:SetWidth(450)
            rTxt:SetPoint("TOPLEFT", 12, yOff)
            yOff = yOff - 34
        end

        local warn = track(DS.UI.CreateLabel(c, DS.L("OATH_WARN"), 11, DS.COLORS.CRIMSON_BRIGHT, "CENTER"))
        warn:SetPoint("TOP", rulesCard, "BOTTOM", 0, -10)

        if readOnlyOath and DS.char.oathSigned then
            local dateStr = _G.date and _G.date("%Y-%m-%d %H:%M", DS.char.oathSignedAt) or "Signed"
            local sealed = track(DS.UI.CreateLabel(c, DS.L("OATH_SIGNED_ON", dateStr, DS.char.oathVersion or DS.OATH_VERSION), 11, DS.COLORS.GOLD, "CENTER"))
            sealed:SetPoint("BOTTOM", 0, 44)
            local closeBtn = track(DS.UI.CreateButton(c, DS.L("CLOSE"), 140, 30, "ghost", function() f:Hide() end))
            closeBtn:SetPoint("BOTTOM", 0, 6)
        else
            local signBtn
            local chk = track(DS.UI.CreateCheckButton(c, DS.L("OATH_CHECK"), function(checked)
                if signBtn then
                    if checked then signBtn:Enable() else signBtn:Disable() end
                end
            end))
            chk:SetWidth(460)
            chk:SetPoint("BOTTOMLEFT", 8, 44)

            signBtn = track(DS.UI.CreateButton(c, DS.L("OATH_SIGN"), 220, 32, "crimson", function()
                if not chk.checked then return end
                DS.char.oathSigned = true
                DS.char.oathSignedAt = DS.Now()
                DS.char.oathVersion = DS.OATH_VERSION
                DS.char.onboardingDone = true
                if DS.Comm and DS.Comm.SendGuild then
                    DS.Comm.SendGuild("OATH_ACK", {
                        DS.VERSION,
                        tostring(DS.player.rankLvl),
                        tostring(DS.player.level),
                        DS.player.class,
                    })
                end
                PlayDreadSound(888)
                f:Hide()
                DS.FireCallback("OATH_SIGNED")
                DS.FireCallback("OPEN_MAIN_FRAME")
            end))
            signBtn:SetPoint("BOTTOM", 0, 4)
            signBtn:Disable()
        end
    end

    f:Show()
end

-- ============================================================================
-- 2. Compact LoL-Style Open-World Kill / Streak & Desaturated Ally Slain Banner
--    Clickable to open World Map (M) with 60s pin (anti-taint safe)!
-- ============================================================================

local queuedCert = nil
local queuedCeremony = nil

local function IsInCombatNow()
    return _G.InCombatLockdown and DS.SafeBool(_G.InCombatLockdown(), false) or false
end

local function PositionKillBanner(f)
    f:ClearAllPoints()
    if DS.char and DS.char.bannerPos then
        local p = DS.char.bannerPos
        f:SetPoint(p.point or "TOP", _G.UIParent, p.point or "TOP", p.x or 0, p.y or -46)
    else
        local hudOn = DS.db and DS.db.config and DS.db.config.showHud
        f:SetPoint("TOP", _G.UIParent, "TOP", 0, hudOn and -46 or -18)
    end
end

local function PositionBroadcastBanner(f)
    f:ClearAllPoints()
    if DS.char and DS.char.broadcastPos then
        local p = DS.char.broadcastPos
        f:SetPoint(p.point or "TOP", _G.UIParent, p.point or "TOP", p.x or 0, p.y or -114)
    else
        local popupShown = _G.StaticPopup1 and _G.StaticPopup1.IsShown and _G.StaticPopup1:IsShown()
        local hudOn = DS.db and DS.db.config and DS.db.config.showHud
        local yOff = popupShown and -228 or (hudOn and -114 or -86)
        f:SetPoint("TOP", _G.UIParent, "TOP", 0, yOff)
    end
end

local function BuildKillBanner()
    if killBannerFrame then return killBannerFrame end
    local f = _G.CreateFrame("Button", "DreadSyndicateKillBanner", _G.UIParent, "BackdropTemplate")
    f:SetSize(356, 60)
    PositionKillBanner(f)
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if _G.IsShiftKeyDown and _G.IsShiftKeyDown() then
            self._dragging = true
            self:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(self)
        if self._dragging then
            self._dragging = false
            self:StopMovingOrSizing()
            if DS.char then
                local pt, _, _, x, y = self:GetPoint()
                DS.char.bannerPos = { point = pt or "TOP", x = x or 0, y = y or -46 }
            end
        end
    end)
    f:Hide()

    -- Bleeding edge bars (grow in width & opacity from streak 1 -> 5)
    f.edgeTop = f:CreateTexture(nil, "OVERLAY")
    f.edgeTop:SetTexture(DS.MEDIA.FLAT)
    f.edgeTop:SetPoint("TOPLEFT", 0, 0)
    f.edgeTop:SetPoint("TOPRIGHT", 0, 0)
    f.edgeTop:SetHeight(2)

    f.edgeBot = f:CreateTexture(nil, "OVERLAY")
    f.edgeBot:SetTexture(DS.MEDIA.FLAT)
    f.edgeBot:SetPoint("BOTTOMLEFT", 0, 0)
    f.edgeBot:SetPoint("BOTTOMRIGHT", 0, 0)
    f.edgeBot:SetHeight(2)

    f.edgeLeft = f:CreateTexture(nil, "OVERLAY")
    f.edgeLeft:SetTexture(DS.MEDIA.FLAT)
    f.edgeLeft:SetPoint("TOPLEFT", 0, 0)
    f.edgeLeft:SetPoint("BOTTOMLEFT", 0, 0)
    f.edgeLeft:SetWidth(3)

    f.edgeRight = f:CreateTexture(nil, "OVERLAY")
    f.edgeRight:SetTexture(DS.MEDIA.FLAT)
    f.edgeRight:SetPoint("TOPRIGHT", 0, 0)
    f.edgeRight:SetPoint("BOTTOMRIGHT", 0, 0)
    f.edgeRight:SetWidth(3)

    f.emblem = DS.UI.CreateEmblem(f, 32, false)
    f.emblem:SetPoint("LEFT", 10, 0)

    f.line1 = DS.UI.CreateLabel(f, "", 12, DS.COLORS.CRIMSON_BRIGHT, "LEFT")
    f.line1:SetPoint("TOPLEFT", f.emblem, "TOPRIGHT", 8, 5)

    f.badgeRight = DS.UI.CreateLabel(f, "", 10, DS.COLORS.GOLD_BRIGHT, "RIGHT")
    f.badgeRight:SetPoint("TOPRIGHT", -10, -8)

    f.line2 = DS.UI.CreateLabel(f, "", 10, DS.COLORS.BONE, "LEFT")
    f.line2:SetWidth(296)
    f.line2:SetPoint("TOPLEFT", f.line1, "BOTTOMLEFT", 0, -3)

    f.line3 = DS.UI.CreateLabel(f, "", 9, DS.COLORS.GOLD, "LEFT")
    f.line3:SetWidth(296)
    f.line3:SetPoint("TOPLEFT", f.line2, "BOTTOMLEFT", 0, -3)

    f.sosQuickBtn = DS.UI.CreateButton(f, DS.T("Pedir SOS", "Send SOS"), 76, 18, "crimson", function()
        if DS.Bounties and DS.Bounties.TriggerSOS then
            DS.Bounties.TriggerSOS()
        end
        f:Hide()
    end)
    f.sosQuickBtn:SetPoint("BOTTOMRIGHT", -10, 6)
    f.sosQuickBtn:Hide()

    f:SetScript("OnClick", function(self)
        if _G.IsShiftKeyDown and _G.IsShiftKeyDown() then return end
        if self._mapID and self._mapID > 0 and DS.Map and DS.Map.FocusLocation then
            DS.Map.FocusLocation(self._mapID, self._x, self._y, self._pinLabel, self._isFall)
        end
        self:Hide()
    end)

    killBannerFrame = f
    return f
end

function DS.Overlays.ShowKillBanner(entry, isFall)
    if DS.db and DS.db.config and not DS.db.config.showKillBanners then return end
    local f = BuildKillBanner()
    f._mapID = entry.mapID or 0
    f._x = entry.x or 50
    f._y = entry.y or 50
    f._isFall = isFall and true or false

    PositionKillBanner(f)

    local zoneName = DS.Data.GetZoneName(entry.mapID, entry.zoneText)
    local coords = (entry.x and entry.x > 0) and string.format(" (%.1f, %.1f)", entry.x, entry.y) or ""
    local showDuration = 4.5

    if isFall then
        -- Desaturated cold ash/gray Ally Slain aesthetic
        DS.UI.ApplyBackdrop(f, DS.COLORS.ASH_DARK, DS.COLORS.ASH, 1)
        f.emblem:SetTexture(DS.MEDIA.EMBLEM_GRAY)
        f.edgeTop:SetVertexColor(0.45, 0.46, 0.49, 0.8)
        f.edgeBot:SetVertexColor(0.45, 0.46, 0.49, 0.8)
        f.edgeLeft:SetVertexColor(0.45, 0.46, 0.49, 0.8)
        f.edgeRight:SetVertexColor(0.45, 0.46, 0.49, 0.8)
        f.edgeLeft:SetWidth(3)
        f.edgeRight:SetWidth(3)

        local isSelfFall = DS.IsSamePlayer(entry.victim, DS.player and DS.player.name or "")
        local spellStr = DS.Trim(DS.SafeStr(entry.killingSpell, ""))
        local spellTag = (spellStr ~= "") and ("  |cFFD06068[" .. spellStr .. "]|r") or ""

        local rInfo = DS.GetRankInfo(entry.victimRank or 5)
        f.line1:SetTextColor(0.72, 0.73, 0.76, 1)
        f.line1:SetText(isSelfFall and DS.T("CAÍDO EN COMBATE", "SLAIN IN COMBAT") or DS.L("ALLY_SLAIN"))
        f.badgeRight:SetTextColor(0.62, 0.63, 0.66, 1)
        f.badgeRight:SetText(DS.L("VENDETTA_48H"))
        f.line2:SetText(string.format("%s %s  <-  %s%s", rInfo.tag, entry.victim, entry.killer, spellTag))
        f.line3:SetTextColor(0.60, 0.61, 0.64, 1)
        f.line3:SetText(zoneName .. coords .. "  ·  " .. DS.L("CLICK_MAP_HINT"))
        f._pinLabel = DS.L("ALLY_SLAIN") .. ": " .. entry.victim

        local canShowSOS = isSelfFall and DS.IsMember()
            and (not DS.Combat or not DS.Combat.IsOpenWorld or DS.Combat.IsOpenWorld())
        if canShowSOS and f.sosQuickBtn then
            f.sosQuickBtn:SetLabel(DS.T("Pedir SOS", "Send SOS"))
            f.sosQuickBtn:Show()
            f.line3:SetWidth(214)
            showDuration = 8.0
        else
            if f.sosQuickBtn then f.sosQuickBtn:Hide() end
            f.line3:SetWidth(296)
        end
    else
        if f.sosQuickBtn then f.sosQuickBtn:Hide() end
        f.line3:SetWidth(296)
        -- Escalating crimson bleeding borders (1 -> 5+ kills), gold accent for Vendetta/Bounty
        local streak = math.max(1, math.min(5, entry.streak or 1))
        local isVendettaKill = (entry.killType == "VENDETTA")
        local isBountyKill = (entry.killType == "BOUNTY")
        local titleKey = "KILL_" .. tostring(streak)
        local slashes = string.rep("/", streak)
        local edgeW = 2 + streak * 2
        local alpha = 0.45 + streak * 0.11

        local borderCol = (isVendettaKill or isBountyKill) and DS.COLORS.GOLD_BRIGHT or DS.COLORS.CRIMSON_BRIGHT
        DS.UI.ApplyBackdrop(f, DS.COLORS.OBSIDIAN, borderCol, (streak >= 3 or isVendettaKill or isBountyKill) and 2 or 1)
        f.emblem:SetTexture(DS.MEDIA.EMBLEM)
        if isVendettaKill or isBountyKill then
            f.edgeTop:SetVertexColor(0.94, 0.78, 0.35, 0.85)
            f.edgeBot:SetVertexColor(0.94, 0.78, 0.35, 0.85)
            f.edgeLeft:SetVertexColor(0.94, 0.78, 0.35, 0.85)
            f.edgeRight:SetVertexColor(0.94, 0.78, 0.35, 0.85)
        else
            f.edgeTop:SetVertexColor(0.84, 0.11, 0.16, alpha)
            f.edgeBot:SetVertexColor(0.84, 0.11, 0.16, alpha)
            f.edgeLeft:SetVertexColor(0.84, 0.11, 0.16, alpha)
            f.edgeRight:SetVertexColor(0.84, 0.11, 0.16, alpha)
        end
        f.edgeTop:SetHeight(streak >= 3 and 3 or 2)
        f.edgeBot:SetHeight(streak >= 4 and 4 or 2)
        f.edgeLeft:SetWidth(edgeW)
        f.edgeRight:SetWidth(edgeW)

        local rInfo = DS.GetRankInfo(entry.killerRank or 5)
        if isVendettaKill then
            f.line1:SetTextColor(0.94, 0.78, 0.35, 1)
            f.line1:SetText(DS.T("VENDETTA CUMPLIDA", "VENDETTA CLAIMED") .. (streak > 1 and ("  " .. slashes) or ""))
        elseif isBountyKill then
            f.line1:SetTextColor(0.94, 0.78, 0.35, 1)
            f.line1:SetText(DS.T("CONTRATO EJECUTADO", "BOUNTY EXECUTED"))
        else
            f.line1:SetTextColor(0.95, 0.22, 0.26, 1)
            f.line1:SetText(DS.L(titleKey) .. "  |cFFC49B3E" .. slashes .. "|r")
        end
        f.badgeRight:SetTextColor(0.94, 0.78, 0.35, 1)
        f.badgeRight:SetText(entry.pts > 0 and ("+" .. entry.pts .. " pts") or DS.L("TYPE_" .. (entry.killType or "SOLO")))
        f.line2:SetText(string.format("|c%s%s|r %s  ->  |c%s%s|r",
            rInfo.hex, rInfo.tag, entry.killer, DS.Data.GetClassHex(entry.victimClass), entry.victim))
        f.line3:SetTextColor(0.77, 0.61, 0.24, 1)
        f.line3:SetText(zoneName .. coords .. "  ·  " .. DS.L("CLICK_MAP_HINT"))
        f._pinLabel = entry.killer .. " -> " .. entry.victim
    end

    f:Show()
    f._hideToken = (f._hideToken or 0) + 1
    local myToken = f._hideToken
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(showDuration, function()
            if f._hideToken == myToken then f:Hide() end
        end)
    end
end

-- ============================================================================
-- 3. Compact Top-Center Officer Broadcast / Throne Seized / Event / SOS Banner
-- ============================================================================

local function BuildBroadcastBanner()
    if broadcastBannerFrame then return broadcastBannerFrame end
    local f = DS.UI.CreatePanel("DreadSyndicateBroadcastBanner", _G.UIParent, 380, 76, DS.COLORS.OBSIDIAN, DS.COLORS.GOLD, 1)
    PositionBroadcastBanner(f)
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if _G.IsShiftKeyDown and _G.IsShiftKeyDown() then
            self._dragging = true
            self:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(self)
        if self._dragging then
            self._dragging = false
            self:StopMovingOrSizing()
            if DS.char then
                local pt, _, _, x, y = self:GetPoint()
                DS.char.broadcastPos = { point = pt or "TOP", x = x or 0, y = y or -114 }
            end
        end
    end)
    f:Hide()

    f.emblem = DS.UI.CreateEmblem(f, 38, false)
    f.emblem:SetPoint("LEFT", 10, 0)

    f.cat = DS.UI.CreateLabel(f, "", 9, DS.COLORS.GOLD_BRIGHT, "LEFT")
    f.cat:SetPoint("TOPLEFT", f.emblem, "TOPRIGHT", 10, 10)

    f.title = DS.UI.CreateLabel(f, "", 12, DS.COLORS.BONE, "LEFT")
    f.title:SetWidth(286)
    f.title:SetPoint("TOPLEFT", f.cat, "BOTTOMLEFT", 0, -2)

    f.body = DS.UI.CreateLabel(f, "", 10, DS.COLORS.STEEL_DIM, "LEFT")
    f.body:SetWidth(210)
    f.body:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -2)

    f.close = DS.UI.CreateButton(f, "X", 20, 20, "ghost", function() f:Hide() end)
    f.close:SetPoint("TOPRIGHT", -6, -6)

    f.actionBtn = DS.UI.CreateButton(f, "", 86, 20, "crimson", nil)
    f.actionBtn:SetPoint("BOTTOMRIGHT", -8, 6)
    f.actionBtn:Hide()

    f.actionBtn2 = DS.UI.CreateButton(f, "", 76, 20, "gold", nil)
    f.actionBtn2:SetPoint("RIGHT", f.actionBtn, "LEFT", -4, 0)
    f.actionBtn2:Hide()

    broadcastBannerFrame = f
    return f
end

function DS.Overlays.ShowBanner(catText, titleText, bodyText, borderColor, actionLabel, onAction, action2Label, onAction2, durationSec)
    local f = BuildBroadcastBanner()
    PositionBroadcastBanner(f)
    DS.UI.ApplyBackdrop(f, DS.COLORS.OBSIDIAN, borderColor or DS.COLORS.GOLD, 1)
    f.cat:SetText(catText or "")
    f.title:SetText(titleText or "")
    f.body:SetText(bodyText or "")
    local hasSecond = (action2Label and onAction2) and true or false
    f.body:SetWidth(hasSecond and 150 or 210)
    if actionLabel and onAction then
        f.actionBtn:SetLabel(actionLabel)
        f.actionBtn:SetScript("OnClick", function()
            onAction()
            f:Hide()
        end)
        f.actionBtn:Show()
    else
        f.actionBtn:Hide()
    end
    if hasSecond then
        f.actionBtn2:SetLabel(action2Label)
        f.actionBtn2:SetScript("OnClick", function()
            onAction2()
            f:Hide()
        end)
        f.actionBtn2:Show()
    else
        f.actionBtn2:Hide()
    end
    f:Show()
    f._tok = (f._tok or 0) + 1
    local tok = f._tok
    local dur = tonumber(durationSec) or 6.0
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(dur, function()
            if f._tok == tok then f:Hide() end
        end)
    end
end

-- ============================================================================
-- 4. Execution Certificate Modal (Gold Contracts > 0g ONLY, Combat-Safe Queue)
--    Free 0g Vendettas NEVER pop a center modal — they use the compact top banner!
-- ============================================================================

function DS.Overlays.ShowExecutionCertificate(cert)
    if not cert or (cert.gold or 0) <= 0 then return end
    if IsInCombatNow() then
        queuedCert = cert
        return
    end
    if not certModalFrame then
        local f = DS.UI.CreatePanel("DreadSyndicateCertModal", _G.UIParent, 460, 290, DS.COLORS.OBSIDIAN, DS.COLORS.GOLD, 2)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f.content = _G.CreateFrame("Frame", nil, f)
        f.content:SetPoint("TOPLEFT", 16, -16)
        f.content:SetPoint("BOTTOMRIGHT", -16, 16)
        certModalFrame = f
    end

    local f = certModalFrame
    DS.UI.ClearChildren(f.content)
    local track = function(w) return DS.UI.TrackChild(f.content, w) end
    local c = f.content

    local emb = track(DS.UI.CreateEmblem(c, 54, false))
    emb:SetPoint("TOP", 0, -4)

    local hdr = track(DS.UI.CreateLabel(c, DS.L("CERT_TITLE"), 13, DS.COLORS.GOLD_BRIGHT, "CENTER"))
    hdr:SetPoint("TOP", emb, "BOTTOM", 0, -8)

    local info = track(DS.UI.CreateLabel(c,
        string.format("%s: |cFFE03540%s|r   ·   %s: |cFFD8D2C5%s|r",
            DS.T("Objetivo", "Target"), cert.target or "", DS.T("Ejecutor", "Slayer"), cert.killer or ""),
        12, DS.COLORS.BONE, "CENTER"))
    info:SetPoint("TOP", hdr, "BOTTOM", 0, -10)

    local goldLine
    if cert.isClientView then
        goldLine = string.format("%s: |cFFC49B3E%dg|r", DS.T("Importe acordado", "Agreed bounty"), cert.gold)
    else
        goldLine = string.format("%s: %dg  (%s %d%%: %dg · %s: %dg)",
            DS.T("Contrato", "Bounty"), cert.gold,
            DS.T("Cazador", "Hunter"), cert.hunterPct or 40, cert.hunterGold or 0,
            DS.T("Tesorería", "Treasury"), cert.treasuryGold or 0)
    end
    local gLbl = track(DS.UI.CreateLabel(c, goldLine, 11, DS.COLORS.GOLD_BRIGHT, "CENTER"))
    gLbl:SetPoint("TOP", info, "BOTTOM", 0, -10)

    local pay = track(DS.UI.CreateLabel(c, DS.L("CERT_PAY_INFO", cert.treasurer or "Indulgencio Diezmos"), 11, DS.COLORS.BONE, "CENTER"))
    pay:SetWidth(410)
    pay:SetPoint("TOP", gLbl, "BOTTOM", 0, -12)

    local auto = track(DS.UI.CreateLabel(c, DS.L("CERT_AUTO_SENT"), 10, DS.COLORS.GREEN, "CENTER"))
    auto:SetWidth(410)
    auto:SetPoint("TOP", pay, "BOTTOM", 0, -10)

    local closeBtn = track(DS.UI.CreateButton(c, DS.L("CLOSE"), 140, 28, "crimson", function() f:Hide() end))
    closeBtn:SetPoint("BOTTOM", 0, 4)

    f:Show()
end

-- ============================================================================
-- 5. Dual Graduation / Ascension Ceremony (Combat-Safe Queue)
-- ============================================================================

function DS.Overlays.ShowCeremony(data)
    if IsInCombatNow() then
        queuedCeremony = data
        return
    end
    if not ceremonyModalFrame then
        local f = DS.UI.CreatePanel("DreadSyndicateCeremonyModal", _G.UIParent, 480, 320, DS.COLORS.OBSIDIAN, DS.COLORS.CRIMSON_BORDER, 1)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f.content = _G.CreateFrame("Frame", nil, f)
        f.content:SetPoint("TOPLEFT", 18, -18)
        f.content:SetPoint("BOTTOMRIGHT", -18, 18)
        ceremonyModalFrame = f
    end

    local f = ceremonyModalFrame
    local isReaper = (data.rank == "Reaper")
    DS.UI.ApplyBackdrop(f, DS.COLORS.OBSIDIAN, isReaper and DS.COLORS.GOLD_BRIGHT or DS.COLORS.CRIMSON_BRIGHT, isReaper and 3 or 2)
    DS.UI.ClearChildren(f.content)
    local track = function(w) return DS.UI.TrackChild(f.content, w) end
    local c = f.content

    local emb = track(DS.UI.CreateEmblem(c, isReaper and 104 or 92, false))
    emb:SetPoint("TOP", 0, -8)

    local head = track(DS.UI.CreateLabel(c, isReaper and DS.L("REAPER_CEREMONY_HEAD") or DS.L("SLAYER_CEREMONY_HEAD"),
        isReaper and 15 or 14, isReaper and DS.COLORS.GOLD_BRIGHT or DS.COLORS.CRIMSON_BRIGHT, "CENTER"))
    head:SetPoint("TOP", emb, "BOTTOM", 0, -10)

    local body = track(DS.UI.CreateLabel(c, isReaper and DS.L("REAPER_CEREMONY_BODY") or DS.L("SLAYER_CEREMONY_BODY"),
        11, DS.COLORS.BONE, "CENTER"))
    body:SetWidth(420)
    body:SetPoint("TOP", head, "BOTTOM", 0, -10)

    local rankLbl = track(DS.UI.CreateLabel(c, isReaper and DS.L("REAPER_NEW_RANK") or DS.L("SLAYER_NEW_RANK"),
        14, DS.COLORS.GOLD_BRIGHT, "CENTER"))
    rankLbl:SetPoint("TOP", body, "BOTTOM", 0, -12)

    local okBtn = track(DS.UI.CreateButton(c, DS.L("CONTINUE"), 160, 30, isReaper and "gold" or "crimson", function()
        f:Hide()
    end))
    okBtn:SetPoint("BOTTOM", 0, 6)

    PlayDreadSound(isReaper and 8959 or 888)
    f:Show()
end

-- Flush any combat-queued Gold Contract Certificate or Graduation Ceremony once combat ends
local overlayCombatFrame = _G.CreateFrame("Frame", "DreadSyndicateOverlayCombatFrame")
overlayCombatFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
overlayCombatFrame:SetScript("OnEvent", function(_, event)
    if event ~= "PLAYER_REGEN_ENABLED" then return end
    if queuedCert then
        local c = queuedCert; queuedCert = nil
        DS.Overlays.ShowExecutionCertificate(c)
    end
    if queuedCeremony then
        local g = queuedCeremony; queuedCeremony = nil
        DS.Overlays.ShowCeremony(g)
    end
end)

-- ============================================================================
-- 6. 1-Click Layer Hop Invite Prompt (Plan A Client / Plan B Guildmate — ToS-safe)
-- ============================================================================

function DS.Overlays.ShowLayerInvitePrompt(info)
    if not layerPromptFrame then
        local f = DS.UI.CreatePanel("DreadSyndicateLayerPrompt", _G.UIParent, 360, 126, DS.COLORS.OBSIDIAN, DS.COLORS.GOLD, 2)
        f:SetPoint("CENTER", 0, 120)
        f:SetFrameStrata("DIALOG")
        f.content = _G.CreateFrame("Frame", nil, f)
        f.content:SetPoint("TOPLEFT", 14, -14)
        f.content:SetPoint("BOTTOMRIGHT", -14, 14)
        layerPromptFrame = f
    end

    local f = layerPromptFrame
    DS.UI.ClearChildren(f.content)
    local track = function(w) return DS.UI.TrackChild(f.content, w) end
    local c = f.content

    local titleStr
    if info.plan == "A" then
        titleStr = DS.T("PLAN A · SALTO DE CAPA DEL CONTRATO", "PLAN A · CONTRACT LAYER HOP")
    elseif info.plan == "SOS" then
        titleStr = DS.T("SOS · REFUERZO PIDE SALTO DE CAPA", "SOS · REINFORCEMENT LAYER HOP")
    elseif info.plan == "HOP" then
        titleStr = DS.T("RADAR · SALTO DE CAPA DEL SINDICATO", "RADAR · SYNDICATE LAYER HOP")
    elseif info.plan == "RADAR" then
        titleStr = DS.T("RADAR · PETICIÓN DE GRUPO / CAPA", "RADAR · GROUP / LAYER JOIN")
    else
        titleStr = DS.T("PLAN B · RED DE CAPAS DEL SINDICATO", "PLAN B · SYNDICATE LAYER NET")
    end
    local title = track(DS.UI.CreateLabel(c, titleStr, 12, DS.COLORS.GOLD_BRIGHT, "CENTER"))
    title:SetPoint("TOP", 0, -2)

    local msg = track(DS.UI.CreateLabel(c,
        DS.T(
            "Invita a " .. info.hunter .. " durante 5–10s para traerle a tu capa.",
            "Invite " .. info.hunter .. " for 5–10s to pull them onto your layer."
        ),
        11, DS.COLORS.BONE, "CENTER"))
    msg:SetWidth(320)
    msg:SetPoint("TOP", title, "BOTTOM", 0, -8)

    local invBtn = track(DS.UI.CreateButton(c,
        DS.T("Invitar a " .. info.hunter, "Invite " .. info.hunter), 180, 28, "crimson", function()
            if DS.Ops and DS.Ops.InvitePlayer then DS.Ops.InvitePlayer(info.hunter) end
            f:Hide()
        end))
    invBtn:SetPoint("BOTTOMLEFT", 12, 4)

    local closeBtn = track(DS.UI.CreateButton(c, DS.L("CLOSE"), 100, 28, "ghost", function() f:Hide() end))
    closeBtn:SetPoint("BOTTOMRIGHT", -12, 4)

    f:Show()
end

-- ============================================================================
-- 7. Bug / Idea Feedback Modal (Sends Silently to Discarded GM Vault)
-- ============================================================================

function DS.Overlays.ShowFeedbackModal()
    if not feedbackModalFrame then
        local f = DS.UI.CreatePanel("DreadSyndicateFeedbackModal", _G.UIParent, 420, 240, DS.COLORS.OBSIDIAN, DS.COLORS.CRIMSON_BORDER, 1)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f.content = _G.CreateFrame("Frame", nil, f)
        f.content:SetPoint("TOPLEFT", 16, -16)
        f.content:SetPoint("BOTTOMRIGHT", -16, 16)
        feedbackModalFrame = f
    end

    local f = feedbackModalFrame
    DS.UI.ClearChildren(f.content)
    local track = function(w) return DS.UI.TrackChild(f.content, w) end
    local c = f.content
    local selCat = "BUG"

    local title = track(DS.UI.CreateLabel(c, DS.L("REPORT_BTN"), 14, DS.COLORS.GOLD_BRIGHT, "LEFT"))
    title:SetPoint("TOPLEFT", 0, 0)

    local bugBtn, ideaBtn
    bugBtn = track(DS.UI.CreateButton(c, DS.T("Error / Bug", "Bug Report"), 120, 24, "crimson", function()
        selCat = "BUG"
        DS.UI.ApplyBackdrop(bugBtn, DS.COLORS.CRIMSON, DS.COLORS.GOLD, 1)
        DS.UI.ApplyBackdrop(ideaBtn, DS.COLORS.OBSIDIAN_LITE, DS.COLORS.BORDER, 1)
    end))
    bugBtn:SetPoint("TOPLEFT", 0, -28)

    ideaBtn = track(DS.UI.CreateButton(c, DS.T("Sugerencia / Idea", "Feature Idea"), 130, 24, "ghost", function()
        selCat = "IDEA"
        DS.UI.ApplyBackdrop(ideaBtn, DS.COLORS.CRIMSON, DS.COLORS.GOLD, 1)
        DS.UI.ApplyBackdrop(bugBtn, DS.COLORS.OBSIDIAN_LITE, DS.COLORS.BORDER, 1)
    end))
    ideaBtn:SetPoint("LEFT", bugBtn, "RIGHT", 8, 0)

    local input = track(DS.UI.CreateInput(c, 384, 72, DS.T("Describe el fallo o tu idea para el addon...", "Describe the bug or your idea...")))
    input:SetPoint("TOPLEFT", 0, -64)

    local note = track(DS.UI.CreateLabel(c,
        DS.T("Se envía directo al Buzón GM privado de Discarded (sin susurros en chat).", "Sent straight to Discarded's private GM Vault (zero chat whispers)."),
        10, DS.COLORS.STEEL_DIM, "LEFT"))
    note:SetPoint("TOPLEFT", input, "BOTTOMLEFT", 0, -8)

    local sendBtn = track(DS.UI.CreateButton(c, DS.L("SEND"), 130, 28, "crimson", function()
        local ok, reason = DS.Command.SubmitFeedback(selCat, input:GetText())
        if ok then
            DS.Print(DS.T("Reporte enviado al Buzón GM privado.", "Report delivered to the private GM Vault."))
            f:Hide()
        elseif reason == "RATE_LIMIT" then
            DS.Print(DS.T("Límite diario alcanzado (máx. 3 reportes / 24h).", "Daily limit reached (max 3 reports / 24h)."))
        end
    end))
    sendBtn:SetPoint("BOTTOMLEFT", 0, 4)

    local cancelBtn = track(DS.UI.CreateButton(c, DS.L("CANCEL"), 100, 28, "ghost", function() f:Hide() end))
    cancelBtn:SetPoint("BOTTOMRIGHT", 0, 4)

    f:Show()
end

-- ============================================================================
-- 7b. Member-Only Discord Invite Copy Modal (Ctrl + C)
-- ============================================================================

local discordModalFrame

function DS.Overlays.ShowDiscordModal(isRecruitAccepted, officerName, customUrl)
    local lastApp = DS.char and DS.char.lastApplication
    local acceptedExtern = (lastApp and lastApp.status == "ACCEPTED") or (isRecruitAccepted == true)
    if not DS.IsMember() and not acceptedExtern then return end
    if not discordModalFrame then
        local f = DS.UI.CreatePanel("DreadSyndicateDiscordModal", _G.UIParent, 440, 224, DS.COLORS.OBSIDIAN, DS.COLORS.DISCORD, 2)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f.content = _G.CreateFrame("Frame", nil, f)
        f.content:SetPoint("TOPLEFT", 16, -16)
        f.content:SetPoint("BOTTOMRIGHT", -16, 16)
        discordModalFrame = f
    end

    local f = discordModalFrame
    DS.UI.ClearChildren(f.content)
    local track = function(w) return DS.UI.TrackChild(f.content, w) end
    local c = f.content
    local inviteUrl = (customUrl and customUrl ~= "" and customUrl)
        or (lastApp and lastApp.discord and lastApp.discord ~= "" and lastApp.discord)
        or (DS.db and DS.db.config and DS.db.config.discordInvite)
        or "https://discord.gg/hGAb8NZRvh"

    local ico = track(c:CreateTexture(nil, "ARTWORK"))
    ico:SetSize(38, 38)
    ico:SetTexture(DS.MEDIA.DISCORD)
    ico:SetPoint("TOPLEFT", 0, 0)

    local modalTitle = (not DS.IsMember() and acceptedExtern)
        and DS.T("¡POSTULACIÓN ACEPTADA! — <DREAD SYNDICATE>", "APPLICATION ACCEPTED! — <DREAD SYNDICATE>")
        or  DS.L("DISCORD_MODAL_TITLE")
    local offLabel = (officerName and officerName ~= "") and officerName
        or (lastApp and lastApp.officer and lastApp.officer ~= "" and lastApp.officer)
        or "Discarded Namtar"
    local modalSub = (not DS.IsMember() and acceptedExtern)
        and DS.T(
            "¡Bienvenido! Copia el enlace (Ctrl + C) y entra a nuestro Discord para hablar con " .. offLabel .. " y coincidir en el juego para darte invite.",
            "Welcome! Copy the link (Ctrl + C) and join our Discord to chat with " .. offLabel .. " and coordinate your in-game guild invite."
        )
        or  DS.L("DISCORD_MODAL_SUB")

    local title = track(DS.UI.CreateLabel(c, modalTitle, 13, (not DS.IsMember() and acceptedExtern) and DS.COLORS.GREEN or DS.COLORS.BONE, "LEFT"))
    title:SetPoint("LEFT", ico, "RIGHT", 10, 6)

    local sub = track(DS.UI.CreateLabel(c, modalSub, 10, DS.COLORS.STEEL_DIM, "LEFT"))
    sub:SetWidth(350)
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)

    local box = track(DS.UI.CreateInput(c, 406, 30, nil))
    box:SetPoint("TOPLEFT", 0, -76)
    box:SetText(inviteUrl)
    box:SetScript("OnTextChanged", function(self)
        if self:GetText() ~= inviteUrl then
            self:SetText(inviteUrl)
            if self.HighlightText then self:HighlightText() end
        end
    end)
    box:SetScript("OnEscapePressed", function() f:Hide() end)
    box:SetScript("OnEditFocusGained", function(self)
        if self.HighlightText then self:HighlightText() end
    end)

    local hint = track(DS.UI.CreateLabel(c, DS.L("DISCORD_COPY_HINT"), 10, DS.COLORS.GOLD, "CENTER"))
    hint:SetPoint("TOP", box, "BOTTOM", 0, -10)

    local closeBtn = track(DS.UI.CreateButton(c, DS.L("CLOSE"), 140, 28, "discord", function() f:Hide() end))
    closeBtn:SetPoint("BOTTOM", 0, 4)

    f:Show()
    if box.SetFocus then pcall(box.SetFocus, box) end
    if box.HighlightText then pcall(box.HighlightText, box) end
end

local copyNameModalFrame

function DS.Overlays.ShowCopyNameModal(playerName)
    if not DS.IsCommand() then return end
    local cleanName = DS.NormalizeName(DS.SafeStr(playerName, ""))
    if cleanName == "" then return end

    if not copyNameModalFrame then
        local f = DS.UI.CreatePanel("DreadSyndicateCopyNameModal", _G.UIParent, 360, 152, DS.COLORS.OBSIDIAN, DS.COLORS.GOLD, 2)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f.content = _G.CreateFrame("Frame", nil, f)
        f.content:SetPoint("TOPLEFT", 14, -14)
        f.content:SetPoint("BOTTOMRIGHT", -14, 14)
        copyNameModalFrame = f
    end

    local f = copyNameModalFrame
    DS.UI.ClearChildren(f.content)
    local track = function(w) return DS.UI.TrackChild(f.content, w) end
    local c = f.content

    local title = track(DS.UI.CreateLabel(c, DS.T("COPIAR NOMBRE DEL JUGADOR", "COPY PLAYER NAME"), 12, DS.COLORS.GOLD_BRIGHT, "CENTER"))
    title:SetPoint("TOP", 0, 0)

    local sub = track(DS.UI.CreateLabel(c,
        DS.T("Pulsa Ctrl + C para copiar su nombre y apellido exactos.", "Press Ctrl + C to copy their exact full name."),
        10, DS.COLORS.STEEL_DIM, "CENTER"))
    sub:SetWidth(320)
    sub:SetPoint("TOP", title, "BOTTOM", 0, -6)

    local box = track(DS.UI.CreateInput(c, 326, 28, nil))
    box:SetPoint("TOP", sub, "BOTTOM", 0, -10)
    box:SetText(cleanName)
    box:SetScript("OnTextChanged", function(self)
        if self:GetText() ~= cleanName then
            self:SetText(cleanName)
            if self.HighlightText then self:HighlightText() end
        end
    end)
    box:SetScript("OnEscapePressed", function() f:Hide() end)
    box:SetScript("OnEditFocusGained", function(self)
        if self.HighlightText then self:HighlightText() end
    end)

    local closeBtn = track(DS.UI.CreateButton(c, DS.L("CLOSE"), 120, 26, "gold", function() f:Hide() end))
    closeBtn:SetPoint("BOTTOM", 0, 2)

    f:Show()
    if box.SetFocus then pcall(box.SetFocus, box) end
    if box.HighlightText then pcall(box.HighlightText, box) end
end

-- ============================================================================
-- 8. Draggable Compact In-Game Floating Mini-HUD
-- ============================================================================

local function BuildMiniHUD()
    if miniHudFrame then return miniHudFrame end
    local f = DS.UI.CreatePanel("DreadSyndicateMiniHUD", _G.UIParent, 236, 32, DS.COLORS.OBSIDIAN, DS.COLORS.CRIMSON_BORDER, 1)
    if DS.char and DS.char.hudPos then
        local hp = DS.char.hudPos
        f:SetPoint(hp.point or "TOP", _G.UIParent, hp.point or "TOP", hp.x or 0, hp.y or -6)
    else
        f:SetPoint("TOP", _G.UIParent, "TOP", 0, -6)
    end
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if DS.char then
            local p, _, _, x, y = self:GetPoint()
            DS.char.hudPos = { point = p or "TOP", x = x or 0, y = y or -6 }
        end
    end)

    local openBtn = _G.CreateFrame("Button", nil, f)
    openBtn:SetSize(24, 24)
    openBtn:SetPoint("LEFT", 4, 0)
    local emb = DS.UI.CreateEmblem(openBtn, 22, false)
    emb:SetPoint("CENTER")
    openBtn:SetScript("OnClick", function() DS.FireCallback("TOGGLE_MAIN_FRAME") end)

    f.zoneLbl = DS.UI.CreateLabel(f, "Dread Syndicate", 10, DS.COLORS.GOLD, "LEFT")
    f.zoneLbl:SetWidth(136)
    f.zoneLbl:SetPoint("LEFT", openBtn, "RIGHT", 6, 0)

    f.sosBtn = DS.UI.CreateButton(f, "SOS", 54, 22, "crimson", function()
        if DS.Bounties and DS.Bounties.TriggerSOS then DS.Bounties.TriggerSOS() end
    end)
    f.sosBtn:SetPoint("RIGHT", -5, 0)
    f.sosBtn:SetScript("OnEnter", function(self)
        if not _G.GameTooltip then return end
        _G.GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        _G.GameTooltip:SetText(DS.T("Baliza SOS del Sindicato", "Syndicate SOS Beacon"), 0.94, 0.78, 0.35)
        local rem = DS.Bounties and DS.Bounties.GetSOSCooldownRemaining and DS.Bounties.GetSOSCooldownRemaining() or 0
        if rem > 0 then
            _G.GameTooltip:AddLine(DS.T("Enfriamiento: " .. rem .. "s", "Cooldown: " .. rem .. "s"), 0.85, 0.30, 0.30, true)
        else
            _G.GameTooltip:AddLine(DS.T("Disponible en Mundo Abierto (antes, durante o tras morir).", "Available in Open World (before, during, or after death)."), 0.85, 0.82, 0.77, true)
        end
        _G.GameTooltip:AddLine(DS.T("Macro / Tecla: /ds sos  (Esc -> Teclas -> Dread Syndicate)", "Macro / Keybind: /ds sos  (Esc -> Keybindings -> Dread Syndicate)"), 0.54, 0.52, 0.50, true)
        _G.GameTooltip:Show()
    end)
    f.sosBtn:SetScript("OnLeave", function()
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)

    miniHudFrame = f
    return f
end

function DS.Overlays.RefreshHUD()
    if not DS.db then return end
    local f = BuildMiniHUD()
    if DS.db.config.showHud and DS.IsMember() then
        local mapID, _, _, zoneText = DS.Data.GetCurrentPlayerLocation()
        local zName = DS.Data.GetZoneName(mapID, zoneText)
        if not zName or zName == "" or zName == "Unknown" or zName == "Desconocida" then
            zName = "Dread Syndicate"
        end
        f.zoneLbl:SetText(zName)
        f:Show()
    else
        f:Hide()
    end
end

-- ============================================================================
-- Offline Pending Alerts Processor (Graduations, Thrones, Broadcasts, Events)
-- ============================================================================

function DS.Overlays.FlushPendingAlerts()
    if not DS.db or not DS.db.pendingAlerts or #DS.db.pendingAlerts == 0 then return end
    local alert = table.remove(DS.db.pendingAlerts, 1)
    if not alert then return end
    if alert.kind == "GRADUATION" then
        DS.Overlays.ShowBanner(
            DS.T("ASCENSO EN EL SINDICATO", "SYNDICATE PROMOTION"),
            alert.name .. " -> " .. alert.rank,
            DS.T("Ha superado las pruebas y reclama su nuevo rango.", "Completed the trials and claimed their new rank."),
            alert.rank == "Reaper" and DS.COLORS.GOLD_BRIGHT or DS.COLORS.CRIMSON_BRIGHT,
            DS.L("CONGRATS_BTN"),
            function() DS.Trials.SendCongratulation(alert.name, alert.rank) end
        )
    elseif alert.kind == "THRONE" then
        local tName = DS.Infamy.GetTitleLabel(alert.titleId)
        DS.Overlays.ShowBanner(
            DS.L("THRONE_SEIZED"),
            alert.newHolder .. " — " .. tName,
            alert.prevHolder ~= ""
                and DS.T("Destronó a " .. alert.prevHolder .. " (marca: " .. tostring(alert.value) .. ")", "Dethroned " .. alert.prevHolder .. " (mark: " .. tostring(alert.value) .. ")")
                or  DS.T("Reclama el trono con marca: " .. tostring(alert.value), "Claims the throne with mark: " .. tostring(alert.value)),
            DS.COLORS.GOLD_BRIGHT
        )
    elseif alert.kind == "BROADCAST" and alert.broadcast then
        local bc = alert.broadcast
        local rInfo = DS.GetRankInfo(bc.authorRank or 0)
        local bcCat = (bc.category == "CALL_TO_ARMS" and DS.T("LLAMADA A LAS ARMAS", "CALL TO ARMS"))
            or (bc.category == "DISCIPLINE" and DS.T("DISCIPLINA", "DISCIPLINE"))
            or DS.T("DECRETO", "DECREE")
        DS.Overlays.ShowBanner(bcCat .. " · " .. bc.author .. " (" .. rInfo.name .. ")", bc.title, bc.body, DS.COLORS.CRIMSON_BRIGHT)
    elseif alert.kind == "EVENT" and alert.event then
        local ev = alert.event
        DS.Overlays.ShowBanner(DS.L("NEW_EVENT_ALERT"), ev.title, ev.whenText .. (ev.prizeGold > 0 and (" · " .. ev.prizeGold .. "g") or ""), DS.COLORS.GOLD_BRIGHT)
    end
end

-- ============================================================================
-- Callback Subscriptions
-- ============================================================================

DS.RegisterCallback("KILL_BANNER", function(entry) DS.Overlays.ShowKillBanner(entry, false) end)
DS.RegisterCallback("FALL_BANNER", function(entry) DS.Overlays.ShowKillBanner(entry, true) end)
DS.RegisterCallback("EXECUTION_CERTIFICATE", function(cert) DS.Overlays.ShowExecutionCertificate(cert) end)
DS.RegisterCallback("SHOW_GRADUATION", function(data) DS.Overlays.ShowCeremony(data) end)
DS.RegisterCallback("LAYER_INVITE_PROMPT", function(info) DS.Overlays.ShowLayerInvitePrompt(info) end)
DS.RegisterCallback("HUD_TOGGLE", function() DS.Overlays.RefreshHUD() end)
DS.RegisterCallback("ZONE_UPDATED", function() DS.Overlays.RefreshHUD() end)
DS.RegisterCallback("ENTERING_WORLD", function() DS.Overlays.RefreshHUD() end)
DS.RegisterCallback("LANG_CHANGED", function() DS.Overlays.RefreshHUD() end)
DS.RegisterCallback("CORE_LOGIN", function() DS.Overlays.RefreshHUD() end)
DS.RegisterCallback("PLAYER_INFO_UPDATED", function() DS.Overlays.RefreshHUD() end)
DS.RegisterCallback("ROSTER_UPDATED", function() DS.Overlays.RefreshHUD() end)
DS.RegisterCallback("OPEN_ONBOARDING", function(force)
    if force then DS.Overlays.ShowOnboarding(1, false) end
end)

-- First-install auto-welcome for external players so they immediately discover Hire & Apply
local outsiderWelcomeChecked = false
DS.RegisterCallback("ENTERING_WORLD", function()
    if outsiderWelcomeChecked then return end
    if not (_G.C_Timer and _G.C_Timer.After) then return end
    _G.C_Timer.After(3.0, function()
        if outsiderWelcomeChecked or not DS.db or not DS.char then return end
        -- If player is in a guild whose name hasn't finished loading from WoW yet, wait slightly longer
        if _G.IsInGuild and DS.SafeBool(_G.IsInGuild(), false) and not DS.player.guildName then
            DS.RefreshPlayerInfo()
            if not DS.player.guildName then return end
        end
        outsiderWelcomeChecked = true
        if DS.IsMember() then return end
        if DS.char.onboardingDone then return end
        if IsInCombatNow() then return end
        if onboardingFrame and onboardingFrame:IsShown() then return end
        local mf = _G.DreadSyndicateMainFrame
        if mf and mf.IsShown and mf:IsShown() then return end

        if not DS.db.lang then
            DS.Overlays.ShowOnboarding(1, false)
        else
            DS.char.onboardingDone = true
            DS.Overlays.ShowBanner(
                DS.T("PORTAL PÚBLICO · <DREAD SYNDICATE>", "PUBLIC PORTAL · <DREAD SYNDICATE>"),
                DS.T("Contratos PvP y Reclutamiento Abierto", "PvP Bounties & Open Recruitment"),
                DS.T("Encarga una cabeza o postula al Sindicato.", "Commission a bounty or apply to the Syndicate."),
                DS.COLORS.GOLD_BRIGHT,
                DS.T("Postular", "Apply"),
                function() DS.FireCallback("OPEN_PUBLIC_TAB", "APPLY") end,
                DS.T("Contratar", "Hire"),
                function() DS.FireCallback("OPEN_PUBLIC_TAB", "HIRE") end,
                11.0
            )
        end
    end)
end)

DS.RegisterCallback("OFFICER_BROADCAST", function(bc)
    local rInfo = DS.GetRankInfo(bc.authorRank or 0)
    local bcCat = (bc.category == "CALL_TO_ARMS" and DS.T("LLAMADA A LAS ARMAS", "CALL TO ARMS"))
        or (bc.category == "DISCIPLINE" and DS.T("DISCIPLINA", "DISCIPLINE"))
        or DS.T("DECRETO", "DECREE")
    DS.Overlays.ShowBanner(bcCat .. " · " .. bc.author .. " (" .. rInfo.name .. ")", bc.title, bc.body, DS.COLORS.CRIMSON_BRIGHT)
end)

DS.RegisterCallback("THRONE_SEIZED", function(alert)
    local tName = DS.Infamy.GetTitleLabel(alert.titleId)
    DS.Overlays.ShowBanner(DS.L("THRONE_SEIZED"), alert.newHolder .. " — " .. tName,
        alert.prevHolder ~= "" and (alert.prevHolder .. " -> " .. alert.newHolder .. " (" .. tostring(alert.value) .. ")") or tostring(alert.value),
        DS.COLORS.GOLD_BRIGHT)
end)

DS.RegisterCallback("EVENT_ANNOUNCED", function(ev)
    DS.Overlays.ShowBanner(DS.L("NEW_EVENT_ALERT"), ev.title, ev.whenText .. (ev.prizeGold > 0 and (" · " .. ev.prizeGold .. "g") or ""), DS.COLORS.GOLD_BRIGHT)
end)

DS.RegisterCallback("GUILD_GRADUATION_ALERT", function(alert)
    DS.Overlays.ShowBanner(
        DS.T("ASCENSO EN EL SINDICATO", "SYNDICATE PROMOTION"),
        alert.name .. " -> " .. alert.rank,
        DS.T("Ha superado las pruebas del Sindicato.", "Conquered the Syndicate trials."),
        alert.rank == "Reaper" and DS.COLORS.GOLD_BRIGHT or DS.COLORS.CRIMSON_BRIGHT,
        DS.L("CONGRATS_BTN"),
        function() DS.Trials.SendCongratulation(alert.name, alert.rank) end
    )
end)

DS.RegisterCallback("SOS_ALERT", function(sos)
    local zName = DS.Data.GetZoneName(sos.mapID, sos.zoneText)
    local hasCoords = ((sos.x or 0) > 0) or ((sos.y or 0) > 0)
    local locLine = hasCoords and (zName .. string.format(" (%.1f, %.1f)", sos.x or 0, sos.y or 0)) or zName
    local isSelf = DS.IsSamePlayer(sos.player, DS.player.name)
    DS.Overlays.ShowBanner(
        "SOS · " .. sos.player,
        locLine,
        DS.T("Refuerzos solicitados en mundo abierto", "Open-world reinforcements requested"),
        DS.COLORS.CRIMSON_BRIGHT,
        DS.T("Ver Mapa", "Open Map"),
        function() DS.Map.FocusLocation(sos.mapID, sos.x, sos.y, "SOS: " .. sos.player, false) end,
        not isSelf and DS.T("Unirme", "Join") or nil,
        not isSelf and function() DS.Map.RequestJoinMember(sos.player, "SOS") end or nil
    )
end)

DS.RegisterCallback("RESET_OVERLAY_POS", function()
    if miniHudFrame then
        miniHudFrame:ClearAllPoints()
        miniHudFrame:SetPoint("TOP", _G.UIParent, "TOP", 0, -6)
    end
    if killBannerFrame then PositionKillBanner(killBannerFrame) end
    if broadcastBannerFrame then PositionBroadcastBanner(broadcastBannerFrame) end
end)

-- ============================================================================
-- 9. Spy-Style Target Sighting Alert + Native GameTooltip Marked & Infamy Badges
-- ============================================================================

DS.RegisterCallback("TARGET_SPOTTED_ALERT", function(info)
    if not DS.IsSlayerOrHigher() or not info or not info.entry then return end
    local b = info.entry
    local isBounty = (b.kind == "BOUNTY")
    local tagStr = isBounty
        and (DS.T("CONTRATO", "BOUNTY") .. ((b.gold or 0) > 0 and (" " .. b.gold .. "g") or ""))
        or  DS.T("VENDETTA 48H (+25 pts)", "VENDETTA 48H (+25 pts)")

    local catLine = info.isLocal
        and (DS.T("OBJETIVO AVISTADO CERCA · ", "TARGET SPOTTED NEARBY · ") .. tagStr)
        or  (DS.T("AVISTADO POR " .. (info.spotter or "") .. " · ", "SPOTTED BY " .. (info.spotter or "") .. " · ") .. tagStr)

    local meta = DS.Data.FormatUnitMeta(b.targetLevel, b.targetClass, b.targetRace)
    local titleLine = string.format("|c%s%s|r%s",
        DS.Data.GetClassHex(b.targetClass), b.target or "", meta ~= "" and ("  (" .. meta .. ")") or "")

    local zName = DS.Data.GetZoneName(info.mapID or b.mapID, info.zoneText)
    local hasCoords = ((info.x or 0) > 0) or ((info.y or 0) > 0)
    local bodyLine = hasCoords and string.format("%s (%.1f, %.1f)", zName, info.x, info.y) or zName

    PlayDreadSound(3175)
    DS.Overlays.ShowBanner(
        catLine,
        titleLine,
        bodyLine,
        isBounty and DS.COLORS.GOLD_BRIGHT or DS.COLORS.CRIMSON_BRIGHT,
        DS.T("Ver Mapa", "Open Map"),
        function() DS.Map.FocusLocation(info.mapID or b.mapID, info.x or b.x, info.y or b.y, b.target or "Target", false) end
    )
end)

DS.RegisterCallback("ENEMY_GUILD_SPOTTED_ALERT", function(info)
    if not DS.IsSlayerOrHigher() or not info or not info.kos then return end
    local kos = info.kos
    local gName = DS.SafeStr(kos.guild, "Alliance")
    local catLine = info.isLocal
        and DS.T("GUERRA DE SANGRE CERCA · <" .. gName .. ">", "BLOOD WAR NEARBY · <" .. gName .. ">")
        or  DS.T("AVISTADO POR " .. (info.spotter or "") .. " · <" .. gName .. ">", "SPOTTED BY " .. (info.spotter or "") .. " · <" .. gName .. ">")

    local meta = DS.Data.FormatUnitMeta(info.targetLevel, info.targetClass, info.targetRace)
    local titleLine = string.format("|c%s%s|r%s",
        DS.Data.GetClassHex(info.targetClass), info.target or "", meta ~= "" and ("  (" .. meta .. ")") or "")

    local zName = DS.Data.GetZoneName(info.mapID, info.zoneText)
    local hasCoords = ((info.x or 0) > 0) or ((info.y or 0) > 0)
    local bodyLine = hasCoords and string.format("%s (%.1f, %.1f)", zName, info.x, info.y) or zName

    PlayDreadSound(3175)
    DS.Overlays.ShowBanner(
        catLine,
        titleLine,
        bodyLine,
        DS.COLORS.CRIMSON_BRIGHT,
        DS.T("Ver Mapa", "Open Map"),
        function() DS.Map.FocusLocation(info.mapID, info.x, info.y, "<" .. gName .. "> " .. (info.target or ""), false) end
    )
end)

local function AppendMarkedTooltipLine(tooltip)
    if not tooltip or not DS.IsMember() then return end
    if not tooltip.GetUnit then return end
    local okU, _, unit = pcall(tooltip.GetUnit, tooltip)
    if not okU or not unit or DS.IsSecret(unit) then return end
    if not (_G.UnitExists and DS.SafeBool(_G.UnitExists(unit), false)) then return end
    if not (_G.UnitIsPlayer and DS.SafeBool(_G.UnitIsPlayer(unit), false)) then return end

    local name = DS.GetUnitFullName(unit)
    if name == "" then return end

    local isEnemy = _G.UnitIsEnemy and DS.SafeBool(_G.UnitIsEnemy("player", unit), false) or false
    if isEnemy then
        if not DS.IsSlayerOrHigher() or not DS.Bounties then return end
        local b = DS.Bounties.FindActiveTarget and DS.Bounties.FindActiveTarget(name) or nil
        if b then
            local badge = (b.kind == "BOUNTY")
                and DS.T("CONTRATO ACTIVO (" .. tostring(b.gold or 0) .. "g)", "ACTIVE BOUNTY (" .. tostring(b.gold or 0) .. "g)")
                or  DS.T("VENDETTA 48H (+25 pts)", "VENDETTA 48H (+25 pts)")
            if tooltip.AddLine then
                pcall(tooltip.AddLine, tooltip, "|cFFF0C759[Dread Syndicate]|r |cFFE03540" .. badge .. "|r")
            end
            return
        end
        if _G.GetGuildInfo and DS.Bounties.FindEnemyGuild then
            local okG, gName = pcall(_G.GetGuildInfo, unit)
            if okG and gName and not DS.IsSecret(gName) then
                local kos = DS.Bounties.FindEnemyGuild(gName)
                if kos then
                    local warText = DS.T(
                        "GUERRA DE SANGRE (<" .. tostring(kos.guild or gName) .. ">)",
                        "BLOOD WAR (<" .. tostring(kos.guild or gName) .. ">)"
                    )
                    if tooltip.AddLine then
                        pcall(tooltip.AddLine, tooltip, "|cFFF0C759[Dread Syndicate]|r |cFFF0612E" .. warText .. "|r")
                    end
                end
            end
        end
    else
        -- Friendly guildmate: display Hall of Infamy prestige throne(s) if they hold one!
        if not (DS.Infamy and DS.Infamy.GetPrimaryTitleDef) then return end
        local def, extra, label = DS.Infamy.GetPrimaryTitleDef(name)
        if not def or label == "" then return end
        local suffix = extra > 0 and (" (+" .. tostring(extra) .. ")") or ""
        local iconTag = def.icon and ("|T" .. def.icon .. ":13:13:0:0|t ") or ""
        if tooltip.AddLine then
            pcall(tooltip.AddLine, tooltip,
                "|cFF9E121B[Dread Syndicate]|r " .. iconTag .. "|c" .. (def.hex or "FFFFD740") .. label .. suffix .. "|r")
        end
    end
end

DS.RegisterCallback("CORE_LOGIN", function()
    if _G.TooltipDataProcessor and _G.TooltipDataProcessor.AddTooltipPostCall and _G.Enum and _G.Enum.TooltipDataType and _G.Enum.TooltipDataType.Unit then
        pcall(_G.TooltipDataProcessor.AddTooltipPostCall, _G.Enum.TooltipDataType.Unit, function(tooltip)
            if tooltip == _G.GameTooltip then AppendMarkedTooltipLine(tooltip) end
        end)
    elseif _G.GameTooltip and _G.GameTooltip.HookScript then
        pcall(_G.GameTooltip.HookScript, _G.GameTooltip, "OnTooltipSetUnit", AppendMarkedTooltipLine)
    end
end)


