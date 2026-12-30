-- QuestAssistant: the zone's quest list beside the world map (user,
-- 2026-12-12). The zone the mouse rests on (on a continent), else the zone
-- the map shows (or the one you stand in, on its continent): the quest list
-- of the zone table (hover: its chain, click: the quest page), with how many
-- are available and a bar of the zone's quests done, its XP inside. On a
-- continent the zone is not marked on the map (user, 2026-12-12: the tries
-- at an outline or a fill spoilt the map). Without the map's side panel it is
-- opened by a button on the map, never by itself (user, 2026-12-28).
local _, ns = ...
-- Run once the saved settings are read, not at all while turned off (Guard.lua).
ns.Run(function()

local ZONE = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3
local CONTINENT = (Enum and Enum.UIMapType and Enum.UIMapType.Continent) or 2
local REFRESH_AFTER = 30   -- seconds: the quest data collected again at most this often
local THROTTLE = 0.1

local shownMap, collectedAt = nil, nil
local lastMap                       -- the map the list was set for
local opened, button = false, nil   -- without the side panel: you opened the list; its button
local restOn, restSince             -- the zone under the mouse, since when
local REST = 0.25                   -- seconds on a zone before its list shows (not every zone passed over)

local function Try(f, ...)
	local ok, a = pcall(f, ...)
	if ok then return a end
end

local function Report(err)
	if type(QuestAssistant_ReportError) == "function" then QuestAssistant_ReportError("world map", err) end
end

local function MapInfo(map) return map and C_Map and Try(C_Map.GetMapInfo, map) end

local function AreaOf(map)
	local zdb = ns.QModule and ns.QModule("ZoneDB")
	if zdb and zdb.GetAreaIdByUiMapId then return Try(zdb.GetAreaIdByUiMapId, zdb, map) end
end

-- The zone (its map) under the mouse on a continent map, or nil.
local function Hovered(map)
	local sc = WorldMapFrame.ScrollContainer
	if not (sc and sc.GetNormalizedCursorPosition and sc:IsMouseOver()) then return nil end
	-- Only on a world or continent map: inside a zone or a city the list
	-- stays that map's (user, 2026-12-12: Orgrimmar's map gave Azshara's).
	local mi = Try(C_Map.GetMapInfo, map)
	if not (mi and mi.mapType and mi.mapType < ZONE) then return nil end
	local x, y = sc:GetNormalizedCursorPosition()
	if not (x and y) then return nil end
	local info = Try(C_Map.GetMapInfoAtPosition, map, x, y)
	if info and info.mapType == ZONE then return info.mapID end
end

-- The zone the map is on, or (a continent) the player's zone on it.
local function Active(map)
	local info = MapInfo(map)
	if not info then return nil end
	if info.mapType == ZONE then return map end
	if info.mapType ~= CONTINENT then return nil end
	local m = C_Map.GetBestMapForUnit and Try(C_Map.GetBestMapForUnit, "player")
	for _ = 1, 6 do
		local i = MapInfo(m)
		if not i then return nil end
		if i.mapType == ZONE then return i.parentMapID == map and m or nil end
		m = i.parentMapID
	end
end

local list   -- the map's quest list (ZoneQuests.lua: ns.MapQuestList)

-- ------------------------------------------------------------ the side panel's tabs
-- With the map's side panel open (QuestMapFrame), the list lives in it, in
-- place of the quest log, and covers nothing else (user, 2026-12-13: it lay
-- over the profession window). Two tabs on the map's right edge choose: the
-- quest log or the zone's quests. Without the side panel the
-- list stands beside the map as before.
local tabs, byTab   -- { log = button, zone = button }; hidden by a tab change, not by you
local again         -- a tab was clicked: the zone last shown, shown again on the next look
local TAB_TOP, TAB_STEP = -34, 46   -- the first tab, from the map's top; tab to tab
local emptyZone     -- the zone's list has nothing: the side panel keeps the quest log

local function Tab()
	local db = QuestAssistantDB
	return type(db) == "table" and db.mapTab == "log" and "log" or "zone"
end

local function Panel()
	local f = _G.QuestMapFrame
	if f and f:IsShown() and f:IsVisible() and (f:GetWidth() or 0) > 100 then return f end
end

-- Other addons' buttons where these tabs go, down the map's right edge
-- (user, 2026-12-15: Spoken's "Show Place Story" lay under the Quest log
-- tab): read off the screen, whoever made them, as Spoken itself does; these
-- tabs start one gap under the lowest of them. Buttons only (narrower than
-- 100), not panels standing beside the map. Each one found is watched, so
-- the tabs move again when it shows or hides.
local TAB_W = 32
local watched = setmetatable({}, { __mode = "k" })
local PaintTabsSoon
local function Watch(c)
	if watched[c] or not c.HookScript then return end
	watched[c] = true
	local function Again() C_Timer.After(0, function() if PaintTabsSoon then PaintTabsSoon() end end) end
	c:HookScript("OnShow", Again)
	c:HookScript("OnHide", Again)
end
local function OthersShift(outside)
	local f = WorldMapFrame.BorderFrame or WorldMapFrame   -- the tabs' edge (PaintTabs)
	local scale = f:GetEffectiveScale()
	local right, top = f:GetRight(), f:GetTop()
	if not (right and top) then return 0 end
	local x1, x2
	if outside then x1, x2 = right + 1, right + 1 + TAB_W else x1, x2 = right - 6 - TAB_W, right - 6 end
	local ours = {}
	for _, t in pairs(tabs or {}) do ours[t] = true end
	local npcs = _G.RecipeAssistantMapNpcTab   -- the fourth, under that one
	if _G.RecipeAssistantMapTab then ours[_G.RecipeAssistantMapTab] = true end
	if npcs then ours[npcs] = true end
	local found = {}
	local function Look(parent)
		if type(parent) ~= "table" or not parent.GetChildren then return end
		-- one by one in a pcall, the game's forbidden frames skipped: UIParent
		-- has some, and touching one is an error
		local function One(c)
			if ours[c] or (c.IsForbidden and c:IsForbidden()) or not c.GetLeft or not c:IsVisible()
				or c:GetFrameStrata() == "TOOLTIP" or (c.IsObjectType and c:IsObjectType("GameTooltip")) then
				return
			end
			local l, r, tp, b = c:GetLeft(), c:GetRight(), c:GetTop(), c:GetBottom()
			if not (l and r and tp and b) then return end
			local k = c:GetEffectiveScale() / scale
			l, r, tp, b = l * k, r * k, tp * k, b * k
			if r - l > 12 and r - l < 100 and tp - b > 12 and tp - b < 100
				and l < x2 and r > x1 and tp <= top + 12 then
				found[#found + 1] = { c = c, top = tp, bottom = b }
			end
		end
		for _, c in ipairs({ parent:GetChildren() }) do pcall(One, c) end
	end
	Look(UIParent) Look(WorldMapFrame) Look(WorldMapFrame.BorderFrame) Look(_G.QuestMapFrame)
	-- The tabs' band, from the first tab's top down past the last; pushed
	-- down under whatever stands in it, until nothing does.
	local shift, n = 0, npcs and 4 or 3
	for _ = 1, 6 do
		local bandTop = top + TAB_TOP - shift + 2
		local bandBottom = bandTop - n * TAB_STEP - 4
		local lowest
		for _, e in ipairs(found) do
			if e.top > bandBottom and e.bottom < bandTop then
				Watch(e.c)
				if not lowest or e.bottom < lowest then lowest = e.bottom end
			end
		end
		if not lowest then break end
		shift = math.ceil(top + TAB_TOP - lowest + 8)
	end
	return math.max(0, shift)
end
-- Every child of the screen is looked at: once a second at most, and at once
-- when the edge moved or a watched button came or went.
local shiftAt, shiftEdge, shiftWas
local function Shift(outside)
	local edge = (WorldMapFrame.BorderFrame or WorldMapFrame):GetRight()
	if not shiftAt or GetTime() - shiftAt >= 1 or shiftEdge ~= edge then
		local ok, v = pcall(OthersShift, outside)
		shiftAt, shiftEdge, shiftWas = GetTime(), edge, ok and type(v) == "number" and v or 0
	end
	return shiftWas
end
QuestAssistant_MapTabShift = function() return tabs and tabs.log and tabs.log.shift or 0 end

-- One of Professions Assistant's lists lies over the side panel: the zone's
-- drops, or the NPCs on the map
function ns.MapDropsShown()
	local drops = _G.RecipeAssistantMapPanel
	return drops and drops:IsShown() or RecipeAssistant_SideList and RecipeAssistant_SideList() or false
end

local function PaintTabs()
	if not tabs then return end
	local show = WorldMapFrame:IsShown() and Panel() ~= nil
	-- Outside the map's right edge; on a map filling the screen, inside it.
	-- Its border's edge: that one goes out with the wider quest panel (LogSections.lua).
	local f = WorldMapFrame.BorderFrame or WorldMapFrame
	local right = f:GetRight()
	local screenAtMap = UIParent:GetRight() * UIParent:GetEffectiveScale() / f:GetEffectiveScale()
	local outside = right and right + 40 <= screenAtMap
	-- Recipe Assistant puts its tab under ours, on the map frame's own edge:
	-- on the border's instead.
	local third = _G.RecipeAssistantMapTab
	if third and f ~= WorldMapFrame then
		local function ToBorder()
			local point, rel, relPoint, x, y = third:GetPoint(1)
			if rel == WorldMapFrame then
				third:ClearAllPoints()
				third:SetPoint(point, f, relPoint, x, y)
			end
		end
		if not third.qaHooked then
			third.qaHooked = true
			hooksecurefunc(third, "SetPoint", ToBorder)
		end
		ToBorder()
	end
	-- Professions Assistant's list over all of ours: its tab alone is lit
	local drops = ns.MapDropsShown()
	local shift = show and Shift(outside) or 0
	local moved
	for key, t in pairs(tabs) do
		if show and (t.outside ~= outside or t.shift ~= shift) then
			moved = true
			-- Outside the map in its own strata, so a window over the map covers
			-- them too (user, 2026-12-30: they lay over the Dungeon Journal);
			-- under the chain beside it (QuestChain.lua: level 100).
			if t.outside ~= outside then
				t:SetFrameStrata(outside and f:GetFrameStrata() or "FULLSCREEN_DIALOG")
				t:SetFrameLevel(50)
			end
			t.outside, t.shift = outside, shift
			t:ClearAllPoints()
			if outside then
				t:SetPoint("TOPLEFT", f, "TOPRIGHT", 1, TAB_TOP - shift - (t.index - 1) * TAB_STEP)
			else
				t:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, TAB_TOP - shift - (t.index - 1) * TAB_STEP)
			end
		end
		t:SetShown(show)
		t:SetChecked(not drops and (emptyZone and "log" or Tab()) == key)
	end
	-- Recipe Assistant's tab, the third in the row, goes with them
	if moved and RecipeAssistant_PlaceMapTab then pcall(RecipeAssistant_PlaceMapTab) end
end
PaintTabsSoon = function()
	shiftAt = nil
	pcall(PaintTabs)
end

QuestAssistant_PaintMapTabs = PaintTabs   -- Professions Assistant: its list came or went
ns.PaintMapTabs = PaintTabs   -- LogSections.lua: the panel got wider or narrower

local function Hide()
	shownMap = nil   -- first: the list's OnHide takes a set one for "closed by you"
	if list then list:Hide() end
end

-- The button, in the map's upper right corner: left of Professions Assistant's,
-- or of its list. Without the side panel only, there a tab opens the list.
-- some: the zone has quests; nil: as it was.
local function PaintButton(some)
	if not button then
		if some == nil then return end
		button = ns.Look.Button(UIParent, 70, 24, "Quests")
		button:SetFrameStrata("FULLSCREEN_DIALOG")
		button:SetScript("OnClick", function()
			GameTooltip:Hide()
			opened = not opened
			again, shownMap = shownMap, nil
			if not opened then
				byTab = true
				if list then list:Hide() end
				byTab = false
			end
		end)
		button:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			GameTooltip:SetText("Quest Assistant", 1, 1, 1)
			GameTooltip:Show()
		end)
		button:SetScript("OnLeave", GameTooltip_Hide)
	end
	if some ~= nil then button:SetEnabled(some) end
	local show = WorldMapFrame:IsShown() and shownMap ~= nil and not Panel()
	button:SetShown(show)
	if not show then return end
	local at, corner
	if RecipeAssistant_MapCorner then at, corner = RecipeAssistant_MapCorner() end
	button:ClearAllPoints()
	if at then button:SetPoint("TOPRIGHT", at, "TOPLEFT", -4, 0)
	else button:SetPoint("TOPRIGHT", WorldMapFrame.ScrollContainer or WorldMapFrame, "TOPRIGHT", -8, -8) end
	return at, corner
