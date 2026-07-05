-- weather_controls v14.7 FULL (MODULAR - OPTIMIZED)
-- Split into loadable modules to avoid register overflow

if not shared then return warn("No shared, no script.") end

-- ═══════════════════════════════════════════════
-- CORE SETUP
-- ═══════════════════════════════════════════════
local LocalPlayer = game:GetService("Players").LocalPlayer
local CoreGui = game:GetService("CoreGui")
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

-- Cleanup old instances
local function cleanupOld()
	for _, gui in ipairs(PlayerGui:GetChildren()) do
		if gui.Name:find("WeatherControls") or gui.Name:find("Crosshair") or gui.Name:find("Fov") or gui.Name:find("SilentFov") then
			pcall(function() gui:Destroy() end)
		end
	end
	for _, part in ipairs(game:GetService("Workspace"):GetChildren()) do
		if part.Name == "ClientWeatherEmitter" or part.Name == "ClientTrailGhost" then
			pcall(function() part:Destroy() end)
		end
	end
	for _, fx in ipairs(game:GetService("Lighting"):GetChildren()) do
		if fx.Name == "WorldTint" then pcall(function() fx:Destroy() end) end
	end
end

cleanupOld()

-- Shutdown signal
local SHUTDOWN_NAME = "WeatherControlsShutdown_v14_7"
local existing = CoreGui:FindFirstChild(SHUTDOWN_NAME) or PlayerGui:FindFirstChild(SHUTDOWN_NAME)
if existing and existing:IsA("BindableEvent") then
	pcall(function() existing:Fire() end)
	pcall(function() existing:Destroy() end)
	task.wait(0.05)
end

local shutdownSignal = Instance.new("BindableEvent")
shutdownSignal.Name = SHUTDOWN_NAME
local okCore = pcall(function() shutdownSignal.Parent = CoreGui end)
if not okCore then shutdownSignal.Parent = PlayerGui end

-- Connection tracker
local allConnections = {}
local function track(conn)
	if conn then table.insert(allConnections, conn) end
	return conn
end

-- ═══════════════════════════════════════════════
-- CONFIG STATE
-- ═══════════════════════════════════════════════
local state = {
	-- Weather
	enabled = true, effect = "Snow", color = Color3.fromRGB(255, 255, 255),
	rateMul = 1, lifeMul = 1, timeScale = 1,
	-- World tint
	worldTint = false, worldColor = Color3.fromRGB(255, 150, 205), worldIntensity = 0.5,
	-- Crosshair
	chEnabled = true, chLength = 14, chSpacing = 6, chThickness = 3,
	chTransparency = 0, chSpin = 0, chColor = Color3.fromRGB(255, 255, 255),
	-- Trail
	trailEnabled = false, trailRate = 30, trailLifetime = 0.5,
	trailTransparency = 0, trailColor = Color3.fromRGB(255, 255, 255),
	-- Panel
	panelTransparency = 0,
	-- FOV / Fullbright
	fovEnabled = false, fovValue = 70, fullbright = false,
	-- Keybind
	toggleKey = Enum.KeyCode.RightControl,
	-- Theme
	themeColor = Color3.fromRGB(66, 135, 245),
	-- Aimbot
	aimbotEnabled = false, aimbotFov = 150, aimbotSmooth = 60,
	aimPart = "Head", aimbotKeyCode = Enum.KeyCode.E,
	aimbotKeyMouse = Enum.UserInputType.None, aimbotMode = "Hold",
	showFov = true, teamCheck = true, visibleCheck = true,
	-- Silent aim
	silentEnabled = false, silentChance = 80, silentFov = 200,
	showSilentFov = false, silentOnClick = true,
	silentKeyCode = Enum.KeyCode.Q, silentKeyMouse = Enum.UserInputType.None,
	silentMode = "Hold",
	-- Triggerbot
	triggerEnabled = false, triggerDelay = 0.1,
	triggerKeyCode = Enum.KeyCode.T, triggerKeyMouse = Enum.UserInputType.None,
	triggerMode = "Hold",
	-- ESP
	espEnabled = true, espBox = true, espBoxColor = Color3.fromRGB(255, 255, 255),
	espName = true, espNameColor = Color3.fromRGB(255, 255, 255),
	espHealth = true, espDistance = true, espWeapon = true,
	espWeaponColor = Color3.fromRGB(230, 230, 230), espTracer = true,
	espTracerColor = Color3.fromRGB(255, 255, 255), espTracerOrigin = "Bottom",
	espHeadDot = true, espHeadDotColor = Color3.fromRGB(255, 255, 255),
	-- Skins
	skinsEnabled = true,
	-- Visual obscuration
	hideSmokeEnabled = false, hideFlashEnabled = false,
	-- AC Bypass & Unlocker
	acBypassEnabled = false,
	skinUnlockerEnabled = false,
	-- Charm
	charmEnabled = false,
	charmColor = Color3.fromRGB(255, 100, 255),
	charmMetallic = false,
	charmTransparency = 0,
	charmGhostTrail = false,
	charmGhostCount = 15,
	charmGhostSpacing = 0.1,
	charmGhostLifetime = 0.5,
}

local aimbotToggleActive = false
local silentToggleActive = false
local triggerToggleActive = false

local acBypassActive = false
local skinUnlockerActive = false

-- ═══════════════════════════════════════════════
-- CONFIG PERSISTENCE
-- ═══════════════════════════════════════════════
local _http = game:GetService("HttpService")
local _stateCfgFile = "wc_v14_7_state.json"

local function _serializeState()
	local out = {}
	for k, v in pairs(state) do
		local t = typeof(v)
		if t == "boolean" or t == "number" or t == "string" then
			out[k] = v
		elseif t == "Color3" then
			out[k] = { r = v.R, g = v.G, b = v.B }
		elseif t == "EnumItem" then
			out[k .. "__enum"] = tostring(v)
		end
	end
	return out
end

local function _deserializeState(raw)
	for k, v in pairs(raw) do
		if k:sub(-6) == "__enum" then
			local realKey = k:sub(1, -7)
			pcall(function()
				local parts = v:split(".")
				if #parts == 3 then
					state[realKey] = Enum[parts[2]][parts[3]]
				end
			end)
		elseif type(v) == "table" and v.r then
			if state[k] ~= nil then
				state[k] = Color3.new(v.r, v.g, v.b)
			end
		elseif type(v) == "boolean" or type(v) == "number" or type(v) == "string" then
			if state[k] ~= nil then
				state[k] = v
			end
		end
	end
end

local function saveConfig()
	if not writefile then return end
	local ok, enc = pcall(_http.JSONEncode, _http, _serializeState())
	if ok then pcall(writefile, _stateCfgFile, enc) end
end

local function loadStateConfig()
	if not isfile or not readfile then return end
	local ok1, ex = pcall(isfile, _stateCfgFile)
	if not ok1 or not ex then return end
	local ok2, raw = pcall(readfile, _stateCfgFile)
	if not ok2 or not raw or raw == "" then return end
	local ok3, dec = pcall(_http.JSONDecode, _http, raw)
	if not ok3 or not dec then return end
	_deserializeState(dec)
end

loadStateConfig()

-- ═══════════════════════════════════════════════
-- SERVICES
-- ═══════════════════════════════════════════════
local _plrs = game:GetService("Players")
local _rs = game:GetService("ReplicatedStorage")
local _run = game:GetService("RunService")
local _ws = game:GetService("Workspace")
local _lighting = game:GetService("Lighting")
local _uis = game:GetService("UserInputService")
local _tweenService = game:GetService("TweenService")
local _lp = _plrs.LocalPlayer
local camera = _ws.CurrentCamera

local origBrightness = _lighting.Brightness
local origClockTime = _lighting.ClockTime
local origGlobalShadows = _lighting.GlobalShadows

-- ═══════════════════════════════════════════════
-- WEATHER PRESETS
-- ═══════════════════════════════════════════════
local SNOW_TEXTURE = "rbxasset://textures/particles/smoke_main.dds"
local RAIN_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"
local LEAF_TEXTURE = ""

local AUTUMN_COLORS = ColorSequence.new({
	ColorSequenceKeypoint.new(0.00, Color3.fromRGB(255, 150, 40)),
	ColorSequenceKeypoint.new(0.45, Color3.fromRGB(225, 90, 30)),
	ColorSequenceKeypoint.new(1.00, Color3.fromRGB(255, 200, 70)),
})

local PRESETS = {
	Snow = {
		Texture = SNOW_TEXTURE, BaseRate = 320,
		Speed = NumberRange.new(2, 4.5), LifeMin = 10, LifeMax = 16,
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0,   0.08, 0.03),
			NumberSequenceKeypoint.new(0.5, 0.16, 0.06),
			NumberSequenceKeypoint.new(1,   0.06, 0.02),
		}),
		Squash = NumberSequence.new(0),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0,    1),
			NumberSequenceKeypoint.new(0.1,  0.15),
			NumberSequenceKeypoint.new(0.85, 0.2),
			NumberSequenceKeypoint.new(1,    1),
		}),
		Rotation = NumberRange.new(-180, 180), RotSpeed = NumberRange.new(-15, 15),
		Drag = 1, SpreadAngle = Vector2.new(15, 15),
		Acceleration = Vector3.new(0.5, -5, 0.3), Light = 0.35,
	},
	Rain = {
		Texture = RAIN_TEXTURE, BaseRate = 380,
		Speed = NumberRange.new(60, 80), LifeMin = 1.0, LifeMax = 1.6,
		Size = NumberSequence.new(0.55), Squash = NumberSequence.new(5),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0,   0.8),
			NumberSequenceKeypoint.new(0.1, 0.25),
			NumberSequenceKeypoint.new(0.9, 0.25),
			NumberSequenceKeypoint.new(1,   0.9),
		}),
		Rotation = NumberRange.new(0, 0), RotSpeed = NumberRange.new(0, 0),
		Drag = 0, SpreadAngle = Vector2.new(2, 2),
		Acceleration = Vector3.new(0, -45, 0), Light = 0.1,
	},
	Leaves = {
		Texture = LEAF_TEXTURE, BaseRate = 150,
		Speed = NumberRange.new(3, 6), LifeMin = 7, LifeMax = 12,
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0,   0.5,  0.15),
			NumberSequenceKeypoint.new(0.5, 0.75, 0.2),
			NumberSequenceKeypoint.new(1,   0.45, 0.1),
		}),
		Squash = NumberSequence.new({
			NumberSequenceKeypoint.new(0,   0),
			NumberSequenceKeypoint.new(0.5, 0.35),
			NumberSequenceKeypoint.new(1,   0),
		}),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0,    0.5),
			NumberSequenceKeypoint.new(0.08, 0),
			NumberSequenceKeypoint.new(0.9,  0),
			NumberSequenceKeypoint.new(1,    0.9),
		}),
		Rotation = NumberRange.new(-180, 180), RotSpeed = NumberRange.new(-55, 55),
		Drag = 1, SpreadAngle = Vector2.new(35, 35),
		Acceleration = Vector3.new(2, -6, 1), Light = 0.3,
	},
}

local EMITTER_HEIGHT = 18
local EMITTER_BOX_SIZE = 75
local EMITTER_BOX_TALL = 40
local TRAIL_MATERIAL = Enum.Material.Neon

local weatherPart, emitter, trackConn, colorCorrection = nil, nil, nil, nil
local chHolder, chLines, spinConn, chAngle = nil, nil, nil, 0
local trailConn, trailAccum = nil, 0

-- ═══════════════════════════════════════════════
-- WEATHER ENGINE
-- ═══════════════════════════════════════════════
local function applyEmitterParams()
	if not emitter then return end
	local p = PRESETS[state.effect] or PRESETS["Snow"]
	emitter.Texture = p.Texture
	emitter.Speed = p.Speed
	emitter.Size = p.Size
	emitter.Squash = p.Squash
	emitter.Transparency = p.Transparency
	emitter.Rotation = p.Rotation
	emitter.RotSpeed = p.RotSpeed
	emitter.Drag = p.Drag
	emitter.SpreadAngle = p.SpreadAngle
	emitter.Acceleration = p.Acceleration
	emitter.LightEmission = p.Light
	emitter.LightInfluence = 0
	emitter.Rate = p.BaseRate * state.rateMul
	emitter.Lifetime = NumberRange.new(p.LifeMin * state.lifeMul, p.LifeMax * state.lifeMul)
	emitter.TimeScale = state.timeScale
	if state.effect == "Leaves" and state.color == Color3.new(1, 1, 1) then
		emitter.Color = AUTUMN_COLORS
	else
		emitter.Color = ColorSequence.new(state.color)
	end
