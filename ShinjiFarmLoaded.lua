-- MAIN FARM REVERTED
local env = (getgenv and getgenv()) or _G

if env.ShinjiFarmController then
    if type(env.StopFarm) == "function" then
        pcall(env.StopFarm)
    end
    for _, thread in ipairs(env.ShinjiFarmController.threads or {}) do
        if type(thread) == "thread" and thread ~= coroutine.running() then
            pcall(task.cancel, thread)
        end
    end
    env.ShinjiFarmController.threads = {}
    for _, conn in ipairs(env.ShinjiFarmController.connections or {}) do
        pcall(function()
            if conn and conn.Connected then
                conn:Disconnect()
            end
        end)
    end
    env.ShinjiFarmController.connections = {}
    env.ShinjiFarmController.onNamecall = nil
    env.ShinjiFarmController.running = false
    env.ShinjiFarmController.sessionId = (env.ShinjiFarmController.sessionId or 0) + 1
else
    env.ShinjiFarmController = {
        running = false,
        hooked = false,
        sessionId = 1,
        runToken = 0,
        onNamecall = nil,
        threads = {},
        connections = {},
    }
end

local ctrl = env.ShinjiFarmController
local instanceSessionId = ctrl.sessionId

local function isControllerActive(expectedToken)
    if ctrl.sessionId ~= instanceSessionId or not ctrl.running then
        return false
    end
    if expectedToken ~= nil and ctrl.runToken ~= expectedToken then
        return false
    end
    return true
end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local UserInputService = game:GetService("UserInputService")
local RemotesFolder = game:GetService("ReplicatedStorage"):WaitForChild("Remotes", 15)
if not RemotesFolder then
    warn("[ShinjiFarmController] Initialization failed: ReplicatedStorage.Remotes not found.")
    return
end
local Remotes = RemotesFolder
local LocalPlayer = Players.LocalPlayer
local Camera = workspace.CurrentCamera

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
    if not isControllerActive() then return end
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
    if not isControllerActive() then return end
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
    if not isControllerActive() then return end
    safe(function()
        VirtualInputManager:SendKeyEvent(true, key, false, game)
        task.wait(0.05)
        VirtualInputManager:SendKeyEvent(false, key, false, game)
    end)
end

local function click()
    if not isControllerActive() then return end
    safe(function()
        VirtualInputManager:SendMouseButtonEvent(0, 0, 0, true, game, 1)
        task.wait(0.02)
        VirtualInputManager:SendMouseButtonEvent(0, 0, 0, false, game, 1)
    end)
end

local function m1Burst()
    if not isControllerActive() then return end
    click()
    safe(function() Remotes.M1:FireServer() end)
    print("mining")
    task.wait(0.05)
    if not isControllerActive() then return end
    click()
    safe(function() Remotes.M1:FireServer() end)
    task.wait(0.05)
    for _ = 1, 3 do
        if not isControllerActive() then return end
        safe(function() Remotes.M1:FireServer() end)
        task.wait(0.05)
    end
end

local function tpOut(tRoot, r, dist, mode)
    if not isControllerActive() then return end
    if mode == "behind" then
        local behind = tRoot.CFrame * CFrame.new(0, 2, dist)
        safe(function() r.CFrame = behind end)
    else
        local angle = math.random() * math.pi * 2
        local offset = Vector3.new(math.cos(angle) * dist, -6, math.sin(angle) * dist)
        safe(function() r.CFrame = tRoot.CFrame * CFrame.new(offset) end)
    end
end

local function findVoidSpot()
    local y = -1500
    while y >= -10000 do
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
    if not isControllerActive() then return end
    safe(function()
        if r then r.CFrame = CFrame.new(150, voidY, 32) end
    end)
end

local function trackThread(thread)
    if type(thread) == "thread" then
        table.insert(ctrl.threads, thread)
    end
    return thread
end

local function cleanupThreads()
    local currentThread = coroutine.running()
    for _, thread in ipairs(ctrl.threads) do
        if type(thread) == "thread" and thread ~= currentThread then
            pcall(task.cancel, thread)
        end
    end
    ctrl.threads = {}
end

local function disconnectConnections()
    for _, conn in ipairs(ctrl.connections) do
        pcall(function()
            if conn and conn.Connected then
                conn:Disconnect()
            end
        end)
    end
    ctrl.connections = {}
end

local function resetCombatState()
    lastHP = nil
    dodgeActive = false
    panicMode = false
    currentTarget = nil
    lockedTarget = nil
    isUlting = false
end

