-- FadeUI: hide the UI like Alt-Z, one element at a time.
--
-- How it works
--   Each Blizzard element (an action bar, the player frame, the minimap...) is
--   moved into an invisible "holder" frame that sits exactly where its old parent
--   was, so nothing moves or changes size. The holder is shown or hidden by a
--   secure state driver ("[combat] show; hide" and so on). A hidden holder hides
--   the element completely, like Alt-Z: it can't be seen or clicked, but keybinds
--   still fire. State drivers are run by Blizzard's secure code, so elements appear
--   and disappear in combat without "action blocked" errors. Out of combat, a hide
--   can wait (fade-out delay) and fade out before it happens.
--
--   Moving protected frames is only allowed out of combat, so setting changes made
--   during a fight are applied as soon as the fight ends.
--
--   While Edit Mode is open, or FadeUI is switched off, every element is put back
--   under its original parent: your normal UI, untouched.

local ADDON, ns = ...

local FadeUI = {}
ns.FadeUI = FadeUI
_G.FadeUI = FadeUI

local PREFIX = "|cff66ccffFadeUI|r: "
function FadeUI.Print(msg, ...)
	if select("#", ...) > 0 then msg = msg:format(...) end
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end
local Print = FadeUI.Print

-------------------------------------------------------------------------------
-- Modes
-------------------------------------------------------------------------------

FadeUI.MODES = {
	{ key = "always", label = "Always",
	  tip = "Always shown, like the normal UI.",
	  color = { 0.24, 0.55, 0.30 }, driver = "show" },
	{ key = "combat", label = "In combat",
	  tip = "Shown only while you are in combat.",
	  color = { 0.72, 0.24, 0.20 }, driver = "[combat] show; hide" },
	{ key = "target", label = "Combat/Target",
	  tip = "Shown in combat, and whenever you have something targeted.",
	  color = { 0.80, 0.48, 0.14 }, driver = "[combat] show; [@target,exists] show; hide" },
	{ key = "ooc", label = "Out of combat",
	  tip = "Shown only while you are NOT in combat.",
	  color = { 0.22, 0.44, 0.75 }, driver = "[combat] hide; show" },
	{ key = "never", label = "Never",
	  tip = "Always hidden while FadeUI is on. Keybinds still work.",
	  color = { 0.36, 0.36, 0.40 }, driver = "hide" },
}
-- Chat has its own modes: it hides when idle rather than by combat state.
FadeUI.CHAT_MODES = {
	{ key = "always", label = "Always",
	  tip = "Always shown, like the normal UI.",
	  color = { 0.24, 0.55, 0.30 }, driver = "show" },
	{ key = "active", label = "When active",
	  tip = "Hides once the chat window you're looking at has had no new message, and you haven't typed, for the idle time. The next message brings it back.",
	  color = { 0.22, 0.44, 0.75 }, driver = "show" },
	{ key = "typing", label = "While typing",
	  tip = "Hidden except while you type a message.",
	  color = { 0.36, 0.36, 0.40 }, driver = "hide" },
}

-- Each list gets a lookup by key.
for _, list in ipairs({ FadeUI.MODES, FadeUI.CHAT_MODES }) do
	list.byKey = {}
	for i, m in ipairs(list) do
		m.index = i
		list.byKey[m.key] = m
	end
end
local MODE = FadeUI.MODES.byKey
FadeUI.MODE = MODE

-- While simulating combat (see SetSimCombat), drivers treat [combat] as always
-- true, so modes can be tried out without a fight. Not saved.
FadeUI.simCombat = false
function FadeUI.Driver(mode)
	if FadeUI.simCombat then return (mode.driver:gsub("%[combat%]", "[]")) end
	return mode.driver
end

-------------------------------------------------------------------------------
-- Situations
--
-- An element's settings (its mode, On hover and own fade times) are its Normal
-- ones, unless the situation you're in has its own for it (db.situations, see
-- Settings). The first situation in this list that's on is the one in use, so
-- one higher up wins: a flight over a city is a Flight path. Each is checked
-- again on its events and at each loading screen. To add one, add a line.
-------------------------------------------------------------------------------

local NORMAL = "normal" -- none of the situations below
FadeUI.NORMAL = NORMAL

local function InstanceType()
	return select(2, GetInstanceInfo())
end

FadeUI.SITUATIONS = {
	{ key = "dungeon", label = "Dungeon",      tip = "In a dungeon.",
	  on = function() return InstanceType() == "party" end },
	{ key = "raid",    label = "Raid",         tip = "In a raid.",
	  on = function() return InstanceType() == "raid" end },
	{ key = "pvp",     label = "Battleground", tip = "In a battleground.",
	  on = function() return InstanceType() == "pvp" end },
	{ key = "flight",  label = "Flight path",  tip = "While you're on a flight path.",
	  -- The player's flags change as the flight starts and ends. UnitOnTaxi is
	  -- still the old value at PLAYER_CONTROL_LOST and PLAYER_CONTROL_GAINED.
	  on = function() return UnitOnTaxi("player") end, events = { "UNIT_FLAGS" } },
	{ key = "resting", label = "City or inn",  tip = "While you're resting, in a city or an inn.",
	  on = function() return IsResting() end, events = { "PLAYER_UPDATE_RESTING" } },
}
local SITUATION = {}
FadeUI.SITUATIONS.byKey = SITUATION
for _, s in ipairs(FadeUI.SITUATIONS) do SITUATION[s.key] = s end

function FadeUI.SituationLabel(key)
	return key == NORMAL and "Normal" or SITUATION[key] and SITUATION[key].label or key
end

-- The situation you're in, and one being tried out instead (see
-- SetSimSituation). Not saved.
local situation = NORMAL
FadeUI.simSituation = nil

-- The situation whose settings are in use.
function FadeUI.GetSituation()
	return FadeUI.simSituation or situation
end

-- Checks which situation you're in. Returns whether it changed.
local function UpdateSituation()
	local now = NORMAL
	for _, s in ipairs(FadeUI.SITUATIONS) do
		if s.on() then
			now = s.key
			break
		end
	end
	if now == situation then return false end
	situation = now
	return true
end

-------------------------------------------------------------------------------
-- Elements
-------------------------------------------------------------------------------

