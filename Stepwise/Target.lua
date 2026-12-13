-- Stepwise: targeting the mobs of a Do step. A step with mobs still to kill (or that drop what it
-- still needs) shows a target mark in the guide; a click on it targets the nearest of them. A key
-- binding (Key Bindings > Stepwise) does the same for the current step.
-- Targeting needs secure buttons: the game lets an addon change them only out of combat. So the
-- buttons sit on UIParent over the marks, placed out of combat, and in combat the guide keeps its
-- rows still. A mark whose button no longer lies over it (the window hidden or collapsed in a
-- fight) fades until the fight is over.
local _, ns = ...
local FG = ns.FG
local Data = ns.Data
local format = string.format

local MAX_NAMES = 10            -- names one button tries, in order
local LANG = { deDE = "de", frFR = "fr" }

BINDING_HEADER_STEPWISE = "Stepwise"
_G["BINDING_NAME_CLICK StepwiseTargetCurrent:LeftButton"] = "Target the mobs of the current step"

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

-- The mobs of the current step, or of the first step after it that has some.
function FG:CurrentTargets()
    local ch = self:Chapter()
    local cur = self:CurrentStep(ch)
    if not cur then return nil end
    local started = false
    for _, step in ipairs(ch.steps) do
        if step == cur then started = true end
        if started and self:IsVisible(step) and not self:IsDone(step) then
            local names = self:StepTargets(step)
            if names then return names, step end
        end
    end
    return nil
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
    b:SetAttribute("macrotext1", "")
    return b
end

-- the key binding's button: never shown, the binding clicks it
local current = newSecureButton("StepwiseTargetCurrent")
current:Hide()

local pool = {}

local function overlayEnter(b)
    if type(b.names) ~= "table" then return end
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Target")
    GameTooltip:AddLine(table.concat(b.names, ", "), 1, 1, 1, true)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: the nearest one alive. A key can do it for the current step: Key Bindings, under Stepwise.",
        0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

local function overlayLeave()
    GameTooltip:Hide()
end

local function overlay(i)
    local b = pool[i]
    if b then return b end
    b = newSecureButton("StepwiseTarget" .. i)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints()
    b.hl:SetColorTexture(1, 1, 1, 0.2)
    b:SetScript("OnEnter", overlayEnter)
    b:SetScript("OnLeave", overlayLeave)
    b:Hide()
    pool[i] = b
    return b
end

-- In combat with target buttons out: the guide keeps its rows still (UI.lua) and can't be
-- dragged or resized, so every button stays over its step.
function FG:TargetsLocked()
    if not InCombatLockdown() then return false end
    for _, b in ipairs(pool) do
        if b:IsShown() then return true end
    end
    return false
end

local function near(a, b) return a and b and math.abs(a - b) < 1 end

-- Fade the marks with no button over them (in combat, after the list or the window moved).
function FG:MarkTargets()
    local f = self.frame
    if not f then return end
    for _, row in ipairs(f.rows) do
        if type(row.tgtNames) == "table" and row.tgt:IsShown() then
            local cx, cy = row.tgt:GetCenter()
            local ok = false
            for _, b in ipairs(pool) do
                if b:IsShown() and b.step == row.step and near(b.cx, cx) and near(b.cy, cy) then ok = true break end
            end
            row.tgt.icon:SetDesaturated(not ok)
            row.tgt:SetAlpha(ok and 1 or 0.4)
        end
    end
end

-- Lay the secure buttons over the marks of the rows shown, and set the key binding's macro.
function FG:PlaceTargets()
    if InCombatLockdown() then
        self.targetsDirty = true
        self:MarkTargets()
        return
    end
    self.targetsDirty = nil
    self:HookTargetFrame()
    local f = self.frame
    local used = 0
    if f and f:IsShown() and not self.targetsMoving then
        local ui = UIParent:GetEffectiveScale()
        for _, row in ipairs(f.rows) do
            if row:IsShown() and row.step and type(row.tgtNames) == "table" and row.tgt:IsShown() then
                local cx, cy = row.tgt:GetCenter()
                if cx and cy then
                    used = used + 1
                    local b = overlay(used)
                    local s = row.tgt:GetEffectiveScale() / ui
                    b:SetAttribute("macrotext1", self:TargetMacro(row.tgtNames))
                    b:SetFrameStrata(f:GetFrameStrata())
                    b:SetFrameLevel((row.tgt:GetFrameLevel() or 1) + 20)
                    b:ClearAllPoints()
                    b:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx * s, cy * s)
                    b:SetSize(16 * s, 16 * s)
                    b.row, b.step, b.names, b.cx, b.cy = row, row.step, row.tgtNames, cx, cy
                    b:Show()
                end
            end
        end
    end
    for i = used + 1, #pool do
        pool[i]:Hide()
        pool[i].row, pool[i].step, pool[i].names = nil, nil, nil
    end
    local names = self.ready and self:CurrentTargets()
    current:SetAttribute("macrotext1", names and self:TargetMacro(names) or "")
    self:MarkTargets()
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
