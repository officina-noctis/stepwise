-- Stepwise: guide window, minimap button, popups and export window (Overview.lua: the Overview
-- window, with the options in its Settings tab).
-- Two styles, picked in the options or with /sw style:
--   classic  Blizzard frames, gold border, the game's quest icons, progress bar
--   modern   flat panel, 1 px border, a colour stripe per step kind, the current step as a card,
--            the step kind's icon on the right of the text
-- Both use only textures and fonts of the client. Nothing runs every frame (an OnUpdate only
-- while the minimap button is dragged); the window is drawn again only when something changes.
-- The guide window has a fixed size (small / medium / large): it never grows with its content;
-- the steps that don't fit aren't shown (mouse wheel to scroll). Compact shows the current step
-- only, and takes the height that step needs.

local _, ns = ...
local FG = ns.FG
local Data = ns.Data
local format = string.format
local tinsert = table.insert

local PAD = 8
local WHITE = "Interface\\Buttons\\WHITE8X8"
local ROUND = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"   -- a white disc
local ITEM_ROOM = 20             -- the text's room given up to a quest item on the right
local MAX_LINES = 3          -- a step shows at most 3 lines; the tooltip has the whole text

FG.SIZES = { small = { 300, 250 }, medium = { 340, 330 }, large = { 400, 450 } }
FG.SIZE_ORDER = { "small", "medium", "large" }
FG.COMPACT_HEIGHT = 120      -- compact window: header and the current step (at least; more for a long step)

-- ---------------------------------------------------------------------------
-- Step kinds
-- ---------------------------------------------------------------------------

local KIND = {
    A = { name = "Accept", hex = "ffd100", icon = "Interface\\GossipFrame\\AvailableQuestIcon" },
    T = { name = "Turn in", hex = "40ff40", icon = "Interface\\GossipFrame\\ActiveQuestIcon" },
    C = { name = "Do", hex = "66ccff", icon = "Interface\\Icons\\INV_Sword_04", crop = true },
    G = { name = "Go", hex = "bbbbbb", icon = "Interface\\Icons\\Ability_Rogue_Sprint", crop = true },
    H = { name = "Hearth", hex = "ff9933", icon = "Interface\\Icons\\INV_Misc_Rune_01", crop = true },
    TR = { name = "Train", hex = "cc88ff", icon = "Interface\\Icons\\INV_Misc_Book_09", crop = true },
    S = { name = "Skip", hex = "ff5555", icon = "Interface\\Buttons\\UI-GroupLoot-Pass-Up" },
    N = { name = "Note", hex = "888888", icon = "Interface\\Icons\\INV_Misc_Note_01", crop = true },
}
local FLIGHT_ICON = "Interface\\TaxiFrame\\UI-Taxi-Icon-Yellow"
local STATE_NAME = { [0] = "not taken", [1] = "in quest log", [2] = "ready to turn in", [3] = "turned in" }

local function hexColor(hex)
    return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
end

local function isFlight(step)
    if step.k == "C" and FG.IsFlightStep and FG.IsFlightStep(step) then return true end
    return step.k == "G" and (step.en or ""):lower():find("^fly") ~= nil
end

-- ---------------------------------------------------------------------------
-- Styles
-- ---------------------------------------------------------------------------

FG.THEMES = {
    classic = {
        backdrop = {
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        },
        bg = { 0.10, 0.07, 0.03, 0.92 }, border = { 1, 0.82, 0, 1 },
        header = { 0.23, 0.16, 0.07, 0.95 }, headerLine = { 0.55, 0.43, 0.23, 1 },
        font = "Fonts\\FRIZQT__.TTF", titleSize = 13, textSize = 11, smallSize = 10, tagSize = 10,
        title = { 1, 0.82, 0 }, text = { 1, 1, 1 }, muted = { 0.66, 0.56, 0.38 }, glyph = { 1, 0.82, 0 },
        current = { 0.29, 0.23, 0.06, 0.85 }, currentEdge = { 0.72, 0.53, 0.04, 1 },
        bar = "Interface\\TargetingFrame\\UI-StatusBar", barColor = { 0.72, 0.53, 0.04 },
        barBg = { 0, 0, 0, 0.8 }, barEdge = { 0.35, 0.29, 0.16, 1 }, barH = 6,
        titleY = -10, subY = -31, barY = -46, top = -58,
        icons = true, blizzardBoxes = true,
        btnBg = { 0.24, 0.17, 0.07, 1 }, btnHover = { 0.35, 0.25, 0.10, 1 }, btnSel = { 0.55, 0.40, 0.08, 1 },
        btnEdge = { 0.55, 0.43, 0.23, 1 }, btnText = { 1, 0.82, 0 }, btnSelText = { 1, 1, 1 },
        noteDot = { 1, 0.82, 0 }, banner = { 1, 0.2, 0.1, 0.18 }, back = { 0.25, 0.55, 1, 0.18 },
        ready = { 0.25, 0.85, 0.3, 0.16 },
    },
    modern = {
        backdrop = {
            bgFile = WHITE, edgeFile = WHITE, edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        },
        bg = { 0.05, 0.06, 0.08, 0.92 }, border = { 0.16, 0.18, 0.23, 1 },
        font = "Fonts\\ARIALN.TTF", titleSize = 14, textSize = 12, smallSize = 11, tagSize = 10,
        title = { 0.93, 0.93, 0.93 }, text = { 0.90, 0.90, 0.90 }, muted = { 0.47, 0.50, 0.55 }, glyph = { 0.55, 0.58, 0.64 },
        current = { 0.09, 0.11, 0.16, 1 }, currentEdge = { 0.18, 0.29, 0.45, 1 },
        bar = WHITE, barColor = { 0.31, 0.63, 1 }, barBg = { 0.11, 0.13, 0.16, 1 }, barH = 2,
        titleY = -9, subY = -29, barY = -44, top = -52,
        icons = false, blizzardBoxes = false,
        boxBorder = { 0.32, 0.36, 0.44, 1 }, boxBg = { 0.08, 0.09, 0.12, 1 }, boxMark = { 0.30, 0.85, 0.40 },
        btnBg = { 0.12, 0.14, 0.18, 1 }, btnHover = { 0.17, 0.20, 0.26, 1 }, btnSel = { 0.18, 0.32, 0.55, 1 },
        btnEdge = { 0.20, 0.23, 0.29, 1 }, btnText = { 0.85, 0.87, 0.90 }, btnSelText = { 1, 1, 1 },
        noteDot = { 0.31, 0.63, 1 }, banner = { 1, 0.25, 0.2, 0.16 }, back = { 0.31, 0.63, 1, 0.16 },
        ready = { 0.25, 0.85, 0.3, 0.14 },
    },
}
FG.STYLE_ORDER = { "classic", "modern" }

local function T()
    local s = FG.DB and FG.DB.ui and FG.DB.ui.style
    return FG.THEMES[s] or FG.THEMES.classic
end

-- Every text of the addon goes through here: the text size option scales them all.
local FONT_SCALES = { 0.9, 1, 1.15, 1.3 }
local function setFont(fs, size)
    local scale = FG.DB and FG.DB.ui and FG.DB.ui.fontScale or 1
    pcall(fs.SetFont, fs, T().font, math.floor(size * scale + 0.5), "")
end

-- The options window keeps its own size: its layout is fixed.
local function setFontFixed(fs, size)
    pcall(fs.SetFont, fs, T().font, size, "")
end

local function color(obj, method, c)
    obj[method](obj, c[1], c[2], c[3], c[4] or 1)
end

local function skinPanel(p)
    local t = T()
    p:SetBackdrop(t.backdrop)
    color(p, "SetBackdropColor", t.bg)
    color(p, "SetBackdropBorderColor", t.border)
end

local function tooltip(owner, anchor, lines)
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_LEFT")
    for i, l in ipairs(lines) do
        if i == 1 then GameTooltip:AddLine(l) else GameTooltip:AddLine(l, 1, 1, 1, true) end
    end
    GameTooltip:Show()
end

-- ---------------------------------------------------------------------------
-- Widgets
-- ---------------------------------------------------------------------------

