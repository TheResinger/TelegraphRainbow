-----------------------------------------------------------------------------------------------
-- TelegraphRainbow: enemy telegraphs keep changing color.
--
-- Copyright (c) 2026 TheResinger. MIT License, see LICENSE.
--
-- The client has two color sets of the player's own, Custom 1 and Custom 2, kept in console
-- variables. The addon selects Custom 2 and keeps writing new enemy colors into it. Your own
-- and your allies' telegraphs keep the colors and opacities of the set you had selected.
--
-- Whatever it changes it puts back when it is turned off, and in OnSave, which runs as the UI
-- closes and before the client writes its settings files. So your own colors stay yours.
--
--   /telerainbow              opens or closes the settings window
--   /telerainbow on | off
--   /telerainbow speed <n>    seconds for one cycle (0.5 to 10)
--   /telr                     the same command, shorter
-----------------------------------------------------------------------------------------------

require "Apollo"
require "ApolloTimer"
require "GameLib"
require "Window"

local TelegraphRainbow = {}

local knUpdateSeconds = 0.05
local knMinCycle, knMaxCycle = 0.5, 10 -- no faster: more than three flashes a second can trigger seizures

local kstrSetVar = "spell.telegraphColorSet"
local knCustom2 = 5 -- GameLib.TelegraphColorSet.Custom2
local ktSetNames = { [0] = "Default", "Deuteranopia", "Protanopia", "Tritanopia", "Custom1", "Custom2" }

-- The settings, all saved. nFill and nOutline are not there until chosen: the selected set's
-- own opacities are used till then. tTypes has a copy of ktTypeDefaults for each of ktTypes.
local ktDefaults = {
	bEnabled = true,
	nCycle = 2,           -- seconds
}
local ktTypeDefaults = {
	bOn = true,
	strStyle = "Rainbow", -- or "Two", "Random"
	nVivid = 100,         -- percent
	tColorA = { 255, 0, 0 }, -- the two colors of "Two"
	tColorB = { 0, 80, 255 },
}

-- The types of telegraph that can change, each with a style of its own, and whose colors they are.
-- The helpful ones are half a cycle ahead, so that in the same style they still differ from attacks.
local ktTypes = {
	NPC    = { strName = "creature attacks", tWho = { "EnemyNPCDetrimental" }, nAhead = 0, strOld = "bNPC" },
	Player = { strName = "player attacks", tWho = { "EnemyPlayerDetrimental" }, nAhead = 0, strOld = "bPlayer" },
	Help   = { strName = "enemy heals and buffs", tWho = { "EnemyNPCBeneficial", "EnemyPlayerBeneficial" }, nAhead = 0.5,
		strOld = "bHelp" },
}
local ktKept = { "Self", "AllyBeneficial", "AllyDetrimental", "EnemyHarmlessDetrimental" }

-- The colors of the built-in sets, which have no console variables (0 Default to 3 Tritanopia).
-- They color an enemy's telegraph alike whether a player or a creature cast it.
local function BuiltIn(tEnemyHarm, tEnemyHelp, tAllyHarm, tAllyHelp, tSelf)
	return {
		EnemyNPCDetrimental = tEnemyHarm, EnemyPlayerDetrimental = tEnemyHarm,
		EnemyNPCBeneficial = tEnemyHelp, EnemyPlayerBeneficial = tEnemyHelp,
		AllyDetrimental = tAllyHarm, AllyBeneficial = tAllyHelp,
		Self = tSelf, EnemyHarmlessDetrimental = { 168, 128, 128 },
	}
end
local ktBuiltIn = {
	[0] = BuiltIn({ 255, 44, 25 }, { 230, 56, 255 }, { 255, 152, 43 }, { 52, 216, 0 }, { 22, 209, 255 }),
	[1] = BuiltIn({ 255, 129, 0 }, { 220, 0, 85 }, { 0, 170, 114 }, { 128, 232, 0 }, { 59, 20, 175 }),
	[2] = BuiltIn({ 255, 211, 0 }, { 0, 158, 142 }, { 0, 179, 88 }, { 255, 0, 0 }, { 44, 23, 177 }),
	[3] = BuiltIn({ 255, 0, 0 }, { 255, 144, 0 }, { 255, 225, 0 }, { 0, 160, 138 }, { 76, 16, 174 }),
}

