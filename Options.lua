-- Esc > Options > AddOns > Quest Assistant: the addon on or off, the addons it
-- needs, a card for each setting, the intro. Its own file, run also while the
-- addon is turned off (Guard.lua): it is turned on again here.
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
local DB

local function Try(f, ...)
	local ok, v = pcall(f, ...)
	if ok then return v end
end

local function UpdateTrackerXP() if ns.UpdateTrackerXP then return ns.UpdateTrackerXP() end end

-- The addons this one needs, at the top right across from its name: a heading,
-- then a line for each, "* name  status". The same words, look and code in all
-- of John Dezzer's addons (user, 2026-12-24). right: where the longest line
-- ends. Returns what looks at the states anew, true if all are on; an entry's
-- ready() can say that a loaded addon is still turned off.
local function NeededList(f, right, addons)
	local box = CreateFrame("Frame", nil, f)
	box:SetPoint("TOPRIGHT", f, "TOPLEFT", right, -18)
	box:SetSize(200, 12 + #addons * 18)
	local head = box:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	head:SetPoint("TOPLEFT")
	head:SetText("Requires next addons:")
	local rows = {}
	for i in ipairs(addons) do
		rows[i] = box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		rows[i]:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -6 - (i - 1) * 18)
	end
	return function()
		local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
		local info = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
		local width, all = head:GetStringWidth(), true
		for i, a in ipairs(addons) do
			local state = "|cff4dff4dinstalled and on|r"
			if not (loaded and loaded(a.addon) and (not a.ready or a.ready())) then
				all = false
				local reason = info and select(6, pcall(info, a.addon))   -- pcall's own, then the 5th
				state = reason == "MISSING" and "|cffff4d4dnot installed|r" or "|cffff4d4dinstalled, but turned off|r"
			end
			rows[i]:SetText("\226\128\162 " .. (a.title or a.addon) .. "  " .. state)
			width = math.max(width, rows[i]:GetStringWidth())
		end
		box:SetWidth(width)
		return all
	end
end

