-- DreadSyndicate: Strict Top-Down Hierarchical Deployment & Native WorldMapFrame Pins
-- Anti-taint safe: never opens WorldMapFrame during InCombatLockdown() (queues until PLAYER_REGEN_ENABLED).

local _, DS = ...
DS.Map = {}

DS.Map.liveCoords = {}    -- [name] = { name, rankLvl, class, mapID, x, y, layerID, inCombat, ts }
DS.Map.tempPin = nil      -- 60s pulsing tactical pin from Kill/Fall/SOS click
local queuedMapOpen = nil
local mapPinsPool = {}
local tickAccum = 0

-- ============================================================================
-- Top-Down Coordinate Sync
-- ============================================================================

function DS.Map.BroadcastPosition()
    if not DS.IsMember() or not DS.db then return end
    local mapID, x, y, zoneText, instanceType = DS.Data.GetCurrentPlayerLocation()
    zoneText = DS.Trim(DS.SafeStr(zoneText, ""))
    instanceType = DS.SafeStr(instanceType, "none")
    if mapID <= 0 and zoneText == "" then return end
    local inCombat = _G.InCombatLockdown and DS.SafeBool(_G.InCombatLockdown(), false) or false

    -- Purge any stale first-name-only key matching our full name
    for k in pairs(DS.Map.liveCoords) do
        if k ~= DS.player.name and DS.IsSamePlayer(k, DS.player.name) then
            DS.Map.liveCoords[k] = nil
        end
    end

    -- Store own position locally (including inside dungeons/raids/BGs!)
    DS.Map.liveCoords[DS.player.name] = {
        name = DS.player.name,
        rankLvl = DS.player.rankLvl,
        class = DS.player.class,
        mapID = mapID,
        x = x,
        y = y,
        layerID = DS.player.layerID or 0,
        inCombat = inCombat,
        zoneText = zoneText,
        instanceType = instanceType,
        ts = DS.Now(),
    }

    DS.Comm.SendGuild("POS", {
        tostring(DS.player.rankLvl),
        DS.player.class,
        tostring(mapID),
        tostring(x),
        tostring(y),
        tostring(DS.player.layerID or 0),
        inCombat and "1" or "0",
        zoneText,
        instanceType,
    }, 12)
end

-- Strict top-down filter: lower ranks NEVER store or render higher ranks' positions
DS.Comm.Register("POS", function(fields, sender)
    if not DS.IsMember() or DS.IsSamePlayer(sender, DS.player.name) then return end
    local senderRank = tonumber(fields[1]) or 7
    if not DS.CanSeeOnMap(DS.player.rankLvl, senderRank) then
        DS.Map.liveCoords[sender] = nil
        return
    end
    local entry = {
        name = sender,
        rankLvl = senderRank,
        class = fields[2] or "WARRIOR",
        mapID = tonumber(fields[3]) or 0,
        x = tonumber(fields[4]) or 0,
        y = tonumber(fields[5]) or 0,
        layerID = tonumber(fields[6]) or 0,
        inCombat = (fields[7] == "1"),
        zoneText = DS.Trim(DS.SafeStr(fields[8], "")),
        instanceType = DS.SafeStr(fields[9], "none"),
        ts = DS.Now(),
    }
    -- Purge any stale first-name-only key matching this full-name sender
    for k in pairs(DS.Map.liveCoords) do
        if k ~= sender and DS.IsSamePlayer(k, sender) then
            DS.Map.liveCoords[k] = nil
        end
    end
    DS.Map.liveCoords[sender] = entry
    local rec = DS.EnsureMemberRecord(sender, entry.class, nil, senderRank)
    if rec then
        rec.zoneID = entry.mapID
        if entry.zoneText ~= "" then rec.zoneName = entry.zoneText end
        rec.layerID = entry.layerID > 0 and entry.layerID or rec.layerID
        rec.online = true
        rec.lastSeen = entry.ts
    end
    DS.Map.RefreshWorldMapPins()
    DS.FireCallback("MAP_UPDATED")
end)

