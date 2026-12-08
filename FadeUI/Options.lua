-- FadeUI options window: one row per UI element, one button per mode.

local _, ns = ...
local FadeUI = ns.FadeUI

local BG      = { 0.055, 0.055, 0.065 }
local CARD    = { 0.095, 0.095, 0.110 }
local LINE    = { 0.200, 0.200, 0.230 }
local BTN     = { 0.130, 0.130, 0.150 }
local BTN_HI  = { 0.190, 0.190, 0.220 }
local ACCENT  = { 0.400, 0.800, 1.000 }
local MUTED   = { 0.560, 0.560, 0.600 }

local WIDTH, HEIGHT = 830, 666
local PAD = 16
local LABEL_W = 196
local SEG_W, SEG_H, SEG_GAP = 96, 20, 3
local ROW_H, GROUP_H = 26, 30
-- The On hover columns (Stay and Show), after the five mode buttons.
local HOVER_X, HOVER_W = LABEL_W + 5 * (SEG_W + SEG_GAP) + 8, 44
-- Advanced: each element's fade times, in columns after On hover. The
-- window is wider by TIMES_W while they're shown.
local TIME_W, TIME_GAP = 40, 4
local TIMES_X = HOVER_X + 2 * HOVER_W + 8
local TIMES_W = 3 * (TIME_W + TIME_GAP) + 12

-- The fade times: at the top for every element, and (Advanced) in each row.
local FADE_BOXES = {
	{ field = "fadeIn",    label = "Fade in",  short = "In",
	  tip = "Seconds an element takes to fade in when it appears. 0 = instant." },
	{ field = "fadeOut",   label = "Fade out", short = "Out",
	  tip = "Seconds an element takes to fade out before it hides. 0 = instant. In combat, elements always hide instantly." },
	{ field = "fadeDelay", label = "Delay",    short = "Delay",
	  tip = "Seconds to wait before an element starts fading out, e.g. after combat ends. If it's needed again during the wait, it stays." },
}

local win
local rows = {}
local groups = {} -- { title, header, rows } per group, for the search filter
local refs = {}

-- The situation whose settings the list shows and changes: Normal, or one of
-- FadeUI.SITUATIONS (see Situations in Core.lua). The window opens on Normal.
local NORMAL = FadeUI.NORMAL
local editing = NORMAL

-- An element's own settings in the situation being edited, if it has any.
local function Own(key)
	local list = FadeUI.GetDB().situations[editing]
	return list and list[key]
end

-------------------------------------------------------------------------------
-- Small widget kit (plain textures, no Blizzard templates)
-------------------------------------------------------------------------------

local function Fill(frame, layer, c, a)
	local t = frame:CreateTexture(nil, layer)
	t:SetAllPoints()
	t:SetColorTexture(c[1], c[2], c[3], a or 1)
	return t
end

local function Outline(frame, c)
	local function edge()
		local t = frame:CreateTexture(nil, "BORDER")
		t:SetColorTexture(c[1], c[2], c[3], 1)
		return t
	end
	local top, bottom, left, right = edge(), edge(), edge(), edge()
	top:SetPoint("TOPLEFT") top:SetPoint("TOPRIGHT") top:SetHeight(1)
	bottom:SetPoint("BOTTOMLEFT") bottom:SetPoint("BOTTOMRIGHT") bottom:SetHeight(1)
	left:SetPoint("TOPLEFT") left:SetPoint("BOTTOMLEFT") left:SetWidth(1)
	right:SetPoint("TOPRIGHT") right:SetPoint("BOTTOMRIGHT") right:SetWidth(1)
end

local function Text(parent, font, str, color)
	local fs = parent:CreateFontString(nil, "OVERLAY", font)
	fs:SetText(str or "")
	if color then fs:SetTextColor(color[1], color[2], color[3]) end
	return fs
end

local function Tooltip(owner, title, body)
	owner:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(type(title) == "function" and title(self) or title, 1, 1, 1)
		local b = type(body) == "function" and body(self) or body
		if b and b ~= "" then GameTooltip:AddLine(b, nil, nil, nil, true) end
		GameTooltip:Show()
	end)
	owner:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

-- A flat button. `color` (optional) is used as the fill when it is active,
-- and faintly when it's inherited (a situation's mode that's the same as Normal).
local function Paint(b)
	local c
	if b.active then
		c = b.color or ACCENT
		b.label:SetTextColor(1, 1, 1)
	elseif b.inherited then
		local m, f = b.color or ACCENT, b.hover and 0.5 or 0.35
		c = { BTN[1] + (m[1] - BTN[1]) * f, BTN[2] + (m[2] - BTN[2]) * f, BTN[3] + (m[3] - BTN[3]) * f }
		b.label:SetTextColor(0.85, 0.85, 0.85)
	else
		c = b.hover and BTN_HI or BTN
		b.label:SetTextColor(b.hover and 0.95 or 0.72, b.hover and 0.95 or 0.72, b.hover and 0.95 or 0.75)
	end
	b.bg:SetColorTexture(c[1], c[2], c[3], 1)
end

local function Button(parent, label, w, h, onClick, color)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	b.bg = Fill(b, "BACKGROUND", BTN)
	Outline(b, LINE)
	b.label = Text(b, "GameFontHighlightSmall", label)
	b.label:SetPoint("CENTER")
	b.color = color
	b:SetScript("OnEnter", function(self) self.hover = true Paint(self) end)
	b:SetScript("OnLeave", function(self) self.hover = false Paint(self) end)
	if onClick then b:SetScript("OnClick", onClick) end
	Paint(b)
	return b
end

local function SetActive(b, on, inherited)
	b.active = on and true or false
	b.inherited = not b.active and inherited and true or false
	Paint(b)
end

local function Checkbox(parent, label, onClick)
	local c = CreateFrame("CheckButton", nil, parent)
	c:SetSize(16, 16)
	Fill(c, "BACKGROUND", BTN)
	Outline(c, LINE)
	local mark = c:CreateTexture(nil, "ARTWORK")
	mark:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
	mark:SetPoint("TOPLEFT", 3, -3)
	mark:SetPoint("BOTTOMRIGHT", -3, 3)
	c:SetCheckedTexture(mark)
	c.mark = mark
	c.text = Text(c, "GameFontHighlight", label)
	c.text:SetPoint("LEFT", c, "RIGHT", 8, 0)
	c:SetHitRectInsets(0, -(c.text:GetStringWidth() + 12), 0, 0)
	c:SetScript("OnClick", onClick)
	return c
end

-- A small box for a number of seconds. `field` is the setting it edits. With
-- `row`, it's that row's element's own time (Advanced): empty uses the one for
-- every element, shown greyed out.
local function SecondsBox(parent, field, row)
	local e = CreateFrame("EditBox", nil, parent)
	e:SetSize(40, SEG_H)
	e:SetAutoFocus(false)
	e:SetFontObject("GameFontHighlightSmall")
	e:SetJustifyH("CENTER")
	e:SetMaxLetters(4)
	Fill(e, "BACKGROUND", BTN)
	Outline(e, LINE)
	e.field, e.row = field, row
	if row then
		e.hint = Text(e, "GameFontDisableSmall", "")
		e.hint:SetPoint("CENTER")
		e:SetScript("OnTextChanged", function(self) self.hint:SetShown(self:GetText() == "") end)
	end
	e:SetScript("OnEnterPressed", e.ClearFocus)
	e:SetScript("OnEscapePressed", function(self)
		self.cancel = true
		self:ClearFocus()
	end)
	e:SetScript("OnEditFocusLost", function(self)
		local text = strtrim(self:GetText())
		local n = tonumber(text)
		if not self.cancel then
			if not self.row then
				FadeUI.SetTime(self.field, n)
			elseif text == "" or n then -- empty: back to the time for every element
				FadeUI.SetElementTime(self.row.el.key, self.field, n, editing)
			end
		end
		self.cancel = nil
		FadeUI.RefreshOptions() -- shows the stored value (rounded, clamped, or unchanged)
	end)
	return e
end

-- A text box with a grey hint while it's empty. `onChange` gets the text.
local function SearchBox(parent, w, h, hint, onChange)
	local e = CreateFrame("EditBox", nil, parent)
	e:SetSize(w, h)
	e:SetAutoFocus(false)
	e:SetFontObject("GameFontHighlightSmall")
	e:SetTextInsets(6, 6, 0, 0)
	e:SetMaxLetters(40)
	Fill(e, "BACKGROUND", BTN)
	Outline(e, LINE)
	local placeholder = Text(e, "GameFontDisableSmall", hint)
	placeholder:SetPoint("LEFT", 6, 0)
	e:SetScript("OnEnterPressed", e.ClearFocus)
	e:SetScript("OnEscapePressed", function(self)
		self:SetText("")
		self:ClearFocus()
	end)
	e:SetScript("OnTextChanged", function(self)
		local text = self:GetText()
		placeholder:SetShown(text == "")
		onChange(text)
	end)
	return e
end

-- A box showing `url`, selected whenever it's clicked so it can be copied.
-- Typing in it puts the link back.
local function LinkBox(parent, url)
	local e = CreateFrame("EditBox", nil, parent)
	e:SetHeight(SEG_H)
	e:SetAutoFocus(false)
	e:SetFontObject("GameFontHighlightSmall")
	e:SetTextInsets(6, 6, 0, 0)
	Fill(e, "BACKGROUND", BTN)
	Outline(e, LINE)
	e:SetText(url)
	e:SetCursorPosition(0)
	e:SetScript("OnTextChanged", function(self, userInput)
		if userInput then
			self:SetText(url)
			self:HighlightText()
		end
	end)
	e:SetScript("OnEditFocusGained", e.HighlightText)
	e:SetScript("OnMouseUp", e.HighlightText) -- the click itself moves the cursor
	e:SetScript("OnEditFocusLost", function(self) self:HighlightText(0, 0) end)
	e:SetScript("OnEnterPressed", e.ClearFocus)
	return e