local ktChannels = { "R", "G", "B" }
local ktOpacityParts = { "12", "34", "56", "78" }
local kstrAttackPart = "34" -- the opacity of enemies' harmful telegraphs, and of nothing else

local function ColorVar(nCustom, strWho, strChannel)
	return "spell.custom" .. nCustom .. strWho .. "TelegraphColor" .. strChannel
end

local function OpacityVar(strKind, nSet, strPart)
	return "spell." .. strKind .. "Opacity" .. ktSetNames[nSet] .. "_" .. strPart
end

local function Clamp(n, nMin, nMax)
	return math.max(nMin, math.min(nMax, n))
end

local function Round(n)
	return math.floor(n + 0.5)
end

-- nHue in 0..1, nVivid in percent (0 is white). Returns { r, g, b } in 0..255.
local function HueToRGB(nHue, nVivid)
	local function Channel(nOffset)
		local n = Clamp(math.abs(((nHue + nOffset) % 1) * 6 - 3) - 1, 0, 1)
		return Round((1 - (1 - n) * nVivid / 100) * 255)
	end
	return { Channel(0), Channel(2 / 3), Channel(1 / 3) }
end

local function Blend(tFrom, tTo, n)
	local tColor = {}
	for i = 1, 3 do
		tColor[i] = Round(tFrom[i] + (tTo[i] - tFrom[i]) * n)
	end
	return tColor
end

local function ToHex(tColor)
	return string.format("ff%02x%02x%02x", tColor[1], tColor[2], tColor[3])
end

local function Refresh()
	-- The client reads the custom colors again only when told to.
	GameLib.RefreshCustomTelegraphColors()
end

local function ToApolloColor(tColor)
	return ApolloColor.new(tColor[1] / 255, tColor[2] / 255, tColor[3] / 255)
end

-- A copy, with a copy of each color in it.
local function Copy(tFrom)
	local tCopy = {}
	for strKey, value in pairs(tFrom) do
		tCopy[strKey] = type(value) == "table" and { value[1], value[2], value[3] } or value
	end
	return tCopy
end

local function Defaults()
	local tSettings = Copy(ktDefaults)
	tSettings.tTypes = {}
	for strType in pairs(ktTypes) do
		tSettings.tTypes[strType] = Copy(ktTypeDefaults)
	end
	return tSettings
end

-- Takes over the saved values that are of the kind the defaults are.
local function Take(tInto, tDefaults, tSaved)
	for strKey, default in pairs(tDefaults) do
		local value = tSaved[strKey]
		if type(default) == "table" then
			if type(value) == "table" and tonumber(value[1]) and tonumber(value[2]) and tonumber(value[3]) then
				tInto[strKey] = { value[1], value[2], value[3] }
			end
		elseif type(value) == type(default) then
			tInto[strKey] = value
		end
	end
end

-----------------------------------------------------------------------------------------------
-- Life of the addon
-----------------------------------------------------------------------------------------------

function TelegraphRainbow:new(o)
	o = o or {}
	setmetatable(o, self)
	self.__index = self
	o.tSettings = Defaults()
	o.nPhase = 0                       -- how far into the cycle, 0..1
	o.nRandomFrom, o.nRandomTo = 0, 0.4 -- the hues "Random" is between
	o.strType = "NPC"                  -- the type the window shows the settings of
	o.tOriginal = nil                  -- the variables as they were, while running
	return o
end

function TelegraphRainbow:Init()
	Apollo.RegisterAddon(self, true, "Telegraph Rainbow", {})
end

function TelegraphRainbow:OnLoad()
	-- Here, as a file is looked for in the folder of the addon that is running.
	self.xmlDoc = XmlDoc.CreateFromFile("TelegraphRainbow.xml")
	Apollo.RegisterSlashCommand("telerainbow", "OnSlashCommand", self)
	Apollo.RegisterSlashCommand("telr", "OnSlashCommand", self)
	Apollo.RegisterEventHandler("InterfaceMenuListHasLoaded", "OnInterfaceMenuListHasLoaded", self)
	Apollo.RegisterEventHandler("TelegraphRainbow_Toggle", "ToggleSettings", self)
	-- The first tick comes after OnRestore, so the saved settings are known by then.
	self.timerUpdate = ApolloTimer.Create(knUpdateSeconds, true, "OnUpdate", self)
