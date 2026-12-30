local addonName, ns = ...

local db

local RULES = {
	{ "LOOT_ROLL_NEED_SELF", "choice", "need", { "item" }, true },
	{ "LOOT_ROLL_GREED_SELF", "choice", "greed", { "item" }, true },
	{ "LOOT_ROLL_DISENCHANT_SELF", "choice", "disenchant", { "item" }, true },
	{ "LOOT_ROLL_PASSED_SELF_AUTO", "choice", "pass", { "item" }, true },
	{ "LOOT_ROLL_PASSED_SELF", "choice", "pass", { "item" }, true },
	{ "LOOT_ROLL_YOU_WON_NO_SPAM_NEED", "won", "need", { "roll", "item" }, true },
	{ "LOOT_ROLL_YOU_WON_NO_SPAM_GREED", "won", "greed", { "roll", "item" }, true },
	{ "LOOT_ROLL_YOU_WON_NO_SPAM_DE", "won", "disenchant", { "roll", "item" }, true },
	{ "LOOT_ROLL_YOU_WON", "won", nil, { "item" }, true },
	{ "LOOT_ROLL_WON_NO_SPAM_NEED", "won", "need", { "name", "roll", "item" } },
	{ "LOOT_ROLL_WON_NO_SPAM_GREED", "won", "greed", { "name", "roll", "item" } },
	{ "LOOT_ROLL_WON_NO_SPAM_DE", "won", "disenchant", { "name", "roll", "item" } },
	{ "LOOT_ROLL_NEED", "choice", "need", { "name", "item" } },
	{ "LOOT_ROLL_GREED", "choice", "greed", { "name", "item" } },
	{ "LOOT_ROLL_DISENCHANT", "choice", "disenchant", { "name", "item" } },
	{ "LOOT_ROLL_PASSED_AUTO_FEMALE", "choice", "pass", { "name", "item" } },
	{ "LOOT_ROLL_PASSED_AUTO", "choice", "pass", { "name", "item" } },
	{ "LOOT_ROLL_PASSED", "choice", "pass", { "name", "item" } },
	{ "LOOT_ROLL_ROLLED_NEED", "roll", "need", { "roll", "item", "name" } },
	{ "LOOT_ROLL_ROLLED_NEED_ROLE_BONUS", "roll", "need", { "roll", "item", "name" } },
	{ "LOOT_ROLL_ROLLED_GREED", "roll", "greed", { "roll", "item", "name" } },
	{ "LOOT_ROLL_ROLLED_DE", "roll", "disenchant", { "roll", "item", "name" } },
	{ "LOOT_ROLL_WON", "won", nil, { "name", "item" } },
	{ "LOOT_ROLL_ALL_PASSED", "allpassed", nil, { "item" } },
}

local function Escape(s)
	return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
end

