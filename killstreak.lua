--[[
    KILLSTREAK (Roblox) : ESP, aim assist, silent aim, speed, anti-aim, third-person camera.
    Single-file client script for a Luau executor. Built for phones (touch) and PC.

    Open the menu with the round "AERO" button at the top (PC: RightShift too).
    PC hotkeys are listed in CFG.Hotkeys. Nothing here needs the Drawing library.

    Provenance of game-specific values:
      * Rig names (HumanoidRootPart / Head) are the standard Roblox character layout.
        NOT measured on KILLSTREAK. Without a Humanoid the script still runs, but
        health is unknown and speed hacks do nothing.
      * Team handling uses Player.Team. NOT measured on KILLSTREAK.
      * Silent aim redirects workspace:Raycast / FindPartOnRay* calls made by the
        game. Whether KILLSTREAK's weapons use those calls is UNKNOWN. If they send
        the shot direction through a RemoteEvent instead, turn on "Log remotes",
        shoot once, and the console shows which remote carries what.
      * CFG.ExpectedGameId is unset (nil) until it is measured; the script prints
        game.GameId / game.PlaceId on load so you can copy the value.
]]

local VERSION = "1.3.1"

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local genv = (getgenv and getgenv()) or _G
if genv.AeroKillstreak then
    pcall(genv.AeroKillstreak.Unload)
end

local isTouch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled

-- ============================================================================
-- Config. Angles in degrees, screen distances in pixels, world distances in studs.
-- ============================================================================
local CFG = {
    ExpectedGameId = nil, -- unset: fill with the measured game.GameId to enable the guard

    Rig = { Root = "HumanoidRootPart", Head = "Head" }, -- standard layout, unverified on KILLSTREAK

    Hotkeys = { -- PC only
        ESP = Enum.KeyCode.F1,
        Aim = Enum.KeyCode.F2,
        AntiAim = Enum.KeyCode.F3,
        Silent = Enum.KeyCode.F4,
        Speed = Enum.KeyCode.F6,
        Third = Enum.KeyCode.F7,
        Menu = Enum.KeyCode.RightShift,
        Unload = Enum.KeyCode.Delete,
    },

    Start = { ESP = true, Aim = false, Silent = false, Speed = false, AntiAim = false, Third = false, Skin = false, Prompts = false, Menu = true },

    ESP = {
        TeamCheck = true,      -- if Player.Team is nil (free-for-all) everyone counts as enemy
        MaxDistance = 1500,
        Chams = true,          -- Highlight; Roblox renders at most 31 highlights at once
        Box = true,            -- box and health bar drawn with BillboardGui (no Drawing library)
        Name = true,
        Health = true,         -- reads Humanoid.Health; a custom health system would show wrong values
        Distance = true,
        Color = Color3.fromRGB(255, 60, 60),
        NPCs = false,          -- also show non-player humanoids (shop cashiers, guards) in yellow
    },

    Aim = {
        Trigger = isTouch and "Auto" or "Hold", -- "Auto": aims whenever a target is in the circle; "Hold": needs the key / on-screen AIM button
        Key = Enum.UserInputType.MouseButton2,  -- PC hold key (a UserInputType or a KeyCode)
        TeamCheck = true,
        Part = "Head",
        Priority = "Distance", -- "Distance": nearest player in the circle; "Crosshair": closest to the circle centre
        FOVRadius = 140,       -- pixels; the circle is drawn at the screen centre
        MaxDistance = 1000,
        VisibleCheck = true,   -- raycast from the eye; invisible collision parts may block it
        Method = "Camera",     -- "Camera" or "Mouse" (PC only, needs mousemoverel)
        Snap = true,           -- instant lock; when off, Speed below sets the smoothing
        Speed = 14,            -- UNCALIBRATED. Higher = snappier when Snap is off
        Predict = 0,           -- seconds of target velocity added to the aim point; 0 = off
        ShowCircle = true,
        NPCs = false,          -- also aim at non-player humanoids (e.g. a shop cashier)
    },

    Silent = {
        HitChance = 100,       -- percent of shots that get redirected
        OriginRadius = 25,     -- only rays that start this close to the camera count as "your shots"
        LogRemotes = false,    -- print the arguments of FireServer / InvokeServer calls made by the game
    },

    Move = {
        Mode = "WalkSpeed",    -- "WalkSpeed" sets Humanoid.WalkSpeed; "CFrame" moves the character along MoveDirection
        Value = 32,            -- UNCALIBRATED, studs per second
    },

    AntiAim = {
        Mode = "Spin",         -- Spin, Jitter, Random, Backward, Sideways
        SpinSpeed = 900,       -- UNCALIBRATED, degrees per second
        JitterAngle = 120,     -- UNCALIBRATED, degrees either side of the real yaw
    },

    Third = {
        Distance = 12,         -- studs the camera is pulled back behind your eye
        ShowBody = true,       -- forces your character parts visible (first-person games hide them)
    },

    Skin = {                   -- purely local recolour / re-material; other players see nothing
        Color = "Purple",      -- Red, Blue, Gold, Purple, Green, White, Rainbow
        Material = "ForceField", -- Neon, ForceField, Glass, Metal, SmoothPlastic, Plastic
        Target = "Both",       -- Tool (Tool in your character), Viewmodel (models under the camera), Both
    },

    NPC = {
        Radius = 150,          -- studs around you searched for NPCs (refreshed twice a second)
        ScanRadius = 80,       -- studs searched by the "Scan nearby" report
    },
}

-- ============================================================================
-- Environment
-- ============================================================================
local LocalPlayer = Players.LocalPlayer
local hasMouseMoveRel = type(mousemoverel) == "function"
local hookOK = type(hookmetamethod) == "function" and type(getnamecallmethod) == "function"
local isCaller = type(checkcaller) == "function" and checkcaller or function() return false end
local wrapC = type(newcclosure) == "function" and newcclosure or function(f) return f end

print(("[Aero] v%s GameId=%s PlaceId=%s touch=%s hooks=%s mousemoverel=%s"):format(
    VERSION, tostring(game.GameId), tostring(game.PlaceId), tostring(isTouch), tostring(hookOK), tostring(hasMouseMoveRel)))

if CFG.ExpectedGameId ~= nil and game.GameId ~= CFG.ExpectedGameId then
    warn("[Aero] GameId mismatch: expected " .. tostring(CFG.ExpectedGameId) .. ", got " .. tostring(game.GameId))
    return
end

if CFG.Aim.Method == "Mouse" and (isTouch or not hasMouseMoveRel) then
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
    Silent = CFG.Start.Silent,
    Speed = CFG.Start.Speed,
    AntiAim = CFG.Start.AntiAim,
    Third = CFG.Start.Third,
    Skin = CFG.Start.Skin,
    Prompts = CFG.Start.Prompts,
}
local conns = {}
local unloaded = false
local focused = true
local Unload -- forward declaration