end

function TelegraphRainbow:OnInterfaceMenuListHasLoaded()
	Event_FireGenericEvent("InterfaceMenuList_NewAddOn", "Telegraph Rainbow", { "TelegraphRainbow_Toggle", "", "" })
end

-- The Configure button of the addon list.
function TelegraphRainbow:OnConfigure()
	self:OpenSettings()
end

function TelegraphRainbow:OnSave(eLevel)
	-- The UI is closing: hand the player's own colors back before the client saves its settings.
	self.bClosing = true
	self:Stop()
	if eLevel ~= GameLib.CodeEnumAddonSaveLevel.General then
		return nil
	end
	self:KeepWindowPlace()
	local tData = { tPlace = self.tPlace }
	for strKey, value in pairs(self.tSettings) do
		tData[strKey] = value
	end
	return tData
end

function TelegraphRainbow:OnRestore(eLevel, tData)
	if eLevel ~= GameLib.CodeEnumAddonSaveLevel.General or type(tData) ~= "table" then
		return
	end
	local tSettings = self.tSettings
	Take(tSettings, ktDefaults, tData)
	for strType, tType in pairs(ktTypes) do
		local tOf = tSettings.tTypes[strType]
		if type(tData.tTypes) == "table" then
			if type(tData.tTypes[strType]) == "table" then
				Take(tOf, ktTypeDefaults, tData.tTypes[strType])
			end
		else
			-- Saved before 1.3, when all types shared one style.
			Take(tOf, ktTypeDefaults, tData)
			if type(tData[tType.strOld]) == "boolean" then
				tOf.bOn = tData[tType.strOld]
			end
		end
		if tOf.strStyle ~= "Two" and tOf.strStyle ~= "Random" then
			tOf.strStyle = "Rainbow"
		end
		tOf.nVivid = Clamp(tOf.nVivid, 0, 100)
	end
	for _, strKey in ipairs({ "nFill", "nOutline" }) do
		if type(tData[strKey]) == "number" then
			tSettings[strKey] = Clamp(tData[strKey], 0, 100)
		end
	end
	tSettings.nCycle = Clamp(tSettings.nCycle, knMinCycle, knMaxCycle)
	if type(tData.tPlace) == "table" and tonumber(tData.tPlace.nLeft) and tonumber(tData.tPlace.nTop) then
		self.tPlace = tData.tPlace
	end
end

-----------------------------------------------------------------------------------------------
-- The colors
-----------------------------------------------------------------------------------------------

-- Sets a variable, keeping what it was the first time.
function TelegraphRainbow:Borrow(strVar, value)
	if self.tOriginal[strVar] == nil then
		self.tOriginal[strVar] = Apollo.GetConsoleVariable(strVar)
	end
	Apollo.SetConsoleVariable(strVar, value)
end

-- The colors of a set, by who they are of.
function TelegraphRainbow:SetColors(nSet)
	if ktBuiltIn[nSet] then
		return ktBuiltIn[nSet]
	end
	local tColors = {}
	for strWho in pairs(ktBuiltIn[0]) do
		tColors[strWho] = {}
		for nChannel, strChannel in ipairs(ktChannels) do
			tColors[strWho][nChannel] = Apollo.GetConsoleVariable(ColorVar(nSet - 3, strWho, strChannel))
		end
	end
	return tColors
end

function TelegraphRainbow:Start()
	local nSet = Apollo.GetConsoleVariable(kstrSetVar)
	self.tOriginal = {}

	-- The colors and opacities of the selected set, for all that does not change.
	self.tBase = self:SetColors(nSet)
	for _, strWho in ipairs(ktKept) do
		self:SetColor(strWho, self.tBase[strWho])
	end
	self.tBaseOpacity = {}
	for _, strKind in ipairs({ "fill", "outline" }) do
		self.tBaseOpacity[strKind] = Apollo.GetConsoleVariable(OpacityVar(strKind, nSet, kstrAttackPart))
		for _, strPart in ipairs(ktOpacityParts) do
			self:Borrow(OpacityVar(strKind, knCustom2, strPart),
				Apollo.GetConsoleVariable(OpacityVar(strKind, nSet, strPart)))
		end
	end

	self:ApplyOpacity()
	self:Paint()
	self:Borrow(kstrSetVar, knCustom2)
	Refresh()