end

-- In the side panel when it is open (false: the quest log's tab is chosen);
-- else right of the map where there is room (user: "there is room"); on a
-- map filling the screen, in its own right edge.
local placedUnder   -- the frame the list was put under (the log's chain panel), or false
local placedIn      -- the side panel the list was put in, or false
local function Place(p)
	local panel = Panel()
	placedIn = panel or false
	emptyZone = panel and p.empty or false
	if panel then
		-- nothing in the zone's list: the panel stays the quest log's
		if Tab() == "log" or p.empty then return false end
		p:ClearAllPoints()
		p:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
		p:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
		return
	end
	p:ClearAllPoints()
	local f = WorldMapFrame
	-- The quest log's chain panel stands there too: the list goes under it
	-- (user, 2026-12-12: the two were one over the other).
	local lp = ns.LogChainFrame and ns.LogChainFrame()
	placedUnder = lp or false
	if lp then
		p:SetPoint("TOPLEFT", lp, "BOTTOMLEFT", 0, -2)
		return
	end
	local right = f:GetRight()
	local w = p:GetWidth() * p:GetEffectiveScale() / f:GetEffectiveScale()
	local screenAtMap = UIParent:GetRight() * UIParent:GetEffectiveScale() / f:GetEffectiveScale()
	if right and right + w + 2 <= screenAtMap then
		p:SetPoint("TOPLEFT", f, "TOPRIGHT", 2, 0)
	else
		-- under the buttons: Professions Assistant's is right of ours, or its
		-- list is
		local at, corner = PaintButton()
		if at and corner == "BOTTOMRIGHT" then p:SetPoint("TOPRIGHT", at, "BOTTOMRIGHT", 0, -6)
		elseif button then p:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 0, -6)
		else p:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -60) end
	end
