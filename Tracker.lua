-- Quest Kill XP: on the game's quest tracker, the XP of each quest, ready
-- quests dimmed, and the order (not done first, lowest level on top).
-- Moved out of QuestKillXP.lua (200-locals limit of its main chunk).
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
-- Run once the saved settings are read, not at all while turned off (Guard.lua).
ns.Run(function()
local Plain, Num, Try = ns.Plain, ns.Num, ns.Try

-- XP in the tracker's column, short, so that the column is narrow (user,
-- 2026-12-28): 1,350 as 1.4k XP, under a thousand as it is.
local function Short(n)
	n = math.floor(tonumber(n) or 0)
	if n < 1000 then return n .. " XP" end
	return (("%.1fk XP"):format(math.floor(n / 100 + 0.5) / 10):gsub("%.0k", "k"))
end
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
-- The sections' rows (user, 2026-12-28) make their room the same way: every
-- block by as much as its place in the list needs, the module below too.
-- When the game lays the tracker out again, its new places are taken as the
-- originals and shifted anew; blocks no longer wanted are put back.
local ShiftBlocks, ShiftedBy
do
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

-- How far a block itself goes: what it needs in all, less what the block it
-- hangs on takes along (itself or through others between them: a quest just
-- taken is not known here for a moment).
local function Own(b, pts, want)
	local down = want[b] or 0
	for _ = 1, 40 do
		local up = pts[1] and pts[1][2]
		if type(up) ~= "table" then break end
		if want[up] then return down - want[up] end
		pts = Points(up)
	end
	return down
end

local function CanMove(b)
	if not (InCombatLockdown and InCombatLockdown()) then return true end
	local ok, prot = pcall(b.IsProtected, b)
	return ok and not prot
end

-- How far down a block stands now by our doing.
function ShiftedBy(b)
	local s = shifted[b]
	local now = s and Points(b)[1]
	return now and math.abs(now[5] - s.y1) < 0.5 and s.down or 0
end

-- want: block -> how far down, in all (less than 0: up).
function ShiftBlocks(want)
	local moved = false
	for b, s in pairs(shifted) do
		local now = Points(b)
		if not (now[1] and math.abs(now[1][5] - s.y1) < 0.5) then
			shifted[b] = nil   -- laid out again by the game: shifted anew below
		else
			local down = want[b] and Own(b, s.pts, want) or 0
			if math.abs(down - s.down) > 0.5 and CanMove(b) then   -- else once it can be moved
				pcall(Set, b, s.pts, -down)
				if down == 0 then
					shifted[b] = nil
				else
					s.down, s.y1 = down, s.pts[1][5] - down
				end
				moved = true
			end
		end
	end
	for b in pairs(want) do
		if not shifted[b] and CanMove(b) then
			local pts = Points(b)
			local down = Own(b, pts, want)
			if pts[1] and down ~= 0 and pcall(Set, b, pts, -down) then
				shifted[b] = { pts = pts, down = down, y1 = pts[1][5] - down }
				moved = true
			end
		end
	end
	return moved
end
end -- do (ready quests down)

local reShift   -- set while UpdateTrackerXP runs again after a shift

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
if type(QuestAssistantDB) == "table" then QuestAssistantDB.trackerTrace = nil end   -- a recording of 2026-12-30
local grip
local gripSizing = false     -- the grip is being dragged
local MIN_H = 120
-- The least height is forgotten too: with the list folded the grip lay over the
-- plus, a click meant for that set it, and one quest was left of the list (user,
-- 2026-12-28).
if type(QuestAssistantDB) == "table" and (tonumber(QuestAssistantDB.trackerLimit) or MIN_H + 1) <= MIN_H then
	QuestAssistantDB.trackerLimit = nil
end
-- The sections' rows are ours, the game does not count them: the tracker is
-- this much shorter for it, so that the list with them ends where it did.
-- Less by as much as the list is moved up (user, 2026-12-28: the empty place
-- of the hidden "All Objectives" over it): below 0 the tracker is longer.
local sectionRoom = 0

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
		pcall(f.SetHeight, f, math.max(MIN_H, h - sectionRoom))
	elseif f.UpdateHeight then
		pcall(f.UpdateHeight, f)
	end
	return true
end

-- A moment later: what the tracker does on it must be followed by our update.
local roomSoon, roomNext
local function SectionRoom(room)
	roomNext = room   -- the last one asked for counts
	if room == sectionRoom or roomSoon then return end
	roomSoon = true
	C_Timer.After(0, function()
		roomSoon = nil
		local f = _G.ObjectiveTrackerFrame
		if not f or not CanSize(f) then return end   -- asked for again with the next update
		if roomNext == sectionRoom then return end
		sectionRoom = roomNext
		-- The game keeps the tracker's bottom on the screen: longer by our room, it
		-- was pushed up by as much, the list's place was counted anew from there,
		-- and so on without end (user, 2026-12-30: "the text jerks"). The screen's
		-- edge counts for it as if our room was not there.
		pcall(f.SetClampRectInsets, f, 0, 0, 0, -sectionRoom)
		ApplyTrackerHeight(DB.trackerLimit)
	end)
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

