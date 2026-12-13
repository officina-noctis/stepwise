-- Stepwise: guide window, options window, minimap button, popups and export window.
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

local function kindLabel(k)
    local d = KIND[k]
    return d and format("|cff%s%s|r", d.hex, FG.KindLetter(k)) or k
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
        icons = true, blizzardBoxes = true, rowIcon = "left",
        btnBg = { 0.24, 0.17, 0.07, 1 }, btnHover = { 0.35, 0.25, 0.10, 1 }, btnSel = { 0.55, 0.40, 0.08, 1 },
        btnEdge = { 0.55, 0.43, 0.23, 1 }, btnText = { 1, 0.82, 0 }, btnSelText = { 1, 1, 1 },
        noteBg = { 1, 0.82, 0, 0.25 }, banner = { 1, 0.2, 0.1, 0.18 }, back = { 0.25, 0.55, 1, 0.18 },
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
        icons = false, blizzardBoxes = false, rowIcon = "right",
        boxBorder = { 0.32, 0.36, 0.44, 1 }, boxBg = { 0.08, 0.09, 0.12, 1 }, boxMark = { 0.30, 0.85, 0.40 },
        btnBg = { 0.12, 0.14, 0.18, 1 }, btnHover = { 0.17, 0.20, 0.26, 1 }, btnSel = { 0.18, 0.32, 0.55, 1 },
        btnEdge = { 0.20, 0.23, 0.29, 1 }, btnText = { 0.85, 0.87, 0.90 }, btnSelText = { 1, 1, 1 },
        noteBg = { 0.31, 0.63, 1, 0.20 }, banner = { 1, 0.25, 0.2, 0.16 }, back = { 0.31, 0.63, 1, 0.16 },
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

