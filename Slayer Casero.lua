-- Nombre del script: Maestro de el Pensamiento
-- Categoría: Player (Solo CD Dash & Block + Siempre de Día sin Niebla/Fog + Kill Aura + Inf Stamina + Inf Jump + Velocidad Caballo + Botón Flotante)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer

-- ============================================================================
-- 1. UTILIDADES Y REFERENCIAS DE MÓDULOS
-- ============================================================================
local function safeRequire(inst)
	if not inst then
		return nil
	end
	local ok, res = pcall(require, inst)
	return ok and res or nil
end

local cam = ReplicatedStorage:FindFirstChild("CAM")
local globalFolder = cam and cam:FindFirstChild("Global")
local subsetsGameplay = globalFolder
	and globalFolder:FindFirstChild("Subsets")
	and globalFolder.Subsets:FindFirstChild("Gameplay")

local PlayerProfile = safeRequire(globalFolder and globalFolder:FindFirstChild("PlayerProfile"))
local Skill_Info = safeRequire(
	globalFolder
		and globalFolder:FindFirstChild("PlayerProfile")
		and globalFolder.PlayerProfile:FindFirstChild("Skill_Info")
)
local manage_cd = safeRequire(subsetsGameplay and subsetsGameplay:FindFirstChild("manage_cd"))
local Utility = safeRequire(globalFolder and globalFolder:FindFirstChild("Utility"))

-- ============================================================================
-- 2. LÓGICA DE COOLDOWN EN 0 (SOLO DASH Y BLOCKING)
-- ============================================================================
local CdEnabled = false
local shcConnection = nil
local TARGET_SKILLS = {
	Dash = true,
	Blocking = true,
	Block = true,
}

local function isDashOrBlockName(name)
	if type(name) ~= "string" then
		return false
	end
	if TARGET_SKILLS[name] then
		return true
	end
	local low = string.lower(name)
	return string.find(low, "dash", 1, true) ~= nil or string.find(low, "block", 1, true) ~= nil
end

local savedCooldowns = {
	profile = {},
	skillInfo = {},
	origSetSkillCd = nil,
}

local function captureAndSetCooldowns(enable)
	local profileDict = (type(PlayerProfile) == "table" and type(PlayerProfile.skill_info) == "table")
		and PlayerProfile.skill_info
		or nil
	local infoDict = (type(Skill_Info) == "table") and Skill_Info or nil

	if enable then
		if profileDict then
			for k, v in pairs(profileDict) do
				if type(v) == "table" and type(v.Cooldown) == "number" and isDashOrBlockName(k) then
					if savedCooldowns.profile[k] == nil then
						savedCooldowns.profile[k] = v.Cooldown
					end
					pcall(function()
						v.Cooldown = 0
					end)
				end
			end
		end
		if infoDict then
			for k, v in pairs(infoDict) do
				if type(v) == "table" and type(v.Cooldown) == "number" and isDashOrBlockName(k) then
					if savedCooldowns.skillInfo[k] == nil then
						savedCooldowns.skillInfo[k] = v.Cooldown
					end
					pcall(function()
						v.Cooldown = 0
					end)
				end
			end
		end
	else
		if profileDict then
			for k, origVal in pairs(savedCooldowns.profile) do
				local entry = profileDict[k]
				if type(entry) == "table" then
					pcall(function()
						entry.Cooldown = origVal
					end)
				end
			end
		end
		if infoDict then
			for k, origVal in pairs(savedCooldowns.skillInfo) do
				local entry = infoDict[k]
				if type(entry) == "table" then
					pcall(function()
						entry.Cooldown = origVal
					end)
				end
			end
		end
		table.clear(savedCooldowns.profile)
		table.clear(savedCooldowns.skillInfo)
	end
end

if type(manage_cd) == "table" and type(manage_cd.set_skill_cd) == "function" then
	savedCooldowns.origSetSkillCd = manage_cd.set_skill_cd
	manage_cd.set_skill_cd = function(player, skillName, duration, ...)
		if CdEnabled and isDashOrBlockName(skillName) then
			return savedCooldowns.origSetSkillCd(player, skillName, 0, ...)
		end
		return savedCooldowns.origSetSkillCd(player, skillName, duration, ...)
	end
end