-- The game's own height is taken from its call, never read back: reading it
-- between the game's and ours counts as a new size, the game then lays the
-- tracker out again, and so on with every frame (user, 2026-12-28: "it jerks").
do
	local f = _G.ObjectiveTrackerFrame
	if f and f.UpdateHeight and hooksecurefunc then
		local set   -- the height last set
		hooksecurefunc(f, "SetHeight", function(_, h) set = h end)
		hooksecurefunc(f, "UpdateHeight", function(self)
			local h = DB.trackerLimit or sectionRoom ~= 0 and set
			set = nil
			if h and CanSize(self) then
				pcall(self.SetHeight, self, math.max(MIN_H, h - sectionRoom))
				set = nil   -- ours, not the game's
			end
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
	local fromX, fromY   -- where it was pressed; nil once dragged from there
	local function Sizing(_, elapsed)
		if fromX then   -- a click alone sets no height
			local x, y = GetCursorPosition()
			if math.abs(x - fromX) < 5 and math.abs(y - fromY) < 5 then return end
			fromX = nil
		end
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
		fromX, fromY = GetCursorPosition()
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

-- The sections' rows, as in the quest log but lower (user, 2026-12-28): the
-- sign and the name at the list's left edge (user), the XP column's line broken
-- there; a line under them and one over them (user), the first one has the
-- list's own edge over it.
-- The first one stands in the place of the tracker's header, hidden then (user,
-- 2026-12-28: "remove the whole strip, leave only the minus").
-- A row's height at least; its lower line over the title (the quest's icon rises
-- 6 over it); free over the row, under the last line (user, 2026-12-28: the
-- rows stuck to the quests). As much free over and under each, also "In
-- progress" and "Ready to turn in".
local SEC_H, SEC_UP, SEC_PAD = 26, 14, 8
local BLOCK_GAP = 10   -- free between two quests, as the game has it
local SEC_ROOM = SEC_PAD + SEC_UP - BLOCK_GAP   -- with the row's height, how far the quests go down for it: 10 are free between two

-- The hidden "All Objectives" minus takes no clicks: our own stands there.
local muted
local function Mute(b)
	if muted and muted ~= b then
		muted:EnableMouse(true)
		muted = nil
	end
	if b and not muted then
		b:EnableMouse(false)
		muted = b
	end
end

local lastLift = 0   -- how far the list was moved up, in the tracker's own units
-- How high the list may go: `limit`, but not over the coordinates the game writes
-- under the minimap (user, 2026-12-30: the list lay on them), when they stand over
-- it. from: where the list's top is unmoved; all in the tracker's own units.
local COORDS_GAP = 4
local function UnderCoords(tracker, limit, from, left)
	local box = _G.Minimap and Minimap:GetParent() and Minimap:GetParent().PlayerCoords
	if not (box and box:IsVisible() and GetCVarBool("minimapShowPlayerCoords")) then return limit end
	local k = box:GetEffectiveScale() / tracker:GetEffectiveScale()
	local l, r, t, b = box:GetLeft(), box:GetRight(), box:GetTop(), box:GetBottom()
	if not (l and r and t and b) or r * k < left or l * k > tracker:GetRight() or t * k <= from then return limit end
	return math.min(limit, b * k - COORDS_GAP)
end

