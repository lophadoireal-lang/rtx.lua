--[[
    DOORS - RTX ULTRA SHADERS
    3 mức chất lượng: Smooth / Balanced / Ultra

    Phím tắt:
      RightShift   : Bật / tắt shader
      RightControl : Đổi mức chất lượng (Smooth -> Balanced -> Ultra)
]]

local Lighting = game:GetService("Lighting")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

-- ===================== CẤU HÌNH =====================
local SETTINGS = {
    Preset = "Balanced",
    ToggleKey = Enum.KeyCode.RightShift,
    CycleKey = Enum.KeyCode.RightControl,
}

local PRESETS = {
    -- Mượt nhất: chỉ hậu kỳ, không đổ bóng đèn
    Smooth = {
        Future = false,
        ShadowLights = 0,
        ShadowRange = 0,
        Bloom = { Intensity = 0.35, Size = 20, Threshold = 0.95 },
        Color = { Contrast = 0.12, Saturation = 0.15, Brightness = 0, Tint = Color3.fromRGB(255, 247, 238) },
        SunRays = { Intensity = 0.05, Spread = 0.5 },
        DOF = nil,
        Atmosphere = { Density = 0.22, Offset = 0.2, Color = Color3.fromRGB(70, 70, 80), Decay = Color3.fromRGB(25, 25, 35), Glare = 0, Haze = 0.8 },
        Lighting = { ExposureCompensation = 0.1, EnvironmentSpecularScale = 1, EnvironmentDiffuseScale = 1, ShadowSoftness = 0.5 },
    },

    -- Cân bằng: Future lighting + 6 đèn gần nhất đổ bóng
    Balanced = {
        Future = true,
        ShadowLights = 6,
        ShadowRange = 60,
        Bloom = { Intensity = 0.5, Size = 28, Threshold = 0.9 },
        Color = { Contrast = 0.16, Saturation = 0.2, Brightness = 0, Tint = Color3.fromRGB(255, 244, 232) },
        SunRays = { Intensity = 0.07, Spread = 0.6 },
        DOF = { FarIntensity = 0.08, FocusDistance = 55, InFocusRadius = 45, NearIntensity = 0 },
        Atmosphere = { Density = 0.28, Offset = 0.25, Color = Color3.fromRGB(70, 70, 82), Decay = Color3.fromRGB(25, 25, 38), Glare = 0, Haze = 1.2 },
        Lighting = { ExposureCompensation = 0.15, EnvironmentSpecularScale = 1, EnvironmentDiffuseScale = 1, ShadowSoftness = 0.25 },
    },

    -- Đẹp nhất: nhiều đèn đổ bóng, bloom + DOF mạnh (cần máy khỏe)
    Ultra = {
        Future = true,
        ShadowLights = 14,
        ShadowRange = 90,
        Bloom = { Intensity = 0.7, Size = 36, Threshold = 0.85 },
        Color = { Contrast = 0.2, Saturation = 0.25, Brightness = 0, Tint = Color3.fromRGB(255, 240, 226) },
        SunRays = { Intensity = 0.09, Spread = 0.7 },
        DOF = { FarIntensity = 0.14, FocusDistance = 50, InFocusRadius = 40, NearIntensity = 0.05 },
        Atmosphere = { Density = 0.33, Offset = 0.3, Color = Color3.fromRGB(75, 75, 90), Decay = Color3.fromRGB(28, 28, 42), Glare = 0, Haze = 1.6 },
        Lighting = { ExposureCompensation = 0.2, EnvironmentSpecularScale = 1, EnvironmentDiffuseScale = 1, ShadowSoftness = 0.1 },
    },
}

local ORDER = { "Smooth", "Balanced", "Ultra" }
local TWEEN_TIME = 1.2
-- =====================================================

local TAG = "RTXUltra_"
local workspace = game:GetService("Workspace")
local active = true
local currentPreset = PRESETS[SETTINGS.Preset] and SETTINGS.Preset or "Balanced"
local effects = {}

-- ---------- Lưu giá trị gốc để tắt shader là về như cũ ----------
local LIGHTING_PROPS = { "ExposureCompensation", "EnvironmentSpecularScale", "EnvironmentDiffuseScale", "ShadowSoftness", "GlobalShadows" }
local original = {}
for _, p in ipairs(LIGHTING_PROPS) do
    pcall(function() original[p] = Lighting[p] end)
end

local originalTech
pcall(function()
    if gethiddenproperty then
        originalTech = gethiddenproperty(Lighting, "Technology")
    end
end)

