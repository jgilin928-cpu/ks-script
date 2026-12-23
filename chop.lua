--[[
    Aero Chop: helper for "Chop a Tree and Grow an Egg" (place 86473586185495).

    Everything about this game that is NOT public is measured on your own screen instead of
    guessed. What is known about it comes only from its Roblox page: you chop trees, hatch
    egg pets, train Strength. Nothing below knows the game's remote names or object names.

    AUTO BUY (Buy tab)
      1. Turn on "Record my actions" and buy the animal you want ONCE by hand.
      2. The script stores the exact RemoteEvent / RemoteFunction call the game sent.
      3. "Auto buy" repeats that call. The spend limit is measured on the currency stat
         you pick (leaderstats / player values / player attributes, found automatically),
         "Max purchases" is a plain counter. Several recorded entries can be repeated at once.
      Not possible from here: choosing by "income per second". That number is not in the call;
      use "Scan shop texts" and send me the report if the shop shows it.

    AUTO CHOP (Chop tab)
      Finds objects named like "tree" and groups them by their parent folder (= zone),
      teleports next to the nearest one in the chosen zone and swings the tool you hold.
      One-hit trees with too little Strength are NOT possible: the server decides the damage.
      "Swings per second" only helps up to the game's own server cooldown.

    Needs hookmetamethod for recording (most executors have it). Phone friendly.
]]

local VERSION = "0.1.0"
local genv = (getgenv and getgenv()) or _G
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local LocalPlayer = Players.LocalPlayer

if genv.AeroChop and genv.AeroChop.Unload then
    pcall(genv.AeroChop.Unload)
end

local CFG = {
    Buy = { Mode = "Selected", Interval = 0.5, Spend = "10k", MaxBuys = 0 },
    Chop = { Rate = 6, Stuck = 8, Zone = "All", Offset = 4 },
}
local SPEND = { ["1k"] = 1e3, ["10k"] = 1e4, ["100k"] = 1e5, ["1M"] = 1e6, ["100M"] = 1e8, ["1B"] = 1e9, ["Unlimited"] = math.huge }
local SPEND_NAMES = { "1k", "10k", "100k", "1M", "100M", "1B", "Unlimited" }

local State = { Record = false, Buy = false, Chop = false, Swing = false }
local alive = true
local conns = {}
local function track(c) conns[#conns + 1] = c return c end

-- ----------------------------------------------------------------------------
-- GUI plumbing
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

local gui = Instance.new("ScreenGui")
gui.Name = "AeroChop"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 1000
gui.Parent = guiParent()

local function toast(text, bad)
    pcall(function()
        local old = gui:FindFirstChild("Toast")
        if old then old:Destroy() end
        local l = Instance.new("TextLabel")
        l.Name = "Toast"
        l.AnchorPoint = Vector2.new(0.5, 0)
        l.Position = UDim2.new(0.5, 0, 0, 70)
        l.Size = UDim2.new(0.8, 0, 0, 0)
        l.AutomaticSize = Enum.AutomaticSize.Y
        l.BackgroundColor3 = bad and Color3.fromRGB(150, 40, 50) or Color3.fromRGB(40, 110, 80)
        l.BackgroundTransparency = 0.1
        l.TextColor3 = Color3.new(1, 1, 1)
        l.Font = Enum.Font.GothamBold
        l.TextSize = 14
        l.TextWrapped = true
        l.Text = text
        l.Parent = gui
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, 8)
        c.Parent = l
        local p = Instance.new("UIPadding")
        p.PaddingTop, p.PaddingBottom = UDim.new(0, 8), UDim.new(0, 8)
        p.PaddingLeft, p.PaddingRight = UDim.new(0, 10), UDim.new(0, 10)
        p.Parent = l
        task.delay(6, function() l:Destroy() end)
    end)
end

