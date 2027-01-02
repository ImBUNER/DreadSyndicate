-- DreadSyndicate: Native WoW Forever 16001 Nameplate Overlays
-- 1) Enemy Marked Targets (Gold Contracts & 48h Vendettas — Slayer+ ONLY, Prospects isolated)
-- 2) Allied Hall of Infamy Prestige Crests (Only for the 9 active Throne Holders)
-- Zero OnUpdate polling, 100% event-driven, combat-taint safe, Secret-Value guarded.

local _, DS = ...
DS.Nameplates = {}

local overlaysByPlate = {} -- [nameplateFrame] = badgeFrame
local unitToPlate = {}     -- [unitToken] = nameplateFrame
local badgeStateByUnit = {} -- [unitToken] = { kind, text, titleId, extra } (for inspection & tests)

local function GetNamePlateSafe(unit)
    if not unit or unit == "" then return nil end
    if not (_G.C_NamePlate and _G.C_NamePlate.GetNamePlateForUnit) then return nil end
    local ok, plate = pcall(_G.C_NamePlate.GetNamePlateForUnit, unit)
    if not ok or not plate or DS.IsSecret(plate) then return nil end
    return plate
end

local function CreateBadgeOverlay(plate)
    local b = _G.CreateFrame("Frame", nil, plate)
    b:SetSize(130, 19)
    b:SetFrameStrata("LOW")
    b:SetFrameLevel((plate.GetFrameLevel and plate:GetFrameLevel() or 5) + 8)
    if b.EnableMouse then b:EnableMouse(false) end

    -- Sleek translucent obsidian ribbon backing
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetTexture(DS.MEDIA.FLAT)
    b.bg:SetVertexColor(0.04, 0.04, 0.06, 0.80)

    -- Delicate top dark rim + glowing bottom heraldic accent bar
    b.topLine = b:CreateTexture(nil, "BORDER")
    b.topLine:SetHeight(1)
    b.topLine:SetPoint("TOPLEFT", 0, 0)
    b.topLine:SetPoint("TOPRIGHT", 0, 0)
    b.topLine:SetTexture(DS.MEDIA.FLAT)
    b.topLine:SetVertexColor(0.18, 0.16, 0.18, 0.85)

    b.botLine = b:CreateTexture(nil, "BORDER")
    b.botLine:SetHeight(1.5)
    b.botLine:SetPoint("BOTTOMLEFT", 0, 0)
    b.botLine:SetPoint("BOTTOMRIGHT", 0, 0)
    b.botLine:SetTexture(DS.MEDIA.FLAT)
    b.botLine:SetVertexColor(0.94, 0.78, 0.35, 0.95)

    -- Left framed emblem / throne icon (cropped to remove default Blizzard border)
    b.iconRim = b:CreateTexture(nil, "BORDER")
    b.iconRim:SetSize(16, 16)
    b.iconRim:SetPoint("LEFT", 4, 0)
    b.iconRim:SetTexture(DS.MEDIA.FLAT)
    b.iconRim:SetVertexColor(0.94, 0.78, 0.35, 0.95)

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(14, 14)
    b.icon:SetPoint("CENTER", b.iconRim, "CENTER", 0, 0)
    if b.icon.SetTexCoord then b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end

    -- Crisp outlined title label
    b.label = b:CreateFontString(nil, "OVERLAY")
    local fontPath = (DS.UI and DS.UI.FONT) or "Fonts\\FRIZQT__.TTF"
    pcall(b.label.SetFont, b.label, fontPath, 9, "OUTLINE")
    b.label:SetPoint("LEFT", b.iconRim, "RIGHT", 5, 0)
    b.label:SetJustifyH("LEFT")

    b:Hide()
    return b
end

local function AcquireOverlay(plate)
    local b = overlaysByPlate[plate]
    if not b then
        b = CreateBadgeOverlay(plate)
        overlaysByPlate[plate] = b
    elseif b:GetParent() ~= plate then
        b:SetParent(plate)
    end
    return b
end

local function AnchorBadgeToPlate(badge, plate, yOffset)
    badge:ClearAllPoints()
    local anchor = (plate.UnitFrame and plate.UnitFrame.name)
        or (plate.UnitFrame and plate.UnitFrame.healthBar)
        or plate.UnitFrame
        or plate
    badge:SetPoint("BOTTOM", anchor, "TOP", 0, yOffset or 4)
end

local function HideUnitBadge(unit, plate)
    if unit then
        badgeStateByUnit[unit] = nil
        plate = plate or unitToPlate[unit]
        unitToPlate[unit] = nil
    end
    if plate and overlaysByPlate[plate] then
        overlaysByPlate[plate]:Hide()
    end
end

