-- DreadSyndicate: Dark-Fantasy Flat UI Factory (BackdropTemplate safe for WoW Forever 16001)

local _, DS = ...
DS.UI = DS.UI or {}

local BACKDROP_SPEC = {
    bgFile = DS.MEDIA.FLAT,
    edgeFile = DS.MEDIA.FLAT,
    edgeSize = 1,
    insets = { left = 1, right = 1, top = 1, bottom = 1 },
}

function DS.UI.ApplyBackdrop(frame, bgColor, borderColor, edgeSize)
    if not frame then return end
    if frame.SetBackdrop then
        local spec = {
            bgFile = DS.MEDIA.FLAT,
            edgeFile = DS.MEDIA.FLAT,
            edgeSize = edgeSize or 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        }
        frame:SetBackdrop(spec)
        local bg = bgColor or DS.COLORS.OBSIDIAN
        local bd = borderColor or DS.COLORS.BORDER
        frame:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 0.96)
        frame:SetBackdropBorderColor(bd[1], bd[2], bd[3], bd[4] or 0.95)
    end
end

function DS.UI.CreatePanel(name, parent, w, h, bgColor, borderColor, edgeSize)
    local f = _G.CreateFrame("Frame", name, parent or _G.UIParent, "BackdropTemplate")
    if w and h then f:SetSize(w, h) end
    DS.UI.ApplyBackdrop(f, bgColor or DS.COLORS.OBSIDIAN, borderColor or DS.COLORS.BORDER, edgeSize or 1)
    return f
end

function DS.UI.CreateCard(parent, w, h, borderColor)
    return DS.UI.CreatePanel(nil, parent, w, h, DS.COLORS.OBSIDIAN_CARD, borderColor or DS.COLORS.BORDER, 1)
end

function DS.UI.CreateLabel(parent, text, size, color, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    if fs.SetFont and _G.STANDARD_TEXT_FONT then
        pcall(fs.SetFont, fs, _G.STANDARD_TEXT_FONT, size or 12, "")
    end
    local c = color or DS.COLORS.BONE
    fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    if justify and fs.SetJustifyH then fs:SetJustifyH(justify) end
    fs:SetText(DS.SafeStr(text, ""))
    return fs
end

function DS.UI.CreateEmblem(parent, size, grayscale)
    local tex = parent:CreateTexture(nil, "ARTWORK")
    tex:SetSize(size or 32, size or 32)
    tex:SetTexture(grayscale and DS.MEDIA.EMBLEM_GRAY or DS.MEDIA.EMBLEM)
    return tex
end

function DS.UI.CreateButton(parent, text, w, h, style, onClick)
    local btn = _G.CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(w or 110, h or 26)

    local bg = DS.COLORS.OBSIDIAN_LITE
    local bd = DS.COLORS.BORDER
    local tc = DS.COLORS.BONE
    if style == "crimson" then
        bg = DS.COLORS.CRIMSON
        bd = DS.COLORS.CRIMSON_BORDER
        tc = DS.COLORS.BONE
    elseif style == "gold" then
        bg = { 0.22, 0.17, 0.06, 0.96 }
        bd = DS.COLORS.GOLD
        tc = DS.COLORS.GOLD_BRIGHT
    elseif style == "discord" then
        bg = DS.COLORS.DISCORD_BG
        bd = DS.COLORS.DISCORD
        tc = DS.COLORS.BONE
    elseif style == "ghost" then
        bg = { 0.06, 0.06, 0.08, 0.80 }
        bd = DS.COLORS.BORDER
        tc = DS.COLORS.STEEL_DIM
    end

    btn._baseBg = bg
    btn._baseBd = bd
    DS.UI.ApplyBackdrop(btn, bg, bd, 1)

    btn.label = DS.UI.CreateLabel(btn, text or "", 11, tc, "CENTER")
    btn.label:SetPoint("CENTER", 0, 0)

    btn:SetScript("OnEnter", function(self)
        if self:IsEnabled() then
            DS.UI.ApplyBackdrop(self, {
                math.min(1, self._baseBg[1] + 0.08),
                math.min(1, self._baseBg[2] + 0.06),
                math.min(1, self._baseBg[3] + 0.06),
                1,
            }, DS.COLORS.GOLD, 1)
        end
    end)
    btn:SetScript("OnLeave", function(self)
        DS.UI.ApplyBackdrop(self, self._baseBg, self._baseBd, 1)
    end)

    if onClick then
        btn:SetScript("OnClick", onClick)
    end

    function btn:SetLabel(t)
        self.label:SetText(DS.SafeStr(t, ""))
    end
    return btn
end

function DS.UI.CreateInput(parent, w, h, placeholder)
    local eb = _G.CreateFrame("EditBox", nil, parent, "BackdropTemplate")
    local height = h or 24
    local isMulti = (height >= 42)
    eb:SetSize(w or 160, height)
    eb:SetAutoFocus(false)
    if isMulti and eb.SetMultiLine then
        pcall(eb.SetMultiLine, eb, true)
    end
    if isMulti then
        eb:SetTextInsets(8, 8, 6, 6)
    else
        eb:SetTextInsets(6, 6, 2, 2)
    end
    if eb.SetFont and _G.STANDARD_TEXT_FONT then
        pcall(eb.SetFont, eb, _G.STANDARD_TEXT_FONT, 11, "")
    end
    eb:SetTextColor(DS.COLORS.BONE[1], DS.COLORS.BONE[2], DS.COLORS.BONE[3], 1)
    DS.UI.ApplyBackdrop(eb, { 0.03, 0.03, 0.04, 0.98 }, DS.COLORS.BORDER, 1)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        if self._onSubmit then self._onSubmit(self:GetText() or "") end
    end)

    if placeholder then
        eb.placeholder = DS.UI.CreateLabel(eb, placeholder, 10, DS.COLORS.STEEL_DIM, "LEFT")
        if isMulti then
            eb.placeholder:SetPoint("TOPLEFT", 8, -7)
            eb.placeholder:SetWidth((w or 160) - 16)
        else
            eb.placeholder:SetPoint("LEFT", 7, 0)
        end
    end
    eb:SetScript("OnTextChanged", function(self, isUserInput)
        local txt = self:GetText() or ""
        if self.placeholder then
            if txt == "" then self.placeholder:Show() else self.placeholder:Hide() end
        end
        if isUserInput and self._onChange then
            self._onChange(txt)
        end
    end)
    return eb
