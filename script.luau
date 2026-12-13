local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local VirtualUser = game:GetService("VirtualUser")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local oldGui = playerGui:FindFirstChild("NorthStarHubGui")
if oldGui then
	oldGui:Destroy()
end

-- Конфигурация боссов и сундуков
local ALL_BOSSES = {
	T1 = {
		name = "Cookie Boss (T1)",
		short = "T1",
		markerName = "BossArena_T1_ArenaCentre",
		spawnMarkerName = "BossArena_T1_BossSpawn",
		chestFolderName = "BossArena_T1",
		chestModelName = "Chest_CookieCrate_T1",
		promptSpotName = "BossArena_T1_ChestSpot",
		nameHints = { "cookie" },
	},
	T2 = {
		name = "Frostfang Yeti (T2)",
		short = "T2",
		markerName = "BossArena_T2_ArenaCentre",
		spawnMarkerName = "BossArena_T2_BossSpawn",
		chestFolderName = "BossArena_T2",
		chestModelName = "Chest_FrostfangChest_T2",
		promptSpotName = "BossArena_T2_ChestSpot",
		nameHints = { "frostfang", "yeti" },
	},
	T3 = {
		name = "Peppermint (T3)",
		short = "T3",
		markerName = "BossArena_T3_ArenaCentre",
		spawnMarkerName = "BossArena_T3_BossSpawn",
		chestFolderName = "BossArena_T3",
		chestModelName = "Chest_PeppermintChest_T3",
		promptSpotName = "BossArena_T3_ChestSpot",
		nameHints = { "peppermint", "commander" },
	},
	T4 = {
		name = "Krampus (T4)",
		short = "Krampus",
		markerName = "BossArena_T4_ArenaCentre",
		spawnMarkerName = "BossArena_T4_BossSpawn",
		chestFolderName = "BossArena_T4",
		chestModelName = "Chest_KrampusStrongbox_T4",
		promptSpotName = "BossArena_T4_ChestSpot",
		fallbackChestPos = Vector3.new(-20760.0, 455.9, -16818.0),
		nameHints = { "krampus" },
	},
	T5 = {
		name = "North Star Titan (T5)",
		short = "Titan",
		markerName = "BossArena_T5_ArenaCentre",
		spawnMarkerName = "BossArena_T5_BossSpawn",
		chestFolderName = "BossArena_T5",
		chestModelName = "Chest_NorthStarVault_T5",
		promptSpotName = "BossArena_T5_ChestSpot",
		fallbackChestPos = Vector3.new(-20327.8, 538.5, -16569.5),
		nameHints = { "titan", "northstar", "north star" },
	},
}

local PRESETS = {
	{ label = "Krampus + Titan", list = { ALL_BOSSES.T4, ALL_BOSSES.T5 } },
	{ label = "Только Titan (T5)", list = { ALL_BOSSES.T5 } },
	{ label = "Только Krampus (T4)", list = { ALL_BOSSES.T4 } },
	{ label = "Все 5 боссов (T1-T5)", list = { ALL_BOSSES.T1, ALL_BOSSES.T2, ALL_BOSSES.T3, ALL_BOSSES.T4, ALL_BOSSES.T5 } },
}

local state = {
	bossFarm = false,
	fastRep = false,
	antiAfk = true,
	presetIndex = 1,
	cycleIndex = 1,
	killedBosses = 0,
	openedChests = 0,
	repBatch = 15, -- сколько повторений за один тик (1..50)
	repDelay = 0.04,
	attackOffset = 4,
	engagedAliveBoss = false,
}

-- Анти-АФК
local function pulseAntiAfk()
	if not state.antiAfk then return end
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
end

player.Idled:Connect(pulseAntiAfk)
task.spawn(function()
	while true do
		task.wait(120)
		pulseAntiAfk()
	end
end)

local function getCurrentBossList()
	return PRESETS[state.presetIndex].list
end

local function getCurrentBoss()
	local list = getCurrentBossList()
	if state.cycleIndex > #list then
		state.cycleIndex = 1
	end
	return list[state.cycleIndex]
end