local function zeroDashBlockShc(character)
	if not character or not CdEnabled then
		return
	end
	local shc = character:FindFirstChild("SHC")
	if not shc then
		return
	end

	for _, child in ipairs(shc:GetChildren()) do
		if child:IsA("NumberValue") and isDashOrBlockName(child.Name) then
			child.Value = 0
			child:SetAttribute("Started", 0)
		end
	end

	if not shcConnection then
		shcConnection = shc.ChildAdded:Connect(function(child)
			if CdEnabled and child:IsA("NumberValue") and isDashOrBlockName(child.Name) then
				task.defer(function()
					if child and child.Parent and CdEnabled then
						child.Value = 0
						child:SetAttribute("Started", 0)
					end
				end)
			end
		end)
	end
end

local function applyNoDashBlockCooldown(enable)
	CdEnabled = enable
	captureAndSetCooldowns(enable)

	if enable then
		zeroDashBlockShc(LocalPlayer.Character)
	elseif shcConnection then
		shcConnection:Disconnect()
		shcConnection = nil
	end
end

LocalPlayer.CharacterAdded:Connect(function(char)
	if shcConnection then
		shcConnection:Disconnect()
		shcConnection = nil
	end
	if CdEnabled then
		captureAndSetCooldowns(true)
		char:WaitForChild("SHC", 5)
		zeroDashBlockShc(char)
	end
end)

-- ============================================================================
-- 3. LÓGICA DE KILL AURA POR RADIO Y % DE VIDA (VALORES LOCALES A 0)
-- ============================================================================
local KillAuraEnabled = false
local AuraRadius = 25          -- studs (5 a 100)
local HpPercentThreshold = 50  -- % máximo de vida para igualar valores a 0 (1 a 100)
local lastScanTick = 0
local scanInterval = 0.15

local function getPlayerOrigin()
	local char = LocalPlayer.Character
	if not char then
		return nil
	end
	local root = char:FindFirstChild("HumanoidRootPart")
		or char.PrimaryPart
		or char:FindFirstChildWhichIsA("BasePart")
	return root and root.Position or nil
end

local function getNpcPosition(model)
	if not model then
		return nil
	end
	local root = model:FindFirstChild("HumanoidRootPart")
		or model.PrimaryPart
		or model:FindFirstChildWhichIsA("BasePart")
	return root and root.Position or nil
end

local function isValidNpc(model, hum)
	if not model or not hum or hum.MaxHealth <= 0 then
		return false
	end
	if Players:GetPlayerFromCharacter(model) ~= nil then
		return false
	end
	local lowName = string.lower(model.Name)
	if string.find(lowName, "statue", 1, true) or hum.MaxHealth >= 999999 then
		return false
	end
	if model:GetAttribute("IdleNpc") == true then
		return false
	end
	return true
end

local function zeroNpcValues(model, hum)
	pcall(function()
		hum.Health = 0
	end)

	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("NumberValue") or desc:IsA("IntValue") then
			local n = string.lower(desc.Name)
			if string.find(n, "hp", 1, true) or string.find(n, "health", 1, true) then
				pcall(function()
					desc.Value = 0
				end)
			end
		end
	end
end

local function runAuraPass()
	local origin = getPlayerOrigin()
	if not origin then
		return
	end

	local humanoidsFolder = Workspace:FindFirstChild("Humanoids")
	local pool = humanoidsFolder and humanoidsFolder:GetDescendants() or Workspace:GetDescendants()

	for _, desc in ipairs(pool) do
		if desc:IsA("Humanoid") then
			local model = desc.Parent
			if isValidNpc(model, desc) and desc.Health > 0 then
				local pos = getNpcPosition(model)
				if pos then
					local dist = (pos - origin).Magnitude
					local hpPct = (desc.Health / desc.MaxHealth) * 100
					if dist <= AuraRadius and hpPct <= HpPercentThreshold then
						zeroNpcValues(model, desc)
					end
				end
			end
		end
	end
end

-- ============================================================================
-- 4. LÓGICA DE INF STAMINA, INF JUMP, SIEMPRE DE DÍA Y VELOCIDAD CABALLO
-- ============================================================================
local InfStaminaEnabled = false
local InfJumpEnabled = false
local AlwaysDayEnabled = false
local HorseSpeedEnabled = false
local HorseSpeedMult = 2 -- 1x a 5x
local savedStaminaCosts = {}
local staminaConn = nil
local savedHorseWalkSpeeds = {} -- [Humanoid] = walkSpeedOriginal
local horseSpeedConn = nil
local savedLighting = {
	ClockTime = Lighting.ClockTime,
	Brightness = Lighting.Brightness,
	FogStart = Lighting.FogStart,
	FogEnd = Lighting.FogEnd,
	GlobalShadows = Lighting.GlobalShadows,
	Atmospheres = {},
}
local clockConnection = nil

