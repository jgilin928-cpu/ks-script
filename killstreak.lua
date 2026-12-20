--[[
    KILLSTREAK (Roblox) : ESP + aim assist + anti-aim
    Single-file client script for a Luau executor.

    Hotkeys (CFG.Hotkeys): F1 ESP, F2 aim, F3 anti-aim, Delete unload.
    Aim is active while CFG.Aim.Key is held (default: right mouse button).

    Provenance of game-specific values:
      * Rig names (HumanoidRootPart / Head) are the standard Roblox character
        layout. NOT measured on KILLSTREAK. See CFG.Rig. Without a Humanoid the
        script still runs, but health is unknown and not shown.
      * Team handling uses Player.Team. NOT measured on KILLSTREAK.
      * CFG.ExpectedGameId is unset (nil) until it is measured; the script
        prints game.GameId / game.PlaceId on load so you can copy the value.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local VERSION = "0.6.0"

local genv = (getgenv and getgenv()) or _G
if genv.AeroKillstreak then
    pcall(genv.AeroKillstreak.Unload)
end

-- ============================================================================
-- Config. Angles in degrees, screen distances in pixels, world distances in studs.
-- ============================================================================
local CFG = {
    ExpectedGameId = nil, -- unset: fill with the measured game.GameId to enable the guard

    Rig = {               -- standard Roblox layout, unverified on KILLSTREAK
        Root = "HumanoidRootPart",
        Head = "Head",
    },

    Hotkeys = {
        ESP = Enum.KeyCode.F1,
        Aim = Enum.KeyCode.F2,
        AntiAim = Enum.KeyCode.F3,
        Menu = Enum.KeyCode.RightShift,
        Unload = Enum.KeyCode.Delete,
    },

    Start = { ESP = true, Aim = false, AntiAim = false, Menu = true },

    ESP = {
        TeamCheck = true,      -- if Player.Team is nil (free-for-all) everyone counts as enemy
        MaxDistance = 1000,
        Chams = true,          -- Highlight; Roblox renders at most 31 highlights at once
        Box = true,            -- needs Drawing library; box size assumes default R6/R15 proportions
        Name = true,
        Health = true,         -- reads Humanoid.Health; a custom health system would show wrong values
        Distance = true,
        Color = Color3.fromRGB(255, 70, 70),
    },

    Aim = {
        Key = Enum.UserInputType.MouseButton2, -- a UserInputType or a KeyCode
        TeamCheck = true,
        Part = "Head",
        FOVRadius = 150,       -- pixels around the cursor / crosshair
        MaxDistance = 800,
        VisibleCheck = true,   -- raycast from the camera; invisible collision parts may block it
        Method = "Camera",     -- "Camera" (rotates the camera) or "Mouse" (needs mousemoverel)
        Speed = 12,            -- UNCALIBRATED. Higher = snappier. exp smoothing, frame-rate independent
        ShowFOV = true,        -- needs Drawing library
    },

    AntiAim = {
        Mode = "Spin",         -- "Spin" or "Jitter"
        SpinSpeed = 720,       -- UNCALIBRATED, degrees per second
        JitterAngle = 90,      -- UNCALIBRATED, degrees either side of the real yaw
    },
}

-- ============================================================================
-- Environment
-- ============================================================================
local LocalPlayer = Players.LocalPlayer
local hasDrawing = false
do
    local ok, d = pcall(function() return Drawing.new("Square") end)
    if ok and d then
        hasDrawing = true
        pcall(function() d:Remove() end)
    end
end
local hasMouseMoveRel = type(mousemoverel) == "function"

print(("[Aero] GameId=%s PlaceId=%s Drawing=%s mousemoverel=%s"):format(
    tostring(game.GameId), tostring(game.PlaceId), tostring(hasDrawing), tostring(hasMouseMoveRel)))

if CFG.ExpectedGameId ~= nil and game.GameId ~= CFG.ExpectedGameId then
    warn("[Aero] GameId mismatch: expected " .. tostring(CFG.ExpectedGameId) .. ", got " .. tostring(game.GameId))
    return
end

if CFG.Aim.Method == "Mouse" and not hasMouseMoveRel then
    warn("[Aero] Aim.Method = Mouse but mousemoverel is missing; falling back to Camera")
    CFG.Aim.Method = "Camera"
end

local function makeGuiRoot()
    local folder = Instance.new("Folder")
    folder.Name = "AeroKS"
    local candidates = {}
    if type(gethui) == "function" then
        table.insert(candidates, function() return gethui() end)
    end
    table.insert(candidates, function() return game:GetService("CoreGui") end)
    table.insert(candidates, function() return LocalPlayer:WaitForChild("PlayerGui") end)
    for _, get in ipairs(candidates) do
        local ok, parent = pcall(get)
        if ok and parent then
            local okSet = pcall(function() folder.Parent = parent end)
            if okSet and folder.Parent == parent then
                return folder
            end
        end
    end
    error("[Aero] no writable GUI parent found")
end

local guiRoot = makeGuiRoot()

-- ============================================================================
-- State and cleanup bookkeeping
-- ============================================================================
local State = {
    ESP = CFG.Start.ESP,
    Aim = CFG.Start.Aim,
    AntiAim = CFG.Start.AntiAim,
}
local conns = {}
local unloaded = false
local focused = true
local Unload -- forward declaration

local function track(connection)
    conns[#conns + 1] = connection
    return connection
end

-- Per-frame callbacks run inside pcall so one failing feature cannot kill the
-- others; the first error of each feature is printed once to the console.
local reported = {}
local function safe(name, fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok and not reported[name] then
            reported[name] = true
            warn(("[Aero] %s failed: %s"):format(name, tostring(err)))
        end
    end
end

-- ============================================================================
-- Shared helpers
-- ============================================================================
local function getLive(plr)
    local char = plr.Character
    if not char then return nil end
    local hum = char:FindFirstChildOfClass("Humanoid") -- nil in games with custom characters: health is then unknown
    local root = char:FindFirstChild(CFG.Rig.Root) or char.PrimaryPart or char:FindFirstChild(CFG.Rig.Head)
    if not root or not root:IsA("BasePart") or (hum and hum.Health <= 0) then
        return nil
    end
    local p = root.Position
    if p.X ~= p.X or p.Y ~= p.Y or p.Z ~= p.Z then -- NaN guard
        return nil
    end
    return char, hum, root
end

local function isEnemy(plr, useTeam)
    if not useTeam then return true end
    local mine, theirs = LocalPlayer.Team, plr.Team
    if mine == nil or theirs == nil then return true end
    return mine ~= theirs
end

local function newDrawing(kind, props)
    local d = Drawing.new(kind)
    for k, v in pairs(props) do
        d[k] = v
    end
    return d
end

local function removeDrawing(d)
    pcall(function() d:Remove() end)
end

-- ============================================================================
-- ESP
-- ============================================================================
local entries = {} -- [Player] = entry

local function createEntry(plr, char)
    local e = { player = plr, char = char, drawings = {} }
    local color = CFG.ESP.Color

    if CFG.ESP.Chams then
        local h = Instance.new("Highlight")
        h.Adornee = char
        h.FillColor = color
        h.FillTransparency = 0.6
        h.OutlineColor = color
        h.OutlineTransparency = 0
        h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        h.Parent = guiRoot
        e.highlight = h
    end

    if CFG.ESP.Name or CFG.ESP.Health or CFG.ESP.Distance then
        local anchor = char:FindFirstChild(CFG.Rig.Head) or char:FindFirstChild(CFG.Rig.Root)
        local gui = Instance.new("BillboardGui")
        gui.Adornee = anchor
        gui.AlwaysOnTop = true
        gui.Size = UDim2.fromOffset(220, 34)
        gui.StudsOffsetWorldSpace = Vector3.new(0, 2.2, 0)
        gui.MaxDistance = CFG.ESP.MaxDistance
        local label = Instance.new("TextLabel")
        label.BackgroundTransparency = 1
        label.Size = UDim2.fromScale(1, 1)
        label.TextColor3 = Color3.new(1, 1, 1)
        label.TextStrokeTransparency = 0
        label.TextSize = 14
        label.Font = Enum.Font.SourceSansBold
        label.Text = ""
        label.Parent = gui
        gui.Parent = guiRoot
        e.gui = gui
        e.label = label
    end

    if hasDrawing and CFG.ESP.Box then
        e.box = newDrawing("Square", { Thickness = 1, Filled = false, Color = color, Visible = false })
        e.hpBar = newDrawing("Square", { Filled = true, Color = Color3.fromRGB(0, 255, 0), Visible = false })
        e.drawings[#e.drawings + 1] = e.box
        e.drawings[#e.drawings + 1] = e.hpBar
    end

    return e
end

local function destroyEntry(e)
    if e.highlight then e.highlight:Destroy() end
    if e.gui then e.gui:Destroy() end
    for _, d in ipairs(e.drawings) do
        removeDrawing(d)
    end
end

local function drawEntry(e, cam, hum, root, dist)
    if e.label then
        local parts = {}
        if CFG.ESP.Name then
            parts[#parts + 1] = e.player.DisplayName
        end
        if CFG.ESP.Health and hum then
            parts[#parts + 1] = ("%d/%d HP"):format(math.floor(hum.Health + 0.5), math.floor(hum.MaxHealth + 0.5))
        end
        if CFG.ESP.Distance then
            parts[#parts + 1] = ("%dm"):format(math.floor(dist + 0.5))
        end
        e.label.Text = table.concat(parts, " | ")
    end

    if e.box then
        local top = cam:WorldToViewportPoint(root.Position + Vector3.new(0, 3, 0))
        local bottom = cam:WorldToViewportPoint(root.Position - Vector3.new(0, 3.5, 0))
        if top.Z > 0 and bottom.Z > 0 then
            local h = math.abs(bottom.Y - top.Y)
            local w = h * 0.55
            local x = top.X - w / 2
            e.box.Size = Vector2.new(w, h)
            e.box.Position = Vector2.new(x, top.Y)
            e.box.Visible = true

            if hum and CFG.ESP.Health then
                local frac = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
                e.hpBar.Size = Vector2.new(2, h * frac)
                e.hpBar.Position = Vector2.new(x - 5, top.Y + h * (1 - frac))
                e.hpBar.Color = Color3.fromRGB(255, 0, 0):Lerp(Color3.fromRGB(0, 255, 0), frac)
                e.hpBar.Visible = true
            else
                e.hpBar.Visible = false
            end
        else
            e.box.Visible = false
            e.hpBar.Visible = false
        end
    end
end

local function updateESP()
    local cam = Workspace.CurrentCamera
    local seen = {}

    if State.ESP and cam then
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LocalPlayer then
                local char, hum, root = getLive(plr)
                if char and isEnemy(plr, CFG.ESP.TeamCheck) then
                    local dist = (cam.CFrame.Position - root.Position).Magnitude
                    if dist <= CFG.ESP.MaxDistance then
                        local e = entries[plr]
                        if e and e.char ~= char then
                            destroyEntry(e)
                            entries[plr] = nil
                            e = nil
                        end
                        if not e then
                            e = createEntry(plr, char)
                            entries[plr] = e
                        end
                        seen[plr] = true
                        drawEntry(e, cam, hum, root, dist)
                    end
                end
            end
        end
    end

    for plr, e in pairs(entries) do
        if not seen[plr] then
            destroyEntry(e)
            entries[plr] = nil
        end
    end
end

-- Entries bake in the Chams/Box/Name/Health/Distance flags at creation, so a
-- flag change drops them all and updateESP recreates them on the next frame.
local function flushESP()
    for plr, e in pairs(entries) do
        destroyEntry(e)
        entries[plr] = nil
    end
end

track(RunService.RenderStepped:Connect(safe("ESP", updateESP)))

-- ============================================================================
-- Aim assist
-- ============================================================================
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true

local function isVisible(origin, part, char)
    local ignore = { guiRoot }
    if LocalPlayer.Character then
        ignore[#ignore + 1] = LocalPlayer.Character
    end
    local cam = Workspace.CurrentCamera
    if cam then
        ignore[#ignore + 1] = cam -- first-person viewmodels usually live under the camera
    end
    rayParams.FilterDescendantsInstances = ignore
    local hit = Workspace:Raycast(origin, part.Position - origin, rayParams)
    return hit == nil or hit.Instance:IsDescendantOf(char)
end

local function aimHeld()
    local key = CFG.Aim.Key
    if key.EnumType == Enum.UserInputType then
        return UserInputService:IsMouseButtonPressed(key)
    end
    return UserInputService:IsKeyDown(key)
end

-- Where the player is aiming on screen: the cursor when it is free, otherwise the
-- screen centre. Games that lock the mouse (LockCenter / LockCurrentPosition)
-- make GetMouseLocation() return a stale point that is not the crosshair.
local function aimOrigin(cam)
    if UserInputService.MouseBehavior == Enum.MouseBehavior.Default then
        return UserInputService:GetMouseLocation()
    end
    return cam.ViewportSize / 2
end

local function findTarget(cam)
    local mouse = aimOrigin(cam)
    local camPos = cam.CFrame.Position
    local bestPos
    local bestScore = CFG.Aim.FOVRadius

    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            local char, _, root = getLive(plr)
            if char and isEnemy(plr, CFG.Aim.TeamCheck) then
                local part = char:FindFirstChild(CFG.Aim.Part) or root
                local worldPos = part.Position
                if (worldPos - camPos).Magnitude <= CFG.Aim.MaxDistance then
                    local sp = cam:WorldToViewportPoint(worldPos)
                    if sp.Z > 0 then
                        local d = (Vector2.new(sp.X, sp.Y) - mouse).Magnitude
                        if d < bestScore and (not CFG.Aim.VisibleCheck or isVisible(camPos, part, char)) then
                            bestPos = worldPos
                            bestScore = d
                        end
                    end
                end
            end
        end
    end
    return bestPos
end

local fovCircle
if hasDrawing then
    fovCircle = newDrawing("Circle", {
        Radius = CFG.Aim.FOVRadius, NumSides = 64, Thickness = 1,
        Filled = false, Color = Color3.new(1, 1, 1), Visible = false,
    })
end

local AIM_BIND = "AeroKSAim"
pcall(function() RunService:UnbindFromRenderStep(AIM_BIND) end) -- a stale binding would make the bind below throw
-- Last priority: the game's own camera code has already run, so our rotation is the final one.
RunService:BindToRenderStep(AIM_BIND, Enum.RenderPriority.Last.Value, safe("Aim", function(dt)
    local cam = Workspace.CurrentCamera
    if fovCircle then
        fovCircle.Visible = State.Aim and CFG.Aim.ShowFOV
        if fovCircle.Visible and cam then
            fovCircle.Radius = CFG.Aim.FOVRadius
            fovCircle.Position = aimOrigin(cam)
        end
    end
    if not State.Aim or not cam or not focused then return end
    if UserInputService:GetFocusedTextBox() ~= nil then return end
    if not aimHeld() then return end
    if not getLive(LocalPlayer) then return end

    local targetPos = findTarget(cam)
    if not targetPos then return end

    local alpha = 1 - math.exp(-CFG.Aim.Speed * dt)
    if CFG.Aim.Method == "Mouse" then
        local sp = cam:WorldToViewportPoint(targetPos)
        local mouse = aimOrigin(cam)
        mousemoverel((sp.X - mouse.X) * alpha, (sp.Y - mouse.Y) * alpha)
    else
        local goal = CFrame.lookAt(cam.CFrame.Position, targetPos)
        cam.CFrame = cam.CFrame:Lerp(goal, alpha)
    end
end))

-- ============================================================================
-- Anti-aim
-- The fake yaw is applied after physics (Heartbeat), which is what the network
-- layer sends next, and the real rotation is restored at the start of the next
-- render step so your own view and movement stay normal.
-- ============================================================================
local aaRoot, aaRealRot
local aaYaw = 0
local aaFlip = false
local AA_BIND = "AeroKSAntiAimRestore"

local function aaRestore()
    if aaRoot and aaRealRot and aaRoot.Parent then
        aaRoot.CFrame = CFrame.new(aaRoot.Position) * aaRealRot
    end
    aaRoot, aaRealRot = nil, nil
end

pcall(function() RunService:UnbindFromRenderStep(AA_BIND) end)
RunService:BindToRenderStep(AA_BIND, Enum.RenderPriority.First.Value, safe("AntiAimRestore", aaRestore))

track(RunService.Heartbeat:Connect(safe("AntiAim", function(dt)
    if not State.AntiAim then return end
    local _, _, root = getLive(LocalPlayer)
    if not root then return end

    aaRoot = root
    aaRealRot = root.CFrame.Rotation

    local rot
    if CFG.AntiAim.Mode == "Jitter" then
        aaFlip = not aaFlip
        local a = math.rad(CFG.AntiAim.JitterAngle)
        rot = aaRealRot * CFrame.Angles(0, aaFlip and a or -a, 0)
    else
        aaYaw = (aaYaw + CFG.AntiAim.SpinSpeed * dt) % 360
        rot = CFrame.Angles(0, math.rad(aaYaw), 0)
    end
    root.CFrame = CFrame.new(root.Position) * rot
end)))

-- ============================================================================
-- Input, focus, unload
-- ============================================================================
local refreshMenu = function() end -- replaced once the menu exists
local menuGui

local function toggle(name)
    State[name] = not State[name]
    if name == "AntiAim" and not State.AntiAim then
        aaRestore()
    end
    print(("[Aero] %s: %s"):format(name, State[name] and "ON" or "OFF"))
    refreshMenu()
end

-- ============================================================================
-- Menu. Built from plain Roblox GUI objects (no external UI library).
-- Every widget reads and writes CFG / State directly, so the menu and the
-- hotkeys always agree; refreshMenu() re-reads everything after any change.
-- ============================================================================
local activeDrag -- function called on mouse movement while a slider or the window is dragged

local COLORS = {
    bg = Color3.fromRGB(24, 24, 28),
    row = Color3.fromRGB(38, 38, 46),
    on = Color3.fromRGB(52, 150, 84),
    off = Color3.fromRGB(70, 70, 80),
    text = Color3.new(1, 1, 1),
    accent = Color3.fromRGB(90, 140, 255),
}

local function buildMenu()
    local gui = Instance.new("ScreenGui")
    gui.Name = "AeroKSMenu"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true -- so AbsolutePosition matches GetMouseLocation (viewport) coordinates
    gui.DisplayOrder = 1000
    gui.Enabled = CFG.Start.Menu
    gui.Parent = guiRoot.Parent

    local window = Instance.new("Frame")
    window.Size = UDim2.fromOffset(230, 340)
    window.Position = UDim2.fromOffset(40, 120)
    window.BackgroundColor3 = COLORS.bg
    window.BorderSizePixel = 0
    window.Parent = gui

    -- A modal button frees the cursor while the menu is open, since a first-person
    -- shooter normally keeps the mouse locked to the screen centre.
    local modal = Instance.new("TextButton")
    modal.Size = UDim2.fromOffset(0, 0)
    modal.BackgroundTransparency = 1
    modal.Text = ""
    modal.Modal = true
    modal.Parent = window

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, 0, 0, 26)
    title.BackgroundColor3 = COLORS.row
    title.BorderSizePixel = 0
    title.Text = "  Aero | RightShift hides"
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.TextColor3 = COLORS.text
    title.Font = Enum.Font.SourceSansBold
    title.TextSize = 14
    title.Parent = window

    track(title.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            local m = UserInputService:GetMouseLocation()
            local offset = Vector2.new(m.X - window.AbsolutePosition.X, m.Y - window.AbsolutePosition.Y)
            activeDrag = function()
                local mm = UserInputService:GetMouseLocation()
                window.Position = UDim2.fromOffset(math.max(0, mm.X - offset.X), math.max(0, mm.Y - offset.Y))
            end
        end
    end))

    local body = Instance.new("ScrollingFrame")
    body.Position = UDim2.fromOffset(0, 28)
    body.Size = UDim2.new(1, 0, 1, -28)
    body.BackgroundTransparency = 1
    body.BorderSizePixel = 0
    body.ScrollBarThickness = 4
    body.CanvasSize = UDim2.new()
    body.AutomaticCanvasSize = Enum.AutomaticSize.Y
    body.Parent = window

    local collapse = Instance.new("TextButton")
    collapse.Size = UDim2.fromOffset(26, 26)
    collapse.Position = UDim2.new(1, -26, 0, 0)
    collapse.BackgroundColor3 = COLORS.row
    collapse.BorderSizePixel = 0
    collapse.Text = "-"
    collapse.TextColor3 = COLORS.text
    collapse.Font = Enum.Font.SourceSansBold
    collapse.TextSize = 18
    collapse.Parent = window
    track(collapse.MouseButton1Click:Connect(function()
        body.Visible = not body.Visible
        window.Size = body.Visible and UDim2.fromOffset(230, 340) or UDim2.fromOffset(230, 26)
        collapse.Text = body.Visible and "-" or "+"
    end))

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 4)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = body
    local pad = Instance.new("UIPadding")
    pad.PaddingLeft = UDim.new(0, 6)
    pad.PaddingRight = UDim.new(0, 10)
    pad.PaddingTop = UDim.new(0, 6)
    pad.PaddingBottom = UDim.new(0, 6)
    pad.Parent = body

    local refreshers = {}

    local function styleRow(obj, height)
        obj.Size = UDim2.new(1, 0, 0, height)
        obj.BorderSizePixel = 0
        obj.TextColor3 = COLORS.text
        obj.Font = Enum.Font.SourceSans
        obj.TextSize = 14
        obj.Parent = body
    end

    local function addHeader(text)
        local l = Instance.new("TextLabel")
        l.BackgroundTransparency = 1
        l.Text = text
        l.TextXAlignment = Enum.TextXAlignment.Left
        l.TextColor3 = COLORS.accent
        l.Font = Enum.Font.SourceSansBold
        l.TextSize = 15
        l.Size = UDim2.new(1, 0, 0, 20)
        l.Parent = body
    end

    local function addToggle(text, get, set)
        local btn = Instance.new("TextButton")
        btn.AutoButtonColor = false
        styleRow(btn, 24)
        local function refresh()
            local on = get()
            btn.Text = text .. ": " .. (on and "ON" or "OFF")
            btn.BackgroundColor3 = on and COLORS.on or COLORS.off
        end
        track(btn.MouseButton1Click:Connect(function()
            set(not get())
            refresh()
        end))
        refreshers[#refreshers + 1] = refresh
        refresh()
    end

    local function addCycle(text, options, get, set)
        local btn = Instance.new("TextButton")
        btn.AutoButtonColor = false
        btn.BackgroundColor3 = COLORS.row
        styleRow(btn, 24)
        local function nameOf(v)
            return typeof(v) == "EnumItem" and v.Name or tostring(v)
        end
        local function refresh()
            btn.Text = text .. ": " .. nameOf(get())
        end
        track(btn.MouseButton1Click:Connect(function()
            local idx = 0
            for i, o in ipairs(options) do
                if o == get() then idx = i end
            end
            set(options[idx % #options + 1])
            refresh()
        end))
        refreshers[#refreshers + 1] = refresh
        refresh()
    end

    local function addSlider(text, min, max, step, get, set)
        local holder = Instance.new("Frame")
        holder.BackgroundColor3 = COLORS.row
        holder.BorderSizePixel = 0
        holder.Size = UDim2.new(1, 0, 0, 38)
        holder.Parent = body

        local label = Instance.new("TextLabel")
        label.BackgroundTransparency = 1
        label.Size = UDim2.new(1, -12, 0, 18)
        label.Position = UDim2.fromOffset(6, 2)
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.TextColor3 = COLORS.text
        label.Font = Enum.Font.SourceSans
        label.TextSize = 14
        label.Parent = holder

        local bar = Instance.new("Frame")
        bar.BackgroundColor3 = COLORS.off
        bar.BorderSizePixel = 0
        bar.Position = UDim2.fromOffset(6, 22)
        bar.Size = UDim2.new(1, -12, 0, 12)
        bar.Parent = holder

        local fill = Instance.new("Frame")
        fill.BackgroundColor3 = COLORS.accent
        fill.BorderSizePixel = 0
        fill.Size = UDim2.fromScale(0, 1)
        fill.Parent = bar

        local function refresh()
            local v = get()
            label.Text = ("%s: %g"):format(text, v)
            fill.Size = UDim2.fromScale(math.clamp((v - min) / (max - min), 0, 1), 1)
        end
        local function setFromMouse()
            local x = UserInputService:GetMouseLocation().X
            local frac = math.clamp((x - bar.AbsolutePosition.X) / math.max(bar.AbsoluteSize.X, 1), 0, 1)
            local v = min + frac * (max - min)
            set(math.clamp(math.floor(v / step + 0.5) * step, min, max))
            refresh()
        end
        track(bar.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 then
                activeDrag = setFromMouse
                setFromMouse()
            end
        end))
        refreshers[#refreshers + 1] = refresh
        refresh()
    end

    local function setESPFlag(name)
        return function(v)
            CFG.ESP[name] = v
            flushESP()
        end
    end

    addHeader("ESP")
    addToggle("ESP", function() return State.ESP end, function(v) if State.ESP ~= v then toggle("ESP") end end)
    addToggle("Chams", function() return CFG.ESP.Chams end, setESPFlag("Chams"))
    addToggle("Box + health bar" .. (hasDrawing and "" or " (no Drawing)"),
        function() return CFG.ESP.Box end, setESPFlag("Box"))
    addToggle("Name", function() return CFG.ESP.Name end, setESPFlag("Name"))
    addToggle("Health text", function() return CFG.ESP.Health end, setESPFlag("Health"))
    addToggle("Distance", function() return CFG.ESP.Distance end, setESPFlag("Distance"))
    addToggle("Team check", function() return CFG.ESP.TeamCheck end, function(v) CFG.ESP.TeamCheck = v end)

    addHeader("Aim")
    addToggle("Aim", function() return State.Aim end, function(v) if State.Aim ~= v then toggle("Aim") end end)
    addCycle("Hold key", { Enum.UserInputType.MouseButton2, Enum.KeyCode.LeftAlt, Enum.KeyCode.E, Enum.KeyCode.Q },
        function() return CFG.Aim.Key end, function(v) CFG.Aim.Key = v end)
    addCycle("Target part", { "Head", CFG.Rig.Root }, function() return CFG.Aim.Part end, function(v) CFG.Aim.Part = v end)
    addToggle("Team check", function() return CFG.Aim.TeamCheck end, function(v) CFG.Aim.TeamCheck = v end)
    addToggle("Visible check", function() return CFG.Aim.VisibleCheck end, function(v) CFG.Aim.VisibleCheck = v end)
    addToggle("Show FOV circle" .. (hasDrawing and "" or " (no Drawing)"),
        function() return CFG.Aim.ShowFOV end, function(v) CFG.Aim.ShowFOV = v end)
    addCycle("Method", hasMouseMoveRel and { "Camera", "Mouse" } or { "Camera" },
        function() return CFG.Aim.Method end, function(v) CFG.Aim.Method = v end)
    addSlider("FOV radius (px)", 20, 500, 10, function() return CFG.Aim.FOVRadius end, function(v) CFG.Aim.FOVRadius = v end)
    addSlider("Aim speed", 2, 40, 1, function() return CFG.Aim.Speed end, function(v) CFG.Aim.Speed = v end)

    addHeader("Anti-aim")
    addToggle("Anti-aim", function() return State.AntiAim end,
        function(v) if State.AntiAim ~= v then toggle("AntiAim") end end)
    addCycle("Mode", { "Spin", "Jitter" }, function() return CFG.AntiAim.Mode end, function(v) CFG.AntiAim.Mode = v end)
    addSlider("Spin speed (deg/s)", 60, 1440, 30,
        function() return CFG.AntiAim.SpinSpeed end, function(v) CFG.AntiAim.SpinSpeed = v end)
    addSlider("Jitter angle (deg)", 15, 180, 15,
        function() return CFG.AntiAim.JitterAngle end, function(v) CFG.AntiAim.JitterAngle = v end)

    addHeader("Script")
    local unloadBtn = Instance.new("TextButton")
    unloadBtn.Text = "Unload"
    unloadBtn.BackgroundColor3 = Color3.fromRGB(150, 56, 56)
    styleRow(unloadBtn, 24)
    track(unloadBtn.MouseButton1Click:Connect(function() Unload() end))

    refreshMenu = function()
        for _, r in ipairs(refreshers) do r() end
    end
    return gui
end

track(UserInputService.InputChanged:Connect(function(input)
    if activeDrag and input.UserInputType == Enum.UserInputType.MouseMovement then
        activeDrag()
    end
end))
track(UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        activeDrag = nil
    end
end))

do
    local ok, result = pcall(buildMenu)
    if ok then
        menuGui = result
    else
        warn("[Aero] menu failed to build: " .. tostring(result) .. " (hotkeys still work)")
    end
end

track(UserInputService.WindowFocused:Connect(function() focused = true end))
track(UserInputService.WindowFocusReleased:Connect(function() focused = false end))

track(UserInputService.InputBegan:Connect(function(input, processed)
    if processed then return end
    local k = input.KeyCode
    local hk = CFG.Hotkeys
    if k == hk.ESP then
        toggle("ESP")
    elseif k == hk.Aim then
        toggle("Aim")
    elseif k == hk.AntiAim then
        toggle("AntiAim")
    elseif k == hk.Menu then
        if menuGui then
            menuGui.Enabled = not menuGui.Enabled
        end
    elseif k == hk.Unload then
        Unload()
    end
end))

Unload = function()
    if unloaded then return end
    unloaded = true
    State.ESP, State.Aim, State.AntiAim = false, false, false

    pcall(function() RunService:UnbindFromRenderStep(AIM_BIND) end)
    pcall(function() RunService:UnbindFromRenderStep(AA_BIND) end)
    aaRestore()

    for plr, e in pairs(entries) do
        destroyEntry(e)
        entries[plr] = nil
    end
    if fovCircle then
        removeDrawing(fovCircle)
        fovCircle = nil
    end
    for _, c in ipairs(conns) do
        c:Disconnect()
    end
    table.clear(conns)
    activeDrag = nil
    if menuGui then menuGui:Destroy() end
    guiRoot:Destroy()
    genv.AeroKillstreak = nil
    print("[Aero] unloaded")
end

genv.AeroKillstreak = { Version = VERSION, Unload = Unload, Config = CFG, State = State }
print("[Aero] v" .. VERSION .. " loaded: RightShift menu, F1 ESP, F2 aim (hold " .. CFG.Aim.Key.Name .. "), F3 anti-aim, Delete unload")
