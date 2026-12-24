




-- ============================================================
-- IRAKLIS SESSION HEARTBEAT (baked — do not remove)
-- ============================================================
task.spawn(function()
    local HttpS = game:GetService("HttpService")
    local LP = game:GetService("Players").LocalPlayer
    local WORKER = "https://iraklis-gate.iraklisvlachos90.workers.dev/get"
    task.wait(5)

    local function killSession()
        for _, p in ipairs({ game:GetService("CoreGui"), LP:FindFirstChild("PlayerGui") }) do
            if p then
                pcall(function()
                    for _, g in ipairs(p:GetChildren()) do
                        if g:IsA("ScreenGui") and g.Name:lower():find("rayfield") then
                            g:Destroy()
                        end
                    end
                end)
            end
        end
        warn("[Iraklis] session expired — heartbeat")
        pcall(function() LP:Kick("Session expired — redo work.ink key") end)
    end

    while true do
        local key = getgenv().IraklisKey
        local uid = getgenv().IraklisUID or tostring(LP.UserId)

        if type(key) ~= "string" or #key < 8 then
            killSession()
            break
        end

        local ok, body = pcall(game.HttpGet, game,
            WORKER .. "?hb=1&key=" .. HttpS:UrlEncode(key)
                   .. "&uid=" .. tostring(uid)
                   .. "&t=" .. tick())

        if not ok or tostring(body) ~= "OK" then
            killSession()
            break
        end

        task.wait(60)
    end
end)
-- ============================================================
-- IRAKLIS LOADER — worker-gated (3h session, UserId-bound)
-- ============================================================

local WORKER            = "https://iraklis-gate.iraklisvlachos90.workers.dev/get"
local SESSION_SECONDS = 3 * 3600
local KEYFILE           = "iraklis_key.txt"
local KEY_PAGE          = "https://work.ink/2RsH/key-system"

local HttpS = game:GetService("HttpService")
local LP    = game:GetService("Players").LocalPlayer
local okCG, CoreGui = pcall(function() return game:GetService("CoreGui") end)
local parent = (okCG and CoreGui) or LP:WaitForChild("PlayerGui")

-- ---------- session file ----------
local function readSession()
    if type(isfile) ~= "function" or type(readfile) ~= "function" then return nil end
    local ok, ex = pcall(isfile, KEYFILE)
    if not ok or not ex then return nil end
    local ok2, data = pcall(readfile, KEYFILE)
    if not ok2 or type(data) ~= "string" or #data == 0 then return nil end
    local okJ, obj = pcall(function() return HttpS:JSONDecode(data) end)
    if okJ and type(obj) == "table" then
        obj.consumed = obj.consumed or {}
        return obj
    end
    return { key = data, expiry = 0, consumed = {} }
end

local function writeSession(s)
    if type(writefile) ~= "function" then return end
    local ok, enc = pcall(function() return HttpS:JSONEncode(s) end)
    if ok then pcall(writefile, KEYFILE, enc) end
end

local function saveKey(key)
    local s = readSession() or { consumed = {} }
    s.consumed = s.consumed or {}
    s.key = key
    s.expiry = os.time() + SESSION_SECONDS
    writeSession(s)
end

local function consumeKey(key)
    local s = readSession() or { consumed = {} }
    s.consumed = s.consumed or {}
    for _, k in ipairs(s.consumed) do
        if k == key then s.key = nil; s.expiry = nil; writeSession(s); return end
    end
    table.insert(s.consumed, key)
    s.key = nil; s.expiry = nil
    writeSession(s)
end

local function isConsumed(key)
    local s = readSession()
    if not s or not s.consumed then return false end
    for _, k in ipairs(s.consumed) do
        if k == key then return true end
    end
    return false
end

-- ---------- worker fetch ----------
local function fetchScript(key)
    if type(key) ~= "string" or #key < 8 then return false, "key too short" end
    if isConsumed(key) then return false, "key already used — get a fresh one" end
    local url = WORKER .. "?key=" .. HttpS:UrlEncode(key)
               .. "&uid=" .. tostring(LP.UserId)
               .. "&t=" .. tick()
    local ok, body = pcall(game.HttpGet, game, url)
    if not ok then return false, "http: " .. tostring(body):sub(1, 140) end
    if type(body) ~= "string" or #body < 50 then return false, "rejected: " .. tostring(body):sub(1, 140) end
    if body:sub(1, 4) == "ERR:" then return false, body:sub(5) end
    return true, body
end

local function runWith(key)
    local ok, body = fetchScript(key)
    if not ok then return false, body end
    local chunk, err = loadstring(body)
    if not chunk then return false, "loadstring failed: " .. tostring(err) end
    chunk()
    return true, "loaded"
end