local function getPlayerValuesFolder()
	local valuesFolder = nil
	if type(Utility) == "table" and type(Utility.getvaluesfolder) == "function" then
		pcall(function()
			valuesFolder = Utility.getvaluesfolder(LocalPlayer, true)
		end)
	end
	if not valuesFolder then
		local ps = ReplicatedStorage:FindFirstChild("Player_Service")
		valuesFolder = ps and ps:FindFirstChild("Values") and ps.Values:FindFirstChild(LocalPlayer.Name)
	end
	return valuesFolder
end

local function findActiveHorseModel()
	local valuesFolder = getPlayerValuesFolder()
	local ridingObj = valuesFolder and valuesFolder:FindFirstChild("RidingHorse")
	if ridingObj and ridingObj:IsA("ObjectValue") and ridingObj.Value and ridingObj.Value:IsA("Instance") then
		return ridingObj.Value
	end

	local char = LocalPlayer.Character
	if char then
		for _, child in ipairs(char:GetChildren()) do
			if child:IsA("Model") and string.find(string.lower(child.Name), "horse", 1, true) then
				return child
			end
		end
	end
	return nil
end

local function getHorseTargetHumanoid()
	local horseModel = findActiveHorseModel()
	if horseModel then
		local hum = horseModel:FindFirstChildOfClass("Humanoid")
		if hum then
			return hum
		end
	end
	local char = LocalPlayer.Character
	return char and char:FindFirstChildOfClass("Humanoid") or nil
end

local function restoreHorseSpeeds()
	if horseSpeedConn then
		horseSpeedConn:Disconnect()
		horseSpeedConn = nil
	end
	for hum, origSpeed in pairs(savedHorseWalkSpeeds) do
		if hum and hum.Parent then
			pcall(function()
				hum.WalkSpeed = origSpeed
			end)
		end
	end
	table.clear(savedHorseWalkSpeeds)
end

local function syncHorseSpeedNow()
	if not HorseSpeedEnabled then
		return
	end
	local horseModel = findActiveHorseModel()
	if not horseModel then
		return
	end
	local targetHum = getHorseTargetHumanoid()
	if not targetHum or targetHum.Health <= 0 then
		return
	end

	if savedHorseWalkSpeeds[targetHum] == nil then
		savedHorseWalkSpeeds[targetHum] = targetHum.WalkSpeed
	end

	local baseSpeed = savedHorseWalkSpeeds[targetHum]
	if type(baseSpeed) == "number" and baseSpeed > 0 then
		local desired = baseSpeed * HorseSpeedMult
		if math.abs(targetHum.WalkSpeed - desired) > 0.05 then
			pcall(function()
				targetHum.WalkSpeed = desired
			end)
		end
	end

	if horseSpeedConn then
		horseSpeedConn:Disconnect()
		horseSpeedConn = nil
	end
	horseSpeedConn = targetHum:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
		if not HorseSpeedEnabled or not findActiveHorseModel() then
			return
		end
		local base = savedHorseWalkSpeeds[targetHum]
		if type(base) == "number" and base > 0 then
			local want = base * HorseSpeedMult
			if math.abs(targetHum.WalkSpeed - want) > 0.05 then
				pcall(function()
					targetHum.WalkSpeed = want
				end)
			end
		end
	end)
end

local function applyHorseSpeedToggle(enable)
	HorseSpeedEnabled = enable
	if enable then
		syncHorseSpeedNow()
	else
		restoreHorseSpeeds()
	end
end

