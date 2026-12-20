--╔══════════════════════════════════════════════════════════════╗
--║  FLING SUITE v3.1 — SELF-BOOST COLLISION FLING               ║
--║  The real mechanism. R6/R15 bypasses tune the transfer.      ║
--║  killywilliy build                                            ║
--╚══════════════════════════════════════════════════════════════╝

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local LocalPlayer = Players.LocalPlayer

local Config = {
    RigMode = "Auto",
    FlingMode = "Orbital",   -- Orbital | Slight | Despawn
    FlingPower = 500,
    TouchFling = false,
    LoopFling = false,
    LoopDelay = 0.1,
}

local function detectRig(char)
    if not char then return "R15" end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum then return "R15" end
    return hum.RigType == Enum.HumanoidRigType.R6 and "R6" or "R15"
end

local function resolveRig()
    if Config.RigMode == "Auto" then
        return detectRig(LocalPlayer.Character)
    end
    return Config.RigMode
end

-- ═══════════════════════════════════════════════════════════════
-- CORE: self-boost collision fling (the sample's mechanism)
-- ═══════════════════════════════════════════════════════════════
-- Spike own HRP velocity on RenderStepped, restore next frame.
-- Collision is processed during the spike. Momentum transfers.
-- R6/R15 bypass = HOW we spike (rig-specific), not who we spike.

local function selfSpike(boostVec, restoreDelay)
    local char = LocalPlayer.Character
    if not char then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end

    local origVel = hrp.Velocity
    hrp.Velocity = boostVec
    RunService.RenderStepped:Wait()
    if hrp and hrp.Parent then
        hrp.Velocity = origVel
    end
    if restoreDelay then
        RunService.Stepped:Wait()
    end
end

-- ═══════════════════════════════════════════════════════════════
-- R6 BYPASS
-- ═══════════════════════════════════════════════════════════════
-- R6 has one Torso + flat HumanoidRootPart, minimal joints.
-- Clean momentum transfer. Standard spike works. No extra setup.

local R6 = {}

function R6.Orbital(power)
    -- spin self + spike → target gets spiraled out
    local char = LocalPlayer.Character
    if not char then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end

    local bav = Instance.new("BodyAngularVelocity")
    bav.AngularVelocity = Vector3.new(0, 5000, 0)
    bav.MaxTorque = Vector3.new(math.huge, math.huge, math.huge)
    bav.Parent = hrp

    selfSpike(hrp.Velocity * power + Vector3.new(0, power, 0), true)
    task.delay(0.15, function() if bav then bav:Destroy() end end)
end

function R6.Slight(power)
    local char = LocalPlayer.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    selfSpike(hrp.Velocity + Vector3.new(0, power * 0.3, 0), true)
end

function R6.Despawn(power)
    -- massive spike → target gets culled from client's render distance
    local char = LocalPlayer.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    local orig = hrp.Velocity
    hrp.Velocity = orig * 1e6 + Vector3.new(1e6, 1e6, 1e6)
    RunService.RenderStepped:Wait()
    if hrp and hrp.Parent then hrp.Velocity = orig end
    RunService.Stepped:Wait()
    if hrp and hrp.Parent then hrp.Velocity = orig + Vector3.new(0, 0.1, 0) end
    RunService.RenderStepped:Wait()
    if hrp and hrp.Parent then hrp.Velocity = orig - Vector3.new(0, 0.1, 0) end
end

-- ═══════════════════════════════════════════════════════════════
-- R15 BYPASS
-- ═══════════════════════════════════════════════════════════════
-- R15's Motor6D chain damps momentum transfer.
-- Bypass: enable PlatformStand during spike so self limbs don't
-- resist, AND boost every major part so the collision frame
-- carries full momentum across joints.

local R15 = {}

function R15.Orbital(power)
    local char = LocalPlayer.Character
    if not char then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hrp then return end

    if hum then hum.PlatformStand = true end

    -- boost all parts (R15 chain damping bypass)
    local orig = {}
    for _, p in ipairs(char:GetDescendants()) do
        if p:IsA("BasePart") then
            orig[p] = p.Velocity
            p.Velocity = p.Velocity * power + Vector3.new(0, power, 0)
        end
    end

    local bav = Instance.new("BodyAngularVelocity")
    bav.AngularVelocity = Vector3.new(0, 8000, 0)
    bav.MaxTorque = Vector3.new(math.huge, math.huge, math.huge)
    bav.Parent = hrp

    RunService.RenderStepped:Wait()
    for p, v in pairs(orig) do
        if p and p.Parent then p.Velocity = v end
    end
    task.delay(0.15, function()
        if hum then hum.PlatformStand = false end
        if bav then bav:Destroy() end
    end)
end

function R15.Slight(power)
    local char = LocalPlayer.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    selfSpike(hrp.Velocity + Vector3.new(0, power * 0.3, 0), true)
end

function R15.Despawn(power)
    local char = LocalPlayer.Character
    if not char then return end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hum then hum.PlatformStand = true end

    local orig = {}
    for _, p in ipairs(char:GetDescendants()) do
        if p:IsA("BasePart") then
            orig[p] = p.Velocity
            p.Velocity = p.Velocity * 1e6 + Vector3.new(1e6, 1e6, 1e6)
        end
    end
    RunService.RenderStepped:Wait()
    for p, v in pairs(orig) do
        if p and p.Parent then p.Velocity = v end
    end
    task.delay(0.2, function()
        if hum then hum.PlatformStand = false end
    end)
end

-- ═══════════════════════════════════════════════════════════════
-- DISPATCH
-- ═══════════════════════════════════════════════════════════════
local function doFling()
    local rig = resolveRig()
    local mode = Config.FlingMode
    local p = Config.FlingPower

    if rig == "R6" then
        if mode == "Orbital" then R6.Orbital(p)
        elseif mode == "Slight" then R6.Slight(p)
        elseif mode == "Despawn" then R6.Despawn(p) end
    else
        if mode == "Orbital" then R15.Orbital(p)
        elseif mode == "Slight" then R15.Slight(p)
        elseif mode == "Despawn" then R15.Despawn(p) end
    end
end

-- ═══════════════════════════════════════════════════════════════
-- TOUCH FLING — spike self when touching a player
-- ═══════════════════════════════════════════════════════════════
local debounce = {}
local touchConn = nil

local function onTouch(hit)
    if not Config.TouchFling then return end
    local model = hit:FindFirstAncestorOfClass("Model")
    if not model then return end
    local target = Players:GetPlayerFromCharacter(model)
    if not target or target == LocalPlayer then return end

    local now = tick()
    if debounce[target] and now - debounce[target] < 0.15 then return end
    debounce[target] = now

    doFling()
end

local function bindTouch()
    if touchConn then touchConn:Disconnect() end
    local char = LocalPlayer.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    touchConn = hrp.Touched:Connect(onTouch)
end

LocalPlayer.CharacterAdded:Connect(function()
    task.wait(0.3)
    bindTouch()
end)
if LocalPlayer.Character then bindTouch() end

-- ═══════════════════════════════════════════════════════════════
-- GUI
-- ═══════════════════════════════════════════════════════════════
local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "FlingSuite"
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.Parent = LocalPlayer:WaitForChild("PlayerGui")

local Main = Instance.new("Frame")
Main.Size = UDim2.new(0, 320, 0, 420)
Main.Position = UDim2.new(0, 20, 0, 20)
Main.BackgroundColor3 = Color3.fromRGB(22, 22, 28)
Main.BorderSizePixel = 0
Main.Active = true
Main.Draggable = true
Main.Parent = ScreenGui
local Corner = Instance.new("UICorner")
Corner.CornerRadius = UDim.new(0, 8)
Corner.Parent = Main

local Title = Instance.new("TextLabel")
Title.Size = UDim2.new(1, 0, 0, 36)
Title.BackgroundTransparency = 1
Title.Text = "FLING SUITE v3.1"
Title.TextColor3 = Color3.fromRGB(255, 80, 80)
Title.Font = Enum.Font.GothamBlack
Title.TextSize = 18
Title.Parent = Main

local RigStatus = Instance.new("TextLabel")
RigStatus.Size = UDim2.new(1, 0, 0, 22)
RigStatus.Position = UDim2.new(0, 0, 0, 36)
RigStatus.BackgroundTransparency = 1
RigStatus.Text = "Detected: " .. detectRig(LocalPlayer.Character)
RigStatus.TextColor3 = Color3.fromRGB(180, 180, 190)
RigStatus.Font = Enum.Font.Gotham
RigStatus.TextSize = 12
RigStatus.Parent = Main

local RigRow = Instance.new("Frame")
RigRow.Size = UDim2.new(1, -20, 0, 30)
RigRow.Position = UDim2.new(0, 10, 0, 64)
RigRow.BackgroundTransparency = 1
RigRow.Parent = Main

local function makeRigBtn(text, xPos, mode)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(0, 96, 1, 0)
    btn.Position = UDim2.new(0, xPos, 0, 0)
    btn.BackgroundColor3 = (Config.RigMode == mode) and Color3.fromRGB(80, 180, 120) or Color3.fromRGB(45, 45, 55)
    btn.TextColor3 = Color3.fromRGB(255, 255, 255)
    btn.Text = text
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 12
    btn.Parent = RigRow
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 6)
    c.Parent = btn
    return btn
