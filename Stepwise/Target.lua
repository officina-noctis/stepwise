-- Stepwise: targeting the NPCs of a step, and using its quest item. A click on a step targets, besides
-- setting the waypoint as on any row: the quest giver on an Accept step, the NPC that takes the quest
-- on a Turn in step, on a Do step the nearest mob it still needs, and on a Train step your trainer. A step whose quest item has a
-- "Use:" effect shows it on the right; a click uses it.
-- Targeting and items need secure buttons: the game lets an addon change them only out of combat.
-- So the buttons sit on UIParent over the rows, placed out of combat, and in combat the guide keeps
-- its rows still. An item whose button no longer lies over it (the window hidden or collapsed in a
-- fight) fades until the fight is over.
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

-- Names of the NPCs a step is about, nil when there are none: the quest giver of an Accept step,
-- the NPC that takes a Turn in step, the mobs a Do step still needs, your class's trainer on a
-- Train step.
function FG:StepTargets(step)
    if not step then return nil end
    -- a Train step: your class's trainer
    if step.k == "TR" then
        local t = step.tc and step.tc[self.classToken]
        local name = t and self:NpcName(t[4])
        return name and { name } or nil
    end
    if not step.q then return nil end
    local out, seen = {}, {}
    local function add(ids)
        for _, id in ipairs(ids) do
            local name = self:NpcName(id)
            if name and not seen[name] and #out < MAX_NAMES then
                seen[name] = true
                out[#out + 1] = name
            end
        end
    end
    if step.k == "A" or step.k == "T" then
        for _, key in ipairs(step.q) do
            local q, st = Data.quests[key], self:QuestState(key)
            if q and step.k == "A" and st == 0 and q.gn then add(q.gn) end
            if q and step.k == "T" and (st == 1 or st == 2) and q.fn then add(q.fn) end
        end
        return #out > 0 and out or nil
    end
    if step.k ~= "C" then return nil end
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
                if (not only or only[n]) and (not open or open[n]) then add(ids) end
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

local function newSecureButton(name, kind)
    local b = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate")
    -- the click fires on press or release, whichever the game's key-down setting uses
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetAttribute("type1", kind or "macro")
    return b
end

-- Item API: the classic globals, or the C_Item / C_Container ones of newer clients.
local function api(global, ns, fn)
    return function(...)
        local f = _G[global] or (_G[ns] and _G[ns][fn])
        if f then return f(...) end
    end
end
local getItemCount = api("GetItemCount", "C_Item", "GetItemCount")
local getItemSpell = api("GetItemSpell", "C_Item", "GetItemSpell")
local getItemIcon = api("GetItemIcon", "C_Item", "GetItemIconByID")
local getItemCooldown = api("GetItemCooldown", "C_Container", "GetItemCooldown")

-- The quest item a Do step needs used, if it is in your bags; nil when there's none. As in Questie:
-- the quest log's own item first, then the one QuestieDB says the quest giver hands over, if it
-- has a "Use:" effect.
-- The quest log's own item for a quest, on clients that have it (GetQuestLogSpecialItemInfo):
-- it covers the quests whose item QuestieDB doesn't know (Bark Bite's Herbal Soil Poultice).
local function logItem(key)
    local qid = FG.idByKey[key]
    local get = _G.GetQuestLogSpecialItemInfo
    if not qid or not get or not (C_QuestLog and C_QuestLog.GetLogIndexForQuestID) then return nil end
    local index = C_QuestLog.GetLogIndexForQuestID(qid)
    if not index then return nil end
    local ok, link = pcall(get, index)
    return ok and type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

function FG:StepItem(step)
    if not step or step.k ~= "C" or not step.q then return nil end
    for _, key in ipairs(step.q) do
        if self:QuestState(key) == 1 then
            local native = logItem(key)
            if native and (getItemCount(native) or 0) > 0 then return native end
            local q = Data.quests[key]
            local id = q and q.si
            if id and (getItemCount(id) or 0) > 0 and getItemSpell(id) then return id end
        end
    end
    return nil
end

-- The item's picture in a row: icon, count past 1, cooldown.
function FG:SkinItem(f, id)
    f.icon:SetTexture(getItemIcon(id) or "Interface\\Icons\\INV_Misc_QuestionMark")
    local n = getItemCount(id) or 0
    f.count:SetText(n > 1 and n or "")
    local start, dur, on = getItemCooldown(id)
    if start and dur and dur > 0 and on ~= 0 and on ~= false then f.cd:SetCooldown(start, dur) else f.cd:SetCooldown(0, 0) end
end

local pool, items = {}, {}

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
    -- a drag that starts on a row moves the window, as on the rows without targets
    if FG.PassDrag then FG.PassDrag(b) end
    b:SetScript("PostClick", overlayPostClick)
    b:SetScript("OnEnter", overlayEnter)
    b:SetScript("OnLeave", overlayLeave)
    b:Hide()
    pool[i] = b
    return b