local function getMyParts()
	local char = player.Character
	if not char then return nil, nil, nil end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if not hum or not root or hum.Health <= 0 then
		return nil, nil, nil
	end
	return char, hum, root
end

local function getToolByKeyword(keyword)
	local char = player.Character
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not char or not backpack then return nil end

	local equipped = char:FindFirstChildOfClass("Tool")
	if equipped and string.find(string.lower(equipped.Name), keyword) then
		return equipped
	end

	for _, item in ipairs(backpack:GetChildren()) do
		if item:IsA("Tool") and string.find(string.lower(item.Name), keyword) then
			item.Parent = char
			return item
		end
	end

	return equipped or backpack:FindFirstChildOfClass("Tool")
end

local function getChristmasGym()
	return Workspace:FindFirstChild("ChristmasGym")
end

local function getMarker(bossCfg)
	local gym = getChristmasGym()
	local markers = gym and gym:FindFirstChild("Markers")
	if not markers then return nil end
	return markers:FindFirstChild(bossCfg.markerName) or markers:FindFirstChild(bossCfg.spawnMarkerName)
end

-- Поиск живого босса (проверяем Health > 0, чтобы не бить труп 4 секунды!)
local function findAliveBossHitbox(bossCfg)
	local marker = getMarker(bossCfg)

	for _, obj in ipairs(Workspace:GetDescendants()) do
		if obj:IsA("BasePart") and obj.Name == "BossDamageHitbox" then
			local model = obj:FindFirstAncestorOfClass("Model")
			local hum = model and model:FindFirstChildOfClass("Humanoid")
			-- Если у модели есть Humanoid и HP <= 0 — босс уже мёртв, не ждём исчезновения трупа
			if hum and hum.Health <= 0 then
				continue
			end

			local mName = model and string.lower(model.Name) or ""
			local pName = obj.Parent and string.lower(obj.Parent.Name) or ""

			local matched = false
			for _, hint in ipairs(bossCfg.nameHints) do
				if string.find(mName, hint) or string.find(pName, hint) then
					matched = true
					break
				end
			end

			if not matched and marker and (obj.Position - marker.Position).Magnitude <= 145 then
				matched = true
      end
      if matched then
				return obj, hum
			end
		end
	end

	return nil, nil
end

local function getChestSpotAndPrompt(bossCfg)
	local gym = getChristmasGym()
	local spotPos = bossCfg.fallbackChestPos
	local lookTarget = bossCfg.fallbackChestPos
	local prompt = nil

	if gym then
		local landmarks = gym:FindFirstChild("Map") and gym.Map:FindFirstChild("Landmarks")
		local arenaFolder = landmarks and landmarks:FindFirstChild(bossCfg.chestFolderName)
		local chestModel = arenaFolder and arenaFolder:FindFirstChild(bossCfg.chestModelName)
		if chestModel then
			local part = chestModel.PrimaryPart or chestModel:FindFirstChildWhichIsA("BasePart", true)
			if part then
				lookTarget = part.Position
				spotPos = part.Position + Vector3.new(0, 2.5, 3.5)
			end
		end

		local markers = gym:FindFirstChild("Markers")
		local spot = markers and markers:FindFirstChild(bossCfg.promptSpotName)
		if spot then
			local attach = spot:FindFirstChild("christmasBossChestPromptAttachment")
			prompt = (attach and attach:FindFirstChild("christmasBossChestPrompt"))
				or spot:FindFirstChildWhichIsA("ProximityPrompt", true)

			if attach and attach:IsA("Attachment") then
				spotPos = attach.WorldPosition
			elseif spot:IsA("BasePart") then
				spotPos = spot.Position
			end
		end
	end

	return spotPos, lookTarget, prompt
end

local function instantFirePrompt(prompt)
	if not prompt or not prompt.Parent then return end
	pcall(function()
		prompt.RequiresLineOfSight = false
		if prompt.MaxActivationDistance < 25 then
			prompt.MaxActivationDistance = 25
		end
	end)
	if type(fireproximityprompt) == "function" then
		pcall(fireproximityprompt, prompt)
	else
		pcall(function()
			prompt:InputHoldBegin()
			prompt:InputHoldEnd()
		end)
	end
end