end

local function buildEmitter()
	weatherPart = Instance.new("Part")
	weatherPart.Name = "ClientWeatherEmitter"
	weatherPart.Size = Vector3.new(EMITTER_BOX_SIZE, EMITTER_BOX_TALL, EMITTER_BOX_SIZE)
	weatherPart.Transparency = 1
	weatherPart.Anchored = true
	weatherPart.CanCollide = false
	weatherPart.CanQuery = false
	weatherPart.CanTouch = false
	weatherPart.Massless = true
	weatherPart.Parent = _ws
	
	emitter = Instance.new("ParticleEmitter")
	emitter.EmissionDirection = Enum.NormalId.Bottom
	emitter.Enabled = true
	emitter.Parent = weatherPart
	
	applyEmitterParams()
	
	trackConn = track(_run.RenderStepped:Connect(function()
		if weatherPart and weatherPart.Parent then
			local o = camera.CFrame.Position
			weatherPart.CFrame = CFrame.new(o.X, o.Y + EMITTER_HEIGHT, o.Z)
		end
	end))
end

local function destroyEmitter()
	if trackConn then pcall(function() trackConn:Disconnect() end); trackConn = nil end
	if emitter then emitter:Destroy(); emitter = nil end
	if weatherPart then weatherPart:Destroy(); weatherPart = nil end
end

local function refreshWeather()
	destroyEmitter()
	if state.enabled then buildEmitter() end
end

-- ═══════════════════════════════════════════════
-- WORLD TINT
-- ═══════════════════════════════════════════════
local function applyWorldTint()
	if not colorCorrection then return end
	local s = state.worldIntensity
	colorCorrection.TintColor = Color3.new(1,1,1):Lerp(state.worldColor, s * 0.6)
	colorCorrection.Saturation = s * 0.25
	colorCorrection.Brightness = 0
end

local function refreshWorldTint()
	if state.worldTint then
		if not colorCorrection then
			colorCorrection = Instance.new("ColorCorrectionEffect")
			colorCorrection.Name = "WorldTint"
			colorCorrection.Parent = _lighting
		end
		applyWorldTint()
	else
		if colorCorrection then colorCorrection:Destroy(); colorCorrection = nil end
	end
end

-- ═══════════════════════════════════════════════
-- CROSSHAIR
-- ═══════════════════════════════════════════════
local crosshairGui = Instance.new("ScreenGui")
crosshairGui.Name = "CrosshairGui"
crosshairGui.ResetOnSpawn = false
crosshairGui.IgnoreGuiInset = true
crosshairGui.Parent = PlayerGui

local function updateCrosshair()
	if not chHolder then return end
	local L, S, T = state.chLength, state.chSpacing, state.chThickness
	chLines.top.Size = UDim2.fromOffset(T, L)
	chLines.top.Position = UDim2.new(0.5, 0, 0.5, -S)
	chLines.bottom.Size = UDim2.fromOffset(T, L)
	chLines.bottom.Position = UDim2.new(0.5, 0, 0.5, S)
	chLines.left.Size = UDim2.fromOffset(L, T)
	chLines.left.Position = UDim2.new(0.5, -S, 0.5, 0)
	chLines.right.Size = UDim2.fromOffset(L, T)
	chLines.right.Position = UDim2.new(0.5, S, 0.5, 0)
	for _, line in pairs(chLines) do
		line.BackgroundColor3 = state.chColor
		line.BackgroundTransparency = state.chTransparency
	end
end

local function buildCrosshair()
	chHolder = Instance.new("Frame")
	chHolder.Name = "Crosshair"
	chHolder.AnchorPoint = Vector2.new(0.5, 0.5)
	chHolder.Position = UDim2.fromScale(0.5, 0.5)
	chHolder.Size = UDim2.fromOffset(0, 0)
	chHolder.BackgroundTransparency = 1
	chHolder.Parent = crosshairGui
	
	chLines = {}
	local anchors = {
		top = Vector2.new(0.5, 1), bottom = Vector2.new(0.5, 0),
		left = Vector2.new(1, 0.5), right = Vector2.new(0, 0.5),
	}
	for name, anchor in pairs(anchors) do
		local line = Instance.new("Frame")
		line.Name = name
		line.AnchorPoint = anchor
		line.BackgroundColor3 = state.chColor
		line.BorderSizePixel = 0
		line.Parent = chHolder
		chLines[name] = line
	end
	updateCrosshair()
end

local function refreshCrosshair()
	if state.chEnabled then
		if not chHolder then buildCrosshair() end
		updateCrosshair()
		if not spinConn then
			spinConn = track(_run.RenderStepped:Connect(function(dt)
				if chHolder and state.chSpin ~= 0 then
					chAngle = (chAngle + state.chSpin * dt) % 360
					chHolder.Rotation = chAngle
				end
			end))
		end
	else
		if spinConn then pcall(function() spinConn:Disconnect() end); spinConn = nil end
		if chHolder then chHolder:Destroy(); chHolder = nil end
	end
end

-- ═══════════════════════════════════════════════
-- TRAIL
-- ═══════════════════════════════════════════════
local function createGhost(part)
	if not part or not part.Parent then return end
	local ghost = Instance.new("Part")
	ghost.Name = "ClientTrailGhost"
	ghost.Size = part.Size
	ghost.CFrame = part.CFrame
	ghost.Material = TRAIL_MATERIAL
	ghost.Color = state.trailColor
	ghost.Transparency = state.trailTransparency
	ghost.CanCollide = false
	ghost.Anchored = true
	ghost.Massless = true
	ghost.CastShadow = false
	ghost.Parent = _ws
	
	local tw = _tweenService:Create(ghost, TweenInfo.new(state.trailLifetime, Enum.EasingStyle.Linear), {Transparency = 1})
	tw:Play()
	tw.Completed:Connect(function() ghost:Destroy() end)
end

local function updateTrail(dt)
	trailAccum = trailAccum + dt
	local interval = 1 / math.max(state.trailRate, 1)
	while trailAccum >= interval do
		trailAccum = trailAccum - interval
		local character = _lp.Character
		if character then
			for _, desc in ipairs(character:GetDescendants()) do
				if desc:IsA("BasePart") then createGhost(desc) end
			end
		end
	end
end

local function refreshTrail()
	if state.trailEnabled then
		if not trailConn then trailConn = track(_run.RenderStepped:Connect(updateTrail)) end
	else
		if trailConn then pcall(function() trailConn:Disconnect() end); trailConn = nil end
	end
end

-- ═══════════════════════════════════════════════
-- FOV / FULLBRIGHT
-- ═══════════════════════════════════════════════
local function refreshFOV()
	if state.fovEnabled then camera.FieldOfView = state.fovValue
	else camera.FieldOfView = 70 end
end

local function refreshFullbright()
	if state.fullbright then
		_lighting.Brightness = 2
		_lighting.ClockTime = 14
		_lighting.GlobalShadows = false
	else
		_lighting.Brightness = origBrightness
		_lighting.ClockTime = origClockTime
		_lighting.GlobalShadows = origGlobalShadows
	end
end

-- ═══════════════════════════════════════════════
-- CHARM SYSTEM
-- ═══════════════════════════════════════════════
local charmConn = nil
local ghostTrailConn = nil
local originalColors = {}
local originalMaterials = {}
local originalTransparencies = {}
local ghostTrailAccum = 0
local activeGhosts = {}

local function applyCharmToModel(model)
	if not model or not model:IsA("Model") then return end
	
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") or desc:IsA("MeshPart") or desc:IsA("Part") then
			local key = desc:GetFullName()
			
			if not originalColors[key] then
				originalColors[key] = desc.Color
				originalMaterials[key] = desc.Material
				originalTransparencies[key] = desc.Transparency
			end
			
			desc.Color = state.charmColor
			desc.Transparency = math.clamp(state.charmTransparency, 0, 1)
			
			if state.charmMetallic then
				desc.Material = Enum.Material.Neon
			end
		end
	end
end

local function restoreOriginalColors(model)
	if not model or not model:IsA("Model") then return end
	
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") or desc:IsA("MeshPart") or desc:IsA("Part") then
			local key = desc:GetFullName()
			
			if originalColors[key] then
				desc.Color = originalColors[key]
			end
			
			if originalMaterials[key] then
				desc.Material = originalMaterials[key]
			end
			
			if originalTransparencies[key] then
				desc.Transparency = originalTransparencies[key]
			end
		end
	end
end

local function createGhostViewModel(model, offsetIndex)
	if not model or not model:IsA("Model") then return end
	
	local ghost = Instance.new("Model")
	ghost.Name = "CharmGhost"
	ghost.Parent = _ws
	
	local offset = camera.CFrame.LookVector * (state.charmGhostSpacing * offsetIndex)
	
	for _, part in ipairs(model:GetDescendants()) do
		if part:IsA("BasePart") or part:IsA("MeshPart") or part:IsA("Part") then
			local ghostPart = part:Clone()
			ghostPart.Anchored = true
			ghostPart.CanCollide = false
			ghostPart.CanQuery = false
			ghostPart.CanTouch = false
			ghostPart.Massless = true
			ghostPart.CastShadow = false
			
			ghostPart.Color = state.charmColor
			ghostPart.Material = state.charmMetallic and Enum.Material.Neon or ghostPart.Material
			
			local baseTransparency = 0.3 + (offsetIndex / state.charmGhostCount) * 0.6
			ghostPart.Transparency = math.clamp(baseTransparency, 0, 0.95)
			
			ghostPart.CFrame = part.CFrame + offset
			ghostPart.Parent = ghost
			
			for _, child in ipairs(ghostPart:GetChildren()) do
				if not child:IsA("SpecialMesh") and not child:IsA("Decal") then
					child:Destroy()
				end
			end
		end
	end
	
	table.insert(activeGhosts, {model = ghost, created = tick()})
	
	task.delay(state.charmGhostLifetime, function()
		if ghost and ghost.Parent then
			local fadeDuration = 0.2
			local startTime = tick()
			
			while tick() - startTime < fadeDuration do
				local alpha = (tick() - startTime) / fadeDuration
				for _, part in ipairs(ghost:GetDescendants()) do
					if part:IsA("BasePart") then
						local baseTransparency = 0.3 + (offsetIndex / state.charmGhostCount) * 0.6
						part.Transparency = math.clamp(baseTransparency + alpha * (1 - baseTransparency), 0, 1)
					end
				end
				task.wait()
			end
			
			ghost:Destroy()
		end
	end)
end

local function cleanupGhosts()
	for _, ghostData in ipairs(activeGhosts) do
		if ghostData.model and ghostData.model.Parent then
			ghostData.model:Destroy()
		end
	end
	activeGhosts = {}
end

local function updateGhostTrail(dt)
	if not state.charmGhostTrail then return end
	
	ghostTrailAccum = ghostTrailAccum + dt
	local interval = 0.05
	
	if ghostTrailAccum >= interval then
		ghostTrailAccum = 0
		
		local viewModel = findFirstPersonViewModel()
		if viewModel then
			for i = 1, state.charmGhostCount do
				createGhostViewModel(viewModel, i)
			end
		end
	end
	
	for i = #activeGhosts, 1, -1 do
		if not activeGhosts[i].model or not activeGhosts[i].model.Parent then
			table.remove(activeGhosts, i)
		end
	end
end

local function findFirstPersonViewModel()
	local viewModels = _ws:FindFirstChild("ViewModels")
	if not viewModels then return nil end
	
	local firstPerson = viewModels:FindFirstChild("FirstPerson")
	if not firstPerson then return nil end
	
	for _, child in ipairs(firstPerson:GetChildren()) do
		if child:IsA("Model") then
			return child
		end
	end
	
	return nil
end