end

-- Puts everything back. bKeepSet leaves the selected set alone, for when the player has just chosen one.
function TelegraphRainbow:Stop(bKeepSet)
	if not self.tOriginal then
		return
	end
	for strVar, value in pairs(self.tOriginal) do
		if not (bKeepSet and strVar == kstrSetVar) then
			Apollo.SetConsoleVariable(strVar, value)
		end
	end
	self.tOriginal = nil
	Refresh()
end

function TelegraphRainbow:SetColor(strWho, tColor)
	for nChannel, strChannel in ipairs(ktChannels) do
		self:Borrow(ColorVar(2, strWho, strChannel), tColor[nChannel])
	end
end

function TelegraphRainbow:ApplyOpacity()
	if self.tOriginal then
		self:Borrow(OpacityVar("fill", knCustom2, kstrAttackPart), self.tSettings.nFill or self.tBaseOpacity.fill)
		self:Borrow(OpacityVar("outline", knCustom2, kstrAttackPart), self.tSettings.nOutline or self.tBaseOpacity.outline)
	end
end

-- The color of a type of telegraph at a point of the cycle (0..1).
function TelegraphRainbow:ColorAt(nPhase, strType)
	local tOf = self.tSettings.tTypes[strType]
	local nAhead = ktTypes[strType].nAhead
	if tOf.strStyle == "Two" then
		return Blend(tOf.tColorA, tOf.tColorB, 0.5 - 0.5 * math.cos((nPhase + nAhead) * 2 * math.pi))
	end
	local nHue = nPhase
	if tOf.strStyle == "Random" then
		-- The shorter way around the wheel.
		local nWay = (self.nRandomTo - self.nRandomFrom + 0.5) % 1 - 0.5
		nHue = self.nRandomFrom + nWay * nPhase
	end
	return HueToRGB((nHue + nAhead) % 1, tOf.nVivid)
end

function TelegraphRainbow:Paint()
	for strType, tType in pairs(ktTypes) do
		local tColor = self.tSettings.tTypes[strType].bOn and self:ColorAt(self.nPhase, strType)
		for _, strWho in ipairs(tType.tWho) do
			self:SetColor(strWho, tColor or self.tBase[strWho])
		end
	end
end

function TelegraphRainbow:Advance()
	self.nPhase = self.nPhase + knUpdateSeconds / self.tSettings.nCycle
	if self.nPhase >= 1 then
		self.nPhase = self.nPhase - 1
		-- Far enough from the last one to be seen as another color.
		self.nRandomFrom = self.nRandomTo
		self.nRandomTo = (self.nRandomFrom + 0.2 + math.random() * 0.6) % 1
		self:ShowStrips()
	end
end

function TelegraphRainbow:OnUpdate()
	if self.bClosing then
		return
	end
	self:Advance()
	if self.tSettings.bEnabled then
		if not self.tOriginal then
			self:Start()
		elseif Apollo.GetConsoleVariable(kstrSetVar) ~= knCustom2 then
			-- Another set was picked in the Options screen: that choice wins.
			self.tSettings.bEnabled = false
			self:Stop(true)
			self:ShowSettings()
			Print("TelegraphRainbow: off, you picked another color set. /telerainbow on turns it back on.")
		else
			self:Paint()
			Refresh()
		end
	end
	if self.wndSettings then
		self:ShowPreview()
	end
end

function TelegraphRainbow:SetEnabled(bEnabled)
	self.tSettings.bEnabled = bEnabled
	if not bEnabled then
		self:Stop()
	end
	self:ShowSettings()
end

-----------------------------------------------------------------------------------------------
-- The settings window
-----------------------------------------------------------------------------------------------

local knSegments = 48 -- of a preview strip
local knHeight, knHeightTwo = 384, 520 -- the window's, and with the color pickers