local function bindNamecallHandler()
    ctrl.onNamecall = function(self, method, ...)
        local activeToken = ctrl.runToken
        if not isControllerActive(activeToken) then return end
        if method == "FireServer" and self.Name == "Network" then
            local data = ...
            if type(data) == "table" then
                local owner = self.Parent and self.Parent.Parent
                if owner and owner ~= LocalPlayer and currentTarget and owner == currentTarget.Parent then
                    if data.Request == "M1" then
                        dodgeActive = true
                        hpCheck = tick()
                        local r = getRoot()
                        if r and currentTarget and isControllerActive(activeToken) then
                            r.CFrame = currentTarget.CFrame * CFrame.new(0, -6, 0)
                        end
                    elseif data.Request == "FDown" then
                        trackThread(task.spawn(function()
                            if not isControllerActive(activeToken) then return end
                            local r = getRoot()
                            if r and currentTarget then
                                for _ = 1, 3 do
                                    if not isControllerActive(activeToken) then return end
                                    tpOut(currentTarget, r, 4, "behind")
                                    aimAt(currentTarget)
                                    click()
                                    safe(function() Remotes.M1:FireServer() end)
                                    task.wait(0.05)
                                end
                                if not isControllerActive(activeToken) then return end
                                tpOut(currentTarget, r, 4, "behind")
                                aimAt(currentTarget)
                                pressKey(Enum.KeyCode.One)
                                revoid(r)
                            end
                        end))
                    elseif data.Request == "FUp" then
                        print("Target is not blocking")
                        trackThread(task.spawn(function()
                            if not isControllerActive(activeToken) then return end
                            local r = getRoot()
                            if r and currentTarget then
                                local slots = {Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four}
                                tpOut(currentTarget, r, 4, "behind")
                                aimAt(currentTarget)
                                pressKey(slots[math.random(1, #slots)])
                                revoid(r)
                            end
                        end))
                    end
                end
            end
        end
    end
end

if not ctrl.hooked then
    if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" or type(checkcaller) ~= "function" then
        warn("[ShinjiFarmController] Initialization warning: hookmetamethod environment functions are unavailable.")
    else
        local hookOk, hookErr = pcall(function()
            local old
            old = hookmetamethod(game, "__namecall", function(self, ...)
                if not checkcaller() and ctrl.running and ctrl.onNamecall then
                    local method = getnamecallmethod()
                    pcall(ctrl.onNamecall, self, method, ...)
                end
                return old(self, ...)
            end)
        end)
        if hookOk then
            ctrl.hooked = true
        else
            warn("[ShinjiFarmController] Failed to install __namecall hook:", hookErr)
        end
    end
end

local function bindConnections(activeToken)
    disconnectConnections()

    table.insert(ctrl.connections, LocalPlayer.CharacterAdded:Connect(function()
        if not isControllerActive(activeToken) then return end
        resetCombatState()
    end))

    table.insert(ctrl.connections, RunService.Heartbeat:Connect(function()
        if not isControllerActive(activeToken) then return end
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
            if currentTarget and isControllerActive(activeToken) then
                safe(function()
                    r.CFrame = currentTarget.CFrame * CFrame.new(0, -6, 0)
                end)
            end
        end
        lastHP = hum.Health

        if dodgeActive and tick() - hpCheck > 0.9 then
            dodgeActive = false
            if currentTarget and isControllerActive(activeToken) then
                safe(function()
                    r.CFrame = currentTarget.CFrame * CFrame.new(0, -6, 0)
                end)
            end
        end
    end))
end

local function combo(target, activeToken)
    if not isControllerActive(activeToken) then return end
    local tRoot = target
    currentTarget = target
    panicMode = false
    local elapsed = 0
    local lastTick = tick()
    local lastScan = tick()
    while elapsed < 5 do
        if not isControllerActive(activeToken) then break end
        local myHum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
        if not myHum or myHum.Health <= 0 then break end
        if not isValid(tRoot) then break end
        if tRoot.Parent and tRoot.Parent:GetAttribute("GodMode true") ~= nil then break end
        if tick() - lastScan > 1 then
            lastScan = tick()
            local fresh = lowHpPlayer()
            if not fresh or not isValid(fresh) then break end
            if fresh ~= tRoot then
                panicMode = false
            end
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
            while panicMode do
                if not isControllerActive(activeToken) then
                    panicMode = false
                    break
                end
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
                    if not isControllerActive(activeToken) then
                        panicMode = false
                        break
                    end
                    if not isValid(tRoot) then
                        panicMode = false
                        killed = true
                        break
                    end
                    for _, key in ipairs({Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four}) do
                        if not isControllerActive(activeToken) then
                            panicMode = false
                            break
                        end
                        if not isValid(tRoot) then
                            panicMode = false
                            killed = true
                            break
                        end
                        tpOut(tRoot, r, 4, "behind")
                        aimAt(tRoot)
                        pressKey(key)
                    end
                    revoid(r)
                    if killed or not isControllerActive(activeToken) then break end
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
        if r and tRoot and isControllerActive(activeToken) then
            tpOut(tRoot, r, 2)
            aimAt(tRoot)
            m1Burst()
            task.wait(0.03)
            if dodgeActive or not isControllerActive(activeToken) then continue end
            tpOut(tRoot, r, 2)
            aimAt(tRoot)
            pressKey(Enum.KeyCode.Q)
            print("dashing")
            if dodgeActive or not isControllerActive(activeToken) then continue end
            m1Burst()
            task.wait(0.03)
            tpOut(tRoot, r, 4, "behind")
            aimAt(tRoot)
            for _, key in ipairs({Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four}) do
                if dodgeActive or not isControllerActive(activeToken) then break end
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

local function ultRoutine(activeToken)
    if not isControllerActive(activeToken) then return end
    for _, key in ipairs({Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Four}) do
        if not isControllerActive(activeToken) then return end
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

    if not isControllerActive(activeToken) then return end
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

local function spawnManagedLoops(activeToken)
    cleanupThreads()

    trackThread(task.spawn(function()
        while isControllerActive(activeToken) do
            if currentTarget and currentTarget.Parent then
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
            else
                if panicMode then
                    panicMode = false
                    print("job is done")
                end
            end
            task.wait(0.9)
        end
        panicMode = false
    end))

    trackThread(task.spawn(function()
        while isControllerActive(activeToken) do
            safe(refreshBlacklist)
            task.wait(0.8)
        end
    end))

    trackThread(task.spawn(function()
        while isControllerActive(activeToken) do
            pressKey(Enum.KeyCode.G)
            task.wait(0.5)
        end
    end))

    trackThread(task.spawn(function()
        while isControllerActive(activeToken) do
            local char = LocalPlayer.Character
            local gm = char and char:GetAttribute("GodMode true") ~= nil
            if gm and not isUlting then
                isUlting = true
                print("ULT STATE ON")
                safe(ultRoutine, activeToken)
            elseif not gm and isUlting then
                isUlting = false
                print("ULT STATE OFF")
            end
            task.wait(0.7)
        end
        isUlting = false
    end))

    trackThread(task.spawn(function()
        while isControllerActive(activeToken) do
            task.wait(0.5)
            if not isControllerActive(activeToken) then
                break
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
            local target = lowHpPlayer()
            local myRoot = getRoot()
            if target and myRoot and isControllerActive(activeToken) then
                safe(function()
                    myRoot.CFrame = target.CFrame * CFrame.new(0, -6, 0)
                end)
                task.wait(0.1)
                if not isControllerActive(activeToken) then break end
                aimAt(target)
                pressKey(Enum.KeyCode.Four)
                task.wait(0.3)
                if not isControllerActive(activeToken) then break end
                safe(function()
                    myRoot.CFrame = CFrame.new(150, voidY, 32)
                end)
                task.wait(0.2)
                if not isControllerActive(activeToken) then break end
                combo(target, activeToken)
            end
            task.wait(0.3)
        end
    end))
end

env.StartFarm = function()
    if ctrl.sessionId ~= instanceSessionId then
        warn("[ShinjiFarmController] Ignored StartFarm call on stale controller instance.")
        return false
    end
    if ctrl.running then
        return true
    end

    local ok, err = pcall(function()
        resetCombatState()
        ctrl.runToken = (ctrl.runToken or 0) + 1
        local activeToken = ctrl.runToken
        ctrl.running = true
        bindNamecallHandler()
        bindConnections(activeToken)
        spawnManagedLoops(activeToken)
    end)

    if not ok then
        ctrl.running = false
        ctrl.onNamecall = nil
        disconnectConnections()
        cleanupThreads()
        resetCombatState()
        warn("[ShinjiFarmController] StartFarm failed:", err)
        return false
    end

    return true
end

env.StopFarm = function()
    if ctrl.sessionId ~= instanceSessionId then
        warn("[ShinjiFarmController] Ignored StopFarm call on stale controller instance.")
        return false
    end
    if not ctrl.running and #ctrl.threads == 0 and #ctrl.connections == 0 then
        return true
    end

    ctrl.running = false
    ctrl.runToken = (ctrl.runToken or 0) + 1
    ctrl.onNamecall = nil
    disconnectConnections()
    cleanupThreads()
    resetCombatState()
    return true
end

env.IsFarmRunning = function()
    return ctrl.sessionId == instanceSessionId and ctrl.running == true
end