end
FG.targetPool = pool

local function itemEnter(b)
    if type(b.itemId) ~= "number" then return end
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(b.itemId)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: use it", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function itemButton(i)
    local b = items[i]
    if b then return b end
    b = newSecureButton("StepwiseItem" .. i, "item")
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints()
    b.hl:SetColorTexture(1, 1, 1, 0.2)
    b:SetScript("OnEnter", itemEnter)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:Hide()
    items[i] = b
    return b
end
FG.itemPool = items

-- In combat with secure buttons out: the guide keeps its rows still (UI.lua) and can't be
-- dragged or resized, so every button stays over its step.
function FG:TargetsLocked()
    if not InCombatLockdown() then return false end
    for _, list in ipairs({ pool, items }) do
        for _, b in ipairs(list) do
            if b:IsShown() then return true end
        end
    end
    return false
end

local function near(a, b) return a and b and math.abs(a - b) < 1 end

-- Fade the items with no button over them (in combat, after the window moved or was hidden).
function FG:MarkItems()
    local f = self.frame
    if not f then return end
    for _, row in ipairs(f.rows) do
        if type(row.itemId) == "number" and row.item:IsShown() then
            local x, y = row.item:GetLeft(), row.item:GetTop()
            local ok = false
            for _, b in ipairs(items) do
                if b:IsShown() and b.itemId == row.itemId and near(b.x, x) and near(b.y, y) then ok = true break end
            end
            row.item.icon:SetDesaturated(not ok)
            row.item:SetAlpha(ok and 1 or 0.4)
        end
    end
end

-- Lay a secure button over each shown row with mobs to target, and over each item.
function FG:PlaceTargets()
    if InCombatLockdown() then
        self.targetsDirty = true
        self:MarkItems()
        return
    end
    -- the window is moving: the buttons wait for it to stop (one may be carrying the drag)
    if self.targetsMoving then return end
    self.targetsDirty = nil
    self:HookTargetFrame()
    local f = self.frame
    local used, usedItems = 0, 0
    if f and f:IsShown() then
        local ui = UIParent:GetEffectiveScale()
        for _, row in ipairs(f.rows) do
            local s = row:GetEffectiveScale() / ui
            if row:IsShown() and row.step and type(row.tgtNames) == "table" then
                -- the row up to the item, which keeps its own click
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
            if row:IsShown() and row.step and type(row.itemId) == "number" and row.item:IsShown() then
                local x, y = row.item:GetLeft(), row.item:GetTop()
                if x and y then
                    usedItems = usedItems + 1
                    local b = itemButton(usedItems)
                    b:SetAttribute("item1", "item:" .. row.itemId)
                    b:SetFrameStrata(f:GetFrameStrata())
                    b:SetFrameLevel((row:GetFrameLevel() or 1) + 21)
                    b:ClearAllPoints()
                    b:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x * s, y * s)
                    b:SetSize(18 * s, 18 * s)
                    b.row, b.step, b.itemId, b.x, b.y = row, row.step, row.itemId, x, y
                    b:Show()
                end
            end
        end
    end
    for i = used + 1, #pool do
        pool[i]:Hide()
        pool[i].row, pool[i].step, pool[i].names = nil, nil, nil
    end
    for i = usedItems + 1, #items do
        items[i]:Hide()
        items[i].row, items[i].step, items[i].itemId = nil, nil, nil
    end
    self:MarkItems()
end

-- Cooldowns tick on their own; a new one (the item just used) is picked up here.
function FG:UpdateItemCooldowns()
    local f = self.frame
    if not f then return end
    for _, row in ipairs(f.rows) do
        if row:IsShown() and type(row.itemId) == "number" and row.item:IsShown() then self:SkinItem(row.item, row.itemId) end
    end
end

-- The window hides: the buttons go with it.
function FG:HookTargetFrame()
    local f = self.frame
    if not f or f.targetHooked then return end
    f.targetHooked = true
    f:HookScript("OnHide", function() FG:PlaceTargets() end)
end

-- The buttons stay put while the window moves (one may be carrying the drag), then follow it.
function FG:OnWindowDrag(moving)
    self.targetsMoving = moving or nil
    if not moving then self:PlaceTargets() end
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
    elseif event == "BAG_UPDATE_DELAYED" then
        -- a quest item arrived or ran out
        if FG.RenderUI then FG:RenderUI() end
    elseif event == "BAG_UPDATE_COOLDOWN" then
        FG:UpdateItemCooldowns()
    end
end)
for _, ev in ipairs({ "PLAYER_REGEN_ENABLED", "UPDATE_MOUSEOVER_UNIT", "PLAYER_TARGET_CHANGED",
                      "NAME_PLATE_UNIT_ADDED", "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED",
                      "BAG_UPDATE_DELAYED", "BAG_UPDATE_COOLDOWN" }) do
    pcall(events.RegisterEvent, events, ev)
end