-- =========================================================
-- НОВОГОДНИЙ GUI (ЗИМНЯЯ ПАЛИТРА, ТУМБЛЕРЫ И ПОЛЗУНКИ)
-- =========================================================
local gui = Instance.new("ScreenGui")
gui.Name = "NorthStarHubGui"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = playerGui

local main = Instance.new("Frame")
main.Size = UDim2.fromOffset(300, 290)
main.Position = UDim2.new(0.5, -150, 0.13, 0)
main.BackgroundColor3 = Color3.fromRGB(13, 21, 38)
main.BorderSizePixel = 0
main.Active = true
main.Draggable = true
main.Parent = gui
Instance.new("UICorner", main).CornerRadius = UDim.new(0, 16)

local mainGrad = Instance.new("UIGradient")
mainGrad.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(18, 31, 56)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(10, 16, 30)),
})
mainGrad.Rotation = 90
mainGrad.Parent = main

local mainStroke = Instance.new("UIStroke")
mainStroke.Color = Color3.fromRGB(115, 195, 255)
mainStroke.Thickness = 1.6
mainStroke.Parent = main

-- Шапка в зимнем стиле
local header = Instance.new("Frame")
header.Size = UDim2.new(1, 0, 0, 42)
header.BackgroundColor3 = Color3.fromRGB(22, 39, 70)
header.BorderSizePixel = 0
header.Parent = main
Instance.new("UICorner", header).CornerRadius = UDim.new(0, 16)

local headerGrad = Instance.new("UIGradient")
headerGrad.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(35, 68, 120)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(20, 36, 66)),
})
headerGrad.Parent = header

local minBtn = Instance.new("TextButton")
minBtn.Size = UDim2.fromOffset(28, 26)
minBtn.Position = UDim2.new(1, -36, 0.5, -13)
minBtn.BackgroundColor3 = Color3.fromRGB(48, 82, 138)
minBtn.Text = "—"
minBtn.TextColor3 = Color3.new(1, 1, 1)
minBtn.Font = Enum.Font.GothamBold
minBtn.TextSize = 14
minBtn.Parent = header
Instance.new("UICorner", minBtn).CornerRadius = UDim.new(0, 8)

-- Блок честной статистики (2 карточки)
local statsRow = Instance.new("Frame")
statsRow.Size = UDim2.new(1, -20, 0, 52)
statsRow.Position = UDim2.fromOffset(10, 48)
statsRow.BackgroundTransparency = 1
statsRow.Parent = main

local function createStatBox(parent, posScaleX, offsetX, labelText, valueColor)
	local box = Instance.new("Frame")
	box.Size = UDim2.new(0.5, -4, 1, 0)
	box.Position = UDim2.new(posScaleX, offsetX, 0, 0)
	box.BackgroundColor3 = Color3.fromRGB(19, 32, 56)
	box.BorderSizePixel = 0
	box.Parent = parent
	Instance.new("UICorner", box).CornerRadius = UDim.new(0, 10)

	local st = Instance.new("UIStroke")
	st.Color = Color3.fromRGB(70, 130, 200)
	st.Thickness = 1
	st.Transparency = 0.35
	st.Parent = box

  local val = Instance.new("TextLabel")
	val.Size = UDim2.new(1, -10, 0, 24)
	val.Position = UDim2.fromOffset(8, 22)
	val.BackgroundTransparency = 1
	val.Text = "0"
	val.TextColor3 = valueColor
	val.TextXAlignment = Enum.TextXAlignment.Left
	val.Font = Enum.Font.GothamBlack
	val.TextSize = 16
	val.Parent = box

	return val
end

local killsValueLbl = createStatBox(statsRow, 0, 0, "УБИТО БОССОВ", Color3.fromRGB(255, 215, 110))
local chestsValueLbl = createStatBox(statsRow, 0.5, 4, "ОТКРЫТО СУНДУКОВ", Color3.fromRGB(120, 245, 180))

