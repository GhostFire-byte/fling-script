--╔══════════════════════════════════════════════════════════════╗
--║  FLING SUITE v4.5 — Team Detection + Hold-Until-Flung        ║
--║  Server Team / TeamColor / Neutral / Attribute fallback      ║
--║  Skips teammates by default (toggleable)                      ║
--║  killywilliy build                                            ║
--╚══════════════════════════════════════════════════════════════╝

if _G.FlingSuite_Cleanup then
    pcall(_G.FlingSuite_Cleanup)
end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Teams = game:GetService("Teams")
local LocalPlayer = Players.LocalPlayer

-- ═══════════════════════════════════════════════════════════════
-- CONFIG
-- ═══════════════════════════════════════════════════════════════
local Config = {
    RigMode        = "Auto",
    FlingMode      = "Orbital",
    Armed          = false,
    Speed          = 16,
    Power          = 1.0,
    TouchFling     = false,
    LoopFling      = false,
    AutoStopOnDeath = true,
    UseEmote       = true,
    EmoteId        = "133566007754001",
    ToggleKey      = Enum.KeyCode.X,
    FireKey        = Enum.KeyCode.T,
    -- Team detection
    TeamDetection   = true,   -- detect teams via server/color/neutral
    FlingTeammates  = false,  -- false = skip teammates, true = fling everyone
    -- Loop timings
    LoopTeleportDelay    = 0.03,
    LoopSpikeDuration    = 0.5,
    LoopPlayerDelay      = 0.12,
    LoopCycleDelay       = 0.4,
    LoopFlingVelThreshold = 80,
    LoopFlingAngThreshold = 40,
    LoopMinHoldTime       = 0.08,
}

local ModeValues = {
    Orbital = { linear = 100000, angular = 100000 },
    Slight  = { linear = 20000,  angular = 0 },
    Despawn = { linear = 500000, angular = 50000 },
}

local RigPowerMul = {
    R6  = 1.0,
    R15 = 1.2,
}

local PresetAnimations = {
    ["Dropkick"]             = "133566007754001",
    ["Dropkicking [TRENDY]"] = "90717656419568",
    ["Tenna Kick"]           = "118139885865308",
    ["MMA Kick"]             = "88347541858075",
    ["Slap"]                 = "108225134235478",
    ["Slap2"]                = "78221709455150",
    ["Push"]                 = "135890160317037",
    ["Push2"]                = "82070755455634",
}
local PresetNames = { "Dropkick", "Dropkicking [TRENDY]", "Tenna Kick", "MMA Kick", "Slap", "Slap2", "Push", "Push2" }

-- ═══════════════════════════════════════════════════════════════
-- STATE
-- ═══════════════════════════════════════════════════════════════
local flingActive      = false
local flingTrack       = nil
local flingThread      = nil
local isSpike          = false
local lastFire         = 0
local FIRE_COOLDOWN    = 0.5
local FLING_TIMEOUT    = 300

local antiFlingEnabled = false
local lastSafeCFrame   = nil
local noClipEnabled    = false
local noClipStates     = setmetatable({}, {__mode = "k"})
local godEnabled       = false

local connections = {}
local function track(name, conn)
    if connections[name] then pcall(function() connections[name]:Disconnect() end) end
    connections[name] = conn
end
local function untrack(name)
    if connections[name] then
        pcall(function() connections[name]:Disconnect() end)
        connections[name] = nil
    end
end

-- ═══════════════════════════════════════════════════════════════
-- TEAM DETECTOR
-- ═══════════════════════════════════════════════════════════════
-- Reads team info from multiple signals:
--   1. player.Team (Team object — most reliable)
--   2. player.TeamColor (BrickColor — chat name color, team color)
--   3. player.Neutral (bool — true = free agent)
--   4. Custom attributes (games with their own team systems)
--   5. BodyColors (visual fallback)
local TeamDetector = {}

function TeamDetector.GetInfo(player)
    if not player then return nil end

    local info = {
        player      = player,
        team        = nil,
        teamName    = nil,
        teamColor   = nil,
        neutral     = true,
        customTag   = nil,
        bodyColor   = nil,
        hasAnyTeam  = false,
    }

    -- 1. Team object
    local ok, team = pcall(function() return player.Team end)
    if ok and team then
        info.team     = team
        info.teamName = team.Name
        local ok2, tc = pcall(function() return team.TeamColor end)
        if ok2 then info.teamColor = tc end
        info.neutral   = false
        info.hasAnyTeam = true
    end

    -- 2. TeamColor property (BrickColor)
    local ok3, ptc = pcall(function() return player.TeamColor end)
    if ok3 and ptc then
        if not info.teamColor then info.teamColor = ptc end
    end

    -- 3. Neutral flag
    local ok4, neutral = pcall(function() return player.Neutral end)
    if ok4 and neutral ~= nil then
        info.neutral = neutral
    end

    -- 4. Custom attributes (games with custom team systems)
    local okA, attrTeam = pcall(function() return player:GetAttribute("Team") end)
    if okA and attrTeam then
        info.customTag = tostring(attrTeam)
        info.hasAnyTeam = true
    else
        local okB, attrColor = pcall(function() return player:GetAttribute("TeamColor") end)
        if okB and attrColor then
            info.customTag = tostring(attrColor)
            info.hasAnyTeam = true
        end
    end

    -- 5. BodyColors fallback (visual)
    if player.Character then
        local bc = player.Character:FindFirstChildOfClass("BodyColors")
        if bc then
            local okC, torso = pcall(function() return bc.TorsoColor3 end)
            if okC then info.bodyColor = torso end
        end
    end

    return info