local function hookHorseEvents()
	local valuesFolder = getPlayerValuesFolder()
	if valuesFolder then
		valuesFolder.ChildAdded:Connect(function(child)
			if child.Name == "RidingHorse" then
				task.defer(syncHorseSpeedNow)
				if child:IsA("ObjectValue") then
					child.Changed:Connect(function()
						task.defer(syncHorseSpeedNow)
					end)
				end
			end
		end)
		valuesFolder.ChildRemoved:Connect(function(child)
			if child.Name == "RidingHorse" then
				restoreHorseSpeeds()
			end
		end)
		local existingRiding = valuesFolder:FindFirstChild("RidingHorse")
		if existingRiding and existingRiding:IsA("ObjectValue") then
			existingRiding.Changed:Connect(function()
				task.defer(syncHorseSpeedNow)
			end)
		end
	end

	local function bindCharHorse(char)
		if not char then return end
		char.ChildAdded:Connect(function(child)
			if child:IsA("Model") and string.find(string.lower(child.Name), "horse", 1, true) then
				task.defer(syncHorseSpeedNow)
			end
		end)
		char.ChildRemoved:Connect(function(child)
			if child:IsA("Model") and string.find(string.lower(child.Name), "horse", 1, true) then
				task.defer(function()
					if not findActiveHorseModel() then
						restoreHorseSpeeds()
					end
				end)
			end
		end)
	end

	if LocalPlayer.Character then
		bindCharHorse(LocalPlayer.Character)
	end
	LocalPlayer.CharacterAdded:Connect(function(char)
		restoreHorseSpeeds()
		bindCharHorse(char)
	end)
end

hookHorseEvents()

local function clearFogAndAtmosphere(enable)
	if enable then
		for _, child in ipairs(Lighting:GetChildren()) do
			if child:IsA("Atmosphere") then
				if savedLighting.Atmospheres[child] == nil then
					savedLighting.Atmospheres[child] = {
						Density = child.Density,
						Haze = child.Haze,
						Glare = child.Glare,
					}
				end
				pcall(function()
					child.Density = 0
					child.Haze = 0
					child.Glare = 0
				end)
			end
		end
		pcall(function()
			Lighting.FogStart = 1e6
			Lighting.FogEnd = 1e6
		end)
	else
		for atm, props in pairs(savedLighting.Atmospheres) do
			if atm and atm.Parent then
				pcall(function()
					atm.Density = props.Density
					atm.Haze = props.Haze
					atm.Glare = props.Glare
				end)
			end
		end
		table.clear(savedLighting.Atmospheres)
		pcall(function()
			Lighting.FogStart = savedLighting.FogStart
			Lighting.FogEnd = savedLighting.FogEnd
		end)
	end
end

local function enforceDaytime()
	if not AlwaysDayEnabled then
		return
	end
	pcall(function()
		Lighting.ClockTime = 12
		Lighting.Brightness = math.max(Lighting.Brightness, 2)
		Lighting.FogStart = 1e6
		Lighting.FogEnd = 1e6
		Lighting.GlobalShadows = false
	end)
	clearFogAndAtmosphere(true)
end

local function applyAlwaysDay(enable)
	AlwaysDayEnabled = enable
	if enable then
		savedLighting.ClockTime = Lighting.ClockTime
		savedLighting.Brightness = Lighting.Brightness
		savedLighting.FogStart = Lighting.FogStart
		savedLighting.FogEnd = Lighting.FogEnd
		savedLighting.GlobalShadows = Lighting.GlobalShadows
		enforceDaytime()
		if not clockConnection then
			clockConnection = Lighting:GetPropertyChangedSignal("ClockTime"):Connect(function()
				if AlwaysDayEnabled and Lighting.ClockTime ~= 12 then
					Lighting.ClockTime = 12
				end
			end)
		end
	else
		if clockConnection then
			clockConnection:Disconnect()
			clockConnection = nil
		end
		clearFogAndAtmosphere(false)
		pcall(function()
			Lighting.ClockTime = savedLighting.ClockTime
			Lighting.Brightness = savedLighting.Brightness
			Lighting.GlobalShadows = savedLighting.GlobalShadows
		end)
	end
end

local function getPlayerStaminaObject()
	local valuesFolder = getPlayerValuesFolder()
	if valuesFolder then
		local st = valuesFolder:FindFirstChild("Stamina")
		if st and st:IsA("ValueBase") then
			return st
		end
	end
	return nil
end

local function setSkillStaminaCostsZero(enable)
	local tablesToScan = {}
	if type(PlayerProfile) == "table" and type(PlayerProfile.skill_info) == "table" then
		table.insert(tablesToScan, PlayerProfile.skill_info)
	end
	if type(Skill_Info) == "table" then
		table.insert(tablesToScan, Skill_Info)
	end

	if enable then
		for _, skillDict in ipairs(tablesToScan) do
			for _, info in pairs(skillDict) do
				if type(info) == "table" and type(info.Stamina) == "number" then
					if savedStaminaCosts[info] == nil then
						savedStaminaCosts[info] = info.Stamina
					end
					pcall(function()
						info.Stamina = 0
					end)
				end
			end
		end
	else
		for info, origCost in pairs(savedStaminaCosts) do
			if type(info) == "table" then
				pcall(function()
					info.Stamina = origCost
				end)
			end
		end
		table.clear(savedStaminaCosts)
	end
