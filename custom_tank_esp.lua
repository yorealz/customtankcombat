-- Custom Tank Combat ESP v9 (Matcha)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local LocalPlayer = Players.LocalPlayer

local V2, RGB = Vector2.new, Color3.fromRGB
local floor, max, min, sqrt = math.floor, math.max, math.min, math.sqrt
local insert, remove, sort = table.insert, table.remove, table.sort

-- stop an older copy if re-executed (close its menu first)
if type(_G.Kiri) == "table" and _G.Kiri._kill then pcall(_G.Kiri._kill) end
_G.TankESPRun = (_G.TankESPRun or 0) + 1
local RUN = _G.TankESPRun
for _, set in pairs(_G.TankESPDraw or {}) do
    for _, d in pairs(set) do pcall(function() d:Remove() end) end
end
local cache = {} -- every drawing, per tank
_G.TankESPDraw = cache

local colors = {
    enemy = RGB(255, 0, 0), team = RGB(0, 140, 255), name = RGB(255, 255, 255),
    dist = RGB(190, 190, 190), hptext = RGB(255, 255, 255), bar = RGB(0, 255, 0),
}
local settings = {}

local myKey
pcall(function() myKey = "Tank_" .. tostring(LocalPlayer.UserId) end)

-- Kiri menu (pinned version). Cached to a file after the first download.
local KIRI_URL = "https://raw.githubusercontent.com/kurx3/kiri/ce24b3708b3c3d21b53ad2dfbc3e0ff0a0842789/kiri.lua"
if not isfile("kiri.lua") then writefile("kiri.lua", httpget(KIRI_URL)) end
loadstring(readfile("kiri.lua"))()
local Kiri = _G.Kiri

local Window = Kiri:CreateWindow({
    Title = "Tank ESP",
    SubTitle = "Custom Tank Combat",
    Folder = "TankESP",
    MinimizeKey = "End",
    MouseKey = "F1", -- frees the mouse (writes game memory; false = off)
})

local function toggle(tab, id, title)
    settings[id] = true
    tab:Toggle(title, true, function(v) settings[id] = v end, {Id = id})
end

local function slider(tab, id, title, lo, hi, default)
    settings[id] = default
    tab:Slider(title, lo, hi, default, function(v) settings[id] = v end, {Id = id})
end

local function picker(tab, key, title)
    tab:ColorPicker(title, colors[key], function(c) colors[key] = c end, {Id = "tesp_c_" .. key})
end

local Main = Window:Tab("ESP", "eye")
Main:Section("Features")
toggle(Main, "tesp_on", "Enabled")
toggle(Main, "tesp_outline", "Tank outline")
toggle(Main, "tesp_sil", "Outer edge only")
toggle(Main, "tesp_name", "Names")
toggle(Main, "tesp_teamtag", "Team tag")
toggle(Main, "tesp_dist", "Distance")
toggle(Main, "tesp_bar", "Health bar")
toggle(Main, "tesp_hp", "Health numbers")
Main:Section("Filters")
toggle(Main, "tesp_team", "Team check (hide teammates)")
toggle(Main, "tesp_npc", "NPC tanks")
toggle(Main, "tesp_players", "Player tanks")
slider(Main, "tesp_range", "Max distance", 500, 20000, 10000)
slider(Main, "tesp_orange", "Outline distance", 100, 20000, 3000)

local Style = Window:Tab("Style", "settings")
Style:Section("Sizes")
slider(Style, "tesp_thick", "Outline thickness", 1, 6, 2)
slider(Style, "tesp_font", "Text size", 8, 30, 14)
slider(Style, "tesp_barw", "Bar width", 20, 200, 60)
slider(Style, "tesp_barh", "Bar height", 2, 20, 5)
slider(Style, "tesp_off", "Label height", 0, 150, 40)
Style:Section("Colors")
toggle(Style, "tesp_grad", "Health bar green-to-red")
picker(Style, "enemy", "Enemy outline")
picker(Style, "team", "Teammate outline")
picker(Style, "name", "Name")
picker(Style, "dist", "Distance")
picker(Style, "hptext", "Health numbers")
picker(Style, "bar", "Health bar (green-to-red off)")