end

-- Is target a teammate of LocalPlayer?
function TeamDetector.IsTeammate(targetPlayer)
    if not Config.TeamDetection then return false end
    if not targetPlayer or targetPlayer == LocalPlayer then return false end

    local me    = TeamDetector.GetInfo(LocalPlayer)
    local them  = TeamDetector.GetInfo(targetPlayer)
    if not me or not them then return false end

    -- Neutral players can't be teammates
    if me.neutral or them.neutral then
        -- But if both have custom team tags and they match, treat as teammate
        if me.customTag and them.customTag and me.customTag == them.customTag then
            return true
        end
        return false
    end

    -- Same Team object (strongest signal)
    if me.team and them.team and me.team == them.team then
        return true
    end

    -- Same team name (teams can be duplicated by name)
    if me.teamName and them.teamName and me.teamName == them.teamName then
        return true
    end

    -- Same TeamColor (BrickColor) — "name color" / "team color"
    if me.teamColor and them.teamColor then
        local ok, same = pcall(function() return me.teamColor == them.teamColor end)
        if ok and same then
            return true
        end
    end

    -- Same custom team tag
    if me.customTag and them.customTag and me.customTag == them.customTag then
        return true
    end

    return false
end

-- Is target an enemy (has team, different from mine)?
function TeamDetector.IsEnemy(targetPlayer)
    if not Config.TeamDetection then return true end
    if not targetPlayer or targetPlayer == LocalPlayer then return false end

    local me   = TeamDetector.GetInfo(LocalPlayer)
    local them = TeamDetector.GetInfo(targetPlayer)
    if not me or not them then return true end

    -- If either neutral, not an enemy (just free agent)
    if me.neutral or them.neutral then return false end

    return not TeamDetector.IsTeammate(targetPlayer)
end

-- Human-readable team label for status display
function TeamDetector.GetLabel(player)
    local info = TeamDetector.GetInfo(player)
    if not info then return "?" end
    if info.teamName then return info.teamName end
    if info.customTag then return info.customTag end
    if info.neutral then return "Neutral" end
    if info.teamColor then return info.teamColor.Name end
    return "Unknown"
end

-- ═══════════════════════════════════════════════════════════════
-- RIG DETECTION
-- ═══════════════════════════════════════════════════════════════
local function detectRig(char)
    if not char then return "R15" end
    local hum = char:FindFirstChildWhichIsA("Humanoid")
    if not hum then return "R15" end
    if hum.RigType == Enum.HumanoidRigType.R6 then return "R6" end
    return "R15"
end

local function resolveRig()
    if Config.RigMode == "Auto" then
        return detectRig(LocalPlayer.Character)
    end
    return Config.RigMode
end

-- ═══════════════════════════════════════════════════════════════
-- ANIMATION
-- ═══════════════════════════════════════════════════════════════
local function playEmote(id)
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildWhichIsA("Humanoid")
    if not hum then return nil end

    local anim = Instance.new("Animation")
    anim.AnimationId = "rbxassetid://" .. tostring(id)

    local ok, track = pcall(function() return hum:LoadAnimation(anim) end)
    if not ok or not track then return nil end

    pcall(function()
        track.Priority = Enum.AnimationPriority.Action
        track.Looped   = true
        track:Play()
    end)

    return track
end

-- ═══════════════════════════════════════════════════════════════
-- FLING CORE HELPERS
-- ═══════════════════════════════════════════════════════════════
local function getSpikeValues()
    local m = ModeValues[Config.FlingMode] or ModeValues.Orbital
    local rigMul = RigPowerMul[resolveRig()] or 1.0
    local total = Config.Power * rigMul
    return m.linear * total, m.angular * total
end

local function setVel(part, lin, ang)
    pcall(function()
        part.AssemblyLinearVelocity  = lin
        part.AssemblyAngularVelocity = ang
        part.Velocity                = lin
        part.RotVelocity             = ang
    end)
end

local function cleanStop()
    local c = LocalPlayer.Character
    local r = c and c:FindFirstChild("HumanoidRootPart")
    local h = c and c:FindFirstChildWhichIsA("Humanoid")
    if r then setVel(r, Vector3.zero, Vector3.zero) end
    if h then
        pcall(function()
            h.PlatformStand = false
            h.Sit = false
        end)
    end
end

local function stopFling()
    flingActive = false
end

local function isTargetFlung(targetChar)
    if not targetChar then return false end
    local hrp = targetChar:FindFirstChild("HumanoidRootPart")
    if not hrp then return false end

    local lin = hrp.AssemblyLinearVelocity
    local ang = hrp.AssemblyAngularVelocity

    return lin.Magnitude > Config.LoopFlingVelThreshold
        or ang.Magnitude > Config.LoopFlingAngThreshold
        or lin.Y > Config.LoopFlingVelThreshold
        or lin.Y < -Config.LoopFlingVelThreshold