end

local function refillLocalStamina()
	if not InfStaminaEnabled then
		return
	end

	local staminaObj = getPlayerStaminaObject()
	if staminaObj then
		local okMax, maxVal = pcall(function()
			return staminaObj.MaxValue
		end)
		local targetVal = (okMax and type(maxVal) == "number" and maxVal > 0 and maxVal) or staminaObj.Value
		if type(targetVal) == "number" and staminaObj.Value < targetVal then
			pcall(function()
				staminaObj.Value = targetVal
			end)
		end
	end
end

local function bindStaminaWatcher(enable)
	if staminaConn then
		staminaConn:Disconnect()
		staminaConn = nil
	end
	if not enable then
		return
	end
	local st = getPlayerStaminaObject()
	if st then
		staminaConn = st:GetPropertyChangedSignal("Value"):Connect(function()
			if InfStaminaEnabled then
				refillLocalStamina()
			end
		end)
	end
end

local function applyInfStamina(enable)
	InfStaminaEnabled = enable
	setSkillStaminaCostsZero(enable)
	bindStaminaWatcher(enable)
	if enable then
		refillLocalStamina()
	end
end

UserInputService.JumpRequest:Connect(function()
	if not InfJumpEnabled then
		return
	end
	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and hum.Health > 0 then
		pcall(function()
			hum:ChangeState(Enum.HumanoidStateType.Jumping)
		end)
	end
end)

-- ============================================================================
-- 5. INTERFAZ OSCURA "MAESTRO DE EL PENSAMIENTO" + BOTÓN FLOTANTE INDEPENDIENTE
-- ============================================================================
local parentContainer = (pcall(function()
	return CoreGui
end) and CoreGui) or LocalPlayer:WaitForChild("PlayerGui")
local oldGui = parentContainer:FindFirstChild("MaestroDeElPensamiento_UI")
if oldGui then
	oldGui:Destroy()
end
local oldToggle = parentContainer:FindFirstChild("MaestroDeElPensamiento_ToggleUI")
if oldToggle then
	oldToggle:Destroy()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "MaestroDeElPensamiento_UI"
screenGui.ResetOnSpawn = false
screenGui.Parent = parentContainer

local toggleGui = Instance.new("ScreenGui")
toggleGui.Name = "MaestroDeElPensamiento_ToggleUI"
toggleGui.ResetOnSpawn = false
toggleGui.Parent = parentContainer

local floatBtn = Instance.new("TextButton")
floatBtn.Name = "OpenMenuButton"
floatBtn.Size = UDim2.new(0, 56, 0, 34)
floatBtn.Position = UDim2.new(0, 18, 0.5, -17)
floatBtn.BackgroundColor3 = Color3.fromRGB(24, 24, 30)
floatBtn.Text = "MP"
floatBtn.TextColor3 = Color3.fromRGB(110, 140, 235)
floatBtn.Font = Enum.Font.GothamBold
floatBtn.TextSize = 13
floatBtn.BorderSizePixel = 0
floatBtn.Active = true
floatBtn.Parent = toggleGui
Instance.new("UICorner", floatBtn).CornerRadius = UDim.new(0, 8)

local floatStroke = Instance.new("UIStroke", floatBtn)
floatStroke.Color = Color3.fromRGB(80, 140, 255)
floatStroke.Thickness = 1.3

local mainFrame = Instance.new("Frame")
mainFrame.Name = "MainFrame"
mainFrame.Size = UDim2.new(0, 380, 0, 512)
mainFrame.Position = UDim2.new(0.5, -190, 0.22, -256)
mainFrame.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.Visible = true
mainFrame.Parent = screenGui

Instance.new("UICorner", mainFrame).CornerRadius = UDim.new(0, 8)
local mainStroke = Instance.new("UIStroke", mainFrame)
mainStroke.Color = Color3.fromRGB(38, 38, 46)
mainStroke.Thickness = 1.2