local function MakeOptions()
	if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
	local f = CreateFrame("Frame")
	local head = f:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	head:SetPoint("TOPLEFT", 16, -16)
	head:SetText("Quest Assistant")

	-- The whole addon off and on again, by its name: the interface reloads
	-- (Guard.lua). This page stays, to turn it on again.
	local off = ns.TurnedOff()
	local power = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
	-- Smaller than the name, tick and words (user, 2026-12-24); the same head
	-- in all of John Dezzer's addons.
	power:SetSize(20, 20)
	power:SetPoint("LEFT", head, "RIGHT", 10, 0)
	power:SetChecked(not off)
	local plabel = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	plabel:SetPoint("LEFT", power, "RIGHT", 1, 0)
	plabel:SetText(off and "The addon is |cffff6060off|r" or "The addon is |cff66ff66on|r")
	power:SetScript("OnClick", function(self) ns.SetTurnedOff(not self:GetChecked()) end)
	power:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Reloads the interface.", 1, 1, 1)
		GameTooltip:Show()
	end)
	power:SetScript("OnLeave", function() GameTooltip:Hide() end)

	local CW = 600   -- a card's width, below
	local NEEDED = { { addon = "Questie" }, { addon = "QuestieDB" } }
	local ShowNeeded = NeededList(f, 16 + CW, NEEDED)

	-- The cards scroll under the fixed heading and addons list.
	local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -10 - #NEEDED * 18)
	scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -30, 10)
	local body = CreateFrame("Frame", nil, scroll)
	scroll:SetScrollChild(body)

	-- A card as wide as the page for each setting, as in Bag Assistant's
	-- options (user, 2026-12-24): a checkbox, a short name, under them what it
	-- does; right of them a picture from the game as high as the card
	-- (Media/Options: 984 x 512 at the left of a 1024 x 512 file). Off: the
	-- picture greys out, as do cards that need another one that is off.
	local GAP = 10
	local PW, PH = 400, 208
	local CH = PH + 8
	local TW = CW - PW - 16   -- the words' room
	local MEDIA = "Interface\\AddOns\\QuestAssistant\\Media\\Options\\"
	local cards = {}
	local function Refresh()
		for _, c in ipairs(cards) do
			local on = c.get() and true or false
			local parentOn = not off and (not c.parent or (c.parent.get() and true or false))
			c.check:SetChecked(on)
			c.check:SetEnabled(parentOn)
			c.pic:SetDesaturated(not (on and parentOn))
			c.pic:SetAlpha((on and parentOn) and 1 or 0.35)
			local shade = parentOn and 1 or 0.5
			c.label:SetTextColor(shade, shade, shade)
			c.text:SetTextColor(shade, shade, shade)
		end
	end
	local function Border(card, r, g, b, a)
		if card.SetBackdropBorderColor then card:SetBackdropBorderColor(r, g, b, a) end
	end
	local function Card(pic, name, text, get, set, parent)
		local i = #cards
		local card = CreateFrame("Frame", nil, body, BackdropTemplateMixin and "BackdropTemplate" or nil)
		card:SetSize(CW, CH)
		card:SetPoint("TOPLEFT", 0, -i * (CH + GAP))
		if card.SetBackdrop then
			card:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
				edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
			card:SetBackdropColor(0.05, 0.04, 0.03, 0.9)
		end
		Border(card, 0.6, 0.5, 0.3, 0.8)
		local t = card:CreateTexture(nil, "ARTWORK")
		t:SetPoint("TOPRIGHT", -4, -4)
		t:SetSize(PW, PH)
		t:SetTexture(MEDIA .. pic)
		t:SetTexCoord(0, 984 / 1024, 0, 1)
		local c = CreateFrame("CheckButton", nil, card, "UICheckButtonTemplate")
		c:SetSize(26, 26)
		c:SetPoint("TOPLEFT", 4, -6)
		local l = card:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		l:SetPoint("TOPLEFT", c, "TOPRIGHT", 2, -7)
		l:SetWidth(TW - 26)
		l:SetJustifyH("LEFT")
		l:SetText(name)
		local d = card:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		d:SetPoint("TOPLEFT", l, "BOTTOMLEFT", -20, -10)
		d:SetWidth(TW - 10)
		d:SetJustifyH("LEFT")
		d:SetSpacing(2)
		d:SetText(text)
		local entry = { get = get, check = c, pic = t, label = l, text = d, parent = parent, name = name }
		c:SetScript("OnClick", function(self)
			set(self:GetChecked() and true or false)
			Refresh()
		end)
		-- The whole card is the switch; greyed out, it says what to turn on.
		card:EnableMouse(true)
		card:SetScript("OnMouseUp", function() if c:IsEnabled() then c:Click() end end)
		local function Tip()
			Border(card, 1, 0.82, 0, 1)
			if parent and not off and not parent.get() then
				GameTooltip:SetOwner(card, "ANCHOR_RIGHT")
				GameTooltip:AddLine("Turn on \"" .. parent.name .. "\" first.", 1, 0.4, 0.4, true)
				GameTooltip:Show()
			end
		end
		local function Untip()
			Border(card, 0.6, 0.5, 0.3, 0.8)
			GameTooltip:Hide()
		end
		card:SetScript("OnEnter", Tip)
		card:SetScript("OnLeave", Untip)
		c:SetScript("OnEnter", Tip)
		c:SetScript("OnLeave", Untip)
		cards[#cards + 1] = entry
		return entry
	end

	local xpCol = Card("xpcol", "XP on the tracker",
		"Adds a column to the quest tracker with the XP each quest gives, and two totals: in progress and ready to turn in.",
		function() return not DB.noTrackerXP end,
		function(v) DB.noTrackerXP = not v; UpdateTrackerXP() end)
	-- The user's experiment: the game's own tracker, ours only under the mouse.
	Card("hover", "Only under the mouse",
		"Shows the XP column and totals only while the mouse is over the tracker. Off: always there.",
		function() return not DB.trackerAlways end,
		function(v) DB.trackerAlways = not v; UpdateTrackerXP() end, xpCol)

	-- The first-run tour again (Intro.lua); the Options window is closed first,
	-- since the tour lights parts of the screen behind it.
	local intro = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
	intro:SetSize(140, 22)
	intro:SetPoint("TOPLEFT", 0, -#cards * (CH + GAP) - 4)
	intro:SetText("Show intro again")
	intro:SetEnabled(not off)
	intro:SetScript("OnClick", function()
		if SettingsPanel and SettingsPanel:IsShown() then pcall(HideUIPanel, SettingsPanel) end
		C_Timer.After(0.2, function() if ns.StartIntro then ns.StartIntro() end end)
	end)
	-- The author's own button (user: not for other players): a screenshot of
	-- every tour step, for docs/tour. Shown only with the author's helper
	-- addon JohnDezzerDev, which is not in this addon's repository or release.
	local photos = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
	photos:SetSize(150, 22)
	photos:SetPoint("LEFT", intro, "RIGHT", 8, 0)
	photos:SetText("Screenshot the intro")
	photos:Hide()   -- until ShowDev finds the helper addon
	photos:SetScript("OnClick", function()
		if SettingsPanel and SettingsPanel:IsShown() then pcall(HideUIPanel, SettingsPanel) end
		if ns.StartIntroPhotos then C_Timer.After(0.2, ns.StartIntroPhotos) end
	end)
	local function ShowDev()
		local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
		local dev = _G.JohnDezzerDev or (loaded and Try(loaded, "JohnDezzerDev"))
		-- Not on the tour's own settings screenshot (Intro.lua's photo run).
		photos:SetShown(dev and not off and not ns.introPhotos and true or false)
	end
	body:SetSize(CW, #cards * (CH + GAP) + 34)

	ShowNeeded()
	Refresh()
	ShowDev()
	f:HookScript("OnShow", function() ShowNeeded(); Refresh(); ShowDev() end)
	-- Hidden until the Options window shows it: then OnShow runs on every opening
	-- (a frame made visible never got it, so checkboxes and On/Off stayed blank).
	f:Hide()

	local cat = Settings.RegisterCanvasLayoutCategory(f, "Quest Assistant")
	Settings.RegisterAddOnCategory(cat)
	ns.optionsCategory = cat   -- the intro opens this page
end

-- /exp: this addon's settings page (user, 2026-11-29); again: closed.
SLASH_QUESTKILLXPEXP1 = "/exp"
SlashCmdList.QUESTKILLXPEXP = function()
	local panel = _G.SettingsPanel
	if panel and panel:IsShown() then pcall(HideUIPanel, panel) return end
	local cat = ns.optionsCategory
	if cat and Settings and Settings.OpenToCategory then
		pcall(Settings.OpenToCategory, cat.GetID and cat:GetID() or cat)
	end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
	DB = QuestAssistantDB
	local ok, err = pcall(MakeOptions)
	if not ok and type(QuestAssistant_ReportError) == "function" then QuestAssistant_ReportError("options", err) end
end)
