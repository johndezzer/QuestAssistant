-- Quest Kill XP: the first-run tour. Once per account (QuestAssistantGlobal),
-- a few seconds after login, out of combat. Every step SHOWS the thing (user:
-- no plain text, visuals): it opens the window or tooltip in question, dims
-- the screen around it, frames it in pulsing gold, points an arrow at it and
-- puts a short card beside it. Back / Next / Skip. Settings has
-- "Show intro again". Its own file: the main one is near Lua's 200-locals limit.
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
-- Run once the saved settings are read, not at all while turned off (Guard.lua).
ns.Run(function()

local PAD = 6                         -- room around the lit part
local CARD_W = 350
local WIDE_W = 540                    -- a card with a picture
local SCENE_H = 150                   -- the welcome picture's height
local LINE = { 0.6, 0.45, 0.15, 0.9 }

local tour                            -- the overlay and its parts, made on first use
local cur                             -- the step shown (nil: no tour)
local openedZones                     -- the tour opened "Quests for you"

local function Visible(f)
	if f and f.IsVisible and f:IsVisible() and f:GetLeft() and f:GetTop() then return f end
end

local function MinimapButton()
	local LS = _G.LibStub
	local dbi = LS and LS("LibDBIcon-1.0", true)
	local b = dbi and dbi.GetMinimapButton and dbi:GetMinimapButton("QuestKillXPZones")
	return b or _G.LibDBIcon10_QuestKillXPZones or _G.QuestKillXPMinimapButton
end

local function Zones()
	if ns.ZoneFrames then return ns.ZoneFrames() end
end

-- "Quests for you" open for the steps about it, closed (if the tour opened it) for the rest.
local function SyncZones(want)
	local win = Zones()
	if want then
		if ns.ShowZones and not Visible(win) then openedZones = ns.ShowZones(true) or openedZones end
	elseif openedZones then
		if ns.ShowZones then ns.ShowZones(false) end
		openedZones = nil
	end
end

-- The example mob tooltip: what our lines look like under a quest mob's name.
-- A tooltip of our own: the game's GameTooltip was hidden again at once by
-- whatever the mouse was over (the step showed only the card).
local exampleTip
local function ExampleTooltip(on)
	if not exampleTip then
		exampleTip = CreateFrame("GameTooltip", "QuestKillXPExampleTip", UIParent, "GameTooltipTemplate")
		exampleTip:SetFrameStrata("TOOLTIP")
	end
	local tt = exampleTip
	if not on then
		tt:Hide()
		return
	end
	tt:SetOwner(UIParent, "ANCHOR_NONE")
	tt:ClearAllPoints()
	tt:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
	tt:AddLine("Gelkis Windchaser", 1, 0.1, 0.1)
	tt:AddLine("Level 33 Humanoid", 1, 1, 1)
	tt:AddLine(" ")
	tt:AddLine("[33] Magram Alliance", 1, 0.82, 0)
	tt:AddLine("   Gelkis centaur slain: 7/12", 0.8, 0.8, 0.8)
	tt:AddLine(" ")
	tt:AddLine("   |cff999999Killed:|r 19 |cff999999kills,|r 4,210 |cff999999XP|r", 1, 1, 1)
	tt:AddLine("   |cff999999Left:|r      5 |cff999999kills,|r 1,100 |cff999999XP|r", 1, 1, 1)
	tt:Show()
end

-- Our addon's line in the Options window's AddOns list (to frame it).
local function FindText(frame, text, depth)
	if not frame or depth > 12 then return end
	for _, r in ipairs({ frame:GetRegions() }) do
		if r.GetText and r:IsVisible() and r:GetText() == text then return r end
	end
	for _, c in ipairs({ frame:GetChildren() }) do
		if c:IsVisible() then
			local found = FindText(c, text, depth + 1)
			if found then return found end
		end
	end
end
local function OurListEntry()
	local panel = _G.SettingsPanel
	local list = panel and (panel.CategoryList or panel)
	local fs = Visible(list) and FindText(list, "Quest Assistant", 0)
	local row = fs and fs:GetParent()
	return Visible(row) or (fs and fs:IsVisible() and fs)
end

local function OpenSettings(on)
	local panel = _G.SettingsPanel
	if on then
		local cat = ns.optionsCategory
		if cat and Settings and Settings.OpenToCategory and not Visible(panel) then
			pcall(Settings.OpenToCategory, cat.GetID and cat:GetID() or cat)
		end
	elseif panel and panel:IsShown() then
		pcall(HideUIPanel, panel)
	end
end

-- Text helpers: the cards read like a guide, not a log line (user): a gold
-- headline, short lines, bullets, colour squares and icons where they say it
-- faster than words, grey for side notes.
local function Gold(s) return "|cffffd100" .. s .. "|r" end
local function White(s) return "|cffffffff" .. s .. "|r" end
local function Grey(s) return "|cff9d9d9d" .. s .. "|r" end
local function Sq(r, g, b)
	return ("|TInterface\\Buttons\\WHITE8X8:11:11:0:-1:8:8:0:8:0:8:%d:%d:%d|t"):format(
		math.floor(r * 255), math.floor(g * 255), math.floor(b * 255))
end
local function Icon(path) return "|T" .. path .. ":15:15:0:-1|t" end
local DOT = "  •  "
-- The zone list's signs (QuestChain.lua): elite skull, dungeon eye.
local function Mark(kind) return ns.MarkIcon and ns.MarkIcon(kind) or "" end
local LEVELS = Sq(0.25, 0.75, 0.25) .. " easy   " .. Sq(1, 1, 0) .. " your level   "
	.. Sq(1, 0.5, 0.25) .. " hard   " .. Sq(1, 0.1, 0.1) .. " very hard"

-- The steps. zones: "Quests for you" must be open. enter / leave: run when
-- the step opens / is left. target: the frame(s) to light; a step whose
-- target is not on screen is skipped. text: a string or a function.
local STEPS = {
	{ title = "Quest Assistant", scene = true,
	  text = function()
		return Gold("Welcome, " .. (UnitName("player") or "adventurer") .. "!") .. "\n"
			.. "This guide helps you level up faster:\n"
			.. DOT .. "where your quests are\n"
			.. DOT .. "how much XP they give\n"
			.. DOT .. "how much is left to do\n\n"
			.. Grey("Next: a quick look at each part.  Skip: close the tour.")
	  end },
	{ title = "XP bar",
	  enter = function() if ns.ShowBarTip then ns.ShowBarTip(true) end end,
	  leave = function() if ns.ShowBarTip then ns.ShowBarTip(false) end end,
	  target = function() return { Visible(_G.QuestKillXPBar), Visible(_G.QuestKillXPTip) } end,
	  -- The photo run's cut: the table and the bar's left part under it, not
	  -- the bar's whole width (a thin strip with a small table, user).
	  photoRect = function()
		local bar, tip = Visible(_G.QuestKillXPBar), Visible(_G.QuestKillXPTip)
		if not (bar and tip) then return end
		local l, b = Rect(bar)
		local tl, _, tr, tt = Rect(tip)
		return l, b, tr, tt
	  end,
	  text = Gold("Your XP at a glance") .. "\n"
		.. Sq(0.58, 0, 0.55) .. "  this level's XP\n"
		.. Sq(0.95, 0.45, 0.1) .. "  the part from kills\n"
		.. Sq(0.3, 1, 0.3) .. "  ready quests: XP when you hand them in\n"
		.. Sq(1, 0.82, 0.1) .. "  tracked quests not done yet\n"
		.. Sq(0.2, 0.6, 1) .. "  rested bonus\n\n"
		.. Gold("Right-click") .. " the bar: this table.   " .. Gold("Click") .. ": every zone and level." },
	{ title = "Quests for you",
	  target = function() return Visible(MinimapButton()) end,
	  text = Gold("Where to quest next?") .. "\n"
		.. Icon("Interface\\Icons\\INV_Misc_Book_08") .. "  This button opens " .. White("Quests for you") .. ":\n"
		.. "zones and dungeons with quests for your level." },
	{ title = "Quests for you", zones = true,
	  enter = function()
		if ns.ShowZonesTab then ns.ShowZonesTab() end
		if ns.ShowZonePreview then ns.ShowZonePreview(true) end
	  end,
	  leave = function() if ns.ShowZonePreview then ns.ShowZonePreview(false) end end,
	  target = function()
		local win = Visible((Zones()))
		return win and { win, ns.ShowZonePreview and Visible(ns.ShowZonePreview(true)) }
	  end,
	  text = function()
		return Gold("Quests for you") .. "\n"
			.. White("Zones") .. " and " .. White("Dungeons") .. " tabs, lowest level first\n"
			.. DOT .. "each row: levels, quests, how many are in your log\n"
			.. DOT .. Mark("elite") .. " elite quests   " .. Mark("dungeon") .. " dungeon quests, or chains that lead to one\n\n"
			.. LEVELS .. "\n\n"
			.. Gold("Hover") .. " a zone: its quests beside the window, yours on a yellow band.\n"
			.. Gold("Right-click") .. " a zone: open it on the world map.\n"
			.. Icon("Interface\\Buttons\\UI-CheckBox-Check") .. " Untick a row: it moves down to " .. White("Hidden zones") .. "."
	  end },
	{ title = "A zone's quests", zones = true,
	  enter = function() if ns.ShowFirstZoneQuests then ns.ShowFirstZoneQuests(true) end end,
	  leave = function() if ns.ShowFirstZoneQuests then ns.ShowFirstZoneQuests(false) end end,
	  target = function()
		local win, list = Zones()
		-- A quest page the player opened from the list is lit too.
		return Visible(list) and { Visible(win), Visible(list), Visible(_G.QuestWowheadBox) }
	  end,
	  text = function()
		return Gold("A zone's quests") .. "\n"
			.. Gold("Click") .. " a zone: its quests open beside the list.\n"
			.. DOT .. Mark("elite") .. " an elite (group) quest\n"
			.. DOT .. Mark("dungeon") .. " a dungeon quest, or a chain that leads to one\n\n"
			.. Grey("Status \"Active\": you already have that quest. A dungeon's own list has no signs.")
	  end },
	{ title = "Quest chains", zones = true,
	  enter = function() if ns.ShowFirstChain then ns.ShowFirstChain(true) end end,
	  leave = function()
		if ns.ShowFirstChain then ns.ShowFirstChain(false) end
		if ns.ShowFirstZoneQuests then ns.ShowFirstZoneQuests(false) end
	  end,
	  target = function()
		local win, list = Zones()
		local chain = ns.ChainFrame and Visible(ns.ChainFrame())
		return chain and { Visible(win), Visible(list), chain }
	  end,
	  text = Gold("The whole chain") .. "\n"
		.. Gold("Hover") .. " a quest that is part of a chain: every step of it opens beside the list.\n"
		.. DOT .. Sq(1, 0.82, 0) .. " the quest you pointed at\n"
		.. DOT .. Sq(0.3, 1, 0.3) .. " quests you have done\n"
		.. DOT .. "on top: the dungeon the chain leads to\n\n"
		.. Gold("Click") .. " a quest in it: its page." },
	{ title = "Quest page", zones = true,
	  enter = function()
		if ns.ShowFirstZoneQuests then ns.ShowFirstZoneQuests(true) end
		local q = ns.FirstListedQuest and ns.FirstListedQuest()
		if q and _G.QuestKillXP_ShowQuest then pcall(_G.QuestKillXP_ShowQuest, q) end
		-- The page under the zone's quest list (the place the user showed),
		-- not over the table; its own place is put back when the step is left.
		local box, _, list = _G.QuestWowheadBox, Zones()
		if Visible(box) and Visible(list) then
			box.qkxOldPoints = {}
			for i = 1, box:GetNumPoints() do box.qkxOldPoints[i] = { box:GetPoint(i) } end
			box:ClearAllPoints()
			box:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 0, -6)
		end
	  end,
	  leave = function()
		local box = _G.QuestWowheadBox
		if box then
			box:Hide()
			if box.qkxOldPoints then
				box:ClearAllPoints()
				for _, p in ipairs(box.qkxOldPoints) do box:SetPoint(unpack(p)) end
				box.qkxOldPoints = nil
			end
		end
		if ns.ShowFirstZoneQuests then ns.ShowFirstZoneQuests(false) end
	  end,
	  target = function()
		local win, list = Zones()
		return Visible(_G.QuestWowheadBox) and { Visible(win), Visible(list), Visible(_G.QuestWowheadBox) }
	  end,
	  text = Gold("Click a quest: its page") .. "\n"
		.. DOT .. "objectives, description, rewards\n"
		.. DOT .. "a Wowhead link: " .. White("Ctrl+C") .. " to copy" },
	{ title = "Level range", zones = true,
	  enter = function() if ns.ShowZoneSettings then ns.ShowZoneSettings(true) end end,
	  leave = function() if ns.ShowZoneSettings then ns.ShowZoneSettings(false) end end,
	  target = function()
		local _, _, set = Zones()
		return Visible(set)
	  end,
	  text = Gold("Choose your level range") .. "\n"
		.. Icon("Interface\\Icons\\INV_Misc_Gear_01") .. "  The cogwheel opens this box:\n"
		.. DOT .. White("Levels below") .. ": how far under your level to look\n"
		.. DOT .. White("Levels above") .. ": how far over it\n"
		.. DOT .. White("Show hidden quests") .. ": bring back quests you hid in Questie\n\n"
		.. Grey("Only this window uses the range; Questie's level settings don't change it.") },
	-- A picture, big, in the middle of the screen: the world map with a quest
	-- icon, our arrow from it (a gap at the icon so it stays visible) to the
	-- quest page that click opened. arrow: icon x, y -> page x, y in the
	-- picture's 1024-wide pixels.
	{ title = "Quests on the map", big = true,
	  -- crop: the part shown (x1, y1, x2, y2 in the same pixels), zoomed in
	  -- (user: too small to see): the map's middle, the quest list, the page.
	  picture = { "Interface\\AddOns\\QuestAssistant\\Media\\MapClick", 453 / 512, arrow = { 286, 256, 784, 214 },
		crop = { 140, 56, 1024, 400 } },
	  text = Gold("Quests you haven't taken yet") .. "\n"
		.. Gold("Click") .. " a " .. Icon("Interface\\GossipFrame\\AvailableQuestIcon")
		.. " quest icon on the world map or the minimap: its page opens, with objectives, rewards "
		.. "and a Wowhead link (" .. White("Ctrl+C") .. " to copy)." },
	{ title = "Quest tracker",
	  enter = function()
		ns.trackerTour = true
		if ns.UpdateTrackerXP then pcall(ns.UpdateTrackerXP) end
	  end,
	  leave = function()
		ns.trackerTour = nil
		if ns.UpdateTrackerXP then pcall(ns.UpdateTrackerXP) end
	  end,
	  target = function()
		local tr = Visible(_G.Questie_BaseFrame) or Visible(_G.ObjectiveTrackerFrame)
		return tr and { tr,
			Visible(_G.QuestKillXPTrackerColumn), Visible(_G.QuestKillXPTrackerColumn2) }
	  end,
	  text = function()
		return Gold("Your quest tracker, sorted") .. "\n"
			.. DOT .. "XP of every quest, in a column of its own\n"
			.. DOT .. Mark("elite") .. " elite quests   " .. Mark("dungeon") .. " dungeon quests, or chains that lead to one\n"
			.. DOT .. "totals at the bottom: " .. Sq(0.4, 1, 0.4) .. " Ready   " .. Sq(1, 0.82, 0) .. " In progress\n\n"
			.. Gold("Order") .. "\n"
			.. "  1.  unfinished quests, lowest level first\n"
			.. "  2.  " .. "|cff66ff66Ready to turn in|r" .. ": below the green line, dimmed"
			.. ((ns.db and ns.db.trackerAlways) and "" or ("\n\n" .. Grey("The column shows while the mouse is over the tracker.")))
	  end },
	{ title = "Mob tooltips",
	  enter = function() ExampleTooltip(true) end,
	  leave = function() ExampleTooltip(false) end,
	  target = function() return Visible(exampleTip) end,
	  text = Gold("How many more to kill?") .. "\n"
		.. Gold("Hover") .. " a mob your quest needs. Its tooltip gets two lines:\n"
		.. DOT .. White("Killed") .. ": kills for this quest so far, and their XP\n"
		.. DOT .. White("Left") .. ": kills still needed, and the XP they'll bring\n\n"
		.. Grey("The tooltip shown here is an example.") },
	{ title = "/way",
	  enter = function() if ns.WayDemo then ns.WayDemo(true) end end,
	  leave = function() if ns.WayDemo then ns.WayDemo(false) end end,
	  target = function() return Visible(_G.QuestKillXPArrow) end,
	  text = Gold("Find a spot by its coordinates") .. "\n"
		.. "A guide or chat says " .. White("\"the cave is at 57, 55\"") .. "?\n"
		.. "  1.  Type " .. White("/way 57 55") .. "\n"
		.. "  2.  " .. Icon("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1") .. " a star appears on the map and minimap\n"
		.. "  3.  this arrow leads you there, with the distance\n\n"
		.. Grey("The star goes away once you reach it. An example star is set just east of you now.") },
	{ title = "Settings",
	  enter = function() OpenSettings(true) end,
	  leave = function() OpenSettings(false) end,
	  target = function() return Visible(_G.SettingsPanel) end,
	  mark = OurListEntry,
	  text = Gold("Settings") .. "\n"
		.. White("Esc > Options > AddOns > Quest Assistant") .. Grey(" (framed on the left)") .. "\n"
		.. DOT .. "turn the XP on the tracker on or off\n"
		.. DOT .. White("Show intro again") .. ": this tour\n\n"
		.. "|cff66ff66That's all. Good luck out there!|r" },
}