end

-- ═══════════════════════════════════════════════════════════════
-- NORMAL FLING
-- ═══════════════════════════════════════════════════════════════
local function startNormalFling()
    if flingActive then return end
    if not Config.Armed then return end

    local char = LocalPlayer.Character
    local hrp  = char and char:FindFirstChild("HumanoidRootPart")
    local hum  = char and char:FindFirstChildWhichIsA("Humanoid")
    if not (hrp and hum) then return end

    flingActive = true

    if Config.UseEmote and Config.EmoteId and Config.EmoteId ~= "" then
        flingTrack = playEmote(Config.EmoteId)
    end

    flingThread = task.spawn(function()
        local flip = 1
        local timeout = tick() + FLING_TIMEOUT

        local ok, err = pcall(function()
            while flingActive do
                if tick() > timeout then break end

                RunService.Heartbeat:Wait()

                local c = LocalPlayer.Character
                local r = c and c:FindFirstChild("HumanoidRootPart")
                local h = c and c:FindFirstChildWhichIsA("Humanoid")
                if not (r and h) then break end
                if Config.AutoStopOnDeath and h.Health <= 0 then break end

                local dir  = h.MoveDirection
                flip = flip * -1

                local sLin, sAng = getSpikeValues()
                isSpike = true

                setVel(r,
                    Vector3.new(sLin * flip, 0, sLin * flip),
                    Vector3.new(sAng * flip, sAng * flip, sAng * flip)
                )

                RunService.RenderStepped:Wait()

                if not flingActive then break end

                if dir.Magnitude > 0 then
                    local spd = Config.Speed
                    setVel(r,
                        Vector3.new(dir.X * spd, -2, dir.Z * spd),
                        Vector3.zero
                    )
                else
                    setVel(r, Vector3.new(0, -2, 0), Vector3.zero)
                end

                isSpike = false
            end
        end)

        if not ok then
            warn("[FlingSuite] normal fling error:", err)
        end

        flingActive = false
        isSpike = false

        if flingTrack then
            pcall(function() flingTrack:Stop() end)
            flingTrack = nil
        end

        cleanStop()
    end)
end

-- ═══════════════════════════════════════════════════════════════
-- LOOP FLING — TEAM-FILTERED + HOLD UNTIL FLUNG
-- ═══════════════════════════════════════════════════════════════
local function getValidTargets()
    local list = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer and p.Character then
            -- TEAM FILTER: skip teammates unless override enabled
            local skip = false
            if Config.TeamDetection and not Config.FlingTeammates then
                if TeamDetector.IsTeammate(p) then
                    skip = true
                end
            end

            if not skip then
                local hrp = p.Character:FindFirstChild("HumanoidRootPart")
                local hum = p.Character:FindFirstChildWhichIsA("Humanoid")
                if hrp and hum and hum.Health > 0 then
                    table.insert(list, p)
                end
            end
        end
    end
    return list
end

local function startLoopFling()
    if flingActive then return end
    if not Config.Armed then return end

    local char = LocalPlayer.Character
    local hrp  = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end

    flingActive = true

    if Config.UseEmote and Config.EmoteId and Config.EmoteId ~= "" then
        flingTrack = playEmote(Config.EmoteId)
    end

    flingThread = task.spawn(function()
        local timeout = tick() + FLING_TIMEOUT

        local ok, err = pcall(function()
            while flingActive do
                if tick() > timeout then break end

                local targets = getValidTargets()

                if #targets == 0 then
                    task.wait(0.5)
                else
                    for _, target in ipairs(targets) do
                        if not flingActive then break end

                        local tChar = target.Character
                        local tHRP = tChar and tChar:FindFirstChild("HumanoidRootPart")
                        local tHum = tChar and tChar:FindFirstChildWhichIsA("Humanoid")

                        if tHRP and tHum and tHum.Health > 0 then
                            local myChar = LocalPlayer.Character
                            local myHRP = myChar and myChar:FindFirstChild("HumanoidRootPart")
                            local myHum = myChar and myChar:FindFirstChildWhichIsA("Humanoid")

                            if myHRP and myHum then
                                if Config.AutoStopOnDeath and myHum.Health <= 0 then
                                    break
                                end

                                -- Teleport INSIDE target
                                pcall(function()
                                    myHRP.CFrame = tHRP.CFrame
                                end)

                                task.wait(Config.LoopTeleportDelay)

                                if not flingActive then break end

                                -- SPIKE AND HOLD
                                local sLin, sAng = getSpikeValues()
                                local holdStart = tick()
                                local maxHold = holdStart + Config.LoopSpikeDuration
                                local flip = 1

                                isSpike = true

                                while flingActive and tick() < maxHold do
                                    RunService.Heartbeat:Wait()

                                    local c = LocalPlayer.Character
                                    local r = c and c:FindFirstChild("HumanoidRootPart")
                                    if not r then break end

                                    local tc = target.Character
                                    local tr = tc and tc:FindFirstChild("HumanoidRootPart")
                                    local th = tc and tc:FindFirstChildWhichIsA("Humanoid")

                                    if not (tr and th and th.Health > 0) then
                                        break
                                    end

                                    local elapsed = tick() - holdStart
                                    if elapsed > Config.LoopMinHoldTime then
                                        if isTargetFlung(tc) then
                                            break
                                        end
                                    end

                                    pcall(function()
                                        r.CFrame = tr.CFrame
                                    end)

                                    flip = flip * -1

                                    setVel(r,
                                        Vector3.new(sLin * flip, 0, sLin * flip),
                                        Vector3.new(sAng * flip, sAng * flip, sAng * flip)
                                    )

                                    RunService.RenderStepped:Wait()

                                    if r then
                                        setVel(r, Vector3.zero, Vector3.zero)
                                    end
                                end

                                isSpike = false

                                local c = LocalPlayer.Character
                                local r = c and c:FindFirstChild("HumanoidRootPart")
                                if r then setVel(r, Vector3.zero, Vector3.zero) end

                                task.wait(Config.LoopPlayerDelay)
                            end
                        end
                    end

                    task.wait(Config.LoopCycleDelay)
                end
            end
        end)

        if not ok then
            warn("[FlingSuite] loop fling error:", err)
        end

        flingActive = false
        isSpike = false

        if flingTrack then
            pcall(function() flingTrack:Stop() end)
            flingTrack = nil
        end

        cleanStop()
    end)
