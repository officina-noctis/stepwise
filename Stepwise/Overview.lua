-- Stepwise: the Overview window. Centred on the screen, with tabs under it: the character's class,
-- its race and the guide hold the Overview's pages, Settings the options. The book button and
-- /sw overview open the class tab; the minimap button and /sw open Settings.
-- A page with level rows (talents, training, the route) shows them as a timeline: done, now, to
-- come; the rest of its text goes in a column beside it.
local _, ns = ...
local FG = ns.FG
local U = FG.UI
local T, color, setFont, setFontFixed = U.T, U.color, U.setFont, U.setFontFixed
local skinPanel, glyphButton, textButton, checkBox = U.skinPanel, U.glyphButton, U.textButton, U.checkBox
local WHITE = U.WHITE
local format = string.format
local tinsert = table.insert

local OW, OH = 720, 470          -- the window, tabs not counted
local PADX = 18                  -- left and right margin of the content
local HEAD_H = 40                -- header: name, class, race and level
local CHIP_H = 22                -- a page button
local TAB_H = 24
local SB_W = 4                   -- scroll bar
local CONTENT_W = OW - 2 * PADX - SB_W - 8
local ASIDE_W = 236              -- the text beside a timeline
local LV_W = 50                  -- the timeline's level column
local MARK_W = 16                -- its marker column
local ROUND = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"

FG.OVERVIEW_TABS = { "class", "race", "guide", "help", "settings" }

-- timeline colours of each style: done, now, still to come, a respec
local TIMELINE = {
    classic = { done = { 0.62, 0.49, 0.25 }, now = { 1, 0.82, 0 }, todo = { 0.40, 0.33, 0.22 }, respec = { 1, 0.6, 0.2 } },
    modern = { done = { 0.18, 0.44, 0.75 }, now = { 0.31, 0.63, 1 }, todo = { 0.23, 0.25, 0.31 }, respec = { 1, 0.6, 0.2 } },
}
local function TL()
    return TIMELINE[FG.DB and FG.DB.ui and FG.DB.ui.style] or TIMELINE.classic
end

local function hex(c)
    return format("%02x%02x%02x", c[1] * 255, c[2] * 255, c[3] * 255)
end

local function plain(s)
    return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function addonVersion()
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if not get then return "" end
    local ok, v = pcall(get, "Stepwise", "Version")
    return ok and v or ""
end

local function tabName(id)
    if id == "class" then return (UnitClass("player")) or "Class" end
    if id == "race" then return (UnitRace("player")) or "Race" end
    if id == "guide" then return "Guide" end
    if id == "help" then return "Help" end
    return "Settings"
end

-- ---------------------------------------------------------------------------
-- Opening and closing
-- ---------------------------------------------------------------------------

-- The window is open; pagesOnly: on one of the Overview's tabs, not Help or Settings.
function FG:OverviewShown(pagesOnly)
    local w = self.ovWindow
    if not (w and w:IsShown()) then return false end
    if pagesOnly then
        local tab = self.CDB.ovTab or "class"
        return tab ~= "settings" and tab ~= "help"
    end
    return true
end

