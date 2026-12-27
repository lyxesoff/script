local Players = game:GetService("Players")
local Input = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer
local guiParent = player:WaitForChild("PlayerGui")

local previous = guiParent:FindFirstChild("IrisPanel")
if previous then
    previous:Destroy()
    -- Allow deferred Destroying callbacks to restore lighting and collisions first.
    task.wait()
    if guiParent:FindFirstChild("IrisPanel") then return end
end

-- Session preferences outlive the menu, including manual unload and respawn.
local preferences = guiParent:FindFirstChild("IrisSessionPreferences")
if not preferences then
    preferences = Instance.new("ScreenGui")
    preferences.Name = "IrisSessionPreferences"
    preferences.ResetOnSpawn = false
    preferences.Enabled = false
    preferences.Parent = guiParent
end

local function read(key, fallback)
    local value = preferences:GetAttribute(key)
    if typeof(value) ~= typeof(fallback) then return fallback end
    return value
end

local function save(key, value)
    if preferences:GetAttribute(key) ~= value then
        preferences:SetAttribute(key, value)
    end
end

local rgb = Color3.fromRGB
local accent = rgb(99, 216, 201)
local white = rgb(241, 241, 251)
local muted = rgb(163, 166, 191)
local panel = rgb(19, 22, 27)
local tile = rgb(30, 34, 41)
local flying = false
local connections = {}
local watchers = {}
local highlights = {}
local overlays = {}
local enabled = false
local espColor = rgb(255, 50, 50)

local function listen(signal, callback)
    local connection = signal:Connect(callback)
    table.insert(connections, connection)
    return connection
end

local function create(class, parent, properties)
    local object = Instance.new(class)
    for key, value in pairs(properties) do
        object[key] = value
    end
    object.Parent = parent
    return object
end

local function round(object, radius)
    create("UICorner", object, {CornerRadius = UDim.new(0, radius)})
end

local function box(parent, x, y, w, h, color, radius)
    local frame = create("Frame", parent, {
        Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
        BorderSizePixel = 0, BackgroundColor3 = color or panel,
        BackgroundTransparency = color and 0 or 1
    })
    if radius then round(frame, radius) end
    return frame
end

local function label(parent, title, x, y, w, h, size, color)
    return create("TextLabel", parent, {
        Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
        BackgroundTransparency = 1, Text = title, TextColor3 = color or white,
        Font = Enum.Font.GothamMedium, TextSize = size,
        TextXAlignment = Enum.TextXAlignment.Left
    })
end

local function hit(parent)
    return create("TextButton", parent, {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = ""
    })
end

local gui = create("ScreenGui", guiParent, {
    Name = "IrisPanel", ScreenInsets = Enum.ScreenInsets.None, ResetOnSpawn = false, DisplayOrder = 30,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling
})

local function repaint(effect)
    effect.FillColor = espColor
    effect.FillTransparency = 0.42
end

local function removeEffect(other)
    local effect = highlights[other]
    if effect then
        effect:Destroy()
        highlights[other] = nil
    end
end

local function attach(other, character)
    removeEffect(other)
    if not enabled or not character then return end
    local effect = create("Highlight", character, {
        Name = "IrisHighlight", Adornee = character,
        DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
        OutlineColor = Color3.new(1, 1, 1), OutlineTransparency = 0
    })
    repaint(effect)
    highlights[other] = effect
end

local lighting = game:GetService("Lighting")
local savedLight = {}
local appliedLight = {}
local fullbright = false
local intensity = 70

local function updateLighting()
    local ambient = math.round(110 + intensity * 1.25)
    local preset = {
        Ambient = rgb(ambient, ambient, ambient),
        OutdoorAmbient = rgb(ambient, ambient, ambient),
        Brightness = 1 + intensity / 50,
        GlobalShadows = false
    }
    for key, value in pairs(preset) do
        if fullbright then
            if savedLight[key] == nil or lighting[key] ~= appliedLight[key] then
                savedLight[key] = lighting[key]
            end
            lighting[key] = value
            appliedLight[key] = lighting[key]
        elseif savedLight[key] ~= nil then
            if lighting[key] == appliedLight[key] then lighting[key] = savedLight[key] end
            savedLight[key] = nil
            appliedLight[key] = nil
        end
    end
end

local showBounds = false
local boundsColor = accent
local bounds = {}
local function clearBounds(other)
    local state = bounds[other]
    if not state then return end
    state.added:Disconnect()
    state.removed:Disconnect()
    for _, outline in pairs(state.parts) do outline:Destroy() end
    bounds[other] = nil
end

local function drawBounds(other, character)
    clearBounds(other)
    if not showBounds or not character then return end
    local state = {parts = {}}
    bounds[other] = state
    local function add(part)
        if not part:IsA("BasePart") or part.Name == "HumanoidRootPart" or state.parts[part] then return end
        state.parts[part] = create("SelectionBox", part, {
            Name = "IrisBounds", Adornee = part, Color3 = boundsColor,
            LineThickness = 0.025, SurfaceTransparency = 1
        })
    end
    state.added = character.ChildAdded:Connect(add)
    state.removed = character.ChildRemoved:Connect(function(part)
        local outline = state.parts[part]
        if outline then
            outline:Destroy()
            state.parts[part] = nil
        end
    end)
    for _, part in ipairs(character:GetChildren()) do add(part) end
end

