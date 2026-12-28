-- Loaded right after Guard.lua. Any Lua error from this addon's files (a file that fails to load included)
-- is also printed in chat, red, once each: the game's error popups are off here, so a broken
-- load was invisible (user: the minimap icon just vanished). Kept in QuestAssistantDB.lastErrors.
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
local errors, looked = {}, {}
local prev = geterrorhandler and geterrorhandler()

local function Say(s)
	if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffff4040Addon error:|r " .. s) end
end

if seterrorhandler then
	seterrorhandler(function(msg, ...)
		local s = tostring(msg)
		-- Our other local addons too (Spoken_Order's "+" vanished with no sign why).
		local ours = s:find("QuestAssistant", 1, true) or s:find("Spoken_Order", 1, true)
			or s:find("Spoken_ukUA_LoreForever", 1, true) or s:find("LoreCard_ukUA", 1, true)
		-- The game's quest tracker: an error in it stops it until a reload
		-- (Tracker.lua starts it again), and names nobody (user, 2026-12-27).
		if not ours and s:find("ObjectiveTracker", 1, true) then ours = true end
		if not ours and debugstack and not looked[s] then
			looked[s] = true
			local ok, stack = pcall(debugstack, 2)
			if ok and type(stack) == "string" and stack:find("Blizzard_ObjectiveTracker", 1, true) then
				ours = true
				s = s .. " (quest tracker)"
			end
		end
		if ours and not errors[s] then
			errors[s] = true
			errors[#errors + 1] = s
			pcall(Say, s)
		end
		if prev then return prev(msg, ...) end
	end)
end

-- Errors from loading time printed again once the chat is surely up, and saved.
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_LOGOUT")
f:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_LOGIN" then
		for _, s in ipairs(errors) do Say(s) end
	elseif type(QuestAssistantDB) == "table" then
		QuestAssistantDB.lastErrors = #errors > 0 and { unpack(errors, 1, math.min(#errors, 10)) } or nil
	end
end)

-- "Interface action failed because of an AddOn" names nobody; say who and what, once each
-- (user, 2026-12-06: the main action bar vanished in combat). Kept in QuestAssistantDB.lastBlocked.
local blocked = {}
local bw = CreateFrame("Frame")
bw:RegisterEvent("ADDON_ACTION_BLOCKED")
bw:RegisterEvent("ADDON_ACTION_FORBIDDEN")
bw:RegisterEvent("PLAYER_LOGOUT")
bw:SetScript("OnEvent", function(_, event, addon, func)
	if event == "PLAYER_LOGOUT" then
		if type(QuestAssistantDB) == "table" then
			QuestAssistantDB.lastBlocked = #blocked > 0 and { unpack(blocked, 1, math.min(#blocked, 10)) } or nil
		end
		return
	end
	if ns.TurnedOff() then return end -- turned off (Options)
	local s = tostring(addon) .. " → " .. tostring(func)
	if blocked[s] then return end
	blocked[s] = true
	blocked[#blocked + 1] = s
	if DEFAULT_CHAT_FRAME then
		DEFAULT_CHAT_FRAME:AddMessage("|cffff4040Blocked:|r " .. s)
	end
end)

-- The other files report their own login steps here.
function QuestAssistant_ReportError(step, err)
	local s = tostring(step) .. ": " .. tostring(err)
	if errors[s] then return end
	errors[s] = true
	errors[#errors + 1] = s
	Say(s)
end
