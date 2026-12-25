--[[
    Aero Universal (Roblox): ESP, chams, aim assist, silent aim, trigger bot, speed, air
    movement, anti-aim, third person, FOV, fullbright, skin changer, config.
    Single-file client script for a Luau executor. Built for phones (touch) and PC.

    Open the menu with the round "AERO" button at the top (PC: RightShift too).
    PC hotkeys are listed in CFG.Hotkeys. Nothing here needs the Drawing library.

    How it stays universal (and what is NOT known about any given game):
      * The game name is read with MarketplaceService:GetProductInfo and mapped to a
        preset (Shooter / TowerDefense / Generic). The keyword lists are a guess, not
        measured data; Misc > Mode lets you force a preset. No PlaceIds are hard-coded.
      * Rig names (HumanoidRootPart / Head) are the standard Roblox layout. Models with
        another layout fall back to PrimaryPart / the first BasePart; without a
        Humanoid, health is unknown.
      * Teams: Player.Team, else the attributes "Team" / "TeamId" on the player or its
        character (attribute names are a guess). If neither exists everyone is an enemy.
      * Silent aim can redirect three channels: workspace raycasts, Camera
        ScreenPointToRay / ViewportPointToRay, and Mouse.Hit / Mouse.Target. Which one a
        given gun uses is UNKNOWN until measured: Aim > "Learn shots" counts which
        channel moves when you fire and reports RemoteEvents that fire with a position.
        Guns that send the aim point through a RemoteEvent are NOT redirected.
      * Tower defense: mobs are found by Humanoid (map-wide) or by a folder you detect
        with "Detect mob folder" (moving Models are measured, nothing is guessed).
        Placing / upgrading towers needs the game's remotes and is NOT automated.
      * Dead check: Humanoid health / Dead state, a Humanoid that vanished, the attributes
        Dead / IsDead / Downed / Knocked (names are a guess), or a character outside the
        Workspace. ESP, aim and silent aim skip anyone who is dead.
      * Anti-aim: the fake pose is written after physics and undone before the next render,
        so only the replicated pose changes; a ghost box shows it on your screen. Whether a
        game's hit detection follows that pose is UNKNOWN per game and untested.
      * Extras (jump power, gravity, item ESP, no explosion, no ads, tool values) only change
        your own client. Tool values edits numeric attributes / NumberValues named like
        ammo / cooldown / delay / reload / spread / recoil on the tool you hold; it helps only
        when the game reads those values on the client, a server-side counter ignores it.
        "Scan tool values" lists what a given gun really has.
      * CFG.ExpectedGameId is unset (nil); the script prints game.GameId / PlaceId.
]]

local VERSION = "2.0.1"

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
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

    Rig = { Root = "HumanoidRootPart", Head = "Head" }, -- standard layout; other models fall back to PrimaryPart

    Game = { Mode = "Auto" }, -- "Auto" (preset from the game name), "Shooter", "TowerDefense", "Generic"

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

    Start = { ESP = true, Aim = false, Silent = false, Speed = false, AntiAim = false, Third = false, Skin = false, Prompts = false, Menu = true,
        Trigger = false, Bhop = false, AirSpeed = false, AirJump = false, NoClip = false, EdgeJump = false, Fov = false, Aspect = false, Fullbright = false, ViewModel = false,
        Jump = false, Gravity = false, Items = false, NoExplosion = false, NoAds = false, ToolMods = false },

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
        Style = "Corners",     -- "Corners" or "Box"
        VisColors = true,      -- VisibleColor while you have line of sight, Color while hidden
        VisibleColor = Color3.fromRGB(70, 255, 140),
        Rainbow = false,       -- RGB cycling colour for everything ESP draws
        Tracers = false,       -- line from the bottom centre of the screen to each target
        Skeleton = true,       -- bone lines + head ring (R15 and R6 rigs)
        FillAlpha = 0.72,      -- Chams fill transparency; 1 = outline only (glow look)
        Preset = "Custom",     -- Glow / Box / Skeleton / All sets the flags above in one tap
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

    Circle = {                 -- the aim circle
        Color = "Blue",        -- Blue, Purple, Red, Green, White, Gold
        RGB = false,           -- rotating rainbow ring
        Speed = 0.4,           -- rainbow cycles per second
        Thickness = 2,
        Dot = true,            -- centre dot
    },

    Jump = { Power = 100 },    -- UNCALIBRATED, Humanoid.JumpPower (default 50)
    Gravity = { Value = 100 }, -- studs/s^2, Roblox default is 196.2
    Items = { Kind = "Both", MaxDistance = 250, Max = 30 }, -- Tools, Prompts or Both

    Menu = { RGB = false, Scale = 1, Opacity = 0.04 }, -- RGB accent, window scale (phone), window transparency

    Silent = {
        HitChance = 100,       -- percent of shots that get redirected
        OriginRadius = 25,     -- only rays that start this close to the camera count as "your shots"
        LogRemotes = false,    -- print the arguments of FireServer / InvokeServer calls made by the game
        Raycast = true,        -- redirect workspace:Raycast / FindPartOnRay* (most hitscan guns)
        ScreenRay = false,     -- redirect Camera:ScreenPointToRay / ViewportPointToRay (can also affect clicks)
        MouseHit = false,      -- redirect Mouse.Hit / Mouse.Target (old-style guns); installs an __index hook
        Wide = true,           -- Bullet 360: any visible enemy in any direction, the camera and circle do not matter
        WideVisible = true,    -- 360 only picks targets you have line of sight to (from your head)
        Sticky = true,         -- keep the current target while it stays valid instead of flipping between enemies
        HitPart = "Aim",       -- Aim (the Part setting), Head, Body or Random (changes every shot)
        Marker = true,         -- ring + name on the current silent target
        PauseAim = true,       -- while Silent is on the camera aim stays still: only the bullets are redirected
    },

    Move = {
        Mode = "WalkSpeed",    -- "WalkSpeed" sets Humanoid.WalkSpeed; "CFrame" moves the character along MoveDirection
        Value = 32,            -- UNCALIBRATED, studs per second
    },

    AntiAim = {
        Mode = "Spin",         -- Spin, Tornado, Hybrid, Desync, Lay, Jitter, Random, Backward, Sideways
        SpinSpeed = 1500,      -- UNCALIBRATED, degrees per second
        SpinDir = "Left",      -- Left, Right, Flip (reverses every 0.4 s)
        JitterAngle = 120,     -- UNCALIBRATED, degrees either side of the real yaw
        DesyncRange = 3,       -- UNCALIBRATED studs of fake sideways offset (Desync / Hybrid); large values may trip a server check
        Ghost = true,          -- shows a box where the fake pose is
        PauseOnShoot = true,   -- no fake pose for PauseTime seconds after you fire (Tool.Activated or left click)
        PauseTime = 0.35,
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
        MapWide = false,       -- track every non-player Humanoid model in the workspace (tower-defense mobs)
        Folder = "",           -- path below Workspace of a folder whose Model children are mobs (set by "Detect mob folder")
        Max = 40,              -- at most this many NPCs are shown / targeted (the nearest ones)
    },

    Prompts = { Hold = 0.1, Filter = "All" }, -- hold time (s) written to prompts; Filter "All" or "Grab a box" (6-SEVEN stocker)
    Trigger = { Radius = 14, Delay = 0.1 }, -- pixels around the aim origin; seconds between Tool:Activate() calls
    Air = { Speed = 40 },      -- UNCALIBRATED horizontal studs/s while airborne
    Fov = { Value = 100 },     -- camera field of view in degrees
    Aspect = { Value = 0.75 }, -- vertical squash of the picture (1 = normal); can shift where shots go
    Visual = { Brightness = 2 },
    ViewModel = { X = 0, Y = 0, Z = 0 }, -- studs; moves models that live under the camera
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
    Trigger = CFG.Start.Trigger,
    Bhop = CFG.Start.Bhop,
    AirSpeed = CFG.Start.AirSpeed,
    AirJump = CFG.Start.AirJump,
    NoClip = CFG.Start.NoClip,
    EdgeJump = CFG.Start.EdgeJump,
    Fov = CFG.Start.Fov,
    Aspect = CFG.Start.Aspect,
    Fullbright = CFG.Start.Fullbright,
    ViewModel = CFG.Start.ViewModel,
    Jump = CFG.Start.Jump,
    Gravity = CFG.Start.Gravity,
    Items = CFG.Start.Items,
    NoExplosion = CFG.Start.NoExplosion,
    NoAds = CFG.Start.NoAds,
    ToolMods = CFG.Start.ToolMods,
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
local function toast(text, color)
    pcall(function()
        local parent = guiRoot.Parent
        local old = parent:FindFirstChild("AeroKSToast")
        if old then old:Destroy() end
        local g = Instance.new("ScreenGui")
        g.Name = "AeroKSToast"
        g.ResetOnSpawn = false
        g.IgnoreGuiInset = true
        g.DisplayOrder = 2000
        g.Parent = parent
        local l = Instance.new("TextLabel")
        l.AnchorPoint = Vector2.new(0.5, 0)
        l.Position = UDim2.new(0.5, 0, 0, 70)
        l.Size = UDim2.new(0.8, 0, 0, 0)
        l.AutomaticSize = Enum.AutomaticSize.Y
        l.BackgroundColor3 = color or Color3.fromRGB(150, 40, 50)
        l.BackgroundTransparency = 0.12
        l.TextColor3 = Color3.new(1, 1, 1)
        l.Font = Enum.Font.GothamBold
        l.TextSize = 14
        l.TextWrapped = true
        l.Text = text
        l.Parent = g
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, 8)
        c.Parent = l
        local p = Instance.new("UIPadding")
        p.PaddingTop, p.PaddingBottom = UDim.new(0, 8), UDim.new(0, 8)
        p.PaddingLeft, p.PaddingRight = UDim.new(0, 10), UDim.new(0, 10)
        p.Parent = l
        task.delay(9, function() g:Destroy() end)
    end)
end