local function syncMenuState(isOpen)
	mainFrame.Visible = isOpen
	floatBtn.TextColor3 = isOpen and Color3.fromRGB(110, 140, 235) or Color3.fromRGB(220, 225, 240)
end

local floatDragging, floatDragStart, floatStartPos, floatMoved
floatBtn.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		floatDragging = true
		floatMoved = false
		floatDragStart = input.Position
		floatStartPos = floatBtn.Position
	end
end)
UserInputService.InputChanged:Connect(function(input)
	if floatDragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		local delta = input.Position - floatDragStart
		if delta.Magnitude > 5 then
			floatMoved = true
		end
		floatBtn.Position = UDim2.new(
			floatStartPos.X.Scale,
			floatStartPos.X.Offset + delta.X,
			floatStartPos.Y.Scale,
			floatStartPos.Y.Offset + delta.Y
		)
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		if floatDragging then
			floatDragging = false
			if not floatMoved then
				syncMenuState(not mainFrame.Visible)
			end
		end
	end
end)

local topBar = Instance.new("Frame")
topBar.Name = "TopBar"
topBar.Size = UDim2.new(1, 0, 0, 36)
topBar.BackgroundColor3 = Color3.fromRGB(24, 24, 30)
topBar.BorderSizePixel = 0
topBar.Parent = mainFrame
Instance.new("UICorner", topBar).CornerRadius = UDim.new(0, 8)

local titleLabel = Instance.new("TextLabel")
titleLabel.Name = "Title"
titleLabel.Size = UDim2.new(1, -76, 1, 0)
titleLabel.Position = UDim2.new(0, 12, 0, 0)
titleLabel.BackgroundTransparency = 1
titleLabel.Font = Enum.Font.GothamBold
titleLabel.Text = "Maestro de el Pensamiento"
titleLabel.TextColor3 = Color3.fromRGB(230, 230, 235)
titleLabel.TextSize = 13
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.Parent = topBar

local minBtn = Instance.new("TextButton")
minBtn.Name = "MinBtn"
minBtn.Size = UDim2.new(0, 28, 0, 26)
minBtn.Position = UDim2.new(1, -66, 0, 5)
minBtn.BackgroundColor3 = Color3.fromRGB(32, 32, 38)
minBtn.Text = "-"
minBtn.TextColor3 = Color3.fromRGB(190, 190, 200)
minBtn.Font = Enum.Font.GothamBold
minBtn.TextSize = 14
minBtn.BorderSizePixel = 0
minBtn.Parent = topBar
Instance.new("UICorner", minBtn).CornerRadius = UDim.new(0, 6)
minBtn.MouseButton1Click:Connect(function()
	syncMenuState(false)
end)

local closeBtn = Instance.new("TextButton")
closeBtn.Name = "CloseBtn"
closeBtn.Size = UDim2.new(0, 28, 0, 26)
closeBtn.Position = UDim2.new(1, -34, 0, 5)
closeBtn.BackgroundColor3 = Color3.fromRGB(32, 32, 38)
closeBtn.Text = "X"
closeBtn.TextColor3 = Color3.fromRGB(190, 190, 200)
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 12
closeBtn.BorderSizePixel = 0
closeBtn.Parent = topBar
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 6)
closeBtn.MouseButton1Click:Connect(function()
	syncMenuState(false)
end)

local dragging, dragStart, startPos
topBar.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = true
		dragStart = input.Position
		startPos = mainFrame.Position
	end
end)
UserInputService.InputChanged:Connect(function(input)
	if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		local delta = input.Position - dragStart
		mainFrame.Position = UDim2.new(
			startPos.X.Scale,
			startPos.X.Offset + delta.X,
			startPos.Y.Scale,
			startPos.Y.Offset + delta.Y
		)
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = false
	end
end)

local content = Instance.new("Frame")
content.Name = "Content"
content.Size = UDim2.new(1, -20, 1, -46)
content.Position = UDim2.new(0, 10, 0, 42)
content.BackgroundTransparency = 1
content.Parent = mainFrame

local categoryLabel = Instance.new("TextLabel")
categoryLabel.Name = "Category_Player"
categoryLabel.Size = UDim2.new(1, 0, 0, 20)
categoryLabel.BackgroundTransparency = 1
categoryLabel.Font = Enum.Font.GothamBold
categoryLabel.Text = "• PLAYER"
categoryLabel.TextColor3 = Color3.fromRGB(110, 140, 235)
categoryLabel.TextSize = 11
categoryLabel.TextXAlignment = Enum.TextXAlignment.Left
categoryLabel.Parent = content