end

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------

-- Headers and rows are placed by Layout(), so the search can hide and restack them.
local function GroupHeader(parent, title)
	local h = CreateFrame("Frame", nil, parent)
	h:SetPoint("RIGHT")
	h:SetHeight(GROUP_H)
	local fs = Text(h, "GameFontNormal", title, ACCENT)
	fs:SetPoint("TOPLEFT", 4, -10)
	local rule = h:CreateTexture(nil, "ARTWORK")
	rule:SetColorTexture(LINE[1], LINE[2], LINE[3], 1)
	rule:SetHeight(1)
	rule:SetPoint("LEFT", fs, "RIGHT", 10, 0)
	rule:SetPoint("RIGHT", h, "RIGHT", -4, 0)
	return h
end

local PROTECTED_NOTE = "\n\nIn combat this doesn't work for action bars, unit frames and other protected frames."
local HOVER = {
	{ field = "hoverKeep", label = "Stay", title = "Stay while hovered",
	  tip = "While it's shown, it stays shown as long as the mouse is over it, e.g. a damage meter you're reading as combat ends. Moving the mouse away waits the Delay, then it fades out." .. PROTECTED_NOTE },
	{ field = "hoverShow", label = "Show", title = "Show on hover",
	  tip = "Shows it whenever the mouse is over where it would be, instead of hiding it completely like Alt-Z. Moving the mouse away waits the Delay, then it fades out. While it's hidden, its spot doesn't block clicks." .. PROTECTED_NOTE },
}
-- Why an element's own fade time does nothing, if it doesn't: some elements
-- show and hide without fading, and chat hides as soon as it's idle (unless
-- the mouse was over it, with On hover).
local function TimeUnused(el, field)
	if field == "fadeDelay" then
		return el.key == "chat" and not (FadeUI.HoverOf("hoverKeep", "chat", editing) or FadeUI.HoverOf("hoverShow", "chat", editing))
			and "Chat hides as soon as it's idle or you stop typing, so this only applies with On hover, after the mouse leaves it."
	end
	return el.direct and (el.label .. " shows and hides without fading, so this does nothing.")
end