-- Статус-строка
local statusLbl = Instance.new("TextLabel")
statusLbl.Size = UDim2.new(1, -20, 0, 18)
statusLbl.Position = UDim2.fromOffset(10, 104)
statusLbl.BackgroundTransparency = 1
statusLbl.Text = "Статус: готов к работе"
statusLbl.TextColor3 = Color3.fromRGB(185, 225, 255)
statusLbl.TextXAlignment = Enum.TextXAlignment.Left
statusLbl.Font = Enum.Font.Gotham
statusLbl.TextSize = 11
statusLbl.Parent = main

-- Вкладки: БОССЫ | КАЧ
local tabsFrame = Instance.new("Frame")
tabsFrame.Size = UDim2.new(1, -20, 0, 28)
tabsFrame.Position = UDim2.fromOffset(10, 126)
tabsFrame.BackgroundColor3 = Color3.fromRGB(18, 29, 50)
tabsFrame.BorderSizePixel = 0
tabsFrame.Parent = main
Instance.new("UICorner", tabsFrame).CornerRadius = UDim.new(0, 9)

local tabBossBtn = Instance.new("TextButton")
tabBossBtn.Size = UDim2.new(0.5, -2, 1, -4)
tabBossBtn.Position = UDim2.fromOffset(2, 2)
tabBossBtn.BackgroundColor3 = Color3.fromRGB(52, 120, 210)
tabBossBtn.Text = "⚔ БОССЫ И ЛУТ"
tabBossBtn.TextColor3 = Color3.new(1, 1, 1)
tabBossBtn.Font = Enum.Font.GothamBold
tabBossBtn.TextSize = 11
tabBossBtn.Parent = tabsFrame
Instance.new("UICorner", tabBossBtn).CornerRadius = UDim.new(0, 7)

local tabRepBtn = Instance.new("TextButton")
tabRepBtn.Size = UDim2.new(0.5, -2, 1, -4)
tabRepBtn.Position = UDim2.new(0.5, 0, 0, 2)
tabRepBtn.BackgroundTransparency = 1
tabRepBtn.Text = "💪 FAST REP КАЧ"
tabRepBtn.TextColor3 = Color3.fromRGB(170, 200, 235)
tabRepBtn.Font = Enum.Font.GothamBold
tabRepBtn.TextSize = 11
tabRepBtn.Parent = tabsFrame
Instance.new("UICorner", tabRepBtn).CornerRadius = UDim.new(0, 7)

-- Конструктор красивого тумблера (Switch)
local function createToggleRow(parent, yPos, titleText, initialState, onChanged)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 34)
	row.Position = UDim2.fromOffset(0, yPos)
	row.BackgroundColor3 = Color3.fromRGB(20, 34, 58)
	row.BorderSizePixel = 0
	row.Parent = parent
	Instance.new("UICorner", row).CornerRadius = UDim.new(0, 9)

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -64, 1, 0)
	lbl.Position = UDim2.fromOffset(10, 0)
	lbl.BackgroundTransparency = 1
	lbl.Text = titleText
	lbl.TextColor3 = Color3.fromRGB(235, 245, 255)
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.Font = Enum.Font.GothamBold
	lbl.TextSize = 11
	lbl.Parent = row

	local track = Instance.new("TextButton")
	track.Size = UDim2.fromOffset(44, 22)
	track.Position = UDim2.new(1, -52, 0.5, -11)
	track.Text = ""
	track.BorderSizePixel = 0
	track.Parent = row
	Instance.new("UICorner", track).CornerRadius = UDim.new(1, 0)

	local knob = Instance.new("Frame")
	knob.Size = UDim2.fromOffset(16, 16)
	knob.BackgroundColor3 = Color3.new(1, 1, 1)
	knob.BorderSizePixel = 0
	knob.Parent = track
	Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

	local current = initialState
	local function render()
		if current then
			track.BackgroundColor3 = Color3.fromRGB(58, 195, 125)
			knob.Position = UDim2.new(1, -19, 0.5, -8)
		else
			track.BackgroundColor3 = Color3.fromRGB(55, 68, 92)
			knob.Position = UDim2.new(0, 3, 0.5, -8)
		end
	end
	render()

	track.MouseButton1Click:Connect(function()
		current = not current
		render()
		onChanged(current)
	end)

	return row
end

