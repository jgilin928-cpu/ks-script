--[[
    Aero script chooser (loader screen).
    Run this file: a screen appears, you tap the script you want, it is downloaded from
    GitHub and started. Works on phone (touch) and PC.

    Built-in entry:   Aero Universal  ->  jgilin928-cpu/ks-script / killstreak.lua
    Your own entries (optional, set BEFORE running this file):

        getgenv().AeroScripts = {
            { name = "My script", desc = "what it does", url  = "https://.../script.lua" },
            { name = "Other",     desc = "from GitHub",   repo = "USER/REPO", file = "x.lua", branch = "main" },
        }

    For GitHub entries the chooser first asks for the latest commit hash, because
    raw.githubusercontent.com caches branch URLs for a few minutes (falls back to the
    branch URL if the lookup fails). Nothing is downloaded until you tap an entry.
]]

local genv = (getgenv and getgenv()) or _G
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local MarketplaceService = game:GetService("MarketplaceService")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer = Players.LocalPlayer

local BUILTIN = {
    {
        name = "Aero Universal",
        desc = "ESP, aim, silent aim, anti-aim, speed, items. Any game.",
        repo = "jgilin928-cpu/ks-script",
        branch = "main",
        file = "killstreak.lua",
    },
    {
        name = "Chop a Tree and Grow an Egg",
        desc = "Auto buy animals (record a purchase), auto chop trees by zone.",
        repo = "jgilin928-cpu/ks-script",
        branch = "main",
        file = "chop.lua",
        place = 86473586185495, -- start place id from the game's Roblox page
    },
}

