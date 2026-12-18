--[[
    Mie Gadoan Hub v14
    UI: Fluent
    Credit: BALJITOT
--]]

-- ─── LOAD FLUENT ──────────────────────────────────────────────────
local function safeLoad(urls, name)
    for _, url in ipairs(urls) do
        local ok, body = pcall(function() return game:HttpGet(url) end)
        if ok and type(body) == "string" and #body > 100 and not body:find("404: Not Found") then
            local fn, err = loadstring(body)
            if type(fn) == "function" then
                local okRun, res = pcall(fn)
                if okRun and res then return res end
            else
                warn("[Hub] Gagal compile " .. tostring(name) .. ": " .. tostring(err))
            end
        end
    end
    return nil
end

local Fluent = safeLoad({
    "https://github.com/dawid-scripts/Fluent/releases/latest/download/main.lua",
    "https://raw.githubusercontent.com/dawid-scripts/Fluent/master/main.lua",
    "https://raw.githubusercontent.com/Footagesus/Fluent/main/main.lua"
}, "Fluent")

if not Fluent then
    warn("[Hub] Fluent gagal dimuat! Cek koneksi atau HTTP executor.")
    return
end

local SaveManager = safeLoad({
    "https://raw.githubusercontent.com/dawid-scripts/Fluent/master/Addons/SaveManager.lua"
}, "SaveManager")

local InterfaceManager = safeLoad({
    "https://raw.githubusercontent.com/dawid-scripts/Fluent/master/Addons/InterfaceManager.lua"
}, "InterfaceManager")

-- ─── SERVICES & REMOTES ───────────────────────────────────────────
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService        = game:GetService("RunService")
local VirtualUser       = game:GetService("VirtualUser")
local HttpService       = game:GetService("HttpService")
local UserInputService  = game:GetService("UserInputService")
local LocalPlayer       = Players.LocalPlayer

local httpRequest = (syn and syn.request) or (http and http.request) or http_request or request

local Remotes          = ReplicatedStorage:WaitForChild("Remotes", 10)
local BuyRemote        = Remotes and Remotes:FindFirstChild("Buy")
local ClaimQuestRemote = Remotes and Remotes:FindFirstChild("ClaimQuest")
local QuestRemote      = Remotes and Remotes:FindFirstChild("Quest")
local CheatRemote      = Remotes and Remotes:FindFirstChild("Cheat")

-- ─── KATALOG DINAMIS + ID VALID REMOTE SPY ────────────────────────
local GameConfig      = {}
local CatalogItems    = {}
local CatalogUpgrades = { "api", "promosi", "resep", "wifi", "sepatu", "turbo", "aplikasi", "qr" }
local CatalogDishes   = { "mie_gadoan", "mie_engklek", "mie_bentengan", "es_teh", "es_congklak", "es_layangan", "es_gasing", "pangsit_goreng", "siomay_ayam", "lumpia_udang", "udang_keju" }
local CatalogStaff    = { "Koki", "Pelayan", "Kasir" }

pcall(function()
    local shared = ReplicatedStorage:FindFirstChild("Shared")
    if shared and shared:FindFirstChild("Config") then
        GameConfig = require(shared.Config)
    end
end)

if type(GameConfig) == "table" and type(GameConfig.ItemsById) == "table" then
    for id, info in pairs(GameConfig.ItemsById) do
        if type(info) == "table" then
            table.insert(CatalogItems, {
                id    = info.Id or id,
                name  = info.Name or id,
                tab   = info.Tab or "Other",
                price = info.Price or 0
            })
        end
    end
    table.sort(CatalogItems, function(a, b) return (a.price or 0) < (b.price or 0) end)
end

-- ─── CONFIG & STATE ───────────────────────────────────────────────
local cfg = {
    autoServeEnabled    = false,
    autoTakeOrder       = true,
    autoDeliveryRack    = true,
    autoCookEnabled     = true,
    autoCleanEnabled    = false,
    autoQuestEnabled    = true,
    autoBuyItems        = false,
    autoUpgradeFacility = false,
    autoUnlockDish      = false,
    autoBuyStaff        = false,
    walkSpeedEnabled    = false,
    walkSpeedValue      = 14,
    antiAfkEnabled      = true,
    serveDelay          = 10.0,
    cookWait            = 10.0,
    webhookUrl          = "",
    webhookEnabled      = false,
}

local isBusy           = false
local busyStartTime    = 0
local lastCookAttempt  = {}
local lastCustomerTry  = {}
local statsServed      = 0
local statsCleaned     = 0
local statsQuests      = 0

-- ─── HELPERS ──────────────────────────────────────────────────────
local function notify(title, content, duration)
    pcall(function()
        Fluent:Notify({ Title = title or "Hub", Content = content or "", Duration = duration or 3 })
    end)
end

local function hasAnyKeyword(str, keywords)
    if not str or str == "" then return false end
    for _, kw in ipairs(keywords) do
        if str:find(kw, 1, true) then
            return true
        end
    end
    return false
end

local function cleanDishName(str)
    if not str or str == "" then return "" end
    local s = str:lower()
    s = s:gsub("%s+lv%.?%s*%d+", "")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    return s
end

local function getHRP()
    local char = LocalPlayer.Character
    return char and char:FindFirstChild("HumanoidRootPart")
end