local function watch(other)
    if other == player or watchers[other] then return end
    watchers[other] = other.CharacterAdded:Connect(function(character)
        attach(other, character)
        drawBounds(other, character)
    end)
    attach(other, other.Character)
    drawBounds(other, other.Character)
end

local function forget(other)
    local view = overlays[other]
    if view then
        view.group:Destroy()
        overlays[other] = nil
    end
    clearBounds(other)
    if watchers[other] then
        watchers[other]:Disconnect()
        watchers[other] = nil
    end
    removeEffect(other)
end

local noclip = false
local originalCollision = {}
local function restoreCollision()
    for part, original in pairs(originalCollision) do
        part.CanCollide = original
    end
    table.clear(originalCollision)
end

listen(player.CharacterRemoving, restoreCollision)
listen(RunService.PreSimulation, function()
    local character = player.Character
    if not noclip or not character then return end
    for part, original in pairs(originalCollision) do
        if not part:IsDescendantOf(character) then
            part.CanCollide = original
            originalCollision[part] = nil
        end
    end
    for _, part in ipairs(character:GetDescendants()) do
        if part:IsA("BasePart") then
            if originalCollision[part] == nil then
                originalCollision[part] = part.CanCollide
            end
            if part.CanCollide then part.CanCollide = false end
        end
    end
end)

listen(gui.Destroying, function()
    fullbright = false
    updateLighting()
    noclip = false
    restoreCollision()
    enabled = false
    for _, connection in ipairs(connections) do connection:Disconnect() end
    for other in pairs(watchers) do forget(other) end
end)
listen(Players.PlayerAdded, watch)
listen(Players.PlayerRemoving, forget)
for _, other in ipairs(Players:GetPlayers()) do watch(other) end

local width, height = 760, 578
local dark = rgb(14, 17, 21)
local border = rgb(48, 54, 63)
local window = create("CanvasGroup", gui, {
    Size = UDim2.fromOffset(width, height), AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5), BackgroundColor3 = panel,
    GroupTransparency = 1, BorderSizePixel = 0, ZIndex = 5
})
round(window, 12)
local fit = create("UIScale", window, {})
local content = box(window, 0, 0, width, height)
content.AnchorPoint = Vector2.new(0.5, 0.5)
content.Position = UDim2.fromScale(0.5, 0.5)
local scale = create("UIScale", content, {Scale = 0.93})
local dragging
local function place(center)
    local viewport = gui.AbsoluteSize
    local half = Vector2.new(width, height) * (fit.Scale / 2)
    local x = math.clamp(center.X, half.X, math.max(half.X, viewport.X - half.X))
    local y = math.clamp(center.Y, half.Y, math.max(half.Y, viewport.Y - half.Y))
    window.Position = UDim2.fromOffset(x, y)
end
local function resize()
    local size = gui.AbsoluteSize
    if size.X <= 0 or size.Y <= 0 then return end
    fit.Scale = math.min(1, size.X / (width + 24), size.Y / (height + 24))
    local position = read("MenuCenter", Vector2.new(0.5, 0.5))
    place(Vector2.new(size.X * position.X, size.Y * position.Y))
end
listen(gui:GetPropertyChangedSignal("AbsoluteSize"), resize)
resize()

local bar = box(content, 0, 0, width, 54, dark)
box(bar, 0, 53, width, 1, border)
for i = 0, 2 do
    box(bar, 24 + i * 7, 18, 4, 18, accent, 1).Rotation = 22
end
label(bar, "I R I S", 58, 0, 100, 54, 17).Font = Enum.Font.GothamBold
for i = 0, 1 do box(bar, 357, 24 + 5 * i, 46, 2, border, 1) end
label(bar, "INSERT   /   МЕНЮ", 612, 0, 145, 54, 12, muted)
hit(bar).MouseButton1Down:Connect(function()
    local mouse = Input:GetMouseLocation()
    local x, y = mouse.X, mouse.Y
    local offset = Vector2.new(window.Position.X.Offset - x, window.Position.Y.Offset - y)
    dragging = function(mx, my)
        place(Vector2.new(mx, my) + offset)
        local size = gui.AbsoluteSize
        if size.X > 0 and size.Y > 0 then
            save("MenuCenter", Vector2.new(window.Position.X.Offset / size.X, window.Position.Y.Offset / size.Y))
        end
    end
end)

local sidebar = box(content, 0, 54, 170, height - 54, dark)
box(sidebar, 169, 0, 1, height - 54, border)
local pages, tabs = {}, {}
local bindKey = Enum.KeyCode.N
local storedKey = read("NoclipKey", "N")
if storedKey == "" then
    bindKey = nil
else
    for _, key in ipairs(Enum.KeyCode:GetEnumItems()) do
        if key.Name == storedKey then
            bindKey = key
            break
        end
    end
end
local capturing = false
local bindText
local function captureKey(active)
    capturing = active
    if bindText then
        bindText.Text = active and "Нажми клавишу" or (bindKey and bindKey.Name or "Назначить")
        bindText.TextColor3 = active and white or accent
    end
end
local function selectTab(name)
    save("Page", name)
    captureKey(false)
    dragging = nil
    for key, page in pairs(pages) do
        page.Visible = key == name
        tabs[key].BackgroundTransparency = key == name and 0 or 1
        tabs[key].Marker.Visible = key == name
    end