-- Determine what (if any) badge should be displayed for a unit token
function DS.Nameplates.EvaluateUnit(unit)
    if not unit or unit == "" or not DS.db or not DS.IsMember() then return nil end
    if not (_G.UnitExists and DS.SafeBool(_G.UnitExists(unit), false)) then return nil end
    if not (_G.UnitIsPlayer and DS.SafeBool(_G.UnitIsPlayer(unit), false)) then return nil end

    local fullName = DS.GetUnitFullName(unit)
    if fullName == "" then return nil end

    local isEnemy = _G.UnitIsEnemy and DS.SafeBool(_G.UnitIsEnemy("player", unit), false) or false
    if isEnemy then
        -- 1) Enemy Marked Target (Gold Contract, 48h Vendetta, or Enemy Guild at War — Slayer+ ONLY, open world, alive)
        if not DS.IsSlayerOrHigher() then return nil end
        if DS.db.config and DS.db.config.showNameplateBadges == false then return nil end
        if DS.Combat and DS.Combat.IsOpenWorld and not DS.Combat.IsOpenWorld() then return nil end
        if _G.UnitIsDeadOrGhost and DS.SafeBool(_G.UnitIsDeadOrGhost(unit), false) then return nil end

        local b = (DS.Bounties and DS.Bounties.FindActiveTarget) and DS.Bounties.FindActiveTarget(fullName) or nil
        if b then
            local isBounty = (b.kind == "BOUNTY")
            local text = isBounty
                and (DS.T("CONTRATO", "BOUNTY") .. ((b.gold or 0) > 0 and (" · " .. tostring(b.gold) .. "g") or ""))
                or  DS.T("VENDETTA 48H", "VENDETTA 48H")
            return {
                kind = isBounty and "BOUNTY" or "VENDETTA",
                text = text,
                icon = isBounty
                    and "Interface\\Icons\\INV_Misc_Coin_01"
                    or  "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8",
                cropIcon = isBounty,
                color = isBounty and { 0.96, 0.80, 0.30 } or { 0.92, 0.22, 0.26 },
                topAccent = isBounty,
                height = 19,
                yOffset = 4,
                bountyId = b.id,
            }
        end

        -- 1b) Enemy Alliance Guild Declared at War by Command (Guild-Wide KOS)
        if _G.GetGuildInfo and DS.Bounties and DS.Bounties.FindEnemyGuild then
            local okG, gName = pcall(_G.GetGuildInfo, unit)
            local enemyGuild = okG and DS.Trim(DS.SafeStr(gName, "")) or ""
            local kos = (enemyGuild ~= "") and DS.Bounties.FindEnemyGuild(enemyGuild) or nil
            if kos then
                local shortG = kos.guild
                if #shortG > 24 then
                    local cut = 24
                    while cut > 1 and (shortG:byte(cut) or 0) >= 128 and (shortG:byte(cut) or 0) < 192 do
                        cut = cut - 1
                    end
                    if (shortG:byte(cut) or 0) >= 192 then cut = cut - 1 end
                    shortG = shortG:sub(1, math.max(1, cut)) .. "..."
                end
                return {
                    kind = "KOS_GUILD",
                    text = DS.T("GUERRA · ", "WAR · ") .. "<" .. shortG .. ">",
                    icon = "Interface\\Icons\\Ability_DualWield",
                    cropIcon = true,
                    color = { 0.94, 0.38, 0.18 },
                    topAccent = false,
                    height = 18,
                    yOffset = 4,
                    guildName = kos.guild,
                }
            end
        end
        return nil
    else
        -- 2) Friendly Guildmate — Hall of Infamy Prestige Crest (ONLY for the 9 active Throne Holders)
        if DS.db.config and DS.db.config.showInfamyPlates == false then return nil end
        if not (DS.Infamy and DS.Infamy.GetPrimaryTitleDef) then return nil end

        local def, extra, label = DS.Infamy.GetPrimaryTitleDef(fullName)
        if not def or label == "" then return nil end

        local suffix = extra > 0 and (" +" .. tostring(extra)) or ""
        local isChamp = (def.id == "CHAMPION")
        return {
            kind = "INFAMY",
            titleId = def.id,
            extra = extra,
            text = "« " .. label .. " »" .. suffix,
            icon = def.icon or DS.MEDIA.EMBLEM,
            cropIcon = (def.icon ~= nil),
            color = def.color or { 1.00, 0.84, 0.25 },
            topAccent = isChamp,
            height = isChamp and 20 or 18,
            yOffset = 5,
        }
    end
end