local function refreshCharm()
	if state.charmEnabled then
		if not charmConn then
			charmConn = track(_run.RenderStepped:Connect(function()
				local viewModel = findFirstPersonViewModel()
				if viewModel then
					applyCharmToModel(viewModel)
				end
			end))
		end
	else
		if charmConn then
			pcall(function() charmConn:Disconnect() end)
			charmConn = nil
		end
		
		local viewModel = findFirstPersonViewModel()
		if viewModel then
			restoreOriginalColors(viewModel)
		end
		
		originalColors = {}
		originalMaterials = {}
		originalTransparencies = {}
	end
	
	if state.charmGhostTrail then
		if not ghostTrailConn then
			ghostTrailConn = track(_run.RenderStepped:Connect(updateGhostTrail))
		end
	else
		if ghostTrailConn then
			pcall(function() ghostTrailConn:Disconnect() end)
			ghostTrailConn = nil
		end
		cleanupGhosts()
	end
end

-- ═══════════════════════════════════════════════
-- HELPERS: TEAM / VISIBILITY
-- ═══════════════════════════════════════════════
local function isSameTeam(otherPlayer)
	if not state.teamCheck then return false end
	if not otherPlayer then return false end
	if _lp.Team ~= nil and otherPlayer.Team ~= nil and _lp.Team == otherPlayer.Team then return true end
	local ok1, tc1 = pcall(function() return _lp.TeamColor end)
	local ok2, tc2 = pcall(function() return otherPlayer.TeamColor end)
	if ok1 and ok2 and tc1 and tc2 and tc1 == tc2 and (_lp.Team ~= nil or otherPlayer.Team ~= nil) then return true end
	return false
end

local function isBehindWall(targetPart)
	if not state.visibleCheck then return false end
	if not targetPart then return true end
	local origin = camera.CFrame.Position
	local direction = targetPart.Position - origin
	if direction.Magnitude < 0.1 then return false end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true
	local ignore = {}
	if _lp.Character then table.insert(ignore, _lp.Character) end
	if targetPart.Parent then table.insert(ignore, targetPart.Parent) end
	if weatherPart then table.insert(ignore, weatherPart) end
	params.FilterDescendantsInstances = ignore
	local result = _ws:Raycast(origin, direction, params)
	return result ~= nil
end