end
local titles = {Aim = "Наведение", WH = "Подсветка игроков", Misc = "Настройки"}
for index, name in ipairs({"Aim", "WH", "Misc"}) do
    local tab = box(sidebar, 12, 22 + (index - 1) * 58, 146, 48, rgb(28, 48, 49), 6)
    tabs[name] = tab
    box(tab, 0, 10, 3, 28, accent, 2).Name = "Marker"
    label(tab, name, 54, 0, 80, 48, 16)
    if name == "Aim" then
        local ring = box(tab, 20, 17, 14, 14, nil, 8)
        create("UIStroke", ring, {Color = accent, Thickness = 2})
        box(tab, 26, 13, 2, 22, accent)
        box(tab, 16, 23, 22, 2, accent)
    elseif name == "WH" then
        box(tab, 22, 13, 10, 10, accent, 5)
        box(tab, 18, 25, 18, 10, accent, 5)
    else
        for angle = 0, 135, 45 do box(tab, 25, 13, 4, 22, accent, 1).Rotation = angle end
        box(tab, 19, 16, 16, 16, accent, 8)
        box(tab, 23, 20, 8, 8, dark, 4)
    end
    hit(tab).Activated:Connect(function() selectTab(name) end)
    local page = box(content, 196, 54, 538, height - 54)
    pages[name] = page
    label(page, titles[name], 0, 0, 530, 74, 23).Font = Enum.Font.GothamBold
end
local pageName = read("Page", "WH")
selectTab(pages[pageName] and pageName or "WH")

local function toggleRow(page, key, title, callback, y)
    local row = box(page, 0, y or 74, 538, 54, tile, 8)
    label(row, title, 18, 0, 200, 54, 16)
    local track = box(row, 474, 15, 46, 24, border, 12)
    local dot = box(track, 4, 4, 16, 16, muted, 8)
    local button = hit(row)
    local active = false
    local function toggle()
        active = not active
        track.BackgroundColor3 = active and rgb(37, 76, 74) or border
        dot.BackgroundColor3 = active and accent or muted
        TweenService:Create(dot, TweenInfo.new(0.14), {
            Position = UDim2.fromOffset(active and 26 or 4, 4)
        }):Play()
        callback(active)
        save(key, active)
    end
    if read(key, false) then toggle() end
    button.Activated:Connect(toggle)
    return button, dot, toggle
end