local CHAT_FRAMES = {
	"GeneralDockManager", "ChatFrameMenuButton", "ChatFrameChannelButton",
	"ChatFrameToggleVoiceDeafenButton", "ChatFrameToggleVoiceMuteButton",
	"TextToSpeechButton", "QuickJoinToastButton", "CombatLogQuickButtonFrame_Custom",
}
for i = 1, 10 do
	CHAT_FRAMES[#CHAT_FRAMES + 1] = "ChatFrame" .. i
	CHAT_FRAMES[#CHAT_FRAMES + 1] = "ChatFrame" .. i .. "Tab"
	CHAT_FRAMES[#CHAT_FRAMES + 1] = "ChatFrame" .. i .. "EditBox"
end

FadeUI.GROUPS = {
	{ title = "Action bars", bars = true, items = {
		{ key = "bar1",   label = "Action Bar 1",       frames = { "MainActionBar", "MainMenuBar" }, default = "combat", drag = true },
		{ key = "bar2",   label = "Action Bar 2",       frames = { "MultiBarBottomLeft" },  default = "combat", drag = true },
		{ key = "bar3",   label = "Action Bar 3",       frames = { "MultiBarBottomRight" }, default = "combat", drag = true },
		{ key = "bar4",   label = "Action Bar 4",       frames = { "MultiBarRight" },       default = "combat", drag = true },
		{ key = "bar5",   label = "Action Bar 5",       frames = { "MultiBarLeft" },        default = "combat", drag = true },
		{ key = "bar6",   label = "Action Bar 6",       frames = { "MultiBar5" },           default = "never", drag = true },
		{ key = "bar7",   label = "Action Bar 7",       frames = { "MultiBar6" },           default = "never", drag = true },
		{ key = "bar8",   label = "Action Bar 8",       frames = { "MultiBar7" },           default = "never", drag = true },
		{ key = "stance", label = "Stance / Form Bar",  frames = { "StanceBar" },           default = "combat" },
		{ key = "totembar", label = "Totem Bar",        frames = { "MultiCastActionBarFrame" }, default = "combat", drag = true },
		{ key = "petbar", label = "Pet Bar",            frames = { "PetActionBar" },        default = "never", drag = true },
	}},
	{ title = "Unit frames", items = {
		{ key = "player",  label = "Player Frame",      frames = { "PlayerFrame" },         default = "target" },
		{ key = "pet",     label = "Pet Frame",         frames = { "PetFrame" },            default = "target" },
		{ key = "totems",  label = "Totem Timers",      frames = { "TotemFrame" },          default = "target", direct = true,
		  note = "Only appears while you have a totem out. Sits under the Player Frame, so it is also hidden whenever that is." },
		-- Target of Target has no row: its own code goes by its parent, the Target Frame.
		{ key = "target",  label = "Target Frame",      frames = { "TargetFrame" },         default = "target",
		  note = "Target of Target sits inside it, so it comes and goes with it." },
		{ key = "focus",   label = "Focus Frame",       frames = { "FocusFrame" },          default = "target" },
		{ key = "castbar", label = "Cast Bar",          frames = { "PlayerCastingBarFrame" }, default = "always", direct = true,
		  note = "Only appears while you cast anyway. If it is locked to the Player Frame in Edit Mode, it hides with that frame too." },
		{ key = "swing",   label = "Swing Timers",      frames = { "SwingTimerMainHandFrame", "SwingTimerOffHandFrame", "SwingTimerRangedFrame" }, default = "combat" },
		{ key = "boss",    label = "Boss Frames",       frames = { "BossTargetFrameContainer" }, default = "target" },
	}},
	{ title = "Group frames", items = {
		-- Raid-style party frames (CompactPartyFrame) are inside PartyFrame and laid out by it.
		{ key = "party",   label = "Party Frames",      frames = { "PartyFrame" },          default = "combat" },
		{ key = "raid",    label = "Raid Frames",       frames = { "CompactRaidFrameContainer" }, default = "combat" },
		{ key = "raidmgr", label = "Raid Manager Tab",  frames = { "CompactRaidFrameManager" },   default = "never" },
	}},
	{ title = "Everything else", items = {
		{ key = "minimap", label = "Minimap",           frames = { "MinimapCluster" },      default = "never" },
		{ key = "buffs",   label = "Buffs",             frames = { "BuffFrame" },           default = "target" },
		{ key = "debuffs", label = "Debuffs",           frames = { "DebuffFrame" },         default = "combat" },
		{ key = "tracker", label = "Quest Tracker",     frames = { "ObjectiveTrackerFrame" }, default = "target", direct = true },
		{ key = "chat",    label = "Chat",              frames = CHAT_FRAMES,               default = "active", modes = FadeUI.CHAT_MODES,
		  note = "Chat always comes back while you are typing a message." },
		{ key = "micro",   label = "Menu Buttons",      frames = { "MicroMenuContainer" },  default = "never" },
		{ key = "bags",    label = "Bag Buttons",       frames = { "BagsBar" },             default = "never" },
		-- The bars' own code calls their parent, so the frame they're in is hidden
		-- instead. Hover goes by the bars, which sit apart from it.
		{ key = "xp",      label = "XP / Rep Bars",     frames = { "StatusTrackingBarManager" }, default = "never",
		  hover = { "MainStatusTrackingBarContainer", "SecondaryStatusTrackingBarContainer" } },
		{ key = "cdm",     label = "Cooldown Manager",  frames = { "EssentialCooldownViewer", "UtilityCooldownViewer", "BuffIconCooldownViewer", "BuffBarCooldownViewer" }, default = "combat", direct = true },
		{ key = "meter",   label = "Damage Meter",      frames = { "DamageMeter" },         default = "combat" },
	}},
}

-- How each frame is hidden, by name. Without one, a frame is moved into a holder
-- (see Attach), which is secure if the frame is protected.
--   "direct"  - stays where it is and is hidden itself, with no fade (AttachDirect).
--               An element's `direct = true` sets this for all its frames.
--   "inPlace" - stays where it is and is its own holder (AttachInPlace)
--   "secure"  - moved into a holder that's always secure, for a frame that's
--               only protected some of the time
local FRAME_STYLE = {}

local ELEMENTS, BY_KEY = {}, {}
FadeUI.ELEMENTS, FadeUI.BY_KEY, FadeUI.FRAME_STYLE = ELEMENTS, BY_KEY, FRAME_STYLE

local function Register(el, group)
	el.modes = el.modes or FadeUI.MODES
	el.bar = group.bars -- shown in Quick Keybind Mode (see BarsPeek)
	el.group = group
	if el.direct then
		for _, name in ipairs(el.frames) do FRAME_STYLE[name] = "direct" end
	end
	ELEMENTS[#ELEMENTS + 1] = el
	BY_KEY[el.key] = el
end

for _, group in ipairs(FadeUI.GROUPS) do
	for _, el in ipairs(group.items) do Register(el, group) end
end

-- The group with this title, added after the others if it's new.
function FadeUI.GetGroup(title)
	for _, group in ipairs(FadeUI.GROUPS) do
		if group.title == title then return group end
	end
	local group = { title = title, items = {} }
	FadeUI.GROUPS[#FadeUI.GROUPS + 1] = group
	return group
end

-- Elements from other addons (Addons.lua) and custom frames (Custom.lua). An
-- element added before settings load (ADDON_LOADED) gets its default mode.
function FadeUI.AddElement(el, title)
	local group = FadeUI.GetGroup(title)
	group.items[#group.items + 1] = el
	Register(el, group)
end

function FadeUI.RemoveElement(key)
	local el = BY_KEY[key]
	if not el then return end
	BY_KEY[key] = nil
	for _, list in ipairs({ ELEMENTS, el.group.items }) do
		for i = #list, 1, -1 do
			if list[i] == el then table.remove(list, i) end
		end
	end
end

-------------------------------------------------------------------------------
-- Settings
--
-- Settings live in named profiles, shared by every character on the account
-- (FadeUIAccountDB.profiles). Each character remembers which one it uses
-- (FadeUIDB.profile), and changes go straight into that profile. The options
-- window's size is for every character too (FadeUIAccountDB.scale, 1 for 100%;
-- nil while it's 1), and isn't part of a profile.
-------------------------------------------------------------------------------

local db -- the settings in use: this character's profile
local RecordHistory -- see Undo and redo
local DEFAULT_PROFILE = "Default" -- always there; characters fall back to it
FadeUI.DEFAULT_PROFILE = DEFAULT_PROFILE
FadeUI.editMode = false
FadeUI.pendingApply = false
local loggedIn = false

local function Defaults(target)
	target.enabled = true -- FadeUI on (the Alt-Z-like state)
	target.fadeIn = 5     -- fade-in time, tenths of a second (0 = instant)
	target.fadeOut = 5    -- fade-out time, tenths of a second (0 = instant)
	target.fadeDelay = 50 -- wait before fading out, tenths of a second
	target.chatIdle = 100 -- "When active" chat hides after this long without activity, tenths of a second
	target.bagsOpen = true -- bag buttons also show while your bags are open
	target.barsDrag = true -- action bars also show while you drag something onto them
	target.rangeHelper = true    -- show a spell's icon after it fails out of range (RangeHelper.lua)
	target.resourceHelper = true -- ...or short on mana/rage/energy
	target.cooldownHelper = true -- ...or on cooldown (and shows the cooldown on the icon)
	target.rangeTime = 80    -- the icon stays up this long after a range failure or target change, tenths of a second (0 = until cast)
	target.resourceTime = 5  -- the same, after a resource failure
	target.cooldownTime = 50 -- the same, after a cooldown failure
	target.cooldownBuffer = 20 -- a spell failing on cooldown this soon after you cast it is ignored, tenths of a second (0 = off)
	target.rangePoint, target.rangeRelPoint, target.rangeX, target.rangeY = "CENTER", "CENTER", 0, -120
	target.minimapShown = "map"    -- minimap style while shown: "normal" or "map" (Minimap.lua)
	target.minimapHidden = "map"   -- ...and while hidden: "none", "nodes" or "map"
	target.minimapShownSize = 85   -- the map's size while shown, % of the minimap
	target.minimapHiddenSize = 65  -- ...and while hidden
	target.minimapPing = true      -- clicking Nodes or Map pings, like the normal minimap (off: clicks go through)
	target.custom = {}             -- names of the custom frames (Custom.lua); their modes are in `modes`
	target.hoverKeep = { bar1 = true }  -- element key -> true: stays shown while the mouse is over it (see HoverCheck)
	target.hoverShow = { meter = true } -- element key -> true: shows whenever the mouse is over it
	target.advanced = false        -- Advanced settings shown, and in use (see FadeTime)
	target.times = {}              -- elements' own fade times, by key: { fadeIn, fadeOut, fadeDelay } (any of them), tenths of a second
	-- Situations' own settings: situation key -> element key -> { mode, hoverKeep,
	-- hoverShow, fadeIn, fadeOut, fadeDelay } (any of them; hover true or false).
	-- What one leaves out is the same as Normal (modes, hoverKeep, hoverShow, times).
	target.situations = {}
	target.modes = {}
	for _, el in ipairs(ELEMENTS) do
		if not el.custom then target.modes[el.key] = el.default end
	end
end

local function FillMissing(t)
	local d = {}
	Defaults(d)
	for k, v in pairs(d) do
		if t[k] == nil then t[k] = v end
	end
	for key, mode in pairs(d.modes) do
		if not BY_KEY[key].modes.byKey[t.modes[key] or ""] then t.modes[key] = mode end
	end
	-- Situations' own settings only for situations and elements there are (custom
	-- frames go by the settings' own list), with modes the element has.
	if type(t.situations) ~= "table" then t.situations = {} end
	local custom = {}
	for _, name in ipairs(t.custom) do custom["custom:" .. name] = true end
	for sit, list in pairs(t.situations) do
		if SITUATION[sit] and type(list) == "table" then
			for key, own in pairs(list) do
				local el = BY_KEY[key]
				local modes = custom[key] and MODE or el and not el.custom and el.modes.byKey
				if modes and type(own) == "table" then
					if own.mode ~= nil and not modes[own.mode] then own.mode = nil end
					if next(own) == nil then list[key] = nil end
				else
					list[key] = nil
				end
			end
		end
		if not SITUATION[sit] or type(list) ~= "table" or next(list) == nil then t.situations[sit] = nil end
	end
end

-- Copies the settings (and nothing else) from one table to another.
local function CopySettings(from, to)
	local d = {}
	Defaults(d)
	for k in pairs(d) do to[k] = from[k] end
	to.modes = {}
	for key, mode in pairs(from.modes or {}) do to.modes[key] = mode end
	to.custom = {}
	for i, name in ipairs(from.custom or {}) do to.custom[i] = name end
	-- Settings from before hover had none, so they're left out and get the defaults.
	for _, field in ipairs({ "hoverKeep", "hoverShow" }) do
		to[field] = nil
		if type(from[field]) == "table" then
			to[field] = {}
			for key, on in pairs(from[field]) do to[field][key] = on end
		end
	end
	to.times = {}
	for key, own in pairs(from.times or {}) do
		to.times[key] = {}
		for field, t in pairs(own) do to.times[key][field] = t end
	end
	to.situations = {}
	for sit, list in pairs(from.situations or {}) do
		to.situations[sit] = {}
		for key, own in pairs(list) do
			to.situations[sit][key] = {}
			for field, v in pairs(own) do to.situations[sit][key][field] = v end
		end
	end
end

-- Removes the settings from a table, leaving anything else in it.
local function ClearSettings(t)
	local d = {}
	Defaults(d)
	for k in pairs(d) do t[k] = nil end
end

-- Uses this character's profile (FadeUIDB.profile, which must exist).
local function UseProfile()
	db = FadeUIAccountDB.profiles[FadeUIDB.profile]
	FillMissing(db)
	FadeUI.RebuildCustom()
	RecordHistory() -- how it starts, for undo
end

function FadeUI.GetDB() return db end

FadeUI.MAX_TIME = 999 -- tenths of a second

-------------------------------------------------------------------------------
-- Profiles
-------------------------------------------------------------------------------

function FadeUI.GetProfile() return FadeUIDB and FadeUIDB.profile end

-- Every profile's name: Default first, then the rest in alphabetical order.
function FadeUI.GetProfiles()
	local list = {}
	for name in pairs(FadeUIAccountDB.profiles) do
		if name ~= DEFAULT_PROFILE then list[#list + 1] = name end
	end
	table.sort(list, function(a, b) return a:lower() < b:lower() end)
	table.insert(list, 1, DEFAULT_PROFILE)
	return list
end

-- The profile with this name, ignoring case, as its name is stored.
function FadeUI.FindProfile(name)
	if type(name) ~= "string" then return nil end
	name = strtrim(name)
	local profiles = FadeUIAccountDB.profiles
	if profiles[name] then return name end
	for n in pairs(profiles) do
		if n:lower() == name:lower() then return n end
	end
end

-- A new profile's name, trimmed; or nil, and why it can't be used.
local function NewProfileName(name)
	name = strtrim(name or "")
	if name == "" then return nil, "Type a name for the profile." end
	local taken = FadeUI.FindProfile(name)
	if taken then return nil, "There's already a profile named " .. taken .. "." end
	return name
end

-- Switches this character to another profile. Returns whether there was one
-- by that name.
function FadeUI.SetProfile(name)
	name = FadeUI.FindProfile(name)
	if not (db and name) then return false end
	FadeUIDB.profile = name
	UseProfile()
	FadeUI.Changed()
	return true
end

-- Saves a copy of the current profile under a new name, and switches to it.
-- Returns why not, if the name can't be used.
function FadeUI.NewProfile(name)
	if not db then return "" end
	local newName, err = NewProfileName(name)
	if not newName then return err end
	local t = {}
	CopySettings(db, t)
	FadeUIAccountDB.profiles[newName] = t
	FadeUI.SetProfile(newName)
end

-- Deletes the current profile (not Default) and switches to Default. Other
-- characters using it switch to Default when they next log in.
function FadeUI.DeleteProfile()
	local name = FadeUI.GetProfile()
	if not db or name == DEFAULT_PROFILE then return end
	FadeUIAccountDB.profiles[name] = nil
	FadeUI.SetProfile(DEFAULT_PROFILE)
end

-- Sharing: a profile as one line of text, "FadeUI:1:" and then key=value pairs
-- separated by commas. Settings go by name rather than position, so a string
-- still works after settings or elements are added; anything it doesn't have
-- gets its default. `enabled` is left out: importing never turns FadeUI on or off.
--   <setting>=<value>   booleans are 1 or 0
--   m.<element>=<mode>
--   c.<frame>=<mode>    custom frames, in order; names are %-escaped
--   h.<element>=keep, show or keep+show   On hover: Stay, Show (keys %-escaped,
--                       as a custom frame's is "custom:<frame>"); none means neither
--   t.<element>=<in>/<out>/<delay>   Advanced: the element's own fade times
--                       (keys escaped as for h.); an empty one, or none, means it has none
--   s.<situation>.<element>=<mode>/<stay>/<show>/<in>/<out>/<delay>   a situation's
--                       own settings for the element (key escaped as for h.; stay and
--                       show 1 or 0); an empty one, or none, is the same as Normal
local SHARE_VERSION = 1
local TIME_FIELDS = { "fadeIn", "fadeOut", "fadeDelay" } -- in t.'s order
local HOVER_FIELDS = { "hoverKeep", "hoverShow" } -- in s.'s order, after the mode and before the times

-- A fade time from a profile string, in tenths of a second: kept to 0..MAX_TIME
-- like SetTime, or nil if it isn't a number.
local function ShareTime(s)
	local n = tonumber(s)
	if n and n == n and math.abs(n) ~= math.huge then
		return math.min(FadeUI.MAX_TIME, math.max(0, math.floor(n + 0.5)))
	end
end

local ANCHORS = { TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true,
	RIGHT = true, BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true }
-- The values each text setting can have. One missing here is never imported.
local CHOICES = {
	minimapShown = { normal = true, map = true },
	minimapHidden = { none = true, nodes = true, map = true },
	rangePoint = ANCHORS, rangeRelPoint = ANCHORS,
}
-- Number settings that aren't times. Times are kept to 0..MAX_TIME, like SetTime;
-- map sizes are snapped by Minimap.lua.
local NOT_TIMES = { rangeX = true, rangeY = true, minimapShownSize = true, minimapHiddenSize = true }

local function Escape(s)
	return (s:gsub("[^%w_]", function(c) return ("%%%02X"):format(c:byte()) end))
end

local function Unescape(s)
	return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

function FadeUI.ExportProfile()
	if not db then return "" end
	local d = {}
	Defaults(d)
	local keys = {}
	for k, v in pairs(d) do
		if k ~= "enabled" and type(v) ~= "table" then keys[#keys + 1] = k end
	end
	table.sort(keys)
	local parts = {}
	for _, k in ipairs(keys) do
		local v = db[k]
		if type(v) == "boolean" then v = v and 1 or 0 end
		parts[#parts + 1] = k .. "=" .. tostring(v)
	end
	for _, el in ipairs(ELEMENTS) do
		if not el.custom then parts[#parts + 1] = "m." .. el.key .. "=" .. (db.modes[el.key] or el.default) end
	end
	for _, name in ipairs(db.custom) do
		parts[#parts + 1] = "c." .. Escape(name) .. "=" .. (db.modes["custom:" .. name] or "always")
	end
	-- In element order (custom frames last), so the same settings always give the same string.
	for _, el in ipairs(ELEMENTS) do
		local keep, show = db.hoverKeep[el.key], db.hoverShow[el.key]
		if keep or show then
			parts[#parts + 1] = "h." .. Escape(el.key) .. "=" .. (keep and show and "keep+show" or keep and "keep" or "show")
		end
	end
	for _, el in ipairs(ELEMENTS) do
		local own = db.times[el.key]
		if own then
			local v = {}
			for i, field in ipairs(TIME_FIELDS) do v[i] = own[field] or "" end
			parts[#parts + 1] = "t." .. Escape(el.key) .. "=" .. table.concat(v, "/")
		end
	end
	for _, s in ipairs(FadeUI.SITUATIONS) do
		local list = db.situations[s.key] or {}
		for _, el in ipairs(ELEMENTS) do
			local own = list[el.key]
			if own then
				local v = { own.mode or "" }
				for _, field in ipairs(HOVER_FIELDS) do
					v[#v + 1] = own[field] == nil and "" or own[field] and 1 or 0
				end
				for _, field in ipairs(TIME_FIELDS) do v[#v + 1] = own[field] or "" end
				parts[#parts + 1] = "s." .. s.key .. "." .. Escape(el.key) .. "=" .. table.concat(v, "/")
			end
		end
	end
	return "FadeUI:" .. SHARE_VERSION .. ":" .. table.concat(parts, ",")
end

-- The settings in a profile string (with the current on/off switch); or nil,
-- and why it can't be used.
local function DecodeProfile(text)
	local version, body = (text or ""):gsub("%s", ""):match("^FadeUI:(%d+):(.*)$")
	if not version then return nil, "That isn't a FadeUI profile string." end
	if tonumber(version) > SHARE_VERSION then
		return nil, "That profile is from a newer version of FadeUI. Update FadeUI to import it."
	end

	local d = {}
	Defaults(d)
	local t = { enabled = db.enabled, modes = {}, custom = {}, hoverKeep = {}, hoverShow = {}, times = {}, situations = {} }
	local used, customSeen, hover, times, situations = 0, {}, {}, {}, {}
	for key, value in body:gmatch("([^,=]+)=([^,]*)") do
		local kind, rest = key:match("^(%a)%.(.+)$")
		local default = d[key]
		local ok = false
		if kind == "m" then
			local el = BY_KEY[rest]
			if el and not el.custom and el.modes.byKey[value] then
				t.modes[rest], ok = value, true
			end
		elseif kind == "c" then
			local frame = Unescape(rest)
			if MODE[value] and not customSeen[frame] and FadeUI.CanBeCustom(frame) then
				customSeen[frame] = true
				t.custom[#t.custom + 1] = frame
				t.modes["custom:" .. frame], ok = value, true
			end
		elseif kind == "h" then
			if value == "keep" or value == "show" or value == "keep+show" then
				hover[#hover + 1] = { key = Unescape(rest), value = value }
				ok = true
			end
		elseif kind == "t" then
			local fields, i = {}, 0
			for piece in (value .. "/"):gmatch("([^/]*)/") do
				i = i + 1
				if TIME_FIELDS[i] then fields[TIME_FIELDS[i]] = ShareTime(piece) end
			end
			if next(fields) then
				times[#times + 1] = { key = Unescape(rest), own = fields }
				ok = true
			end
		elseif kind == "s" then
			local sit, elKey = rest:match("^(%w+)%.(.+)$")
			local fields, i = {}, 0
			for piece in (value .. "/"):gmatch("([^/]*)/") do
				i = i + 1
				if i == 1 then
					if piece ~= "" then fields.mode = piece end -- checked against the element's modes by FillMissing
				elseif HOVER_FIELDS[i - 1] then
					if piece == "1" or piece == "0" then fields[HOVER_FIELDS[i - 1]] = piece == "1" end
				elseif TIME_FIELDS[i - 3] then
					fields[TIME_FIELDS[i - 3]] = ShareTime(piece)
				end
			end
			if SITUATION[sit or ""] and next(fields) then
				situations[#situations + 1] = { sit = sit, key = Unescape(elKey), own = fields }
				ok = true
			end
		elseif type(default) == "boolean" and key ~= "enabled" then
			if value == "1" or value == "0" then t[key], ok = value == "1", true end
		elseif type(default) == "number" then
			local n = tonumber(value)
			if n and n == n and math.abs(n) ~= math.huge then
				t[key] = NOT_TIMES[key] and n or math.min(FadeUI.MAX_TIME, math.max(0, math.floor(n + 0.5)))
				ok = true
			end
		elseif type(default) == "string" then
			if CHOICES[key] and CHOICES[key][value] then t[key], ok = value, true end
		end
		if ok then used = used + 1 end
	end
	-- Hover, times and situations' settings go on elements this version has, and
	-- on the string's own custom frames.
	local function Known(key)
		local el, frame = BY_KEY[key], key:match("^custom:(.+)$")
		return (el and not el.custom) or (frame and customSeen[frame])
	end
	for _, h in ipairs(hover) do
		if Known(h.key) then
			t.hoverKeep[h.key] = h.value ~= "show" or nil
			t.hoverShow[h.key] = h.value ~= "keep" or nil
		end
	end
	for _, x in ipairs(times) do
		if Known(x.key) then t.times[x.key] = x.own end
	end
	for _, x in ipairs(situations) do
		if Known(x.key) then
			t.situations[x.sit] = t.situations[x.sit] or {}
			t.situations[x.sit][x.key] = x.own
		end
	end
	if used == 0 then return nil, "That profile string is empty or damaged." end
	FillMissing(t)
	return t
end

-- Makes a new profile from an exported string, and switches to it. Returns why
-- not, if the name or the string can't be used. Values that don't fit (a mode
-- an element doesn't have, a setting this version doesn't know) are skipped.
function FadeUI.ImportProfile(name, text)
	if not db then return "" end
	local newName, err = NewProfileName(name)
	if not newName then return err end
	local t
	t, err = DecodeProfile(text)
	if not t then return err end
	FadeUIAccountDB.profiles[newName] = t
	FadeUI.SetProfile(newName)
end

-------------------------------------------------------------------------------
-- Undo and redo
--
-- For this session, each profile remembers how it was before each change (as
-- a profile string, see ExportProfile), so changes can be undone and redone.
-- The on/off switch isn't part of it, just as it isn't part of a shared profile.
-------------------------------------------------------------------------------

local MAX_UNDO = 50
local history = setmetatable({}, { __mode = "k" }) -- profile -> { undo = {}, redo = {}, now = string }

-- Called as a profile comes into use, and by Changed. If the profile has
-- changed since last time, how it was goes on its undo list, and what was
-- undone can't be redone any more.
function RecordHistory()
	if not db then return end
	local now = FadeUI.ExportProfile()
	local h = history[db]
	if not h then
		history[db] = { undo = {}, redo = {}, now = now }
	elseif now ~= h.now then
		table.insert(h.undo, h.now)
		if #h.undo > MAX_UNDO then table.remove(h.undo, 1) end
		h.redo = {}
		h.now = now
	end
end

-- Takes the last state off one list (`from`), puts how the profile is now on
-- the other, and makes the profile that state.
local function StepHistory(from, to)
	local h = db and history[db]
	local s = h and table.remove(h[from])
	local t = s and DecodeProfile(s)
	if not t then return false end
	table.insert(h[to], h.now)
	CopySettings(t, db)
	FadeUI.RebuildCustom()
	h.now = FadeUI.ExportProfile()
	FadeUI.Changed()
	return true
end

function FadeUI.Undo() return StepHistory("undo", "redo") end
function FadeUI.Redo() return StepHistory("redo", "undo") end

-- How many steps can be undone, and redone.
function FadeUI.HistorySize()
	local h = db and history[db]
	if not h then return 0, 0 end
	return #h.undo, #h.redo
end

-- An element's own settings in a situation (by default, the one in use), if
-- it has any there (see Situations).
local function Own(key, sit)
	local list = db and db.situations[sit or FadeUI.GetSituation()]
	return list and list[key]
end

-- An element's mode in a situation (by default, the one in use): its own
-- there, or else its Normal one.
function FadeUI.ModeOf(key, sit)
	local own = Own(key, sit)
	return own and own.mode or db and db.modes[key]
end

-- Whether an element has Stay ("hoverKeep") or Show ("hoverShow") on in a
-- situation (by default, the one in use).
function FadeUI.HoverOf(field, key, sit)
	local own = Own(key, sit)
	if own and own[field] ~= nil then return own[field] end
	return db and db[field][key] and true or false
end

-- An element's fade time in a situation (by default, the one in use), in
-- tenths of a second. `field` is "fadeIn", "fadeOut" or "fadeDelay". With
-- Advanced on, an element can have its own, in the situation or in Normal;
-- otherwise (or for no element) it's the one for everything.
-- Not named GetTime, which would hide the game's clock from the rest of this file.
local function FadeTime(key, field, sit)
	if not db then return 0 end
	if db.advanced and key then
		local own = Own(key, sit)
		if own and own[field] then return own[field] end
		own = db.times[key]
		if own and own[field] then return own[field] end
	end
	return db[field] or 0
end
FadeUI.GetTime = FadeTime

-------------------------------------------------------------------------------
-- Holders
-------------------------------------------------------------------------------

local holders = {}   -- frame -> holder
local attached = {}  -- frame -> true while it lives inside its holder
local guard = false  -- set while we call SetParent ourselves

local fading = {}  -- holder -> alpha it is fading to (1 = in, 0 = out)

function FadeUI.GetHolder(frame) return holders[frame] end

local function FinishHide(h)
	if InCombatLockdown() and h:IsProtected() then
		h:SetAlpha(1) -- can't hide it now; don't leave it invisible but clickable
	else
		h:Hide()
	end
end

local animator = CreateFrame("Frame")
animator:Hide()
animator:SetScript("OnUpdate", function(self, elapsed)
	local busy = false
	for h, target in pairs(fading) do
		local duration = FadeTime(h.fadeuiKey, target == 1 and "fadeIn" or "fadeOut")
		local step = duration > 0 and elapsed / (duration / 10) or 1
		local a = h:GetAlpha() + (target == 1 and step or -step)
		if not h:IsShown() or a >= 1 then
			h:SetAlpha(1)
			fading[h] = nil
		elseif a <= 0 then
			fading[h] = nil
			FinishHide(h)
		else
			h:SetAlpha(a)
			busy = true
		end
	end
	if not busy then self:Hide() end
end)

local function CancelFadeOut(h)
	if h.fadeuiTimer then
		h.fadeuiTimer:Cancel()
		h.fadeuiTimer = nil
	end
	if fading[h] == 0 then
		fading[h] = nil
		h:SetAlpha(1)
	end
end

local function StartFadeOut(h)
	h.fadeuiTimer = nil
	if not h:IsShown() then return end
	-- A direct element isn't inside its holder, so fading the holder does nothing.
	if FadeTime(h.fadeuiKey, "fadeOut") > 0 and not h.fadeuiDirect then
		fading[h] = 0
		animator:Show()
	else
		FinishHide(h)
	end
end

-- Chat is shown while you type, and hidden once it has been idle (see ChatIdleCheck).
local chatIdle = false
local chatTyping -- the chat edit box being typed in, if any

local function ChatState(state)
	if chatTyping then return "show" end
	if chatIdle then return "hide" end
	return state
end

-- Bag buttons are shown while your bags are open, if db.bagsOpen (see BagsChanged).
local bagsOpen = false

-- Action bars are shown while something that can go on them is on the cursor,
-- if db.barsDrag, and while Quick Keybind Mode is open (see BarsPeek).
local dragging = false
local keybinding = false

-- An element with Stay (db.hoverKeep) stays shown while the mouse is over it,
-- and one with Show (db.hoverShow) shows whenever it is (see HoverCheck). A
-- situation can have its own (see HoverOf).
local hovered = {} -- element key -> true while the mouse is over it

-- Whether hover holds an element shown. `isShown` is whether it's shown now.
function FadeUI.HoverHolds(key, isShown)
	return hovered[key] and db and (FadeUI.HoverOf("hoverShow", key) or FadeUI.HoverOf("hoverKeep", key) and isShown) and true or false
end

-- The holder's state driver changed to "show" or "hide". Secure holders run
-- STATE_SNIPPET first, which has already shown them (or hidden them in combat).
-- `now` skips the fade-out delay.
local function Holder_State(h, state, now)
	if h.fadeuiChat then state = ChatState(state) end
	if h.fadeuiBags and bagsOpen and db.bagsOpen then state = "show" end
	if h.fadeuiDrag and dragging and db.barsDrag then state = "show" end
	if h.fadeuiBar and keybinding then state = "show" end
	if h.fadeuiKey and FadeUI.HoverHolds(h.fadeuiKey, h:IsShown())
		and not (InCombatLockdown() and h:IsProtected()) then state = "show" end
	if h.fadeuiTimer then
		h.fadeuiTimer:Cancel()
		h.fadeuiTimer = nil
	end
	if state == "show" then
		if not h:IsShown() then
			h:Show()
		elseif fading[h] == 0 then
			fading[h] = 1 -- fade back in from wherever the fade-out got to
			animator:Show()
		end
	elseif InCombatLockdown() or FadeUI.simCombat or not loggedIn then
		fading[h] = nil
		FinishHide(h)
	elseif h:IsShown() and fading[h] ~= 0 then
		local delay = now and 0 or FadeTime(h.fadeuiKey, "fadeDelay") / 10
		if delay > 0 then
			h.fadeuiTimer = C_Timer.NewTimer(delay, function() StartFadeOut(h) end)
		else
			StartFadeOut(h)
		end
	end
end

local function Holder_OnAttributeChanged(self, name, value)
	if name == "state-fadeui" then Holder_State(self, value) end
end

-- Runs in Blizzard's secure environment, so protected holders can be shown and
-- hidden in combat. Out of combat the hide is left to Holder_State.
local STATE_SNIPPET = [[
	if newstate == "show" then
		self:Show()
	elseif PlayerInCombat() then
		self:Hide()
		return
	end
	self:CallMethod("FadeUI_State", newstate)
]]

local wanted = {}  -- frame -> whether Blizzard wants it shown (direct elements only)

-- Show or hide a direct element (see AttachDirect). It is only brought back if
-- Blizzard wants it shown: a cast bar with no cast, or an empty quest tracker,
-- stays hidden.
local function SetFrameShown(frame, shown)
	if shown and not wanted[frame] then return end
	if frame:IsShown() == shown or (InCombatLockdown() and frame:IsProtected()) then return end
	guard = true
	frame:SetShown(shown)
	guard = false
end

local function Holder_OnShow(self)
	if FadeUI.RefreshMinimap then FadeUI.RefreshMinimap() end
	if self.fadeuiDirect then
		SetFrameShown(self.fadeuiFrame, true)
		return
	end
	if FadeTime(self.fadeuiKey, "fadeIn") > 0 and loggedIn and attached[self.fadeuiFrame] then
		self:SetAlpha(0)
		fading[self] = 1
		animator:Show()
	end
end

local function Holder_OnHide(self)
	if FadeUI.RefreshMinimap then FadeUI.RefreshMinimap() end
	CancelFadeOut(self)
	fading[self] = nil
	self:SetAlpha(1)
	if self.fadeuiDirect and attached[self.fadeuiFrame] then
		SetFrameShown(self.fadeuiFrame, false)
	end
end

local function SetDriver(h, driver)
	if h.fadeuiDriver == driver then return end
	UnregisterStateDriver(h, "fadeui")
	CancelFadeOut(h)
	h.fadeuiDriver = driver
	if driver == "show" then
		h:Show()
	elseif driver == "hide" then
		h:Hide()
	elseif driver then
		RegisterStateDriver(h, "fadeui", driver)
	else
		h:Show()
	end
end

-- Some Blizzard frames are "managed": whenever they show, and whenever the screen
-- is rearranged, their container clears their position, moves them into itself
-- and lays out its direct children. Taking the frame into its holder before that
-- layout runs leaves it with no position at all, so it never draws. Instead the
-- holder waits until the container has finished, and the frame keeps the spot
-- the layout gave it. (Later layouts don't leave room for it, so a neighbouring
-- managed frame can occasionally overlap it.)
local hookedContainers = {}

local function IsManagedContainer(frame, parent)
	local c = frame.layoutParent
	return c ~= nil and parent ~= nil and (parent == c or parent == c.BottomManagedLayoutContainer)
end

local function HookManagedContainer(frame)
	local c = frame.layoutParent
	if type(c) ~= "table" or type(c.UpdateFrame) ~= "function" or hookedContainers[c] then return end
	hookedContainers[c] = true
	hooksecurefunc(c, "UpdateFrame", function(_, f)
		if holders[f] and not attached[f] and not holders[f].fadeuiDirect then FadeUI.Apply() end
	end)
end

local function Attach(frame, secure)
	local h = holders[frame]
	local parent = frame:GetParent() or UIParent
	if h and parent == h then
		attached[frame] = true
		return h
	end

	local strata, level = frame:GetFrameStrata(), frame:GetFrameLevel()

	if not h then
		-- Holders of protected frames (action bars...) need a secure handler to
		-- be shown and hidden in combat. Others stay plain, so chat can still
		-- peek in combat.
		secure = secure or frame:IsProtected()
		h = CreateFrame("Frame", nil, parent, secure and "SecureHandlerStateTemplate" or nil)
		if secure then
			h:SetAttribute("_onstate-fadeui", STATE_SNIPPET)
		else
			h:SetScript("OnAttributeChanged", Holder_OnAttributeChanged)
		end
		h.FadeUI_State = Holder_State
		h.fadeuiFrame = frame
		h:SetScript("OnShow", Holder_OnShow)
		h:SetScript("OnHide", Holder_OnHide)
		holders[frame] = h
		-- If Blizzard moves the element to a new parent later, move the holder
		-- with it. A managed frame (see HookManagedContainer) is moved into its
		-- container and then laid out, so it's taken back once that's done.
		hooksecurefunc(frame, "SetParent", function(self, newParent)
			if guard or not attached[self] or newParent == holders[self] then return end
			attached[self] = nil
			if not IsManagedContainer(self, newParent) then FadeUI.Apply() end
		end)
		HookManagedContainer(frame)
	end

	h:ClearAllPoints()
	h:SetParent(parent)
	h:SetAllPoints(parent)
	h:SetFrameStrata(strata)
	h:SetFrameLevel(math.max(0, level - 1))

	guard = true
	frame:SetParent(h)
	guard = false
	frame:SetFrameStrata(strata)
	frame:SetFrameLevel(level)

	attached[frame] = true
	return h
end

-- Managed frames that aren't protected (the cast bar, quest tracker, cooldown
-- manager) stay out of holders completely, so Blizzard's layout keeps working
-- as normal. The holder just carries the state driver, and the frame itself is
-- hidden while the holder is hidden.
local function AttachDirect(frame)
	local h = holders[frame]
	if not h then
		h = CreateFrame("Frame", nil, UIParent)
		h.fadeuiFrame = frame
		h.fadeuiDirect = true
		h.FadeUI_State = Holder_State
		h:SetScript("OnAttributeChanged", Holder_OnAttributeChanged)
		h:SetScript("OnShow", Holder_OnShow)
		h:SetScript("OnHide", Holder_OnHide)
		holders[frame] = h
		wanted[frame] = frame:IsShown()
		local function Want(self, shown)
			if not guard then wanted[self] = shown and true or false end
		end
		hooksecurefunc(frame, "Show", function(self) Want(self, true) end)
		hooksecurefunc(frame, "Hide", function(self) Want(self, false) end)
		hooksecurefunc(frame, "SetShown", Want)
		frame:HookScript("OnShow", function(self)
			if attached[self] and not holders[self]:IsShown() then SetFrameShown(self, false) end
		end)
	end
	attached[frame] = true
	if not h:IsShown() then SetFrameShown(frame, false) end
	return h
end

-- A frame that nothing else shows, hides or fades can be its own holder: it
-- stays on its parent, for code that goes by its parent, and FadeUI shows,
-- hides and fades the frame itself.
local function AttachInPlace(frame)
	if not holders[frame] then
		frame.fadeuiFrame = frame
		frame.FadeUI_State = Holder_State
		frame:HookScript("OnAttributeChanged", Holder_OnAttributeChanged)
		frame:HookScript("OnShow", Holder_OnShow)
		frame:HookScript("OnHide", Holder_OnHide)
		holders[frame] = frame
	end
	attached[frame] = true
	return frame
end

-- Whether a frame would be on screen if FadeUI weren't hiding it: it and
-- everything it's in are shown, up to its holder.
local function ShownApartFromFadeUI(frame)
	while frame and not (frame.fadeuiFrame and holders[frame.fadeuiFrame] == frame) do
		if not frame:IsShown() then return false end
		frame = frame:GetParent()
	end
	return true
end

local function Detach(frame)
	local h = holders[frame]
	attached[frame] = nil
	if not h then return end
	SetDriver(h, nil)
	if frame:GetParent() == h then
		local strata, level = frame:GetFrameStrata(), frame:GetFrameLevel()
		guard = true
		frame:SetParent(h:GetParent() or UIParent)
		guard = false
		frame:SetFrameStrata(strata)
		frame:SetFrameLevel(level)
	end
end

local function GetFrame(name)
	local f = _G[name]
	if type(f) == "table" and f.GetParent and f.SetParent and not (f.IsForbidden and f:IsForbidden()) then
		return f
	end
end

-- Re-checks an element that can show outside its mode: chat comes back while
-- you type, so you can see what you're writing, and hides once it has been idle
-- (see ChatState); bag buttons show while your bags are open; action bars show
-- while you drag something onto them. It hides right away, unless `wait`: then
-- the fade-out delay applies first, as it does when the mode hides it.
function FadeUI.UpdatePeek(key, wait)
	local el = BY_KEY[key]
	if not el or not db or not loggedIn then return end
	for _, name in ipairs(el.frames) do
		local f = GetFrame(name)
		local h = f and holders[f]
		if h and attached[f] and h.fadeuiDriver and not (InCombatLockdown() and h:IsProtected()) then
			local state = h.fadeuiDriver
			if state ~= "show" and state ~= "hide" then state = SecureCmdOptionParse(state) end
			Holder_State(h, state, not wait)
		end
	end
end

-- Chat is idle once the shown chat window has had no new message, and you
-- haven't typed, for db.chatIdle.
local chatLastActive, chatTimer = 0, nil

local function ChatIdleCheck()
	if chatTimer then
		chatTimer:Cancel()
		chatTimer = nil
	end
	local timeout = db and FadeUI.ModeOf("chat") == "active" and (db.chatIdle or 0) / 10 or 0
	local left = chatLastActive + timeout - GetTime()
	if timeout > 0 and left > 0 then chatTimer = C_Timer.NewTimer(left, ChatIdleCheck) end
	local idle = timeout > 0 and left <= 0
	if idle ~= chatIdle then
		chatIdle = idle
		FadeUI.UpdatePeek("chat")
		if idle then FadeUI.FireAddons("OnChatIdle") end
	end
end

function FadeUI.ChatActivity()
	chatLastActive = GetTime()
	-- A pending timer re-checks the time itself when it fires.
	if chatIdle or not chatTimer then ChatIdleCheck() end
end

-- Blizzard moves chat onto a full-screen frame (the House Editor) and back, but
-- only the frames still directly on the one it's moving them from, so it skips
-- frames inside holders. Their holders are moved instead.
local FULL_SCREEN_CHAT = { GeneralDockManager = true, QuickJoinToastButton = true }
for i = 1, 10 do
	FULL_SCREEN_CHAT["ChatFrame" .. i] = true
	FULL_SCREEN_CHAT["ChatFrame" .. i .. "Tab"] = true
	FULL_SCREEN_CHAT["ChatFrame" .. i .. "EditBox"] = true
end
local fullScreen, lastFullScreen = UIParent, nil

local function FollowFullScreen()
	local current = FCF_GetCurrentFullScreenFrame()
	if current ~= fullScreen then fullScreen, lastFullScreen = current, fullScreen end
	if not lastFullScreen then return end
	for name in pairs(FULL_SCREEN_CHAT) do
		local f = GetFrame(name)
		local h = f and holders[f]
		if h and f:GetParent() == h and h:GetParent() == lastFullScreen and not (InCombatLockdown() and h:IsProtected()) then
			FrameUtil.SetParentMaintainRenderLayering(h, fullScreen)
		end
	end
end

-- Your bags are open while any bag window is shown.
local BAG_FRAMES = { "ContainerFrameCombinedBags" }
for i = 1, NUM_CONTAINER_FRAMES or 13 do
	BAG_FRAMES[#BAG_FRAMES + 1] = "ContainerFrame" .. i
end

local function BagsChanged()
	local open = false
	for _, name in ipairs(BAG_FRAMES) do
		local f = GetFrame(name)
		if f and f:IsShown() then
			open = true
			break
		end
	end
	if open ~= bagsOpen then
		bagsOpen = open
		FadeUI.UpdatePeek("bags")
	end
end

-- Re-checks the action bars.
local function BarsPeek()
	for _, el in ipairs(ELEMENTS) do
		if el.bar then FadeUI.UpdatePeek(el.key) end
	end
end

-- Hover is checked by position, a few times a second, so nothing takes the
-- mouse: a hidden element's spot doesn't block clicks or mouse-over. It goes by
-- the element's own frames, not their holders, which mostly cover the screen.
local hoverTicker

local function MouseOverFrame(f)
	local l, b, w, ht = f:GetRect()
	if not l then return false end
	local x, y = GetCursorPosition()
	local s = f:GetEffectiveScale()
	x, y = x / s, y / s
	return x >= l and x <= l + w and y >= b and y <= b + ht
end

-- Whether the mouse is over one of an element's frames that would be on screen
-- if FadeUI weren't hiding it (so not an empty pet frame or a closed chat window).
-- An element with `hover` goes by those frames instead.
local function MouseOverElement(el)
	if el.hover then
		for _, name in ipairs(el.hover) do
			local f = GetFrame(name)
			if f and ShownApartFromFadeUI(f) and MouseOverFrame(f) then return true end
		end
		return false
	end
	for _, name in ipairs(el.frames) do
		local f = GetFrame(name)
		local h = f and holders[f]
		if h and attached[f] then
			local onScreen
			if h.fadeuiDirect then onScreen = wanted[f] else onScreen = ShownApartFromFadeUI(f) end
			if onScreen and MouseOverFrame(f) then return true end
		end
	end
	return false
end

-- Moving onto an element re-checks it; moving off waits the fade-out delay.
local function HoverCheck()
	for _, el in ipairs(ELEMENTS) do
		local key = el.key
		local over = (FadeUI.HoverOf("hoverKeep", key) or FadeUI.HoverOf("hoverShow", key)) and MouseOverElement(el) or nil
		if over ~= hovered[key] then
			hovered[key] = over
			FadeUI.UpdatePeek(key, true)
			if key == "minimap" and FadeUI.RecheckMinimapHover then FadeUI.RecheckMinimapHover() end
		end
	end
end

-- Hover is checked while FadeUI is on and any element has Stay or Show on.
local function UpdateHoverTicker(active)
	local want = false
	if active then
		for _, el in ipairs(ELEMENTS) do
			if FadeUI.HoverOf("hoverKeep", el.key) or FadeUI.HoverOf("hoverShow", el.key) then
				want = true
				break
			end
		end
	end
	if want and not hoverTicker then
		hoverTicker = C_Timer.NewTicker(0.1, HoverCheck)
	elseif not want and hoverTicker then
		hoverTicker:Cancel()
		hoverTicker = nil
	end
	if not want then hovered = {} end
end

-------------------------------------------------------------------------------
-- Apply
-------------------------------------------------------------------------------

function FadeUI.IsActive()
	return db and db.enabled and not FadeUI.editMode
end

function FadeUI.Apply()
	if not db or not loggedIn then return end
	if InCombatLockdown() then
		FadeUI.pendingApply = true
		if FadeUI.RefreshOptions then FadeUI.RefreshOptions() end
		return
	end
	FadeUI.pendingApply = false
	FadeUI.FireAddons("BeforeApply")

	local active = FadeUI.IsActive()
	local seen = {} -- frame -> true once an element has it
	for _, el in ipairs(ELEMENTS) do
		el.found = 0
		local mode = el.modes.byKey[FadeUI.ModeOf(el.key) or ""] or el.modes.byKey.always
		local driver = FadeUI.Driver(mode)
		-- The map replaces the normal minimap while shown (Minimap.lua), so the cluster stays hidden.
		if el.key == "minimap" and db.minimapShown == "map" then driver = "hide" end
		for _, name in ipairs(el.frames) do
			local f = GetFrame(name)
			if f then
				el.found = el.found + 1
				-- A frame in two elements (a custom frame FadeUI now supports
				-- itself) goes by the first; custom frames come last.
				if not seen[f] then
					seen[f] = true
					if active then
						local style = FRAME_STYLE[name]
						local h = style == "direct" and AttachDirect(f) or style == "inPlace" and AttachInPlace(f)
							or Attach(f, style == "secure")
						h.fadeuiKey = el.key -- for its fade times
						h.fadeuiChat = el.key == "chat"
						h.fadeuiBags = el.key == "bags"
						h.fadeuiDrag = el.drag
						h.fadeuiBar = el.bar
						-- Hover brings back the Map style rather than the cluster (Minimap.lua).
						h.fadeuiKey = not (el.key == "minimap" and db.minimapShown == "map") and el.key or nil
						SetDriver(h, driver)
					else
						Detach(f)
					end
				end
			end
		end
	end

	-- A frame no element has any more (a custom frame that was removed, chat
	-- windows another addon took over) goes back to normal.
	local released = {}
	for f in pairs(attached) do
		if not seen[f] then released[#released + 1] = f end
	end
	for _, f in ipairs(released) do Detach(f) end

	UpdateHoverTicker(active)
	ChatIdleCheck()
	-- Re-check every element: re-registering a state driver doesn't fire it when
	-- its state is unchanged (e.g. "hide" before and after toggling FadeUI off and
	-- on), so a holder shown while detached would otherwise stay shown.
	for _, el in ipairs(ELEMENTS) do FadeUI.UpdatePeek(el.key) end
	if FadeUI.RefreshMinimap then FadeUI.RefreshMinimap() end
	if FadeUI.RefreshOptions then FadeUI.RefreshOptions() end
end

-------------------------------------------------------------------------------
-- Old settings macros
--
-- Version 1.0.0 kept a copy of its settings in a general macro per character
-- (named FadeUI + 8 hex digits, body "/fui load ..."), because the Forever beta
-- didn't load SavedVariables. The live game does, so those macros are removed.
-------------------------------------------------------------------------------

local pendingMacroCleanup = false
local cleaningMacros = false -- DeleteMacro can fire UPDATE_MACROS mid-loop

local function RemoveOldMacros()
	if cleaningMacros then return end
	if InCombatLockdown() then
		pendingMacroCleanup = true
		return
	end
	pendingMacroCleanup = false
	cleaningMacros = true
	local removed = false
	for i = GetNumMacros(), 1, -1 do -- general (account-wide) macros only
		local name, _, body = GetMacroInfo(i)
		if name and name:match("^FadeUI%x%x%x%x%x%x%x%x$") and body and body:find("/fui load", 1, true) then
			DeleteMacro(i)
			removed = true
		end
	end
	cleaningMacros = false
	if removed then
		Print("removed its old settings macro. The game saves addon settings properly now, so it isn't needed.")
	end
end

-------------------------------------------------------------------------------
-- Public actions
-------------------------------------------------------------------------------

-- Call after changing any setting.
function FadeUI.Changed()
	RecordHistory()
	FadeUI.Apply()
	if FadeUI.RefreshRangeHelper then FadeUI.RefreshRangeHelper() end
	if FadeUI.RefreshOptions then FadeUI.RefreshOptions() end
end

-- `field` is "rangeHelper", "resourceHelper" or "cooldownHelper".
function FadeUI.SetHelper(field, on)
	if not db then return end
	db[field] = on and true or false
	FadeUI.Changed()
end

-- The setters below take an optional `sit`: a situation to change the setting
-- in, rather than Normal. There, nil puts it back to the same as Normal.

-- Sets (or with nil, clears) one of an element's own settings in a situation.
local function SetOwn(sit, key, field, value)
	local list = db.situations[sit] or {}
	local own = list[key] or {}
	own[field] = value
	list[key] = next(own) and own or nil
	db.situations[sit] = next(list) and list or nil
end

function FadeUI.SetMode(key, mode, sit)
	if not (db and BY_KEY[key]) then return end
	if mode ~= nil and not BY_KEY[key].modes.byKey[mode] then return end
	if SITUATION[sit or ""] then
		SetOwn(sit, key, "mode", mode)
	elseif mode then
		db.modes[key] = mode
	else
		return
	end
	FadeUI.Changed()
end

-- `field` is "hoverKeep" (Stay) or "hoverShow" (Show).
function FadeUI.SetHover(field, key, on, sit)
	if not (db and BY_KEY[key] and (field == "hoverKeep" or field == "hoverShow")) then return end
	if SITUATION[sit or ""] then
		if on ~= nil then on = on and true or false end
		SetOwn(sit, key, field, on)
	else
		db[field][key] = on and true or nil
	end
	FadeUI.Changed()
end

-- `only` (optional) is a set of element keys to limit it to, e.g. search matches.
function FadeUI.SetAll(mode, only, sit)
	if not (db and MODE[mode]) then return end
	for _, el in ipairs(ELEMENTS) do
		-- chat only takes the modes it has
		if el.modes.byKey[mode] and (not only or only[el.key]) then
			if SITUATION[sit or ""] then SetOwn(sit, el.key, "mode", mode) else db.modes[el.key] = mode end
		end
	end
	FadeUI.Changed()
end

-- Puts an element (or with no `key`, every element) back to the same as
-- Normal in a situation.
function FadeUI.ClearSituation(sit, key)
	local list = db and db.situations[sit or ""]
	if not list then return end
	if key then list[key] = nil end
	if not key or next(list) == nil then db.situations[sit] = nil end
	FadeUI.Changed()
end

function FadeUI.SetEnabled(on)
	if not db then return end
	db.enabled = on and true or false
	if InCombatLockdown() then
		Print("will turn %s when combat ends.", db.enabled and "on" or "off")
	end
	FadeUI.Changed()
end

function FadeUI.SetBagsOpen(on)
	if not db then return end
	db.bagsOpen = on and true or false
	FadeUI.Changed()
end

function FadeUI.SetBarsDrag(on)
	if not db then return end
	db.barsDrag = on and true or false
	FadeUI.Changed()
end

-- Acts as if you're in combat, to try out the modes. A real fight ends it.
function FadeUI.SetSimCombat(on)
	on = on and true or false
	if on == FadeUI.simCombat then return end
	if on and InCombatLockdown() then return Print("you're already in combat.") end
	FadeUI.simCombat = on
	Print(on and "simulating combat. Type |cffffff00/fui combat|r again to stop."
		or "combat simulation ended.")
	FadeUI.Changed()
end

-- Acts as if you're in a situation (a key from SITUATIONS, or NORMAL), to try
-- out its settings. nil goes back to the one you're in.
function FadeUI.SetSimSituation(key)
	if key ~= nil and key ~= NORMAL and not SITUATION[key] then return end
	if key == FadeUI.simSituation then return end
	FadeUI.simSituation = key
	FadeUI.Changed()
end

function FadeUI.SetAdvanced(on)
	if not db then return end
	db.advanced = on and true or false
	FadeUI.Changed()
end

-- The options window's size, for every character: from 75% to 150%.
FadeUI.MIN_SCALE, FadeUI.MAX_SCALE = 0.75, 1.5

local function ClampScale(s)
	return math.min(FadeUI.MAX_SCALE, math.max(FadeUI.MIN_SCALE, s))
end

function FadeUI.GetScale()
	return ClampScale(tonumber(FadeUIAccountDB.scale) or 1)
end

function FadeUI.SetScale(s)
	s = math.floor(ClampScale(s) * 100 + 0.5) / 100
	FadeUIAccountDB.scale = s ~= 1 and s or nil
end

local function Tenths(seconds)
	return math.min(FadeUI.MAX_TIME, math.max(0, math.floor(seconds * 10 + 0.5)))
end

-- `field` is "fadeIn", "fadeOut", "fadeDelay", "chatIdle", "rangeTime", "resourceTime", "cooldownTime" or "cooldownBuffer"; `seconds` may be fractional.
function FadeUI.SetTime(field, seconds)
	if not db or type(seconds) ~= "number" then return end
	db[field] = Tenths(seconds)
	FadeUI.Changed()
end

-- An element's own fade time (see FadeTime). `seconds` nil goes back to the one
-- for everything (in a situation: to the element's Normal one).
function FadeUI.SetElementTime(key, field, seconds, sit)
	if not db then return end
	if SITUATION[sit or ""] then
		SetOwn(sit, key, field, type(seconds) == "number" and Tenths(seconds) or nil)
		return FadeUI.Changed()
	end
	local own = db.times[key]
	if type(seconds) == "number" then
		own = own or {}
		own[field] = Tenths(seconds)
		db.times[key] = own
	elseif own then
		own[field] = nil
		if next(own) == nil then db.times[key] = nil end
	end
	FadeUI.Changed()
end

function FadeUI.ResetDefaults()
	Defaults(db)
	FadeUI.RebuildCustom()
	FadeUI.Changed()
end

function FadeUI_Toggle()
	if db then FadeUI.SetEnabled(not db.enabled) end
end

function FadeUI_OnAddonCompartmentClick(_, button)
	if button == "RightButton" then
		FadeUI_Toggle()
	else
		FadeUI_OpenOptions()
	end
end

BINDING_HEADER_FADEUI = "FadeUI"
BINDING_NAME_FADEUI_TOGGLE = "Toggle FadeUI (like Alt-Z)"
BINDING_NAME_FADEUI_OPTIONS = "Open FadeUI options"

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("UPDATE_MACROS")
events:RegisterEvent("ACTIONBAR_SHOWGRID") -- something that can go on an action bar was picked up
events:RegisterEvent("ACTIONBAR_HIDEGRID") -- ...and was dropped
events:RegisterEvent("PET_BAR_SHOWGRID")   -- the same, for pet actions
events:RegisterEvent("PET_BAR_HIDEGRID")
-- Each situation's own events (see Situations). All of them are checked again
-- at each loading screen too.
local situationEvents = {}
for _, s in ipairs(FadeUI.SITUATIONS) do
	for _, e in ipairs(s.events or {}) do
		if not situationEvents[e] then
			if e:find("^UNIT_") then events:RegisterUnitEvent(e, "player") -- the player's only
			else events:RegisterEvent(e) end
		end
		situationEvents[e] = true
	end
end

local firstRun = false
local lostProfile -- the deleted profile this character was using, told at login

-- Settings from before profiles become profiles: the account-wide settings
-- (1.1 to 1.4, kept in FadeUIAccountDB itself) become Default, and a
-- character's own (in its FadeUIDB: "this character only" in 1.1 to 1.4, or
-- from 1.0) become a profile named after it, which it uses if it had the box ticked.
local function MigrateSettings()
	local charSettings = type(FadeUIDB.modes) == "table"
	if type(FadeUIAccountDB.profiles) ~= "table" then
		local default = {}
		if type(FadeUIAccountDB.modes) == "table" then
			CopySettings(FadeUIAccountDB, default)
		elseif charSettings then
			CopySettings(FadeUIDB, default) -- straight from 1.0: these are everyone's now
			charSettings = false
		else
			firstRun = true
		end
		ClearSettings(FadeUIAccountDB)
		FadeUIAccountDB.profiles = { [DEFAULT_PROFILE] = default }
	end
	if charSettings then
		local base = UnitName("player") or "Character"
		local realm = GetRealmName()
		if realm and realm ~= "" then base = base .. " - " .. realm end
		local name, n = base, 2
		while FadeUI.FindProfile(name) do
			name, n = base .. " " .. n, n + 1
		end
		local t = {}
		CopySettings(FadeUIDB, t)
		FadeUIAccountDB.profiles[name] = t
		if FadeUIDB.perCharacter then FadeUIDB.profile = name end
	end
	ClearSettings(FadeUIDB)
	FadeUIDB.perCharacter = nil
end

events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == ADDON then
			if type(FadeUIDB) ~= "table" then FadeUIDB = {} end
			if type(FadeUIAccountDB) ~= "table" then FadeUIAccountDB = {} end
			FadeUIDB.macro, FadeUIAccountDB.macro = nil, nil -- the old settings-macro switch
			FadeUIDB.watch = nil -- the range helper's old spell slot (never released)
			MigrateSettings()
			local profiles = FadeUIAccountDB.profiles
			if type(profiles[DEFAULT_PROFILE]) ~= "table" then profiles[DEFAULT_PROFILE] = {} end
			local name = FadeUIDB.profile
			if type(name) ~= "string" or type(profiles[name]) ~= "table" then
				if type(name) == "string" then lostProfile = name end -- deleted on another character
				FadeUIDB.profile = DEFAULT_PROFILE
			end
			UseProfile()
		elseif loggedIn then
			-- A Blizzard module or addon loaded late may have created one of our
			-- frames, or be one FadeUI supports (Addons.lua).
			FadeUI.ActivateAddons()
			FadeUI.Apply()
		end

	elseif event == "PLAYER_LOGIN" then
		loggedIn = true
		UpdateSituation()
		chatLastActive = GetTime()
		-- Before anything is hidden, so frames another addon takes over (Blizzard
		-- chat, with Chattynator) are never touched.
		FadeUI.ActivateAddons()
		FadeUI.Apply()
		if firstRun then
			Print("is %s. Type |cffffff00/fui|r to choose what shows and when. Bind a toggle key under Key Bindings > AddOns.",
				db.enabled and "ON" or "off")
		end
		if lostProfile then
			Print("the profile %s was deleted, so this character uses %s now.", lostProfile, DEFAULT_PROFILE)
		end

		-- Typing: a chat edit box asked to take focus (Enter, /, reply...) brings
		-- chat back. It may have been hidden with chat, so it's focused again once shown.
		local function StartTyping(box)
			if chatTyping == box then return end
			chatTyping = box
			FadeUI.UpdatePeek("chat")
			if not box:HasFocus() then box:SetFocus() end
		end
		local function StopTyping(box)
			C_Timer.After(0, function()
				if chatTyping ~= box or box:HasFocus() then return end
				chatTyping = nil
				FadeUI.ChatActivity()
				FadeUI.UpdatePeek("chat")
			end)
		end
		for i = 1, 10 do
			local box = GetFrame("ChatFrame" .. i .. "EditBox")
			if box and box.SetFocus then
				hooksecurefunc(box, "SetFocus", StartTyping)
				box:HookScript("OnEditFocusGained", StartTyping)
				box:HookScript("OnEditFocusLost", StopTyping)
			end
			-- New lines in a chat window you can see (the selected tab, or an
			-- undocked window) count as chat activity. Chattynator keeps these
			-- windows shown but inside hidden frames, and shows the combat log in
			-- one of its tabs, so everything the window is in has to be shown too.
			local f = GetFrame("ChatFrame" .. i)
			if f and f.AddMessage then
				hooksecurefunc(f, "AddMessage", function(self)
					if ShownApartFromFadeUI(self) then FadeUI.ChatActivity() end
				end)
			end
		end

		-- Quick Keybind Mode (from Settings or Edit Mode) shows every action bar,
		-- so you can hover the buttons to bind them.
		local qk = GetFrame("QuickKeybindFrame")
		if qk then
			qk:HookScript("OnShow", function() keybinding = true BarsPeek() end)
			qk:HookScript("OnHide", function() keybinding = false BarsPeek() end)
		end

		-- Opening or closing a bag re-checks the bag buttons.
		for _, name in ipairs(BAG_FRAMES) do
			local f = GetFrame(name)
			if f then
				f:HookScript("OnShow", BagsChanged)
				f:HookScript("OnHide", BagsChanged)
			end
		end

		-- Holders go with chat to a full-screen frame and back (see FollowFullScreen).
		-- The last one catches a chat window opened while it's up.
		if FCF_GetCurrentFullScreenFrame then
			hooksecurefunc("FCF_SetFullScreenFrame", FollowFullScreen)
			hooksecurefunc("FCF_ClearFullScreenFrame", FollowFullScreen)
			hooksecurefunc("FCF_UpdateChatFrameParent", FollowFullScreen)
		end

		if EventRegistry and EventRegistry.RegisterCallback then
			EventRegistry:RegisterCallback("EditMode.Enter", function()
				FadeUI.editMode = true
				FadeUI.Apply()
			end, FadeUI)
			EventRegistry:RegisterCallback("EditMode.Exit", function()
				FadeUI.editMode = false
				FadeUI.Apply()
			end, FadeUI)
		end

	elseif event == "PLAYER_ENTERING_WORLD" then
		UpdateSituation()
		FadeUI.Apply()
		RemoveOldMacros()

	elseif situationEvents[event] then
		-- A situation being tried out stays until it's ended (SetSimSituation).
		if UpdateSituation() and not FadeUI.simSituation then FadeUI.Apply() end

	elseif event == "UPDATE_MACROS" then
		-- The macro list may only arrive after login.
		if loggedIn then RemoveOldMacros() end

	elseif event == "ACTIONBAR_SHOWGRID" or event == "PET_BAR_SHOWGRID"
		or event == "ACTIONBAR_HIDEGRID" or event == "PET_BAR_HIDEGRID" then
		dragging = event == "ACTIONBAR_SHOWGRID" or event == "PET_BAR_SHOWGRID"
		BarsPeek()

	elseif event == "PLAYER_REGEN_DISABLED" then
		-- A real fight takes over from a simulated one.
		if FadeUI.simCombat then FadeUI.SetSimCombat(false) end
		if FadeUI.RefreshOptions then FadeUI.RefreshOptions() end

	elseif event == "PLAYER_REGEN_ENABLED" then
		if FadeUI.pendingApply then FadeUI.Apply() end
		-- A hide that came during combat (a drag or bags closed in combat, a fade
		-- cut off by combat) couldn't happen then: re-check everything. Each waits
		-- out the fade-out delay, like the rest of the UI as combat ends.
		for _, el in ipairs(ELEMENTS) do FadeUI.UpdatePeek(el.key, true) end
		if pendingMacroCleanup then RemoveOldMacros() end
		if FadeUI.RefreshOptions then FadeUI.RefreshOptions() end
	end
end)

-------------------------------------------------------------------------------
-- Slash commands
-------------------------------------------------------------------------------

SLASH_FADEUI1 = "/fadeui"
SLASH_FADEUI2 = "/fui"
SlashCmdList.FADEUI = function(msg)
	msg = strtrim(msg or "")
	local cmd = (msg:match("^(%S*)") or ""):lower()

	if cmd == "" or cmd == "options" or cmd == "config" then
		FadeUI_OpenOptions()
	elseif cmd == "toggle" then
		FadeUI_Toggle()
		Print(db.enabled and "on." or "off. Your normal UI is back.")
	elseif cmd == "on" or cmd == "off" then
		FadeUI.SetEnabled(cmd == "on")
		Print(cmd == "on" and "on." or "off. Your normal UI is back.")
	elseif cmd == "reset" then
		FadeUI.ResetDefaults()
		Print("the profile %s is reset to defaults.", FadeUI.GetProfile())
	elseif cmd == "profile" then
		local name = msg:match("^%S+%s+(.+)$")
		if not name then
			local list = FadeUI.GetProfiles()
			for i, n in ipairs(list) do
				if n == FadeUI.GetProfile() then list[i] = "|cffffffff" .. n .. "|r (in use)" end
			end
			Print("profiles: %s. Type |cffffff00/fui profile <name>|r to switch.", table.concat(list, ", "))
		elseif FadeUI.SetProfile(name) then
			Print("now using the profile %s.", FadeUI.GetProfile())
		else
			Print("there's no profile named %s. Type |cffffff00/fui profile|r to list them.", name)
		end
	elseif cmd == "range" then
		FadeUI.SetRangeIconUnlocked(not FadeUI.IsRangeIconUnlocked())
		Print(FadeUI.IsRangeIconUnlocked()
			and "helper icon unlocked: drag it into place. Type |cffffff00/fui range|r again to lock it."
			or "helper icon locked. It appears when a spell fails out of range, short on resource or on cooldown.")
	elseif cmd == "combat" then
		FadeUI.SetSimCombat(not FadeUI.simCombat)
	elseif cmd == "situation" then
		local name = (msg:match("^%S+%s+(.+)$") or ""):lower()
		local key = name == NORMAL and NORMAL or nil
		for _, s in ipairs(FadeUI.SITUATIONS) do
			if name == s.key or name == s.label:lower() then key = s.key end
		end
		if key then
			FadeUI.SetSimSituation(key)
			Print("simulating the situation %s. Type |cffffff00/fui situation|r to stop.", FadeUI.SituationLabel(key))
		elseif name == "" and FadeUI.simSituation then
			FadeUI.SetSimSituation(nil)
			Print("situation simulation ended: you're in %s.", FadeUI.SituationLabel(FadeUI.GetSituation()))
		else
			local list = {}
			for _, s in ipairs(FadeUI.SITUATIONS) do list[#list + 1] = s.label end
			Print("you're in %s. Type |cffffff00/fui situation <name>|r to try out Normal, %s.",
				FadeUI.SituationLabel(FadeUI.GetSituation()), table.concat(list, ", "))
		end
	else
		Print("commands:")
		Print("  /fui - open the options window")
		Print("  /fui toggle | on | off - switch FadeUI (like Alt-Z)")
		Print("  /fui range - unlock (to move) or lock the range/resource/cooldown helper icon")
		Print("  /fui profile [name] - list your profiles, or switch to one")
		Print("  /fui combat - simulate combat (or stop), to try out your settings")
		Print("  /fui situation [name] - simulate a situation, such as Raid (or stop)")
		Print("  /fui reset - reset the current profile to default settings")
	end
end