local function createCheckboxRow(yPos, text)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 38)
	row.Position = UDim2.new(0, 0, 0, yPos)
	row.BackgroundColor3 = Color3.fromRGB(24, 24, 30)
	row.BorderSizePixel = 0
	row.Parent = content
	Instance.new("UICorner", row).CornerRadius = UDim.new(0, 6)

	local rowStroke = Instance.new("UIStroke", row)
	rowStroke.Color = Color3.fromRGB(36, 36, 46)
	rowStroke.Thickness = 1

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -48, 1, 0)
	lbl.Position = UDim2.new(0, 12, 0, 0)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamMedium
	lbl.Text = text
	lbl.TextColor3 = Color3.fromRGB(210, 210, 220)
	lbl.TextSize = 12
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.Parent = row

	local box = Instance.new("TextButton")
	box.Size = UDim2.new(0, 22, 0, 22)
	box.Position = UDim2.new(1, -34, 0.5, -11)
	box.BackgroundColor3 = Color3.fromRGB(14, 14, 18)
	box.Text = ""
	box.BorderSizePixel = 0
	box.Parent = row
	Instance.new("UICorner", box).CornerRadius = UDim.new(0, 4)

	local boxStroke = Instance.new("UIStroke", box)
	boxStroke.Color = Color3.fromRGB(52, 52, 66)
	boxStroke.Thickness = 1.2

	local fill = Instance.new("Frame")
	fill.Size = UDim2.new(0, 12, 0, 12)
	fill.Position = UDim2.new(0.5, -6, 0.5, -6)
	fill.BackgroundColor3 = Color3.fromRGB(80, 140, 255)
	fill.BorderSizePixel = 0
	fill.Visible = false
	fill.Parent = box
	Instance.new("UICorner", fill).CornerRadius = UDim.new(0, 2)

	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -38, 1, 0)
	btn.BackgroundTransparency = 1
	btn.Text = ""
	btn.Parent = row

	local function setVisual(active)
		fill.Visible = active
		boxStroke.Color = active and Color3.fromRGB(80, 140, 255) or Color3.fromRGB(52, 52, 66)
		row.BackgroundColor3 = active and Color3.fromRGB(28, 31, 42) or Color3.fromRGB(24, 24, 30)
	end

	return row, box, btn, setVisual
end

-- Casilla 1: Solo CD de Dash y Block en 0
local _, cdBox, cdBtn, setCdVisual = createCheckboxRow(24, "Cooldown en 0 (Solo Dash & Block)")
local function toggleCd()
	local nextState = not CdEnabled
	setCdVisual(nextState)
	applyNoDashBlockCooldown(nextState)
end
cdBox.MouseButton1Click:Connect(toggleCd)
cdBtn.MouseButton1Click:Connect(toggleCd)

-- Casilla 2: Kill Aura
local _, auraBox, auraBtn, setAuraVisual = createCheckboxRow(68, "Kill Aura (Radio + % Vida -> HP 0)")
local function toggleAura()
	KillAuraEnabled = not KillAuraEnabled
	setAuraVisual(KillAuraEnabled)
end
auraBox.MouseButton1Click:Connect(toggleAura)
auraBtn.MouseButton1Click:Connect(toggleAura)

-- Casilla 3: Inf Stamina
local _, stamBox, stamBtn, setStamVisual = createCheckboxRow(112, "Inf Stamina (MaxValue + Costo 0)")
local function toggleStam()
	local nextState = not InfStaminaEnabled
	setStamVisual(nextState)
	applyInfStamina(nextState)
end
stamBox.MouseButton1Click:Connect(toggleStam)
stamBtn.MouseButton1Click:Connect(toggleStam)

-- Casilla 4: Inf Jump
local _, jumpBox, jumpBtn, setJumpVisual = createCheckboxRow(156, "Inf Jump")
local function toggleJump()
	InfJumpEnabled = not InfJumpEnabled
	setJumpVisual(InfJumpEnabled)
end
jumpBox.MouseButton1Click:Connect(toggleJump)
jumpBtn.MouseButton1Click:Connect(toggleJump)