local function rowOnEnter(row)
    local step = row.step
    if not step then return end
    GameTooltip:SetOwner(row, "ANCHOR_LEFT")
    GameTooltip:AddLine(format("%s  |cff888888%s|r", (KIND[step.k] and KIND[step.k].name) or step.k, step.id))
    GameTooltip:AddLine(FG:StepText(step), 1, 1, 1, true)
    if step.c then
        for _, c in ipairs(step.c) do
            GameTooltip:AddLine(format("/way %s %s %s", c[3], c[1], c[2]), 0.4, 0.8, 1)
        end
    end
    if step.q then
        GameTooltip:AddLine(" ")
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
    local pts, src = FG:StepPoints(step)
    if pts and src ~= "text" then
        local from = src == "game" and "the game's quest map" or "QuestieDB"
        if #pts > 1 then
            GameTooltip:AddLine(format("%d spawn points from %s: the arrow goes to the nearest one not cleared yet", #pts, from),
                0.4, 0.8, 1)
        else
            GameTooltip:AddLine(format("%d point(s) from %s", #pts, from), 0.4, 0.8, 1)
        end
    end
    local notes = FG:StepNotes(step)
    if notes then
        GameTooltip:AddLine(format("|cffffd100i|r  %d note(s): click the i to read", #notes), 0.9, 0.9, 0.9)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(pts and "Click: waypoint · Right-click: check" or "Right-click: check", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function rowOnClick(row, button)
    local step = row.step
    if not step then return end
    if button == "RightButton" then
        FG:ToggleStep(step)
    else
        FG:SetWaypoint(step, 1, false)
    end
end

-- Place and skin a row for the current style and window width.
local function skinRow(row, width)
    local t = T()
    row:SetWidth(width)
    setFont(row.text, t.textSize)
    setFont(row.tag, t.tagSize)
    setFont(row.note.label, t.textSize)
    row.check:ClearAllPoints()
    row.icon:ClearAllPoints()
    row.note:ClearAllPoints()
    local right = 20                      -- room on the right of the text: the "i" of the notes
    if t.icons then
        -- the current step's gold edge (row.stripe, 3 px) is left of the check box, not under it
        row.check:Skin(18)
        row.check:SetPoint("TOPLEFT", 4, 1)
        row.icon:SetSize(14, 14)
        row.icon:SetPoint("TOPLEFT", 24, -2)
        row.textX = 42
        row.note:SetPoint("TOPRIGHT", 0, -1)
        row.stripe:Hide()
        color(row.note.ring, "SetColorTexture", t.noteBg)
        color(row.note.label, "SetTextColor", { 1, 0.82, 0 })
    else
        row.check:Skin(12)
        row.check:SetPoint("TOPLEFT", 9, -4)
        row.textX = 27
        -- the step kind's icon in its own column on the right, the "i" just left of it
        -- (row.icon is placed in RenderUI: below the tag of the current step)
        row.icon:SetSize(13, 13)
        row.note:SetPoint("TOPRIGHT", -17, -1)
        right = 38
        row.stripe:Show()
        color(row.note.ring, "SetColorTexture", t.noteBg)
        color(row.note.label, "SetTextColor", t.muted)
    end
    row.text:SetWidth(width - row.textX - right)
    row.tag:SetWidth(width - row.textX - right)
end

local function createRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:Hide()
    -- classic: gold edge on the current step; modern: the step kind's colour, always
    row.stripe = row:CreateTexture(nil, "BORDER")
    row.stripe:SetPoint("TOPLEFT", 0, 0)
    row.stripe:SetPoint("BOTTOMLEFT", 0, 0)
    row.stripe:SetWidth(3)

    row.check = checkBox(row)
    row.check:SetScript("OnClick", function() if row.step then FG:ToggleStep(row.step) end end)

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

    -- "i" marker: the step has notes; click opens the note window (placed by skinRow)
    row.note = CreateFrame("Button", nil, row)
    row.note:SetSize(16, 16)
    row.note.ring = row.note:CreateTexture(nil, "BACKGROUND")
    row.note.ring:SetAllPoints()
    row.note.label = row.note:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.note.label:SetPoint("CENTER", 0, 0)
    row.note.label:SetText("i")
    row.note:SetScript("OnClick", function() if row.step then FG:ToggleNote(row.step) end end)
    row.note:SetScript("OnEnter", function(b)
        local c = T().noteBg
        b.ring:SetColorTexture(c[1], c[2], c[3], math.min(1, c[4] * 2))
        tooltip(b, "ANCHOR_RIGHT", { "Note: click to read" })
    end)
    row.note:SetScript("OnLeave", function(b)
        color(b.ring, "SetColorTexture", T().noteBg)
        GameTooltip:Hide()
    end)
    row.note:Hide()

    row:SetScript("OnEnter", rowOnEnter)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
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
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(frame)
        if not FG.DB.ui.locked then frame:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(frame)
        frame:StopMovingOrSizing()
        local point, _, relPoint, x, y = frame:GetPoint()
        FG.CDB.pos = { point, relPoint, x, y }
    end)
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
        if button ~= "LeftButton" or FG.DB.ui.locked then return end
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

    f.close = glyphButton(f, "x", function() FG:ToggleUI() end, { "Hide the guide", "/sw show or right-click the minimap button to show it again." })
    f.collapse = glyphButton(f, "-", function() FG:SetCompact(not FG.CDB.collapsed) end, { "Compact", "Only the current step." })
    -- chapters, or the pages of the Overview while it's open
    f.nextBtn = glyphButton(f, ">", function() if FG.ovMode then FG:ShiftOverview(1) else FG:ShiftChapter(1) end end)
    f.prevBtn = glyphButton(f, "<", function() if FG.ovMode then FG:ShiftOverview(-1) else FG:ShiftChapter(-1) end end)
    for _, b in ipairs({ f.nextBtn, f.prevBtn }) do
        b:SetScript("OnEnter", function(s)
            local next = s == f.nextBtn
            tooltip(s, "ANCHOR_LEFT", { FG.ovMode and (next and "Next page" or "Previous page")
                or (next and "Next chapter" or "Previous chapter") })
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    -- Overview: talents, training, gear, racials and the guide's tips, in this same window
    f.ovBtn = iconButton(f, "Interface\\Icons\\INV_Misc_Book_11", function() FG:ToggleOverview() end,
        { "Overview", "Talents, training, gear and tips for your character. Click again to go back to the steps." })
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
        if FG.ovMode then
            FG:ScrollOverview(-delta * 36)
            return
        end
        FG.scroll = (FG.scroll or 0) - delta
        FG:RenderUI()
    end)

    -- Overview: one scrolling text, and the page name opens the list of pages
    f.ov = CreateFrame("ScrollFrame", nil, f)
    f.ov.child = CreateFrame("Frame", nil, f.ov)
    f.ov.child:SetSize(1, 1)
    f.ov:SetScrollChild(f.ov.child)
    f.ov.text = f.ov.child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.ov.text:SetPoint("TOPLEFT", 0, 0)
    f.ov.text:SetJustifyH("LEFT")
    f.ov.text:SetJustifyV("TOP")
    if f.ov.text.SetSpacing then f.ov.text:SetSpacing(2) end
    f.ov:Hide()
    f.pageBtn = CreateFrame("Button", nil, f)
    f.pageBtn:SetPoint("TOPLEFT", f.section, "TOPLEFT", -2, 2)
    f.pageBtn:SetPoint("BOTTOMRIGHT", f.section, "BOTTOMRIGHT", 2, -2)
    f.pageBtn.hl = f.pageBtn:CreateTexture(nil, "HIGHLIGHT")
    f.pageBtn.hl:SetAllPoints()
    f.pageBtn.hl:SetColorTexture(1, 1, 1, 0.1)
    f.pageBtn:SetScript("OnClick", function() FG:ToggleOverviewMenu() end)
    f.pageBtn:SetScript("OnEnter", function(s) tooltip(s, "ANCHOR_LEFT", { "Overview pages", "Click for the list; < and > turn the pages, the mouse wheel scrolls." }) end)
    f.pageBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.pageBtn:Hide()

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

    -- header: title on the left, buttons on the right
    f.close:ClearAllPoints()
    f.close:SetPoint("TOPRIGHT", -6, t.titleY + 3)
    f.collapse:ClearAllPoints()
    f.collapse:SetPoint("RIGHT", f.close, "LEFT", -1, 0)
    f.nextBtn:ClearAllPoints()
    f.nextBtn:SetPoint("RIGHT", f.collapse, "LEFT", -4, 0)
    f.prevBtn:ClearAllPoints()
    f.prevBtn:SetPoint("RIGHT", f.nextBtn, "LEFT", -1, 0)
    f.prepBtn:ClearAllPoints()
    f.prepBtn:SetPoint("RIGHT", f.prevBtn, "LEFT", -6, 0)
    f.ovBtn:ClearAllPoints()
    f.ovBtn:SetPoint("RIGHT", f.prepBtn, "LEFT", -4, 0)
    for _, b in ipairs({ f.close, f.collapse, f.nextBtn, f.prevBtn, f.prepBtn, f.ovBtn }) do b:Skin() end

    f.title:ClearAllPoints()
    f.title:SetPoint("TOPLEFT", PAD + 2, t.titleY)
    f.title:SetPoint("RIGHT", f.ovBtn, "LEFT", -4, 0)
    setFont(f.title, t.titleSize)
    color(f.title, "SetTextColor", t.title)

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

function FG:ToggleUI()
    if not self.frame then return end
    if self.frame:IsShown() then
        self.frame:Hide()
        self.CDB.shown = false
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
    if not f or not f:IsShown() then return end
    local t = T()
    local w, h = self:WindowSize()
    f:SetHeight(h)                 -- fixed: the content never changes it
    if self.ovMode then return self:RenderOverview() end
    f.ov:Hide()
    f.pageBtn:Hide()
    f.ovBtn:SetActive(false)
    f.prepBtn:SetActive(self.CDB.prep ~= nil)
    f.bar:Show()
    if t.barEdge then f.barEdge:Show() end
    local ch = self:Chapter()
    local title = self:ChapterTitle(ch)
    local mutedHex = format("%02x%02x%02x", t.muted[1] * 255, t.muted[2] * 255, t.muted[3] * 255)
    f.title:SetText(format("%s%s |cff%s%s|r%s", ch.prep and "|cff66aaffPrep:|r " or "", title, mutedHex, ch.levels or "",
        ch.provisional and " |cffff5555(draft)|r" or ""))
    if ch.prep then f.prevBtn:Hide() f.nextBtn:Hide() else f.prevBtn:Show() f.nextBtn:Show() end
    local done, total = self:Progress(ch)
    f.progress:SetText(format("%d/%d", done, total))
    f.bar:SetValue(total > 0 and done / total or 0)

    local cur = self:CurrentStep(ch)
    local sections = self:Sections(ch)
    local secStep = cur or ch.steps[#ch.steps]
    f.section:SetText(cur and (sections[secStep.sec] or "")
        or (ch.prep and "|cff40ff40Prep complete|r" or "|cff40ff40Chapter complete|r"))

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
        -- the step kind's icon: left of the text (classic), right of it (modern)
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
        if t.rowIcon == "right" then
            row.icon:ClearAllPoints()
            row.icon:SetPoint("TOPRIGHT", -1, -3 - tagH)
        end
        if step.k == "N" then
            row.check:Hide()
            color(row.text, "SetTextColor", t.muted)
        else
            row.check:Show()
            row.check:SetChecked(isDone)
            color(row.text, "SetTextColor", t.text)
        end
        if self:StepNotes(step) then row.note:Show() else row.note:Hide() end
        row:SetAlpha(isDone and 0.45 or 1)
        if isCur then
            color(row.bg, "SetColorTexture", t.current)
            row.bg:Show()
        else
            row.bg:Hide()
        end
        local th = math.min(row.text:GetStringHeight() or 12, maxText)
        local rh = math.max(20, tagH + th + 8)
        -- a fixed window: a step that doesn't fit isn't shown (the first one always is)
        if shown > 0 and y - rh < bottom then
            row:Hide()
            row.step = nil
            break
        end
        row:SetHeight(rh)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y)
        row:Show()
        y = y - rh - 2
        shown = shown + 1
    end
    for k = shown + 1, #f.rows do
        f.rows[k]:Hide()
        f.rows[k].step = nil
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
    if st.mode == "steps" then
        local first = 1 + math.floor(frac * math.max(0, st.n - st.shown) + 0.5)
        if first - st.base ~= self.scroll then
            self.scroll = first - st.base
            self:RenderUI()
        end
    else
        self.ovScroll = frac * st.range
        self.frame.ov:SetVerticalScroll(self.ovScroll)
        self:PlaceScrollBar(st.top, st.bottom, self.ovScroll, st.range, st.view, st.view + st.range)
    end
end

-- Click on the track: a page up (-1) or down (1).
function FG:ScrollPage(dir)
    local st = self.sbState
    if not st then return end
    if st.mode == "steps" then
        self.scroll = (self.scroll or 0) + dir * math.max(1, st.shown - 1)
        self:RenderUI()
    else
        self:ScrollOverview(dir * (st.view - 20))
    end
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

-- ---------------------------------------------------------------------------
-- Overview mode: the guide window shows the Overview's pages instead of the steps
-- ---------------------------------------------------------------------------

-- /sw overview [page], the book button: in and out of the Overview (a page name opens that page).
function FG:ToggleOverview(page)
    if page then
        local pages = self:OverviewPages()
        local want = page:lower()
        for _, p in ipairs(pages) do
            if p.id == want or p.id:find(want, 1, true) or p.title:lower():find(want, 1, true) then
                self.CDB.ovPage = p.id
                self.ovMode = false
                break
            end
        end
    end
    self.ovMode = not self.ovMode
    self.ovScroll = 0
    if self.ovMode and self.frame and not self.frame:IsShown() then self:ToggleUI() end
    if not self.ovMode and self.ovMenu then self.ovMenu:Hide() end
    self:RenderUI()
end

function FG:ShiftOverview(delta)
    local pages = self:OverviewPages()
    if #pages == 0 then return end
    local i = self:OverviewIndex(self.CDB.ovPage) + delta
    if i < 1 then i = #pages elseif i > #pages then i = 1 end
    self:OpenOverviewPage(pages[i].id)
end

function FG:OpenOverviewPage(id)
    self.CDB.ovPage = id
    self.ovScroll = 0
    if self.ovMenu and self.ovMenu:IsShown() then self:ShowOverviewMenu() end
    self:RenderUI()
end

function FG:ScrollOverview(dy)
    local f = self.frame
    if not f then return end
    local view = f.ov:GetHeight() or 0
    local range = math.max(0, (f.ov.text:GetStringHeight() or 0) - view + 4)
    self.ovScroll = math.max(0, math.min(range, (self.ovScroll or 0) + dy))
    f.ov:SetVerticalScroll(self.ovScroll)
    local _, h = self:WindowSize()
    local top = f.ovTop or -40
    self.sbState = { mode = "overview", range = range, view = math.max(1, view), top = top, bottom = -(h - PAD) }
    self:PlaceScrollBar(top, -(h - PAD), self.ovScroll, range, math.max(1, view), math.max(1, view) + range)
end

function FG:RenderOverview()
    local f = self.frame
    local t = T()
    local w, h = self:WindowSize()
    local pages = self:OverviewPages()
    local i = self:OverviewIndex(self.CDB.ovPage)
    local page = pages[i]
    if page then self.CDB.ovPage = page.id end
    local mutedHex = format("%02x%02x%02x", t.muted[1] * 255, t.muted[2] * 255, t.muted[3] * 255)
    f.title:SetText(format("Overview |cff%s%s|r", mutedHex, (UnitClass("player")) or ""))
    f.prevBtn:Show()
    f.nextBtn:Show()
    f.progress:SetText(#pages > 0 and format("%d/%d", i, #pages) or "")
    f.section:SetText(page and (page.title .. "  |cff888888v|r") or "No overview in this guide")
    f.pageBtn:Show()
    f.ovBtn:SetActive(true)
    f.prepBtn:SetActive(false)
    f.bar:Hide()
    f.barEdge:Hide()
    f.banner:Hide()
    f.back:Hide()
    f.ready:Hide()
    self:HideXPPanel()
    for _, row in ipairs(f.rows) do
        row:Hide()
        row.step = nil
    end
    self.rowsShown = 0

    local top = t.top + (t.barH + 4)          -- the bar's place is free in this mode
    f.ovTop = top
    local width = contentWidth(w) - 4
    f.ov:ClearAllPoints()
    f.ov:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 2, top)
    f.ov:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD - SB_GAP, PAD)
    f.ov.child:SetWidth(width)
    f.ov.text:SetWidth(width)
    setFont(f.ov.text, t.textSize)
    color(f.ov.text, "SetTextColor", t.text)
    f.ov.text:SetText(page and self:OverviewText(page, UnitLevel("player")) or "")
    f.ov.child:SetHeight(math.max(1, f.ov.text:GetStringHeight() or 1))
    f.ov:Show()
    self:ScrollOverview(0)
    f.contentBottom = h - PAD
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

function FG:ToggleOverviewMenu()
    local m = self.ovMenu
    if m and m:IsShown() then m:Hide() return end
    self:ShowOverviewMenu()
end

-- The list of pages, next to the guide window.
function FG:ShowOverviewMenu()
    local m = self.ovMenu
    local width = 220
    if not m then
        m = CreateFrame("Frame", "StepwiseOverviewMenu", UIParent, "BackdropTemplate")
        self.ovMenu = m
        m:SetWidth(width)
        m:SetFrameStrata("DIALOG")
        m:SetClampedToScreen(true)
        m:EnableMouse(true)
        m.title = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        m.title:SetPoint("TOPLEFT", PAD + 2, -PAD - 2)
        m.title:SetText("Overview")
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
                color(row.bg, "SetColorTexture", t.back)
            end
        end
        m:Skin()
        tinsert(UISpecialFrames, "StepwiseOverviewMenu")
    end
    local t = T()
    local y = -(PAD + 22)
    local pages = self:OverviewPages()
    for n, p in ipairs(pages) do
        local row = m.rows[n]
        if not row then
            row = CreateFrame("Button", nil, m)
            row:SetSize(width - 2 * PAD, 16)
            row.bg = row:CreateTexture(nil, "BACKGROUND")
            row.bg:SetAllPoints()
            row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.name:SetPoint("LEFT", 2, 0)
            row.name:SetPoint("RIGHT", -2, 0)
            row.name:SetJustifyH("LEFT")
            row.name:SetWordWrap(false)
            row:SetScript("OnEnter", function(r) r.bg:Show() end)
            row:SetScript("OnLeave", function(r) if r.id ~= FG.CDB.ovPage then r.bg:Hide() end end)
            row:SetScript("OnClick", function(r)
                if not FG.ovMode then FG:ToggleOverview() end
                FG:OpenOverviewPage(r.id)
            end)
            m.rows[n] = row
            setFont(row.name, t.smallSize)
            color(row.bg, "SetColorTexture", t.back)
        end
        row.id = p.id
        row.name:SetText(p.title)
        if p.id == self.CDB.ovPage then row.bg:Show() else row.bg:Hide() end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", m, "TOPLEFT", PAD, y)
        row:Show()
        y = y - 16
    end
    for k = #pages + 1, #m.rows do m.rows[k]:Hide() end
    m:SetHeight(-y + PAD)
    m:ClearAllPoints()
    local f = self.frame
    if f and f:IsShown() then
        if (f:GetLeft() or 0) > width + 10 then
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
    for _, p in ipairs({ self.popup, self.prepMenu, self.ovMenu, self.exportFrame, self.optionsFrame }) do
        if p and p.Skin then p:Skin() end
    end
    self:RenderUI()
    if self.prepMenu and self.prepMenu:IsShown() then self:ShowPrepMenu() end
    self:RefreshOptions()
end

-- ---------------------------------------------------------------------------
-- Options window (/sw or the minimap button)
-- ---------------------------------------------------------------------------

local OPT_W = 300

function FG:RefreshOptions()
    local o = self.optionsFrame
    if o and o:IsShown() then o:Refresh() end
end

function FG:ToggleOptions()
    local o = self:CreateOptions()
    if o:IsShown() then
        o:Hide()
    else
        o:Show()
        o:Refresh()
    end
end

local function addonVersion()
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if not get then return "" end
    local ok, v = pcall(get, "Stepwise", "Version")
    return ok and v or ""
end

function FG:CreateOptions()
    if self.optionsFrame then return self.optionsFrame end
    local o = CreateFrame("Frame", "StepwiseOptions", UIParent, "BackdropTemplate")
    self.optionsFrame = o
    o:SetWidth(OPT_W)
    o:SetPoint("CENTER")
    o:SetFrameStrata("DIALOG")
    o:SetClampedToScreen(true)
    o:SetMovable(true)
    o:EnableMouse(true)
    o:RegisterForDrag("LeftButton")
    o:SetScript("OnDragStart", o.StartMoving)
    o:SetScript("OnDragStop", o.StopMovingOrSizing)
    o:Hide()
    o.controls, o.labels, o.buttons = {}, {}, {}

    o.title = o:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    o.title:SetPoint("TOPLEFT", PAD + 2, -10)
    o.title:SetText("Stepwise")
    o.version = o:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    o.version:SetPoint("LEFT", o.title, "RIGHT", 6, 0)
    o.version:SetText(addonVersion())
    o.close = glyphButton(o, "x", function() o:Hide() end)
    o.close:SetPoint("TOPRIGHT", -6, -7)

    local inner = OPT_W - 2 * PAD - 4
    local y = -34
    local function label(text)
        local fs = o:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("TOPLEFT", PAD + 2, y)
        fs:SetText(text)
        o.labels[#o.labels + 1] = fs
        y = y - 15
    end
    local function choice(key, opts, get, set)
        local c = { buttons = {} }
        local gap = 4
        local bw = (inner - gap * (#opts - 1)) / #opts
        for i, opt in ipairs(opts) do
            local b = textButton(o, opt[2], bw, function() set(opt[1]) o:Refresh() end)
            b:SetPoint("TOPLEFT", PAD + 2 + (i - 1) * (bw + gap), y)
            b.value = opt[1]
            c.buttons[i] = b
            o.buttons[#o.buttons + 1] = b
        end
        c.Refresh = function()
            local v = get()
            for _, b in ipairs(c.buttons) do
                b.selected = (b.value == v)
                b:Skin()
            end
        end
        o.controls[key] = c
        y = y - 26
    end
    local function toggle(key, text, get, set)
        local c = CreateFrame("Button", nil, o)
        c:SetSize(inner, 18)
        c:SetPoint("TOPLEFT", PAD + 2, y)
        c.box = checkBox(c)
        c.box:SetPoint("LEFT", 0, 0)
        c.label = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        c.label:SetPoint("LEFT", 22, 0)
        c.label:SetText(text)
        local function flip() set(not get()) o:Refresh() end
        c:SetScript("OnClick", flip)
        c.box:SetScript("OnClick", flip)
        c.Refresh = function() c.box:SetChecked(get()) end
        o.controls[key] = c
        y = y - 21
    end

    label("Style")
    choice("style", { { "classic", "Classic" }, { "modern", "Modern" } },
        function() return FG.DB.ui.style end, function(v) FG:SetStyle(v) end)
    y = y - 4
    label("Guide window")
    toggle("shown", "Show the guide window", function() return FG.CDB.shown end,
        function(v) if (v and true or false) ~= (FG.CDB.shown and true or false) then FG:ToggleUI() end end)
    toggle("compact", "Compact: only the current step", function() return FG.CDB.collapsed end,
        function(v) FG:SetCompact(v) end)
    toggle("locked", "Lock the window (position and size)", function() return FG.DB.ui.locked end,
        function(v)
            FG.DB.ui.locked = v and true or false
            if FG.frame then
                if FG.DB.ui.locked then FG.frame.grip:Hide() else FG.frame.grip:Show() end
            end
        end)
    choice("size", { { "small", "Small" }, { "medium", "Medium" }, { "large", "Large" } },
        function() return not FG.DB.ui.w and FG.DB.ui.size end, function(v) FG:SetWindowSize(v) end)
    label("Guide language")
    local langs = { { "auto", "Game" } }
    for _, l in ipairs(FG.LANGS) do langs[#langs + 1] = { l, FG.LANG_NAMES[l] } end
    choice("lang", langs,
        function() return FG.DB.ui.lang or "auto" end, function(v) FG:SetLang(v) end)
    label("Text size")
    choice("font", { { 0.9, "90%" }, { 1, "100%" }, { 1.15, "115%" }, { 1.3, "130%" } },
        function() return FG.DB.ui.fontScale or 1 end, function(v) FG:SetFontScale(v) end)
    y = y - 4
    label("Overview and XP")
    toggle("talents", "Talent point in chat at each level-up", function() return FG.DB.ui.talentTips end,
        function(v) FG.DB.ui.talentTips = v and true or false end)
    toggle("readyxp", "XP recap line (done, to turn in, to do)", function() return FG.DB.ui.readyXP end,
        function(v) FG.DB.ui.readyXP = v and true or false FG:RenderUI() end)
    y = y - 4
    label("Minimap")
    toggle("minimap", "Show the minimap button", function() return not FG.DB.ui.minimap.hide end,
        function(v) FG:SetMinimapButton(v) end)
    y = y - 4
    label("Waypoints")
    choice("wp", { { "auto", "Auto" }, { "tomtom", "TomTom" }, { "native", "Native" }, { "off", "Off" } },
        function() return FG.CDB.wp end,
        function(v) FG.CDB.wp = v FG:ClearWaypoint() FG.lastCurrent = nil FG:Refresh() end)

    -- footer
    y = y - 6
    o.divider = o:CreateTexture(nil, "BORDER")
    o.divider:SetPoint("TOPLEFT", PAD + 2, y)
    o.divider:SetPoint("TOPRIGHT", -PAD - 2, y)
    o.divider:SetHeight(1)
    y = y - 8
    -- the Overview and the dungeon prep guides are the guide window's two icons, the quest log
    -- check its red line (and /sw check): not repeated here
    local footer = {
        { "Reset position", function()
            FG.CDB.pos = nil
            if FG.frame then
                FG.frame:ClearAllPoints()
                FG.frame:SetPoint("RIGHT", UIParent, "RIGHT", -60, 80)
            end
        end },
    }
    local cols = math.min(2, #footer)
    local fw = (inner - 4 * (cols - 1)) / cols
    for i, b in ipairs(footer) do
        local btn = textButton(o, b[1], fw, b[2])
        btn:SetPoint("TOPLEFT", PAD + 2 + ((i - 1) % 2) * (fw + 4), y - math.floor((i - 1) / 2) * 24)
        o.buttons[#o.buttons + 1] = btn
    end
    y = y - 24 * math.ceil(#footer / 2) + 4 - PAD - 2
    o:SetHeight(-y)

    o.Refresh = function(s)
        for _, c in pairs(s.controls) do c:Refresh() end
    end
    o.Skin = function(s)
        local t = T()
        skinPanel(s)
        setFontFixed(s.title, t.titleSize)
        color(s.title, "SetTextColor", t.title)
        setFontFixed(s.version, t.smallSize)
        color(s.version, "SetTextColor", t.muted)
        s.close:Skin()
        color(s.divider, "SetColorTexture", t.btnEdge)
        for _, fs in ipairs(s.labels) do
            setFontFixed(fs, t.smallSize)
            color(fs, "SetTextColor", t.title)
        end
        for _, c in pairs(s.controls) do
            if c.box then
                c.box:Skin(t.blizzardBoxes and 18 or 12)
                setFontFixed(c.label, t.textSize)
                color(c.label, "SetTextColor", t.text)
            end
        end
        for _, b in ipairs(s.buttons) do b:Skin() end
    end
    o:Skin()
    tinsert(UISpecialFrames, "StepwiseOptions")
    return o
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
    -- the only OnUpdate of the addon, while dragging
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

function FG:ToggleNote(step)
    local n = self.popup
    if n and n:IsShown() and n.kind == "note" and n.stepId == step.id then
        n:Hide()
        return
    end
    self:ShowNote(step)
end

function FG:ShowNote(step)
    local notes = self:StepNotes(step)
    if not notes then return end
    self:ShowPopup("note", step.id, "Note", format("%s  %s", kindLabel(step.k), self:StepText(step)),
        table.concat(notes, "\n\n"))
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