local function Compile(fmt, strip, roles)
	if strip then
		fmt = fmt:gsub("|3%-%d+%(([^%)]*)%)", "%1")
	end
	local parts, order, seq, pos = { "^" }, {}, 0, 1
	while true do
		local s, e, num, kind = fmt:find("%%(%d*)%$?([sd%%])", pos)
		if not s then
			parts[#parts + 1] = Escape(fmt:sub(pos))
			break
		end
		parts[#parts + 1] = Escape(fmt:sub(pos, s - 1))
		if kind == "%" then
			parts[#parts + 1] = "%%"
		else
			seq = seq + 1
			local argNum = tonumber(num) or seq
			order[#order + 1] = argNum
			if kind == "d" then
				parts[#parts + 1] = "(%d+)"
			elseif roles[argNum] == "item" then
				parts[#parts + 1] = "(.-|h|r)"
			else
				parts[#parts + 1] = "(.-)"
			end
		end
		pos = e + 1
	end
	parts[#parts + 1] = "$"
	return table.concat(parts), order
end

local COMPILED = {}
for _, rule in ipairs(RULES) do
	local fmt = _G[rule[1]]
	if type(fmt) == "string" then
		if fmt:find("|HlootHistory:", 1, true) then
			table.insert(rule[4], 1, "history")
		end
		local literal, literalOrder = Compile(fmt, false, rule[4])
		local plain, plainOrder = Compile(fmt, true, rule[4])
		local variants = { { literal, literalOrder } }
		if plain ~= literal then
			variants[2] = { plain, plainOrder }
		end
		COMPILED[#COMPILED + 1] = { rule = rule, variants = variants }
	end
end

local function ParseMessage(msg)
	for _, compiled in ipairs(COMPILED) do
		local rule = compiled.rule
		for _, variant in ipairs(compiled.variants) do
			local c1, c2, c3, c4 = msg:match(variant[1])
			if c1 then
				local captures, data = { c1, c2, c3, c4 }, {}
				for k, argNum in ipairs(variant[2]) do
					data[rule[4][argNum]] = captures[k]
				end
				return rule, data
			end
		end
	end
end

local function GetRoster()
	local roster, players = {}, {}
	local function add(unit)
		local name = UnitName(unit)
		if name and not players[name] then
			roster[#roster + 1] = name
			players[name] = { class = select(2, UnitClass(unit)) }
		end
	end
	local numRaid = IsInRaid() and GetNumGroupMembers() or 0
	if numRaid > 0 then
		for i = 1, numRaid do
			add("raid" .. i)
		end
	else
		add("player")
		for i = 1, GetNumSubgroupMembers() do
			add("party" .. i)
		end
	end
	return roster, players
end

function ns.TrimEntries()
	local entries = db.entries
	while #entries > db.maxEntries do
		table.remove(entries)
	end
end

local currentEntries = setmetatable({}, { __mode = "k" })
local testTimers = {}
ns.testEntries = {}

local function PassesItemFilter(entry)
	if entry.ignoreFilter then
		return true
	end
	if entry.quality == nil then
		entry.quality = select(3, GetItemInfo(entry.link))
	end
	if entry.quality and entry.quality < db.minQuality then
		return false
	end
	if entry.classID == nil then
		local itemID = entry.key and tonumber(entry.key:match("^item:(%d+)"))
		entry.classID = itemID and select(6, GetItemInfoInstant(itemID))
	end
	return not (entry.classID and db.classes[entry.classID] == false)
end

local function Participated(entry)
	local me = UnitName("player")
	local player = entry.players[me]
	return (me and entry.winner == me) or (player and player.choice and player.choice ~= "pass")
end

function ns.PassesFilter(entry)
	return (not db.onlyMine or Participated(entry)) and PassesItemFilter(entry)
end

local function NewEntry(entries, link, texture, quality, count, rollID, rollTime, roster, players)
	local entry = {
		link = link,
		key = link:match("|H(item:[^|]+)|h"),
		texture = texture,
		quality = quality,
		count = count,
		rollID = rollID,
		rollTime = rollTime,
		startTime = GetTime(),
		roster = roster,
		players = players,
	}
	table.insert(entries, 1, entry)
	currentEntries[entry] = true
	if entries == db.entries then
		ns.TrimEntries()
	end
	return entry
end

local function Stem(s)
	return (s:gsub("[%z\1-\127\194-\244][\128-\191]*$", ""))
end

local function Lookup(entry, name)
	if entry.players[name] then
		return name
	end
	local stem = Stem(name)
	for _, known in ipairs(entry.roster) do
		if (stem ~= "" and Stem(known) == stem) or name:sub(1, #known) == known then
			return known
		end
	end
end

local function Resolve(entry, name)
	local known = Lookup(entry, name)
	if known then
		return known
	end
	entry.roster[#entry.roster + 1] = name
	entry.players[name] = {}
	return name
end

local function Finish(entry)
	entry.done, entry.rollID, entry.rollTime = true, nil, nil
end

local function Find(entries, key, kind, name, history)
	if history then
		for _, entry in ipairs(entries) do
			if currentEntries[entry] and entry.key == key and entry.history == history then
				return entry
			end
		end
	end

	local fallback
	for i = #entries, 1, -1 do
		local entry = entries[i]
		if not entry.done and not entry.cancelled and entry.key == key and (not history or not entry.history) then
			if kind == "won" or kind == "allpassed" then
				return entry
			end
			local player = entry.players[Lookup(entry, name)]
			if not (player and player[kind == "roll" and "roll" or "choice"]) then
				return entry
			end
			fallback = fallback or entry
		end
	end
	if kind == "choice" then
		return fallback
	end
end

local function HandleLootMessage(msg, entries)
	if not db or type(msg) ~= "string" then
		return
	end
	local rule, data = ParseMessage(msg)
	if not rule then
		return
	end
	local kind = rule[2]
	local name = rule[5] and UnitName("player") or data.name
	if not data.item or (not name and kind ~= "allpassed") then return end
	local key = data.item:match("|H(item:[^|]+)|h")
	if not key then
		return
	end
	local entry = Find(entries, key, kind, name, data.history)
	if entry and entry.done and not entry.cancelled then
		if kind ~= "won" or not data.roll or entry.winRoll or not entry.winner or Lookup(entry, name) ~= entry.winner then
			return
		end
	end
	if not entry then
		if entries ~= db.entries then return end
		local _, _, quality, _, _, _, _, _, _, texture = GetItemInfo(data.item)
		entry = NewEntry(entries, data.item, texture, quality, nil, nil, nil, GetRoster())
	end
	entry.history = data.history or entry.history
	if kind == "won" or kind == "allpassed" then
		entry.cancelled = nil
	end
	local checkParticipation = entries == db.entries and db.onlyMine and db.autoShow and not Participated(entry)
	if kind == "choice" then
		entry.players[Resolve(entry, name)].choice = rule[3]
	elseif kind == "roll" then
		local player = entry.players[Resolve(entry, name)]
		player.choice, player.roll = rule[3], tonumber(data.roll)
	elseif kind == "won" then
		local winner = Resolve(entry, name)
		local roll = tonumber(data.roll)
		entry.winner, entry.winRoll = winner, roll
		if rule[3] then
			local player = entry.players[winner]
			player.choice, player.roll = player.choice or rule[3], player.roll or roll
		end
		Finish(entry)
	else
		entry.allPassed = true
		Finish(entry)
	end
	if checkParticipation and ns.PassesFilter(entry) then
		ns.Show()
	else
		ns.Refresh()
	end
end

function ns.HandleLootMessage(msg)
	HandleLootMessage(msg, db and db.entries)
end

function ns.StopTest()
	for timer in pairs(testTimers) do
		timer:Cancel()
	end
	wipe(testTimers)
	ns.testEntries = {}
end

function ns.ClearHistory()
	ns.StopTest()
	wipe(db.entries)
	ns.Refresh()
end

local function Print(text)
	DEFAULT_CHAT_FRAME:AddMessage("LootLens: " .. text)
end

function ns.RunTest()
	ns.StopTest()
	local entries = ns.testEntries
	local links, seen, filtered = {}, {}, true
	local function add(link)
		local key = link and link:match("|H(item:[^|]+)|h")
		if key and not seen[key] and #links < 2 and (not filtered or PassesItemFilter({ link = link, key = key })) then
			seen[key] = true
			links[#links + 1] = link
		end
	end
	local function scan()
		for bag = 0, 4 do
			for slot = 1, GetContainerNumSlots(bag) do
				add(GetContainerItemLink(bag, slot))
			end
		end
		for slot = 1, 19 do
			add(GetInventoryItemLink("player", slot))
		end
	end
	scan()
	if #links == 0 then
		filtered = false
		scan()
	end
	if #links == 0 then
		ns.Refresh()
		Print("нет предметов в сумках и на персонаже для теста")
		return
	end

	local me = UnitName("player")
	local function cast()
		return { me, "Артас", "Джайна", "Тралл", "Вариан" }, {
			[me] = { class = select(2, UnitClass("player")) },
			["Артас"] = { class = "PALADIN" },
			["Джайна"] = { class = "MAGE" },
			["Тралл"] = { class = "SHAMAN" },
			["Вариан"] = { class = "WARRIOR" },
		}
	end
	for i = #links, 1, -1 do
		local _, _, quality, _, _, _, _, _, _, texture = GetItemInfo(links[i])
		local sample = NewEntry(entries, links[i], texture, quality, 1, nil, 30000, cast())
		sample.test = true
		sample.ignoreFilter = not filtered
	end

	local function say(delay, id, ...)
		local fmt, args = _G[id], { ... }
		if fmt then
			if fmt:find("|HlootHistory:", 1, true) then
				table.insert(args, 1, 0)
			end
			local timer
			timer = C_Timer.NewTimer(delay, function()
				if entries == ns.testEntries then
					testTimers[timer] = nil
					HandleLootMessage(format(fmt, unpack(args)), entries)
				end
			end)
			testTimers[timer] = true
		end
	end
	local first, second = links[1], links[2]
	say(1, "LOOT_ROLL_NEED", "Артас", first)
	say(db.onlyMine and 0 or 2, "LOOT_ROLL_GREED_SELF", first)
	say(3, "LOOT_ROLL_PASSED", "Джайна", first)
	say(4, "LOOT_ROLL_DISENCHANT", "Тралл", first)
	say(5, "LOOT_ROLL_NEED", "Вариан", first)
	say(5.5, "LOOT_ROLL_ROLLED_NEED", 62, first, "Вариан")
	say(6, "LOOT_ROLL_ROLLED_NEED", 87, first, "Артас")
	say(7, "LOOT_ROLL_ROLLED_GREED", 54, first, me)
	say(8, "LOOT_ROLL_ROLLED_DE", 33, first, "Тралл")
	say(10, "LOOT_ROLL_WON", "Артас", first)
	if second then
		say(1.5, "LOOT_ROLL_PASSED_SELF", second)
		say(2.5, "LOOT_ROLL_NEED", "Джайна", second)
		say(3.5, "LOOT_ROLL_PASSED", "Артас", second)
		say(4.5, "LOOT_ROLL_PASSED", "Тралл", second)
		say(6.5, "LOOT_ROLL_PASSED", "Вариан", second)
		say(8.5, "LOOT_ROLL_ROLLED_NEED", 91, second, "Джайна")
		say(9, "LOOT_ROLL_WON", "Джайна", second)
	end
	ns.Show()
end

local handlers = {}

function handlers.START_LOOT_ROLL(rollID, rollTime)
	local link = GetLootRollItemLink(rollID)
	if not link then
		return
	end
	local texture, _, count, quality = GetLootRollItemInfo(rollID)
	local entry = NewEntry(db.entries, link, texture, quality, count, rollID, rollTime, GetRoster())
	if db.autoShow and ns.PassesFilter(entry) then
		ns.Show()
	else
		ns.Refresh()
	end
end

function handlers.CANCEL_LOOT_ROLL(rollID)
	if rollID == nil then return end
	for _, entry in ipairs(db.entries) do
		if entry.rollID == rollID then
			entry.cancelled = true
			Finish(entry)
		end
	end
	ns.Refresh()
end

function handlers.CHAT_MSG_LOOT(msg)
	ns.HandleLootMessage(msg)
end

local DEFAULTS = {
	autoShow = true,
	onlyMine = false,
	hideDetailsInCombat = false,
	collapsed = false,
	minQuality = 2,
	classes = {},
	showPassed = true,
	showWaiting = true,
	maxEntries = 50,
	minimap = { hide = false, minimapPos = 200 },
}

local function Fill(target, defaults)
	for key, value in pairs(defaults) do
		if type(value) == "table" then
			if type(target[key]) ~= "table" then
				target[key] = {}
			end
			Fill(target[key], value)
		elseif target[key] == nil then
			target[key] = value
		end
	end
end

local function Init()
	LootLensDB = LootLensDB or {}
	db = LootLensDB
	Fill(db, DEFAULTS)
	if type(db.entries) ~= "table" then
		db.entries = {}
	end
	if db.minimap.angle then
		db.minimap.minimapPos, db.minimap.angle = db.minimap.angle, nil
	end
	for _, entry in ipairs(db.entries) do
		entry.rollID = nil
		if not entry.winner then
			entry.done = true
		end
	end
	ns.db = db
	ns.RestorePosition()
	ns.RegisterMinimapButton()
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("START_LOOT_ROLL")
events:RegisterEvent("CANCEL_LOOT_ROLL")
events:RegisterEvent("CHAT_MSG_LOOT")
events:SetScript("OnEvent", function(_, event, arg1, arg2)
	if event == "ADDON_LOADED" then
		if arg1 == addonName then
			Init()
		end
	elseif db then
		handlers[event](arg1, arg2)
	end
end)

SLASH_LOOTLENS1 = "/lootlens"
SlashCmdList.LOOTLENS = function(msg)
	if not db then
		return
	end
	local cmd = msg:lower():match("^%s*(%S*)")
	if cmd == "" then
		ns.Toggle()
	elseif cmd == "auto" then
		db.autoShow = not db.autoShow
		Print("автоматическое открытие окна " .. (db.autoShow and "включено" or "выключено"))
	elseif cmd == "clear" then
		ns.ClearHistory()
	elseif cmd == "test" then
		ns.RunTest()
	elseif cmd == "config" or cmd == "options" then
		ns.OpenOptions()
	else
		Print("/lootlens [auto | clear | test | config]")
	end
end