local reported = {}
local function safe(name, fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok and not reported[name] then
            reported[name] = true
            local msg = ("[Aero] %s failed: %s"):format(name, tostring(err))
            warn(msg)
            toast(string.sub(msg, 1, 220)) -- visible on a phone without the console
        end
    end
end

-- ============================================================================
-- Shared helpers
-- ============================================================================
local hadHum = setmetatable({}, { __mode = "k" }) -- characters that had a Humanoid once
local DEAD_ATTRS = { "Dead", "IsDead", "Downed", "Knocked" } -- guessed names used by custom health systems

local function getLiveChar(char)
    if not char or not char:IsDescendantOf(Workspace) then return nil end
    local hum = char:FindFirstChildOfClass("Humanoid") -- nil in games with custom characters: health is then unknown
    if hum then
        hadHum[char] = true
        local hp = hum.Health
        if hp <= 0 or hp ~= hp or hum:GetState() == Enum.HumanoidStateType.Dead then
            return nil
        end
    elseif hadHum[char] then
        return nil -- the game removed the Humanoid: the character is dead / ragdolled away
    end
    for _, a in ipairs(DEAD_ATTRS) do
        if char:GetAttribute(a) == true then
            return nil
        end
    end
    local root = char:FindFirstChild(CFG.Rig.Root) or char.PrimaryPart or char:FindFirstChild(CFG.Rig.Head)
        or char:FindFirstChildWhichIsA("BasePart")
    if not root or not root:IsA("BasePart") then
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

-- Team of a player: Player.Team, else an attribute many custom team systems use.
-- The attribute names are a guess; with neither present everyone counts as an enemy.
local function teamOf(plr)
    if plr.Team then
        return plr.Team
    end
    local a = plr:GetAttribute("Team")
    if a == nil then a = plr:GetAttribute("TeamId") end
    if a == nil and plr.Character then
        a = plr.Character:GetAttribute("Team")
    end
    return a
end

local function isEnemy(plr, useTeam)
    if not useTeam then return true end
    local mine, theirs = teamOf(LocalPlayer), teamOf(plr)
    if mine == nil or theirs == nil then return true end
    return mine ~= theirs
end

-- ============================================================================
-- NPCs: Humanoid models that are not players (cashiers, guards, tower-defense mobs).
-- Three sources, refreshed twice a second: a spatial query around you (default), every
-- Humanoid model in the map (MapWide, event driven), and a detected mob folder.
-- ============================================================================
local npcList = {}
local npcTimer = 0
local npcParams = OverlapParams.new()
npcParams.FilterType = Enum.RaycastFilterType.Exclude
npcParams.MaxParts = 1500

-- Map-wide mode: every Humanoid model in the workspace, kept current by events (one
-- GetDescendants pass when it is switched on, then DescendantAdded / Removing).
local mapSet = {}
local mapConns = {}
local mapWideOn = false

local function mapAdd(d)
    if d.ClassName == "Humanoid" then
        local model = d.Parent
        if model and model:IsA("Model") and not Players:GetPlayerFromCharacter(model) then
            mapSet[model] = true
        end
    end
end

local function setMapWide(on)
    if on == mapWideOn then return end
    mapWideOn = on
    for _, c in ipairs(mapConns) do
        c:Disconnect()
    end
    table.clear(mapConns)
    table.clear(mapSet)
    if on then
        for _, d in ipairs(Workspace:GetDescendants()) do
            mapAdd(d)
        end
        mapConns[1] = Workspace.DescendantAdded:Connect(safe("MapAdd", mapAdd))
        mapConns[2] = Workspace.DescendantRemoving:Connect(function(d)
            if d.ClassName == "Humanoid" and d.Parent then
                mapSet[d.Parent] = nil
            end
        end)
    end
end

-- "Enemies" or "Map.Enemies": names below Workspace, one FindFirstChild per segment.
local function resolvePath(path)
    local cur = Workspace
    for seg in string.gmatch(path, "[^%.]+") do
        cur = cur:FindFirstChild(seg)
        if not cur then return nil end
    end
    return cur
end

local function refreshNPCs(center)
    local mine = LocalPlayer.Character
    local found, seen = {}, {}
    local function add(model)
        if model ~= mine and not seen[model] then
            seen[model] = true
            found[#found + 1] = model
        end
    end

    if CFG.NPC.MapWide then
        for model in pairs(mapSet) do
            if model.Parent and model:IsDescendantOf(Workspace) then
                add(model)
            else
                mapSet[model] = nil
            end
        end
    else
        local ignore = { guiRoot }
        if mine then
            ignore[#ignore + 1] = mine
        end
        npcParams.FilterDescendantsInstances = ignore
        for _, part in ipairs(Workspace:GetPartBoundsInRadius(center, CFG.NPC.Radius, npcParams)) do
            local model = part:FindFirstAncestorOfClass("Model")
            if model and not seen[model]
                and model:FindFirstChildOfClass("Humanoid") and not Players:GetPlayerFromCharacter(model) then
                add(model)
            end
        end
    end

    if CFG.NPC.Folder ~= "" then
        local folder = resolvePath(CFG.NPC.Folder)
        if folder then
            for _, child in ipairs(folder:GetChildren()) do
                if child:IsA("Model") and not Players:GetPlayerFromCharacter(child) then
                    add(child)
                end
            end
        end
    end

    if #found > CFG.NPC.Max then -- keep the nearest ones
        local scored = {}
        for i, model in ipairs(found) do
            scored[i] = { model, (model:GetPivot().Position - center).Magnitude }
        end
        table.sort(scored, function(a, b) return a[2] < b[2] end)
        found = {}
        for i = 1, CFG.NPC.Max do
            found[i] = scored[i][1]
        end
    end
    npcList = found
end

local function npcTick(dt, center)
    setMapWide(CFG.NPC.MapWide)
    npcTimer = npcTimer - dt
    if npcTimer <= 0 then
        npcTimer = 0.5
        refreshNPCs(center)
    end
end

-- ============================================================================
-- ESP (Highlight + BillboardGui only, works without the Drawing library)
-- ============================================================================
local entries = {} -- [Player or Model] = entry
local isVisible -- defined in the targeting section below
local overlay -- ScreenGui for tracers, created on first use

local function getOverlay()
    if overlay and overlay.Parent then return overlay end
    overlay = Instance.new("ScreenGui")
    overlay.Name = "AeroKSOverlay"
    overlay.ResetOnSpawn = false
    overlay.IgnoreGuiInset = true
    overlay.DisplayOrder = 998
    overlay.Parent = guiRoot.Parent
    return overlay
end

local function makeStroke(parent, color, thickness)
    local s = Instance.new("UIStroke")
    s.Color = color
    s.Thickness = thickness
    s.Parent = parent
    return s
end

local function roundObj(obj, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius)
    c.Parent = obj
end

local function esc(s)
    return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function hex(c)
    return ("#%02X%02X%02X"):format(math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
end

-- Four L-shaped corners instead of a full rectangle.
local function addCorners(frame, list)
    for _, ax in ipairs({ 0, 1 }) do
        for _, ay in ipairs({ 0, 1 }) do
            for k = 1, 2 do
                local f = Instance.new("Frame")
                f.AnchorPoint = Vector2.new(ax, ay)
                f.Position = UDim2.fromScale(ax, ay)
                f.Size = k == 1 and UDim2.new(0.3, 0, 0, 2) or UDim2.new(0, 2, 0.22, 0)
                f.BorderSizePixel = 0
                f.Parent = frame
                list[#list + 1] = f
            end
        end
    end
end

local BONES = {
    R15 = { { "Head", "UpperTorso" }, { "UpperTorso", "LowerTorso" },
        { "UpperTorso", "LeftUpperArm" }, { "LeftUpperArm", "LeftLowerArm" }, { "LeftLowerArm", "LeftHand" },
        { "UpperTorso", "RightUpperArm" }, { "RightUpperArm", "RightLowerArm" }, { "RightLowerArm", "RightHand" },
        { "LowerTorso", "LeftUpperLeg" }, { "LeftUpperLeg", "LeftLowerLeg" }, { "LeftLowerLeg", "LeftFoot" },
        { "LowerTorso", "RightUpperLeg" }, { "RightUpperLeg", "RightLowerLeg" }, { "RightLowerLeg", "RightFoot" } },
    R6 = { { "Head", "Torso" }, { "Torso", "Left Arm" }, { "Torso", "Right Arm" }, { "Torso", "Left Leg" }, { "Torso", "Right Leg" } },
}

local function drawLine(f, from, to, thickness)
    local d = to - from
    f.Position = UDim2.fromOffset((from.X + to.X) / 2, (from.Y + to.Y) / 2)
    f.Size = UDim2.fromOffset(d.Magnitude, thickness)
    f.Rotation = math.deg(math.atan2(d.Y, d.X))
    f.Visible = true
end

local function createEntry(key, char, root, name)
    local isPlayer = key:IsA("Player")
    local color = isPlayer and CFG.ESP.Color or Color3.fromRGB(255, 210, 60)
    local e = { key = key, char = char, root = root, name = name, isPlayer = isPlayer, strokes = {}, fills = {} }

    if CFG.ESP.Chams then
        local h = Instance.new("Highlight")
        h.Adornee = char
        h.FillColor = color
        h.FillTransparency = CFG.ESP.FillAlpha or 0.72
        h.OutlineColor = color:Lerp(Color3.new(1, 1, 1), 0.4)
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
        if CFG.ESP.Style == "Box" then
            frame.BackgroundColor3 = color
            frame.BackgroundTransparency = 0.9 -- soft tinted fill inside the box
            e.fills[#e.fills + 1] = frame
            e.strokes[#e.strokes + 1] = makeStroke(frame, color, 2)
        else
            addCorners(frame, e.fills)
        end

        local barBg = Instance.new("Frame")
        barBg.BackgroundColor3 = Color3.fromRGB(10, 10, 14)
        barBg.BackgroundTransparency = 0.2
        barBg.BorderSizePixel = 0
        barBg.Position = UDim2.new(0, -8, 0, 0)
        barBg.Size = UDim2.new(0, 4, 1, 0)
        barBg.Visible = false
        barBg.Parent = frame
        roundObj(barBg, 2)
        makeStroke(barBg, Color3.new(0, 0, 0), 1).Transparency = 0.3
        local fill = Instance.new("Frame")
        fill.BackgroundColor3 = Color3.fromRGB(0, 255, 0)
        fill.BorderSizePixel = 0
        fill.AnchorPoint = Vector2.new(0, 1)
        fill.Position = UDim2.fromScale(0, 1)
        fill.Size = UDim2.fromScale(1, 1)
        fill.Parent = barBg
        roundObj(fill, 2)

        gui.Parent = guiRoot
        e.boxGui, e.barBg, e.barFill = gui, barBg, fill
    end

    if CFG.ESP.Name or CFG.ESP.Health or CFG.ESP.Distance then
        local gui = Instance.new("BillboardGui")
        gui.Adornee = root
        gui.AlwaysOnTop = true
        gui.Size = UDim2.fromOffset(280, 70)
        gui.StudsOffsetWorldSpace = Vector3.new(0, 3.6, 0)
        gui.MaxDistance = CFG.ESP.MaxDistance
        local label = Instance.new("TextLabel")
        label.AnchorPoint = Vector2.new(0.5, 1)
        label.Position = UDim2.fromScale(0.5, 1)
        label.Size = UDim2.new(0, 0, 0, 0)
        label.AutomaticSize = Enum.AutomaticSize.XY
        label.BackgroundColor3 = Color3.fromRGB(12, 12, 18)
        label.BackgroundTransparency = 0.3
        label.BorderSizePixel = 0
        label.RichText = true
        label.TextColor3 = Color3.new(1, 1, 1)
        label.Font = Enum.Font.GothamMedium
        label.TextSize = 14
        label.Text = ""
        label.Parent = gui
        roundObj(label, 6)
        local pad = Instance.new("UIPadding")
        pad.PaddingTop, pad.PaddingBottom = UDim.new(0, 3), UDim.new(0, 3)
        pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 7), UDim.new(0, 7)
        pad.Parent = label
        local st = makeStroke(label, color, 1)
        st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        st.Transparency = 0.35
        e.strokes[#e.strokes + 1] = st
        gui.Parent = guiRoot
        e.labelGui, e.label = gui, label
    end

    if CFG.ESP.Tracers then
        local t = Instance.new("Frame")
        t.AnchorPoint = Vector2.new(0.5, 0.5)
        t.BorderSizePixel = 0
        t.BackgroundColor3 = color
        t.BackgroundTransparency = 0
        t.Size = UDim2.fromOffset(0, 1.5)
        local tg = Instance.new("UIGradient") -- fades out towards you, solid at the target
        tg.Transparency = NumberSequence.new(0.9, 0.05)
        tg.Parent = t
        t.Visible = false
        t.Parent = getOverlay()
        e.tracer = t
        e.fills[#e.fills + 1] = t
    end

    if CFG.ESP.Skeleton then
        e.bones = {}
        local list = char:FindFirstChild("UpperTorso") and BONES.R15 or BONES.R6
        for _, pair in ipairs(list) do
            local f = Instance.new("Frame")
            f.AnchorPoint = Vector2.new(0.5, 0.5)
            f.BorderSizePixel = 0
            f.BackgroundColor3 = color
            f.Size = UDim2.fromOffset(0, 2)
            f.Visible = false
            f.Parent = getOverlay()
            e.bones[#e.bones + 1] = { pair[1], pair[2], f }
            e.fills[#e.fills + 1] = f
        end
        local ring = Instance.new("Frame") -- head ring
        ring.AnchorPoint = Vector2.new(0.5, 0.5)
        ring.BackgroundTransparency = 1
        ring.Size = UDim2.fromOffset(0, 0)
        ring.Visible = false
        ring.Parent = getOverlay()
        roundObj(ring, 1000)
        e.strokes[#e.strokes + 1] = makeStroke(ring, color, 2)
        e.ring = ring
    end

    return e
end

local function destroyEntry(e)
    if e.highlight then e.highlight:Destroy() end
    if e.boxGui then e.boxGui:Destroy() end
    if e.labelGui then e.labelGui:Destroy() end
    if e.tracer then e.tracer:Destroy() end
    if e.bones then
        for _, b in ipairs(e.bones) do b[3]:Destroy() end
    end
    if e.ring then e.ring:Destroy() end
end

local function paintEntry(e, color)
    if e.lastColor == color then return end
    e.lastColor = color
    if e.highlight then
        e.highlight.FillColor = color
        e.highlight.OutlineColor = color:Lerp(Color3.new(1, 1, 1), 0.4)
    end
    for _, s in ipairs(e.strokes) do s.Color = color end
    for _, f in ipairs(e.fills) do f.BackgroundColor3 = color end
end

local function entryColor(e, visible)
    if CFG.ESP.Rainbow then
        return Color3.fromHSV((os.clock() * 0.35) % 1, 0.8, 1)
    end
    if not e.isPlayer then
        return Color3.fromRGB(255, 210, 60)
    end
    if CFG.ESP.VisColors and visible then
        return CFG.ESP.VisibleColor
    end
    return CFG.ESP.Color
end

local function drawEntry(e, hum, dist)
    if e.label then
        local lines = {}
        if CFG.ESP.Name then
            lines[#lines + 1] = "<b>" .. esc(e.name) .. "</b>"
        end
        local info = {}
        if CFG.ESP.Health and hum then
            local frac = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
            local hc = Color3.fromRGB(255, 70, 70):Lerp(Color3.fromRGB(90, 255, 120), frac)
            info[#info + 1] = ('<font color="%s">%d HP</font>'):format(hex(hc), math.floor(hum.Health + 0.5))
        end
        if CFG.ESP.Distance then
            info[#info + 1] = ('<font color="#B4B4C8">%dm</font>'):format(math.floor(dist + 0.5))
        end
        if #info > 0 then
            lines[#lines + 1] = table.concat(info, "  ")
        end
        e.label.Visible = #lines > 0
        e.label.Text = table.concat(lines, "\n")
    end
    if e.barBg then
        if hum and CFG.ESP.Health then
            local frac = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
            e.barFill.Size = UDim2.fromScale(1, frac)
            e.barFill.BackgroundColor3 = Color3.fromRGB(255, 70, 70):Lerp(Color3.fromRGB(70, 255, 110), frac)
            e.barBg.Visible = true
        else
            e.barBg.Visible = false
        end
    end
end

local function showEntry(key, char, hum, root, cam, name)
    local camPos = cam.CFrame.Position
    local dist = (camPos - root.Position).Magnitude
    if dist > CFG.ESP.MaxDistance then
        return false
    end
    local e = entries[key]
    if e and (e.char ~= char or e.root ~= root) then
        destroyEntry(e)
        entries[key] = nil
        e = nil
    end
    if not e then
        e = createEntry(key, char, root, name)
        entries[key] = e
    end
    local now = os.clock()
    if CFG.ESP.VisColors and not CFG.ESP.Rainbow and now - (e.visAt or 0) > 0.12 then
        e.visAt = now
        e.visible = isVisible(camPos, root, char)
    end
    paintEntry(e, entryColor(e, e.visible))
    drawEntry(e, hum, dist)
    if e.tracer then
        local sp = cam:WorldToViewportPoint(root.Position)
        if sp.Z > 0 then
            local vs = cam.ViewportSize
            local from = Vector2.new(vs.X / 2, vs.Y)
            local to = Vector2.new(sp.X, sp.Y)
            local d = to - from
            e.tracer.Position = UDim2.fromOffset((from.X + to.X) / 2, (from.Y + to.Y) / 2)
            e.tracer.Size = UDim2.fromOffset(d.Magnitude, 1.5)
            e.tracer.Rotation = math.deg(math.atan2(d.Y, d.X))
            e.tracer.Visible = true
        else
            e.tracer.Visible = false
        end
    end
    if e.bones then
        for _, b in ipairs(e.bones) do
            local pa, pb = char:FindFirstChild(b[1]), char:FindFirstChild(b[2])
            if pa and pb then
                local a, c = cam:WorldToViewportPoint(pa.Position), cam:WorldToViewportPoint(pb.Position)
                if a.Z > 0 and c.Z > 0 then
                    drawLine(b[3], Vector2.new(a.X, a.Y), Vector2.new(c.X, c.Y), 2)
                else
                    b[3].Visible = false
                end
            else
                b[3].Visible = false
            end
        end
        local head = char:FindFirstChild("Head")
        if head then
            local c = cam:WorldToViewportPoint(head.Position)
            local t = cam:WorldToViewportPoint(head.Position + cam.CFrame.UpVector * (head.Size.Y * 0.5))
            if c.Z > 0 then
                local r = math.max(math.abs(t.Y - c.Y), 3)
                e.ring.Position = UDim2.fromOffset(c.X, c.Y)
                e.ring.Size = UDim2.fromOffset(r * 2, r * 2)
                e.ring.Visible = true
            else
                e.ring.Visible = false
            end
        end
    end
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

function isVisible(origin, part, char)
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

local function selectTarget(cam, eye, origin2d, radius)
    local bestKey, bestPart, bestPos
    local function consider(char, root)
        local part = char:FindFirstChild(CFG.Aim.Part) or root
        local dist = (part.Position - eye).Magnitude
        if dist > CFG.Aim.MaxDistance then return end
        local pos = part.Position + root.AssemblyLinearVelocity * CFG.Aim.Predict
        local sp = cam:WorldToViewportPoint(pos)
        if sp.Z <= 0 then return end
        local px = (Vector2.new(sp.X, sp.Y) - origin2d).Magnitude
        if px > (radius or CFG.Aim.FOVRadius) then return end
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

-- Bullet 360: the nearest (or most central) visible enemy in ANY direction. Line of
-- sight is measured from your head, so the camera direction is irrelevant.
local function selectWide(cam, eye)
    local mine = LocalPlayer.Character
    local head = mine and mine:FindFirstChild(CFG.Rig.Head)
    local from = head and head.Position or eye
    local look = cam.CFrame.LookVector
    local bestKey, bestPart, bestPos
    local function consider(char, root)
        local want = char:FindFirstChild(CFG.Aim.Part) or root
        local delta = want.Position - from
        local dist = delta.Magnitude
        if dist > CFG.Aim.MaxDistance or dist < 0.01 then return end
        local key = dist
        if CFG.Aim.Priority == "Crosshair" then
            key = math.deg(math.acos(math.clamp(look:Dot(delta.Unit), -1, 1)))
        end
        if bestKey ~= nil and key >= bestKey then return end
        local part = want
        if CFG.Silent.WideVisible and not isVisible(from, want, char) then
            part = (want ~= root and isVisible(from, root, char)) and root or nil
            if not part then return end
        end
        bestKey, bestPart = key, part
        bestPos = part.Position + root.AssemblyLinearVelocity * CFG.Aim.Predict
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
local silentTarget -- { part, pos, char, vel } for the current frame, or nil
local stickyTarget

local function mkTarget(part, pos)
    return { part = part, pos = pos, char = part.Parent, vel = part.AssemblyLinearVelocity }
end

-- Point the shot is bent to: the selected part, or Head / Body / a random one of the two.
local function silentPos()
    local t = silentTarget
    local mode = CFG.Silent.HitPart
    if mode ~= "Aim" and t.char and t.char.Parent then
        local head = t.char:FindFirstChild(CFG.Rig.Head)
        local body = t.char:FindFirstChild(CFG.Rig.Root) or t.char.PrimaryPart
        local pick
        if mode == "Head" then
            pick = head
        elseif mode == "Body" then
            pick = body
        else
            pick = (math.random(1, 2) == 1) and head or body
        end
        if pick then
            return pick.Position + (t.vel or Vector3.zero) * CFG.Aim.Predict
        end
    end
    return t.pos
end
local lastEye = Vector3.zero
local lastRoot = Vector3.zero
local aimBtnHeld = false
local hud = {}

local SILENT_METHODS = {
    Raycast = true,
    FindPartOnRay = true,
    FindPartOnRayWithIgnoreList = true,
    FindPartOnRayWithWhitelist = true,
}
local SCREEN_METHODS = {
    ScreenPointToRay = true,
    ViewportPointToRay = true,
}

-- Learn mode (see learnShots): counts which channels the game touches while you fire,
-- first idle (3 s, no shooting) and then shooting (6 s).
local learn = {
    active = false, phase = "idle", found = nil,
    idle = {}, shoot = {}, remIdle = {}, remShoot = {}, remArgs = {},
    status = "Learn: hold a gun, tap 'Learn shots', follow the prompts.",
}

local function learnBump(channel)
    if learn.active then
        local t = learn.phase == "idle" and learn.idle or learn.shoot
        t[channel] = (t[channel] or 0) + 1
    end
end

local function learnRemote(remote, ...)
    local t = learn.phase == "idle" and learn.remIdle or learn.remShoot
    t[remote] = (t[remote] or 0) + 1
    if not learn.remArgs[remote] then
        local parts = {}
        for i = 1, select("#", ...) do
            parts[i] = typeof((select(i, ...)))
        end
        learn.remArgs[remote] = table.concat(parts, ",")
    end
end

local function nearShooter(origin)
    local radius = CFG.Silent.OriginRadius + (State.Third and CFG.Third.Distance or 0)
    local cam = Workspace.CurrentCamera
    if cam and (origin - cam.CFrame.Position).Magnitude <= radius then
        return true
    end
    return (origin - lastEye).Magnitude <= radius or (origin - lastRoot).Magnitude <= radius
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

local function rayOrigin(method, ...)
    if method == "Raycast" then
        local origin = ...
        return typeof(origin) == "Vector3" and origin or nil
    end
    local ray = ...
    return typeof(ray) == "Ray" and ray.Origin or nil
end

local wallParams = RaycastParams.new() -- Wallbang: shots only "see" characters, walls are skipped
wallParams.FilterType = Enum.RaycastFilterType.Include
local wallChars = {}

local function hookImpl(old, self, ...)
    local method = getnamecallmethod()
    if unloaded or inOwn then
        return old(self, ...)
    end
    if SILENT_METHODS[method] then
        if self == Workspace and not isCaller() then
            if learn.active then
                local o = rayOrigin(method, ...)
                if o and nearShooter(o) then
                    learnBump("Raycast")
                end
            end
            local redirect = State.Silent and CFG.Silent.Raycast and silentTarget
                and math.random(1, 100) <= CFG.Silent.HitChance
            local wall = State.Wallbang
            if redirect or wall then
                local target = redirect and silentPos() or nil
                if method == "Raycast" then
                    local origin, direction = ...
                    if typeof(origin) == "Vector3" and typeof(direction) == "Vector3"
                        and direction.Magnitude > 0 and nearShooter(origin) then
                        local dir = direction
                        if target and (target - origin).Magnitude > 0.001 then
                            dir = (target - origin).Unit * direction.Magnitude
                        end
                        local params = wall and wallParams or select(3, ...)
                        return old(self, origin, dir, params)
                    end
                elseif method == "FindPartOnRayWithWhitelist" and wall then
                    local ray = ...
                    if typeof(ray) == "Ray" and nearShooter(ray.Origin) then
                        local r = ray
                        if target and (target - ray.Origin).Magnitude > 0.001 then
                            r = Ray.new(ray.Origin, (target - ray.Origin).Unit * ray.Direction.Magnitude)
                        end
                        return old(self, r, wallChars, select(3, ...))
                    end
                elseif redirect then
                    local ray = ...
                    if typeof(ray) == "Ray" and (target - ray.Origin).Magnitude > 0.001 and nearShooter(ray.Origin) then
                        local aimed = Ray.new(ray.Origin, (target - ray.Origin).Unit * ray.Direction.Magnitude)
                        return old(self, aimed, select(2, ...))
                    end
                end
            end
        end
    elseif SCREEN_METHODS[method] then
        if self == Workspace.CurrentCamera and not isCaller() then
            learnBump("ScreenRay")
            if State.Silent and CFG.Silent.ScreenRay and silentTarget
                and math.random(1, 100) <= CFG.Silent.HitChance then
                local ray = old(self, ...)
                if typeof(ray) == "Ray" and (silentPos() - ray.Origin).Magnitude > 0.001 then
                    return Ray.new(ray.Origin, (silentPos() - ray.Origin).Unit * ray.Direction.Magnitude)
                end
                return ray
            end
        end
    elseif method == "FireServer" or method == "InvokeServer" then
        if not isCaller() then
            if learn.active then
                pcall(learnRemote, self, ...)
            end
            if CFG.Silent.LogRemotes then
                pcall(logRemote, self, method, ...)
            end
        end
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

-- Mouse.Hit / Mouse.Target channel. An __index hook sees every property read in the
-- game, so it is installed only when asked for (menu toggle or Learn) and does nothing
-- unless one of those is on.
local function indexImpl(old, self, key)
    if unloaded or inOwn then
        return old(self, key)
    end
    local wantSilent = State.Silent and CFG.Silent.MouseHit and silentTarget
    if wantSilent or learn.active then
        if not isCaller() then
            learnBump("MouseHit")
            if wantSilent and math.random(1, 100) <= CFG.Silent.HitChance then
                if key == "Hit" then
                    return CFrame.new(silentPos())
                end
                return silentTarget.part
            end
        end
    end
    return old(self, key)
end

local indexTried = false
local function ensureIndexHook()
    if not hookOK then
        return nil
    end
    local I = genv.AeroIndexHook
    if not I then
        I = {}
        I.mouse = LocalPlayer:GetMouse()
        local ok, old = pcall(hookmetamethod, game, "__index", wrapC(function(self, key)
            local impl = I.impl
            if impl and (key == "Hit" or key == "Target") and self == I.mouse then
                return impl(I.old, self, key)
            end
            return I.old(self, key)
        end))
        if not ok then
            warn("[Aero] could not hook __index: " .. tostring(old))
            return nil
        end
        I.old = old
        genv.AeroIndexHook = I
    end
    I.impl = indexImpl
    return I
end

-- ============================================================================
-- Per-frame camera work: aim assist, silent-aim target, third-person pull-back.
-- Bound at the last render priority so the game's own camera code has already run.
-- ============================================================================
-- Skin changer: recolours / re-materials your equipped Tool and any viewmodel under
-- the camera. Visual only, on your screen only. Originals are stored and restored.
-- Whether a game keeps its first-person weapon under the camera is UNKNOWN; if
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
    local f = CFG.Prompts.Filter
    if f ~= "All" and not string.find(string.lower(prompt.ActionText), string.lower(f), 1, true) then
        return -- the filter is a text match on the prompt's action text
    end
    if not promptOriginal[prompt] then
        promptOriginal[prompt] = { HoldDuration = prompt.HoldDuration, RequiresLineOfSight = prompt.RequiresLineOfSight }
    end
    prompt.HoldDuration = CFG.Prompts.Hold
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
local appliedAspect = nil
local vmApplied = {} -- [Model] = CFrame offset applied this frame
local bodyTimer = 0
local lastShot = 0
local fovOrig = nil

-- Moves the first-person models under the camera. Undone at the start of the next
-- frame (see undoPull) so the game's own updates never accumulate the offset.
local function applyViewModel(cam)
    local off = CFrame.new(CFG.ViewModel.X, CFG.ViewModel.Y, CFG.ViewModel.Z)
    for _, m in ipairs(cam:GetChildren()) do
        if m:IsA("Model") and not m:FindFirstChildOfClass("Humanoid") then
            m:PivotTo(m:GetPivot() * off)
            vmApplied[m] = off
        end
    end
end
local UNDO_BIND = "AeroKSUndoPull"
local FRAME_BIND = "AeroKSFrame"

local function undoPull()
    if appliedAspect then
        local cam = Workspace.CurrentCamera
        if cam then
            cam.CFrame = cam.CFrame * CFrame.new(0, 0, 0, 1, 0, 0, 0, 1 / appliedAspect, 0, 0, 0, 1)
        end
        appliedAspect = nil
    end
    for m, off in pairs(vmApplied) do
        if m.Parent then
            m:PivotTo(m:GetPivot() * off:Inverse())
        end
        vmApplied[m] = nil
    end
    if appliedPull ~= 0 then
        local cam = Workspace.CurrentCamera
        if cam then
            cam.CFrame = cam.CFrame * CFrame.new(0, 0, -appliedPull)
        end
        appliedPull = 0
    end
end

local CIRCLE_COLORS = {
    Blue = Color3.fromRGB(80, 170, 255),
    Purple = Color3.fromRGB(150, 110, 255),
    Red = Color3.fromRGB(255, 70, 70),
    Green = Color3.fromRGB(70, 255, 140),
    White = Color3.fromRGB(255, 255, 255),
    Gold = Color3.fromRGB(255, 200, 60),
}
local CIRCLE_NAMES = { "Blue", "Purple", "Red", "Green", "White", "Gold" }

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
    else
        if #npcList > 0 then
            npcList = {}
        end
        setMapWide(false)
    end
    if CFG.Silent.MouseHit and not indexTried then
        indexTried = true
        ensureIndexHook()
    end

    if hud.holdBtn then
        hud.holdBtn.Visible = isTouch and State.Aim and CFG.Aim.Trigger == "Hold"
    end

    local meChar, _, meRoot = getLive(LocalPlayer)
    if meRoot then
        lastRoot = meRoot.Position
    end
    local pauseAim = State.Silent and CFG.Silent.PauseAim -- Silent on: the camera stays still
    local wide = State.Silent and CFG.Silent.Wide
    local locked = false

    silentTarget = nil
    if (State.Aim or State.Silent) and focused and meChar then
        if wide then
            local part, pos = selectWide(cam, lastEye)
            if part then
                silentTarget = mkTarget(part, pos)
                locked = true
            end
        end
        if (State.Silent and not wide) or (State.Aim and not pauseAim) then
            local part, pos = selectTarget(cam, lastEye, origin)
            if part then
                locked = true
                if State.Silent and not wide then
                    silentTarget = mkTarget(part, pos)
                end
                if State.Aim and not pauseAim and aimHeld() and UserInputService:GetFocusedTextBox() == nil then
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
    end

    if State.Silent and CFG.Silent.Sticky then
        local old = stickyTarget
        if silentTarget and old and old.char ~= silentTarget.char and old.part.Parent then
            local oc = getLiveChar(old.char)
            local ok = oc and (old.part.Position - lastEye).Magnitude <= CFG.Aim.MaxDistance
            if ok and ((CFG.Silent.Wide and CFG.Silent.WideVisible) or CFG.Aim.VisibleCheck) then
                ok = isVisible(lastEye, old.part, oc)
            end
            if ok then
                silentTarget = mkTarget(old.part, old.part.Position + old.part.AssemblyLinearVelocity * CFG.Aim.Predict)
            end
        end
        stickyTarget = silentTarget
    else
        stickyTarget = nil
    end

    if hud.circle then
        local show = CFG.Aim.ShowCircle and ((State.Aim and not pauseAim) or (State.Silent and not wide))
        hud.circle.Visible = show
        if show then
            local c = CFG.Circle
            hud.circle.Position = UDim2.fromOffset(origin.X, origin.Y)
            hud.circle.Size = UDim2.fromOffset(CFG.Aim.FOVRadius * 2, CFG.Aim.FOVRadius * 2)
            hud.circleStroke.Thickness = c.Thickness + (locked and 1.5 or 0)
            hud.circle.BackgroundTransparency = locked and 0.82 or 0.94
            hud.circleDot.Visible = c.Dot
            if c.RGB then
                local t = os.clock() * c.Speed
                hud.circleGrad.Enabled = true
                hud.circleGrad.Rotation = (t * 360) % 360
                hud.circleStroke.Color = Color3.new(1, 1, 1)
                hud.circle.BackgroundColor3 = Color3.fromHSV(t % 1, 0.8, 1)
            else
                local col = CIRCLE_COLORS[c.Color] or CIRCLE_COLORS.Blue
                hud.circleGrad.Enabled = false
                hud.circleStroke.Color = col
                hud.circle.BackgroundColor3 = col
            end
        end
    end
    if hud.fabGrad and hud.headGrad and hud.winGrad then
        local rot = (os.clock() * 60) % 360
        hud.fabGrad.Rotation, hud.headGrad.Rotation, hud.winGrad.Rotation = rot, rot, rot
        if hud.menuRGB ~= CFG.Menu.RGB then
            hud.menuRGB = CFG.Menu.RGB
            local seq = CFG.Menu.RGB and hud.seqRainbow or hud.seqNormal
            hud.fabGrad.Color, hud.headGrad.Color, hud.winGrad.Color = seq, seq, seq
        end
    end

    if State.Trigger and focused and os.clock() - lastShot >= CFG.Trigger.Delay and getLive(LocalPlayer) then
        local tPart = selectTarget(cam, lastEye, origin, CFG.Trigger.Radius)
        local char = LocalPlayer.Character
        local tool = char and char:FindFirstChildOfClass("Tool")
        if tPart and tool then
            lastShot = os.clock()
            tool:Activate()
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

    if State.Fov then
        fovOrig = fovOrig or cam.FieldOfView
        cam.FieldOfView = CFG.Fov.Value
    end
    if State.ViewModel then
        applyViewModel(cam)
    end
    if State.Aspect then
        local y = CFG.Aspect.Value
        cam.CFrame = cam.CFrame * CFrame.new(0, 0, 0, 1, 0, 0, 0, y, 0, 0, 0, 1)
        appliedAspect = y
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

local aaRoot, aaRealRot, aaOffset
local aaYaw = 0
local aaFlip = false
local aaPauseUntil = 0
local AA_BIND = "AeroKSAntiAimRestore"

-- Undo the fake pose before the next render: only the rotation and the offset we added
-- are removed, so anything the physics did in between is kept.
local function aaRestore()
    if aaRoot and aaRealRot and aaRoot.Parent then
        aaRoot.CFrame = CFrame.new(aaRoot.Position - (aaOffset or Vector3.zero)) * aaRealRot
    end
    aaRoot, aaRealRot, aaOffset = nil, nil, nil
end

pcall(function() RunService:UnbindFromRenderStep(AA_BIND) end)
RunService:BindToRenderStep(AA_BIND, Enum.RenderPriority.First.Value, safe("AntiAimRestore", aaRestore))

-- Firing pauses the fake pose so your own shots do not start from the offset pose.
local hookedTools = setmetatable({}, { __mode = "k" })
local function hookTool(tool)
    if tool:IsA("Tool") and not hookedTools[tool] then
        hookedTools[tool] = true
        track(tool.Activated:Connect(function()
            aaPauseUntil = os.clock() + CFG.AntiAim.PauseTime
        end))
    end
end
local function hookCharacter(char)
    for _, c in ipairs(char:GetChildren()) do
        hookTool(c)
    end
    track(char.ChildAdded:Connect(hookTool))
end
if LocalPlayer.Character then
    hookCharacter(LocalPlayer.Character)
end
track(LocalPlayer.CharacterAdded:Connect(hookCharacter))

-- Ghost: a client-only box at the fake pose, i.e. roughly what other players receive.
local aaGhost
local function ghostSet(cf)
    if not CFG.AntiAim.Ghost then
        if aaGhost then aaGhost.Parent = nil end
        return
    end
    local cam = Workspace.CurrentCamera
    if not cam then return end
    if not aaGhost then
        local p = Instance.new("Part")
        p.Name = "AeroGhost"
        p.Anchored = true
        p.CanCollide = false
        p.CanQuery = false
        p.CanTouch = false
        p.CastShadow = false
        p.Size = Vector3.new(2, 5, 1)
        p.Material = Enum.Material.ForceField
        p.Color = Color3.fromRGB(150, 110, 255)
        p.Transparency = 0.3
        aaGhost = p
    end
    aaGhost.CFrame = cf
    aaGhost.Parent = cam
end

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

    if aaGhost and aaGhost.Parent and not State.AntiAim then
        aaGhost.Parent = nil
    end
    if State.AntiAim and root and os.clock() >= aaPauseUntil then
        local cfg = CFG.AntiAim
        local realCF = root.CFrame
        local pos, rot = realCF.Position, realCF.Rotation
        local visible = cfg.Visible
        if visible then
            -- Visible mode: the body really spins on your screen (no undo), the camera is
            -- not touched. Rotation is rebuilt from the camera yaw each frame so it never drifts.
            local cam = Workspace.CurrentCamera
            local look = cam and cam.CFrame.LookVector or Vector3.new(0, 0, -1)
            local flat = Vector3.new(look.X, 0, look.Z)
            if flat.Magnitude < 0.01 then flat = Vector3.new(0, 0, -1) end
            rot = CFrame.lookAt(Vector3.zero, flat.Unit)
        end
        local mode = cfg.Mode
        local newRot, offset = rot, Vector3.zero
        local dir = 1
        if cfg.SpinDir == "Right" then
            dir = -1
        elseif cfg.SpinDir == "Flip" then
            dir = (math.floor(os.clock() / 0.4) % 2 == 0) and 1 or -1
        end
        local function sideOffset()
            local a = math.random() * math.pi * 2
            local r = cfg.DesyncRange * (0.6 + 0.4 * math.random())
            return Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
        end
        if mode == "Spin" then
            aaYaw = (aaYaw + cfg.SpinSpeed * dir * dt) % 360
            newRot = CFrame.Angles(0, math.rad(aaYaw), 0)
        elseif mode == "Jitter" then
            aaFlip = not aaFlip
            local a = math.rad(cfg.JitterAngle)
            newRot = rot * CFrame.Angles(0, aaFlip and a or -a, 0)
        elseif mode == "Random" then
            newRot = rot * CFrame.Angles(0, math.rad(math.random(-180, 180)), 0)
        elseif mode == "Backward" then
            newRot = rot * CFrame.Angles(0, math.pi, 0)
        elseif mode == "Sideways" then
            newRot = rot * CFrame.Angles(0, math.rad(90), 0)
        elseif mode == "Desync" then
            offset = sideOffset()
        elseif mode == "Hybrid" then
            aaYaw = (aaYaw + cfg.SpinSpeed * dir * dt) % 360
            newRot = CFrame.Angles(0, math.rad(aaYaw), 0)
            offset = sideOffset()
        elseif mode == "Tornado" then -- fast spin with a wobbling tilt
            aaYaw = (aaYaw + cfg.SpinSpeed * dir * dt) % 360
            local t = os.clock() * 7
            newRot = CFrame.Angles(0, math.rad(aaYaw), 0) * CFrame.Angles(math.rad(14 * math.sin(t)), 0, math.rad(14 * math.cos(t)))
        else -- Lay: face-down pose, hitbox much lower and flatter
            newRot = rot * CFrame.Angles(math.rad(visible and -80 or -90), 0, 0)
            offset = Vector3.new(0, -1.5, 0)
        end
        if visible then
            offset = Vector3.zero
            root.CFrame = CFrame.new(pos) * newRot
            if aaGhost then aaGhost.Parent = nil end
        else
            aaRoot, aaRealRot, aaOffset = root, rot, offset
            local fake = CFrame.new(pos + offset) * newRot
            root.CFrame = fake
            ghostSet(fake)
        end
    end
end)))

-- ============================================================================
-- Jumping, air control, no-clip and lighting
-- ============================================================================
-- Edge jump looks for floor just ahead of you; a missing floor means a ledge.
local function groundAhead(root, dir)
    local ignore = { guiRoot }
    if LocalPlayer.Character then
        ignore[#ignore + 1] = LocalPlayer.Character
    end
    rayParams.FilterDescendantsInstances = ignore
    inOwn = true
    local ok, hit = pcall(function()
        return Workspace:Raycast(root.Position + dir * 2.2, Vector3.new(0, -7, 0), rayParams)
    end)
    inOwn = false
    return (not ok) or hit ~= nil
end

track(RunService.Heartbeat:Connect(safe("Movement2", function()
    if not (State.Bhop or State.EdgeJump or State.AirSpeed) then return end
    local _, hum, root = getLive(LocalPlayer)
    if not (hum and root) then return end
    local grounded = hum.FloorMaterial ~= Enum.Material.Air
    local md = hum.MoveDirection
    local moving = md.Magnitude > 0.1
    if State.Bhop and moving and grounded then
        hum:ChangeState(Enum.HumanoidStateType.Jumping)
    elseif State.EdgeJump and moving and grounded and not groundAhead(root, md.Unit) then
        hum:ChangeState(Enum.HumanoidStateType.Jumping)
    end
    if State.AirSpeed and moving and not grounded then
        local v = root.AssemblyLinearVelocity
        root.AssemblyLinearVelocity = Vector3.new(md.X * CFG.Air.Speed, v.Y, md.Z * CFG.Air.Speed)
    end
end)))

-- Air jump: every jump request (keyboard space or the phone jump button) jumps again.
track(UserInputService.JumpRequest:Connect(safe("AirJump", function()
    if State.AirJump then
        local _, hum = getLive(LocalPlayer)
        if hum then
            hum:ChangeState(Enum.HumanoidStateType.Jumping)
        end
    end
end)))

-- No-clip turns off CanCollide on your character's parts. Only parts that were
-- colliding are touched, so restoring just sets them back to true.
local noclipTouched = setmetatable({}, { __mode = "k" })
local function restoreNoClip()
    for part in pairs(noclipTouched) do
        if part.Parent then
            part.CanCollide = true
        end
        noclipTouched[part] = nil
    end
end
track(RunService.Stepped:Connect(safe("NoClip", function()
    if not State.NoClip then return end
    local char = LocalPlayer.Character
    if not char then return end
    for _, d in ipairs(char:GetDescendants()) do
        if d:IsA("BasePart") and d.CanCollide then
            noclipTouched[d] = true
            d.CanCollide = false
        end
    end
end)))

-- Fullbright: brighter, shadowless, fog-free lighting on your screen; originals restored.
local Lighting = game:GetService("Lighting")
local lightingOriginal
local visualTimer = 0
local function restoreVisuals()
    local o = lightingOriginal
    if not o then return end
    Lighting.Brightness, Lighting.Ambient, Lighting.OutdoorAmbient = o.Brightness, o.Ambient, o.OutdoorAmbient
    Lighting.FogEnd, Lighting.GlobalShadows = o.FogEnd, o.GlobalShadows
    if o.atmosphere and o.atmosphere.Parent then
        o.atmosphere.Density = o.density
    end
    lightingOriginal = nil
end
track(RunService.Heartbeat:Connect(safe("Fullbright", function(dt)
    if not State.Fullbright then return end
    visualTimer = visualTimer - dt
    if visualTimer > 0 then return end
    visualTimer = 0.25
    local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
    if not lightingOriginal then
        lightingOriginal = {
            Brightness = Lighting.Brightness, Ambient = Lighting.Ambient, OutdoorAmbient = Lighting.OutdoorAmbient,
            FogEnd = Lighting.FogEnd, GlobalShadows = Lighting.GlobalShadows,
            atmosphere = atmosphere, density = atmosphere and atmosphere.Density,
        }
    end
    Lighting.Brightness = CFG.Visual.Brightness
    Lighting.Ambient = Color3.fromRGB(200, 200, 200)
    Lighting.OutdoorAmbient = Color3.fromRGB(200, 200, 200)
    Lighting.FogEnd = 1e9
    Lighting.GlobalShadows = false
    if atmosphere then
        atmosphere.Density = 0
    end
end)))

-- ============================================================================
-- Toggles
-- ============================================================================
-- ============================================================================
-- Extras: jump power, gravity, item ESP, no explosion, no ads, tool values.
-- Everything here only changes your own client.
-- ============================================================================
local Extras = {} -- exported below; the rest stays inside the do-block (Luau allows 200 locals per scope)
do
local jumpHum, jumpOrig
local gravityOrig

local function restoreJump()
    if jumpHum and jumpHum.Parent and jumpOrig then
        jumpHum.UseJumpPower = jumpOrig.use
        jumpHum.JumpPower = jumpOrig.power
        jumpHum.JumpHeight = jumpOrig.height
    end
    jumpHum, jumpOrig = nil, nil
end

local function restoreGravity()
    if gravityOrig then
        Workspace.Gravity = gravityOrig
        gravityOrig = nil
    end
end

-- Item ESP: Tools lying around and ProximityPrompt owners, tracked by events.
local itemSet, itemConns, itemOn = {}, {}, false
local itemGuis = {} -- [instance] = { gui, label, part }
local itemTimer = 0

local function itemAdd(d)
    local c = d.ClassName
    if c == "Tool" or c == "ProximityPrompt" then
        itemSet[d] = true
    end
end

local function setItems(on)
    if on == itemOn then return end
    itemOn = on
    for _, c in ipairs(itemConns) do
        c:Disconnect()
    end
    table.clear(itemConns)
    table.clear(itemSet)
    if on then
        for _, d in ipairs(Workspace:GetDescendants()) do
            itemAdd(d)
        end
        itemConns[1] = Workspace.DescendantAdded:Connect(safe("ItemAdd", itemAdd))
        itemConns[2] = Workspace.DescendantRemoving:Connect(function(d) itemSet[d] = nil end)
    else
        for inst, g in pairs(itemGuis) do
            g.gui:Destroy()
            itemGuis[inst] = nil
        end
    end
end

local function itemInfo(inst)
    if inst.ClassName == "Tool" then
        if inst.Parent and inst.Parent:FindFirstChildOfClass("Humanoid") then
            return nil -- held by a character
        end
        local part = inst:FindFirstChild("Handle")
        if not (part and part:IsA("BasePart")) then
            part = inst:FindFirstChildWhichIsA("BasePart", true)
        end
        return part, inst.Name, Color3.fromRGB(255, 210, 60)
    end
    local p = inst.Parent
    while p and not p:IsA("BasePart") do
        if p == Workspace then p = nil break end
        p = p.Parent
    end
    if not p then return nil end
    local name = inst.ObjectText ~= "" and inst.ObjectText or (inst.ActionText ~= "" and inst.ActionText or p.Name)
    return p, name, Color3.fromRGB(90, 200, 255)
end

local function itemTick(dt)
    if State.Items ~= itemOn then
        setItems(State.Items)
    end
    if not itemOn then return end
    itemTimer = itemTimer - dt
    if itemTimer > 0 then return end
    itemTimer = 0.6
    local cam = Workspace.CurrentCamera
    if not cam then return end
    local camPos = cam.CFrame.Position
    local list = {}
    for inst in pairs(itemSet) do
        if not inst.Parent then
            itemSet[inst] = nil
        elseif CFG.Items.Kind == "Both" or (CFG.Items.Kind == "Tools") == (inst.ClassName == "Tool") then
            local part, name, color = itemInfo(inst)
            if part then
                local d = (part.Position - camPos).Magnitude
                if d <= CFG.Items.MaxDistance then
                    list[#list + 1] = { inst, part, name, color, d }
                end
            end
        end
    end
    table.sort(list, function(a, b) return a[5] < b[5] end)
    local keep = {}
    for i = 1, math.min(#list, CFG.Items.Max) do
        local it = list[i]
        local inst, part = it[1], it[2]
        keep[inst] = true
        local g = itemGuis[inst]
        if not g then
            local gui = Instance.new("BillboardGui")
            gui.Adornee = part
            gui.AlwaysOnTop = true
            gui.Size = UDim2.fromOffset(200, 30)
            gui.StudsOffsetWorldSpace = Vector3.new(0, 1.5, 0)
            local label = Instance.new("TextLabel")
            label.AnchorPoint = Vector2.new(0.5, 0.5)
            label.Position = UDim2.fromScale(0.5, 0.5)
            label.Size = UDim2.new(0, 0, 0, 0)
            label.AutomaticSize = Enum.AutomaticSize.XY
            label.BackgroundColor3 = Color3.fromRGB(12, 12, 18)
            label.BackgroundTransparency = 0.4
            label.BorderSizePixel = 0
            label.Font = Enum.Font.GothamMedium
            label.TextSize = 13
            label.Text = ""
            label.Parent = gui
            roundObj(label, 6)
            local pad = Instance.new("UIPadding")
            pad.PaddingTop, pad.PaddingBottom = UDim.new(0, 2), UDim.new(0, 2)
            pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 6), UDim.new(0, 6)
            pad.Parent = label
            gui.Parent = guiRoot
            g = { gui = gui, label = label, part = part }
            itemGuis[inst] = g
        end
        if g.part ~= part then
            g.gui.Adornee = part
            g.part = part
        end
        g.label.Text = ("%s  %dm"):format(it[3], math.floor(it[5] + 0.5))
        g.label.TextColor3 = it[4]
    end
    for inst, g in pairs(itemGuis) do
        if not keep[inst] then
            g.gui:Destroy()
            itemGuis[inst] = nil
        end
    end
end

-- No explosion (visual only: the server still applies the blast).
local expConn
local function hideExplosion(d)
    if d:IsA("Explosion") then
        pcall(function() d.Visible = false end)
    end
end
local function setNoExplosion(on)
    if on and not expConn then
        expConn = Workspace.DescendantAdded:Connect(safe("NoExplosion", hideExplosion))
    elseif not on and expConn then
        expConn:Disconnect()
        expConn = nil
    end
end

-- No ads: turns off Roblox AdGui billboards on your screen only.
local adConn
local adOff = setmetatable({}, { __mode = "k" })
local function hideAd(d)
    local ok, isAd = pcall(function() return d:IsA("AdGui") end)
    if ok and isAd then
        adOff[d] = true
        pcall(function() d.Enabled = false end)
    end
end
local function setNoAds(on)
    if on and not adConn then
        for _, d in ipairs(Workspace:GetDescendants()) do
            hideAd(d)
        end
        adConn = Workspace.DescendantAdded:Connect(safe("NoAds", hideAd))
    elseif not on then
        if adConn then
            adConn:Disconnect()
            adConn = nil
        end
        for d in pairs(adOff) do
            pcall(function() d.Enabled = true end)
            adOff[d] = nil
        end
    end
end

-- Tool values: edits numeric attributes / NumberValues of the tool you hold whose name
-- says ammo (-> 999) or cooldown / delay / reload / spread / recoil / sway / kick (-> 0).
local toolCache = {} -- [tool] = list of { inst, attr, kind, orig }
local AMMO_WORDS = { "ammo", "clip", "magazine", "bullet", "rounds", "reserve" }
local toolCacheTime = setmetatable({}, { __mode = "k" })
local ZERO_WORDS = { "cooldown", "delay", "reload", "spread", "recoil", "sway", "kick" }

local function classifyValue(name)
    local n = string.lower(name)
    for _, w in ipairs(AMMO_WORDS) do
        if string.find(n, w, 1, true) then return "ammo" end
    end
    for _, w in ipairs(ZERO_WORDS) do
        if string.find(n, w, 1, true) then return "zero" end
    end
    return nil
end

local function toolEntries(tool)
    local list = {}
    local function attrs(inst)
        for name, v in pairs(inst:GetAttributes()) do
            if type(v) == "number" then
                local k = classifyValue(name)
                if k then
                    list[#list + 1] = { inst = inst, attr = name, kind = k, orig = v }
                end
            end
        end
    end
    attrs(tool)
    for _, d in ipairs(tool:GetDescendants()) do
        if d:IsA("NumberValue") or d:IsA("IntValue") then
            local k = classifyValue(d.Name)
            if k then
                list[#list + 1] = { inst = d, kind = k, orig = d.Value }
            end
        end
        attrs(d)
    end
    return list
end

local function applyToolMods()
    local char = LocalPlayer.Character
    local tool = char and char:FindFirstChildOfClass("Tool")
    if not tool then return end
    local list = toolCache[tool]
    local now = os.clock()
    if not list then
        list = toolEntries(tool)
        toolCache[tool] = list
        toolCacheTime[tool] = now
    elseif now - (toolCacheTime[tool] or 0) > 2 then
        -- values the game adds later: merge only entries we have not seen (keeps true originals)
        toolCacheTime[tool] = now
        local seen = {}
        for _, e in ipairs(list) do
            seen[e.inst] = seen[e.inst] or {}
            seen[e.inst][e.attr or ""] = true
        end
        for _, e in ipairs(toolEntries(tool)) do
            if not (seen[e.inst] and seen[e.inst][e.attr or ""]) then
                list[#list + 1] = e
            end
        end
    end
    for _, e in ipairs(list) do
        if e.inst.Parent then
            local v = e.kind == "ammo" and 999 or 0
            if e.attr then
                if e.inst:GetAttribute(e.attr) ~= v then e.inst:SetAttribute(e.attr, v) end
            elseif e.inst.Value ~= v then
                e.inst.Value = v
            end
        end
    end
end

local function restoreToolMods()
    for _, list in pairs(toolCache) do
        for _, e in ipairs(list) do
            if e.inst.Parent then
                if e.attr then
                    e.inst:SetAttribute(e.attr, e.orig)
                else
                    e.inst.Value = e.orig
                end
            end
        end
    end
    table.clear(toolCache)
end

local function scanToolValues()
    local char = LocalPlayer.Character
    local tool = char and char:FindFirstChildOfClass("Tool")
    if not tool then
        warn("[Aero] equip the gun first, then scan")
        toast("[Aero] equip the gun first, then scan")
        return
    end
    local lines = { ("[Aero tool values] %q"):format(tool.Name) }
    local function add(inst, name, v)
        if #lines < 90 then
            local k = classifyValue(name)
            lines[#lines + 1] = ("%s | %s = %s%s"):format(inst:GetFullName(), name, tostring(v), k and (" [" .. k .. "]") or "")
        end
    end
    local function attrs(inst)
        for name, v in pairs(inst:GetAttributes()) do
            if type(v) == "number" or type(v) == "boolean" then add(inst, "@" .. name, v) end
        end
    end
    attrs(tool)
    for _, d in ipairs(tool:GetDescendants()) do
        if d:IsA("NumberValue") or d:IsA("IntValue") or d:IsA("BoolValue") then
            add(d, d.Name, d.Value)
        end
        attrs(d)
    end
    if #lines == 1 then
        lines[2] = "no numeric values or attributes on this tool: its ammo / cooldown live in scripts or on the server"
    end
    local report = table.concat(lines, "\n")
    print(report)
    if type(setclipboard) == "function" then
        pcall(setclipboard, report)
    end
    toast("[Aero] tool values: " .. (#lines - 1) .. " lines (copied if possible)")
end

local function restoreExtras()
    restoreJump()
    restoreGravity()
    setItems(false)
    setNoExplosion(false)
    setNoAds(false)
    restoreToolMods()
end

local extraTimer = 0
track(RunService.Heartbeat:Connect(safe("Extras", function(dt)
    if State.Jump then
        local _, hum = getLive(LocalPlayer)
        if hum then
            if jumpHum ~= hum then
                restoreJump()
                jumpHum = hum
                jumpOrig = { use = hum.UseJumpPower, power = hum.JumpPower, height = hum.JumpHeight }
            end
            hum.UseJumpPower = true
            hum.JumpPower = CFG.Jump.Power
        end
    end
    if State.Gravity then
        if not gravityOrig then
            gravityOrig = Workspace.Gravity
        end
        Workspace.Gravity = CFG.Gravity.Value
    end
    extraTimer = extraTimer - dt
    if extraTimer <= 0 then
        extraTimer = 0.05
        if State.ToolMods then
            applyToolMods()
        end
    end
    itemTick(dt)
end)))

Extras.restoreJump, Extras.restoreGravity = restoreJump, restoreGravity
Extras.setNoExplosion, Extras.setNoAds = setNoExplosion, setNoAds
Extras.restoreToolMods, Extras.scanToolValues = restoreToolMods, scanToolValues
Extras.applyToolMods = applyToolMods
Extras.restoreExtras = restoreExtras
end

-- ============================================================================
-- v1.8: Fly, rapid fire, wallbang list, telekill / masskill, local character models.
-- Wrapped in a do-block (Luau allows 200 locals per scope); exported through `New`.
-- ============================================================================
local New = {}
local okNew, errNew = pcall(function()
    State.Rapid, State.Fly, State.Wallbang, State.Telekill, State.Masskill = false, false, false, false, false
    CFG.Rapid = { Rate = 12 }
    CFG.Fly = { Speed = 60 }
    CFG.Kill = { Distance = 3, Rate = 10, Switch = 0.2 }
    CFG.Model = { Name = "Default" }
    State.HP = false
    CFG.HP = { Value = 100 }
    local hpHum, hpOrig
    local mark, markLabel
    if CFG.AntiAim.Visible == nil then
        CFG.AntiAim.Visible = true
    end

    local fireHeld, upHeld, downHeld = false, false, false
    local fireAcc, killAcc, switchAcc, massIdx = 0, 0, 0, 0
    local killStart = nil
    local wallTimer = 0
    local rgbT = 0
    local controls, fireBtn, upBtn, downBtn

    local function equippedTool()
        local char = LocalPlayer.Character
        return char and char:FindFirstChildOfClass("Tool")
    end

    local function activate()
        local tool = equippedTool()
        if tool then
            if State.ToolMods then
                pcall(Extras.applyToolMods)
            end
            pcall(function() tool:Activate() end)
        end
    end

    -- Touch buttons (FIRE for rapid fire, UP / DOWN for fly); hold to use.
    local function makeButton(text, pos, onChange)
        local b = Instance.new("TextButton")
        b.Size = UDim2.fromOffset(78, 78)
        b.Position = pos
        b.AnchorPoint = Vector2.new(1, 1)
        b.BackgroundColor3 = Color3.fromRGB(20, 20, 30)
        b.BackgroundTransparency = 0.25
        b.Text = text
        b.TextColor3 = Color3.new(1, 1, 1)
        b.Font = Enum.Font.GothamBold
        b.TextSize = 18
        b.AutoButtonColor = false
        b.Visible = false
        b.Parent = controls
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(1, 0)
        c.Parent = b
        local st = Instance.new("UIStroke")
        st.Color = Color3.fromRGB(130, 100, 255)
        st.Thickness = 2
        st.Parent = b
        track(b.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
                onChange(true)
            end
        end))
        track(b.InputEnded:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
                onChange(false)
            end
        end))
        return b
    end

    pcall(function()
        controls = Instance.new("ScreenGui")
        controls.Name = "AeroKSControls"
        controls.ResetOnSpawn = false
        controls.IgnoreGuiInset = true
        controls.DisplayOrder = 50
        controls.Parent = guiRoot.Parent
        fireBtn = makeButton("FIRE", UDim2.new(1, -110, 1, -150), function(v) fireHeld = v end)
        upBtn = makeButton("UP", UDim2.new(1, -20, 1, -250), function(v) upHeld = v end)
        downBtn = makeButton("DOWN", UDim2.new(1, -20, 1, -160), function(v) downHeld = v end)
        mark = Instance.new("Frame") -- silent target marker
        mark.AnchorPoint = Vector2.new(0.5, 0.5)
        mark.Size = UDim2.fromOffset(26, 26)
        mark.BackgroundTransparency = 1
        mark.Visible = false
        mark.Parent = controls
        local mc = Instance.new("UICorner")
        mc.CornerRadius = UDim.new(1, 0)
        mc.Parent = mark
        local ms = Instance.new("UIStroke")
        ms.Color = Color3.new(1, 1, 1)
        ms.Thickness = 2
        ms.Parent = mark
        markLabel = Instance.new("TextLabel")
        markLabel.AnchorPoint = Vector2.new(0.5, 1)
        markLabel.Position = UDim2.new(0.5, 0, 0, -4)
        markLabel.Size = UDim2.fromOffset(120, 16)
        markLabel.BackgroundTransparency = 1
        markLabel.Font = Enum.Font.GothamBold
        markLabel.TextSize = 12
        markLabel.TextColor3 = Color3.new(1, 1, 1)
        markLabel.TextStrokeTransparency = 0.4
        markLabel.Text = ""
        markLabel.Parent = mark
    end)

    local function restoreHP()
        if hpHum and hpHum.Parent then
            pcall(function()
                hpHum.MaxHealth = hpOrig or 100
                hpHum.Health = math.min(hpHum.Health, hpHum.MaxHealth)
            end)
        end
        hpHum, hpOrig = nil, nil
    end

    local function enemies()
        local list = {}
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LocalPlayer then
                local char, _, root = getLive(plr)
                if char and isEnemy(plr, CFG.Aim.TeamCheck) then
                    list[#list + 1] = { char = char, root = root }
                end
            end
        end
        if CFG.Aim.NPCs then
            for _, model in ipairs(npcList) do
                local char, _, root = getLiveChar(model)
                if char then
                    list[#list + 1] = { char = char, root = root }
                end
            end
        end
        return list
    end

    local function refreshWall()
        local list = {}
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LocalPlayer and plr.Character then
                list[#list + 1] = plr.Character
            end
        end
        for _, m in ipairs(npcList) do
            list[#list + 1] = m
        end
        wallChars = list
        wallParams.FilterDescendantsInstances = list
    end

    -- ---------------------------------------------------------------- models
    local MODELS = { "Default", "Anime-style", "Robot", "Ghost", "Golem", "Mummy", "King", "Demon", "Angel", "Custom RGB" }
    local orig, added, rgbParts = {}, {}, {}
    local rgbFx = {}

    local function paint(part, color, material, transp)
        if not orig[part] then
            orig[part] = { part.Color, part.Material, part.Transparency }
        end
        part.Color = color
        if material then part.Material = material end
        if transp then part.Transparency = transp end
    end

    local function hideAccessories(char)
        for _, d in ipairs(char:GetDescendants()) do
            if d:IsA("Accessory") then
                for _, p in ipairs(d:GetDescendants()) do
                    if p:IsA("BasePart") then
                        if not orig[p] then
                            orig[p] = { p.Color, p.Material, p.Transparency }
                        end
                        p.Transparency = 1
                    end
                end
            end
        end
    end

    local function addPart(base, class, size, cf, color, material, shape)
        local p = Instance.new(class)
        p.Size = size
        p.Color = color
        p.Material = material or Enum.Material.Neon
        if shape then p.Shape = shape end
        p.Massless = true
        p.CanCollide = false
        p.CanQuery = false
        p.CanTouch = false
        p.CastShadow = false
        p.CFrame = base.CFrame * cf
        local w = Instance.new("WeldConstraint")
        w.Part0 = base
        w.Part1 = p
        w.Parent = p
        p.Parent = base.Parent
        added[#added + 1] = p
        return p
    end

    local function first(char, ...)
        for _, n in ipairs({ ... }) do
            local p = char:FindFirstChild(n)
            if p and p:IsA("BasePart") then return p end
        end
        return nil
    end

    local function bodyParts(char)
        local list = {}
        for _, p in ipairs(char:GetChildren()) do
            if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" then
                list[#list + 1] = p
            end
        end
        return list
    end

    local function clearModel()
        for part, o in pairs(orig) do
            if part.Parent then
                pcall(function()
                    part.Color, part.Material, part.Transparency = o[1], o[2], o[3]
                end)
            end
        end
        for _, p in ipairs(added) do
            pcall(function() p:Destroy() end)
        end
        orig, added, rgbParts, rgbFx = {}, {}, {}, {}
    end

    local BALL, BLOCK = Enum.PartType.Ball, nil
    -- Extra detail for every model: glow, sparkles and small parts (all client-side).
    local function addFx(part, color, rate)
        local pe = Instance.new("ParticleEmitter")
        pe.Color = ColorSequence.new(color)
        pe.Rate = rate
        pe.Lifetime = NumberRange.new(0.8, 1.4)
        pe.Speed = NumberRange.new(1, 3)
        pe.SpreadAngle = Vector2.new(180, 180)
        pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) })
        pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
        pe.LightEmission = 1
        pe.Parent = part
        added[#added + 1] = pe
        return pe
    end

    local function addGlow(part, color, brightness, range)
        local l = Instance.new("PointLight")
        l.Color = color
        l.Brightness = brightness
        l.Range = range
        l.Parent = part
        added[#added + 1] = l
        return l
    end

    local OUTLINE = {
        ["Anime-style"] = Color3.fromRGB(110, 190, 255), Robot = Color3.fromRGB(0, 230, 255),
        Ghost = Color3.fromRGB(200, 230, 255), Golem = Color3.fromRGB(255, 130, 40),
        Mummy = Color3.fromRGB(90, 255, 130), King = Color3.fromRGB(255, 205, 60),
        Demon = Color3.fromRGB(255, 50, 40), Angel = Color3.fromRGB(255, 235, 160),
        ["Custom RGB"] = Color3.new(1, 0, 0),
    }
    local function addOutline(char, color)
        local h = Instance.new("Highlight")
        h.FillTransparency = 1
        h.OutlineColor = color
        h.OutlineTransparency = 0.1
        h.DepthMode = Enum.HighlightDepthMode.Occluded
        h.Parent = char
        added[#added + 1] = h
        return h
    end

    local function decorate(name, char, head, torso)
        local hs = head and head.Size or Vector3.new(2, 1, 1)
        local ts = torso and torso.Size or Vector3.new(2, 2, 1)
        local dark = Enum.Material.SmoothPlastic
        if OUTLINE[name] then
            local ol = addOutline(char, OUTLINE[name])
            if name == "Custom RGB" then rgbFx[#rgbFx + 1] = ol end
        end
        if name == "Anime-style" then
            local blue = Color3.fromRGB(80, 170, 255)
            if head then
                addPart(head, "Part", Vector3.new(hs.X * 1.05, hs.Y * 0.9, hs.Z * 0.5), CFrame.new(0, hs.Y * 0.05, hs.Z * 0.55), blue)
                for _, sx in ipairs({ -1, 1 }) do
                    addPart(head, "Part", Vector3.new(hs.X * 0.18, hs.Y * 1.2, hs.Z * 0.3), CFrame.new(sx * hs.X * 0.58, -hs.Y * 0.2, -hs.Z * 0.1), blue)
                    addPart(head, "Part", Vector3.new(hs.X * 0.11, hs.Y * 0.2, 0.1), CFrame.new(sx * hs.X * 0.2, 0, -hs.Z * 0.53), Color3.fromRGB(30, 60, 200), nil, BALL)
                    addPart(head, "Part", Vector3.new(hs.X * 0.16, hs.Y * 0.08, 0.05), CFrame.new(sx * hs.X * 0.32, -hs.Y * 0.18, -hs.Z * 0.5), Color3.fromRGB(255, 130, 160))
                end
            end
            if torso then
                addPart(torso, "Part", Vector3.new(ts.X * 1.08, 0.35, ts.Z * 1.1), CFrame.new(0, ts.Y * 0.45, 0), Color3.fromRGB(255, 70, 110), Enum.Material.Fabric)
                addFx(torso, blue, 6)
                addGlow(torso, blue, 1.5, 12)
            end
        elseif name == "Robot" then
            local cyan = Color3.fromRGB(0, 230, 255)
            for _, p in ipairs(bodyParts(char)) do
                if p ~= head and p ~= torso and (string.find(p.Name, "Arm", 1, true) or string.find(p.Name, "Leg", 1, true)) then
                    local sz = p.Size
                    addPart(p, "Part", Vector3.new(sz.X * 1.06, 0.12, sz.Z * 1.06), CFrame.new(0, -sz.Y * 0.1, 0), cyan)
                end
            end
            for _, n in ipairs({ { "RightUpperArm", "Right Arm" }, { "LeftUpperArm", "Left Arm" } }) do
                local arm = first(char, n[1], n[2])
                if arm then
                    addPart(arm, "Part", Vector3.new(1.5, 1.5, 1.5), CFrame.new(0, arm.Size.Y * 0.5, 0), Color3.fromRGB(110, 118, 132), Enum.Material.Metal, BALL)
                end
            end
            if torso then
                addPart(torso, "Part", Vector3.new(ts.X * 0.7, ts.Y * 0.8, 0.5), CFrame.new(0, 0, ts.Z * 0.5 + 0.25), Color3.fromRGB(70, 74, 84), Enum.Material.Metal)
                for _, sx in ipairs({ -0.2, 0.2 }) do
                    addPart(torso, "Part", Vector3.new(0.4, 0.4, 0.4), CFrame.new(ts.X * sx, -ts.Y * 0.45, ts.Z * 0.5 + 0.25), cyan, nil, BALL)
                end
                addFx(torso, cyan, 5)
                addGlow(torso, cyan, 1.5, 12)
            end
        elseif name == "Ghost" then
            if head then
                for _, sx in ipairs({ -1, 1 }) do
                    addPart(head, "Part", Vector3.new(hs.X * 0.2, hs.Y * 0.3, 0.1), CFrame.new(sx * hs.X * 0.2, hs.Y * 0.05, -hs.Z * 0.5), Color3.fromRGB(10, 10, 20), dark, BALL)
                end
                addPart(head, "Part", Vector3.new(hs.X * 0.25, hs.Y * 0.25, 0.1), CFrame.new(0, -hs.Y * 0.25, -hs.Z * 0.5), Color3.fromRGB(10, 10, 20), dark, BALL)
            end
            if torso then
                addFx(torso, Color3.fromRGB(190, 225, 255), 10)
                addGlow(torso, Color3.fromRGB(150, 200, 255), 1.5, 14)
            end
        elseif name == "Golem" then
            local lava = Color3.fromRGB(255, 120, 30)
            local stone = Color3.fromRGB(80, 80, 86)
            if torso then
                for _, c in ipairs({ { -0.3, 0.2, 15 }, { 0.25, -0.1, -20 }, { 0, -0.45, 5 } }) do
                    addPart(torso, "Part", Vector3.new(0.12, ts.Y * 0.6, 0.05), CFrame.new(ts.X * c[1], ts.Y * c[2], -ts.Z * 0.5 - 0.03) * CFrame.Angles(0, 0, math.rad(c[3])), lava)
                end
                for _, sx in ipairs({ -0.3, 0, 0.3 }) do
                    addPart(torso, "Part", Vector3.new(0.3, ts.Y * 0.5, 0.3), CFrame.new(ts.X * sx, ts.Y * 0.35, ts.Z * 0.5 + 0.2) * CFrame.Angles(math.rad(25), 0, 0), stone, Enum.Material.Slate)
                end
                addFx(torso, lava, 5)
                addGlow(torso, lava, 1.8, 12)
            end
            for _, n in ipairs({ { "RightHand", "Right Arm" }, { "LeftHand", "Left Arm" } }) do
                local hand = first(char, n[1], n[2])
                if hand then
                    local y = string.find(hand.Name, "Hand", 1, true) and 0 or -hand.Size.Y * 0.5
                    addPart(hand, "Part", Vector3.new(1.4, 1.4, 1.4), CFrame.new(0, y, 0), Color3.fromRGB(105, 105, 110), Enum.Material.Slate, BALL)
                end
            end
        elseif name == "Mummy" then
            local green = Color3.fromRGB(80, 255, 120)
            if head then
                for _, sx in ipairs({ -1, 1 }) do
                    addPart(head, "Part", Vector3.new(hs.X * 0.14, hs.Y * 0.12, 0.1), CFrame.new(sx * hs.X * 0.2, hs.Y * 0.1, -hs.Z * 0.52), green, nil, BALL)
                end
            end
            for _, n in ipairs({ { "RightLowerArm", "Right Arm" }, { "LeftLowerArm", "Left Arm" } }) do
                local arm = first(char, n[1], n[2])
                if arm then
                    local sz = arm.Size
                    addPart(arm, "Part", Vector3.new(sz.X * 0.5, 1.0, 0.05), CFrame.new(sz.X * 0.55, -sz.Y * 0.5 - 0.3, 0) * CFrame.Angles(0, 0, math.rad(8)), Color3.fromRGB(190, 165, 115), Enum.Material.Fabric)
                end
            end
            if torso then
                addFx(torso, Color3.fromRGB(200, 175, 125), 3)
                addGlow(torso, green, 0.6, 8)
            end
        elseif name == "King" then
            local gold = Color3.fromRGB(255, 200, 50)
            for _, n in ipairs({ { "RightUpperArm", "Right Arm" }, { "LeftUpperArm", "Left Arm" } }) do
                local arm = first(char, n[1], n[2])
                if arm then
                    addPart(arm, "Part", Vector3.new(0.95, 0.95, 0.95), CFrame.new(0, arm.Size.Y * 0.5, 0), gold, Enum.Material.Metal, BALL)
                end
            end
            if torso then
                addPart(torso, "Part", Vector3.new(ts.X * 1.25, 0.5, ts.Z * 1.4), CFrame.new(0, ts.Y * 0.45, 0), Color3.fromRGB(240, 240, 240), Enum.Material.Fabric)
                for _, y in ipairs({ 0.3, 0, -0.3 }) do
                    addPart(torso, "Part", Vector3.new(0.18, 0.18, 0.18), CFrame.new(0, ts.Y * y, -ts.Z * 0.5 - 0.03), gold, Enum.Material.Metal, BALL)
                end
                addFx(torso, gold, 4)
            end
            local hand = first(char, "RightHand", "Right Arm")
            if hand then
                local y = string.find(hand.Name, "Hand", 1, true) and 0 or -hand.Size.Y * 0.5
                addPart(hand, "Part", Vector3.new(0.15, 4.2, 0.15), CFrame.new(0, y, -0.7), gold, Enum.Material.Metal)
                addPart(hand, "Part", Vector3.new(0.7, 0.7, 0.7), CFrame.new(0, y + 2.3, -0.7), Color3.fromRGB(220, 30, 60), nil, BALL)
            end
        elseif name == "Demon" then
            local black, glow = Color3.fromRGB(20, 14, 16), Color3.fromRGB(255, 220, 40)
            if head then
                for _, sx in ipairs({ -1, 1 }) do
                    addPart(head, "Part", Vector3.new(hs.X * 0.16, hs.Y * 0.75, hs.X * 0.16), CFrame.new(sx * hs.X * 0.3, hs.Y * 0.75, 0) * CFrame.Angles(0, 0, math.rad(-sx * 18)), black, Enum.Material.Slate)
                    addPart(head, "Part", Vector3.new(hs.X * 0.1, hs.Y * 0.5, hs.X * 0.1), CFrame.new(sx * hs.X * 0.42, hs.Y * 1.2, 0) * CFrame.Angles(0, 0, math.rad(-sx * 32)), black, Enum.Material.Slate)
                    addPart(head, "Part", Vector3.new(hs.X * 0.22, hs.Y * 0.07, 0.1), CFrame.new(sx * hs.X * 0.2, hs.Y * 0.08, -hs.Z * 0.52) * CFrame.Angles(0, 0, math.rad(sx * 12)), glow)
                end
            end
            if torso then
                for _, sx in ipairs({ -1, 1 }) do
                    addPart(torso, "Part", Vector3.new(0.08, ts.Y * 1.5, ts.X * 0.95), CFrame.new(sx * ts.X * 0.95, ts.Y * 0.4, ts.Z * 0.5 + 0.5) * CFrame.Angles(0, math.rad(sx * 35), 0), Color3.fromRGB(95, 14, 20), dark)
                    addPart(torso, "Part", Vector3.new(0.12, ts.Y * 1.7, 0.12), CFrame.new(sx * ts.X * 0.7, ts.Y * 0.45, ts.Z * 0.5 + 0.35) * CFrame.Angles(0, 0, math.rad(-sx * 14)), black, dark)
                    addPart(torso, "Part", Vector3.new(0.12, ts.Y * 1.2, 0.12), CFrame.new(sx * ts.X * 1.2, ts.Y * 0.2, ts.Z * 0.5 + 0.7) * CFrame.Angles(0, 0, math.rad(-sx * 32)), black, dark)
                end
                for i = 1, 3 do -- tail
                    addPart(torso, "Part", Vector3.new(0.22, 0.22, 1.0), CFrame.new(0, -ts.Y * 0.5 - i * 0.2, ts.Z * 0.5 + i * 0.7) * CFrame.Angles(math.rad(-10 * i), 0, 0), black, dark)
                end
                addPart(torso, "Part", Vector3.new(0.45, 0.45, 0.45), CFrame.new(0, -ts.Y * 0.5 - 0.9, ts.Z * 0.5 + 3.0), Color3.fromRGB(255, 70, 40), nil, BALL)
                addFx(torso, Color3.fromRGB(255, 90, 30), 8)
                addGlow(torso, Color3.fromRGB(255, 60, 30), 1.8, 14)
            end
        elseif name == "Angel" then
            local gold, feather = Color3.fromRGB(255, 215, 90), Color3.fromRGB(245, 248, 255)
            if head then
                addPart(head, "Part", Vector3.new(0.12, hs.X * 1.5, hs.X * 1.5), CFrame.new(0, hs.Y * 1.1, 0) * CFrame.Angles(0, 0, math.rad(90)), gold, Enum.Material.Neon, Enum.PartType.Cylinder)
            end
            if torso then
                for _, sx in ipairs({ -1, 1 }) do
                    for i = 0, 3 do
                        local len = 3.4 - i * 0.55
                        addPart(torso, "Part", Vector3.new(0.1, len, 0.75), CFrame.new(sx * (ts.X * 0.5 + 0.5 + i * 0.4), ts.Y * 0.35 - i * 0.3, ts.Z * 0.5 + 0.4) * CFrame.Angles(0, 0, math.rad(-sx * (28 + i * 11))), feather, dark)
                    end
                end
                addPart(torso, "Part", Vector3.new(ts.X * 1.05, 0.3, ts.Z * 1.05), CFrame.new(0, -ts.Y * 0.3, 0), gold, Enum.Material.Metal)
                addFx(torso, Color3.fromRGB(255, 235, 170), 8)
                addGlow(torso, Color3.fromRGB(255, 235, 170), 1.8, 14)
            end
        elseif name == "Custom RGB" then
            if torso then
                rgbFx[#rgbFx + 1] = addFx(torso, Color3.new(1, 0, 0), 12)
                rgbFx[#rgbFx + 1] = addGlow(torso, Color3.new(1, 0, 0), 2, 16)
            end
        end
    end

    local function applyModel(name)
        local char = LocalPlayer.Character
        if not char or name == "Default" then return end
        local head = first(char, "Head")
        local torso = first(char, "UpperTorso", "Torso")
        local parts = bodyParts(char)
        if name == "Anime-style" then
            hideAccessories(char)
            local skin, navy = Color3.fromRGB(255, 224, 189), Color3.fromRGB(28, 36, 90)
            for _, p in ipairs(parts) do
                paint(p, (p == head) and skin or navy, Enum.Material.SmoothPlastic, 0)
            end
            if head then
                local s = head.Size
                local blue, glow = Color3.fromRGB(80, 170, 255), Color3.fromRGB(255, 255, 255)
                addPart(head, "Part", Vector3.new(s.X * 1.1, s.Y * 0.45, s.Z * 1.1), CFrame.new(0, s.Y * 0.5, 0), blue)
                addPart(head, "Part", Vector3.new(s.X * 0.25, s.Y * 0.8, s.X * 0.25), CFrame.new(0, s.Y * 1.0, 0), blue)
                addPart(head, "Part", Vector3.new(s.X * 0.25, s.Y * 0.7, s.X * 0.25), CFrame.new(s.X * 0.35, s.Y * 0.85, 0) * CFrame.Angles(0, 0, math.rad(-25)), blue)
                addPart(head, "Part", Vector3.new(s.X * 0.25, s.Y * 0.7, s.X * 0.25), CFrame.new(-s.X * 0.35, s.Y * 0.85, 0) * CFrame.Angles(0, 0, math.rad(25)), blue)
                addPart(head, "Part", Vector3.new(s.X * 0.22, s.Y * 0.3, 0.1), CFrame.new(s.X * 0.2, 0, -s.Z * 0.5), glow, nil, BALL)
                addPart(head, "Part", Vector3.new(s.X * 0.22, s.Y * 0.3, 0.1), CFrame.new(-s.X * 0.2, 0, -s.Z * 0.5), glow, nil, BALL)
            end
        elseif name == "Robot" then
            hideAccessories(char)
            for _, p in ipairs(parts) do
                paint(p, Color3.fromRGB(160, 170, 185), Enum.Material.Metal, 0)
            end
            if head then
                local s = head.Size
                addPart(head, "Part", Vector3.new(s.X * 0.9, s.Y * 0.3, 0.1), CFrame.new(0, s.Y * 0.05, -s.Z * 0.5), Color3.fromRGB(0, 230, 255))
                addPart(head, "Part", Vector3.new(0.1, s.Y * 0.5, 0.1), CFrame.new(0, s.Y * 0.75, 0), Color3.fromRGB(120, 125, 135), Enum.Material.Metal)
                addPart(head, "Part", Vector3.new(s.X * 0.2, s.X * 0.2, s.X * 0.2), CFrame.new(0, s.Y * 1.05, 0), Color3.fromRGB(255, 40, 40), nil, BALL)
            end
            if torso then
                addPart(torso, "Part", Vector3.new(0.5, 0.5, 0.15), CFrame.new(0, 0.3, -torso.Size.Z * 0.5), Color3.fromRGB(0, 230, 255), nil, BALL)
            end
        elseif name == "Ghost" then
            hideAccessories(char)
            for _, p in ipairs(parts) do
                paint(p, Color3.fromRGB(200, 230, 255), Enum.Material.ForceField, 0.35)
            end
        elseif name == "Golem" then
            hideAccessories(char)
            for _, p in ipairs(parts) do
                paint(p, (p == head) and Color3.fromRGB(70, 70, 76) or Color3.fromRGB(95, 95, 100), Enum.Material.Slate, 0)
            end
            for _, n in ipairs({ { "RightUpperArm", "Right Arm" }, { "LeftUpperArm", "Left Arm" } }) do
                local arm = first(char, n[1], n[2])
                if arm then
                    addPart(arm, "Part", Vector3.new(1.7, 1.7, 1.7), CFrame.new(0, arm.Size.Y * 0.5, 0), Color3.fromRGB(110, 110, 115), Enum.Material.Slate, BALL)
                end
            end
            if head then
                local s = head.Size
                local fire = Color3.fromRGB(255, 140, 30)
                addPart(head, "Part", Vector3.new(s.X * 0.22, s.Y * 0.18, 0.1), CFrame.new(s.X * 0.2, s.Y * 0.05, -s.Z * 0.5), fire)
                addPart(head, "Part", Vector3.new(s.X * 0.22, s.Y * 0.18, 0.1), CFrame.new(-s.X * 0.2, s.Y * 0.05, -s.Z * 0.5), fire)
            end
        elseif name == "Mummy" then
            hideAccessories(char)
            local wrap, dark = Color3.fromRGB(205, 180, 130), Color3.fromRGB(165, 135, 90)
            for _, p in ipairs(parts) do
                paint(p, wrap, Enum.Material.Fabric, 0)
                local sz = p.Size
                addPart(p, "Part", Vector3.new(sz.X * 1.04, 0.16, sz.Z * 1.04), CFrame.new(0, sz.Y * 0.2, 0) * CFrame.Angles(0, 0, math.rad(8)), dark, Enum.Material.Fabric)
                addPart(p, "Part", Vector3.new(sz.X * 1.04, 0.16, sz.Z * 1.04), CFrame.new(0, -sz.Y * 0.2, 0) * CFrame.Angles(0, 0, math.rad(-8)), dark, Enum.Material.Fabric)
            end
            if head then
                local s2 = head.Size
                addPart(head, "Part", Vector3.new(s2.X * 0.7, s2.Y * 0.12, 0.1), CFrame.new(0, s2.Y * 0.1, -s2.Z * 0.5), Color3.fromRGB(20, 15, 10), Enum.Material.SmoothPlastic)
            end
        elseif name == "King" then
            hideAccessories(char)
            local skin = Color3.fromRGB(234, 184, 146)
            local red, white, gold = Color3.fromRGB(190, 40, 40), Color3.fromRGB(235, 235, 235), Color3.fromRGB(255, 200, 50)
            for _, p in ipairs(parts) do
                local n = p.Name
                local c = red
                if p == head or string.find(n, "Hand", 1, true) then
                    c = skin
                elseif string.find(n, "Foot", 1, true) then
                    c = Color3.fromRGB(20, 20, 24)
                elseif string.find(n, "Leg", 1, true) then
                    c = white
                end
                paint(p, c, (c == white or c == red) and Enum.Material.Fabric or Enum.Material.SmoothPlastic, 0)
            end
            if head then
                local s2 = head.Size
                addPart(head, "Part", Vector3.new(s2.X * 1.05, s2.Y * 0.35, s2.Z * 1.05), CFrame.new(0, s2.Y * 0.6, 0), gold, Enum.Material.Metal)
                for _, dx in ipairs({ -0.38, 0, 0.38 }) do
                    addPart(head, "Part", Vector3.new(s2.X * 0.18, s2.Y * 0.4, s2.X * 0.18), CFrame.new(s2.X * dx, s2.Y * 0.95, 0), gold, Enum.Material.Metal)
                end
                addPart(head, "Part", Vector3.new(s2.X * 0.2, s2.X * 0.2, s2.X * 0.2), CFrame.new(0, s2.Y * 0.6, -s2.Z * 0.52), Color3.fromRGB(200, 20, 40), nil, BALL)
            end
            if torso then
                local t = torso.Size
                addPart(torso, "Part", Vector3.new(t.X * 1.05, 0.35, t.Z * 1.05), CFrame.new(0, t.Y * 0.1, 0) * CFrame.Angles(0, 0, math.rad(35)), Color3.fromRGB(30, 60, 170), Enum.Material.Fabric)
                addPart(torso, "Part", Vector3.new(t.X * 1.05, 0.3, t.Z * 1.05), CFrame.new(0, -t.Y * 0.35, 0), gold, Enum.Material.Metal)
                addPart(torso, "Part", Vector3.new(t.X * 1.3, t.Y * 2.1, 0.2), CFrame.new(0, -t.Y * 0.4, t.Z * 0.5 + 0.12), white, Enum.Material.Fabric)
                for _, sp in ipairs({ { -0.4, 0.2 }, { 0.3, -0.2 }, { 0, -0.7 }, { -0.35, -0.9 }, { 0.4, -0.8 } }) do
                    addPart(torso, "Part", Vector3.new(0.18, 0.28, 0.05), CFrame.new(t.X * sp[1], t.Y * sp[2], t.Z * 0.5 + 0.25), Color3.fromRGB(15, 15, 15), Enum.Material.SmoothPlastic)
                end
            end
        elseif name == "Demon" then
            hideAccessories(char)
            for _, p in ipairs(parts) do
                paint(p, (p == head) and Color3.fromRGB(165, 30, 35) or Color3.fromRGB(120, 18, 24), Enum.Material.SmoothPlastic, 0)
            end
        elseif name == "Angel" then
            hideAccessories(char)
            for _, p in ipairs(parts) do
                paint(p, (p == head) and Color3.fromRGB(240, 205, 175) or Color3.fromRGB(246, 246, 252), Enum.Material.SmoothPlastic, 0)
            end
        elseif name == "Custom RGB" then
            for _, p in ipairs(parts) do
                paint(p, Color3.new(1, 0, 0), Enum.Material.Neon, 0)
                rgbParts[#rgbParts + 1] = p
            end
        end
        decorate(name, char, head, torso)
    end

    function New.setModel(name)
        clearModel()
        CFG.Model.Name = name
        applyModel(name)
    end

    track(LocalPlayer.CharacterAdded:Connect(function()
        orig, added, rgbParts, rgbFx = {}, {}, {}, {} -- the old character is gone with its parts
        task.delay(0.8, function()
            if not unloaded and CFG.Model.Name ~= "Default" then
                pcall(applyModel, CFG.Model.Name)
            end
        end)
    end))

    -- ------------------------------------------------------------ main loop
    track(RunService.Heartbeat:Connect(safe("New", function(dt)
        local _, hum, root = getLive(LocalPlayer)

        if fireBtn then
            fireBtn.Visible = isTouch and State.Rapid
            upBtn.Visible = isTouch and State.Fly
            downBtn.Visible = isTouch and State.Fly
        end

        if State.HP and hum then
            if hpHum ~= hum then
                restoreHP()
                hpHum, hpOrig = hum, hum.MaxHealth
            end
            local v = CFG.HP.Value
            if hum.MaxHealth ~= v then hum.MaxHealth = v end
            if hum.Health ~= v then hum.Health = v end
        elseif hpHum then
            restoreHP()
        end

        if mark then
            local t = silentTarget
            local cam = Workspace.CurrentCamera
            if t and cam and State.Silent and CFG.Silent.Marker then
                local sp = cam:WorldToViewportPoint(t.pos)
                if sp.Z > 0 then
                    mark.Position = UDim2.fromOffset(sp.X, sp.Y)
                    markLabel.Text = t.char and t.char.Name or ""
                    local c = Color3.fromHSV((os.clock() * 0.4) % 1, 0.7, 1)
                    mark.UIStroke.Color = c
                    markLabel.TextColor3 = c
                    mark.Visible = true
                else
                    mark.Visible = false
                end
            else
                mark.Visible = false
            end
        end

        if State.Wallbang then
            wallTimer = wallTimer - dt
            if wallTimer <= 0 then
                wallTimer = 0.25
                refreshWall()
            end
        end

        if State.Fly and root and hum then
            local cam = Workspace.CurrentCamera
            local md = hum.MoveDirection
            local speed = CFG.Fly.Speed
            local move = Vector3.zero
            if md.Magnitude > 0 then
                move = md * speed
                if cam then
                    local look = cam.CFrame.LookVector
                    local flat = Vector3.new(look.X, 0, look.Z)
                    if flat.Magnitude > 0.05 then
                        local tilt = math.clamp(look.Y / flat.Magnitude, -2, 2)
                        move = move + Vector3.new(0, md:Dot(flat.Unit) * tilt * speed, 0)
                    end
                end
            end
            local up = upHeld or (not isTouch and UserInputService:IsKeyDown(Enum.KeyCode.Space))
            local down = downHeld or (not isTouch and UserInputService:IsKeyDown(Enum.KeyCode.LeftControl))
            if up then move = move + Vector3.new(0, speed, 0) end
            if down then move = move - Vector3.new(0, speed, 0) end
            root.AssemblyLinearVelocity = Vector3.zero
            root.CFrame = root.CFrame + move * dt
        end

        if State.Rapid and (fireHeld or (not isTouch and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1))) then
            fireAcc = fireAcc + dt
            local iv = 1 / math.max(CFG.Rapid.Rate, 1)
            local n = 0
            while fireAcc >= iv and n < 3 do
                fireAcc = fireAcc - iv
                n = n + 1
                activate()
            end
            if fireAcc > iv then fireAcc = 0 end
        else
            fireAcc = 0
        end

        local mass = State.Masskill
        if (mass or State.Telekill) and root then
            local list = enemies()
            if #list > 0 then
                if not killStart then killStart = root.CFrame end
                local pick
                if mass then
                    switchAcc = switchAcc + dt
                    if switchAcc >= CFG.Kill.Switch then
                        switchAcc = 0
                        massIdx = massIdx + 1
                    end
                    pick = list[(massIdx % #list) + 1]
                else
                    local best = math.huge
                    for _, e in ipairs(list) do
                        local d = (e.root.Position - root.Position).Magnitude
                        if d < best then best, pick = d, e end
                    end
                end
                local tr = pick.root
                local behind = (tr.CFrame * CFrame.new(0, 0, CFG.Kill.Distance)).Position
                root.CFrame = CFrame.lookAt(behind, Vector3.new(tr.Position.X, behind.Y, tr.Position.Z))
                root.AssemblyLinearVelocity = Vector3.zero
                killAcc = killAcc + dt
                if killAcc >= 1 / math.max(CFG.Kill.Rate, 1) then
                    killAcc = 0
                    activate()
                end
            end
        elseif killStart then
            if root then root.CFrame = killStart end
            killStart = nil
        end

        if #rgbParts > 0 then
            rgbT = rgbT + dt * 0.5
            local fxCol = Color3.fromHSV(rgbT % 1, 1, 1)
            for _, o in ipairs(rgbFx) do
                if o.Parent then
                    if o:IsA("PointLight") then
                        o.Color = fxCol
                    elseif o:IsA("Highlight") then
                        o.OutlineColor = fxCol
                    else
                        o.Color = ColorSequence.new(fxCol)
                    end
                end
            end
            for i, p in ipairs(rgbParts) do
                if p.Parent then
                    p.Color = Color3.fromHSV((rgbT + i * 0.07) % 1, 1, 1)
                end
            end
        end
    end)))

    function New.cleanup()
        clearModel()
        restoreHP()
        if killStart then
            local _, _, root = getLive(LocalPlayer)
            if root then root.CFrame = killStart end
            killStart = nil
        end
        if controls then
            controls:Destroy()
            controls = nil
        end
    end
    New.MODELS = MODELS
end)
if not okNew then
    warn("[Aero] v1.8 extras failed to start: " .. tostring(errNew))
    toast("[Aero] extras failed: " .. string.sub(tostring(errNew), 1, 160))
end
New.MODELS = New.MODELS or { "Default" }
New.setModel = New.setModel or function() end
New.cleanup = New.cleanup or function() end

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
    if name == "NoClip" and not State.NoClip then
        restoreNoClip()
    end
    if name == "Fullbright" and not State.Fullbright then
        restoreVisuals()
    end
    if name == "Jump" and not State.Jump then
        Extras.restoreJump()
    end
    if name == "Gravity" and not State.Gravity then
        Extras.restoreGravity()
    end
    if name == "NoExplosion" then
        Extras.setNoExplosion(State.NoExplosion)
    end
    if name == "NoAds" then
        Extras.setNoAds(State.NoAds)
    end
    if name == "ToolMods" and not State.ToolMods then
        Extras.restoreToolMods()
    end
    if name == "Fov" and not State.Fov and fovOrig then
        local cam = Workspace.CurrentCamera
        if cam then
            cam.FieldOfView = fovOrig
        end
        fovOrig = nil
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
-- Config: saves / loads every number, boolean and string setting plus the on/off
-- state of each feature to a JSON file (needs writefile / readfile in the executor).
-- ============================================================================
local HttpService = game:GetService("HttpService")
local CONFIG_FILE = "AeroKS_config.json"

local function saveConfig()
    if type(writefile) ~= "function" then
        warn("[Aero] this executor has no writefile")
        return
    end
    local out = { CFG = {}, State = {} }
    for section, tbl in pairs(CFG) do
        if type(tbl) == "table" and section ~= "Hotkeys" and section ~= "Rig" then
            local dst = {}
            for k, v in pairs(tbl) do
                local t = typeof(v)
                if t == "number" or t == "boolean" or t == "string" then
                    dst[k] = v
                end
            end
            out.CFG[section] = dst
        end
    end
    for k, v in pairs(State) do
        out.State[k] = v
    end
    writefile(CONFIG_FILE, HttpService:JSONEncode(out))
    print("[Aero] config saved to " .. CONFIG_FILE)
end

local function loadConfig()
    if type(readfile) ~= "function" or type(isfile) ~= "function" or not isfile(CONFIG_FILE) then
        warn("[Aero] no saved config (" .. CONFIG_FILE .. ")")
        return
    end
    local ok, data = pcall(function() return HttpService:JSONDecode(readfile(CONFIG_FILE)) end)
    if not ok or type(data) ~= "table" then
        warn("[Aero] the config file is unreadable")
        return
    end
    for section, tbl in pairs(data.CFG or {}) do
        local dst = CFG[section]
        if type(dst) == "table" and type(tbl) == "table" then
            for k, v in pairs(tbl) do
                if dst[k] ~= nil and typeof(dst[k]) == typeof(v) then
                    dst[k] = v
                end
            end
        end
    end
    if isTouch and CFG.Aim.Method == "Mouse" then
        CFG.Aim.Method = "Camera"
    end
    for name, on in pairs(data.State or {}) do
        if State[name] ~= nil and type(on) == "boolean" and State[name] ~= on then
            toggle(name)
        end
    end
    flushESP()
    refreshMenu()
    print("[Aero] config loaded")
end

-- ============================================================================
-- Game detection and presets. The name comes from MarketplaceService; the keyword
-- lists are a guess, not measured data. Misc > Mode forces a preset.
-- ============================================================================
local MarketplaceService = game:GetService("MarketplaceService")
local GameInfo = { Name = "(detecting...)", Kind = "Generic" }

local SHOOTER_WORDS = { "blockspin", "rivals", "killstreak", "fps", "shooter", "gun" }
local PRESETS = {
    Shooter = { espNPC = false, aimNPC = false, mapWide = false, espDist = 1500 },
    TowerDefense = { espNPC = true, aimNPC = true, mapWide = true, espDist = 3000 },
    Generic = { espNPC = false, aimNPC = false, mapWide = false, espDist = 1500 },
}

local function classify(name)
    local n = string.lower(name)
    if n:find("tower defen", 1, true) or n:find("%f[%a]td%f[%A]") then
        return "TowerDefense"
    end
    for _, w in ipairs(SHOOTER_WORDS) do
        if n:find(w, 1, true) then
            return "Shooter"
        end
    end
    return "Generic"
end

local function applyKind(kind)
    local p = PRESETS[kind] or PRESETS.Generic
    CFG.ESP.NPCs, CFG.Aim.NPCs, CFG.NPC.MapWide, CFG.ESP.MaxDistance = p.espNPC, p.aimNPC, p.mapWide, p.espDist
    GameInfo.Kind = PRESETS[kind] and kind or "Generic"
    flushESP()
    refreshMenu()
end

local function setMode(mode)
    CFG.Game.Mode = mode
    applyKind(mode == "Auto" and classify(GameInfo.Name) or mode)
end

local function detectGame()
    local ok, info = pcall(function() return MarketplaceService:GetProductInfo(game.PlaceId) end)
    local name = ok and type(info) == "table" and info.Name or nil
    if type(name) ~= "string" or name == "" then
        name = tostring(game.Name)
    end
    GameInfo.Name = name
    print(("[Aero] game: %q -> preset %s (mode %s)"):format(name, classify(name), CFG.Game.Mode))
    setMode(CFG.Game.Mode)
end

-- ============================================================================
-- Learn shots: measures which channel the game's gun uses (see the header comment).
-- ============================================================================
local function learnShots()
    if learn.active then return end
    if not silentAvailable then
        learn.status = "Learn: this executor has no hookmetamethod."
        warn("[Aero] learn needs hookmetamethod / getnamecallmethod")
        refreshMenu()
        return
    end
    ensureIndexHook()
    learn.idle, learn.shoot, learn.remIdle, learn.remShoot, learn.remArgs = {}, {}, {}, {}, {}
    learn.found = nil
    learn.phase = "idle"
    learn.active = true
    task.spawn(function()
        learn.status = "Learn 1/2: do NOT shoot for 3 s (gun in hand)."
        refreshMenu()
        task.wait(3)
        if unloaded then return end
        learn.phase = "shoot"
        learn.status = "Learn 2/2: SHOOT NOW for 6 s (tap fire many times)."
        refreshMenu()
        task.wait(6)
        learn.active = false
        if unloaded then return end

        local lines = { ("[Aero learn] v%s %q"):format(VERSION, GameInfo.Name) }
        local found, used = {}, {}
        for _, ch in ipairs({ "Raycast", "ScreenRay", "MouseHit" }) do
            local idle = (learn.idle[ch] or 0) * 2 -- 3 s of idle scaled to the 6 s shooting window
            local shoot = learn.shoot[ch] or 0
            local hit = shoot >= idle * 1.5 + 3
            found[ch] = hit
            if hit then used[#used + 1] = ch end
            lines[#lines + 1] = ("%s: idle(x2)=%d shooting=%d -> %s"):format(ch, idle, shoot, hit and "USED when shooting" or "no change")
        end
        local remotes = {}
        for remote, n in pairs(learn.remShoot) do
            local idle = (learn.remIdle[remote] or 0) * 2
            if n >= idle * 1.5 + 2 then
                local okName, full = pcall(function() return remote:GetFullName() end)
                remotes[#remotes + 1] = { n, ("remote %s | shots=%d idle(x2)=%d args=(%s)"):format(
                    okName and full or tostring(remote), n, idle, learn.remArgs[remote] or "") }
            end
        end
        table.sort(remotes, function(a, b) return a[1] > b[1] end)
        for i = 1, math.min(#remotes, 8) do
            lines[#lines + 1] = remotes[i][2]
        end

        learn.found = found
        if #used > 0 then
            learn.status = "Learn done: the game uses " .. table.concat(used, ", ") .. ". Tap 'Apply learned'."
        elseif #remotes > 0 then
            learn.status = "Learn done: shots go through RemoteEvents (report copied). Silent aim cannot redirect those."
        else
            learn.status = "Learn done: no shot signal. Equip a gun, shoot more, try again."
        end
        local report = table.concat(lines, "\n")
        print(report)
        if type(setclipboard) == "function" then
            pcall(setclipboard, report)
        end
        refreshMenu()
    end)
end

local function applyLearned()
    local f = learn.found
    if not f or not (f.Raycast or f.ScreenRay or f.MouseHit) then
        warn("[Aero] nothing learned yet: run 'Learn shots' first (it must find a channel)")
        return
    end
    CFG.Silent.Raycast = f.Raycast == true
    CFG.Silent.ScreenRay = f.ScreenRay == true
    CFG.Silent.MouseHit = f.MouseHit == true
    if CFG.Silent.MouseHit then
        ensureIndexHook()
    end
    learn.status = "Applied. Turn Silent aim on."
    refreshMenu()
end

-- ============================================================================
-- Detect mob folder: samples every Folder / Model that holds Model children twice,
-- one second apart, and picks the container whose children moved the most. Nothing
-- is guessed; start a wave first so the mobs are walking.
-- ============================================================================
local function detectMobFolder()
    task.spawn(function()
        local snap, containers = {}, {}
        for _, d in ipairs(Workspace:GetDescendants()) do
            local cls = d.ClassName
            if (cls == "Folder" or cls == "Model") and d ~= LocalPlayer.Character then
                local kids
                for _, c in ipairs(d:GetChildren()) do
                    if c.ClassName == "Model" and not Players:GetPlayerFromCharacter(c) then
                        kids = kids or {}
                        kids[#kids + 1] = c
                    end
                end
                if kids then
                    containers[d] = kids
                    for _, m in ipairs(kids) do
                        snap[m] = m:GetPivot().Position
                    end
                end
            end
        end
        task.wait(1)
        if unloaded then return end
        local ranked = {}
        for d, kids in pairs(containers) do
            local moved = 0
            for _, m in ipairs(kids) do
                if m.Parent and snap[m] and (m:GetPivot().Position - snap[m]).Magnitude > 0.5 then
                    moved = moved + 1
                end
            end
            if moved > 0 and d.Parent then
                ranked[#ranked + 1] = { moved, #kids, d }
            end
        end
        table.sort(ranked, function(a, b) return a[1] > b[1] end)
        if #ranked == 0 then
            warn("[Aero] no moving Models found: start a wave (mobs walking) and try again")
            return
        end
        for i = 1, math.min(#ranked, 5) do
            local r = ranked[i]
            print(("[Aero] mob folder candidate #%d: %s | %d/%d models moved"):format(i, r[3]:GetFullName(), r[1], r[2]))
        end
        local full = ranked[1][3]:GetFullName()
        local prefix = Workspace.Name .. "."
        CFG.NPC.Folder = string.sub(full, 1, #prefix) == prefix and string.sub(full, #prefix + 1) or full
        CFG.ESP.NPCs = true
        CFG.Aim.NPCs = true
        print("[Aero] mob folder set to: " .. CFG.NPC.Folder)
        refreshMenu()
    end)
end

-- Log touches: for 12 s prints every part your character touches (e.g. the yellow
-- Shelf circle) so its real name / path can be read instead of guessed.
local function logTouches()
    local _, _, root = getLive(LocalPlayer)
    local char = LocalPlayer.Character
    if not char then return end
    local lines, seen = { "[Aero touches] walk onto the Shelf circle now (12 s)" }, {}
    print(lines[1])
    local cs = {}
    for _, d in ipairs(char:GetDescendants()) do
        if d:IsA("BasePart") then
            cs[#cs + 1] = d.Touched:Connect(function(other)
                if not other:IsDescendantOf(char) and not seen[other] then
                    seen[other] = true
                    local l = ("TOUCH %s | size=%s canCollide=%s"):format(other:GetFullName(), tostring(other.Size), tostring(other.CanCollide))
                    lines[#lines + 1] = l
                    print("[Aero] " .. l)
                end
            end)
        end
    end
    task.delay(12, function()
        for _, c in ipairs(cs) do c:Disconnect() end
        if type(setclipboard) == "function" then
            pcall(setclipboard, table.concat(lines, "\n"))
        end
        print("[Aero] touch log done (" .. (#lines - 1) .. " parts, copied if possible)")
    end)
end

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
local THEMES = {
    Purple = { 130, 100, 255, 80, 170, 255 },
    Blue = { 60, 140, 255, 90, 220, 255 },
    Red = { 235, 70, 90, 255, 140, 90 },
    Green = { 60, 200, 120, 120, 230, 90 },
    Pink = { 255, 90, 190, 190, 120, 255 },
    Crimson = { 235, 60, 75, 255, 130, 100 },
}
do
    local t = THEMES[genv.AeroTheme or "Crimson"]
    if t then
        COLORS.accent = Color3.fromRGB(t[1], t[2], t[3])
        COLORS.accent2 = Color3.fromRGB(t[4], t[5], t[6])
    end
end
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
    return g
end

local function rainbowSequence()
    local pts = {}
    local cols = { Color3.fromRGB(255, 60, 60), Color3.fromRGB(255, 220, 60), Color3.fromRGB(70, 255, 120),
        Color3.fromRGB(60, 220, 255), Color3.fromRGB(110, 90, 255), Color3.fromRGB(255, 80, 220), Color3.fromRGB(255, 60, 60) }
    for i, c in ipairs(cols) do
        pts[i] = ColorSequenceKeypoint.new((i - 1) / (#cols - 1), c)
    end
    return ColorSequence.new(pts)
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
    circle.BackgroundColor3 = COLORS.accent2
    circle.BackgroundTransparency = 0.94
    circle.BorderSizePixel = 0
    circle.Visible = false
    circle.Size = UDim2.fromOffset(CFG.Aim.FOVRadius * 2, CFG.Aim.FOVRadius * 2)
    circle.Position = UDim2.fromScale(0.5, 0.5)
    circle.Parent = gui
    local cc = Instance.new("UICorner")
    cc.CornerRadius = UDim.new(1, 0)
    cc.Parent = circle
    local cs = makeStroke(circle, COLORS.accent2, CFG.Circle.Thickness)
    cs.Transparency = 0.05
    local cg = Instance.new("UIGradient")
    cg.Color = rainbowSequence()
    cg.Enabled = false
    cg.Parent = cs
    local dot = Instance.new("Frame")
    dot.AnchorPoint = Vector2.new(0.5, 0.5)
    dot.Position = UDim2.fromScale(0.5, 0.5)
    dot.Size = UDim2.fromOffset(5, 5)
    dot.BackgroundColor3 = Color3.new(1, 1, 1)
    dot.BorderSizePixel = 0
    dot.Parent = circle
    local dc = Instance.new("UICorner")
    dc.CornerRadius = UDim.new(1, 0)
    dc.Parent = dot
    hud.circle, hud.circleStroke, hud.circleGrad, hud.circleDot = circle, cs, cg, dot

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
    window.BackgroundColor3 = Color3.new(1, 1, 1) -- the gradient below supplies the colour
    window.BackgroundTransparency = CFG.Menu.Opacity
    window.BorderSizePixel = 0
    window.Visible = CFG.Start.Menu
    window.Parent = gui
    rounded(window, 14)
    gradient(window, COLORS.accent:Lerp(Color3.new(0, 0, 0), 0.86), Color3.fromRGB(11, 11, 15), 90)
    local ws = makeStroke(window, Color3.new(1, 1, 1), 1.5) -- coloured by the gradient below
    ws.Transparency = 0.25
    hud.seqNormal = ColorSequence.new(COLORS.accent, COLORS.accent2)
    hud.seqRainbow = rainbowSequence()
    hud.winGrad = Instance.new("UIGradient")
    hud.winGrad.Color = hud.seqNormal
    hud.winGrad.Parent = ws
    local uiScale = Instance.new("UIScale")
    uiScale.Scale = CFG.Menu.Scale
    uiScale.Parent = window
    hud.uiScale = uiScale
    hud.window = window

    local winPos = window.Position
    local function setWindow(v)
        if v == window.Visible then return end
        if v then
            window.Position = winPos - UDim2.fromOffset(26, 0)
            window.Visible = true
            TweenService:Create(window, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = winPos }):Play()
        else
            window.Visible = false
        end
    end
    hud.toggleWindow = function() setWindow(not window.Visible) end

    -- A modal button frees the cursor while the menu is open on PC games that lock the mouse.
    local modal = Instance.new("TextButton")
    modal.Size = UDim2.fromOffset(0, 0)
    modal.BackgroundTransparency = 1
    modal.Text = ""
    modal.Modal = true
    modal.Parent = window

    -- Header.
    local header = Instance.new("Frame")
    header.Size = UDim2.new(1, 0, 0, 46)
    header.BackgroundColor3 = Color3.new(1, 1, 1)
    header.BorderSizePixel = 0
    header.Parent = window
    rounded(header, 12)
    hud.headGrad = gradient(header, COLORS.accent, COLORS.accent2, 0)
    local title = newLabel(header, 'AERO <font size="12" color="#E1E1FF">universal</font>', 22, Color3.new(1, 1, 1), Enum.Font.GothamBold)
    title.RichText = true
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
    track(closeBtn.MouseButton1Click:Connect(function() setWindow(false) end))
    local headLine = Instance.new("Frame") -- thin accent line under the header
    headLine.Position = UDim2.new(0, 14, 0, 46)
    headLine.Size = UDim2.new(1, -28, 0, 2)
    headLine.BackgroundColor3 = Color3.new(1, 1, 1)
    headLine.BorderSizePixel = 0
    headLine.Parent = window
    gradient(headLine, COLORS.accent, COLORS.accent2, 0)

    -- Floating button that opens / closes the window (the only menu key on a phone).
    local fab = Instance.new("TextButton")
    fab.AnchorPoint = Vector2.new(0.5, 0)
    fab.Position = UDim2.new(0.68, 0, 0, 14) -- free spot between the avatar icon and the money bar
    fab.Size = UDim2.fromOffset(46, 46)
    fab.BackgroundColor3 = Color3.new(1, 1, 1)
    fab.TextColor3 = Color3.new(1, 1, 1)
    fab.Font = Enum.Font.GothamBold
    fab.TextSize = 13
    fab.Text = "AERO"
    fab.Parent = gui
    rounded(fab, 23)
    hud.fabGrad = gradient(fab, COLORS.accent, COLORS.accent2, 45)
    makeStroke(fab, Color3.new(1, 1, 1), 1.5).Transparency = 0.4
    track(fab.MouseButton1Click:Connect(function() setWindow(not window.Visible) end))

    -- Tabs.
    local tabNames = { "ESP", "Aim", "Move", "Visual", "Misc" }
    local tabBar = Instance.new("Frame")
    tabBar.Position = UDim2.new(0, 8, 1, -40)
    tabBar.Size = UDim2.new(1, -16, 0, 32)
    tabBar.BackgroundTransparency = 1
    tabBar.Parent = window
    local tabLayout = Instance.new("UIListLayout")
    tabLayout.FillDirection = Enum.FillDirection.Horizontal
    tabLayout.Padding = UDim.new(0, 4)
    tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
    tabLayout.Parent = tabBar

    local pages, tabBtns, tabGrads = {}, {}, {}
    local function selectTab(name)
        for n, p in pairs(pages) do
            p.Visible = (n == name)
        end
        for n, b in pairs(tabBtns) do
            b.BackgroundColor3 = (n == name) and Color3.new(1, 1, 1) or COLORS.row -- white lets the gradient show its colours
            b.TextColor3 = (n == name) and Color3.new(1, 1, 1) or COLORS.sub
            tabGrads[n].Enabled = (n == name)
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
        tabGrads[name] = gradient(b, COLORS.accent, COLORS.accent2, 0)
        tabGrads[name].Enabled = false
        tabBtns[name] = b
        track(b.MouseButton1Click:Connect(function() selectTab(name) end))

        local page = Instance.new("ScrollingFrame")
        page.Position = UDim2.fromOffset(0, 54)
        page.Size = UDim2.new(1, 0, 1, -122)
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

    local footer = newLabel(window, "", 12, COLORS.sub, Enum.Font.GothamBold, Enum.TextXAlignment.Center)
    footer.RichText = true
    footer.Position = UDim2.new(0, 8, 1, -64)
    footer.Size = UDim2.new(1, -16, 0, 22)
    refreshers[#refreshers + 1] = function()
        local function chip(label, on)
            return ('<font color="%s">%s</font>'):format(on and "#46C882" or "#6A6A80", label)
        end
        footer.Text = chip("ESP", State.ESP) .. "   " .. chip("AIM", State.Aim) .. "   " .. chip("SILENT", State.Silent)
            .. "   " .. chip("ANTI-AIM", State.AntiAim) .. "   " .. chip("RAPID", State.Rapid)
            .. "   " .. chip("FLY", State.Fly)
    end

    local function addHeader(text)
        local l = newLabel(curPage, string.upper(text), 12, COLORS.accent2, Enum.Font.GothamBold)
        l.Size = UDim2.new(1, 0, 0, 24)
        local pad = Instance.new("UIPadding")
        pad.PaddingLeft = UDim.new(0, 10)
        pad.Parent = l
        local bar = Instance.new("Frame")
        bar.AnchorPoint = Vector2.new(0, 0.5)
        bar.Position = UDim2.new(0, -10, 0.5, 0)
        bar.Size = UDim2.new(0, 3, 0.7, 0)
        bar.BackgroundColor3 = Color3.new(1, 1, 1)
        bar.BorderSizePixel = 0
        bar.Parent = l
        rounded(bar, 2)
        gradient(bar, COLORS.accent, COLORS.accent2, 90)
    end

    local function addNote(text)
        local l = newLabel(curPage, text, 12, COLORS.sub, Enum.Font.Gotham)
        l.Size = UDim2.new(1, 0, 0, math.max(34, math.ceil(#text / 40) * 15 + 4))
        l.TextWrapped = true
        l.TextYAlignment = Enum.TextYAlignment.Top
    end

    local function addInfo(get)
        local l = newLabel(curPage, "", 12, COLORS.sub, Enum.Font.Gotham)
        l.Size = UDim2.new(1, 0, 0, 48)
        l.TextWrapped = true
        l.TextYAlignment = Enum.TextYAlignment.Top
        local function refresh()
            l.Text = get()
        end
        refreshers[#refreshers + 1] = refresh
        refresh()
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
        makeStroke(btn, COLORS.accent, 1).Transparency = 0.82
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

        local built = false
        local function refresh()
            local on = get()
            local col = on and COLORS.on or COLORS.off
            local pos = on and UDim2.new(1, -19, 0.5, 0) or UDim2.new(0, 3, 0.5, 0)
            local rowCol = on and COLORS.row:Lerp(COLORS.accent, 0.22) or COLORS.row -- enabled rows glow in the theme colour
            local strokeTr = on and 0.4 or 0.82
            local st = btn:FindFirstChildOfClass("UIStroke")
            if built then
                local info = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
                TweenService:Create(pill, info, { BackgroundColor3 = col }):Play()
                TweenService:Create(knob, info, { Position = pos }):Play()
                TweenService:Create(btn, info, { BackgroundColor3 = rowCol }):Play()
                if st then TweenService:Create(st, info, { Transparency = strokeTr }):Play() end
            else
                pill.BackgroundColor3 = col
                knob.Position = pos
                btn.BackgroundColor3 = rowCol
                if st then st.Transparency = strokeTr end
                built = true
            end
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
        makeStroke(holder, COLORS.accent, 1).Transparency = 0.82
        local barBg = Instance.new("Frame")
        barBg.Position = UDim2.new(0, 46, 1, -7)
        barBg.Size = UDim2.new(1, -92, 0, 3)
        barBg.BackgroundColor3 = COLORS.off
        barBg.BorderSizePixel = 0
        barBg.Parent = holder
        rounded(barBg, 2)
        local barFill = Instance.new("Frame")
        barFill.Size = UDim2.fromScale(0, 1)
        barFill.BackgroundColor3 = Color3.new(1, 1, 1)
        barFill.BorderSizePixel = 0
        barFill.Parent = barBg
        rounded(barFill, 2)
        gradient(barFill, COLORS.accent, COLORS.accent2, 0)

        local label = newLabel(holder, "", 15, COLORS.text, Enum.Font.GothamMedium, Enum.TextXAlignment.Center)
        label.Position = UDim2.fromOffset(44, 0)
        label.Size = UDim2.new(1, -88, 1, 0)

        local function refresh()
            label.Text = ("%s: %g"):format(text, get())
            barFill.Size = UDim2.fromScale(math.clamp((get() - min) / (max - min), 0, 1), 1)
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
        btn.BackgroundColor3 = Color3.new(1, 1, 1)
        gradient(btn, COLORS.accent, COLORS.accent2, 0)
        local l = newLabel(btn, text, 15, Color3.new(1, 1, 1), Enum.Font.GothamBold, Enum.TextXAlignment.Center)
        l.Size = UDim2.fromScale(1, 1)
        track(btn.MouseButton1Click:Connect(function()
            local ok, err = pcall(fn)
            if not ok then
                local msg = ("[Aero] %s failed: %s"):format(text, tostring(err))
                warn(msg)
                toast(string.sub(msg, 1, 200))
            end
        end))
    end

    local function stateToggle(name)
        return function(v)
            if State[name] ~= v then toggle(name) end
        end
    end
    local function applyEspPreset(p)
        local E = CFG.ESP
        E.Preset = p
        if p == "Glow" then
            E.Chams, E.Box, E.Skeleton, E.FillAlpha = true, false, false, 1
        elseif p == "Box" then
            E.Chams, E.Box, E.Skeleton, E.Style, E.FillAlpha = false, true, false, "Box", 0.72
        elseif p == "Skeleton" then
            E.Chams, E.Box, E.Skeleton = false, false, true
        elseif p == "All" then
            E.Chams, E.Box, E.Skeleton, E.Style, E.FillAlpha = true, true, true, "Corners", 0.72
        end
        flushESP()
        refreshMenu()
    end
    local function espFlag(name)
        return function(v)
            CFG.ESP[name] = v
            CFG.ESP.Preset = "Custom"
            flushESP()
        end
    end

    -- ESP tab
    use("ESP")
    addHeader("Wallhack")
    addToggle("ESP", function() return State.ESP end, stateToggle("ESP"))
    addCycle("ESP look", { "Custom", "Glow", "Box", "Skeleton", "All" }, function() return CFG.ESP.Preset end, applyEspPreset)
    addNote("Glow = neon outline of the body, Box = framed card with health bar, Skeleton = bones + head ring (also for NPC / TD mobs), All = everything.")
    addToggle("Chams", function() return CFG.ESP.Chams end, espFlag("Chams"))
    addToggle("Chams outline only (glow)", function() return CFG.ESP.FillAlpha >= 1 end, function(v)
        CFG.ESP.FillAlpha = v and 1 or 0.72
        CFG.ESP.Preset = "Custom"
        flushESP()
    end)
    addToggle("Skeleton", function() return CFG.ESP.Skeleton end, espFlag("Skeleton"))
    addToggle("Box + health bar", function() return CFG.ESP.Box end, espFlag("Box"))
    addToggle("Name", function() return CFG.ESP.Name end, espFlag("Name"))
    addToggle("Health text", function() return CFG.ESP.Health end, espFlag("Health"))
    addToggle("Distance", function() return CFG.ESP.Distance end, espFlag("Distance"))
    addCycle("Box style", { "Corners", "Box" }, function() return CFG.ESP.Style end, function(v)
        CFG.ESP.Style = v
        flushESP()
    end)
    addToggle("Visibility colors (green = visible)", function() return CFG.ESP.VisColors end, function(v) CFG.ESP.VisColors = v end)
    addToggle("RGB ESP", function() return CFG.ESP.Rainbow end, function(v) CFG.ESP.Rainbow = v end)
    addToggle("Tracers", function() return CFG.ESP.Tracers end, espFlag("Tracers"))
    addToggle("Team check", function() return CFG.ESP.TeamCheck end, function(v) CFG.ESP.TeamCheck = v end)
    addToggle("Show NPCs / mobs", function() return CFG.ESP.NPCs end, espFlag("NPCs"))
    addToggle("Map-wide NPC scan (TD mobs)", function() return CFG.NPC.MapWide end, function(v) CFG.NPC.MapWide = v end)
    addStepper("Max NPCs shown", 5, 150, 5, function() return CFG.NPC.Max end, function(v) CFG.NPC.Max = v end)
    addInfo(function() return "Mob folder: " .. (CFG.NPC.Folder == "" and "(none)" or CFG.NPC.Folder) end)
    addAction("Detect mob folder (mobs must be walking)", detectMobFolder)
    addAction("Clear mob folder", function() CFG.NPC.Folder = "" refreshMenu() end)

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
    addHeader("Aim circle")
    addToggle("Show circle", function() return CFG.Aim.ShowCircle end, function(v) CFG.Aim.ShowCircle = v end)
    addToggle("RGB circle", function() return CFG.Circle.RGB end, function(v) CFG.Circle.RGB = v end)
    addStepper("RGB speed", 0.1, 2, 0.1, function() return CFG.Circle.Speed end, function(v) CFG.Circle.Speed = v end)
    addCycle("Circle color", CIRCLE_NAMES, function() return CFG.Circle.Color end, function(v) CFG.Circle.Color = v end)
    addStepper("Circle thickness", 1, 6, 1, function() return CFG.Circle.Thickness end, function(v) CFG.Circle.Thickness = v end)
    addToggle("Center dot", function() return CFG.Circle.Dot end, function(v) CFG.Circle.Dot = v end)
    addHeader("Fast fire and wallbang")
    addToggle("Rapid fire (hold FIRE / mouse)", function() return State.Rapid end, stateToggle("Rapid"))
    addStepper("Shots per second", 1, 60, 1, function() return CFG.Rapid.Rate end, function(v) CFG.Rapid.Rate = v end)
    addToggle("Wallbang (shoot through walls)", function() return State.Wallbang end, stateToggle("Wallbang"))
    addNote("Rapid fire re-activates your tool; wallbang makes your ray checks ignore walls. Both only work if the game trusts the client's hit check.")
    addHeader("Telekill / Masskill")
    addToggle("Telekill (nearest enemy)", function() return State.Telekill end, stateToggle("Telekill"))
    addToggle("Masskill (cycle all enemies)", function() return State.Masskill end, stateToggle("Masskill"))
    addStepper("Distance behind (studs)", 1, 10, 1, function() return CFG.Kill.Distance end, function(v) CFG.Kill.Distance = v end)
    addStepper("Attacks per second", 1, 30, 1, function() return CFG.Kill.Rate end, function(v) CFG.Kill.Rate = v end)
    addStepper("Switch target (s)", 0.05, 1, 0.05, function() return CFG.Kill.Switch end, function(v) CFG.Kill.Switch = v end)
    addNote("Teleports you behind the target and activates the equipped tool. Turn it off to return to where you started.")
    addHeader("Aim assist (more)")
    addToggle("Include NPCs", function() return CFG.Aim.NPCs end, function(v) CFG.Aim.NPCs = v end)
    addToggle("Team check", function() return CFG.Aim.TeamCheck end, function(v) CFG.Aim.TeamCheck = v end)
    if not isTouch then
        addCycle("Hold key", { Enum.UserInputType.MouseButton2, Enum.KeyCode.LeftAlt, Enum.KeyCode.E, Enum.KeyCode.Q },
            function() return CFG.Aim.Key end, function(v) CFG.Aim.Key = v end)
        addCycle("Method", hasMouseMoveRel and { "Camera", "Mouse" } or { "Camera" },
            function() return CFG.Aim.Method end, function(v) CFG.Aim.Method = v end)
    end
    addHeader("Trigger bot")
    addToggle("Trigger bot", function() return State.Trigger end, stateToggle("Trigger"))
    addStepper("Trigger radius (px)", 4, 60, 2, function() return CFG.Trigger.Radius end, function(v) CFG.Trigger.Radius = v end)
    addStepper("Trigger delay (s)", 0.02, 0.5, 0.02, function() return CFG.Trigger.Delay end, function(v) CFG.Trigger.Delay = v end)
    addNote("Calls Tool:Activate() on your equipped Tool when a target is under the circle centre. Works only if the gun listens to Tool.Activated.")
    addHeader("Silent aim" .. (silentAvailable and "" or " (no hooks)"))
    addToggle("Silent aim", function() return State.Silent end, stateToggle("Silent"))
    addToggle("Bullet 360 (any direction)", function() return CFG.Silent.Wide end, function(v) CFG.Silent.Wide = v end)
    addToggle("360: need line of sight", function() return CFG.Silent.WideVisible end, function(v) CFG.Silent.WideVisible = v end)
    addToggle("Sticky target (no flipping)", function() return CFG.Silent.Sticky end, function(v) CFG.Silent.Sticky = v end)
    addCycle("Hit part", { "Aim", "Head", "Body", "Random" }, function() return CFG.Silent.HitPart end, function(v) CFG.Silent.HitPart = v end)
    addToggle("Target marker (ring + name)", function() return CFG.Silent.Marker end, function(v) CFG.Silent.Marker = v end)
    addToggle("Silent pauses camera aim", function() return CFG.Silent.PauseAim end, function(v) CFG.Silent.PauseAim = v end)
    addNote("Bullet 360 picks a visible enemy around you, wherever the camera points. With it off, Silent uses the circle. Silent aim needs the right hook channel: run 'Learn shots' once per game.")
    addStepper("Hit chance (%)", 0, 100, 5, function() return CFG.Silent.HitChance end, function(v) CFG.Silent.HitChance = v end)
    addToggle("Hook: raycasts (most guns)", function() return CFG.Silent.Raycast end, function(v) CFG.Silent.Raycast = v end)
    addToggle("Hook: camera ray", function() return CFG.Silent.ScreenRay end, function(v) CFG.Silent.ScreenRay = v end)
    addToggle("Hook: Mouse.Hit (old guns)", function() return CFG.Silent.MouseHit end, function(v)
        CFG.Silent.MouseHit = v
        if v then ensureIndexHook() end
    end)
    addAction("Learn shots (auto-detect hook)", learnShots)
    addAction("Apply learned", applyLearned)
    addInfo(function() return learn.status end)
    addToggle("Log remotes (console)", function() return CFG.Silent.LogRemotes end, function(v) CFG.Silent.LogRemotes = v end)
    addHeader("Tool values")
    addToggle("Ammo / cooldown values", function() return State.ToolMods end, stateToggle("ToolMods"))
    addAction("Scan tool values (hold the gun)", Extras.scanToolValues)
    addNote("Sets ammo-like values to 999 and cooldown / delay / reload / spread / recoil values to 0 on the tool you hold. Works only if the game reads them on the client.")

    -- Move tab
    use("Move")
    addHeader("Speed")
    addToggle("Speed", function() return State.Speed end, stateToggle("Speed"))
    addCycle("Speed mode", { "WalkSpeed", "CFrame" }, function() return CFG.Move.Mode end, function(v) CFG.Move.Mode = v end)
    addStepper("Speed value", 20, 350, 10, function() return CFG.Move.Value end, function(v) CFG.Move.Value = v end)
    addHeader("Fly")
    addToggle("Fly (UP / DOWN buttons)", function() return State.Fly end, stateToggle("Fly"))
    addStepper("Fly speed", 10, 300, 10, function() return CFG.Fly.Speed end, function(v) CFG.Fly.Speed = v end)
    addHeader("Health (local)")
    addToggle("Set my health", function() return State.HP end, stateToggle("HP"))
    addCycle("Health value", { 1, 5, 10, 25, 50, 100, 250, 500, 1000, 2500, 5000, 7500, 10000 }, function() return CFG.HP.Value end, function(v) CFG.HP.Value = v end)
    addNote("Changes the health number your own client shows (1 to 10000). The server keeps the real health: damage and death still follow the server.")
    addHeader("Jumping and air")
    addToggle("Bunny hop", function() return State.Bhop end, stateToggle("Bhop"))
    addToggle("Air jump", function() return State.AirJump end, stateToggle("AirJump"))
    addToggle("Edge jump", function() return State.EdgeJump end, stateToggle("EdgeJump"))
    addToggle("Air speed", function() return State.AirSpeed end, stateToggle("AirSpeed"))
    addStepper("Air speed value", 20, 350, 10, function() return CFG.Air.Speed end, function(v) CFG.Air.Speed = v end)
    addToggle("No-clip", function() return State.NoClip end, stateToggle("NoClip"))
    addHeader("Jump and gravity")
    addToggle("Jump power", function() return State.Jump end, stateToggle("Jump"))
    addStepper("Jump power value", 20, 400, 10, function() return CFG.Jump.Power end, function(v) CFG.Jump.Power = v end)
    addToggle("Gravity changer", function() return State.Gravity end, stateToggle("Gravity"))
    addStepper("Gravity (normal 196)", 0, 400, 10, function() return CFG.Gravity.Value end, function(v) CFG.Gravity.Value = v end)
    addHeader("Interaction")
    addToggle("Instant prompts (E / hold)", function() return State.Prompts end, stateToggle("Prompts"))
    addStepper("Hold time (s)", 0, 1, 0.05, function() return CFG.Prompts.Hold end, function(v) CFG.Prompts.Hold = v end)
    addCycle("Only prompts", { "All", "Grab a box" }, function() return CFG.Prompts.Filter end, function(v) CFG.Prompts.Filter = v end)
    addNote("Sets the hold time of prompts on your side (seen in the 6-SEVEN stocker job: 'Grab a box'). Re-approach the prompt after changing it. Works only if the server does not enforce the timer.")
    addHeader("Anti-aim")
    addToggle("Anti-aim", function() return State.AntiAim end, stateToggle("AntiAim"))
    addToggle("Visible spin (camera stays put)", function() return CFG.AntiAim.Visible end, function(v) CFG.AntiAim.Visible = v end)
    addCycle("Mode", { "Spin", "Tornado", "Hybrid", "Desync", "Lay", "Jitter", "Random", "Backward", "Sideways" },
        function() return CFG.AntiAim.Mode end, function(v) CFG.AntiAim.Mode = v end)
    addStepper("Desync range (studs)", 1, 10, 1, function() return CFG.AntiAim.DesyncRange end, function(v) CFG.AntiAim.DesyncRange = v end)
    addToggle("Ghost (shows the fake pose)", function() return CFG.AntiAim.Ghost end, function(v) CFG.AntiAim.Ghost = v end)
    addToggle("Pause while shooting", function() return CFG.AntiAim.PauseOnShoot end, function(v) CFG.AntiAim.PauseOnShoot = v end)
    addStepper("Pause time (s)", 0.1, 1, 0.05, function() return CFG.AntiAim.PauseTime end, function(v) CFG.AntiAim.PauseTime = v end)
    addCycle("Spin direction", { "Left", "Right", "Flip" }, function() return CFG.AntiAim.SpinDir end, function(v) CFG.AntiAim.SpinDir = v end)
    addStepper("Spin speed (deg/s)", 120, 3600, 120, function() return CFG.AntiAim.SpinSpeed end, function(v) CFG.AntiAim.SpinSpeed = v end)
    addStepper("Jitter angle (deg)", 15, 180, 15, function() return CFG.AntiAim.JitterAngle end, function(v) CFG.AntiAim.JitterAngle = v end)
    addNote("Desync, Hybrid and Lay change the position / pose other players receive; the purple ghost box shows it on your screen. Whether the game's hit detection uses that pose is untested: ask a friend to watch.")

    -- Visual tab
    use("Visual")
    addHeader("Camera")
    addToggle("Third person", function() return State.Third end, stateToggle("Third"))
    addStepper("Distance (studs)", 2, 120, 2, function() return CFG.Third.Distance end, function(v) CFG.Third.Distance = v end)
    addToggle("Show my body", function() return CFG.Third.ShowBody end, function(v) CFG.Third.ShowBody = v end)
    addHeader("View")
    addToggle("FOV", function() return State.Fov end, stateToggle("Fov"))
    addStepper("FOV value", 40, 120, 5, function() return CFG.Fov.Value end, function(v) CFG.Fov.Value = v end)
    addToggle("Aspect ratio", function() return State.Aspect end, stateToggle("Aspect"))
    addStepper("Aspect (1 = normal)", 0.4, 1.5, 0.05, function() return CFG.Aspect.Value end, function(v) CFG.Aspect.Value = v end)
    addToggle("Fullbright", function() return State.Fullbright end, stateToggle("Fullbright"))
    addStepper("Brightness", 1, 6, 0.5, function() return CFG.Visual.Brightness end, function(v) CFG.Visual.Brightness = v end)
    addToggle("Viewmodel offset", function() return State.ViewModel end, stateToggle("ViewModel"))
    addStepper("Viewmodel X", -3, 3, 0.1, function() return CFG.ViewModel.X end, function(v) CFG.ViewModel.X = v end)
    addStepper("Viewmodel Y", -3, 3, 0.1, function() return CFG.ViewModel.Y end, function(v) CFG.ViewModel.Y = v end)
    addStepper("Viewmodel Z", -3, 3, 0.1, function() return CFG.ViewModel.Z end, function(v) CFG.ViewModel.Z = v end)
    addHeader("Items and effects")
    addToggle("Item visible (tools / prompts)", function() return State.Items end, stateToggle("Items"))
    addCycle("Items", { "Both", "Tools", "Prompts" }, function() return CFG.Items.Kind end, function(v) CFG.Items.Kind = v end)
    addStepper("Item range (studs)", 50, 1000, 50, function() return CFG.Items.MaxDistance end, function(v) CFG.Items.MaxDistance = v end)
    addStepper("Max items shown", 5, 80, 5, function() return CFG.Items.Max end, function(v) CFG.Items.Max = v end)
    addToggle("No explosion (visual)", function() return State.NoExplosion end, stateToggle("NoExplosion"))
    addToggle("No ads (AdGui)", function() return State.NoAds end, stateToggle("NoAds"))
    addHeader("Character model (local)")
    addCycle("Model", New.MODELS, function() return CFG.Model.Name end, function(v) New.setModel(v) end)
    addNote("Only you see the model. Custom RGB = a body that cycles through every colour.")
    addCycle("Menu theme (on reload)", { "Crimson", "Purple", "Blue", "Red", "Green", "Pink" },
        function() return genv.AeroTheme or "Crimson" end, function(v) genv.AeroTheme = v end)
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
    addHeader("Game")
    addCycle("Mode", { "Auto", "Shooter", "TowerDefense", "Generic" }, function() return CFG.Game.Mode end, setMode)
    addInfo(function() return ("Detected: %s -> %s"):format(GameInfo.Name, GameInfo.Kind) end)
    addNote("Auto picks a preset from the game name. TowerDefense shows all mobs map-wide; Shooter and Generic show players only.")
    addHeader("Menu")
    addToggle("RGB menu", function() return CFG.Menu.RGB end, function(v) CFG.Menu.RGB = v end)
    addStepper("Menu size", 0.7, 1.1, 0.05, function() return CFG.Menu.Scale end, function(v)
        CFG.Menu.Scale = v
        uiScale.Scale = v
    end)
    addStepper("Menu opacity", 0, 0.6, 0.05, function() return CFG.Menu.Opacity end, function(v)
        CFG.Menu.Opacity = v
        window.BackgroundTransparency = v
    end)
    addHeader("Config")
    addAction("Save config", saveConfig)
    addAction("Load config", loadConfig)
    addHeader("Diagnostics")
    addAction("Scan nearby + copy report", scanNearby)
    addAction("Log touches 12 s (Shelf circle)", logTouches)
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
        toast("[Aero] menu failed: " .. string.sub(tostring(result), 1, 160))
    end
end

task.spawn(safe("DetectGame", detectGame))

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
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        aaPauseUntil = os.clock() + CFG.AntiAim.PauseTime
    end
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
        if hud.toggleWindow then
            hud.toggleWindow()
        end
    elseif k == hk.Unload then
        Unload()
    end
end))

Unload = function()
    if unloaded then return end
    unloaded = true
    for key in pairs(State) do
        State[key] = false
    end
    silentTarget = nil

    learn.active = false
    setMapWide(false)
    if H and H.impl == hookImpl then
        H.impl = nil -- the metamethod hook stays installed but passes every call straight through
    end
    local I = genv.AeroIndexHook
    if I and I.impl == indexImpl then
        I.impl = nil
    end
    pcall(function() RunService:UnbindFromRenderStep(FRAME_BIND) end)
    pcall(function() RunService:UnbindFromRenderStep(UNDO_BIND) end)
    pcall(function() RunService:UnbindFromRenderStep(AA_BIND) end)
    undoPull()
    aaRestore()
    restoreSpeed()
    restoreSkin()
    restorePrompts()
    restoreNoClip()
    restoreVisuals()
    Extras.restoreExtras()
    New.cleanup()
    if fovOrig and Workspace.CurrentCamera then
        Workspace.CurrentCamera.FieldOfView = fovOrig
    end

    for plr, e in pairs(entries) do
        destroyEntry(e)
        entries[plr] = nil
    end
    if aaGhost then aaGhost:Destroy() end
    if overlay then overlay:Destroy() end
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
if okNew and menuGui then -- a failure toast stays visible instead of being replaced
    toast("[Aero] v" .. VERSION .. " loaded - tap the AERO button", Color3.fromRGB(40, 130, 80))
end
print("[Aero] v" .. VERSION .. " loaded. Tap the AERO button for the menu."
    .. (isTouch and "" or " PC: RightShift menu, F1 ESP, F2 aim, F3 anti-aim, F4 silent, F6 speed, F7 third person, Delete unload."))
