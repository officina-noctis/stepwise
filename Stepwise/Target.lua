-- Stepwise: targeting the mobs of a Do step. A click on a step with mobs still to kill (or that
-- drop what it still needs) targets the nearest of them, besides setting the waypoint as on any row.
-- Targeting needs secure buttons: the game lets an addon change them only out of combat. So the
-- buttons sit on UIParent over the rows, placed out of combat, and in combat the guide keeps its
-- rows still.
local _, ns = ...
local FG = ns.FG
local Data = ns.Data
local format = string.format

local MAX_NAMES = 10            -- names one button tries, in order
local LANG = { deDE = "de", frFR = "fr" }

-- The name the client shows for an NPC: learned in game, else the guide's data in the client's
-- language, else English.
function FG:NpcName(id)
    local loc = GetLocale()
    local learned = self.DB and self.DB.npcNames and self.DB.npcNames[loc]
    if learned and learned[id] then return learned[id] end
    local names = Data.npcNames or {}
    local lang = LANG[loc]
    return (lang and names[lang] and names[lang][id]) or (names.en and names.en[id])
end

-- Names of the mobs a Do step still needs, in objective order; nil when there are none.
function FG:StepTargets(step)
    if not step or step.k ~= "C" or not step.q then return nil end
    local out, seen = {}, {}
    for _, key in ipairs(step.q) do
        local q = Data.quests[key]
        if q and q.tg and self:QuestState(key) == 1 then
            local mine = step.obj and step.obj[key]
            local only
            if mine then
                only = {}
                for _, n in ipairs(mine) do only[n] = true end
            end
            local open = self:OpenObjectives(step, key)
            for n, ids in ipairs(q.tg) do
                if (not only or only[n]) and (not open or open[n]) then
                    for _, id in ipairs(ids) do
                        local name = self:NpcName(id)
                        if name and not seen[name] and #out < MAX_NAMES then
                            seen[name] = true
                            out[#out + 1] = name
                        end
                    end
                end
            end
        end
    end
    return #out > 0 and out or nil
end

-- The macro: the first name found alive wins; a later name is tried only while there's no target,
-- or a dead one.
function FG:TargetMacro(names)
    local lines = { "/cleartarget" }
    for i, name in ipairs(names) do
        lines[#lines + 1] = format(i == 1 and "/targetexact %s" or "/targetexact [noexists][dead] %s", name)
    end
    lines[#lines + 1] = "/cleartarget [dead]"
    return table.concat(lines, "\n")
end

local function newSecureButton(name)
    local b = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate")
    -- the click fires on press or release, whichever the game's key-down setting uses
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetAttribute("type1", "macro")
    return b
end

local pool = {}

-- The row's own click, after the secure one: left, the waypoint; right, done or not done. A mouse
-- click comes down and up: only the release counts.
local function overlayPostClick(b, button, down)
    if down or type(b.row) ~= "table" or b.row.step ~= b.step or not FG.RowOnClick then return end
    FG.RowOnClick(b.row, button)
end

local function overlayEnter(b)
    if type(b.row) == "table" and FG.RowOnEnter then FG.RowOnEnter(b.row) end
end

local function overlayLeave()
    if FG.RowOnLeave then FG.RowOnLeave() else GameTooltip:Hide() end
end

local function overlay(i)
    local b = pool[i]
    if b then return b end
    b = newSecureButton("StepwiseTarget" .. i)
    b:SetScript("PostClick", overlayPostClick)
    b:SetScript("OnEnter", overlayEnter)
    b:SetScript("OnLeave", overlayLeave)
    b:Hide()
    pool[i] = b
    return b
end
FG.targetPool = pool

-- In combat with secure buttons out: the guide keeps its rows still (UI.lua) and can't be
-- dragged or resized, so every button stays over its step.
function FG:TargetsLocked()
    if not InCombatLockdown() then return false end
    for _, b in ipairs(pool) do
        if b:IsShown() then return true end
    end
    return false
end

-- Lay a secure button over each shown row with mobs to target.
function FG:PlaceTargets()
    if InCombatLockdown() then
        self.targetsDirty = true
        return
    end
    self.targetsDirty = nil
    self:HookTargetFrame()
    local f = self.frame
    local used = 0
    if f and f:IsShown() and not self.targetsMoving then
        local ui = UIParent:GetEffectiveScale()
        for _, row in ipairs(f.rows) do
            local s = row:GetEffectiveScale() / ui
            if row:IsShown() and row.step and type(row.tgtNames) == "table" then
                -- the row from its left edge to the "i", which keeps its own click
                local x, y, h, w = row:GetLeft(), row:GetTop(), row.rowH, row.clickW
                if x and y and type(h) == "number" and type(w) == "number" then
                    used = used + 1
                    local b = overlay(used)
                    b:SetAttribute("macrotext1", self:TargetMacro(row.tgtNames))
                    b:SetFrameStrata(f:GetFrameStrata())
                    b:SetFrameLevel((row:GetFrameLevel() or 1) + 20)
                    b:ClearAllPoints()
                    b:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x * s, y * s)
                    b:SetSize(w * s, h * s)
                    b.row, b.step, b.names, b.x, b.y = row, row.step, row.tgtNames, x, y
                    b:Show()
                end
            end
        end
    end
    for i = used + 1, #pool do
        pool[i]:Hide()
        pool[i].row, pool[i].step, pool[i].names = nil, nil, nil
    end
end

-- The window moves: the buttons wait for it to stop (out of combat), then follow it.
function FG:HookTargetFrame()
    local f = self.frame
    if not f or f.targetHooked then return end
    f.targetHooked = true
    f:HookScript("OnDragStart", function()
        if InCombatLockdown() then return end
        FG.targetsMoving = true
        FG:PlaceTargets()
    end)
    f:HookScript("OnDragStop", function()
        FG.targetsMoving = nil
        FG:PlaceTargets()
    end)
    f:HookScript("OnHide", function() FG:PlaceTargets() end)
end

-- Names in the client's language: the guide has English, German and French ones; the others (and
-- names the server changed) are learned from the mobs you see.
local function learn(unit)
    local en = Data.npcNames and Data.npcNames.en
    if not en then return end
    local ok, guid = pcall(UnitGUID, unit)
    if not ok or type(guid) ~= "string" then return end
    local kind, _, _, _, _, id = strsplit("-", guid)
    id = tonumber(id)
    if (kind ~= "Creature" and kind ~= "Vehicle") or not id or not en[id] then return end
    local ok2, name = pcall(UnitName, unit)
    if not ok2 or type(name) ~= "string" or name == "" or name == FG:NpcName(id) then return end
    local loc = GetLocale()
    FG.DB.npcNames = FG.DB.npcNames or {}
    FG.DB.npcNames[loc] = FG.DB.npcNames[loc] or {}
    FG.DB.npcNames[loc][id] = name
    if FG.ready and FG.RenderUI then FG:RenderUI() end
end

local events = CreateFrame("Frame")
FG.targetEvents = events
events:SetScript("OnEvent", function(_, event, unit)
    if not FG.ready or not FG.DB then return end
    if event == "PLAYER_REGEN_ENABLED" then
        -- the rows held still during the fight move now, and the buttons follow them
        if FG.targetsDirty then
            if FG.RenderUI then FG:RenderUI() else FG:PlaceTargets() end
        end
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        learn("mouseover")
    elseif event == "PLAYER_TARGET_CHANGED" then
        learn("target")
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        learn(unit)
    elseif event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then
        FG:PlaceTargets()
    end
end)
for _, ev in ipairs({ "PLAYER_REGEN_ENABLED", "UPDATE_MOUSEOVER_UNIT", "PLAYER_TARGET_CHANGED",
                      "NAME_PLATE_UNIT_ADDED", "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED" }) do
    pcall(events.RegisterEvent, events, ev)
end