-- ═══════════════════════════════════════════════
-- AIMBOT
-- ═══════════════════════════════════════════════
local function getNearestPart(plr, partName)
	local char = plr.Character
	if not char then return nil end
	if partName == "Random" then
		local parts = {}
		for _, v in ipairs(char:GetChildren()) do
			if v:IsA("BasePart") then table.insert(parts, v) end
		end
		if #parts == 0 then return char:FindFirstChild("HumanoidRootPart") end
		return parts[math.random(1, #parts)]
	end
	if partName == "Torso" then
		return char:FindFirstChild("Torso") or char:FindFirstChild("UpperTorso") or char:FindFirstChild("Chest")
	end
	return char:FindFirstChild(partName) or char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart")
end

local function getClosestTarget(fovOverride)
	local radius = fovOverride or state.aimbotFov
	local closest, closestDist = nil, radius
	local origin = _uis:GetMouseLocation()
	for _, plr in ipairs(_plrs:GetPlayers()) do
		if plr ~= _lp and plr.Character and not isSameTeam(plr) then
			local part = getNearestPart(plr, state.aimPart)
			local hum = plr.Character:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 and part then
				local pos, onScreen = camera:WorldToViewportPoint(part.Position)
				if onScreen then
					local dist = (Vector2.new(pos.X, pos.Y) - origin).Magnitude
					if dist < closestDist and not isBehindWall(part) then
						closest, closestDist = part, dist
					end
				end
			end
		end
	end
	return closest
end

local aimConn = nil

local function aimKeyLabel()
	if state.aimbotKeyCode ~= Enum.KeyCode.Unknown then return state.aimbotKeyCode.Name end
	if state.aimbotKeyMouse ~= Enum.UserInputType.None then return state.aimbotKeyMouse.Name end
	return "None"
end

local function silentKeyLabel()
	if state.silentKeyCode ~= Enum.KeyCode.Unknown then return state.silentKeyCode.Name end
	if state.silentKeyMouse ~= Enum.UserInputType.None then return state.silentKeyMouse.Name end
	return "None"
end

local function triggerKeyLabel()
	if state.triggerKeyCode ~= Enum.KeyCode.Unknown then return state.triggerKeyCode.Name end
	if state.triggerKeyMouse ~= Enum.UserInputType.None then return state.triggerKeyMouse.Name end
	return "None"
end

local function inputMatchesAimKey(input)
	if state.aimbotKeyCode ~= Enum.KeyCode.Unknown then
		return input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == state.aimbotKeyCode
	elseif state.aimbotKeyMouse ~= Enum.UserInputType.None then
		return input.UserInputType == state.aimbotKeyMouse
	end
	return false
end

local function inputMatchesSilentKey(input)
	if state.silentKeyCode ~= Enum.KeyCode.Unknown then
		return input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == state.silentKeyCode
	elseif state.silentKeyMouse ~= Enum.UserInputType.None then
		return input.UserInputType == state.silentKeyMouse
	end
	return false
end

local function inputMatchesTriggerKey(input)
	if state.triggerKeyCode ~= Enum.KeyCode.Unknown then
		return input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == state.triggerKeyCode
	elseif state.triggerKeyMouse ~= Enum.UserInputType.None then
		return input.UserInputType == state.triggerKeyMouse
	end
	return false
end

local function isAimKeyDown()
	if state.aimbotKeyCode ~= Enum.KeyCode.Unknown then return _uis:IsKeyDown(state.aimbotKeyCode) end
	if state.aimbotKeyMouse ~= Enum.UserInputType.None then return _uis:IsMouseButtonPressed(state.aimbotKeyMouse) end
	return false
end

local function isSilentKeyDown()
	if state.silentKeyCode ~= Enum.KeyCode.Unknown then return _uis:IsKeyDown(state.silentKeyCode) end
	if state.silentKeyMouse ~= Enum.UserInputType.None then return _uis:IsMouseButtonPressed(state.silentKeyMouse) end
	return false
end

local function isTriggerKeyDown()
	if state.triggerKeyCode ~= Enum.KeyCode.Unknown then return _uis:IsKeyDown(state.triggerKeyCode) end
	if state.triggerKeyMouse ~= Enum.UserInputType.None then return _uis:IsMouseButtonPressed(state.triggerKeyMouse) end
	return false
end

local function isAimbotActive()
	if not state.aimbotEnabled then return false end
	if state.aimbotMode == "Always" then return true end
	if state.aimbotMode == "Toggle" then return aimbotToggleActive end
	return isAimKeyDown()
end

local function isSilentActive()
	if not state.silentEnabled then return false end
	if state.silentMode == "Always" then return true end
	if state.silentMode == "Toggle" then return silentToggleActive end
	return isSilentKeyDown()
end

local function isTriggerActive()
	if not state.triggerEnabled then return false end
	if state.triggerMode == "Always" then return true end
	if state.triggerMode == "Toggle" then return triggerToggleActive end
	return isTriggerKeyDown()
end

local function aimAtTarget(target)
	if not target then return end
	if typeof(mousemoverel) ~= "function" then return end
	local pos, onScreen = camera:WorldToViewportPoint(target.Position)
	if not onScreen then return end
	local origin = _uis:GetMouseLocation()
	local alpha = math.clamp(state.aimbotSmooth / 100, 0.005, 2)
	local delta = (Vector2.new(pos.X, pos.Y) - origin) * alpha
	mousemoverel(delta.X, delta.Y)
end

local function refreshAimbot()
	if state.aimbotEnabled then
		if not aimConn then
			aimConn = track(_run.RenderStepped:Connect(function()
				if not isAimbotActive() then return end
				local target = getClosestTarget()
				if target then aimAtTarget(target) end
			end))
		end
	else
		if aimConn then pcall(function() aimConn:Disconnect() end); aimConn = nil end
	end
end

-- ═══════════════════════════════════════════════
-- SILENT AIM
-- ═══════════════════════════════════════════════
local silentHooked = false

local function trySilentHook()
	if silentHooked then return true end
	local ok = pcall(function()
		local X = {}
		X.bone = "Head"
		X.range = math.huge
		X.services = { rep = _rs, plr = _plrs }
		X.mod = require(X.services.rep.Modules.Utility)
		X.original = X.mod.Raycast
		X.cam = camera
		X.me = _lp
		
		X.mod.Raycast = function(...)
			if not isSilentActive() then return X.original(...) end
			if state.silentOnClick and not _uis:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
				return X.original(...)
			end
			if math.random(1, 100) > state.silentChance then return X.original(...) end
			
			local args = {...}
			if args[4] ~= 999 then return X.original(...) end
			
			local dir = (args[3] - args[2])
			if dir.Magnitude > 0 and dir.Unit.Y < -0.7 then return X.original(...) end
			
			local cx = X.cam.ViewportSize.X / 2
			local cy = X.cam.ViewportSize.Y / 2
			local winner, record = nil, X.range
			local pool = {}
			
			for _, v in _ws:GetChildren() do
				if v:FindFirstChildOfClass("Humanoid") then pool[#pool+1] = v end
				if v.Name == "HurtEffect" then
					for _, c in v:GetChildren() do
						if c.ClassName ~= "Highlight" then pool[#pool+1] = c end
					end
				end
			end
			
			for _, v in ipairs(pool) do
				if v == X.me.Character then continue end
				if not v:FindFirstChild("HumanoidRootPart") then continue end
				if not v:FindFirstChild(X.bone) then continue end
				
				local p, vis = X.cam:WorldToViewportPoint(v[X.bone].Position)
				if not vis then continue end
				
				local d = (Vector2.new(cx, cy) - Vector2.new(p.X, p.Y)).Magnitude
				if d < record then winner, record = v, d end
			end
			
			if winner and winner:FindFirstChild(X.bone) then
				args[3] = winner[X.bone].Position
			end
			
			return X.original(table.unpack(args))
		end
	end)
	silentHooked = ok
	return ok
end

-- ═══════════════════════════════════════════════
-- TRIGGERBOT
-- ═══════════════════════════════════════════════
local triggerConn, triggerAccum = nil, 0

local function crosshairOverEnemy()
	local mp = _uis:GetMouseLocation()
	local ray = camera:ViewportPointToRay(mp.X, mp.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = { camera }
	if _lp.Character then table.insert(ignore, _lp.Character) end
	if weatherPart then table.insert(ignore, weatherPart) end
	params.FilterDescendantsInstances = ignore
	
	local result = _ws:Raycast(ray.Origin, ray.Direction * 1000, params)
	if result and result.Instance then
		local model = result.Instance:FindFirstAncestorOfClass("Model")
		if model then
			local hum = model:FindFirstChildOfClass("Humanoid")
			local plr = _plrs:GetPlayerFromCharacter(model)
			if hum and hum.Health > 0 and plr and plr ~= _lp then
				if isSameTeam(plr) then return false end
				return true
			end
		end
	end
	return false
end

local function fireClick()
	if typeof(mouse1click) == "function" then
		pcall(mouse1click)
	elseif typeof(mouse1press) == "function" and typeof(mouse1release) == "function" then
		pcall(mouse1press)
		task.wait()
		pcall(mouse1release)
	end
end

local function refreshTriggerbot()
	if state.triggerEnabled then
		if not triggerConn then
			triggerAccum = 0
			triggerConn = track(_run.RenderStepped:Connect(function(dt)
				if not isTriggerActive() then return end
				triggerAccum = triggerAccum + dt
				if triggerAccum >= state.triggerDelay then
					if crosshairOverEnemy() then
						triggerAccum = 0
						fireClick()
					end
				end
			end))
		end
	else
		if triggerConn then pcall(function() triggerConn:Disconnect() end); triggerConn = nil end
	end
end

-- ═══════════════════════════════════════════════
-- AC BYPASS
-- ═══════════════════════════════════════════════
local function initACBypass()
	if acBypassActive then return end
	acBypassActive = true
	
	local _stbl; _stbl = hookfunction(getrenv().setmetatable, newcclosure(function(tbl, mt)
		if mt and typeof(mt) == "table" and rawget(mt, "__mode") == "kv" then
			local tr = debug.traceback()
			if tr:find("MiscellaneousController") then
				return _stbl({1,2,3}, {})
			end
		end
		return _stbl(tbl, mt)
	end))

	coroutine.wrap(function()
		pcall(function()
			local function _proc(o)
				pcall(function()
					if o:IsA("LocalScript") or o:IsA("ModuleScript") then
						local _s, nm = pcall(function() return o.Name:lower() end)
						if not _s or not nm then return end
						local _tags = {"anticheat","ac","detection","ban","kick","security","moderation"}
						for _i = 1, #_tags do
							if nm:find(_tags[_i]) then
								pcall(function() o.Disabled = true end)
								break
							end
						end
					end
				end)
			end
			pcall(function()
				local _desc = game:GetDescendants()
				for _i = 1, #_desc do _proc(_desc[_i]) end
			end)
			pcall(function() game.DescendantAdded:Connect(_proc) end)
		end)
		pcall(function()
			local _nc = game:GetService("NetworkClient")
			if not _nc then return end
			_nc.ChildAdded:Connect(function(ch)
				pcall(function()
					local _ok, _n = pcall(function() return ch.Name:lower() end)
					if _ok and _n then
						if _n:find("anticheat") or _n:find("detection") then
							pcall(function() ch:Destroy() end)
						end
					end
				end)
			end)
		end)
	end)()

	local _fakeEv
	pcall(function()
		_fakeEv = Instance.new("RemoteEvent")
		_fakeEv.Name = "ClientAlert"
		_fakeEv.Parent = _lp
	end)

	pcall(function()
		local _rf = game:GetService("ReplicatedFirst")
		local _tgt = _rf:WaitForChild("LocalScript3", 10)
		local _ct = 0
		local _gc = getgc(false)
		for _i = 1, #_gc do
			local _fn = _gc[_i]
			if type(_fn) ~= "function" then continue end
			local _ok1, _env = pcall(getfenv, _fn)
			if not _ok1 or type(_env) ~= "table" then continue end
			local _ok2, _scr = pcall(function() return rawget(_env, "script") end)
			if not _ok2 or not _scr or typeof(_scr) ~= "Instance" then continue end
			local _ok3, _ss = pcall(tostring, _scr)
			if not _ok3 then continue end
			if not (_scr == _tgt or (type(_ss) == "string" and _ss:find("LoadingScreen"))) then continue end
			local _ok4, _consts = pcall(debug.getconstants, _fn)
			if not _ok4 or type(_consts) ~= "table" then continue end
			for _j = 1, #_consts do
				local _c = _consts[_j]
				if type(_c) == "string" and (_c:find("TakeTheL") or _c:find("ban") or _c:find("kick")) then
					pcall(function()
						hookfunction(_fn, function() end)
						_ct += 1
					end)
					break
				end
			end
		end
	end)
end

-- ═══════════════════════════════════════════════
-- SKIN UNLOCKER
-- ═══════════════════════════════════════════════
local function initSkinUnlocker()
	if skinUnlockerActive then return end
	skinUnlockerActive = true
	
	task.wait(0.5)
	
	local _pscripts = _lp.PlayerScripts
	local _ctrl = _pscripts.Controllers
	local _mods = _rs:WaitForChild("Modules", 10)
	
	local _enumLib = require(_mods:WaitForChild("EnumLibrary", 10))
	if _enumLib then pcall(function() _enumLib:WaitForEnumBuilder() end) end
	
	local _cosLib = require(_mods:WaitForChild("CosmeticLibrary", 10))
	local _itmLib = require(_mods:WaitForChild("ItemLibrary", 10))
	local _datCtrl = require(_ctrl:WaitForChild("PlayerDataController", 10))
	
	local _eq, _favs = {}, {}
	local _buildingWep, _viewProf = nil, nil
	local _lastWep = nil
	local _fakeInv = {}
	
	local function _mkCosmetic(nm, ctype, opts)
		local _base = _cosLib.Cosmetics[nm]
		if not _base then return nil end
		local _d = {}
		for k, v in pairs(_base) do _d[k] = v end
		_d.Name = nm
		_d.Type = _d.Type or ctype
		_d.Seed = _d.Seed or math.random(1, 1000000)
		if _enumLib then
			local _s, _eid = pcall(_enumLib.ToEnum, _enumLib, nm)
			if _s and _eid then
				_d.Enum = _eid
				_d.ObjectID = _d.ObjectID or _eid
			end
		end
		if opts then
			if opts.inverted ~= nil then _d.Inverted = opts.inverted end
			if opts.favoritesOnly ~= nil then _d.OnlyUseFavorites = opts.favoritesOnly end
		end
		return _d
	end
	
	local _cfgFile = "rivals_unlocker_config.json"
	local _saveLock = false
	
	local function _stripForSave()
		local _out = {}
		for wn, cos in pairs(_eq) do
			_out[wn] = {}
			for ct, cd in pairs(cos) do
				if cd and cd.Name then
					_out[wn][ct] = {
						Name = cd.Name,
						Inverted = cd.Inverted,
						OnlyUseFavorites = cd.OnlyUseFavorites
					}
				end
			end
		end
		return { equipped = _out, favorites = _favs }
	end
	
	local function _loadCfg()
		if not isfile or not readfile then return end
		local _ok1, _ex = pcall(isfile, _cfgFile)
		if not _ok1 or not _ex then return end
		local _ok2, _raw = pcall(readfile, _cfgFile)
		if not _ok2 or not _raw or _raw == "" then return end
		local _ok3, _dec = pcall(_http.JSONDecode, _http, _raw)
		if not _ok3 or not _dec then return end
		if _dec.favorites then
			_favs = _dec.favorites
		end
		if _dec.equipped then
			_eq = {}
			local _cnt = 0
			for wn, cos in pairs(_dec.equipped) do
				_eq[wn] = {}
				for ct, sd in pairs(cos) do
					if sd and sd.Name then
						if _cosLib.Cosmetics[sd.Name] then
							local _cloned = _mkCosmetic(sd.Name, ct, {
								inverted = sd.Inverted,
								favoritesOnly = sd.OnlyUseFavorites
							})
							if _cloned then
								_eq[wn][ct] = _cloned
								_cnt += 1
							end
						end
					end
				end
				if not next(_eq[wn]) then _eq[wn] = nil end
			end
		end
	end
	
	local function _saveCfg()
		if not writefile or _saveLock then return end
		_saveLock = true
		task.spawn(function()
			task.wait(1)
			local _payload = _stripForSave()
			local _ok, _enc = pcall(_http.JSONEncode, _http, _payload)
			if _ok then
				pcall(writefile, _cfgFile, _enc)
			end
			_saveLock = false
		end)
	end
	
	_loadCfg()
	
	local _cosTypes = {"Skin","Wrap","Charm","Dance","Emote"}
	local function _isCosType(cosObj)
		if not cosObj then return false end
		for _, t in ipairs(_cosTypes) do
			if cosObj.Type == t then return true end
		end
		return false
	end
	
	_cosLib.OwnsCosmeticNormally = function(self, inv, nm, wep)
		local c = _cosLib.Cosmetics[nm]
		if c and c.Type == "Skin" then return true end
		return false
	end
	_cosLib.OwnsCosmeticUniversally = function(self, inv, nm, wep)
		local c = _cosLib.Cosmetics[nm]
		if c and c.Type == "Skin" then return true end
		return false
	end
	_cosLib.OwnsCosmeticForWeapon = function(self, inv, nm, wep)
		local c = _cosLib.Cosmetics[nm]
		if c and c.Type == "Skin" then return true end
		return false
	end
	
	local _origOwns = _cosLib.OwnsCosmetic
	_cosLib.OwnsCosmetic = function(self, inv, nm, wep)
		if nm:find("MISSING_") or nm == "Bubble Gun" then
			return _origOwns(self, inv, nm, wep)
		end
		local c = _cosLib.Cosmetics[nm]
		if c and _isCosType(c) then return true end
		return _origOwns(self, inv, nm, wep)
	end
	
	local _origGet = _datCtrl.Get
	_datCtrl.Get = function(self, key)
		local _val = _origGet(self, key)
		if key == "CosmeticInventory" then
			local _prx = {}
			if _val then
				for k, v in pairs(_val) do
					local c = _cosLib.Cosmetics[k]
					if c and _isCosType(c) then _prx[k] = v end
				end
			end
			return setmetatable(_prx, {
				__index = function(t, k)
					local c = _cosLib.Cosmetics[k]
					if c and _isCosType(c) then return true end
					return nil
				end
			})
		end
		if key == "FavoritedCosmetics" then
			local _res = _val and table.clone(_val) or {}
			for wep, fv in pairs(_favs) do
				_res[wep] = _res[wep] or {}
				for nm, isFav in pairs(fv) do
					local c = _cosLib.Cosmetics[nm]
					if c and _isCosType(c) then
						_res[wep][nm] = isFav
					end
				end
			end
			return _res
		end
		return _val
	end
	
	local _origGetWep = _datCtrl.GetWeaponData
	_datCtrl.GetWeaponData = function(self, wn)
		local _d = _origGetWep(self, wn)
		if not _d then return nil end
		local _m = {}
		for k, v in pairs(_d) do _m[k] = v end
		_m.Name = wn
		if _eq[wn] then
			for ct, cd in pairs(_eq[wn]) do
				_m[ct] = cd
			end
		end
		return _m
	end
	
	local _fightCtrl
	pcall(function()
		_fightCtrl = require(_ctrl:WaitForChild("FighterController", 10))
	end)
	
	if hookmetamethod then
		local _remotes = _rs:FindFirstChild("Remotes")
		local _dataRem = _remotes and _remotes:FindFirstChild("Data")
		local _equipRem = _dataRem and _dataRem:FindFirstChild("EquipCosmetic")
		local _favRem = _dataRem and _dataRem:FindFirstChild("FavoriteCosmetic")
		local _repRem = _remotes and _remotes:FindFirstChild("Replication")
		local _fightRem = _repRem and _repRem:FindFirstChild("Fighter")
		local _useItmRem = _fightRem and _fightRem:FindFirstChild("UseItem")
		
		if _equipRem then
			local _onc
			_onc = hookmetamethod(game, "__namecall", function(self, ...)
				if getnamecallmethod() ~= "FireServer" then
					return _onc(self, ...)
				end
				local _a = {...}
				
				if _useItmRem and self == _useItmRem then
					local _oid = _a[1]
					if _fightCtrl then
						pcall(function()
							local _f = _fightCtrl:GetFighter(_lp)
							if _f and _f.Items then
								for _, itm in pairs(_f.Items) do
									if itm:Get("ObjectID") == _oid then
										_lastWep = itm.Name
										break
									end
								end
							end
						end)
					end
				end
				
				if self == _equipRem then
					local _wn = _a[1]
					local _ct = _a[2]
					local _cn = _a[3]
					local _opts = _a[4] or {}
					if _cn and _cn ~= "None" and _cn ~= "" then
						local _inv = _datCtrl:Get("CosmeticInventory")
						if _inv and rawget(_inv, _cn) then
							return _onc(self, ...)
						end
					end
					_eq[_wn] = _eq[_wn] or {}
					if not _cn or _cn == "None" or _cn == "" then
						_eq[_wn][_ct] = nil
						if not next(_eq[_wn]) then _eq[_wn] = nil end
					else
						local _cloned = _mkCosmetic(_cn, _ct, {
							inverted = _opts.IsInverted,
							favoritesOnly = _opts.OnlyUseFavorites
						})
						if _cloned then _eq[_wn][_ct] = _cloned end
					end
					task.defer(function()
						pcall(function() _datCtrl.CurrentData:Replicate("WeaponInventory") end)
					end)
					_saveCfg()
					return
				end
				
				if self == _favRem then
					local _cos = _cosLib.Cosmetics[_a[2]]
					if _cos then
						_favs[_a[1]] = _favs[_a[1]] or {}
						_favs[_a[1]][_a[2]] = _a[3] or nil
						task.spawn(function()
							pcall(function() _datCtrl.CurrentData:Replicate("FavoritedCosmetics") end)
						end)
						_saveCfg()
					end
					return
				end
				
				return _onc(self, ...)
			end)
		end
	end
	
	local _cliItem
	pcall(function()
		_cliItem = require(_lp.PlayerScripts.Modules.ClientReplicatedClasses.ClientFighter.ClientItem)
	end)
	
	if _cliItem and _cliItem._CreateViewModel then
		local _origCVM = _cliItem._CreateViewModel
		_cliItem._CreateViewModel = function(self, vmRef)
			local _wn = self.Name
			local _wp = self.ClientFighter and self.ClientFighter.Player
			_buildingWep = (_wp == _lp) and _wn or nil
			if _wp == _lp and _eq[_wn] then
				local _dk = self:ToEnum("Data")
				if vmRef[_dk] then
					if _eq[_wn].Skin then
						vmRef[_dk][self:ToEnum("Skin")] = _eq[_wn].Skin
						vmRef[_dk][self:ToEnum("Name")] = _eq[_wn].Skin.Name
					end
					if _eq[_wn].Charm then vmRef[_dk][self:ToEnum("Charm")] = _eq[_wn].Charm end
					if _eq[_wn].Wrap then vmRef[_dk][self:ToEnum("Wrap")] = _eq[_wn].Wrap end
				elseif vmRef.Data then
					if _eq[_wn].Skin then vmRef.Data.Skin = _eq[_wn].Skin; vmRef.Data.Name = _eq[_wn].Skin.Name end
					if _eq[_wn].Charm then vmRef.Data.Charm = _eq[_wn].Charm end
					if _eq[_wn].Wrap then vmRef.Data.Wrap = _eq[_wn].Wrap end
				end
			end
			local _r = _origCVM(self, vmRef)
			_buildingWep = nil
			return _r
		end
	end
	
	local _vmMod = _lp.PlayerScripts.Modules.ClientReplicatedClasses.ClientFighter.ClientItem:FindFirstChild("ClientViewModel")
	if _vmMod then
		local _CVM = require(_vmMod)
		local _origNew = _CVM.new
		_CVM.new = function(repData, cliItm)
			local _wp = cliItm.ClientFighter and cliItm.ClientFighter.Player
			local _wn = _buildingWep or cliItm.Name
			if _wp == _lp and _eq[_wn] then
				local _RC = require(_rs.Modules.ReplicatedClass)
				local _dk = _RC:ToEnum("Data")
				repData[_dk] = repData[_dk] or {}
				local _cos = _eq[_wn]
				if _cos.Skin then repData[_dk][_RC:ToEnum("Skin")] = _cos.Skin end
				if _cos.Charm then repData[_dk][_RC:ToEnum("Charm")] = _cos.Charm end
				if _cos.Wrap then repData[_dk][_RC:ToEnum("Wrap")] = _cos.Wrap end
			end
			return _origNew(repData, cliItm)
		end
	end
end

-- ═══════════════════════════════════════════════
-- ESP
-- ═══════════════════════════════════════════════
local hasDrawing = (typeof(Drawing) == "table" or typeof(Drawing) == "userdata") and typeof(Drawing.new) == "function"
local ESP_Pool = {}
local FOV_Drawing = nil
local Silent_FOV_Drawing = nil

local function getHealth(plr)
	local char = plr.Character
	if not char then return 1 end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum and hum.MaxHealth > 0 then return math.clamp(hum.Health / hum.MaxHealth, 0, 1) end
	return 1
end

local function getDistanceFromLocal(plr)
	local char = plr.Character
	local lc = _lp.Character
	if not char or not lc then return 0 end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	local lhrp = lc:FindFirstChild("HumanoidRootPart")
	if not hrp or not lhrp then return 0 end
	return (hrp.Position - lhrp.Position).Magnitude
end

local function getEquippedWeapon(plr)
	local char = plr.Character
	if not char then return "" end
	for _, obj in ipairs(char:GetChildren()) do
		if obj:IsA("Model") and (
			obj:FindFirstChild("WeaponData") or obj:FindFirstChild("Muzzle") or
			obj:FindFirstChild("Receiver") or obj:FindFirstChild("Settings")
		) then
			local attrib = obj:GetAttribute("WeaponName") or obj:GetAttribute("Name") or obj:GetAttribute("ItemName")
			if attrib and tostring(attrib) ~= "" then return tostring(attrib) end
			local df = obj:FindFirstChild("WeaponData") or obj:FindFirstChild("Settings")
			if df then
				local nv = df:FindFirstChild("WeaponName") or df:FindFirstChild("Name") or df:FindFirstChild("Type")
				if nv and nv:IsA("ValueBase") then return tostring(nv.Value) end
			end
			if obj.Name ~= "Weapon" and obj.Name ~= "Gun" and obj.Name ~= "Equipped" and obj.Name ~= "Tool" then
				return obj.Name
			end
			return "Firearm"
		end
	end
	local tool = char:FindFirstChildOfClass("Tool")
	if tool then return tool.Name end
	return ""
end

local function createESPDrawings(plr)
	local d = {}
	d.Box_Outline = Drawing.new("Square")
	d.Box_Outline.Visible = false
	d.Box_Outline.Filled = false
	d.Box_Outline.Color = state.espBoxColor
	d.Box_Outline.Thickness = 1.5
	d.Box_Outline.ZIndex = 3

	d.Box_Fill = Drawing.new("Square")
	d.Box_Fill.Visible = false
	d.Box_Fill.Filled = true
	d.Box_Fill.Color = Color3.fromRGB(0, 0, 0)
	d.Box_Fill.Transparency = 0.7
	d.Box_Fill.ZIndex = 2

	d.Health_Bar_BG = Drawing.new("Line")
	d.Health_Bar_BG.Visible = false
	d.Health_Bar_BG.Color = Color3.fromRGB(40, 40, 40)
	d.Health_Bar_BG.Thickness = 2
	d.Health_Bar_BG.ZIndex = 3

	d.Health_Bar = Drawing.new("Line")
	d.Health_Bar.Visible = false
	d.Health_Bar.Color = Color3.fromRGB(0, 255, 0)
	d.Health_Bar.Thickness = 2
	d.Health_Bar.ZIndex = 4

	d.Name_Text = Drawing.new("Text")
	d.Name_Text.Visible = false
	d.Name_Text.Color = state.espNameColor
	d.Name_Text.Size = 13
	d.Name_Text.Center = true
	d.Name_Text.Outline = true
	d.Name_Text.ZIndex = 3

	d.Distance_Text = Drawing.new("Text")
	d.Distance_Text.Visible = false
	d.Distance_Text.Color = Color3.fromRGB(200, 200, 200)
	d.Distance_Text.Size = 12
	d.Distance_Text.Center = true
	d.Distance_Text.Outline = true
	d.Distance_Text.ZIndex = 3

	d.Weapon_Text = Drawing.new("Text")
	d.Weapon_Text.Visible = false
	d.Weapon_Text.Color = state.espWeaponColor
	d.Weapon_Text.Size = 12
	d.Weapon_Text.Center = true
	d.Weapon_Text.Outline = true
	d.Weapon_Text.ZIndex = 3

	d.Tracer_Line = Drawing.new("Line")
	d.Tracer_Line.Visible = false
	d.Tracer_Line.Color = state.espTracerColor
	d.Tracer_Line.Thickness = 1
	d.Tracer_Line.Transparency = 0.5
	d.Tracer_Line.ZIndex = 1

	d.Head_Dot = Drawing.new("Circle")
	d.Head_Dot.Visible = false
	d.Head_Dot.Filled = true
	d.Head_Dot.Color = state.espHeadDotColor
	d.Head_Dot.Radius = 4
	d.Head_Dot.NumSides = 20
	d.Head_Dot.ZIndex = 4

	ESP_Pool[plr] = d
	return d
end

local function removeESPDrawings(plr)
	local d = ESP_Pool[plr]
	if not d then return end
	for _, obj in pairs(d) do pcall(function() obj:Remove() end) end
	ESP_Pool[plr] = nil
end

local function hideDrawings(d)
	for _, obj in pairs(d) do pcall(function() obj.Visible = false end) end
end

local function destroyAllESP()
	for _, drawings in pairs(ESP_Pool) do
		for _, d in pairs(drawings) do pcall(function() d:Remove() end) end
	end
	ESP_Pool = {}
	if FOV_Drawing then pcall(function() FOV_Drawing:Remove() end); FOV_Drawing = nil end
	if Silent_FOV_Drawing then pcall(function() Silent_FOV_Drawing:Remove() end); Silent_FOV_Drawing = nil end
end

local function updateESP()
	if not hasDrawing then return end
	for plr, _ in pairs(ESP_Pool) do
		if not plr or not plr.Parent then removeESPDrawings(plr) end
	end
	
	if not state.espEnabled then
		for _, d in pairs(ESP_Pool) do hideDrawings(d) end
		return
	end
	
	local screenSize = camera.ViewportSize
	for _, plr in ipairs(_plrs:GetPlayers()) do
		if plr == _lp then continue end
		
		local d = ESP_Pool[plr] or createESPDrawings(plr)
		if isSameTeam(plr) then hideDrawings(d); continue end
		
		local char = plr.Character
		if not char then hideDrawings(d); continue end
		
		local hrp = char:FindFirstChild("HumanoidRootPart")
		local head = char:FindFirstChild("Head")
		if not hrp or not head then hideDrawings(d); continue end
		
		local rootPos, rootVis = camera:WorldToViewportPoint(hrp.Position)
		local headPos, headVis = camera:WorldToViewportPoint(head.Position + Vector3.new(0, 0.3, 0))
		if not rootVis and not headVis then hideDrawings(d); continue end

		local health = getHealth(plr)
		local dist = getDistanceFromLocal(plr)
		local distStr = tostring(math.floor(dist)) .. "m"
		local topY = headPos.Y - 2
		local botY = rootPos.Y + 2
		local height = math.abs(botY - topY)
		local width = height * 0.55
		local boxX = rootPos.X - width / 2
		local boxY = topY

		if state.espBox then
			d.Box_Outline.Position = Vector2.new(boxX, boxY)
			d.Box_Outline.Size = Vector2.new(width, height)
			d.Box_Outline.Color = state.espBoxColor
			d.Box_Outline.Visible = true
			d.Box_Fill.Position = Vector2.new(boxX, boxY)
			d.Box_Fill.Size = Vector2.new(width, height)
			d.Box_Fill.Visible = true
		else
			d.Box_Outline.Visible = false
			d.Box_Fill.Visible = false
		end

		if state.espHealth then
			local barX = boxX - 6
			d.Health_Bar_BG.From = Vector2.new(barX, boxY)
			d.Health_Bar_BG.To = Vector2.new(barX, boxY + height)
			d.Health_Bar_BG.Visible = true
			local filled = height * health
			d.Health_Bar.From = Vector2.new(barX, boxY + height - filled)
			d.Health_Bar.To = Vector2.new(barX, boxY + height)
			d.Health_Bar.Color = Color3.fromRGB((1 - health) * 255, health * 255, 40)
			d.Health_Bar.Visible = true
		else
			d.Health_Bar_BG.Visible = false
			d.Health_Bar.Visible = false
		end

		if state.espName then
			d.Name_Text.Text = plr.Name
			d.Name_Text.Position = Vector2.new(rootPos.X, boxY - 14)
			d.Name_Text.Color = state.espNameColor
			d.Name_Text.Visible = true
		else
			d.Name_Text.Visible = false
		end

		local bottomOffset = 4
		if state.espDistance then
			d.Distance_Text.Text = distStr
			d.Distance_Text.Position = Vector2.new(rootPos.X, boxY + height + bottomOffset)
			d.Distance_Text.Visible = true
			bottomOffset = bottomOffset + 14
		else
			d.Distance_Text.Visible = false
		end

		if state.espWeapon then
			local wpn = getEquippedWeapon(plr)
			if wpn ~= "" then
				d.Weapon_Text.Text = wpn
				d.Weapon_Text.Position = Vector2.new(rootPos.X, boxY + height + bottomOffset)
				d.Weapon_Text.Color = state.espWeaponColor
				d.Weapon_Text.Visible = true
			else
				d.Weapon_Text.Visible = false
			end
		else
			d.Weapon_Text.Visible = false
		end

		if state.espTracer then
			local ox = screenSize.X / 2
			local oy = state.espTracerOrigin == "Bottom" and screenSize.Y
					or state.espTracerOrigin == "Top" and 0
					or screenSize.Y / 2
			d.Tracer_Line.From = Vector2.new(ox, oy)
			d.Tracer_Line.To = Vector2.new(rootPos.X, rootPos.Y)
			d.Tracer_Line.Color = state.espTracerColor
			d.Tracer_Line.Visible = true
		else
			d.Tracer_Line.Visible = false
		end

		if state.espHeadDot then
			d.Head_Dot.Position = Vector2.new(headPos.X, headPos.Y)
			d.Head_Dot.Color = state.espHeadDotColor
			d.Head_Dot.Visible = true
		else
			d.Head_Dot.Visible = false
		end
	end
end

track(_plrs.PlayerRemoving:Connect(removeESPDrawings))
track(_run.RenderStepped:Connect(updateESP))

-- ═══════════════════════════════════════════════
-- FOV CIRCLES
-- ═══════════════════════════════════════════════
local function updateFovCircles()
	if not hasDrawing then return end
	local mp = _uis:GetMouseLocation()
	
	if state.showFov then
		if not FOV_Drawing then
			FOV_Drawing = Drawing.new("Circle")
			FOV_Drawing.Filled = false
			FOV_Drawing.Thickness = 1.5
			FOV_Drawing.NumSides = 60
			FOV_Drawing.Transparency = 0.7
			FOV_Drawing.ZIndex = 2
		end
		FOV_Drawing.Position = mp
		FOV_Drawing.Radius = state.aimbotFov
		FOV_Drawing.Color = state.themeColor
		FOV_Drawing.Visible = true
	elseif FOV_Drawing then
		FOV_Drawing.Visible = false
	end
	
	if state.showSilentFov then
		if not Silent_FOV_Drawing then
			Silent_FOV_Drawing = Drawing.new("Circle")
			Silent_FOV_Drawing.Filled = false
			Silent_FOV_Drawing.Thickness = 1.5
			Silent_FOV_Drawing.NumSides = 60
			Silent_FOV_Drawing.Transparency = 0.6
			Silent_FOV_Drawing.ZIndex = 2
		end
		Silent_FOV_Drawing.Position = mp
		Silent_FOV_Drawing.Radius = state.silentFov
		Silent_FOV_Drawing.Color = Color3.fromRGB(200, 90, 255)
		Silent_FOV_Drawing.Visible = true
	elseif Silent_FOV_Drawing then
		Silent_FOV_Drawing.Visible = false
	end
end

track(_run.RenderStepped:Connect(updateFovCircles))

-- ═══════════════════════════════════════════════
-- THEME SYSTEM
-- ═══════════════════════════════════════════════
local THEME = {
	panel = Color3.fromRGB(18, 20, 26),
	row = Color3.fromRGB(30, 33, 42),
	accent = state.themeColor,
	track = Color3.fromRGB(48, 52, 62),
	text = Color3.fromRGB(225, 228, 235),
	subtext = Color3.fromRGB(150, 155, 165),
	tabOn = Color3.fromRGB(235, 238, 245),
	tabOff = Color3.fromRGB(40, 44, 54),
	good = Color3.fromRGB(70, 200, 120),
	bad = Color3.fromRGB(235, 90, 90),
}

local themeListeners = {}
local function onThemeChanged(fn)
	table.insert(themeListeners, fn)
	fn()
end

local function applyTheme(c)
	THEME.accent = c
	for _, fn in ipairs(themeListeners) do pcall(fn) end
end

-- ═══════════════════════════════════════════════
-- UI BUILDER
-- ═══════════════════════════════════════════════
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "WeatherControls"
screenGui.ResetOnSpawn = false
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = PlayerGui

local panel = Instance.new("Frame")
panel.Size = UDim2.fromOffset(290, 0)
panel.AutomaticSize = Enum.AutomaticSize.Y
panel.Position = UDim2.new(0, 20, 0.5, -200)
panel.BackgroundColor3 = THEME.panel
panel.BackgroundTransparency = state.panelTransparency
panel.BorderSizePixel = 0
panel.ClipsDescendants = true
panel.Parent = screenGui

local panelCorner = Instance.new("UICorner")
panelCorner.CornerRadius = UDim.new(0, 8)
panelCorner.Parent = panel

local stroke = Instance.new("UIStroke")
stroke.Color = THEME.accent
stroke.Thickness = 1
stroke.Transparency = 0.4
stroke.Parent = panel

onThemeChanged(function() stroke.Color = THEME.accent end)

local pad = Instance.new("UIPadding")
pad.PaddingTop = UDim.new(0, 12)
pad.PaddingBottom = UDim.new(0, 12)
pad.PaddingLeft = UDim.new(0, 12)
pad.PaddingRight = UDim.new(0, 12)
pad.Parent = panel

local listLayout = Instance.new("UIListLayout")
listLayout.Padding = UDim.new(0, 10)
listLayout.SortOrder = Enum.SortOrder.LayoutOrder
listLayout.Parent = panel

track(panel:GetPropertyChangedSignal("Visible"):Connect(function()
	if panel.Visible then
		_uis.MouseIconEnabled = true
	end
end))

local keybindBtn, aimKeyBtn, aimModeBtn, silentKeyBtn, silentModeBtn, triggerKeyBtn, triggerModeBtn = nil, nil, nil, nil, nil, nil, nil
local listeningForKey = false
local listeningForAimKey = false
local listeningForSilentKey = false
local listeningForTriggerKey = false

local function stopListeningForAimKey()
	listeningForAimKey = false
	if aimKeyBtn then aimKeyBtn.Text = "Aim Key: [" .. aimKeyLabel() .. "]  (click to rebind)" end
	saveConfig()
end

local function stopListeningForSilentKey()
	listeningForSilentKey = false
	if silentKeyBtn then silentKeyBtn.Text = "Silent Key: [" .. silentKeyLabel() .. "]  (click to rebind)" end
	saveConfig()
end

local function stopListeningForTriggerKey()
	listeningForTriggerKey = false
	if triggerKeyBtn then triggerKeyBtn.Text = "Trigger Key: [" .. triggerKeyLabel() .. "]  (click to rebind)" end
	saveConfig()
end

track(_uis.InputBegan:Connect(function(input, gameProcessed)
	if listeningForKey and input.UserInputType == Enum.UserInputType.Keyboard then
		if input.KeyCode ~= Enum.KeyCode.Unknown then
			state.toggleKey = input.KeyCode
			if keybindBtn then keybindBtn.Text = "Toggle Key: [" .. input.KeyCode.Name .. "]  (click to rebind)" end
			saveConfig()
		end
		listeningForKey = false
		return
	end
	
	if listeningForAimKey then
		if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode ~= Enum.KeyCode.Unknown then
			state.aimbotKeyCode = input.KeyCode
			state.aimbotKeyMouse = Enum.UserInputType.None
			stopListeningForAimKey()
		elseif input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.MouseButton2
			or input.UserInputType == Enum.UserInputType.MouseButton3 then
			state.aimbotKeyCode = Enum.KeyCode.Unknown
			state.aimbotKeyMouse = input.UserInputType
			stopListeningForAimKey()
		end
		return
	end
	
	if listeningForSilentKey then
		if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode ~= Enum.KeyCode.Unknown then
			state.silentKeyCode = input.KeyCode
			state.silentKeyMouse = Enum.UserInputType.None
			stopListeningForSilentKey()
		elseif input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.MouseButton2
			or input.UserInputType == Enum.UserInputType.MouseButton3 then
			state.silentKeyCode = Enum.KeyCode.Unknown
			state.silentKeyMouse = input.UserInputType
			stopListeningForSilentKey()
		end
		return
	end
	
	if listeningForTriggerKey then
		if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode ~= Enum.KeyCode.Unknown then
			state.triggerKeyCode = input.KeyCode
			state.triggerKeyMouse = Enum.UserInputType.None
			stopListeningForTriggerKey()
		elseif input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.MouseButton2
			or input.UserInputType == Enum.UserInputType.MouseButton3 then
			state.triggerKeyCode = Enum.KeyCode.Unknown
			state.triggerKeyMouse = input.UserInputType
			stopListeningForTriggerKey()
		end
		return
	end
	
	if state.aimbotMode == "Toggle" and inputMatchesAimKey(input) then
		aimbotToggleActive = not aimbotToggleActive
	end
	
	if state.silentMode == "Toggle" and inputMatchesSilentKey(input) then
		silentToggleActive = not silentToggleActive
	end
	
	if state.triggerMode == "Toggle" and inputMatchesTriggerKey(input) then
		triggerToggleActive = not triggerToggleActive
	end
	
	if not gameProcessed and input.KeyCode == state.toggleKey then
		panel.Visible = not panel.Visible
	end
end))

local dragging, dragStart, startPos = false, nil, nil

local function makeDraggable(handle)
	handle.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging, dragStart, startPos = true, input.Position, panel.Position
		end
	end)
end

track(_uis.InputChanged:Connect(function(input)
	if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		local d = input.Position - dragStart
		panel.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
	end
end))

track(_uis.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = false
	end
end))

makeDraggable(panel)

local orderCounter = 0
local function ord()
	orderCounter = orderCounter + 1
	return orderCounter
end

-- ═══════════════════════════════════════════════
-- UI BUILDERS (FUNCTIONAL)
-- ═══════════════════════════════════════════════
local function makeCheckbox(parent, text, default, callback)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 22)
	row.BackgroundTransparency = 1
	row.LayoutOrder = ord()
	row.Parent = parent
	makeDraggable(row)
	
	local box = Instance.new("TextButton")
	box.Size = UDim2.fromOffset(18, 18)
	box.Position = UDim2.fromOffset(0, 2)
	box.BackgroundColor3 = default and THEME.accent or THEME.track
	box.Text = ""
	box.AutoButtonColor = false
	box.Parent = row
	
	local bc = Instance.new("UICorner")
	bc.CornerRadius = UDim.new(0, 4)
	bc.Parent = box
	
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -26, 1, 0)
	label.Position = UDim2.fromOffset(26, 0)
	label.BackgroundTransparency = 1
	label.Text = text
	label.Font = Enum.Font.Gotham
	label.TextSize = 12
	label.TextColor3 = THEME.text
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = row
	
	local value = default
	onThemeChanged(function() box.BackgroundColor3 = value and THEME.accent or THEME.track end)
	
	box.MouseButton1Click:Connect(function()
		value = not value
		box.BackgroundColor3 = value and THEME.accent or THEME.track
		callback(value)
		saveConfig()
	end)
end

local function makeSlider(parent, name, minV, maxV, default, valueToText, callback)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 34)
	row.BackgroundColor3 = THEME.row
	row.BorderSizePixel = 0
	row.LayoutOrder = ord()
	row.Parent = parent
	makeDraggable(row)
	
	local rc = Instance.new("UICorner")
	rc.CornerRadius = UDim.new(0, 5)
	rc.Parent = row
	
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -12, 0, 14)
	label.Position = UDim2.fromOffset(6, 3)
	label.BackgroundTransparency = 1
	label.Text = name .. ": " .. valueToText(default)
	label.Font = Enum.Font.Gotham
	label.TextSize = 11
	label.TextColor3 = THEME.text
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = row
	
	local trackFrame = Instance.new("Frame")
	trackFrame.Size = UDim2.new(1, -12, 0, 6)
	trackFrame.Position = UDim2.fromOffset(6, 21)
	trackFrame.BackgroundColor3 = THEME.track
	trackFrame.BorderSizePixel = 0
	trackFrame.Parent = row
	
	local tc = Instance.new("UICorner")
	tc.CornerRadius = UDim.new(1, 0)
	tc.Parent = trackFrame
	
	local fill = Instance.new("Frame")
	local range = (maxV - minV)
	if range == 0 then range = 1 end
	fill.Size = UDim2.new(math.clamp((default - minV)/range, 0, 1), 0, 1, 0)
	fill.BackgroundColor3 = THEME.accent
	fill.BorderSizePixel = 0
	fill.ZIndex = 2
	fill.Parent = trackFrame
	
	onThemeChanged(function() fill.BackgroundColor3 = THEME.accent end)
	
	local fc = Instance.new("UICorner")
	fc.CornerRadius = UDim.new(1, 0)
	fc.Parent = fill
	
	local hit = Instance.new("TextButton")
	hit.Size = UDim2.new(1, 0, 3, 0)
	hit.Position = UDim2.new(0, 0, 0.5, 0)
	hit.AnchorPoint = Vector2.new(0, 0.5)
	hit.BackgroundTransparency = 1
	hit.Text = ""
	hit.AutoButtonColor = false
	hit.ZIndex = 5
	hit.Parent = trackFrame
	
	local sliding = false
	
	local function setFromX(px)
		local rel = math.clamp((px - trackFrame.AbsolutePosition.X) / trackFrame.AbsoluteSize.X, 0, 1)
		fill.Size = UDim2.new(rel, 0, 1, 0)
		local v = minV + (maxV - minV) * rel
		label.Text = name .. ": " .. valueToText(v)
		callback(v)
	end
	
	hit.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			sliding = true
			setFromX(i.Position.X)
		end
	end)
	
	track(_uis.InputChanged:Connect(function(i)
		if sliding and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			setFromX(i.Position.X)
		end
	end))
	
	track(_uis.InputEnded:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			if sliding then
				sliding = false
				saveConfig()
			end
		end
	end))