local function safe(name, fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then
            warn(("[Aero chop] %s failed: %s"):format(name, tostring(err)))
            toast(("[Aero chop] %s failed: %s"):format(name, string.sub(tostring(err), 1, 160)), true)
        end
    end
end

-- ----------------------------------------------------------------------------
-- Currency stats (found, not guessed)
-- ----------------------------------------------------------------------------
local stats, statIdx = {}, 1
local statStart

local function refreshStats()
    local out = {}
    local function scan(folder, prefix)
        for _, v in ipairs(folder:GetChildren()) do
            if v:IsA("NumberValue") or v:IsA("IntValue") then
                out[#out + 1] = { name = prefix .. v.Name, get = function() return v.Value end }
            end
        end
    end
    for _, f in ipairs(LocalPlayer:GetChildren()) do
        if f:IsA("Folder") then
            scan(f, f.Name .. ".")
        end
    end
    for k, v in pairs(LocalPlayer:GetAttributes()) do
        if type(v) == "number" then
            out[#out + 1] = { name = "@" .. k, get = function() return LocalPlayer:GetAttribute(k) or 0 end }
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    stats = out
    if statIdx > #stats then statIdx = 1 end
end

local function curStat()
    local s = stats[statIdx]
    if not s then return nil end
    local ok, v = pcall(s.get)
    return ok and type(v) == "number" and v or nil
end

-- ----------------------------------------------------------------------------
-- Recorder: remembers remote calls made by the game's own scripts while you act
-- ----------------------------------------------------------------------------
local recorded, recIdx = {}, 1
local hasHook = type(hookmetamethod) == "function" and type(getnamecallmethod) == "function"

local function describeArg(a)
    local t = typeof(a)
    if t == "Instance" then return a:GetFullName() end
    if t == "string" then return ("%q"):format(string.sub(a, 1, 40)) end
    return tostring(a)
end

local function record(remote, method, ...)
    local args = table.pack(...)
    local parts = {}
    for i = 1, args.n do
        parts[i] = describeArg(args[i])
    end
    local sig = remote:GetFullName() .. "|" .. method .. "|" .. table.concat(parts, ",")
    for _, r in ipairs(recorded) do
        if r.sig == sig then
            r.count = r.count + 1
            return
        end
    end
    if #recorded >= 25 then return end
    recorded[#recorded + 1] = { remote = remote, method = method, args = args, sig = sig,
        text = ("%s:%s(%s)"):format(remote.Name, method, table.concat(parts, ", ")), count = 1 }
end

local function replay(r)
    if not (r.remote and r.remote.Parent) then return false end
    task.spawn(function()
        pcall(function()
            if r.method == "InvokeServer" then
                r.remote:InvokeServer(table.unpack(r.args, 1, r.args.n))
            else
                r.remote:FireServer(table.unpack(r.args, 1, r.args.n))
            end
        end)
    end)
    return true
end

local function hookImpl(old, self, ...)
    local method = getnamecallmethod()
    if State.Record and (method == "FireServer" or method == "InvokeServer")
        and not (checkcaller and checkcaller()) then
        pcall(record, self, method, ...)
    end
    return old(self, ...)
end

if hasHook then
    local H = genv.AeroChopHook
    if not H then
        H = {}
        local wrap = newcclosure or function(f) return f end
        local ok, old = pcall(hookmetamethod, game, "__namecall", wrap(function(self, ...)
            local impl = H.impl
            if impl then
                return impl(H.old, self, ...)
            end
            return H.old(self, ...)
        end))
        if ok then
            H.old = old
            genv.AeroChopHook = H
        else
            H = nil
            hasHook = false
        end
    end
    if H then
        H.impl = hookImpl
    end
end

-- ----------------------------------------------------------------------------
-- Auto buy
-- ----------------------------------------------------------------------------
local buys = 0
local buyInfo = "idle"

local function stopBuy(reason)
    State.Buy = false
    buyInfo = reason
    toast("[Aero chop] auto buy stopped: " .. reason)
end

task.spawn(function()
    while alive do
        task.wait(math.max(CFG.Buy.Interval, 0.05))
        if State.Buy and #recorded > 0 then
            local cur = curStat()
            if statStart == nil then statStart = cur end
            local spent = (statStart and cur) and (statStart - cur) or 0
            local limit = SPEND[CFG.Buy.Spend] or math.huge
            if cur and spent >= limit then
                stopBuy(("spent %s (limit %s)"):format(tostring(math.floor(spent)), CFG.Buy.Spend))
            elseif CFG.Buy.MaxBuys > 0 and buys >= CFG.Buy.MaxBuys then
                stopBuy(("%d purchases done"):format(buys))
            else
                if CFG.Buy.Mode == "All recorded" then
                    for _, r in ipairs(recorded) do
                        if replay(r) then buys = buys + 1 end
                    end
                else
                    local r = recorded[recIdx]
                    if r and replay(r) then buys = buys + 1 end
                end
                buyInfo = ("%d purchases sent, spent %s"):format(buys, tostring(math.floor(spent)))
            end
        end
    end
end)

-- ----------------------------------------------------------------------------
-- Trees
-- ----------------------------------------------------------------------------
local trees, zones = {}, { "All" }
local blacklist = setmetatable({}, { __mode = "k" })

local function treePos(t)
    if t:IsA("Model") then
        local ok, cf = pcall(function() return t:GetPivot() end)
        return ok and cf.Position or nil
    end
    return t.Position
end

local function scanTrees()
    local found, zoneCount = {}, {}
    for _, d in ipairs(Workspace:GetDescendants()) do
        if (d:IsA("Model") or d:IsA("BasePart")) and string.find(string.lower(d.Name), "tree", 1, true)
            and not Players:GetPlayerFromCharacter(d) then
            local p = d.Parent
            local partOfTree = p and p:IsA("Model") and string.find(string.lower(p.Name), "tree", 1, true)
            if not partOfTree and p then
                local zone = p == Workspace and "Workspace" or p.Name
                found[#found + 1] = { inst = d, zone = zone }
                zoneCount[zone] = (zoneCount[zone] or 0) + 1
            end
        end
    end
    trees = found
    local names = {}
    for z in pairs(zoneCount) do names[#names + 1] = z end
    table.sort(names)
    zones = { "All" }
    for _, z in ipairs(names) do zones[#zones + 1] = ("%s"):format(z) end
    zones.counts = zoneCount
    local ok = false
    for _, z in ipairs(zones) do
        if z == CFG.Chop.Zone then ok = true end
    end
    if not ok then CFG.Chop.Zone = "All" end
end

local chopInfo = "idle"
local current, currentSince

local function pickTree(rootPos)
    local best, bestD
    for _, t in ipairs(trees) do
        local inst = t.inst
        if inst.Parent and not blacklist[inst] and (CFG.Chop.Zone == "All" or t.zone == CFG.Chop.Zone) then
            local p = treePos(inst)
            if p then
                local d = (p - rootPos).Magnitude
                if not bestD or d < bestD then best, bestD = inst, d end
            end
        end
    end
    return best
end

local function myChar()
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and (char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart)
    if char and hum and root and hum.Health > 0 then
        return char, hum, root
    end
    return nil
end

local function heldTool(char, hum)
    local tool = char:FindFirstChildOfClass("Tool")
    if tool then return tool end
    local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
    local first = bp and bp:FindFirstChildOfClass("Tool")
    if first then
        pcall(function() hum:EquipTool(first) end)
        return first
    end
    return nil
end

local swingTimer = 0
local rescanTimer = 0
track(RunService.Heartbeat:Connect(safe("Chop", function(dt)
    if not (State.Chop or State.Swing) then
        chopInfo = "idle"
        return
    end
    local char, hum, root = myChar()
    if not char then return end

    if State.Chop then
        rescanTimer = rescanTimer - dt
        if #trees == 0 or rescanTimer <= 0 then
            rescanTimer = 15
            scanTrees()
        end
        if not (current and current.Parent) or (currentSince and os.clock() - currentSince > CFG.Chop.Stuck) then
            if current and current.Parent then
                local stuck = current
                blacklist[stuck] = true
                task.delay(60, function() blacklist[stuck] = nil end)
            end
            current = pickTree(root.Position)
            currentSince = os.clock()
        end
        if current then
            local p = treePos(current)
            if p then
                local stand = p + Vector3.new(CFG.Chop.Offset, 2, 0)
                root.CFrame = CFrame.lookAt(stand, Vector3.new(p.X, stand.Y, p.Z))
                root.AssemblyLinearVelocity = Vector3.zero
            end
            chopInfo = ("chopping %s (%d trees known)"):format(current.Name, #trees)
        else
            chopInfo = "no tree found in zone " .. CFG.Chop.Zone .. ": press Rescan"
        end
    else
        chopInfo = "swinging"
    end

    swingTimer = swingTimer - dt
    if swingTimer <= 0 then
        swingTimer = 1 / math.max(CFG.Chop.Rate, 1)
        local tool = heldTool(char, hum)
        if tool then
            pcall(function() tool:Activate() end)
        end
    end
end)))

-- ----------------------------------------------------------------------------
-- Reports
-- ----------------------------------------------------------------------------
local function copy(report)
    print(report)
    if type(setclipboard) == "function" then
        pcall(setclipboard, report)
    end
end

local function scanShop()
    local lines, seen = { "[Aero chop shop scan] visible texts in your GUI (v" .. VERSION .. ")" }, {}
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if pg then
        for _, d in ipairs(pg:GetDescendants()) do
            if #lines < 140 and (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible then
                local t = d.Text
                if t ~= "" and #t <= 60 and not seen[t] then
                    seen[t] = true
                    local path = d:GetFullName():gsub("^Players%.[^%.]+%.PlayerGui%.", "")
                    lines[#lines + 1] = path .. " | " .. t
                end
            end
        end
    end
    local _, _, root = myChar()
    if root then
        for _, d in ipairs(Workspace:GetDescendants()) do
            if #lines < 180 and d:IsA("ProximityPrompt") then
                local part = d.Parent
                if part and part:IsA("BasePart") and (part.Position - root.Position).Magnitude < 60 then
                    lines[#lines + 1] = ("PROMPT %s | action=%q object=%q hold=%s"):format(
                        d:GetFullName(), d.ActionText, d.ObjectText, tostring(d.HoldDuration))
                end
            end
        end
    end
    copy(table.concat(lines, "\n"))
    toast(("[Aero chop] %d lines copied (if the executor allows it)"):format(#lines - 1))
end

local function treeReport()
    scanTrees()
    local lines = { ("[Aero chop trees] %d objects"):format(#trees) }
    for i = 2, #zones do
        lines[#lines + 1] = ("zone %q: %d"):format(zones[i], zones.counts[zones[i]] or 0)
    end
    copy(table.concat(lines, "\n"))
end

-- ----------------------------------------------------------------------------
-- Menu
-- ----------------------------------------------------------------------------
local C = {
    row = Color3.fromRGB(34, 32, 52), off = Color3.fromRGB(70, 70, 96), on = Color3.fromRGB(70, 200, 130),
    text = Color3.fromRGB(240, 240, 250), sub = Color3.fromRGB(150, 150, 175),
    a1 = Color3.fromRGB(130, 100, 255), a2 = Color3.fromRGB(80, 170, 255), bad = Color3.fromRGB(200, 70, 80),
}
local function corner(o, r) local c = Instance.new("UICorner") c.CornerRadius = UDim.new(0, r) c.Parent = o end
local function stroke(o, col, th, tr) local s = Instance.new("UIStroke") s.Color = col s.Thickness = th s.Transparency = tr or 0 s.Parent = o return s end
local function grad(o, c1, c2, rot) local g = Instance.new("UIGradient") g.Color = ColorSequence.new(c1, c2) g.Rotation = rot or 0 g.Parent = o return g end
local function lbl(parent, text, size, color, font, align)
    local l = Instance.new("TextLabel")
    l.BackgroundTransparency = 1
    l.Text = text
    l.TextSize = size
    l.TextColor3 = color
    l.Font = font or Enum.Font.GothamMedium
    l.TextXAlignment = align or Enum.TextXAlignment.Left
    l.Parent = parent
    return l
end

local window = Instance.new("Frame")
window.AnchorPoint = Vector2.new(0, 0.5)
window.Position = UDim2.new(0, 14, 0.5, 0)
window.Size = UDim2.new(0, 330, 0.9, 0)
window.BackgroundColor3 = Color3.new(1, 1, 1)
window.BorderSizePixel = 0
window.Parent = gui
corner(window, 14)
grad(window, Color3.fromRGB(28, 22, 46), Color3.fromRGB(12, 12, 18), 90)
stroke(window, C.a1, 1.5, 0.3)

local header = Instance.new("Frame")
header.Size = UDim2.new(1, 0, 0, 46)
header.BackgroundColor3 = Color3.new(1, 1, 1)
header.BorderSizePixel = 0
header.Parent = window
corner(header, 14)
grad(header, C.a1, C.a2, 0)
local title = lbl(header, 'AERO CHOP <font size="12" color="#E1E1FF">tree + egg</font>', 20, Color3.new(1, 1, 1), Enum.Font.GothamBold)
title.RichText = true
title.Position = UDim2.fromOffset(14, 0)
title.Size = UDim2.new(1, -60, 1, 0)

local closeBtn = Instance.new("TextButton")
closeBtn.AnchorPoint = Vector2.new(1, 0.5)
closeBtn.Position = UDim2.new(1, -8, 0.5, 0)
closeBtn.Size = UDim2.fromOffset(30, 30)
closeBtn.BackgroundColor3 = Color3.new(0, 0, 0)
closeBtn.BackgroundTransparency = 0.7
closeBtn.BorderSizePixel = 0
closeBtn.Text = "_"
closeBtn.TextColor3 = Color3.new(1, 1, 1)
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 16
closeBtn.Parent = header
corner(closeBtn, 8)

local fab = Instance.new("TextButton")
fab.AnchorPoint = Vector2.new(0.5, 0)
fab.Position = UDim2.new(0.68, 0, 0, 14)
fab.Size = UDim2.fromOffset(46, 46)
fab.BackgroundColor3 = Color3.new(1, 1, 1)
fab.Text = "CHOP"
fab.TextColor3 = Color3.new(1, 1, 1)
fab.Font = Enum.Font.GothamBold
fab.TextSize = 12
fab.Parent = gui
corner(fab, 23)
local fabGrad = grad(fab, C.a1, C.a2, 45)
stroke(fab, Color3.new(1, 1, 1), 1.5, 0.4)
local function setWindow(v)
    window.Visible = v
end
track(closeBtn.MouseButton1Click:Connect(function() setWindow(false) end))
track(fab.MouseButton1Click:Connect(function() setWindow(not window.Visible) end))
track(RunService.RenderStepped:Connect(function() fabGrad.Rotation = (os.clock() * 60) % 360 end))

local tabNames = { "Buy", "Chop", "Misc" }
local pages, tabBtns = {}, {}
local tabBar = Instance.new("Frame")
tabBar.Position = UDim2.fromOffset(8, 52)
tabBar.Size = UDim2.new(1, -16, 0, 32)
tabBar.BackgroundTransparency = 1
tabBar.Parent = window
do
    local l = Instance.new("UIListLayout")
    l.FillDirection = Enum.FillDirection.Horizontal
    l.Padding = UDim.new(0, 4)
    l.SortOrder = Enum.SortOrder.LayoutOrder
    l.Parent = tabBar
end

local function selectTab(name)
    for n, p in pairs(pages) do p.Visible = (n == name) end
    for n, b in pairs(tabBtns) do
        b.BackgroundColor3 = (n == name) and C.a1 or C.row
        b.TextColor3 = (n == name) and Color3.new(1, 1, 1) or C.sub
    end
end

for i, name in ipairs(tabNames) do
    local b = Instance.new("TextButton")
    b.LayoutOrder = i
    b.Size = UDim2.new(1 / #tabNames, -4, 1, 0)
    b.BackgroundColor3 = C.row
    b.BorderSizePixel = 0
    b.Text = name
    b.Font = Enum.Font.GothamBold
    b.TextSize = 14
    b.TextColor3 = C.sub
    b.AutoButtonColor = false
    b.Parent = tabBar
    corner(b, 8)
    tabBtns[name] = b
    track(b.MouseButton1Click:Connect(function() selectTab(name) end))

    local page = Instance.new("ScrollingFrame")
    page.Position = UDim2.fromOffset(0, 90)
    page.Size = UDim2.new(1, 0, 1, -96)
    page.BackgroundTransparency = 1
    page.BorderSizePixel = 0
    page.ScrollBarThickness = 4
    page.ScrollBarImageColor3 = C.a1
    page.CanvasSize = UDim2.new()
    page.AutomaticCanvasSize = Enum.AutomaticSize.Y
    page.Visible = false
    page.Parent = window
    local l = Instance.new("UIListLayout")
    l.Padding = UDim.new(0, 6)
    l.SortOrder = Enum.SortOrder.LayoutOrder
    l.Parent = page
    local pad = Instance.new("UIPadding")
    pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 8), UDim.new(0, 12)
    pad.PaddingTop, pad.PaddingBottom = UDim.new(0, 4), UDim.new(0, 10)
    pad.Parent = page
    pages[name] = page
end

local cur
local refreshers = {}
local function refreshAll() for _, r in ipairs(refreshers) do r() end end
local function use(name) cur = pages[name] end

local function header2(text)
    local l = lbl(cur, string.upper(text), 12, C.a2, Enum.Font.GothamBold)
    l.Size = UDim2.new(1, 0, 0, 22)
end
local function note(text)
    local l = lbl(cur, text, 12, C.sub, Enum.Font.Gotham)
    l.TextWrapped = true
    l.TextYAlignment = Enum.TextYAlignment.Top
    l.Size = UDim2.new(1, 0, 0, math.max(30, math.ceil(#text / 40) * 15 + 4))
end
local function info(get)
    local l = lbl(cur, "", 13, C.text, Enum.Font.GothamMedium)
    l.TextWrapped = true
    l.TextYAlignment = Enum.TextYAlignment.Top
    l.Size = UDim2.new(1, 0, 0, 36)
    refreshers[#refreshers + 1] = function() l.Text = get() end
    l.Text = get()
end
local function rowBtn()
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(1, 0, 0, 38)
    b.BackgroundColor3 = C.row
    b.BorderSizePixel = 0
    b.AutoButtonColor = false
    b.Text = ""
    b.Parent = cur
    corner(b, 10)
    stroke(b, C.a1, 1, 0.82)
    return b
end
local function toggle(text, get, set)
    local b = rowBtn()
    local l = lbl(b, text, 15, C.text)
    l.Position = UDim2.fromOffset(12, 0)
    l.Size = UDim2.new(1, -70, 1, 0)
    local pill = Instance.new("Frame")
    pill.AnchorPoint = Vector2.new(1, 0.5)
    pill.Position = UDim2.new(1, -10, 0.5, 0)
    pill.Size = UDim2.fromOffset(44, 22)
    pill.BorderSizePixel = 0
    pill.Parent = b
    corner(pill, 11)
    local knob = Instance.new("Frame")
    knob.AnchorPoint = Vector2.new(0, 0.5)
    knob.Size = UDim2.fromOffset(16, 16)
    knob.BackgroundColor3 = Color3.new(1, 1, 1)
    knob.BorderSizePixel = 0
    knob.Parent = pill
    corner(knob, 8)
    local function refresh()
        local on = get()
        pill.BackgroundColor3 = on and C.on or C.off
        knob.Position = on and UDim2.new(1, -19, 0.5, 0) or UDim2.new(0, 3, 0.5, 0)
    end
    track(b.MouseButton1Click:Connect(function() set(not get()) refresh() end))
    refreshers[#refreshers + 1] = refresh
    refresh()
end
local function cycle(text, options, get, set)
    local b = rowBtn()
    local l = lbl(b, text, 15, C.text)
    l.Position = UDim2.fromOffset(12, 0)
    l.Size = UDim2.new(0.5, -12, 1, 0)
    local v = lbl(b, "", 15, C.a2, Enum.Font.GothamBold, Enum.TextXAlignment.Right)
    v.Position = UDim2.new(0.5, 0, 0, 0)
    v.Size = UDim2.new(0.5, -12, 1, 0)
    local function refresh() v.Text = tostring(get()) .. "  >" end
    track(b.MouseButton1Click:Connect(function()
        local idx = 0
        for i, o in ipairs(options) do if o == get() then idx = i end end
        set(options[idx % #options + 1])
        refresh()
    end))
    refreshers[#refreshers + 1] = refresh
    refresh()
end
local function stepper(text, min, max, step, get, set)
    local h = Instance.new("Frame")
    h.BackgroundColor3 = C.row
    h.BorderSizePixel = 0
    h.Size = UDim2.new(1, 0, 0, 38)
    h.Parent = cur
    corner(h, 10)
    stroke(h, C.a1, 1, 0.82)
    local l = lbl(h, "", 15, C.text, Enum.Font.GothamMedium, Enum.TextXAlignment.Center)
    l.Position = UDim2.fromOffset(44, 0)
    l.Size = UDim2.new(1, -88, 1, 0)
    local function refresh() l.Text = ("%s: %g"):format(text, get()) end
    local function nudge(d)
        local v = math.clamp(get() + d * step, min, max)
        set(math.floor(v / step + 0.5) * step)
        refresh()
    end
    local function mk(txt, ax, d)
        local b = Instance.new("TextButton")
        b.AnchorPoint = Vector2.new(ax, 0.5)
        b.Position = UDim2.new(ax, ax == 0 and 4 or -4, 0.5, 0)
        b.Size = UDim2.fromOffset(36, 30)
        b.BackgroundColor3 = C.off
        b.BorderSizePixel = 0
        b.Text = txt
        b.TextColor3 = C.text
        b.Font = Enum.Font.GothamBold
        b.TextSize = 20
        b.AutoButtonColor = false
        b.Parent = h
        corner(b, 8)
        local token
        track(b.MouseButton1Down:Connect(function()
            local mine = {}
            token = mine
            nudge(d)
            task.spawn(function()
                task.wait(0.4)
                while token == mine and alive do
                    nudge(d)
                    task.wait(0.08)
                end
            end)
        end))
        track(b.MouseButton1Up:Connect(function() token = nil end))
        track(b.MouseLeave:Connect(function() token = nil end))
    end
    mk("-", 0, -1)
    mk("+", 1, 1)
    refreshers[#refreshers + 1] = refresh
    refresh()
end
local function action(text, fn)
    local b = rowBtn()
    b.BackgroundColor3 = Color3.new(1, 1, 1)
    grad(b, C.a1, C.a2, 0)
    local l = lbl(b, text, 15, Color3.new(1, 1, 1), Enum.Font.GothamBold, Enum.TextXAlignment.Center)
    l.Size = UDim2.fromScale(1, 1)
    track(b.MouseButton1Click:Connect(safe(text, function()
        fn()
        refreshAll()
    end)))
end
local function flag(name, onChange)
    return function(v)
        State[name] = v
        if onChange then onChange(v) end
    end
end

-- Buy tab
use("Buy")
header2("1. Record")
toggle("Record my actions", function() return State.Record end, flag("Record", function(v)
    if v and not hasHook then
        State.Record = false
        toast("[Aero chop] this executor has no hookmetamethod: recording is impossible", true)
    end
end))
note("Turn this on, buy the animal you want ONCE by hand, then turn it off.")
info(function()
    local r = recorded[recIdx]
    return ("Recorded: %d | selected %s"):format(#recorded, r and (recIdx .. ": " .. r.text) or "none")
end)
action("Next recorded entry >", function() if #recorded > 0 then recIdx = recIdx % #recorded + 1 end end)
action("Send selected once", function()
    local r = recorded[recIdx]
    if not (r and replay(r)) then toast("[Aero chop] nothing recorded yet", true) end
end)
action("Clear records", function() table.clear(recorded) recIdx = 1 end)
header2("2. Auto buy")
toggle("Auto buy", function() return State.Buy end, flag("Buy", function(v)
    if v then
        buys = 0
        refreshStats()
        statStart = curStat()
        if #recorded == 0 then
            State.Buy = false
            toast("[Aero chop] record a purchase first", true)
        end
    end
end))
cycle("Repeat", { "Selected", "All recorded" }, function() return CFG.Buy.Mode end, function(v) CFG.Buy.Mode = v end)
stepper("Interval (s)", 0.1, 5, 0.1, function() return CFG.Buy.Interval end, function(v) CFG.Buy.Interval = v end)
cycle("Spend limit", SPEND_NAMES, function() return CFG.Buy.Spend end, function(v) CFG.Buy.Spend = v end)
stepper("Max purchases (0 = no cap)", 0, 1000, 10, function() return CFG.Buy.MaxBuys end, function(v) CFG.Buy.MaxBuys = v end)
info(function()
    local s = stats[statIdx]
    local v = curStat()
    return ("Currency stat: %s = %s | %s"):format(s and s.name or "(none found)", v and tostring(math.floor(v)) or "?", buyInfo)
end)
action("Next currency stat >", function()
    refreshStats()
    if #stats > 0 then statIdx = statIdx % #stats + 1 end
    statStart = curStat()
end)
note("The spend limit counts how much the chosen stat dropped since Auto buy was switched on. Pick the stat that is your coins / tokens. Choosing by income per second is not possible from here.")

-- Chop tab
use("Chop")
header2("Trees")
info(function()
    return ("Zone: %s | %d objects | %s"):format(CFG.Chop.Zone, #trees, chopInfo)
end)
action("Rescan trees", scanTrees)
action("Next zone >", function()
    if #zones <= 1 then scanTrees() end
    local idx = 1
    for i, z in ipairs(zones) do if z == CFG.Chop.Zone then idx = i end end
    CFG.Chop.Zone = zones[idx % #zones + 1]
    current = nil
end)
toggle("Auto chop (teleports to trees)", function() return State.Chop end, flag("Chop", function(v)
    if v then scanTrees() current = nil end
end))
toggle("Swing only (no teleport)", function() return State.Swing end, flag("Swing"))
stepper("Swings per second", 1, 30, 1, function() return CFG.Chop.Rate end, function(v) CFG.Chop.Rate = v end)
stepper("Skip tree after (s)", 2, 30, 1, function() return CFG.Chop.Stuck end, function(v) CFG.Chop.Stuck = v end)
stepper("Stand distance (studs)", 2, 10, 1, function() return CFG.Chop.Offset end, function(v) CFG.Chop.Offset = v end)
note("Swings the tool you hold. Damage per hit and the hit cooldown are decided by the server: low Strength still needs several hits, and swinging faster than the game's cooldown does nothing.")

-- Misc tab
use("Misc")
header2("Reports (send me the text)")
action("Scan shop texts + prompts", scanShop)
action("Tree zone report", treeReport)
header2("Script")
local ub = rowBtn()
ub.BackgroundColor3 = C.bad
local ul = lbl(ub, "Unload", 15, Color3.new(1, 1, 1), Enum.Font.GothamBold, Enum.TextXAlignment.Center)
ul.Size = UDim2.fromScale(1, 1)

local function unload()
    if not alive then return end
    alive = false
    for k in pairs(State) do State[k] = false end
    local H = genv.AeroChopHook
    if H and H.impl == hookImpl then H.impl = nil end
    for _, c in ipairs(conns) do c:Disconnect() end
    gui:Destroy()
    genv.AeroChop = nil
    print("[Aero chop] unloaded")
end
track(ub.MouseButton1Click:Connect(unload))

selectTab("Buy")
refreshStats()
genv.AeroChop = { Version = VERSION, Unload = unload, State = State, Config = CFG }
print("[Aero chop] v" .. VERSION .. " loaded. Tap CHOP to open the menu." .. (hasHook and "" or " (no hookmetamethod: recording is off)"))