end
-- Professions Assistant: its list came or went
function QuestAssistant_PlaceMapList()
	PaintButton()
	if list and list:IsShown() and not Panel() then Place(list) end
end

local questieAwaited   -- the list was asked for before Questie had loaded
local function Show(map)
	if not (ns.MapQuestList and ns.MapZone) then return end
	if not ns.QuestieReady() then questieAwaited = true end
	local area = AreaOf(map)
	if not area then Hide() PaintButton() return end
	local now = GetTime()
	local refresh = not collectedAt or now - collectedAt > REFRESH_AFTER
	if refresh then collectedAt = now end
	local z = ns.MapZone(area, refresh)
	if not z then
		local info = MapInfo(map)
		z = { area = area, name = (info and info.name) or ("Zone " .. area), quests = {}, soon = {}, dungeon = false }
	end
	local panel = Panel()
	if panel then opened = false end
	shownMap = map
	PaintButton(ns.ZoneHasQuests(z))
	if not panel and not opened then   -- the button only
		placedIn, emptyZone = false, false
		byTab = true
		if list then list:Hide() end
		byTab = false
		PaintTabs()
		return
	end
	local fit = panel and { w = math.floor(panel:GetWidth()), h = math.floor(panel:GetHeight()) } or nil
	byTab = true   -- hidden while being set (the log's tab, or nothing to list): not by you
	list = ns.MapQuestList(z, Place, fit)
	byTab = false
	PaintTabs()   -- after Place: an empty zone keeps the log's tab lit
	if not list.qaHooked then
		list.qaHooked = true
		-- Closed with its X: in the side panel, back to the quest log's tab;
		-- else it stays shut until the button is pressed.
		list:HookScript("OnHide", function()
			if byTab or not (WorldMapFrame:IsShown() and shownMap) then return end
			if Panel() then
				if type(QuestAssistantDB) == "table" then QuestAssistantDB.mapTab = "log" end
				PaintTabs()
			else
				opened = false
			end
		end)
	end
end

-- The tabs look as the spellbook's side tabs (its frame, an icon, the
-- square glow when chosen), from just under the map's close button
-- (user, 2026-12-13: the first tries were crooked and too low).
local function MakeTabs()
	if tabs then return end
	tabs = {}
	local defs = {
		{ key = "log", icon = "Interface\\Icons\\INV_Misc_Book_08", tip = "Quest log" },
		{ key = "zone", icon = "Interface\\Icons\\INV_Misc_Map_01", tip = "The zone's quests" },
	}
	for i, d in ipairs(defs) do
		-- UIParent's, as the list (a child of the world map taints it)
		local t = CreateFrame("CheckButton", nil, UIParent)
		t.index = i
		t:SetFrameStrata("FULLSCREEN_DIALOG")
		t:SetSize(32, 32)
		local frame = t:CreateTexture(nil, "BACKGROUND")
		frame:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
		frame:SetSize(64, 64)
		frame:SetPoint("TOPLEFT", -3, 11)
		t:SetNormalTexture(d.icon)
		t:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
		t:SetCheckedTexture("Interface\\Buttons\\CheckButtonHilight")
		t:GetCheckedTexture():SetBlendMode("ADD")   -- a glow over the icon, not a black square
		t:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(d.tip, 1, 1, 1)
			GameTooltip:Show()
		end)
		t:SetScript("OnLeave", GameTooltip_Hide)
		t:SetScript("OnClick", function()
			-- Recipe Assistant's drop list beside these tabs goes away too
			if RecipeAssistant_MapPanelHide then pcall(RecipeAssistant_MapPanelHide) end
			if type(QuestAssistantDB) == "table" then QuestAssistantDB.mapTab = d.key end
			if d.key == "log" then
				byTab = true
				if list then list:Hide() end
				byTab = false
			end
			again = shownMap   -- the next look shows that zone's list again
			shownMap = nil
			PaintTabs()
		end)
		t:Hide()
		tabs[d.key] = t
	end