end

-- ═══════════════════════════════════════════════════════════════
-- TOGGLE / DISPATCH
-- ═══════════════════════════════════════════════════════════════
local function toggleFling()
    local now = tick()
    if now - lastFire < FIRE_COOLDOWN then return end
    lastFire = now

    if flingActive then
        stopFling()
        return
    end

    if Config.LoopFling then
        startLoopFling()
    else
        startNormalFling()
    end
end

-- ═══════════════════════════════════════════════════════════════
-- TOUCH FLING (team-filtered)
-- ═══════════════════════════════════════════════════════════════
local touchDebounce = {}
local touchConn = nil

local function onTouch(hit)
    if not Config.TouchFling then return end
    if not Config.Armed then return end
    if Config.LoopFling then return end

    local model = hit:FindFirstAncestorOfClass("Model")
    if not model then return end

    local target = Players:GetPlayerFromCharacter(model)
    if not target or target == LocalPlayer then return end

    -- TEAM FILTER
    if Config.TeamDetection and not Config.FlingTeammates then
        if TeamDetector.IsTeammate(target) then return end
    end

    local now = tick()
    if touchDebounce[target] and now - touchDebounce[target] < 0.15 then return end
    touchDebounce[target] = now

    if not flingActive then
        startNormalFling()
    end
end

local function bindTouch()
    if touchConn then
        pcall(function() touchConn:Disconnect() end)
        touchConn = nil
    end
    local char = LocalPlayer.Character
    local hrp  = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    touchConn = hrp.Touched:Connect(onTouch)
end

-- ═══════════════════════════════════════════════════════════════
-- ANTI-FLING
-- ═══════════════════════════════════════════════════════════════
local function setAntiFling(state)
    antiFlingEnabled = state
    if state then
        local char = LocalPlayer.Character
        local hrp  = char and char:FindFirstChild("HumanoidRootPart")
        if hrp then lastSafeCFrame = hrp.CFrame end

        untrack("antiFlingLoop")
        local conn = RunService.Stepped:Connect(function()
            if not antiFlingEnabled then return end
            if isSpike then return end

            local c = LocalPlayer.Character
            local r = c and c:FindFirstChild("HumanoidRootPart")
            local h = c and c:FindFirstChildWhichIsA("Humanoid")
            if not (r and h) then return end
            if h.Health <= 0 then return end

            local vel = r.AssemblyLinearVelocity
            local ang = r.AssemblyAngularVelocity

            local isFlinged = ang.Magnitude > 120
                           or vel.Magnitude > 500
                           or vel.Y > 400
                           or vel.Y < -500

            if isFlinged then
                r.AssemblyLinearVelocity  = Vector3.zero
                r.AssemblyAngularVelocity = Vector3.zero
                if lastSafeCFrame then r.CFrame = lastSafeCFrame end

                local st = h:GetState()
                if st == Enum.HumanoidStateType.Physics or st == Enum.HumanoidStateType.Ragdoll then
                    pcall(function() h:ChangeState(Enum.HumanoidStateType.Running) end)
                end
            else
                if vel.Magnitude < 100 and ang.Magnitude < 50 then
                    lastSafeCFrame = r.CFrame
                end
            end
        end)
        track("antiFlingLoop", conn)
    else
        untrack("antiFlingLoop")
        lastSafeCFrame = nil
    end
end

-- ═══════════════════════════════════════════════════════════════
-- NOCLIP
-- ═══════════════════════════════════════════════════════════════
local function hookNoClip(char)
    if not noClipEnabled or not char then return end
    for _, part in ipairs(char:GetDescendants()) do
        if part:IsA("BasePart") and noClipStates[part] == nil then
            noClipStates[part] = part.CanCollide
        end
    end
    for part in pairs(noClipStates) do
        if part and part.Parent then
            pcall(function() part.CanCollide = false end)
        end
    end