end

local AutoBtn = makeRigBtn("AUTO", 0, "Auto")
local R6Btn = makeRigBtn("R6", 100, "R6")
local R15Btn = makeRigBtn("R15", 200, "R15")

local function refreshRig()
    AutoBtn.BackgroundColor3 = (Config.RigMode == "Auto") and Color3.fromRGB(80, 180, 120) or Color3.fromRGB(45, 45, 55)
    R6Btn.BackgroundColor3 = (Config.RigMode == "R6") and Color3.fromRGB(80, 180, 120) or Color3.fromRGB(45, 45, 55)
    R15Btn.BackgroundColor3 = (Config.RigMode == "R15") and Color3.fromRGB(80, 180, 120) or Color3.fromRGB(45, 45, 55)
end

AutoBtn.MouseButton1Click:Connect(function() Config.RigMode = "Auto"; refreshRig() end)
R6Btn.MouseButton1Click:Connect(function() Config.RigMode = "R6"; refreshRig() end)
R15Btn.MouseButton1Click:Connect(function() Config.RigMode = "R15"; refreshRig() end)

local ModeRow = Instance.new("Frame")
ModeRow.Size = UDim2.new(1, -20, 0, 30)
ModeRow.Position = UDim2.new(0, 10, 0, 106)
ModeRow.BackgroundTransparency = 1
ModeRow.Parent = Main