local function slider(parent, y, key, title, low, high, initial, unit, change)
    label(parent, title, 18, y, 140, 34, 14, muted)
    local track = box(parent, 164, y + 14, 292, 6, border, 3)
    local fill = box(track, 0, 0, 0, 6, accent, 3)
    if unit == "°" then
        fill.Visible = false
        track.BackgroundColor3 = white
        local keys = {}
        for i = 0, 6 do
            table.insert(keys, ColorSequenceKeypoint.new(i / 6, Color3.fromHSV(i / 6, 0.8, 1)))
        end
        create("UIGradient", track, {Color = ColorSequence.new(keys)})
    end
    local knob = box(track, 0, 0, 14, 14, white, 7)
    knob.AnchorPoint = Vector2.new(0.5, 0.5)
    create("UIStroke", knob, {Color = dark, Thickness = 1})
    local number = label(parent, "", 464, y, 56, 34, 14)
    number.TextXAlignment = Enum.TextXAlignment.Right
    local function set(value)
        local ratio = (value - low) / (high - low)
        fill.Size = UDim2.fromScale(ratio, 1)
        knob.Position = UDim2.fromScale(ratio, 0.5)
        number.Text = tostring(value) .. unit
        change(value)
        save(key, value)
    end
    local function move(x)
        local ratio = math.clamp((x - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
        set(math.round(low + ratio * (high - low)))
    end
    hit(box(parent, 156, y, 308, 34)).MouseButton1Down:Connect(function()
        dragging = move
        move(Input:GetMouseLocation().X)
    end)
    set(math.clamp(read(key, initial), low, high))
end

local aimEnabled = false
local mode = "Auto"
local radius = 140
local smoothTime = 0.08
local circle = box(gui, 0, 0, 0, 0, nil, 1000)
circle.AnchorPoint = Vector2.new(0.5, 0.5)
circle.Position = UDim2.fromScale(0.5, 0.5)
circle.Visible = false
local circleStroke = create("UIStroke", circle, {Color = accent, Thickness = 1.5, Transparency = 0.25})
local line = box(gui, 0, 0, 0, 2, accent, 1)
line.AnchorPoint = Vector2.new(0.5, 0.5)
line.Visible = false

toggleRow(pages.Aim, "Aimbot", "Aimbot", function(active)
    aimEnabled = active
    circle.Visible = active
    if not active then line.Visible = false end
end)
local choices = {}
local function chooseMode(name)
    save("AimMode", name)
    mode = name
    for key, choice in pairs(choices) do
        local selected = key == mode
        choice.BackgroundColor3 = selected and rgb(28, 59, 56) or tile
        choice.Title.TextColor3 = selected and accent or white
        choice.Mark.Visible = selected
    end
end
local function modeRow(name, y, hint)
    local row = box(pages.Aim, 0, y, 538, 50, tile, 8)
    label(row, name, 18, 0, 125, 50, 16).Name = "Title"
    label(row, hint, 144, 0, 343, 50, 13, muted)
    box(row, 490, 18, 14, 14, accent, 7).Name = "Mark"
    choices[name] = row
    local button = hit(row)
    button.Activated:Connect(function() chooseMode(name) end)
    return button
end
local autoButton = modeRow("Auto", 140, "Удерживай ПКМ   ·   ПКМ здесь для настроек")
modeRow("Silent", 200, "Требуется подключение к оружию")
local selectedMode = read("AimMode", "Auto")
chooseMode(choices[selectedMode] and selectedMode or "Auto")
local leadEnabled = false
local bulletSpeed = 1000
local dropPercent = 0
local leadButton = toggleRow(pages.Aim, "LeadEnabled", "Упреждение", function(active)
    leadEnabled = active
end, 260)
label(leadButton, "Auto  ·  ПКМ для настройки", 238, 0, 230, 54, 13, muted)
local area = box(pages.Aim, 0, 326, 538, 174, tile, 8)
slider(area, 12, "Radius", "Радиус", 30, 400, radius, " px", function(value)
    radius = value
    circle.Size = UDim2.fromOffset(radius * 2, radius * 2)
end)
slider(area, 62, "FovHue", "Цвет FOV", 0, 360, 172, "°", function(value)
    circleStroke.Color = Color3.fromHSV(value / 360, 0.55, 0.85)
end)
slider(area, 112, "FovTransparency", "Прозрачность", 0, 100, 25, "%", function(value)
    circleStroke.Transparency = value / 100
end)
local tuning = box(pages.Aim, 0, 326, 538, 174, tile, 8)
local function showTuning(active)
    dragging = nil
    tuning.Visible = active
    area.Visible = not active
    save("ShowTuning", active)
end
local function toggleTuning()
    showTuning(not tuning.Visible)
end
autoButton.MouseButton2Click:Connect(toggleTuning)
leadButton.MouseButton2Click:Connect(toggleTuning)
showTuning(read("ShowTuning", false))
slider(tuning, 12, "Smoothing", "Плавность", 0, 300, 80, " мс", function(value)
    smoothTime = value / 1000
end)

slider(tuning, 62, "BulletSpeed", "Скорость пули", 50, 5000, bulletSpeed, "", function(value)
    bulletSpeed = value
end)
slider(tuning, 112, "DropPercent", "Гравитация", 0, 200, dropPercent, "%", function(value)
    dropPercent = value
end)
label(tuning, "Скорость в studs/с   ·   ПКМ по Auto вернёт настройки FOV", 18, 147, 506, 22, 12, muted)

-- Solve for travel time under constant target velocity and vertical projectile gravity.
local function aimPoint(origin, head)
    local position = head.Position
    if not leadEnabled then return position end
    local velocity = head.AssemblyLinearVelocity
    local halfGravity = workspace.Gravity * dropPercent / 200
    local time = (position - origin).Magnitude / bulletSpeed
    for _ = 1, 12 do
        if time > 5 then return position end
        local point = position + velocity * time + Vector3.new(0, halfGravity * time * time, 0)
        local nextTime = (point - origin).Magnitude / bulletSpeed
        if math.abs(nextTime - time) * bulletSpeed < 0.01 then return point end
        time = nextTime
    end
    return position
end

local function findHead(camera)
    local center = camera.ViewportSize / 2
    local bestDistance = radius
    local target
    for other in pairs(watchers) do
        local character = other.Character
        local head = character and character:FindFirstChild("Head")
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        if head and head:IsA("BasePart") and humanoid and humanoid.Health > 0 then
            local point, visible = camera:WorldToViewportPoint(head.Position)
            local distance = (Vector2.new(point.X, point.Y) - center).Magnitude
            if visible and distance <= bestDistance then
                bestDistance = distance
                target = head
            end
        end
    end
    return target
end

-- A weapon can request a shot direction with IrisPanel.ShotDirection:Invoke(origin, direction).
local shotDirection = create("BindableFunction", gui, {Name = "ShotDirection"})
shotDirection.OnInvoke = function(origin, direction)
    local camera = workspace.CurrentCamera
    if not flying and aimEnabled and mode == "Silent" and camera then
        local head = findHead(camera)
        if head then
            local delta = head.Position - origin
            if delta.Magnitude > 0 then return delta.Unit * direction.Magnitude end
        end
    end
    return direction
end

listen(RunService.RenderStepped, function(dt)
    local camera = workspace.CurrentCamera
    local head = not flying and aimEnabled and camera and findHead(camera)
    if not head then
        line.Visible = false
        return
    end
    if mode == "Auto" and not window.Visible and not Input:GetFocusedTextBox()
        and Input:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then
        local current = camera.CFrame
        local goal = CFrame.lookAt(current.Position, aimPoint(current.Position, head))
        local alpha = smoothTime == 0 and 1 or 1 - math.exp(-dt / smoothTime)
        camera.CFrame = current:Lerp(goal, alpha)
    end
    local point = camera:WorldToViewportPoint(head.Position)
    local center = camera.ViewportSize / 2
    local delta = Vector2.new(point.X, point.Y) - center
    local middle = center + delta / 2
    line.Position = UDim2.fromOffset(middle.X, middle.Y)
    line.Size = UDim2.fromOffset(delta.Magnitude, 2)
    line.Rotation = math.deg(math.atan2(delta.Y, delta.X))
    line.Visible = true
end)

local espButton, indicator = toggleRow(pages.WH, "ESP", "ESP · Подсветка", function(active)
    enabled = active
    for other in pairs(watchers) do attach(other, other.Character) end
end)
local glow = create("UIStroke", indicator, {Thickness = 3, Transparency = 1})
listen(RunService.RenderStepped, function()
    if not enabled then
        glow.Transparency = 1
    elseif window.Visible and pages.WH.Visible then
        indicator.BackgroundColor3 = Color3.fromHSV((os.clock() / 5) % 1, 0.58, 1)
        glow.Color = indicator.BackgroundColor3
        glow.Transparency = 0.7
    end
end)
label(espButton, "ПКМ  /  Цвет", 342, 0, 124, 54, 13, muted)
local settings = box(pages.WH, 0, 138, 538, 60, tile, 8)
settings.Visible = read("ShowPalette", true)
espButton.MouseButton2Click:Connect(function()
    dragging = nil
    settings.Visible = not settings.Visible
    save("ShowPalette", settings.Visible)
end)
slider(settings, 13, "EspHue", "Цвет ESP", 0, 360, 0, "°", function(value)
    espColor = Color3.fromHSV(value / 360, 0.8, 1)
    for _, effect in pairs(highlights) do repaint(effect) end
end)

local optionsWH = {}
local overlayLayer = box(gui, 0, 0, 0, 0)
overlayLayer.Size = UDim2.fromScale(1, 1)
overlayLayer.Visible = false

local function overlayText(parent, y)
    local text = label(parent, "", -120, y, 240, 18, 13)
    text.TextXAlignment = Enum.TextXAlignment.Center
    text.TextStrokeTransparency = 0.2
    return text
end

local function newOverlay(other)
    local group = box(overlayLayer, 0, 0, 0, 0)
    local tracer = box(group, 0, 0, 0, 1.5, espColor)
    tracer.AnchorPoint = Vector2.new(0.5, 0.5)
    local rectangle = box(group, 0, 0, 0, 0)
    local outline = create("UIStroke", rectangle, {Color = espColor, Thickness = 1.5})
    local name = overlayText(group, -21)
    name.Text = "@" .. other.Name
    local health = box(group, 0, 0, 5, 0, dark)
    local fill = box(health, 0, 0, 3, 0, accent)
    fill.AnchorPoint = Vector2.new(0, 1)
    fill.Position = UDim2.new(0, 1, 1, -1)
    return {
        group = group, tracer = tracer, rectangle = rectangle, outline = outline,
        name = name, health = health, fill = fill, hp = overlayText(group, 0),
        distance = overlayText(group, 0)
    }
end

local function overlayToggle(key, title, y)
    toggleRow(pages.WH, key, title, function(active)
        optionsWH[key] = active or nil
        overlayLayer.Visible = next(optionsWH) ~= nil
    end, y)
end
overlayToggle("EspBoxes", "Рамки", 204)
overlayToggle("EspTracers", "Трейсеры", 266)
overlayToggle("EspHealth", "Здоровье · HP", 328)
overlayToggle("EspNames", "Никнеймы", 390)
overlayToggle("EspDistance", "Расстояние", 452)

local function screenBounds(camera, character)
    local pivot, size = character:GetBoundingBox()
    local half = size * 0.5
    local left, top = math.huge, math.huge
    local right, bottom = -math.huge, -math.huge
    for x = -1, 1, 2 do
        for y = -1, 1, 2 do
            for z = -1, 1, 2 do
                local corner = pivot * Vector3.new(x * half.X, y * half.Y, z * half.Z)
                local point = camera:WorldToViewportPoint(corner)
                if point.Z <= 0.1 then return end
                left = math.min(left, point.X)
                right = math.max(right, point.X)
                top = math.min(top, point.Y)
                bottom = math.max(bottom, point.Y)
            end
        end
    end
    local viewport = camera.ViewportSize
    if right < 0 or left > viewport.X or bottom < 0 or top > viewport.Y then return end
    return (left + right) / 2, top, math.max(4, right - left), math.max(6, bottom - top)
end

local function updateOverlay(other, camera, origin)
    local view = overlays[other]
    local character = other.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local x, y, width, height
    if camera and root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
        x, y, width, height = screenBounds(camera, character)
    end
    if not x then
        if view then view.group.Visible = false end
        return
    end
    if not view then
        view = newOverlay(other)
        overlays[other] = view
    end
    view.group.Position = UDim2.fromOffset(x, y)
    view.group.Visible = true
    view.rectangle.Visible = optionsWH.EspBoxes == true
    if view.rectangle.Visible then
        view.rectangle.Position = UDim2.fromOffset(-width / 2, 0)
        view.rectangle.Size = UDim2.fromOffset(width, height)
        view.outline.Color = espColor
    end
    view.tracer.Visible = optionsWH.EspTracers == true
    if view.tracer.Visible then
        local viewport = camera.ViewportSize
        local dx, dy = viewport.X / 2 - x, viewport.Y - y - height
        view.tracer.Position = UDim2.fromOffset(dx / 2, height + dy / 2)
        view.tracer.Size = UDim2.fromOffset(math.sqrt(dx * dx + dy * dy), 1.5)
        view.tracer.Rotation = math.deg(math.atan2(dy, dx))
        view.tracer.BackgroundColor3 = espColor
    end
    view.name.Visible = optionsWH.EspNames == true
    view.health.Visible = optionsWH.EspHealth == true
    view.hp.Visible = view.health.Visible
    if view.health.Visible then
        local fraction = math.clamp(humanoid.Health / math.max(1, humanoid.MaxHealth), 0, 1)
        view.health.Position = UDim2.fromOffset(-width / 2 - 9, 0)
        view.health.Size = UDim2.fromOffset(5, height)
        view.fill.Size = UDim2.fromOffset(3, (height - 2) * fraction)
        view.fill.BackgroundColor3 = Color3.fromHSV(fraction / 3, 0.8, 1)
        view.hp.Text = tostring(math.ceil(humanoid.Health)) .. " HP"
        view.hp.Position = UDim2.fromOffset(-120, view.name.Visible and -38 or -21)
    end
    view.distance.Visible = optionsWH.EspDistance == true
    if view.distance.Visible then
        view.distance.Position = UDim2.fromOffset(-120, height + 3)
        view.distance.Text = tostring(math.round((root.Position - origin).Magnitude)) .. " studs"
    end
end

listen(RunService.RenderStepped, function()
    if not overlayLayer.Visible then return end
    local camera = workspace.CurrentCamera
    local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    local origin = root and root.Position or (camera and camera.CFrame.Position)
    for other in pairs(watchers) do updateOverlay(other, camera, origin) end
end)

local function makeCross(parent)
    local center = box(parent, 0, 0, 0, 0)
    center.Position = UDim2.fromScale(0.5, 0.5)
    for i = 1, 4 do
        local arm = box(center, 0, 0, 0, 0, white)
        arm.Name = "Arm" .. i
    end
    return center
end
local controls = create("ScrollingFrame", pages.Misc, {
    Position = UDim2.fromOffset(0, 74), Size = UDim2.fromOffset(548, 376),
    CanvasSize = UDim2.fromOffset(0, 560), ScrollingDirection = Enum.ScrollingDirection.Y,
    BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 4,
    ScrollBarImageColor3 = accent
})
local visuals = box(pages.Misc, 0, 0, 538, 450)
local switch = box(pages.Misc, 248, 16, 290, 40, dark, 8)
local controlsTab = box(switch, 4, 4, 140, 32, tile, 6)
local visualsTab = box(switch, 146, 4, 140, 32, tile, 6)
local controlsLabel = label(controlsTab, "Управление", 0, 0, 140, 32, 14)
local visualsLabel = label(visualsTab, "Визуальные", 0, 0, 140, 32, 14)
controlsLabel.TextXAlignment = Enum.TextXAlignment.Center
visualsLabel.TextXAlignment = Enum.TextXAlignment.Center
local function showVisuals(active)
    save("VisualsPage", active)
    captureKey(false)
    dragging = nil
    controls.Visible = not active
    visuals.Visible = active
    controlsTab.BackgroundTransparency = active and 1 or 0
    visualsTab.BackgroundTransparency = active and 0 or 1
    controlsLabel.TextColor3 = active and muted or accent
    visualsLabel.TextColor3 = active and accent or muted
end
hit(controlsTab).Activated:Connect(function() showVisuals(false) end)
hit(visualsTab).Activated:Connect(function() showVisuals(true) end)
showVisuals(read("VisualsPage", true))

toggleRow(visuals, "Fullbright", "Fullbright", function(active)
    fullbright = active
    updateLighting()
end)
local lightOptions = box(visuals, 0, 138, 538, 58, tile, 8)
slider(lightOptions, 12, "LightIntensity", "Яркость", 0, 100, intensity, "%", function(value)
    intensity = value
    if fullbright then updateLighting() end
end)

local boundsButton = toggleRow(visuals, "Bounds", "Хитбоксы", function(active)
    showBounds = active
    for other in pairs(watchers) do drawBounds(other, other.Character) end
end, 222)
label(boundsButton, "Контуры частей тела", 258, 0, 200, 54, 13, muted)
local boundsOptions = box(visuals, 0, 286, 538, 58, tile, 8)
slider(boundsOptions, 12, "BoundsHue", "Цвет контура", 0, 360, 172, "°", function(value)
    boundsColor = Color3.fromHSV(value / 360, 0.8, 1)
    for _, state in pairs(bounds) do
        for _, outline in pairs(state.parts) do outline.Color3 = boundsColor end
    end
end)

local spider = false
local climbSpeed = 18
local spiderButton = toggleRow(controls, "Spider", "Spider", function(active)
    spider = active
end, 0)
local spiderHint = label(spiderButton, "К стене + пробел", 276, 0, 184, 54, 13, muted)
local spiderOptions = box(controls, 0, 62, 538, 54, tile, 8)
slider(spiderOptions, 10, "SpiderSpeed", "Скорость", 5, 40, climbSpeed, "", function(value)
    climbSpeed = value
end)

local wallFilter = RaycastParams.new()
wallFilter.FilterType = Enum.RaycastFilterType.Exclude
wallFilter.RespectCanCollide = true
wallFilter.IgnoreWater = true
local function climb()
    if flying or not spider or noclip or capturing or Input:GetFocusedTextBox() then return end
    if not Input:IsKeyDown(Enum.KeyCode.Space) then return end
    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not root or root.Anchored or not humanoid or humanoid.Health <= 0 or humanoid.Sit then return end

    local movement = humanoid.MoveDirection
    local horizontal = Vector3.new(movement.X, 0, movement.Z)
    if horizontal.Magnitude < 0.1 then return end
    local direction = horizontal.Unit
    wallFilter.FilterDescendantsInstances = {character}
    wallFilter.CollisionGroup = root.CollisionGroup
    local reach = root.Size.X * 0.5 + 1.15
    local wall = workspace:Raycast(root.Position, direction * reach, wallFilter)
    if not wall or math.abs(wall.Normal.Y) > 0.25 or direction:Dot(wall.Normal) > -0.4 then return end
    local model = wall.Instance:FindFirstAncestorOfClass("Model")
    if model and model:FindFirstChildOfClass("Humanoid") then return end

    local velocity = root.AssemblyLinearVelocity
    root.AssemblyLinearVelocity = Vector3.new(velocity.X, climbSpeed, velocity.Z)
end
listen(RunService.PreSimulation, climb)

local cross = makeCross(gui)
cross.Visible = false
local crossButton = toggleRow(controls, "Crosshair", "Crosshair", function(active)
    cross.Visible = active
end, 250)
local sample = box(crossButton, 350, 2, 104, 50, dark, 6)
local preview = makeCross(sample)
local options = box(controls, 0, 314, 538, 241, tile, 8)
local config = {length = 8, thickness = 2, gap = 4, hue = 164, opacity = 100}

local function renderCross(center, factor)
    local length = config.length * factor
    local thickness = config.thickness * factor
    local gap = config.gap * factor
    local color = Color3.fromHSV(config.hue / 360, 0.8, 1)
    local function arm(part, x, y, w, h)
        part.Position = UDim2.fromOffset(x, y)
        part.Size = UDim2.fromOffset(w, h)
        part.BackgroundColor3 = color
        part.BackgroundTransparency = 1 - config.opacity / 100
    end
    local edge = -math.floor(thickness / 2)
    arm(center.Arm1, -gap - length, edge, length, thickness)
    arm(center.Arm2, gap, edge, length, thickness)
    arm(center.Arm3, edge, -gap - length, thickness, length)
    arm(center.Arm4, edge, gap, thickness, length)
end
local function option(y, title, key, low, high, unit)
    slider(options, y, "Cross_" .. key, title, low, high, config[key], unit, function(value)
        config[key] = value
        renderCross(cross, 1)
        renderCross(preview, math.min(1, 22 / (config.length + config.gap)))
    end)
end
option(11, "Длина", "length", 1, 30, " px")
option(57, "Толщина", "thickness", 1, 8, " px")
option(103, "Зазор", "gap", 0, 24, " px")
option(149, "Цвет", "hue", 0, 360, "°")
option(195, "Непрозрачность", "opacity", 0, 100, "%")

local noclipButton, _, toggleNoclip = toggleRow(controls, "Noclip", "Noclip", function(active)
    captureKey(false)
    noclip = active
    spiderHint.Text = active and "Пауза из-за Noclip" or "К стене + пробел"
    if not active then restoreCollision() end
end, 126)
local keyBox = box(noclipButton.Parent, 290, 9, 166, 36, dark, 6)
keyBox.ZIndex = 2
bindText = label(keyBox, "", 4, 0, 158, 36, 14, accent)
bindText.TextXAlignment = Enum.TextXAlignment.Center
bindText.TextTruncate = Enum.TextTruncate.AtEnd
captureKey(false)
hit(keyBox).Activated:Connect(function()
    captureKey(not capturing)
end)

local unload = box(pages.Misc, 0, 458, 538, 44, rgb(52, 30, 36), 7)
label(unload, "Выгрузить скрипт", 18, 0, 310, 44, 15, rgb(255, 147, 154))
hit(unload).Activated:Connect(function() gui:Destroy() end)

listen(Input.InputChanged, function(input)
    if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
        local mouse = Input:GetMouseLocation()
        dragging(mouse.X, mouse.Y)
    end
end)
listen(Input.InputEnded, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then dragging = nil end
end)
listen(Input.WindowFocusReleased, function()
    dragging = nil
    captureKey(false)
end)

local opened = false
local function switchMenu()
    captureKey(false)
    opened = not opened
    save("MenuOpen", opened)
    dragging = nil
    window.Visible = true
    local info = TweenInfo.new(0.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
    local fade = TweenService:Create(window, info, {GroupTransparency = opened and 0 or 1})
    fade.Completed:Once(function(state)
        if state == Enum.PlaybackState.Completed and not opened then
            window.Visible = false
        end
    end)
    fade:Play()
    TweenService:Create(scale, info, {Scale = opened and 1 or 0.93}):Play()
end
local camKey = bindKey == Enum.KeyCode.F6 and Enum.KeyCode.F7 or Enum.KeyCode.F6
local toggleFlight
do
    local actions = game:GetService("ContextActionService")
    local K = Enum.KeyCode
    local action = "IrisFreecamMove"
    local render = "IrisFreecamUpdate"
    local saved, position, velocity, pitch, yaw, targetPitch, targetYaw, zoom
    local reopen = false
    local speed = 36
    local badge = label(gui, "", 0, 0, 360, 28, 13, accent)
    badge.AnchorPoint = Vector2.new(0.5, 1)
    badge.Position = UDim2.new(0.5, 0, 1, -18)
    badge.TextXAlignment = Enum.TextXAlignment.Center
    badge.BackgroundColor3 = panel
    badge.BackgroundTransparency = 0.15
    badge.Visible = false
    round(badge, 7)

    local function stop(restoreMenu)
        if not saved then return end
        local old = saved
        saved = nil
        flying = false
        RunService:UnbindFromRenderStep(render)
        actions:UnbindAction(action)
        Input.MouseBehavior = old.mouse
        Input.MouseIconEnabled = old.icon
        local camera = old.camera
        if camera.Parent then
            camera.FieldOfView = old.fov
            camera.CFrame = old.frame
            camera.Focus = old.focus
            camera.CameraType = old.kind
        end
        if restoreMenu and gui.Parent then
            badge.Visible = false
            if reopen and not opened then switchMenu() end
        end
    end

    local function held(key)
        return Input:IsKeyDown(key) and 1 or 0
    end
    local function update(dt)
        local camera = workspace.CurrentCamera
        if not saved then return end
        if camera ~= saved.camera then toggleFlight() return end
        if Input:GetFocusedTextBox() then
            velocity = Vector3.zero
            Input.MouseBehavior = Enum.MouseBehavior.Default
            Input.MouseIconEnabled = true
            return
        end
        dt = math.min(dt, 0.08)
        Input.MouseBehavior = Enum.MouseBehavior.LockCenter
        Input.MouseIconEnabled = false
        local delta = Input:GetMouseDelta() * (0.003 * camera.FieldOfView / 70)
        targetPitch = math.clamp(targetPitch - delta.Y, -1.553, 1.553)
        targetYaw = targetYaw - delta.X
        local follow = 1 - math.exp(-27 * dt)
        pitch = pitch + (targetPitch - pitch) * follow
        yaw = yaw + (targetYaw - yaw) * follow
        local rotation = CFrame.fromOrientation(pitch, yaw, 0)
        local direction = rotation.LookVector * (held(K.W) - held(K.S))
            + rotation.RightVector * (held(K.D) - held(K.A))
            + Vector3.yAxis * (held(K.E) - held(K.Q))
        if direction.Magnitude > 1 then direction = direction.Unit end
        local scaleSpeed = Input:IsKeyDown(K.LeftControl) and 0.2
            or (Input:IsKeyDown(K.LeftShift) and 3 or 1)
        local desired = direction * speed * scaleSpeed
        local blend = 1 - math.exp(-13 * dt)
        position = position + desired * dt + (velocity - desired) * (blend / 13)
        velocity = velocity:Lerp(desired, blend)
        camera.CFrame = CFrame.new(position) * rotation
        camera.Focus = camera.CFrame * CFrame.new(0, 0, -32)
        camera.FieldOfView = camera.FieldOfView + (zoom - camera.FieldOfView) * (1 - math.exp(-16 * dt))
    end

    local function change(active)
        if not active then stop(true) return end
        local camera = workspace.CurrentCamera
        if not camera then task.defer(toggleFlight) return end
        saved = {camera=camera, frame=camera.CFrame, focus=camera.Focus,
            kind=camera.CameraType, fov=camera.FieldOfView,
            mouse=Input.MouseBehavior, icon=Input.MouseIconEnabled}
        position, velocity = camera.CFrame.Position, Vector3.zero
        pitch, yaw = camera.CFrame:ToOrientation()
        targetPitch, targetYaw, zoom = pitch, yaw, saved.fov
        reopen = opened
        if opened then switchMenu() end
        flying = true
        badge.Text = camKey.Name .. "  Выход   ·   Q/E  Высота   ·   Колесо  Зум"
        badge.Visible = true
        camera.CameraType = Enum.CameraType.Scriptable
        actions:BindActionAtPriority(action, function()
            return Enum.ContextActionResult.Sink
        end, false, 4000, K.W, K.A, K.S, K.D, K.Q, K.E, K.Space, K.LeftShift, K.LeftControl)
        RunService:BindToRenderStep(render, Enum.RenderPriority.Camera.Value + 1, update)
    end
    save("Freecam", false)
    local button, dot, toggle = toggleRow(controls, "Freecam", "Freecam", change, 188)
    toggleFlight = toggle
    label(button, camKey.Name .. "  ·  Свободная камера", 244, 0, 224, 54, 14, accent)
    listen(Input.InputChanged, function(input)
        if flying and input.UserInputType == Enum.UserInputType.MouseWheel and not Input:GetFocusedTextBox() then
            zoom = math.clamp(zoom - input.Position.Z * 5, 15, 110)
        end
    end)
    local function leave()
        if flying and gui.Parent then toggleFlight() end
    end
    listen(player.CharacterRemoving, leave)
    listen(player.CharacterAdded, leave)
    listen(Input.WindowFocusReleased, leave)
    listen(game:GetService("GuiService").MenuOpened, leave)
    gui.Destroying:Connect(function() stop(false) end)
end

listen(Input.InputBegan, function(input, processed)
    if input.UserInputType ~= Enum.UserInputType.Keyboard or Input:GetFocusedTextBox() then return end
    local key = input.KeyCode
    if key == Enum.KeyCode.Insert then
        if flying then
            toggleFlight()
            if not opened then switchMenu() end
        else
            switchMenu()
        end
    elseif capturing then
        if key == Enum.KeyCode.Backspace then
            bindKey = nil
        elseif key ~= camKey and key ~= Enum.KeyCode.Escape and key ~= Enum.KeyCode.Unknown then
            bindKey = key
        end
        save("NoclipKey", bindKey and bindKey.Name or "")
        captureKey(false)
    elseif key == camKey and (flying or not processed) then
        toggleFlight()
    elseif not flying and not processed and key == bindKey then
        toggleNoclip()
    end
end)
if read("MenuOpen", true) then
    switchMenu()
else
    window.Visible = false
end