-- A one-character button in the header ("<", ">", "x"...).
local function glyphButton(parent, glyph, onClick, tip)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(16, 16)
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.label:SetPoint("CENTER", 0, 0)
    b.label:SetText(glyph)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints()
    b.hl:SetColorTexture(1, 1, 1, 0.15)
    b:SetScript("OnClick", onClick)
    if tip then
        b:SetScript("OnEnter", function(s) tooltip(s, "ANCHOR_LEFT", tip) end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    b.Skin = function(s)
        setFontFixed(s.label, 13)
        color(s.label, "SetTextColor", T().glyph)
    end
    b:Skin()
    return b
end

-- A small icon button in the header (Overview, dungeon prep). Active (its mode is open): the
-- icon in full colour in the modern style too, where the others are grey.
local function iconButton(parent, texture, onClick, tip)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(16, 16)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexture(texture)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints()
    b.hl:SetColorTexture(1, 1, 1, 0.2)
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(s) tooltip(s, "ANCHOR_LEFT", tip) end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b.Skin = function(s)
        local t = T()
        if t.icons or s.active then s.icon:SetDesaturated(false) s.icon:SetAlpha(1) else s.icon:SetDesaturated(true) s.icon:SetAlpha(0.7) end
    end
    b.SetActive = function(s, on)
        on = on and true or false
        if s.active ~= on then s.active = on s:Skin() end
    end
    b:Skin()
    return b
end

-- A text button with a 1 px edge; selected = the current choice of a group.
local function textButton(parent, label, width, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, 20)
    b.edge = b:CreateTexture(nil, "BACKGROUND", nil, -1)
    b.edge:SetAllPoints()
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetPoint("TOPLEFT", 1, -1)
    b.bg:SetPoint("BOTTOMRIGHT", -1, 1)
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.label:SetPoint("CENTER", 0, 0)
    b.label:SetText(label)
    b:SetScript("OnEnter", function(s) s.hover = true s:Skin() end)
    b:SetScript("OnLeave", function(s) s.hover = false s:Skin() end)
    b:SetScript("OnClick", onClick)
    b.Skin = function(s)
        local t = T()
        color(s.edge, "SetColorTexture", s.selected and t.btnSelText or t.btnEdge)
        color(s.bg, "SetColorTexture", s.selected and t.btnSel or (s.hover and t.btnHover or t.btnBg))
        setFontFixed(s.label, t.smallSize)
        color(s.label, "SetTextColor", s.selected and t.btnSelText or t.btnText)
    end
    b:Skin()
    return b
end

-- A check box: the Blizzard one in the classic style, a flat square in the modern one.
local function checkBox(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(16, 16)
    b.border = b:CreateTexture(nil, "BACKGROUND", nil, -1)
    b.border:SetAllPoints()
    b.inner = b:CreateTexture(nil, "BACKGROUND")
    b.mark = b:CreateTexture(nil, "ARTWORK")
    b.mark:SetPoint("CENTER", 0, 0)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints()
    b.checked = false
    b.mark:Hide()
    b.SetChecked = function(s, v)
        s.checked = v and true or false
        if s.checked then s.mark:Show() else s.mark:Hide() end
    end
    b.GetChecked = function(s) return s.checked end
    b.Skin = function(s, size)
        local t = T()
        s:SetSize(size, size)
        s.inner:ClearAllPoints()
        if t.blizzardBoxes then
            s.border:Hide()
            s.inner:SetAllPoints()
            s.inner:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
            s.inner:SetVertexColor(1, 1, 1, 1)
            s.mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
            s.mark:SetVertexColor(1, 1, 1, 1)
            s.mark:SetSize(size, size)
            s.hl:SetTexture("Interface\\Buttons\\UI-CheckBox-Highlight")
            s.hl:SetBlendMode("ADD")
        else
            s.border:Show()
            color(s.border, "SetColorTexture", t.boxBorder)
            s.inner:SetPoint("TOPLEFT", 1, -1)
            s.inner:SetPoint("BOTTOMRIGHT", -1, 1)
            color(s.inner, "SetColorTexture", t.boxBg)
            s.mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
            color(s.mark, "SetVertexColor", t.boxMark)
            s.mark:SetSize(size + 4, size + 4)
            s.hl:SetColorTexture(1, 1, 1, 0.12)
            s.hl:SetBlendMode("BLEND")
        end
    end
    return b
end

-- ---------------------------------------------------------------------------
-- Step rows
-- ---------------------------------------------------------------------------

-- The step's tooltip: the whole text, its notes, the mobs a click targets and what the clicks do.
-- Holding Shift adds the details: step and quest IDs, quest states, /way lines, where the points
-- come from.
local function rowOnEnter(row)
    local step = row.step
    if not step then return end
    FG.hoverRow = row
    local kd = KIND[step.k]
    local details = IsShiftKeyDown and IsShiftKeyDown()
    GameTooltip:SetOwner(row, "ANCHOR_LEFT")
    local r, g, b = hexColor(kd and kd.hex or "888888")
    if details then
        GameTooltip:AddDoubleLine((kd and kd.name) or step.k, step.id, r, g, b, 0.53, 0.53, 0.53)
    else
        GameTooltip:AddLine((kd and kd.name) or step.k, r, g, b)
    end
    GameTooltip:AddLine(FG:StepText(step), 1, 1, 1, true)
    local notes = FG:StepNotes(step)
    if notes then
        for _, n in ipairs(notes) do
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(n, 1, 0.82, 0.5, true)
        end
    end
    local targets = type(row.tgtNames) == "table" and row.tgtNames or nil
    if targets then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Target: " .. table.concat(targets, ", "), 1, 0.82, 0, true)
    end
    local pts, src = FG:StepPoints(step)
    if details then
        GameTooltip:AddLine(" ")
        if step.c then
            for _, c in ipairs(step.c) do
                GameTooltip:AddLine(format("/way %s %s %s", c[3], c[1], c[2]), 0.4, 0.8, 1)
            end
        end
        if step.q then
            for _, key in ipairs(step.q) do
                local id = FG.idByKey[key]
                local st = FG:QuestState(key)
                if id then
                    GameTooltip:AddDoubleLine(FG.titleByKey[key], format("%d (%s) · %s", id, FG.srcByKey[key] or "?",
                        STATE_NAME[st] or "?"), 1, 0.82, 0, 0.7, 0.7, 0.7)
                else
                    GameTooltip:AddDoubleLine(FG.titleByKey[key], "ID not learned yet", 1, 0.82, 0, 1, 0.4, 0.4)
                end
            end
        end
        if pts and src ~= "text" then
            local from = src == "game" and "the game's quest map" or "QuestieDB"
            if #pts > 1 then
                GameTooltip:AddLine(format("%d spawn points from %s: the arrow goes to the nearest one not cleared yet",
                    #pts, from), 0.4, 0.8, 1, true)
            else
                GameTooltip:AddLine(format("%d point(s) from %s", #pts, from), 0.4, 0.8, 1)
            end
        end
    end
    GameTooltip:AddLine(" ")
    local left = targets and (pts and "Click: waypoint and target" or "Click: target") or (pts and "Click: waypoint")
    local right = step.k == "N" and "" or (FG:IsDone(step) and "Right-click: not done" or "Right-click: done")
    GameTooltip:AddLine(left and right ~= "" and (left .. " · " .. right) or left or right, 0.6, 0.6, 0.6)
    if not details then GameTooltip:AddLine("Shift: details", 0.45, 0.45, 0.45) end
    GameTooltip:Show()
end

local function rowOnLeave()
    FG.hoverRow = nil
    GameTooltip:Hide()
end

-- Shift pressed or released over a step: the tooltip shows or hides the details.
local modifierWatch = CreateFrame("Frame")
modifierWatch:SetScript("OnEvent", function()
    local row = FG.hoverRow
    if row and row:IsShown() and row.step and GameTooltip:IsShown() then rowOnEnter(row) end
end)
pcall(modifierWatch.RegisterEvent, modifierWatch, "MODIFIER_STATE_CHANGED")
FG.modifierWatch = modifierWatch

local function rowOnClick(row, button)
    local step = row.step
    if not step then return end
    if button == "RightButton" then
        if step.k ~= "N" then FG:ToggleStep(step) end
    else
        FG:SetWaypoint(step, 1, false)
    end
end
-- the secure button laid over a row with mobs to target (Target.lua) passes its clicks and hover here
FG.RowOnEnter, FG.RowOnLeave, FG.RowOnClick = rowOnEnter, rowOnLeave, rowOnClick

-- Place and skin a row for the current style and window width.
local function skinRow(row, width)
    local t = T()
    row:SetWidth(width)
    setFont(row.text, t.textSize)
    setFont(row.tag, t.tagSize)
    row.icon:ClearAllPoints()
    local right = 4
    if t.icons then
        -- the current step's gold edge (row.stripe, 3 px) is left of the icon, not under it
        row.icon:SetSize(14, 14)
        row.icon:SetPoint("TOPLEFT", 6, -2)
        row.textX = 24
        row.stripe:Hide()
    else
        row.icon:SetSize(13, 13)
        row.icon:SetPoint("TOPLEFT", 8, -3)
        row.textX = 27
        row.stripe:Show()
    end
    row.textW = width - row.textX - right
    row.text:SetWidth(row.textW)
    row.tag:SetWidth(row.textW)
end

-- Dragging the window: from its empty spots, and from the title and the rows, which pass the drag on.
function FG:WindowDragStart()
    local f = self.frame
    if not f or self.DB.ui.locked or (self.TargetsLocked and self:TargetsLocked()) then return end
    f:StartMoving()
    self.windowDragging = true
    if self.OnWindowDrag then self:OnWindowDrag(true) end
    -- the release can reach a button that's gone: the mouse button decides when the drag ends
    f:SetScript("OnUpdate", function()
        if not IsMouseButtonDown("LeftButton") then FG:WindowDragStop() end
    end)
end

function FG:WindowDragStop()
    local f = self.frame
    if not f or not self.windowDragging then return end
    self.windowDragging = nil
    f:SetScript("OnUpdate", nil)
    f:StopMovingOrSizing()
    local point, _, relPoint, x, y = f:GetPoint()
    self.CDB.pos = { point, relPoint, x, y }
    if self.OnWindowDrag then self:OnWindowDrag(false) end
end

function FG.PassDrag(b)
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function() FG:WindowDragStart() end)
    b:SetScript("OnDragStop", function() FG:WindowDragStop() end)
end

local function createRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    FG.PassDrag(row)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:Hide()
    -- classic: gold edge on the current step; modern: the step kind's colour, always
    row.stripe = row:CreateTexture(nil, "BORDER")
    row.stripe:SetPoint("TOPLEFT", 0, 0)
    row.stripe:SetPoint("BOTTOMLEFT", 0, 0)
    row.stripe:SetWidth(3)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(14, 14)

    -- modern style: "Turn in · current" above the current step
    row.tag = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.tag:SetJustifyH("LEFT")
    row.tag:SetWordWrap(false)
    row.tag:Hide()

    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetJustifyH("LEFT")
    row.text:SetJustifyV("TOP")
    row.text:SetWordWrap(true)
    if row.text.SetMaxLines then row.text:SetMaxLines(MAX_LINES) end

    -- the step has notes (read in its tooltip): a dot on the corner of the kind's icon, cut out of
    -- the icon by a ring of the window's colour; it takes no room in the row
    row.dotRing = row:CreateTexture(nil, "OVERLAY", nil, 6)
    row.dotRing:SetTexture(ROUND)
    row.dotRing:SetSize(8, 8)
    row.dotRing:SetPoint("CENTER", row.icon, "TOPRIGHT", -1, -1)
    row.dot = row:CreateTexture(nil, "OVERLAY", nil, 7)
    row.dot:SetTexture(ROUND)
    row.dot:SetSize(5, 5)
    row.dot:SetPoint("CENTER", row.dotRing, "CENTER", 0, 0)
    row.dotRing:Hide()
    row.dot:Hide()

    -- the quest item to use, on the right of the rows that have one: only its picture, count and
    -- cooldown. The click goes to a secure button laid over it (Target.lua), since a secure button
    -- can't be a child of the row
    row.item = CreateFrame("Frame", nil, row)
    row.item:SetSize(18, 18)
    row.item.icon = row.item:CreateTexture(nil, "ARTWORK")
    row.item.icon:SetAllPoints()
    row.item.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.item.count = row.item:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.item.count:SetPoint("BOTTOMRIGHT", 2, -2)
    row.item.cd = CreateFrame("Cooldown", nil, row.item, "CooldownFrameTemplate")
    row.item.cd:SetAllPoints()
    row.item:Hide()


    row:SetScript("OnEnter", rowOnEnter)
    row:SetScript("OnLeave", rowOnLeave)
    row:SetScript("OnClick", rowOnClick)
    return row
end

-- ---------------------------------------------------------------------------
-- Main window
-- ---------------------------------------------------------------------------

-- The window's size: a preset (small, medium, large), or the size you dragged it to with the
-- grip in its corner (DB.ui.w / DB.ui.h, cleared by picking a preset). Compact keeps its height.
FG.MIN_W, FG.MIN_H, FG.MAX_W, FG.MAX_H = 240, 150, 700, 900
function FG:WindowSize()
    local s = FG.SIZES[self.DB.ui.size] or FG.SIZES.medium
    local w, h = s[1], s[2]
    if self.DB.ui.w and self.DB.ui.h then w, h = self.DB.ui.w, self.DB.ui.h end
    return w, self.CDB.collapsed and FG.COMPACT_HEIGHT or h
end

local SB_GAP = 8       -- right of the steps and the Overview text: the scroll bar
local function contentWidth(w) return w - 2 * PAD - SB_GAP end

local function lineButton(f, r, g, b, onClick, tip)
    local l = CreateFrame("Button", nil, f)
    l:SetHeight(16)
    l.bg = l:CreateTexture(nil, "BACKGROUND")
    l.bg:SetAllPoints()
    l.text = l:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    l.text:SetPoint("LEFT", 4, 0)
    l.text:SetPoint("RIGHT", -4, 0)
    l.text:SetJustifyH("LEFT")
    l.text:SetWordWrap(false)
    l:SetScript("OnClick", onClick)
    l:SetScript("OnEnter", function(s) s:Paint(2) tooltip(s, "ANCHOR_LEFT", tip) end)
    l:SetScript("OnLeave", function(s) s:Paint(1) GameTooltip:Hide() end)
    -- the line's colour, brighter under the mouse
    l.Paint = function(s, k)
        local c = s.base or { 1, 1, 1, 0.15 }
        s.bg:SetColorTexture(c[1], c[2], c[3], math.min(1, (c[4] or 1) * (k or 1)))
    end
    l:Hide()
    return l
end

function FG:CreateUI()
    if self.frame then return end
    local f = CreateFrame("Frame", "StepwiseFrame", UIParent, "BackdropTemplate")
    self.frame = f
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    if f.SetClipsChildren then f:SetClipsChildren(true) end
    f:SetMovable(true)
    if f.SetResizable then f:SetResizable(true) end
    if f.SetResizeBounds then
        f:SetResizeBounds(FG.MIN_W, FG.COMPACT_HEIGHT, FG.MAX_W, FG.MAX_H)
    elseif f.SetMinResize then
        f:SetMinResize(FG.MIN_W, FG.COMPACT_HEIGHT)
        f:SetMaxResize(FG.MAX_W, FG.MAX_H)
    end
    f:EnableMouse(true)
    FG.PassDrag(f)
    local pos = self.CDB.pos
    if pos then
        f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        f:SetPoint("RIGHT", UIParent, "RIGHT", -60, 80)
    end

    -- resize grip in the bottom right corner: fine adjustment on top of the presets
    f.grip = CreateFrame("Button", nil, f)
    f.grip:SetSize(14, 14)
    f.grip:SetPoint("BOTTOMRIGHT", -2, 2)
    f.grip:SetFrameLevel((f:GetFrameLevel() or 1) + 10)
    -- drawn with plain squares (a triangle of dots), so it shows in every client and style
    f.grip.dots = {}
    -- { from the right edge, from the bottom }: the right angle in the bottom right corner
    for _, d in ipairs({ { 2, 2 }, { 6, 2 }, { 10, 2 }, { 2, 6 }, { 6, 6 }, { 2, 10 } }) do
        local dot = f.grip:CreateTexture(nil, "OVERLAY")
        dot:SetSize(2, 2)
        dot:SetPoint("BOTTOMRIGHT", f.grip, "BOTTOMRIGHT", -(d[1] - 2), d[2] - 2)
        f.grip.dots[#f.grip.dots + 1] = dot
    end
    f.grip.Paint = function(g, hot)
        local t = T()
        local c = hot and t.title or t.muted
        for _, dot in ipairs(g.dots) do color(dot, "SetColorTexture", { c[1], c[2], c[3], hot and 1 or 0.8 }) end
    end
    f.grip:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" or FG.DB.ui.locked or (FG.TargetsLocked and FG:TargetsLocked()) then return end
        FG.sizing = true
        f:StartSizing("BOTTOMRIGHT")
    end)
    f.grip:SetScript("OnMouseUp", function() FG:StopSizing() end)
    f.grip:SetScript("OnEnter", function(s)
        s:Paint(true)
        tooltip(s, "ANCHOR_RIGHT", { "Resize", "Drag to adjust the size. Picking Small, Medium or Large in the options goes back to that size." })
    end)
    f.grip:SetScript("OnLeave", function(s) s:Paint(false) GameTooltip:Hide() end)
    f:SetScript("OnSizeChanged", function(frame, w, h)
        if not FG.sizing then return end
        FG.DB.ui.w = math.floor(w + 0.5)
        if not FG.CDB.collapsed then FG.DB.ui.h = math.floor(h + 0.5) end
        FG.DB.ui.h = FG.DB.ui.h or select(2, FG:WindowSize())
        if not FG.sizeTimer then
            FG.sizeTimer = true
            C_Timer.After(0.05, function()
                FG.sizeTimer = nil
                FG:LayoutMain()
                FG:RenderUI()
            end)
        end
    end)

    -- scroll bar on the right: where you are in the chapter (or the Overview page); drag the
    -- thumb or click the track
    f.sb = CreateFrame("Frame", nil, f)
    f.sb:SetWidth(4)
    f.sb.track = f.sb:CreateTexture(nil, "BACKGROUND")
    f.sb.track:SetAllPoints()
    f.sb.thumb = CreateFrame("Button", nil, f.sb)
    f.sb.thumb:SetWidth(4)
    f.sb.thumb.tex = f.sb.thumb:CreateTexture(nil, "ARTWORK")
    f.sb.thumb.tex:SetAllPoints()
    f.sb:EnableMouse(true)
    f.sb:SetScript("OnMouseDown", function(bar)
        local _, cy = GetCursorPosition()
        cy = cy / (bar:GetEffectiveScale() or 1)
        local ty = f.sb.thumb:GetTop() or 0
        FG:ScrollPage(cy > ty and -1 or 1)
    end)
    f.sb.thumb:SetScript("OnMouseDown", function(th)
        local _, cy = GetCursorPosition()
        th.startY = cy / (th:GetEffectiveScale() or 1)
        th.startFrac = f.sb.frac or 0
        th:SetScript("OnUpdate", function(s)
            local _, y = GetCursorPosition()
            y = y / (s:GetEffectiveScale() or 1)
            local free = (f.sb:GetHeight() or 1) - (s:GetHeight() or 0)
            if free <= 0 then return end
            local frac = math.max(0, math.min(1, s.startFrac + (s.startY - y) / free))
            FG:ScrollTo(frac)
        end)
    end)
    f.sb.thumb:SetScript("OnMouseUp", function(th) th:SetScript("OnUpdate", nil) end)
    f.sb:Hide()

    f.header = f:CreateTexture(nil, "BORDER")
    f.header:SetPoint("TOPLEFT", 4, -4)
    f.header:SetPoint("TOPRIGHT", -4, -4)
    f.header:SetHeight(22)
    f.headerLine = f:CreateTexture(nil, "BORDER")
    f.headerLine:SetPoint("TOPLEFT", f.header, "BOTTOMLEFT", 0, 0)
    f.headerLine:SetPoint("TOPRIGHT", f.header, "BOTTOMRIGHT", 0, 0)
    f.headerLine:SetHeight(1)

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)
    -- the chapter's title opens the list of chapters (the dungeon preps, in a prep)
    f.titleBtn = CreateFrame("Button", nil, f)
    FG.PassDrag(f.titleBtn)
    f.titleBtn.hl = f.titleBtn:CreateTexture(nil, "HIGHLIGHT")
    f.titleBtn.hl:SetAllPoints()
    f.titleBtn.hl:SetColorTexture(1, 1, 1, 0.08)
    f.titleArrow = f.titleBtn:CreateTexture(nil, "OVERLAY")
    f.titleArrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
    f.titleArrow:SetSize(12, 12)
    f.titleBtn:SetScript("OnClick", function()
        if FG.CDB.prep then FG:TogglePrepMenu() else FG:ToggleChapterMenu() end
    end)
    f.titleBtn:SetScript("OnEnter", function(s)
        tooltip(s, "ANCHOR_BOTTOMLEFT", FG.CDB.prep and { "Dungeon preps", "Click for the list." }
            or { "Chapters", "Click for the list of your route's chapters, with their levels." })
    end)
    f.titleBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- help: how the guide works, in the Overview window
    f.helpBtn = glyphButton(f, "?", function() FG:ToggleHelp() end,
        { "Help", "How the guide works: clicks, targeting, quest items and the windows." })
    -- Overview: talents, training, gear, racials and the guide's tips, in a window of its own
    f.ovBtn = iconButton(f, "Interface\\Icons\\INV_Misc_Book_11", function() FG:ToggleOverview() end,
        { "Overview", "Talents, training, gear and tips for your character, in a window of their own." })
    -- dungeon prep guides: opens the list
    f.prepBtn = iconButton(f, "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01", function() FG:TogglePrepMenu() end,
        { "Dungeon prep", "Open a dungeon's prep guide as a detour: the route keeps its place and comes back when the prep is done or you leave it." })

    f.section = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.section:SetJustifyH("LEFT")
    f.section:SetWordWrap(false)
    f.progress = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.progress:SetJustifyH("RIGHT")

    f.barEdge = f:CreateTexture(nil, "BORDER")
    f.bar = CreateFrame("StatusBar", nil, f)
    f.bar:SetMinMaxValues(0, 1)
    f.bar.bg = f.bar:CreateTexture(nil, "BACKGROUND")
    f.bar.bg:SetAllPoints()

    -- quest log check: one clickable line, shown only when there's something to fix
    f.banner = lineButton(f, 1, 0.2, 0.1, function() FG:ToggleIssues() end, { "Quest log check: click for details" })
    -- while a dungeon prep guide is open: the way back to the route
    f.back = lineButton(f, 0.25, 0.55, 1, function() FG:EndPrep("left") end,
        { "Leave the dungeon prep and go back to the route", "Your checks in this prep stay: open it again to carry on." })
    -- XP recap: a line of three coloured figures for the chapter shown (turned in, ready to turn in,
    -- still to do); the mouse over it opens the recap panel with the details
    f.ready = lineButton(f, 0.2, 0.8, 0.3, function() FG:ToggleXPPanel(true) end)
    f.ready:SetScript("OnEnter", function(s)
        s:Paint(2)
        FG:ShowXPPanel(s)
    end)
    f.ready:SetScript("OnLeave", function(s)
        s:Paint(1)
        FG:XPPanelLeave()
    end)

    f.rows = {}
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        if FG.TargetsLocked and FG:TargetsLocked() then return end
        FG.scroll = (FG.scroll or 0) - delta
        FG.scrolledAt = GetTime()
        FG:RenderUI()
    end)

    self:LayoutMain()
    if not self.CDB.shown then f:Hide() end
end

-- Size, style and position of everything in the guide window (on creation, style or size change).
function FG:LayoutMain()
    local f = self.frame
    if not f then return end
    local t = T()
    local w, h = self:WindowSize()
    f:SetWidth(w)
    f:SetHeight(h)
    skinPanel(f)
    color(f.sb.track, "SetColorTexture", { t.muted[1], t.muted[2], t.muted[3], 0.15 })
    color(f.sb.thumb.tex, "SetColorTexture", { t.muted[1], t.muted[2], t.muted[3], 0.6 })
    f.grip:SetFrameLevel((f:GetFrameLevel() or 1) + 20)
    f.grip:Paint(false)
    if self.DB.ui.locked then f.grip:Hide() else f.grip:Show() end
    if t.header then
        color(f.header, "SetColorTexture", t.header)
        color(f.headerLine, "SetColorTexture", t.headerLine)
        f.header:Show()
        f.headerLine:Show()
    else
        f.header:Hide()
        f.headerLine:Hide()
    end

    -- header: the title on the left, opening the chapters; Overview, dungeon prep and help on the right
    f.helpBtn:ClearAllPoints()
    f.helpBtn:SetPoint("TOPRIGHT", -6, t.titleY + 3)
    f.prepBtn:ClearAllPoints()
    f.prepBtn:SetPoint("RIGHT", f.helpBtn, "LEFT", -4, 0)
    f.ovBtn:ClearAllPoints()
    f.ovBtn:SetPoint("RIGHT", f.prepBtn, "LEFT", -4, 0)
    for _, b in ipairs({ f.helpBtn, f.prepBtn, f.ovBtn }) do b:Skin() end

    f.title:ClearAllPoints()
    f.title:SetPoint("TOPLEFT", PAD + 2, t.titleY)
    f.title:SetPoint("RIGHT", f.ovBtn, "LEFT", -18, 0)   -- room for the arrow
    setFont(f.title, t.titleSize)
    color(f.title, "SetTextColor", t.title)
    color(f.titleArrow, "SetVertexColor", t.glyph)

    f.progress:ClearAllPoints()
    f.progress:SetPoint("TOPRIGHT", -PAD - 2, t.subY)
    setFont(f.progress, t.smallSize)
    color(f.progress, "SetTextColor", t.muted)
    f.section:ClearAllPoints()
    f.section:SetPoint("TOPLEFT", PAD + 2, t.subY)
    f.section:SetPoint("RIGHT", f.progress, "LEFT", -6, 0)
    setFont(f.section, t.smallSize)
    color(f.section, "SetTextColor", t.muted)

    f.bar:ClearAllPoints()
    f.bar:SetPoint("TOPLEFT", PAD + 2, t.barY)
    f.bar:SetPoint("TOPRIGHT", -PAD - 2, t.barY)
    f.bar:SetHeight(t.barH)
    f.bar:SetStatusBarTexture(t.bar)
    color(f.bar, "SetStatusBarColor", t.barColor)
    color(f.bar.bg, "SetColorTexture", t.barBg)
    f.barEdge:ClearAllPoints()
    if t.barEdge then
        f.barEdge:SetPoint("TOPLEFT", f.bar, "TOPLEFT", -1, 1)
        f.barEdge:SetPoint("BOTTOMRIGHT", f.bar, "BOTTOMRIGHT", 1, -1)
        color(f.barEdge, "SetColorTexture", t.barEdge)
        f.barEdge:Show()
    else
        f.barEdge:Hide()
    end

    for _, l in ipairs({ f.banner, f.back, f.ready }) do
        l:SetWidth(w - 2 * PAD)
        setFont(l.text, t.smallSize)
    end
    f.banner.base, f.back.base, f.ready.base = t.banner, t.back, t.ready
    f.banner:Paint(1)
    f.back:Paint(1)
    f.ready:Paint(1)

    for _, row in ipairs(f.rows) do skinRow(row, contentWidth(w)) end
end

-- The title's button covers the title's text and the arrow after it.
function FG:PlaceTitleButton()
    local f = self.frame
    local tw = math.min(f.title:GetStringWidth() or 0, f.title:GetWidth() or 0)
    f.titleArrow:ClearAllPoints()
    f.titleArrow:SetPoint("LEFT", f.title, "LEFT", tw + 3, 0)
    f.titleBtn:ClearAllPoints()
    f.titleBtn:SetPoint("TOPLEFT", f.title, "TOPLEFT", -3, 3)
    f.titleBtn:SetSize(tw + 20, (f.title:GetStringHeight() or 14) + 6)
end

function FG:ToggleUI()
    if not self.frame then return end
    if self.frame:IsShown() then
        self.frame:Hide()
        self.CDB.shown = false
        if self.chapterMenu then self.chapterMenu:Hide() end
    else
        self.frame:Show()
        self.CDB.shown = true
        self:RenderUI()
    end
    self:RefreshOptions()
end

function FG:SetCompact(v)
    self.CDB.collapsed = v and true or false
    self:LayoutMain()
    self:RenderUI()
    self:RefreshOptions()
end

function FG:SetWindowSize(name)
    if not FG.SIZES[name] then return false end
    self.DB.ui.size = name
    self.DB.ui.w, self.DB.ui.h = nil, nil      -- a preset replaces the size dragged by hand
    self:LayoutMain()
    self:RenderUI()
    self:RefreshOptions()
    return true
end

-- The XP recap's colours and icons: done (green check), ready to turn in (yellow ?), to do (grey !).
FG.XP_GROUPS = {
    { key = "done",  label = "Completed",        color = "40ff40", icon = "|TInterface\\RaidFrame\\ReadyCheck-Ready:0|t" },
    { key = "ready", label = "Ready to turn in", color = "ffd100", icon = "|TInterface\\GossipFrame\\ActiveQuestIcon:0|t" },
    { key = "todo",  label = "To do",            color = "b0b0b0", icon = "|TInterface\\GossipFrame\\AvailableQuestIcon:0|t" },
}

-- The line: "<check> 4,200   <?> 1,130   <!> 6,800", figures only; nil when all groups are empty.
function FG:XPSummary(r)
    r = r or self:XPRecap()
    local parts, any = {}, #r.other.list > 0
    for _, g in ipairs(FG.XP_GROUPS) do
        local grp = r[g.key]
        if #grp.list > 0 then any = true end
        parts[#parts + 1] = format("%s |cff%s%s%s|r", g.icon, g.color, FG.FormatNumber(grp.total), grp.unknown > 0 and "+" or "")
    end
    if not any then return nil end
    return table.concat(parts, "    ")
end

-- ---------------------------------------------------------------------------
-- XP recap panel: opens over the XP line, three groups that fold and unfold
-- ---------------------------------------------------------------------------

local XP_WIDTH, XP_ROW, XP_MAX_ROWS = 290, 14, 12

local function xpRow(p, i)
    local row = p.rows[i]
    if not row then
        row = CreateFrame("Button", nil, p)
        row:SetHeight(XP_ROW)
        row.left = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.left:SetPoint("LEFT", 0, 0)
        row.left:SetJustifyH("LEFT")
        row.left:SetWordWrap(false)
        row.right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.right:SetPoint("RIGHT", 0, 0)
        row.right:SetJustifyH("RIGHT")
        row.left:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
        row.hl = row:CreateTexture(nil, "HIGHLIGHT")
        row.hl:SetAllPoints()
        row.hl:SetColorTexture(1, 1, 1, 0.08)
        row:SetScript("OnLeave", function() FG:XPPanelLeave() end)
        p.rows[i] = row
    end
    row:SetScript("OnClick", nil)
    row.hl:Hide()
    return row
end

function FG:CreateXPPanel()
    if self.xpPanel then return self.xpPanel end
    local p = CreateFrame("Frame", "StepwiseXPPanel", UIParent, "BackdropTemplate")
    self.xpPanel = p
    p:SetWidth(XP_WIDTH)
    p:SetFrameStrata("DIALOG")
    p:SetClampedToScreen(true)
    p:EnableMouse(true)
    p.title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    p.title:SetPoint("TOPLEFT", PAD + 2, -PAD - 2)
    p.title:SetText("XP recap")
    p.section = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    p.section:SetPoint("TOPLEFT", p.title, "BOTTOMLEFT", 0, -2)
    p.section:SetPoint("RIGHT", -PAD - 20, 0)
    p.section:SetJustifyH("LEFT")
    p.section:SetWordWrap(false)
    p.close = glyphButton(p, "x", function() FG:HideXPPanel() end)
    p.close:SetPoint("TOPRIGHT", -6, -7)
    p.rows = {}
    p:SetScript("OnLeave", function() FG:XPPanelLeave() end)
    -- the quests outside the chapter fold again each time the panel closes
    p:SetScript("OnHide", function() FG.xpOtherOpen = nil end)
    p:Hide()
    tinsert(UISpecialFrames, "StepwiseXPPanel")
    return p
end

function FG:HideXPPanel()
    if self.xpPanel then self.xpPanel:Hide() end
    self.xpPinned = nil
end

-- Hover: shown while the mouse is over the line or the panel.
function FG:ShowXPPanel()
    local p = self:CreateXPPanel()
    self:RenderXPPanel()
    if not p:IsShown() then
        p:ClearAllPoints()
        local f = self.frame
        if f and (f:GetLeft() or 0) > XP_WIDTH + 10 then
            p:SetPoint("TOPRIGHT", f.ready, "TOPLEFT", -PAD - 4, 0)
        else
            p:SetPoint("TOPLEFT", f.ready, "TOPRIGHT", PAD + 4, 0)
        end
        p:Show()
    end
end

function FG:XPPanelLeave()
    if self.xpPinned then return end
    C_Timer.After(0.3, function()
        local p = self.xpPanel
        if not p or not p:IsShown() or self.xpPinned then return end
        local over = MouseIsOver and (MouseIsOver(p) or (self.frame and MouseIsOver(self.frame.ready)))
        if not over then p:Hide() end
    end)
end

-- A click on the line keeps the panel open (another click closes it).
function FG:ToggleXPPanel(pin)
    if self.xpPinned then
        self:HideXPPanel()
        return
    end
    self.xpPinned = pin and true or nil
    self:ShowXPPanel()
end

function FG:RenderXPPanel()
    local p = self:CreateXPPanel()
    local t = T()
    skinPanel(p)
    setFont(p.title, t.titleSize)
    color(p.title, "SetTextColor", t.title)
    setFont(p.section, t.smallSize)
    p.close:Skin()
    local r = self:XPRecap()
    p.section:SetText(r.chapter or "")
    local open = self.DB.ui.xpOpen or {}
    self.DB.ui.xpOpen = open
    open.other = nil
    local inner = XP_WIDTH - 2 * PAD - 4
    local y = -(PAD + 34)
    local n = 0
    local marks = { data = false, unknown = false }
    local function line(left, right, lr, lg, lb, indent)
        n = n + 1
        local row = xpRow(p, n)
        row:SetWidth(inner - (indent or 0))
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", p, "TOPLEFT", PAD + 2 + (indent or 0), y)
        setFont(row.left, t.smallSize)
        setFont(row.right, t.smallSize)
        row.left:SetText(left or "")
        row.right:SetText(right or "")
        row.left:SetTextColor(lr or 1, lg or 1, lb or 1)
        row.right:SetTextColor(0.5, 1, 0.5)
        row:Show()
        y = y - XP_ROW
        return row
    end
    -- a group's quests, with the turn-in place under each ready one
    local function quests(list, ready, indent)
        local places = ready and self:TurnInPlaces((function()
            local ids = {}
            for _, q in ipairs(list) do ids[q.id] = true end
            return ids
        end)()) or {}
        for i, q in ipairs(list) do
            if i > XP_MAX_ROWS then
                line(format("|cff888888... and %d more|r", #list - XP_MAX_ROWS), nil, 1, 1, 1, indent)
                break
            end
            local mark = q.src == "data" and "*" or ""
            if q.src == "data" then marks.data = true end
            if not q.xp then marks.unknown = true end
            line(q.title, q.xp and (FG.FormatNumber(q.xp) .. mark) or "?", 0.9, 0.9, 0.9, indent)
            if ready then
                local pl = places[q.id]
                if pl then
                    local where = format("%s %.1f, %.1f", pl.zone or "?", pl.x, pl.y)
                    if pl.via then where = pl.via .. " (" .. where .. ")" end
                    if pl.here then line(where, nil, 0.4, 0.9, 0.4, indent + 12) else line(where, nil, 0.6, 0.6, 0.6, indent + 12) end
                else
                    line("turn-in place not given by the game", nil, 0.5, 0.5, 0.5, indent + 12)
                end
            end
        end
    end
    local max = UnitXPMax and UnitXPMax("player")
    for _, g in ipairs(FG.XP_GROUPS) do
        local grp = r[g.key]
        local isOpen = open[g.key] and #grp.list > 0
        local fig = format("|cff%s%s%s XP|r  |cff888888(%d)|r", g.color, FG.FormatNumber(grp.total), grp.unknown > 0 and "+" or "", #grp.list)
        if g.key ~= "done" and max and max > 0 and grp.total > 0 then
            local pct = grp.total / max * 100
            fig = fig .. format(" |cff888888%s|r", pct >= 100 and format("%.1f lv", grp.total / max) or format("%d%%", pct))
        end
        local head = line(format("%s %s %s", #grp.list > 0 and (isOpen and "|cff888888-|r" or "|cff888888+|r") or " ", g.icon, g.label), fig)
        head.right:SetTextColor(1, 1, 1)
        if #grp.list > 0 then
            head.hl:Show()
            head:SetScript("OnClick", function()
                open[g.key] = not open[g.key] or nil
                FG:RenderXPPanel()
            end)
        end
        if isOpen then quests(grp.list, g.key == "ready", 12) end
        -- the quests ready to turn in that this chapter doesn't turn in: a line of their own, not
        -- counted in the figures above, folded each time the panel opens
        local o = r.other
        if g.key == "ready" and #o.list > 0 then
            local oOpen = self.xpOtherOpen
            local oHead = line(format("%s |cff888888%d more ready outside this chapter|r", oOpen and "|cff888888-|r" or "|cff888888+|r", #o.list),
                format("|cff%s%s%s XP|r", g.color, FG.FormatNumber(o.total), o.unknown > 0 and "+" or ""), 1, 1, 1, 12)
            oHead.hl:Show()
            oHead:SetScript("OnClick", function()
                FG.xpOtherOpen = not FG.xpOtherOpen or nil
                FG:RenderXPPanel()
            end)
            if oOpen then quests(o.list, true, 24) end
        end
        y = y - 3
    end
    local notes = {}
    if marks.data then notes[#notes + 1] = "* from QuestieDB's quest data" end
    if marks.unknown then notes[#notes + 1] = "? no XP known" end
    if #notes > 0 then
        line("|cff888888" .. table.concat(notes, "   ") .. "|r")
    end
    for k = n + 1, #p.rows do p.rows[k]:Hide() end
    p:SetHeight(-y + PAD)
end

function FG:RenderUI()
    local f = self.frame
    if not f or not f:IsShown() then
        -- the window hidden: its target buttons go too
        if self.PlaceTargets then self:PlaceTargets() end
        return
    end
    local t = T()
    local w, h = self:WindowSize()
    f:SetHeight(h)                 -- fixed: the content never changes it
    f.ovBtn:SetActive(self.OverviewShown and self:OverviewShown(true) or false)
    f.prepBtn:SetActive(self.CDB.prep ~= nil)
    f.bar:Show()
    if t.barEdge then f.barEdge:Show() end
    local ch = self:Chapter()
    local title = self:ChapterTitle(ch)
    local mutedHex = format("%02x%02x%02x", t.muted[1] * 255, t.muted[2] * 255, t.muted[3] * 255)
    f.title:SetText(format("%s%s |cff%s%s|r%s", ch.prep and "|cff66aaffPrep:|r " or "", title, mutedHex, ch.levels or "",
        ch.provisional and " |cffff5555(draft)|r" or ""))
    self:PlaceTitleButton()
    local done, total = self:Progress(ch)
    f.progress:SetText(format("%d/%d", done, total))
    f.bar:SetValue(total > 0 and done / total or 0)

    local cur = self:CurrentStep(ch)
    local sections = self:Sections(ch)
    local secStep = cur or ch.steps[#ch.steps]
    f.section:SetText(cur and (sections[secStep.sec] or "")
        or (ch.prep and "|cff40ff40Prep complete|r" or "|cff40ff40Chapter complete|r"))

    -- in combat, with target buttons over the list: the rows stay where they are, so each button
    -- stays over its step; done steps grey out now, the rest waits for the fight to end
    if self.TargetsLocked and self:TargetsLocked() then
        for _, row in ipairs(f.rows) do
            local step = row:IsShown() and type(row.step) == "table" and row.step or nil
            if step and step.k ~= "N" then
                local isDone = self:IsDone(step)
                row.isDone = isDone
                row:SetAlpha(isDone and 0.45 or 1)
            end
        end
        self:PlaceTargets()
        return
    end

    -- visible steps of this chapter
    local vis, curPos = {}, nil
    for _, step in ipairs(ch.steps) do
        if self:IsVisible(step) then
            vis[#vis + 1] = step
            if step == cur then curPos = #vis end
        end
    end
    if self.renderedCurrent ~= (cur and cur.id) then
        self.renderedCurrent = cur and cur.id
        self.scroll = 0
    end
    local compact = self.CDB.collapsed
    local base = curPos and math.max(1, curPos - (compact and 0 or 1)) or math.max(1, #vis - 4)
    local first = base + (self.scroll or 0)
    if first > #vis then first = math.max(1, #vis) end
    if first < 1 then first = 1 end
    self.scroll = first - base

    local y = t.top
    if ch.prep then
        local main = self:MainChapter()
        f.back.text:SetText(format("|cff66aaff<|r Back to route: %s", self:ChapterTitle(main)))
        f.back:ClearAllPoints()
        f.back:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
        f.back:Show()
        y = y - 18
    else
        f.back:Hide()
    end
    local summary = self.IssueSummary and self:IssueSummary()
    if summary then
        f.banner.text:SetText(summary)
        f.banner:ClearAllPoints()
        f.banner:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
        f.banner:Show()
        y = y - 18
    else
        f.banner:Hide()
    end
    if self.popup and self.popup:IsShown() and self.popup.kind == "issues" then self:ShowIssues() end
    local readyText = self.DB.ui.readyXP and self:XPSummary()
    if self.xpPanel and self.xpPanel:IsShown() then
        if readyText then self:RenderXPPanel() else self:HideXPPanel() end
    end
    if readyText then
        f.ready.text:SetText(readyText)
        f.ready:ClearAllPoints()
        f.ready:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
        f.ready:Show()
        y = y - 18
    else
        f.ready:Hide()
    end

    -- compact: the current step is shown whole, the window grows to fit it
    local bottom = compact and -math.huge or -(h - PAD)
    local rowsTop = y
    local scale = self.DB.ui.fontScale or 1
    -- a step shows at most MAX_LINES lines; the one step of the compact window, all of them
    local maxText = compact and math.huge or (math.floor(t.textSize * scale + 0.5) + 3) * MAX_LINES
    local shown = 0
    local i = 0
    while true do
        local step = vis[first + i]
        if not step or (compact and shown >= 1) then break end
        i = i + 1
        local row = f.rows[i]
        if not row then
            row = createRow(f)
            f.rows[i] = row
            skinRow(row, contentWidth(w))
        end
        row.step = step
        if row.text.SetMaxLines then row.text:SetMaxLines(compact and 0 or MAX_LINES) end
        local kd = KIND[step.k]
        local isDone = step.k ~= "N" and self:IsDone(step)
        local isCur = step == cur
        row.text:SetText(self:StepText(step))
        -- the step kind's icon, left of the text
        local tex = isFlight(step) and FLIGHT_ICON or (kd and kd.icon)
        row.icon:SetTexture(tex)
        if kd and kd.crop and tex ~= FLIGHT_ICON then row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) else row.icon:SetTexCoord(0, 1, 0, 1) end
        if tex then row.icon:Show() else row.icon:Hide() end
        if t.icons then
            color(row.stripe, "SetColorTexture", t.currentEdge)
            if isCur then row.stripe:Show() else row.stripe:Hide() end
        else
            row.stripe:SetColorTexture(hexColor(kd and kd.hex or "888888"))
            row.stripe:Show()
        end
        local tagH = 0
        if isCur and not t.icons then
            row.tag:SetText(format("%s · current", kd and kd.name or step.k))
            row.tag:SetTextColor(hexColor(kd and kd.hex or "888888"))
            row.tag:ClearAllPoints()
            row.tag:SetPoint("TOPLEFT", row.textX, -4)
            row.tag:Show()
            tagH = math.floor(12 * scale + 0.5)
        else
            row.tag:Hide()
        end
        row.text:ClearAllPoints()
        row.text:SetPoint("TOPLEFT", row.textX, -4 - tagH)
        -- no check box: a step to do is bright, a done one greyed out; right-click switches it
        row.isDone = isDone
        color(row.text, "SetTextColor", step.k == "N" and t.muted or t.text)
        local hasNote = self:StepNotes(step) and true or false
        -- the mobs this step still needs: a click on the row targets them (Target.lua)
        row.tgtNames = not isDone and self.StepTargets and self:StepTargets(step) or nil
        row.hasNote = hasNote
        if hasNote and tex then
            color(row.dot, "SetVertexColor", t.noteDot)
            local under = isCur and t.current or t.bg           -- the ring matches what's behind the row
            row.dotRing:SetVertexColor(under[1], under[2], under[3], 1)
            row.dotRing:Show()
            row.dot:Show()
        else
            row.dotRing:Hide()
            row.dot:Hide()
        end
        -- the quest item to use: on the right, the text gives it room on this row only
        local item = not isDone and self.StepItem and self:StepItem(step) or nil
        row.itemId = item
        if item then
            row.item:ClearAllPoints()
            row.item:SetPoint("TOPRIGHT", 0, -1)
            self:SkinItem(row.item, item)
            row.item:Show()
        else
            row.item:Hide()
        end
        local tw = row.textW - (item and ITEM_ROOM or 0)
        row.clickW = row.textX + tw        -- the target button covers the row up to the item
        row.text:SetWidth(tw)
        row.tag:SetWidth(tw)
        row:SetAlpha(isDone and 0.45 or 1)
        if isCur then
            color(row.bg, "SetColorTexture", t.current)
            row.bg:Show()
        else
            row.bg:Hide()
        end
        local th = math.min(row.text:GetStringHeight() or 12, maxText)
        local rh = math.max(item and 22 or 20, tagH + th + 8)
        -- a fixed window: a step that doesn't fit isn't shown (the first one always is)
        if shown > 0 and y - rh < bottom then
            row:Hide()
            row.step, row.tgtNames, row.itemId = nil, nil, nil
            break
        end
        row:SetHeight(rh)
        row.rowH = rh
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
        row:Show()
        y = y - rh - 2
        shown = shown + 1
    end
    for k = shown + 1, #f.rows do
        f.rows[k]:Hide()
        f.rows[k].step, f.rows[k].tgtNames, f.rows[k].itemId = nil, nil, nil
    end
    self.rowsShown = shown
    if compact then
        h = math.max(FG.COMPACT_HEIGHT, math.ceil(-y - 2 + PAD))   -- y is past the row's 2 px gap
        f:SetHeight(h)
        self.compactHeight = h
    end
    f.contentBottom = -y
    self.sbState = { mode = "steps", base = base, n = #vis, shown = shown }
    self:PlaceScrollBar(rowsTop, -(h - PAD), first - 1, math.max(0, #vis - shown), shown, #vis)
    if self.PlaceTargets then self:PlaceTargets() end
end

-- The scroll bar beside the steps or the Overview text: pos out of max, view out of total.
function FG:PlaceScrollBar(top, bottom, pos, max, view, total)
    local sb = self.frame.sb
    if not total or total <= 0 or view >= total or max <= 0 or self.CDB.collapsed then
        sb:Hide()
        return
    end
    local w = self:WindowSize()
    local height = top - bottom
    sb:ClearAllPoints()
    sb:SetPoint("TOPLEFT", self.frame, "TOPLEFT", w - PAD - 4, top)
    sb:SetHeight(height)
    local th = math.max(12, height * view / total)
    sb.frac = math.max(0, math.min(1, pos / max))
    sb.thumb:SetHeight(th)
    sb.thumb:ClearAllPoints()
    sb.thumb:SetPoint("TOP", sb, "TOP", 0, -(height - th) * sb.frac)
    sb:Show()
end

-- Drag of the thumb: frac 0 (top) to 1 (bottom).
function FG:ScrollTo(frac)
    local st = self.sbState
    if not st then return end
    local first = 1 + math.floor(frac * math.max(0, st.n - st.shown) + 0.5)
    if first - st.base ~= self.scroll then
        self.scroll = first - st.base
        self.scrolledAt = GetTime()
        self:RenderUI()
    end
end

-- Click on the track: a page up (-1) or down (1).
function FG:ScrollPage(dir)
    local st = self.sbState
    if not st then return end
    self.scroll = (self.scroll or 0) + dir * math.max(1, st.shown - 1)
    self.scrolledAt = GetTime()
    self:RenderUI()
end

-- A list scrolled away, often by a stray mouse wheel, goes back to the current step.
FG.SCROLL_BACK = 15     -- seconds after the last scroll, with the mouse off the window
function FG:TickScroll()
    if (self.scroll or 0) == 0 or not self.frame or not self.frame:IsShown() then return end
    if self.frame:IsMouseOver() or (self.TargetsLocked and self:TargetsLocked()) then return end
    if GetTime() - (self.scrolledAt or 0) < self.SCROLL_BACK then return end
    self.scroll = 0
    self:RenderUI()
end

function FG:StopSizing()
    if not self.sizing then return end
    self.frame:StopMovingOrSizing()
    self.sizing = nil
    local w = self.frame:GetWidth() or self.DB.ui.w or (self:WindowSize())
    local h = self.frame:GetHeight() or self.DB.ui.h or select(2, self:WindowSize())
    self.DB.ui.w = math.floor(math.max(FG.MIN_W, math.min(FG.MAX_W, w)) + 0.5)
    if not self.CDB.collapsed then
        self.DB.ui.h = math.floor(math.max(FG.MIN_H, math.min(FG.MAX_H, h)) + 0.5)
    end
    self.DB.ui.h = self.DB.ui.h or select(2, self:WindowSize())
    local point, _, relPoint, x, y = self.frame:GetPoint()
    self.CDB.pos = { point, relPoint, x, y }
    self:LayoutMain()
    self:RenderUI()
    if self.RefreshOptions then self:RefreshOptions() end
end

-- Text size of the addon's windows: the guide window keeps its size and shows fewer or more
-- steps; every window is redrawn with the new size.
function FG:SetFontScale(scale)
    local best = FONT_SCALES[2]
    for _, v in ipairs(FONT_SCALES) do
        if math.abs(v - scale) < math.abs(best - scale) then best = v end
    end
    self.DB.ui.fontScale = best
    self:ApplyStyle()
    if self.RefreshOptions then self:RefreshOptions() end
    return best
end

-- ---------------------------------------------------------------------------
-- Style
-- ---------------------------------------------------------------------------

-- /sw style [classic | modern]: no name switches to the other one.
function FG:SetStyle(name)
    name = (name or ""):lower()
    if name == "" then
        name = self.DB.ui.style == "modern" and "classic" or "modern"
    end
    if not FG.THEMES[name] then
        self:Print("styles: %s", table.concat(FG.STYLE_ORDER, ", "))
        return false
    end
    self.DB.ui.style = name
    self:ApplyStyle()
    self:Print("style: %s", name)
    return true
end

function FG:ApplyStyle()
    self:LayoutMain()
    for _, p in ipairs({ self.popup, self.prepMenu, self.exportFrame, self.ovWindow }) do
        if p and p.Skin then p:Skin() end
    end
    self:RenderUI()
    if self.prepMenu and self.prepMenu:IsShown() then self:ShowPrepMenu() end
    if self.RefreshOptions then self:RefreshOptions() end
end

-- ---------------------------------------------------------------------------
-- Minimap button: left-click options, right-click guide window, drag to move it
-- ---------------------------------------------------------------------------

function FG:PlaceMinimapButton()
    local b = self.minimapButton
    if not b then return end
    local a = math.rad(self.DB.ui.minimap.angle or 200)
    local r = ((Minimap:GetWidth() or 140) / 2) + 5
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

function FG:CreateMinimapButton()
    if self.minimapButton or not Minimap then return end
    local b = CreateFrame("Button", "StepwiseMinimapButton", Minimap)
    self.minimapButton = b
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("TOPLEFT", 7, -5)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(17, 17)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetPoint("TOPLEFT", 7, -6)
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT", 0, 0)
    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then FG:ToggleUI() else FG:ToggleOptions() end
    end)
    b:SetScript("OnEnter", function(s)
        tooltip(s, "ANCHOR_LEFT", { "Stepwise", "Left-click: options", "Right-click: show or hide the guide",
            "Drag: move this button" })
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- an OnUpdate only while dragging
    b:SetScript("OnDragStart", function(s)
        s:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            local atan2 = math.atan2 or math.atan
            FG.DB.ui.minimap.angle = math.deg(atan2(py / scale - my, px / scale - mx))
            FG:PlaceMinimapButton()
        end)
    end)
    b:SetScript("OnDragStop", function(s) s:SetScript("OnUpdate", nil) end)
    self:PlaceMinimapButton()
    self:UpdateMinimapButton()
end

function FG:UpdateMinimapButton()
    local b = self.minimapButton
    if not b then return end
    if self.DB.ui.minimap.hide then b:Hide() else b:Show() end
end

-- /sw minimap, or the options: show or hide the minimap button.
function FG:SetMinimapButton(show)
    if show == nil then show = self.DB.ui.minimap.hide end
    self.DB.ui.minimap.hide = not show
    if not show then self:Print("minimap button hidden: /sw opens the options") end
    self:UpdateMinimapButton()
    self:RefreshOptions()
    return show
end

-- ---------------------------------------------------------------------------
-- Note window: opened from the "i" marker of a step
-- ---------------------------------------------------------------------------

local NOTE_WIDTH = 300

local function popupFrame(self)
    local n = self.popup
    if n then return n end
    n = CreateFrame("Frame", "StepwiseNote", UIParent, "BackdropTemplate")
    self.popup = n
    self.noteFrame = n
    n:SetWidth(NOTE_WIDTH)
    n:SetFrameStrata("DIALOG")
    n:SetClampedToScreen(true)
    n:EnableMouse(true)

    n.title = n:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    n.title:SetPoint("TOPLEFT", PAD + 2, -PAD - 2)
    n.title:SetPoint("RIGHT", n, "RIGHT", -24, 0)
    n.title:SetJustifyH("LEFT")

    n.step = n:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    n.step:SetPoint("TOPLEFT", n.title, "BOTTOMLEFT", 0, -4)
    n.step:SetWidth(NOTE_WIDTH - 2 * PAD - 4)
    n.step:SetJustifyH("LEFT")
    n.step:SetWordWrap(true)

    n.body = n:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    n.body:SetPoint("TOPLEFT", n.step, "BOTTOMLEFT", 0, -8)
    n.body:SetWidth(NOTE_WIDTH - 2 * PAD - 4)
    n.body:SetJustifyH("LEFT")
    n.body:SetJustifyV("TOP")
    n.body:SetWordWrap(true)
    n.body:SetSpacing(2)

    n.close = glyphButton(n, "x", function() n:Hide() end)
    n.close:SetPoint("TOPRIGHT", -6, -7)
    n.Skin = function(s)
        local t = T()
        skinPanel(s)
        setFont(s.title, t.titleSize)
        color(s.title, "SetTextColor", t.title)
        setFont(s.step, t.smallSize)
        color(s.step, "SetTextColor", t.muted)
        setFont(s.body, s.small and t.smallSize or t.textSize + 1)
        color(s.body, "SetTextColor", t.text)
        s.close:Skin()
    end
    n:Skin()
    tinsert(UISpecialFrames, "StepwiseNote")
    return n
end

-- Popup beside the guide window, on the side with more room.
function FG:ShowPopup(kind, id, title, subtitle, body, small)
    local n = popupFrame(self)
    n.kind, n.stepId = kind, id
    n.small = small
    n:Skin()
    n.title:SetText(title)
    n.step:SetText(subtitle or "")
    n.body:SetText(body or "")
    n:SetHeight(PAD + 2 + n.title:GetStringHeight() + 4 + n.step:GetStringHeight() + 8 + n.body:GetStringHeight() + PAD + 6)
    n:ClearAllPoints()
    local f = self.frame
    if f and f:IsShown() then
        local left = f:GetLeft() or 0
        if left > NOTE_WIDTH + 10 then
            n:SetPoint("TOPRIGHT", f, "TOPLEFT", -4, 0)
        else
            n:SetPoint("TOPLEFT", f, "TOPRIGHT", 4, 0)
        end
    else
        n:SetPoint("CENTER")
    end
    n:Show()
end

-- Quest log check report, opened from the banner or /sw check.
function FG:ToggleIssues()
    local n = self.popup
    if n and n:IsShown() and n.kind == "issues" then
        n:Hide()
        return
    end
    self:ShowIssues()
end

function FG:ShowIssues()
    if not self.IssueReport then return end
    if self.showingIssues then return end
    self.showingIssues = true
    self:ShowPopup("issues", nil, "Quest log check", "Compared with the route up to your current step",
        self:IssueReport(), true)
    self.showingIssues = nil
end

-- ---------------------------------------------------------------------------
-- Dungeon prep menu: one line per guide, click to open it as a detour
-- ---------------------------------------------------------------------------

local MENU_WIDTH = 300
local MENU_ROW = 16

function FG:TogglePrepMenu()
    local m = self.prepMenu
    if m and m:IsShown() then m:Hide() return end
    self:ShowPrepMenu()
end

function FG:ShowPrepMenu()
    local m = self.prepMenu
    if not m then
        m = CreateFrame("Frame", "StepwisePrepMenu", UIParent, "BackdropTemplate")
        self.prepMenu = m
        m:SetWidth(MENU_WIDTH)
        m:SetFrameStrata("DIALOG")
        m:SetClampedToScreen(true)
        m:EnableMouse(true)
        m.title = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        m.title:SetPoint("TOPLEFT", PAD + 2, -PAD - 2)
        m.title:SetText("Dungeon prep")
        m.close = glyphButton(m, "x", function() m:Hide() end)
        m.close:SetPoint("TOPRIGHT", -6, -7)
        m.rows = {}
        m.Skin = function(s)
            local t = T()
            skinPanel(s)
            setFont(s.title, t.titleSize)
            color(s.title, "SetTextColor", t.title)
            s.close:Skin()
            for _, row in ipairs(s.rows) do
                setFont(row.name, t.smallSize)
                setFont(row.state, t.smallSize)
                setFont(row.xp, t.smallSize)
                color(row.bg, "SetColorTexture", t.back)
            end
        end
        m:Skin()
        tinsert(UISpecialFrames, "StepwisePrepMenu")
    end
    local t = T()
    local level = UnitLevel("player") or 1
    local open = self:PrepChapter()
    local y = -(PAD + 22)
    local n = 0
    for _, cid in ipairs(self.prepOrder or {}) do
        local ch = Data.chapters[cid]
        n = n + 1
        local row = m.rows[n]
        if not row then
            row = CreateFrame("Button", nil, m)
            row:SetSize(MENU_WIDTH - 2 * PAD, MENU_ROW)
            row.bg = row:CreateTexture(nil, "BACKGROUND")
            row.bg:SetAllPoints()
            row.bg:Hide()
            row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.name:SetPoint("LEFT", 2, 0)
            row.name:SetJustifyH("LEFT")
            row.state = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            row.state:SetPoint("RIGHT", -2, 0)
            row.state:SetJustifyH("RIGHT")
            row.xp = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            row.xp:SetPoint("RIGHT", -44, 0)
            row.xp:SetJustifyH("RIGHT")
            row.name:SetPoint("RIGHT", row.xp, "LEFT", -4, 0)
            row.name:SetWordWrap(false)
            row:SetScript("OnEnter", function(r)
                r.bg:Show()
                local c = Data.chapters[r.cid]
                local xp, count, unknown = FG:PrepXP(c)
                GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
                GameTooltip:AddLine(FG:ChapterTitle(c))
                if count > 0 then
                    GameTooltip:AddLine(format("%d quests left: %s%s XP at your level", count, FG.FormatNumber(xp), unknown > 0 and "+" or ""), 0.4, 1, 0.4)
                else
                    GameTooltip:AddLine("No quests left to turn in", 0.6, 0.6, 0.6)
                end
                GameTooltip:AddLine("Quest XP only: the kills come on top.", 0.6, 0.6, 0.6, true)
                GameTooltip:AddLine("A detour from the route: it comes back when the prep is done or you leave it.", 0.6, 0.6, 0.6, true)
                GameTooltip:Show()
            end)
            row:SetScript("OnLeave", function(r)
                if r.cid ~= (FG.CDB.prep and FG.CDB.prep.id) then r.bg:Hide() end
                GameTooltip:Hide()
            end)
            row:SetScript("OnClick", function(r)
                FG.prepMenu:Hide()
                if FG.CDB.prep and FG.CDB.prep.id == r.cid then return end
                FG:StartPrep(r.cid)
            end)
            m.rows[n] = row
            setFont(row.name, t.smallSize)
            setFont(row.state, t.smallSize)
            setFont(row.xp, t.smallSize)
            color(row.bg, "SetColorTexture", t.back)
        end
        row.cid = cid
        local xp = self:PrepXP(ch)
        row.xp:SetText(xp > 0 and format("|cff40ff40%s XP|r", FG.FormatNumber(xp)) or "")
        local done, total = self:Progress(ch)
        local inRange = level >= (ch.minLevel or 1) and level <= (ch.maxLevel or 60)
        local col = (self.CDB.prepDone and self.CDB.prepDone[cid]) and "|cff888888"
            or (inRange and "|cff40ff40" or "|cffffffff")
        row.name:SetText(format("%s%s|r |cff888888%s|r", col, self:ChapterTitle(ch), ch.levels or ""))
        local state
        if self.CDB.prepDone and self.CDB.prepDone[cid] then state = "done"
        elseif open and open.id == cid then state = "|cff66aaffopen|r"
        elseif done > 0 then state = format("%d/%d", done, total)
        else state = "" end
        row.state:SetText(state)
        if open and open.id == cid then row.bg:Show() else row.bg:Hide() end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", m, "TOPLEFT", PAD, y)
        row:Show()
        y = y - MENU_ROW
    end
    for i = n + 1, #m.rows do m.rows[i]:Hide() end
    m:SetHeight(-y + PAD)
    m:ClearAllPoints()
    local f = self.frame
    if f and f:IsShown() then
        local left = f:GetLeft() or 0
        if left > MENU_WIDTH + 10 then
            m:SetPoint("TOPRIGHT", f, "TOPLEFT", -4, 0)
        else
            m:SetPoint("TOPLEFT", f, "TOPRIGHT", 4, 0)
        end
    else
        m:SetPoint("CENTER")
    end
    m:Show()
end

-- ---------------------------------------------------------------------------
-- Chapter list: the route's chapters with their levels, under the chapter's title
-- ---------------------------------------------------------------------------

local CHAPTER_ROWS = 18          -- rows shown at once; the mouse wheel scrolls the rest

function FG:ToggleChapterMenu()
    local m = self.chapterMenu
    if m and m:IsShown() then m:Hide() return end
    self.chapterMenuTop = nil
    self:ShowChapterMenu()
end

local function chapterRow(m)
    local row = CreateFrame("Button", nil, m)
    row:SetSize(MENU_WIDTH - 2 * PAD - 6, MENU_ROW)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.hl = row:CreateTexture(nil, "HIGHLIGHT")
    row.hl:SetAllPoints()
    row.hl:SetColorTexture(1, 1, 1, 0.08)
    row.lv = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.lv:SetPoint("RIGHT", -2, 0)
    row.lv:SetJustifyH("RIGHT")
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", 2, 0)
    row.name:SetPoint("RIGHT", row.lv, "LEFT", -6, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row:SetScript("OnClick", function(r)
        m:Hide()
        if r.cid ~= FG:MainChapter().id then FG:SetChapter(r.cid) end
    end)
    return row
end

function FG:ShowChapterMenu()
    local f = self.frame
    if not f then return end
    local m = self.chapterMenu
    if not m then
        m = CreateFrame("Frame", "StepwiseChapterMenu", UIParent, "BackdropTemplate")
        self.chapterMenu = m
        m:SetWidth(MENU_WIDTH)
        m:SetFrameStrata("DIALOG")
        m:SetClampedToScreen(true)
        m:EnableMouse(true)
        m:EnableMouseWheel(true)
        m:SetScript("OnMouseWheel", function(_, delta)
            FG.chapterMenuTop = (FG.chapterMenuTop or 1) - delta
            FG:ShowChapterMenu()
        end)
        m.rows = {}
        m.thumb = m:CreateTexture(nil, "ARTWORK")
        m.thumb:SetWidth(3)
        tinsert(UISpecialFrames, "StepwiseChapterMenu")
    end
    local t = T()
    skinPanel(m)
    local route = Data.route
    local cur = self:MainChapter()
    local n = math.min(CHAPTER_ROWS, #route)
    -- the first time: the current chapter a few rows from the top
    local top = self.chapterMenuTop or (cur.index - 3)
    top = math.max(1, math.min(top, #route - n + 1))
    self.chapterMenuTop = top
    local y = -PAD
    for i = 1, n do
        local row = m.rows[i] or chapterRow(m)
        m.rows[i] = row
        local cid = route[top + i - 1]
        local ch = Data.chapters[cid]
        row.cid = cid
        setFont(row.name, t.smallSize)
        setFont(row.lv, t.smallSize)
        row.name:SetText(self:ChapterTitle(ch))
        row.lv:SetText(ch.levels or "")
        local isCur = cid == cur.id
        local before = ch.index < cur.index
        color(row.name, "SetTextColor", isCur and t.title or (before and t.muted or t.text))
        color(row.lv, "SetTextColor", isCur and t.title or t.muted)
        color(row.bg, "SetColorTexture", t.current)
        if isCur then row.bg:Show() else row.bg:Hide() end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", m, "TOPLEFT", PAD, y)
        row:Show()
        y = y - MENU_ROW
    end
    for i = n + 1, #m.rows do m.rows[i]:Hide() end
    m:SetHeight(-y + PAD)
    -- where the list is in the route: a thin bar on the right, when it doesn't all fit
    if #route > n then
        local track = n * MENU_ROW
        m.thumb:ClearAllPoints()
        m.thumb:SetPoint("TOPRIGHT", m, "TOPRIGHT", -PAD + 4, -PAD - track * (top - 1) / #route)
        m.thumb:SetHeight(math.max(8, track * n / #route))
        color(m.thumb, "SetColorTexture", { t.muted[1], t.muted[2], t.muted[3], 0.6 })
        m.thumb:Show()
    else
        m.thumb:Hide()
    end
    m:ClearAllPoints()
    m:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", -PAD + 2, -6)
    m:Show()
end

-- ---------------------------------------------------------------------------
-- Export window (select all + Ctrl+C)
-- ---------------------------------------------------------------------------

function FG:ShowExport(text)
    local e = self.exportFrame
    if not e then
        e = CreateFrame("Frame", "StepwiseExport", UIParent, "BackdropTemplate")
        self.exportFrame = e
        e:SetSize(560, 420)
        e:SetPoint("CENTER")
        e:SetFrameStrata("DIALOG")
        e:SetMovable(true)
        e:EnableMouse(true)
        e:RegisterForDrag("LeftButton")
        e:SetScript("OnDragStart", e.StartMoving)
        e:SetScript("OnDragStop", e.StopMovingOrSizing)

        e.hint = e:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        e.hint:SetPoint("TOPLEFT", 12, -12)
        e.hint:SetText("Ctrl+A, Ctrl+C to copy · Esc to close")

        e.close = glyphButton(e, "x", function() e:Hide() end)
        e.close:SetPoint("TOPRIGHT", -6, -7)

        local scroll = CreateFrame("ScrollFrame", "StepwiseExportScroll", e, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 12, -32)
        scroll:SetPoint("BOTTOMRIGHT", -30, 12)

        local box = CreateFrame("EditBox", nil, scroll)
        box:SetMultiLine(true)
        box:SetAutoFocus(true)
        box:SetFontObject(ChatFontNormal)
        box:SetWidth(510)
        box:SetScript("OnEscapePressed", function() e:Hide() end)
        scroll:SetScrollChild(box)
        e.box = box
        e.Skin = function(s)
            local t = T()
            skinPanel(s)
            setFont(s.hint, t.smallSize)
            color(s.hint, "SetTextColor", t.title)
            s.close:Skin()
        end
        e:Skin()
        tinsert(UISpecialFrames, "StepwiseExport")
    end
    e.box:SetText(text or "")
    e:Show()
    e.box:SetFocus()
    e.box:HighlightText()
end

-- The helpers Overview.lua shares with this file.
FG.UI = {
    T = T, color = color, setFont = setFont, setFontFixed = setFontFixed, skinPanel = skinPanel,
    tooltip = tooltip, glyphButton = glyphButton, textButton = textButton, checkBox = checkBox,
    PAD = PAD, WHITE = WHITE,
}