local ktTabs = { StyleRainbow = "Rainbow", StyleTwo = "Two", StyleRandom = "Random" }
local ktRows = { WhichNPC = "NPC", WhichPlayer = "Player", WhichHelp = "Help" }
local ktStrips = { PreviewNPC = "NPC", PreviewPlayer = "Player", PreviewHelp = "Help" }
local ktSliders = {
	SpeedRow   = { strSetting = "nCycle", nMin = knMinCycle, nMax = knMaxCycle, nStep = 0.25, strUnit = " s" },
	VividRow   = { strSetting = "nVivid", bOfType = true, nMin = 0, nMax = 100, nStep = 5, strUnit = "%" },
	FillRow    = { strSetting = "nFill", nMin = 0, nMax = 100, nStep = 5, strUnit = "%", strOpacity = "fill" },
	OutlineRow = { strSetting = "nOutline", nMin = 0, nMax = 100, nStep = 5, strUnit = "%", strOpacity = "outline" },
}
local ktPickers = { ColorA = "tColorA", ColorB = "tColorB" }

local ktColors = {
	strRow = "ff12151b", strHover = "ff222833", strPicked = "ff2a2416", strChip = "ff171b22", strOnChip = "ff3a2f14",
	strGold = "ffffc83d", strWhite = "ffe6e9ee", strGrey = "ff8b94a1", strBlue = "ff4aa3ff", strGreen = "ff4fd67f",
	strSwitchOn = "ff2f9e58", strSwitchOff = "ff2a303a",
	strPill = "ff1c2129", strChangedPill = "ff173a25",
}

function TelegraphRainbow:ToggleSettings()
	if self.wndSettings then
		self:CloseSettings()
	else
		self:OpenSettings()
	end
end

function TelegraphRainbow:OpenSettings()
	if self.wndSettings then
		self.wndSettings:ToFront()
		return
	end
	local wnd = Apollo.LoadForm(self.xmlDoc, "SettingsForm", nil, self)
	if not wnd then
		Print("TelegraphRainbow: the settings window did not load.")
		return
	end
	self.wndSettings = wnd
	if self.tPlace then
		local nLeft, nTop, nRight, nBottom = wnd:GetAnchorOffsets()
		wnd:SetAnchorOffsets(self.tPlace.nLeft, self.tPlace.nTop,
			self.tPlace.nLeft + nRight - nLeft, self.tPlace.nTop + nBottom - nTop)
	end

	for strPicker, strSetting in pairs(ktPickers) do
		wnd:FindChild(strPicker):SetData(strSetting)
	end
	self.tStrips = {}
	for strStrip in pairs(ktStrips) do
		local wndSegments = wnd:FindChild(strStrip):FindChild("Segments")
		self.tStrips[strStrip] = {}
		for i = 1, knSegments do
			local wndSegment = Apollo.LoadForm(self.xmlDoc, "StripSegment", wndSegments, self)
			wndSegment:SetAnchorPoints((i - 1) / knSegments, 0, i / knSegments, 1)
			self.tStrips[strStrip][i] = wndSegment
		end
	end

	self:ShowSettings()
	self:ShowPreview()
	wnd:Show(true)
	wnd:ToFront()
end

function TelegraphRainbow:KeepWindowPlace()
	if self.wndSettings then
		local nLeft, nTop = self.wndSettings:GetAnchorOffsets()
		self.tPlace = { nLeft = nLeft, nTop = nTop }
	end
end

function TelegraphRainbow:CloseSettings()
	self:KeepWindowPlace()
	local wnd = self.wndSettings
	self.wndSettings, self.tStrips, self.wndDragged = nil, nil, nil
	if wnd then
		wnd:Destroy()
	end
end

-- The settings a slider changes: those of the type picked in the list, or those of all.
function TelegraphRainbow:SettingsOf(tSlider)
	return tSlider.bOfType and self.tSettings.tTypes[self.strType] or self.tSettings
end

-- A slider's value: an opacity not chosen yet is the selected color set's.
function TelegraphRainbow:SliderValue(tSlider)
	local nValue = self:SettingsOf(tSlider)[tSlider.strSetting]
	if nValue == nil then
		nValue = self.tOriginal and self.tBaseOpacity[tSlider.strOpacity]
			or Apollo.GetConsoleVariable(OpacityVar(tSlider.strOpacity, Apollo.GetConsoleVariable(kstrSetVar), kstrAttackPart))
	end
	return nValue