local list = {}
for _, s in ipairs(BUILTIN) do
    list[#list + 1] = s
end
if type(genv.AeroScripts) == "table" then
    for _, s in ipairs(genv.AeroScripts) do
        if type(s) == "table" and type(s.name) == "string" and (type(s.url) == "string" or type(s.repo) == "string") then
            list[#list + 1] = s
        end
    end
end

-- ----------------------------------------------------------------------------
-- Download
-- ----------------------------------------------------------------------------
local function fetch(url)
    local ok, body = pcall(function() return game:HttpGet(url) end)
    if ok and type(body) == "string" and #body > 0 then
        return body
    end
    return nil, tostring(body)
end

local function resolveUrl(s)
    if type(s.url) == "string" then
        return s.url
    end
    local branch = s.branch or "main"
    local ref = branch
    local api = fetch(("https://api.github.com/repos/%s/commits/%s"):format(s.repo, branch))
    if api then
        local ok, data = pcall(function() return HttpService:JSONDecode(api) end)
        if ok and type(data) == "table" and type(data.sha) == "string" and #data.sha == 40 then
            ref = data.sha
        end
    end
    return ("https://raw.githubusercontent.com/%s/%s/%s"):format(s.repo, ref, s.file or "main.lua")
end

-- returns nil on success, or an error message
local function download(s)
    local url = resolveUrl(s)
    local source, err = fetch(url)
    if not source then
        return "download failed: " .. tostring(err)
    end
    if source:match("^404") or source:sub(1, 1) == "<" then
        return "that address did not return a script"
    end
    local fn, compileError = loadstring(source)
    if not fn then
        return "script has a syntax error: " .. tostring(compileError)
    end
    return nil, fn
end

-- ----------------------------------------------------------------------------
-- GUI
-- ----------------------------------------------------------------------------
local function guiParent()
    if type(gethui) == "function" then
        local ok, h = pcall(gethui)
        if ok and h then return h end
    end
    local ok, cg = pcall(function() return game:GetService("CoreGui") end)
    if ok and cg then
        local probe = Instance.new("Folder")
        local okSet = pcall(function() probe.Parent = cg end)
        if okSet and probe.Parent == cg then
            probe:Destroy()
            return cg
        end
    end
    return LocalPlayer:WaitForChild("PlayerGui")
end

if genv.AeroChooser then
    pcall(genv.AeroChooser)
end

local COLORS = {
    text = Color3.fromRGB(240, 240, 250),
    sub = Color3.fromRGB(150, 150, 175),
    row = Color3.fromRGB(34, 32, 52),
    rowHover = Color3.fromRGB(48, 44, 76),
    accent = Color3.fromRGB(130, 100, 255),
    accent2 = Color3.fromRGB(80, 170, 255),
    bad = Color3.fromRGB(255, 110, 120),
    good = Color3.fromRGB(110, 235, 160),
}

local function corner(obj, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r)
    c.Parent = obj
end

local function rainbow()
    local cols = { Color3.fromRGB(255, 60, 60), Color3.fromRGB(255, 220, 60), Color3.fromRGB(70, 255, 120),
        Color3.fromRGB(60, 220, 255), Color3.fromRGB(110, 90, 255), Color3.fromRGB(255, 80, 220), Color3.fromRGB(255, 60, 60) }
    local pts = {}
    for i, c in ipairs(cols) do
        pts[i] = ColorSequenceKeypoint.new((i - 1) / (#cols - 1), c)
    end
    return ColorSequence.new(pts)
end

local function label(parent, text, size, color, font)
    local l = Instance.new("TextLabel")
    l.BackgroundTransparency = 1
    l.Text = text
    l.TextSize = size
    l.TextColor3 = color
    l.Font = font or Enum.Font.GothamMedium
    l.TextXAlignment = Enum.TextXAlignment.Left
    l.TextWrapped = true
    l.RichText = true
    l.Parent = parent
    return l
end

local gui = Instance.new("ScreenGui")
gui.Name = "AeroLoader"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 5000
gui.Parent = guiParent()

local blur
pcall(function()
    blur = Instance.new("BlurEffect")
    blur.Size = 0
    blur.Parent = Lighting
end)

local conns = {}
local closed = false
local function close()
    if closed then return end
    closed = true
    for _, c in ipairs(conns) do
        c:Disconnect()
    end
    if blur then
        TweenService:Create(blur, TweenInfo.new(0.25), { Size = 0 }):Play()
        task.delay(0.3, function() blur:Destroy() end)
    end
    gui:Destroy()
    genv.AeroChooser = nil
end
genv.AeroChooser = close

local dim = Instance.new("Frame")
dim.Size = UDim2.fromScale(1, 1)
dim.BackgroundColor3 = Color3.new(0, 0, 0)
dim.BackgroundTransparency = 1
dim.BorderSizePixel = 0
dim.Parent = gui
TweenService:Create(dim, TweenInfo.new(0.3), { BackgroundTransparency = 0.45 }):Play()
if blur then
    TweenService:Create(blur, TweenInfo.new(0.3), { Size = 14 }):Play()
end

local viewport = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(800, 600)
local width = math.clamp(viewport.X * 0.9, 280, 400)

local card = Instance.new("Frame")
card.AnchorPoint = Vector2.new(0.5, 0.5)
card.Position = UDim2.fromScale(0.5, 0.5)
card.Size = UDim2.new(0, width, 0, 0)
card.AutomaticSize = Enum.AutomaticSize.Y
card.BackgroundColor3 = Color3.new(1, 1, 1)
card.BorderSizePixel = 0
card.Parent = gui
corner(card, 16)
do
    local g = Instance.new("UIGradient")
    g.Color = ColorSequence.new(Color3.fromRGB(30, 24, 50), Color3.fromRGB(12, 12, 20))
    g.Rotation = 90
    g.Parent = card
end
local scale = Instance.new("UIScale")
scale.Scale = 0.9
scale.Parent = card
TweenService:Create(scale, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.new(1, 1, 1)
stroke.Thickness = 2
stroke.Transparency = 0.1
stroke.Parent = card
local strokeGrad = Instance.new("UIGradient")
strokeGrad.Color = rainbow()
strokeGrad.Parent = stroke

local pad = Instance.new("UIPadding")
pad.PaddingTop, pad.PaddingBottom = UDim.new(0, 16), UDim.new(0, 16)
pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 16), UDim.new(0, 16)
pad.Parent = card
local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 8)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = card

local title = label(card, 'AERO <font size="15" color="#9B8CFF">script chooser</font>', 30, COLORS.text, Enum.Font.GothamBold)
title.LayoutOrder = 1
title.Size = UDim2.new(1, 0, 0, 38)

local gameLabel = label(card, "Game: ...", 13, COLORS.sub, Enum.Font.Gotham)
gameLabel.LayoutOrder = 2
gameLabel.Size = UDim2.new(1, 0, 0, 18)
task.spawn(function()
    local ok, info = pcall(function() return MarketplaceService:GetProductInfo(game.PlaceId) end)
    local name = ok and type(info) == "table" and info.Name or nil
    if not gameLabel.Parent then return end
    gameLabel.Text = "Game: " .. ((type(name) == "string" and name ~= "") and name or ("place " .. tostring(game.PlaceId)))
end)

local hint = label(card, "Tap a script to load it.", 14, COLORS.text, Enum.Font.GothamMedium)
hint.LayoutOrder = 3
hint.Size = UDim2.new(1, 0, 0, 20)

-- the entry made for this game goes first
table.sort(list, function(a, b)
    local am, bm = a.place == game.PlaceId, b.place == game.PlaceId
    if am ~= bm then return am end
    return false
end)

local buttons = {}
local busy = false

local status = label(card, "", 13, COLORS.sub, Enum.Font.Gotham)
status.LayoutOrder = 100
status.Size = UDim2.new(1, 0, 0, 0)
status.AutomaticSize = Enum.AutomaticSize.Y
status.Visible = false

local barBg = Instance.new("Frame")
barBg.LayoutOrder = 101
barBg.Size = UDim2.new(1, 0, 0, 6)
barBg.BackgroundColor3 = Color3.fromRGB(40, 40, 60)
barBg.BorderSizePixel = 0
barBg.Visible = false
barBg.Parent = card
corner(barBg, 3)
local barFill = Instance.new("Frame")
barFill.Size = UDim2.fromScale(0, 1)
barFill.BackgroundColor3 = Color3.new(1, 1, 1)
barFill.BorderSizePixel = 0
barFill.Parent = barBg
corner(barFill, 3)
do
    local g = Instance.new("UIGradient")
    g.Color = ColorSequence.new(COLORS.accent, COLORS.accent2)
    g.Parent = barFill
end

local function setStatus(text, color)
    status.Visible = true
    status.Text = text
    status.TextColor3 = color or COLORS.sub
end

local function setBusy(v)
    busy = v
    for _, b in ipairs(buttons) do
        b.Active = not v
        b.AutoButtonColor = false
    end
    barBg.Visible = v
end

local function run(s)
    if busy then return end
    setBusy(true)
    barFill.Size = UDim2.fromScale(0.05, 1)
    TweenService:Create(barFill, TweenInfo.new(1.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = UDim2.fromScale(0.8, 1) }):Play()
    setStatus("Downloading " .. s.name .. "...")
    task.spawn(function()
        local err, fn = download(s)
        if closed then return end
        if err then
            TweenService:Create(barFill, TweenInfo.new(0.1), { Size = UDim2.fromScale(0, 1) }):Play()
            setStatus(err, COLORS.bad)
            setBusy(false)
            return
        end
        TweenService:Create(barFill, TweenInfo.new(0.2), { Size = UDim2.fromScale(1, 1) }):Play()
        setStatus("Starting " .. s.name .. "...", COLORS.good)
        task.wait(0.25)
        close()
        local ok, runError = xpcall(fn, debug.traceback)
        if not ok then
            warn("[Aero chooser] " .. s.name .. " raised an error: " .. tostring(runError))
        end
    end)
end

for i, s in ipairs(list) do
    local b = Instance.new("TextButton")
    b.LayoutOrder = 10 + i
    b.Size = UDim2.new(1, 0, 0, 66)
    b.BackgroundColor3 = COLORS.row
    b.BorderSizePixel = 0
    b.AutoButtonColor = false
    b.Text = ""
    b.Parent = card
    corner(b, 12)
    local bs = Instance.new("UIStroke")
    bs.Color = COLORS.accent
    bs.Transparency = 0.7
    bs.Thickness = 1
    bs.Parent = b

    local tag = (s.place and s.place == game.PlaceId) and '  <font size="11" color="#6EEBA0">THIS GAME</font>' or ""
    local name = label(b, s.name .. tag, 17, COLORS.text, Enum.Font.GothamBold)
    name.Position = UDim2.fromOffset(14, 8)
    name.Size = UDim2.new(1, -90, 0, 22)
    name.TextWrapped = false
    local desc = label(b, s.desc or (s.repo or s.url or ""), 12, COLORS.sub, Enum.Font.Gotham)
    desc.Position = UDim2.fromOffset(14, 30)
    desc.Size = UDim2.new(1, -90, 0, 30)
    desc.TextYAlignment = Enum.TextYAlignment.Top

    local go = label(b, "LOAD", 14, Color3.new(1, 1, 1), Enum.Font.GothamBold)
    go.TextXAlignment = Enum.TextXAlignment.Center
    go.BackgroundTransparency = 0
    go.BackgroundColor3 = Color3.new(1, 1, 1)
    go.AnchorPoint = Vector2.new(1, 0.5)
    go.Position = UDim2.new(1, -10, 0.5, 0)
    go.Size = UDim2.fromOffset(60, 32)
    corner(go, 8)
    local gg = Instance.new("UIGradient")
    gg.Color = ColorSequence.new(COLORS.accent, COLORS.accent2)
    gg.Parent = go

    conns[#conns + 1] = b.MouseEnter:Connect(function()
        if not busy then TweenService:Create(b, TweenInfo.new(0.12), { BackgroundColor3 = COLORS.rowHover }):Play() end
    end)
    conns[#conns + 1] = b.MouseLeave:Connect(function()
        TweenService:Create(b, TweenInfo.new(0.12), { BackgroundColor3 = COLORS.row }):Play()
    end)
    conns[#conns + 1] = b.MouseButton1Click:Connect(function() run(s) end)
    buttons[#buttons + 1] = b
end

local closeBtn = Instance.new("TextButton")
closeBtn.LayoutOrder = 200
closeBtn.Size = UDim2.new(1, 0, 0, 34)
closeBtn.BackgroundColor3 = Color3.fromRGB(46, 40, 64)
closeBtn.BorderSizePixel = 0
closeBtn.AutoButtonColor = false
closeBtn.Text = "Close"
closeBtn.TextColor3 = COLORS.sub
closeBtn.TextSize = 14
closeBtn.Font = Enum.Font.GothamBold
closeBtn.Parent = card
corner(closeBtn, 10)
conns[#conns + 1] = closeBtn.MouseButton1Click:Connect(close)

-- rotating rainbow frame
conns[#conns + 1] = RunService.RenderStepped:Connect(function()
    strokeGrad.Rotation = (os.clock() * 90) % 360
end)

-- Escape closes it on PC
conns[#conns + 1] = UserInputService.InputBegan:Connect(function(input, processed)
    if not processed and input.KeyCode == Enum.KeyCode.Escape then
        close()
    end
end)