end

local function makeButton(parent, text, callback)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, 0, 0, 26)
	btn.BackgroundColor3 = THEME.row
	btn.Text = text
	btn.Font = Enum.Font.GothamMedium
	btn.TextSize = 11
	btn.TextColor3 = THEME.text
	btn.AutoButtonColor = true
	btn.LayoutOrder = ord()
	btn.Parent = parent
	
	local bc = Instance.new("UICorner")
	bc.CornerRadius = UDim.new(0, 5)
	bc.Parent = btn
	
	local st = Instance.new("UIStroke")
	st.Color = THEME.accent
	st.Thickness = 1
	st.Transparency = 0.6
	st.Parent = btn
	
	onThemeChanged(function() st.Color = THEME.accent end)
	
	btn.MouseButton1Click:Connect(callback)
	return btn
end

local function makeLabel(parent, text, color)
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, 0, 0, 16)
	lbl.BackgroundTransparency = 1
	lbl.Text = text
	lbl.Font = Enum.Font.Gotham
	lbl.TextSize = 11
	lbl.TextColor3 = color or THEME.subtext
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.LayoutOrder = ord()
	lbl.Parent = parent
	return lbl
end

local function makeColorPicker(parent, labelText, defaultColor, callback)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 24)
	row.BackgroundTransparency = 1
	row.LayoutOrder = ord()
	row.Parent = parent
	
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -40, 1, 0)
	label.BackgroundTransparency = 1
	label.Text = labelText
	label.Font = Enum.Font.Gotham
	label.TextSize = 12
	label.TextColor3 = THEME.text
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = row
	
	local swatch = Instance.new("TextButton")
	swatch.AnchorPoint = Vector2.new(1, 0.5)
	swatch.Position = UDim2.new(1, 0, 0.5, 0)
	swatch.Size = UDim2.fromOffset(18, 18)
	swatch.BackgroundColor3 = defaultColor
	swatch.Text = ""
	swatch.AutoButtonColor = true
	swatch.Parent = row
	
	local swC = Instance.new("UICorner")
	swC.CornerRadius = UDim.new(0, 4)
	swC.Parent = swatch
	
	local colorBox = Instance.new("Frame")
	colorBox.Size = UDim2.new(1, 0, 0, 60)
	colorBox.BackgroundColor3 = THEME.row
	colorBox.Visible = false
	colorBox.LayoutOrder = ord()
	colorBox.Parent = parent
	
	local cbC = Instance.new("UICorner")
	cbC.CornerRadius = UDim.new(0, 6)
	cbC.Parent = colorBox
	
	local hueStrip = Instance.new("Frame")
	hueStrip.Size = UDim2.new(1, -12, 0, 14)
	hueStrip.Position = UDim2.new(0, 6, 0, 8)
	hueStrip.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	hueStrip.Parent = colorBox
	
	local hsC = Instance.new("UICorner")
	hsC.CornerRadius = UDim.new(1, 0)
	hsC.Parent = hueStrip
	
	local hueGrad = Instance.new("UIGradient")
	hueGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.00, Color3.fromRGB(255, 0, 0)),
		ColorSequenceKeypoint.new(0.17, Color3.fromRGB(255, 255, 0)),
		ColorSequenceKeypoint.new(0.33, Color3.fromRGB(0, 255, 0)),
		ColorSequenceKeypoint.new(0.50, Color3.fromRGB(0, 255, 255)),
		ColorSequenceKeypoint.new(0.67, Color3.fromRGB(0, 0, 255)),
		ColorSequenceKeypoint.new(0.83, Color3.fromRGB(255, 0, 255)),
		ColorSequenceKeypoint.new(1.00, Color3.fromRGB(255, 0, 0)),
	})
	hueGrad.Parent = hueStrip
	
	local hueHit = Instance.new("TextButton")
	hueHit.Size = UDim2.new(1, 0, 1, 0)
	hueHit.BackgroundTransparency = 1
	hueHit.Text = ""
	hueHit.AutoButtonColor = false
	hueHit.Parent = hueStrip
	
	swatch.MouseButton1Click:Connect(function() colorBox.Visible = not colorBox.Visible end)
	
	local hueDragging = false
	
	local function updateHueFromX(px)
		local rel = math.clamp((px - hueStrip.AbsolutePosition.X) / hueStrip.AbsoluteSize.X, 0, 1)
		local col = Color3.fromHSV(rel, 1, 1)
		swatch.BackgroundColor3 = col
		callback(col)
	end
	
	hueHit.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			hueDragging = true
			updateHueFromX(i.Position.X)
		end
	end)
	
	track(_uis.InputChanged:Connect(function(i)
		if hueDragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			updateHueFromX(i.Position.X)
		end
	end))
	
	track(_uis.InputEnded:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			if hueDragging then
				hueDragging = false
				saveConfig()
			end
		end
	end))