-- Конструктор ползунка (Slider) под палец
local function createSlider(parent, yPos, titleText, minVal, maxVal, defaultVal, suffix, onChanged)
	local box = Instance.new("Frame")
	box.Size = UDim2.new(1, 0, 0, 48)
	box.Position = UDim2.fromOffset(0, yPos)
	box.BackgroundColor3 = Color3.fromRGB(20, 34, 58)
	box.BorderSizePixel = 0
	box.Parent = parent
	Instance.new("UICorner", box).CornerRadius = UDim.new(0, 9)

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -16, 0, 20)
	lbl.Position = UDim2.fromOffset(10, 4)
	lbl.BackgroundTransparency = 1
	lbl.Text = string.format("%s: %d%s", titleText, defaultVal, suffix)
	lbl.TextColor3 = Color3.fromRGB(225, 240, 255)
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.Font = Enum.Font.GothamBold
	lbl.TextSize = 11
	lbl.Parent = box

	local barBg = Instance.new("Frame")
	barBg.Size = UDim2.new(1, -20, 0, 8)
	barBg.Position = UDim2.new(0, 10, 0, 30)
	barBg.BackgroundColor3 = Color3.fromRGB(36, 54, 86)
	barBg.BorderSizePixel = 0
	barBg.Parent = box
	Instance.new("UICorner", barBg).CornerRadius = UDim.new(1, 0)

	local fill = Instance.new("Frame")
	fill.Size = UDim2.new((defaultVal - minVal) / (maxVal - minVal), 0, 1, 0)
	fill.BackgroundColor3 = Color3.fromRGB(95, 185, 255)
	fill.BorderSizePixel = 0
	fill.Parent = barBg
	Instance.new("UICorner", fill).CornerRadius = UDim.new(1, 0)

	local thumb = Instance.new("Frame")
	thumb.Size = UDim2.fromOffset(16, 16)
	thumb.AnchorPoint = Vector2.new(0.5, 0.5)
	thumb.Position = UDim2.new((defaultVal - minVal) / (maxVal - minVal), 0, 0.5, 0)
	thumb.BackgroundColor3 = Color3.fromRGB(255, 225, 130)
	thumb.BorderSizePixel = 0
	thumb.Parent = barBg
	Instance.new("UICorner", thumb).CornerRadius = UDim.new(1, 0)

	local dragging = false
	local function updateFromX(inputX)
		local rel = math.clamp((inputX - barBg.AbsolutePosition.X) / math.max(1, barBg.AbsoluteSize.X), 0, 1)
		local val = math.floor(minVal + (maxVal - minVal) * rel + 0.5)
		local norm = (val - minVal) / (maxVal - minVal)
		fill.Size = UDim2.new(norm, 0, 1, 0)
		thumb.Position = UDim2.new(norm, 0, 0.5, 0)
		lbl.Text = string.format("%s: %d%s", titleText, val, suffix)
		onChanged(val)
	end

	box.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = true
			updateFromX(input.Position.X)
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseMovement) then
			updateFromX(input.Position.X)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = false
		end
	end)

	return box
end

-- Страница 1: БОССЫ И ЛУТ
local bossPage = Instance.new("Frame")
bossPage.Size = UDim2.new(1, -20, 0, 124)
bossPage.Position = UDim2.fromOffset(10, 160)
bossPage.BackgroundTransparency = 1
bossPage.Parent = main

createToggleRow(bossPage, 0, "Авто-фарм боссов + сундуки", false, function(val)
	state.bossFarm = val
	state.engagedAliveBoss = false
	if not val then
		statusLbl.Text = "Статус: фарм остановлен"
	end
end)

local presetBtn = Instance.new("TextButton")
presetBtn.Size = UDim2.new(1, 0, 0, 32)
presetBtn.Position = UDim2.fromOffset(0, 40)
presetBtn.BackgroundColor3 = Color3.fromRGB(28, 49, 84)
presetBtn.Text = "🎯 Пресет: " .. PRESETS[state.presetIndex].label
presetBtn.TextColor3 = Color3.fromRGB(240, 248, 255)
presetBtn.Font = Enum.Font.GothamBold
presetBtn.TextSize = 11
presetBtn.Parent = bossPage
Instance.new("UICorner", presetBtn).CornerRadius = UDim.new(0, 9)