end

-- ------------------------------------------------------------ where a quest is taken
-- The quest under the mouse in a list: a beating "!" on the map where it is taken
-- (user, 2026-12-28), on the map of its zone or of the continent. UIParent's, only placed
-- over the map (a child of it taints it), under the lists.
local marks = {}
local function MarkAt(i, map, x, y)
	local sc = WorldMapFrame.ScrollContainer
	local canvas = sc and sc.Child
	local on = WorldMapFrame:GetMapID()
	if not (canvas and on) then return end
	if map ~= on then
		local ok, x1, x2, y1, y2 = pcall(C_Map.GetMapRectOnMap, map, on)
		if not (ok and x1 and x2 and y1 and y2 and x2 > x1 and y2 > y1) then return end
		x, y = x1 + x * (x2 - x1), y1 + y * (y2 - y1)
	end
	if x < 0 or x > 1 or y < 0 or y > 1 then return end
	local m = marks[i]
	if not m then
		m = CreateFrame("Frame", nil, UIParent)
		m:SetFrameStrata("FULLSCREEN_DIALOG")
		m:SetFrameLevel(0)
		m:SetSize(34, 34)
		local t = m:CreateTexture(nil, "ARTWORK")
		t:SetAllPoints()
		t:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
		local beat = m:CreateAnimationGroup()
		beat:SetLooping("BOUNCE")
		local a = beat:CreateAnimation("Alpha")
		a:SetFromAlpha(1)
		a:SetToAlpha(0.35)
		a:SetDuration(0.5)
		m.beat = beat
		marks[i] = m
	end
	local by = canvas:GetEffectiveScale() / m:GetEffectiveScale()
	m:ClearAllPoints()
	m:SetPoint("CENTER", canvas, "TOPLEFT", x * canvas:GetWidth() * by, -y * canvas:GetHeight() * by)
	m:Show()
	m.beat:Play()
	-- the map enlarged and that place out of sight
	local cx, cy = m:GetCenter()
	local k = sc:GetEffectiveScale() / m:GetEffectiveScale()
	if cx and sc:GetLeft() and (cx < sc:GetLeft() * k or cx > sc:GetRight() * k
		or cy < sc:GetBottom() * k or cy > sc:GetTop() * k) then m:Hide() end