Window:SettingsTab()

Kiri:OnUnload(function()
    if _G.TankESPRun ~= RUN then return end
    _G.TankESPRun = RUN + 1
    for _, set in pairs(cache) do
        for _, d in pairs(set) do pcall(function() d:Remove() end) end
    end
    for k in pairs(cache) do cache[k] = nil end
end)

Kiri:LoadAutoloadConfig()

-- show the first error instead of failing silently
local reported = false
local function report(err)
    if reported then return end
    reported = true
    warn("Tank ESP: " .. tostring(err))
    pcall(writefile, "tankesp_error.txt", tostring(err))
    notify(tostring(err), "Tank ESP error", 10)
end

-- ---------------- tank data (slow loop) ----------------
local records, list, myTeam = {}, {}, nil

local function newDrawing(key, kind, z)
    local d = Drawing.new(kind)
    d.ZIndex = z
    d.Visible = false
    insert(cache[key], d)
    return d
end

local function newRecord(key)
    cache[key] = {}
    local r = {key = key, lines = {}, used = 0, shown = false, partsAt = -100}
    r.name = newDrawing(key, "Text", 4)
    r.dist = newDrawing(key, "Text", 4)
    r.hp = newDrawing(key, "Text", 4)
    for _, t in ipairs({r.name, r.dist, r.hp}) do t.Center = true t.Outline = true end
    r.back = newDrawing(key, "Square", 2)
    r.back.Filled = true
    r.back.Color = RGB(0, 0, 0)
    r.bar = newDrawing(key, "Square", 3)
    r.bar.Filled = true
    return r
end

local function readParts(tank)
    local groups, out = {}, {}
    local col = tank:FindFirstChild("Colliders")
    for _, p in ipairs(col and col:GetChildren() or {}) do
        local n = p.Name
        if not string.find(n, "Outline", 1, true) then
            pcall(function()
                local size = p.Size
                if size then
                    local g = string.gsub(n, "_%d+$", "")
                    if not groups[g] then
                        groups[g] = {}
                        insert(out, groups[g])
                    end
                    insert(groups[g], {part = p, x = size.X / 2, y = size.Y / 2, z = size.Z / 2})
                end
            end)
        end
    end
    return out
end

local function update(r, tank, names, now)
    r.hpv = tank:GetAttribute("Health")
    r.max = tank:GetAttribute("MaxHealth")
    r.team = tank:GetAttribute("Team")
    r.part = tank:FindFirstChild("Chassis")
    r.npc = string.find(r.key, "Tank_-", 1, true) == 1
    r.who = names[r.key] or (r.npc and "NPC" or "Player")
    if now - r.partsAt > 2 then
        r.groups, r.partsAt = readParts(tank), now
    end
end

local function refresh()
    local folder = workspace:FindFirstChild("Tanks")
    local tanks = folder and folder:GetChildren() or {}
    local now, names, alive, new = tick(), {}, {}, {}

    for _, p in ipairs(Players:GetPlayers()) do
        pcall(function() names["Tank_" .. tostring(p.UserId)] = p.Name end)
    end

    for _, tank in ipairs(tanks) do
        local key = tank.Name
        if key == myKey then
            myTeam = tank:GetAttribute("Team") or myTeam
        elseif string.sub(key, 1, 5) == "Tank_" then
            alive[key] = true
            local r = records[key]
            if not r then
                r = newRecord(key)
                records[key] = r
            end
            local ok, err = pcall(update, r, tank, names, now)
            if not ok then report(err) end
            insert(new, r)
        end
    end

    for key in pairs(records) do
        if not alive[key] then
            for _, d in ipairs(cache[key]) do d:Remove() end
            cache[key], records[key] = nil, nil
        end
    end
    list = new
end

-- ---------------- outline ----------------
local function cross(o, a, b)
    return (a.X - o.X) * (b.Y - o.Y) - (a.Y - o.Y) * (b.X - o.X)
end

local function byXY(a, b)
    if a.X == b.X then return a.Y < b.Y end
    return a.X < b.X
end