presetBtn.MouseButton1Click:Connect(function()
	state.presetIndex = state.presetIndex + 1
	if state.presetIndex > #PRESETS then state.presetIndex = 1 end
	state.cycleIndex = 1
	state.engagedAliveBoss = false
	presetBtn.Text = "🎯 Пресет: " .. PRESETS[state.presetIndex].label
end)

createToggleRow(bossPage, 78, "Анти-АФК защита (24/7)", true, function(val)
	state.antiAfk = val
	if val then pulseAntiAfk() end
end)

-- Страница 2: FAST REP КАЧ
local repPage = Instance.new("Frame")
repPage.Size = UDim2.new(1, -20, 0, 124)
repPage.Position = UDim2.fromOffset(10, 160)
repPage.BackgroundTransparency = 1
repPage.Visible = false
repPage.Parent = main

createToggleRow(repPage, 0, "Fast Rep (быстрая прокачка)", false, function(val)
	state.fastRep = val
end)

createSlider(repPage, 40, "Репов за один пакет", 1, 50, state.repBatch, "x", function(v)
	state.repBatch = v
end)

local resetBtn = Instance.new("TextButton")
resetBtn.Size = UDim2.new(1, 0, 0, 26)
resetBtn.Position = UDim2.fromOffset(0, 94)
resetBtn.BackgroundColor3 = Color3.fromRGB(84, 38, 52)
resetBtn.Text = "Сбросить счётчик убийств и сундуков"
resetBtn.TextColor3 = Color3.new(1, 1, 1)
resetBtn.Font = Enum.Font.GothamBold
resetBtn.TextSize = 10
resetBtn.Parent = repPage
Instance.new("UICorner", resetBtn).CornerRadius = UDim.new(0, 8)

resetBtn.MouseButton1Click:Connect(function()
	state.killedBosses = 0
	state.openedChests = 0
	killsValueLbl.Text = "0"
	chestsValueLbl.Text = "0"
end)

-- Переключение вкладок
tabBossBtn.MouseButton1Click:Connect(function()
	bossPage.Visible = true
	repPage.Visible = false
	tabBossBtn.BackgroundTransparency = 0
	tabBossBtn.BackgroundColor3 = Color3.fromRGB(52, 120, 210)
	tabBossBtn.TextColor3 = Color3.new(1, 1, 1)
	tabRepBtn.BackgroundTransparency = 1
	tabRepBtn.TextColor3 = Color3.fromRGB(170, 200, 235)
end)

tabRepBtn.MouseButton1Click:Connect(function()
	bossPage.Visible = false
	repPage.Visible = true
	tabRepBtn.BackgroundTransparency = 0
	tabRepBtn.BackgroundColor3 = Color3.fromRGB(52, 120, 210)
	tabRepBtn.TextColor3 = Color3.new(1, 1, 1)
	tabBossBtn.BackgroundTransparency = 1
	tabBossBtn.TextColor3 = Color3.fromRGB(170, 200, 235)
end)

-- Сворачивание меню
local collapsed = false
minBtn.MouseButton1Click:Connect(function()
	collapsed = not collapsed
	statsRow.Visible = not collapsed
	statusLbl.Visible = not collapsed
	tabsFrame.Visible = not collapsed
	bossPage.Visible = (not collapsed) and (tabBossBtn.BackgroundTransparency == 0)
	repPage.Visible = (not collapsed) and (tabRepBtn.BackgroundTransparency == 0)
	if collapsed then
		main.Size = UDim2.fromOffset(300, 42)
		minBtn.Text = "+"
	else
		main.Size = UDim2.fromOffset(300, 290)
		minBtn.Text = "—"
	end
end)

-- =========================================================
-- БЫСТРЫЙ ЦИКЛ БОССОВ И МГНОВЕННОГО СБОРА СУНДУКОВ
-- =========================================================
RunService.Heartbeat:Connect(function()
	if not state.bossFarm then return end
	local _, _, myRoot = getMyParts()
	if not myRoot then return end

	local cur = getCurrentBoss()
	local hitbox = findAliveBossHitbox(cur)
	if hitbox then
		local pos = hitbox.Position - (hitbox.CFrame.LookVector * state.attackOffset)
		myRoot.CFrame = CFrame.lookAt(pos, hitbox.Position)
	end
end)

