-- ManeHub loader | the hub source is not on GitHub, it comes from the worker only after a whitelist or key check
-- obfuscation input, tracked by .github/workflows/obfuscate.yml
-- re-pushed to regenerate .obf.lua with --no-virtualize

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local LP = Players.LocalPlayer

local Config = {
    WindUIUrl = "https://github.com/Footagesus/WindUI/releases/latest/download/main.lua",
    ApiUrl = "https://manehub-keys.manepough.workers.dev",
    Folder = "ManeClient",
    Title = "ManeHub",
}

local function getHwid()
    local ok, id = pcall(function() return gethwid() end)
    if ok and id then return tostring(id) end
    return tostring(LP.UserId)
end

-- one request, the worker decides: returns the hub source or nil
local function fetchHub(params)
    local parts = {"hwid=" .. HttpService:UrlEncode(getHwid()), "uid=" .. LP.UserId}
    for k, v in pairs(params) do
        table.insert(parts, k .. "=" .. HttpService:UrlEncode(v))
    end
    local url = Config.ApiUrl .. "/hub?" .. table.concat(parts, "&")
    local ok, body = pcall(function() return game:HttpGet(url, true) end)
    if ok and type(body) == "string" and #body > 0 then return body end
    return nil
end

local function runSource(src)
    local fn, err = loadstring(src)
    if not fn then
        warn("[ManeHub] hub failed to compile: " .. tostring(err))
        return
    end
    fn()
end

if Config.ApiUrl == "" then
    warn("[ManeHub] set Config.ApiUrl")
    return
end

-- whitelisted names skip the key window
local whitelisted = fetchHub({name = LP.Name})
if whitelisted then
    runSource(whitelisted)
    return
end

local WindUI = loadstring(game:HttpGet(Config.WindUIUrl))()
local acceptedKey = nil

local function validateKey(rawKey)
    local key = (tostring(rawKey or ""):gsub("%s+", ""))
    if key == "" then return false end

    local url = ("%s/check?key=%s&uid=%d&hwid=%s"):format(
        Config.ApiUrl,
        HttpService:UrlEncode(key),
        LP.UserId,
        HttpService:UrlEncode(getHwid())
    )
    local ok, body = pcall(function() return game:HttpGet(url, true) end)
    if not ok then
        WindUI:Notify({Title = "Key System", Content = "Key server unreachable, try again.", Icon = "triangle-alert"})
        return false
    end
    local okJson, data = pcall(function() return HttpService:JSONDecode(body) end)
    if not okJson or type(data) ~= "table" then
        WindUI:Notify({Title = "Key System", Content = "Bad answer from the key server.", Icon = "triangle-alert"})
        return false
    end
    if data.valid ~= true and data.reason and data.reason ~= "invalid or expired key" then
        WindUI:Notify({Title = "Key System", Content = tostring(data.reason), Icon = "triangle-alert"})
    end
    if data.valid == true then acceptedKey = key end
    return data.valid == true
end

if makefolder and isfolder and not isfolder(Config.Folder) then
    pcall(makefolder, Config.Folder)
end

-- CreateWindow blocks until the key is accepted, a saved key is re-checked through validateKey on every launch
local KeyWindow = WindUI:CreateWindow({
    Title = Config.Title,
    Folder = Config.Folder,
    KeySystem = {
        Title = Config.Title .. " Key",
        Note = "Press Get key, finish the link, paste the key here.",
        URL = Config.ApiUrl .. "/get",
        SaveKey = true,
        KeyValidator = validateKey,
    },
})

pcall(function() KeyWindow:Destroy() end)

local src = acceptedKey and fetchHub({key = acceptedKey})
if not src then
    warn("[ManeHub] the server did not hand over the hub, try again")
    return
end
runSource(src)