function FG:OverviewTabPages(tab)
    local out = {}
    for _, p in ipairs(self:OverviewPages()) do
        if p.group == tab then out[#out + 1] = p end
    end
    return out
end

function FG:ShowOverview(tab, pageId)
    local w = self:CreateOverviewWindow()
    tab = tab or "class"
    self.CDB.ovTab = tab
    if pageId then
        self.CDB.ovTabPage = self.CDB.ovTabPage or {}
        self.CDB.ovTabPage[tab] = pageId
    end
    w:Show()
    self.ovKey = nil
    self:RenderOverviewWindow()
    if self.frame then self.frame.ovBtn:SetActive(self:OverviewShown(true)) end
end

function FG:HideOverview()
    if self.ovWindow then self.ovWindow:Hide() end
    if self.frame then self.frame.ovBtn:SetActive(false) end
end

-- /sw overview [page], the book button: the class tab, or the page named; again to close.
function FG:ToggleOverview(page)
    if page then
        local want = page:lower()
        for _, p in ipairs(self:OverviewPages()) do
            if p.id == want or p.id:find(want, 1, true) or p.title:lower():find(want, 1, true) then
                return self:ShowOverview(p.group, p.id)
            end
        end
    end
    if self:OverviewShown(true) then return self:HideOverview() end
    self:ShowOverview("class")
end

-- /sw help, the guide window's "?": the Help tab; again to close.
function FG:ToggleHelp()
    if self:OverviewShown() and self.CDB.ovTab == "help" then return self:HideOverview() end
    self:ShowOverview("help")
end

-- /sw, the minimap button: the Settings tab; again to close.
function FG:ToggleOptions()
    if self:OverviewShown() and self.CDB.ovTab == "settings" then return self:HideOverview() end
    self:ShowOverview("settings")
end

function FG:OpenOverviewPage(id)
    for _, p in ipairs(self:OverviewPages()) do
        if p.id == id then return self:ShowOverview(p.group, id) end
    end
end

function FG:RefreshOptions()
    local o = self.optionsFrame
    if o and o:IsShown() and self:OverviewShown() then o:Refresh() end
end

function FG:ScrollOverviewWindow(dy)
    local w = self.ovWindow
    if not w then return end
    w.pos = math.max(0, math.min(w.range or 0, (w.pos or 0) + dy))
    w.scroll:SetVerticalScroll(w.pos)
    local view = w.view or 1
    local total = view + (w.range or 0)
    if (w.range or 0) <= 0 then
        w.sbTrack:Hide()
        w.sbThumb:Hide()
        return
    end
    local th = math.max(16, view * view / total)
    w.sbThumb:SetHeight(th)
    w.sbThumb:ClearAllPoints()
    w.sbThumb:SetPoint("TOP", w.sbTrack, "TOP", 0, -(view - th) * (w.pos / w.range))
    w.sbTrack:Show()
    w.sbThumb:Show()
end

-- ---------------------------------------------------------------------------
-- The window
-- ---------------------------------------------------------------------------

local function newTab(w, id)
    local b = CreateFrame("Button", nil, w)
    b.id = id
    b:SetHeight(TAB_H)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.edgeL = b:CreateTexture(nil, "BORDER")
    b.edgeL:SetPoint("TOPLEFT", 0, 0)
    b.edgeL:SetPoint("BOTTOMLEFT", 0, 0)
    b.edgeL:SetWidth(1)
    b.edgeR = b:CreateTexture(nil, "BORDER")
    b.edgeR:SetPoint("TOPRIGHT", 0, 0)
    b.edgeR:SetPoint("BOTTOMRIGHT", 0, 0)
    b.edgeR:SetWidth(1)
    b.edgeB = b:CreateTexture(nil, "BORDER")
    b.edgeB:SetPoint("BOTTOMLEFT", 0, 0)
    b.edgeB:SetPoint("BOTTOMRIGHT", 0, 0)
    b.edgeB:SetHeight(1)
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.label:SetPoint("CENTER", 0, 1)
    b:SetScript("OnClick", function(s) FG:ShowOverview(s.id) end)
    b:SetScript("OnEnter", function(s) s.hover = true s:Skin() end)
    b:SetScript("OnLeave", function(s) s.hover = false s:Skin() end)
    b.Skin = function(s)
        local t = T()
        local edge = t.headerLine or t.border
        color(s.bg, "SetColorTexture", s.selected and { t.bg[1], t.bg[2], t.bg[3], 1 } or (s.hover and t.btnHover or t.btnBg))
        for _, e in ipairs({ s.edgeL, s.edgeR, s.edgeB }) do color(e, "SetColorTexture", edge) end
        setFontFixed(s.label, t.textSize)
        color(s.label, "SetTextColor", s.selected and t.title or t.muted)
        local tw = s.label:GetStringWidth() or (#(s.label:GetText() or "") * 6)
        s:SetWidth(math.max(64, math.floor(tw + 28)))
    end
    return b
end

-- A row of the timeline: level, marker on a vertical line, text.
local function newTimelineRow(parent)
    local r = CreateFrame("Frame", nil, parent)
    r.hl = r:CreateTexture(nil, "BACKGROUND")
    r.up = r:CreateTexture(nil, "BORDER")
    r.down = r:CreateTexture(nil, "BORDER")
    r.mark = r:CreateTexture(nil, "ARTWORK", nil, 0)
    r.hole = r:CreateTexture(nil, "ARTWORK", nil, 1)
    r.lv = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.lv:SetJustifyH("LEFT")
    r.lv:SetPoint("TOPLEFT", 0, -6)
    r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.text:SetJustifyH("LEFT")
    r.text:SetJustifyV("TOP")
    r.text:SetPoint("TOPLEFT", LV_W + MARK_W + 10, -6)
    return r
end

function FG:CreateOverviewWindow()
    if self.ovWindow then return self.ovWindow end
    local w = CreateFrame("Frame", "StepwiseOverview", UIParent, "BackdropTemplate")
    self.ovWindow = w
    w:SetSize(OW, OH)
    w:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
    w:SetFrameStrata("DIALOG")
    w:SetToplevel(true)
    w:SetClampedToScreen(true)
    w:SetMovable(true)
    w:EnableMouse(true)
    w:RegisterForDrag("LeftButton")
    w:SetScript("OnDragStart", w.StartMoving)
    w:SetScript("OnDragStop", w.StopMovingOrSizing)
    w:Hide()
    w:SetScript("OnHide", function() if FG.frame then FG.frame.ovBtn:SetActive(false) end end)
    tinsert(UISpecialFrames, "StepwiseOverview")

    w.header = w:CreateTexture(nil, "BORDER")
    w.header:SetPoint("TOPLEFT", 4, -4)
    w.header:SetPoint("TOPRIGHT", -4, -4)
    w.header:SetHeight(HEAD_H - 4)
    w.headerLine = w:CreateTexture(nil, "BORDER")
    w.headerLine:SetPoint("TOPLEFT", 4, -HEAD_H)
    w.headerLine:SetPoint("TOPRIGHT", -4, -HEAD_H)
    w.headerLine:SetHeight(1)
    w.title = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    w.title:SetPoint("LEFT", w, "TOPLEFT", PADX, -HEAD_H / 2 - 1)
    w.title:SetText("Stepwise")
    w.sub = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    w.sub:SetPoint("LEFT", w.title, "RIGHT", 10, 0)
    w.close = glyphButton(w, "x", function() FG:HideOverview() end, { "Close", "Esc closes it too." })
    w.close:SetPoint("TOPRIGHT", -10, -12)

    w.chips = {}
    w.scroll = CreateFrame("ScrollFrame", nil, w)
    w.child = CreateFrame("Frame", nil, w.scroll)
    w.child:SetSize(CONTENT_W, 1)
    w.scroll:SetScrollChild(w.child)
    w.scroll:EnableMouseWheel(true)
    w.scroll:SetScript("OnMouseWheel", function(_, delta) FG:ScrollOverviewWindow(-delta * 40) end)
    w.text = w.child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.text:SetJustifyH("LEFT")
    w.text:SetJustifyV("TOP")
    if w.text.SetSpacing then w.text:SetSpacing(3) end
    w.trows = {}
    w.sbTrack = w:CreateTexture(nil, "ARTWORK")
    w.sbTrack:SetWidth(SB_W)
    w.sbThumb = w:CreateTexture(nil, "OVERLAY")
    w.sbThumb:SetWidth(SB_W)

    w.settings = self:CreateSettings(w)
    w.settings:SetPoint("TOPLEFT", w, "TOPLEFT", PADX, -HEAD_H - 16)
    self.optionsFrame = w.settings

    w.tabs = {}
    for _, id in ipairs(FG.OVERVIEW_TABS) do
        w.tabs[id] = newTab(w, id)
        w.tabs[id].label:SetText(tabName(id))
    end

    w.Skin = function(s)
        local t = T()
        skinPanel(s)
        if t.header then
            color(s.header, "SetColorTexture", t.header)
            color(s.headerLine, "SetColorTexture", t.headerLine)
            s.header:Show()
        else
            color(s.headerLine, "SetColorTexture", t.border)
            s.header:Hide()
        end
        setFontFixed(s.title, t.titleSize + 2)
        color(s.title, "SetTextColor", t.title)
        setFontFixed(s.sub, t.smallSize + 1)
        color(s.sub, "SetTextColor", t.muted)
        s.close:Skin()
        color(s.sbTrack, "SetColorTexture", { t.muted[1], t.muted[2], t.muted[3], 0.15 })
        color(s.sbThumb, "SetColorTexture", { t.muted[1], t.muted[2], t.muted[3], 0.6 })
        for _, b in ipairs(s.chips) do b:Skin() end
        for _, b in pairs(s.tabs) do b:Skin() end
        s.settings:Skin()
        FG.ovKey = nil
        if s:IsShown() then FG:RenderOverviewWindow() end
    end
    w:Skin()
    return w
end

-- The tabs under the window: the Overview's on the left, Help and Settings on the right.
function FG:LayoutOverviewTabs(tab)
    local w = self.ovWindow
    local x = 14
    for _, id in ipairs(FG.OVERVIEW_TABS) do
        local b = w.tabs[id]
        b.label:SetText(tabName(id))
        b.selected = (id == tab)
        local has = id == "settings" or #self:OverviewTabPages(id) > 0
        b:Skin()
        b:ClearAllPoints()
        if not has then
            b:Hide()
        elseif id == "settings" then
            b:SetPoint("TOPRIGHT", w, "BOTTOMRIGHT", -14, 4)
            b:Show()
        elseif id == "help" then
            b:SetPoint("TOPRIGHT", w.tabs.settings, "TOPLEFT", -4, 0)
            b:Show()
        else
            b:SetPoint("TOPLEFT", w, "BOTTOMLEFT", x, 4)
            b:Show()
            x = x + (b:GetWidth() or 64) + 4
        end
    end
end

-- The page buttons of a tab, left to right, on as many rows as they need. Returns their height.
function FG:LayoutOverviewChips(pages, current)
    local w = self.ovWindow
    local x, y = 0, 0
    for i, p in ipairs(pages) do
        local b = w.chips[i]
        if not b then
            b = textButton(w, p.title, 80, function(s) FG:ShowOverview(FG.CDB.ovTab, s.id) end)
            w.chips[i] = b
        end
        b.id = p.id
        b.label:SetText(p.title)
        b.selected = (p.id == current)
        b:Skin()
        local bw = math.floor((b.label:GetStringWidth() or (#p.title * 6)) + 22)
        if x > 0 and x + bw > CONTENT_W then
            x, y = 0, y + CHIP_H + 4
        end
        b:SetSize(bw, CHIP_H)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", w, "TOPLEFT", PADX + x, -HEAD_H - 10 - y)
        b:Show()
        x = x + bw + 5
    end
    for i = #pages + 1, #w.chips do w.chips[i]:Hide() end
    return y + CHIP_H
end

-- The page: level rows as a timeline, the other lines as text (beside it, or alone).
function FG:RenderOverviewPage(page, level, top)
    local w = self.ovWindow
    local t, tl = T(), TL()
    local rows, texts, blank = {}, {}, true
    for i, l in ipairs(page.lines) do
        local nextLine = page.lines[i + 1]
        if l.lv then
            rows[#rows + 1] = l
        elseif nextLine and nextLine.lv and l.en:find("^|cff999999") then
            -- a table's head: the timeline doesn't need it
        elseif l.en == "" then
            if not blank then texts[#texts + 1] = "" end
            blank = true
        else
            texts[#texts + 1] = l.en
            blank = false
        end
    end
    while texts[#texts] == "" do texts[#texts] = nil end
    local hasText = #texts > 0
    local colW = (#rows > 0 and hasText) and (CONTENT_W - ASIDE_W - 28) or CONTENT_W

    -- the timeline
    local y = 0
    local size = t.textSize + 2
    for i, l in ipairs(rows) do
        local r = w.trows[i]
        if not r then
            r = newTimelineRow(w.child)
            w.trows[i] = r
        end
        local lvText, rest = l.en:match("^|c%x%x%x%x%x%x%x%x(.-)|r%s+(.*)$")
        if not lvText then lvText, rest = "", l.en end
        local state = level > l.lv[2] and "done" or (level >= l.lv[1] and "now" or "todo")
        local respec = rest:lower():find("^respec") ~= nil
        setFont(r.lv, size)
        setFont(r.text, size)
        r.text:SetWidth(colW - LV_W - MARK_W - 10)
        r.lv:SetText(lvText)
        if state == "done" then
            r.text:SetText(plain(rest))
            color(r.lv, "SetTextColor", t.muted)
            color(r.text, "SetTextColor", t.muted)
        elseif state == "now" then
            r.text:SetText(rest)
            color(r.lv, "SetTextColor", t.title)
            color(r.text, "SetTextColor", t.title)
        else
            r.text:SetText(rest)
            color(r.lv, "SetTextColor", respec and tl.respec or t.text)
            color(r.text, "SetTextColor", t.text)
        end
        local rh = math.max(r.text:GetStringHeight() or 12, size) + 12
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", w.child, "TOPLEFT", 0, -y)
        r:SetSize(colW, rh)
        -- the line through the markers and the marker of the row's state
        local cx, cy = LV_W + MARK_W / 2, 6 + size / 2
        r.up:ClearAllPoints()
        r.up:SetPoint("TOP", r, "TOPLEFT", cx, 0)
        r.up:SetSize(2, cy)
        color(r.up, "SetColorTexture", state == "todo" and tl.todo or tl.done)
        if i > 1 then r.up:Show() else r.up:Hide() end
        r.down:ClearAllPoints()
        r.down:SetPoint("TOP", r, "TOPLEFT", cx, -cy)
        r.down:SetSize(2, rh - cy)
        color(r.down, "SetColorTexture", state == "done" and tl.done or tl.todo)
        if i < #rows then r.down:Show() else r.down:Hide() end
        local markSize, markColor, holeSize = 8, tl.done, nil
        if state == "now" then
            markSize, markColor, holeSize = 14, tl.now, 8
        elseif state == "todo" then
            markSize, markColor, holeSize = 10, tl.todo, 6
        end
        if respec and state ~= "done" then markSize, markColor, holeSize = 10, tl.respec, nil end
        r.mark:SetTexture(respec and WHITE or ROUND)
        if r.mark.SetRotation then r.mark:SetRotation(respec and math.pi / 4 or 0) end
        r.mark:ClearAllPoints()
        r.mark:SetPoint("CENTER", r, "TOPLEFT", cx, -cy)
        r.mark:SetSize(markSize, markSize)
        color(r.mark, "SetVertexColor", markColor)
        r.hole:SetTexture(ROUND)
        r.hole:ClearAllPoints()
        r.hole:SetPoint("CENTER", r, "TOPLEFT", cx, -cy)
        if holeSize then
            r.hole:SetSize(holeSize, holeSize)
            r.hole:SetVertexColor(t.bg[1], t.bg[2], t.bg[3], 1)
            r.hole:Show()
        else
            r.hole:Hide()
        end
        r.hl:ClearAllPoints()
        r.hl:SetPoint("TOPLEFT", r, "TOPLEFT", LV_W + MARK_W + 4, -2)
        r.hl:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 2)
        color(r.hl, "SetColorTexture", t.current)
        if state == "now" then r.hl:Show() else r.hl:Hide() end
        r:Show()
        y = y + rh
    end
    for i = #rows + 1, #w.trows do w.trows[i]:Hide() end

    -- the text: beside the timeline, or the whole width
    local textH = 0
    w.text:ClearAllPoints()
    if hasText then
        setFont(w.text, size)
        color(w.text, "SetTextColor", t.text)
        local tx = #rows > 0 and (colW + 28) or 0
        w.text:SetPoint("TOPLEFT", w.child, "TOPLEFT", tx, -4)
        w.text:SetWidth(#rows > 0 and ASIDE_W or CONTENT_W)
        w.text:SetText(table.concat(texts, "\n"))
        textH = (w.text:GetStringHeight() or 0) + 8
        w.text:Show()
    else
        w.text:SetText("")
        w.text:Hide()
    end

    local height = math.max(y, textH, 1)
    w.child:SetHeight(height)
    w.scroll:ClearAllPoints()
    w.scroll:SetPoint("TOPLEFT", w, "TOPLEFT", PADX, top)
    w.scroll:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", -PADX - SB_W - 8, 14)
    w.view = OH + top - 14
    w.range = math.max(0, height - w.view)
    w.sbTrack:ClearAllPoints()
    w.sbTrack:SetPoint("TOPRIGHT", w, "TOPRIGHT", -PADX + 4, top)
    w.sbTrack:SetHeight(w.view)
    w.pos = 0
    self:ScrollOverviewWindow(0)
end

function FG:RenderOverviewWindow()
    local w = self.ovWindow
    if not (w and w:IsShown()) then return end
    local tab = self.CDB.ovTab or "class"
    local pages = tab ~= "settings" and self:OverviewTabPages(tab) or nil
    if pages and #pages == 0 then
        -- a tab with nothing for this character: the first one that has pages
        for _, id in ipairs(FG.OVERVIEW_TABS) do
            if id ~= "settings" and id ~= "help" and #self:OverviewTabPages(id) > 0 then tab = id break end
        end
        self.CDB.ovTab = tab
        pages = self:OverviewTabPages(tab)
    end
    local page
    if pages then
        self.CDB.ovTabPage = self.CDB.ovTabPage or {}
        local want = self.CDB.ovTabPage[tab]
        for _, p in ipairs(pages) do if p.id == want then page = p end end
        page = page or pages[1]
        self.CDB.ovTabPage[tab] = page and page.id
        self.CDB.ovPage = page and page.id
    end
    local level = UnitLevel("player") or 1
    local key = table.concat({ tab, page and page.id or "", level, self:Lang(), self.classToken or "",
        self.raceToken or "", self.DB.ui.style or "", tostring(self.DB.ui.fontScale or 1) }, "/")
    if key == self.ovKey then return end
    self.ovKey = key

    local t = T()
    w.sub:SetText(format("%s · %s · |cff%slevel %d|r", (UnitClass("player")) or "", (UnitRace("player")) or "",
        hex(t.muted), level))
    self:LayoutOverviewTabs(tab)
    if tab == "settings" then
        for _, b in ipairs(w.chips) do b:Hide() end
        w.scroll:Hide()
        w.sbTrack:Hide()
        w.sbThumb:Hide()
        w.settings:Show()
        w.settings:Refresh()
        return
    end
    w.settings:Hide()
    w.scroll:Show()
    local chipsH = self:LayoutOverviewChips(pages, page and page.id)
    self:RenderOverviewPage(page, level, -HEAD_H - 10 - chipsH - 14)
end

-- ---------------------------------------------------------------------------
-- Settings tab: the options, in two columns
-- ---------------------------------------------------------------------------

function FG:CreateSettings(parent)
    local width = OW - 2 * PADX
    local o = CreateFrame("Frame", "StepwiseOptions", parent)
    o:SetSize(width, OH - HEAD_H - 30)
    o.controls, o.labels, o.buttons = {}, {}, {}
    local GAP = 32
    local colW = (width - GAP) / 2
    local x, y = 0, 0
    local function column(n)
        x, y = (n - 1) * (colW + GAP), 0
    end
    local function label(text)
        local fs = o:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("TOPLEFT", x, y)
        fs:SetText(text)
        o.labels[#o.labels + 1] = fs
        y = y - 16
    end
    local function choice(key, opts, get, set)
        local c = { buttons = {} }
        local gap = 4
        local bw = (colW - gap * (#opts - 1)) / #opts
        for i, opt in ipairs(opts) do
            local b = textButton(o, opt[2], bw, function() set(opt[1]) o:Refresh() end)
            b:SetPoint("TOPLEFT", x + (i - 1) * (bw + gap), y)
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
        y = y - 30
    end
    local function toggle(key, text, get, set)
        local c = CreateFrame("Button", nil, o)
        c:SetSize(colW, 18)
        c:SetPoint("TOPLEFT", x, y)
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
        y = y - 22
    end

    column(1)
    label("Style")
    choice("style", { { "classic", "Classic" }, { "modern", "Modern" } },
        function() return FG.DB.ui.style end, function(v) FG:SetStyle(v) end)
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
    y = y - 2
    choice("size", { { "small", "Small" }, { "medium", "Medium" }, { "large", "Large" } },
        function() return not FG.DB.ui.w and FG.DB.ui.size end, function(v) FG:SetWindowSize(v) end)
    label("Guide language")
    local langs = { { "auto", "Game" } }
    for _, l in ipairs(FG.LANGS) do langs[#langs + 1] = { l, FG.LANG_NAMES[l] } end
    choice("lang", langs, function() return FG.DB.ui.lang or "auto" end, function(v) FG:SetLang(v) end)
    label("Text size")
    choice("font", { { 0.9, "90%" }, { 1, "100%" }, { 1.15, "115%" }, { 1.3, "130%" } },
        function() return FG.DB.ui.fontScale or 1 end, function(v) FG:SetFontScale(v) end)

    column(2)
    label("Overview and XP")
    toggle("talents", "Talent point in chat at each level-up", function() return FG.DB.ui.talentTips end,
        function(v) FG.DB.ui.talentTips = v and true or false end)
    toggle("readyxp", "XP recap line (done, to turn in, to do)", function() return FG.DB.ui.readyXP end,
        function(v) FG.DB.ui.readyXP = v and true or false FG:RenderUI() end)
    y = y - 8
    label("Minimap")
    toggle("minimap", "Show the minimap button", function() return not FG.DB.ui.minimap.hide end,
        function(v) FG:SetMinimapButton(v) end)
    y = y - 8
    label("Waypoints")
    choice("wp", { { "auto", "Auto" }, { "tomtom", "TomTom" }, { "native", "Native" }, { "off", "Off" } },
        function() return FG.CDB.wp end,
        function(v) FG.CDB.wp = v FG:ClearWaypoint() FG.lastCurrent = nil FG:Refresh() end)
    y = y - 4
    o.divider = o:CreateTexture(nil, "BORDER")
    o.divider:SetPoint("TOPLEFT", x, y)
    o.divider:SetSize(colW, 1)
    y = y - 12
    -- the Overview and the dungeon prep guides are the guide window's two icons, the quest log
    -- check its red line (and /sw check): not repeated here
    local reset = textButton(o, "Reset position", (colW - 4) / 2, function()
        FG.CDB.pos = nil
        if FG.frame then
            FG.frame:ClearAllPoints()
            FG.frame:SetPoint("RIGHT", UIParent, "RIGHT", -60, 80)
        end
    end)
    reset:SetPoint("TOPLEFT", x, y)
    o.buttons[#o.buttons + 1] = reset
    o.version = o:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    o.version:SetPoint("TOPLEFT", x, y - 34)
    o.version:SetText(format("Stepwise %s", addonVersion()))

    o.Refresh = function(s)
        for _, c in pairs(s.controls) do c:Refresh() end
    end
    o.Skin = function(s)
        local t = T()
        color(s.divider, "SetColorTexture", t.btnEdge)
        setFontFixed(s.version, t.smallSize)
        color(s.version, "SetTextColor", t.muted)
        for _, fs in ipairs(s.labels) do
            setFontFixed(fs, t.smallSize + 1)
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
    o:Hide()
    return o
end