-- Everything the row does goes by row.el, so a custom frame's row can be
-- reused for another (see RefreshCustomRows).
local function ElementRow(parent, el)
	local row = CreateFrame("Frame", nil, parent)
	row:SetPoint("RIGHT")
	row:SetHeight(ROW_H)
	row.el = el

	local hl = Fill(row, "BACKGROUND", { 1, 1, 1 }, 0.035)
	hl:Hide()

	-- The label area carries the tooltip; it's a button so it can take the mouse.
	local name = CreateFrame("Button", nil, row)
	name:SetPoint("LEFT", 8, 0)
	name:SetSize(LABEL_W - 8, ROW_H)
	row.label = Text(name, "GameFontHighlight", el.label)
	row.label:SetPoint("LEFT")
	row.label:SetJustifyH("LEFT")
	Tooltip(name, function() return row.el.label end, function()
		local e = row.el
		local lines = {}
		if e.found == 0 then
			lines[#lines + 1] = e.custom and "|cffff6060There's no frame with this name right now.|r"
				or "|cffff6060Not found in this game client, so this setting does nothing.|r"
		end
		if e.note then lines[#lines + 1] = e.note end
		lines[#lines + 1] = "|cff888888Frames: " .. table.concat(e.frames, ", ", 1, math.min(#e.frames, 6))
			.. (#e.frames > 6 and ", ..." or "") .. "|r"
		return table.concat(lines, "\n\n")
	end)

	-- In a situation, clicking the element's own mode there again puts it back
	-- to the same as Normal.
	row.segs = {}
	for i, mode in ipairs(el.modes) do
		local b = Button(row, mode.label, SEG_W, SEG_H, function()
			local own = Own(row.el.key)
			FadeUI.SetMode(row.el.key, not (own and own.mode == mode.key) and mode.key or nil, editing)
		end, mode.color)
		b:SetPoint("LEFT", LABEL_W + (i - 1) * (SEG_W + SEG_GAP), 0)
		b.mode = mode
		Tooltip(b, function() return row.el.label .. ": " .. mode.label end, function()
			local own, sit = Own(row.el.key), FadeUI.SituationLabel(editing)
			if own and own.mode == mode.key then
				return mode.tip .. "\n\nSet for " .. sit .. " only. Click again to go back to the same as Normal."
			elseif editing ~= NORMAL and not (own and own.mode) and FadeUI.GetDB().modes[row.el.key] == mode.key then
				return mode.tip .. "\n\nThe same as Normal. Click to set it for " .. sit .. " only."
			end
			return mode.tip
		end)
		row.segs[i] = b
	end

	-- Stay and Show, in their columns at the end of the row.
	row.hover = {}
	for i, info in ipairs(HOVER) do
		local c = Checkbox(row, "", function(self) FadeUI.SetHover(info.field, row.el.key, self:GetChecked(), editing) end)
		c:SetPoint("LEFT", HOVER_X + (i - 1) * HOVER_W + (HOVER_W - 16) / 2, 0)
		c.field = info.field
		Tooltip(c, function() return row.el.label .. ": " .. info.title end, function()
			if editing == NORMAL then return info.tip end
			local own, sit = Own(row.el.key), FadeUI.SituationLabel(editing)
			if own and own[info.field] ~= nil then
				return info.tip .. "\n\nSet for " .. sit .. " only. The button by its name puts it back to the same as Normal."
			end
			return info.tip .. "\n\nThe same as Normal (a grey tick if it's on). Clicking sets it for " .. sit .. " only."
		end)
		row.hover[i] = c
	end

	-- A custom frame's row has a remove button at the end of its label.
	if el.custom then
		row.label:SetWidth(LABEL_W - 40)
		row.label:SetWordWrap(false)
		local remove = Button(row, "x", 18, 18, function() FadeUI.RemoveCustomFrame(row.el.frames[1]) end)
		remove:SetPoint("LEFT", LABEL_W - 28, 0)
		remove:SetFrameLevel(name:GetFrameLevel() + 1) -- above the label's button, which it sits on
		Tooltip(remove, function() return "Remove " .. row.el.label end,
			"FadeUI stops hiding this frame, and it goes back to normal.")
	end

	-- In a situation where the element has settings of its own, a button at the
	-- end of its label (before a custom frame's x) puts them back to Normal's.
	row.reset = CreateFrame("Button", nil, row)
	row.reset:SetSize(16, 16)
	row.reset:SetPoint("LEFT", LABEL_W - (el.custom and 48 or 26), 0)
	row.reset:SetNormalTexture("Interface\\Buttons\\UI-RefreshButton")
	row.reset:SetHighlightTexture("Interface\\Buttons\\UI-RefreshButton", "ADD")
	row.reset:SetFrameLevel(name:GetFrameLevel() + 1)
	row.reset:SetScript("OnClick", function() FadeUI.ClearSituation(editing, row.el.key) end)
	Tooltip(row.reset, "Same as Normal", function()
		return "Puts " .. row.el.label .. " back to the same as Normal in " .. FadeUI.SituationLabel(editing)
			.. ": its mode, On hover and fade times."
	end)
	row.reset:Hide()

	-- Chat's idle time sits in its row, after its buttons.
	if el.key == "chat" then
		local x = LABEL_W + #row.segs * (SEG_W + SEG_GAP) + 8
		local label = Text(row, "GameFontHighlightSmall", "Idle:")
		label:SetPoint("LEFT", x, 0)
		row.idle = SecondsBox(row, "chatIdle")
		row.idle:SetPoint("LEFT", label, "RIGHT", 6, 0)
		local unit = Text(row, "GameFontHighlightSmall", "s", MUTED)
		unit:SetPoint("LEFT", row.idle, "RIGHT", 3, 0)
		Tooltip(row.idle, "Chat idle",
			"With chat on \"When active\": seconds without a new message in the chat window you're looking at, or typing, before chat hides.")
		refs.fade[#refs.fade + 1] = row.idle
	end

	-- Bag buttons' "while open" switch sits on a line of its own, below the row
	-- (Layout leaves room for it).
	if el.key == "bags" then
		row.bagsOpen = Checkbox(row, "Also show while your bags are open", function(self)
			FadeUI.SetBagsOpen(self:GetChecked())
		end)
		row.bagsOpen:SetPoint("TOPLEFT", row, "BOTTOMLEFT", 24, 0)
		Tooltip(row.bagsOpen, "Bag Buttons: while bags are open",
			"Shows the bag buttons whenever a bag is open, whatever their mode above.")
		row.extraH = 22
	end

	-- The "while dragging" switch covers every action bar, so it sits below the
	-- last row of the group.
	if el.key == "petbar" then
		row.barsDrag = Checkbox(row, "Also show all action bars while you drag a spell or item", function(self)
			FadeUI.SetBarsDrag(self:GetChecked())
		end)
		row.barsDrag:SetPoint("TOPLEFT", row, "BOTTOMLEFT", 24, 0)
		Tooltip(row.barsDrag, "Action bars: while dragging",
			"Shows your action bars and pet bar whenever you pick up something you can put on them (a spell, item, macro...), whatever their mode above, so you can drop it into a slot. Not in combat.")
		row.extraH = 22
	end

	-- Advanced: the element's own fade times (shown by RefreshOptions).
	row.times = {}
	for i, info in ipairs(FADE_BOXES) do
		local e = SecondsBox(row, info.field, row)
		e:SetPoint("LEFT", TIMES_X + (i - 1) * (TIME_W + TIME_GAP), 0)
		Tooltip(e, function() return row.el.label .. ": " .. info.label:lower() end, function()
			local lines = { info.tip, editing == NORMAL
				and ("Leave it empty to use the %s time at the top (%gs)."):format(info.label, (FadeUI.GetDB()[info.field] or 0) / 10)
				or ("Leave it empty to use the same as Normal (%gs)."):format(FadeUI.GetTime(row.el.key, info.field, NORMAL) / 10) }
			local unused = TimeUnused(row.el, info.field)
			if unused then table.insert(lines, 1, "|cffff6060" .. unused .. "|r") end
			return table.concat(lines, "\n\n")
		end)
		row.times[i] = e
	end

	local function over() hl:Show() end
	local function out() hl:Hide() end
	name:HookScript("OnEnter", over) name:HookScript("OnLeave", out)
	for _, b in ipairs(row.segs) do b:HookScript("OnEnter", over) b:HookScript("OnLeave", out) end
	for _, c in ipairs(row.hover) do c:HookScript("OnEnter", over) c:HookScript("OnLeave", out) end

	rows[#rows + 1] = row
	return row
end

-------------------------------------------------------------------------------
-- Scroll area with a slim thumb
-------------------------------------------------------------------------------

local function ScrollArea(parent)
	local sf = CreateFrame("ScrollFrame", nil, parent)
	local content = CreateFrame("Frame", nil, sf)
	content:SetSize(10, 1)
	sf:SetScrollChild(content)

	local track = sf:CreateTexture(nil, "BACKGROUND")
	track:SetColorTexture(LINE[1], LINE[2], LINE[3], 0.5)
	track:SetWidth(3)
	track:SetPoint("TOPRIGHT", sf, "TOPRIGHT", 8, 0)
	track:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", 8, 0)
	local thumb = sf:CreateTexture(nil, "OVERLAY")
	thumb:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.8)
	thumb:SetWidth(3)
	-- An invisible strip over the track takes the clicks, since textures can't.
	local bar = CreateFrame("Frame", nil, sf)
	bar:SetWidth(12)
	bar:SetPoint("TOPLEFT", sf, "TOPRIGHT", 1, 0)
	bar:SetPoint("BOTTOMLEFT", sf, "BOTTOMRIGHT", 1, 0)
	bar:EnableMouse(true)
	local thumbH = 24

	local function update()
		local view, total = sf:GetHeight(), content:GetHeight()
		local max = math.max(0, total - view)
		if max <= 0 then
			thumb:Hide() track:Hide() bar:Hide()
			sf:SetVerticalScroll(0)
			return
		end
		thumb:Show() track:Show() bar:Show()
		thumbH = math.max(24, view * view / total)
		local pos = sf:GetVerticalScroll() / max
		thumb:SetHeight(thumbH)
		thumb:ClearAllPoints()
		thumb:SetPoint("TOPRIGHT", sf, "TOPRIGHT", 8, -pos * (view - thumbH))
	end

	-- Pressing on the thumb drags it; pressing elsewhere on the track jumps the
	-- thumb's middle to the cursor and keeps dragging from there.
	local function cursorY() return select(2, GetCursorPosition()) / bar:GetEffectiveScale() end
	local function stop(self) self:SetScript("OnUpdate", nil) end
	bar:SetScript("OnMouseDown", function(self, button)
		if button ~= "LeftButton" then return end
		local y, top, bottom = cursorY(), thumb:GetTop(), thumb:GetBottom()
		local grab = (top and y <= top and y >= bottom) and (top - y) or thumbH / 2
		self:SetScript("OnUpdate", function()
			local room = sf:GetHeight() - thumbH
			if room <= 0 then return end
			local max = math.max(0, content:GetHeight() - sf:GetHeight())
			local d = math.min(room, math.max(0, self:GetTop() - cursorY() - grab))
			sf:SetVerticalScroll(d / room * max)
			update()
		end)
	end)
	bar:SetScript("OnMouseUp", stop)
	bar:SetScript("OnHide", stop)

	sf:EnableMouseWheel(true)
	sf:SetScript("OnMouseWheel", function(self, delta)
		local max = math.max(0, content:GetHeight() - self:GetHeight())
		self:SetVerticalScroll(math.min(max, math.max(0, self:GetVerticalScroll() - delta * ROW_H * 2)))
		update()
	end)
	sf:SetScript("OnSizeChanged", function(self, w)
		content:SetWidth(w)
		update()
	end)
	sf.UpdateThumb = update
	return sf, content
end

-- Whether an element's name, or the name of a loaded addon that's part of it
-- (see AddKeyword in Addons.lua), contains `query`.
local function Matches(el, query)
	if el.label:lower():find(query, 1, true) then return true end
	for _, word in ipairs(el.keywords or {}) do
		if word:find(query, 1, true) then return true end
	end
	return false
end

-- Stacks the groups and rows that match `query` (case-insensitive, on the
-- element, group or addon name) and hides the rest. An empty query shows
-- everything, except rows for addons that aren't loaded. The Custom frames
-- group shows even with no rows, for its add line. `keepScroll` stays where
-- the list is scrolled to instead of going back to the top.
local function Layout(query, keepScroll)
	query = strtrim(query or ""):lower()
	-- Keys of the matching elements, for "set all"; nil when not searching.
	refs.matches = query ~= "" and {} or nil
	local cy = 0
	for _, g in ipairs(groups) do
		local groupHit = query == "" or g.title:lower():find(query, 1, true)
		local shown = {}
		for _, row in ipairs(g.rows) do
			local hit = row.el.available ~= false and (groupHit or Matches(row.el, query))
			row:SetShown(hit and true or false)
			if hit then
				shown[#shown + 1] = row
				if refs.matches then refs.matches[row.el.key] = true end
			end
		end
		local showGroup = #shown > 0 or (g.custom and groupHit)
		g.header:SetShown(showGroup and true or false)
		if showGroup then
			g.header:SetPoint("TOPLEFT", 0, cy)
			cy = cy - g.header:GetHeight()
			for _, row in ipairs(shown) do
				row:SetPoint("TOPLEFT", 0, cy)
				cy = cy - ROW_H - (row.extraH or 0)
			end
			cy = cy - 6
		end
	end
	refs.noMatch:SetShown(cy == 0)
	refs.content:SetHeight(math.max(GROUP_H, -cy))
	local max = math.max(0, refs.content:GetHeight() - refs.scroll:GetHeight())
	refs.scroll:SetVerticalScroll(keepScroll and math.min(refs.scroll:GetVerticalScroll(), max) or 0)
	refs.scroll.UpdateThumb()
end

-------------------------------------------------------------------------------
-- Custom frames
-------------------------------------------------------------------------------

-- Custom frames' rows come and go, and frames can't be deleted, so rows are
-- reused. Unused ones are hidden and marked spare.
local customRows = {}

function FadeUI.RefreshCustomRows()
	local g = refs.customGroup
	if not g then return end
	g.rows = {}
	for i, el in ipairs(g.group.items) do
		local row = customRows[i]
		if not row then
			row = ElementRow(refs.content, el)
			customRows[i] = row
		end
		row.el, row.spare = el, nil
		g.rows[i] = row
	end
	for i = #g.group.items + 1, #customRows do
		customRows[i].spare = true
		customRows[i]:Hide()
	end
	Layout(refs.search:GetText(), true)
	FadeUI.RefreshOptions()
end

-- Picking a frame with the mouse. The bar takes the keyboard but not the mouse,
-- so the mouse still finds the frame under it; a click would also click that
-- frame (and cast from an action button), so Enter picks it instead.
local picker

-- The frame to add for what's under the mouse: the outermost frame with a
-- name that it's in, below UIParent (an addon's window rather than one of its
-- buttons). It must be a global by that name, so it can be found again.
local function PickCandidate()
	local focus = GetMouseFoci and GetMouseFoci()[1] or GetMouseFocus and GetMouseFocus()
	local pick
	while type(focus) == "table" and focus ~= UIParent and focus ~= WorldFrame do
		if focus.IsForbidden and focus:IsForbidden() then return nil end
		local name = focus.GetName and focus:GetName()
		if name and _G[name] == focus then pick = focus end
		focus = focus.GetParent and focus:GetParent()
	end
	return pick
end

local function StopPicking(name)
	picker:Hide()
	local done = picker.done
	picker.done = nil
	if done then done(name) end
end

-- Calls `done` with the picked frame's name, or nil if it was cancelled.
local function PickFrame(done)
	if not picker then
		picker = CreateFrame("Frame", nil, UIParent)
		picker:SetFrameStrata("FULLSCREEN_DIALOG")
		picker:SetSize(520, 48)
		picker:SetPoint("TOP", 0, -80)
		Fill(picker, "BACKGROUND", BG, 0.95)
		Outline(picker, ACCENT)
		local hint = Text(picker, "GameFontHighlight", "Hover the frame to add and press |cffffffffEnter|r. |cffffffffEscape|r cancels.")
		hint:SetPoint("TOP", 0, -9)
		picker.text = Text(picker, "GameFontHighlightSmall", "", MUTED)
		picker.text:SetPoint("BOTTOM", 0, 9)
		-- An outline around the frame that would be picked, placed by position
		-- rather than anchored to it (anchoring to a protected frame would make
		-- this protected too).
		picker.box = CreateFrame("Frame", nil, picker)
		Outline(picker.box, ACCENT)
		picker:EnableKeyboard(true)
		picker:SetScript("OnKeyDown", function(self, key)
			if key == "ESCAPE" then
				StopPicking(nil)
			elseif key == "ENTER" and self.name then
				StopPicking(self.name)
			end
		end)
		picker:SetScript("OnUpdate", function(self)
			local f = PickCandidate()
			self.name = f and f:GetName()
			self.text:SetText(f and ("Under the mouse: |cffffffff" .. self.name .. "|r")
				or "Under the mouse: nothing with a name (type the name instead, see /fstack)")
			local l, b, w, h
			if f then l, b, w, h = f:GetRect() end
			if l then
				local s = f:GetEffectiveScale() / self.box:GetEffectiveScale()
				self.box:ClearAllPoints()
				self.box:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l * s, b * s)
				self.box:SetSize(w * s, h * s)
				self.box:Show()
			else
				self.box:Hide()
			end
		end)
		-- It takes every key, so it gives up as combat starts.
		picker:RegisterEvent("PLAYER_REGEN_DISABLED")
		picker:SetScript("OnEvent", function(self)
			if self:IsShown() then StopPicking(nil) end
		end)
		picker:Hide()
	end
	picker.done = done
	picker:Show()
end

-- The Custom frames header holds the add line: a name box, Add, Pick, and what
-- happened last.
local function CustomAddLine(header)
	header:SetHeight(GROUP_H + 26)
	local msg = Text(header, "GameFontHighlightSmall", "", MUTED)
	local function Say(text, bad)
		msg:SetText(text or "")
		if bad then msg:SetTextColor(1, 0.45, 0.45) else msg:SetTextColor(MUTED[1], MUTED[2], MUTED[3]) end
	end

	local box = SearchBox(header, LABEL_W - 14, SEG_H, "Frame name (see /fstack)", function() Say("") end)
	box:SetMaxLetters(80)
	box:SetPoint("TOPLEFT", 8, -GROUP_H - 2)
	local function Add()
		local ok, text = FadeUI.AddCustomFrame(box:GetText())
		if ok then box:SetText("") end
		box:ClearFocus()
		Say(text, not ok)
	end
	box:SetScript("OnEnterPressed", Add)
	Tooltip(box, "Add a custom frame",
		"The name of a frame FadeUI doesn't have a setting for, such as another addon's window. Type /fstack and hover it to see its name, or click Pick.")

	local add = Button(header, "Add", 52, SEG_H, Add)
	add:SetPoint("LEFT", box, "RIGHT", 8, 0)
	Tooltip(add, "Add", "Adds the frame named in the box. It gets a row below, with the same modes as everything else.")

	local pick = Button(header, "Pick", 52, SEG_H, function()
		if InCombatLockdown() then return Say("You can't pick a frame in combat.", true) end
		win:Hide()
		PickFrame(function(name)
			win:Show()
			if name then
				box:SetText(name)
				box:SetFocus()
				Say("Press Enter to add " .. name .. ", or change the name first.")
			end
		end)
	end)
	pick:SetPoint("LEFT", add, "RIGHT", SEG_GAP, 0)
	Tooltip(pick, "Pick",
		"Hides this window so you can hover the frame you want, then press Enter to put its name in the box. Escape cancels. Frames that don't take the mouse can't be picked: type their name instead.")

	msg:SetPoint("LEFT", pick, "RIGHT", 12, 0)
	msg:SetPoint("RIGHT", header, "RIGHT", -4, 0)
	msg:SetJustifyH("LEFT")
	msg:SetWordWrap(false)
end

-------------------------------------------------------------------------------
-- Profiles
-------------------------------------------------------------------------------

local PROFILE_W, DIALOG_W = 180, 460
-- How wide the profile button and its list can grow for a long name. The
-- button's limit keeps the buttons after it inside the window; the list hangs
-- below, so it can be wider.
local PROFILE_BUTTON_MAX_W, PROFILE_MENU_MAX_W = 460, 600
local menu, dialog, measure

-- The width that shows each of `names` in full, `extra` being the room needed
-- besides the text: at least PROFILE_W, and at most `max` (longer names are cut off).
local function FitWidth(names, extra, max)
	-- An unplaced font string, just for measuring: it's never drawn.
	if not measure then measure = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall") end
	local w = PROFILE_W
	for _, name in ipairs(names) do
		measure:SetText(name)
		w = math.max(w, math.ceil(measure:GetStringWidth()) + extra)
	end
	return math.min(w, max)
end

-- The list of profiles under the profile button. Clicking one switches to it.
local function ToggleProfileMenu()
	if not menu then
		menu = CreateFrame("Frame", nil, win)
		menu:SetFrameStrata("FULLSCREEN_DIALOG")
		menu:SetPoint("TOPLEFT", refs.profile, "BOTTOMLEFT", 0, -2)
		Fill(menu, "BACKGROUND", CARD)
		Outline(menu, LINE)
		menu.items = {}
		menu:Hide()
	end
	if menu:IsShown() then
		menu:Hide()
		return
	end
	local names, current = FadeUI.GetProfiles(), FadeUI.GetProfile()
	local w = FitWidth(names, 16, PROFILE_MENU_MAX_W) -- as wide as the longest name
	for i, name in ipairs(names) do
		local b = menu.items[i]
		if not b then
			b = Button(menu, "", w - 2, SEG_H, function(self)
				menu:Hide()
				FadeUI.SetProfile(self.profile)
			end)
			b:SetPoint("TOPLEFT", 1, -1 - (i - 1) * SEG_H)
			b.label:SetWordWrap(false)
			menu.items[i] = b
		end
		b:SetWidth(w - 2)
		b.label:SetWidth(w - 14)
		b.profile = name
		b.label:SetText(name)
		SetActive(b, name == current)
		b:Show()
	end
	for i = #names + 1, #menu.items do menu.items[i]:Hide() end
	menu:SetSize(w, #names * SEG_H + 2)
	menu:Show()
end

local function BuildDialog()
	dialog = CreateFrame("Frame", nil, win)
	dialog:SetWidth(DIALOG_W)
	dialog:SetPoint("TOP", 0, -120)
	dialog:SetFrameStrata("FULLSCREEN_DIALOG")
	dialog:EnableMouse(true) -- clicks don't go through to the window
	Fill(dialog, "BACKGROUND", BG, 0.98)
	Outline(dialog, ACCENT)

	dialog.title = Text(dialog, "GameFontNormal", "", ACCENT)
	dialog.title:SetPoint("TOPLEFT", PAD, -14)
	dialog.text = Text(dialog, "GameFontHighlightSmall", "")
	dialog.text:SetPoint("TOPLEFT", dialog.title, "BOTTOMLEFT", 0, -8)
	dialog.text:SetWidth(DIALOG_W - 2 * PAD)
	dialog.text:SetJustifyH("LEFT")
	dialog.error = Text(dialog, "GameFontHighlightSmall", "")
	dialog.error:SetTextColor(1, 0.45, 0.45)
	dialog.error:SetPoint("LEFT", dialog, "BOTTOMLEFT", PAD, 23)
	dialog.error:SetWidth(DIALOG_W - 2 * PAD - 180)
	dialog.error:SetJustifyH("LEFT")
	local function Clear() dialog.error:SetText("") end

	local function OK()
		local err = dialog.onOK(dialog.name:GetText(), dialog.body:GetText())
		if err then dialog.error:SetText(err) else dialog:Hide() end
	end
	dialog.cancel = Button(dialog, "Cancel", 80, 22, function() dialog:Hide() end)
	dialog.cancel:SetPoint("BOTTOMRIGHT", -PAD, 12)
	dialog.ok = Button(dialog, "", 80, 22, OK)
	dialog.ok:SetPoint("RIGHT", dialog.cancel, "LEFT", -6, 0)

	dialog.name = SearchBox(dialog, 220, SEG_H, "Profile name", Clear)
	dialog.name:SetMaxLetters(32)
	dialog.name:SetScript("OnEnterPressed", OK)
	dialog.name:SetScript("OnEscapePressed", function() dialog:Hide() end)

	-- The big box, for a profile string. It scrolls, since the string is long.
	local scroll = CreateFrame("ScrollFrame", nil, dialog)
	scroll:SetSize(DIALOG_W - 2 * PAD, 120)
	Fill(scroll, "BACKGROUND", BTN)
	Outline(scroll, LINE)
	local body = CreateFrame("EditBox", nil, scroll)
	body:SetMultiLine(true)
	body:SetAutoFocus(false)
	body:SetFontObject("GameFontHighlightSmall")
	body:SetMaxLetters(0)
	body:SetTextInsets(6, 6, 6, 6)
	body:SetSize(DIALOG_W - 2 * PAD, 120)
	scroll:SetScrollChild(body)
	scroll:EnableMouse(true)
	scroll:SetScript("OnMouseDown", function() body:SetFocus() end)
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(self, delta)
		self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange(), self:GetVerticalScroll() - delta * 20)))
	end)
	body:SetScript("OnEscapePressed", function() dialog:Hide() end)
	-- An export can't be changed: typing puts it back, selected for copying.
	body:SetScript("OnTextChanged", function(self, userInput)
		if not userInput then return end
		if dialog.fixed then
			self:SetText(dialog.fixed)
			self:HighlightText()
		end
		Clear()
	end)
	body:SetScript("OnEditFocusGained", function(self)
		if dialog.fixed then self:HighlightText() end
	end)
	dialog.scroll, dialog.body = scroll, body
end

-- Saving, deleting, exporting and importing profiles all use one dialog. `opts`:
--   title, text   what it's for
--   name          true for a box to name the profile
--   body          text for the big box (nil: no box); `fixed` (the same text) can't be changed
--   ok            the OK button's label (nil: just a Close button)
--   onOK(name, body)  returns an error message to keep the dialog open
local function ShowDialog(opts)
	if not dialog then BuildDialog() end
	if menu then menu:Hide() end
	dialog.onOK, dialog.fixed = opts.onOK, opts.fixed
	dialog.title:SetText(opts.title)
	dialog.text:SetText(opts.text)
	dialog.error:SetText("")
	local below, h = dialog.text, 0
	dialog.name:SetText("")
	dialog.name:SetShown(opts.name and true or false)
	if opts.name then
		dialog.name:ClearAllPoints()
		dialog.name:SetPoint("TOPLEFT", below, "BOTTOMLEFT", 0, -10)
		below, h = dialog.name, h + SEG_H + 10
	end
	dialog.body:SetText(opts.body or "")
	dialog.scroll:SetShown(opts.body ~= nil)
	if opts.body then
		dialog.scroll:ClearAllPoints()
		dialog.scroll:SetPoint("TOPLEFT", below, "BOTTOMLEFT", 0, -10)
		dialog.scroll:SetVerticalScroll(0)
		h = h + 130
	end
	dialog.ok:SetShown(opts.ok ~= nil)
	dialog.ok.label:SetText(opts.ok or "")
	dialog.cancel.label:SetText(opts.ok and "Cancel" or "Close")
	dialog:SetHeight(36 + dialog.text:GetStringHeight() + h + 56)
	dialog:Show()
	if opts.body then
		dialog.body:SetFocus()
	elseif opts.name then
		dialog.name:SetFocus()
	end
end

local function SaveAsDialog()
	ShowDialog({ title = "Save as a new profile",
		text = "Saves a copy of " .. FadeUI.GetProfile() .. " under a new name, and switches this character to it.",
		name = true, ok = "Save", onOK = FadeUI.NewProfile })
end

local function DeleteDialog()
	local name = FadeUI.GetProfile()
	if name == FadeUI.DEFAULT_PROFILE then return end
	ShowDialog({ title = "Delete " .. name .. "?",
		text = "This character switches to " .. FadeUI.DEFAULT_PROFILE .. ". So does any other character using "
			.. name .. ", the next time it logs in.",
		ok = "Delete", onOK = FadeUI.DeleteProfile })
end

local function ExportDialog()
	local s = FadeUI.ExportProfile()
	ShowDialog({ title = "Export " .. FadeUI.GetProfile(),
		text = "Press Ctrl+C to copy this, then share it. Anyone with FadeUI can paste it into Import to get the same settings (all but the on/off switch).",
		body = s, fixed = s })
end

local function ImportDialog()
	ShowDialog({ title = "Import a profile",
		text = "Paste a profile string below (Ctrl+V) and give the new profile a name. This character switches to it.",
		name = true, body = "", ok = "Import", onOK = FadeUI.ImportProfile })
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------

-- Shown by the Feedback / Requests button. GitHub opens the issue forms
-- (bug report, feature request).
local FEEDBACK_LINKS = {
	{ label = "Bugs and requests (GitHub):", url = "https://github.com/bstotmeister/fadeui/issues/new/choose" },
	{ label = "Comments (CurseForge):",      url = "https://www.curseforge.com/wow/addons/fadeui/comments" },
}

local function Build()
	win = CreateFrame("Frame", "FadeUIOptions", UIParent)
	win:SetSize(WIDTH, HEIGHT)
	win:SetScale(FadeUI.GetScale())
	win:SetPoint("CENTER")
	win:SetFrameStrata("DIALOG")
	win:SetToplevel(true)
	win:SetMovable(true)
	win:SetClampedToScreen(true)
	win:EnableMouse(true)
	win:RegisterForDrag("LeftButton")
	win:SetScript("OnDragStart", win.StartMoving)
	win:SetScript("OnDragStop", win.StopMovingOrSizing)
	win:SetScript("OnShow", function()
		-- A custom frame that wasn't there may be now.
		if FadeUI.CustomMissing() then FadeUI.Apply() end
		FadeUI.RefreshOptions()
	end)
	win:SetScript("OnHide", function()
		if menu then menu:Hide() end
		if dialog then dialog:Hide() end
	end)
	Fill(win, "BACKGROUND", BG, 0.97)
	Outline(win, LINE)
	tinsert(UISpecialFrames, "FadeUIOptions") -- Escape closes it

	-- Header
	local head = CreateFrame("Frame", nil, win)
	head:SetPoint("TOPLEFT", 1, -1)
	head:SetPoint("TOPRIGHT", -1, -1)
	head:SetHeight(44)
	Fill(head, "BACKGROUND", CARD)
	local rule = head:CreateTexture(nil, "ARTWORK")
	rule:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
	rule:SetHeight(2)
	rule:SetPoint("BOTTOMLEFT") rule:SetPoint("BOTTOMRIGHT")
	local icon = head:CreateTexture(nil, "ARTWORK")
	icon:SetTexture("Interface\\Icons\\INV_Misc_Eye_01")
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	icon:SetSize(24, 24)
	icon:SetPoint("LEFT", PAD - 2, 0)
	local title = Text(head, "GameFontNormalLarge", "FadeUI", { 1, 1, 1 })
	title:SetPoint("LEFT", icon, "RIGHT", 10, 1)
	local sub = Text(head, "GameFontHighlightSmall", "Choose when each part of the UI is shown", MUTED)
	sub:SetPoint("LEFT", title, "RIGHT", 12, -1)
	local close = Button(head, "X", 24, 24, function() win:Hide() end)
	close:SetPoint("RIGHT", -10, 0)

	-- Master switch
	local y = -60
	refs.master = Checkbox(win, "Hide the UI (like Alt-Z)", function(self)
		FadeUI.SetEnabled(self:GetChecked())
	end)
	refs.master:SetPoint("TOPLEFT", PAD, y)
	Tooltip(refs.master, "Hide the UI",
		"When this is off, FadeUI puts everything back exactly as Blizzard had it. Bind a key to switch it under Key Bindings > AddOns > FadeUI.")

	-- Fade times, in seconds
	refs.fade = {}
	local anchor
	for i = #FADE_BOXES, 1, -1 do
		local info = FADE_BOXES[i]
		local unit = Text(win, "GameFontHighlightSmall", "s", MUTED)
		if anchor then
			unit:SetPoint("RIGHT", anchor, "LEFT", -14, 0)
		else
			unit:SetPoint("TOPRIGHT", -PAD, y - 1)
		end
		local e = SecondsBox(win, info.field)
		e:SetPoint("RIGHT", unit, "LEFT", -3, 0)
		local label = Text(win, "GameFontHighlight", info.label .. ":")
		label:SetPoint("RIGHT", e, "LEFT", -6, 0)
		Tooltip(e, info.label, info.tip)
		refs.fade[#refs.fade + 1] = e
		anchor = label
	end

	-- Profile: the settings this character uses, and saving, deleting and sharing them
	y = y - 26
	local profileLabel = Text(win, "GameFontHighlight", "Profile:")
	profileLabel:SetPoint("TOPLEFT", PAD, y - 3)
	refs.profile = Button(win, "", PROFILE_W, SEG_H, ToggleProfileMenu)
	refs.profile:SetPoint("LEFT", profileLabel, "RIGHT", 8, 0)
	refs.profile.label:ClearAllPoints()
	refs.profile.label:SetPoint("LEFT", 8, 0)
	refs.profile.label:SetPoint("RIGHT", -22, 0)
	refs.profile.label:SetJustifyH("LEFT")
	refs.profile.label:SetWordWrap(false)
	local arrow = refs.profile:CreateTexture(nil, "ARTWORK")
	arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
	arrow:SetSize(14, 14)
	arrow:SetPoint("RIGHT", -4, -3)
	Tooltip(refs.profile, "Profile",
		"The settings this character uses. Click to switch to another.\n\nProfiles are shared by all your characters, and each character remembers which one it's on. Changes go straight into the profile in use, so they affect every character on it.")
	local prev = refs.profile
	for _, info in ipairs({
		{ "profileSave", "Save as", SaveAsDialog, "Save as a new profile",
		  "Saves a copy of this profile under a new name and switches to it, so you can change it without touching this one." },
		{ "profileDelete", "Delete", DeleteDialog, "Delete this profile",
		  "Deletes the profile this character uses, and switches to " .. FadeUI.DEFAULT_PROFILE .. ". " .. FadeUI.DEFAULT_PROFILE .. " itself can't be deleted." },
		{ "profileExport", "Export", ExportDialog, "Export",
		  "Shows this profile as a line of text you can copy and share." },
		{ "profileImport", "Import", ImportDialog, "Import",
		  "Makes a new profile from a line of text someone exported." },
	}) do
		local b = Button(win, info[2], 64, SEG_H, info[3])
		b:SetPoint("LEFT", prev, "RIGHT", prev == refs.profile and 8 or SEG_GAP, 0)
		Tooltip(b, info[4], info[5])
		refs[info[1]] = b
		prev = b
	end

	-- Range, resource and cooldown helpers: they share one icon, and each has its own time
	y = y - 26
	local SHARED = "\n\nIt stays up while you tab through targets, and hides when you cast the spell or after the seconds set next to this. With both helpers on and both problems at once: red border around a dull icon. The icon is also dull while the spell can't be cast for another reason, like Charge in combat."
	local function Helper(field, timeField, label, tip, timeTip, after)
		local c = Checkbox(win, label, function(self) FadeUI.SetHelper(field, self:GetChecked()) end)
		if after then
			c:SetPoint("LEFT", after, "RIGHT", 24, 0)
		else
			c:SetPoint("TOPLEFT", PAD, y)
		end
		Tooltip(c, label, tip .. SHARED)
		local e = SecondsBox(win, timeField)
		e:SetPoint("LEFT", c.text, "RIGHT", 10, 0)
		Tooltip(e, label .. " time", timeTip .. " 0 = until you cast the spell.")
		refs.fade[#refs.fade + 1] = e
		local unit = Text(win, "GameFontHighlightSmall", "s", MUTED)
		unit:SetPoint("LEFT", e, "RIGHT", 3, 0)
		return c, e, unit
	end
	local unit
	refs.rangeHelper, refs.rangeTime, unit = Helper("rangeHelper", "rangeTime", "Range helper",
		"When a spell fails because you're out of range, shows that spell's icon with a red border and red tint until you're close enough (green border), then it flashes.",
		"Seconds the icon stays up after a spell fails out of range, or after you change target.")
	refs.resourceHelper, refs.resourceTime, unit = Helper("resourceHelper", "resourceTime", "Resource helper",
		"When a spell fails because you're short on mana, rage, energy or another resource, shows that spell's icon dulled until you have enough, then it flashes.",
		"Seconds the icon stays up after a spell fails for lack of resource, or after you change target.", unit)
	refs.cooldownHelper, refs.cooldownTime, unit = Helper("cooldownHelper", "cooldownTime", "Cooldown helper",
		"When a spell fails because it's on cooldown, shows that spell's icon with its cooldown, as on the action bars. While this is on, the icon also shows the cooldown for the other helpers.",
		"Seconds the icon stays up after a spell fails on cooldown, or after you change target.", unit)
	refs.rangeMove = Button(win, "Move", 56, SEG_H, function()
		FadeUI.SetRangeIconUnlocked(not FadeUI.IsRangeIconUnlocked())
	end)
	refs.rangeMove:SetPoint("LEFT", unit, "RIGHT", 24, 0)
	Tooltip(refs.rangeMove, "Move the helper icon",
		"Shows the helper icon so you can drag it into place. Click Lock (or type /fui range) when you're done.")

	-- Cooldown buffer: under the Cooldown helper's seconds
	y = y - 26
	refs.cooldownBuffer = SecondsBox(win, "cooldownBuffer")
	refs.cooldownBuffer:SetPoint("TOPLEFT", refs.cooldownTime, "BOTTOMLEFT", 0, -6)
	Tooltip(refs.cooldownBuffer, "Cooldown buffer",
		"Seconds after you cast a spell that it failing on cooldown is ignored, so pressing it again straight after casting it doesn't bring up the icon. 0 = off.")
	refs.fade[#refs.fade + 1] = refs.cooldownBuffer
	local bufferLabel = Text(win, "GameFontHighlight", "Buffer:")
	bufferLabel:SetPoint("RIGHT", refs.cooldownBuffer, "LEFT", -6, 0)
	Text(win, "GameFontHighlightSmall", "s", MUTED):SetPoint("LEFT", refs.cooldownBuffer, "RIGHT", 3, 0)

	-- Minimap styles: one row for while it's shown, one for while it's hidden,
	-- each with its own map size. The buttons and sizes line up in columns.
	local MAP_TIP = "Just the map, cropped to a circle around you at your usual zoom (Map size, on the right; 100% is the whole map). No border or buttons."
	refs.minimapRows = {}
	local function MinimapRow(label, field, sizeField, when, options)
		y = y - 26
		local row = { field = field, sizeField = sizeField, buttons = {} }
		local fs = Text(win, "GameFontHighlight", label)
		fs:SetPoint("TOPLEFT", PAD, y - 3)
		for i, o in ipairs(options) do
			local b = Button(win, o[2], 52, SEG_H, function() FadeUI.SetMinimapStyle(field, o[1]) end)
			b:SetPoint("LEFT", fs, "LEFT", 150 + (i - 1) * (52 + SEG_GAP), 0)
			b.value = o[1]
			Tooltip(b, label:gsub(":$", "") .. ": " .. o[2], o[3])
			row.buttons[i] = b
		end
		local sizeLabel = Text(win, "GameFontHighlight", "Map size:")
		sizeLabel:SetPoint("LEFT", fs, "LEFT", 150 + 3 * (52 + SEG_GAP) + 16, 0)
		local smaller = Button(win, "-", 20, SEG_H, function() FadeUI.StepMinimapSize(sizeField, -1) end)
		smaller:SetPoint("LEFT", sizeLabel, "RIGHT", 8, 0)
		row.sizeText = Text(win, "GameFontHighlightSmall", "")
		row.sizeText:SetWidth(36)
		row.sizeText:SetPoint("LEFT", smaller, "RIGHT", 2, 0)
		local bigger = Button(win, "+", 20, SEG_H, function() FadeUI.StepMinimapSize(sizeField, 1) end)
		bigger:SetPoint("LEFT", row.sizeText, "RIGHT", 2, 0)
		for _, b in ipairs({ smaller, bigger }) do
			Tooltip(b, "Map size " .. when, "How much of the minimap the Map style keeps " .. when
				.. ", as a share of its normal size. 100% is the whole map.")
		end
		row.size = { sizeLabel, smaller, row.sizeText, bigger }
		row.bigger = bigger
		refs.minimapRows[#refs.minimapRows + 1] = row
	end
	MinimapRow("Minimap when shown:", "minimapShown", "minimapShownSize", "while shown", {
		{ "normal", "Normal", "Blizzard's minimap, with its border, buttons and zone text." },
		{ "map", "Map", MAP_TIP },
	})
	MinimapRow("Minimap when hidden:", "minimapHidden", "minimapHiddenSize", "while hidden", {
		{ "none", "None", "Nothing: the minimap is fully hidden." },
		{ "nodes", "Nodes", "Only what the minimap marks: herb and ore nodes, quest areas, party members and your arrow. No map behind them." },
		{ "map", "Map", MAP_TIP },
	})
	refs.minimapPing = Checkbox(win, "Click the map to ping", function(self)
		FadeUI.SetMinimapStyle("minimapPing", self:GetChecked())
	end)
	refs.minimapPing:SetPoint("LEFT", refs.minimapRows[1].bigger, "RIGHT", 24, 0)
	Tooltip(refs.minimapPing, "Click the map to ping",
		"On: clicking the minimap in the Map or Nodes style pings that spot for your group, like the normal minimap.\n\nOff: clicks go through to the world instead.\n\nEither way, hovering a node or marker shows what it is.")

	-- Status line
	y = y - 26
	refs.status = Text(win, "GameFontHighlightSmall", "", MUTED)
	refs.status:SetPoint("TOPLEFT", PAD, y)
	refs.status:SetPoint("RIGHT", -PAD, 0)
	refs.status:SetJustifyH("LEFT")

	-- Situations: a tab for each, to show and change its settings in the list.
	-- A dot marks the one in use, and a number how many elements have their own
	-- settings in it.
	y = y - 26
	local sitLabel = Text(win, "GameFontHighlight", "Situation:")
	sitLabel:SetPoint("TOPLEFT", PAD, y - 3)
	refs.tabs = {}
	local keys = { NORMAL }
	for _, sit in ipairs(FadeUI.SITUATIONS) do keys[#keys + 1] = sit.key end
	for i, key in ipairs(keys) do
		local b = Button(win, FadeUI.SituationLabel(key), 100, SEG_H, function()
			editing = key
			FadeUI.RefreshOptions()
		end)
		b:SetPoint("LEFT", i == 1 and sitLabel or refs.tabs[i - 1], "RIGHT", i == 1 and 8 or SEG_GAP, 0)
		b.key = key
		b.now = b:CreateTexture(nil, "OVERLAY")
		b.now:SetSize(5, 5)
		b.now:SetPoint("TOPRIGHT", -3, -3)
		Tooltip(b, FadeUI.SituationLabel(key), function()
			local tip = key == NORMAL
				and "Each element's usual settings: in the open world, and anywhere no situation covers, such as an arena or a delve. A situation uses them for every element you don't change in it."
				or FadeUI.SITUATIONS.byKey[key].tip .. " Elements you don't change here are the same as in Normal, shown faint."
			if key == FadeUI.GetSituation() then
				tip = tip .. (FadeUI.simSituation and "\n\n|cffffd200Simulated now|r (/fui situation)." or "\n\n|cff60ff60In use now.|r")
			end
			return tip
		end)
		refs.tabs[i] = b
	end
	refs.clearSituation = Button(win, "Clear", 56, SEG_H, function() FadeUI.ClearSituation(editing) end)
	refs.clearSituation:SetPoint("LEFT", refs.tabs[#refs.tabs], "RIGHT", 8, 0)
	Tooltip(refs.clearSituation, "Clear", function()
		return "Puts every element in " .. FadeUI.SituationLabel(editing) .. " back to the same as Normal."
	end)

	-- Column headers: click one to set every element to that mode
	-- (with room above for the "On hover" label over Stay and Show)
	y = y - 38
	local cols = CreateFrame("Frame", nil, win)
	cols:SetPoint("TOPLEFT", PAD, y)
	cols:SetPoint("RIGHT", -PAD - 8, 0)
	cols:SetHeight(18)
	refs.search = SearchBox(cols, LABEL_W - 14, 18, "Search, e.g. map", Layout)
	refs.search:SetPoint("LEFT", 2, 0)
	Tooltip(refs.search, "Search",
		"Type to filter the list by element, group or addon name. Escape clears it.")
	for i, mode in ipairs(FadeUI.MODES) do
		local h = CreateFrame("Button", nil, cols)
		h:SetSize(SEG_W, 18)
		h:SetPoint("LEFT", LABEL_W + (i - 1) * (SEG_W + SEG_GAP), 0)
		local fs = Text(h, "GameFontDisableSmall", "set all")
		fs:SetPoint("CENTER")
		h:SetScript("OnEnter", function() fs:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3]) end)
		h:SetScript("OnLeave", function() fs:SetTextColor(0.5, 0.5, 0.5) end)
		h:SetScript("OnClick", function() FadeUI.SetAll(mode.key, refs.matches, editing) end)
		Tooltip(h, "Set all: " .. mode.label, function()
			return "Set every element in the list to \"" .. mode.label .. "\""
				.. (editing ~= NORMAL and (" in " .. FadeUI.SituationLabel(editing)) or "")
				.. ". While searching, only the elements that match."
		end)
	end
	for i, info in ipairs(HOVER) do
		local h = CreateFrame("Frame", nil, cols)
		h:SetSize(HOVER_W, 18)
		h:SetPoint("LEFT", HOVER_X + (i - 1) * HOVER_W, 0)
		h:EnableMouse(true)
		Text(h, "GameFontDisableSmall", info.label):SetPoint("CENTER")
		Tooltip(h, info.title, info.tip)
	end
	local onHover = Text(cols, "GameFontDisableSmall", "On hover")
	onHover:SetPoint("BOTTOM", cols, "TOPLEFT", HOVER_X + HOVER_W, 0)
	refs.timeHeads = {}
	for i, info in ipairs(FADE_BOXES) do
		local fs = Text(cols, "GameFontDisableSmall", info.short)
		fs:SetWidth(TIME_W)
		fs:SetPoint("LEFT", TIMES_X + (i - 1) * (TIME_W + TIME_GAP), 0)
		refs.timeHeads[i] = fs
	end
	local timesTitle = Text(cols, "GameFontDisableSmall", "Fade times")
	timesTitle:SetPoint("BOTTOM", cols, "TOPLEFT", TIMES_X + (3 * TIME_W + 2 * TIME_GAP) / 2, 0)
	refs.timeHeads[#refs.timeHeads + 1] = timesTitle
	local colRule = cols:CreateTexture(nil, "ARTWORK")
	colRule:SetColorTexture(LINE[1], LINE[2], LINE[3], 1)
	colRule:SetHeight(1)
	colRule:SetPoint("TOPLEFT", cols, "BOTTOMLEFT", 0, -2)
	colRule:SetPoint("TOPRIGHT", cols, "BOTTOMRIGHT", 0, -2)

	-- Element list
	y = y - 24
	local sf, content = ScrollArea(win)
	sf:SetPoint("TOPLEFT", PAD, y)
	sf:SetPoint("BOTTOMRIGHT", -PAD - 8, 48)
	refs.scroll = sf
	refs.content = content

	for _, group in ipairs(FadeUI.GROUPS) do
		local g = { title = group.title, header = GroupHeader(content, group.title), rows = {}, group = group }
		if group.custom then
			-- Its rows are made by RefreshCustomRows.
			g.custom = true
			CustomAddLine(g.header)
			refs.customGroup = g
		else
			for _, el in ipairs(group.items) do
				g.rows[#g.rows + 1] = ElementRow(content, el)
			end
		end
		groups[#groups + 1] = g
	end
	refs.noMatch = Text(content, "GameFontDisable", "No matching elements.")
	refs.noMatch:SetPoint("TOPLEFT", 8, -10)

	-- Footer
	local foot = CreateFrame("Frame", nil, win)
	foot:SetPoint("BOTTOMLEFT", 1, 1)
	foot:SetPoint("BOTTOMRIGHT", -1, 1)
	foot:SetHeight(40)
	Fill(foot, "BACKGROUND", CARD)
	local reset = Button(foot, "Reset to defaults", 130, 22, function()
		FadeUI.ResetDefaults()
	end)
	reset:SetPoint("LEFT", PAD - 1, 0)
	Tooltip(reset, "Reset to defaults", function()
		return "Puts every setting in the profile " .. FadeUI.GetProfile() .. " back to its default. Your other profiles aren't changed."
	end)
	-- Undo and redo: back and forth through this session's changes to the profile
	refs.undo = Button(foot, "Undo", 60, 22, function() FadeUI.Undo() end)
	refs.undo:SetPoint("LEFT", reset, "RIGHT", 6, 0)
	refs.redo = Button(foot, "Redo", 60, 22, function() FadeUI.Redo() end)
	refs.redo:SetPoint("LEFT", refs.undo, "RIGHT", SEG_GAP, 0)
	Tooltip(refs.undo, "Undo",
		"Puts this profile back the way it was before your last change, one change at a time, as far back as when you logged in or reloaded. The on/off switch isn't included.")
	Tooltip(refs.redo, "Redo",
		"Makes the change you last undid again. Making a new change instead clears what you can redo.")
	refs.simCombat = Button(foot, "Simulate combat", 130, 22, function()
		FadeUI.SetSimCombat(not FadeUI.simCombat)
	end, FadeUI.MODE.combat.color)
	refs.simCombat:SetPoint("LEFT", refs.redo, "RIGHT", 8, 0)
	Tooltip(refs.simCombat, "Simulate combat",
		"Acts as if you're in combat, so you can see what each mode shows and hides. Click again (or type /fui combat) to end it, or it ends when a real fight starts.")
	refs.advanced = Checkbox(foot, "Advanced", function(self)
		FadeUI.SetAdvanced(self:GetChecked())
	end)
	refs.advanced:SetPoint("LEFT", refs.simCombat, "RIGHT", 16, 0)
	Tooltip(refs.advanced, "Advanced",
		"Shows a fade in, fade out and delay time for each element, in columns at the end of the list. Leave one empty to use the time at the top.\n\nWhile this is off, every element uses the times at the top. The ones you set are kept for when you turn it back on.")
	refs.keyHint = Text(foot, "GameFontHighlightSmall", "", MUTED)
	refs.keyHint:SetPoint("RIGHT", -PAD, 0)

	-- Size: the grip in the corner scales the whole window, keeping its top-left
	-- corner where it is. Drags are measured from where they start, so a click
	-- doesn't make it jump.
	local function ScaleTo(s, left, top)
		win:SetScale(s)
		win:ClearAllPoints()
		win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / s, top / s)
	end
	local function Corner()
		local s = win:GetScale()
		return (win:GetLeft() or 0) * s, (win:GetTop() or 0) * s
	end
	local function Cursor()
		local cx, cy = GetCursorPosition()
		local u = UIParent:GetEffectiveScale()
		return cx / u, cy / u
	end
	local grip = CreateFrame("Button", nil, foot)
	grip:SetSize(14, 14)
	grip:SetPoint("BOTTOMRIGHT", -2, 2)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	local function Drag(self)
		local cx, cy = Cursor()
		local f = math.max((cx - self.left) / math.max(1, self.x0 - self.left),
			(self.top - cy) / math.max(1, self.top - self.y0))
		ScaleTo(math.min(FadeUI.MAX_SCALE, math.max(FadeUI.MIN_SCALE, self.s0 * f)), self.left, self.top)
	end
	grip:SetScript("OnMouseDown", function(self)
		self.s0 = win:GetScale()
		self.left, self.top = Corner()
		self.x0, self.y0 = Cursor()
		self:SetScript("OnUpdate", Drag)
	end)
	grip:SetScript("OnMouseUp", function(self)
		self:SetScript("OnUpdate", nil)
		FadeUI.SetScale(win:GetScale())
	end)
	grip:SetScript("OnDoubleClick", function()
		local left, top = Corner()
		ScaleTo(1, left, top)
		FadeUI.SetScale(1)
	end)
	Tooltip(grip, "Size",
		"Drag to make the window bigger or smaller, from 75% to 150%. Double-click to go back to its usual size. Every character uses the same size.")
	refs.grip = grip

	-- Feedback links, in a strip that drops down under the header while it's
	-- open, over the settings below. Addons can't open a browser, so each link
	-- is in a box that's selected when you click it, ready to copy.
	local links = CreateFrame("Frame", nil, win)
	links:SetPoint("TOPLEFT", head, "BOTTOMLEFT")
	links:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT")
	links:SetHeight(80)
	links:SetFrameLevel(win:GetFrameLevel() + 20) -- above everything else in the window
	links:EnableMouse(true) -- clicks don't reach the settings under it
	Fill(links, "BACKGROUND", CARD)
	local linksRule = links:CreateTexture(nil, "ARTWORK")
	linksRule:SetColorTexture(LINE[1], LINE[2], LINE[3], 1)
	linksRule:SetHeight(1)
	linksRule:SetPoint("BOTTOMLEFT") linksRule:SetPoint("BOTTOMRIGHT")
	Text(links, "GameFontHighlightSmall", "Click a link and press Ctrl+C (Cmd+C on a Mac) to copy it, then paste it in your browser.", MUTED)
		:SetPoint("TOPLEFT", PAD, -9)
	local boxes = {}
	for i, link in ipairs(FEEDBACK_LINKS) do
		local top = -6 - i * 24
		Text(links, "GameFontHighlight", link.label):SetPoint("TOPLEFT", PAD, top - 3)
		local e = LinkBox(links, link.url)
		e:SetPoint("TOPLEFT", PAD + 230, top)
		e:SetPoint("RIGHT", -PAD, 0)
		e:SetScript("OnEscapePressed", function() links:Hide() end)
		boxes[i] = e
	end
	links:Hide()

	-- In the header, next to the close button: the footer is full.
	local feedback = Button(head, "Feedback / Requests", 150, 24, function()
		links:SetShown(not links:IsShown())
	end)
	feedback:SetPoint("RIGHT", close, "LEFT", -8, 0)
	Tooltip(feedback, "Feedback / Requests",
		"Where to report a bug, ask for a feature or for another addon to be supported, or leave a comment.")
	-- Opening it selects the first link, so Ctrl+C copies it straight away.
	links:SetScript("OnShow", function()
		SetActive(feedback, true)
		boxes[1]:SetFocus()
	end)
	links:SetScript("OnHide", function()
		SetActive(feedback, false)
		for _, e in ipairs(boxes) do e:ClearFocus() end
	end)
	win:HookScript("OnHide", function() links:Hide() end)

	-- Last, since it refreshes the whole window: makes the custom frame rows and
	-- lays out the list.
	FadeUI.RefreshCustomRows()
end

-------------------------------------------------------------------------------
-- Refresh
-------------------------------------------------------------------------------

function FadeUI.RefreshOptions()
	if not (win and win:IsShown()) then return end
	local db = FadeUI.GetDB()
	if not db then return end

	refs.master:SetChecked(db.enabled)
	local profile = FadeUI.GetProfile()
	local isDefault = profile == FadeUI.DEFAULT_PROFILE
	refs.profile.label:SetText(profile)
	refs.profile:SetWidth(FitWidth({ profile }, 30, PROFILE_BUTTON_MAX_W)) -- the buttons after it move along
	refs.profileDelete:SetEnabled(not isDefault)
	refs.profileDelete:SetAlpha(isDefault and 0.45 or 1)
	local undo, redo = FadeUI.HistorySize()
	refs.undo:SetEnabled(undo > 0)
	refs.undo:SetAlpha(undo > 0 and 1 or 0.45)
	refs.redo:SetEnabled(redo > 0)
	refs.redo:SetAlpha(redo > 0 and 1 or 0.45)
	refs.advanced:SetChecked(db.advanced)
	win:SetWidth(WIDTH + (db.advanced and TIMES_W or 0))
	for _, fs in ipairs(refs.timeHeads) do fs:SetShown(db.advanced) end
	for _, e in ipairs(refs.fade) do
		if not e:HasFocus() then e:SetText(("%g"):format((db[e.field] or 0) / 10)) end
	end

	-- Situation tabs: the one being edited, the one in use (orange while
	-- simulated) and how many elements have their own settings in each.
	local inUse = FadeUI.GetSituation()
	for _, b in ipairs(refs.tabs) do
		local n = 0
		for _ in pairs(db.situations[b.key] or {}) do n = n + 1 end
		b.label:SetText(FadeUI.SituationLabel(b.key) .. (n > 0 and (" (%d)"):format(n) or ""))
		SetActive(b, b.key == editing)
		b.now:SetShown(b.key == inUse)
		if FadeUI.simSituation then b.now:SetColorTexture(1, 0.6, 0.2, 1) else b.now:SetColorTexture(0.38, 1, 0.38, 1) end
	end
	local canClear = editing ~= NORMAL and db.situations[editing] ~= nil
	refs.clearSituation:SetEnabled(canClear)
	refs.clearSituation:SetAlpha(canClear and 1 or 0.45)

	-- Rows show the situation being edited. There, what an element doesn't have
	-- its own is the same as Normal: its mode faint, a grey tick, a time's hint.
	local sitTab = editing ~= NORMAL
	for _, row in ipairs(rows) do
		if not row.spare then -- spare: an unused custom frame row
			local key = row.el.key
			local own = sitTab and Own(key) or nil
			local current = FadeUI.ModeOf(key, editing)
			local missing = row.el.found == 0
			for _, b in ipairs(row.segs) do
				if sitTab and not (own and own.mode) then
					SetActive(b, false, b.mode.key == current)
				else
					SetActive(b, b.mode.key == current)
				end
				b:SetAlpha(missing and 0.45 or 1)
			end
			if row.idle then row.idle:SetAlpha(current == "active" and 1 or 0.45) end
			if row.bagsOpen then
				row.bagsOpen:SetChecked(db.bagsOpen)
				row.bagsOpen:SetAlpha((missing or current == "always") and 0.45 or 1)
			end
			if row.barsDrag then row.barsDrag:SetChecked(db.barsDrag) end
			-- They do nothing in Always mode, and Show covers Stay.
			local off = missing or current == "always"
			local showOn = FadeUI.HoverOf("hoverShow", key, editing)
			for _, c in ipairs(row.hover) do
				local m = sitTab and not (own and own[c.field] ~= nil) and MUTED or ACCENT
				c.mark:SetColorTexture(m[1], m[2], m[3], 1)
				c:SetChecked(FadeUI.HoverOf(c.field, key, editing))
				c:SetAlpha((off or (c.field == "hoverKeep" and showOn)) and 0.45 or 1)
			end
			local times = db.times[key]
			if sitTab then times = own end
			for _, e in ipairs(row.times) do
				e:SetShown(db.advanced)
				if db.advanced then
					local t = times and times[e.field]
					if not e:HasFocus() then e:SetText(t and ("%g"):format(t / 10) or "") end
					local inherited = sitTab and FadeUI.GetTime(key, e.field, NORMAL) or db[e.field] or 0
					e.hint:SetText(("%g"):format(inherited / 10))
					e:SetAlpha((missing or TimeUnused(row.el, e.field)) and 0.45 or 1)
				end
			end
			row.reset:SetShown(own ~= nil)
			if missing then
				row.label:SetText(row.el.label .. " |cff777777(not found)|r")
				row.label:SetTextColor(0.5, 0.5, 0.5)
			else
				row.label:SetText(row.el.label)
				if own then
					row.label:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
				else
					row.label:SetTextColor(0.92, 0.92, 0.92)
				end
			end
		end
	end

	local status
	if InCombatLockdown() then
		status = "|cffff9933In combat.|r Changes are saved now and applied as soon as combat ends."
	elseif FadeUI.editMode then
		status = "|cffffd200Edit Mode is open,|r so everything is shown until you close it."
	elseif not db.enabled then
		status = "FadeUI is |cffff6060off|r: your normal UI is showing. Tick the box above, or use your keybind, to turn it on."
	elseif FadeUI.simCombat then
		status = "|cffff6060Simulating combat:|r everything shows and hides as it would in a fight. Click End combat to stop."
	elseif FadeUI.simSituation then
		status = "|cffffd200Simulating " .. FadeUI.SituationLabel(FadeUI.simSituation)
			.. ":|r its settings are in use. Type |cffffff00/fui situation|r to stop."
	else
		status = "FadeUI is |cff60ff60on|r. Hidden elements can't be seen or clicked, but their keybinds still work."
	end
	refs.status:SetText(status)

	local key = GetBindingKey and GetBindingKey("FADEUI_TOGGLE")
	refs.keyHint:SetText(key and ("Toggle key: |cffffffff" .. key .. "|r")
		or "No toggle key yet: Key Bindings > AddOns > FadeUI")

	refs.rangeHelper:SetChecked(db.rangeHelper)
	refs.resourceHelper:SetChecked(db.resourceHelper)
	refs.rangeTime:SetAlpha(db.rangeHelper and 1 or 0.45)
	refs.resourceTime:SetAlpha(db.resourceHelper and 1 or 0.45)
	refs.cooldownHelper:SetChecked(db.cooldownHelper)
	refs.cooldownTime:SetAlpha(db.cooldownHelper and 1 or 0.45)
	refs.cooldownBuffer:SetAlpha(db.cooldownHelper and 1 or 0.45)
	for _, row in ipairs(refs.minimapRows) do
		for _, b in ipairs(row.buttons) do SetActive(b, db[row.field] == b.value) end
		row.sizeText:SetText(FadeUI.GetMinimapSize(row.sizeField) .. "%")
		for _, f in ipairs(row.size) do f:SetAlpha(db[row.field] == "map" and 1 or 0.45) end
	end
	refs.minimapPing:SetChecked(db.minimapPing)
	local outStyle = db.minimapShown == "map" or db.minimapHidden == "nodes" or db.minimapHidden == "map"
	refs.minimapPing:SetAlpha(outStyle and 1 or 0.45)
	local unlocked = FadeUI.IsRangeIconUnlocked()
	refs.rangeMove.label:SetText(unlocked and "Lock" or "Move")
	SetActive(refs.rangeMove, unlocked)
	refs.simCombat.label:SetText(FadeUI.simCombat and "End combat" or "Simulate combat")
	SetActive(refs.simCombat, FadeUI.simCombat)

	if refs.scroll.UpdateThumb then refs.scroll.UpdateThumb() end
end

function FadeUI_OpenOptions()
	if not win then
		Build()
		win:Hide() -- new frames start shown; start closed so the toggle below opens it
	end
	if win:IsShown() then
		win:Hide()
	else
		editing = NORMAL
		win:Show()
	end
end