local function Done(seen)
	if seen then
		QuestAssistantGlobal = type(QuestAssistantGlobal) == "table" and QuestAssistantGlobal or {}
		QuestAssistantGlobal.introDone = true
	end
	local s = cur and STEPS[cur]
	if s and s.leave then pcall(s.leave) end
	SyncZones(false)
	cur = nil
	ns.introPhotos = nil
	if ns.photoUnzoom then pcall(ns.photoUnzoom) end   -- the photo run's hidden card back
	if tour then tour:Hide() end
end

-- The lit area on UIParent's scale, padded: one frame, or the box around several.
local function Rect(t)
	if type(t) ~= "table" then return end
	local list = t.GetLeft and { t } or t
	local l, b, r, tp
	local k0 = UIParent:GetEffectiveScale()
	for _, f in pairs(list) do
		if f and f.GetLeft and f:GetLeft() then
			local k = f:GetEffectiveScale() / k0
			local fl, fr, ft, fb = f:GetLeft() * k, f:GetRight() * k, f:GetTop() * k, f:GetBottom() * k
			l, r = math.min(l or fl, fl), math.max(r or fr, fr)
			b, tp = math.min(b or fb, fb), math.max(tp or ft, ft)
		end
	end
	if not l then return end
	return l - PAD, b - PAD, r + PAD, tp + PAD
