-- Nombre del script: Maestro de el Pensamiento
-- Categoría: Player (Solo CD Dash & Block + M1 Rápido en Presets + Kill Aura + Inf Stamina + Inf Jump + Siempre de Día + Hitbox NPC + M1 & Skills Auto-Target + M1 Sostenido Continuo + Botón Flotante MP)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer
local Mouse = LocalPlayer:GetMouse()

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
local Skills_Module = safeRequire(globalFolder and globalFolder:FindFirstChild("Skills_Module"))
local Utility = safeRequire(globalFolder and globalFolder:FindFirstChild("Utility"))
local Combat_presets = safeRequire(globalFolder and globalFolder:FindFirstChild("Combat_presets"))

-- ============================================================================
-- 2. LÓGICA DE COOLDOWN EN 0 (SOLO DASH Y BLOCKING + M1 EN COMBAT_PRESETS)
-- ============================================================================
local CdEnabled = false
local FastM1Enabled = false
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

local savedPresetNumbers = {}
local savedRootNumbers = {}
local M1_TIME_KEYS = {
	default = true,
	default_before_hit = true,
	default_before_swing = true,
	run_swing_remove_on_first = true,
}

local function scalePresetTable(tbl, mult)
	if type(tbl) ~= "table" then
		return
	end
	for k, v in pairs(tbl) do
		if type(v) == "number" and M1_TIME_KEYS[k] then
			if savedPresetNumbers[v] == nil then
				savedPresetNumbers[v] = { ref = tbl, key = k, orig = v }
			end
			pcall(function()
				tbl[k] = v * mult
			end)
		elseif type(v) == "table" and (k == "delay_before_swing" or k == "delay_before_hit") then
			for subK, subV in pairs(v) do
				if type(subV) == "number" then
					local token = tostring(v) .. ":" .. tostring(subK)
					if savedPresetNumbers[token] == nil then
						savedPresetNumbers[token] = { ref = v, key = subK, orig = subV }
					end
					pcall(function()
						v[subK] = subV * mult
					end)
				end
			end
		end
	end
end

local function applyFastM1Presets(enable)
	FastM1Enabled = enable
	if type(Combat_presets) ~= "table" then
		return
	end

	if enable then
		if savedRootNumbers.Default_Swing_Wait == nil and type(Combat_presets.Default_Swing_Wait) == "number" then
			savedRootNumbers.Default_Swing_Wait = Combat_presets.Default_Swing_Wait
		end
		if savedRootNumbers.slow_walk_duration == nil and type(Combat_presets.slow_walk_duration) == "number" then
			savedRootNumbers.slow_walk_duration = Combat_presets.slow_walk_duration
		end
		pcall(function()
			if type(Combat_presets.Default_Swing_Wait) == "number" then
				Combat_presets.Default_Swing_Wait = Combat_presets.Default_Swing_Wait * 0.25
			end
			if type(Combat_presets.slow_walk_duration) == "number" then
				Combat_presets.slow_walk_duration = 0
			end
		end)

		if type(Combat_presets.Presets) == "table" then
			for _, preset in pairs(Combat_presets.Presets) do
				scalePresetTable(preset, 0.25)
			end
		end
	else
		pcall(function()
			if savedRootNumbers.Default_Swing_Wait ~= nil then
				Combat_presets.Default_Swing_Wait = savedRootNumbers.Default_Swing_Wait
			end
			if savedRootNumbers.slow_walk_duration ~= nil then
				Combat_presets.slow_walk_duration = savedRootNumbers.slow_walk_duration
			end
		end)
		for _, entry in pairs(savedPresetNumbers) do
			if type(entry.ref) == "table" then
				pcall(function()
					entry.ref[entry.key] = entry.orig
				end)
			end
		end
		table.clear(savedPresetNumbers)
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