local function track(connection)
    conns[#conns + 1] = connection
    return connection
end

-- Callbacks run inside pcall so one failing feature cannot kill the others; the
-- first error of each feature is printed once to the console.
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
local function getLiveChar(char)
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

local function getLive(plr)
    return getLiveChar(plr.Character)
end

local function isEnemy(plr, useTeam)
    if not useTeam then return true end
    local mine, theirs = LocalPlayer.Team, plr.Team
    if mine == nil or theirs == nil then return true end
    return mine ~= theirs
end

-- ============================================================================
-- NPCs: Humanoid models that are not players (shop cashiers, guards). Found with
-- one spatial query twice a second instead of scanning the whole workspace.
-- ============================================================================
local npcList = {}
local npcTimer = 0
local npcParams = OverlapParams.new()
npcParams.FilterType = Enum.RaycastFilterType.Exclude
npcParams.MaxParts = 1500

local function refreshNPCs(center)
    local ignore = { guiRoot }
    if LocalPlayer.Character then
        ignore[#ignore + 1] = LocalPlayer.Character
    end
    npcParams.FilterDescendantsInstances = ignore
    local found, seen = {}, {}
    for _, part in ipairs(Workspace:GetPartBoundsInRadius(center, CFG.NPC.Radius, npcParams)) do
        local model = part:FindFirstAncestorOfClass("Model")
        if model and not seen[model] then
            seen[model] = true
            if model:FindFirstChildOfClass("Humanoid") and not Players:GetPlayerFromCharacter(model) then
                found[#found + 1] = model
            end
        end
    end
    npcList = found
end

local function npcTick(dt, center)
    npcTimer = npcTimer - dt
    if npcTimer <= 0 then
        npcTimer = 0.5
        refreshNPCs(center)
    end
end

-- ============================================================================
-- ESP (Highlight + BillboardGui only, works without the Drawing library)
-- ============================================================================
local entries = {} -- [Player] = entry

local function makeStroke(parent, color, thickness)
    local s = Instance.new("UIStroke")
    s.Color = color
    s.Thickness = thickness
    s.Parent = parent
    return s
end

local function createEntry(key, char, root, name)
    local e = { key = key, char = char, name = name }
    local color = key:IsA("Player") and CFG.ESP.Color or Color3.fromRGB(255, 210, 60)

    if CFG.ESP.Chams then
        local h = Instance.new("Highlight")
        h.Adornee = char
        h.FillColor = color
        h.FillTransparency = 0.5
        h.OutlineColor = Color3.new(1, 1, 1)
        h.OutlineTransparency = 0
        h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        h.Parent = guiRoot
        e.highlight = h
    end

    if CFG.ESP.Box then
        local gui = Instance.new("BillboardGui")
        gui.Adornee = root
        gui.AlwaysOnTop = true
        gui.Size = UDim2.fromScale(4, 6) -- scale units are studs for a BillboardGui
        gui.StudsOffsetWorldSpace = Vector3.new(0, -0.25, 0)
        gui.MaxDistance = CFG.ESP.MaxDistance
        local frame = Instance.new("Frame")
        frame.BackgroundTransparency = 1
        frame.BorderSizePixel = 0
        frame.Size = UDim2.fromScale(1, 1)
        frame.Parent = gui
        makeStroke(frame, color, 2)

        local barBg = Instance.new("Frame")
        barBg.BackgroundColor3 = Color3.new(0, 0, 0)
        barBg.BorderSizePixel = 0
        barBg.Position = UDim2.new(0, -7, 0, 0)
        barBg.Size = UDim2.new(0, 4, 1, 0)
        barBg.Visible = false
        barBg.Parent = frame
        local fill = Instance.new("Frame")
        fill.BackgroundColor3 = Color3.fromRGB(0, 255, 0)
        fill.BorderSizePixel = 0
        fill.AnchorPoint = Vector2.new(0, 1)
        fill.Position = UDim2.fromScale(0, 1)
        fill.Size = UDim2.fromScale(1, 1)
        fill.Parent = barBg

        gui.Parent = guiRoot
        e.boxGui, e.barBg, e.barFill = gui, barBg, fill
    end

    if CFG.ESP.Name or CFG.ESP.Health or CFG.ESP.Distance then
        local gui = Instance.new("BillboardGui")
        gui.Adornee = root
        gui.AlwaysOnTop = true
        gui.Size = UDim2.fromOffset(260, 40)
        gui.StudsOffsetWorldSpace = Vector3.new(0, 3.9, 0)
        gui.MaxDistance = CFG.ESP.MaxDistance
        local label = Instance.new("TextLabel")
        label.BackgroundTransparency = 1
        label.Size = UDim2.fromScale(1, 1)
        label.TextColor3 = Color3.new(1, 1, 1)
        label.Font = Enum.Font.SourceSansBold
        label.TextSize = 17
        label.Text = ""
        label.Parent = gui
        makeStroke(label, Color3.new(0, 0, 0), 1.5).ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
        gui.Parent = guiRoot
        e.labelGui, e.label = gui, label
    end

    return e
end

local function destroyEntry(e)
    if e.highlight then e.highlight:Destroy() end
    if e.boxGui then e.boxGui:Destroy() end
    if e.labelGui then e.labelGui:Destroy() end
end

local function drawEntry(e, hum, dist)
    if e.label then
        local lines = {}
        if CFG.ESP.Name then
            lines[#lines + 1] = e.name
        end
        local info = {}
        if CFG.ESP.Health and hum then
            info[#info + 1] = ("%d HP"):format(math.floor(hum.Health + 0.5))
        end
        if CFG.ESP.Distance then
            info[#info + 1] = ("%dm"):format(math.floor(dist + 0.5))
        end
        if #info > 0 then
            lines[#lines + 1] = table.concat(info, "  ")
        end
        e.label.Text = table.concat(lines, "\n")
    end
    if e.barBg then
        if hum and CFG.ESP.Health then
            local frac = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
            e.barFill.Size = UDim2.fromScale(1, frac)
            e.barFill.BackgroundColor3 = Color3.fromRGB(255, 0, 0):Lerp(Color3.fromRGB(0, 255, 0), frac)
            e.barBg.Visible = true
        else
            e.barBg.Visible = false
        end
    end
end

local function showEntry(key, char, hum, root, cam, name)
    local dist = (cam.CFrame.Position - root.Position).Magnitude
    if dist > CFG.ESP.MaxDistance then
        return false
    end
    local e = entries[key]
    if e and e.char ~= char then
        destroyEntry(e)
        entries[key] = nil
        e = nil
    end
    if not e then
        e = createEntry(key, char, root, name)
        entries[key] = e
    end
    drawEntry(e, hum, dist)
    return true
end

local function updateESP()
    local cam = Workspace.CurrentCamera
    local seen = {}

    if State.ESP and cam then
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LocalPlayer then
                local char, hum, root = getLive(plr)
                if char and isEnemy(plr, CFG.ESP.TeamCheck)
                    and showEntry(plr, char, hum, root, cam, plr.DisplayName) then
                    seen[plr] = true
                end
            end
        end
        if CFG.ESP.NPCs then
            for _, model in ipairs(npcList) do
                local char, hum, root = getLiveChar(model)
                if char and showEntry(model, char, hum, root, cam, "[NPC] " .. model.Name) then
                    seen[model] = true
                end
            end
        end
    end

    for key, e in pairs(entries) do
        if not seen[key] then
            destroyEntry(e)
            entries[key] = nil
        end
    end
end

-- Entries bake in the Chams/Box/Name flags at creation, so a flag change drops
-- them all and updateESP recreates them on the next frame.
local function flushESP()
    for plr, e in pairs(entries) do
        destroyEntry(e)
        entries[plr] = nil
    end
end

track(RunService.RenderStepped:Connect(safe("ESP", updateESP)))

-- ============================================================================
-- Targeting (shared by aim assist and silent aim)
-- ============================================================================
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true

local inOwn = false -- true while our own raycasts run, so the silent-aim hook leaves them alone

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
    inOwn = true
    local ok, hit = pcall(function() return Workspace:Raycast(origin, part.Position - origin, rayParams) end)
    inOwn = false
    if not ok then return true end
    return hit == nil or hit.Instance:IsDescendantOf(char)
end

-- Where the player is aiming on screen. On a phone, or when the game locks the
-- mouse, that is the screen centre; with a free PC cursor it is the cursor.
local function aimOrigin(cam)
    if not isTouch and UserInputService.MouseBehavior == Enum.MouseBehavior.Default then
        return UserInputService:GetMouseLocation()
    end
    return cam.ViewportSize / 2
end

local function selectTarget(cam, eye, origin2d)
    local bestKey, bestPart, bestPos
    local function consider(char, root)
        local part = char:FindFirstChild(CFG.Aim.Part) or root
        local dist = (part.Position - eye).Magnitude
        if dist > CFG.Aim.MaxDistance then return end
        local pos = part.Position + root.AssemblyLinearVelocity * CFG.Aim.Predict
        local sp = cam:WorldToViewportPoint(pos)
        if sp.Z <= 0 then return end
        local px = (Vector2.new(sp.X, sp.Y) - origin2d).Magnitude
        if px > CFG.Aim.FOVRadius then return end
        local key = (CFG.Aim.Priority == "Crosshair") and px or dist
        if (bestKey == nil or key < bestKey) and (not CFG.Aim.VisibleCheck or isVisible(eye, part, char)) then
            bestKey, bestPart, bestPos = key, part, pos
        end
    end
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            local char, _, root = getLive(plr)
            if char and isEnemy(plr, CFG.Aim.TeamCheck) then
                consider(char, root)
            end
        end
    end
    if CFG.Aim.NPCs then
        for _, model in ipairs(npcList) do
            local char, _, root = getLiveChar(model)
            if char then
                consider(char, root)
            end
        end
    end
    return bestPart, bestPos
end

-- ============================================================================
-- Silent aim: hooks workspace:Raycast / FindPartOnRay* and, on request, logs remotes.
-- The hook is installed once per executor session; reloads just swap H.impl.
-- ============================================================================
local silentTarget -- { part, pos } for the current frame, or nil
local lastEye = Vector3.zero
local aimBtnHeld = false
local hud = {}

local SILENT_METHODS = {
    Raycast = true,
    FindPartOnRay = true,
    FindPartOnRayWithIgnoreList = true,
    FindPartOnRayWithWhitelist = true,
}

local function nearShooter(origin)
    local radius = CFG.Silent.OriginRadius + (State.Third and CFG.Third.Distance or 0)
    local cam = Workspace.CurrentCamera
    if cam and (origin - cam.CFrame.Position).Magnitude <= radius then
        return true
    end
    return (origin - lastEye).Magnitude <= radius
end

local lastLog = setmetatable({}, { __mode = "k" })
local function describeArg(v)
    local t = typeof(v)
    if t == "Vector3" or t == "CFrame" or t == "number" or t == "string" or t == "boolean" then
        return t .. "=" .. tostring(v)
    end
    if t == "Instance" then
        return "Instance=" .. v.Name .. "(" .. v.ClassName .. ")"
    end
    if t == "table" then
        return "table(" .. tostring(#v) .. ")"
    end
    return t
end

local function logRemote(remote, method, ...)
    local now = os.clock()
    if (lastLog[remote] or 0) + 0.3 > now then return end
    lastLog[remote] = now
    local parts = {}
    for i = 1, select("#", ...) do
        parts[i] = describeArg((select(i, ...)))
    end
    print(("[Aero] remote %s:%s(%s)"):format(remote.Name, method, table.concat(parts, ", ")))
end

local function hookImpl(old, self, ...)
    local method = getnamecallmethod()
    if unloaded or inOwn then
        return old(self, ...)
    end
    if SILENT_METHODS[method] then
        if State.Silent and silentTarget and self == Workspace and not isCaller()
            and math.random(1, 100) <= CFG.Silent.HitChance then
            local target = silentTarget.pos
            if method == "Raycast" then
                local origin, direction = ...
                if typeof(origin) == "Vector3" and typeof(direction) == "Vector3"
                    and direction.Magnitude > 0 and (target - origin).Magnitude > 0.001 and nearShooter(origin) then
                    return old(self, origin, (target - origin).Unit * direction.Magnitude, select(3, ...))
                end
            else
                local ray = ...
                if typeof(ray) == "Ray" and (target - ray.Origin).Magnitude > 0.001 and nearShooter(ray.Origin) then
                    local aimed = Ray.new(ray.Origin, (target - ray.Origin).Unit * ray.Direction.Magnitude)
                    return old(self, aimed, select(2, ...))
                end
            end
        end
    elseif CFG.Silent.LogRemotes and (method == "FireServer" or method == "InvokeServer") and not isCaller() then
        pcall(logRemote, self, method, ...)
    end
    return old(self, ...)
end

local H = genv.AeroHooks
if hookOK and not H then
    H = {}
    genv.AeroHooks = H
    local ok, old = pcall(hookmetamethod, game, "__namecall", wrapC(function(self, ...)
        local impl = H.impl
        if impl then
            return impl(H.old, self, ...)
        end
        return H.old(self, ...)
    end))
    if ok then
        H.old = old
    else
        warn("[Aero] could not hook __namecall: " .. tostring(old))
        genv.AeroHooks = nil
        H = nil
    end
end
if H then
    H.impl = hookImpl
end
local silentAvailable = H ~= nil

-- ============================================================================
-- Per-frame camera work: aim assist, silent-aim target, third-person pull-back.
-- Bound at the last render priority so the game's own camera code has already run.
-- ============================================================================
-- Skin changer: recolours / re-materials your equipped Tool and any viewmodel under
-- the camera. Visual only, on your screen only. Originals are stored and restored.
-- Whether KILLSTREAK keeps its first-person weapon under the camera is UNKNOWN; if
-- nothing changes, inspect Workspace.CurrentCamera in Dex Explorer and tell me the names.
local SKIN_COLORS = {
    Red = Color3.fromRGB(255, 40, 40),
    Blue = Color3.fromRGB(40, 120, 255),
    Gold = Color3.fromRGB(255, 200, 40),
    Purple = Color3.fromRGB(160, 70, 255),
    Green = Color3.fromRGB(40, 220, 100),
    White = Color3.fromRGB(245, 245, 245),
}
local skinOriginal = setmetatable({}, { __mode = "k" }) -- [BasePart] = { Color, Material, Reflectance }
local skinList = {}
local skinTimer = 0

local function collectSkinParts()
    local list = {}
    local function addFrom(root)
        for _, d in ipairs(root:GetDescendants()) do
            if d:IsA("BasePart") then
                list[#list + 1] = d
            end
        end
    end
    local target = CFG.Skin.Target
    local char = LocalPlayer.Character
    if char and target ~= "Viewmodel" then
        for _, child in ipairs(char:GetChildren()) do
            if child:IsA("Tool") then
                addFrom(child)
            end
        end
    end
    local cam = Workspace.CurrentCamera
    if cam and target ~= "Tool" then
        for _, child in ipairs(cam:GetChildren()) do
            if child:IsA("Model") and not child:FindFirstChildOfClass("Humanoid") then
                addFrom(child)
            end
        end
    end
    return list
end

local function restoreSkin()
    for part, o in pairs(skinOriginal) do
        if part.Parent then
            part.Color, part.Material, part.Reflectance = o.Color, o.Material, o.Reflectance
        end
        skinOriginal[part] = nil
    end
    skinList = {}
end

local function updateSkin(dt)
    skinTimer = skinTimer - dt
    if skinTimer <= 0 then
        skinTimer = 0.25
        skinList = collectSkinParts()
    end
    local color = SKIN_COLORS[CFG.Skin.Color] or Color3.fromHSV((os.clock() * 0.3) % 1, 1, 1)
    local material = Enum.Material[CFG.Skin.Material] or Enum.Material.Neon
    for _, part in ipairs(skinList) do
        if part.Parent then
            if not skinOriginal[part] then
                skinOriginal[part] = { Color = part.Color, Material = part.Material, Reflectance = part.Reflectance }
            end
            part.Color = color
            part.Material = material
        end
    end
end

-- Instant prompts: sets the hold time of every ProximityPrompt that appears near you
-- to 0 on your client (originals are stored and restored). This only helps when the
-- server accepts a prompt trigger without enforcing the hold time itself; whether
-- the game's robberies work that way is UNKNOWN until tested.
local ProximityPromptService = game:GetService("ProximityPromptService")
local promptOriginal = setmetatable({}, { __mode = "k" }) -- [ProximityPrompt] = { HoldDuration, RequiresLineOfSight }

local function instantPrompt(prompt)
    if not promptOriginal[prompt] then
        promptOriginal[prompt] = { HoldDuration = prompt.HoldDuration, RequiresLineOfSight = prompt.RequiresLineOfSight }
    end
    prompt.HoldDuration = 0
    prompt.RequiresLineOfSight = false
end

local function restorePrompts()
    for prompt, o in pairs(promptOriginal) do
        if prompt.Parent then
            prompt.HoldDuration, prompt.RequiresLineOfSight = o.HoldDuration, o.RequiresLineOfSight
        end
        promptOriginal[prompt] = nil
    end
end

track(ProximityPromptService.PromptShown:Connect(safe("Prompts", function(prompt)
    if State.Prompts then
        instantPrompt(prompt)
    end
end)))

local appliedPull = 0
local bodyTimer = 0
local UNDO_BIND = "AeroKSUndoPull"
local FRAME_BIND = "AeroKSFrame"

local function undoPull()
    if appliedPull ~= 0 then
        local cam = Workspace.CurrentCamera
        if cam then
            cam.CFrame = cam.CFrame * CFrame.new(0, 0, -appliedPull)
        end
        appliedPull = 0
    end
end

local function aimHeld()
    if CFG.Aim.Trigger == "Auto" then return true end
    if aimBtnHeld then return true end
    if isTouch then return false end
    local key = CFG.Aim.Key
    if key.EnumType == Enum.UserInputType then
        return UserInputService:IsMouseButtonPressed(key)
    end
    return UserInputService:IsKeyDown(key)
end

local function frameUpdate(dt)
    local cam = Workspace.CurrentCamera
    if not cam then return end
    lastEye = cam.CFrame.Position
    local origin = aimOrigin(cam)

    if CFG.Aim.NPCs or CFG.ESP.NPCs then
        npcTick(dt, lastEye)
    elseif #npcList > 0 then
        npcList = {}
    end

    if hud.circle then
        hud.circle.Visible = State.Aim and CFG.Aim.ShowCircle
        hud.circle.Position = UDim2.fromOffset(origin.X, origin.Y)
        hud.circle.Size = UDim2.fromOffset(CFG.Aim.FOVRadius * 2, CFG.Aim.FOVRadius * 2)
    end
    if hud.holdBtn then
        hud.holdBtn.Visible = isTouch and State.Aim and CFG.Aim.Trigger == "Hold"
    end

    silentTarget = nil
    if (State.Aim or State.Silent) and focused and getLive(LocalPlayer) then
        local part, pos = selectTarget(cam, lastEye, origin)
        if part then
            if State.Silent then
                silentTarget = { part = part, pos = pos }
            end
            if State.Aim and aimHeld() and UserInputService:GetFocusedTextBox() == nil then
                if CFG.Aim.Method == "Mouse" then
                    local sp = cam:WorldToViewportPoint(pos)
                    local alpha = CFG.Aim.Snap and 1 or (1 - math.exp(-CFG.Aim.Speed * dt))
                    mousemoverel((sp.X - origin.X) * alpha, (sp.Y - origin.Y) * alpha)
                else
                    local goal = CFrame.lookAt(cam.CFrame.Position, pos)
                    local alpha = CFG.Aim.Snap and 1 or (1 - math.exp(-CFG.Aim.Speed * dt))
                    cam.CFrame = cam.CFrame:Lerp(goal, alpha)
                end
            end
        end
    end

    if State.Third then
        cam.CFrame = cam.CFrame * CFrame.new(0, 0, CFG.Third.Distance)
        appliedPull = CFG.Third.Distance
        if CFG.Third.ShowBody then
            bodyTimer = bodyTimer - dt
            if bodyTimer <= 0 then
                bodyTimer = 0.2
                local char = LocalPlayer.Character
                if char then
                    for _, d in ipairs(char:GetDescendants()) do
                        if d:IsA("BasePart") then
                            d.LocalTransparencyModifier = 0
                        end
                    end
                end
            end
        end
    end

    if State.Skin then
        updateSkin(dt)
    end
end

pcall(function() RunService:UnbindFromRenderStep(UNDO_BIND) end)
pcall(function() RunService:UnbindFromRenderStep(FRAME_BIND) end)
RunService:BindToRenderStep(UNDO_BIND, Enum.RenderPriority.First.Value, safe("UndoPull", undoPull))
RunService:BindToRenderStep(FRAME_BIND, Enum.RenderPriority.Last.Value, safe("Frame", frameUpdate))

-- ============================================================================
-- Speed and anti-aim (both run after physics, on Heartbeat)
-- The fake yaw is what the network layer sends next; the real rotation is
-- restored at the start of the next render step so your own view stays normal.
-- ============================================================================
local speedHum, speedOrig
local function restoreSpeed()
    if speedHum and speedHum.Parent and speedOrig then
        speedHum.WalkSpeed = speedOrig
    end
    speedHum, speedOrig = nil, nil
end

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

track(RunService.Heartbeat:Connect(safe("Movement", function(dt)
    local _, hum, root = getLive(LocalPlayer)

    if State.Speed and hum and root then
        if CFG.Move.Mode == "CFrame" then
            if speedHum then restoreSpeed() end
            local md = hum.MoveDirection
            if md.Magnitude > 0 then
                local extra = math.max(CFG.Move.Value - hum.WalkSpeed, 0)
                root.CFrame = root.CFrame + md.Unit * extra * dt
            end
        else
            if speedHum ~= hum then
                restoreSpeed()
                speedHum, speedOrig = hum, hum.WalkSpeed
            end
            if hum.WalkSpeed ~= CFG.Move.Value then
                hum.WalkSpeed = CFG.Move.Value
            end
        end
    elseif speedHum then
        restoreSpeed()
    end

    if State.AntiAim and root then
        aaRoot = root
        aaRealRot = root.CFrame.Rotation
        local mode = CFG.AntiAim.Mode
        local rot
        if mode == "Spin" then
            aaYaw = (aaYaw + CFG.AntiAim.SpinSpeed * dt) % 360
            rot = CFrame.Angles(0, math.rad(aaYaw), 0)
        elseif mode == "Jitter" then
            aaFlip = not aaFlip
            local a = math.rad(CFG.AntiAim.JitterAngle)
            rot = aaRealRot * CFrame.Angles(0, aaFlip and a or -a, 0)
        elseif mode == "Random" then
            rot = aaRealRot * CFrame.Angles(0, math.rad(math.random(-180, 180)), 0)
        elseif mode == "Backward" then
            rot = aaRealRot * CFrame.Angles(0, math.pi, 0)
        else -- Sideways
            rot = aaRealRot * CFrame.Angles(0, math.rad(90), 0)
        end
        root.CFrame = CFrame.new(root.Position) * rot
    end
end)))

-- ============================================================================
-- Toggles
-- ============================================================================
local refreshMenu = function() end -- replaced once the menu exists

local function toggle(name)
    if name == "Silent" and not State.Silent and not silentAvailable then
        warn("[Aero] silent aim needs hookmetamethod and getnamecallmethod; this executor does not provide them")
        return
    end
    State[name] = not State[name]
    if name == "AntiAim" and not State.AntiAim then
        aaRestore()
    end
    if name == "Skin" and not State.Skin then
        restoreSkin()
    end
    if name == "Prompts" and not State.Prompts then
        restorePrompts()
    end
    print(("[Aero] %s: %s"):format(name, State[name] and "ON" or "OFF"))
    refreshMenu()
end

-- ============================================================================
-- Menu: plain Roblox GUI, touch friendly. Sliders are -/+ buttons (hold to repeat).
-- Every widget reads and writes CFG / State directly, so the menu and the
-- hotkeys always agree; refreshMenu() re-reads everything after any change.
-- ============================================================================
-- ============================================================================
-- Diagnostics: "Scan nearby" lists what is around you so game-specific features can
-- be built from facts: prompts (E / hold), touch zones (circles), NPC humanoids, your
-- tools, the camera's children (first-person models) and the RemoteEvents / Functions
-- in ReplicatedStorage. The report is printed and, if the executor allows, copied.
-- ============================================================================
local function scanNearby()
    local lines = {}
    local function add(text) lines[#lines + 1] = text end
    local cam = Workspace.CurrentCamera
    local _, _, myRoot = getLive(LocalPlayer)
    local center = myRoot and myRoot.Position or (cam and cam.CFrame.Position) or Vector3.zero
    add(("[Aero scan] v%s GameId=%s PlaceId=%s"):format(VERSION, tostring(game.GameId), tostring(game.PlaceId)))
    add("my position: " .. tostring(center))

    local found = { PROMPT = {}, TOUCH = {}, NPC = {} }
    for _, d in ipairs(Workspace:GetDescendants()) do
        local cls = d.ClassName
        if cls == "ProximityPrompt" or cls == "TouchTransmitter" or cls == "Humanoid" then
            local holder = d.Parent
            local pos
            if holder then
                if holder:IsA("BasePart") then
                    pos = holder.Position
                elseif holder:IsA("Attachment") then
                    pos = holder.WorldPosition
                elseif holder:IsA("Model") then
                    pos = holder:GetPivot().Position
                end
            end
            if pos then
                local dist = (pos - center).Magnitude
                if dist <= CFG.NPC.ScanRadius then
                    if cls == "ProximityPrompt" then
                        local list = found.PROMPT
                        list[#list + 1] = { dist, ("PROMPT %dm %s | action=%q object=%q hold=%s distance=%s"):format(
                            math.floor(dist), d:GetFullName(), d.ActionText, d.ObjectText,
                            tostring(d.HoldDuration), tostring(d.MaxActivationDistance)) }
                    elseif cls == "TouchTransmitter" and holder:IsA("BasePart") then
                        local list = found.TOUCH
                        list[#list + 1] = { dist, ("TOUCH %dm %s | size=%s canCollide=%s"):format(
                            math.floor(dist), holder:GetFullName(), tostring(holder.Size), tostring(holder.CanCollide)) }
                    elseif cls == "Humanoid" and holder:IsA("Model")
                        and not Players:GetPlayerFromCharacter(holder) and holder ~= LocalPlayer.Character then
                        local list = found.NPC
                        list[#list + 1] = { dist, ("NPC %dm %s | health=%s/%s"):format(
                            math.floor(dist), holder:GetFullName(), tostring(d.Health), tostring(d.MaxHealth)) }
                    end
                end
            end
        end
    end
    for _, kind in ipairs({ "PROMPT", "TOUCH", "NPC" }) do
        local list = found[kind]
        table.sort(list, function(a, b) return a[1] < b[1] end)
        add(("%s: %d within %d studs (nearest 20 shown)"):format(kind, #list, CFG.NPC.ScanRadius))
        for i = 1, math.min(#list, 20) do
            add("  " .. list[i][2])
        end
    end

    local tools = {}
    local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
    if backpack then
        for _, t in ipairs(backpack:GetChildren()) do
            tools[#tools + 1] = t.Name .. "(" .. t.ClassName .. ")"
        end
    end
    if LocalPlayer.Character then
        for _, t in ipairs(LocalPlayer.Character:GetChildren()) do
            if t:IsA("Tool") then
                tools[#tools + 1] = t.Name .. "(equipped)"
            end
        end
    end
    add("tools: " .. table.concat(tools, ", "))

    local camKids = {}
    if cam then
        for _, c in ipairs(cam:GetChildren()) do
            camKids[#camKids + 1] = c.Name .. "(" .. c.ClassName .. ")"
        end
    end
    add("camera children: " .. table.concat(camKids, ", "))

    local remotes = {}
    for _, d in ipairs(game:GetService("ReplicatedStorage"):GetDescendants()) do
        if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") then
            remotes[#remotes + 1] = d.ClassName .. " " .. d:GetFullName()
        end
    end
    add(("remotes in ReplicatedStorage: %d (first 60 shown)"):format(#remotes))
    for i = 1, math.min(#remotes, 60) do
        add("  " .. remotes[i])
    end

    for _, l in ipairs(lines) do
        print(l)
    end
    if type(setclipboard) == "function" and pcall(setclipboard, table.concat(lines, "\n")) then
        print("[Aero scan] report copied to the clipboard")
    else
        print("[Aero scan] no clipboard access: copy the lines above from the executor console")
    end
end

local COLORS = {
    bg = Color3.fromRGB(16, 16, 22),
    row = Color3.fromRGB(32, 32, 44),
    on = Color3.fromRGB(70, 200, 130),
    off = Color3.fromRGB(70, 70, 88),
    text = Color3.fromRGB(235, 235, 245),
    sub = Color3.fromRGB(150, 150, 172),
    accent = Color3.fromRGB(130, 100, 255),
    accent2 = Color3.fromRGB(80, 170, 255),
    danger = Color3.fromRGB(200, 70, 80),
}
local ROW = 38

local function rounded(obj, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius)
    c.Parent = obj
end

local function gradient(obj, c1, c2, rotation)
    local g = Instance.new("UIGradient")
    g.Color = ColorSequence.new(c1, c2)
    g.Rotation = rotation or 0
    g.Parent = obj
end

local function newLabel(parent, text, size, color, font, alignX)
    local l = Instance.new("TextLabel")
    l.BackgroundTransparency = 1
    l.Text = text
    l.TextSize = size
    l.TextColor3 = color
    l.Font = font or Enum.Font.GothamMedium
    l.TextXAlignment = alignX or Enum.TextXAlignment.Left
    l.Parent = parent
    return l
end

local function buildMenu()
    local gui = Instance.new("ScreenGui")
    gui.Name = "AeroKSMenu"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true -- screen-space coordinates match the viewport the camera uses
    gui.DisplayOrder = 1000
    gui.Parent = guiRoot.Parent

    -- Aim circle at the aim origin (screen centre on a phone).
    local circle = Instance.new("Frame")
    circle.AnchorPoint = Vector2.new(0.5, 0.5)
    circle.BackgroundTransparency = 1
    circle.BorderSizePixel = 0
    circle.Visible = false
    circle.Size = UDim2.fromOffset(CFG.Aim.FOVRadius * 2, CFG.Aim.FOVRadius * 2)
    circle.Position = UDim2.fromScale(0.5, 0.5)
    circle.Parent = gui
    local cc = Instance.new("UICorner")
    cc.CornerRadius = UDim.new(1, 0)
    cc.Parent = circle
    local cs = makeStroke(circle, COLORS.accent2, 2)
    cs.Transparency = 0.15
    hud.circle = circle

    -- On-screen hold-to-aim button (phone, Trigger = Hold).
    local hold = Instance.new("TextButton")
    hold.AnchorPoint = Vector2.new(1, 1)
    hold.Position = UDim2.new(1, -24, 1, -150)
    hold.Size = UDim2.fromOffset(72, 72)
    hold.BackgroundColor3 = COLORS.accent
    hold.TextColor3 = COLORS.text
    hold.Font = Enum.Font.GothamBold
    hold.TextSize = 18
    hold.Text = "AIM"
    hold.Visible = false
    hold.Parent = gui
    rounded(hold, 36)
    gradient(hold, COLORS.accent, COLORS.accent2, 45)
    track(hold.MouseButton1Down:Connect(function() aimBtnHeld = true end))
    track(hold.MouseButton1Up:Connect(function() aimBtnHeld = false end))
    track(hold.MouseLeave:Connect(function() aimBtnHeld = false end))
    track(hold.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
            aimBtnHeld = false
        end
    end))
    hud.holdBtn = hold

    -- Window.
    local window = Instance.new("Frame")
    window.AnchorPoint = Vector2.new(0, 0.5)
    window.Position = UDim2.new(0, 62, 0.5, 0)
    window.Size = UDim2.new(0, 320, 0.92, 0)
    window.BackgroundColor3 = COLORS.bg
    window.BorderSizePixel = 0
    window.Visible = CFG.Start.Menu
    window.Parent = gui
    rounded(window, 12)
    local ws = makeStroke(window, COLORS.accent, 1.5)
    ws.Transparency = 0.35
    hud.window = window

    -- A modal button frees the cursor while the menu is open on PC games that lock the mouse.
    local modal = Instance.new("TextButton")
    modal.Size = UDim2.fromOffset(0, 0)
    modal.BackgroundTransparency = 1
    modal.Text = ""
    modal.Modal = true
    modal.Parent = window

    -- Header.
    local header = Instance.new("Frame")
    header.Size = UDim2.new(1, 0, 0, 42)
    header.BackgroundColor3 = COLORS.accent
    header.BorderSizePixel = 0
    header.Parent = window
    rounded(header, 12)
    gradient(header, COLORS.accent, COLORS.accent2, 0)
    local title = newLabel(header, "AERO", 20, Color3.new(1, 1, 1), Enum.Font.GothamBold)
    title.Position = UDim2.fromOffset(14, 0)
    title.Size = UDim2.new(1, -70, 1, 0)
    local ver = newLabel(header, "v" .. VERSION, 12, Color3.fromRGB(225, 225, 255), Enum.Font.Gotham, Enum.TextXAlignment.Right)
    ver.Position = UDim2.new(0, 0, 0, 0)
    ver.Size = UDim2.new(1, -52, 1, 0)

    local closeBtn = Instance.new("TextButton")
    closeBtn.AnchorPoint = Vector2.new(1, 0.5)
    closeBtn.Position = UDim2.new(1, -8, 0.5, 0)
    closeBtn.Size = UDim2.fromOffset(30, 30)
    closeBtn.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
    closeBtn.BackgroundTransparency = 0.7
    closeBtn.BorderSizePixel = 0
    closeBtn.Text = "X"
    closeBtn.TextColor3 = Color3.new(1, 1, 1)
    closeBtn.Font = Enum.Font.GothamBold
    closeBtn.TextSize = 14
    closeBtn.Parent = header
    rounded(closeBtn, 8)
    track(closeBtn.MouseButton1Click:Connect(function() window.Visible = false end))

    -- Floating button that opens / closes the window (the only menu key on a phone).
    local fab = Instance.new("TextButton")
    fab.AnchorPoint = Vector2.new(0.5, 0)
    fab.Position = UDim2.new(0.68, 0, 0, 14) -- free spot between the avatar icon and the money bar
    fab.Size = UDim2.fromOffset(46, 46)
    fab.BackgroundColor3 = COLORS.accent
    fab.TextColor3 = Color3.new(1, 1, 1)
    fab.Font = Enum.Font.GothamBold
    fab.TextSize = 13
    fab.Text = "AERO"
    fab.Parent = gui
    rounded(fab, 23)
    gradient(fab, COLORS.accent, COLORS.accent2, 45)
    makeStroke(fab, Color3.new(1, 1, 1), 1.5).Transparency = 0.5
    track(fab.MouseButton1Click:Connect(function() window.Visible = not window.Visible end))

    -- Tabs.
    local tabNames = { "ESP", "Aim", "Move", "Visual", "Misc" }
    local tabBar = Instance.new("Frame")
    tabBar.Position = UDim2.fromOffset(8, 48)
    tabBar.Size = UDim2.new(1, -16, 0, 32)
    tabBar.BackgroundTransparency = 1
    tabBar.Parent = window
    local tabLayout = Instance.new("UIListLayout")
    tabLayout.FillDirection = Enum.FillDirection.Horizontal
    tabLayout.Padding = UDim.new(0, 4)
    tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
    tabLayout.Parent = tabBar

    local pages, tabBtns = {}, {}
    local function selectTab(name)
        for n, p in pairs(pages) do
            p.Visible = (n == name)
        end
        for n, b in pairs(tabBtns) do
            b.BackgroundColor3 = (n == name) and COLORS.accent or COLORS.row
            b.TextColor3 = (n == name) and Color3.new(1, 1, 1) or COLORS.sub
        end
    end

    for i, name in ipairs(tabNames) do
        local b = Instance.new("TextButton")
        b.LayoutOrder = i
        b.Size = UDim2.new(1 / #tabNames, -4, 1, 0)
        b.BackgroundColor3 = COLORS.row
        b.BorderSizePixel = 0
        b.Text = name
        b.Font = Enum.Font.GothamBold
        b.TextSize = 13
        b.TextColor3 = COLORS.sub
        b.AutoButtonColor = false
        b.Parent = tabBar
        rounded(b, 8)
        tabBtns[name] = b
        track(b.MouseButton1Click:Connect(function() selectTab(name) end))

        local page = Instance.new("ScrollingFrame")
        page.Position = UDim2.fromOffset(0, 86)
        page.Size = UDim2.new(1, 0, 1, -86)
        page.BackgroundTransparency = 1
        page.BorderSizePixel = 0
        page.ScrollBarThickness = 4
        page.ScrollBarImageColor3 = COLORS.accent
        page.CanvasSize = UDim2.new()
        page.AutomaticCanvasSize = Enum.AutomaticSize.Y
        page.Visible = false
        page.Parent = window
        local layout = Instance.new("UIListLayout")
        layout.Padding = UDim.new(0, 6)
        layout.SortOrder = Enum.SortOrder.LayoutOrder
        layout.Parent = page
        local pad = Instance.new("UIPadding")
        pad.PaddingLeft = UDim.new(0, 8)
        pad.PaddingRight = UDim.new(0, 12)
        pad.PaddingTop = UDim.new(0, 4)
        pad.PaddingBottom = UDim.new(0, 10)
        pad.Parent = page
        pages[name] = page
    end

    local curPage
    local function use(name)
        curPage = pages[name]
    end

    local refreshers = {}

    local function addHeader(text)
        local l = newLabel(curPage, string.upper(text), 12, COLORS.accent2, Enum.Font.GothamBold)
        l.Size = UDim2.new(1, 0, 0, 22)
    end

    local function addNote(text)
        local l = newLabel(curPage, text, 12, COLORS.sub, Enum.Font.Gotham)
        l.Size = UDim2.new(1, 0, 0, 34)
        l.TextWrapped = true
        l.TextYAlignment = Enum.TextYAlignment.Top
    end

    local function rowButton()
        local btn = Instance.new("TextButton")
        btn.Size = UDim2.new(1, 0, 0, ROW)
        btn.BackgroundColor3 = COLORS.row
        btn.BorderSizePixel = 0
        btn.AutoButtonColor = false
        btn.Text = ""
        btn.Parent = curPage
        rounded(btn, 10)
        return btn
    end

    local function addToggle(text, get, set)
        local btn = rowButton()
        local label = newLabel(btn, text, 15, COLORS.text)
        label.Position = UDim2.fromOffset(12, 0)
        label.Size = UDim2.new(1, -70, 1, 0)

        local pill = Instance.new("Frame")
        pill.AnchorPoint = Vector2.new(1, 0.5)
        pill.Position = UDim2.new(1, -10, 0.5, 0)
        pill.Size = UDim2.fromOffset(44, 22)
        pill.BorderSizePixel = 0
        pill.Parent = btn
        rounded(pill, 11)
        local knob = Instance.new("Frame")
        knob.AnchorPoint = Vector2.new(0, 0.5)
        knob.Size = UDim2.fromOffset(16, 16)
        knob.BackgroundColor3 = Color3.new(1, 1, 1)
        knob.BorderSizePixel = 0
        knob.Parent = pill
        rounded(knob, 8)

        local function refresh()
            local on = get()
            pill.BackgroundColor3 = on and COLORS.on or COLORS.off
            knob.Position = on and UDim2.new(1, -19, 0.5, 0) or UDim2.new(0, 3, 0.5, 0)
        end
        track(btn.MouseButton1Click:Connect(function()
            set(not get())
            refresh()
        end))
        refreshers[#refreshers + 1] = refresh
        refresh()
    end

    local function addCycle(text, options, get, set)
        local btn = rowButton()
        local label = newLabel(btn, text, 15, COLORS.text)
        label.Position = UDim2.fromOffset(12, 0)
        label.Size = UDim2.new(0.5, -12, 1, 0)
        local value = newLabel(btn, "", 15, COLORS.accent2, Enum.Font.GothamBold, Enum.TextXAlignment.Right)
        value.Position = UDim2.new(0.5, 0, 0, 0)
        value.Size = UDim2.new(0.5, -12, 1, 0)
        local function nameOf(v)
            return typeof(v) == "EnumItem" and v.Name or tostring(v)
        end
        local function refresh()
            value.Text = nameOf(get()) .. "  >"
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

    local function addStepper(text, min, max, step, get, set)
        local holder = Instance.new("Frame")
        holder.BackgroundColor3 = COLORS.row
        holder.BorderSizePixel = 0
        holder.Size = UDim2.new(1, 0, 0, ROW)
        holder.Parent = curPage
        rounded(holder, 10)

        local label = newLabel(holder, "", 15, COLORS.text, Enum.Font.GothamMedium, Enum.TextXAlignment.Center)
        label.Position = UDim2.fromOffset(44, 0)
        label.Size = UDim2.new(1, -88, 1, 0)

        local function refresh()
            label.Text = ("%s: %g"):format(text, get())
        end
        local function nudge(delta)
            local v = math.clamp(get() + delta * step, min, max)
            set(math.floor(v / step + 0.5) * step)
            refresh()
        end
        local function makeBtn(txt, anchorX, delta)
            local b = Instance.new("TextButton")
            b.AnchorPoint = Vector2.new(anchorX, 0.5)
            b.Position = UDim2.new(anchorX, anchorX == 0 and 4 or -4, 0.5, 0)
            b.Size = UDim2.fromOffset(36, ROW - 8)
            b.BackgroundColor3 = COLORS.off
            b.BorderSizePixel = 0
            b.Text = txt
            b.TextColor3 = COLORS.text
            b.Font = Enum.Font.GothamBold
            b.TextSize = 20
            b.AutoButtonColor = false
            b.Parent = holder
            rounded(b, 8)
            local token
            track(b.MouseButton1Down:Connect(function()
                local mine = {}
                token = mine
                nudge(delta)
                task.spawn(function()
                    task.wait(0.4)
                    while token == mine and not unloaded do
                        nudge(delta)
                        task.wait(0.08)
                    end
                end)
            end))
            track(b.MouseButton1Up:Connect(function() token = nil end))
            track(b.MouseLeave:Connect(function() token = nil end))
        end
        makeBtn("-", 0, -1)
        makeBtn("+", 1, 1)
        refreshers[#refreshers + 1] = refresh
        refresh()
    end

    local function addAction(text, fn)
        local btn = rowButton()
        btn.BackgroundColor3 = COLORS.accent
        local l = newLabel(btn, text, 15, Color3.new(1, 1, 1), Enum.Font.GothamBold, Enum.TextXAlignment.Center)
        l.Size = UDim2.fromScale(1, 1)
        track(btn.MouseButton1Click:Connect(function()
            local ok, err = pcall(fn)
            if not ok then
                warn(("[Aero] %s failed: %s"):format(text, tostring(err)))
            end
        end))
    end

    local function stateToggle(name)
        return function(v)
            if State[name] ~= v then toggle(name) end
        end
    end
    local function espFlag(name)
        return function(v)
            CFG.ESP[name] = v
            flushESP()
        end
    end

    -- ESP tab
    use("ESP")
    addHeader("Wallhack")
    addToggle("ESP", function() return State.ESP end, stateToggle("ESP"))
    addToggle("Chams", function() return CFG.ESP.Chams end, espFlag("Chams"))
    addToggle("Box + health bar", function() return CFG.ESP.Box end, espFlag("Box"))
    addToggle("Name", function() return CFG.ESP.Name end, espFlag("Name"))
    addToggle("Health text", function() return CFG.ESP.Health end, espFlag("Health"))
    addToggle("Distance", function() return CFG.ESP.Distance end, espFlag("Distance"))
    addToggle("Team check", function() return CFG.ESP.TeamCheck end, function(v) CFG.ESP.TeamCheck = v end)
    addToggle("Show NPCs (cashiers)", function() return CFG.ESP.NPCs end, espFlag("NPCs"))

    -- Aim tab
    use("Aim")
    addHeader("Aim assist")
    addToggle("Aim", function() return State.Aim end, stateToggle("Aim"))
    addCycle("Trigger", { "Auto", "Hold" }, function() return CFG.Aim.Trigger end, function(v) CFG.Aim.Trigger = v end)
    addToggle("Snap (instant lock)", function() return CFG.Aim.Snap end, function(v) CFG.Aim.Snap = v end)
    addCycle("Target", { "Distance", "Crosshair" }, function() return CFG.Aim.Priority end, function(v) CFG.Aim.Priority = v end)
    addCycle("Part", { "Head", CFG.Rig.Root }, function() return CFG.Aim.Part end, function(v) CFG.Aim.Part = v end)
    addStepper("Circle size (px)", 30, 600, 10, function() return CFG.Aim.FOVRadius end, function(v) CFG.Aim.FOVRadius = v end)
    addStepper("Smoothing speed", 1, 40, 1, function() return CFG.Aim.Speed end, function(v) CFG.Aim.Speed = v end)
    addStepper("Lead (s)", 0, 0.5, 0.02, function() return CFG.Aim.Predict end, function(v) CFG.Aim.Predict = v end)
    addToggle("Visible check", function() return CFG.Aim.VisibleCheck end, function(v) CFG.Aim.VisibleCheck = v end)
    addToggle("Show circle", function() return CFG.Aim.ShowCircle end, function(v) CFG.Aim.ShowCircle = v end)
    addToggle("Include NPCs", function() return CFG.Aim.NPCs end, function(v) CFG.Aim.NPCs = v end)
    addToggle("Team check", function() return CFG.Aim.TeamCheck end, function(v) CFG.Aim.TeamCheck = v end)
    if not isTouch then
        addCycle("Hold key", { Enum.UserInputType.MouseButton2, Enum.KeyCode.LeftAlt, Enum.KeyCode.E, Enum.KeyCode.Q },
            function() return CFG.Aim.Key end, function(v) CFG.Aim.Key = v end)
        addCycle("Method", hasMouseMoveRel and { "Camera", "Mouse" } or { "Camera" },
            function() return CFG.Aim.Method end, function(v) CFG.Aim.Method = v end)
    end
    addHeader("Silent aim" .. (silentAvailable and "" or " (no hooks)"))
    addToggle("Silent aim", function() return State.Silent end, stateToggle("Silent"))
    addStepper("Hit chance (%)", 0, 100, 5, function() return CFG.Silent.HitChance end, function(v) CFG.Silent.HitChance = v end)
    addToggle("Log remotes (console)", function() return CFG.Silent.LogRemotes end, function(v) CFG.Silent.LogRemotes = v end)

    -- Move tab
    use("Move")
    addHeader("Speed")
    addToggle("Speed", function() return State.Speed end, stateToggle("Speed"))
    addCycle("Speed mode", { "WalkSpeed", "CFrame" }, function() return CFG.Move.Mode end, function(v) CFG.Move.Mode = v end)
    addStepper("Speed value", 16, 150, 4, function() return CFG.Move.Value end, function(v) CFG.Move.Value = v end)
    addHeader("Interaction")
    addToggle("Instant prompts (E / hold)", function() return State.Prompts end, stateToggle("Prompts"))
    addNote("Sets hold time of prompts to 0 on your side. Works only if the server does not enforce the timer.")
    addHeader("Anti-aim")
    addToggle("Anti-aim", function() return State.AntiAim end, stateToggle("AntiAim"))
    addCycle("Mode", { "Spin", "Jitter", "Random", "Backward", "Sideways" },
        function() return CFG.AntiAim.Mode end, function(v) CFG.AntiAim.Mode = v end)
    addStepper("Spin speed (deg/s)", 60, 1800, 60, function() return CFG.AntiAim.SpinSpeed end, function(v) CFG.AntiAim.SpinSpeed = v end)
    addStepper("Jitter angle (deg)", 15, 180, 15, function() return CFG.AntiAim.JitterAngle end, function(v) CFG.AntiAim.JitterAngle = v end)

    -- Visual tab
    use("Visual")
    addHeader("Camera")
    addToggle("Third person", function() return State.Third end, stateToggle("Third"))
    addStepper("Distance (studs)", 2, 120, 2, function() return CFG.Third.Distance end, function(v) CFG.Third.Distance = v end)
    addToggle("Show my body", function() return CFG.Third.ShowBody end, function(v) CFG.Third.ShowBody = v end)
    addHeader("Skin changer (local)")
    addToggle("Skin", function() return State.Skin end, stateToggle("Skin"))
    addCycle("Color", { "Red", "Blue", "Gold", "Purple", "Green", "White", "Rainbow" },
        function() return CFG.Skin.Color end, function(v) CFG.Skin.Color = v end)
    addCycle("Material", { "Neon", "ForceField", "Glass", "Metal", "SmoothPlastic", "Plastic" },
        function() return CFG.Skin.Material end, function(v) CFG.Skin.Material = v end)
    addCycle("Apply to", { "Both", "Tool", "Viewmodel" }, function() return CFG.Skin.Target end, function(v) CFG.Skin.Target = v end)
    addNote("Visual only: recolours your own weapon on your screen. Other players see nothing.")

    -- Misc tab
    use("Misc")
    addHeader("Diagnostics")
    addAction("Scan nearby + copy report", scanNearby)
    addNote("Stand next to the cashier, the box pallet or the shelf circle, tap, then paste the report into the chat.")
    addHeader("Script")
    local unloadBtn = rowButton()
    unloadBtn.BackgroundColor3 = COLORS.danger
    local ul = newLabel(unloadBtn, "Unload script", 15, Color3.new(1, 1, 1), Enum.Font.GothamBold, Enum.TextXAlignment.Center)
    ul.Size = UDim2.fromScale(1, 1)
    track(unloadBtn.MouseButton1Click:Connect(function() Unload() end))
    addNote("PC hotkeys: RightShift menu, F1 ESP, F2 aim, F3 anti-aim, F4 silent, F6 speed, F7 third person, Delete unload.")

    selectTab("ESP")

    refreshMenu = function()
        for _, r in ipairs(refreshers) do r() end
    end
    return gui
end

local menuGui
do
    local ok, result = pcall(buildMenu)
    if ok then
        menuGui = result
    else
        warn("[Aero] menu failed to build: " .. tostring(result) .. " (hotkeys still work)")
    end
end

-- ============================================================================
-- Input (PC hotkeys), focus, unload
-- ============================================================================
track(UserInputService.WindowFocused:Connect(function() focused = true end))
track(UserInputService.WindowFocusReleased:Connect(function()
    focused = false
    aimBtnHeld = false
end))

local STATE_HOTKEYS = { "ESP", "Aim", "AntiAim", "Silent", "Speed", "Third" }
track(UserInputService.InputBegan:Connect(function(input, processed)
    if processed then return end
    local k = input.KeyCode
    local hk = CFG.Hotkeys
    for _, name in ipairs(STATE_HOTKEYS) do
        if k == hk[name] then
            toggle(name)
            return
        end
    end
    if k == hk.Menu then
        if hud.window then
            hud.window.Visible = not hud.window.Visible
        end
    elseif k == hk.Unload then
        Unload()
    end
end))

Unload = function()
    if unloaded then return end
    unloaded = true
    State.ESP, State.Aim, State.Silent, State.Speed, State.AntiAim, State.Third, State.Skin, State.Prompts =
        false, false, false, false, false, false, false, false
    silentTarget = nil

    if H and H.impl == hookImpl then
        H.impl = nil -- the metamethod hook stays installed but passes every call straight through
    end
    pcall(function() RunService:UnbindFromRenderStep(FRAME_BIND) end)
    pcall(function() RunService:UnbindFromRenderStep(UNDO_BIND) end)
    pcall(function() RunService:UnbindFromRenderStep(AA_BIND) end)
    undoPull()
    aaRestore()
    restoreSpeed()
    restoreSkin()
    restorePrompts()

    for plr, e in pairs(entries) do
        destroyEntry(e)
        entries[plr] = nil
    end
    for _, c in ipairs(conns) do
        c:Disconnect()
    end
    table.clear(conns)
    if menuGui then menuGui:Destroy() end
    guiRoot:Destroy()
    genv.AeroKillstreak = nil
    print("[Aero] unloaded")
end

genv.AeroKillstreak = { Version = VERSION, Unload = Unload, Config = CFG, State = State }
print("[Aero] v" .. VERSION .. " loaded. Tap the AERO button for the menu."
    .. (isTouch and "" or " PC: RightShift menu, F1 ESP, F2 aim, F3 anti-aim, F4 silent, F6 speed, F7 third person, Delete unload."))