local function getHumanoid()
    local char = LocalPlayer.Character
    return char and char:FindFirstChildOfClass("Humanoid")
end

local function safeTeleport(cf)
    local hrp = getHRP()
    local hum = getHumanoid()
    if not hrp or not cf then return end
    if hum and hum.Sit then hum.Sit = false task.wait(0.05) end
    hrp.AssemblyLinearVelocity = Vector3.zero
    hrp.CFrame = cf
end

local function tpToPart(part, offset)
    local hrp = getHRP()
    if not hrp or not part or not part.Parent then return false end
    local ok, pos = pcall(function()
        return part:IsA("Model") and part:GetPivot().Position or part.Position
    end)
    if not ok or not pos then return false end
    safeTeleport(CFrame.new(pos + (offset or Vector3.new(0, 2, 2.2))))
    return true
end

local function triggerPromptSafe(prompt)
    if not prompt or not prompt.Parent or not prompt.Enabled then return false end
    if fireproximityprompt then
        pcall(function() fireproximityprompt(prompt) end)
    else
        pcall(function() prompt:InputHoldBegin() end)
        task.wait((prompt.HoldDuration or 0) + 0.1)
        pcall(function() prompt:InputHoldEnd() end)
    end
    return true
end

local function invokeBuy(category, itemId)
    if not BuyRemote or not BuyRemote:IsA("RemoteFunction") then return false end
    local ok, res = pcall(function()
        return BuyRemote:InvokeServer(category, itemId)
    end)
    return ok and res
end

-- ─── DETEKSI TARGET HIGHLIGHT KUNING DI WORKSPACE (ID + EN) ────────
local function findHighlightedPrompt()
    for _, obj in ipairs(workspace:GetDescendants()) do
        if (obj:IsA("Highlight") and obj.Enabled) or (obj:IsA("SelectionBox") and obj.Visible) then
            local target = (obj:IsA("Highlight") and obj.Adornee) or (obj:IsA("SelectionBox") and obj.Adornee) or obj.Parent
            if target and target.Parent then
                local searchRoot = target
                if searchRoot.Parent and searchRoot.Parent:IsA("Model") and searchRoot.Parent ~= workspace then
                    searchRoot = searchRoot.Parent
                end

                for _, sub in ipairs(searchRoot:GetDescendants()) do
                    if sub:IsA("ProximityPrompt") and sub.Enabled then
                        local act = (sub.ActionText or ""):lower()
                        if hasAnyKeyword(act, { "antar", "taruh", "serah", "serve", "deliver", "place", "put", "drop", "give" }) then
                            local part = sub.Parent
                            if part and part:IsA("Attachment") then part = part.Parent end
                            if part and part.Parent then
                                return { prompt = sub, part = part }
                            end
                        end
                    end
                end
            end
        end
    end
    return nil
end

-- ─── DETEKSI STATUS TANGAN & TUJUAN PERSIS DARI UI & KARAKTER ─────
local function getHandStatusFromUI()
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if pg then
        for _, obj in ipairs(pg:GetDescendants()) do
            if obj:IsA("TextLabel") and obj.Visible then
                local raw = obj.Text or ""
                local clean = raw:gsub("<[^>]+>", ""):gsub("%s+", " ")
                local low = clean:lower()

                if hasAnyKeyword(low, { "membawa:", "carrying:", "holding:" }) then
                    local isOnline = hasAnyKeyword(low, { "delivery", "online", "loket", "rak", "rack", "counter", "antar #", "deliver #" }) or (low:find("#%d+") ~= nil)
                    local targetDest = low:match("→%s*(.+)$") or low:match("%-%>%s*(.+)$") or ""
                    targetDest = targetDest:gsub("^%s+", ""):gsub("%s+$", "")

                    local itemPart = low:match("membawa:%s*([^→%-]+)") or low:match("carrying:%s*([^→%-]+)") or low:match("holding:%s*([^→%-]+)") or ""
                    itemPart = cleanDishName(itemPart)

                    return {
                        holding    = true,
                        rawText    = clean,
                        itemName   = itemPart,
                        targetDest = targetDest,
                        isOnline   = isOnline,
                    }
                end
            end
        end
    end

    local char = LocalPlayer.Character
    if char then
        for _, child in ipairs(char:GetChildren()) do
            if child:IsA("Tool") or child:IsA("Model") or child:IsA("BasePart") then
                local n = child.Name:lower()
                if hasAnyKeyword(n, { "mie", "noodle", "teh", "tea", "dish", "food", "drink", "tray", "dimsum", "pangsit", "siomay", "lumpia", "udang", "gadoan", "engklek", "bentengan", "congklak", "layangan", "gasing" }) then
                    return { holding = true, rawText = child.Name, itemName = cleanDishName(n), targetDest = "", isOnline = false }
                end
            end
        end
    end

    return { holding = false }
end