end

-- A second gold frame inside the lit part, around one thing in it
-- (step.mark: our line in the Options window's AddOns list).
local function PlaceMark(s)
	local m = tour.mark
	local l, b, r, t = Rect(s.mark and s.mark())
	if not l then
		for _, e in ipairs(m) do e:Hide() end
		return
	end
	l, b, r, t = l + 3, b + 3, r - 3, t - 3      -- Rect's padding, less
	m[1]:SetPoint("BOTTOMLEFT", tour, "BOTTOMLEFT", l, t - 2)
	m[1]:SetPoint("TOPRIGHT", tour, "BOTTOMLEFT", r, t)
	m[2]:SetPoint("BOTTOMLEFT", tour, "BOTTOMLEFT", l, b)
	m[2]:SetPoint("TOPRIGHT", tour, "BOTTOMLEFT", r, b + 2)
	m[3]:SetPoint("BOTTOMLEFT", tour, "BOTTOMLEFT", l, b)
	m[3]:SetPoint("TOPRIGHT", tour, "BOTTOMLEFT", l + 2, t)
	m[4]:SetPoint("BOTTOMLEFT", tour, "BOTTOMLEFT", r - 2, b)
	m[4]:SetPoint("TOPRIGHT", tour, "BOTTOMLEFT", r, t)
	for _, e in ipairs(m) do e:Show() end
end

local function Layout()
	local s = cur and STEPS[cur]
	if not s then return end
	PlaceMark(s)
	local W, H = UIParent:GetWidth(), UIParent:GetHeight()
	local l, b, r, t = Rect(s.target and s.target())
	local d = tour.dims
	for _, x in ipairs(d) do x:ClearAllPoints() end
	local hl = tour.lit
	if not l then
		d[1]:SetAllPoints(tour)
		for i = 2, 4 do d[i]:Hide() end
		d[1]:Show()
		for _, e in ipairs(hl) do e:Hide() end
		tour.arrow:Hide()
		tour.card:ClearAllPoints()
		-- A big picture exactly in the middle; other cards a little above it.
		tour.card:SetPoint("CENTER", UIParent, "CENTER", 0, s.big and 0 or 60)
		return
	end
	l, b = math.max(0, l), math.max(0, b)
	r, t = math.min(W, r), math.min(H, t)
	-- Dimmed all around the lit part: above, below, left, right.
	d[1]:SetPoint("BOTTOMLEFT", tour, "BOTTOMLEFT", 0, t)
	d[1]:SetPoint("TOPRIGHT", tour, "TOPRIGHT", 0, 0)
	d[2]:SetPoint("BOTTOMLEFT", tour, "BOTTOMLEFT", 0, 0)
	d[2]:SetPoint("TOPRIGHT", tour, "BOTTOMLEFT", W, b)
	d[3]:SetPoint("BOTTOMLEFT", tour, "BOTTOMLEFT", 0, b)
	d[3]:SetPoint("TOPRIGHT", tour, "BOTTOMLEFT", l, t)
	d[4]:SetPoint("BOTTOMLEFT", tour, "BOTTOMLEFT", r, b)
	d[4]:SetPoint("TOPRIGHT", tour, "BOTTOMLEFT", W, t)
	for _, x in ipairs(d) do x:Show() end
	hl[1]:SetPoint("BOTTOMLEFT", tour, "BOTTOMLEFT", l, t - 2)
	hl[1]:SetPoint("TOPRIGHT", tour, "BOTTOMLEFT", r, t)
	hl[2]:SetPoint("BOTTOMLEFT", tour, "BOTTOMLEFT", l, b)
	hl[2]:SetPoint("TOPRIGHT", tour, "BOTTOMLEFT", r, b + 2)
	hl[3]:SetPoint("BOTTOMLEFT", tour, "BOTTOMLEFT", l, b)
	hl[3]:SetPoint("TOPRIGHT", tour, "BOTTOMLEFT", l + 2, t)
	hl[4]:SetPoint("BOTTOMLEFT", tour, "BOTTOMLEFT", r - 2, b)
	hl[4]:SetPoint("TOPRIGHT", tour, "BOTTOMLEFT", r, t)
	for _, e in ipairs(hl) do e:Show() end
	-- The card beside the lit part where there is most room: above or below
	-- it, else left or right of it (a tall part like the tracker); the arrow
	-- between them, pointing at it.
	local card, arrow = tour.card, tour.arrow
	local ch = card:GetHeight() or 120
	local room = { up = H - t, down = b, left = l, right = W - r }
	card:ClearAllPoints()
	arrow:ClearAllPoints()
	local need = ch + 60
	if room.up >= need or room.down >= need then
		local cw = card:GetWidth() or CARD_W
		local cx = math.max(cw / 2 + 10, math.min(W - cw / 2 - 10, (l + r) / 2))
		local ax = math.max(l + 12, math.min(r - 12, (l + r) / 2))
		if room.up >= need and (room.up >= room.down or room.down < need) then
			card:SetPoint("BOTTOM", tour, "BOTTOMLEFT", cx, t + 48)
			arrow:SetPoint("BOTTOM", tour, "BOTTOMLEFT", ax, t + 4)
			arrow:SetRotation(math.pi)          -- pointing down
		else
			card:SetPoint("TOP", tour, "BOTTOMLEFT", cx, b - 48)
			arrow:SetPoint("TOP", tour, "BOTTOMLEFT", ax, b - 4)
			arrow:SetRotation(0)                -- pointing up
		end
	else
		local cy = math.max(ch / 2 + 10, math.min(H - ch / 2 - 10, (b + t) / 2))
		local ay = math.max(b + 12, math.min(t - 12, (b + t) / 2))
		if room.left >= room.right then
			card:SetPoint("RIGHT", tour, "BOTTOMLEFT", l - 48, cy)
			arrow:SetPoint("RIGHT", tour, "BOTTOMLEFT", l - 4, ay)
			arrow:SetRotation(-math.pi / 2)     -- pointing right
		else
			card:SetPoint("LEFT", tour, "BOTTOMLEFT", r + 48, cy)
			arrow:SetPoint("LEFT", tour, "BOTTOMLEFT", r + 4, ay)
			arrow:SetRotation(math.pi / 2)      -- pointing left
		end
	end
	arrow:Show()
end

local Show, ShowScene

local function MakeTour()
	tour = CreateFrame("Frame", "QuestKillXPIntro", UIParent)
	tour:SetAllPoints(UIParent)
	tour:SetFrameStrata("FULLSCREEN_DIALOG")
	tour.dims = {}
	for i = 1, 4 do
		-- Frames, not textures: they catch clicks outside the lit part.
		local f = CreateFrame("Frame", nil, tour)
		f:EnableMouse(true)
		local tx = f:CreateTexture(nil, "BACKGROUND")
		tx:SetAllPoints(f)
		tx:SetColorTexture(0, 0, 0, 0.55)
		tour.dims[i] = f
	end
	-- The gold frame and the arrow above the dimming (a frame's own textures
	-- draw under its child frames).
	local top = CreateFrame("Frame", nil, tour)
	top:SetAllPoints(tour)
	top:SetFrameLevel(tour:GetFrameLevel() + 5)
	tour.lit = {}
	for i = 1, 4 do
		local tx = top:CreateTexture(nil, "OVERLAY")
		tx:SetColorTexture(1, 0.82, 0, 1)
		tour.lit[i] = tx
	end
	tour.mark = {}
	for i = 1, 4 do
		local tx = top:CreateTexture(nil, "OVERLAY")
		tx:SetColorTexture(1, 0.82, 0, 1)
		tx:Hide()
		tour.mark[i] = tx
	end
	local arrow = top:CreateTexture(nil, "OVERLAY")
	arrow:SetSize(48, 48)
	arrow:SetTexture("Interface\\Minimap\\MinimapArrow")
	arrow:SetVertexColor(1, 0.82, 0)
	tour.arrow = arrow

	local card = CreateFrame("Frame", nil, tour, BackdropTemplateMixin and "BackdropTemplate" or nil)
	card:SetWidth(CARD_W)
	card:SetFrameLevel(tour:GetFrameLevel() + 10)
	card:EnableMouse(true)
	if card.SetBackdrop then
		card:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 12,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		card:SetBackdropColor(0, 0, 0, 0.92)
		card:SetBackdropBorderColor(0.6, 0.5, 0.3, 1)
	end
	local head = card:CreateTexture(nil, "BORDER")
	head:SetPoint("TOPLEFT", 4, -4)
	head:SetPoint("TOPRIGHT", -4, -4)
	head:SetHeight(20)
	head:SetColorTexture(0.45, 0.32, 0.08, 0.85)
	card.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	card.title:SetPoint("LEFT", head, "LEFT", 8, 0)
	card.count = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	card.count:SetPoint("RIGHT", head, "RIGHT", -8, 0)
	card.count:SetTextColor(0.9, 0.8, 0.5)
	-- The welcome picture: the game's own loading-screen art of your side's
	-- continent, dimmed, with your character and your pet on it, waving.
	local scene = CreateFrame("Frame", nil, card)
	scene:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 2, -6)
	scene:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT", -2, -6)
	scene:SetHeight(SCENE_H)
	if scene.SetClipsChildren then scene:SetClipsChildren(true) end
	scene.art = scene:CreateTexture(nil, "BACKGROUND")
	scene.art:SetAllPoints(scene)
	scene.art:SetTexCoord(0, 1, 0.2, 0.8)
	scene.shade = scene:CreateTexture(nil, "BORDER")
	scene.shade:SetAllPoints(scene)
	scene.shade:SetColorTexture(0, 0, 0, 0.35)
	scene.edge = scene:CreateTexture(nil, "OVERLAY")
	scene.edge:SetColorTexture(unpack(LINE))
	scene.edge:SetHeight(1)
	scene.edge:SetPoint("BOTTOMLEFT")
	scene.edge:SetPoint("BOTTOMRIGHT")
	scene.hero = CreateFrame("PlayerModel", nil, scene)
	scene.hero:SetSize(150, SCENE_H)
	scene.hero:SetPoint("BOTTOM", scene, "BOTTOM", -40, 0)
	scene.pet = CreateFrame("PlayerModel", nil, scene)
	scene.pet:SetSize(130, SCENE_H * 0.8)
	scene.pet:SetPoint("BOTTOM", scene, "BOTTOM", 70, 0)
	scene:Hide()
	card.scene = scene
	-- A picture (e.g. the world map with a quest icon clicked), for wide cards,
	-- and an arrow drawn over it (a line and a head).
	card.pic = card:CreateTexture(nil, "ARTWORK")
	card.pic:Hide()
	if card.CreateLine then
		card.picLine = card:CreateLine(nil, "OVERLAY")
		card.picLine:SetThickness(4)
		card.picLine:SetColorTexture(1, 0.82, 0, 1)
		card.picLine:Hide()
	end
	card.picHead = card:CreateTexture(nil, "OVERLAY")
	card.picHead:SetSize(30, 30)
	card.picHead:SetTexture("Interface\\Minimap\\MinimapArrow")
	card.picHead:SetVertexColor(1, 0.82, 0)
	card.picHead:Hide()
	card.text = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	card.text:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 6, -10)
	card.text:SetWidth(CARD_W - 28)
	card.text:SetJustifyH("LEFT")
	card.text:SetSpacing(3)
	local line = card:CreateTexture(nil, "BORDER")
	line:SetColorTexture(unpack(LINE))
	line:SetHeight(1)
	local function Btn(text, onClick)
		local b = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
		b:SetSize(70, 22)
		b:SetText(text)
		b:SetScript("OnClick", onClick)
		return b
	end
	card.skip = Btn("Skip", function() Done(true) end)
	card.back = Btn("Back", function() Show(cur - 1, -1) end)
	card.next = Btn("Next", function()
		if cur >= #STEPS then Done(true) else Show(cur + 1, 1) end
	end)
	card.next:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -10, 10)
	card.back:SetPoint("RIGHT", card.next, "LEFT", -6, 0)
	card.skip:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 10, 10)
	line:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 6, 40)
	line:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -6, 40)
	tour.card = card

	-- Follows the lit part (a window may move or redraw); the gold pulses.
	local wait, clock = 0, 0
	tour:SetScript("OnUpdate", function(_, elapsed)
		clock = clock + elapsed
		local a = 0.55 + 0.45 * math.abs(math.sin(clock * 2.5))
		for _, e in ipairs(tour.lit) do e:SetAlpha(a) end
		for _, e in ipairs(tour.mark) do e:SetAlpha(1.55 - a) end   -- pulses against the outer frame
		tour.arrow:SetAlpha(a)
		wait = wait - elapsed
		if wait <= 0 then
			wait = 0.25
			Layout()
		end
	end)
	tour:Hide()