end

local function setNoClip(state)
    noClipEnabled = state
    if state then
        if LocalPlayer.Character then hookNoClip(LocalPlayer.Character) end
        untrack("noclipLoop")
        local conn = RunService.Stepped:Connect(function()
            if not noClipEnabled then return end
            local char = LocalPlayer.Character
            if not char then return end
            for _, part in ipairs(char:GetDescendants()) do
                if part:IsA("BasePart") and part.CanCollide then
                    if noClipStates[part] == nil then noClipStates[part] = true end
                    pcall(function() part.CanCollide = false end)
                end
            end
        end)
        track("noclipLoop", conn)
    else
        untrack("noclipLoop")
        for part, orig in pairs(noClipStates) do
            if part and part.Parent then
                pcall(function() part.CanCollide = orig end)
            end
        end
        for k in pairs(noClipStates) do noClipStates[k] = nil end
    end
end

-- ═══════════════════════════════════════════════════════════════
-- GODMODE
-- ═══════════════════════════════════════════════════════════════
local function setGod(state)
    godEnabled = state
    if state then
        untrack("godLoop")
        local conn = RunService.Heartbeat:Connect(function()
            if not godEnabled then return end
            local char = LocalPlayer.Character
            local hum  = char and char:FindFirstChildWhichIsA("Humanoid")
            if hum then pcall(function() hum.Health = 100 end) end
        end)
        track("godLoop", conn)
    else
        untrack("godLoop")
    end
end

-- ═══════════════════════════════════════════════════════════════
-- GUI
-- ═══════════════════════════════════════════════════════════════
local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "FlingSuite"
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.Parent = LocalPlayer:WaitForChild("PlayerGui")

local Main = Instance.new("Frame")
Main.Size = UDim2.new(0, 320, 0, 600)
Main.Position = UDim2.new(0, 20, 0, 20)
Main.BackgroundColor3 = Color3.fromRGB(18, 20, 28)
Main.BorderSizePixel = 0
Main.Active = true
Main.Draggable = true
Main.Parent = ScreenGui
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 8)
corner.Parent = Main

local Title = Instance.new("TextLabel")
Title.Size = UDim2.new(1, 0, 0, 34)
Title.BackgroundTransparency = 1
Title.Text = "FLING SUITE v4.5"
Title.TextColor3 = Color3.fromRGB(255, 70, 70)
Title.Font = Enum.Font.GothamBlack
Title.TextSize = 18
Title.Parent = Main

local Status = Instance.new("TextLabel")
Status.Size = UDim2.new(1, -20, 0, 20)
Status.Position = UDim2.new(0, 10, 0, 34)
Status.BackgroundTransparency = 1
Status.Text = "Armed: OFF | Active: OFF"
Status.TextColor3 = Color3.fromRGB(150, 160, 175)
Status.Font = Enum.Font.Gotham
Status.TextSize = 11
Status.TextXAlignment = Enum.TextXAlignment.Left
Status.Parent = Main

-- Team status bar (shows your team + target count)
local TeamStatus = Instance.new("TextLabel")
TeamStatus.Size = UDim2.new(1, -20, 0, 18)
TeamStatus.Position = UDim2.new(0, 10, 0, 52)
TeamStatus.BackgroundTransparency = 1
TeamStatus.Text = ""
TeamStatus.TextColor3 = Color3.fromRGB(120, 200, 150)
TeamStatus.Font = Enum.Font.Gotham
TeamStatus.TextSize = 10
TeamStatus.TextXAlignment = Enum.TextXAlignment.Left
TeamStatus.Parent = Main

local function updateStatus()
    Status.Text = string.format("Armed: %s | Active: %s | Rig: %s",
        Config.Armed and "ON" or "OFF",
        flingActive and "ON" or "OFF",
        resolveRig())

    -- Team info line
    local myLabel = TeamDetector.GetLabel(LocalPlayer)
    local myInfo = TeamDetector.GetInfo(LocalPlayer)
    local teamStr = myLabel
    if myInfo and myInfo.teamColor then
        teamStr = teamStr .. " (" .. myInfo.teamColor.Name .. ")"
    end

    local targetCount = 0
    local teamCount = 0
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer and p.Character then
            local hrp = p.Character:FindFirstChild("HumanoidRootPart")
            local hum = p.Character:FindFirstChildWhichIsA("Humanoid")
            if hrp and hum and hum.Health > 0 then
                if TeamDetector.IsTeammate(p) then
                    teamCount = teamCount + 1
                else
                    targetCount = targetCount + 1
                end
            end
        end
    end

    TeamStatus.Text = string.format("Team: %s | Targets: %d | Teammates: %d", teamStr, targetCount, teamCount)
end

local function makeRigBtn(text, xPos, mode)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(0, 96, 0, 28)
    btn.Position = UDim2.new(0, 10 + xPos, 0, 80)
    btn.BackgroundColor3 = (Config.RigMode == mode) and Color3.fromRGB(60, 180, 110) or Color3.fromRGB(40, 45, 55)
    btn.TextColor3 = Color3.fromRGB(255, 255, 255)
    btn.Text = text
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 12
    btn.Parent = Main
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 6)
    c.Parent = btn
    return btn