local function makeModeBtn(text, xPos, mode)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(0, 96, 1, 0)
    btn.Position = UDim2.new(0, xPos, 0, 0)
    btn.BackgroundColor3 = (Config.FlingMode == mode) and Color3.fromRGB(220, 80, 80) or Color3.fromRGB(45, 45, 55)
    btn.TextColor3 = Color3.fromRGB(255, 255, 255)
    btn.Text = text
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 12
    btn.Parent = ModeRow
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 6)
    c.Parent = btn
    return btn
end

local OrbBtn = makeModeBtn("ORBITAL", 0, "Orbital")
local SltBtn = makeModeBtn("SLIGHT", 100, "Slight")
local DspBtn = makeModeBtn("DESPAWN", 200, "Despawn")

local function refreshMode()
    OrbBtn.BackgroundColor3 = (Config.FlingMode == "Orbital") and Color3.fromRGB(220, 80, 80) or Color3.fromRGB(45, 45, 55)
    SltBtn.BackgroundColor3 = (Config.FlingMode == "Slight") and Color3.fromRGB(220, 80, 80) or Color3.fromRGB(45, 45, 55)
    DspBtn.BackgroundColor3 = (Config.FlingMode == "Despawn") and Color3.fromRGB(220, 80, 80) or Color3.fromRGB(45, 45, 55)
end

OrbBtn.MouseButton1Click:Connect(function() Config.FlingMode = "Orbital"; refreshMode() end)
SltBtn.MouseButton1Click:Connect(function() Config.FlingMode = "Slight"; refreshMode() end)
DspBtn.MouseButton1Click:Connect(function() Config.FlingMode = "Despawn"; refreshMode() end)

local TouchBtn = Instance.new("TextButton")
TouchBtn.Size = UDim2.new(1, -20, 0, 36)
TouchBtn.Position = UDim2.new(0, 10, 0, 146)
TouchBtn.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
TouchBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
TouchBtn.Text = "TOUCH FLING: OFF"
TouchBtn.Font = Enum.Font.GothamBold
TouchBtn.TextSize = 13
TouchBtn.Parent = Main
local tbc = Instance.new("UICorner")
tbc.CornerRadius = UDim.new(0, 6)
tbc.Parent = TouchBtn

TouchBtn.MouseButton1Click:Connect(function()
    Config.TouchFling = not Config.TouchFling
    TouchBtn.Text = "TOUCH FLING: " .. (Config.TouchFling and "ON" or "OFF")
    TouchBtn.BackgroundColor3 = Config.TouchFling and Color3.fromRGB(80, 180, 120) or Color3.fromRGB(45, 45, 55)
end)