-- The sections' names and those of the sums a little larger than the quests'
-- titles (user, 2026-12-28: a heading is larger than what is under it; "In
-- progress" and "Ready to turn in" as "Zones"). titleFont: the titles' font as last seen, kept for the
-- list folded.
local titleFont
local function LikeTitle(fs)
	local f = titleFont or {}
	fs:SetFontObject(f.obj or "GameFontNormal")
	local file, size, flags = f.file, f.size, f.flags
	if not (file and size) then file, size, flags = fs:GetFont() end
	if file and size then fs:SetFont(file, size + 2, flags or "") end
end

-- The header's minus, at the end of the first section's row; y nil: put back.
local minus   -- { b = the button, pts = its anchors as the game set them, dx, dy = how far left and down }
local function MoveMinus(b, y, right)
	local function To(m, dx, dy)
		if not CanSize(m.b) then return false end
		m.b:ClearAllPoints()
		for _, q in ipairs(m.pts) do m.b:SetPoint(q[1], q[2], q[3], q[4] - dx, q[5] - dy) end
		m.dx, m.dy = dx, dy
		return true
	end
	if minus and (minus.b ~= b or not y) and To(minus, 0, 0) then minus = nil end
	if not (b and y and right) or minus and minus.b ~= b then return end
	local top, bot, r = b:GetTop(), b:GetBottom(), b:GetRight()
	if not (top and bot and r) then return end
	if not minus then
		minus = { b = b, pts = {}, dx = 0, dy = 0 }
		for i = 1, b:GetNumPoints() do
			local p, rel, rp, x, py = b:GetPoint(i)
			minus.pts[i] = { p, rel, rp, x or 0, py or 0 }
		end
	end
	local k = b:GetEffectiveScale() / UIParent:GetEffectiveScale()
	local dx, dy = r + minus.dx - right / k, (top + bot) / 2 + minus.dy - y / k
	if math.abs(dx - minus.dx) > 0.5 or math.abs(dy - minus.dy) > 0.5 then To(minus, dx, dy) end
end

local function SectionRow(k)
	local all = trackHolder.sections or {}
	trackHolder.sections = all
	local s = all[k]
	if not s then
		s = { icon = trackHolder:CreateTexture(nil, "ARTWORK"), line = trackHolder:CreateTexture(nil, "ARTWORK"),
			edge = trackHolder:CreateTexture(nil, "ARTWORK"),
			name = trackHolder:CreateFontString(nil, "OVERLAY", "GameFontNormal") }
		s.icon:SetSize(14, 14)   -- clear of the lines (user: they stuck to it)
		s.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		s.name:SetJustifyH("LEFT")
		all[k] = s
	end
	return s
end

-- A click on a section's row folds its quests (user, 2026-12-29); kept in
-- DB.trackerFold by section, apart from the quest log's own folding. The game
-- goes on laying the quests out: their blocks are only hidden here, and those
-- below moved up by UpdateTrackerXP. The game shows them again with each new
-- layout, so this runs with every update. The ready quests are in no section.
local Fold
local foldSkip = false   -- this once all open
do
local hid = {}   -- the blocks hidden by us
-- on false: all open. Gives the folded sections, top to bottom: { kind, blocks }.
function Fold(on)
	local folds, out = on and not foldSkip and type(DB.trackerFold) == "table" and DB.trackerFold or {}, {}
	if not (next(folds) or next(hid)) then return out end
	local kinds, runs, seen = ns.QuestSections and ns.QuestSections() or {}, {}, {}
	local b = _G.QuestObjectiveTracker and _G.QuestObjectiveTracker.firstBlock
	for _ = 1, 200 do
		if not b then break end
		local info, r = b.HeaderText and log[b.id], runs[#runs]
		local kind = info and not info.complete and (kinds[b.id] or "zone") or nil
		if not r or r.kind ~= kind then
			r = { kind = kind, blocks = {} }
			runs[#runs + 1] = r
		end
		r.blocks[#r.blocks + 1] = b
		seen[b] = true
		b = b.nextBlock
	end
	local changed = false
	for _, r in ipairs(runs) do
		local want = r.kind ~= nil and folds[r.kind] == true
		-- All of its quests or none: in combat the game may protect them (a
		-- quest item button); then after the fight.
		local can = true
		for _, f in ipairs(r.blocks) do
			if f:IsShown() == want and not CanSize(f) then can = false end
		end
		local folded = r.kind ~= nil
		for _, f in ipairs(r.blocks) do
			if can and want and f:IsShown() then
				f:Hide()
				hid[f], changed = true, true
			elseif can and not want and hid[f] then
				f:Show()
				hid[f], changed = nil, true
			end
			if f:IsShown() or not hid[f] then folded = false end
		end
		if folded then out[#out + 1] = r end
	end
	-- Back in the game's own places first: they are measured in its order.
	if changed then ShiftBlocks({}) end
	for f in pairs(hid) do if not seen[f] or f:IsShown() then hid[f] = nil end end
	return out
end
end -- do (folding)

local UpdateTrackerXP
function UpdateTrackerXP()
	local tracker, isQuestie = ShownTracker()
	local n, labels = 0, 0      -- the quests listed (a folded section is one), their XP labels
	local folded, lost = {}, false
	local total, lowest, right = 0, nil, nil
	local pendingTotal = 0
	local dimNow = {}
	local divY, divL, divR      -- where the "Ready to turn in" divider goes (none: nil)
	local colLeft, colRight, colItems   -- the XP column's edges and its labels
	local bandL, bandR          -- the whole block, column and tracker: tints and totals plate
	local titleX                -- where the quest titles start
	local listTop               -- the list's top edge, under the header
	local gapTop, gapBot        -- the free space between the last quest in progress and the first ready one
	local readyBlocks = {}      -- frames holding just one ready quest each (to move down)
	local quests, sections = {}, {}   -- the listed quests' blocks top to bottom; the sections' rows
	local room = 0              -- what the sections' rows take
	local over, minusY          -- the header over the quests; where its minus goes
	local secH = SEC_H          -- a section row's height
	local topHead               -- "All Objectives", when another header is under it
	local lead, lift = nil, 0   -- the tracker's first module; how far up it goes
	local custom = DB.trackerAlways or trackHover or ns.trackerTour   -- ns.trackerTour: the intro shows it
	if tracker and tracker:IsVisible() then
		folded = Fold(custom and not DB.noTrackerXP and not isQuestie)
	end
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
				t.top, t.bot = top * scale, bottom * scale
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
		-- A folded section is one line, that of its first quest, not seen: its
		-- row stands over it as over any other, and the list goes on (or ends)
		-- right under that row.
		for _, r in ipairs(folded) do
			local b, tall = r.blocks[1], 0
			local top = b.HeaderText:GetTop()
			for _, f in ipairs(r.blocks) do tall = tall + ((f:GetHeight() or 0) + BLOCK_GAP) * scale end
			if top then
				local t = { fs = b.HeaderText, text = "", top = top * scale, fold = r, tall = tall }
				t.bot = t.top + SEC_UP + SEC_PAD
				t.quest = { id = b.id, xp = 0, done = false }
				if not lowest or t.bot < lowest then lowest = t.bot end
				rows[#rows + 1] = t
			else
				lost = true
			end
		end
		if lowest then lowest = lowest - (SEC_PAD - 5) end   -- "Ready to turn in" stands 5 under it
		-- A folded section by its row, over the line: what is under the quests
		-- comes up to that row.
		for _, t in ipairs(rows) do t.at = t.fold and t.top + SEC_UP + 4 or t.top end
		table.sort(rows, function(a, b) return a.at > b.at end)
		-- "All Objectives" is hidden (below) and no line of the list: the list
		-- may stand in its place.
		if not isQuestie and tracker.Header then
			local at, other
			for i, t in ipairs(rows) do
				local p = t.fs:GetParent()
				if p == tracker.Header then at = at or i elseif p and p.MinimizeButton then other = true end
			end
			if at and other then topHead = table.remove(rows, at) end
		end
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
		colRight = (textLeft or (tracker:GetLeft() or 0) * scale) - 34   -- clear of the icons (user: they ran into the line)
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
			-- No skull or eye before the XP (user, 2026-12-28).
			for _, t in ipairs(rows) do
				if t.quest and not t.fold then
					probe:SetText(Short(t.quest.xp))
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
		-- The numbers right-aligned in the column (user, 2026-12-28: before,
		-- on the left).
		local items, colW = {}, 0
		for _, t in ipairs(rows) do
			local r = t.quest
			if t.fold then
				n = n + 1
				items[#items + 1] = { top = t.top, bottom = t.bot, done = false }
			elseif r then
				n, labels = n + 1, labels + 1
				local l = TrackLabel(labels)
				l:SetText(Short(r.xp))
				if r.done then l:SetTextColor(0.4, 1, 0.4) else l:SetTextColor(unpack(ns.Look.GOLD)) end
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
				trackHolder.probe:SetText(Short(v))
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
			if it.l then
				it.l:ClearAllPoints()
				it.l:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", colRight - 6, it.top)
			end
		end
		colItems = items
		-- The sections of the quests in progress, a row wherever another one
		-- starts; the ready ones stand under their own row. Not on Questie's
		-- tracker: its lines are never moved.
		if not isQuestie and ns.QuestSections and items[1] then
			local kinds, blocks = ns.QuestSections(), {}
			for i, t in ipairs(rows) do
				local id = t.quest and t.quest.id or TitleQuestID(t.fs)
				local info = id and log[id]
				if info then
					local b = t.fs:GetParent()
					if not b or b == tracker or blocks[b] then   -- not a block each: nothing moved
						quests = {}
						lost = true
						break
					end
					blocks[b] = true
					quests[#quests + 1] = { i = i, block = b, done = info.complete and true or false, kind = kinds[id] or "zone",
						tall = t.tall }   -- tall: a folded section's, how high its quests are
				end
			end
			local title = quests[1] and rows[quests[1].i].fs
			if title then
				local file, size, flags = title:GetFont()
				titleFont = { obj = Try(title.GetFontObject, title), file = file, size = size and size * scale, flags = flags }
			end
			secH = math.max(SEC_H, math.ceil(titleFont and titleFont.size or 12) + 14)
			local secDown = secH + SEC_ROOM   -- how far the quests go down for a row
			local last, down, seen, again = nil, 0, {}, false
			for k, q in ipairs(quests) do
				if not q.done and q.kind ~= last then
					sections[#sections + 1] = { i = q.i, kind = q.kind, first = k == 1 }
					-- Right under a folded one's row, no free room between.
					if k > 1 then down = down + (quests[k - 1].tall and secH or secDown) end
					again = again or seen[q.kind]
					last, seen[q.kind] = q.kind, true
				end
				q.down = down
				if q.tall then down = down - q.tall end   -- what is below goes up in its place
			end
			-- One section in two places: not in our order yet (SortTracker).
			if again and ns.SortTracker then C_Timer.After(0.5, function() pcall(ns.SortTracker) end) end
			-- By the tracked quests, not the listed ones: those hang on the height.
			if quests[1] then
				local has, count = {}, 0
				for _, r in ipairs(ready) do
					local kind = kinds[r.id] or "zone"
					if not r.done and not has[kind] then
						has[kind] = true
						count = count + 1
					end
				end
				room = math.max(0, count - 1) * secDown
			end
		end
		-- Over the first quest's icon and its glow, taller than the title (user,
		-- 2026-12-28: it ran over the header's line).
		if items[1] then
			for _, t in ipairs(rows) do
				if t.quest then break end
				local p = t.fs:GetParent()
				if p and p.MinimizeButton then over = p end
			end
			local top, up = items[1].top, 12
			for _, s in ipairs(sections) do
				-- Only in the room made for it (in combat some blocks stay put);
				-- the header, hidden, is no line in the way.
				local prev = rows[s.i - 1]
				if prev and over and prev.fs:GetParent() == over then prev = nil end
				s.top = rows[s.i].top
				s.shown = not prev or prev.bot - s.top >= SEC_UP + secH - 2
				if s.first and s.shown then top, up = s.top, SEC_UP + secH end
			end
			listTop = top + up
			minusY = up == 12 and top - 6 or listTop - secH / 2
		end
		-- All of it up into the empty place of "All Objectives" (user,
		-- 2026-12-28), more quests fit below then. Folded: its header's plate.
		-- Not with the look only under the mouse: the list would jump.
		if topHead and DB.trackerAlways and type(tracker.modules) == "table" then
			for _, m in ipairs(tracker.modules) do
				if m:IsShown() and (Try(m.GetContentsHeight, m) or 0) > 0 then
					lead = m
					break
				end
			end
			local h = lead and lead.Header
			local top = h and h == over and listTop
			for _, t in ipairs(h and not top and rows or {}) do
				if t.fs:GetParent() == h and t.fs:GetBottom() then
					top = (t.top + t.fs:GetBottom() * scale) / 2 + 16
					break
				end
			end
			local limit = tracker.Header:GetTop()
			if top and limit then
				-- From where the game itself puts it.
				local from = top / scale + ShiftedBy(lead)
				limit = Try(UnderCoords, tracker, limit, from, (colLeft or 0) / scale) or limit
				lift = math.max(0, math.floor(limit - from))
				if math.abs(lift - lastLift) < 1.5 then lift = lastLift end
				lastLift = lift
			end
		end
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
					local bottom = above and above.bot
					if bottom then
						divY = (bottom + rows[i].top) / 2
						gapTop, gapBot = bottom, rows[i].top
						-- From the XP column's left edge when it is on the left, across the list.
						divL = math.min((tracker:GetLeft() or 0) * scale + 30, colLeft)
						divR = right + 20
					end
					break
				end
			end
		end
		-- The column's backing (dark, the windows' gold edge), in two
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
				bg:SetColorTexture(unpack(ns.SEE_THROUGH))
				-- The tint of its part (yellow / green), over the dark backing.
				col.tint = col:CreateTexture(nil, "ARTWORK")
				col.tint:SetAllPoints(col)
				local e = col:CreateTexture(nil, "BORDER")
				e:SetColorTexture(unpack(ns.Look.RIM))
				e:SetWidth(1)
				e:SetPoint("TOPLEFT")
				e:SetPoint("BOTTOMLEFT")
				col.right = {}   -- the right edge, in pieces between the sections' rows
				trackHolder["col" .. k] = col
			end
			if #list > 0 then
				local top, bottom = k == 1 and listTop or list[1].top + 4, list[#list].bottom - 4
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
				local from, np = top, 0
				local function Piece(to)
					if from - to < 1 then return end
					np = np + 1
					local e = col.right[np]
					if not e then
						e = col:CreateTexture(nil, "BORDER")
						e:SetColorTexture(unpack(ns.GRID))
						e:SetWidth(1)
						col.right[np] = e
					end
					e:ClearAllPoints()
					e:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", colRight, from)
					e:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", colRight, to)
					e:Show()
				end
				for _, s in ipairs(k == 1 and sections or {}) do
					if s.shown then
						Piece(s.top + SEC_UP + secH)
						from = s.top + SEC_UP
					end
				end
				Piece(bottom)
				for i = np + 1, #col.right do col.right[i]:Hide() end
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
		-- To the right as far as its widest line (user, 2026-12-28: empty space
		-- there); the tracker's own width with other lists on it (their
		-- headers), folded, or on Questie's.
		local fit = over and items[1] and not isQuestie and (titleX or 0) + 120 or tr
		local heads = {}
		for _, t in ipairs(rows) do
			local p = t.fs:GetParent()
			if p and p.MinimizeButton then heads[#heads + 1] = p end
		end
		for _, p in ipairs(heads) do if p ~= over then fit = math.max(fit, tr) end end
		local function FitText(f)
			local w = f.GetWrappedWidth and Try(f.GetWrappedWidth, f) or f:GetStringWidth() or 0
			fit = math.max(fit, ((f:GetLeft() or 0) + math.min(w, f:GetWidth() or w)) * scale + 8)
		end
		local function FitRegions(b)   -- its item button, progress bars
			for f in pairs(type(b.addedRegions) == "table" and b.addedRegions or {}) do
				f = f.Bar or f
				if f.IsShown and f:IsShown() then fit = math.max(fit, (f:GetRight() or 0) * scale + 6) end
			end
		end
		if fit < tr then
			for _, t in ipairs(rows) do
				local p = t.fs:GetParent()
				if not t.fold and not (p and p.MinimizeButton) then FitText(t.fs) end
			end
			for _, q in ipairs(quests) do if not q.tall then FitRegions(q.block) end end
			-- The folded quests too: a click must not change the list's width.
			for _, r in ipairs(folded) do
				for _, b in ipairs(r.blocks) do
					FitText(b.HeaderText)
					for _, line in pairs(type(b.usedLines) == "table" and b.usedLines or {}) do
						if line.Text then FitText(line.Text) end
					end
					FitRegions(b)
				end
			end
			fit = math.min(fit, tr)
		end
		bandL, bandR = math.min(colLeft, tl), math.max(colRight, math.min(fit, tr))
		local bands = trackHolder.bands
		if not bands then
			bands = CreateFrame("Frame", nil, UIParent)
			-- The dark backing of the XP column under the whole block: the 10%
			-- tints alone let the world show through (water: blue, user 2026-11-29).
			bands.base = bands:CreateTexture(nil, "BACKGROUND", nil, -1)
			bands.base:SetColorTexture(unpack(ns.SEE_THROUGH))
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
		if topHead then
			local p = tracker.Header
			if not bands.hidden[p] then hideNow[p] = p:GetAlpha() else hideNow[p] = bands.hidden[p] end
		end
		-- A see-through plate with the block's gold edge round each header
		-- (user, 2026-12-28: "XP", "Quests" and the minus hung in the air), as
		-- wide as the block. In place of the game's own picture (alpha 0): two
		-- borders showed at once before. None over the open list: there the
		-- header is hidden, but for its minus (user).
		for _, h in ipairs(heads) do
			local bg = h.bg
			local fsTop, fsBot = h.fs:GetTop(), h.fs:GetBottom()
			if h.p == over then
				for _, f in ipairs({ bg, h.fs }) do
					if not bands.hidden[f] then hideNow[f] = f:GetAlpha() else hideNow[f] = bands.hidden[f] end
				end
			elseif fsTop and fsBot then
				nh = nh + 1
				local c = bands.heads[nh]
				if not c then
					c = CreateFrame("Frame", nil, bands)
					c.bg = c:CreateTexture(nil, "BACKGROUND")
					c.bg:SetAllPoints(c)
					c.bg:SetColorTexture(unpack(ns.HEAD_BG))
					for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
						local e = c:CreateTexture(nil, "BORDER")
						e:SetColorTexture(unpack(ns.Look.RIM))
						if side == "TOP" or side == "BOTTOM" then
							e:SetHeight(1)
							e:SetPoint(side .. "LEFT")
							e:SetPoint(side .. "RIGHT")
						else
							e:SetWidth(1)
							e:SetPoint("TOP" .. side)
							e:SetPoint("BOTTOM" .. side)
						end
						c[side] = e
					end
					bands.heads[nh] = c
				end
				if not bands.hidden[bg] then hideNow[bg] = bg:GetAlpha() else hideNow[bg] = bands.hidden[bg] end
				local mid = (fsTop + fsBot) / 2 * scale
				local half = 16
				c:SetFrameLevel(bands:GetFrameLevel())   -- under the tracker's text
				c:ClearAllPoints()
				c:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", bandL, mid + half)
				c:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", bandR, mid - half)
				c:Show()
			end
		end
		for i = nh + 1, #bands.heads do bands.heads[i]:Hide() end
		for k, sec in ipairs(sections) do
			local s, look = SectionRow(k), ns.SectionLook[sec.kind]
			local y = sec.top + SEC_UP
			s.icon:SetTexture(look.icon)
			s.icon:ClearAllPoints()
			s.icon:SetPoint("CENTER", UIParent, "BOTTOMLEFT", bandL + 13, y + (secH + 1) / 2)
			LikeTitle(s.name)
			s.name:SetText(look.name)
			s.name:SetTextColor(unpack(ns.Look.GOLD))
			s.name:ClearAllPoints()
			s.name:SetPoint("LEFT", UIParent, "BOTTOMLEFT", bandL + 26, y + (secH + 1) / 2)
			-- The dark band of our tables' heads behind it (user, 2026-12-28): the
			-- XP column's part over the column, the rest under the game's minus.
			if not s.band then
				s.band = trackHolder:CreateTexture(nil, "BACKGROUND")
				s.bandRest = bands:CreateTexture(nil, "BACKGROUND", nil, 2)
			end
			for tex, x in pairs({ [s.band] = { bandL, colRight }, [s.bandRest] = { colRight, bandR } }) do
				tex:SetColorTexture(unpack(ns.HEAD_BG))
				tex:ClearAllPoints()
				tex:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x[1], y + secH)
				tex:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", x[2], y)
			end
			s.line:SetColorTexture(unpack(ns.GRID))
			s.line:ClearAllPoints()
			s.line:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", bandL, y + 1)
			s.line:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", bandR, y)
			s.edge:SetColorTexture(unpack(ns.GRID))
			s.edge:ClearAllPoints()
			s.edge:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", bandL, y + secH + 1)
			s.edge:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", bandR, y + secH)
			-- The whole row takes the click, but for the game's minus on the
			-- first one; lit under the mouse, no sign of its own (user).
			if not s.click then
				local c = CreateFrame("Button", nil, trackHolder)
				c.glow = c:CreateTexture(nil, "HIGHLIGHT")
				c.glow:SetColorTexture(0.35, 0.75, 0.85, 0.10)   -- as in the quest log
				c:SetScript("OnClick", function(self)
					local folds = type(DB.trackerFold) == "table" and DB.trackerFold or {}
					folds[self.kind] = not folds[self.kind] or nil
					DB.trackerFold = folds
					if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
					pcall(UpdateTrackerXP)
				end)
				s.click = c
			end
			s.click.kind = sec.kind
			s.click:ClearAllPoints()
			s.click:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", bandL, y + secH)
			s.click:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", bandR - (sec.first and over and 26 or 0), y)
			s.click.glow:ClearAllPoints()
			s.click.glow:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", bandL, y + secH)
			s.click.glow:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", bandR, y)
		end
		-- "XP" in the header row over the XP column (user), in the header's font.
		local xh = bands.xpHead
		if not xh then
			xh = trackHolder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			xh:SetJustifyH("LEFT")
			xh:SetText("XP")
			bands.xpHead = xh
		end
		local hf = heads[1] and heads[1].p ~= over and heads[1].fs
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
				Band(bands.base, listTop, bottom)
				bands.base:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", colRight, listTop)
			end
			if divY then
				Band(bands.todo, listTop, divY + 4)
				Band(bands.ready, divY - 4, bottom)
			else
				local allDone = true
				for _, it in ipairs(colItems) do if not it.done then allDone = false end end
				Band(allDone and bands.ready or bands.todo, listTop, bottom)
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
	Mute(topHead and tracker.Header.MinimizeButton)
	MoveMinus(over and over.MinimizeButton, minusY, bandR and bandR - 1)
	-- The footer row of the quests in progress (user): right after the last of
	-- them, in the free space before the first ready quest (the tracker's own
	-- lines are never moved). A dark strip across the block: the sum in the XP
	-- column under the numbers, "In progress" where the titles start, a
	-- thin line under it where the ready quests begin.
	if not readyDivider then
		local h = TrackHolder()
		readyDivider = {
			plate = h:CreateTexture(nil, "BACKGROUND"),
			top = h:CreateTexture(nil, "ARTWORK"), bottom = h:CreateTexture(nil, "ARTWORK"),
			num = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"),
			text = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"),
		}
		readyDivider.plate:SetColorTexture(unpack(ns.HEAD_BG))
		readyDivider.top:SetColorTexture(unpack(ns.GRID))
		readyDivider.bottom:SetColorTexture(unpack(ns.GRID))
		readyDivider.top:SetHeight(1)
		readyDivider.bottom:SetHeight(1)
		readyDivider.num:SetJustifyH("RIGHT")
		readyDivider.num:SetTextColor(unpack(ns.Look.GOLD))
		readyDivider.text:SetJustifyH("LEFT")
		readyDivider.text:SetText("In progress")
		readyDivider.text:SetTextColor(unpack(ns.Look.GOLD))
	end
	-- Not on Questie's tracker (no room made there: it would cover a line);
	-- the In progress sum is then on the plate under the list.
	local stripWanted = divY ~= nil and colLeft ~= nil and pendingTotal > 0 and not isQuestie
	-- Never over the quests: only once the ready ones are moved down (below;
	-- then all is measured again). Until then its sum is on that plate too.
	local stripShown = stripWanted and (gapTop - gapBot) >= secH
	do
		local d = readyDivider
		if stripShown then
			local L, R = bandL or divL, bandR or divR
			-- As high as a section's row, as much free over and under it.
			local gap = gapTop - gapBot
			local top = (gap >= SEC_PAD + secH + 6) and (gapTop - SEC_PAD) or (divY + secH / 2)
			local bot = top - secH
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
			d.num:SetText(Short(pendingTotal))
			d.num:ClearAllPoints()
			d.num:SetPoint("RIGHT", UIParent, "BOTTOMLEFT", colRight - 6, mid)
			LikeTitle(d.text)
			d.text:SetTextColor(unpack(ns.Look.GOLD))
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
	for i = labels + 1, #trackLabels do trackLabels[i]:Hide() end
	for k, s in ipairs(trackHolder and trackHolder.sections or {}) do
		local on = sections[k] ~= nil and sections[k].shown == true
		for _, part in pairs(s) do part:SetShown(on) end
		if on and sections[k].first then s.edge:Hide() end
	end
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
		trackTotal.line:SetColorTexture(unpack(ns.GRID))
		-- A dark plate under the totals, like the tracker's header band,
		-- so the numbers read over a bright world.
		trackTotal.plate = TrackHolder():CreateTexture(nil, "BACKGROUND")
		trackTotal.plate:SetColorTexture(unpack(ns.HEAD_BG))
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
				nums[#nums + 1] = "|cffffcc63" .. Short(pendingTotal) .. "|r"
				names[#names + 1] = "|cffffcc63In progress|r"
			end
			if total > 0 then
				nums[#nums + 1] = "|cff66ff66" .. Short(total) .. "|r"
				names[#names + 1] = "|cff66ff66Ready to turn in|r"
			end
			single = { table.concat(nums, "\n"), table.concat(names, "\n") }
		end
		if not trackTotal.label then
			trackTotal.label = TrackHolder():CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
			trackTotal.label:SetJustifyH("LEFT")
		end
		trackTotal.label:Hide()
		trackTotal:SetSpacing(0)
		local sumsH   -- how high the sums are
		if single then
			trackTotal:SetFontObject("GameFontNormalSmall")
			lines[1] = single[1]
			trackTotal:SetText(single[1])
			trackTotal:ClearAllPoints()
			trackTotal:SetJustifyH("RIGHT")
			local lab = trackTotal.label
			LikeTitle(lab)
			lab:SetText(single[2])
			-- The numbers are smaller: each in the middle of its name's row.
			local _, small = trackTotal:GetFont()
			local _, large = lab:GetFont()
			local more = small and large and math.max(0, large - small) or 0
			trackTotal:SetSpacing(more)
			trackTotal:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", colRight - 6, lowest - 13 - more / 2)
			sumsH = lab:GetStringHeight()
			lab:ClearAllPoints()
			lab:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT",
				(titleX and titleX > colLeft) and titleX or colLeft + 80, lowest - 13)
			lab:Show()
		else
			trackTotal:SetFontObject("GameFontNormal")
			if total > 0 then lines[#lines + 1] = "Ready: |cff66ff66" .. Num(total) .. " XP|r" end
			if pendingTotal > 0 then lines[#lines + 1] = "In progress: |cffffcc63" .. Num(pendingTotal) .. " XP|r" end
			trackTotal:SetText(table.concat(lines, "     "))   -- one row (user)
			sumsH = trackTotal:GetStringHeight()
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
			lowest - 13 - (sumsH or 24) - 8)
		plate:SetShown(#lines > 0)
		-- An outer frame round the whole block (user), in the gold of the XP
		-- column's edges: from the top of the list to the bottom of the plate,
		-- from the column's left edge to the block's right one.
		local edges = trackTotal.edges
		if not edges then
			edges = {}
			for i = 1, 4 do
				local e = TrackHolder():CreateTexture(nil, "BORDER")
				e:SetColorTexture(unpack(ns.Look.RIM))
				edges[i] = e
			end
			trackTotal.edges = edges
		end
		local fTop = listTop or (lowest - 5)
		local fBot = (#lines > 0) and (lowest - 13 - (sumsH or 24) - 8) or (lowest - 5)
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
	-- None with the list folded: it lay over the header's plus.
	PlaceGrip(custom and n > 0 and not isQuestie and tracker and tracker:IsVisible() and not DB.noTrackerXP,
		-- In our block's own corner; the mouse area is the whole tracker.
		trackArea and { trackArea[1], bandR or trackArea[2], trackArea[3], trackArea[4] })
	-- The quests down for the sections' rows, the ready ones also for the "In
	-- progress" row; once moved, all is measured again (our labels follow the
	-- moved lines).
	local want = {}
	local k = tracker and tracker:GetEffectiveScale() / UIParent:GetEffectiveScale() or 1
	if lift > 0 then want[lead] = -lift end
	if quests[1] then
		local more, down, any = 0, 0, false
		for i, q in ipairs(quests) do
			if stripWanted and q.done and i > 1 and not quests[i - 1].done then
				more = secH + (quests[i - 1].tall and 0 or SEC_ROOM)
			end
			down = (q.down + more) / k
			any = any or down ~= 0
			if any then want[q.block] = down - lift end   -- less than 0: up, over folded quests
			-- The last one folded: what is under the list comes up to its row.
			if q.tall and i == #quests then
				down = down - (q.tall + SEC_UP + SEC_PAD) / k + BLOCK_GAP
				any = true
			end
		end
		-- What the game lists under the quests (achievements, recipes...).
		local module, below = quests[#quests].block.parentModule, false
		for _, m in ipairs(any and module and type(tracker.modules) == "table" and tracker.modules or {}) do
			if below and m:IsShown() and (Try(m.GetContentsHeight, m) or 0) > 0 then
				want[m] = down - lift
				break
			end
			below = below or m == module
		end
	elseif stripWanted then
		for b in pairs(readyBlocks) do want[b] = (secH + SEC_ROOM) / k - lift end
	end
	-- Quests hidden and no row to open them by: all open, and drawn anew.
	if lost and #folded > 0 and not foldSkip then
		foldSkip = true
		pcall(UpdateTrackerXP)
		foldSkip = false
		return
	end
	SectionRoom(room / k - lift)
	if ShiftBlocks(want) and not reShift then
		reShift = true
		pcall(UpdateTrackerXP)
		reShift = false
	end
end

-- ------------------------------------------------------------ tracker order
-- The game's tracker lists the watched quests in the order they were
-- watched. Ours: quests not done first, by section, lowest level (greenest) on
-- top; quests ready to hand in below, by level alone. A quest moves by being
-- watched again (removed, then added back at the end, with its watch type).
-- Never in combat. The game's watch list (GetQuestIDForQuestWatchIndex) is
-- NOT in tracker order (a first version re-watched only from the first
-- "misplaced" quest by that list and then stopped: new quests landed on top),
-- so all watches are set again whenever the wanted order differs from the
-- one we set last. In a do-block (the 200-locals limit of the main chunk).
local SortTracker
do
local sortApplied = ""
local fadeUntil, later = 0, false
do
	local ev = CreateFrame("Frame")
	pcall(ev.RegisterEvent, ev, "QUEST_TURNED_IN")
	ev:SetScript("OnEvent", function() fadeUntil = GetTime() + 1 end)
end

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
	-- A quest handed in fades out on the tracker, its place kept until then:
	-- the order is set after that.
	local left = fadeUntil - GetTime()
	if left > 0 then
		if not later then
			later = true
			C_Timer.After(left + 0.05, function()
				later = false
				pcall(SortTracker)
			end)
		end
		return
	end
	local cur = Watches()
	if #cur < 2 then
		sortApplied = ""   -- the same quests put back later: in order again
		return
	end
	-- The sections in the quest log's order (LogSections.lua), by level in each.
	local items, kinds, rank = {}, ns.QuestSections and ns.QuestSections() or {}, {}
	for i, kind in ipairs(ns.SectionOrder or {}) do rank[kind] = i end
	for pos, id in ipairs(cur) do
		local info = log[id]
		items[pos] = { id = id, pos = pos, done = (info and info.complete) and true or false,
			lvl = tonumber(info and info.level) or 0, rank = rank[kinds[id] or "zone"] or 0 }
	end
	table.sort(items, function(a, b)
		if a.done ~= b.done then return not a.done end
		if not a.done and a.rank ~= b.rank then return a.rank < b.rank end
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
	local drawn = false   -- ours done with the game's layout since the last change
	local function Soon()
		if running then return end
		drawn = false
		if pending then return end
		pending = true
		C_Timer.After(0.1, function()
			pending = false
			if drawn then return end   -- twice for each change before (user, 2026-12-30)
			running = true
			pcall(UpdateTrackerXP)
			running = false
		end)
	end
	ns.TrackerChanged = Soon
	local hooked = false
	local game = _G.ObjectiveTrackerFrame
	-- The game puts every quest back in its own place each time it lays the
	-- tracker out: down again for the sections' rows at once, before it is
	-- drawn. The tracker's background is what it places last.
	if game and hooksecurefunc and game.NineSlice then
		hooksecurefunc(game.NineSlice, "SetPoint", function()
			if running then return end
			running = true
			drawn = pcall(UpdateTrackerXP)
			running = false
		end)
	end
	if game and hooksecurefunc then
		if type(game.MarkDirty) == "function" then
			hooksecurefunc(game, "MarkDirty", Soon)
			hooked = true
		end
		game:HookScript("OnShow", Soon)
		game:HookScript("OnHide", Soon)
	end
	-- One error while the game lays its tracker out, and it never does again
	-- until a reload: its "dirty" mark is taken off only at the end of a layout
	-- that went through, and with the mark on no new one is asked for. A quest
	-- handed in stayed as an empty place, a new one did not show (user,
	-- 2026-12-27). Seen here by the mark still on well after the last start;
	-- it is taken off and the tracker laid out anew, not in combat. The error
	-- itself is said in chat (Errors.lua).
	if hooked and type(game.UpdateTopPadding) == "function" then
		local WAIT = 0.5
		local started, marked = 0, nil   -- the last layout's start; the first mark after it
		local checking, tries, tried, nudge = false, 0, 0, 1
		local Check
		local function CheckSoon(wait)
			if checking then return end
			checking = true
			C_Timer.After(wait or WAIT, function()
				checking = false
				pcall(Check)
			end)
		end
		-- The field gone with no trace of ours on it: the game's tracker reads
		-- it, and what it does after would count as ours.
		local function Clean(t, k)
			t[k] = nil
			if not issecurevariable then return end
			for i = 42, 4000 do
				if issecurevariable(t, k) then return end
				if t[i] == nil then t[i] = nil end
			end
		end
		function Check()
			if not game.dirty then tries = 0 return end
			local now = GetTime()
			if now - started < WAIT * 0.8 or marked and now - marked < WAIT * 0.8 then
				CheckSoon()   -- laid out a moment ago: marked again, or stuck
				return
			end
			if InCombatLockdown and InCombatLockdown() then return end   -- after the fight, below
			if now - tried > 30 then tries = 0 end
			if tries >= 5 then return end   -- fails each time: not over and over
			tries, tried = tries + 1, now
			Clean(game, "dirty")
			marked = nil
			-- A new height, by a hair: the game marks the tracker itself.
			local h = game:GetHeight()
			if h and h > 0 then
				nudge = -nudge
				game:SetHeight(h + nudge * 0.1)
			end
			CheckSoon(tries * WAIT * 2)
		end
		hooksecurefunc(game, "MarkDirty", function()
			marked = marked or GetTime()
			CheckSoon()
		end)
		hooksecurefunc(game, "UpdateTopPadding", function()
			started, marked = GetTime(), nil
			CheckSoon()
		end)
		local ev = CreateFrame("Frame")
		ev:RegisterEvent("PLAYER_REGEN_ENABLED")
		ev:SetScript("OnEvent", function()
			tries = 0
			CheckSoon()
		end)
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
