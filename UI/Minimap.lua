-- DreadSyndicate: Draggable Minimap Button + WoW Forever 16001 AddonCompartmentFrame Registration

local _, DS = ...
DS.Minimap = {}

local mmBtn

local function UpdatePosition(angleDeg)
    if not mmBtn or not _G.Minimap then return end
    local rad = math.rad(angleDeg or 318)
    local mmWidth = (_G.Minimap.GetWidth and _G.Minimap:GetWidth()) or 198
    if mmWidth < 140 then mmWidth = 198 end
    local radius = (mmWidth / 2) + 5
    local x = math.cos(rad) * radius
    local y = math.sin(rad) * radius
    mmBtn:ClearAllPoints()
    mmBtn:SetPoint("CENTER", _G.Minimap, "CENTER", x, y)
end

function DS.Minimap.Init()
    if mmBtn or not _G.Minimap then return end

    mmBtn = _G.CreateFrame("Button", "DreadSyndicateMinimapButton", _G.Minimap)
    mmBtn:SetSize(32, 32)
    mmBtn:SetFrameStrata("MEDIUM")
    mmBtn:SetFrameLevel(8)
    mmBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    mmBtn:RegisterForDrag("LeftButton")

    local icon = mmBtn:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexture(DS.MEDIA.MINIMAP)
    mmBtn.icon = icon

    mmBtn:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            if DS.db and DS.db.config then
                DS.db.config.showHud = not DS.db.config.showHud
                DS.FireCallback("HUD_TOGGLE", DS.db.config.showHud)
            end
        else
            DS.FireCallback("TOGGLE_MAIN_FRAME")
        end
    end)

    mmBtn:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            if not _G.GetCursorPosition or not _G.Minimap.GetCenter then return end
            local mx, my = _G.Minimap:GetCenter()
            local cx, cy = _G.GetCursorPosition()
            local scale = _G.Minimap:GetEffectiveScale() or 1
            cx, cy = cx / scale, cy / scale
            local angle = math.deg(math.atan2(cy - my, cx - mx))
            if DS.db and DS.db.config then DS.db.config.minimapAngle = angle end
            UpdatePosition(angle)
        end)
    end)

    mmBtn:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    mmBtn:SetScript("OnEnter", function(self)
        if _G.GameTooltip then
            _G.GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            _G.GameTooltip:SetText("|cFF9E121BDread|r |cFFD8D2C5Syndicate|r  v" .. DS.VERSION)
            _G.GameTooltip:AddLine(DS.T("Clic izq.: Abrir/Cerrar panel", "Left-click: Toggle window"), 0.85, 0.82, 0.77)
            _G.GameTooltip:AddLine(DS.T("Clic der.: Mostrar/Ocultar barra HUD", "Right-click: Toggle floating HUD"), 0.77, 0.61, 0.24)
            _G.GameTooltip:AddLine(DS.T("Arrastrar: Mover alrededor del minimapa", "Drag: Move around minimap"), 0.54, 0.52, 0.50)
            _G.GameTooltip:Show()
        end
    end)
    mmBtn:SetScript("OnLeave", function()
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)

    UpdatePosition(DS.db and DS.db.config and DS.db.config.minimapAngle or 225)

    -- Register in Retail/16001 AddonCompartmentFrame if present
    if _G.AddonCompartmentFrame and _G.AddonCompartmentFrame.RegisterAddon then
        pcall(function()
            _G.AddonCompartmentFrame:RegisterAddon({
                text = "Dread Syndicate",
                icon = DS.MEDIA.MINIMAP,
                notCheckable = true,
                func = function() DS.FireCallback("TOGGLE_MAIN_FRAME") end,
            })
        end)
    end
end

DS.RegisterCallback("CORE_LOGIN", function() DS.Minimap.Init() end)