local ManualBtn = Instance.new("TextButton")
ManualBtn.Size = UDim2.new(1, -20, 0, 42)
ManualBtn.Position = UDim2.new(0, 10, 0, 190)
ManualBtn.BackgroundColor3 = Color3.fromRGB(220, 60, 60)
ManualBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
ManualBtn.Text = "FLING NOW"
ManualBtn.Font = Enum.Font.GothamBlack
ManualBtn.TextSize = 15
ManualBtn.Parent = Main
local mc = Instance.new("UICorner")
mc.CornerRadius = UDim.new(0, 6)
mc.Parent = ManualBtn

ManualBtn.MouseButton1Click:Connect(doFling)

local PowerLabel = Instance.new("TextLabel")
PowerLabel.Size = UDim2.new(1, -20, 0, 18)
PowerLabel.Position = UDim2.new(0, 10, 0, 242)
PowerLabel.BackgroundTransparency = 1
PowerLabel.Text = "Power: " .. Config.FlingPower
PowerLabel.TextColor3 = Color3.fromRGB(180, 180, 190)
PowerLabel.Font = Enum.Font.Gotham
PowerLabel.TextSize = 11
PowerLabel.TextXAlignment = Enum.TextXAlignment.Left
PowerLabel.Parent = Main

local PowerBar = Instance.new("Frame")
PowerBar.Size = UDim2.new(1, -20, 0, 8)
PowerBar.Position = UDim2.new(0, 10, 0, 264)
PowerBar.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
PowerBar.BorderSizePixel = 0
PowerBar.Parent = Main
local pbc = Instance.new("UICorner")
pbc.CornerRadius = UDim.new(0, 4)
pbc.Parent = PowerBar

local PowerFill = Instance.new("Frame")
PowerFill.Size = UDim2.new(0, 0, 1, 0)
PowerFill.BackgroundColor3 = Color3.fromRGB(220, 80, 80)
PowerFill.BorderSizePixel = 0
PowerFill.Parent = PowerBar
local pfc = Instance.new("UICorner")
pfc.CornerRadius = UDim.new(0, 4)
pfc.Parent = PowerFill

local PowerBtn = Instance.new("TextButton")
PowerBtn.Size = UDim2.new(1, -20, 0, 24)
PowerBtn.Position = UDim2.new(0, 10, 0, 280)
PowerBtn.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
PowerBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
PowerBtn.Text = "Set Power (cycle)"
PowerBtn.Font = Enum.Font.Gotham
PowerBtn.TextSize = 11
PowerBtn.Parent = Main
local pbc2 = Instance.new("UICorner")
pbc2.CornerRadius = UDim.new(0, 6)
pbc2.Parent = PowerBtn

local powerSteps = {100, 300, 500, 800, 1200, 2000, 5000}
local powerIndex = 3

PowerBtn.MouseButton1Click:Connect(function()
    powerIndex = powerIndex % #powerSteps + 1
    Config.FlingPower = powerSteps[powerIndex]
    PowerLabel.Text = "Power: " .. Config.FlingPower
    PowerFill.Size = UDim2.new(powerIndex / #powerSteps, 0, 1, 0)
end)

local LoopBtn = Instance.new("TextButton")
LoopBtn.Size = UDim2.new(1, -20, 0, 28)
LoopBtn.Position = UDim2.new(0, 10, 0, 310)
LoopBtn.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
LoopBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
LoopBtn.Text = "Loop: OFF"
LoopBtn.Font = Enum.Font.GothamBold
LoopBtn.TextSize = 12
LoopBtn.Parent = Main
local lc = Instance.new("UICorner")
lc.CornerRadius = UDim.new(0, 6)
lc.Parent = LoopBtn

LoopBtn.MouseButton1Click:Connect(function()
    Config.LoopFling = not Config.LoopFling
    LoopBtn.Text = "Loop: " .. (Config.LoopFling and "ON" or "OFF")
    LoopBtn.BackgroundColor3 = Config.LoopFling and Color3.fromRGB(80, 180, 120) or Color3.fromRGB(45, 45, 55)
end)

-- loop: continuous spike as you walk into targets
task.spawn(function()
    while true do
        task.wait(Config.LoopDelay)
        if Config.LoopFling and Config.TouchFling then
            doFling()
        end
    end
end)

LocalPlayer.CharacterAdded:Connect(function(char)
    task.wait(0.3)
    RigStatus.Text = "Detected: " .. detectRig(char)
    bindTouch()
end)