end

-- Brings the window in step with the settings, but for the color picker wndChanged, which the
-- player is dragging.
function TelegraphRainbow:ShowSettings(wndChanged)
	local wnd = self.wndSettings
	if not wnd then
		return
	end
	local tSettings, tOf = self.tSettings, self.tSettings.tTypes[self.strType]
	self.bShowing = true -- what the pickers tell of while they are set is not the player's doing

	local wndEnabled = wnd:FindChild("EnabledBtn")
	wndEnabled:SetText(tSettings.bEnabled and "Enabled" or "Disabled")
	wndEnabled:SetTextColor(tSettings.bEnabled and ktColors.strGold or ktColors.strGrey)
	wndEnabled:SetBGColor(tSettings.bEnabled and ktColors.strOnChip or ktColors.strChip)

	for strTab, strStyle in pairs(ktTabs) do
		local bActive = tOf.strStyle == strStyle
		wnd:FindChild(strTab):SetTextColor(bActive and ktColors.strWhite or ktColors.strGrey)
		wnd:FindChild(strTab):FindChild("Underline"):Show(bActive)
	end

	for strRow, strType in pairs(ktRows) do
		local wndRow = wnd:FindChild(strRow)
		local bOn = tSettings.tTypes[strType].bOn
		wndRow:FindChild("Active"):Show(strType == self.strType)
		wndRow:SetBGColor(self:RowColor(strRow))
		wndRow:FindChild("Label"):SetTextColor(bOn and ktColors.strBlue or ktColors.strGrey)
		wndRow:FindChild("Switch"):SetBGColor(bOn and ktColors.strSwitchOn or ktColors.strSwitchOff)
		local wndKnob = wndRow:FindChild("Knob")
		wndKnob:SetBGColor(bOn and ktColors.strWhite or ktColors.strGrey)
		wndKnob:SetAnchorPoints(bOn and 1 or 0, 0, bOn and 1 or 0, 1)
		wndKnob:SetAnchorOffsets(bOn and -13 or 2, 2, bOn and -2 or 13, -2)
	end
	wnd:FindChild("Editing"):SetText("Style of " .. ktTypes[self.strType].strName)
	wnd:FindChild("ColorHead"):FindChild("Sub"):SetText("of " .. ktTypes[self.strType].strName)

	for strRow, tSlider in pairs(ktSliders) do
		local wndRow = wnd:FindChild(strRow)
		local nValue = self:SliderValue(tSlider)
		local nPart = (nValue - tSlider.nMin) / (tSlider.nMax - tSlider.nMin)
		wndRow:FindChild("Filled"):SetAnchorPoints(0, 0, nPart, 0)
		wndRow:FindChild("Thumb"):SetAnchorPoints(nPart, 0, nPart, 0)
		-- Green where it is no longer what it was to begin with.
		local bChanged = self:SettingsOf(tSlider)[tSlider.strSetting]
			~= (tSlider.bOfType and ktTypeDefaults or ktDefaults)[tSlider.strSetting]
		local wndValue = wndRow:FindChild("Value")
		wndValue:SetText(nValue .. tSlider.strUnit)
		wndValue:SetTextColor(bChanged and ktColors.strGreen or ktColors.strWhite)
		wndValue:SetBGColor(bChanged and ktColors.strChangedPill or ktColors.strPill)
	end

	local bTwo = tOf.strStyle == "Two"
	wnd:FindChild("VividRow"):Show(not bTwo)
	for strPicker, strSetting in pairs(ktPickers) do
		local wndPicker = wnd:FindChild(strPicker)
		local wndBox = wnd:FindChild(strPicker .. "Box")
		wndBox:Show(bTwo)
		wndBox:FindChild("Swatch"):SetBGColor(ToHex(tOf[strSetting]))
		if wndPicker ~= wndChanged then
			wndPicker:SetColor(ToApolloColor(tOf[strSetting]))
		end
	end
	local nLeft, nTop, nRight, nBottom = wnd:GetAnchorOffsets()
	local nNewBottom = nTop + (bTwo and knHeightTwo or knHeight)
	if nBottom ~= nNewBottom then
		wnd:SetAnchorOffsets(nLeft, nTop, nRight, nNewBottom)
	end

	self.bShowing = false
	self:ShowStrips()