end

-- ═══════════════════════════════════════════════
-- TABSET BUILDER
-- ═══════════════════════════════════════════════
local function makeTabSet(parent, barHeight)
	local tabBar = Instance.new("Frame")
	tabBar.Size = UDim2.new(1, 0, 0, barHeight or 28)
	tabBar.BackgroundTransparency = 1
	tabBar.LayoutOrder = ord()
	tabBar.Parent = parent
	makeDraggable(tabBar)
	
	local tl = Instance.new("UIListLayout")
	tl.FillDirection = Enum.FillDirection.Horizontal
	tl.Padding = UDim.new(0, 4)
	tl.Parent = tabBar
	
	local tabs, tabOrder = {}, {}
	local tabSet = {}
	
	function tabSet.select(name)
		for n, t in pairs(tabs) do
			local active = (n == name)
			t.page.Visible = active
			t.button.BackgroundColor3 = active and THEME.tabOn or THEME.tabOff
			t.button.TextColor3 = active and Color3.fromRGB(20, 22, 28) or THEME.subtext
		end
	end
	
	function tabSet.layout()
		local n = #tabOrder
		if n == 0 then return end
		for _, name in ipairs(tabOrder) do
			tabs[name].button.Size = UDim2.new(1/n, -3, 1, 0)
		end
	end
	
	function tabSet.make(name)
		local btn = Instance.new("TextButton")
		btn.Size = UDim2.new(0, 40, 1, 0)
		btn.BackgroundColor3 = THEME.tabOff
		btn.Text = name
		btn.Font = Enum.Font.GothamMedium
		btn.TextSize = 11
		btn.TextColor3 = THEME.subtext
		btn.AutoButtonColor = false
		btn.Parent = tabBar
		
		local bc = Instance.new("UICorner")
		bc.CornerRadius = UDim.new(0, 5)
		bc.Parent = btn
		
		local page = Instance.new("Frame")
		page.Size = UDim2.new(1, 0, 0, 0)
		page.AutomaticSize = Enum.AutomaticSize.Y
		page.BackgroundTransparency = 1
		page.Visible = false
		page.LayoutOrder = ord()
		page.Parent = parent
		makeDraggable(page)
		
		local pl = Instance.new("UIListLayout")
		pl.Padding = UDim.new(0, 6)
		pl.SortOrder = Enum.SortOrder.LayoutOrder
		pl.Parent = page
		
		tabs[name] = { button = btn, page = page }
		table.insert(tabOrder, name)
		
		btn.MouseButton1Click:Connect(function() tabSet.select(name) end)
		tabSet.layout()
		
		return page
	end
	
	return tabSet
