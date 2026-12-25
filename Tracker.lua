-- Quest Kill XP: on the game's quest tracker, the XP of each quest, ready
-- quests dimmed, and the order (not done first, lowest level on top).
-- Moved out of QuestKillXP.lua (200-locals limit of its main chunk).
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
-- Run once the saved settings are read, not at all while turned off (Guard.lua).
ns.Run(function()
local Plain, Num, Try = ns.Plain, ns.Num, ns.Try
local QuestRewardXP, log = ns.QuestRewardXP, ns.log
-- The saved table (QuestAssistantDB), read through: it is set on login.
local DB = setmetatable({}, {
	__index = function(_, k) return ns.db and ns.db[k] end,
	__newindex = function(_, k, v) if ns.db then ns.db[k] = v end end,
})

-- ------------------------------------------------------------ tracker XP
-- On the game's quest tracker: the XP each quest that is ready to hand in
-- gives, right of its title line, and their total under the list. The
-- tracker's inner frames are not known here: its title lines are found by
-- their text (the quest's title), and our labels sit over it on UIParent.
local trackLabels, trackTotal, trackHolder = {}, nil, nil
local readyDivider   -- the "Ready to turn in" line between unfinished and ready quests

-- Tracker parts of ready quests drawn at half alpha (restored when no longer).
local trackDimmed = {}

local function IsUnder(obj, frame)
	local p = obj and obj.GetParent and obj:GetParent()
	for _ = 1, 5 do
		if not p then return false end
		if p == frame then return true end
		p = p.GetParent and p:GetParent()
	end
	return false
end

-- Our labels' frame: on the tracker's strata, above its frames.
local function TrackHolder(tracker)
	if not trackHolder then
		trackHolder = CreateFrame("Frame", nil, UIParent)
		trackHolder:SetAllPoints(UIParent)
	end
	if tracker then
		trackHolder:SetFrameStrata(tracker:GetFrameStrata())
		trackHolder:SetFrameLevel(math.min(10000, tracker:GetFrameLevel() + 50))
	end
	return trackHolder
end

local function TrackLabel(i)
	local l = trackLabels[i]
	if l then return l end
	l = TrackHolder():CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	l:SetTextColor(0.75, 0.55, 1)
	l:SetJustifyH("RIGHT")
	trackLabels[i] = l
	return l
end

-- Every shown FontString under a frame, with its text.
local function CollectTexts(frame, out, depth)
	if depth > 12 then return end
	local okR, regions = pcall(function() return { frame:GetRegions() } end)
	for _, r in ipairs(okR and regions or {}) do
		local okT, kind = pcall(r.GetObjectType, r)
		if okT and kind == "FontString" and r:IsVisible() then
			local okX, text = pcall(r.GetText, r)
			text = okX and Plain(text)
			if type(text) == "string" and text ~= "" then out[#out + 1] = { fs = r, text = text } end
		end
	end
	local okC, children = pcall(function() return { frame:GetChildren() } end)
	for _, c in ipairs(okC and children or {}) do
		local okV, shown = pcall(c.IsVisible, c)
		if okV and shown then CollectTexts(c, out, depth + 1) end
	end
end

-- Only the lines seen inside the tracker's own frame: Questie's list keeps
-- lines below its bottom edge "shown" (clipped), and their XP stood far
-- under the list (seen in game 2026-12-04).
local function CollectSeen(tracker)
	local out = {}
	CollectTexts(tracker, out, 0)
	if tracker ~= _G.Questie_BaseFrame then return out end   -- the game's: as it was
	local top, bottom = tracker:GetTop(), tracker:GetBottom()
	if not (top and bottom) then return out end
	local seen = {}
	for _, t in ipairs(out) do
		local s = t.fs:GetEffectiveScale() / tracker:GetEffectiveScale()
		local ft, fb = t.fs:GetTop(), t.fs:GetBottom()
		if ft and fb and fb * s >= bottom - 2 and ft * s <= top + 2 then seen[#seen + 1] = t end
	end
	return seen
end

-- Our look on the tracker: always there by default (DB.trackerAlways, set on
-- login in QuestKillXP.lua). Option "Only under the mouse" turns that off; not
-- hovered then: the game's own tracker, nothing of ours on it.
local trackHover = false
local trackArea          -- {l, r, t, b} on UIParent: where the mouse counts as over the tracker

-- The quest a tracker title line belongs to, by ID: a translation addon
-- (Ukrainian titles in the tracker, English in the quest log) left every
-- title unmatched by name, the XP column empty (user, 2026-12-05). The
-- game's tracker: the block's own title (block.HeaderText, block.id).
-- Questie's: a quest line (mode "quest") with its Quest.
local function TitleQuestID(fs)
	local okP, p = pcall(fs.GetParent, fs)
	if not okP or type(p) ~= "table" then return nil end
	if p.HeaderText == fs and type(p.id) == "number" then return p.id end
	local q = p.Quest
	if p.mode == "quest" and type(q) == "table" and type(q.Id) == "number" then return q.Id end
	return nil
end

-- The log quest a tracker line stands for: by ID when the line has one,
-- else by its title text. nil for objective lines and others.
local function MatchQuest(t, list)
	if t.text:find("^%s*%-") then return nil end
	local id = TitleQuestID(t.fs)
	if id then
		for _, r in ipairs(list) do
			if not r.used and r.id == id then return r end
		end
	end
	local bare = t.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		:gsub("^%s*%[[^%]]*%]%s*", ""):gsub("%s+$", "")
	local short = bare:gsub("%s*%([^%)]*%)$", "")
	for _, r in ipairs(list) do
		if not r.used and (bare == r.title or short == r.title) then return r end
	end
	return nil
end

-- The sums of the quests the tracker lists, as UpdateTrackerXP counts them,
-- without drawing anything (the XP bar shows them while the tracker is plain).
-- Also the bottom of its lines.
local function SumsOnly(tracker)
	local ready, pending, n, lowest = 0, 0, 0, nil
	local quests = {}
	for q, info in pairs(log) do
		if type(info.title) == "string" then
			local xp = QuestRewardXP(q)
			local watched = true
			if C_QuestLog and C_QuestLog.GetQuestWatchType then
				local ok, v = pcall(C_QuestLog.GetQuestWatchType, q)
				if ok then watched = Plain(v) ~= nil end
			end
			if xp and watched then quests[#quests + 1] = { id = q, title = info.title, xp = xp, done = info.complete } end
		end
	end
	local texts = CollectSeen(tracker)
	local scale = tracker:GetEffectiveScale() / UIParent:GetEffectiveScale()
	for _, t in ipairs(texts) do
		local b = t.fs:GetBottom()
		if b and (not lowest or b * scale < lowest) then lowest = b * scale end
		local r = MatchQuest(t, quests)
		if r then
			r.used = true
			n = n + 1
			if r.done then ready = ready + r.xp else pending = pending + r.xp end
		end
	end
	return n, ready, pending, lowest
end

-- Room for the "In progress" row (user chose it; always on, no option, 2026-12-07): the
-- tracker's ready quests one row down. Each ready quest's own frame (block)
-- gets its anchors moved by SHIFT; a block anchored to another moved one goes
-- along with it. In combat too (user, 2026-12-25: the row lay over the quests
-- during a fight), except a block the game protects then (a quest item button
-- in it or in one below it): that one waits for the fight's end.
-- When the game lays the tracker out again, its new places are taken as the
-- originals and shifted anew; blocks no longer wanted are put back.
local ShiftBlocks
do
local SHIFT = 34   -- the row (24) and room above and below it (user: the ready row stuck to it)
local shifted = {}   -- block -> { pts = its anchors as the game set them, y1 = first one's y as we set it }

local function Points(b)
	local pts = {}
	local okN, num = pcall(b.GetNumPoints, b)
	for i = 1, (okN and num or 0) do
		local ok, p, rel, rp, x, y = pcall(b.GetPoint, b, i)
		if ok and p then pts[#pts + 1] = { p, rel, rp, x or 0, y or 0 } end
	end
	return pts
end

local function Set(b, pts, dy)
	b:ClearAllPoints()
	for _, q in ipairs(pts) do b:SetPoint(q[1], q[2], q[3], q[4], q[5] + dy) end
end

local function Chained(pts, want)
	for _, q in ipairs(pts) do if q[2] and want[q[2]] then return true end end
	return false
end

local function CanMove(b)
	if not (InCombatLockdown and InCombatLockdown()) then return true end
	local ok, prot = pcall(b.IsProtected, b)
	return ok and not prot
end

function ShiftBlocks(want)
	local moved = false
	for b, s in pairs(shifted) do
		local now = Points(b)
		local still = now[1] and math.abs(now[1][5] - s.y1) < 0.5
		if not want[b] or Chained(now, want) then
			if not still then
				shifted[b] = nil
			elseif CanMove(b) then
				pcall(Set, b, s.pts, 0)
				shifted[b] = nil
				moved = true
			end   -- else put back once it can be moved
		elseif not still then
			shifted[b] = nil   -- laid out again by the game: shifted anew below
		end
	end
	for b in pairs(want) do
		if not shifted[b] and CanMove(b) then
			local pts = Points(b)
			if pts[1] and not Chained(pts, want) and pcall(Set, b, pts, -SHIFT) then
				shifted[b] = { pts = pts, y1 = pts[1][5] - SHIFT }
				moved = true
			end
		end
	end
	return moved
end
end -- do (ready quests down)

local reShift   -- set while UpdateTrackerXP runs again after a shift
-- The share of the header picture's width that is transparent at its left
-- end (seen in game: 13 of 398 px), cut off when it is stretched.
local HEAD_CUT = 0.033

-- The tracker on screen: Questie's own when it is shown (Questie then hides
-- the game's; seen in game 2026-12-04: our column and totals were gone),
-- else the game's.
local function ShownTracker()
	local q = _G.Questie_BaseFrame
	if q and q:IsVisible() then return q, true end
	return _G.ObjectiveTrackerFrame, false
end

-- ------------------------------------------------------------ tracker height
-- A grip in the tracker's bottom right corner (user, 2026-12-05: like the
-- damage meter's): drag it to set the game's tracker height; quests that
-- do not fit are hidden by the game, as when it runs out of room. Shown
-- with our look (mouse over the tracker); not for Questie's tracker (it
-- has a sizer of its own); out of combat only (the tracker holds quest item
-- buttons). DB.trackerLimit: the height set (nil: the game's own: as long as
-- its quests need, down to the bottom of the screen).
-- The height set before 2026-12-24 (trackerHeight) is forgotten: it cut the
-- list to two quests long after it was dragged (user: "why does the height not
-- follow the number of quests by itself?").
if type(QuestAssistantDB) == "table" then QuestAssistantDB.trackerHeight = nil end
local grip
local gripSizing = false     -- the grip is being dragged
local MIN_H = 120

-- The game's tracker to the height (nil: back to the game's own). Its own
-- UpdateHeight ignores Edit Mode's height while the tracker stands in its
-- default place and stretches it to the bottom of the screen (seen in game
-- 2026-12-05: editModeHeight 800 changed nothing), so the frame's height
-- is set here; a new height lays the tracker out again (OnSizeChanged).
-- After the game's own UpdateHeight ours is put back (hook below).
-- In combat the frame can be sized only while it is not protected (no
-- protected frame tied to it): else the game blocks the call. The game
-- stretches the tracker in combat too (ManageFramePositions → UpdateHeight,
-- seen in game 2026-12-05), so the hook below must work there when it can.
local function CanSize(f)
	if not (InCombatLockdown and InCombatLockdown()) then return true end
	local ok, prot = pcall(f.IsProtected, f)
	return ok and not prot
end

local function ApplyTrackerHeight(h)
	local f = _G.ObjectiveTrackerFrame
	if not f or not CanSize(f) then return false end
	if h then
		pcall(f.SetHeight, f, h)
	elseif f.UpdateHeight then
		pcall(f.UpdateHeight, f)
	end
	return true
end

-- A zone's quests all put on the tracker (LogSections.lua's ticks): if the
-- height set leaves no room for some, it is forgotten.
function ns.TrackerRoom()
	local f, quests = _G.ObjectiveTrackerFrame, _G.QuestObjectiveTracker
	if not (DB.trackerLimit and f and quests and CanSize(f)) then return end
	if not Try(quests.HasSkippedBlocks, quests) then return end
	DB.trackerLimit = nil   -- first: the hook below would put it back
	ApplyTrackerHeight(nil)
	if ns.UpdateTrackerXP then pcall(ns.UpdateTrackerXP) end
end

do
	local f = _G.ObjectiveTrackerFrame
	if f and f.UpdateHeight and hooksecurefunc then
		hooksecurefunc(f, "UpdateHeight", function(self)
			local h = DB.trackerLimit
			if h and CanSize(self) then pcall(self.SetHeight, self, h) end
		end)
	end
end

-- The height the cursor asks for: from the tracker's top down to the cursor.
local function HeightAtCursor()
	local f = _G.ObjectiveTrackerFrame
	local top = f and f:GetTop()
	if not top then return nil end
	local _, y = GetCursorPosition()
	y = y / f:GetEffectiveScale()
	local maxH = top - 10 / f:GetEffectiveScale()
	return math.max(MIN_H, math.min(top - y + 6, maxH))
end

local function GripTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine("|cff33ff33Drag|r: resize the tracker's height", 1, 1, 1)
	GameTooltip:AddLine("|cff33ff33Right-click|r: the game's height back", 1, 1, 1)
	if InCombatLockdown and InCombatLockdown() then
		GameTooltip:AddLine("Not in combat", 1, 0.3, 0.3)
	end
	GameTooltip:Show()
end

local function MakeGrip()
	grip = CreateFrame("Button", nil, UIParent)
	grip:SetSize(16, 16)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:RegisterForClicks("RightButtonUp")
	grip:Hide()
	local wait = 0
	local function Sizing(_, elapsed)
		wait = wait + elapsed
		if wait < 0.1 then return end
		wait = 0
		local h = HeightAtCursor()
		if h and ApplyTrackerHeight(h) then
			DB.trackerLimit = h
			if ns.UpdateTrackerXP then pcall(ns.UpdateTrackerXP) end
		end
	end
	grip:SetScript("OnMouseDown", function(self, button)
		if button ~= "LeftButton" or (InCombatLockdown and InCombatLockdown()) then return end
		gripSizing = true
		wait = 0.1
		self:SetScript("OnUpdate", Sizing)
	end)
	grip:SetScript("OnMouseUp", function(self, button)
		if button ~= "LeftButton" or not gripSizing then return end
		Sizing(self, 1)
		self:SetScript("OnUpdate", nil)
		gripSizing = false
	end)
	grip:SetScript("OnClick", function()
		if InCombatLockdown and InCombatLockdown() then return end
		-- Cleared first: the hook on the game's UpdateHeight would put it back.
		DB.trackerLimit = nil
		ApplyTrackerHeight(nil)
		if ns.UpdateTrackerXP then pcall(ns.UpdateTrackerXP) end
	end)
	grip:SetScript("OnEnter", GripTooltip)
	grip:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- The grip in the corner of the area the mouse counts as over the tracker
-- (inside it, so pointing at the grip keeps our look on).
local function PlaceGrip(show, area)
	if not show or not area then
		if grip and not gripSizing then grip:Hide() end
		return
	end
	if not grip then MakeGrip() end
	-- Above other windows that may cover the tracker's bottom (a damage
	-- meter stood over the grip, seen in game 2026-12-05).
	grip:SetFrameStrata("DIALOG")
	grip:ClearAllPoints()
	grip:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", area[2] - 2, area[4] + 2)
	grip:Show()
end

-- The saved height again after login and after Edit Mode lays the tracker
-- out with its own; once more after a fight if it came during one.
do
	local ev = CreateFrame("Frame")
	ev:RegisterEvent("PLAYER_ENTERING_WORLD")
	ev:RegisterEvent("PLAYER_REGEN_ENABLED")
	pcall(ev.RegisterEvent, ev, "EDIT_MODE_LAYOUTS_UPDATED")
	ev:SetScript("OnEvent", function()
		C_Timer.After(1, function()
			if DB.trackerLimit then ApplyTrackerHeight(DB.trackerLimit) end
		end)
	end)
end

local function UpdateTrackerXP()
	local tracker, isQuestie = ShownTracker()
	local n = 0
	local total, lowest, right = 0, nil, nil
	local pendingTotal = 0
	local dimNow = {}
	local divY, divL, divR      -- where the "Ready to turn in" divider goes (none: nil)
	local colLeft, colItems     -- the XP column's left edge and its labels
	local bandL, bandR          -- the whole block, column and tracker: tints and totals plate
	local titleX                -- where the quest titles start
	local gapTop, gapBot        -- the free space between the last quest in progress and the first ready one
	local readyBlocks = {}      -- frames holding just one ready quest each (to move down)
	local custom = DB.trackerAlways or trackHover or ns.trackerTour   -- ns.trackerTour: the intro shows it
	if tracker and tracker:IsVisible() and not DB.noTrackerXP and custom then
		-- Every quest of the log with XP: green when it can be handed in,
		-- yellow while not done (the tracker only lists tracked ones).
		local ready = {}
		for q, info in pairs(log) do
			if type(info.title) == "string" then
				local xp = QuestRewardXP(q)
				-- Tracked quests (the game's watch or Questie's, as the XP bar).
				local watched = not ns.Watched or ns.Watched(q, info)
				if xp and watched then ready[#ready + 1] = { id = q, title = info.title, xp = xp, done = info.complete } end
			end
		end
		TrackHolder(tracker)
		local texts = CollectSeen(tracker)
		local scale = tracker:GetEffectiveScale() / UIParent:GetEffectiveScale()
		right = (tracker:GetRight() or 0) * scale - 34
		-- Lines top to bottom; which are quest titles (with their XP).
		local rows = {}
		for _, t in ipairs(texts) do
			local top, bottom = t.fs:GetTop(), t.fs:GetBottom()
			if top and bottom then
				if not lowest or bottom * scale < lowest then lowest = bottom * scale end
				rows[#rows + 1] = t
				t.top = top * scale
				-- Where its text ends: wrapped text fills the whole width.
				local w = math.min(t.fs:GetStringWidth() or 0, t.fs:GetWidth() or 0)
				t.textRight = ((t.fs:GetLeft() or 0) + w) * scale
				-- A title line: the whole line is the title, give or take a
				-- "[31] " level in front and a " (Elite)" after. A title only
				-- inside a line no longer counts ("Bring Roon's Kodo Horn to ...
				-- in Stranglethorn" got a second 1,000 XP, the total doubled).
				local r = MatchQuest(t, ready)
				if r then
					r.used = true
					t.quest = r
				end
			end
		end
		table.sort(rows, function(a, b) return a.top > b.top end)
		-- The XP stands in a column of its own LEFT of the tracker, level with
		-- each quest's title (user: over the tracker it ran into the text).
		-- The column's right edge: left of the quest icons before the titles.
		local textLeft
		for _, t in ipairs(rows) do
			if t.quest then
				local l = t.fs:GetLeft()
				if l and (not textLeft or l * scale < textLeft) then textLeft = l * scale end
			end
		end
		local colRight = (textLeft or (tracker:GetLeft() or 0) * scale) - 28
		if isQuestie then
			-- Questie: two icons before each title and zone names further
			-- left; the column left of every line of it.
			local minLeft = textLeft
			for _, t in ipairs(rows) do
				local l = t.fs:GetLeft()
				if l and (not minLeft or l * scale < minLeft) then minLeft = l * scale end
			end
			colRight = math.min((minLeft or textLeft or (tracker:GetLeft() or 0) * scale) - 8,
				(textLeft or 0) - 48)
		end
		titleX = textLeft
		-- Wanted RIGHT of the quests (user), between the tracker and whatever
		-- stands right of it. Only when there is room: the game's action bars
		-- are never moved (that broke them once). Else left of the icons.
		do
			-- The widest label, measured on one hidden font string.
			local probe = trackHolder.probe
			if not probe then
				probe = trackHolder:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
				probe:Hide()
				trackHolder.probe = probe
			end
			local widest = 0
			-- The quest's signs before its XP (QuestChain.lua): elite skull,
			-- dungeon eye; blanks of the same width keep the numbers in line.
			-- No sign column at all when no tracked quest has one.
			local anyMark = false
			for _, t in ipairs(rows) do
				if t.quest and ns.QuestMarks then
					local e, d = ns.QuestMarks(t.quest.id, false)
					t.quest.marked = (e or d) and true or false
					anyMark = anyMark or t.quest.marked
				end
			end
			for _, t in ipairs(rows) do
				if t.quest then
					t.quest.mark = (anyMark and ns.QuestMark) and ns.QuestMark(t.quest.id, false) or ""
				end
			end
			for _, t in ipairs(rows) do
				if t.quest then
					probe:SetText(t.quest.mark .. Num(t.quest.xp) .. " XP")
					widest = math.max(widest, probe:GetStringWidth() or 0)
				end
			end
			local trackRight = (tracker:GetRight() or 0) * scale
			local limit = UIParent:GetWidth()
			for _, prefix in ipairs({ "MultiBarRightButton", "MultiBarLeftButton", "MultiBar5Button",
				"MultiBar6Button", "MultiBar7Button" }) do
				for i = 1, 12 do
					local b = _G[prefix .. i]
					if b and b:IsVisible() and b:GetLeft() then
						local k = b:GetEffectiveScale() / UIParent:GetEffectiveScale()
						local bl = b:GetLeft() * k
						if bl >= trackRight - 2 then limit = math.min(limit, bl) end
					end
				end
			end
			if limit - trackRight >= widest + 20 then colRight = trackRight + widest + 16 end
		end
		-- The labels, left-aligned in the column (user: numbers lined up on the left).
		local items, colW = {}, 0
		for _, t in ipairs(rows) do
			local r = t.quest
			if r then
				n = n + 1
				local l = TrackLabel(n)
				l:SetText((r.mark or "") .. Num(r.xp) .. " XP")
				l:SetJustifyH("LEFT")
				if r.done then l:SetTextColor(0.4, 1, 0.4) else l:SetTextColor(1, 0.82, 0) end
				l:SetAlpha(r.done and 0.5 or 1)
				l:Show()
				colW = math.max(colW, l:GetStringWidth() or 0)
				items[#items + 1] = { l = l, top = t.top, bottom = t.top - (l:GetStringHeight() or 12), done = r.done }
			end
		end
		-- The sums: every watched quest, also those the game's tracker leaves
		-- out (no room: the ready ones at the bottom went missing, and with
		-- them the bar's green; user, 2026-11-29). The bar counts the same.
		for _, r in ipairs(ready) do
			if r.done then total = total + r.xp else pendingTotal = pendingTotal + r.xp end
		end
		-- The sums stand in the column too: as wide as the widest of them.
		for _, v in ipairs({ pendingTotal, total }) do
			if v > 0 and trackHolder.probe then
				trackHolder.probe:SetText(Num(v) .. " XP")
				colW = math.max(colW, trackHolder.probe:GetStringWidth() or 0)
			end
		end
		colLeft = colRight - colW - 12
		-- The list collapsed (no quest lines): the column where it was last, so
		-- the header keeps our look (one header, "XP", stretched) and does not
		-- jump to the game's design and back when opened (user, 2026-11-29).
		do
			local tlNow = (tracker:GetLeft() or 0) * scale
			if n > 0 then
				trackHolder.lastCol = { colLeft - tlNow, colRight - tlNow }
			elseif trackHolder.lastCol then
				colLeft, colRight = tlNow + trackHolder.lastCol[1], tlNow + trackHolder.lastCol[2]
			end
		end
		for _, it in ipairs(items) do
			it.l:ClearAllPoints()
			it.l:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", colLeft + 6, it.top)
		end
		colItems = items
		-- Ready quests at half alpha: the quest's own block (title, lines, icon)
		-- when its title sits in a frame holding only this quest; else just its
		-- text lines (title down to the next quest's title).
		do
			local titles, perParent = {}, {}
			for i, t in ipairs(rows) do
				if t.quest then
					titles[#titles + 1] = i
					local p = t.fs:GetParent()
					if p then perParent[p] = (perParent[p] or 0) + 1 end
				end
			end
			for k, i in ipairs(titles) do
				local t = rows[i]
				if t.quest.done then
					local last = math.min((titles[k + 1] or (#rows + 1)) - 1, i + 6)
					local p = t.fs:GetParent()
					local whole = p and p ~= tracker and perParent[p] == 1
						and (last == i or IsUnder(rows[i + 1].fs, p))
					if whole then
						dimNow[p] = true
						-- Questie's lines are its own: never moved.
						if not isQuestie then readyBlocks[p] = true end
					else
						for j = i, last do dimNow[rows[j].fs] = true end
					end
				end
			end
			-- A divider "Ready to turn in" in the gap above the first ready quest,
			-- when unfinished ones are above it. The tracker's own lines are not
			-- moved (the game's frames stay untouched): it sits in the space
			-- between the two quests' blocks.
			for k = 2, #titles do
				local i = titles[k]
				if rows[i].quest.done and not rows[titles[k - 1]].quest.done then
					local above = rows[i - 1]
					local bottom = above and above.fs:GetBottom()
					if bottom then
						divY = (bottom * scale + rows[i].top) / 2
						gapTop, gapBot = bottom * scale, rows[i].top
						-- From the XP column's left edge when it is on the left, across the list.
						divL = math.min((tracker:GetLeft() or 0) * scale + 30, colLeft)
						divR = right + 20
					end
					break
				end
			end
		end
		-- The column's backing (dark, gold edges, like the addon's tables), in two
		-- parts with a gap at the divider: the quests to do, then the ready ones.
		local parts = { {}, {} }
		for _, it in ipairs(colItems) do
			local p = (divY and it.done) and parts[2] or parts[1]
			p[#p + 1] = it
		end
		for k, list in ipairs(parts) do
			local col = trackHolder["col" .. k]
			if not col then
				col = CreateFrame("Frame", k == 1 and "QuestKillXPTrackerColumn" or "QuestKillXPTrackerColumn2", trackHolder)
				col:SetFrameLevel(math.max(0, trackHolder:GetFrameLevel() - 1))
				local bg = col:CreateTexture(nil, "BACKGROUND")
				bg:SetAllPoints(col)
				bg:SetColorTexture(0.08, 0.06, 0.03, 0.35)
				-- The tint of its part (yellow / green), over the dark backing.
				col.tint = col:CreateTexture(nil, "ARTWORK")
				col.tint:SetAllPoints(col)
				for _, side in ipairs({ "LEFT", "RIGHT" }) do
					local e = col:CreateTexture(nil, "BORDER")
					e:SetColorTexture(0.6, 0.45, 0.15, 0.6)
					e:SetWidth(1)
					e:SetPoint("TOP" .. side)
					e:SetPoint("BOTTOM" .. side)
				end
				trackHolder["col" .. k] = col
			end
			if #list > 0 then
				local top, bottom = list[1].top + 4, list[#list].bottom - 4
				-- Each part reaches the divider line, a small gap either side of it;
				-- the last one goes down to the end of the list (as the tints).
				if divY and k == 1 then bottom = divY + 4 end
				if divY and k == 2 then top = divY - 4 end
				if lowest and (k == 2 or #parts[2] == 0) then bottom = lowest - 4 end
				local green = true
				for _, it in ipairs(list) do if not it.done then green = false end end
				if green then col.tint:SetColorTexture(0.3, 1, 0.3, 0.1) else col.tint:SetColorTexture(1, 0.82, 0.1, 0.05) end
				col:ClearAllPoints()
				col:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", colLeft, top)
				col:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", colRight, bottom)
				col:Show()
			else
				col:Hide()
			end
		end
		-- Tints behind the list in the bar's colours (user), 0.1 alpha: yellow
		-- behind the quests in progress, green behind the ready ones; across the
		-- column and the tracker. Our own frame just under the tracker's level
		-- (the tracker itself is not touched), so its text stays on top.
		local tl, tr = (tracker:GetLeft() or 0) * scale, (tracker:GetRight() or 0) * scale
		bandL, bandR = math.min(colLeft, tl), math.max(colRight, tr)
		local bands = trackHolder.bands
		if not bands then
			bands = CreateFrame("Frame", nil, UIParent)
			-- The dark backing of the XP column under the whole block: the 10%
			-- tints alone let the world show through (water: blue, user 2026-11-29).
			bands.base = bands:CreateTexture(nil, "BACKGROUND", nil, -1)
			bands.base:SetColorTexture(0.08, 0.06, 0.03, 0.35)
			bands.todo = bands:CreateTexture(nil, "BACKGROUND")
			bands.todo:SetColorTexture(1, 0.82, 0.1, 0.05)
			bands.ready = bands:CreateTexture(nil, "BACKGROUND")
			bands.ready:SetColorTexture(0.3, 1, 0.3, 0.1)
			trackHolder.bands = bands
		end
		bands:SetFrameStrata(tracker:GetFrameStrata())
		bands:SetFrameLevel(math.max(0, tracker:GetFrameLevel() - 1))
		local first, bottom = colItems[1], (lowest or 0) - 4
		local function Band(tex, top, bot)
			tex:ClearAllPoints()
			tex:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", bandL, top)
			tex:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", bandR, bot)
			tex:Show()
		end
		bands.todo:Hide()
		bands.ready:Hide()
		if bands.base then bands.base:Hide() end
		-- The tracker's headers as wide as the whole block (user), from the XP
		-- column's left edge. Headers: the frames of title texts that have a
		-- minimize button, top first. bands.hidden: what is at alpha 0, with
		-- its own alpha to put back.
		bands.heads = bands.heads or {}
		bands.hidden = bands.hidden or {}
		local hideNow, heads = {}, {}
		local nh = 0
		for _, t in ipairs(rows) do
			local p = not t.quest and t.fs:GetParent()
			local bg = p and p.MinimizeButton and p.Background
			if p and p.MinimizeButton and not bg then
				-- No "Background" key: its widest texture.
				for _, r in ipairs({ p:GetRegions() }) do
					if r:GetObjectType() == "Texture" and r:IsVisible()
						and (r:GetWidth() or 0) >= (p:GetWidth() or 0) * 0.6
						and (not bg or r:GetWidth() > bg:GetWidth()) then bg = r end
				end
			end
			if bg and bg.GetObjectType and bg:GetLeft() and bg:GetTop() and not heads[p] then
				heads[p] = true
				heads[#heads + 1] = { p = p, bg = bg, fs = t.fs }
			end
		end
		-- The top one ("All Objectives") hidden (user: why two headers): the
		-- whole header at alpha 0, its place stays (the tracker is laid out by the game).
		if #heads >= 2 then
			local p = heads[1].p
			if not bands.hidden[p] then hideNow[p] = p:GetAlpha() else hideNow[p] = bands.hidden[p] end
			table.remove(heads, 1)
		end
		for _, h in ipairs(heads) do
			local bg = h.bg
			if bandL < bg:GetLeft() * scale - 2 then
				nh = nh + 1
				-- The game's own picture, stretched to the whole block, in place of
				-- the header's own (alpha 0): one background, one border (user: a
				-- border of ours over the game's showed twice). Its transparent
				-- left end is cut off, so the visible edge is the column's edge.
				local c = bands.heads[nh]
				if not c then
					c = bands:CreateTexture(nil, "BORDER")
					bands.heads[nh] = c
				end
				if not bands.hidden[bg] then hideNow[bg] = bg:GetAlpha() else hideNow[bg] = bands.hidden[bg] end
				-- The picture as the game draws it while the list is open; kept, as
				-- a collapsed header lost it (user, 2026-11-29: no bar when collapsed).
				local atlas = bg.GetAtlas and bg:GetAtlas()
				local file = not atlas and bg:GetTexture()
				local okC, ulx, uly, llx, lly, urx, ury, lrx, lry = pcall(bg.GetTexCoord, bg)
				local fsTop, fsBot = h.fs:GetTop(), h.fs:GetBottom()
				local fsMid = fsTop and fsBot and (fsTop + fsBot) / 2 * scale
				local bgTop, bgBot = bg:GetTop() * scale, bg:GetBottom() * scale
				if bg:IsShown() and (atlas or file) and (hideNow[bg] or 0) > 0 and bgTop - bgBot > 4 then
					local look = { atlas = atlas, file = file, color = { bg:GetVertexColor() }, alpha = hideNow[bg],
						h = bgTop - bgBot, dy = fsMid and (bgTop - fsMid) }
					if okC and ulx then
						look.coord = { math.min(ulx, llx), math.max(urx, lrx), math.min(uly, ury), math.max(lly, lry) }
					end
					bands.look = look
					DB.headLook = look   -- kept for a list collapsed at login
				end
				bands.look = bands.look or DB.headLook
				local look = bands.look
				if look then
					if look.atlas then c:SetAtlas(look.atlas) else c:SetTexture(look.file) end
					local q = look.coord
					if q then c:SetTexCoord(q[1] + HEAD_CUT * (q[2] - q[1]), q[2], q[3], q[4]) end
					c:SetVertexColor(unpack(look.color))
					c:SetAlpha(look.alpha)
					-- Its own place, or (shrunk while collapsed) the kept height
					-- round the header's text.
					if bgTop - bgBot < look.h * 0.6 and fsMid and look.dy then
						bgTop = fsMid + look.dy
						bgBot = bgTop - look.h
					end
					c:ClearAllPoints()
					c:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", bandL, bgTop)
					c:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", bg:GetRight() * scale, bgBot)
					c:Show()
				else
					-- Nothing seen yet to copy: the game's own stays.
					c:Hide()
					hideNow[bg] = nil
				end
			end
		end
		for i = nh + 1, #bands.heads do bands.heads[i]:Hide() end
		-- "XP" in the header row over the XP column (user), in the header's font.
		local xh = bands.xpHead
		if not xh then
			xh = trackHolder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			xh:SetJustifyH("LEFT")
			xh:SetText("XP")
			bands.xpHead = xh
		end
		local hf = heads[1] and heads[1].fs
		local hTop, hBot = hf and hf:GetTop(), hf and hf:GetBottom()
		if hTop and hBot and colRight < (hf:GetLeft() or 0) * scale then
			local okF, font = pcall(hf.GetFontObject, hf)
			if okF and font then xh:SetFontObject(font) end
			xh:SetTextColor(hf:GetTextColor())
			xh:ClearAllPoints()
			xh:SetPoint("LEFT", UIParent, "BOTTOMLEFT", colLeft + 6, (hTop + hBot) / 2 * scale)
			xh:Show()
		else
			xh:Hide()
		end
		for obj, a in pairs(bands.hidden) do if not hideNow[obj] then pcall(obj.SetAlpha, obj, a) end end
		for obj in pairs(hideNow) do pcall(obj.SetAlpha, obj, 0) end
		bands.hidden = hideNow
		if first and lowest then
			if bands.base then
				-- From the column's right edge: the column has this backing already.
				Band(bands.base, first.top + 4, bottom)
				bands.base:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", colRight, first.top + 4)
			end
			if divY then
				Band(bands.todo, first.top + 4, divY + 4)
				Band(bands.ready, divY - 4, bottom)
			else
				local allDone = true
				for _, it in ipairs(colItems) do if not it.done then allDone = false end end
				Band(allDone and bands.ready or bands.todo, first.top + 4, bottom)
			end
		end
		bands:Show()
	end
	if not bandL and trackHolder and trackHolder.bands then
		local b = trackHolder.bands
		b:Hide()
		if b.xpHead then b.xpHead:Hide() end
		-- The headers' own backgrounds back as they were.
		for bg, a in pairs(b.hidden or {}) do pcall(bg.SetAlpha, bg, a) end
		b.hidden = {}
	end
	-- The footer row of the quests in progress (user): right after the last of
	-- them, in the free space before the first ready quest (the tracker's own
	-- lines are never moved). A dark strip across the block: the sum in the XP
	-- column under the numbers, "In progress" where the titles start, a green
	-- line under it where the ready quests begin.
	if not readyDivider then
		local h = TrackHolder()
		readyDivider = {
			plate = h:CreateTexture(nil, "BACKGROUND"),
			top = h:CreateTexture(nil, "ARTWORK"), bottom = h:CreateTexture(nil, "ARTWORK"),
			num = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"),
			text = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"),
		}
		readyDivider.plate:SetColorTexture(0.08, 0.06, 0.03, 0.85)
		readyDivider.top:SetColorTexture(1, 0.82, 0, 0.5)
		readyDivider.bottom:SetColorTexture(0.4, 1, 0.4, 0.6)
		readyDivider.top:SetHeight(1)
		readyDivider.bottom:SetHeight(1)
		readyDivider.num:SetJustifyH("LEFT")
		readyDivider.num:SetTextColor(1, 0.82, 0)
		readyDivider.text:SetJustifyH("LEFT")
		readyDivider.text:SetText("In progress")
		readyDivider.text:SetTextColor(1, 0.82, 0)
	end
	-- Not on Questie's tracker (no room made there: it would cover a line);
	-- the In progress sum is then on the plate under the list.
	local stripWanted = divY ~= nil and colLeft ~= nil and pendingTotal > 0 and not isQuestie
	-- Never over the quests: only once the ready ones are moved down (below;
	-- then all is measured again). Until then its sum is on that plate too.
	local stripShown = stripWanted and (gapTop - gapBot) >= 24
	do
		local d = readyDivider
		if stripShown then
			local L, R = bandL or divL, bandR or divR
			-- 24 high (user: room above and below the text), just under the last
			-- quest in progress; the rest of the gap stays free above the first
			-- ready quest (its padding).
			local gap = gapTop - gapBot
			local top = (gap >= 30) and (gapTop - 3) or (divY + 12)
			local bot = top - 24
			local mid = (top + bot) / 2
			d.plate:ClearAllPoints()
			d.plate:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", L, top)
			d.plate:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", R, bot)
			d.top:ClearAllPoints()
			d.top:SetPoint("LEFT", UIParent, "BOTTOMLEFT", L, top)
			d.top:SetPoint("RIGHT", UIParent, "BOTTOMLEFT", R, top)
			d.bottom:ClearAllPoints()
			d.bottom:SetPoint("LEFT", UIParent, "BOTTOMLEFT", L, bot)
			d.bottom:SetPoint("RIGHT", UIParent, "BOTTOMLEFT", R, bot)
			d.num:SetText(Num(pendingTotal) .. " XP")
			d.num:ClearAllPoints()
			d.num:SetPoint("LEFT", UIParent, "BOTTOMLEFT", colLeft + 6, mid)
			d.text:ClearAllPoints()
			d.text:SetPoint("LEFT", UIParent, "BOTTOMLEFT",
				(titleX and titleX > colLeft) and titleX or colLeft + 80, mid)
		end
		for _, part in pairs(d) do part:SetShown(stripShown) end
	end
	-- Not in combat (the tracker may hold secure item buttons): keep as is.
	if not (InCombatLockdown and InCombatLockdown()) then
		for obj in pairs(trackDimmed) do
			if not dimNow[obj] then pcall(obj.SetAlpha, obj, 1) end
		end
		for obj in pairs(dimNow) do pcall(obj.SetAlpha, obj, 0.5) end
		trackDimmed = dimNow
	end
	for i = n + 1, #trackLabels do trackLabels[i]:Hide() end
	-- No labels (tracker hidden, option off): no column either.
	if n == 0 and trackHolder then
		for k = 1, 2 do if trackHolder["col" .. k] then trackHolder["col" .. k]:Hide() end end
	end
	if not trackTotal then
		trackTotal = TrackHolder():CreateFontString(nil, "OVERLAY", "GameFontNormal")
		trackTotal:SetJustifyH("RIGHT")
		-- The line that sets the total apart from the list.
		trackTotal.line = TrackHolder():CreateTexture(nil, "ARTWORK")
		trackTotal.line:SetHeight(1)
		trackTotal.line:SetColorTexture(1, 0.82, 0, 0.5)
		-- A dark plate under the totals, like the tracker's header band,
		-- so the numbers read over a bright world.
		trackTotal.plate = TrackHolder():CreateTexture(nil, "BACKGROUND")
		trackTotal.plate:SetColorTexture(0.08, 0.06, 0.03, 0.85)
	end
	if n > 0 and lowest then
		local left = (tracker:GetLeft() or 0) * (tracker:GetEffectiveScale() / UIParent:GetEffectiveScale()) + 30
		local line = trackTotal.line
		line:ClearAllPoints()
		line:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", bandL or left, lowest - 4)
		line:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", bandR or (right + 20), lowest - 4)
		line:Show()
		-- Two totals: ready to hand in (green), tracked and not done (yellow).
		local lines = {}
		-- The sums on the plate, a row each (in progress, then ready): the
		-- number in the XP column under the numbers (user), its name where the
		-- titles start. A row between the two parts of the list would need
		-- the tracker's own lines moved (never: that broke the game's frames).
		local single
		if colLeft and (total > 0 or pendingTotal > 0) then
			local nums, names = {}, {}
			if pendingTotal > 0 and not stripShown then   -- else in its own footer row
				nums[#nums + 1] = "|cffffd100" .. Num(pendingTotal) .. " XP|r"
				names[#names + 1] = "|cffffd100In progress|r"
			end
			if total > 0 then
				nums[#nums + 1] = "|cff66ff66" .. Num(total) .. " XP|r"
				names[#names + 1] = "|cff66ff66Ready to turn in|r"
			end
			single = { table.concat(nums, "\n"), table.concat(names, "\n") }
		end
		if not trackTotal.label then
			trackTotal.label = TrackHolder():CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
			trackTotal.label:SetJustifyH("LEFT")
		end
		trackTotal.label:Hide()
		if single then
			trackTotal:SetFontObject("GameFontNormalSmall")
			lines[1] = single[1]
			trackTotal:SetText(single[1])
			trackTotal:ClearAllPoints()
			trackTotal:SetJustifyH("LEFT")
			trackTotal:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", colLeft + 6, lowest - 13)
			local lab = trackTotal.label
			lab:SetText(single[2])
			lab:ClearAllPoints()
			lab:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT",
				(titleX and titleX > colLeft) and titleX or colLeft + 80, lowest - 13)
			lab:Show()
		else
			trackTotal:SetFontObject("GameFontNormal")
			if total > 0 then lines[#lines + 1] = "Ready: |cff66ff66" .. Num(total) .. " XP|r" end
			if pendingTotal > 0 then lines[#lines + 1] = "In progress: |cffffd100" .. Num(pendingTotal) .. " XP|r" end
			trackTotal:SetText(table.concat(lines, "     "))   -- one row (user)
			trackTotal:ClearAllPoints()
		end
		-- From the block's left edge (user: the empty left of the plate).
		if single then
			-- placed above
		elseif bandL then
			trackTotal:SetJustifyH("LEFT")
			trackTotal:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", bandL + 8, lowest - 13)
		else
			trackTotal:SetJustifyH("RIGHT")
			trackTotal:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", right, lowest - 13)
		end
		trackTotal:Show()
		local plate = trackTotal.plate
		plate:ClearAllPoints()
		-- The whole block's width (user: 100%): the XP column and the tracker.
		local k = tracker:GetEffectiveScale() / UIParent:GetEffectiveScale()
		local tl, tr = (tracker:GetLeft() or 0) * k, (tracker:GetRight() or 0) * k
		if bandL and bandR and bandR > bandL then tl, tr = bandL, bandR end
		if tr <= tl then tl, tr = left - 30, right + 20 end
		plate:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", tl, lowest - 5)
		plate:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", tr,
			lowest - 13 - (trackTotal:GetStringHeight() or 24) - 8)
		plate:SetShown(#lines > 0)
		-- An outer frame round the whole block (user), in the gold of the XP
		-- column's edges: from the top of the list to the bottom of the plate,
		-- from the column's left edge to the block's right one.
		local edges = trackTotal.edges
		if not edges then
			edges = {}
			for i = 1, 4 do
				local e = TrackHolder():CreateTexture(nil, "BORDER")
				e:SetColorTexture(0.6, 0.45, 0.15, 0.6)
				edges[i] = e
			end
			trackTotal.edges = edges
		end
		local fTop = (colItems and colItems[1]) and (colItems[1].top + 4) or (lowest - 5)
		local fBot = (#lines > 0) and (lowest - 13 - (trackTotal:GetStringHeight() or 24) - 8) or (lowest - 5)
		local sides = {
			{ tl, fTop, tr, fTop - 1 }, { tl, fBot + 1, tr, fBot },   -- top, bottom
			{ tl, fTop, tl + 1, fBot }, { tr - 1, fTop, tr, fBot },   -- left, right
		}
		for i, s in ipairs(sides) do
			local e = edges[i]
			e:ClearAllPoints()
			e:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", s[1], s[2])
			e:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", s[3], s[4])
			e:Show()
		end
	else
		trackTotal:Hide()
		trackTotal.line:Hide()
		trackTotal.plate:Hide()
		if trackTotal.label then trackTotal.label:Hide() end
		for _, e in ipairs(trackTotal.edges or {}) do e:Hide() end
	end
	-- Where the mouse counts as over the tracker: our whole block, or (plain)
	-- the game's lines plus where our column will stand.
	trackArea = nil
	if tracker and tracker:IsVisible() and not DB.noTrackerXP then
		local k = tracker:GetEffectiveScale() / UIParent:GetEffectiveScale()
		local tl, tr, tt = tracker:GetLeft(), tracker:GetRight(), tracker:GetTop()
		if tl and tr and tt then
			tl, tr, tt = tl * k, tr * k, tt * k
			if n > 0 then
				local fb = trackTotal and trackTotal.plate and trackTotal.plate:IsShown()
					and trackTotal.plate:GetBottom() or (lowest or tt) - 10
				trackArea = { bandL or tl, math.max(bandR or tr, tr), tt, fb }
			else
				-- Plain, or our look with no XP lines (list collapsed, or no
				-- tracked quest matched): still an area, else the hover poll
				-- sees the mouse "outside" and the look flips every 0.1 s.
				local _, _, _, low = SumsOnly(tracker)
				local off = trackHolder and trackHolder.lastCol and trackHolder.lastCol[1] or -40
				trackArea = { math.min(bandL or tl, tl + math.min(0, off)), math.max(bandR or tr, tr), tt, (low or tt) - 10 }
			end
		end
	end
	PlaceGrip(custom and not isQuestie and tracker and tracker:IsVisible() and not DB.noTrackerXP, trackArea)
	-- Ready quests a row down for the "In progress" row; once moved, all is
	-- measured again (our labels follow the moved lines).
	local want = stripWanted and readyBlocks or {}
	if ShiftBlocks(want) and not reShift then
		reShift = true
		pcall(UpdateTrackerXP)
		reShift = false
	end
end

-- ------------------------------------------------------------ tracker order
-- The game's tracker lists the watched quests in the order they were
-- watched. Ours: quests not done first, lowest level (greenest) on top;
-- quests ready to hand in below, in the same order. A quest moves by being
-- watched again (removed, then added back at the end, with its watch type).
-- Never in combat. The game's watch list (GetQuestIDForQuestWatchIndex) is
-- NOT in tracker order (a first version re-watched only from the first
-- "misplaced" quest by that list and then stopped: new quests landed on top),
-- so all watches are set again whenever the wanted order differs from the
-- one we set last. In a do-block (the 200-locals limit of the main chunk).
local SortTracker
do
local sortApplied = ""

-- Quests taken off and put back are in the order they were put back, though
-- they are the same ones: set the order again (LogSections.lua's ticks).
function ns.ForgetTrackerOrder() sortApplied = "" end

local function Watches()
	local QL, out = C_QuestLog, {}
	for i = 1, (tonumber(Plain(Try(QL.GetNumQuestWatches))) or 0) do
		local id = tonumber(Plain(Try(QL.GetQuestIDForQuestWatchIndex, i)))
		if id and id > 0 then out[#out + 1] = id end
	end
	return out
end

function SortTracker()
	local QL = C_QuestLog
	if not (QL and QL.GetNumQuestWatches and QL.GetQuestIDForQuestWatchIndex
		and QL.AddQuestWatch and QL.RemoveQuestWatch) then return end
	if InCombatLockdown and InCombatLockdown() then return end
	local cur = Watches()
	if #cur < 2 then
		sortApplied = ""   -- the same quests put back later: in order again
		return
	end
	local items = {}
	for pos, id in ipairs(cur) do
		local info = log[id]
		items[pos] = { id = id, pos = pos, done = (info and info.complete) and true or false,
			lvl = tonumber(info and info.level) or 0 }
	end
	table.sort(items, function(a, b)
		if a.done ~= b.done then return not a.done end
		if a.lvl ~= b.lvl then return a.lvl < b.lvl end
		return a.id < b.id
	end)
	local ids = {}
	for i, it in ipairs(items) do ids[i] = it.id end
	local key = table.concat(ids, ",")
	if key == sortApplied then return end
	local super = C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and Try(C_SuperTrack.GetSuperTrackedQuestID)
	for _, it in ipairs(items) do
		it.type = Plain(Try(QL.GetQuestWatchType, it.id))
		Try(QL.RemoveQuestWatch, it.id)
	end
	-- The tracker shows the newest watch on top (seen in game 2026-11-28):
	-- watch from the bottom of the wanted order up.
	for i = #items, 1, -1 do
		local it = items[i]
		if it.type ~= nil then Try(QL.AddQuestWatch, it.id, it.type) else Try(QL.AddQuestWatch, it.id) end
	end
	if super and super ~= 0 and C_SuperTrack.SetSuperTrackedQuestID
		and Try(C_SuperTrack.GetSuperTrackedQuestID) ~= super then
		Try(C_SuperTrack.SetSuperTrackedQuestID, super)
	end
	sortApplied = key
end
end -- do (tracker order)


-- ------------------------------------------------------------ for QuestKillXP.lua
ns.UpdateTrackerXP, ns.SortTracker = UpdateTrackerXP, SortTracker

-- Mouse over the tracker or not (our look only then): checked 10 times a second,
-- and only when the mouse moved (user, 2026-12-13: "the cursor did not move,
-- why check anything").
do
	local poll, wait = CreateFrame("Frame"), 0
	local lastX, lastY        -- the cursor at the last check
	poll:SetScript("OnUpdate", function(_, elapsed)
		wait = wait + elapsed
		if wait < 0.1 then return end
		wait = 0
		local cx, cy = GetCursorPosition()
		if cx == lastX and cy == lastY and not gripSizing then return end
		lastX, lastY = cx, cy
		local inside = gripSizing   -- dragging the grip: still over the tracker
		if not inside and not DB.trackerAlways and trackArea then
			local x, y = cx, cy
			local s = UIParent:GetEffectiveScale()
			x, y = x / s, y / s
			local a = trackArea
			inside = x >= a[1] and x <= a[2] and y <= a[3] and y >= a[4]
		end
		if inside ~= trackHover then
			trackHover = inside
			pcall(UpdateTrackerXP)
		end
	end)
end

-- The column follows the tracker only when the tracker changed (user,
-- 2026-12-13: "why update it every second"), no timer: the game's tracker
-- marks itself dirty (MarkDirty) for every change and lays itself out a
-- frame later; Questie's runs its Update, Collapse, Expand. Ours then, once,
-- a moment after. A MarkDirty our own update causes is not followed.
do
	local pending, running = false, false
	local function Soon()
		if pending or running then return end
		pending = true
		C_Timer.After(0.1, function()
			pending = false
			running = true
			pcall(UpdateTrackerXP)
			running = false
		end)
	end
	ns.TrackerChanged = Soon
	local hooked = false
	local game = _G.ObjectiveTrackerFrame
	if game and hooksecurefunc then
		if type(game.MarkDirty) == "function" then
			hooksecurefunc(game, "MarkDirty", Soon)
			hooked = true
		end
		game:HookScript("OnShow", Soon)
		game:HookScript("OnHide", Soon)
	end
	local questieHooked = false
	local function HookQuestie()
		if questieHooked then return true end
		local L = _G.QuestieLoader
		local qt = L and L._modules and L._modules.QuestieTracker
		if not (qt and type(qt.Update) == "function") then return false end
		for _, name in ipairs({ "Update", "Collapse", "Expand" }) do
			if type(qt[name]) == "function" then hooksecurefunc(qt, name, Soon) end
		end
		questieHooked = true
		return true
	end
	local ev = CreateFrame("Frame")
	for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "UI_SCALE_CHANGED",
		"DISPLAY_SIZE_CHANGED", "EDIT_MODE_LAYOUTS_UPDATED" }) do
		pcall(ev.RegisterEvent, ev, e)
	end
	ev:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_LOGIN" then
			-- Questie's modules are made at its load; its tracker a little later.
			local tries = 0
			local function Try()
				tries = tries + 1
				if not HookQuestie() and tries < 30 then C_Timer.After(1, Try) end
			end
			Try()
			-- Neither tracker can be followed (another client): once a
			-- second, as before.
			if not hooked then C_Timer.NewTicker(1, function() pcall(UpdateTrackerXP) end) end
		end
		Soon()
	end)
end

end)