end

-- spots: { map, x, y } in hundredths each (ns.QuestGivers); nil: none.
function ns.MapMarks(spots)
	for _, m in ipairs(marks) do
		m.beat:Stop()
		m:Hide()
	end
	if not (spots and WorldMapFrame and WorldMapFrame:IsShown()) then return end
	local ok, err = pcall(function()
		for i, s in ipairs(spots) do
			if s.map and s.x and s.y then MarkAt(#marks >= i and i or #marks + 1, s.map, s.x / 100, s.y / 100) end
		end
	end)
	if not ok then Report(err) end
end

-- One of them lies under that frame.
function ns.MapMarkUnder(f)
	local by = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
	for _, m in ipairs(marks) do
		local x, y = m:GetCenter()
		if m:IsShown() and x and f:GetLeft() and x > f:GetLeft() * by - 17 and x < f:GetRight() * by + 17
			and y > f:GetBottom() * by - 17 and y < f:GetTop() * by + 17 then return true end
	end
	return false
end

-- ------------------------------------------------------------ driving it
-- The list keeps the zone last rested on (the mouse can go over to it);
-- a new map (opened, or a zone clicked) starts at its active zone.
local elapsed = 0
-- What the last look saw: the same map, mouse, side panel and chain panel,
-- and no zone waiting out its REST: nothing to do (user, 2026-12-13).
local seenX, seenY, seenPanel, seenLog
local driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(_, dt)
	elapsed = elapsed + dt
	if elapsed < THROTTLE then return end
	elapsed = 0
	local ok, err = pcall(function()
		-- Questie has loaded by now: collected anew, the zone shown again.
		if questieAwaited and ns.QuestieReady() then
			questieAwaited, collectedAt = nil, nil
			again = again or shownMap
			shownMap = nil
		end
		local map = WorldMapFrame:GetMapID()
		local cx, cy = GetCursorPosition()
		local panelNow = Panel() or false
		local logNow = ns.LogChainFrame and ns.LogChainFrame() or false
		local waiting = restOn and restOn ~= shownMap
		if map == lastMap and cx == seenX and cy == seenY and panelNow == seenPanel
			and logNow == seenLog and not again and not waiting then
			return
		end
		seenX, seenY, seenPanel, seenLog = cx, cy, panelNow, logNow
		local want
		if map ~= lastMap then
			lastMap, restOn = map, nil
			want = Active(map)
			if not want then Hide() PaintButton() end
		end
		local h = Hovered(map)
		if h ~= restOn then
			restOn, restSince = h, GetTime()
		elseif h and GetTime() - restSince >= REST and h ~= shownMap then
			want = h
		end
		-- The side panel opened or closed: the list moves into it or out.
		if (Panel() or false) ~= placedIn and shownMap then
			want = want or shownMap
			shownMap = nil
		end
		if again then
			want = want or again
			again = nil
		end
		PaintTabs()
		if want and want ~= shownMap then Show(want) end
		-- The log's chain panel came or went: the list moves with it.
		if list and list:IsShown() then
			local lp = ns.LogChainFrame and ns.LogChainFrame() or false
			if lp ~= placedUnder then Place(list) end
		end
	end)
	if not ok then
		driver:Hide()
		Report(err)
	end
end)