-- Casilla 5: Siempre de Día (Sin Niebla / Fog)
local _, dayBox, dayBtn, setDayVisual = createCheckboxRow(200, "Siempre de Día (Sin Niebla / Fog)")
local function toggleDay()
	local nextState = not AlwaysDayEnabled
	setDayVisual(nextState)
	applyAlwaysDay(nextState)
end
dayBox.MouseButton1Click:Connect(toggleDay)
dayBtn.MouseButton1Click:Connect(toggleDay)

-- Casilla 6: Velocidad Caballo al Montar
local _, horseBox, horseBtn, setHorseVisual = createCheckboxRow(244, "Velocidad Caballo (RidingHorse)")
local function toggleHorse()
	local nextState = not HorseSpeedEnabled
	setHorseVisual(nextState)
	applyHorseSpeedToggle(nextState)
end
horseBox.MouseButton1Click:Connect(toggleHorse)
horseBtn.MouseButton1Click:Connect(toggleHorse)

-- Helper de Barra Deslizable (Slider)
local function createSlider(yPos, labelPrefix, suffix, minVal, maxVal, initialVal, onChanged)
	local frame = Instance.new("Frame")
	frame.Size = UDim2.new(1, 0, 0, 50)
	frame.Position = UDim2.new(0, 0, 0, yPos)
	frame.BackgroundColor3 = Color3.fromRGB(24, 24, 30)
	frame.BorderSizePixel = 0
	frame.Parent = content
	Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 6)

	local fStroke = Instance.new("UIStroke", frame)
	fStroke.Color = Color3.fromRGB(36, 36, 46)
	fStroke.Thickness = 1

	local header = Instance.new("TextLabel")
	header.Size = UDim2.new(1, -20, 0, 20)
	header.Position = UDim2.new(0, 10, 0, 4)
	header.BackgroundTransparency = 1
	header.Font = Enum.Font.GothamMedium
	header.Text = labelPrefix .. ": " .. tostring(initialVal) .. suffix
	header.TextColor3 = Color3.fromRGB(215, 215, 225)
	header.TextSize = 11
	header.TextXAlignment = Enum.TextXAlignment.Left
	header.Parent = frame

	local track = Instance.new("Frame")
	track.Size = UDim2.new(1, -20, 0, 8)
	track.Position = UDim2.new(0, 10, 0, 31)
	track.BackgroundColor3 = Color3.fromRGB(14, 14, 18)
	track.BorderSizePixel = 0
	track.Parent = frame
	Instance.new("UICorner", track).CornerRadius = UDim.new(1, 0)

	local ratio = math.clamp((initialVal - minVal) / (maxVal - minVal), 0, 1)
	local fillBar = Instance.new("Frame")
	fillBar.Size = UDim2.new(ratio, 0, 1, 0)
	fillBar.BackgroundColor3 = Color3.fromRGB(80, 140, 255)
	fillBar.BorderSizePixel = 0
	fillBar.Parent = track
	Instance.new("UICorner", fillBar).CornerRadius = UDim.new(1, 0)

	local sliding = false
	local function updateFromX(xPos)
		local rel = math.clamp((xPos - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
		local val = math.floor(minVal + rel * (maxVal - minVal) + 0.5)
		local norm = (val - minVal) / (maxVal - minVal)
		fillBar.Size = UDim2.new(norm, 0, 1, 0)
		header.Text = labelPrefix .. ": " .. tostring(val) .. suffix
		onChanged(val)
	end

	track.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			sliding = true
			updateFromX(input.Position.X)
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if sliding and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			updateFromX(input.Position.X)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			sliding = false
		end
	end)
end

createSlider(288, "Multiplicador Caballo", "x", 1, 5, HorseSpeedMult, function(val)
	HorseSpeedMult = val
	if HorseSpeedEnabled then
		syncHorseSpeedNow()
	end
end)

createSlider(344, "Radio de detección", " studs", 5, 100, AuraRadius, function(val)
	AuraRadius = val
end)

createSlider(400, "Umbral de vida (HP %)", "%", 1, 100, HpPercentThreshold, function(val)
	HpPercentThreshold = val
end)

RunService.Heartbeat:Connect(function()
	if AlwaysDayEnabled then
		enforceDaytime()
	end

	if InfStaminaEnabled then
		refillLocalStamina()
	end

	if not KillAuraEnabled then
		return
	end
	local now = os.clock()
	if now - lastScanTick < scanInterval then
		return
	end
	lastScanTick = now
	runAuraPass()
end)