end

-- The welcome picture: art (or a warm dark backing if the client lacks it),
-- your character waving, your pet beside you.
ShowScene = function(scene)
	local horde = UnitFactionGroup and UnitFactionGroup("player") == "Horde"
	local ok = scene.art:SetTexture(horde and "Interface\\Glues\\LoadingScreens\\LoadScreenKalimdor"
		or "Interface\\Glues\\LoadingScreens\\LoadScreenEasternKingdom")
	if ok == false then scene.art:SetColorTexture(0.14, 0.1, 0.05, 1) end
	scene:Show()
	local hero, pet = scene.hero, scene.pet
	pcall(hero.ClearModel, hero)
	pcall(hero.SetUnit, hero, "player")
	pcall(hero.SetFacing, hero, 0.45)
	-- Wave (the emote's animation) once the model has loaded.
	C_Timer.After(0.3, function() pcall(hero.SetAnimation, hero, 67) end)
	if UnitExists("pet") then
		pcall(pet.ClearModel, pet)
		pcall(pet.SetUnit, pet, "pet")
		pcall(pet.SetFacing, pet, -0.6)
		pet:Show()
	else
		pet:Hide()
	end
end

-- Step i; dir: +1 / -1, the way to go past a step whose part is not there.
Show = function(i, dir)
	if not tour then MakeTour() end
	local old = cur and STEPS[cur]
	if old and old.leave then pcall(old.leave) end
	cur = nil
	dir = dir or 1
	while STEPS[i] do
		local s = STEPS[i]
		SyncZones(s.zones)
		if s.enter then pcall(s.enter) end
		if not s.target or Rect(s.target()) then break end
		if s.leave then pcall(s.leave) end
		i = i + dir
	end
	if not STEPS[i] then
		if dir < 0 then return Show(1, 1) end
		return Done(true)
	end
	cur = i
	local s = STEPS[i]
	local card = tour.card
	card.title:SetText(s.title)
	card.count:SetText(i .. " / " .. #STEPS)
	card.text:SetText(type(s.text) == "function" and s.text() or s.text)
	card.back:SetEnabled(i > 1)
	card.next:SetText(i == #STEPS and "Done" or "Next")
	-- Wide for a picture; the welcome scene or the picture on top, the text under it.
	local width = s.wide and WIDE_W or CARD_W
	-- Big: the picture as large as the screen allows (its text and buttons
	-- under it need about 170), the card in the middle of the screen.
	local bigPicW
	if s.big and s.picture then
		local c = s.picture.crop or { 0, 0, 1024, s.picture[2] * 512 }
		local aspect = (c[4] - c[2]) / (c[3] - c[1])
		-- Half of that (user, 2026-12-05: the whole screen was too much).
		bigPicW = math.min(UIParent:GetWidth() - 40, (UIParent:GetHeight() - 40 - 170) / aspect) / 2
		width = math.max(CARD_W, math.floor(bigPicW + 16))
	elseif s.big then
		width = math.max(CARD_W, math.min(UIParent:GetWidth() - 80, 1080))
	end
	card:SetWidth(width)
	card.text:SetWidth(width - 28)
	local sceneH = 0
	card.scene:Hide()
	card.pic:Hide()
	if card.picLine then card.picLine:Hide() end
	card.picHead:Hide()
	if s.scene then
		ShowScene(card.scene)
		sceneH = SCENE_H + 6
	elseif s.picture then
		local picW = width - 16
		-- The part shown: crop in the picture's 1024 x 512 pixels (all of it if none).
		local c = s.picture.crop or { 0, 0, 1024, s.picture[2] * 512 }
		local picH = math.floor(picW * (c[4] - c[2]) / (c[3] - c[1]))
		card.pic:SetTexture(s.picture[1])
		card.pic:SetTexCoord(c[1] / 1024, c[3] / 1024, c[2] / 512, c[4] / 512)
		card.pic:ClearAllPoints()
		card.pic:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -30)
		card.pic:SetSize(picW, picH)
		card.pic:Show()
		sceneH = picH + 6
		local a = s.picture.arrow
		if a then
			local f = picW / (c[3] - c[1])
			local x1, y1 = (a[1] - c[1]) * f, (a[2] - c[2]) * f
			local x2, y2 = (a[3] - c[1]) * f, (a[4] - c[2]) * f
			local dx, dy = x2 - x1, y2 - y1
			local len = math.sqrt(dx * dx + dy * dy)
			if len > 40 then
				local ux, uy = dx / len, dy / len
				-- A gap at the icon so it shows; the head stops short of the page.
				local sx, sy = x1 + ux * 18, y1 + uy * 18
				local ex, ey = x2 - ux * 14, y2 - uy * 14
				if card.picLine then
					card.picLine:SetStartPoint("TOPLEFT", card.pic, sx, -sy)
					card.picLine:SetEndPoint("TOPLEFT", card.pic, ex, -ey)
					card.picLine:Show()
				end
				card.picHead:ClearAllPoints()
				card.picHead:SetPoint("CENTER", card.pic, "TOPLEFT", ex, -ey)
				-- The arrow texture points up; turn it along the line (y grows down in the picture).
				card.picHead:SetRotation(math.atan2(-dy, dx) - math.pi / 2)
				card.picHead:Show()
			end
		end
	end
	card.text:ClearAllPoints()
	card.text:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -24 - sceneH - 10)
	card:SetHeight(20 + sceneH + 10 + (card.text:GetStringHeight() or 40) + 16 + 40)
	tour:Show()
	-- Windows opened by enter lay themselves out over the next frame.
	C_Timer.After(0.05, Layout)
	Layout()
end

local function Start()
	if InCombatLockdown and InCombatLockdown() then return end
	Show(1, 1)
end

-- Photo mode ("Screenshot the intro", author only): the tour goes through every
-- step by itself and takes a game screenshot of each (Screenshots folder),
-- for showing the tour to others. Stops if the tour is closed or a fight starts.
-- Each shot also notes where the step's lit part is (no lit part: the card),
-- on UIParent's scale, in QuestAssistantGlobal.photos: tools/crop_tour.py cuts
-- each screenshot around it (user: the shown thing big, not the whole screen).
-- ns.introPhotos hides the author's own button on the settings shot.
local function PhotoNote()
	local s = cur and STEPS[cur]
	if not s then return end
	local l, b, r, t
	if s.photoRect then l, b, r, t = s.photoRect() end
	if not l then l, b, r, t = Rect(s.target and s.target()) end
	if not l then l, b, r, t = Rect(tour.card) end
	local list = QuestAssistantGlobal.photos
	list[#list + 1] = { step = cur, title = s.title, when = date("%m%d%y_%H%M%S"),
		w = UIParent:GetWidth(), h = UIParent:GetHeight(), l = l, b = b, r = r, t = t }
end

-- For each shot (user, 2026-12-07): no tour card, arrow or dimming on it
-- (useful in the game, they steal the eye in a picture), except on steps
-- with nothing lit: there the card is the picture. The game's scale stays as
-- it is (scaling the whole interface up blew up the whole screen); the cut
-- around the shown thing is made afterwards.
ns.photoUnzoom = function()
	if tour then tour:SetAlpha(1) end
end

local function StartPhotos()
	if InCombatLockdown and InCombatLockdown() then return end
	ns.introPhotos = true
	QuestAssistantGlobal = type(QuestAssistantGlobal) == "table" and QuestAssistantGlobal or {}
	QuestAssistantGlobal.photos = {}
	Show(1, 1)
	local function Running() return cur and tour and tour:IsShown() end
	local function Shoot()
		if not Running() then return end
		local s = STEPS[cur]
		local lit = s.target and Rect(s.target())
		if lit then tour:SetAlpha(0) end
		C_Timer.After(0.3, function()
			if Running() then
				pcall(PhotoNote)
				Screenshot()
			end
			C_Timer.After(0.8, function()
				if tour then tour:SetAlpha(1) end
				if not Running() then return end
				if cur >= #STEPS then Done(true) return end
				Show(cur + 1, 1)
				C_Timer.After(2, Shoot)
			end)
		end)
	end
	C_Timer.After(2.5, Shoot)   -- the welcome scene's models load first
end

-- ------------------------------------------------------------ for QuestKillXP.lua
ns.StartIntro, ns.StartIntroPhotos = Start, StartPhotos

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
local pausedAt
ev:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_LOGIN" then
		QuestAssistantGlobal = type(QuestAssistantGlobal) == "table" and QuestAssistantGlobal or {}
		if not QuestAssistantGlobal.introDone then
			-- After the addon's own parts are placed (the XP bar at +2 s).
			C_Timer.After(6, function() if not cur then Start() end end)
		end
	elseif event == "PLAYER_REGEN_DISABLED" then
		-- A fight: out of the way (with what it opened), back where it was afterwards.
		if cur and tour and tour:IsShown() then
			pausedAt = cur
			local s = STEPS[cur]
			if s and s.leave then pcall(s.leave) end
			SyncZones(false)
			cur = nil
			tour:Hide()
		end
	elseif event == "PLAYER_REGEN_ENABLED" then
		if pausedAt then
			local i = pausedAt
			pausedAt = nil
			Show(i, 1)
		end
	end
end)

end)
