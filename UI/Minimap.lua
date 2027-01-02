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

function DS.Minimap.RefreshBadge()
    if not mmBtn or not mmBtn.badge or not DS.db then return end
    if DS.IsCommand() and DS.Command and DS.Command.GetInboxSummary then
        local sum = DS.Command.GetInboxSummary()
        if sum.totalPending > 0 then
            mmBtn.badgeLbl:SetText(tostring(math.min(99, sum.totalPending)))
            local bg = sum.totalUnread > 0 and DS.COLORS.CRIMSON_BRIGHT or DS.COLORS.OBSIDIAN_CARD
            DS.UI.ApplyBackdrop(mmBtn.badge, bg, DS.COLORS.GOLD_BRIGHT, 1)
            mmBtn.badge:Show()
            return
        elseif sum.hasNewWoWMail then
            mmBtn.badgeLbl:SetText("!")
            DS.UI.ApplyBackdrop(mmBtn.badge, DS.COLORS.OBSIDIAN_CARD, DS.COLORS.GOLD_BRIGHT, 1)
            mmBtn.badge:Show()
            return
        end
    elseif not DS.IsMember() and DS.Command and DS.Command.GetOutbox then
        local n = #DS.Command.GetOutbox()
        if n > 0 then
            mmBtn.badgeLbl:SetText(tostring(math.min(99, n)))
            DS.UI.ApplyBackdrop(mmBtn.badge, DS.COLORS.OBSIDIAN_CARD, DS.COLORS.GOLD_BRIGHT, 1)
            mmBtn.badge:Show()
            return
        end
    end
    mmBtn.badge:Hide()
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

    -- Notification counter badge (top-right corner)
    local badge = DS.UI.CreatePanel(nil, mmBtn, 16, 15, DS.COLORS.CRIMSON_BRIGHT, DS.COLORS.GOLD_BRIGHT, 1)
    badge:SetPoint("TOPRIGHT", 3, 3)
    badge:SetFrameLevel((mmBtn:GetFrameLevel() or 8) + 4)
    local bLbl = DS.UI.CreateLabel(badge, "0", 9, DS.COLORS.BONE, "CENTER")
    bLbl:SetPoint("CENTER", 0, 0)
    badge:Hide()
    mmBtn.badge = badge
    mmBtn.badgeLbl = bLbl

    mmBtn:SetScript("OnClick", function(_, button)
        if not DS.IsMember() then
            if button == "RightButton" then
                DS.FireCallback("OPEN_PUBLIC_TAB", "APPLY")
            else
                DS.FireCallback("TOGGLE_MAIN_FRAME")
            end
            return
        end

        if button == "RightButton" then
            if DS.db and DS.db.config then
                DS.db.config.showHud = not DS.db.config.showHud
                DS.FireCallback("HUD_TOGGLE", DS.db.config.showHud)
            end
        else
            -- If Command officer has brand-new unread inbox notifications and window is closed, jump straight to Inbox
            local mf = _G.DreadSyndicateMainFrame
            local isShown = mf and mf.IsShown and mf:IsShown()
            if not isShown and DS.IsCommand() and DS.Command and DS.Command.GetInboxSummary then
                local sum = DS.Command.GetInboxSummary()
                if sum.totalUnread > 0 then
                    local sub = (sum.unreadApps == 0 and sum.unreadGM > 0) and "GM_VAULT" or "INBOX"
                    DS.FireCallback("OPEN_COMMAND_INBOX", sub)
                    return
                end
            end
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
            if DS.IsMember() then
                if DS.IsCommand() and DS.Command and DS.Command.GetInboxSummary then
                    local sum = DS.Command.GetInboxSummary()
                    if sum.totalPending > 0 then
                        _G.GameTooltip:AddLine(string.format(
                            DS.T("Bandeja de Líder: %d postulación(es) · %d contrato(s)%s", "Leader Inbox: %d app(s) · %d contract(s)%s"),
                            sum.pendingApplies, sum.pendingHires,
                            sum.unreadGM > 0 and (" · " .. sum.unreadGM .. " GM") or ""
                        ), 0.94, 0.78, 0.35)
                    end
                    if sum.hasNewWoWMail then
                        _G.GameTooltip:AddLine(DS.T("Tienes correo nuevo en el buzón de WoW", "Unread mail waiting at WoW mailbox"), 0.94, 0.78, 0.35)
                    end
                end
                _G.GameTooltip:AddLine(DS.T("Clic izq.: Abrir/Cerrar panel", "Left-click: Toggle window"), 0.85, 0.82, 0.77)
                _G.GameTooltip:AddLine(DS.T("Clic der.: Mostrar/Ocultar barra HUD", "Right-click: Toggle floating HUD"), 0.77, 0.61, 0.24)
            else
                local nOut = (DS.Command and DS.Command.GetOutbox and #DS.Command.GetOutbox()) or 0
                if nOut > 0 then
                    _G.GameTooltip:AddLine(DS.T("Cola offline pendiente: " .. nOut .. " solicitud(es)", "Offline queue pending: " .. nOut .. " item(s)"), 0.94, 0.78, 0.35)
                end
                _G.GameTooltip:AddLine(DS.T("Clic izq.: Contratar / Portal Público", "Left-click: Hire / Public Portal"), 0.85, 0.82, 0.77)
                _G.GameTooltip:AddLine(DS.T("Clic der.: Postular al Sindicato", "Right-click: Apply to the Syndicate"), 0.94, 0.78, 0.35)
            end
            _G.GameTooltip:AddLine(DS.T("Arrastrar: Mover alrededor del minimapa", "Drag: Move around minimap"), 0.54, 0.52, 0.50)
            _G.GameTooltip:Show()
        end
    end)
    mmBtn:SetScript("OnLeave", function()
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)

    UpdatePosition(DS.db and DS.db.config and DS.db.config.minimapAngle or 225)
    DS.Minimap.RefreshBadge()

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

local mmMailEvt = _G.CreateFrame("Frame")
mmMailEvt:RegisterEvent("UPDATE_PENDING_MAIL")
mmMailEvt:RegisterEvent("MAIL_INBOX_UPDATE")
mmMailEvt:RegisterEvent("MAIL_CLOSED")
mmMailEvt:SetScript("OnEvent", function() DS.Minimap.RefreshBadge() end)

DS.RegisterCallback("CORE_LOGIN", function() DS.Minimap.Init() end)
DS.RegisterCallback("COMMAND_UPDATED", function() DS.Minimap.RefreshBadge() end)
DS.RegisterCallback("OUTBOX_UPDATED", function() DS.Minimap.RefreshBadge() end)
DS.RegisterCallback("PLAYER_INFO_UPDATED", function() DS.Minimap.RefreshBadge() end)
DS.RegisterCallback("ROSTER_UPDATED", function() DS.Minimap.RefreshBadge() end)
DS.RegisterCallback("ENTERING_WORLD", function() DS.Minimap.RefreshBadge() end)