local function isAliveValidNpc(model, hum)
	if not model or not model.Parent or not model:IsA("Model") then
		return false
	end
	if not hum or hum.MaxHealth <= 0 or hum.Health <= 0 then
		return false
	end
	if Players:GetPlayerFromCharacter(model) ~= nil or model == LocalPlayer.Character then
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
			if isAliveValidNpc(model, desc) then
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
-- 4. LÓGICA DE HITBOX NPC + ACERCAMIENTO M1 & SKILLS + AUTO-TARGET (SOLO VIVOS)
-- ============================================================================
local HitboxEnabled = true
local CombatSnapEnabled = true
local AutoTargetOnCombat = true
local HitboxSizeValue = 4
local CombatSnapDistance = 1
local lockedNpcModel = nil
local aliveNpcList = {}
local originalHitboxParts = {}
local targetLabelRef = nil
local isHoldingM1 = false

local SKILL_KEY_CODES = {
	[Enum.KeyCode.X] = true,
	[Enum.KeyCode.V] = true,
	[Enum.KeyCode.E] = true,
	[Enum.KeyCode.L] = true,
	[Enum.KeyCode.Z] = true,
	[Enum.KeyCode.C] = true,
	[Enum.KeyCode.B] = true,
	[Enum.KeyCode.K] = true,
	[Enum.KeyCode.J] = true,
}

local function getNpcsScanRoot()
	local humanoids = Workspace:FindFirstChild("Humanoids")
	local regions = humanoids and humanoids:FindFirstChild("Regions")
	local misc = regions and regions:FindFirstChild("Misc")
	local activeNpcs = misc and misc:FindFirstChild("ActiveNpcs")
	return activeNpcs or humanoids or Workspace
end

local function findNpcAncestorModel(inst)
	local cur = inst
	while cur and cur ~= Workspace do
		if cur:IsA("Model") and cur ~= LocalPlayer.Character and Players:GetPlayerFromCharacter(cur) == nil then
			local hum = cur:FindFirstChildOfClass("Humanoid")
			if hum and isAliveValidNpc(cur, hum) then
				return cur, hum
			end
		end
		cur = cur.Parent
	end
	return nil, nil
end

local function collectAliveNpcs()
	local rootFolder = getNpcsScanRoot()
	local list = {}
	for _, desc in ipairs(rootFolder:GetDescendants()) do
		if desc:IsA("Humanoid") then
			local model = desc.Parent
			if isAliveValidNpc(model, desc) then
				table.insert(list, { model = model, hum = desc })
			end
		end
	end
	aliveNpcList = list

	if lockedNpcModel then
		local lHum = lockedNpcModel.Parent and lockedNpcModel:FindFirstChildOfClass("Humanoid")
		if not lHum or not isAliveValidNpc(lockedNpcModel, lHum) then
			lockedNpcModel = nil
		end
	end
end

local function getBestHitboxPart(npcModel)
	if not npcModel then
		return nil
	end
	return npcModel:FindFirstChild("HumanoidRootPart")
		or npcModel:FindFirstChild("UpperTorso")
		or npcModel:FindFirstChild("Torso")
		or npcModel:FindFirstChild("Head")
		or npcModel.PrimaryPart
end

local function restoreSingleHitboxPart(part)
	local saved = originalHitboxParts[part]
	if saved then
		if part and part.Parent then
			pcall(function()
				part.Size = saved.Size
				part.Transparency = saved.Transparency
				part.CanCollide = saved.CanCollide
				part.Massless = saved.Massless
			end)
		end
		originalHitboxParts[part] = nil
	end
end

local function restoreAllHitboxes()
	for part in pairs(originalHitboxParts) do
		restoreSingleHitboxPart(part)
	end
end

local function applyHitboxToPart(part)
	if not part or not part:IsA("BasePart") or not part.Parent then
		return
	end
	if not originalHitboxParts[part] then
		originalHitboxParts[part] = {
			Size = part.Size,
			Transparency = part.Transparency,
			CanCollide = part.CanCollide,
			Massless = part.Massless,
		}
	end
	pcall(function()
		part.Size = Vector3.new(HitboxSizeValue, HitboxSizeValue, HitboxSizeValue)
		part.Transparency = 0.7
		part.CanCollide = false
		part.Massless = true
	end)
end

