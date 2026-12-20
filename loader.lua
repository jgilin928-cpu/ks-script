--[[
    Aero loader for killstreak.lua
    Downloads the newest killstreak.lua from your GitHub repository and runs it.
    Running it again later loads the newest version; the old instance is unloaded
    by killstreak.lua itself.

    Set these in the executor BEFORE running this file (nothing is guessed):
        getgenv().AeroRepo   = "USER/REPO"      -- required, no default
        getgenv().AeroBranch = "main"           -- optional
        getgenv().AeroFile   = "killstreak.lua" -- optional

    Why it asks GitHub for the latest commit first: raw.githubusercontent.com keeps
    each branch URL cached for a few minutes, so a branch URL can serve the previous
    version right after a push. A URL pinned to the commit hash is never stale. The
    GitHub API is rate limited for anonymous callers (60 requests/hour), so if that
    lookup fails the loader falls back to the branch URL.
]]

local genv = (getgenv and getgenv()) or _G
local HttpService = game:GetService("HttpService")

local repo = genv.AeroRepo
if type(repo) ~= "string" or not repo:match("^[%w%-_%.]+/[%w%-_%.]+$") then
    warn('[Aero loader] set getgenv().AeroRepo = "USER/REPO" before running the loader')
    return
end
local branch = genv.AeroBranch or "main"
local file = genv.AeroFile or "killstreak.lua"

local function fetch(url)
    local ok, body = pcall(function() return game:HttpGet(url) end)
    if ok and type(body) == "string" and #body > 0 then
        return body
    end
    return nil, tostring(body)
end

local ref = branch
local apiBody = fetch(("https://api.github.com/repos/%s/commits/%s"):format(repo, branch))
if apiBody then
    local ok, data = pcall(function() return HttpService:JSONDecode(apiBody) end)
    if ok and type(data) == "table" and type(data.sha) == "string" and #data.sha == 40 then
        ref = data.sha
    end
end

local url = ("https://raw.githubusercontent.com/%s/%s/%s"):format(repo, ref, file)
local source, err = fetch(url)
if not source then
    warn("[Aero loader] download failed: " .. url .. " (" .. tostring(err) .. ")")
    return
end
if source:match("^404") or source:sub(1, 1) == "<" then
    warn("[Aero loader] " .. url .. " did not return a script; check AeroRepo, AeroBranch and AeroFile")
    return
end

local fn, compileError = loadstring(source)
if not fn then
    warn("[Aero loader] the downloaded script has a syntax error: " .. tostring(compileError))
    return
end

print(("[Aero loader] %s from %s @ %s (%d bytes)"):format(file, repo, ref:sub(1, 7), #source))
local ok, runError = xpcall(fn, debug.traceback)
if not ok then
    warn("[Aero loader] the script raised an error: " .. tostring(runError))
end