end

local AutoBtn = makeRigBtn("AUTO", 0, "Auto")
local R6Btn   = makeRigBtn("R6", 100, "R6")
local R15Btn  = makeRigBtn("R15", 200, "R15")

local function refreshRig()
    AutoBtn.BackgroundColor3 = (Config.RigMode == "Auto") and Color3.fromRGB(60, 180, 110) or Color3.fromRGB(40, 45, 55)
    R6Btn.BackgroundColor3   = (Config.RigMode == "R6")   and Color3.fromRGB(60, 180, 110) or Color3.fromRGB(40, 45, 55)
    R15Btn.BackgroundColor3  = (Config.RigMode == "R15")  and Color3.fromRGB(60, 180, 110) or Color3.fromRGB(40, 45, 55)
    updateStatus()
end
AutoBtn.MouseButton1Click:Connect(function() Config.RigMode = "Auto"; refreshRig() end)
R6Btn.MouseButton1Click:Connect(function() Config.RigMode = "R6"; refreshRig() end)
R15Btn.MouseButton1Click:Connect(function() Config.RigMode = "R15"; refreshRig() end)

local ModeLabel = Instance.new("TextLabel")
ModeLabel.Size = UDim2.new(1, -20, 0, 16)
ModeLabel.Position = UDim2.new(0, 10, 0, 114)
ModeLabel.BackgroundTransparency = 1
ModeLabel.Text = "Fling Mode"
ModeLabel.TextColor3 = Color3.fromRGB(140, 150, 165)
ModeLabel.Font = Enum.Font.Gotham
ModeLabel.TextSize = 10
ModeLabel.TextXAlignment = Enum.TextXAlignment.Left
ModeLabel.Parent = Main

local function makeModeBtn(text, xPos, mode)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(0, 96, 0, 28)
    btn.Position = UDim2.new(0, 10 + xPos, 0, 132)
    btn.BackgroundColor3 = (Config.FlingMode == mode) and Color3.fromRGB(220, 70, 70) or Color3.fromRGB(40, 45, 55)
    btn.TextColor3 = Color3.fromRGB(255, 255, 255)
    btn.Text = text
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 11
    btn.Parent = Main
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 6)
    c.Parent = btn
    return btn
end

local OrbBtn = makeModeBtn("ORBITAL", 0, "Orbital")
local SltBtn = makeModeBtn("SLIGHT", 100, "Slight")
local DspBtn = makeModeBtn("DESPAWN", 200, "Despawn")

local function refreshMode()
    OrbBtn.BackgroundColor3 = (Config.FlingMode == "Orbital") and Color3.fromRGB(220, 70, 70) or Color3.fromRGB(40, 45, 55)
    SltBtn.BackgroundColor3 = (Config.FlingMode == "Slight")  and Color3.fromRGB(220, 70, 70) or Color3.fromRGB(40, 45, 55)
    DspBtn.BackgroundColor3 = (Config.FlingMode == "Despawn") and Color3.fromRGB(220, 70, 70) or Color3.fromRGB(40, 45, 55)
end
OrbBtn.MouseButton1Click:Connect(function() Config.FlingMode = "Orbital"; refreshMode() end)
SltBtn.MouseButton1Click:Connect(function() Config.FlingMode = "Slight";  refreshMode() end)
DspBtn.MouseButton1Click:Connect(function() Config.FlingMode = "Despawn"; refreshMode() end)

local EmoteLabel = Instance.new("TextLabel")
EmoteLabel.Size = UDim2.new(1, -20, 0, 16)
EmoteLabel.Position = UDim2.new(0, 10, 0, 168)
EmoteLabel.BackgroundTransparency = 1
EmoteLabel.Text = "Emote Animation"
EmoteLabel.TextColor3 = Color3.fromRGB(140, 150, 165)
EmoteLabel.Font = Enum.Font.Gotham
EmoteLabel.TextSize = 10
EmoteLabel.TextXAlignment = Enum.TextXAlignment.Left
EmoteLabel.Parent = Main

local emoteIndex = 1
for i, name in ipairs(PresetNames) do
    if PresetAnimations[name] == Config.EmoteId then emoteIndex = i; break end
end

local EmoteBtn = Instance.new("TextButton")
EmoteBtn.Size = UDim2.new(1, -20, 0, 28)
EmoteBtn.Position = UDim2.new(0, 10, 0, 186)
EmoteBtn.BackgroundColor3 = Color3.fromRGB(40, 45, 55)
EmoteBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
EmoteBtn.Text = PresetNames[emoteIndex] .. " (cycle)"
EmoteBtn.Font = Enum.Font.Gotham
EmoteBtn.TextSize = 12
EmoteBtn.Parent = Main
local ebc = Instance.new("UICorner")
ebc.CornerRadius = UDim.new(0, 6)
ebc.Parent = EmoteBtn

EmoteBtn.MouseButton1Click:Connect(function()
    emoteIndex = emoteIndex % #PresetNames + 1
    local name = PresetNames[emoteIndex]
    Config.EmoteId = PresetAnimations[name]
    EmoteBtn.Text = name .. " (cycle)"
end)