local function syncTargetSummary()
	if not targetLabelRef then
		return
	end
	if lockedNpcModel and lockedNpcModel.Parent then
		local lHum = lockedNpcModel:FindFirstChildOfClass("Humanoid")
		if lHum and isAliveValidNpc(lockedNpcModel, lHum) then
			targetLabelRef.Text = "Objetivo: " .. lockedNpcModel.Name .. " (HP " .. tostring(math.floor(lHum.Health)) .. ") | Vivos: " .. tostring(#aliveNpcList)
			return
		end
	end
	targetLabelRef.Text = "Objetivo: Auto al 1er M1/Skill | Vivos: " .. tostring(#aliveNpcList)
end

local function updateNpcHitboxes()
	if not HitboxEnabled then
		if next(originalHitboxParts) ~= nil then
			restoreAllHitboxes()
		end
		return
	end

	local activeParts = {}
	local targetFilterActive = (lockedNpcModel ~= nil)

	for _, entry in ipairs(aliveNpcList) do
		local model = entry.model
		if not targetFilterActive or model == lockedNpcModel then
			local part = getBestHitboxPart(model)
			if part and part:IsA("BasePart") then
				activeParts[part] = true
				applyHitboxToPart(part)
			end
		end
	end

	for part in pairs(originalHitboxParts) do
		if not activeParts[part] then
			restoreSingleHitboxPart(part)
		end
	end
end

local function findNearestAliveNpc(maxDist)
	local origin = getPlayerOrigin()
	if not origin then
		return nil
	end
	local bestModel, bestDist = nil, maxDist or math.huge
	for _, entry in ipairs(aliveNpcList) do
		local pos = getNpcPosition(entry.model)
		if pos then
			local d = (pos - origin).Magnitude
			if d < bestDist then
				bestDist = d
				bestModel = entry.model
			end
		end
	end
	return bestModel
end

local function detectTargetFromCombatAction()
	if not AutoTargetOnCombat then
		return
	end
	collectAliveNpcs()

	if lockedNpcModel then
		local lHum = lockedNpcModel.Parent and lockedNpcModel:FindFirstChildOfClass("Humanoid")
		if lHum and isAliveValidNpc(lockedNpcModel, lHum) then
			return
		end
		lockedNpcModel = nil
	end

	local hoveredModel = nil
	pcall(function()
		if Mouse and Mouse.Target then
			hoveredModel = findNpcAncestorModel(Mouse.Target)
		end
	end)

	if hoveredModel then
		lockedNpcModel = hoveredModel
		syncTargetSummary()
		return
	end

	local nearest = findNearestAliveNpc(85)
	if nearest then
		lockedNpcModel = nearest
		syncTargetSummary()
	end
end

local function performCombatSnapToTarget()
	if not CombatSnapEnabled then
		return
	end
	local char = LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end

	local target = lockedNpcModel
	if target then
		local tHum = target.Parent and target:FindFirstChildOfClass("Humanoid")
		if not tHum or not isAliveValidNpc(target, tHum) then
			target = nil
			lockedNpcModel = nil
		end
	end

	if not target then
		target = findNearestAliveNpc(85)
		if target and AutoTargetOnCombat then
			lockedNpcModel = target
		end
	end

	local tRoot = target and (target:FindFirstChild("HumanoidRootPart") or target.PrimaryPart)
	if tRoot and tRoot:IsA("BasePart") then
		local backVec = -tRoot.CFrame.LookVector
		local flatBack = Vector3.new(backVec.X, 0, backVec.Z)
		if flatBack.Magnitude < 0.01 then
			flatBack = Vector3.new(0, 0, -1)
		end
		local desiredPos = tRoot.Position + (flatBack.Unit * CombatSnapDistance)
		pcall(function()
			root.CFrame = CFrame.lookAt(desiredPos, tRoot.Position)
		end)
	end
	syncTargetSummary()
end

local function handleCombatTrigger()
	detectTargetFromCombatAction()
	if CombatSnapEnabled then
		performCombatSnapToTarget()
	end
	if HitboxEnabled then
		updateNpcHitboxes()
	end
end

local origCanSkill = (type(Skills_Module) == "table" and type(Skills_Module.Can_Skill) == "function")
	and Skills_Module.Can_Skill
	or nil

UserInputService.InputBegan:Connect(function(input, processed)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		if not processed then
			isHoldingM1 = true
			handleCombatTrigger()
		end
		return
	end
	if processed then
		return
	end
	if input.UserInputType == Enum.UserInputType.Keyboard and SKILL_KEY_CODES[input.KeyCode] then
		handleCombatTrigger()
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		isHoldingM1 = false
	end
end)

-- ============================================================================
-- 5. LÓGICA DE INF STAMINA, INF JUMP Y SIEMPRE DE DÍA (SIN NIEBLA / FOG)
-- ============================================================================
local InfStaminaEnabled = true
local InfJumpEnabled = true
local AlwaysDayEnabled = true
local savedStaminaCosts = {}
local staminaConn = nil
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

local function refreshSkillsModuleHook()
	if type(Skills_Module) ~= "table" or not origCanSkill then
		return
	end

	Skills_Module.Can_Skill = function(player, skillName, ...)
		if player == LocalPlayer then
			handleCombatTrigger()

			if InfStaminaEnabled then
				refillLocalStamina()
				local infoDict = (type(Skill_Info) == "table") and Skill_Info or nil
				local profDict = (type(PlayerProfile) == "table" and type(PlayerProfile.skill_info) == "table") and PlayerProfile.skill_info or nil
				local prevInfoStam = (infoDict and infoDict[skillName] and infoDict[skillName].Stamina)
				local prevProfStam = (profDict and profDict[skillName] and profDict[skillName].Stamina)
				if infoDict and type(infoDict[skillName]) == "table" and type(infoDict[skillName].Stamina) == "number" then
					infoDict[skillName].Stamina = 0
				end
				if profDict and type(profDict[skillName]) == "table" and type(profDict[skillName].Stamina) == "number" then
					profDict[skillName].Stamina = 0
				end
				local okRes = { pcall(origCanSkill, player, skillName, ...) }
				if prevInfoStam ~= nil and infoDict and type(infoDict[skillName]) == "table" then
					infoDict[skillName].Stamina = prevInfoStam
				end
				if prevProfStam ~= nil and profDict and type(profDict[skillName]) == "table" then
					profDict[skillName].Stamina = prevProfStam
				end
				if okRes[1] then
					return table.unpack(okRes, 2)
				end
			end
		end
		return origCanSkill(player, skillName, ...)
	end
end

refreshSkillsModuleHook()

local function applyInfStamina(enable)
	InfStaminaEnabled = enable
	setSkillStaminaCostsZero(enable)
	bindStaminaWatcher(enable)
	refreshSkillsModuleHook()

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
-- 6. INTERFAZ OSCURA "MAESTRO DE EL PENSAMIENTO" + BOTÓN FLOTANTE INDEPENDIENTE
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
mainFrame.Size = UDim2.new(0, 384, 0, 520)
mainFrame.Position = UDim2.new(0.5, -192, 0.5, -260)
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

local content = Instance.new("ScrollingFrame")
content.Name = "Content"
content.Size = UDim2.new(1, -16, 1, -44)
content.Position = UDim2.new(0, 8, 0, 40)
content.BackgroundTransparency = 1
content.BorderSizePixel = 0
content.ScrollBarThickness = 4
content.CanvasSize = UDim2.new(0, 0, 0, 680)
content.Parent = mainFrame

local categoryLabel = Instance.new("TextLabel")
categoryLabel.Name = "Category_Player"
categoryLabel.Size = UDim2.new(1, 0, 0, 20)
categoryLabel.BackgroundTransparency = 1
categoryLabel.Font = Enum.Font.GothamBold
categoryLabel.Text = "• PLAYER & COMBATE"
categoryLabel.TextColor3 = Color3.fromRGB(110, 140, 235)
categoryLabel.TextSize = 11
categoryLabel.TextXAlignment = Enum.TextXAlignment.Left
categoryLabel.Parent = content

local function createCheckboxRow(yPos, text)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -6, 0, 36)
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

local _, cdBox, cdBtn, setCdVisual = createCheckboxRow(22, "Cooldown en 0 (Solo Dash & Block)")
local function toggleCd()
	local nextState = not CdEnabled
	setCdVisual(nextState)
	applyNoDashBlockCooldown(nextState)
end
cdBox.MouseButton1Click:Connect(toggleCd)
cdBtn.MouseButton1Click:Connect(toggleCd)

local _, m1Box, m1Btn, setM1Visual = createCheckboxRow(62, "M1 Rápido (Presets)")
local function toggleM1()
	local nextState = not FastM1Enabled
	setM1Visual(nextState)
	applyFastM1Presets(nextState)
end
m1Box.MouseButton1Click:Connect(toggleM1)
m1Btn.MouseButton1Click:Connect(toggleM1)

local _, snapBox, snapBtn, setSnapVisual = createCheckboxRow(102, "M1/Skills Acercar + Fijar 1er Uso (Vivos)")
local function toggleSnap()
	CombatSnapEnabled = not CombatSnapEnabled
	setSnapVisual(CombatSnapEnabled)
	if CombatSnapEnabled then
		detectTargetFromCombatAction()
	end
end
snapBox.MouseButton1Click:Connect(toggleSnap)
snapBtn.MouseButton1Click:Connect(toggleSnap)

local _, hitboxBox, hitboxBtn, setHitboxVisual = createCheckboxRow(142, "Hitbox NPC (Solo Vivos)")
local function toggleHitbox()
	HitboxEnabled = not HitboxEnabled
	setHitboxVisual(HitboxEnabled)
	if not HitboxEnabled then
		restoreAllHitboxes()
	else
		collectAliveNpcs()
		updateNpcHitboxes()
	end
end
hitboxBox.MouseButton1Click:Connect(toggleHitbox)
hitboxBtn.MouseButton1Click:Connect(toggleHitbox)

local _, auraBox, auraBtn, setAuraVisual = createCheckboxRow(182, "Kill Aura (Radio + % Vida -> HP 0)")
local function toggleAura()
	KillAuraEnabled = not KillAuraEnabled
	setAuraVisual(KillAuraEnabled)
end
auraBox.MouseButton1Click:Connect(toggleAura)
auraBtn.MouseButton1Click:Connect(toggleAura)

local _, stamBox, stamBtn, setStamVisual = createCheckboxRow(222, "Inf Stamina (MaxValue + Costo 0)")
local function toggleStam()
	local nextState = not InfStaminaEnabled
	setStamVisual(nextState)
	applyInfStamina(nextState)
end
stamBox.MouseButton1Click:Connect(toggleStam)
stamBtn.MouseButton1Click:Connect(toggleStam)

local _, jumpBox, jumpBtn, setJumpVisual = createCheckboxRow(262, "Inf Jump")
local function toggleJump()
	InfJumpEnabled = not InfJumpEnabled
	setJumpVisual(InfJumpEnabled)
end
jumpBox.MouseButton1Click:Connect(toggleJump)
jumpBtn.MouseButton1Click:Connect(toggleJump)

local _, dayBox, dayBtn, setDayVisual = createCheckboxRow(302, "Siempre de Día (Sin Niebla / Fog)")
local function toggleDay()
	local nextState = not AlwaysDayEnabled
	setDayVisual(nextState)
	applyAlwaysDay(nextState)
end
dayBox.MouseButton1Click:Connect(toggleDay)
dayBtn.MouseButton1Click:Connect(toggleDay)

targetLabelRef = Instance.new("TextLabel")
targetLabelRef.Size = UDim2.new(1, -110, 0, 26)
targetLabelRef.Position = UDim2.new(0, 2, 0, 344)
targetLabelRef.BackgroundTransparency = 1
targetLabelRef.Font = Enum.Font.GothamMedium
targetLabelRef.Text = "Objetivo: Auto al 1er M1/Skill | Vivos: 0"
targetLabelRef.TextColor3 = Color3.fromRGB(145, 215, 255)
targetLabelRef.TextSize = 11
targetLabelRef.TextXAlignment = Enum.TextXAlignment.Left
targetLabelRef.TextTruncate = Enum.TextTruncate.AtEnd
targetLabelRef.Parent = content

local releaseTargetBtn = Instance.new("TextButton")
releaseTargetBtn.Size = UDim2.new(0, 98, 0, 24)
releaseTargetBtn.Position = UDim2.new(1, -104, 0, 345)
releaseTargetBtn.BackgroundColor3 = Color3.fromRGB(32, 32, 40)
releaseTargetBtn.Text = "Liberar Obj."
releaseTargetBtn.TextColor3 = Color3.fromRGB(220, 220, 230)
releaseTargetBtn.Font = Enum.Font.GothamBold
releaseTargetBtn.TextSize = 10
releaseTargetBtn.BorderSizePixel = 0
releaseTargetBtn.Parent = content
Instance.new("UICorner", releaseTargetBtn).CornerRadius = UDim.new(0, 5)
releaseTargetBtn.MouseButton1Click:Connect(function()
	lockedNpcModel = nil
	restoreAllHitboxes()
	syncTargetSummary()
	if HitboxEnabled then
		updateNpcHitboxes()
	end
end)

local function createSlider(yPos, labelPrefix, suffix, minVal, maxVal, initialVal, onChanged)
	local frame = Instance.new("Frame")
	frame.Size = UDim2.new(1, -6, 0, 48)
	frame.Position = UDim2.new(0, 0, 0, yPos)
	frame.BackgroundColor3 = Color3.fromRGB(24, 24, 30)
	frame.BorderSizePixel = 0
	frame.Parent = content
	Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 6)

	local fStroke = Instance.new("UIStroke", frame)
	fStroke.Color = Color3.fromRGB(36, 36, 46)
	fStroke.Thickness = 1

	local header = Instance.new("TextLabel")
	header.Size = UDim2.new(1, -20, 0, 18)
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
	track.Position = UDim2.new(0, 10, 0, 30)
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