end

-- The colors of a type that is off, or of all while the addon is: those of the selected set.
function TelegraphRainbow:BaseColor(strType)
	local tBase = self.tOriginal and self.tBase or self:SetColors(Apollo.GetConsoleVariable(kstrSetVar))
	return tBase[ktTypes[strType].tWho[1]]
end

-- The whole cycle, a color to each segment.
function TelegraphRainbow:ShowStrips()
	if not self.tStrips then
		return
	end
	for strStrip, tSegments in pairs(self.tStrips) do
		local strType = ktStrips[strStrip]
		local tBase = not self.tSettings.tTypes[strType].bOn and self:BaseColor(strType)
		for i, wndSegment in ipairs(tSegments) do
			wndSegment:SetBGColor(ToHex(tBase or self:ColorAt((i - 0.5) / knSegments, strType)))
		end
	end
end

-- What moves: the markers, the swatches of the list and the icon.
function TelegraphRainbow:ShowPreview()
	local wnd = self.wndSettings
	for strStrip in pairs(self.tStrips) do
		wnd:FindChild(strStrip):FindChild("Marker"):SetAnchorPoints(self.nPhase, 0, self.nPhase, 1)
	end
	for strRow, strType in pairs(ktRows) do
		local bChanges = self.tSettings.bEnabled and self.tSettings.tTypes[strType].bOn
		wnd:FindChild(strRow):FindChild("Swatch"):SetBGColor(
			ToHex(bChanges and self:ColorAt(self.nPhase, strType) or self:BaseColor(strType)))
	end
	for i = 1, 3 do
		wnd:FindChild("Icon" .. i):SetBGColor(ToHex(self:ColorAt((self.nPhase + (i - 1) / 6) % 1, self.strType)))
	end
end

function TelegraphRainbow:OnCloseBtn()
	self:CloseSettings()
	return true
end

-- Escape closes the window without asking the addon.
function TelegraphRainbow:OnSettingsClosed(wndHandler, wndControl)
	if wndHandler == wndControl then
		self:CloseSettings()
	end
end

function TelegraphRainbow:OnEnabledBtn()
	self:SetEnabled(not self.tSettings.bEnabled)
	return true -- so that the press does not also drag the window; the same below
end

function TelegraphRainbow:OnDefaultsBtn()
	self.tSettings = Defaults()
	self:ApplyOpacity()
	self:ShowSettings()
	return true
end

function TelegraphRainbow:OnStyleTab(wndHandler)
	self.tSettings.tTypes[self.strType].strStyle = ktTabs[wndHandler:GetName()]
	self:ShowSettings()
	return true
end

-- A row of the list picks the type whose style the window shows, and its switch turns that type on or off.
function TelegraphRainbow:OnWhichRow(wndHandler)
	self.strType = ktRows[wndHandler:GetName()]
	self:ShowSettings()
	return true
end

function TelegraphRainbow:OnWhichSwitch(wndHandler)
	local tOf = self.tSettings.tTypes[ktRows[wndHandler:GetParent():GetName()]]
	tOf.bOn = not tOf.bOn
	self:ShowSettings()
	return true
end

-- Gives the other types the style and colors of the one picked; whether they are on stays.
function TelegraphRainbow:OnToAllBtn()
	local tTypes = self.tSettings.tTypes
	for strType, tOf in pairs(tTypes) do
		if strType ~= self.strType then
			tTypes[strType] = Copy(tTypes[self.strType])
			tTypes[strType].bOn = tOf.bOn
		end
	end
	self:ShowSettings()
	return true
end

function TelegraphRainbow:RowColor(strRow)
	return ktRows[strRow] == self.strType and ktColors.strPicked or ktColors.strRow
end

function TelegraphRainbow:OnHoverIn(wndHandler, wndControl)
	if wndHandler == wndControl then
		wndHandler:SetBGColor(ktColors.strHover)
	end
end

function TelegraphRainbow:OnHoverOut(wndHandler, wndControl)
	if wndHandler ~= wndControl then
		return
	end
	local strName = wndHandler:GetName()
	if ktRows[strName] then
		wndHandler:SetBGColor(self:RowColor(strName))
	else
		wndHandler:SetBGColor(strName == "EnabledBtn" and self.tSettings.bEnabled and ktColors.strOnChip or ktColors.strChip)
	end