-- ---------- Tiện ích ----------
local function tween(obj, goal)
    TweenService:Create(
        obj,
        TweenInfo.new(TWEEN_TIME, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
        goal
    ):Play()
end

local function make(className, name, props)
    local old = Lighting:FindFirstChild(TAG .. name)
    if old then old:Destroy() end
    local obj = Instance.new(className)
    obj.Name = TAG .. name
    for k, v in pairs(props) do obj[k] = v end
    obj.Parent = Lighting
    return obj
end

local function clearEffects()
    for _, e in pairs(effects) do
        if e.obj then e.obj:Destroy() end
    end
    table.clear(effects)
end

-- ---------- Đổ bóng đèn thông minh (chỉ đèn gần camera) ----------
local lightCache = setmetatable({}, { __mode = "k" })
local shadowed = setmetatable({}, { __mode = "k" })

local function track(inst)
    if inst:IsA("PointLight") or inst:IsA("SpotLight") then
        lightCache[inst] = true
    end
end

for _, d in ipairs(workspace:GetDescendants()) do track(d) end
workspace.DescendantAdded:Connect(track)

local function lightPosition(l)
    local p = l.Parent
    if not p then return nil end
    if p:IsA("BasePart") then return p.Position end
    if p:IsA("Attachment") then return p.WorldPosition end
    return nil
end

local function resetShadows()
    for l in pairs(shadowed) do
        if l.Parent then l.Shadows = false end
        shadowed[l] = nil
    end
end

local function updateShadows()
    local preset = PRESETS[currentPreset]
    if not active or not preset.Future or preset.ShadowLights <= 0 then
        resetShadows()
        return
    end

    local cam = workspace.CurrentCamera
    if not cam then return end
    local camPos = cam.CFrame.Position

    local list = {}
    for l in pairs(lightCache) do
        if not l.Parent then
            lightCache[l] = nil
        elseif l.Enabled then
            local pos = lightPosition(l)
            if pos then
                local d = (pos - camPos).Magnitude
                if d <= preset.ShadowRange then
                    list[#list + 1] = { light = l, dist = d }
                end
            end
        end
    end

    table.sort(list, function(a, b) return a.dist < b.dist end)

    local keep = {}
    for i = 1, math.min(#list, preset.ShadowLights) do
        local l = list[i].light
        keep[l] = true
        if not l.Shadows then
            l.Shadows = true
            shadowed[l] = true
        end
    end

    for l in pairs(shadowed) do
        if not keep[l] then
            if l.Parent then l.Shadows = false end
            shadowed[l] = nil
        end
    end
end

-- ---------- Xây dựng hiệu ứng ----------
local function setTechnology(future)
    pcall(function()
        if sethiddenproperty then
            if future then
                sethiddenproperty(Lighting, "Technology", Enum.Technology.Future)
            elseif originalTech then
                sethiddenproperty(Lighting, "Technology", originalTech)
            end
        end
    end)
end

local function build()
    clearEffects()
    local p = PRESETS[currentPreset]

    -- Bloom
    local b = make("BloomEffect", "Bloom", { Intensity = 0, Size = p.Bloom.Size, Threshold = p.Bloom.Threshold })
    effects.Bloom = { obj = b, on = { Intensity = p.Bloom.Intensity }, off = { Intensity = 0 } }

    -- Màu sắc
    local c = make("ColorCorrectionEffect", "Color", { Brightness = 0, Contrast = 0, Saturation = 0, TintColor = Color3.new(1, 1, 1) })
    effects.Color = {
        obj = c,
        on = { Brightness = p.Color.Brightness, Contrast = p.Color.Contrast, Saturation = p.Color.Saturation, TintColor = p.Color.Tint },
        off = { Brightness = 0, Contrast = 0, Saturation = 0, TintColor = Color3.new(1, 1, 1) },
    }

    -- Tia sáng
    local s = make("SunRaysEffect", "SunRays", { Intensity = 0, Spread = p.SunRays.Spread })
    effects.SunRays = { obj = s, on = { Intensity = p.SunRays.Intensity }, off = { Intensity = 0 } }

    -- Làm mờ xa (độ sâu trường ảnh)
    if p.DOF then
        local d = make("DepthOfFieldEffect", "DOF", {
            FarIntensity = 0,
            FocusDistance = p.DOF.FocusDistance,
            InFocusRadius = p.DOF.InFocusRadius,
            NearIntensity = p.DOF.NearIntensity,
        })
        effects.DOF = { obj = d, on = { FarIntensity = p.DOF.FarIntensity }, off = { FarIntensity = 0 } }
    end

    -- Khí quyển (chỉ thêm nếu game chưa có Atmosphere riêng để khỏi xung đột)
    local foreign = false
    for _, child in ipairs(Lighting:GetChildren()) do
        if child:IsA("Atmosphere") and not child.Name:find(TAG, 1, true) then
            foreign = true
            break
        end
    end
    if not foreign then
        local a = make("Atmosphere", "Atmosphere", {
            Density = 0, Offset = p.Atmosphere.Offset, Color = p.Atmosphere.Color,
            Decay = p.Atmosphere.Decay, Glare = p.Atmosphere.Glare, Haze = p.Atmosphere.Haze,
        })
        effects.Atmosphere = { obj = a, on = { Density = p.Atmosphere.Density }, off = { Density = 0 } }
    end
end

local function applyLighting(state)
    local p = PRESETS[currentPreset]
    for prop, value in pairs(p.Lighting) do
        pcall(function()
            Lighting[prop] = state and value or original[prop]
        end)
    end
    pcall(function()
        Lighting.GlobalShadows = state and true or original.GlobalShadows
    end)
    setTechnology(state and p.Future)
end

local function applyEffects(state)
    for _, e in pairs(effects) do
        if e.obj and e.obj.Parent then
            tween(e.obj, state and e.on or e.off)
        end
    end
end

local function refresh()
    build()
    applyLighting(active)
    applyEffects(active)
    updateShadows()
end

refresh()

-- ---------- Phím tắt ----------
UIS.InputBegan:Connect(function(input, processed)
    if processed then return end

    if input.KeyCode == SETTINGS.ToggleKey then
        active = not active
        applyLighting(active)
        applyEffects(active)
        updateShadows()

    elseif input.KeyCode == SETTINGS.CycleKey then
        local idx = table.find(ORDER, currentPreset) or 1
        currentPreset = ORDER[(idx % #ORDER) + 1]
        active = true
        refresh()
    end
end)

-- ---------- Vòng lặp nhẹ: cập nhật đổ bóng + khôi phục nếu game dọn Lighting ----------
task.spawn(function()
    while task.wait(1.5) do
        if active then
            for _, e in pairs(effects) do
                if e.obj and not e.obj.Parent then
                    e.obj.Parent = Lighting
                    tween(e.obj, e.on)
                end
            end
        end
        updateShadows()
    end
end)