local CustomBox = Instance.new("TextBox")
CustomBox.Size = UDim2.new(1, -20, 0, 26)
CustomBox.Position = UDim2.new(0, 10, 0, 218)
CustomBox.BackgroundColor3 = Color3.fromRGB(30, 35, 45)
CustomBox.TextColor3 = Color3.fromRGB(200, 210, 220)
CustomBox.PlaceholderText = "Custom Emote ID (optional)"
CustomBox.Font = Enum.Font.Gotham
CustomBox.TextSize = 11
CustomBox.Parent = Main
local cbc = Instance.new("UICorner")
cbc.CornerRadius = UDim.new(0, 6)
cbc.Parent = CustomBox

CustomBox.FocusLost:Connect(function()
    local txt = CustomBox.Text:match("%d+")
    if txt and txt ~= "" then Config.EmoteId = txt end
end)

local ArmBtn = Instance.new("TextButton")
ArmBtn.Size = UDim2.new(1, -20, 0, 42)
ArmBtn.Position = UDim2.new(0, 10, 0, 252)
ArmBtn.BackgroundColor3 = Color3.fromRGB(60, 70, 85)
ArmBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
ArmBtn.Text = "ARM: OFF"
ArmBtn.Font = Enum.Font.GothamBlack
ArmBtn.TextSize = 15
ArmBtn.Parent = Main
local abc = Instance.new("UICorner")
abc.CornerRadius = UDim.new(0, 6)
abc.Parent = ArmBtn

ArmBtn.MouseButton1Click:Connect(function()
    Config.Armed = not Config.Armed
    ArmBtn.Text = "ARM: " .. (Config.Armed and "ON" or "OFF")
    ArmBtn.BackgroundColor3 = Config.Armed and Color3.fromRGB(220, 70, 70) or Color3.fromRGB(60, 70, 85)
    if not Config.Armed and flingActive then stopFling() end
    updateStatus()
end)

local StopBtn = Instance.new("TextButton")
StopBtn.Size = UDim2.new(1, -20, 0, 34)
StopBtn.Position = UDim2.new(0, 10, 0, 300)
StopBtn.BackgroundColor3 = Color3.fromRGB(180, 50, 50)
StopBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
StopBtn.Text = "STOP FLING (or press T)"
StopBtn.Font = Enum.Font.GothamBold
StopBtn.TextSize = 13
StopBtn.Parent = Main
local sbc = Instance.new("UICorner")
sbc.CornerRadius = UDim.new(0, 6)
sbc.Parent = StopBtn

StopBtn.MouseButton1Click:Connect(function()
    if flingActive then stopFling() end
    updateStatus()
end)

local SpeedLabel = Instance.new("TextLabel")
SpeedLabel.Size = UDim2.new(1, -20, 0, 16)
SpeedLabel.Position = UDim2.new(0, 10, 0, 340)
SpeedLabel.BackgroundTransparency = 1
SpeedLabel.Text = "Walk Speed: " .. Config.Speed
SpeedLabel.TextColor3 = Color3.fromRGB(160, 170, 185)
SpeedLabel.Font = Enum.Font.Gotham
SpeedLabel.TextSize = 10
SpeedLabel.TextXAlignment = Enum.TextXAlignment.Left
SpeedLabel.Parent = Main

local SpeedBtn = Instance.new("TextButton")
SpeedBtn.Size = UDim2.new(1, -20, 0, 24)
SpeedBtn.Position = UDim2.new(0, 10, 0, 358)
SpeedBtn.BackgroundColor3 = Color3.fromRGB(40, 45, 55)
SpeedBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
SpeedBtn.Text = "Click to cycle (16 → 200)"
SpeedBtn.Font = Enum.Font.Gotham
SpeedBtn.TextSize = 11
SpeedBtn.Parent = Main
local spbc = Instance.new("UICorner")
spbc.CornerRadius = UDim.new(0, 6)
spbc.Parent = SpeedBtn

local speedSteps = {16, 32, 64, 100, 150, 200}
local speedIdx = 1
SpeedBtn.MouseButton1Click:Connect(function()
    speedIdx = speedIdx % #speedSteps + 1
    Config.Speed = speedSteps[speedIdx]
    SpeedLabel.Text = "Walk Speed: " .. Config.Speed
end)

local PowerLabel = Instance.new("TextLabel")
PowerLabel.Size = UDim2.new(1, -20, 0, 16)
PowerLabel.Position = UDim2.new(0, 10, 0, 388)
PowerLabel.BackgroundTransparency = 1
PowerLabel.Text = "Power: 1.0x"
PowerLabel.TextColor3 = Color3.fromRGB(160, 170, 185)
PowerLabel.Font = Enum.Font.Gotham
PowerLabel.TextSize = 10
PowerLabel.TextXAlignment = Enum.TextXAlignment.Left
PowerLabel.Parent = Main

local PowerBtn = Instance.new("TextButton")
PowerBtn.Size = UDim2.new(1, -20, 0, 24)
PowerBtn.Position = UDim2.new(0, 10, 0, 406)
PowerBtn.BackgroundColor3 = Color3.fromRGB(40, 45, 55)
PowerBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
PowerBtn.Text = "Click to cycle (0.1x → 3.0x)"
PowerBtn.Font = Enum.Font.Gotham
PowerBtn.TextSize = 11
PowerBtn.Parent = Main
local pwbc = Instance.new("UICorner")
pwbc.CornerRadius = UDim.new(0, 6)
pwbc.Parent = PowerBtn