end

-- The sliders: press or drag on the track, or turn the wheel over it.
function TelegraphRainbow:SetSlider(wndTrack, nValue)
	local tSlider = ktSliders[wndTrack:GetParent():GetName()]
	nValue = Clamp(Round(nValue / tSlider.nStep) * tSlider.nStep, tSlider.nMin, tSlider.nMax)
	if nValue ~= self:SliderValue(tSlider) then
		self:SettingsOf(tSlider)[tSlider.strSetting] = nValue
		self:ApplyOpacity()
		self:ShowSettings()
	end
end

function TelegraphRainbow:SlideToMouse()
	local tSlider = ktSliders[self.wndDragged:GetParent():GetName()]
	local nPart = Clamp(self.wndDragged:GetMouse().x / math.max(1, self.wndDragged:GetWidth()), 0, 1)
	self:SetSlider(self.wndDragged, tSlider.nMin + nPart * (tSlider.nMax - tSlider.nMin))
end

function TelegraphRainbow:OnTrackDown(wndHandler, wndControl, eMouseButton)
	if eMouseButton == GameLib.CodeEnumInputMouse.Left then
		self.wndDragged = wndHandler
		self.wndSettings:FindChild("DragCatcher"):Show(true)
		self:SlideToMouse()
	end
	return true
end

function TelegraphRainbow:OnTrackMove()
	if self.wndDragged then
		self:SlideToMouse()
	end
end

function TelegraphRainbow:OnTrackUp()
	self.wndDragged = nil
	if self.wndSettings then
		self.wndSettings:FindChild("DragCatcher"):Show(false)
	end
	return true
end

function TelegraphRainbow:OnTrackWheel(wndHandler, wndControl, nX, nY, fAmount)
	local tSlider = ktSliders[wndHandler:GetParent():GetName()]
	self:SetSlider(wndHandler, self:SliderValue(tSlider) + (fAmount > 0 and 1 or -1) * tSlider.nStep)
	return true
end

-- Picking a color also picks the style that uses it.
function TelegraphRainbow:OnColorChanged(wndHandler, wndControl, crNewColor)
	if self.bShowing then
		return
	end
	local tOf, strSetting = self.tSettings.tTypes[self.strType], wndControl:GetData()
	local tNew, tOld = { Round(crNewColor.r * 255), Round(crNewColor.g * 255), Round(crNewColor.b * 255) }, tOf[strSetting]
	if math.max(math.abs(tNew[1] - tOld[1]), math.abs(tNew[2] - tOld[2]), math.abs(tNew[3] - tOld[3])) <= 1 then
		return -- the picker telling of the color it was given
	end
	tOf[strSetting] = tNew
	tOf.strStyle = "Two"
	self:ShowSettings(wndControl)
end

-----------------------------------------------------------------------------------------------
-- /telerainbow and /telr
-----------------------------------------------------------------------------------------------

function TelegraphRainbow:OnSlashCommand(strCommand, strArgs)
	local strVerb, strValue = string.match(string.lower(strArgs or ""), "^%s*(%S*)%s*(%S*)")

	if strVerb == "" then
		self:ToggleSettings()
	elseif strVerb == "on" or strVerb == "off" then
		self:SetEnabled(strVerb == "on")
		Print("TelegraphRainbow: " .. strVerb)
	elseif strVerb == "speed" and tonumber(strValue) then
		self.tSettings.nCycle = Clamp(tonumber(strValue), knMinCycle, knMaxCycle)
		self:ShowSettings()
		Print("TelegraphRainbow: one cycle now takes " .. self.tSettings.nCycle .. " s.")
	elseif strVerb == "speed" then
		Print("TelegraphRainbow: one cycle takes " .. self.tSettings.nCycle .. " s. /telr speed <"
			.. knMinCycle .. "-" .. knMaxCycle .. "> changes it.")
	else
		Print("TelegraphRainbow: /telerainbow or /telr opens the settings. Also: on, off, speed <seconds>")
	end
end

local TelegraphRainbowInst = TelegraphRainbow:new()
TelegraphRainbowInst:Init()