end

-- ═══════════════════════════════════════════════
-- BUILD TABS
-- ═══════════════════════════════════════════════
local mainTabs = makeTabSet(panel)
local combatPage = mainTabs.make("COMBAT")
local visualPage = mainTabs.make("VISUAL")
local miscPage = mainTabs.make("MISC")

-- COMBAT TAB
local combatTabs = makeTabSet(combatPage, 24)
local aimbotPage = combatTabs.make("aimbot")
local silentPage = combatTabs.make("silent")
local triggerPage = combatTabs.make("trigger")

makeCheckbox(aimbotPage, "enabled", state.aimbotEnabled, function(v) state.aimbotEnabled = v; refreshAimbot() end)
makeCheckbox(aimbotPage, "show fov", state.showFov, function(v) state.showFov = v end)
makeSlider(aimbotPage, "aim FOV", 20, 600, state.aimbotFov, function(v) return math.floor(v) .. "px" end, function(v) state.aimbotFov = math.floor(v) end)
makeSlider(aimbotPage, "aim speed", 1, 200, state.aimbotSmooth, function(v) return math.floor(v) .. "%" end, function(v) state.aimbotSmooth = math.floor(v) end)

aimKeyBtn = makeButton(aimbotPage, "Aim Key: [" .. aimKeyLabel() .. "]  (click to rebind)", function()
	if listeningForAimKey then
		stopListeningForAimKey()
	else
		listeningForAimKey = true
		aimKeyBtn.Text = ">>> Press any key or mouse button... <<<"
	end
end)