local function hull(pts)
    local n = #pts
    if n < 3 then return end
    sort(pts, byXY)
    local out, k = {}, 0
    for i = 1, n do
        while k >= 2 and cross(out[k - 1], out[k], pts[i]) <= 0 do out[k] = nil k = k - 1 end
        k = k + 1
        out[k] = pts[i]
    end
    local lower = k
    for i = n - 1, 1, -1 do
        while k > lower and cross(out[k - 1], out[k], pts[i]) <= 0 do out[k] = nil k = k - 1 end
        k = k + 1
        out[k] = pts[i]
    end
    out[k] = nil
    if k < 4 then return end
    local x0, y0, x1, y1 = pts[1].X, pts[1].Y, pts[n].X, pts[1].Y
    for i = 2, n do
        local y = pts[i].Y
        if y < y0 then y0 = y elseif y > y1 then y1 = y end
    end
    out.x0, out.y0, out.x1, out.y1 = x0, y0, x1, y1
    return out
end

-- which part (t0..t1) of segment a-b lies inside a hull
local function inside(a, b, h)
    if max(a.X, b.X) < h.x0 or min(a.X, b.X) > h.x1 or max(a.Y, b.Y) < h.y0 or min(a.Y, b.Y) > h.y1 then
        return
    end
    local t0, t1, n = 0, 1, #h
    for i = 1, n do
        local p, q = h[i], h[i % n + 1]
        local dx, dy = q.X - p.X, q.Y - p.Y
        local eps = 0.5 * sqrt(dx * dx + dy * dy)
        local f0, f1 = cross(p, q, a) - eps, cross(p, q, b) - eps
        if f0 <= 0 and f1 <= 0 then return end
        if f0 < 0 then
            t0 = max(t0, f0 / (f0 - f1))
        elseif f1 < 0 then
            t1 = min(t1, f0 / (f0 - f1))
        end
        if t0 >= t1 then return end
    end
    return t0, t1
end