local powerSteps = {0.1, 0.5, 1.0, 1.5, 2.0, 3.0}
local powerIdx = 3
PowerBtn.MouseButton1Click:Connect(function()
    powerIdx = powerIdx % #powerSteps + 1
    Config.Power = powerSteps[powerIdx]
    PowerLabel.Text = string.format("Power: %.1fx", Config.Power)
end)

local function makeToggle(text, xPos, yPos, getState, setState)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(0, 145, 0, 26)
    btn.Position = UDim2.new(0, 10 + xPos, 0, yPos)
    btn.BackgroundColor3 = getState() and Color3.fromRGB(60, 180, 110) or Color3.fromRGB(40, 45, 55)
    btn.TextColor3 = Color3.fromRGB(255, 255, 255)
    btn.Text = text .. ": " .. (getState() and "ON" or "OFF")
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 11
    btn.Parent = Main
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 6)
    c.Parent = btn
    btn.MouseButton1Click:Connect(function()
        setState(not getState())
        btn.Text = text .. ": " .. (getState() and "ON" or "OFF")
        btn.BackgroundColor3 = getState() and Color3.fromRGB(60, 180, 110) or Color3.fromRGB(40, 45, 55)
        updateStatus()
    end)
    return btn
end

makeToggle("Touch", 0, 442, function() return Config.TouchFling end, function(v) Config.TouchFling = v end)
makeToggle("Loop (auto-cycle)", 155, 442, function() return Config.LoopFling end, function(v) Config.LoopFling = v end)
makeToggle("Anti-Fling", 0, 472, function() return antiFlingEnabled end, function(v) setAntiFling(v) end)
makeToggle("NoClip", 155, 472, function() return noClipEnabled end, function(v) setNoClip(v) end)
makeToggle("Team Detect", 0, 502, function() return Config.TeamDetection end, function(v) Config.TeamDetection = v end)
makeToggle("Fling Mates", 155, 502, function() return Config.FlingTeammates end, function(v) Config.FlingTeammates = v end)

local LoopInfo = Instance.new("TextLabel")
LoopInfo.Size = UDim2.new(1, -20, 0, 40)
LoopInfo.Position = UDim2.new(0, 10, 0, 536)
LoopInfo.BackgroundTransparency = 1
LoopInfo.Text = "Team Detect ON: skips teammates via Team/TeamColor/Neutral.\nFling Mates ON: ignore team filter, fling everyone."
LoopInfo.TextColor3 = Color3.fromRGB(120, 130, 145)
LoopInfo.Font = Enum.Font.Gotham
LoopInfo.TextSize = 9
LoopInfo.TextWrapped = true
LoopInfo.TextXAlignment = Enum.TextXAlignment.Left
LoopInfo.Parent = Main

-- ═══════════════════════════════════════════════════════════════
-- KEYBINDS
-- ═══════════════════════════════════════════════════════════════
track("input", UserInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == Config.FireKey then
        toggleFling()
        updateStatus()
    elseif input.KeyCode == Config.ToggleKey then
        Config.Armed = not Config.Armed
        ArmBtn.Text = "ARM: " .. (Config.Armed and "ON" or "OFF")
        ArmBtn.BackgroundColor3 = Config.Armed and Color3.fromRGB(220, 70, 70) or Color3.fromRGB(60, 70, 85)
        if not Config.Armed and flingActive then stopFling() end
        updateStatus()
    end
end))

-- Team change listener — update status when teams shift
track("teamChanged", LocalPlayer:GetPropertyChangedSignal("Team"):Connect(function()
    updateStatus()
end))

-- ═══════════════════════════════════════════════════════════════
-- CHARACTER RESPAWN
-- ═══════════════════════════════════════════════════════════════
track("charAdded", LocalPlayer.CharacterAdded:Connect(function()
    flingActive = false
    if flingTrack then pcall(function() flingTrack:Stop() end); flingTrack = nil end
    task.wait(0.4)
    bindTouch()
    if noClipEnabled then hookNoClip(LocalPlayer.Character) end
    updateStatus()
end))

if LocalPlayer.Character then
    bindTouch()
end

updateStatus()

-- Periodic status refresh (team changes at runtime)
task.spawn(function()
    while true do
        task.wait(2)
        if ScreenGui and ScreenGui.Parent then
            updateStatus()
        else
            break
        end
    end
end)

-- ═══════════════════════════════════════════════════════════════
-- GLOBAL CLEANUP
-- ═══════════════════════════════════════════════════════════════
_G.FlingSuite_Cleanup = function()
    flingActive = false
    if flingTrack then pcall(function() flingTrack:Stop() end) end
    for name, _ in pairs(connections) do untrack(name) end
    if touchConn then pcall(function() touchConn:Disconnect() end) end
    if ScreenGui and ScreenGui.Parent then
        pcall(function() ScreenGui:Destroy() end)
    end
end

print("[FlingSuite v4.5] Loaded. Team detection active.")