local function Hook()
	if not WorldMapFrame then return end
	MakeTabs()
	WorldMapFrame:HookScript("OnShow", function()
		shownMap, lastMap, opened = nil, nil, false
		driver:Show()
	end)
	WorldMapFrame:HookScript("OnHide", function()
		driver:Hide()
		Hide()
		ns.MapMarks()
		PaintButton()
		PaintTabs()
	end)
	if WorldMapFrame:IsShown() then driver:Show() end
end

if WorldMapFrame then
	Hook()
else
	local f = CreateFrame("Frame")
	f:RegisterEvent("ADDON_LOADED")
	f:SetScript("OnEvent", function(self)
		if WorldMapFrame then
			self:UnregisterAllEvents()
			Hook()
		end
	end)
end

-- The map's side tabs (these and Recipe Assistant's, RecipeAssistantMapTab)
-- lay over the game's popups (user, 2026-12-14: "Abandon quest?" under the
-- tabs with the map open). While a popup is up they go one strata under it,
-- and back when it closes.
do
	local ORDER = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }
	local saved = {}
	local function Under(s)
		for i, v in ipairs(ORDER) do if v == s then return ORDER[math.max(1, i - 1)] end end
		return "HIGH"
	end
	local function Popup()
		for i = 1, (STATICPOPUP_NUMDIALOGS or 4) do
			local p = _G["StaticPopup" .. i]
			if p and p:IsShown() then return p end
		end
	end
	local function Tabs()
		local out = {}
		if tabs then for _, t in pairs(tabs) do out[#out + 1] = t end end
		if _G.RecipeAssistantMapTab then out[#out + 1] = _G.RecipeAssistantMapTab end
		if _G.RecipeAssistantMapNpcTab then out[#out + 1] = _G.RecipeAssistantMapNpcTab end
		return out
	end
	local function Update()
		local p = Popup()
		for _, t in ipairs(Tabs()) do
			if p then
				if not saved[t] then saved[t] = t:GetFrameStrata() end
				local want = Under(p:GetFrameStrata())
				if t:GetFrameStrata() ~= want then t:SetFrameStrata(want) end
			elseif saved[t] then
				t:SetFrameStrata(saved[t])
				saved[t] = nil
			end
		end
	end
	local function Soon() if C_Timer then C_Timer.After(0, function() pcall(Update) end) end end
	local w = CreateFrame("Frame")
	w:RegisterEvent("PLAYER_LOGIN")
	w:SetScript("OnEvent", function()
		for i = 1, (STATICPOPUP_NUMDIALOGS or 4) do
			local p = _G["StaticPopup" .. i]
			if p then p:HookScript("OnShow", Soon) p:HookScript("OnHide", Soon) end
		end
	end)
end

end)
