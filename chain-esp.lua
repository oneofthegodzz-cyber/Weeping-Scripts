local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Tween = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

if getgenv and type(getgenv().ChainESP) == "function" then pcall(getgenv().ChainESP) end

local LP = Players.LocalPlayer

local CFG = {
    Enabled = true, Fade = true, HidePicked = false,
    ScanRate = 0.1, Budget = 250, Forget = 3, Hold = 0.5,
}

local fadeDist = 1500

local OBJ = {
    { id = "scrap", patterns = {"scrap"}, enabled = true, color = Color3.fromRGB(255,210,60), box = false, arrow = false, label = "Scrap" },
    { id = "shop", patterns = {"shopkeeper"}, enabled = true, color = Color3.fromRGB(120,255,140), box = true, arrow = true, label = "Shop" },
}

local NPC = {
    patterns = {"chain"}, enabled = true, color = Color3.fromRGB(255,55,55),
    showBox = true, showName = true, showHealth = true, showTracer = true, showOffscreen = true,
}

local PLR = {
    enabled = true, color = Color3.fromRGB(90,165,255),
    showBox = true, showName = true, showHealth = true, showTracer = false, showOffscreen = true,
}

local function byId(id)
    for _, d in ipairs(OBJ) do if d.id == id then return d end end
end

local SCRAP, SHOP = byId("scrap"), byId("shop")
local SCRAP_P, SHOP_P, NPC_P = SCRAP.patterns, SHOP.patterns, NPC.patterns

local targets, renders, conns = {}, {}, {}
local cache = { scrap = {}, marks = {}, npcs = {}, players = {} }
local drawn = {}
local alive = true

local KEYS = {"box", "square", "hpBg", "hpFill", "tracer", "arrow", "label"}