function DS.Map.GetVisibleDeployment()
    local list = {}
    local seen = {}
    local now = DS.Now()
    for name, info in pairs(DS.Map.liveCoords) do
        local isSelf = DS.IsSamePlayer(name, DS.player.name)
        if (now - (info.ts or 0)) <= 300 and (isSelf or DS.CanSeeOnMap(DS.player.rankLvl, info.rankLvl)) then
            local key = (isSelf and DS.player.name or name):lower()
            if not seen[key] then
                seen[key] = true
                list[#list + 1] = info
            end
        end
    end
    return list
end

-- ============================================================================
-- 1-Click Guild Layer Hop / Group Join (Radar & SOS Alerts — 100% ToS-Safe)
-- ============================================================================

local lastJoinReqAt = {}

function DS.Map.RequestJoinMember(targetName, reason)
    if not DS.IsMember() or not DS.db then return false, "NOT_MEMBER" end
    targetName = DS.NormalizeName(targetName)
    if targetName == "" or DS.IsSamePlayer(targetName, DS.player.name) then
        return false, "INVALID_TARGET"
    end
    local now = DS.Now()
    local key = targetName:lower()
    if lastJoinReqAt[key] and (now - lastJoinReqAt[key]) < 10 then
        return false, "COOLDOWN"
    end
    lastJoinReqAt[key] = now

    local tag = (reason == "SOS") and "SOS" or "RADAR"
    DS.Comm.SendWhisper(targetName, "LAY_JOIN", { DS.player.name, tag }, 1)
    DS.Print(DS.T(
        "Solicitud de grupo/capa enviada a " .. targetName .. " (" .. tag .. ").",
        "Group/layer join request sent to " .. targetName .. " (" .. tag .. ")."
    ))
    return true
end

DS.Comm.Register("LAY_JOIN", function(fields, sender)
    if not DS.IsMember() or not DS.db then return end
    local reqName = DS.NormalizeName(fields[1] or sender)
    if reqName == "" or DS.IsSamePlayer(reqName, DS.player.name) then return end
    local isKnownMember = false
    if DS.db.members then
        for mName in pairs(DS.db.members) do
            if DS.IsSamePlayer(mName, reqName) then isKnownMember = true; break end
        end
    end
    if not isKnownMember and DS.Map.liveCoords then
        for cName in pairs(DS.Map.liveCoords) do
            if DS.IsSamePlayer(cName, reqName) then isKnownMember = true; break end
        end
    end
    if not isKnownMember then return end

    local plan = (fields[2] == "SOS") and "SOS" or "RADAR"
    DS.FireCallback("LAYER_INVITE_PROMPT", {
        hunter = reqName,
        plan = plan,
    })
end)

-- ============================================================================
-- Click-to-Map 60s Combat Pin (Anti-Taint Safe)
-- ============================================================================

local function OpenMapSafe(mapID)
    if not mapID or mapID <= 0 then return end
    if _G.OpenWorldMap then
        pcall(_G.OpenWorldMap, mapID)
    elseif _G.WorldMapFrame then
        if _G.WorldMapFrame.SetMapID then pcall(_G.WorldMapFrame.SetMapID, _G.WorldMapFrame, mapID) end
        if _G.ShowUIPanel then pcall(_G.ShowUIPanel, _G.WorldMapFrame) else pcall(_G.WorldMapFrame.Show, _G.WorldMapFrame) end
    end
    -- Also place native Blizzard UserWaypoint if available in 16001
    if DS.Map.tempPin and _G.C_Map and _G.C_Map.SetUserWaypoint and _G.UiMapPoint and _G.UiMapPoint.CreateFromCoordinates then
        local px = (DS.Map.tempPin.x or 50) / 100
        local py = (DS.Map.tempPin.y or 50) / 100
        pcall(function()
            local pt = _G.UiMapPoint.CreateFromCoordinates(mapID, px, py)
            _G.C_Map.SetUserWaypoint(pt)
            if _G.C_SuperTrack and _G.C_SuperTrack.SetSuperTrackedUserWaypoint then
                _G.C_SuperTrack.SetSuperTrackedUserWaypoint(true)
            end
        end)
    end
    DS.Map.RefreshWorldMapPins()
end

function DS.Map.FocusLocation(mapID, x, y, label, isFall)
    mapID = tonumber(mapID) or 0
    if mapID <= 0 then return false end
    DS.Map.tempPin = {
        mapID = mapID,
        x = tonumber(x) or 50,
        y = tonumber(y) or 50,
        label = DS.SafeStr(label, "Combat"),
        isFall = isFall and true or false,
        expiresAt = DS.Now() + 60,
    }

    local inCombat = _G.InCombatLockdown and DS.SafeBool(_G.InCombatLockdown(), false) or false
    if inCombat then
        queuedMapOpen = mapID
        DS.Print(DS.L("COMBAT_MAP_QUEUED"))
        return true
    end

    OpenMapSafe(mapID)
    return true
end

-- ============================================================================
-- Native WorldMapFrame Pin Renderer (Zero External Libs)
-- ============================================================================

local function GetMapCanvas()
    local wf = _G.WorldMapFrame
    if not wf then return nil end
    if wf.ScrollContainer and wf.ScrollContainer.Child then
        return wf.ScrollContainer.Child
    end
    if wf.GetCanvas then
        local ok, c = pcall(wf.GetCanvas, wf)
        if ok and c then return c end
    end
    return _G.WorldMapDetailFrame
end

local function AcquirePin(canvas, idx)
    local pin = mapPinsPool[idx]
    if not pin then
        pin = _G.CreateFrame("Button", nil, canvas)
        pin:SetSize(16, 16)
        pin:SetFrameLevel((canvas:GetFrameLevel() or 10) + 20)
        pin.tex = pin:CreateTexture(nil, "OVERLAY")
        pin.tex:SetAllPoints()
        pin.tex:SetTexture(DS.MEDIA.FLAT)
        pin.ring = pin:CreateTexture(nil, "BORDER")
        pin.ring:SetPoint("TOPLEFT", -2, 2)
        pin.ring:SetPoint("BOTTOMRIGHT", 2, -2)
        pin.ring:SetTexture(DS.MEDIA.FLAT)
        pin.ring:SetVertexColor(0.04, 0.04, 0.05, 0.95)
        pin:SetScript("OnEnter", function(self)
            if _G.GameTooltip and self.tipTitle then
                _G.GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                _G.GameTooltip:SetText(self.tipTitle, 0.85, 0.82, 0.77)
                if self.tipSub then _G.GameTooltip:AddLine(self.tipSub, 0.77, 0.61, 0.24, true) end
                _G.GameTooltip:Show()
            end
        end)
        pin:SetScript("OnLeave", function()
            if _G.GameTooltip then _G.GameTooltip:Hide() end
        end)
        mapPinsPool[idx] = pin
    end
    if pin:GetParent() ~= canvas then
        pin:SetParent(canvas)
    end
    return pin
end

function DS.Map.RefreshWorldMapPins()
    for i = 1, #mapPinsPool do
        mapPinsPool[i]:Hide()
    end
    local wf = _G.WorldMapFrame
    if not wf or not (wf.IsShown and wf:IsShown()) then return end
    local canvas = GetMapCanvas()
    if not canvas then return end
    local curMap = wf.GetMapID and DS.SafeNum(wf:GetMapID(), 0) or 0
    if curMap <= 0 then return end

    local cw, ch = canvas:GetWidth() or 0, canvas:GetHeight() or 0
    if cw <= 0 or ch <= 0 then return end

    local idx = 0
    local now = DS.Now()

    -- Draw top-down visible guildmates on this zone map (open world only)
    local visible = DS.Map.GetVisibleDeployment()
    for i = 1, #visible do
        local m = visible[i]
        local isOpenWorld = (not m.instanceType or m.instanceType == "" or m.instanceType == "none")
        if isOpenWorld and m.mapID == curMap and m.x > 0 and m.y > 0 then
            idx = idx + 1
            local pin = AcquirePin(canvas, idx)
            local rInfo = DS.GetRankInfo(m.rankLvl)
            pin:SetSize(m.rankLvl <= 2 and 14 or 11, m.rankLvl <= 2 and 14 or 11)
            pin.tex:SetVertexColor(rInfo.color[1], rInfo.color[2], rInfo.color[3], 1)
            pin:ClearAllPoints()
            pin:SetPoint("CENTER", canvas, "TOPLEFT", (m.x / 100) * cw, -(m.y / 100) * ch)
            local titles = DS.Infamy and DS.Infamy.GetPlayerTitles and DS.Infamy.GetPlayerTitles(m.name) or {}
            local titleStr = (#titles > 0) and (" · " .. titles[1]) or ""
            local clsName = DS.Data.GetClassName(m.class)
            pin.tipTitle = m.name .. " · " .. rInfo.name .. (clsName ~= "" and (" (" .. clsName .. ")") or "")
            pin.tipSub = string.format("%s (%.1f, %.1f)%s",
                DS.Data.GetZoneName(m.mapID, m.zoneText), m.x, m.y,
                titleStr
            )
            pin:Show()
        end
    end

    -- Draw 60s tactical combat/fall pin if active on this zone
    if DS.Map.tempPin and DS.Map.tempPin.mapID == curMap and now < DS.Map.tempPin.expiresAt then
        idx = idx + 1
        local pin = AcquirePin(canvas, idx)
        pin:SetSize(18, 18)
        if DS.Map.tempPin.isFall then
            pin.tex:SetVertexColor(0.55, 0.56, 0.60, 1)
        else
            pin.tex:SetVertexColor(0.84, 0.14, 0.20, 1)
        end
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", canvas, "TOPLEFT", (DS.Map.tempPin.x / 100) * cw, -(DS.Map.tempPin.y / 100) * ch)
        pin.tipTitle = DS.Map.tempPin.label
        pin.tipSub = string.format("(%.1f, %.1f) · %ds", DS.Map.tempPin.x, DS.Map.tempPin.y, DS.Map.tempPin.expiresAt - now)
        pin:Show()
    end
end

-- Periodic position broadcast & combat-end queued map opener
local mapFrame = _G.CreateFrame("Frame", "DreadSyndicateMapFrame")
mapFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
mapFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
mapFrame:RegisterEvent("ZONE_CHANGED")
mapFrame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" and queuedMapOpen then
        local targetMap = queuedMapOpen
        queuedMapOpen = nil
        OpenMapSafe(targetMap)
    elseif event == "ZONE_CHANGED_NEW_AREA" or event == "ZONE_CHANGED" then
        DS.Map.BroadcastPosition()
        DS.FireCallback("ZONE_UPDATED")
    end
end)

mapFrame:SetScript("OnUpdate", function(_, elapsed)
    tickAccum = tickAccum + (elapsed or 0)
    if tickAccum >= 15 then
        tickAccum = 0
        DS.Map.BroadcastPosition()
        DS.Map.RefreshWorldMapPins()
    end
end)

DS.RegisterCallback("ENTERING_WORLD", function()
    DS.Map.BroadcastPosition()
end)

DS.RegisterCallback("CORE_LOGIN", function()
    DS.Map.BroadcastPosition()
    if _G.WorldMapFrame and _G.WorldMapFrame.HookScript then
        pcall(function()
            _G.WorldMapFrame:HookScript("OnShow", function() DS.Map.RefreshWorldMapPins() end)
        end)
    end
end)