function DS.Nameplates.UpdateUnit(unit)
    if not unit or unit == "" then return false end
    local plate = GetNamePlateSafe(unit)
    local spec = DS.Nameplates.EvaluateUnit(unit)
    if not spec then
        HideUnitBadge(unit, plate)
        return false
    end

    badgeStateByUnit[unit] = spec
    if not plate then return true end

    unitToPlate[unit] = plate
    local b = AcquireOverlay(plate)
    local c = spec.color or { 0.94, 0.78, 0.35 }

    b:SetHeight(spec.height or 19)
    b.bg:SetVertexColor(0.04, 0.04, 0.06, spec.kind == "INFAMY" and 0.78 or 0.86)
    b.botLine:SetVertexColor(c[1], c[2], c[3], 0.95)
    if spec.topAccent then
        b.topLine:SetVertexColor(c[1], c[2], c[3], 0.70)
    else
        b.topLine:SetVertexColor(0.18, 0.16, 0.18, 0.75)
    end
    b.iconRim:SetVertexColor(c[1], c[2], c[3], 0.95)
    b.icon:SetTexture(spec.icon or DS.MEDIA.EMBLEM)
    if b.icon.SetTexCoord then
        if spec.cropIcon then
            b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        else
            b.icon:SetTexCoord(0, 1, 0, 1)
        end
    end

    b.label:SetTextColor(c[1], c[2], c[3], 1)
    b.label:SetText(spec.text or "")
    local textW = (b.label.GetStringWidth and DS.SafeNum(b.label:GetStringWidth(), 0)) or (#(spec.text or "") * 5.6)
    if textW <= 0 then textW = #(spec.text or "") * 5.6 end
    local w = math.max(92, math.min(228, math.floor(textW) + 30))
    b:SetWidth(w)

    AnchorBadgeToPlate(b, plate, spec.yOffset or 4)
    b:Show()
    return true
end

function DS.Nameplates.GetBadgeState(unit)
    return badgeStateByUnit[unit]
end

local visiblePlateUnits = {}

function DS.Nameplates.RefreshAll()
    for _, overlay in pairs(overlaysByPlate) do
        overlay:Hide()
    end
    badgeStateByUnit = {}
    unitToPlate = {}

    if not DS.db or not DS.IsMember() then return end
    if _G.C_NamePlate and _G.C_NamePlate.GetNamePlates then
        local ok, plates = pcall(_G.C_NamePlate.GetNamePlates)
        if ok and type(plates) == "table" then
            for i = 1, #plates do
                local p = plates[i]
                local u = (p and p.namePlateUnitToken) or (p and p.UnitFrame and p.UnitFrame.unit)
                if u and not DS.IsSecret(u) then
                    local tok = tostring(u)
                    visiblePlateUnits[tok] = true
                    DS.Nameplates.UpdateUnit(tok)
                end
            end
            return
        end
    end
    for i = 1, 40 do
        local u = "nameplate" .. i
        if _G.UnitExists and DS.SafeBool(_G.UnitExists(u), false) then
            visiblePlateUnits[u] = true
            DS.Nameplates.UpdateUnit(u)
        end
    end
end

-- Event-driven nameplate lifecycle (ZERO OnUpdate polling; includes UNIT_NAME_UPDATE & UNIT_FACTION for late-streamed names)
local npFrame = _G.CreateFrame("Frame", "DreadSyndicateNameplatesFrame")
npFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
npFrame:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
npFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
pcall(npFrame.RegisterEvent, npFrame, "UNIT_NAME_UPDATE")
pcall(npFrame.RegisterEvent, npFrame, "UNIT_FACTION")

npFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "NAME_PLATE_UNIT_ADDED" then
        local unit = DS.SafeStr(arg1, "")
        if unit ~= "" then
            visiblePlateUnits[unit] = true
            DS.Nameplates.UpdateUnit(unit)
            if _G.C_Timer and _G.C_Timer.After then
                _G.C_Timer.After(0, function()
                    if visiblePlateUnits[unit] then
                        DS.Nameplates.UpdateUnit(unit)
                    end
                end)
                _G.C_Timer.After(0.30, function()
                    if visiblePlateUnits[unit] and not badgeStateByUnit[unit] then
                        DS.Nameplates.UpdateUnit(unit)
                    end
                end)
            end
        end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        local unit = DS.SafeStr(arg1, "")
        if unit ~= "" then
            visiblePlateUnits[unit] = nil
            HideUnitBadge(unit)
        end
    elseif event == "UNIT_NAME_UPDATE" or event == "UNIT_FACTION" then
        local unit = DS.SafeStr(arg1, "")
        if unit ~= "" and (visiblePlateUnits[unit] or unit:sub(1, 9) == "nameplate") then
            DS.Nameplates.UpdateUnit(unit)
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        visiblePlateUnits = {}
        DS.Nameplates.RefreshAll()
    end
end)

DS.RegisterCallback("BOUNTIES_UPDATED", function() DS.Nameplates.RefreshAll() end)
DS.RegisterCallback("KOS_GUILDS_UPDATED", function() DS.Nameplates.RefreshAll() end)
DS.RegisterCallback("INFAMY_UPDATED", function() DS.Nameplates.RefreshAll() end)
DS.RegisterCallback("LANG_CHANGED", function() DS.Nameplates.RefreshAll() end)
DS.RegisterCallback("NAMEPLATES_TOGGLE", function() DS.Nameplates.RefreshAll() end)
DS.RegisterCallback("CORE_LOGIN", function() DS.Nameplates.RefreshAll() end)
DS.RegisterCallback("PLAYER_INFO_UPDATED", function() DS.Nameplates.RefreshAll() end)
DS.RegisterCallback("ROSTER_UPDATED", function() DS.Nameplates.RefreshAll() end)