-- ─── WEBHOOK DISCORD ──────────────────────────────────────────────
local function sendWebhook(title, description, colorHex)
    if not httpRequest then return false, "Executor tidak support HTTP" end
    local url = (cfg.webhookUrl or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if url == "" or not url:find("^https://") then return false, "URL Webhook tidak valid" end
    local payload = {
        username = "Mie Gadoan Notifier",
        embeds = {{
            title = title,
            description = description,
            color = colorHex or 15844367,
            footer = { text = "Player: " .. LocalPlayer.Name .. " • " .. os.date("%H:%M:%S") }
        }}
    }
    local ok, res = pcall(function()
        return httpRequest({
            Url = url,
            Method = "POST",
            Headers = { ["Content-Type"] = "application/json" },
            Body = HttpService:JSONEncode(payload)
        })
    end)
    if ok and res and (res.StatusCode == 200 or res.StatusCode == 204) then
        return true, "Terkirim!"
    end
    return false, "Gagal mengirim webhook"
end

-- ─── PENCOCOKAN PESANAN, STASIUN MASAK & MEJA (ID + EN) ───────────
local function getActivePrompts()
    local list = {}
    for _, obj in ipairs(workspace:GetDescendants()) do
        if obj:IsA("ProximityPrompt") and obj.Enabled then
            local part = obj.Parent
            if part and part:IsA("Attachment") then part = part.Parent end
            if part and part.Parent and (part:IsA("BasePart") or part:IsA("Model")) then
                local parentChain = ""
                pcall(function() parentChain = obj:GetFullName():lower() end)
                table.insert(list, {
                    prompt      = obj,
                    part        = part,
                    fullName    = parentChain,
                    act         = (obj.ActionText or ""):lower(),
                    objTxt      = (obj.ObjectText or ""):lower(),
                    cleanObj    = cleanDishName(obj.ObjectText or ""),
                    rawObj      = obj.ObjectText or ""
                })
            end
        end
    end
    return list
end

local function stationMatchesOrder(stationObjTxt, orderObjTxt)
    local s = cleanDishName(stationObjTxt)
    local o = cleanDishName(orderObjTxt)
    if s == "" or o == "" then return false end

    if hasAnyKeyword(o, { "teh", "tea", "es ", "ice", "minum", "drink", "jus", "juice", "kopi", "coffee", "congklak", "layangan", "gasing" }) then
        return hasAnyKeyword(s, { "dispenser", "es", "ice", "minum", "drink" })
    end

    if hasAnyKeyword(o, { "mie", "noodle", "gadoan", "engklek", "bentengan", "bakmi", "ramen" }) then
        return hasAnyKeyword(s, { "kompor", "stove", "mie", "noodle", "cooker" })
    end

    if hasAnyKeyword(o, { "dimsum", "kukus", "steam", "siomay", "lumpia", "udang", "shrimp", "pangsit", "dumpling", "wonton" }) then
        return hasAnyKeyword(s, { "kukus", "steam", "dimsum" })
    end

    for word in o:gmatch("%a+") do
        if #word >= 3 and word ~= "lv" and s:find(word, 1, true) then
            return true
        end
    end

    return false
end

local function itemMatchesText(aTxt, bTxt)
    local a = cleanDishName(aTxt)
    local b = cleanDishName(bTxt)
    if a == "" or b == "" then return false end
    if a:find(b, 1, true) or b:find(a, 1, true) then return true end
    for word in b:gmatch("%a+") do
        if #word >= 3 and word ~= "lv" and a:find(word, 1, true) then
            return true
        end
    end
    return false
end

-- ─── FUNGSI ANTAR PESANAN BERDASARKAN HIGHLIGHT / UI ──────────────
local function deliverHeldItem(customers, deliveryRack)
    local now = os.clock()

    local hlTarget = findHighlightedPrompt()
    if hlTarget and hlTarget.prompt and hlTarget.part then
        if tpToPart(hlTarget.part, Vector3.new(0, 2, 2.5)) then
            task.wait(cfg.serveDelay)
            triggerPromptSafe(hlTarget.prompt)
            statsServed = statsServed + 1
            task.wait((hlTarget.prompt.HoldDuration or 0) + cfg.serveDelay)
            return true
        end
    end

    local hand = getHandStatusFromUI()
    if hand and hand.isOnline and deliveryRack then
        if tpToPart(deliveryRack.part, Vector3.new(0, 2, 2.5)) then
            task.wait(cfg.serveDelay)
            triggerPromptSafe(deliveryRack.prompt)
            statsServed = statsServed + 1
            task.wait((deliveryRack.prompt.HoldDuration or 0) + cfg.serveDelay)
            return true
        end
    end

    if hand and hand.targetDest ~= "" then
        for _, cust in ipairs(customers) do
            if cust.fullName:find(hand.targetDest, 1, true) or cust.objTxt:find(hand.targetDest, 1, true) then
                if (now - (lastCustomerTry[cust.prompt] or 0)) >= 4.0 then
                    lastCustomerTry[cust.prompt] = now
                    if tpToPart(cust.part, Vector3.new(0, 2, 2.5)) then
                        task.wait(cfg.serveDelay)
                        triggerPromptSafe(cust.prompt)
                        statsServed = statsServed + 1
                        task.wait((cust.prompt.HoldDuration or 0) + cfg.serveDelay)
                        return true
                    end
                end
            end
        end
    end

    for _, cust in ipairs(customers) do
        if (not hand or hand.itemName == "" or itemMatchesText(cust.cleanObj, hand.itemName)) and (now - (lastCustomerTry[cust.prompt] or 0)) >= 4.0 then
            lastCustomerTry[cust.prompt] = now
            if tpToPart(cust.part, Vector3.new(0, 2, 2.5)) then
                task.wait(cfg.serveDelay)
                triggerPromptSafe(cust.prompt)
                statsServed = statsServed + 1
                task.wait((cust.prompt.HoldDuration or 0) + cfg.serveDelay)
                return true
            end
        end
    end

    if cfg.autoDeliveryRack and deliveryRack then
        if tpToPart(deliveryRack.part, Vector3.new(0, 2, 2.5)) then
            task.wait(cfg.serveDelay)
            triggerPromptSafe(deliveryRack.prompt)
            statsServed = statsServed + 1
            task.wait((deliveryRack.prompt.HoldDuration or 0) + cfg.serveDelay)
            return true
        end
    end

    return false
end

-- ─── SMART AUTO SERVE (ANTI-DEADLOCK) ────────────────────────────
local function runAutoServeStep()
    local prompts      = getActivePrompts()
    local orderPrompts = {}
    local customers    = {}
    local takeStations = {}
    local cookStations = {}
    local deliveryRack = nil

    for _, p in ipairs(prompts) do
        if hasAnyKeyword(p.act, { "ambil pesanan", "pesanan", "take order", "order" }) then
            table.insert(orderPrompts, p)
        elseif hasAnyKeyword(p.act, { "antar makanan", "antar", "serve", "deliver", "give" }) then
            table.insert(customers, p)
        elseif p.act == "ambil" or p.act == "take" or p.act == "pick up" or p.act == "grab" then
            table.insert(takeStations, p)
        elseif hasAnyKeyword(p.act, { "masak", "cook", "make", "prepare", "brew" }) then
            table.insert(cookStations, p)
        elseif hasAnyKeyword(p.act, { "taruh di rak", "place on rack", "put on rack", "rack" }) or hasAnyKeyword(p.objTxt, { "loket delivery", "delivery counter", "delivery rack" }) then
            deliveryRack = p
        end
    end

    local hrp = getHRP()
    if not hrp then return end
    local now = os.clock()

    local hand = getHandStatusFromUI()
    if hand and hand.holding then
        local origCFrame = hrp.CFrame
        deliverHeldItem(customers, deliveryRack)
        safeTeleport(origCFrame)
        return
    end

    if cfg.autoTakeOrder and #orderPrompts > 0 then
        for _, ord in ipairs(orderPrompts) do
            if (now - (lastCustomerTry[ord.prompt] or 0)) >= 4.0 then
                lastCustomerTry[ord.prompt] = now
                local origCFrame = hrp.CFrame

                if tpToPart(ord.part, Vector3.new(0, 2, 2.5)) then
                    task.wait(cfg.serveDelay)
                    triggerPromptSafe(ord.prompt)
                    task.wait((ord.prompt.HoldDuration or 0) + cfg.serveDelay)
                end

                safeTeleport(origCFrame)
                return
            end
        end
    end

    if #takeStations > 0 then
        local chosenTake = nil

        for _, take in ipairs(takeStations) do
            for _, cust in ipairs(customers) do
                if itemMatchesText(take.cleanObj, cust.cleanObj) then
                    chosenTake = take
                    break
                end
            end
            if chosenTake then break end
        end

        if not chosenTake and cfg.autoDeliveryRack and deliveryRack then
            chosenTake = takeStations[1]
        end

        if chosenTake then
            local origCFrame = hrp.CFrame

            if tpToPart(chosenTake.part, Vector3.new(0, 2, 2)) then
                task.wait(cfg.serveDelay)
                triggerPromptSafe(chosenTake.prompt)
                task.wait((chosenTake.prompt.HoldDuration or 0) + 0.15)

                if cfg.autoServeEnabled then
                    deliverHeldItem(customers, deliveryRack)
                end
            end

            safeTeleport(origCFrame)
            return
        end
    end

    if cfg.autoCookEnabled and #cookStations > 0 and (#customers > 0 or (cfg.autoDeliveryRack and deliveryRack)) then
        local targetCook = nil

        for _, cust in ipairs(customers) do
            for _, cook in ipairs(cookStations) do
                if stationMatchesOrder(cook.objTxt, cust.objTxt) and (now - (lastCookAttempt[cook.prompt] or 0)) >= 4.0 then
                    targetCook = cook
                    break
                end
            end
            if targetCook then break end
        end

        if not targetCook and #customers == 0 and cfg.autoDeliveryRack and deliveryRack then
            for _, cook in ipairs(cookStations) do
                if (now - (lastCookAttempt[cook.prompt] or 0)) >= 4.0 then
                    targetCook = cook
                    break
                end
            end
        end

        if targetCook then
            lastCookAttempt[targetCook.prompt] = now
            local origCFrame = hrp.CFrame

            if tpToPart(targetCook.part, Vector3.new(0, 2, 2)) then
                task.wait(cfg.serveDelay)
                triggerPromptSafe(targetCook.prompt)
                task.wait((targetCook.prompt.HoldDuration or 0) + cfg.cookWait)

                local handAfterCook = getHandStatusFromUI()
                if (handAfterCook and handAfterCook.holding) or findHighlightedPrompt() then
                    local freshPrompts = getActivePrompts()
                    local freshCusts = {}
                    local freshRack = nil
                    for _, fp in ipairs(freshPrompts) do
                        if hasAnyKeyword(fp.act, { "antar makanan", "antar", "serve", "deliver", "give" }) then
                            table.insert(freshCusts, fp)
                        elseif hasAnyKeyword(fp.act, { "taruh di rak", "place on rack", "put on rack", "rack" }) or hasAnyKeyword(fp.objTxt, { "loket delivery", "delivery" }) then
                            freshRack = fp
                        end
                    end
                    deliverHeldItem(freshCusts, freshRack or deliveryRack)
                end
            end

            safeTeleport(origCFrame)
            return
        end
    end
end

local function processAutoServe()
    if isBusy or not cfg.autoServeEnabled then return end
    isBusy = true
    busyStartTime = os.clock()
    pcall(runAutoServeStep)
    isBusy = false
end

-- ─── AUTO BERSIH MEJA ('Bersihkan' / 'Clean') ─────────────────────
local function runAutoCleanStep()
    local prompts = getActivePrompts()
    local dirtyList = {}
    for _, p in ipairs(prompts) do
        if hasAnyKeyword(p.act, { "bersihkan", "bersih", "clean", "wipe", "clear" }) then
            table.insert(dirtyList, p)
        end
    end

    if #dirtyList == 0 then return end

    local hrp = getHRP()
    if not hrp then return end
    local origCFrame = hrp.CFrame

    for _, item in ipairs(dirtyList) do
        if not cfg.autoCleanEnabled then break end
        if item.prompt and item.prompt.Parent and item.prompt.Enabled then
            if tpToPart(item.part, Vector3.new(0, 2, 2)) then
                task.wait(cfg.serveDelay)
                triggerPromptSafe(item.prompt)
                statsCleaned = statsCleaned + 1
                task.wait((item.prompt.HoldDuration or 0) + cfg.serveDelay)
            end
        end
    end

    safeTeleport(origCFrame)
end

local function processAutoClean()
    if isBusy or not cfg.autoCleanEnabled then return end
    isBusy = true
    busyStartTime = os.clock()
    pcall(runAutoCleanStep)
    isBusy = false
end

-- ─── AUTO CLAIM QUEST ─────────────────────────────────────────────
local function processAutoQuest()
    if ClaimQuestRemote and ClaimQuestRemote:IsA("RemoteFunction") then
        local ok, res = pcall(function() return ClaimQuestRemote:InvokeServer() end)
        if ok and res then
            statsQuests = statsQuests + 1
            notify("Quest Selesai", "Hadiah quest berhasil diklaim!", 3)
            if cfg.webhookEnabled then
                task.spawn(sendWebhook, "Quest Claimed", "Berhasil klaim quest otomatis!", 5763719)
            end
        end
    end
end

if QuestRemote and QuestRemote:IsA("RemoteEvent") then
    QuestRemote.OnClientEvent:Connect(function()
        if cfg.autoQuestEnabled then
            task.delay(0.3, processAutoQuest)
        end
    end)
end

-- ─── AUTO UPGRADE, MENU, ITEM & STAFF ─────────────────────────────
local itemCursor    = 1
local upgradeCursor = 1
local dishCursor    = 1
local staffCursor   = 1

local function processAutoUpgrades()
    if cfg.autoUpgradeFacility and #CatalogUpgrades > 0 then
        local upgId = CatalogUpgrades[upgradeCursor]
        if upgId then invokeBuy("upgrade", upgId) end
        upgradeCursor = (upgradeCursor % #CatalogUpgrades) + 1
    end

    if cfg.autoUnlockDish and #CatalogDishes > 0 then
        local dId = CatalogDishes[dishCursor]
        if dId then
            invokeBuy("dish", dId)
            invokeBuy("menu", dId)
        end
        dishCursor = (dishCursor % #CatalogDishes) + 1
    end

    if cfg.autoBuyItems and #CatalogItems > 0 then
        local entry = CatalogItems[itemCursor]
        if entry then invokeBuy("item", entry.id) end
        itemCursor = (itemCursor % #CatalogItems) + 1
    end

    if cfg.autoBuyStaff and #CatalogStaff > 0 then
        local sId = CatalogStaff[staffCursor]
        if sId then invokeBuy("staff", sId) end
        staffCursor = (staffCursor % #CatalogStaff) + 1
    end
end

-- ─── ANTI AFK ─────────────────────────────────────────────────────
LocalPlayer.Idled:Connect(function()
    if cfg.antiAfkEnabled then
        pcall(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new())
        end)
    end
end)

-- ─── BUILD FLUENT UI ──────────────────────────────────────────────
local isMobile = UserInputService.TouchEnabled
local Window = Fluent:CreateWindow({
    Title       = "Mie Gadoan Hub v14",
    SubTitle    = "by BALJITOT",
    TabWidth    = isMobile and 115 or 145,
    Size        = isMobile and UDim2.fromOffset(490, 320) or UDim2.fromOffset(580, 440),
    Acrylic     = false,
    Theme       = "Dark",
    MinimizeKey = Enum.KeyCode.RightShift
})

local Tabs = {
    Farm     = Window:AddTab({ Title = "Auto Farm",    Icon = "zap" }),
    Upgrade  = Window:AddTab({ Title = "Shop & Staff", Icon = "shopping-bag" }),
    World    = Window:AddTab({ Title = "Teleport",     Icon = "map-pin" }),
    Stats    = Window:AddTab({ Title = "Stats",        Icon = "bar-chart-2" }),
    Player   = Window:AddTab({ Title = "Player",       Icon = "user" }),
    Settings = Window:AddTab({ Title = "Settings",     Icon = "settings" }),
}

-- ══ TAB 1: AUTO FARM ═════════════════════════════════════════════
local SecFarm = Tabs.Farm:AddSection("Otomatisasi Restoran")

SecFarm:AddToggle("autoServeEnabled", {
    Title       = "Auto Layani",
    Description = "Otomatis masak & antar pesanan; jeda antar aksi 5 detik",
    Default     = false,
    Callback    = function(val)
        cfg.autoServeEnabled = val
        isBusy = false
    end
})

SecFarm:AddToggle("autoTakeOrder", {
    Title       = "Auto Ambil Pesanan",
    Description = "Otomatis catat pesanan pelanggan baru",
    Default     = true,
    Callback    = function(val) cfg.autoTakeOrder = val end
})

SecFarm:AddToggle("autoCookEnabled", {
    Title       = "Auto Masak",
    Description = "Masak mie, minuman & dimsum sesuai pesanan",
    Default     = true,
    Callback    = function(val) cfg.autoCookEnabled = val end
})

SecFarm:AddToggle("autoDeliveryRack", {
    Title       = "Auto Delivery Online",
    Description = "Taruh pesanan online otomatis ke loket delivery",
    Default     = true,
    Callback    = function(val) cfg.autoDeliveryRack = val end
})

SecFarm:AddToggle("autoCleanEnabled", {
    Title       = "Auto Bersih Meja",
    Description = "Bersihkan meja kotor setelah pelanggan selesai",
    Default     = false,
    Callback    = function(val) cfg.autoCleanEnabled = val end
})

SecFarm:AddToggle("autoQuestEnabled", {
    Title       = "Auto Claim Quest",
    Description = "Klaim hadiah otomatis saat misi selesai",
    Default     = true,
    Callback    = function(val)
        cfg.autoQuestEnabled = val
        if val then task.spawn(processAutoQuest) end
    end
})

local SecTiming = Tabs.Farm:AddSection("Pengaturan Delay")

SecTiming:AddDropdown("cookWaitDrop", {
    Title       = "Waktu Tunggu Masak",
    Values      = { "10.0s (Semua Misi)" },
    Multi       = false,
    Default     = 1,
    Callback    = function(val)
        cfg.cookWait = 10.0
    end
})

SecTiming:AddDropdown("serveDelayDrop", {
    Title       = "Waktu Tunggu Antar Misi",
    Values      = { "10.0s (Semua Misi)" },
    Multi       = false,
    Default     = 1,
    Callback    = function(val)
        cfg.serveDelay = 10.0
    end
})

-- ══ TAB 2: SHOP & UPGRADE ════════════════════════════════════════
local SecAutoUpg = Tabs.Upgrade:AddSection("Auto Beli & Upgrade")

SecAutoUpg:AddToggle("autoUpgradeFacility", {
    Title       = "Auto Upgrade Fasilitas",
    Description = "Upgrade api, resep, turbo, QRIS, dll otomatis",
    Default     = false,
    Callback    = function(val) cfg.autoUpgradeFacility = val end
})

SecAutoUpg:AddToggle("autoUnlockDish", {
    Title       = "Auto Buka Menu",
    Description = "Buka semua menu makanan & minuman otomatis",
    Default     = false,
    Callback    = function(val) cfg.autoUnlockDish = val end
})

SecAutoUpg:AddToggle("autoBuyItems", {
    Title       = "Auto Beli Perabot & Area",
    Description = "Beli meja, dapur & ekspansi dari harga termurah",
    Default     = false,
    Callback    = function(val) cfg.autoBuyItems = val end
})

SecAutoUpg:AddToggle("autoBuyStaff", {
    Title       = "Auto Rekrut Staff",
    Description = "Rekrut Koki, Pelayan & Kasir otomatis",
    Default     = false,
    Callback    = function(val) cfg.autoBuyStaff = val end
})

local SecManualBuy = Tabs.Upgrade:AddSection("Upgrade Cepat")

SecManualBuy:AddButton({
    Title       = "Upgrade QRIS",
    Callback    = function() invokeBuy("upgrade", "qr") notify("Upgrade", "Berhasil upgrade QRIS", 2) end
})

SecManualBuy:AddButton({
    Title       = "Upgrade Api Kompor",
    Callback    = function() invokeBuy("upgrade", "api") notify("Upgrade", "Berhasil upgrade Api Kompor", 2) end
})

SecManualBuy:AddButton({
    Title       = "Upgrade Resep",
    Callback    = function() invokeBuy("upgrade", "resep") notify("Upgrade", "Berhasil upgrade Resep", 2) end
})

SecManualBuy:AddButton({
    Title       = "Upgrade Turbo",
    Callback    = function() invokeBuy("upgrade", "turbo") notify("Upgrade", "Berhasil upgrade Turbo", 2) end
})

SecManualBuy:AddButton({
    Title       = "Upgrade Aplikasi Delivery",
    Callback    = function() invokeBuy("upgrade", "aplikasi") notify("Upgrade", "Berhasil upgrade Aplikasi", 2) end
})

SecManualBuy:AddButton({
    Title       = "Rekrut Koki",
    Callback    = function() invokeBuy("staff", "Koki") notify("Rekrut", "Berhasil merekrut Koki", 2) end
})

-- ══ TAB 3: TELEPORT & WORLD ══════════════════════════════════════
local SecTP = Tabs.World:AddSection("Lokasi Cepat")

SecTP:AddButton({
    Title       = "Depan Warung (Home)",
    Description = "Kembali ke area depan restoran",
    Callback    = function()
        if CheatRemote and CheatRemote:IsA("RemoteEvent") then
            pcall(function() CheatRemote:FireServer("home") end)
        else
            safeTeleport(CFrame.new(-218.0, 3.3, -109.5))
        end
    end
})

SecTP:AddButton({
    Title       = "Kompor Mie",
    Callback    = function()
        for _, p in ipairs(getActivePrompts()) do
            if hasAnyKeyword(p.objTxt, { "kompor", "stove", "noodle" }) then tpToPart(p.part, Vector3.new(0, 2, 2.5)) return end
        end
        notify("Info", "Kompor tidak ditemukan", 2)
    end
})

SecTP:AddButton({
    Title       = "Dispenser Minuman",
    Callback    = function()
        for _, p in ipairs(getActivePrompts()) do
            if hasAnyKeyword(p.objTxt, { "dispenser", "drink", "ice" }) then tpToPart(p.part, Vector3.new(0, 2, 2.5)) return end
        end
        notify("Info", "Dispenser tidak ditemukan", 2)
    end
})

SecTP:AddButton({
    Title       = "Kukusan Dimsum",
    Callback    = function()
        for _, p in ipairs(getActivePrompts()) do
            if hasAnyKeyword(p.objTxt, { "kukus", "steam", "dimsum" }) then tpToPart(p.part, Vector3.new(0, 2, 2.5)) return end
        end
        notify("Info", "Kukusan tidak ditemukan", 2)
    end
})

SecTP:AddButton({
    Title       = "Loket Delivery",
    Callback    = function()
        for _, p in ipairs(getActivePrompts()) do
            if hasAnyKeyword(p.objTxt, { "loket delivery", "delivery" }) or hasAnyKeyword(p.act, { "taruh di rak", "rack" }) then
                tpToPart(p.part, Vector3.new(0, 2, 2.5))
                return
            end
        end
        notify("Info", "Loket Delivery tidak ditemukan", 2)
    end
})

SecTP:AddButton({
    Title       = "Bandara (Bali)",
    Callback    = function()
        for _, p in ipairs(getActivePrompts()) do
            if hasAnyKeyword(p.act, { "terbang", "fly", "bali" }) or hasAnyKeyword(p.objTxt, { "bandara", "airport" }) then
                tpToPart(p.part, Vector3.new(0, 2, 3))
                return
            end
        end
        notify("Info", "Bandara tidak ditemukan", 2)
    end
})

-- ══ TAB 4: DASHBOARD STATS ═══════════════════════════════════════
local ParaStats = Tabs.Stats:AddParagraph({
    Title   = "Statistik Sesi",
    Content = "Pesanan Diantar: 0\nMeja Dibersihkan: 0\nQuest Diklaim: 0"
})

Tabs.Stats:AddButton({
    Title       = "Reset Statistik",
    Callback    = function()
        statsServed, statsCleaned, statsQuests = 0, 0, 0
        notify("Reset", "Statistik direset ke 0", 2)
    end
})

-- ══ TAB 5: PLAYER ════════════════════════════════════════════════
local SecPlayer = Tabs.Player:AddSection("Karakter")

SecPlayer:AddToggle("antiAfkEnabled", {
    Title       = "Anti AFK",
    Description = "Mencegah kick otomatis saat diam lama",
    Default     = true,
    Callback    = function(val) cfg.antiAfkEnabled = val end
})

SecPlayer:AddToggle("walkSpeedEnabled", {
    Title       = "Custom WalkSpeed",
    Description = "Ubah kecepatan jalan karakter",
    Default     = false,
    Callback    = function(val)
        cfg.walkSpeedEnabled = val
        local hum = getHumanoid()
        if hum then hum.WalkSpeed = val and cfg.walkSpeedValue or 15 end
    end
})

SecPlayer:AddDropdown("walkSpeedDrop", {
    Title       = "Kecepatan Jalan",
    Values      = { "16 (Normal)", "24", "32", "50", "80", "120", "150 (Max)" },
    Multi       = false,
    Default     = 1,
    Callback    = function(val)
        local num = tonumber(val:match("^(%d+)")) or 16
        cfg.walkSpeedValue = num
        if cfg.walkSpeedEnabled then
            local hum = getHumanoid()
            if hum then hum.WalkSpeed = num end
        end
    end
})

-- ══ TAB 6: SETTINGS ══════════════════════════════════════════════
local SecWebhook = Tabs.Settings:AddSection("Discord Webhook")

SecWebhook:AddToggle("webhookEnabled", {
    Title       = "Notifikasi Discord",
    Description = "Kirim laporan klaim quest ke Discord",
    Default     = false,
    Callback    = function(val) cfg.webhookEnabled = val end
})

SecWebhook:AddInput("webhookUrlInput", {
    Title       = "Webhook URL",
    Default     = "",
    Placeholder = "https://discord.com/api/webhooks/...",
    Numeric     = false,
    Finished    = false,
    Callback    = function(val) if type(val) == "string" then cfg.webhookUrl = val end end
})

SecWebhook:AddButton({
    Title    = "Test Webhook",
    Callback = function()
        task.spawn(function()
            local ok, msg = sendWebhook("Webhook Terhubung", "Mie Gadoan Hub v14 siap digunakan.", 5763719)
            notify(ok and "Berhasil" or "Gagal", msg, 3)
        end)
    end
})

if InterfaceManager then
    pcall(function()
        InterfaceManager:SetLibrary(Fluent)
        InterfaceManager:SetFolder("MieGadoanHub_Fluent")
        InterfaceManager:BuildInterfaceSection(Tabs.Settings)
    end)
end

if SaveManager then
    pcall(function()
        SaveManager:SetLibrary(Fluent)
        SaveManager:SetFolder("MieGadoanHub_Fluent/configs")
        SaveManager:IgnoreThemeSettings()
        SaveManager:BuildConfigSection(Tabs.Settings)
        SaveManager:LoadAutoloadConfig()
    end)
end

Window:SelectTab(1)

-- ─── MAIN LOOP ────────────────────────────────────────────────────
local serveTimer   = 0
local cleanTimer   = 0
local questTimer   = 0
local upgradeTimer = 0
local statsTimer   = 0

RunService.Heartbeat:Connect(function(dt)
    if isBusy and (os.clock() - busyStartTime) > 10.0 then
        isBusy = false
    end

    if cfg.walkSpeedEnabled then
        local hum = getHumanoid()
        if hum and hum.WalkSpeed ~= cfg.walkSpeedValue then
            hum.WalkSpeed = cfg.walkSpeedValue
        end
    end

    if cfg.autoServeEnabled then
        serveTimer = serveTimer + dt
        if serveTimer >= 0.45 then
            serveTimer = 0
            task.spawn(processAutoServe)
        end
    end

    if cfg.autoCleanEnabled then
        cleanTimer = cleanTimer + dt
        if cleanTimer >= 1.0 then
            cleanTimer = 0
            task.spawn(processAutoClean)
        end
    end

    if cfg.autoQuestEnabled then
        questTimer = questTimer + dt
        if questTimer >= 10.0 then
            questTimer = 0
            task.spawn(function() pcall(processAutoQuest) end)
        end
    end

    if cfg.autoUpgradeFacility or cfg.autoUnlockDish or cfg.autoBuyItems or cfg.autoBuyStaff then
        upgradeTimer = upgradeTimer + dt
        if upgradeTimer >= 0.8 then
            upgradeTimer = 0
            task.spawn(function() pcall(processAutoUpgrades) end)
        end
    end

    statsTimer = statsTimer + dt
    if statsTimer >= 1.0 then
        statsTimer = 0
        pcall(function()
            ParaStats:SetDesc(string.format(
                "Pesanan Diantar: %d\nMeja Dibersihkan: %d\nQuest Diklaim: %d",
                statsServed, statsCleaned, statsQuests
            ))
        end)
    end
end)

-- ─── MOBILE FLOATING TOGGLE BUTTON ────────────────────────────────
if isMobile then
    local pg = LocalPlayer:WaitForChild("PlayerGui")
    if pg:FindFirstChild("GadoanMobileToggle") then pg.GadoanMobileToggle:Destroy() end

    local MobileGui = Instance.new("ScreenGui", pg)
    MobileGui.Name           = "GadoanMobileToggle"
    MobileGui.ResetOnSpawn   = false
    MobileGui.DisplayOrder   = 99999
    MobileGui.IgnoreGuiInset = true

    local Btn = Instance.new("TextButton", MobileGui)
    Btn.Size                   = UDim2.fromOffset(48, 48)
    Btn.Position               = UDim2.new(0, 8, 0.5, -24)
    Btn.BackgroundColor3       = Color3.fromRGB(20, 20, 30)
    Btn.BackgroundTransparency = 0.1
    Btn.Text                   = "🍜"
    Btn.TextSize               = 22
    Btn.Font                   = Enum.Font.GothamBold
    Btn.AutoButtonColor        = false
    Instance.new("UICorner", Btn).CornerRadius = UDim.new(0, 14)

    local stroke = Instance.new("UIStroke", Btn)
    stroke.Color = Color3.fromRGB(255, 165, 0)
    stroke.Thickness = 2

    local isDragging, startTouch, startBtnPos, touchActive = false, Vector2.zero, UDim2.new(), false

    Btn.InputBegan:Connect(function(inp)
        if inp.UserInputType ~= Enum.UserInputType.Touch then return end
        touchActive = true
        isDragging  = false
        startTouch  = Vector2.new(inp.Position.X, inp.Position.Y)
        startBtnPos = Btn.Position
        inp:GetPropertyChangedSignal("Delta"):Connect(function()
            if not touchActive then return end
            local delta = Vector2.new(inp.Position.X, inp.Position.Y) - startTouch
            if delta.Magnitude > 10 then
                isDragging = true
                Btn.Position = UDim2.new(
                    startBtnPos.X.Scale, startBtnPos.X.Offset + delta.X,
                    startBtnPos.Y.Scale, startBtnPos.Y.Offset + delta.Y
                )
            end
        end)
    end)

    Btn.InputEnded:Connect(function(inp)
        if inp.UserInputType ~= Enum.UserInputType.Touch then return end
        touchActive = false
        if not isDragging then
            pcall(function() Window:Minimize() end)
        end
        isDragging = false
    end)
end

notify("Mie Gadoan Hub v14", "Script berhasil dimuat!", 4)