end

function DS.UI.CreateProgressBar(parent, w, h, fillColor)
    local bar = DS.UI.CreatePanel(nil, parent, w or 220, h or 14, { 0.03, 0.03, 0.04, 1 }, DS.COLORS.BORDER, 1)
    bar.fill = bar:CreateTexture(nil, "ARTWORK")
    bar.fill:SetPoint("TOPLEFT", 1, -1)
    bar.fill:SetPoint("BOTTOMLEFT", 1, 1)
    bar.fill:SetTexture(DS.MEDIA.FLAT)
    local fc = fillColor or DS.COLORS.CRIMSON
    bar.fill:SetVertexColor(fc[1], fc[2], fc[3], 0.95)
    bar.fill:SetWidth(1)

    bar.text = DS.UI.CreateLabel(bar, "0 / 0", 10, DS.COLORS.BONE, "CENTER")
    bar.text:SetPoint("CENTER", 0, 0)

    function bar:SetProgress(cur, goal, customText)
        cur = tonumber(cur) or 0
        goal = math.max(1, tonumber(goal) or 1)
        local ratio = math.max(0, math.min(1, cur / goal))
        local innerW = math.max(1, (self:GetWidth() or w or 220) - 2)
        self.fill:SetWidth(math.max(1, innerW * ratio))
        self.text:SetText(customText or string.format("%s / %s", tostring(cur), tostring(goal)))
    end
    return bar
end

function DS.UI.CreateCheckButton(parent, labelText, onToggle)
    local btn = _G.CreateFrame("Button", nil, parent)
    btn:SetSize(260, 22)
    btn.checked = false

    btn.box = DS.UI.CreatePanel(nil, btn, 16, 16, { 0.04, 0.04, 0.05, 1 }, DS.COLORS.CRIMSON, 1)
    btn.box:SetPoint("LEFT", 0, 0)
    btn.mark = DS.UI.CreateLabel(btn.box, "", 12, DS.COLORS.GOLD_BRIGHT, "CENTER")
    btn.mark:SetPoint("CENTER", 0, 0)

    btn.text = DS.UI.CreateLabel(btn, labelText or "", 11, DS.COLORS.BONE, "LEFT")
    btn.text:SetPoint("LEFT", btn.box, "RIGHT", 8, 0)

    function btn:SetChecked(val)
        self.checked = val and true or false
        self.mark:SetText(self.checked and "X" or "")
        if self.checked then
            DS.UI.ApplyBackdrop(self.box, DS.COLORS.CRIMSON, DS.COLORS.GOLD, 1)
        else
            DS.UI.ApplyBackdrop(self.box, { 0.04, 0.04, 0.05, 1 }, DS.COLORS.CRIMSON, 1)
        end
    end

    btn:SetScript("OnClick", function(self)
        self:SetChecked(not self.checked)
        if onToggle then onToggle(self.checked) end
    end)
    return btn
end

function DS.UI.ClearChildren(container)
    if not container or not container._items then return end
    for i = 1, #container._items do
        local item = container._items[i]
        if item then
            item._onChange = nil
            item._onSubmit = nil
            if item.ClearFocus then pcall(item.ClearFocus, item) end
            if item.ClearAllPoints then item:ClearAllPoints() end
            if item.Hide then item:Hide() end
        end
    end
    container._items = {}
end

function DS.UI.TrackChild(container, widget)
    container._items = container._items or {}
    container._items[#container._items + 1] = widget
    return widget
end

function DS.UI.Paginate(list, page, pageSize)
    local total = #list
    local totalPages = math.max(1, math.ceil(total / pageSize))
    page = math.max(1, math.min(totalPages, page or 1))
    local startIdx = (page - 1) * pageSize + 1
    local endIdx = math.min(total, startIdx + pageSize - 1)
    local slice = {}
    for i = startIdx, endIdx do
        slice[#slice + 1] = list[i]
    end
    return slice, page, totalPages
end
