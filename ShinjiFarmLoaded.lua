-- MAIN FARM REVERTED
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local UserInputService = game:GetService("UserInputService")
local Remotes = game:GetService("ReplicatedStorage"):WaitForChild("Remotes")
local LocalPlayer = Players.LocalPlayer
local Camera = workspace.CurrentCamera

-- Farm master switch. GUI starts the farm; Stop Farm gates all farm actions.
local farmEnabled = false

local dodgeActive = false
local panicMode = false
local lastHP = nil
local hpCheck = tick()
local currentTarget = nil
local lockedTarget = nil
local blacklist = {}
local voidY = -1500
local isUlting = false

local function safe(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then warn("err:", err) end
    return ok
end

local function getRoot()
    local char = LocalPlayer.Character
    return char and char:FindFirstChild("HumanoidRootPart")
end

local function isGod(p)
    local c = p and p.Character
    if not c then return false end
    return c:GetAttribute("GodMode true") ~= nil
end

local function refreshBlacklist()
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer then
            blacklist[p] = isGod(p)
        end
    end
end

local function lowHpPlayer()
    local best, bestHP = nil, math.huge
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer and p.Character and not blacklist[p] then
            local hum = p.Character:FindFirstChildOfClass("Humanoid")
            local root = p.Character:FindFirstChild("HumanoidRootPart")
            if root and hum and hum.Health > 0 and hum.Health < bestHP then
                bestHP = hum.Health
                best = root
            end
        end
    end
    return best
end

local function clusterCount(root)
    local count = 0
    for _, o in ipairs(Players:GetPlayers()) do
        if o.Character then
            local oroot = o.Character:FindFirstChild("HumanoidRootPart")
            if oroot and (oroot.Position - root.Position).Magnitude <= 32 then
                count = count + 1
            end
        end
    end
    return count
end

local function clusteredTarget()
    local pool = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer and p.Character and not blacklist[p] then
            local hum = p.Character:FindFirstChildOfClass("Humanoid")
            local root = p.Character:FindFirstChild("HumanoidRootPart")
            if root and hum and hum.Health > 0 then
                table.insert(pool, root)
            end
        end
    end
    if #pool == 0 then return nil end

    local lowPool = {}
    for _, root in ipairs(pool) do
        local hum = root.Parent:FindFirstChildOfClass("Humanoid")
        if hum and hum.Health < 100 then table.insert(lowPool, root) end
    end

    local pickFrom = (#lowPool > 0) and lowPool or pool
    local clustered = {}
    for _, root in ipairs(pickFrom) do
        if clusterCount(root) > 1 then table.insert(clustered, root) end
    end

    if #clustered > 0 then
        return clustered[math.random(1, #clustered)]
    end
    if #pickFrom > 0 then
        table.sort(pickFrom, function(a, b) return clusterCount(a) > clusterCount(b) end)
        return pickFrom[1]
    end
    return pool[math.random(1, #pool)]
end

local function isValid(root)
    if not root or not root.Parent then return false end
    local hum = root.Parent:FindFirstChildOfClass("Humanoid")
    return hum and hum.Health > 0
end

local function aimAt(tRoot)
    if not farmEnabled then return end
    local r = getRoot()
    if not r or not tRoot then return end
    local head = tRoot.Parent:FindFirstChild("Head") or tRoot
    safe(function()
        r.CFrame = CFrame.new(r.Position, head.Position)
    end)
    local screen, onScreen = Camera:WorldToViewportPoint(head.Position)
    if onScreen then
        local m = UserInputService:GetMouseLocation()
        safe(function()
            mousemoverel(screen.X - m.X, screen.Y - m.Y)
        end)
    end
end

local function pressKey(key)
    if not farmEnabled then return end
    safe(function()
        VirtualInputManager:SendKeyEvent(true, key, false, game)
        task.wait(0.05)
        VirtualInputManager:SendKeyEvent(false, key, false, game)
    end)
end

local function click()
    if not farmEnabled then return end
    safe(function()
        VirtualInputManager:SendMouseButtonEvent(0, 0, 0, true, game, 1)
        task.wait(0.02)
        VirtualInputManager:SendMouseButtonEvent(0, 0, 0, false, game, 1)
    end)
end

local function m1Burst()
    if not farmEnabled then return end
    click()
    safe(function() if farmEnabled then Remotes.M1:FireServer() end end)
    print("mining")
    task.wait(0.05)
    if not farmEnabled then return end
    click()
    safe(function() if farmEnabled then Remotes.M1:FireServer() end end)
    task.wait(0.05)
    for _ = 1, 3 do
        if not farmEnabled then return end
        safe(function() Remotes.M1:FireServer() end)
        task.wait(0.05)
    end
end

local function tpOut(tRoot, r, dist, mode)
    if not farmEnabled then return end
    if mode == "behind" then
        local behind = tRoot.CFrame * CFrame.new(0, 2, dist)
        safe(function() if farmEnabled then r.CFrame = behind end end)
    else
        local angle = math.random() * math.pi * 2
        local offset = Vector3.new(math.cos(angle) * dist, -6, math.sin(angle) * dist)
        safe(function() if farmEnabled then r.CFrame = tRoot.CFrame * CFrame.new(offset) end end)
    end
end

local function findVoidSpot()
    local y = -1500
    while farmEnabled and y >= -10000 do
        local spot = Vector3.new(150, y, 32)
        local blocked = false
        for _, p in ipairs(Players:GetPlayers()) do
            if p.Character then
                local root = p.Character:FindFirstChild("HumanoidRootPart")
                if root and (root.Position - spot).Magnitude < 12 then
                    blocked = true
                    break
                end
            end
        end
        if not blocked then
            voidY = y
            return
        end
        y = y - 500
    end
    voidY = -10000
end

local function revoid(r)
    if not farmEnabled then return end
    safe(function()
        if farmEnabled and r then r.CFrame = CFrame.new(150, voidY, 32) end
    end)
end

local old
old = hookmetamethod(game, "__namecall", function(self, ...)
    if checkcaller() then return old(self, ...) end
    if not farmEnabled then return old(self, ...) end
    local method = getnamecallmethod()
    if method == "FireServer" and self.Name == "Network" then
        local data = ...
        if type(data) == "table" then
            local owner = self.Parent and self.Parent.Parent
            if owner and owner ~= LocalPlayer and currentTarget and owner == currentTarget.Parent then
                if data.Request == "M1" then
                    dodgeActive = true
                    hpCheck = tick()
                    local r = getRoot()
                    if r and currentTarget and farmEnabled then
                        r.CFrame = currentTarget.CFrame * CFrame.new(0, -6, 0)
                    end
                elseif data.Request == "FDown" then
                    task.spawn(function()
                        local r = getRoot()
                        if not farmEnabled then return end
                        if r and currentTarget then
                            for _ = 1, 3 do
                                if not farmEnabled then return end
                                tpOut(currentTarget, r, 4, "behind")
                                aimAt(currentTarget)
                                click()
                                safe(function() if farmEnabled then Remotes.M1:FireServer() end end)
                                task.wait(0.05)
                            end
                            if not farmEnabled then return end
                            tpOut(currentTarget, r, 4, "behind")
                            aimAt(currentTarget)
                            pressKey(Enum.KeyCode.One)
                            revoid(r)
                        end
                    end)
                elseif data.Request == "FUp" then
                    print("Target is not blocking")
                    task.spawn(function()
                        local r = getRoot()
                        if not farmEnabled then return end
                        if r and currentTarget then
                            local slots = {Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four}
                            tpOut(currentTarget, r, 4, "behind")
                            aimAt(currentTarget)
                            pressKey(slots[math.random(1, #slots)])
                            revoid(r)
                        end
                    end)
                end
            end
        end
    end
    return old(self, ...)
end)

LocalPlayer.CharacterAdded:Connect(function()
    lastHP = nil
    dodgeActive = false
    panicMode = false
    lockedTarget = nil
    currentTarget = nil
    isUlting = false
end)

RunService.Heartbeat:Connect(function()
    if not farmEnabled then return end
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local r = getRoot()
    if not hum or not r then return end

    if hum.Health <= 0 then
        currentTarget = nil
        dodgeActive = false
        panicMode = false
        isUlting = false
        return
    end

    if currentTarget and currentTarget.Parent and currentTarget.Parent:GetAttribute("GodMode true") ~= nil then
        currentTarget = nil
        dodgeActive = false
        panicMode = false
    end

    if lastHP and hum.Health < lastHP - 5 then
        dodgeActive = true
        hpCheck = tick()
        if currentTarget then
            safe(function()
                if farmEnabled then r.CFrame = currentTarget.CFrame * CFrame.new(0, -6, 0) end
            end)
        end
    end
    lastHP = hum.Health

    if dodgeActive and tick() - hpCheck > 0.9 then
        dodgeActive = false
        if currentTarget then
            safe(function()
                if farmEnabled then r.CFrame = currentTarget.CFrame * CFrame.new(0, -6, 0) end
            end)
        end
    end
end)

local function combo(target)
    if not farmEnabled then return end
    local tRoot = target
    currentTarget = target
    panicMode = false
    local elapsed = 0
    local lastTick = tick()
    local lastScan = tick()
    while farmEnabled and elapsed < 5 do
        local myHum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
        if not myHum or myHum.Health <= 0 then break end
        if not isValid(tRoot) then break end
        if tRoot.Parent and tRoot.Parent:GetAttribute("GodMode true") ~= nil then break end
        if tick() - lastScan > 1 then
            lastScan = tick()
            local fresh = lowHpPlayer()
            if not fresh or not isValid(fresh) then break end
            if fresh ~= tRoot then panicMode = false end
            tRoot = fresh
            currentTarget = fresh
        end
        local now = tick()
        if not dodgeActive then elapsed = elapsed + (now - lastTick) end
        lastTick = now
        if dodgeActive then task.wait(0.1) continue end

        if panicMode then
            print("spaming move kill player 10 HP")
            local r = getRoot()
            local killed = false
            while farmEnabled and panicMode do
                local mHum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                if not mHum or mHum.Health <= 0 then
                    panicMode = false
                    break
                end
                if not isValid(tRoot) then
                    panicMode = false
                    killed = true
                    break
                end
                local tHum = tRoot.Parent and tRoot.Parent:FindFirstChildOfClass("Humanoid")
                if not tHum or tHum.Health <= 0 then
                    panicMode = false
                    killed = true
                    break
                end
                if tHum.Health >= 10 then
                    panicMode = false
                    break
                end
                if r then
                    tpOut(tRoot, r, 4, "behind")
                    aimAt(tRoot)
                    m1Burst()
                    if not farmEnabled then break end
                    if not isValid(tRoot) then
                        panicMode = false
                        killed = true
                        break
                    end
                    for _, key in ipairs({Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four}) do
                        if not farmEnabled or not isValid(tRoot) then
                            panicMode = false
                            killed = true
                            break
                        end
                        tpOut(tRoot, r, 4, "behind")
                        aimAt(tRoot)
                        pressKey(key)
                    end
                    revoid(r)
                    if killed then break end
                end
                task.wait(0.03)
            end
            if killed then
                print("job is done")
                break
            end
            continue
        end

        local r = getRoot()
        if r and tRoot then
            tpOut(tRoot, r, 2)
            aimAt(tRoot)
            m1Burst()
            task.wait(0.03)
            if not farmEnabled or dodgeActive then continue end
            tpOut(tRoot, r, 2)
            aimAt(tRoot)
            pressKey(Enum.KeyCode.Q)
            print("dashing")
            if not farmEnabled or dodgeActive then continue end
            m1Burst()
            task.wait(0.03)
            tpOut(tRoot, r, 4, "behind")
            aimAt(tRoot)
            for _, key in ipairs({Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four}) do
                if not farmEnabled or dodgeActive then break end
                tpOut(tRoot, r, 4, "behind")
                aimAt(tRoot)
                pressKey(key)
                revoid(r)
            end
        end
        task.wait(0.03)
    end
    currentTarget = nil
    panicMode = false
end

local function ultRoutine()
    if not farmEnabled then return end
    for _, key in ipairs({Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Four}) do
        if not farmEnabled then return end
        local t = lowHpPlayer()
        if t then
            currentTarget = t
            local r = getRoot()
            if r then
                tpOut(t, r, 4, "behind")
                aimAt(t)
                pressKey(key)
                revoid(r)
            end
        end
        task.wait(0.1)
    end

    if not farmEnabled then return end
    local t3 = clusteredTarget()
    if t3 then
        lockedTarget = t3
        currentTarget = t3
        local r = getRoot()
        if r then
            tpOut(t3, r, 4, "behind")
            aimAt(t3)
            pressKey(Enum.KeyCode.Three)
            revoid(r)
        end
    end
end

task.spawn(function()
    while true do
        if farmEnabled and currentTarget and currentTarget.Parent then
            local hum = currentTarget.Parent:FindFirstChildOfClass("Humanoid")
            if hum and hum.Health > 0 and hum.Health < 10 then
                if not panicMode then
                    panicMode = true
                    print("spaming move kill player 10 HP")
                end
            else
                if panicMode and (not hum or hum.Health <= 0) then
                    panicMode = false
                    print("job is done")
                else
                    panicMode = false
                end
            end
        elseif not farmEnabled then
            panicMode = false
        else
            if panicMode then
                panicMode = false
                print("job is done")
            end
        end
        task.wait(0.9)
    end
end)

task.spawn(function()
    while true do
        if farmEnabled then safe(refreshBlacklist) end
        task.wait(0.8)
    end
end)

task.spawn(function()
    while true do
        if farmEnabled then pressKey(Enum.KeyCode.G) end
        task.wait(0.5)
    end
end)

task.spawn(function()
    while true do
        if farmEnabled then
            local char = LocalPlayer.Character
            local gm = char and char:GetAttribute("GodMode true") ~= nil
            if gm and not isUlting then
                isUlting = true
                print("ULT STATE ON")
                safe(ultRoutine)
            elseif not gm and isUlting then
                isUlting = false
                print("ULT STATE OFF")
            end
        else
            isUlting = false
        end
        task.wait(0.7)
    end
end)

--==================================================
-- 2DOOMVIEL.SCRIPTS HUB GUI
--==================================================

local TweenService = game:GetService("TweenService")
local MarketplaceService = game:GetService("MarketplaceService")
local GuiService = game:GetService("GuiService")

local gui = Instance.new("ScreenGui")
gui.Name = "2doomvielScriptsHub"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = (gethui and gethui()) or LocalPlayer:WaitForChild("PlayerGui")

local function corner(parent, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius or 10)
    c.Parent = parent
    return c
end

local function stroke(parent, color, thickness, transparency)
    local s = Instance.new("UIStroke")
    s.Color = color or Color3.fromRGB(65, 65, 75)
    s.Thickness = thickness or 1
    s.Transparency = transparency or 0
    s.Parent = parent
    return s
end

local function tween(obj, duration, props, style)
    local t = TweenService:Create(obj, TweenInfo.new(duration, style or Enum.EasingStyle.Quart, Enum.EasingDirection.Out), props)
    t:Play()
    return t
end

local bg = Color3.fromRGB(15, 15, 19)
local panel = Color3.fromRGB(23, 23, 29)
local panel2 = Color3.fromRGB(31, 31, 39)
local white = Color3.fromRGB(242, 242, 247)
local muted = Color3.fromRGB(145, 145, 158)
local accent = Color3.fromRGB(155, 105, 255)
local green = Color3.fromRGB(70, 205, 130)
local red = Color3.fromRGB(235, 85, 95)

local main = Instance.new("Frame")
main.Name = "Main"
main.Size = UDim2.fromOffset(440, 330)
main.Position = UDim2.new(0.5, -220, 0.5, -165)
main.BackgroundColor3 = bg
main.BorderSizePixel = 0
main.Parent = gui
corner(main, 14)
stroke(main, Color3.fromRGB(65, 57, 83), 1.2)

local scale = Instance.new("UIScale")
scale.Scale = 1
scale.Parent = main

local top = Instance.new("Frame")
top.Size = UDim2.new(1, 0, 0, 67)
top.BackgroundColor3 = panel
top.BorderSizePixel = 0
top.Parent = main
corner(top, 14)

local topCover = Instance.new("Frame")
topCover.Size = UDim2.new(1, 0, 0, 14)
topCover.Position = UDim2.new(0, 0, 1, -14)
topCover.BackgroundColor3 = panel
topCover.BorderSizePixel = 0
topCover.Parent = top

local avatar = Instance.new("ImageLabel")
avatar.Size = UDim2.fromOffset(42, 42)
avatar.Position = UDim2.fromOffset(13, 12)
avatar.BackgroundColor3 = panel2
avatar.BorderSizePixel = 0
avatar.Parent = top
corner(avatar, 21)

local avatarCorner = Instance.new("UICorner")
avatarCorner.CornerRadius = UDim.new(1, 0)
avatarCorner.Parent = avatar

local avatarStroke = stroke(avatar, accent, 1.5)

local nameLabel = Instance.new("TextLabel")
nameLabel.BackgroundTransparency = 1
nameLabel.Position = UDim2.fromOffset(65, 12)
nameLabel.Size = UDim2.new(1, -155, 0, 22)
nameLabel.Font = Enum.Font.GothamBold
nameLabel.Text = "2doomviel.scripts hub"
nameLabel.TextColor3 = white
nameLabel.TextSize = 15
nameLabel.TextXAlignment = Enum.TextXAlignment.Left
nameLabel.Parent = top

local userLabel = Instance.new("TextLabel")
userLabel.BackgroundTransparency = 1
userLabel.Position = UDim2.fromOffset(65, 34)
userLabel.Size = UDim2.new(1, -155, 0, 17)
userLabel.Font = Enum.Font.Gotham
userLabel.Text = "Loading profile..."
userLabel.TextColor3 = muted
userLabel.TextSize = 11
userLabel.TextXAlignment = Enum.TextXAlignment.Left
userLabel.Parent = top

local minimize = Instance.new("TextButton")
minimize.Size = UDim2.fromOffset(31, 29)
minimize.Position = UDim2.new(1, -43, 0, 18)
minimize.BackgroundColor3 = panel2
minimize.Text = "—"
minimize.TextColor3 = white
minimize.TextSize = 17
minimize.Font = Enum.Font.GothamBold
minimize.AutoButtonColor = false
minimize.Parent = top
corner(minimize, 8)

local side = Instance.new("Frame")
side.Position = UDim2.fromOffset(12, 79)
side.Size = UDim2.fromOffset(112, 238)
side.BackgroundColor3 = panel
side.BorderSizePixel = 0
side.Parent = main
corner(side, 11)

local content = Instance.new("Frame")
content.Position = UDim2.fromOffset(134, 79)
content.Size = UDim2.new(1, -146, 1, -91)
content.BackgroundTransparency = 1
content.ClipsDescendants = true
content.Parent = main

local pageTitle = Instance.new("TextLabel")
pageTitle.Size = UDim2.new(1, 0, 0, 24)
pageTitle.BackgroundTransparency = 1
pageTitle.Font = Enum.Font.GothamBold
pageTitle.Text = "Script"
pageTitle.TextColor3 = white
pageTitle.TextSize = 16
pageTitle.TextXAlignment = Enum.TextXAlignment.Left
pageTitle.Parent = content

local pageHint = Instance.new("TextLabel")
pageHint.Position = UDim2.fromOffset(0, 24)
pageHint.Size = UDim2.new(1, 0, 0, 18)
pageHint.BackgroundTransparency = 1
pageHint.Font = Enum.Font.Gotham
pageHint.Text = "Farm controls and session statistics"
pageHint.TextColor3 = muted
pageHint.TextSize = 10
pageHint.TextXAlignment = Enum.TextXAlignment.Left
pageHint.Parent = content

local function makeCard(parent, pos, size, title, value)
    local card = Instance.new("Frame")
    card.Position = pos
    card.Size = size
    card.BackgroundColor3 = panel
    card.BorderSizePixel = 0
    card.Parent = parent
    corner(card, 9)
    stroke(card, Color3.fromRGB(47, 47, 57), 1)

    local t = Instance.new("TextLabel")
    t.Position = UDim2.fromOffset(10, 7)
    t.Size = UDim2.new(1, -20, 0, 15)
    t.BackgroundTransparency = 1
    t.Font = Enum.Font.GothamMedium
    t.Text = title
    t.TextColor3 = muted
    t.TextSize = 9
    t.TextXAlignment = Enum.TextXAlignment.Left
    t.Parent = card

    local v = Instance.new("TextLabel")
    v.Position = UDim2.fromOffset(10, 24)
    v.Size = UDim2.new(1, -20, 0, 25)
    v.BackgroundTransparency = 1
    v.Font = Enum.Font.GothamBold
    v.Text = value or "--"
    v.TextColor3 = white
    v.TextSize = 17
    v.TextXAlignment = Enum.TextXAlignment.Left
    v.Parent = card
    return v
end

local uptimeValue = makeCard(content, UDim2.fromOffset(0, 53), UDim2.new(0.5, -5, 0, 58), "SESSION UPTIME", "00:00:00")
local sessionValue = makeCard(content, UDim2.new(0.5, 5, 0, 53), UDim2.new(0.5, -5, 0, 58), "SESSION KILLS", "0")
local totalValue = makeCard(content, UDim2.fromOffset(0, 119), UDim2.new(0.5, -5, 0, 58), "TOTAL KILLS", "0")
local rateValue = makeCard(content, UDim2.new(0.5, 5, 0, 119), UDim2.new(0.5, -5, 0, 58), "KILLS / HOUR", "0")

local statusFrame = Instance.new("Frame")
statusFrame.Position = UDim2.fromOffset(0, 185)
statusFrame.Size = UDim2.new(1, 0, 0, 32)
statusFrame.BackgroundColor3 = panel
statusFrame.BorderSizePixel = 0
statusFrame.Parent = content
corner(statusFrame, 8)

local statusDot = Instance.new("Frame")
statusDot.Position = UDim2.fromOffset(11, 12)
statusDot.Size = UDim2.fromOffset(8, 8)
statusDot.BackgroundColor3 = red
statusDot.BorderSizePixel = 0
statusDot.Parent = statusFrame
corner(statusDot, 5)

local statusText = Instance.new("TextLabel")
statusText.Position = UDim2.fromOffset(27, 0)
statusText.Size = UDim2.new(1, -35, 1, 0)
statusText.BackgroundTransparency = 1
statusText.Font = Enum.Font.GothamMedium
statusText.Text = "Farm stopped"
statusText.TextColor3 = muted
statusText.TextSize = 10
statusText.TextXAlignment = Enum.TextXAlignment.Left
statusText.Parent = statusFrame

local startButton = Instance.new("TextButton")
startButton.Position = UDim2.fromOffset(0, 225)
startButton.Size = UDim2.new(0.5, -5, 0, 34)
startButton.BackgroundColor3 = green
startButton.Text = "START FARM"
startButton.TextColor3 = Color3.fromRGB(12, 22, 17)
startButton.TextSize = 11
startButton.Font = Enum.Font.GothamBold
startButton.AutoButtonColor = false
startButton.Parent = content
corner(startButton, 9)

local stopButton = Instance.new("TextButton")
stopButton.Position = UDim2.new(0.5, 5, 0, 225)
stopButton.Size = UDim2.new(0.5, -5, 0, 34)
stopButton.BackgroundColor3 = panel2
stopButton.Text = "STOP FARM"
stopButton.TextColor3 = white
stopButton.TextSize = 11
stopButton.Font = Enum.Font.GothamBold
stopButton.AutoButtonColor = false
stopButton.Parent = content
corner(stopButton, 9)

local pages = {}
pages.Script = content

local gamePage = Instance.new("Frame")
gamePage.Size = UDim2.new(1, 0, 1, 0)
gamePage.BackgroundTransparency = 1
gamePage.Visible = false
gamePage.Parent = content
pages.Game = gamePage

local gameTitle = Instance.new("TextLabel")
gameTitle.Position = UDim2.fromOffset(0, 0)
gameTitle.Size = UDim2.new(1, 0, 0, 24)
gameTitle.BackgroundTransparency = 1
gameTitle.Font = Enum.Font.GothamBold
gameTitle.Text = "Game detection"
gameTitle.TextColor3 = white
gameTitle.TextSize = 16
gameTitle.TextXAlignment = Enum.TextXAlignment.Left
gameTitle.Parent = gamePage

local gameThumb = Instance.new("ImageLabel")
gameThumb.Position = UDim2.fromOffset(0, 35)
gameThumb.Size = UDim2.fromOffset(126, 92)
gameThumb.BackgroundColor3 = panel
gameThumb.BorderSizePixel = 0
gameThumb.ScaleType = Enum.ScaleType.Crop
gameThumb.Parent = gamePage
corner(gameThumb, 9)

local gameNameLabel = Instance.new("TextLabel")
gameNameLabel.Position = UDim2.fromOffset(137, 37)
gameNameLabel.Size = UDim2.new(1, -137, 0, 45)
gameNameLabel.BackgroundTransparency = 1
gameNameLabel.Font = Enum.Font.GothamBold
gameNameLabel.Text = "Detecting game..."
gameNameLabel.TextColor3 = white
gameNameLabel.TextSize = 12
gameNameLabel.TextWrapped = true
gameNameLabel.TextXAlignment = Enum.TextXAlignment.Left
gameNameLabel.TextYAlignment = Enum.TextYAlignment.Top
gameNameLabel.Parent = gamePage

local placeIdLabel = Instance.new("TextLabel")
placeIdLabel.Position = UDim2.fromOffset(137, 83)
placeIdLabel.Size = UDim2.new(1, -137, 0, 34)
placeIdLabel.BackgroundTransparency = 1
placeIdLabel.Font = Enum.Font.Gotham
placeIdLabel.Text = "PlaceId: " .. tostring(game.PlaceId)
placeIdLabel.TextColor3 = muted
placeIdLabel.TextSize = 10
placeIdLabel.TextWrapped = true
placeIdLabel.TextXAlignment = Enum.TextXAlignment.Left
placeIdLabel.Parent = gamePage

local gameStatus = Instance.new("TextLabel")
gameStatus.Position = UDim2.fromOffset(0, 143)
gameStatus.Size = UDim2.new(1, 0, 0, 25)
gameStatus.BackgroundColor3 = panel
gameStatus.BorderSizePixel = 0
gameStatus.Font = Enum.Font.GothamMedium
gameStatus.Text = "Place detection active"
gameStatus.TextColor3 = green
gameStatus.TextSize = 10
gameStatus.Parent = gamePage
corner(gameStatus, 8)

local function makeNavButton(text, y, page)
    local b = Instance.new("TextButton")
    b.Position = UDim2.fromOffset(7, y)
    b.Size = UDim2.new(1, -14, 0, 34)
    b.BackgroundColor3 = page == "Script" and panel2 or panel
    b.Text = text
    b.TextColor3 = page == "Script" and white or muted
    b.TextSize = 11
    b.Font = Enum.Font.GothamSemibold
    b.AutoButtonColor = false
    b.Parent = side
    corner(b, 8)
    b.MouseButton1Click:Connect(function()
        HubCurrentPage = page
        pages.Script.Visible = page == "Script"
        pages.Game.Visible = page == "Game"
        pageTitle.Text = page
        pageHint.Text = page == "Script" and "Farm controls and session statistics" or "Current Roblox experience"
        for _, child in ipairs(side:GetChildren()) do
            if child:IsA("TextButton") then
                local active = child == b
                tween(child, 0.16, {BackgroundColor3 = active and panel2 or panel})
                child.TextColor3 = active and white or muted
            end
        end
    end)
    return b
end

makeNavButton("SCRIPT", 10, "Script")
makeNavButton("GAME INFO", 51, "Game")

local function setFarm(enabled)
    farmEnabled = enabled
    if not enabled then
        dodgeActive = false
        panicMode = false
        isUlting = false
        currentTarget = nil
        lockedTarget = nil
    end

    if enabled then
        statusText.Text = "Farm running"
        statusText.TextColor3 = green
        statusDot.BackgroundColor3 = green
        tween(startButton, 0.15, {BackgroundColor3 = Color3.fromRGB(48, 150, 96)})
        tween(stopButton, 0.15, {BackgroundColor3 = panel2})
    else
        statusText.Text = "Farm stopped"
        statusText.TextColor3 = muted
        statusDot.BackgroundColor3 = red
        tween(startButton, 0.15, {BackgroundColor3 = green})
        tween(stopButton, 0.15, {BackgroundColor3 = Color3.fromRGB(135, 57, 65)})
    end
end

startButton.MouseButton1Click:Connect(function()
    setFarm(true)
end)

stopButton.MouseButton1Click:Connect(function()
    setFarm(false)
end)

local function formatTime(seconds)
    seconds = math.max(0, math.floor(seconds))
    local h = math.floor(seconds / 3600)
    local m = math.floor((seconds % 3600) / 60)
    local s = seconds % 60
    return string.format("%02d:%02d:%02d", h, m, s)
end

local function getKillsValue()
    local stats = LocalPlayer:FindFirstChild("leaderstats")
    if not stats then return nil end
    local value = stats:FindFirstChild("Kills")
    if value and (value:IsA("IntValue") or value:IsA("NumberValue")) then
        return value
    end
    return nil
end

task.spawn(function()
    local ok, image = pcall(function()
        return Players:GetUserThumbnailAsync(LocalPlayer.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
    end)
    if ok then avatar.Image = image end
    userLabel.Text = "@" .. LocalPlayer.Name .. "  •  " .. LocalPlayer.DisplayName
end)

task.spawn(function()
    local ok, info = pcall(function()
        return MarketplaceService:GetProductInfo(game.PlaceId)
    end)
    if ok and info then
        gameNameLabel.Text = info.Name or "Unknown experience"
    else
        gameNameLabel.Text = game:GetService("GuiService"):GetRobloxGuiFocused() and "Roblox experience" or "Experience unavailable"
    end

    local thumbOk, thumb = pcall(function()
        return string.format("https://www.roblox.com/asset-thumbnail/image?assetId=%d&width=768&height=432&format=png", game.PlaceId)
    end)
    if thumbOk then
        gameThumb.Image = thumb
    end
end)

task.spawn(function()
    while gui.Parent do
        local elapsed = os.clock() - HubClock
        uptimeValue.Text = formatTime(elapsed)

        local kills = getKillsValue()
        if kills then
            if HubKillsValue ~= kills then
                HubKillsValue = kills
                HubStartKills = kills.Value
            end
            local total = tonumber(kills.Value) or 0
            local start = tonumber(HubStartKills) or total
            local session = math.max(0, total - start)
            local hours = elapsed / 3600
            local perHour = hours > 0 and math.floor(session / hours + 0.5) or 0

            sessionValue.Text = tostring(math.floor(session + 0.5))
            totalValue.Text = tostring(math.floor(total + 0.5))
            rateValue.Text = tostring(perHour)
        else
            sessionValue.Text = "--"
            totalValue.Text = "--"
            rateValue.Text = "--"
        end
        task.wait(0.5)
    end
end)

-- Floating 2dms icon. Dragging is separated from tapping.
local float = Instance.new("TextButton")
float.Name = "2dms"
float.Size = UDim2.fromOffset(54, 54)
float.Position = UDim2.new(0, 22, 0.55, 0)
float.BackgroundColor3 = Color3.fromRGB(27, 23, 37)
float.Text = "2dms"
float.TextColor3 = white
float.TextSize = 13
float.Font = Enum.Font.GothamBlack
float.AutoButtonColor = false
float.Visible = false
float.Parent = gui
corner(float, 18)
stroke(float, accent, 1.8)

local function minimizeGui()
    if HubMinimized then return end
    HubMinimized = true
    local startSize = main.Size
    tween(main, 0.23, {Size = UDim2.fromOffset(20, 20), BackgroundTransparency = 1}, Enum.EasingStyle.Back)
    task.delay(0.18, function()
        if not gui.Parent then return end
        main.Visible = false
        main.Size = startSize
        main.BackgroundTransparency = 0
        float.Visible = true
        float.Size = UDim2.fromOffset(12, 12)
        tween(float, 0.22, {Size = UDim2.fromOffset(54, 54)}, Enum.EasingStyle.Back)
    end)
end

local function openGui()
    if not HubMinimized then return end
    HubMinimized = false
    float.Visible = false
    main.Visible = true
    main.Size = UDim2.fromOffset(20, 20)
    tween(main, 0.25, {Size = UDim2.fromOffset(440, 330)}, Enum.EasingStyle.Back)
end

minimize.MouseButton1Click:Connect(minimizeGui)

float.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        HubDragging = true
        HubDragMoved = false
        HubDragStart = input.Position
        HubIconStart = float.Position
        HubDragInput = input
    end
end)

float.InputChanged:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
        HubDragInput = input
    end
end)

HubUIS.InputChanged:Connect(function(input)
    if HubDragging and HubDragStart and HubIconStart then
        if input == HubDragInput or input.UserInputType == Enum.UserInputType.MouseMovement then
            local delta = input.Position - HubDragStart
            if math.abs(delta.X) > 6 or math.abs(delta.Y) > 6 then
                HubDragMoved = true
            end
            float.Position = UDim2.new(
                HubIconStart.X.Scale, HubIconStart.X.Offset + delta.X,
                HubIconStart.Y.Scale, HubIconStart.Y.Offset + delta.Y
            )
        end
    end
end)

HubUIS.InputEnded:Connect(function(input)
    if HubDragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
        HubDragging = false
        if not HubDragMoved then
            openGui()
        end
        HubDragStart = nil
        HubIconStart = nil
        HubDragInput = nil
    end
end)

-- Swipe left/right across the content to switch navigation pages.
local swipeStart = nil
content.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.Touch then
        swipeStart = input.Position
    end
end)

content.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.Touch and swipeStart then
        local dx = input.Position.X - swipeStart.X
        if math.abs(dx) > 75 then
            local nextPage = dx < 0 and "Game" or "Script"
            HubCurrentPage = nextPage
            pages.Script.Visible = nextPage == "Script"
            pages.Game.Visible = nextPage == "Game"
            pageTitle.Text = nextPage
            pageHint.Text = nextPage == "Script" and "Farm controls and session statistics" or "Current Roblox experience"
            for _, child in ipairs(side:GetChildren()) do
                if child:IsA("TextButton") then
                    local active = (nextPage == "Script" and child.Text == "SCRIPT") or (nextPage == "Game" and child.Text == "GAME INFO")
                    tween(child, 0.16, {BackgroundColor3 = active and panel2 or panel})
                    child.TextColor3 = active and white or muted
                end
            end
        end
        swipeStart = nil
    end
end)

-- Initial farm state is OFF until Start Farm is pressed.
setFarm(false)

-- Keep the original main farming loop below this GUI block.
while true do
    task.wait(0.5)
    if not farmEnabled then
        task.wait(0.2)
        continue
    end
    if dodgeActive then
        task.wait(0.2)
        continue
    end
    if isUlting then
        task.wait(0.2)
        continue
    end
    findVoidSpot()
    if not farmEnabled then continue end
    local target = lowHpPlayer()
    local myRoot = getRoot()
    if target and myRoot then
        safe(function()
            if farmEnabled then myRoot.CFrame = target.CFrame * CFrame.new(0, -6, 0) end
        end)
        task.wait(0.1)
        if not farmEnabled then continue end
        aimAt(target)
        pressKey(Enum.KeyCode.Four)
        task.wait(0.3)
        if not farmEnabled then continue end
        safe(function()
            if farmEnabled then myRoot.CFrame = CFrame.new(150, voidY, 32) end
        end)
        task.wait(0.2)
        if farmEnabled then combo(target) end
    end
    task.wait(0.3)
end