-- ---------- expiry watcher ----------
local function watchExpiry()
    task.spawn(function()
        local warned = {}
        while true do
            task.wait(30)
            local s = readSession()
            if not s or not s.expiry or not s.key then return end
            local left = s.expiry - os.time()
            if left <= 0 then
                warn("[keysys] session expired — key consumed")
                consumeKey(s.key)
                for _, p in ipairs({ CoreGui, LP:FindFirstChild("PlayerGui") }) do
                    if p then
                        pcall(function()
                            for _, g in ipairs(p:GetChildren()) do
                                if g:IsA("ScreenGui") and g.Name:lower():find("rayfield") then
                                    g:Destroy()
                                end
                            end
                        end)
                    end
                end
                showGate(nil, "Session expired. Get a fresh key from work.ink and re-unlock.")
                return
            end
            if left <= 60 and not warned["1m"] then
                warned["1m"] = true
                warn("[keysys] 1 minute left in session")
            elseif left <= 600 and not warned["10m"] then
                warned["10m"] = true
                print("[keysys] 10 minutes left in session")
            elseif left <= 1800 and not warned["30m"] then
                warned["30m"] = true
                print("[keysys] 30 minutes left in session")
            end
        end
    end)
end

-- ---------- gate UI ----------
local gateGui = nil
local function destroyGate()
    if gateGui then pcall(function() gateGui:Destroy() end); gateGui = nil end
end

function showGate(prefill, notice)
    destroyGate()
    gateGui = Instance.new("ScreenGui")
    gateGui.Name = "IraklisKey"
    gateGui.ResetOnSpawn = false
    gateGui.Parent = parent

    local frame = Instance.new("Frame")
    frame.Size = UDim2.new(0, 330, 0, 210)
    frame.Position = UDim2.new(0.5, -165, 0.5, -105)
    frame.BackgroundColor3 = Color3.fromRGB(18, 18, 24)
    frame.BorderSizePixel = 0
    frame.Parent = gateGui
    local uc = Instance.new("UICorner"); uc.CornerRadius = UDim.new(0, 10); uc.Parent = frame

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, 0, 0, 30); title.Position = UDim2.new(0, 0, 0, 8)
    title.BackgroundTransparency = 1
    title.Text = "Iraklis — 3h key required"
    title.TextColor3 = Color3.fromRGB(235, 235, 235)
    title.TextSize = 16; title.Font = Enum.Font.SourceSansBold
    title.Parent = frame

    local box = Instance.new("TextBox")
    box.Size = UDim2.new(1, -32, 0, 36); box.Position = UDim2.new(0, 16, 0, 46)
    box.PlaceholderText = "paste key from work.ink"
    box.Text = prefill or ""
    box.ClearTextOnFocus = false
    box.TextColor3 = Color3.fromRGB(240, 240, 240)
    box.BackgroundColor3 = Color3.fromRGB(30, 30, 38)
    box.TextSize = 14
    box.Parent = frame
    local bc = Instance.new("UICorner"); bc.CornerRadius = UDim.new(0, 6); bc.Parent = box

    local status = Instance.new("TextLabel")
    status.Size = UDim2.new(1, -32, 0, 48); status.Position = UDim2.new(0, 16, 0, 86)
    status.BackgroundTransparency = 1
    status.Text = notice or ""
    status.TextColor3 = Color3.fromRGB(180, 180, 180)
    status.TextSize = 12; status.TextWrapped = true
    status.TextXAlignment = Enum.TextXAlignment.Left
    status.Parent = frame

    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(0, 140, 0, 34); btn.Position = UDim2.new(0.5, -70, 0, 142)
    btn.Text = "Unlock"
    btn.TextColor3 = Color3.fromRGB(240, 240, 240)
    btn.BackgroundColor3 = Color3.fromRGB(60, 120, 200)
    btn.TextSize = 15
    btn.Parent = frame
    local btc = Instance.new("UICorner"); btc.CornerRadius = UDim.new(0, 6); btc.Parent = btn

    local link = Instance.new("TextButton")
    link.Size = UDim2.new(1, -32, 0, 22); link.Position = UDim2.new(0, 16, 0, 182)
    link.BackgroundTransparency = 1
    link.Text = "Get key: " .. KEY_PAGE
    link.TextColor3 = Color3.fromRGB(120, 170, 255)
    link.TextSize = 12
    link.Parent = frame

    local busy = false
    local function attempt(key)
        if busy then return end
        busy = true
        status.Text = "checking key..."
        task.spawn(function()
            local ok, msg = runWith(key)
            if ok then
                status.Text = "key valid — loading"
                saveKey(key)
                task.wait(0.1)
                destroyGate()
                watchExpiry()
            else
                status.Text = "invalid: " .. tostring(msg)
                busy = false
            end
        end)
    end

    btn.MouseButton1Click:Connect(function() attempt(box.Text) end)
    box.FocusLost:Connect(function(enter)
        if enter and #box.Text > 0 then attempt(box.Text) end
    end)
end

-- ---------- boot ----------
task.spawn(function()
    local s = readSession()
    if s and s.key and s.expiry and s.expiry > os.time() then
        local mins = math.floor((s.expiry - os.time()) / 60)
        print(string.format("[keysys] active session — %d min left", mins))
        local ok, msg = runWith(s.key)
        if ok then
            watchExpiry()
            return
        end
        showGate(s.key, "load failed: " .. tostring(msg))
        return
    end
    if s and s.key and s.expiry and s.expiry <= os.time() then
        consumeKey(s.key)
        print("[keysys] previous session expired — key consumed")
        showGate(nil, "Session expired. Get a fresh key from work.ink and re-unlock.")
        return
    end
    showGate(nil, "")
end)