createSlider(376, "Tamaño Hitbox NPC", " studs", 4, 80, HitboxSizeValue, function(val)
	HitboxSizeValue = val
	if HitboxEnabled then
		updateNpcHitboxes()
	end
end)

createSlider(430, "Distancia acercar M1/Skill", " studs", 1, 20, CombatSnapDistance, function(val)
	CombatSnapDistance = val
end)

createSlider(484, "Radio de detección", " studs", 5, 100, AuraRadius, function(val)
	AuraRadius = val
end)

createSlider(538, "Umbral de vida (HP %)", "%", 1, 100, HpPercentThreshold, function(val)
	HpPercentThreshold = val
end)

-- Aplicar estado inicial por defecto al abrir el script
setCdVisual(true)
applyNoDashBlockCooldown(true)

setM1Visual(true)
applyFastM1Presets(true)

setSnapVisual(CombatSnapEnabled)
setHitboxVisual(HitboxEnabled)
setAuraVisual(KillAuraEnabled)
setStamVisual(InfStaminaEnabled)
setJumpVisual(InfJumpEnabled)
setDayVisual(AlwaysDayEnabled)

applyInfStamina(InfStaminaEnabled)
applyAlwaysDay(AlwaysDayEnabled)

RunService.Heartbeat:Connect(function()
	if AlwaysDayEnabled then
		enforceDaytime()
	end

	if InfStaminaEnabled then
		refillLocalStamina()
	end

	if isHoldingM1 and CombatSnapEnabled then
		performCombatSnapToTarget()
	end

	local now = os.clock()
	if now - lastScanTick >= scanInterval then
		lastScanTick = now
		collectAliveNpcs()
		syncTargetSummary()
		if HitboxEnabled then
			updateNpcHitboxes()
		end
		if KillAuraEnabled then
			runAuraPass()
		end
	end
end)

screenGui.Destroying:Connect(function()
	restoreAllHitboxes()
end)

collectAliveNpcs()
syncTargetSummary()
if HitboxEnabled then
	updateNpcHitboxes()
end