do
	local modes = {"Hold", "Toggle", "Always"}
	local mIdx = 1
	for i, m in ipairs(modes) do if m == state.aimbotMode then mIdx = i break end end
	aimModeBtn = makeButton(aimbotPage, "Mode: " .. state.aimbotMode, function()
		mIdx = (mIdx % #modes) + 1
		state.aimbotMode = modes[mIdx]
		aimbotToggleActive = false
		aimModeBtn.Text = "Mode: " .. state.aimbotMode
		saveConfig()
	end)
end

do
	local parts = {"Head", "HumanoidRootPart", "Torso", "Random"}
	local pIdx = 1
	for i, p in ipairs(parts) do if p == state.aimPart then pIdx = i break end end
	local partBtn
	partBtn = makeButton(aimbotPage, "Target Part: " .. state.aimPart, function()
		pIdx = (pIdx % #parts) + 1
		state.aimPart = parts[pIdx]
		partBtn.Text = "Target Part: " .. state.aimPart
		saveConfig()
	end)
end

makeCheckbox(aimbotPage, "team check", state.teamCheck, function(v) state.teamCheck = v end)
makeCheckbox(aimbotPage, "visible check", state.visibleCheck, function(v) state.visibleCheck = v end)

makeCheckbox(silentPage, "enabled", state.silentEnabled, function(v) state.silentEnabled = v; if v then trySilentHook() end end)
makeCheckbox(silentPage, "show fov", state.showSilentFov, function(v) state.showSilentFov = v end)
makeSlider(silentPage, "silent FOV", 20, 600, state.silentFov, function(v) return math.floor(v) .. "px" end, function(v) state.silentFov = math.floor(v) end)
makeSlider(silentPage, "hit chance", 1, 100, state.silentChance, function(v) return math.floor(v) .. "%" end, function(v) state.silentChance = math.floor(v) end)
makeCheckbox(silentPage, "on click only", state.silentOnClick, function(v) state.silentOnClick = v end)

silentKeyBtn = makeButton(silentPage, "Silent Key: [" .. silentKeyLabel() .. "]  (click to rebind)", function()
	if listeningForSilentKey then
		stopListeningForSilentKey()
	else
		listeningForSilentKey = true
		silentKeyBtn.Text = ">>> Press any key or mouse button... <<<"
	end
end)

do
	local modes = {"Hold", "Toggle", "Always"}
	local mIdx = 1
	for i, m in ipairs(modes) do if m == state.silentMode then mIdx = i break end end
	silentModeBtn = makeButton(silentPage, "Mode: " .. state.silentMode, function()
		mIdx = (mIdx % #modes) + 1
		state.silentMode = modes[mIdx]
		silentToggleActive = false
		silentModeBtn.Text = "Mode: " .. state.silentMode
		saveConfig()
	end)
end

makeCheckbox(triggerPage, "enabled", state.triggerEnabled, function(v) state.triggerEnabled = v; refreshTriggerbot() end)
makeSlider(triggerPage, "trigger delay", 0, 1, state.triggerDelay, function(v) return string.format("%.2fs", v) end, function(v) state.triggerDelay = v end)

triggerKeyBtn = makeButton(triggerPage, "Trigger Key: [" .. triggerKeyLabel() .. "]  (click to rebind)", function()
	if listeningForTriggerKey then
		stopListeningForTriggerKey()
	else
		listeningForTriggerKey = true
		triggerKeyBtn.Text = ">>> Press any key or mouse button... <<<"
	end
end)

do
	local modes = {"Hold", "Toggle", "Always"}
	local mIdx = 1
	for i, m in ipairs(modes) do if m == state.triggerMode then mIdx = i break end end
	triggerModeBtn = makeButton(triggerPage, "Mode: " .. state.triggerMode, function()
		mIdx = (mIdx % #modes) + 1
		state.triggerMode = modes[mIdx]
		triggerToggleActive = false
		triggerModeBtn.Text = "Mode: " .. state.triggerMode
		saveConfig()
	end)
end

combatTabs.select("aimbot")

-- VISUAL TAB
local visualTabs = makeTabSet(visualPage, 24)
local weatherPage = visualTabs.make("weather")
local colorPage = visualTabs.make("color")
local crosshairPage = visualTabs.make("crosshair")
local trailPage = visualTabs.make("trail")
local espPage = visualTabs.make("esp")
local charmPage = visualTabs.make("charm")

makeCheckbox(weatherPage, "enabled", state.enabled, function(v) state.enabled = v; refreshWeather() end)

do
	local opts = {"Snow", "Rain", "Leaves"}
	local idx = 1
	for i, o in ipairs(opts) do if o == state.effect then idx = i break end end
	local btn
	btn = makeButton(weatherPage, "Effect: " .. state.effect, function()
		idx = (idx % #opts) + 1
		state.effect = opts[idx]
		btn.Text = "Effect: " .. state.effect
		refreshWeather()
		saveConfig()
	end)
end

makeSlider(weatherPage, "rate scale", 0, 3, state.rateMul, function(v) return string.format("%.1fx", v) end, function(v) state.rateMul = v; applyEmitterParams() end)
makeSlider(weatherPage, "lifetime", 0.1, 2, state.lifeMul, function(v) return math.floor(v*100) .. "%" end, function(v) state.lifeMul = v; applyEmitterParams() end)
makeSlider(weatherPage, "timescale", 0.1, 2, state.timeScale, function(v) return string.format("%.1fx", v) end, function(v) state.timeScale = v; applyEmitterParams() end)
makeColorPicker(weatherPage, "particle color", state.color, function(c) state.color = c; applyEmitterParams() end)

makeCheckbox(colorPage, "world tint enabled", state.worldTint, function(v) state.worldTint = v; refreshWorldTint() end)
makeSlider(colorPage, "tint intensity", 0, 1, state.worldIntensity, function(v) return math.floor(v*100) .. "%" end, function(v) state.worldIntensity = v; applyWorldTint() end)
makeColorPicker(colorPage, "tint color", state.worldColor, function(c) state.worldColor = c; applyWorldTint() end)

makeCheckbox(crosshairPage, "enabled", state.chEnabled, function(v) state.chEnabled = v; refreshCrosshair() end)
makeSlider(crosshairPage, "length", 2, 40, state.chLength, function(v) return math.floor(v).."px" end, function(v) state.chLength=math.floor(v); updateCrosshair() end)
makeSlider(crosshairPage, "spacing", 0, 30, state.chSpacing, function(v) return math.floor(v).."px" end, function(v) state.chSpacing=math.floor(v); updateCrosshair() end)
makeSlider(crosshairPage, "thickness", 1, 10, state.chThickness, function(v) return math.floor(v).."px" end, function(v) state.chThickness=math.floor(v); updateCrosshair() end)
makeSlider(crosshairPage, "transparency", 0, 1, state.chTransparency, function(v) return math.floor(v*100).."%"end, function(v) state.chTransparency=v; updateCrosshair() end)
makeSlider(crosshairPage, "spin speed", 0, 720, state.chSpin, function(v) return math.floor(v).."deg/s" end, function(v) state.chSpin=v end)
makeColorPicker(crosshairPage, "crosshair color", state.chColor, function(c) state.chColor = c; updateCrosshair() end)

makeCheckbox(trailPage, "enabled", state.trailEnabled, function(v) state.trailEnabled = v; refreshTrail() end)
makeSlider(trailPage, "spawn rate", 1, 120, state.trailRate, function(v) return math.floor(v).."/s" end, function(v) state.trailRate=math.floor(v) end)
makeSlider(trailPage, "lifetime", 0.1, 3, state.trailLifetime, function(v) return string.format("%.1fs",v) end, function(v) state.trailLifetime=v end)
makeSlider(trailPage, "transparency", 0, 1, state.trailTransparency, function(v) return math.floor(v*100).."%"end, function(v) state.trailTransparency=v end)
makeColorPicker(trailPage, "trail color", state.trailColor, function(c) state.trailColor = c end)

makeCheckbox(espPage, "esp enabled", state.espEnabled, function(v) state.espEnabled = v end)
makeCheckbox(espPage, "box outline", state.espBox, function(v) state.espBox=v end)
makeColorPicker(espPage, "box color", state.espBoxColor, function(c) state.espBoxColor=c end)
makeCheckbox(espPage, "player name", state.espName, function(v) state.espName=v end)
makeColorPicker(espPage, "name color", state.espNameColor, function(c) state.espNameColor=c end)
makeCheckbox(espPage, "health bar", state.espHealth, function(v) state.espHealth=v end)
makeCheckbox(espPage, "distance meter", state.espDistance, function(v) state.espDistance=v end)
makeCheckbox(espPage, "weapon name", state.espWeapon, function(v) state.espWeapon=v end)
makeColorPicker(espPage, "weapon color", state.espWeaponColor, function(c) state.espWeaponColor=c end)
makeCheckbox(espPage, "tracer snapline", state.espTracer, function(v) state.espTracer=v end)
makeColorPicker(espPage, "tracer color", state.espTracerColor, function(c) state.espTracerColor=c end)

do
	local origins = {"Bottom", "Middle", "Top"}
	local oIdx = 1
	for i, o in ipairs(origins) do if o == state.espTracerOrigin then oIdx = i break end end
	local btn
	btn = makeButton(espPage, "Tracer Origin: " .. state.espTracerOrigin, function()
		oIdx = (oIdx % #origins) + 1
		state.espTracerOrigin = origins[oIdx]
		btn.Text = "Tracer Origin: " .. state.espTracerOrigin
		saveConfig()
	end)
end

makeCheckbox(espPage, "head dot", state.espHeadDot, function(v) state.espHeadDot=v end)
makeColorPicker(espPage, "head dot color", state.espHeadDotColor, function(c) state.espHeadDotColor=c end)

makeCheckbox(charmPage, "enabled", state.charmEnabled, function(v) state.charmEnabled = v; refreshCharm() end)
makeColorPicker(charmPage, "charm color", state.charmColor, function(c)
	state.charmColor = c
	if state.charmEnabled then
		local viewModel = findFirstPersonViewModel()
		if viewModel then applyCharmToModel(viewModel) end
	end
end)
makeSlider(charmPage, "transparency", 0, 1, state.charmTransparency, function(v) return math.floor(v*100).."%" end, function(v)
	state.charmTransparency = v
	if state.charmEnabled then
		local viewModel = findFirstPersonViewModel()
		if viewModel then applyCharmToModel(viewModel) end
	end
end)
makeCheckbox(charmPage, "neon/metallic", state.charmMetallic, function(v)
	state.charmMetallic = v
	if state.charmEnabled then
		local viewModel = findFirstPersonViewModel()
		if viewModel then applyCharmToModel(viewModel) end
	end
end)
makeCheckbox(charmPage, "ghost trail", state.charmGhostTrail, function(v) state.charmGhostTrail = v; refreshCharm() end)
makeSlider(charmPage, "ghost count", 5, 30, state.charmGhostCount, function(v) return math.floor(v) end, function(v) state.charmGhostCount = math.floor(v) end)
makeSlider(charmPage, "ghost spacing", 0.05, 0.5, state.charmGhostSpacing, function(v) return string.format("%.2f", v) end, function(v) state.charmGhostSpacing = v end)
makeSlider(charmPage, "ghost lifetime", 0.1, 2, state.charmGhostLifetime, function(v) return string.format("%.1fs", v) end, function(v) state.charmGhostLifetime = v end)

visualTabs.select("weather")

-- MISC TAB
makeSlider(miscPage, "UI Transparency", 0, 0.8, state.panelTransparency, function(v) return math.floor(v*100).."%"  end, function(v) state.panelTransparency = v; panel.BackgroundTransparency = v end)
makeCheckbox(miscPage, "Custom FOV", state.fovEnabled, function(v) state.fovEnabled = v; refreshFOV() end)
makeSlider(miscPage, "FOV Angle", 30, 120, state.fovValue, function(v) return math.floor(v).." deg" end, function(v) state.fovValue = math.floor(v); if state.fovEnabled then refreshFOV() end end)
makeCheckbox(miscPage, "Fullbright", state.fullbright, function(v) state.fullbright = v; refreshFullbright() end)
makeColorPicker(miscPage, "Theme Color", state.themeColor, function(c) state.themeColor = c; applyTheme(c) end)

keybindBtn = makeButton(miscPage, "Toggle Key: [" .. state.toggleKey.Name .. "]  (click to rebind)", function()
	if listeningForKey then
		listeningForKey = false
		keybindBtn.Text = "Toggle Key: [" .. state.toggleKey.Name .. "]  (click to rebind)"
	else
		listeningForKey = true
		keybindBtn.Text = ">>> Press key... <<<"
	end
end)

makeCheckbox(miscPage, "AC Bypass (Rivals)", state.acBypassEnabled, function(v)
	state.acBypassEnabled = v
	if v then
		pcall(initACBypass)
	end
end)

makeCheckbox(miscPage, "Skin Unlocker (Rivals)", state.skinUnlockerEnabled, function(v)
	state.skinUnlockerEnabled = v
	if v then
		pcall(initSkinUnlocker)
	end
end)

makeButton(miscPage, "Save Config", function() saveConfig() end)
makeButton(miscPage, "Unload", function() shutdown() end)

mainTabs.layout()
mainTabs.select("VISUAL")

-- ═══════════════════════════════════════════════
-- FINALIZE
-- ═══════════════════════════════════════════════
refreshWeather()
refreshWorldTint()
refreshCrosshair()
refreshTrail()
refreshFOV()
refreshFullbright()
refreshAimbot()
refreshTriggerbot()
refreshCharm()

if state.silentEnabled then trySilentHook() end

if state.acBypassEnabled then pcall(initACBypass) end
if state.skinUnlockerEnabled then pcall(initSkinUnlocker) end

local function shutdown()
	state.silentEnabled = false
	state.hideSmokeEnabled = false
	state.hideFlashEnabled = false
	state.charmGhostTrail = false
	
	cleanupGhosts()
	
	for _, c in ipairs(allConnections) do
		pcall(function() c:Disconnect() end)
	end
	allConnections = {}
	
	destroyAllESP()
	
	destroyEmitter()
	if colorCorrection then pcall(function() colorCorrection:Destroy() end); colorCorrection = nil end
	if chHolder then pcall(function() chHolder:Destroy() end); chHolder = nil end
	if screenGui then pcall(function() screenGui:Destroy() end); screenGui = nil end
	if crosshairGui then pcall(function() crosshairGui:Destroy() end); crosshairGui = nil end
	
	local viewModel = findFirstPersonViewModel()
	if viewModel then restoreOriginalColors(viewModel) end
	
	pcall(function()
		_uis.MouseIconEnabled = true
		camera.FieldOfView = 70
		_lighting.Brightness = origBrightness
		_lighting.ClockTime = origClockTime
		_lighting.GlobalShadows = origGlobalShadows
	end)
end

track(shutdownSignal.Event:Connect(shutdown))

-- Auto-save config every 60s
if writefile then
	task.spawn(function()
		while shutdownSignal.Parent do
			task.wait(60)
			saveConfig()
		end
	end)
end

-- Notify
pcall(function()
	game:GetService("StarterGui"):SetCore("SendNotification", {
		Title = "weather_controls v14.7",
		Text = "Loaded! Press " .. state.toggleKey.Name .. " to open menu.",
		Duration = 4,
	})
end)

print("[weather_controls] v14.7 FULL loaded!")
print("[weather_controls] Press " .. state.toggleKey.Name .. " to toggle menu")