local function hook(c) conns[#conns + 1] = c return c end

local function getCamera()
    local c = Workspace.CurrentCamera
    if c and c.Parent then return c end
end

local function w2s(cam, world)
    local sp, on = cam:WorldToViewportPoint(world)
    if not on or sp.Z <= 0 then return nil end
    return Vector2.new(sp.X, sp.Y)
end

local function matches(name, patterns)
    local n = name:lower()
    for _, p in ipairs(patterns) do
        if n:find(p, 1, true) then return true end
    end
    return false
end

local function defOf(name)
    for _, d in ipairs(OBJ) do
        if matches(name, d.patterns) then return d end
    end
end

local function isPlayerChar(m)
    for _, p in ipairs(Players:GetPlayers()) do
        if p.Character == m then return true end
    end
    return false
end

local function isPlayerPart(inst)
    for _, p in ipairs(Players:GetPlayers()) do
        local ch = p.Character
        if ch and (inst == ch or inst:IsDescendantOf(ch)) then return true end
    end
    return false
end

local function visPart(p)
    if not p or not p.Parent or p.Transparency >= 0.99 then return false end
    return p:IsDescendantOf(Workspace)
end

local function ownerOf(inst)
    local cur, best, n = inst, nil, 0
    while cur and cur ~= Workspace and n < 8 do
        if not cur:IsA("Folder") and defOf(cur.Name) then best = cur end
        cur = cur.Parent
        n = n + 1
    end
    return best
end

local function hide(r)
    for i = 1, #KEYS do
        local d = r[KEYS[i]]
        if d then d.Visible = false end
    end
end

local function newRender(kind)
    local r = {kind = kind}

    if kind == "object" then
        r.square = Drawing.new("Square")
        r.square.Thickness = 1
        r.label = Drawing.new("Text")
        r.label.Size, r.label.Center, r.label.Outline = 14, true, true
        r.label.OutlineColor = Color3.new()
    else
        r.box = Drawing.new("Square")
        r.box.Thickness, r.box.Filled = 1, false
        r.hpBg = Drawing.new("Square")
        r.hpBg.Filled, r.hpBg.Color = true, Color3.fromRGB(30,30,30)
        r.hpFill = Drawing.new("Square")
        r.hpFill.Filled, r.hpFill.Color = true, Color3.fromRGB(60,220,90)
        r.tracer = Drawing.new("Line")
        r.tracer.Thickness = 1
        r.arrow = Drawing.new("Triangle")
        r.arrow.Filled, r.arrow.Thickness = true, 1
        r.label = Drawing.new("Text")
        r.label.Size, r.label.Center, r.label.Outline = 15, true, true
        r.label.OutlineColor = Color3.new()
    end

    r.seen = os.clock()
    hide(r)
    return r
end

local function destroy(r)
    for i = 1, #KEYS do
        local d = r[KEYS[i]]
        if d then pcall(function() d:Remove() end) end
    end
end

local function killRender(inst)
    local r = renders[inst]
    if r then destroy(r) renders[inst] = nil end
end

local function untarget(owner)
    local t = targets[owner]
    if not t then return end
    targets[owner] = nil
    if t.conns then
        for _, c in ipairs(t.conns) do pcall(function() c:Disconnect() end) end
    end
end

local function attach(owner, data)
    data.conns = {}
    data.conns[1] = owner.Destroying:Connect(function() untarget(owner) end)
    data.conns[2] = owner.AncestryChanged:Connect(function(_, p) if not p then untarget(owner) end end)
    targets[owner] = data
end

-- find the owner and a real part under it
local function addScrap(inst)
    if not alive or targets[inst] or not inst.Parent then return end
    if isPlayerPart(inst) then return end

    local owner = ownerOf(inst)
    if not owner or targets[owner] then return end

    local part
    if inst:IsA("BasePart") then
        part = inst
    else
        part = inst:FindFirstChildWhichIsA("BasePart") or inst:FindFirstChildWhichIsA("BasePart", true)
    end
    if not part then return end

    targets[owner] = {kind = "scrap", part = part, pos = part.Position}
end

local function addNpc(m)
    if not alive or targets[m] or not m.Parent then return end
    if not m:IsA("Model") or isPlayerChar(m) then return end
    if not matches(m.Name, NPC_P) then return end
    if not m:FindFirstChildOfClass("Humanoid") then return end
    attach(m, {kind = "npc"})
end

local function addShop(m)
    if not alive or targets[m] or not m.Parent then return end
    if isPlayerChar(m) then return end
    if not matches(m.Name, SHOP_P) then return end
    attach(m, {kind = "shop"})
end

local function consider(d)
    local nm = d.Name

    if d:IsA("Model") then
        if matches(nm, NPC_P) then
            task.defer(function() if alive then addNpc(d) end end)
            return
        end
        if matches(nm, SHOP_P) then
            task.defer(function() if alive then addShop(d) end end)
            return
        end
    end

    if matches(nm, SCRAP_P) then
        task.defer(function() if alive then addScrap(d) end end)
    end
end

local queue, head, walking, seen, lastWalk = {}, 1, false, {}, 0

local function pushKids(inst)
    local kids = inst:GetChildren()
    for i = 1, #kids do queue[#queue + 1] = kids[i] end
end

local function rescan()
    queue, head, walking, seen = {}, 1, true, {}
    lastWalk = os.clock()
    pushKids(Workspace)
end

local function stepWalk()
    if not walking then return end

    local done = 0
    while head <= #queue and done < CFG.Budget do
        local inst = queue[head]
        head = head + 1
        done = done + 1

        local nm = inst.Name
        if inst:IsA("Model") and matches(nm, NPC_P) then
            seen[inst] = true
            addNpc(inst)
        elseif inst:IsA("Model") and matches(nm, SHOP_P) then
            seen[inst] = true
            addShop(inst)
        elseif matches(nm, SCRAP_P) then
            addScrap(inst)
        end

        pushKids(inst)
    end

    if head > #queue then
        walking = false
        queue, head = {}, 1
        for owner, t in pairs(targets) do
            if not t.conns and not owner:IsDescendantOf(Workspace) then
                untarget(owner)
            end
        end
    end
end

local function scanScrap(origin)
    if not SCRAP.enabled then return {} end
    local out = {}

    for inst, t in pairs(targets) do
        if t.kind == "scrap" then
            local part = t.part
            if not part or not part.Parent then
                untarget(inst)
            else
                local pos = part.Position
                t.pos = pos
                if not CFG.HidePicked or visPart(part) then
                    out[#out + 1] = {inst = inst, part = part, pos = pos, dist = (pos - origin).Magnitude, def = SCRAP}
                end
            end
        end
    end

    return out
end

local function scan(origin)
    local marks, npcs, players = {}, {}, {}

    for inst, t in pairs(targets) do
        if t.kind == "npc" then
            if NPC.enabled then
                local root = t.root
                if not (root and root.Parent) then
                    root = inst:FindFirstChild("HumanoidRootPart") or inst.PrimaryPart
                    t.root = root
                end
                local hum = t.hum
                if not (hum and hum.Parent) then
                    hum = inst:FindFirstChildOfClass("Humanoid")
                    t.hum = hum
                end
                if root and hum and hum.Health > 0 then
                    npcs[#npcs + 1] = {inst = inst, pos = root.Position, dist = (root.Position - origin).Magnitude, hum = hum, label = inst.Name}
                end
            end
        elseif t.kind == "shop" and SHOP.enabled then
            local part = t.part
            if not (part and part.Parent) then
                part = inst:FindFirstChildWhichIsA("BasePart")
                t.part = part
            end
            if part then
                local pos = part.Position
                local ok, cf = pcall(function() return inst:GetPivot() end)
                if ok and cf then pos = cf.Position end
                marks[#marks + 1] = {inst = inst, part = part, pos = pos, dist = (pos - origin).Magnitude, def = SHOP}
            end
        end
    end

    if PLR.enabled then
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LP then
                local ch = p.Character
                local root = ch and (ch:FindFirstChild("HumanoidRootPart") or ch.PrimaryPart)
                local hum = ch and ch:FindFirstChildOfClass("Humanoid")
                if root and hum and hum.Health > 0 then
                    players[#players + 1] = {inst = ch, pos = root.Position, dist = (root.Position - origin).Magnitude, hum = hum, label = p.Name}
                end
            end
        end
    end

    cache = {scrap = scanScrap(origin), marks = marks, npcs = npcs, players = players}
end

local function drawObj(cam, vp, e)
    if CFG.HidePicked and e.def.id == "scrap" and not visPart(e.part) then return end

    local r = renders[e.inst]
    if not r then
        r = newRender("object")
        renders[e.inst] = r
    end
    r.seen, drawn[e.inst] = os.clock(), true

    r.square.Color = e.def.color
    r.label.Color = e.def.color
    if r.arrow then r.arrow.Color = e.def.color end

    local alpha = CFG.Fade and math.clamp(1 - e.dist / fadeDist, 0.35, 1) or 1
    local sp, on = cam:WorldToViewportPoint(e.pos)

    if on and sp.Z > 0 then
        if r.arrow then r.arrow.Visible = false end
        local placed = false

        if e.def.box then
            local ok, cf, size = pcall(function() return e.inst:GetBoundingBox() end)
            if ok and cf then
                local x1, y1, x2, y2
                for i = 0, 7 do
                    local c, cOn = cam:WorldToViewportPoint(cf * Vector3.new(
                        (i % 2 == 0 and -0.5 or 0.5) * size.X,
                        (i < 4 and -0.5 or 0.5) * size.Y,
                        (i % 4 < 2 and -0.5 or 0.5) * size.Z))
                    if cOn and c.Z > 0 then
                        x1 = math.min(x1 or c.X, c.X)
                        x2 = math.max(x2 or c.X, c.X)
                        y1 = math.min(y1 or c.Y, c.Y)
                        y2 = math.max(y2 or c.Y, c.Y)
                    end
                end
                if x1 then
                    r.square.Visible, r.square.Filled, r.square.Transparency = true, false, alpha
                    r.square.Position, r.square.Size = Vector2.new(x1, y1), Vector2.new(x2 - x1, y2 - y1)
                    r.label.Position = Vector2.new((x1 + x2) / 2, y1 - 16)
                    placed = true
                end
            end
        end

        if not placed then
            r.square.Visible, r.square.Filled, r.square.Transparency = true, true, alpha
            r.square.Position, r.square.Size = Vector2.new(sp.X - 3, sp.Y - 3), Vector2.new(6, 6)
            r.label.Position = Vector2.new(sp.X, sp.Y - 15)
        end

        r.label.Visible, r.label.Transparency = true, alpha
        local nm = e.def.label or e.inst.Name
        if r.lastName ~= nm then r.label.Text, r.lastName = nm, nm end

    elseif e.def.arrow then
        hide(r)
        if not r.arrow then
            r.arrow = Drawing.new("Triangle")
            r.arrow.Filled, r.arrow.Thickness = true, 1
        end
        r.arrow.Color = e.def.color
        local rel = cam.CFrame:PointToObjectSpace(e.pos)
        local ang = math.atan2(rel.X, -rel.Z)
        local rad = math.min(vp.X, vp.Y) * 0.42
        local px, py = vp.X / 2 + math.sin(ang) * rad, vp.Y / 2 - math.cos(ang) * rad
        local dx, dy = math.sin(ang), -math.cos(ang)
        r.arrow.Visible, r.arrow.Transparency = true, alpha
        r.arrow.PointA = Vector2.new(px + dx * 14, py + dy * 14)
        r.arrow.PointB = Vector2.new(px - dy * 9, py + dx * 9)
        r.arrow.PointC = Vector2.new(px + dy * 9, py - dx * 9)
    else
        hide(r)
    end
end

local function drawChar(cam, vp, e, cfg)
    if not e.hum or not e.hum.Parent or e.hum.Health <= 0 then return end

    local r = renders[e.inst]
    if not r then
        r = newRender("char")
        renders[e.inst] = r
    end
    r.seen, drawn[e.inst] = os.clock(), true

    r.box.Color, r.tracer.Color, r.arrow.Color = cfg.color, cfg.color, cfg.color

    local alpha = CFG.Fade and math.clamp(1 - e.dist / fadeDist, 0.35, 1) or 1
    local sp, on = cam:WorldToViewportPoint(e.pos)

    if on and sp.Z > 0 then
        local top = w2s(cam, Vector3.new(e.pos.X, e.pos.Y + 3.2, e.pos.Z))
        local bottom = w2s(cam, Vector3.new(e.pos.X, e.pos.Y - 3.0, e.pos.Z))

        if top and bottom then
            local h = math.max(math.abs(bottom.Y - top.Y), 4)
            local w = h * 0.55
            local x = top.X - w / 2

            if cfg.showBox then
                r.box.Visible = true
                r.box.Position = Vector2.new(x, top.Y)
                r.box.Size = Vector2.new(w, h)
                r.box.Transparency = alpha
            else
                r.box.Visible = false
            end

            if cfg.showHealth then
                local frac = math.clamp(e.hum.Health / math.max(e.hum.MaxHealth, 1), 0, 1)
                local barX = x - 6
                r.hpBg.Visible = true
                r.hpBg.Position = Vector2.new(barX, top.Y)
                r.hpBg.Size = Vector2.new(3, h)
                r.hpBg.Transparency = alpha
                r.hpFill.Visible = true
                r.hpFill.Position = Vector2.new(barX, top.Y + h * (1 - frac))
                r.hpFill.Size = Vector2.new(3, h * frac)
                r.hpFill.Transparency = alpha
                r.hpFill.Color = Color3.fromRGB(255 - 195 * frac, 55 + 165 * frac, 90)
            else
                r.hpBg.Visible, r.hpFill.Visible = false, false
            end

            if cfg.showName then
                r.label.Visible = true
                r.label.Position = Vector2.new(top.X, top.Y - 18)
                r.label.Transparency = alpha
                if r.lastName ~= e.label then r.label.Text, r.lastName = e.label, e.label end
            else
                r.label.Visible = false
            end

            if cfg.showTracer then
                r.tracer.Visible = true
                r.tracer.From = Vector2.new(vp.X / 2, vp.Y)
                r.tracer.To = Vector2.new(top.X, bottom.Y)
                r.tracer.Transparency = alpha * 0.7
            else
                r.tracer.Visible = false
            end

            r.arrow.Visible = false
        else
            hide(r)
        end

    elseif cfg.showOffscreen then
        hide(r)
        local rel = cam.CFrame:PointToObjectSpace(e.pos)
        local ang = math.atan2(rel.X, -rel.Z)
        local rad = math.min(vp.X, vp.Y) * 0.42
        local px, py = vp.X / 2 + math.sin(ang) * rad, vp.Y / 2 - math.cos(ang) * rad
        local dx, dy = math.sin(ang), -math.cos(ang)
        r.arrow.Visible, r.arrow.Transparency = true, alpha
        r.arrow.PointA = Vector2.new(px + dx * 15, py + dy * 15)
        r.arrow.PointB = Vector2.new(px - dy * 9, py + dx * 9)
        r.arrow.PointC = Vector2.new(px + dy * 9, py - dx * 9)
    else
        hide(r)
    end
end

local function tryDraw(fn, cam, vp, e, cfg)
    if not pcall(fn, cam, vp, e, cfg) then killRender(e.inst) end
end

local acc = 0
hook(RunService.Heartbeat:Connect(function(dt)
    if not alive or not CFG.Enabled then return end

    pcall(stepWalk)
    if os.clock() - lastWalk > 30 then rescan() end

    acc = acc + dt
    if acc < CFG.ScanRate then return end
    acc = 0

    local cam = getCamera()
    if not cam then return end
    pcall(scan, cam.CFrame.Position)
end))

hook(RunService.RenderStepped:Connect(function()
    if not alive then return end
    local cam = getCamera()
    if not cam then return end
    local vp = cam.ViewportSize

    if not CFG.Enabled then
        for _, r in pairs(renders) do hide(r) end
        return
    end

    drawn = {}
    for _, e in ipairs(cache.marks) do tryDraw(drawObj, cam, vp, e) end
    for _, e in ipairs(cache.scrap) do tryDraw(drawObj, cam, vp, e) end
    for _, e in ipairs(cache.npcs) do tryDraw(drawChar, cam, vp, e, NPC) end
    for _, e in ipairs(cache.players) do tryDraw(drawChar, cam, vp, e, PLR) end

    -- grace so a missed scan doesn't blink
    local now = os.clock()
    for inst, r in pairs(renders) do
        if not drawn[inst] then
            local age = now - r.seen
            if age > CFG.Forget then
                destroy(r)
                renders[inst] = nil
            elseif age > CFG.Hold then
                hide(r)
            end
        end
    end
end))

hook(Workspace.DescendantAdded:Connect(consider))
hook(Workspace.DescendantRemoving:Connect(function(d)
    if targets[d] then untarget(d) end
end))

hook(Workspace.ChildAdded:Connect(function()
    if os.clock() - lastWalk > 2 then rescan() end
end))
hook(Workspace.ChildRemoved:Connect(function()
    if os.clock() - lastWalk > 2 then rescan() end
end))

rescan()

-- ==========================================
-- MOVEMENT
-- ==========================================
local MOVE = { stamina = false, noclip = false }

local stamConn, ncConn = nil, nil
local stamCache, nextStamRefresh = {}, 0
local savedCollide = {}

local function refreshStamCache()
    table.clear(stamCache)
    for _, root in ipairs({ LP.Character, LP, LP:FindFirstChild("PlayerGui") }) do
        if root then
            for _, d in ipairs(root:GetDescendants()) do
                local low = string.lower(d.Name)
                if (d:IsA("NumberValue") or d:IsA("IntValue"))
                    and (low:find("stamina", 1, true) or low:find("energy", 1, true))
                    and not low:find("max", 1, true) then
                    stamCache[#stamCache + 1] = d
                end
            end
        end
    end
end

local function stamTick()
    if not MOVE.stamina then return end

    if os.clock() >= nextStamRefresh then
        nextStamRefresh = os.clock() + 1
        refreshStamCache()
    end

    for i = 1, #stamCache do
        local v = stamCache[i]
        if v.Parent then
            local m = v:GetAttribute("Max")
            if type(m) ~= "number" or m <= 0 then
                local mx = v.Parent and v.Parent:FindFirstChild("MaxStamina")
                m = (mx and mx:IsA("ValueBase") and mx.Value) or 100
            end
            pcall(function() v.Value = m end)
        end
    end

    local ch = LP.Character
    if ch then
        for k, val in pairs(ch:GetAttributes()) do
            local low = string.lower(k)
            if type(val) == "number" and not low:find("max", 1, true)
                and (low:find("stamina", 1, true) or low:find("energy", 1, true))
                and val < 100 then
                pcall(function() ch:SetAttribute(k, math.max(val, 100)) end)
            end
        end
    end
end

local function setStamina(v)
    MOVE.stamina = v
    if v then
        nextStamRefresh = 0
        stamTick()
        if not stamConn then stamConn = hook(RunService.Heartbeat:Connect(stamTick)) end
    else
        if stamConn then stamConn:Disconnect() stamConn = nil end
        table.clear(stamCache)
    end
end

local function applyNoclip()
    local ch = LP.Character
    if not ch then return end
    pcall(function()
        for _, d in ipairs(ch:GetDescendants()) do
            if d:IsA("BasePart") then
                if savedCollide[d] == nil then savedCollide[d] = d.CanCollide end
                d.CanCollide = false
            end
        end
    end)
end

local function setNoclip(v)
    MOVE.noclip = v
    if v then
        applyNoclip()
        if not ncConn then ncConn = hook(RunService.Stepped:Connect(applyNoclip)) end
    else
        if ncConn then ncConn:Disconnect() ncConn = nil end
        pcall(function()
            for part, orig in pairs(savedCollide) do
                if part and part.Parent then part.CanCollide = orig end
            end
        end)
        table.clear(savedCollide)
    end
end

hook(LP.CharacterAdded:Connect(function()
    table.clear(savedCollide)
    table.clear(stamCache)
    nextStamRefresh = 0
    task.defer(function()
        if MOVE.stamina then stamTick() end
        if MOVE.noclip then applyNoclip() end
    end)
end))

local clr = {
    bg = Color3.fromRGB(10, 10, 12),
    panel = Color3.fromRGB(19, 18, 16),
    stroke = Color3.fromRGB(62, 50, 20),
    text = Color3.fromRGB(240, 236, 226),
    dim = Color3.fromRGB(150, 138, 110),
    accent = Color3.fromRGB(212, 175, 55),
    off = Color3.fromRGB(40, 38, 33),
}

local function mk(class, parent, props)
    local o = Instance.new(class)
    for k, v in pairs(props) do
        if k ~= "Parent" then o[k] = v end
    end
    o.Parent = parent
    return o
end

local guiRoot = game:GetService("CoreGui")
pcall(function() guiRoot = gethui() end)

local screen
do
    local ok = pcall(function()
        screen = mk("ScreenGui", guiRoot, {
            Name = "WeepingScripts", IgnoreGuiInset = true, ResetOnSpawn = false,
            DisplayOrder = 9999, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        })
    end)
    if not ok then
        screen = mk("ScreenGui", LP:WaitForChild("PlayerGui"), {
            Name = "WeepingScripts", ResetOnSpawn = false,
            DisplayOrder = 9999, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        })
    end
end

local main = mk("Frame", screen, {
    Size = UDim2.new(0, 400, 0, 380),
    Position = UDim2.new(0.5, 0, 0.5, 0),
    AnchorPoint = Vector2.new(0.5, 0.5),
    BackgroundColor3 = clr.bg,
    BorderSizePixel = 0,
    Active = true,
})
mk("UICorner", main, {CornerRadius = UDim.new(0, 8)})
mk("UIStroke", main, {Color = clr.stroke, Thickness = 1})

local bar = mk("Frame", main, {
    Size = UDim2.new(1, 0, 0, 52),
    BackgroundColor3 = clr.panel,
    BorderSizePixel = 0,
})
mk("UICorner", bar, {CornerRadius = UDim.new(0, 8)})
mk("Frame", bar, {
    Size = UDim2.new(1, 0, 0, 12),
    Position = UDim2.new(0, 0, 1, -12),
    BackgroundColor3 = clr.panel,
    BorderSizePixel = 0,
})
mk("UIStroke", bar, {Color = clr.stroke, Thickness = 1})

mk("TextLabel", bar, {
    Size = UDim2.new(1, -50, 0, 22),
    Position = UDim2.new(0, 14, 0, 8),
    BackgroundTransparency = 1,
    Font = Enum.Font.GothamBold,
    TextSize = 16,
    TextColor3 = clr.accent,
    TextXAlignment = Enum.TextXAlignment.Left,
    Text = "Weeping Scripts",
})

mk("TextLabel", bar, {
    Size = UDim2.new(1, -50, 0, 16),
    Position = UDim2.new(0, 14, 0, 28),
    BackgroundTransparency = 1,
    Font = Enum.Font.Gotham,
    TextSize = 11,
    TextColor3 = clr.dim,
    TextXAlignment = Enum.TextXAlignment.Left,
    Text = "@WeepingScripts",
})

local closeBtn = mk("TextButton", bar, {
    Size = UDim2.new(0, 26, 0, 26),
    Position = UDim2.new(1, -36, 0, 13),
    BackgroundColor3 = clr.off,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Font = Enum.Font.GothamBold,
    TextSize = 15,
    TextColor3 = clr.accent,
    Text = "x",
})
mk("UICorner", closeBtn, {CornerRadius = UDim.new(0, 6)})
closeBtn.MouseButton1Click:Connect(function() screen.Enabled = false end)

local tabRow = mk("Frame", main, {
    Size = UDim2.new(1, -24, 0, 28),
    Position = UDim2.new(0, 12, 0, 60),
    BackgroundTransparency = 1,
})
mk("UIListLayout", tabRow, {
    FillDirection = Enum.FillDirection.Horizontal,
    Padding = UDim.new(0, 6),
    SortOrder = Enum.SortOrder.LayoutOrder,
})

local content = mk("Frame", main, {
    Size = UDim2.new(1, -24, 1, -100),
    Position = UDim2.new(0, 12, 0, 96),
    BackgroundTransparency = 1,
})

local pages, tabButtons = {}, {}

local function selectTab(name)
    for n, p in pairs(pages) do p.Visible = (n == name) end
    for n, b in pairs(tabButtons) do
        b.BackgroundColor3 = (n == name) and clr.accent or clr.off
        b.TextColor3 = (n == name) and clr.bg or clr.dim
    end
end

local function makePage(name, order)
    local btn = mk("TextButton", tabRow, {
        Size = UDim2.new(0, 68, 1, 0),
        BackgroundColor3 = clr.off,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Font = Enum.Font.GothamMedium,
        TextSize = 12,
        TextColor3 = clr.dim,
        Text = name,
        LayoutOrder = order,
    })
    mk("UICorner", btn, {CornerRadius = UDim.new(0, 6)})

    local page = mk("ScrollingFrame", content, {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 4,
        ScrollBarImageColor3 = clr.stroke,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        Visible = false,
    })
    mk("UIListLayout", page, {Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder})
    mk("UIPadding", page, {PaddingBottom = UDim.new(0, 10)})

    pages[name] = page
    tabButtons[name] = btn
    btn.MouseButton1Click:Connect(function() selectTab(name) end)
    return page
end

local function section(page, text, order)
    mk("TextLabel", page, {
        Size = UDim2.new(1, 0, 0, 20),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        TextColor3 = clr.accent,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = string.upper(text),
        LayoutOrder = order,
    })
end

local function toggle(page, label, get, set, order)
    local row = mk("Frame", page, {
        Size = UDim2.new(1, 0, 0, 28),
        BackgroundTransparency = 1,
        LayoutOrder = order,
    })
    mk("TextLabel", row, {
        Size = UDim2.new(1, -50, 1, 0),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        TextSize = 13,
        TextColor3 = clr.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = label,
    })

    local pill = mk("TextButton", row, {
        Size = UDim2.new(0, 36, 0, 19),
        Position = UDim2.new(1, -36, 0.5, -9),
        BackgroundColor3 = clr.off,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = "",
    })
    mk("UICorner", pill, {CornerRadius = UDim.new(1, 0)})

    local knob = mk("Frame", pill, {
        Size = UDim2.new(0, 13, 0, 13),
        Position = UDim2.new(0, 3, 0.5, -6.5),
        BackgroundColor3 = clr.text,
        BorderSizePixel = 0,
    })
    mk("UICorner", knob, {CornerRadius = UDim.new(1, 0)})

    local on = get()
    local function paint()
        pill.BackgroundColor3 = on and clr.accent or clr.off
        knob.BackgroundColor3 = on and clr.bg or clr.text
        Tween:Create(knob, TweenInfo.new(0.1), {
            Position = on and UDim2.new(1, -16, 0.5, -6.5) or UDim2.new(0, 3, 0.5, -6.5),
        }):Play()
    end
    paint()

    pill.MouseButton1Click:Connect(function()
        on = not on
        paint()
        set(on)
    end)
end

local function slider(page, label, min, max, get, set, order)
    local row = mk("Frame", page, {
        Size = UDim2.new(1, 0, 0, 40),
        BackgroundTransparency = 1,
        LayoutOrder = order,
    })
    mk("TextLabel", row, {
        Size = UDim2.new(1, -60, 0, 16),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        TextSize = 13,
        TextColor3 = clr.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = label,
    })
    local val = mk("TextLabel", row, {
        Size = UDim2.new(0, 60, 0, 16),
        Position = UDim2.new(1, -60, 0, 0),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        TextSize = 12,
        TextColor3 = clr.dim,
        TextXAlignment = Enum.TextXAlignment.Right,
        Text = "",
    })

    local track = mk("Frame", row, {
        Size = UDim2.new(1, 0, 0, 5),
        Position = UDim2.new(0, 0, 0, 25),
        BackgroundColor3 = clr.off,
        BorderSizePixel = 0,
    })
    mk("UICorner", track, {CornerRadius = UDim.new(1, 0)})

    local fill = mk("Frame", track, {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = clr.accent,
        BorderSizePixel = 0,
    })
    mk("UICorner", fill, {CornerRadius = UDim.new(1, 0)})

    local function render()
        local a = math.clamp((get() - min) / (max - min), 0, 1)
        fill.Size = UDim2.new(a, 0, 1, 0)
        val.Text = tostring(math.floor(get() * 100 + 0.5) / 100)
    end
    render()

    track.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1
            and input.UserInputType ~= Enum.UserInputType.Touch then return end

        local function apply(pos)
            local a = math.clamp((pos.X - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
            set(math.floor((min + (max - min) * a) * 100 + 0.5) / 100)
            render()
        end

        apply(input.Position)
        local move, stop
        move = UIS.InputChanged:Connect(function(m)
            if m.UserInputType == Enum.UserInputType.MouseMovement
                or m.UserInputType == Enum.UserInputType.Touch then apply(m.Position) end
        end)
        stop = UIS.InputEnded:Connect(function(m)
            if m.UserInputType == Enum.UserInputType.MouseButton1
                or m.UserInputType == Enum.UserInputType.Touch then
                move:Disconnect()
                stop:Disconnect()
            end
        end)
    end)
end

local SWATCHES = {
    Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 70, 70),
    Color3.fromRGB(255, 150, 60), Color3.fromRGB(255, 220, 70),
    Color3.fromRGB(160, 255, 90), Color3.fromRGB(80, 230, 130),
    Color3.fromRGB(70, 225, 225), Color3.fromRGB(90, 165, 255),
    Color3.fromRGB(150, 120, 255), Color3.fromRGB(230, 110, 230),
    Color3.fromRGB(255, 130, 190), Color3.fromRGB(212, 175, 55),
}

local function color(page, label, get, set, order)
    local row = mk("Frame", page, {
        Size = UDim2.new(1, 0, 0, 28),
        BackgroundTransparency = 1,
        LayoutOrder = order,
    })
    mk("TextLabel", row, {
        Size = UDim2.new(1, -50, 1, 0),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        TextSize = 13,
        TextColor3 = clr.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Text = label,
    })

    local swatch = mk("TextButton", row, {
        Size = UDim2.new(0, 36, 0, 18),
        Position = UDim2.new(1, -36, 0.5, -9),
        BackgroundColor3 = get(),
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = "",
    })
    mk("UICorner", swatch, {CornerRadius = UDim.new(0, 4)})
    mk("UIStroke", swatch, {Color = clr.stroke, Thickness = 1})

    local grid = mk("Frame", row, {
        Size = UDim2.new(1, 0, 0, 22),
        Position = UDim2.new(0, 0, 1, 2),
        BackgroundTransparency = 1,
        Visible = false,
        ZIndex = 5,
    })
    mk("UIGridLayout", grid, {
        CellSize = UDim2.new(0, 26, 0, 20),
        CellPadding = UDim2.new(0, 4, 0, 4),
        SortOrder = Enum.SortOrder.LayoutOrder,
    })

    for i, col in ipairs(SWATCHES) do
        local b = mk("TextButton", grid, {
            BackgroundColor3 = col,
            BorderSizePixel = 0,
            AutoButtonColor = false,
            Text = "",
            LayoutOrder = i,
            ZIndex = 6,
        })
        mk("UICorner", b, {CornerRadius = UDim.new(0, 3)})
        b.MouseButton1Click:Connect(function()
            swatch.BackgroundColor3 = col
            set(col)
            grid.Visible = false
        end)
    end

    swatch.MouseButton1Click:Connect(function()
        grid.Visible = not grid.Visible
    end)
end

local function button(page, label, fn, order)
    local b = mk("TextButton", page, {
        Size = UDim2.new(1, 0, 0, 28),
        BackgroundColor3 = clr.off,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Font = Enum.Font.GothamMedium,
        TextSize = 12,
        TextColor3 = clr.accent,
        Text = label,
        LayoutOrder = order,
    })
    mk("UICorner", b, {CornerRadius = UDim.new(0, 6)})
    b.MouseButton1Click:Connect(fn)
end

local scrapPage = makePage("Scrap", 1)
local visualPage = makePage("Visual", 2)
local playerPage = makePage("Players", 3)
local movePage = makePage("Movement", 4)
local cfgPage = makePage("Settings", 5)

section(scrapPage, "Scrap", 1)
toggle(scrapPage, "Scrap ESP", function() return SCRAP.enabled end,
    function(v) SCRAP.enabled = v end, 2)
color(scrapPage, "Color", function() return SCRAP.color end,
    function(c) SCRAP.color = c end, 3)
toggle(scrapPage, "Hide picked up", function() return CFG.HidePicked end,
    function(v) CFG.HidePicked = v end, 4)

section(visualPage, "Shop", 1)
toggle(visualPage, "Shop ESP", function() return SHOP.enabled end,
    function(v) SHOP.enabled = v end, 2)
color(visualPage, "Color", function() return SHOP.color end,
    function(c) SHOP.color = c end, 3)

section(visualPage, "Chain", 4)
toggle(visualPage, "Chain ESP", function() return NPC.enabled end,
    function(v) NPC.enabled = v end, 5)
color(visualPage, "Color", function() return NPC.color end,
    function(c) NPC.color = c end, 6)
toggle(visualPage, "Box", function() return NPC.showBox end,
    function(v) NPC.showBox = v end, 7)
toggle(visualPage, "Name", function() return NPC.showName end,
    function(v) NPC.showName = v end, 8)
toggle(visualPage, "Health bar", function() return NPC.showHealth end,
    function(v) NPC.showHealth = v end, 9)
toggle(visualPage, "Tracer", function() return NPC.showTracer end,
    function(v) NPC.showTracer = v end, 10)
toggle(visualPage, "Offscreen arrow", function() return NPC.showOffscreen end,
    function(v) NPC.showOffscreen = v end, 11)

section(playerPage, "Players", 1)
toggle(playerPage, "Player ESP", function() return PLR.enabled end,
    function(v) PLR.enabled = v end, 2)
color(playerPage, "Color", function() return PLR.color end,
    function(c) PLR.color = c end, 3)
toggle(playerPage, "Box", function() return PLR.showBox end,
    function(v) PLR.showBox = v end, 4)
toggle(playerPage, "Name", function() return PLR.showName end,
    function(v) PLR.showName = v end, 5)
toggle(playerPage, "Health bar", function() return PLR.showHealth end,
    function(v) PLR.showHealth = v end, 6)
toggle(playerPage, "Tracer", function() return PLR.showTracer end,
    function(v) PLR.showTracer = v end, 7)
toggle(playerPage, "Offscreen arrow", function() return PLR.showOffscreen end,
    function(v) PLR.showOffscreen = v end, 8)

section(movePage, "Movement", 1)
toggle(movePage, "Infinite stamina", function() return MOVE.stamina end,
    setStamina, 2)
toggle(movePage, "Noclip", function() return MOVE.noclip end,
    setNoclip, 3)

section(cfgPage, "ESP", 1)
toggle(cfgPage, "Master switch", function() return CFG.Enabled end,
    function(v) CFG.Enabled = v end, 2)
toggle(cfgPage, "Fade with distance", function() return CFG.Fade end,
    function(v) CFG.Fade = v end, 3)
slider(cfgPage, "Scan interval", 0.05, 0.5, function() return CFG.ScanRate end,
    function(v) CFG.ScanRate = v end, 4)
slider(cfgPage, "Walk budget", 50, 800, function() return CFG.Budget end,
    function(v) CFG.Budget = v end, 5)

section(cfgPage, "Menu", 6)
button(cfgPage, "Force rescan", function() rescan() end, 7)
button(cfgPage, "Unload", function()
    alive = false
    MOVE.stamina, MOVE.noclip = false, false
    pcall(function()
        for part, orig in pairs(savedCollide) do
            if part and part.Parent then part.CanCollide = orig end
        end
    end)
    table.clear(savedCollide)
    for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    conns = {}
    for inst, r in pairs(renders) do destroy(r) renders[inst] = nil end
    for owner in pairs(targets) do targets[owner] = nil end
    pcall(function() screen:Destroy() end)
    if getgenv then getgenv().ChainESP = nil end
end, 8)

selectTab("Scrap")

local dragging, dragStart, startPos = false, nil, nil

bar.InputBegan:Connect(function(i)
    if i.UserInputType == Enum.UserInputType.MouseButton1
        or i.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = i.Position
        startPos = main.Position
    end
end)

hook(UIS.InputChanged:Connect(function(i)
    if not dragging then return end
    if i.UserInputType == Enum.UserInputType.MouseMovement
        or i.UserInputType == Enum.UserInputType.Touch then
        local d = i.Position - dragStart
        main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X,
            startPos.Y.Scale, startPos.Y.Offset + d.Y)
    end
end))

hook(UIS.InputEnded:Connect(function(i)
    if i.UserInputType == Enum.UserInputType.MouseButton1
        or i.UserInputType == Enum.UserInputType.Touch then
        dragging = false
    end
end))

hook(UIS.InputBegan:Connect(function(i, gp)
    if gp then return end
    if i.KeyCode == Enum.KeyCode.RightShift then
        screen.Enabled = not screen.Enabled
    elseif i.KeyCode == Enum.KeyCode.RightControl then
        CFG.Enabled = not CFG.Enabled
    end
end))