task.spawn(function()
	while true do
		task.wait(0.05)
		if not state.bossFarm then continue end

      pcall(function()
			local char, _, myRoot = getMyParts()
			if not char or not myRoot then return end

			local cur = getCurrentBoss()
			local hitbox, hum = findAliveBossHitbox(cur)

			if hitbox then
				state.engagedAliveBoss = true
				local hpText = hum and string.format(" (HP: %d)", math.max(0, math.floor(hum.Health))) or ""
				statusLbl.Text = "Бой: " .. cur.short .. hpText

				local tool = getToolByKeyword("punch")
				if tool then
					tool:Activate()
					if type(firetouchinterest) == "function" then
						local handle = tool:FindFirstChild("Handle") or char:FindFirstChild("RightHand") or char:FindFirstChild("Right Arm") or myRoot
						if handle then
							firetouchinterest(handle, hitbox, 0)
							firetouchinterest(handle, hitbox, 1)
						end
					end
				end
			else
				-- Если только что убили живого босса -> мгновенно ТП к сундуку без ожидания исчезновения трупа
				if state.engagedAliveBoss then
					state.engagedAliveBoss = false
					state.killedBosses = state.killedBosses + 1
					killsValueLbl.Text = tostring(state.killedBosses)

					local spotPos, lookTarget, prompt = getChestSpotAndPrompt(cur)
					statusLbl.Text = "Мгновенный сбор: " .. cur.short
					myRoot.CFrame = CFrame.lookAt(spotPos + Vector3.new(0, 2, 0), lookTarget)

					-- 3 быстрых импульса на сундук (~0.25 сек суммарно вместо 3-4 секунд)
					local wasEnabled = prompt and prompt.Enabled
					for _ = 1, 3 do
						if prompt and prompt.Enabled then
							instantFirePrompt(prompt)
						end
						task.wait(0.08)
					end

					if wasEnabled and (not prompt or not prompt.Parent or prompt.Enabled == false) then
						state.openedChests = state.openedChests + 1
						chestsValueLbl.Text = tostring(state.openedChests)
					end
				else
					-- Если босс уже был мёртв, но сундук вдруг доступен — быстро проверяем и забираем
					local spotPos, lookTarget, prompt = getChestSpotAndPrompt(cur)
					if prompt and prompt.Enabled then
						myRoot.CFrame = CFrame.lookAt(spotPos + Vector3.new(0, 2, 0), lookTarget)
						task.wait(0.06)
						instantFirePrompt(prompt)
						task.wait(0.08)
						if not prompt.Parent or prompt.Enabled == false then
							state.openedChests = state.openedChests + 1
							chestsValueLbl.Text = tostring(state.openedChests)
						end
					end
					statusLbl.Text = "Ожидание спавна: " .. cur.short
				end

				-- Сразу переключаемся на следующего босса в пресете
				local list = getCurrentBossList()
				state.cycleIndex = state.cycleIndex + 1
				if state.cycleIndex > #list then
					state.cycleIndex = 1
				end
			end
		end)
	end
end)

-- =========================================================
-- FAST REP ПРОКАЧКА (ПАКЕТНАЯ ОТПРАВКА ПОВТОРЕНИЙ)
-- =========================================================
task.spawn(function()
	while true do
		task.wait(state.repDelay)
		if not state.fastRep then continue end

		pcall(function()
			local char = player.Character
			if not char then return end

			-- Берём гантелю/штангу/тренажёрный инструмент (или то, что уже в руках)
			local tool = char:FindFirstChildOfClass("Tool") or getToolByKeyword("weight") or getToolByKeyword("lift") or getToolByKeyword("pushup")
			local muscleEvent = player:FindFirstChild("muscleEvent")

			for _ = 1, state.repBatch do
				if tool then
					tool:Activate()
				end
				if muscleEvent and muscleEvent:IsA("RemoteEvent") then
					muscleEvent:FireServer("rep")
				end
			end
		end)
	end
end)