local function project(group, pts)
    for i = 1, #group do
        local e = group[i]
        local cf = e.part.CFrame
        local p = cf.Position
        local r, u, l = cf.RightVector * e.x, cf.UpVector * e.y, cf.LookVector * e.z
        local a, b = p + r, p - r
        local c1, c2, c3, c4 = a + u, a - u, b + u, b - u
        for _, c in ipairs({c1 + l, c1 - l, c2 + l, c2 - l, c3 + l, c3 - l, c4 + l, c4 - l}) do
            local v, on = WorldToScreen(c)
            if on then pts[#pts + 1] = v end
        end
    end
end

local function hideLines(r, from)
    for i = from, r.used do r.lines[i].Visible = false end
    r.used = from - 1
end

local function drawOutline(r, color)
    local thick = settings.tesp_thick
    if r.color ~= color or r.thick ~= thick then
        r.color, r.thick = color, thick
        for _, line in ipairs(r.lines) do line.Color = color line.Thickness = thick end
    end

    local hulls = {}
    for _, group in ipairs(r.groups or {}) do
        local pts = {}
        local ok, err = pcall(project, group, pts)
        if not ok then report(err) end
        local h = hull(pts)
        if h then hulls[#hulls + 1] = h end
    end

    local used = 0
    local function segment(a, b, t0, t1)
        if t1 - t0 < 0.01 then return end
        used = used + 1
        local line = r.lines[used]
        if not line then
            line = newDrawing(r.key, "Line", 1)
            line.Color = color
            line.Thickness = thick
            r.lines[used] = line
        end
        local dx, dy = b.X - a.X, b.Y - a.Y
        line.From = V2(a.X + dx * t0, a.Y + dy * t0)
        line.To = V2(a.X + dx * t1, a.Y + dy * t1)
        if used > r.used then
            line.Visible = true
            r.used = used
        end
    end

    local silhouette = settings.tesp_sil
    for hi = 1, #hulls do
        local h = hulls[hi]
        for i = 1, #h do
            local a, b = h[i], h[i % #h + 1]
            local cuts
            if silhouette then
                for oi = 1, #hulls do
                    if oi ~= hi then
                        local t0, t1 = inside(a, b, hulls[oi])
                        if t0 then
                            cuts = cuts or {}
                            cuts[#cuts + 1] = {t0, t1}
                        end
                    end
                end
            end
            local at = 0
            if cuts then
                sort(cuts, function(x, y) return x[1] < y[1] end)
                for _, c in ipairs(cuts) do
                    if c[1] > at then segment(a, b, at, c[1]) end
                    at = max(at, c[2])
                end
            end
            segment(a, b, at, 1)
        end
    end
    hideLines(r, used + 1)
end

-- ---------------- per frame ----------------
local function hide(r)
    if not r.shown then return end
    r.shown = false
    r.name.Visible, r.dist.Visible, r.hp.Visible = false, false, false
    r.back.Visible, r.bar.Visible = false, false
    hideLines(r, 1)
end

local function text(d, show, str, color, x, y)
    d.Visible = show
    if not show then return end
    d.Text = str
    d.Color = color
    d.Position = V2(x, y)
end

-- text size is optional: a failure here must not hide the ESP
local function setSize(d, size)
    if not pcall(function() d.FontSize = size end) then
        pcall(function() d.Size = size end)
    end
end

local function draw(r, camPos)
    local S = settings
    local hp, top, part = r.hpv, r.max, r.part
    local mate = myTeam ~= nil and r.team == myTeam
    if not part or not hp or not top or hp <= 0 or top <= 0
        or (mate and S.tesp_team)
        or (r.npc and not S.tesp_npc)
        or (not r.npc and not S.tesp_players) then
        return hide(r)
    end

    local world = part.Position
    local dist = (camPos - world).Magnitude
    if dist > S.tesp_range then return hide(r) end
    local pos, on = WorldToScreen(world)
    if not on then return hide(r) end
    r.shown = true

    if S.tesp_outline and dist <= S.tesp_orange then
        drawOutline(r, mate and colors.team or colors.enemy)
    else
        hideLines(r, 1)
    end

    local x, size = pos.X, S.tesp_font
    if r.font ~= size then
        r.font = size
        setSize(r.name, size)
        setSize(r.dist, size)
        setSize(r.hp, size)
    end
    local y = pos.Y - S.tesp_off
    local showName, showTag = S.tesp_name, S.tesp_teamtag
    local label = showName and r.who or ""
    if showTag then label = label .. " [" .. tostring(r.team) .. "]" end
    text(r.name, showName or showTag, label, colors.name, x, y - size)
    text(r.dist, S.tesp_dist, floor(dist) .. "m", colors.dist, x, y)
    y = y + size + 3

    local showBar = S.tesp_bar
    r.back.Visible, r.bar.Visible = showBar, showBar
    if showBar then
        local w, h = S.tesp_barw, S.tesp_barh
        local ratio = min(hp / top, 1)
        r.back.Position = V2(x - w / 2 - 1, y - 1)
        r.back.Size = V2(w + 2, h + 2)
        r.bar.Position = V2(x - w / 2, y)
        r.bar.Size = V2(max(1, w * ratio), h)
        r.bar.Color = S.tesp_grad and RGB(floor(255 * (1 - ratio)), floor(255 * ratio), 0) or colors.bar
        y = y + h + 2
    end
    text(r.hp, S.tesp_hp, floor(hp) .. " / " .. floor(top), colors.hptext, x, y)
end

task.spawn(function()
    while _G.TankESPRun == RUN do
        local ok, err = pcall(refresh)
        if not ok then report(err) end
        task.wait(0.15)
    end
end)

RunService.RenderStepped:Connect(function()
    if _G.TankESPRun ~= RUN then return end
    if not settings.tesp_on then
        for _, r in ipairs(list) do hide(r) end
        return
    end
    local camPos = workspace.CurrentCamera.CFrame.Position
    for _, r in ipairs(list) do
        -- records removed by refresh are skipped
        if records[r.key] == r then
            local ok, err = pcall(draw, r, camPos)
            if not ok then
                report(err)
                pcall(hide, r)
            end
        end
    end
end)

notify("Tank ESP v9 loaded (F1 = menu)", "Custom Tank Combat", 4)
