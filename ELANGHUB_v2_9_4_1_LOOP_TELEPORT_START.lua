--==============================================================
-- 🦅 ELANG HUB RECORDER v2.9.4.1 (AVATAR HEIGHT ADAPTIVE • EDGE-SAFE ROLLBACK)
--==============================================================

local _env = (type(getgenv) == "function" and getgenv()) or _G
if type(_env.ElangHubCleanup) == "function" then
    pcall(_env.ElangHubCleanup)
end

local UserInputService   = game:GetService("UserInputService")
local RunService         = game:GetService("RunService")
local Players            = game:GetService("Players")
local HttpService        = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")
local PathfindingService = game:GetService("PathfindingService")
local TweenService       = game:GetService("TweenService")
local Lighting           = game:GetService("Lighting")
local CoreGui            = game:GetService("CoreGui")
local VirtualUser        = game:GetService("VirtualUser")

local LocalPlayer = Players.LocalPlayer
local PlayerGui   = LocalPlayer:WaitForChild("PlayerGui")

local function makeFont(enumFont, weight)
    local ok, f = pcall(function()
        local obj = Font.fromEnum(enumFont)
        obj.Weight = weight
        return obj
    end)
    if ok and f then return f end
    return Font.fromEnum(Enum.Font.SourceSansBold)
end

local FONTS = {
    Bold      = makeFont(Enum.Font.BuilderSans, Enum.FontWeight.Bold),
    ExtraBold = makeFont(Enum.Font.BuilderSans, Enum.FontWeight.ExtraBold),
    SemiBold  = makeFont(Enum.Font.BuilderSans, Enum.FontWeight.SemiBold),
}

-- ==========================================
-- 0. SAFE GUI PARENTING & MAP INFO
-- ==========================================
local function getSafeGuiParent()
    local candidates = {}
    if type(gethui) == "function" then
        local ok, hui = pcall(gethui)
        if ok and typeof(hui) == "Instance" then
            candidates[#candidates + 1] = hui
        end
    end
    candidates[#candidates + 1] = CoreGui
    candidates[#candidates + 1] = PlayerGui

    for _, parent in ipairs(candidates) do
        if parent then
            local testGui = Instance.new("ScreenGui")
            testGui.Name = "ElangHub_Probe"
            local ok = pcall(function() testGui.Parent = parent end)
            if ok and testGui.Parent == parent then
                pcall(function() testGui:Destroy() end)
                return parent
            end
            pcall(function() testGui:Destroy() end)
        end
    end
    return PlayerGui
end

local SafeGuiRoot = getSafeGuiParent()

local function safeParentGui(gui)
    local ok = pcall(function() gui.Parent = SafeGuiRoot end)
    if not ok or gui.Parent == nil then
        pcall(function() gui.Parent = PlayerGui end)
    end
end

local function sanitizeDisplayName(str)
    local clean = tostring(str or ""):gsub('[\\/:*?"<>|]', " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    return clean ~= "" and clean or ("Map_" .. tostring(game.PlaceId))
end

local function sanitizeFileName(str)
    local clean = tostring(str or ""):gsub('[\\/:*?"<>|]', "_"):gsub("%s+", "_"):gsub("_+", "_"):gsub("^_+", ""):gsub("_+$", "")
    return clean ~= "" and clean or ("Route_" .. tostring(game.PlaceId))
end

local CurrentPlaceName = "Map_" .. tostring(game.PlaceId)
task.spawn(function()
    local ok, info = pcall(function()
        return MarketplaceService:GetProductInfo(game.PlaceId)
    end)
    if ok and type(info) == "table" and info.Name then
        CurrentPlaceName = sanitizeDisplayName(info.Name)
    end
end)

for _, root in ipairs({SafeGuiRoot, CoreGui, PlayerGui}) do
    if root then
        pcall(function()
            for _, name in ipairs({"ElangHubDock", "ElangHubCinemaBars"}) do
                local oldGui = root:FindFirstChild(name)
                if oldGui then oldGui:Destroy() end
            end
        end)
    end
end
if workspace:FindFirstChild("ElangHubPath") then
    workspace.ElangHubPath:Destroy()
end
if Lighting:FindFirstChild("ElangHubNeonBloom") then
    Lighting.ElangHubNeonBloom:Destroy()
end

local WindUI
do
    local urls = {
        "https://github.com/Footagesus/WindUI/releases/latest/download/main.lua",
        "https://raw.githubusercontent.com/Footagesus/WindUI/main/dist/main.lua",
    }
    for _, url in ipairs(urls) do
        local ok, res = pcall(function()
            return loadstring(game:HttpGet(url))()
        end)
        if ok and res then
            WindUI = res
            break
        end
    end
end

if not WindUI then
    warn("[ELANG HUB] Gagal memuat library WindUI dari internet.")
    return
end

-- ==========================================
-- 1. KONFIGURASI ENGINE, AUTO-SAVE CONFIG & STATE
-- ==========================================
local CFG = {
    -- Target sampling rate; actual rate follows Heartbeat/device frame availability.
    SampleRateHz          = 60,
    SampleInterval        = 1 / 60,
    DirectionTurnBoost    = 1.20,
    MergeMaxJoinDistance  = 5.0,
    -- Preserve every Heartbeat sample; do not drop intermediate turn/jump frames.
    SkipFrameMax          = 0,
    CornerTurnAngleDeg    = 8,
    MoveEps               = 0.14,
    RawMoveEps            = 0.14,
    MaxFrameGap           = 0.12,
    SeamEps               = 150,
    AirborneKeep          = true,

    -- Anti-Grip Pinggir Obstacle & Strict 1:1 Velocity Lock
    AntiEdgeGrip          = true,
    VelocityFloorLock     = false,
    MicroStepUpRecord     = true,
    -- Constant Speed Warp aktif agar tidak ada jeda/berhenti saat playback
    ConstantSpeedWarp     = true,

    -- Climbing 1:1, Same-Spot 5 Studs & Omni-Directional Anti-Hesitation
    SkipClimbing          = false,
    SameSpotSkipEnabled   = false,
    SameSpotRadius        = 5.0,
    AntiHesitationEnabled = true,
    HesitationWindow      = 1.65,
    HesitationMaxDist     = 5.5,
    StallSkipEnabled      = true,
    StallSkipMaxSec       = 999.0, -- Wajib skip idle tanpa batas 10 detik
    StallSkipRadius       = 1.50,
    StallMinSpeed         = 2.6,
    ClimbIdleGrace        = 0.08,
    ClimbMoveEps          = 0.16,

    -- Mode Akselerasi 1:1 Konsisten & Stabil
    AccelMode             = "Normal (1.0x Exact 1:1)",
    StableTargetSpeed     = 16.0,
    ObstacleStepAssist    = true,

    -- Playback & Tool
    ReplayEngine          = "Relative Surface-Lock",
    AutoEquipTool         = true,
    Loop                  = false,

    -- Rollback (Default: bebas di mana saja, RollGroundOnly opsional ON/OFF)
    RollUnit              = "Points",
    RollRandom            = false,
    RollMin               = 5, -- minimal mundur 5 frame/point
    RollMax               = 250, -- legacy config field; tidak dipakai sebagai batas
    RollGroundOnly        = true,
    RollCooldown          = 0.15,

    -- Visual Jalur 3D Neon (Ultra-Lite Budget)
    ShowPath              = true,
    PathColor             = Color3.fromRGB(255, 45, 85),
    PathThickness         = 0.30,
    MaxPathSegs           = 210,

    -- Mode Kamera Playback
    PlaybackMode          = "Normal",
    SmoothCamDist         = 14.5,
    SmoothCamSmooth       = 5,
    CamAllowManualLook    = true,

    -- Floating Dock
    ShowDock              = true,

    -- Utility
    Fullbright            = false,
    AntiLag               = false,
    CustomMove            = false,
    WalkSpeed             = 16,
    JumpPower             = 50,

    -- Misc
    HDMode                = false,
    Mode4K                = false,
    SkyboxName            = "Default (Original Map)",
    AntiAFK               = false,
}

local ACCEL_MODE_MAP = {
    ["Normal (1.0x)"]                     = "Normal (1.0x Exact 1:1)",
    ["Normal (1.0x Exact 1:1)"]           = "Normal (1.0x Exact 1:1)",
    ["Constant Stable (Konstan Stabil)"]  = "Constant Stable (1:1 Konstan)",
    ["Constant Stable (1:1 Konstan)"]     = "Constant Stable (1:1 Konstan)",
    ["Smart Adaptive (Anti-Lambat)"]      = "Smart Adaptive (1:1 Anti-Stutter)",
    ["Smart Adaptive (1:1 Anti-Stutter)"] = "Smart Adaptive (1:1 Anti-Stutter)",
    ["Smooth Boost (1.35x)"]              = "Smooth Boost (1.20x)",
    ["Smooth Boost (1.20x)"]              = "Smooth Boost (1.20x)",
    ["Custom Constant Speed"]             = "Custom Constant Speed",
}

local FS = {
    can        = type(writefile) == "function" and type(readfile) == "function" and type(listfiles) == "function",
    root       = "ElangHub_File",
    dir        = "ElangHub_File/Routes",
    configPath = "ElangHub_File/config.json",
}
if FS.can then
    pcall(function()
        if type(isfolder) == "function" then
            if not isfolder(FS.root) then makefolder(FS.root) end
            if not isfolder(FS.dir) then makefolder(FS.dir) end
        else
            makefolder(FS.root)
            makefolder(FS.dir)
        end
    end)
end

local ConfigSys = {
    savePending = false,
    saveGen = 0,
}

function ConfigSys.saveNow()
    ConfigSys.savePending = false
    local col = (typeof(CFG.PathColor) == "Color3") and CFG.PathColor or Color3.fromRGB(255, 45, 85)
    local payload = {
        SampleRateHz          = CFG.SampleRateHz,
        AntiEdgeGrip          = CFG.AntiEdgeGrip,
        VelocityFloorLock     = CFG.VelocityFloorLock,
        MicroStepUpRecord     = CFG.MicroStepUpRecord,
        ConstantSpeedWarp     = CFG.ConstantSpeedWarp,
        SkipClimbing          = CFG.SkipClimbing,
        AntiHesitationEnabled = CFG.AntiHesitationEnabled,
        HesitationWindow      = CFG.HesitationWindow,
        StallSkipEnabled      = CFG.StallSkipEnabled,
        AccelMode             = CFG.AccelMode,
        StableTargetSpeed     = CFG.StableTargetSpeed,
        ObstacleStepAssist    = CFG.ObstacleStepAssist,
        ReplayEngine          = CFG.ReplayEngine,
        AutoEquipTool         = CFG.AutoEquipTool,
        Loop                  = CFG.Loop,
        RollUnit              = CFG.RollUnit,
        RollRandom            = CFG.RollRandom,
        RollMin               = CFG.RollMin,
        RollMax               = CFG.RollMax,
        RollGroundOnly        = CFG.RollGroundOnly,
        ShowPath              = CFG.ShowPath,
        PathColor             = { R = math.floor(col.R * 255 + 0.5), G = math.floor(col.G * 255 + 0.5), B = math.floor(col.B * 255 + 0.5) },
        PathThickness         = CFG.PathThickness,
        PlaybackMode          = CFG.PlaybackMode,
        SmoothCamDist         = CFG.SmoothCamDist,
        SmoothCamSmooth       = CFG.SmoothCamSmooth,
        CamAllowManualLook    = CFG.CamAllowManualLook,
        ShowDock              = CFG.ShowDock,
        Fullbright            = CFG.Fullbright,
        AntiLag               = CFG.AntiLag,
        CustomMove            = CFG.CustomMove,
        WalkSpeed             = CFG.WalkSpeed,
        JumpPower             = CFG.JumpPower,
        HDMode                = CFG.HDMode,
        Mode4K                = CFG.Mode4K,
        SkyboxName            = CFG.SkyboxName,
        AntiAFK               = CFG.AntiAFK,
    }
    _env.ElangHubSavedConfig = payload
    if FS.can then
        pcall(writefile, FS.configPath, HttpService:JSONEncode(payload))
    end
end

function ConfigSys.scheduleSave()
    if ConfigSys.savePending then return end
    ConfigSys.savePending = true
    ConfigSys.saveGen += 1
    local gen = ConfigSys.saveGen
    task.delay(0.35, function()
        if ConfigSys.savePending and ConfigSys.saveGen == gen then
            ConfigSys.saveNow()
        end
    end)
end

function ConfigSys.load()
    local data = nil
    if FS.can then
        local ok, raw = pcall(readfile, FS.configPath)
        if ok and type(raw) == "string" and #raw > 2 then
            local ok2, parsed = pcall(HttpService.JSONDecode, HttpService, raw)
            if ok2 and type(parsed) == "table" then
                data = parsed
            end
        end
    end
    if not data and type(_env.ElangHubSavedConfig) == "table" then
        data = _env.ElangHubSavedConfig
    end
    if type(data) ~= "table" then return end

    for k, v in pairs(data) do
        if k == "PathColor" and type(v) == "table" and type(v.R) == "number" then
            CFG.PathColor = Color3.fromRGB(math.clamp(v.R, 0, 255), math.clamp(v.G, 0, 255), math.clamp(v.B, 0, 255))
        elseif k == "AccelMode" and type(v) == "string" then
            CFG.AccelMode = ACCEL_MODE_MAP[v] or "Normal (1.0x Exact 1:1)"
        elseif CFG[k] ~= nil and type(CFG[k]) == type(v) then
            CFG[k] = v
        end
    end
end

ConfigSys.load()
-- Keep rollback settings usable across older saved configs.
CFG.RollUnit = "Points"
CFG.RollRandom = false
CFG.RollMin = 5
CFG.RollMax = 250 -- legacy field retained only for config compatibility; no max is enforced
CFG.RollGroundOnly = true

local VALID_SAMPLE_RATES = { [30] = true, [60] = true, [120] = true }
if not VALID_SAMPLE_RATES[CFG.SampleRateHz] then
    CFG.SampleRateHz = 60
end
CFG.SampleInterval = 1 / CFG.SampleRateHz
if CFG.ReplayEngine ~= "Relative Surface-Lock" and CFG.ReplayEngine ~= "1:1 Exact Replay (Presisi)" then
    CFG.ReplayEngine = "Relative Surface-Lock"
end

local AIRBORNE = {
    [Enum.HumanoidStateType.Jumping]  = true,
    [Enum.HumanoidStateType.Freefall] = true,
    [Enum.HumanoidStateType.Swimming] = true,
}

local StateStrCache = setmetatable({}, { __mode = "k" })
local function getStateStr(st)
    local s = StateStrCache[st]
    if not s then
        s = tostring(st)
        StateStrCache[st] = s
    end
    return s
end

local State = {
    recording = false, playing = false, paused = false, approaching = false,
    loadingRoute = false,
    loop = CFG.Loop,
    uiOpen = true,
    sessionGen = 0,
    approachId = 0,
    approachTargetT = 0,
    approachTargetIdx = 1,
    approachDist = 0,
    completedFlashUntil = 0,
    frames = {},
    rawFrames = {},
    cachedVisualFrames = nil,
    name = "Route_1", saved = {},
    isMerged = false,
    isSaved = false,
    savePersistent = false,
    recordedToolName = nil,
    selectedRoutes = {},
    mergedNames = {},
    mergeJoints = {},
    playT = 0, duration = 0,
    recConn = nil, playConn = nil, stepConn = nil, renderConn = nil, hudConn = nil,
    lastInterpIdx = 1,
    origAutoRotate = true,
    origWalkSpeed = 16,
    origJumpPower = 50,
    lastToggleTick = 0,
    lastUiToggleTick = 0,
    conns = {},
    dockConns = {},
    destroyed = false,
    pendingMergeName = "",
    rollbackBoundaryT = nil, -- timestamp tepat sebelum respawn/checkpoint teleport
}

local ReplayState = {
    targetCF = nil,
    targetCamYaw = nil,
    targetCamPitch = nil,
    targetCamDist = nil,
    targetCamSide = nil,
    lastPos = nil,
    smoothVel = Vector3.zero,
    lastJumpTick = 0,
    wasAir = false,
    lastStateEnum = nil,
    overwroteWalkSpeed = false,
    replayStartTick = 0,
    currentTimeScale = 1.0,
    alignAttachment = nil,
    alignPosition = nil,
    alignOrientation = nil,
    activeTween = nil,
    lastTweenIdx = nil,
    physicsApplied = false,
}

local Rec = {
    vTime = 0, lastRaw = 0, lastKeptCF = nil, lastRawCF = nil,
    anchorCF = nil, stallAnchorCF = nil, stallTimer = 0,
    sameSpotAnchorPos = nil, lastClimbSpotPos = nil,
    isMoving = false, idleTimer = 0, climbIdleTimer = 0,
    lastState = nil, suppressUntil = 0,
    wasIdle = false, lastIdleCF = nil, totalStuds = 0,
    frameCounter = 0,
    latchedEvent = false, lastMoveDir = nil, lastIsAir = false, lastIsClimb = false,
    lastCamLook = nil,
    sampleAccum = 0, lastSavedT = 0,
}

local Anim = {
    controls = nil,
    controlsDisabled = false,
}

local CamCtrl = {
    active = false,
    mode = "None",
    conn = nil,
    inputConns = {},
    cam = nil,
    origType = Enum.CameraType.Custom,
    origFOV = 70,
    yaw = 0,
    pitch = -0.24,
    dist = 14.5,
    side = 0,
    filtYaw = 0,
    filtPitch = -0.24,
    filtDist = 14.5,
    filtSide = 0,
    focusPos = nil,
    focusY = nil,
    targetFollowYaw = 0,
    manualYawOffset = 0,
    manualPitchOffset = 0,
    manualHoldTimer = 0,
    isDragging = false,
    lastTouchPos = nil,
}

local OrigLighting = {
    Brightness = Lighting.Brightness,
    ClockTime = Lighting.ClockTime,
    FogEnd = Lighting.FogEnd,
    GlobalShadows = Lighting.GlobalShadows,
    Ambient = Lighting.Ambient,
    OutdoorAmbient = Lighting.OutdoorAmbient,
    ShadowSoftness = Lighting.ShadowSoftness,
    EnvironmentDiffuseScale = Lighting.EnvironmentDiffuseScale,
    EnvironmentSpecularScale = Lighting.EnvironmentSpecularScale,
    Technology = Lighting.Technology,
}

local originalSky = Lighting:FindFirstChildOfClass("Sky")
local originalSkyClone = originalSky and originalSky:Clone() or nil

local UI = {}
local Core = {}
local PathSys = {
    folder = nil,
    bloom = nil,
    cylinders = {},
    activeCyl = 0,
    genToken = 0,
    drawTask = nil,
    maxPoolSpare = 16,
    resumeRing = nil,
    resumeLine = nil,
    cachedFootOffset = nil,
    cachedFootChar = nil,
}

-- ==========================================
-- 2. FAST CACHED CHARACTER, RAYCAST & SPHERICAL CAMERA HELPERS
-- ==========================================
local CharCache = {
    char = nil,
    hrp = nil,
    hum = nil,
    animator = nil,
    limbParts = {},
    climbStateApplied = nil,
    edgeGripApplied = nil,
    rayParams = RaycastParams.new(),
}
CharCache.rayParams.FilterType = Enum.RaycastFilterType.Exclude
CharCache.rayParams.IgnoreWater = true

local LIMB_NAMES = {
    ["Left Arm"] = true, ["Right Arm"] = true, ["Left Leg"] = true, ["Right Leg"] = true,
    ["LeftUpperArm"] = true, ["LeftLowerArm"] = true, ["LeftHand"] = true,
    ["RightUpperArm"] = true, ["RightLowerArm"] = true, ["RightHand"] = true,
    ["LeftUpperLeg"] = true, ["LeftLowerLeg"] = true, ["LeftFoot"] = true,
    ["RightUpperLeg"] = true, ["RightLowerLeg"] = true, ["RightFoot"] = true,
}

function PathSys.ensureFolder()
    if not PathSys.folder or not PathSys.folder.Parent then
        local existing = workspace:FindFirstChild("ElangHubPath")
        if existing and existing:IsA("Folder") then
            PathSys.folder = existing
        else
            local f = Instance.new("Folder")
            f.Name = "ElangHubPath"
            f.Parent = workspace
            PathSys.folder = f
        end
    end
    return PathSys.folder
end

function PathSys.syncBloom(enabled)
    if enabled then
        if not PathSys.bloom or not PathSys.bloom.Parent then
            local b = Lighting:FindFirstChild("ElangHubNeonBloom")
            if not (b and b:IsA("BloomEffect")) then
                b = Instance.new("BloomEffect")
                b.Name = "ElangHubNeonBloom"
                b.Parent = Lighting
            end
            PathSys.bloom = b
        end
        PathSys.bloom.Enabled = true
        PathSys.bloom.Intensity = 0.45
        PathSys.bloom.Size = 16
        PathSys.bloom.Threshold = 0.88
    else
        if PathSys.bloom and PathSys.bloom.Parent then
            pcall(function() PathSys.bloom:Destroy() end)
        end
        PathSys.bloom = nil
    end
end

PathSys.ensureFolder()

local function formatDockTime(sec)
    sec = math.max(0, sec or 0)
    if sec >= 60 then
        local mins = math.floor(sec / 60)
        local rem = sec - (mins * 60)
        return string.format("%d:%04.1f", mins, rem)
    end
    return string.format("%.1fs", sec)
end

local function normalizeAngleDelta(a, b)
    return math.atan2(math.sin(a - b), math.cos(a - b))
end

local function extractSphericalCam(rootPos, camCF)
    local pivot = rootPos + Vector3.new(0, 1.65, 0)
    local look = camCF.LookVector
    local yaw = math.atan2(-look.X, -look.Z)
    local pitch = math.asin(math.clamp(look.Y, -0.98, 0.98))
    local camRot = CFrame.fromEulerAnglesYXZ(pitch, yaw, 0)
    local localOffset = camRot:VectorToObjectSpace(camCF.Position - pivot)
    local dist = math.clamp(localOffset.Z, 0.4, 65.0)
    local side = math.clamp(localOffset.X, -3.5, 3.5)
    return yaw, pitch, dist, side
end

local function findRootPart(c)
    if not c then return nil end
    return c:FindFirstChild("HumanoidRootPart")
        or c.PrimaryPart
        or c:FindFirstChild("UpperTorso")
        or c:FindFirstChild("Torso")
end

local function refreshCharCache(newChar)
    local c = newChar or LocalPlayer.Character
    local pf = PathSys.ensureFolder()
    CharCache.char = c
    CharCache.climbStateApplied = nil
    CharCache.edgeGripApplied = nil
    PathSys.cachedFootOffset = nil
    PathSys.cachedFootChar = nil
    table.clear(CharCache.limbParts)
    if c then
        CharCache.hrp = findRootPart(c)
        CharCache.hum = c:FindFirstChildOfClass("Humanoid")
        CharCache.animator = CharCache.hum and CharCache.hum:FindFirstChildOfClass("Animator") or nil
        for _, part in ipairs(c:GetChildren()) do
            if part:IsA("BasePart") and LIMB_NAMES[part.Name] then
                CharCache.limbParts[#CharCache.limbParts + 1] = part
            end
        end
        CharCache.rayParams.FilterDescendantsInstances = {c, pf}
    else
        CharCache.hrp = nil
        CharCache.hum = nil
        CharCache.animator = nil
        CharCache.rayParams.FilterDescendantsInstances = {pf}
    end
end

refreshCharCache(LocalPlayer.Character)

local function char()
    if CharCache.char and CharCache.char.Parent then
        return CharCache.char
    end
    local c = LocalPlayer.Character
    if c then refreshCharCache(c) end
    return c
end

local function hrp()
    if CharCache.hrp and CharCache.hrp.Parent then
        return CharCache.hrp
    end
    local c = char()
    CharCache.hrp = findRootPart(c)
    return CharCache.hrp
end

local function hum()
    if CharCache.hum and CharCache.hum.Parent then
        return CharCache.hum
    end
    local c = char()
    CharCache.hum = c and c:FindFirstChildOfClass("Humanoid") or nil
    CharCache.animator = CharCache.hum and CharCache.hum:FindFirstChildOfClass("Animator") or nil
    return CharCache.hum
end

-- Menghitung tinggi kaki aktual avatar saat ini (R6, R15, Scaled/Kecil/Tinggi)
local function getAvatarRootHeightAboveGround()
    local h, m = hrp(), hum()
    if h and m then
        if m.RigType == Enum.HumanoidRigType.R6 then
            return (h.Size.Y * 0.5) + 2.0
        else
            local hh = (m.HipHeight and m.HipHeight > 0.2) and m.HipHeight or 2.0
            return (h.Size.Y * 0.5) + hh
        end
    end
    return 3.0
end

local ZERO_FRICTION_PROPS = PhysicalProperties.new(0.7, 0, 0, 100, 100)

local function applyAntiEdgeGripPhysics(activeSession, forceRefresh)
    local c, h, m = char(), hrp(), hum()
    if not (c and h) then return end
    local enableAntiGrip = (activeSession == true) and (CFG.AntiEdgeGrip == true)

    if forceRefresh or CharCache.edgeGripApplied ~= enableAntiGrip then
        CharCache.edgeGripApplied = enableAntiGrip
        if enableAntiGrip then
            pcall(function()
                h.CustomPhysicalProperties = ZERO_FRICTION_PROPS
            end)
            for i = 1, #CharCache.limbParts do
                local part = CharCache.limbParts[i]
                if part and part.Parent then
                    part.CanCollide = false
                    pcall(function()
                        part.CustomPhysicalProperties = ZERO_FRICTION_PROPS
                    end)
                end
            end
        else
            pcall(function()
                h.CustomPhysicalProperties = nil
            end)
            for i = 1, #CharCache.limbParts do
                local part = CharCache.limbParts[i]
                if part and part.Parent then
                    pcall(function()
                        part.CustomPhysicalProperties = nil
                    end)
                end
            end
        end
    end

    if enableAntiGrip and m then
        local st = m:GetState()
        if st == Enum.HumanoidStateType.Climbing or st == Enum.HumanoidStateType.FallingDown then
            local gHit = workspace:Raycast(h.Position, Vector3.new(0, -3.6, 0), CharCache.rayParams)
            if gHit then
                m:ChangeState(Enum.HumanoidStateType.Running)
            end
        end
    end
end

local function enforceVelocityAndStepAssist(h, m)
    if not (h and m) then return end
    local moveDir = m.MoveDirection
    if moveDir.Magnitude <= 0.08 then return end

    local flatDir = Vector3.new(moveDir.X, 0, moveDir.Z)
    if flatDir.Magnitude <= 0.05 then return end
    flatDir = flatDir.Unit

    local st = m:GetState()
    local isAir = (st == Enum.HumanoidStateType.Jumping or st == Enum.HumanoidStateType.Freefall)

    if CFG.MicroStepUpRecord and not isAir then
        local pos = h.Position
        local ankleRay = workspace:Raycast(pos - Vector3.new(0, 2.15, 0), flatDir * 2.1, CharCache.rayParams)
        if ankleRay then
            local kneeRay = workspace:Raycast(pos - Vector3.new(0, 0.45, 0), flatDir * 2.1, CharCache.rayParams)
            if not kneeRay then
                h.CFrame = h.CFrame + Vector3.new(0, 0.55, 0)
            end
        end
    end

    if CFG.VelocityFloorLock and not isAir then
        local targetWS = math.max(8, m.WalkSpeed or 16)
        local curVel = h.AssemblyLinearVelocity
        local curFlatSpd = math.sqrt(curVel.X * curVel.X + curVel.Z * curVel.Z)
        if curFlatSpd < targetWS * 0.99 then
            local lockedXZ = flatDir * targetWS
            h.AssemblyLinearVelocity = Vector3.new(lockedXZ.X, curVel.Y, lockedXZ.Z)
        end
    end
end

local function applyClimbingStateRule(m, activeSession, forceRefresh)
    if not m then return end
    local disableClimb = (activeSession == true) and (CFG.SkipClimbing == true)
    if forceRefresh or CharCache.climbStateApplied ~= disableClimb then
        CharCache.climbStateApplied = disableClimb
        pcall(function()
            m:SetStateEnabled(Enum.HumanoidStateType.Climbing, not disableClimb)
        end)
    end
    if disableClimb and m:GetState() == Enum.HumanoidStateType.Climbing then
        m:ChangeState(Enum.HumanoidStateType.Running)
    end
    applyAntiEdgeGripPhysics(activeSession, forceRefresh)
end

local function parseStateFlags(stateStr)
    local s = stateStr or ""
    local rawClimb = (string.find(s, "Climbing", 1, true) ~= nil)
    local isClimb = (not CFG.SkipClimbing) and rawClimb
    local isAir = isClimb
        or (string.find(s, "Jumping", 1, true) ~= nil)
        or (string.find(s, "Freefall", 1, true) ~= nil)
        or (string.find(s, "Swimming", 1, true) ~= nil)
    return isAir, isClimb
end

local function enrichFrame(f)
    f.isAir, f.isClimb = parseStateFlags(f.state)
    if f.hSpeed == nil then
        local v = f.vel or Vector3.zero
        f.hSpeed = math.sqrt(v.X * v.X + v.Z * v.Z)
    end
    if f.ws == nil or f.ws <= 0 then
        f.ws = math.max(16, f.hSpeed or 16)
    end
    return f
end

local function computeTotalStuds(frames)
    local total = 0
    if not frames or #frames < 2 then return 0 end
    for i = 2, #frames do
        total += (frames[i].cf.Position - frames[i - 1].cf.Position).Magnitude
    end
    return total
end

local function getMergedPlaceName()
    return tostring(game.PlaceId) .. " - " .. sanitizeDisplayName(CurrentPlaceName)
end

local function trackConn(c)
    if c then
        for i = #State.conns, 1, -1 do
            local old = State.conns[i]
            if not old or not old.Connected then table.remove(State.conns, i) end
        end
        State.conns[#State.conns + 1] = c
    end
    return c
end

local function trackDockConn(c)
    if c then
        for i = #State.dockConns, 1, -1 do
            local old = State.dockConns[i]
            if not old or not old.Connected then table.remove(State.dockConns, i) end
        end
        State.dockConns[#State.dockConns + 1] = c
    end
    return c
end

local function notify(title, content, icon)
    pcall(function()
        WindUI:Notify({
            Title = title,
            Content = content,
            Duration = 3,
            Icon = icon or "bird",
        })
    end)
end

local function cloneSingleFrame(f)
    local isAir, isClimb = parseStateFlags(f.state)
    local v = f.vel or Vector3.zero
    local hSpd = f.hSpeed or math.sqrt(v.X * v.X + v.Z * v.Z)
    local recWs = (f.ws and f.ws > 0) and f.ws or math.max(16, hSpd)
    local cleanState = f.state or "Enum.HumanoidStateType.Running"
    if CFG.SkipClimbing and string.find(cleanState, "Climbing", 1, true) then
        cleanState = "Enum.HumanoidStateType.Running"
    end
    return {
        t = f.t,
        cf = f.cf,
        camYaw = f.camYaw,
        camPitch = f.camPitch,
        camDist = f.camDist,
        camSide = f.camSide,
        vel = v,
        state = cleanState,
        ws = recWs,
        animSpeed = (type(f.animSpeed) == "number" and f.animSpeed == f.animSpeed)
            and math.clamp(f.animSpeed, 0.1, 4.0) or nil,
        isAir = isAir,
        isClimb = isClimb,
        hSpeed = hSpd,
        -- Captured from Humanoid.FloorMaterial at record time. This represents
        -- actual humanoid footing, including invisible/collision-only surfaces.
        grounded = f.grounded,
        floorMaterial = f.floorMaterial,
        -- Root-to-floor offset captured with the recording avatar.
        rootFloorOffset = f.rootFloorOffset
    }
end

local function cloneFrames(list)
    if not list then return {} end
    local out = table.create(#list)
    for i, f in ipairs(list) do
        out[i] = cloneSingleFrame(f)
    end
    return out
end

local function invalidateVisualCache()
    State.cachedVisualFrames = nil
end

-- ==========================================
-- 2B. FILTER SPASIAL 5 STUD, ANTI-ANCANG-ANCANG & STALL PRUNER (TANPA IDLE)
-- ==========================================
local AIRBORNE_TURN_GUARD_SEC = 0.40

local function isNearAirborneTransition(frames, index, windowSec)
    local current = frames[index]
    if not current then return false end

    local t = current.t or 0
    local window = windowSec or AIRBORNE_TURN_GUARD_SEC

    for j = index - 1, 1, -1 do
        local f = frames[j]
        if t - (f.t or t) > window then break end
        if f.isAir then return true end
    end

    for j = index + 1, #frames do
        local f = frames[j]
        if (f.t or t) - t > window then break end
        if f.isAir then return true end
    end

    return current.isAir == true
end

local function pruneOmniDirectionalHesitation(frames)
    local n = #frames
    if not CFG.AntiHesitationEnabled or n < 3 then
        return frames
    end

    local maxWin = math.max(0.15, CFG.HesitationWindow or 1.65)
    local maxFeintDist = math.max(1.0, CFG.HesitationMaxDist or 5.5)
    local result = { frames[1] }
    local i = 2

    while i <= n do
        local anchor = result[#result]
        local curr = frames[i]

        if i < n and not anchor.isAir and not curr.isAir
            and not isNearAirborneTransition(frames, i, AIRBORNE_TURN_GUARD_SEC)
            and not isNearAirborneTransition(frames, i + 1, AIRBORNE_TURN_GUARD_SEC) then
            local p0 = anchor.cf.Position
            local p1 = curr.cf.Position
            local step1 = Vector3.new(p1.X - p0.X, 0, p1.Z - p0.Z)
            local dist1 = step1.Magnitude

            if dist1 > 0.08 and dist1 <= maxFeintDist then
                local bestReversalIdx = nil
                local dir1 = step1.Unit

                for k = i + 1, math.min(n, i + 45) do
                    local cand = frames[k]
                    if cand.isAir
                        or isNearAirborneTransition(frames, k, AIRBORNE_TURN_GUARD_SEC)
                        or (cand.t - anchor.t) > maxWin then
                        break
                    end
                    local pk = cand.cf.Position
                    local stepPush = Vector3.new(pk.X - p1.X, 0, pk.Z - p1.Z)
                    local pushDist = stepPush.Magnitude

                    if pushDist > 0.25 then
                        local dirPush = stepPush.Unit
                        if dir1:Dot(dirPush) < -0.35 and (pk - p0).Magnitude >= dist1 * 0.65 then
                            bestReversalIdx = k
                            break
                        end
                    end
                end

                if bestReversalIdx then
                    i = bestReversalIdx
                    continue
                end
            end
        end

        result[#result + 1] = curr
        i += 1
    end

    return result
end

local function pruneSameSpotLoops(frames)
    local n = #frames
    if not CFG.SameSpotSkipEnabled or n < 4 then
        return frames
    end

    local spotRadius = math.max(1.5, CFG.SameSpotRadius or 5.0)
    local result = { frames[1] }
    local i = 1

    while i < n do
        local anchor = frames[i]
        if isNearAirborneTransition(frames, i, AIRBORNE_TURN_GUARD_SEC) then
            i += 1
            if i <= n then
                result[#result + 1] = frames[i]
            end
            continue
        end
        if anchor.isAir then
            i += 1
            if i <= n then
                result[#result + 1] = frames[i]
            end
            continue
        end

        local anchorPos = anchor.cf.Position
        local j = i + 1
        local maxVerticalGain = 0
        local totalPathAccum = 0
        local prevPos = anchorPos
        local protectedByAir = false

        while j <= n do
            local cand = frames[j]
            if cand.isAir then
                break
            end
            if isNearAirborneTransition(frames, j, AIRBORNE_TURN_GUARD_SEC) then
                protectedByAir = true
                break
            end
            local candPos = cand.cf.Position
            local flatDistFromAnchor = Vector3.new(candPos.X - anchorPos.X, 0, candPos.Z - anchorPos.Z).Magnitude
            local vertGain = math.abs(candPos.Y - anchorPos.Y)
            if vertGain > maxVerticalGain then
                maxVerticalGain = vertGain
            end

            if flatDistFromAnchor <= spotRadius and maxVerticalGain < 1.35 then
                totalPathAccum += (candPos - prevPos).Magnitude
                prevPos = candPos
                j += 1
            else
                break
            end
        end

        local clusterEnd = j - 1
        if not protectedByAir and clusterEnd > i + 1 and j <= n and not frames[j].isAir then
            local exitFrame = frames[j]
            local netDist = Vector3.new(exitFrame.cf.Position.X - anchorPos.X, 0, exitFrame.cf.Position.Z - anchorPos.Z).Magnitude
            if totalPathAccum > netDist * 1.20 or (clusterEnd - i) >= 4 then
                result[#result + 1] = exitFrame
                i = j
                continue
            end
        end

        i += 1
        if i <= n then
            result[#result + 1] = frames[i]
        end
    end

    return result
end

local function pruneAndStitchStalls(sourceFrames, maxStallSec, radiusStuds)
    local n = #sourceFrames
    if n < 3 then
        return cloneFrames(sourceFrames)
    end

    local radius = math.max(0.25, radiusStuds or CFG.StallSkipRadius)
    local minMoveSpd = CFG.StallMinSpeed or 2.6

    local firstCopy = cloneSingleFrame(sourceFrames[1])
    local baseOrigT = firstCopy.t
    firstCopy.t = 0
    local stitched = { firstCopy }
    local lastKeptOrigT = baseOrigT

    local i = 1
    while i < n do
        local anchor = sourceFrames[i]
        if isNearAirborneTransition(sourceFrames, i, AIRBORNE_TURN_GUARD_SEC) then
            i += 1
            if i <= n then
                local nextF = cloneSingleFrame(sourceFrames[i])
                local rawStepDt = math.max(sourceFrames[i].t - lastKeptOrigT, 1 / 240)
                lastKeptOrigT = sourceFrames[i].t
                nextF.t = stitched[#stitched].t + rawStepDt
                stitched[#stitched + 1] = nextF
            end
            continue
        end
        if anchor.isAir then
            i += 1
            if i <= n then
                local nextF = cloneSingleFrame(sourceFrames[i])
                local rawStepDt = math.max(sourceFrames[i].t - lastKeptOrigT, 1 / 240)
                lastKeptOrigT = sourceFrames[i].t
                nextF.t = stitched[#stitched].t + rawStepDt
                stitched[#stitched + 1] = nextF
            end
            continue
        end

        local anchorPos = anchor.cf.Position
        local clusterEnd = i + 1
        local protectedByAir = false

        while clusterEnd <= n do
            local cand = sourceFrames[clusterEnd]
            if cand.isAir then
                break
            end
            if isNearAirborneTransition(sourceFrames, clusterEnd, AIRBORNE_TURN_GUARD_SEC) then
                protectedByAir = true
                break
            end
            local candPos = cand.cf.Position
            local distFromAnchor = (candPos - anchorPos).Magnitude
            local spanDur = math.max(cand.t - anchor.t, 1e-4)
            local avgSpanSpd = distFromAnchor / spanDur

            if distFromAnchor <= radius or (spanDur >= 0.18 and avgSpanSpd < minMoveSpd and distFromAnchor <= radius * 2.0) then
                clusterEnd += 1
            else
                break
            end
        end

        local lastStallIdx = clusterEnd - 1
        if lastStallIdx > i + 1 and not protectedByAir then
            local resumeIdx = math.min(clusterEnd, n)
            if resumeIdx > i then
                local nextF = cloneSingleFrame(sourceFrames[resumeIdx])
                local bridgeDist = (nextF.cf.Position - stitched[#stitched].cf.Position).Magnitude
                local bridgeSpd = math.max(anchor.ws or 16, nextF.ws or 16, 16)
                local bridgeDt = (bridgeDist > 0.02) and math.clamp(bridgeDist / bridgeSpd, 1 / 120, 0.25) or (1 / 120)

                lastKeptOrigT = sourceFrames[resumeIdx].t
                nextF.t = stitched[#stitched].t + bridgeDt
                stitched[#stitched + 1] = nextF
                i = resumeIdx
            else
                i = lastStallIdx
            end
        else
            i += 1
            if i <= n then
                local nextF = cloneSingleFrame(sourceFrames[i])
                local rawStepDt = math.max(sourceFrames[i].t - lastKeptOrigT, 1 / 240)
                lastKeptOrigT = sourceFrames[i].t
                nextF.t = stitched[#stitched].t + rawStepDt
                stitched[#stitched + 1] = nextF
            end
        end
    end

    stitched = pruneOmniDirectionalHesitation(stitched)

    if #stitched >= 2 then
        local out = { stitched[1] }
        out[1].t = 0
        for k = 2, #stitched do
            local prev = out[#out]
            local cur = stitched[k]
            local d = (cur.cf.Position - prev.cf.Position).Magnitude
            local stepDt

            -- Airborne timing must remain tied to the recorded timestamps.
            -- Include both transition edges so takeoff and landing are not retimed.
            if prev.isAir or cur.isAir
                or isNearAirborneTransition(stitched, k - 1, AIRBORNE_TURN_GUARD_SEC)
                or isNearAirborneTransition(stitched, k, AIRBORNE_TURN_GUARD_SEC) then
                stepDt = math.max(cur.t - prev.t, 1 / 240)
            else
                local exactWs = math.max(prev.ws or 16, cur.ws or 16, 16)
                stepDt = (d > 0.02) and math.max(d / exactWs, 1 / 240) or (1 / 240)
            end

            cur.t = prev.t + stepDt
            out[#out + 1] = cur
        end
        return out
    end

    if #stitched < 2 and n >= 2 then
        local a = cloneSingleFrame(sourceFrames[1])
        local b = cloneSingleFrame(sourceFrames[n])
        a.t = 0
        local d = (b.cf.Position - a.cf.Position).Magnitude
        b.t = math.max(d / math.max(a.ws or 16, 16), 0.05)
        return { a, b }
    end

    return stitched
end

local function getVisualFrames()
    if State.cachedVisualFrames and #State.cachedVisualFrames >= 2 then
        return State.cachedVisualFrames
    end
    local base = (State.rawFrames and #State.rawFrames >= 2) and State.rawFrames or State.frames
    if not base or #base < 2 then
        return base
    end
    if State.isMerged and type(State.mergeJoints) == "table" and #State.mergeJoints > 0 then
        State.cachedVisualFrames = base
        return base
    end
    if (CFG.StallSkipEnabled or CFG.AntiHesitationEnabled) and #base >= 3 then
        State.cachedVisualFrames = pruneAndStitchStalls(base, CFG.StallSkipMaxSec, CFG.StallSkipRadius)
    else
        State.cachedVisualFrames = base
    end
    return State.cachedVisualFrames
end

-- ==========================================
-- 2C. CENTRIPETAL CATMULL-ROM SPLINE (C1 CONTINUOUS SMOOTHING)
-- ==========================================
local function evalCatmullRomCentripetal(p0, p1, p2, p3, u)
    local d01 = (p1 - p0).Magnitude
    local d12 = (p2 - p1).Magnitude
    local d23 = (p3 - p2).Magnitude

    if d12 < 1e-4 then return p1 end

    local t0 = 0
    local t1 = t0 + math.max(math.sqrt(d01), 1e-3)
    local t2 = t1 + math.max(math.sqrt(d12), 1e-3)
    local t3 = t2 + math.max(math.sqrt(d23), 1e-3)

    local t = t1 + (t2 - t1) * u

    local A1 = p0 * ((t1 - t) / (t1 - t0)) + p1 * ((t - t0) / (t1 - t0))
    local A2 = p1 * ((t2 - t) / (t2 - t1)) + p2 * ((t - t1) / (t2 - t1))
    local A3 = p2 * ((t3 - t) / (t3 - t2)) + p3 * ((t - t2) / (t3 - t2))

    local B1 = A1 * ((t2 - t) / (t2 - t0)) + A2 * ((t - t0) / (t2 - t0))
    local B2 = A2 * ((t3 - t) / (t3 - t1)) + A3 * ((t - t1) / (t3 - t1))

    return B1 * ((t2 - t) / (t2 - t1)) + B2 * ((t - t1) / (t2 - t1))
end

-- ==========================================
-- 3. UTILITY BOOSTERS (FULLBRIGHT & ULTRA ANTI-LAG)
-- ==========================================
local fbConn = nil
local function setFullbright(enabled)
    if enabled == CFG.Fullbright and (enabled == (fbConn ~= nil)) then
        return
    end
    CFG.Fullbright = enabled
    if enabled then
        OrigLighting.Brightness = Lighting.Brightness
        OrigLighting.ClockTime = Lighting.ClockTime
        OrigLighting.FogEnd = Lighting.FogEnd
        OrigLighting.GlobalShadows = Lighting.GlobalShadows
        OrigLighting.Ambient = Lighting.Ambient
        OrigLighting.OutdoorAmbient = Lighting.OutdoorAmbient

        Lighting.Brightness = 2
        Lighting.ClockTime = 14
        Lighting.FogEnd = 100000
        Lighting.GlobalShadows = false
        Lighting.Ambient = Color3.fromRGB(190, 190, 190)
        Lighting.OutdoorAmbient = Color3.fromRGB(190, 190, 190)

        if fbConn then fbConn:Disconnect() end
        fbConn = Lighting.LightingChanged:Connect(function()
            if CFG.Fullbright then
                Lighting.Brightness = 2
                Lighting.ClockTime = 14
                Lighting.FogEnd = 100000
                Lighting.GlobalShadows = false
            end
        end)
    else
        if fbConn then
            fbConn:Disconnect()
            fbConn = nil
        end
        Lighting.Brightness = OrigLighting.Brightness
        Lighting.ClockTime = OrigLighting.ClockTime
        Lighting.FogEnd = OrigLighting.FogEnd
        Lighting.GlobalShadows = OrigLighting.GlobalShadows
        Lighting.Ambient = OrigLighting.Ambient
        Lighting.OutdoorAmbient = OrigLighting.OutdoorAmbient
    end
end

local antiLagToken = 0
local function applyAntiLag(enabled)
    CFG.AntiLag = enabled
    antiLagToken += 1
    local myToken = antiLagToken
    local pf = PathSys.ensureFolder()

    if enabled then
        pcall(function()
            settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
        end)
        Lighting.GlobalShadows = false
        for _, eff in ipairs(Lighting:GetChildren()) do
            if eff:IsA("BlurEffect") or eff:IsA("DepthOfFieldEffect") or eff:IsA("SunRaysEffect") or eff:IsA("Atmosphere") then
                eff.Enabled = false
            end
        end
        task.spawn(function()
            local all = workspace:GetDescendants()
            for i = 1, #all do
                if antiLagToken ~= myToken or not CFG.AntiLag or State.destroyed then return end
                local v = all[i]
                if v:IsA("BasePart") and not v:IsDescendantOf(pf) then
                    v.CastShadow = false
                    if v.Material ~= Enum.Material.Neon then
                        v.Material = Enum.Material.SmoothPlastic
                    end
                elseif v:IsA("ParticleEmitter") or v:IsA("Trail") or v:IsA("Smoke") or v:IsA("Fire") or v:IsA("Sparkles") then
                    v.Enabled = false
                elseif v:IsA("Decal") or v:IsA("Texture") then
                    v.Transparency = 1
                end
                if i % 600 == 0 then
                    task.wait()
                end
            end
        end)
    else
        pcall(function()
            settings().Rendering.QualityLevel = Enum.QualityLevel.Automatic
        end)
        if not CFG.Fullbright then
            Lighting.GlobalShadows = OrigLighting.GlobalShadows
        end
    end
end

-- ==========================================
-- 3B. MISC ENGINE (10 SKYBOX PRESETS, HD/4K GRAPHICS ENHANCER, ANTI-AFK)
-- ==========================================
local SkyboxList = {
    { Name = "Default (Original Map)", Data = nil },
    {
        Name = "1. Clear Realistic Sky",
        Data = {
            Bk = "rbxassetid://6444884337", Dn = "rbxassetid://6444884785",
            Ft = "rbxassetid://6444884337", Lf = "rbxassetid://6444884337",
            Rt = "rbxassetid://6444884337", Up = "rbxassetid://6412503613"
        }
    },
    {
        Name = "2. Aesthetic Sunset",
        Data = {
            Bk = "rbxassetid://600830446", Dn = "rbxassetid://600831635",
            Ft = "rbxassetid://600832720", Lf = "rbxassetid://600886090",
            Rt = "rbxassetid://600833862", Up = "rbxassetid://600835177"
        }
    },
    {
        Name = "3. Night Galaxy",
        Data = {
            Bk = "rbxassetid://159454299", Dn = "rbxassetid://159454296",
            Ft = "rbxassetid://159454293", Lf = "rbxassetid://159454286",
            Rt = "rbxassetid://159454300", Up = "rbxassetid://159454288"
        }
    },
    {
        Name = "4. Purple Nebula",
        Data = {
            Bk = "rbxassetid://2670643994", Dn = "rbxassetid://2670643365",
            Ft = "rbxassetid://2670643214", Lf = "rbxassetid://2670643070",
            Rt = "rbxassetid://2670644173", Up = "rbxassetid://2670644331"
        }
    },
    {
        Name = "5. Pink Anime Clouds",
        Data = {
            Bk = "rbxassetid://271042516", Dn = "rbxassetid://271077243",
            Ft = "rbxassetid://271042556", Lf = "rbxassetid://271042310",
            Rt = "rbxassetid://271042467", Up = "rbxassetid://271077958"
        }
    },
    {
        Name = "6. Aurora Borealis",
        Data = {
            Bk = "rbxassetid://149397692", Dn = "rbxassetid://149397686",
            Ft = "rbxassetid://149397697", Lf = "rbxassetid://149397684",
            Rt = "rbxassetid://149397688", Up = "rbxassetid://149397702"
        }
    },
    {
        Name = "7. Golden Morning",
        Data = {
            Bk = "rbxassetid://401664839", Dn = "rbxassetid://401664862",
            Ft = "rbxassetid://401664960", Lf = "rbxassetid://401664881",
            Rt = "rbxassetid://401664901", Up = "rbxassetid://401664936"
        }
    },
    {
        Name = "8. Dark Midnight",
        Data = {
            Bk = "rbxassetid://12064107", Dn = "rbxassetid://12064152",
            Ft = "rbxassetid://12064121", Lf = "rbxassetid://12064115",
            Rt = "rbxassetid://12064131", Up = "rbxassetid://12063984"
        }
    },
    {
        Name = "9. Deep Space Void",
        Data = {
            Bk = "rbxassetid://168387023", Dn = "rbxassetid://168387089",
            Ft = "rbxassetid://168387054", Lf = "rbxassetid://168387124",
            Rt = "rbxassetid://168386996", Up = "rbxassetid://168387158"
        }
    },
    {
        Name = "10. Cloudy Horizon",
        Data = {
            Bk = "rbxassetid://570557514", Dn = "rbxassetid://570557775",
            Ft = "rbxassetid://570557559", Lf = "rbxassetid://570557620",
            Rt = "rbxassetid://570557672", Up = "rbxassetid://570557727"
        }
    }
}

local SkyboxNames = {}
local SkyboxByName = {}
for idx, item in ipairs(SkyboxList) do
    SkyboxNames[idx] = item.Name
    SkyboxByName[item.Name] = item
end

local function applySkyboxByName(skyName)
    local preset = SkyboxByName[skyName] or SkyboxList[1]
    CFG.SkyboxName = preset.Name

    for _, obj in ipairs(Lighting:GetChildren()) do
        if obj:IsA("Sky") then
            obj:Destroy()
        end
    end

    if preset.Data then
        local sky = Instance.new("Sky")
        sky.Name = "ElangHub_Sky"
        sky.SkyboxBk = preset.Data.Bk
        sky.SkyboxDn = preset.Data.Dn
        sky.SkyboxFt = preset.Data.Ft
        sky.SkyboxLf = preset.Data.Lf
        sky.SkyboxRt = preset.Data.Rt
        sky.SkyboxUp = preset.Data.Up
        sky.Parent = Lighting
    elseif originalSkyClone then
        originalSkyClone:Clone().Parent = Lighting
    end

    if UI.MiscSkyParagraph then
        pcall(function()
            UI.MiscSkyParagraph:SetTitle("Skybox Aktif: " .. preset.Name)
            UI.MiscSkyParagraph:SetDesc(preset.Data and "Custom Skybox preset terpasang" or "Menggunakan Skybox bawaan map")
        end)
    end
end

local function clearCustomGraphics()
    for _, name in ipairs({"Elang_Bloom", "Elang_CC", "Elang_SunRays", "Elang_DoF", "Elang_Atmo"}) do
        local eff = Lighting:FindFirstChild(name)
        if eff then eff:Destroy() end
    end
end

local function setLightingTechnology(tech)
    pcall(function()
        if type(sethiddenproperty) == "function" then
            sethiddenproperty(Lighting, "Technology", tech)
        else
            Lighting.Technology = tech
        end
    end)
end

local function restoreDefaultGraphics()
    clearCustomGraphics()
    Lighting.GlobalShadows = OrigLighting.GlobalShadows
    Lighting.ShadowSoftness = OrigLighting.ShadowSoftness
    Lighting.EnvironmentDiffuseScale = OrigLighting.EnvironmentDiffuseScale
    Lighting.EnvironmentSpecularScale = OrigLighting.EnvironmentSpecularScale
    Lighting.Brightness = OrigLighting.Brightness
    setLightingTechnology(OrigLighting.Technology)
    pcall(function()
        settings().Rendering.QualityLevel = Enum.QualityLevel.Automatic
    end)
end

local function setHDMode(state)
    CFG.HDMode = state
    if not state then
        if not CFG.Mode4K then
            restoreDefaultGraphics()
        end
        return
    end

    clearCustomGraphics()
    Lighting.GlobalShadows = true
    Lighting.ShadowSoftness = 0.25
    Lighting.EnvironmentDiffuseScale = 0.65
    Lighting.EnvironmentSpecularScale = 0.65
    Lighting.Brightness = 2.2
    setLightingTechnology(Enum.Technology.ShadowMap)

    pcall(function()
        settings().Rendering.QualityLevel = Enum.QualityLevel.Level16
    end)

    local bloom = Instance.new("BloomEffect")
    bloom.Name = "Elang_Bloom"
    bloom.Intensity = 0.35
    bloom.Size = 24
    bloom.Threshold = 1.15
    bloom.Parent = Lighting

    local cc = Instance.new("ColorCorrectionEffect")
    cc.Name = "Elang_CC"
    cc.Saturation = 0.12
    cc.Contrast = 0.08
    cc.Parent = Lighting

    local sunRays = Instance.new("SunRaysEffect")
    sunRays.Name = "Elang_SunRays"
    sunRays.Intensity = 0.07
    sunRays.Spread = 0.6
    sunRays.Parent = Lighting
end

local function set4KMode(state)
    CFG.Mode4K = state
    if not state then
        if not CFG.HDMode then
            restoreDefaultGraphics()
        end
        return
    end

    clearCustomGraphics()
    Lighting.GlobalShadows = true
    Lighting.ShadowSoftness = 0.1
    Lighting.EnvironmentDiffuseScale = 1
    Lighting.EnvironmentSpecularScale = 1
    Lighting.Brightness = 2.5
    setLightingTechnology(Enum.Technology.Future)

    pcall(function()
        settings().Rendering.QualityLevel = Enum.QualityLevel.Level21
    end)

    local bloom = Instance.new("BloomEffect")
    bloom.Name = "Elang_Bloom"
    bloom.Intensity = 0.6
    bloom.Size = 32
    bloom.Threshold = 1.05
    bloom.Parent = Lighting

    local cc = Instance.new("ColorCorrectionEffect")
    cc.Name = "Elang_CC"
    cc.Saturation = 0.2
    cc.Contrast = 0.15
    cc.Brightness = 0.02
    cc.Parent = Lighting

    local sunRays = Instance.new("SunRaysEffect")
    sunRays.Name = "Elang_SunRays"
    sunRays.Intensity = 0.14
    sunRays.Spread = 0.75
    sunRays.Parent = Lighting

    local dof = Instance.new("DepthOfFieldEffect")
    dof.Name = "Elang_DoF"
    dof.FarIntensity = 0.12
    dof.FocusDistance = 60
    dof.InFocusRadius = 50
    dof.NearIntensity = 0
    dof.Parent = Lighting

    local atmo = Instance.new("Atmosphere")
    atmo.Name = "Elang_Atmo"
    atmo.Density = 0.25
    atmo.Offset = 0.25
    atmo.Glare = 0.2
    atmo.Haze = 1.2
    atmo.Parent = Lighting
end

local idledConnection = nil
local antiAfkToken = 0
local function setAntiAFK(state)
    CFG.AntiAFK = state
    antiAfkToken += 1
    local myToken = antiAfkToken

    if idledConnection then
        idledConnection:Disconnect()
        idledConnection = nil
    end

    if state then
        idledConnection = LocalPlayer.Idled:Connect(function()
            pcall(function()
                VirtualUser:CaptureController()
                VirtualUser:ClickButton2(Vector2.new())
            end)
        end)

        task.spawn(function()
            while CFG.AntiAFK and antiAfkToken == myToken and not State.destroyed do
                task.wait(1080)
                if not (CFG.AntiAFK and antiAfkToken == myToken and not State.destroyed) then
                    break
                end
                pcall(function()
                    VirtualUser:CaptureController()
                    VirtualUser:ClickButton2(Vector2.new())
                end)
            end
        end)
    end
end

-- ==========================================
-- 4. ANIMASI BAWAAN AVATAR (TANPA LOCK KE RECORDAN)
-- ==========================================
local function ensureAnimateActive()
    local c = char()
    if not c then return end
    local an = c:FindFirstChild("Animate")
    if an and an:IsA("LocalScript") and an.Disabled then
        pcall(function() an.Disabled = false end)
    end
end

-- Record the current Avatar's locomotion playback multiplier only.
-- AnimationId is deliberately never stored; playback keeps the current Avatar's Animate set.
local function getRecordedLocomotionAnimSpeed(m, state, flatSpeed)
    if not m or flatSpeed < 1.2 then return nil end
    if state ~= Enum.HumanoidStateType.Running
        and state ~= Enum.HumanoidStateType.RunningNoPhysics then
        return nil
    end

    local animator = CharCache.animator or m:FindFirstChildOfClass("Animator")
    if not animator then return nil end
    CharCache.animator = animator

    local bestTrack = nil
    local bestWeight = 0.08
    for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
        if track.IsPlaying and track.Priority == Enum.AnimationPriority.Core then
            local weight = track.WeightCurrent or 0
            if weight > bestWeight then
                bestWeight = weight
                bestTrack = track
            end
        end
    end

    if bestTrack then
        local speed = bestTrack.Speed
        if type(speed) == "number" and speed == speed then
            return math.clamp(math.abs(speed), 0.1, 4.0)
        end
    end
    return nil
end

local function syncAvatarLocomotionAnim(m, f, flatMove, actualFlatSpeed, allowClimb, stateStr)
    if not m then return end
    ensureAnimateActive()

    if allowClimb then
        if ReplayState.lastStateEnum ~= Enum.HumanoidStateType.Climbing then
            ReplayState.lastStateEnum = Enum.HumanoidStateType.Climbing
            m:ChangeState(Enum.HumanoidStateType.Climbing)
        end
        m:Move(Vector3.new(0, 1, 0), false)
    elseif f.isAir then
        local isJump = (string.find(stateStr, "Jumping", 1, true) ~= nil) or (f.vel and f.vel.Y > 4.0 and not ReplayState.wasAir)
        local nextAir = isJump and Enum.HumanoidStateType.Jumping or Enum.HumanoidStateType.Freefall
        if ReplayState.lastStateEnum ~= nextAir then
            ReplayState.lastStateEnum = nextAir
            m:ChangeState(nextAir)
        end
        if flatMove.Magnitude > 0.05 then
            m:Move(flatMove.Unit, false)
        else
            m:Move(Vector3.zero, false)
        end
    else
        if ReplayState.lastStateEnum ~= Enum.HumanoidStateType.Running then
            ReplayState.lastStateEnum = Enum.HumanoidStateType.Running
            m:ChangeState(Enum.HumanoidStateType.Running)
        end
        if flatMove.Magnitude > 0.05 then
            m:Move(flatMove.Unit, false)
        else
            m:Move(Vector3.zero, false)
        end
    end

    -- Sinkronkan multiplier locomotion yang direkam, tanpa mengunci AnimationId.
    -- Jump/Fall/Climb/Swim dibiarkan sepenuhnya memakai kecepatan native Avatar.
    if not f.isAir and not allowClimb and flatMove.Magnitude > 0.8 then
        local an = CharCache.animator or m:FindFirstChildOfClass("Animator")
        if an then
            CharCache.animator = an
            -- Route lama yang belum menyimpan animSpeed dibiarkan memakai
            -- kecepatan native Animate; jangan dipaksa ke multiplier default.
            if type(f.animSpeed) == "number" then
                local targetAnimSpeed = math.clamp(f.animSpeed, 0.1, 4.0)

                local bestTrack = nil
                local bestWeight = 0.08
                for _, tr in ipairs(an:GetPlayingAnimationTracks()) do
                    if tr.IsPlaying and tr.Priority == Enum.AnimationPriority.Core then
                        local weight = tr.WeightCurrent or 0
                        if weight > bestWeight then
                            bestWeight = weight
                            bestTrack = tr
                        end
                    end
                end

                if bestTrack and math.abs(bestTrack.Speed - targetAnimSpeed) > 0.04 then
                    pcall(function() bestTrack:AdjustSpeed(targetAnimSpeed) end)
                end
            end
        end
    end
end

-- ==========================================
-- 5. REPLAY STATE, UNSIT, COIL/TOOL & STRICT 1:1 WALKSPEED INJECTION
-- ==========================================
local function getEquippedTool()
    local c = char()
    if not c then return nil end
    return c:FindFirstChildOfClass("Tool")
end

local function getEquippedToolName()
    local tool = getEquippedTool()
    return tool and tool.Name or nil
end

local function getRecordedTargetWalkSpeed(targetFrame)
    if CFG.CustomMove then
        return math.clamp(CFG.WalkSpeed or 16, 8, 140)
    end

    local recordedWS = 16
    if targetFrame then
        if targetFrame.ws and targetFrame.ws > 4 then
            recordedWS = targetFrame.ws
        elseif targetFrame.hSpeed and targetFrame.hSpeed > 4 then
            recordedWS = targetFrame.hSpeed
        end
    end

    local scale = 1.0
    if CFG.AccelMode == "Smooth Boost (1.20x)" then
        scale = 1.20
    elseif CFG.AccelMode == "Custom Constant Speed" then
        local customSpd = math.max(CFG.StableTargetSpeed or 16.0, 10.0)
        if recordedWS > 0.8 then
            scale = math.clamp(customSpd / recordedWS, 0.75, 2.2)
        end
    end
    return math.clamp(recordedWS * scale, 10, 140)
end

local function injectRecordedSpeedAndTool(targetFrame)
    local c, m = char(), hum()
    if not (c and m) then return 16 end

    if CFG.CustomMove then
        m.WalkSpeed = CFG.WalkSpeed
        m.UseJumpPower = true
        m.JumpPower = CFG.JumpPower
        ReplayState.overwroteWalkSpeed = false
        return CFG.WalkSpeed
    end

    local targetWS = getRecordedTargetWalkSpeed(targetFrame)
    local heldTool = c:FindFirstChildOfClass("Tool")
    if not heldTool and CFG.AutoEquipTool and State.recordedToolName and State.recordedToolName ~= "" then
        Core.equipRecordedTool()
    end

    m.WalkSpeed = targetWS
    ReplayState.overwroteWalkSpeed = true
    return targetWS
end

function Core.updateToolStatusUI()
    if not UI.ToolStatusParagraph then return end
    local toolLabel = State.recordedToolName and ("Tool Tercatat: " .. State.recordedToolName) or "Tool Tercatat: Tidak ada (Kosong)"
    local modeLabel = CFG.AutoEquipTool and "Auto-Equip: Aktif" or "Auto-Equip: Nonaktif"
    pcall(function()
        UI.ToolStatusParagraph:SetTitle(toolLabel)
        UI.ToolStatusParagraph:SetDesc(modeLabel .. " • Menggunakan animasi bawaan avatar saat playback")
    end)
end

function Core.equipRecordedTool()
    if not CFG.AutoEquipTool then return false end
    local toolName = State.recordedToolName
    if not toolName or toolName == "" then return false end

    local c, m = char(), hum()
    if not (c and m) then return false end

    local alreadyEquipped = c:FindFirstChild(toolName)
    if alreadyEquipped and alreadyEquipped:IsA("Tool") then
        return true
    end

    local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
    local targetTool = backpack and backpack:FindFirstChild(toolName)
    if not targetTool and backpack then
        for _, item in ipairs(backpack:GetChildren()) do
            if item:IsA("Tool") and item.Name == toolName then
                targetTool = item
                break
            end
        end
    end

    if targetTool and targetTool:IsA("Tool") then
        pcall(function() m:EquipTool(targetTool) end)
        return true
    end
    return false
end

local function isAirborneNow()
    local m = hum()
    if not m then return false end
    local s = m:GetState()
    return s == Enum.HumanoidStateType.Jumping or s == Enum.HumanoidStateType.Freefall
end

local function unsitCharacter()
    local c, m = char(), hum()
    if m and m.Sit then
        m.Sit = false
    end
    if c then
        for _, inst in ipairs(c:GetDescendants()) do
            if inst:IsA("Weld") and inst.Name == "SeatWeld" then
                pcall(function() inst:Destroy() end)
            end
        end
    end
end

local function cleanupPhysicsReplayObjects()
    if ReplayState.activeTween then
        pcall(function() ReplayState.activeTween:Cancel() end)
        ReplayState.activeTween = nil
    end
    ReplayState.lastTweenIdx = nil
    if ReplayState.alignPosition then
        pcall(function() ReplayState.alignPosition:Destroy() end)
        ReplayState.alignPosition = nil
    end
    if ReplayState.alignOrientation then
        pcall(function() ReplayState.alignOrientation:Destroy() end)
        ReplayState.alignOrientation = nil
    end
    if ReplayState.alignAttachment then
        pcall(function() ReplayState.alignAttachment:Destroy() end)
        ReplayState.alignAttachment = nil
    end
end

local function setupPhysicsConstraintReplay(h, initialCF, isRigid)
    cleanupPhysicsReplayObjects()
    if not (h and h.Parent) then return end

    h.AssemblyLinearVelocity = Vector3.zero
    h.AssemblyAngularVelocity = Vector3.zero

    local att = Instance.new("Attachment")
    att.Name = "ElangHub_ReplayAttachment"
    att.Parent = h

    local ap = Instance.new("AlignPosition")
    ap.Name = "ElangHub_AlignPosition"
    ap.Mode = Enum.PositionAlignmentMode.OneAttachment
    ap.Attachment0 = att
    ap.ApplyAtCenterOfMass = true
    ap.RigidityEnabled = (isRigid == true)
    ap.MaxForce = isRigid and math.huge or 1e7
    ap.MaxVelocity = math.huge
    ap.Responsiveness = 200
    ap.Position = initialCF.Position
    ap.Parent = h

    local ao = Instance.new("AlignOrientation")
    ao.Name = "ElangHub_AlignOrientation"
    ao.Mode = Enum.OrientationAlignmentMode.OneAttachment
    ao.Attachment0 = att
    ao.RigidityEnabled = (isRigid == true)
    ao.MaxTorque = isRigid and math.huge or 1e7
    ao.MaxAngularVelocity = math.huge
    ao.Responsiveness = 200
    ao.CFrame = initialCF
    ao.Parent = h

    ReplayState.alignAttachment = att
    ReplayState.alignPosition = ap
    ReplayState.alignOrientation = ao
end

local function cleanupReplayState()
    ensureAnimateActive()
    cleanupPhysicsReplayObjects()
    ReplayState.targetCF = nil
    ReplayState.targetCamYaw = nil
    ReplayState.targetCamPitch = nil
    ReplayState.targetCamDist = nil
    ReplayState.targetCamSide = nil
    ReplayState.lastPos = nil
    ReplayState.smoothVel = Vector3.zero
    ReplayState.lastJumpTick = 0
    ReplayState.wasAir = false
    ReplayState.lastStateEnum = nil
    ReplayState.currentTimeScale = 1.0
    ReplayState.physicsApplied = false
end

local function isPhysicsConstraintEngine(engine)
    return engine == "Physics Constraint (AlignPosition)" or engine == "2. Physics Constraint (Rigid Align 100%)"
end

local function setReplayPhysics(active, initialFrame)
    local c, h, m = char(), hrp(), hum()
    if active then
        cleanupPhysicsReplayObjects()
        unsitCharacter()
        applyClimbingStateRule(m, true, true)
        if h then h.Anchored = false end
        -- Animasi bawaan avatar selalu aktif di semua engine
        ensureAnimateActive()
        local engine = CFG.ReplayEngine
        if m then
            if not ReplayState.physicsApplied then
                State.origAutoRotate = m.AutoRotate
            end
            if not ReplayState.overwroteWalkSpeed and not (c and c:FindFirstChildOfClass("Tool")) then
                State.origWalkSpeed = m.WalkSpeed
                State.origJumpPower = m.JumpPower
            end
            m.PlatformStand = false
            m.AutoRotate = (engine == "Natural Humanoid (Anti-Cheat Fallback)" or engine == "Velocity PD Controller (Anti-Cheat)")
        end
        ReplayState.physicsApplied = true
        if initialFrame and h and isPhysicsConstraintEngine(engine) then
            h.CFrame = initialFrame.cf
            setupPhysicsConstraintReplay(h, initialFrame.cf, engine == "2. Physics Constraint (Rigid Align 100%)")
        end
        if initialFrame then
            local initialCF = initialFrame.cf
            ReplayState.targetCF = initialCF
            ReplayState.targetCamYaw = initialFrame.camYaw
            ReplayState.targetCamPitch = initialFrame.camPitch
            ReplayState.targetCamDist = initialFrame.camDist
            ReplayState.targetCamSide = initialFrame.camSide
            ReplayState.lastPos = h and h.Position or initialCF.Position
            ReplayState.smoothVel = h and h.AssemblyLinearVelocity or Vector3.zero
            ReplayState.replayStartTick = os.clock()
            ReplayState.currentTimeScale = 1.0
        end
    else
        local wasApplied = ReplayState.physicsApplied
        cleanupReplayState()
        applyClimbingStateRule(m, false, true)
        if h then
            h.Anchored = false
            h.AssemblyAngularVelocity = Vector3.zero
        end
        if m then
            m.PlatformStand = false
            if wasApplied then
                m.AutoRotate = State.origAutoRotate
            end
            m:Move(Vector3.zero, false)
            local heldTool = c and c:FindFirstChildOfClass("Tool")
            if CFG.CustomMove then
                m.WalkSpeed = CFG.WalkSpeed
                m.UseJumpPower = true
                m.JumpPower = CFG.JumpPower
                ReplayState.overwroteWalkSpeed = false
            elseif not heldTool and wasApplied then
                m.WalkSpeed = State.origWalkSpeed or 16
                ReplayState.overwroteWalkSpeed = false
            end
            if not isAirborneNow() then
                m:ChangeState(Enum.HumanoidStateType.Running)
            end
        end
    end
end

local function rayDown(pos, dist, params)
    return workspace:Raycast(pos, Vector3.new(0, -dist, 0), params or CharCache.rayParams)
end

local function r3(n) return math.floor(n * 1000 + 0.5) / 1000 end

local function getGroundSupportInfo(framePos)
    if not framePos then return nil, 0, nil end

    local root = hrp()
    local humanoid = hum()
    local rootHalfY = (root and root.Size and root.Size.Y * 0.5) or 1
    local hipHeight = (humanoid and humanoid.HipHeight) or 2
    local expectedRootFloor = math.max(1.5, hipHeight + rootHalfY)
    local castUp = 2.5
    local castDown = math.max(24, expectedRootFloor + 14)
    local radius = math.clamp((root and root.Size and root.Size.X or 2) * 0.30, 0.22, 0.72)

    -- Probe center and the surrounding footprint. A center hit by itself is
    -- not enough: it can be a tiny ledge contact at the edge of an obstacle.
    local offsets = {
        Vector3.zero,
        Vector3.new(radius, 0, 0), Vector3.new(-radius, 0, 0),
        Vector3.new(0, 0, radius), Vector3.new(0, 0, -radius),
        Vector3.new(radius * 0.7, 0, radius * 0.7),
        Vector3.new(-radius * 0.7, 0, radius * 0.7),
        Vector3.new(radius * 0.7, 0, -radius * 0.7),
        Vector3.new(-radius * 0.7, 0, -radius * 0.7),
    }

    local baseExcluded = {}
    if CharCache.rayParams and CharCache.rayParams.FilterDescendantsInstances then
        for _, inst in ipairs(CharCache.rayParams.FilterDescendantsInstances) do
            baseExcluded[#baseExcluded + 1] = inst
        end
    end

    local supportCounts = {}
    local centerPart = nil
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.IgnoreWater = true
    params.RespectCanCollide = true

    for i = 1, #offsets do
        local excluded = table.clone(baseExcluded)
        params.FilterDescendantsInstances = excluded
        local origin = framePos + offsets[i] + Vector3.new(0, castUp, 0)

        for _ = 1, 8 do
            local hit = workspace:Raycast(origin, Vector3.new(0, -castDown, 0), params)
            if not hit then break end

            local instance = hit.Instance
            local solid = instance == workspace.Terrain
                or (instance and instance:IsA("BasePart") and instance.CanCollide)
            local rootToFloor = framePos.Y - hit.Position.Y
            local walkableSurface = hit.Normal.Y >= 0.55
            local validHeight = rootToFloor >= 0.15
                and rootToFloor <= expectedRootFloor + 3.5

            if solid and walkableSurface and validHeight then
                supportCounts[instance] = (supportCounts[instance] or 0) + 1
                if i == 1 then centerPart = instance end
                break
            end

            -- Skip non-walkable geometry and continue looking for a floor below.
            if instance then
                excluded[#excluded + 1] = instance
                params.FilterDescendantsInstances = excluded
            else
                break
            end
        end
    end

    local dominantPart, dominantCount = nil, 0
    for instance, count in pairs(supportCounts) do
        if count > dominantCount then
            dominantPart, dominantCount = instance, count
        end
    end

    -- Require the center plus at least two neighboring probes on the same
    -- collision surface. This rejects single-point edge catches while still
    -- allowing invisible parts and collision geometry wider than the visuals.
    local safeFootprint = centerPart ~= nil
        and dominantPart == centerPart
        and dominantCount >= 3

    return dominantPart, dominantCount, centerPart, safeFootprint
end

local function isGroundedFrame(f)
    if not f or not f.cf then return false, nil, 0 end
    enrichFrame(f)
    if f.isAir or f.isClimb then return false, nil, 0 end
    if f.vel and math.abs(f.vel.Y) > 12 then return false, nil, 0 end

    local supportPart, supportCount, _, safeFootprint =
        getGroundSupportInfo(f.cf.Position)

    return safeFootprint == true, supportPart, supportCount
end

local function horizontalDistance(a, b)
    local dx = a.X - b.X
    local dz = a.Z - b.Z
    return math.sqrt(dx * dx + dz * dz)
end

function Core.teleportToFrame(targetType)
    if #State.frames < 1 then return end
    if State.playing then Core.stopPlayback() end
    if State.recording then Core.stopRecording() end

    local c, h, m = char(), hrp(), hum()
    if not (c and h) then return end

    unsitCharacter()
    local idx = (targetType == "End") and #State.frames or 1
    local frame = State.frames[idx]
    if not frame then return end

    State.lastInterpIdx = idx
    State.playT = frame.t or 0

    cleanupReplayState()
    h.Anchored = false
    h.AssemblyLinearVelocity = Vector3.zero
    h.AssemblyAngularVelocity = Vector3.zero
    h.CFrame = frame.cf
    if m then
        m.PlatformStand = false
        if not isAirborneNow() then
            m:ChangeState(Enum.HumanoidStateType.Running)
        end
    end
    Core.updateFloating()
end

-- ==========================================
-- 6. ULTRA-LITE 3D NEON PATH & RESUME BEACON
-- ==========================================
local function resolveColor3(...)
    local args = {...}
    for _, v in ipairs(args) do
        if typeof(v) == "Color3" then
            return v
        elseif typeof(v) == "BrickColor" then
            return v.Color
        elseif type(v) == "string" then
            local ok, c = pcall(Color3.fromHex, v)
            if ok and typeof(c) == "Color3" then return c end
        elseif type(v) == "table" then
            if type(v.Get) == "function" then
                local okGet, res = pcall(v.Get, v)
                if okGet and typeof(res) == "Color3" then return res end
            end
            for _, key in ipairs({"Value", "Color", "Current", "Selected", "Color3", "Default", "color", "value", "col", "c"}) do
                if typeof(v[key]) == "Color3" then return v[key] end
            end
            if type(v.R) == "number" and type(v.G) == "number" and type(v.B) == "number" then
                if v.R > 1 or v.G > 1 or v.B > 1 then
                    return Color3.fromRGB(v.R, v.G, v.B)
                end
                return Color3.new(v.R, v.G, v.B)
            end
            if type(v[1]) == "number" and type(v[2]) == "number" and type(v[3]) == "number" then
                if v[1] > 1 or v[2] > 1 or v[3] > 1 then
                    return Color3.fromRGB(v[1], v[2], v[3])
                end
                return Color3.new(v[1], v[2], v[3])
            end
        end
    end
    return nil
end

local function getExactPathColor()
    return (typeof(CFG.PathColor) == "Color3") and CFG.PathColor or Color3.fromRGB(255, 45, 85)
end

local function getExactFootOffset()
    local c = char()
    if PathSys.cachedFootOffset and PathSys.cachedFootChar == c then
        return PathSys.cachedFootOffset
    end
    local halfThick = (CFG.PathThickness * 0.35)
    local h, m = hrp(), hum()
    local off = Vector3.new(0, -3.0 + halfThick, 0)
    if c and h and m then
        off = Vector3.new(0, -getAvatarRootHeightAboveGround() + halfThick, 0)
    end
    PathSys.cachedFootOffset = off
    PathSys.cachedFootChar = c
    return off
end

local function makeNeonSegmentCFrame(p1, p2, dist)
    local dir = (p2 - p1) / dist
    local up = (math.abs(dir.Y) > 0.98) and Vector3.new(1, 0, 0) or Vector3.new(0, 1, 0)
    local mid = (p1 + p2) * 0.5
    return CFrame.lookAt(mid, mid + dir, up) * CFrame.Angles(0, math.rad(90), 0)
end

function PathSys.showResumeTarget(fromRootPos, toRootPos)
    local pf = PathSys.ensureFolder()
    local footOff = getExactFootOffset()
    local p1 = fromRootPos + footOff
    local p2 = toRootPos + footOff

    if not PathSys.resumeRing then
        local ring = Instance.new("Part")
        ring.Name = "ResumeBeaconRing"
        ring.Shape = Enum.PartType.Cylinder
        ring.Anchored = true
        ring.CanCollide = false
        ring.CanQuery = false
        ring.CanTouch = false
        ring.CastShadow = false
        ring.Material = Enum.Material.Neon
        ring.Color = Color3.fromRGB(56, 189, 248)
        ring.Size = Vector3.new(0.24, 3.2, 3.2)
        PathSys.resumeRing = ring
    end
    PathSys.resumeRing.CFrame = CFrame.new(p2) * CFrame.Angles(0, 0, math.rad(90))
    if PathSys.resumeRing.Parent ~= pf then
        PathSys.resumeRing.Parent = pf
    end

    if not PathSys.resumeLine then
        local line = Instance.new("Part")
        line.Name = "ResumeGuideLine"
        line.Shape = Enum.PartType.Cylinder
        line.Anchored = true
        line.CanCollide = false
        line.CanQuery = false
        line.CanTouch = false
        line.CastShadow = false
        line.Material = Enum.Material.Neon
        line.Color = Color3.fromRGB(56, 189, 248)
        PathSys.resumeLine = line
    end

    local dist = (p2 - p1).Magnitude
    if dist > 0.25 then
        PathSys.resumeLine.Size = Vector3.new(dist, 0.22, 0.22)
        PathSys.resumeLine.CFrame = makeNeonSegmentCFrame(p1, p2, dist)
        if PathSys.resumeLine.Parent ~= pf then
            PathSys.resumeLine.Parent = pf
        end
    else
        PathSys.resumeLine.Parent = nil
    end
end

function PathSys.hideResumeTarget()
    if PathSys.resumeRing and PathSys.resumeRing.Parent then
        PathSys.resumeRing.Parent = nil
    end
    if PathSys.resumeLine and PathSys.resumeLine.Parent then
        PathSys.resumeLine.Parent = nil
    end
end

local function trimAndHidePool()
    local keepLimit = PathSys.activeCyl + PathSys.maxPoolSpare
    for i = #PathSys.cylinders, PathSys.activeCyl + 1, -1 do
        local p = PathSys.cylinders[i]
        if i > keepLimit then
            if p then pcall(function() p:Destroy() end) end
            PathSys.cylinders[i] = nil
        elseif p and p.Parent then
            p.Parent = nil
        end
    end
end

local function cancelPathDrawTask()
    local running = PathSys.drawTask
    PathSys.drawTask = nil
    if running then
        pcall(function() task.cancel(running) end)
    end
end

function PathSys.clear()
    PathSys.genToken += 1
    cancelPathDrawTask()
    PathSys.activeCyl = 0
    PathSys.hideResumeTarget()
    PathSys.syncBloom(false)
    trimAndHidePool()
end

function PathSys.destroyAll()
    PathSys.genToken += 1
    cancelPathDrawTask()
    PathSys.hideResumeTarget()
    if PathSys.resumeRing then pcall(function() PathSys.resumeRing:Destroy() end); PathSys.resumeRing = nil end
    if PathSys.resumeLine then pcall(function() PathSys.resumeLine:Destroy() end); PathSys.resumeLine = nil end
    for i, p in ipairs(PathSys.cylinders) do
        pcall(function() p:Destroy() end)
        PathSys.cylinders[i] = nil
    end
    table.clear(PathSys.cylinders)
    PathSys.activeCyl = 0
    PathSys.syncBloom(false)
    if PathSys.folder then
        pcall(function() PathSys.folder:Destroy() end)
        PathSys.folder = nil
    end
end

local function acquireCylinderPart(idx)
    local p = PathSys.cylinders[idx]
    if not p then
        p = Instance.new("Part")
        p.Name = "NeonTrackCyl"
        p.Shape = Enum.PartType.Cylinder
        p.Anchored = true
        p.CanCollide = false
        p.CanQuery = false
        p.CanTouch = false
        p.CastShadow = false
        p.Material = Enum.Material.Neon
        p.Transparency = 0
        PathSys.cylinders[idx] = p
    end
    return p
end

function PathSys.recolor()
    if State.recording or not CFG.ShowPath then
        PathSys.clear()
        return
    end
    local exactCol = getExactPathColor()
    PathSys.syncBloom(true)
    for i = 1, PathSys.activeCyl do
        local p = PathSys.cylinders[i]
        if p then
            p.Color = exactCol
        end
    end
    if PathSys.activeCyl == 0 and #getVisualFrames() >= 2 then
        PathSys.draw(getVisualFrames())
    end
end

local function buildSmooth1to1SplineChunk(frames, footOffset)
    local n = #frames
    if n < 2 then return {} end

    local stride = math.max(1, math.floor(n / 420))
    local ctrl = {}
    local lastDir = nil

    for i = 1, n do
        local f = frames[i]
        if i == 1 or i == n or (i % stride == 0) or f.isAir or f.isClimb then
            local pos = f.cf.Position + footOffset
            if i == 1 or i == n then
                ctrl[#ctrl + 1] = pos
                if #ctrl >= 2 then
                    local v = ctrl[#ctrl] - ctrl[#ctrl - 1]
                    if v.Magnitude > 1e-3 then lastDir = v.Unit end
                end
            else
                local prevPos = ctrl[#ctrl]
                local segVec = pos - prevPos
                local segLen = segVec.Magnitude
                if segLen >= 0.85 then
                    local curDir = segVec.Unit
                    local keep = false
                    if not lastDir then
                        keep = true
                    else
                        local dot = math.clamp(lastDir:Dot(curDir), -1, 1)
                        local turnDeg = math.deg(math.acos(dot))
                        if turnDeg >= 9.0 or segLen >= 4.0 or f.isAir or f.isClimb then
                            keep = true
                        end
                    end
                    if keep then
                        ctrl[#ctrl + 1] = pos
                        lastDir = curDir
                    end
                end
            end
        end
    end

    local m = #ctrl
    if m < 2 then return ctrl end

    local smoothPts = {ctrl[1]}
    local maxBudget = CFG.MaxPathSegs

    for i = 1, m - 1 do
        local p1 = ctrl[i]
        local p2 = ctrl[i + 1]
        local d12 = (p2 - p1).Magnitude

        if d12 > CFG.SeamEps then
            smoothPts[#smoothPts + 1] = p2
        elseif d12 >= 0.12 then
            local p0 = (i > 1 and (p1 - ctrl[i - 1]).Magnitude <= CFG.SeamEps)
                and ctrl[i - 1]
                or (p1 + (p1 - p2))
            local p3 = (i + 2 <= m and (ctrl[i + 2] - p2).Magnitude <= CFG.SeamEps)
                and ctrl[i + 2]
                or (p2 + (p2 - p1))

            local midCurve = evalCatmullRomCentripetal(p0, p1, p2, p3, 0.5)
            local midChord = (p1 + p2) * 0.5
            local bendOffset = (midCurve - midChord).Magnitude

            local subSteps = 1
            if #smoothPts < maxBudget - (m - i) then
                if bendOffset >= 0.06 or d12 > 3.8 then
                    subSteps = math.clamp(math.ceil(math.max(d12 / 1.8, bendOffset / 0.06)), 2, 4)
                end
            end

            for s = 1, subSteps do
                local u = s / subSteps
                local pt = (s == subSteps) and p2 or evalCatmullRomCentripetal(p0, p1, p2, p3, u)
                if (pt - smoothPts[#smoothPts]).Magnitude >= 0.12 then
                    smoothPts[#smoothPts + 1] = pt
                end
            end
        end
    end

    return smoothPts
end

local function buildSmooth1to1SplinePoints(frames, footOffset)
    local n = #frames
    if n < 2 then return {}, {} end

    local joints = {}
    if State.isMerged and type(State.mergeJoints) == "table" then
        for _, rawIdx in ipairs(State.mergeJoints) do
            local idx = tonumber(rawIdx)
            if idx and idx >= 2 and idx < n then
                joints[#joints + 1] = math.floor(idx)
            end
        end
        table.sort(joints)
    end

    if #joints == 0 then
        return buildSmooth1to1SplineChunk(frames, footOffset), {}
    end

    local points, breakBefore = {}, {}
    local firstIndex = 1
    local function appendChunk(lastIndex)
        if lastIndex - firstIndex + 1 < 2 then
            firstIndex = lastIndex + 1
            return
        end
        local chunk = table.create(lastIndex - firstIndex + 1)
        for i = firstIndex, lastIndex do
            chunk[#chunk + 1] = frames[i]
        end
        local chunkPts = buildSmooth1to1SplineChunk(chunk, footOffset)
        if #chunkPts >= 2 then
            if #points > 0 then
                local gap = (chunkPts[1] - points[#points]).Magnitude
                if gap > (CFG.MergeMaxJoinDistance or 5.0) then
                    breakBefore[#points + 1] = true
                end
            end
            for _, point in ipairs(chunkPts) do
                if #points == 0 or (point - points[#points]).Magnitude >= 0.08 then
                    points[#points + 1] = point
                end
            end
        end
        firstIndex = lastIndex + 1
    end

    for _, jointIdx in ipairs(joints) do
        if jointIdx >= firstIndex and jointIdx < n then
            appendChunk(jointIdx)
        end
    end
    appendChunk(n)
    return points, breakBefore
end

function PathSys.draw(customFrames)
    PathSys.genToken += 1
    cancelPathDrawTask()
    local myToken = PathSys.genToken

    if State.recording or not CFG.ShowPath then
        PathSys.activeCyl = 0
        PathSys.syncBloom(false)
        trimAndHidePool()
        return
    end

    local sourceFrames = customFrames or getVisualFrames()
    if not sourceFrames or #sourceFrames < 2 then
        PathSys.activeCyl = 0
        PathSys.syncBloom(false)
        trimAndHidePool()
        return
    end

    PathSys.syncBloom(true)
    local pf = PathSys.ensureFolder()

    PathSys.drawTask = task.spawn(function()
        if PathSys.genToken ~= myToken or State.destroyed or State.recording then
            if PathSys.genToken == myToken then PathSys.drawTask = nil end
            return
        end
        local footOffset = getExactFootOffset()
        local pts, breakBefore = buildSmooth1to1SplinePoints(sourceFrames, footOffset)
        if PathSys.genToken ~= myToken or State.destroyed or State.recording then
            if PathSys.genToken == myToken then PathSys.drawTask = nil end
            return
        end

        if #pts < 2 then
            PathSys.activeCyl = 0
            trimAndHidePool()
            PathSys.drawTask = nil
            return
        end

        local totalSegs = #pts - 1
        local thick = CFG.PathThickness
        local cylIdx = 0
        local exactCol = getExactPathColor()

        for i = 1, totalSegs do
            if PathSys.genToken ~= myToken or State.destroyed or State.recording then
                return
            end

            local p1 = pts[i]
            local p2 = pts[i + 1]
            local vec = p2 - p1
            local dist = vec.Magnitude

            if not (breakBefore and breakBefore[i + 1]) and dist >= 0.08 and dist <= CFG.SeamEps then
                cylIdx += 1
                local renderLen = dist + (thick * 0.30)
                local seg = acquireCylinderPart(cylIdx)
                seg.Color = exactCol
                seg.Size = Vector3.new(renderLen, thick, thick)
                seg.CFrame = makeNeonSegmentCFrame(p1, p2, dist)
                if seg.Parent ~= pf then
                    seg.Parent = pf
                end

                if cylIdx % 90 == 0 then
                    task.wait()
                end
            end
        end

        if PathSys.genToken == myToken and not State.destroyed and not State.recording then
            PathSys.activeCyl = cylIdx
            trimAndHidePool()
            PathSys.drawTask = nil
        end
    end)
end

-- ==========================================
-- 7. 1:1 PLAYBACK FRAME BUILDER (KECEPATAN KONSTAN TANPA BERHENTI)
-- ==========================================
local function buildPlaybackFrames(rawSource)
    if not rawSource or #rawSource < 2 then
        return cloneFrames(rawSource)
    end

    local working
    if CFG.StallSkipEnabled or CFG.AntiHesitationEnabled then
        working = pruneAndStitchStalls(rawSource, CFG.StallSkipMaxSec, CFG.StallSkipRadius)
    else
        working = cloneFrames(rawSource)
    end

    if #working < 2 then
        return cloneFrames(rawSource)
    end

    local out = { cloneSingleFrame(working[1]) }
    out[1].t = 0
    local prevOrigT = working[1].t
    local currentTime = 0

    for i = 2, #working do
        local prev = out[#out]
        local cur = cloneSingleFrame(working[i])
        enrichFrame(prev)
        enrichFrame(cur)

        local rawDt = math.max(cur.t - prevOrigT, 1 / 240)
        prevOrigT = cur.t

        local dist3D = (cur.cf.Position - prev.cf.Position).Magnitude
        local flatDist = Vector3.new(cur.cf.Position.X - prev.cf.Position.X, 0, cur.cf.Position.Z - prev.cf.Position.Z).Magnitude

        if dist3D < 0.04 and not cur.isAir and not prev.isAir and i < #working then
            continue
        end

        local targetWS = math.max(prev.ws or 16, cur.ws or 16, 16)
        local stepDt

        -- ConstantSpeedWarp is for grounded travel only.
        -- Preserve recorded timing through takeoff, flight, and landing.
        if prev.isAir or cur.isAir then
            stepDt = rawDt
        elseif CFG.ConstantSpeedWarp then
            local distForSpeed = math.max(dist3D, flatDist)
            stepDt = math.max(distForSpeed / targetWS, 1 / 240)
        else
            stepDt = rawDt
        end

        currentTime += stepDt
        cur.t = currentTime
        out[#out + 1] = cur
    end

    if #out < 2 then
        return cloneFrames(rawSource)
    end
    return out
end

local function rebuildActivePlaybackRoute()
    invalidateVisualCache()
    local base = (State.rawFrames and #State.rawFrames >= 2) and State.rawFrames or State.frames
    if not base or #base < 2 then return end
    State.frames = buildPlaybackFrames(base)
    State.duration = math.max(State.frames[#State.frames].t, 0.05)
    State.playT = math.clamp(State.playT, 0, State.duration)
    State.lastInterpIdx = 1
    if CFG.ShowPath and not State.recording then
        PathSys.draw(getVisualFrames())
    end
    Core.updateFloating()
end

-- ==========================================
-- 8. FAST PER-MAP STORAGE
-- ==========================================
local function serialize(frames)
    local out = table.create(#frames)
    for i, f in ipairs(frames) do
        local p = f.cf.Position
        local rx, ry, rz = f.cf:ToOrientation()
        local item = {
            t = r3(f.t), px = r3(p.X), py = r3(p.Y), pz = r3(p.Z),
            rx = r3(rx), ry = r3(ry), rz = r3(rz),
            vx = r3(f.vel.X), vy = r3(f.vel.Y), vz = r3(f.vel.Z),
            s = f.state, ws = f.ws and r3(f.ws) or nil,
            animSpeed = f.animSpeed and r3(f.animSpeed) or nil,
            -- Persist physical footing so invisible/collision-only platforms
            -- remain valid rollback targets after saving and loading a route.
            grounded = f.grounded,
            floorMaterial = f.floorMaterial,
            rootFloorOffset = f.rootFloorOffset and r3(f.rootFloorOffset) or nil
        }
        if f.camYaw ~= nil and f.camPitch ~= nil and f.camDist ~= nil then
            item.cy = r3(f.camYaw)
            item.cp = r3(f.camPitch)
            item.cd = r3(f.camDist)
            if f.camSide ~= nil and math.abs(f.camSide) > 0.01 then
                item.cs = r3(f.camSide)
            end
        end
        out[i] = item
    end
    return out
end

local function deserializeAsync(arr, allowYield)
    local out = table.create(#arr)
    for i, d in ipairs(arr) do
        local vel = Vector3.new(d.vx or 0, d.vy or 0, d.vz or 0)
        local rawState = d.s or "Enum.HumanoidStateType.Running"
        if CFG.SkipClimbing and string.find(rawState, "Climbing", 1, true) then
            rawState = "Enum.HumanoidStateType.Running"
        end
        local isAir, isClimb = parseStateFlags(rawState)
        local cf = CFrame.new(d.px, d.py, d.pz) * CFrame.fromOrientation(d.rx, d.ry, d.rz)
        local cy, cp, cd, cs = d.cy, d.cp, d.cd, d.cs or 0
        if cy == nil and d.cpx ~= nil then
            local legacyCam = CFrame.new(d.cpx, d.cpy, d.cpz) * CFrame.fromOrientation(d.crx or 0, d.cry or 0, d.crz or 0)
            cy, cp, cd, cs = extractSphericalCam(cf.Position, legacyCam)
        end
        local hSpd = math.sqrt(vel.X * vel.X + vel.Z * vel.Z)
        local recWs = (d.ws and d.ws > 0) and d.ws or math.max(16, hSpd)
        out[i] = {
            t = d.t,
            cf = cf,
            camYaw = cy,
            camPitch = cp,
            camDist = cd,
            camSide = cs,
            vel = vel,
            state = rawState,
            ws = recWs,
            animSpeed = (type(d.animSpeed) == "number" and d.animSpeed == d.animSpeed)
                and math.clamp(d.animSpeed, 0.1, 4.0) or nil,
            isAir = isAir, isClimb = isClimb,
            hSpeed = hSpd,
            grounded = d.grounded,
            floorMaterial = d.floorMaterial,
            rootFloorOffset = d.rootFloorOffset
        }
        if allowYield and (i % 1000 == 0) then
            task.wait()
        end
    end
    return out
end

local function collectMapExistingNames()
    local used = {}
    local pidPrefix = tostring(game.PlaceId) .. "__"
    if FS.can then
        local ok, files = pcall(listfiles, FS.dir)
        if ok and type(files) == "table" then
            for _, path in ipairs(files) do
                local fname = path:match("([^/\\]+)%.json$")
                if fname and fname:sub(1, #pidPrefix) == pidPrefix then
                    used[fname:lower()] = true
                    local shortName = fname:sub(#pidPrefix + 1)
                    if shortName ~= "" then
                        used[shortName:lower()] = true
                    end
                end
            end
        end
    end
    for _, m in ipairs(State.saved) do
        if tonumber(m.placeId) == tonumber(game.PlaceId) and m.name then
            used[tostring(m.name):lower()] = true
        end
    end
    return used
end

local function getNextAvailableRouteName(prefix)
    prefix = prefix or "Route_"
    local used = collectMapExistingNames()
    local idx = 1
    while used[(prefix .. tostring(idx)):lower()] do
        idx += 1
    end
    return prefix .. tostring(idx)
end

function Core.updateSaveNameUI()
    if UI.SaveNameParagraph then
        pcall(function()
            local statusTag = State.isSaved
                and (State.savePersistent == false and "Tersimpan di Sesi (Tidak Permanen)" or "Tersimpan di Map Ini")
                or "Draft (Belum Disimpan)"
            local typeTag = State.isMerged and " [MERGE]" or ""
            UI.SaveNameParagraph:SetTitle("Route Aktif: " .. State.name .. typeTag)
            UI.SaveNameParagraph:SetDesc("Status: " .. statusTag .. " • PlaceId: " .. tostring(game.PlaceId))
        end)
    end
    if UI.MergeRenameInput and UI.MergeRenameInput.Set and State.isMerged then
        pcall(function() UI.MergeRenameInput:Set(State.name) end)
    end
end

local function packData(name, frames)
    local dur = (#frames > 0) and frames[#frames].t or 0
    local sourcesList = {}
    for k, v in pairs(State.mergedNames) do
        if v then sourcesList[#sourcesList + 1] = k end
    end
    local visualRaw = (State.rawFrames and #State.rawFrames >= 2) and State.rawFrames or frames
    return {
        name = name,
        placeId = game.PlaceId,
        placeName = CurrentPlaceName,
        createdAt = os.time(),
        duration = dur,
        frameCount = #frames,
        isMerged = State.isMerged == true,
        toolName = State.recordedToolName,
        mergedSources = sourcesList,
        mergeJoints = State.mergeJoints,
        mergeJointMode = "raw",
        frames = serialize(frames),
        rawFrames = serialize(visualRaw)
    }
end

local function upsertSavedMemory(name, frames, duration)
    if FS.can then return end
    local sourcesCopy = {}
    for k, v in pairs(State.mergedNames) do sourcesCopy[k] = v end
    local jointsCopy = table.create(#State.mergeJoints)
    for i, v in ipairs(State.mergeJoints) do jointsCopy[i] = v end
    local rawCopy = cloneFrames((State.rawFrames and #State.rawFrames >= 2) and State.rawFrames or frames)

    for i, m in ipairs(State.saved) do
        if m.name == name and tonumber(m.placeId) == tonumber(game.PlaceId) then
            State.saved[i] = {
                name = name, placeId = game.PlaceId,
                frames = cloneFrames(frames), rawFrames = rawCopy, duration = duration,
                isMerged = State.isMerged == true,
                toolName = State.recordedToolName,
                mergedNames = sourcesCopy, mergeJoints = jointsCopy, mergeJointMode = "raw"
            }
            return
        end
    end
    State.saved[#State.saved + 1] = {
        name = name, placeId = game.PlaceId,
        frames = cloneFrames(frames), rawFrames = rawCopy, duration = duration,
        isMerged = State.isMerged == true,
        toolName = State.recordedToolName,
        mergedNames = sourcesCopy, mergeJoints = jointsCopy, mergeJointMode = "raw"
    }
end

local function getRouteFilePath(name)
    return FS.dir .. "/" .. tostring(game.PlaceId) .. "__" .. sanitizeFileName(name) .. ".json"
end

local RouteCache = {}
local FileMetaCache = {}

local function saveRoute(name, frames)
    if type(frames) ~= "table" or #frames < 2 then
        return false, "Rekaman harus memiliki minimal dua titik."
    end

    local data = packData(name, frames)
    if FS.can then
        local path = getRouteFilePath(name)
        local okEncode, encoded = pcall(HttpService.JSONEncode, HttpService, data)
        if not okEncode or type(encoded) ~= "string" then
            return false, "Gagal mengubah route menjadi JSON."
        end

        local okWrite, writeErr = pcall(writefile, path, encoded)
        if not okWrite then
            return false, "Gagal menulis file route: " .. tostring(writeErr)
        end

        local okRead, savedText = pcall(readfile, path)
        if not okRead or type(savedText) ~= "string" then
            return false, "File route tidak bisa dibaca kembali setelah disimpan."
        end
        local okDecode, savedData = pcall(HttpService.JSONDecode, HttpService, savedText)
        if not okDecode or type(savedData) ~= "table"
            or tonumber(savedData.placeId) ~= tonumber(game.PlaceId)
            or type(savedData.frames) ~= "table" or #savedData.frames < 2 then
            return false, "Verifikasi file route gagal."
        end

        FileMetaCache[path] = nil
        return true, nil, true
    end

    upsertSavedMemory(name, frames, data.duration)
    return true, nil, false
end

local function listRoutes()
    local out = {}
    table.clear(RouteCache)
    local currentPid = tonumber(game.PlaceId)
    local pidPrefix = tostring(currentPid) .. "__"

    if FS.can then
        local ok, files = pcall(listfiles, FS.dir)
        if ok and type(files) == "table" then
            for _, path in ipairs(files) do
                local fname = path:match("([^/\\]+)%.json$")
                if fname and fname:sub(1, #pidPrefix) == pidPrefix then
                    local cachedMeta = FileMetaCache[path]
                    if cachedMeta then
                        out[#out + 1] = cachedMeta
                        RouteCache[cachedMeta.label] = cachedMeta
                    else
                        local ok2, raw = pcall(readfile, path)
                        if ok2 then
                            local ok3, d = pcall(HttpService.JSONDecode, HttpService, raw)
                            if ok3 and d and d.frames and tonumber(d.placeId) == currentPid then
                                local isM = (d.isMerged == true)
                                    or (type(d.mergedSources) == "table" and #d.mergedSources > 1)
                                local entry = {
                                    file = path,
                                    name = d.name or "?",
                                    placeId = currentPid,
                                    count = d.frameCount or #d.frames,
                                    dur = d.duration or 0,
                                    isMerged = isM
                                }
                                local prefixTag = isM and "[MERGE] " or ""
                                local label = string.format("%s%s (%dp • %.1fs)", prefixTag, entry.name, entry.count, entry.dur)
                                entry.label = label
                                FileMetaCache[path] = entry
                                out[#out + 1] = entry
                                RouteCache[label] = entry
                            end
                        end
                    end
                end
            end
        end
    else
        for i, m in ipairs(State.saved) do
            if tonumber(m.placeId) == currentPid then
                local isM = (m.isMerged == true)
                local entry = {
                    mem = i,
                    name = m.name,
                    placeId = currentPid,
                    count = #m.frames,
                    dur = m.duration,
                    isMerged = isM
                }
                local prefixTag = isM and "[MERGE] " or ""
                local label = string.format("%s%s (%dp • %.1fs)", prefixTag, entry.name, entry.count, entry.dur)
                entry.label = label
                out[#out + 1] = entry
                RouteCache[label] = entry
            end
        end
    end
    return out
end

local function loadEntry(e, allowYield)
    if not e then return nil end
    if e.file then
        local ok, raw = pcall(readfile, e.file)
        if not ok then return nil end
        if allowYield then task.wait() end

        local ok2, d = pcall(HttpService.JSONDecode, HttpService, raw)
        if not ok2 or not d or tonumber(d.placeId) ~= tonumber(game.PlaceId) then
            return nil
        end
        if allowYield then task.wait() end

        local restoredMerged = {[d.name] = true}
        if type(d.mergedSources) == "table" then
            for _, srcName in ipairs(d.mergedSources) do
                restoredMerged[srcName] = true
            end
        end

        local isM = (d.isMerged == true)
            or (type(d.mergedSources) == "table" and #d.mergedSources > 1)

        local rawCurveFrames
        if type(d.rawFrames) == "table" and #d.rawFrames >= 2 then
            rawCurveFrames = deserializeAsync(d.rawFrames, allowYield)
        else
            rawCurveFrames = deserializeAsync(d.frames, allowYield)
        end
        if allowYield then task.wait() end

        local playbackFrames = buildPlaybackFrames(rawCurveFrames)

        return {
            name = d.name,
            frames = playbackFrames,
            rawFrames = rawCurveFrames,
            duration = (#playbackFrames > 0) and playbackFrames[#playbackFrames].t or d.duration,
            isMerged = isM,
            toolName = d.toolName,
            mergedNames = restoredMerged,
            mergeJoints = (d.mergeJointMode == "raw" and type(d.mergeJoints) == "table") and d.mergeJoints or {}
        }
    elseif e.mem and State.saved[e.mem] then
        local m = State.saved[e.mem]
        if tonumber(m.placeId) ~= tonumber(game.PlaceId) then return nil end
        local rawCurve = (m.rawFrames and #m.rawFrames >= 2) and cloneFrames(m.rawFrames) or cloneFrames(m.frames)
        local pb = buildPlaybackFrames(rawCurve)
        return {
            name = m.name,
            frames = pb,
            rawFrames = rawCurve,
            duration = (#pb > 0) and pb[#pb].t or m.duration,
            isMerged = (m.isMerged == true),
            toolName = m.toolName,
            mergedNames = m.mergedNames or {[m.name] = true},
            mergeJoints = (m.mergeJointMode == "raw" and m.mergeJoints) or {}
        }
    end
    return nil
end

function Core.ensureFramesLoaded()
    if State.frames and #State.frames >= 2 then
        return true
    end
    local list = listRoutes()
    if #list > 0 then
        local entry = list[#list]
        local d = loadEntry(entry, false)
        if d and d.frames and #d.frames >= 2 then
            invalidateVisualCache()
            State.frames = d.frames
            State.rawFrames = d.rawFrames or cloneFrames(d.frames)
            State.name = d.name
            State.duration = d.duration
            State.playT = 0
            State.lastInterpIdx = 1
            State.isMerged = d.isMerged == true
            State.isSaved = true
            State.savePersistent = entry.file ~= nil
            State.recordedToolName = d.toolName
            State.mergedNames = d.mergedNames or {[d.name] = true}
            State.mergeJoints = d.mergeJoints or {}
            Rec.totalStuds = computeTotalStuds(State.rawFrames)
            Core.updateToolStatusUI()
            Core.updateSaveNameUI()
            if not State.recording then
                PathSys.draw(getVisualFrames())
            end
            Core.updateFloating()
            return true
        end
    end
    return false
end

local function deleteEntry(e)
    if not e then return end
    if e.file then
        FileMetaCache[e.file] = nil
        if type(delfile) == "function" then
            pcall(delfile, e.file)
        end
    elseif e.mem then
        table.remove(State.saved, e.mem)
    end
end

local function normalizeSelectedLabels(sel)
    local out = {}
    if type(sel) == "string" and sel ~= "" then
        out[1] = sel
        return out
    end
    if type(sel) ~= "table" then return out end
    if #sel > 0 then
        for _, v in ipairs(sel) do
            if type(v) == "string" then
                out[#out + 1] = v
            elseif type(v) == "table" and type(v.Title) == "string" then
                out[#out + 1] = v.Title
            end
        end
    else
        for k, v in pairs(sel) do
            if v == true and type(k) == "string" then
                out[#out + 1] = k
            end
        end
    end
    return out
end

local function reverseMergeFrames(source)
    local out = table.create(#source)
    if #source == 0 then return out end
    local lastT = source[#source].t or 0
    for i = #source, 1, -1 do
        local f = cloneSingleFrame(source[i])
        f.t = math.max(0, lastT - (source[i].t or 0))
        f.cf = f.cf * CFrame.Angles(0, math.pi, 0)
        f.vel = -(f.vel or Vector3.zero)
        f.hSpeed = Vector3.new(f.vel.X, 0, f.vel.Z).Magnitude
        out[#out + 1] = f
    end
    return out
end

local function getRouteEndpoint(route, atEnd)
    local list = route.raw
    local frame = atEnd and list[#list] or list[1]
    return frame and frame.cf.Position or Vector3.zero
end

local function orientMergeRoute(route, reverse)
    local sourceJoints = type(route.joints) == "table" and route.joints or {}
    local orientedJoints = {}
    if reverse then
        local rawCount = #route.raw
        for _, joint in ipairs(sourceJoints) do
            local idx = tonumber(joint)
            if idx and idx >= 1 and idx < rawCount then
                orientedJoints[#orientedJoints + 1] = rawCount - math.floor(idx)
            end
        end
        route.frames = reverseMergeFrames(route.frames)
        route.raw = reverseMergeFrames(route.raw)
    else
        for _, joint in ipairs(sourceJoints) do
            local idx = tonumber(joint)
            if idx then orientedJoints[#orientedJoints + 1] = math.floor(idx) end
        end
        route.frames = cloneFrames(route.frames)
        route.raw = cloneFrames(route.raw)
        local firstT = route.frames[1] and route.frames[1].t or 0
        local rawFirstT = route.raw[1] and route.raw[1].t or 0
        for _, f in ipairs(route.frames) do f.t = (f.t or 0) - firstT end
        for _, f in ipairs(route.raw) do f.t = (f.t or 0) - rawFirstT end
    end
    table.sort(orientedJoints)
    route.joints = orientedJoints
end

local function getNumberedRouteIndex(name)
    local text = tostring(name or ""):lower()
    local digits = text:match("^%s*route[_%s%-]*(%d+)")
    return digits and tonumber(digits) or nil
end

local function orderMergeRoutes(routes)
    -- Smart Merge must preserve the recording direction. Route_N is the
    -- authoritative sequence; never infer direction from spatial proximity.
    table.sort(routes, function(a, b)
        local ai = tonumber(a.routeIndex) or math.huge
        local bi = tonumber(b.routeIndex) or math.huge
        return ai < bi
    end)

    for _, route in ipairs(routes) do
        -- Always keep the original forward direction of every recording.
        orientMergeRoute(route, false)
    end
    return routes, 0
end

function Core.mergeSelectedRoutes()
    local selectedList = normalizeSelectedLabels(State.selectedRoutes)
    if #selectedList == 0 then
        notify("Pilih Route", "Centang minimal 1 atau 2 route di dropdown untuk digabung.", "alert-circle")
        return false
    end

    if State.recording then Core.stopRecording() end
    if State.playing then Core.stopPlayback() end

    State.sessionGen += 1
    local myGen = State.sessionGen

    local function appendMergeBridge(target, fromFrame, toFrame, baseT, bridgeDt, stepOffset)
        local segmentCount = math.max(1, math.ceil(bridgeDt / stepOffset))
        if segmentCount <= 1 then return end

        local fromVel = fromFrame.vel or Vector3.zero
        local toVel = toFrame.vel or Vector3.zero
        local fromWS = fromFrame.ws or 16
        local toWS = toFrame.ws or 16

        for segment = 1, segmentCount - 1 do
            local alpha = segment / segmentCount
            local bridge = cloneSingleFrame(fromFrame)
            bridge.t = baseT + bridgeDt * alpha
            bridge.cf = fromFrame.cf:Lerp(toFrame.cf, alpha)
            bridge.vel = fromVel:Lerp(toVel, alpha)
            bridge.ws = fromWS + (toWS - fromWS) * alpha
            bridge.hSpeed = math.sqrt(
                bridge.vel.X * bridge.vel.X + bridge.vel.Z * bridge.vel.Z
            )
            target[#target + 1] = bridge
        end
    end

    task.spawn(function()
        local candidates = {}
        local combinedFrames, combinedRawFrames = {}, {}
        local combinedJoints, combinedSources = {}, {}
        local baseMergeName = getMergedPlaceName()
        local usedNames = collectMapExistingNames()
        local mergedPlaceName = baseMergeName
        if usedNames[mergedPlaceName:lower()] then
            local mIdx = 2
            while usedNames[(baseMergeName .. " (" .. tostring(mIdx) .. ")"):lower()] do mIdx += 1 end
            mergedPlaceName = baseMergeName .. " (" .. tostring(mIdx) .. ")"
        end

        local firstToolName = State.recordedToolName
        for _, label in ipairs(selectedList) do
            if State.destroyed or State.sessionGen ~= myGen then return end
            local entry = RouteCache[label]
            local loaded = loadEntry(entry, true)
            if loaded and loaded.frames and #loaded.frames >= 2 then
                local routeIndex = getNumberedRouteIndex(loaded.name)
                    or getNumberedRouteIndex(label)
                if not routeIndex then
                    notify(
                        "Smart Merge Dibatalkan",
                        "Nama route harus berurutan dengan format Route_1, Route_2, Route_3, dan seterusnya.",
                        "alert-triangle"
                    )
                    return
                end

                local raw = (loaded.rawFrames and #loaded.rawFrames >= 2) and loaded.rawFrames or loaded.frames
                candidates[#candidates + 1] = {
                    name = loaded.name,
                    routeIndex = routeIndex,
                    frames = loaded.frames,
                    raw = raw,
                    toolName = loaded.toolName,
                    mergedNames = loaded.mergedNames,
                    joints = loaded.mergeJoints or {},
                }
                if not firstToolName and loaded.toolName then firstToolName = loaded.toolName end
                combinedSources[loaded.name] = true
                if type(loaded.mergedNames) == "table" then
                    for k, v in pairs(loaded.mergedNames) do
                        if v then combinedSources[k] = true end
                    end
                end
            end
            task.wait()
        end

        if State.destroyed or State.sessionGen ~= myGen then return end
        if #candidates == 0 then
            notify("Gagal Merge", "Route yang dipilih tidak memiliki data valid.", "x-circle")
            return
        end

        table.sort(candidates, function(a, b)
            return (a.routeIndex or math.huge) < (b.routeIndex or math.huge)
        end)

        if candidates[1].routeIndex ~= 1 then
            notify(
                "Smart Merge Dibatalkan",
                "Merge harus dimulai dari Route_1, lalu Route_2, Route_3, dan seterusnya.",
                "alert-triangle"
            )
            return
        end

        for i, route in ipairs(candidates) do
            if route.routeIndex ~= i then
                notify(
                    "Smart Merge Dibatalkan",
                    string.format("Urutan route tidak lengkap. Route_%d dibutuhkan sebelum melanjutkan.", i),
                    "alert-triangle"
                )
                return
            end
        end

        local ordered = orderMergeRoutes(candidates)
        local stepOffset = 1 / 60
        local maxJoin = CFG.MergeMaxJoinDistance or 5.0

        local largestGap = 0
        local invalidJoints = 0
        for i = 2, #ordered do
            local previousEnd = getRouteEndpoint(ordered[i - 1], true)
            local nextStart = getRouteEndpoint(ordered[i], false)
            local gap = (previousEnd - nextStart).Magnitude
            largestGap = math.max(largestGap, gap)
            if gap > maxJoin then invalidJoints += 1 end
        end
        if invalidJoints > 0 then
            notify(
                "Smart Merge Dibatalkan",
                string.format("Ada %d sambungan yang belum dekat (gap terbesar %.1f studs; batas %.1f).", invalidJoints, largestGap, maxJoin),
                "alert-triangle"
            )
            return
        end

        for _, route in ipairs(ordered) do
            if State.destroyed or State.sessionGen ~= myGen then return end
            if #combinedFrames == 0 then
                for _, f in ipairs(route.frames) do combinedFrames[#combinedFrames + 1] = cloneSingleFrame(f) end
                for _, f in ipairs(route.raw) do combinedRawFrames[#combinedRawFrames + 1] = cloneSingleFrame(f) end
                for _, localJoint in ipairs(route.joints or {}) do
                    if localJoint >= 2 and localJoint < #route.raw then
                        combinedJoints[#combinedJoints + 1] = localJoint
                    end
                end
            else
                local prevRaw = combinedRawFrames[#combinedRawFrames]
                local nextRaw = route.raw[1]
                local joinDist = (prevRaw.cf.Position - nextRaw.cf.Position).Magnitude

                local prevFrame = combinedFrames[#combinedFrames]
                local nextFrame = route.frames[1]
                local frameGap = (prevFrame.cf.Position - nextFrame.cf.Position).Magnitude
                local speedA = (prevFrame.vel and prevFrame.vel.Magnitude) or 0
                local speedB = (nextFrame.vel and nextFrame.vel.Magnitude) or 0
                local bridgeSpeed = math.max(
                    8, (speedA + speedB) * 0.5,
                    prevFrame.ws or 16, nextFrame.ws or 16
                )
                local bridgeDt = (frameGap <= maxJoin)
                    and math.max(frameGap / bridgeSpeed, stepOffset)
                    or stepOffset
                local baseT = prevFrame.t or 0
                local firstT = nextFrame.t or 0

                appendMergeBridge(combinedFrames, prevFrame, nextFrame, baseT, bridgeDt, stepOffset)
                for _, f in ipairs(route.frames) do
                    local copyF = cloneSingleFrame(f)
                    copyF.t = baseT + bridgeDt + math.max(0, (f.t or 0) - firstT)
                    combinedFrames[#combinedFrames + 1] = copyF
                end

                local rawBaseT = prevRaw.t or baseT
                local rawFirstT = nextRaw.t or 0
                local rawSpeedA = (prevRaw.vel and prevRaw.vel.Magnitude) or 0
                local rawSpeedB = (nextRaw.vel and nextRaw.vel.Magnitude) or 0
                local rawBridgeSpeed = math.max(
                    8, (rawSpeedA + rawSpeedB) * 0.5,
                    prevRaw.ws or 16, nextRaw.ws or 16
                )
                local rawBridgeDt = (joinDist <= maxJoin)
                    and math.max(joinDist / rawBridgeSpeed, stepOffset)
                    or stepOffset

                appendMergeBridge(combinedRawFrames, prevRaw, nextRaw, rawBaseT, rawBridgeDt, stepOffset)

                -- Mark the end of the generated seam, then remap joints in the appended route.
                local rawJointIdx = #combinedRawFrames
                combinedJoints[#combinedJoints + 1] = rawJointIdx
                for _, localJoint in ipairs(route.joints or {}) do
                    if localJoint >= 2 and localJoint < #route.raw then
                        combinedJoints[#combinedJoints + 1] = rawJointIdx + localJoint
                    end
                end

                for _, f in ipairs(route.raw) do
                    local copyF = cloneSingleFrame(f)
                    copyF.t = rawBaseT + rawBridgeDt + math.max(0, (f.t or 0) - rawFirstT)
                    combinedRawFrames[#combinedRawFrames + 1] = copyF
                end
            end
            task.wait()
        end

        if State.destroyed or State.sessionGen ~= myGen then return end
        if #combinedFrames < 2 or #combinedRawFrames < 2 then
            notify("Gagal Merge", "Pastikan route yang dipilih memiliki minimal dua titik valid.", "x-circle")
            return
        end

        invalidateVisualCache()
        combinedSources[mergedPlaceName] = true
        State.frames = combinedFrames
        State.rawFrames = combinedRawFrames
        State.mergeJoints = combinedJoints
        State.mergedNames = combinedSources
        State.duration = combinedFrames[#combinedFrames].t
        State.playT = 0
        State.lastInterpIdx = 1
        State.name = mergedPlaceName
        State.isMerged = true
        State.isSaved = false
        State.savePersistent = false
        State.recordedToolName = firstToolName
        Rec.totalStuds = computeTotalStuds(State.rawFrames)
        Core.updateToolStatusUI()

        local mergeSaved, mergeSaveErr, mergePersistent = saveRoute(State.name, State.frames)
        State.isSaved = mergeSaved == true
        State.savePersistent = mergePersistent == true
        Core.updateSaveNameUI()
        Core.refreshRouteDropdown()
        PathSys.draw(getVisualFrames())
        Core.updateFloating()

        local statusText = string.format("%d jalur digabung (%d titik • %.1fs).", #ordered, #State.frames, State.duration)
        if mergeSaved then
            notify("Smart Merge Berhasil • " .. State.name, statusText, "check-circle")
        else
            notify("Merge Selesai, Save Gagal", statusText .. " " .. tostring(mergeSaveErr), "alert-circle")
        end
    end)
    return true
end

function Core.renameMergedRoute(newNameRaw)
    local rawStr = newNameRaw or State.pendingMergeName or ""
    local cleanName = sanitizeDisplayName(rawStr)
    if tostring(rawStr):gsub("%s+", "") == "" then
        notify("Nama Kosong", "Masukkan nama baru untuk route hasil Merge.", "alert-circle")
        return false
    end

    local selectedList = normalizeSelectedLabels(State.selectedRoutes)
    local firstLabel = selectedList[1]
    local selectedEntry = firstLabel and RouteCache[firstLabel]

    if selectedEntry then
        if not selectedEntry.isMerged then
            notify("Tidak Bisa Rename", "Hanya route hasil Merge ([MERGE]) yang bisa di-rename.", "lock")
            return false
        end
        local loaded = loadEntry(selectedEntry, false)
        if not loaded then return false end

        local oldName = loaded.name
        if oldName == cleanName then return true end

        if selectedEntry.file then
            FileMetaCache[selectedEntry.file] = nil
            if type(delfile) == "function" then
                pcall(delfile, selectedEntry.file)
            end
        elseif selectedEntry.mem and State.saved[selectedEntry.mem] then
            State.saved[selectedEntry.mem].name = cleanName
            State.saved[selectedEntry.mem].isMerged = true
        end

        if FS.can then
            local prevFrames, prevRaw, prevDur, prevMerged, prevTool, prevSources, prevJoints =
                State.frames, State.rawFrames, State.duration, State.isMerged, State.recordedToolName, State.mergedNames, State.mergeJoints

            State.frames = loaded.frames
            State.rawFrames = loaded.rawFrames
            State.duration = loaded.duration
            State.isMerged = true
            State.recordedToolName = loaded.toolName
            State.mergedNames = loaded.mergedNames or {}
            State.mergedNames[cleanName] = true
            State.mergeJoints = loaded.mergeJoints or {}
            saveRoute(cleanName, loaded.frames)

            State.frames, State.rawFrames, State.duration, State.isMerged, State.recordedToolName, State.mergedNames, State.mergeJoints =
                prevFrames, prevRaw, prevDur, prevMerged, prevTool, prevSources, prevJoints
        end

        if State.name == oldName then
            State.name = cleanName
            State.isMerged = true
            Core.updateSaveNameUI()
        end

        Core.refreshRouteDropdown()
        notify("Rename Merge Berhasil", oldName .. " → " .. cleanName, "edit-3")
        return true
    end

    if not State.isMerged or #State.frames < 2 then
        notify("Khusus Hasil Merge", "Centang route [MERGE] di dropdown terlebih dahulu sebelum rename.", "lock")
        return false
    end

    local oldActiveName = State.name
    if oldActiveName == cleanName then return true end

    if FS.can then
        local oldPath = getRouteFilePath(oldActiveName)
        FileMetaCache[oldPath] = nil
        if type(delfile) == "function" then
            pcall(delfile, oldPath)
        end
    else
        for _, m in ipairs(State.saved) do
            if m.name == oldActiveName and tonumber(m.placeId) == tonumber(game.PlaceId) then
                m.name = cleanName
                m.isMerged = true
                break
            end
        end
    end

    State.name = cleanName
    State.mergedNames[cleanName] = true
    local renamedSaved, renameSaveErr, renamePersistent = saveRoute(cleanName, State.frames)
    State.isSaved = renamedSaved == true
    State.savePersistent = renamePersistent == true
    Core.updateSaveNameUI()
    Core.refreshRouteDropdown()
    if not renamedSaved then
        notify("Rename Route", "Nama berubah, tetapi penyimpanan gagal: " .. tostring(renameSaveErr), "alert-circle")
        return false
    end
    notify("Rename Merge Berhasil", oldActiveName .. " → " .. cleanName, "edit-3")
    return true
end

-- Zero-GC Reusable Interp Result Table
local InterpOut = {
    t = 0, cf = CFrame.new(), camYaw = nil, camPitch = nil, camDist = nil, camSide = 0,
    vel = Vector3.zero, state = "Enum.HumanoidStateType.Running",
    ws = 16, animSpeed = nil, isAir = false, isClimb = false, hSpeed = 0, segSpeed = 16,
    rootFloorOffset = nil
}

local function interp(t)
    local function adjustedEndpoint(frame)
        -- Rebase recorded root height to the currently equipped avatar. This
        -- keeps the recorded foot/ground plane stable when avatar scale changes.
        local recordedOffset = frame.rootFloorOffset
        local currentOffset = getAvatarRootHeightAboveGround()
        local delta = (type(recordedOffset) == "number") and (currentOffset - recordedOffset) or 0
        for k, v in pairs(frame) do InterpOut[k] = v end
        InterpOut.cf = frame.cf + Vector3.new(0, delta, 0)
        InterpOut.rootFloorOffset = currentOffset
        InterpOut.segSpeed = frame.hSpeed or frame.ws or 16
        return InterpOut
    end
    local f = State.frames
    local n = #f
    if n == 0 then return nil end
    if n == 1 or t <= f[1].t then
        State.lastInterpIdx = 1
        local r = f[1]
        return adjustedEndpoint(r)
    end
    if t >= f[n].t then
        State.lastInterpIdx = n - 1
        local r = f[n]
        return adjustedEndpoint(r)
    end

    local lo = State.lastInterpIdx
    if lo < 1 or lo >= n then lo = 1 end

    if f[lo].t <= t and (t - f[lo].t) <= 0.20 then
        while lo < n - 1 and f[lo + 1].t <= t do
            lo += 1
        end
    else
        local left, right = 1, n
        while left < right - 1 do
            local mid = (left + right) // 2
            if f[mid].t <= t then left = mid else right = mid end
        end
        lo = left
    end
    State.lastInterpIdx = lo

    local hi = lo + 1
    local a, b = f[lo], f[hi]
    local span = math.max(b.t - a.t, 1e-5)
    local al = math.clamp((t - a.t) / span, 0, 1)
    local activeFrame = (al < 0.5) and a or b

    local p1 = a.cf.Position
    local p2 = b.cf.Position
    local d12 = (p2 - p1).Magnitude
    local flatSegDist = Vector3.new(p2.X - p1.X, 0, p2.Z - p1.Z).Magnitude
    local segFlatSpeed = flatSegDist / span

    local smoothPos
    if d12 > CFG.SeamEps or d12 < 1e-3 or a.isAir or b.isAir then
        smoothPos = p1:Lerp(p2, al)
    else
        local p0 = (lo > 1 and (p1 - f[lo - 1].cf.Position).Magnitude <= CFG.SeamEps and not f[lo - 1].isAir)
            and f[lo - 1].cf.Position
            or (p1 + (p1 - p2))
        local p3 = (hi + 1 <= n and (f[hi + 1].cf.Position - p2).Magnitude <= CFG.SeamEps and not f[hi + 1].isAir)
            and f[hi + 1].cf.Position
            or (p2 + (p2 - p1))
        smoothPos = evalCatmullRomCentripetal(p0, p1, p2, p3, al)
    end

    local rotAlpha = al
    local lookA = Vector3.new(a.cf.LookVector.X, 0, a.cf.LookVector.Z)
    local lookB = Vector3.new(b.cf.LookVector.X, 0, b.cf.LookVector.Z)
    if lookA.Magnitude > 1e-4 and lookB.Magnitude > 1e-4 then
        local turnDot = math.clamp(lookA.Unit:Dot(lookB.Unit), -1, 1)
        local turnAngle = math.deg(math.acos(turnDot))
        if turnAngle >= 150 then
            -- Reversal recorded as an abrupt about-face: do not interpolate a slow arc.
            rotAlpha = (al < 0.5) and 0 or 1
        elseif turnAngle >= (CFG.CornerTurnAngleDeg or 8) then
            rotAlpha = math.clamp(al * (CFG.DirectionTurnBoost or 1.20), 0, 1)
        end
    end
    local rotCF = a.cf:Lerp(b.cf, rotAlpha)
    if rotCF.X ~= rotCF.X or rotCF.LookVector.X ~= rotCF.LookVector.X then
        rotCF = activeFrame.cf
    end
    local finalCF = (rotCF - rotCF.Position) + smoothPos
    local recordedOffsetA = a.rootFloorOffset
    local recordedOffsetB = b.rootFloorOffset
    local recordedOffset = (type(recordedOffsetA) == "number" and type(recordedOffsetB) == "number")
        and (recordedOffsetA + (recordedOffsetB - recordedOffsetA) * al)
        or (type(recordedOffsetA) == "number" and recordedOffsetA or recordedOffsetB)
    local currentOffset = getAvatarRootHeightAboveGround()
    if type(recordedOffset) == "number" then
        finalCF = finalCF + Vector3.new(0, currentOffset - recordedOffset, 0)
    end
    local curVel = a.vel:Lerp(b.vel, al)

    local camYaw, camPitch, camDist, camSide = a.camYaw, a.camPitch, a.camDist, a.camSide or 0
    if a.camYaw ~= nil and b.camYaw ~= nil then
        local dy = normalizeAngleDelta(b.camYaw, a.camYaw)
        camYaw = a.camYaw + dy * al
        camPitch = a.camPitch + (b.camPitch - a.camPitch) * al
        camDist = a.camDist + (b.camDist - a.camDist) * al
        camSide = (a.camSide or 0) + ((b.camSide or 0) - (a.camSide or 0)) * al
    elseif b.camYaw ~= nil then
        camYaw, camPitch, camDist, camSide = b.camYaw, b.camPitch, b.camDist, b.camSide or 0
    end

    local stateStr = activeFrame.state or "Enum.HumanoidStateType.Running"
    if CFG.SkipClimbing and string.find(stateStr, "Climbing", 1, true) then
        stateStr = "Enum.HumanoidStateType.Running"
    end
    local isAirFlag, isClimbFlag = parseStateFlags(stateStr)
    local wsA = a.ws or 16
    local wsB = b.ws or wsA
    local curWS = wsA + (wsB - wsA) * al
    local curAnimSpeed = nil
    if a.animSpeed ~= nil or b.animSpeed ~= nil then
        local animA = a.animSpeed or b.animSpeed or 1.0
        local animB = b.animSpeed or animA
        curAnimSpeed = animA + (animB - animA) * al
    end

    InterpOut.t = t
    InterpOut.cf = finalCF
    InterpOut.camYaw = camYaw
    InterpOut.camPitch = camPitch
    InterpOut.camDist = camDist
    InterpOut.camSide = camSide
    InterpOut.vel = curVel
    InterpOut.state = stateStr
    InterpOut.ws = curWS
    InterpOut.animSpeed = curAnimSpeed
    InterpOut.isAir = isAirFlag
    InterpOut.isClimb = isClimbFlag
    InterpOut.hSpeed = math.sqrt(curVel.X * curVel.X + curVel.Z * curVel.Z)
    InterpOut.segSpeed = segFlatSpeed
    InterpOut.rootFloorOffset = currentOffset
    return InterpOut
end

local function findResumeIndex(pos)
    local n = #State.frames
    if n <= 1 then return 1 end

    local bestIdx = 1
    local bestScore = math.huge
    local maxSearch = math.max(1, n - 1)
    local eyeOrigin = pos + Vector3.new(0, 1.5, 0)

    local candidates = {}
    for i = 1, maxSearch do
        local f = State.frames[i]
        local d = (f.cf.Position - pos).Magnitude
        candidates[#candidates + 1] = { idx = i, dist = d }
    end
    table.sort(candidates, function(a, b) return a.dist < b.dist end)

    local limitCheck = math.min(#candidates, 12)
    for k = 1, limitCheck do
        local c = candidates[k]
        local f = State.frames[c.idx]
        local fPos = f.cf.Position
        local dy = math.abs(fPos.Y - pos.Y)
        local score = c.dist

        if f.isAir or f.isClimb then
            score += 20.0
        end
        if dy > 5.0 then
            score += dy * 1.6
        end

        local rayVec = (fPos + Vector3.new(0, 1.5, 0)) - eyeOrigin
        if rayVec.Magnitude > 1.5 and rayVec.Magnitude < 120 then
            local hit = workspace:Raycast(eyeOrigin, rayVec, CharCache.rayParams)
            if hit then
                score += 10.0
            end
        end

        if score < bestScore then
            bestScore = score
            bestIdx = c.idx
        end
    end

    return bestIdx
end

-- ==========================================
-- 9. PLAYER CONTROLS
-- ==========================================
local function controlsOff()
    local ps = LocalPlayer:FindFirstChild("PlayerScripts")
    local pm = ps and ps:FindFirstChild("PlayerModule")
    if not pm then return end
    local ok, mod = pcall(require, pm)
    if ok and mod then
        local ok2, ctrl = pcall(function() return mod:GetControls() end)
        if ok2 and ctrl then
            Anim.controls = ctrl
            Anim.controlsDisabled = true
            pcall(function() ctrl:Disable() end)
        end
    end
end

local function controlsOn()
    Anim.controlsDisabled = false
    if Anim.controls then
        pcall(function() Anim.controls:Enable() end)
        Anim.controls = nil
    end
end

-- ==========================================
-- 10. RECORDER (WAJIB SKIP IDLE • SKIP FRAME MAX 2 FRAME)
-- ==========================================
local function resetRec(keepExisting)
    if keepExisting and #State.frames > 0 then
        local targetLastT = State.frames[#State.frames].t
        if #State.rawFrames > 0 then
            local rawLastT = State.rawFrames[#State.rawFrames].t
            if rawLastT > 0 and math.abs(rawLastT - targetLastT) > 1e-3 then
                local ratio = targetLastT / rawLastT
                for _, rf in ipairs(State.rawFrames) do
                    rf.t = rf.t * ratio
                end
            end
        end
        Rec.vTime = targetLastT
        Rec.lastKeptCF = State.frames[#State.frames].cf
        Rec.lastRawCF = (#State.rawFrames > 0) and State.rawFrames[#State.rawFrames].cf or Rec.lastKeptCF
        Rec.anchorCF = State.frames[#State.frames].cf
        Rec.stallAnchorCF = Rec.anchorCF
        Rec.sameSpotAnchorPos = Rec.anchorCF.Position
        Rec.totalStuds = computeTotalStuds(State.rawFrames)
    else
        Rec.vTime = 0
        Rec.lastKeptCF = nil
        Rec.lastRawCF = nil
        Rec.anchorCF = nil
        Rec.stallAnchorCF = nil
        Rec.sameSpotAnchorPos = nil
        Rec.totalStuds = 0
    end
    Rec.lastClimbSpotPos = nil
    Rec.stallTimer = 0
    Rec.isMoving = false
    Rec.idleTimer = 0
    Rec.climbIdleTimer = 0
    Rec.lastRaw = os.clock()
    Rec.lastState = nil
    Rec.suppressUntil = 0
    Rec.wasIdle = false
    Rec.lastIdleCF = nil
    Rec.frameCounter = 0
    Rec.latchedEvent = false
    Rec.lastMoveDir = nil
    Rec.lastIsAir = false
    Rec.lastIsClimb = false
    Rec.lastCamLook = nil
    Rec.sampleAccum = 0
    Rec.lastSavedT = (keepExisting and #State.frames > 0) and State.frames[#State.frames].t or 0
end

local function captureFrame()
    local h, m = CharCache.hrp, CharCache.hum
    if not (h and h.Parent and m and m.Parent) then
        h, m = hrp(), hum()
        if not (h and m) then return end
    end

    local now = os.clock()
    if now < Rec.suppressUntil then
        Rec.lastRaw = now
        return
    end
    local dt = now - Rec.lastRaw
    Rec.lastRaw = now
    if dt <= 0 then return end
    if dt > CFG.MaxFrameGap then dt = CFG.MaxFrameGap end

    local cf = h.CFrame
    local st = m:GetState()

    -- A sudden root displacement is treated as a checkpoint/teleport boundary,
    -- not as ordinary recorded travel. Keep the last pre-teleport timestamp so
    -- rollback can return to the solid frame immediately before the jump.
    if Rec.lastRawCF then
        local jumpDistance = (cf.Position - Rec.lastRawCF.Position).Magnitude
        local liveSpeed = h.AssemblyLinearVelocity.Magnitude
        local teleportThreshold = math.max(35, liveSpeed * math.max(dt, 0.03) * 4 + 12)
        if jumpDistance > teleportThreshold and #State.rawFrames > 0 then
            State.rollbackBoundaryT = State.rawFrames[#State.rawFrames].t or Rec.lastSavedT
        end
    end

    if CFG.AntiEdgeGrip then
        applyAntiEdgeGripPhysics(true, false)
    end
    enforceVelocityAndStepAssist(h, m)

    if st == Enum.HumanoidStateType.Climbing then
        if CFG.SkipClimbing then
            m:ChangeState(Enum.HumanoidStateType.Running)
            st = Enum.HumanoidStateType.Running
        else
            -- Climbing is its own movement state; never convert it to Running due to a small step.
            Rec.lastClimbSpotPos = cf.Position
        end
    end

    local vel = h.AssemblyLinearVelocity
    local isClimb = (not CFG.SkipClimbing) and (st == Enum.HumanoidStateType.Climbing)
    local isAir = (AIRBORNE[st] == true) and CFG.AirborneKeep
    local hSpd = math.sqrt(vel.X * vel.X + vel.Z * vel.Z)
    local recordedWS = math.max(8, m.WalkSpeed or 16)

    if not Rec.lastKeptCF then
        local curCam = workspace.CurrentCamera
        local camYaw, camPitch, camDist, camSide = 0, -0.24, 14.0, 0
        if curCam then
            camYaw, camPitch, camDist, camSide = extractSphericalCam(cf.Position, curCam.CFrame)
        end
        local stStr = getStateStr(st)
        local recordedAnimSpeed = getRecordedLocomotionAnimSpeed(m, st, hSpd)

        Rec.anchorCF = cf
        Rec.stallAnchorCF = cf
        Rec.sameSpotAnchorPos = cf.Position
        Rec.stallTimer = 0
        Rec.lastKeptCF = cf
        Rec.lastRawCF = cf
        Rec.lastState = st
        Rec.lastIsAir = isAir or isClimb
        Rec.lastIsClimb = isClimb
        Rec.sampleAccum = 0
        Rec.lastSavedT = 0

        local f1 = {
            t = 0, cf = cf, camYaw = camYaw, camPitch = camPitch, camDist = camDist, camSide = camSide,
            vel = vel, state = stStr, ws = recordedWS,
            animSpeed = recordedAnimSpeed,
            isAir = isAir or isClimb, isClimb = isClimb, hSpeed = hSpd,
            grounded = (m.FloorMaterial ~= Enum.Material.Air) and not isAir and not isClimb,
            floorMaterial = tostring(m.FloorMaterial),
            rootFloorOffset = getAvatarRootHeightAboveGround()
        }
        State.frames[1] = f1
        State.rawFrames[1] = cloneSingleFrame(f1)
        return
    end

    local curIsAir = isAir or isClimb
    local stateChanged = (curIsAir ~= Rec.lastIsAir) or (isClimb ~= Rec.lastIsClimb) or (st == Enum.HumanoidStateType.Jumping)
    if stateChanged then
        Rec.latchedEvent = true
    end
    Rec.lastIsAir = curIsAir
    Rec.lastIsClimb = isClimb

    -- Wajib Skip Idle (tanpa batas waktu 10 detik)
    if not isAir and not curIsAir then
        local dispFromLast = (cf.Position - Rec.lastKeptCF.Position).Magnitude
        local totalSpd3D = vel.Magnitude
        if dispFromLast < CFG.MoveEps and totalSpd3D < 1.8 then
            Rec.wasIdle = true
            Rec.lastIdleCF = cf
            return
        end

    end

    local rawDisp = Rec.lastRawCF and (cf.Position - Rec.lastRawCF.Position).Magnitude or 1.0
    Rec.wasIdle = false
    Rec.vTime += dt
    Rec.sampleAccum += dt

    local stepVec = cf.Position - Rec.lastKeptCF.Position
    local sharpTurn = false
    if stepVec.Magnitude > 0.08 then
        local newDir = stepVec.Unit
        if Rec.lastMoveDir and Rec.lastMoveDir:Dot(newDir) < 0.965 then
            sharpTurn = true
        end
        Rec.lastMoveDir = newDir
    end

    -- Rate-limit ordinary samples to the configured target (default 60 Hz).
    -- State transitions and sharp turns bypass the gate so important events stay intact.
    local isStateTransition = stateChanged or (Rec.lastState ~= st) or sharpTurn or Rec.latchedEvent
    local targetInterval = 1 / (VALID_SAMPLE_RATES[CFG.SampleRateHz] and CFG.SampleRateHz or 60)
    if not isStateTransition and Rec.sampleAccum < targetInterval then
        return
    end

    -- Skip Frame Max 2 Frame (kecuali terjadi transisi state / belok tajam)
    local maxSkip = math.clamp(CFG.SkipFrameMax or 2, 0, 2)
    if not isStateTransition and Rec.frameCounter < maxSkip then
        Rec.frameCounter += 1
        return
    end

    Rec.frameCounter = 0
    Rec.sampleAccum = 0

    local curCam = workspace.CurrentCamera
    local camYaw, camPitch, camDist, camSide = 0, -0.24, 14.0, 0
    if curCam then
        camYaw, camPitch, camDist, camSide = extractSphericalCam(cf.Position, curCam.CFrame)
    end
    local stStr = getStateStr(st)
    local recordedAnimSpeed = getRecordedLocomotionAnimSpeed(m, st, hSpd)

    local frameEntry = {
        t = Rec.vTime, cf = cf, camYaw = camYaw, camPitch = camPitch, camDist = camDist, camSide = camSide,
        vel = vel, state = stStr, ws = recordedWS,
        animSpeed = recordedAnimSpeed,
        isAir = curIsAir, isClimb = isClimb, hSpeed = hSpd,
        grounded = (m.FloorMaterial ~= Enum.Material.Air) and not curIsAir and not isClimb,
        floorMaterial = tostring(m.FloorMaterial),
        rootFloorOffset = getAvatarRootHeightAboveGround()
    }

    State.rawFrames[#State.rawFrames + 1] = frameEntry
    State.frames[#State.frames + 1] = cloneSingleFrame(frameEntry)

    Rec.lastRawCF = cf
    Rec.totalStuds += rawDisp
    Rec.lastSavedT = Rec.vTime
    Rec.latchedEvent = false
    Rec.lastKeptCF = cf
    Rec.anchorCF = cf
    Rec.lastState = st
end

function Core.startRecording(continueMode)
    if State.playing then Core.stopPlayback() end
    if not hrp() then return end

    local equipped = getEquippedToolName()
    invalidateVisualCache()
    PathSys.clear()
    applyClimbingStateRule(hum(), true, true)

    if continueMode and #State.frames > 0 then
        if #State.rawFrames == 0 then
            State.rawFrames = cloneFrames(State.frames)
        end
        resetRec(true)
        if equipped then
            State.recordedToolName = equipped
        end
        if State.name == "" then
            State.name = getNextAvailableRouteName("Route_")
        end
        State.isSaved = false
    else
        table.clear(State.frames)
        table.clear(State.rawFrames)
        State.rollbackBoundaryT = nil
        State.isMerged = false
        State.isSaved = false
        State.playT = 0
        State.lastInterpIdx = 1
        State.name = getNextAvailableRouteName("Route_")
        State.recordedToolName = equipped
        State.savePersistent = false
        table.clear(State.mergedNames)
        State.mergedNames[State.name] = true
        table.clear(State.mergeJoints)
        resetRec(false)
    end

    Core.updateSaveNameUI()
    Core.updateToolStatusUI()
    State.recording = true
    captureFrame()

    local toolCheckAccum = 0
    if State.recConn then State.recConn:Disconnect() end
    State.recConn = RunService.Heartbeat:Connect(function(dt)
        if not State.recording then return end
        if not State.recordedToolName then
            toolCheckAccum += dt
            if toolCheckAccum >= 0.45 then
                toolCheckAccum = 0
                local curTool = getEquippedToolName()
                if curTool then
                    State.recordedToolName = curTool
                    Core.updateToolStatusUI()
                end
            end
        end
        captureFrame()
    end)
    Core.updateFloating()
end

function Core.stopRecording()
    if not State.recording then return end
    State.recording = false
    if State.recConn then
        State.recConn:Disconnect()
        State.recConn = nil
    end
    applyClimbingStateRule(hum(), false, true)
    invalidateVisualCache()
    if #State.frames > 1 or #State.rawFrames > 1 then
        if #State.rawFrames < 2 then
            State.rawFrames = cloneFrames(State.frames)
        end

        local built = buildPlaybackFrames(State.rawFrames)
        if built and #built >= 2 then
            State.frames = built
        else
            State.frames = buildPlaybackFrames(State.frames)
        end
        State.duration = math.max(State.frames[#State.frames].t, 0.05)
        State.playT = 0
        State.lastInterpIdx = 1

        State.mergedNames[State.name] = true

        Core.updateSaveNameUI()
        PathSys.draw(getVisualFrames())

        local saved, saveErr, persistent = saveRoute(State.name, State.frames)
        if saved then
            State.isSaved = true
            State.savePersistent = persistent == true
            Core.updateSaveNameUI()
            if Core.refreshRouteDropdown then
                Core.refreshRouteDropdown()
            end
            if State.savePersistent then
                notify("Rekaman Selesai • Auto-Save", State.name .. " tersimpan otomatis.", "check-circle")
            else
                notify("Rekaman Selesai • Sesi Saja", State.name .. " tersimpan di sesi.", "alert-circle")
            end
        else
            State.isSaved = false
            State.savePersistent = false
            Core.updateSaveNameUI()
            notify("Auto-Save Gagal", tostring(saveErr or "Route belum berhasil disimpan."), "alert-circle")
        end
    end
    Core.updateToolStatusUI()
    Core.updateFloating()
end

-- ==========================================
-- 10B. POINTS ROLLBACK (MINIMUM 5 • TANPA BATAS MAKSIMUM)
-- ==========================================
function Core.rollback()
    if State.playing or #State.frames < 2 then return end

    local playbackFrames = State.frames
    local f = (not State.recording and State.rawFrames and #State.rawFrames >= 2)
        and State.rawFrames or playbackFrames
    local n = #f
    -- Rollback searches at least 10 recorded frames behind the current end.
    -- Since a successful rollback truncates the route at its target frame,
    -- the next press naturally starts from that new boundary and moves farther back.
    local minimumFrames = 10
    if n <= minimumFrames then
        return
    end

    -- Determine the support under the character now. A rollback target must
    -- either be on another physical part, or be meaningfully farther backward
    -- on the same part. Merely choosing an older frame at the same ledge is
    -- not a valid rollback.
    local currentRoot = hrp()
    local currentPos = currentRoot and currentRoot.Position
        or (f[n] and f[n].cf and f[n].cf.Position)
    if not currentPos then return end
    local currentSupportPart = select(1, getGroundSupportInfo(currentPos))

    local function isSafeRollbackCandidate(frame)
        local grounded, targetSupportPart = isGroundedFrame(frame)
        if not grounded then return false end

        local dx = frame.cf.Position.X - currentPos.X
        local dz = frame.cf.Position.Z - currentPos.Z
        local behindDistance = math.sqrt(dx * dx + dz * dz)

        if currentSupportPart and targetSupportPart
            and targetSupportPart ~= currentSupportPart then
            return true
        end

        -- Same part (or current support could not be identified): require a
        -- real backward displacement, not a nearby point on the same ledge.
        return behindDistance >= 2.0
    end

    -- A respawn/checkpoint teleport is a discontinuity. Prefer a safe frame
    -- before that boundary, but never accept the same ledge at the same spot.
    local boundaryIdx = nil
    if type(State.rollbackBoundaryT) == "number" then
        for i = n - minimumFrames, 1, -1 do
            if (f[i].t or 0) <= State.rollbackBoundaryT + 1e-3
                and isSafeRollbackCandidate(f[i]) then
                boundaryIdx = i
                break
            end
        end
    end

    -- Points mode: no maximum range. Continue searching farther backward
    -- until a genuinely safe, distinct-part/backward target is found.
    local idx = boundaryIdx
    if not idx then
        for i = n - minimumFrames, 1, -1 do
            if isSafeRollbackCandidate(f[i]) then
                idx = i
                break
            end
        end
    end

    if not idx then return end

    -- Map raw target to playback by timestamp (not nearest spatial position),
    -- because the same place can appear multiple times along a route.
    if f ~= playbackFrames then
        local targetTime = f[idx].t or 0
        local bestIdx, bestTimeError = nil, math.huge
        for i = 1, #playbackFrames do
            local timeError = math.abs((playbackFrames[i].t or 0) - targetTime)
            if timeError < bestTimeError then
                bestIdx, bestTimeError = i, timeError
            end
        end
        if not bestIdx then
            return
        end

        -- Timestamp mapping can land on a neighboring playback sample. Recheck
        -- the mapped frame's footprint and same-part/backward rule before use.
        if not isSafeRollbackCandidate(playbackFrames[bestIdx]) then
            local fallbackIdx = nil
            local searchFrom = math.min(bestIdx - 1, #playbackFrames - minimumFrames)
            for i = searchFrom, 1, -1 do
                local candidate = playbackFrames[i]
                local beforeBoundary = type(State.rollbackBoundaryT) ~= "number"
                    or (candidate.t or 0) <= State.rollbackBoundaryT + 1e-3
                if beforeBoundary and isSafeRollbackCandidate(candidate) then
                    fallbackIdx = i
                    break
                end
            end
            if not fallbackIdx then return end
            bestIdx = fallbackIdx
        end

        f = playbackFrames
        n = #f
        idx = bestIdx
    end

    if idx >= n then
        return
    end

    for k = n, idx + 1, -1 do table.remove(f, k) end
    local lastT = f[#f].t or 0

    if State.rawFrames and #State.rawFrames > 1 then
        if State.recording then
            while #State.rawFrames > 1 and (State.rawFrames[#State.rawFrames].t or 0) > lastT do
                table.remove(State.rawFrames)
            end
        else
            local bestRawIdx, bestTimeError = 1, math.huge
            for rIdx = #State.rawFrames, 1, -1 do
                local timeError = math.abs((State.rawFrames[rIdx].t or 0) - lastT)
                if timeError < bestTimeError then
                    bestRawIdx, bestTimeError = rIdx, timeError
                end
            end
            for k = #State.rawFrames, math.max(2, bestRawIdx) + 1, -1 do
                table.remove(State.rawFrames, k)
            end
        end
    end

    invalidateVisualCache()
    Rec.vTime = lastT
    Rec.totalStuds = computeTotalStuds(State.rawFrames)
    Rec.wasIdle = false
    Rec.isMoving = false
    Rec.climbIdleTimer = 0
    Rec.stallTimer = 0
    Rec.frameCounter = 0
    Rec.latchedEvent = false
    State.duration = lastT
    State.rollbackBoundaryT = nil
    State.isSaved = false
    Core.updateSaveNameUI()

    local c, h, m = char(), hrp(), hum()
    local targetFrame = f[#f]
    local targetCF = targetFrame.cf
    local finalPos = targetCF.Position
    -- Rebase the recorded root height to the currently equipped avatar so a
    -- taller/shorter avatar keeps the same foot contact instead of floating.
    if targetFrame and type(targetFrame.rootFloorOffset) == "number" then
        local currentOffset = getAvatarRootHeightAboveGround()
        finalPos = finalPos + Vector3.new(0, currentOffset - targetFrame.rootFloorOffset, 0)
    end
    -- Legacy frames without footing metadata use a fresh raycast correction.
    if targetFrame and targetFrame.grounded == nil and type(targetFrame.rootFloorOffset) ~= "number" then
        local rootHeight = getAvatarRootHeightAboveGround()
        local groundHit = rayDown(finalPos + Vector3.new(0, 3, 0), 30.0)
        if groundHit and groundHit.Normal.Y >= 0.25 then
            finalPos = Vector3.new(finalPos.X, groundHit.Position.Y + rootHeight, finalPos.Z)
        end
    end
    local finalCF = (targetCF - targetCF.Position) + finalPos

    if h then
        h.Anchored = false
        h.AssemblyLinearVelocity = Vector3.zero
        h.AssemblyAngularVelocity = Vector3.zero
        if c then c:PivotTo(finalCF) else h.CFrame = finalCF end
    end
    if m then
        m:Move(Vector3.zero, false)
        m.PlatformStand = false
    end
    Rec.lastKeptCF = finalCF
    Rec.lastRawCF = finalCF
    Rec.anchorCF = finalCF
    Rec.stallAnchorCF = finalCF
    Rec.sameSpotAnchorPos = finalPos
    Rec.lastRaw = os.clock()
    Rec.lastSavedT = lastT
    Core.updateFloating()
    -- Rollback feedback intentionally silent to avoid stacked pop-ups.
end
-- ==========================================
-- 11. CAMERA MODES (NORMAL • SMOOTH FOLLOW • SESUAI RECORDAN • CINEMATIC)
-- ==========================================
function Core.updateModeStatusUI()
    if not UI.ModeStatusParagraph then return end
    local title = "Mode Aktif: " .. CFG.PlaybackMode
    local desc
    if CFG.PlaybackMode == "Smooth Follow" then
        desc = string.format("Mengikuti arah jalan lembut • Jarak: %.1f • Halus: %d", CFG.SmoothCamDist, CFG.SmoothCamSmooth)
    elseif CFG.PlaybackMode == "Sesuai Recordan" then
        desc = string.format("Sudut & zoom kamera 1:1 sesuai rekaman (Halus: %d)", CFG.SmoothCamSmooth)
    elseif CFG.PlaybackMode == "Cinematic" then
        desc = string.format("Kamera sinematik lebar • Jarak: %.1f • Halus: %d", CFG.SmoothCamDist, CFG.SmoothCamSmooth)
    else
        desc = "Kamera bebas standar saat memutar rekaman"
    end
    pcall(function()
        UI.ModeStatusParagraph:SetTitle(title)
        UI.ModeStatusParagraph:SetDesc(desc)
    end)
end

local function clearCamInputConns()
    for _, c in ipairs(CamCtrl.inputConns) do
        if c and c.Connected then c:Disconnect() end
    end
    table.clear(CamCtrl.inputConns)
    CamCtrl.isDragging = false
    CamCtrl.lastTouchPos = nil
end

function Core.stopCustomCamera()
    if CamCtrl.conn then
        CamCtrl.conn:Disconnect()
        CamCtrl.conn = nil
    end
    clearCamInputConns()
    if CamCtrl.active then
        CamCtrl.active = false
        CamCtrl.mode = "None"
        local cam = CamCtrl.cam or workspace.CurrentCamera
        if cam then
            cam.CameraType = CamCtrl.origType or Enum.CameraType.Custom
            cam.FieldOfView = CamCtrl.origFOV or 70
        end
    end
    CamCtrl.cam = nil
    CamCtrl.focusPos = nil
    CamCtrl.focusY = nil
    CamCtrl.manualYawOffset = 0
    CamCtrl.manualPitchOffset = 0
    CamCtrl.manualHoldTimer = 0
end

local function bindManualLookOverride()
    clearCamInputConns()
    if not CFG.CamAllowManualLook then return end

    local sens = 0.0045
    CamCtrl.inputConns[#CamCtrl.inputConns + 1] = UserInputService.InputBegan:Connect(function(input, gp)
        if gp then return end
        if input.UserInputType == Enum.UserInputType.MouseButton2 then
            CamCtrl.isDragging = true
        elseif input.UserInputType == Enum.UserInputType.Touch then
            CamCtrl.isDragging = true
            CamCtrl.lastTouchPos = input.Position
        end
    end)

    CamCtrl.inputConns[#CamCtrl.inputConns + 1] = UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton2 or input.UserInputType == Enum.UserInputType.Touch then
            CamCtrl.isDragging = false
            CamCtrl.lastTouchPos = nil
        end
    end)

    CamCtrl.inputConns[#CamCtrl.inputConns + 1] = UserInputService.InputChanged:Connect(function(input, gp)
        if gp then return end
        local isMouseLock = (UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter)
            or (UserInputService.MouseBehavior == Enum.MouseBehavior.LockCurrentPosition)

        if input.UserInputType == Enum.UserInputType.MouseMovement and (CamCtrl.isDragging or isMouseLock) then
            local delta = input.Delta
            CamCtrl.manualYawOffset -= delta.X * sens
            CamCtrl.manualPitchOffset = math.clamp(CamCtrl.manualPitchOffset - delta.Y * sens, -0.85, 0.85)
            CamCtrl.manualHoldTimer = 1.6
        elseif input.UserInputType == Enum.UserInputType.Touch and CamCtrl.isDragging then
            local delta = input.Delta
            if delta.Magnitude < 0.01 and CamCtrl.lastTouchPos then
                delta = input.Position - CamCtrl.lastTouchPos
            end
            CamCtrl.lastTouchPos = input.Position
            CamCtrl.manualYawOffset -= delta.X * sens * 1.15
            CamCtrl.manualPitchOffset = math.clamp(CamCtrl.manualPitchOffset - delta.Y * sens * 1.15, -0.85, 0.85)
            CamCtrl.manualHoldTimer = 1.6
        end
    end)
end

local function initCamSession(modeName)
    local cam = workspace.CurrentCamera
    local h = hrp()
    if not (cam and h) then return nil, nil end

    if not CamCtrl.active then
        if cam.CameraType ~= Enum.CameraType.Scriptable then
            CamCtrl.origType = cam.CameraType
            CamCtrl.origFOV = cam.FieldOfView
        end
    end

    CamCtrl.cam = cam
    CamCtrl.active = true
    CamCtrl.mode = modeName
    CamCtrl.manualYawOffset = 0
    CamCtrl.manualPitchOffset = 0
    CamCtrl.manualHoldTimer = 0
    CamCtrl.focusPos = h.Position + Vector3.new(0, 1.65, 0)
    cam.CameraType = Enum.CameraType.Scriptable
    bindManualLookOverride()

    if CamCtrl.conn then
        CamCtrl.conn:Disconnect()
        CamCtrl.conn = nil
    end
    return cam, h
end

local function startSmoothFollowCamera()
    local cam, h = initCamSession("SmoothFollow")
    if not (cam and h) then return end

    local curYaw, curPitch, curDist, curSide = extractSphericalCam(h.Position, cam.CFrame)
    CamCtrl.yaw = curYaw
    CamCtrl.filtYaw = curYaw
    CamCtrl.targetFollowYaw = curYaw
    CamCtrl.pitch = math.clamp(curPitch, -0.85, 0.45)
    CamCtrl.filtPitch = CamCtrl.pitch
    CamCtrl.dist = math.clamp(curDist, 5, 28)
    CamCtrl.filtDist = CamCtrl.dist
    CamCtrl.side = curSide or 0
    CamCtrl.filtSide = CamCtrl.side
    CamCtrl.focusY = h.Position.Y + 1.65

    CamCtrl.conn = RunService.RenderStepped:Connect(function(dt)
        if not CamCtrl.active or CamCtrl.mode ~= "SmoothFollow" or not State.playing or State.paused or CFG.PlaybackMode ~= "Smooth Follow" then
            return
        end
        local cc = CamCtrl.cam
        local hh = CharCache.hrp
        if not (cc and hh and hh.Parent) then return end

        dt = math.min(dt, 0.05)
        local rootCF = hh.CFrame
        local rootPos = rootCF.Position
        local vel = hh.AssemblyLinearVelocity
        local flatVel = Vector3.new(vel.X, 0, vel.Z)
        local flatSpeed = flatVel.Magnitude
        local isAir = math.abs(vel.Y) > 3.5

        if flatSpeed > 3.2 then
            local moveDir = flatVel.Unit
            local charLook = Vector3.new(rootCF.LookVector.X, 0, rootCF.LookVector.Z)
            if charLook.Magnitude > 0.1 then
                charLook = charLook.Unit
                if moveDir:Dot(charLook) > 0.25 then
                    local moveYaw = math.atan2(-moveDir.X, -moveDir.Z)
                    local steerDiff = normalizeAngleDelta(moveYaw, CamCtrl.targetFollowYaw)
                    CamCtrl.targetFollowYaw += steerDiff * (1 - math.exp(-3.2 * dt))
                end
            end
        end

        local rawDiff = normalizeAngleDelta(CamCtrl.targetFollowYaw, CamCtrl.filtYaw)
        local deadzone = 0.28
        local effectiveDiff = 0
        if math.abs(rawDiff) > deadzone then
            effectiveDiff = math.sign(rawDiff) * (math.abs(rawDiff) - deadzone)
        end

        local smoothBase = 1.6 + (CFG.SmoothCamSmooth * 0.52)
        local a1 = 1 - math.exp(-smoothBase * 1.35 * dt)
        local a2 = 1 - math.exp(-smoothBase * dt)

        CamCtrl.filtYaw += effectiveDiff * a1
        CamCtrl.yaw += normalizeAngleDelta(CamCtrl.filtYaw, CamCtrl.yaw) * a2

        local desiredPitch = math.rad(-14)
        CamCtrl.filtPitch += (desiredPitch - CamCtrl.filtPitch) * a1
        CamCtrl.pitch += (CamCtrl.filtPitch - CamCtrl.pitch) * a2

        if CamCtrl.manualHoldTimer > 0 then
            CamCtrl.manualHoldTimer = math.max(0, CamCtrl.manualHoldTimer - dt)
        elseif not CamCtrl.isDragging then
            local decay = 1 - math.exp(-2.2 * dt)
            CamCtrl.manualYawOffset *= (1 - decay)
            CamCtrl.manualPitchOffset *= (1 - decay)
        end

        local targetY = rootPos.Y + 1.65
        local yAlpha = 1 - math.exp(-(isAir and 6.0 or 12.5) * dt)
        CamCtrl.focusY = (CamCtrl.focusY or targetY) + (targetY - (CamCtrl.focusY or targetY)) * yAlpha
        local rawFocus = Vector3.new(rootPos.X, CamCtrl.focusY, rootPos.Z)
        CamCtrl.focusPos = (CamCtrl.focusPos or rawFocus):Lerp(rawFocus, 1 - math.exp(-24.0 * dt))
        local focusPos = CamCtrl.focusPos

        local finalYaw = CamCtrl.yaw + CamCtrl.manualYawOffset
        local finalPitch = math.clamp(CamCtrl.pitch + CamCtrl.manualPitchOffset, -1.25, 0.85)
        local camRot = CFrame.fromEulerAnglesYXZ(finalPitch, finalYaw, 0)
        local idealOffset = camRot:VectorToWorldSpace(Vector3.new(CamCtrl.side, 0, CFG.SmoothCamDist))

        local hit = workspace:Raycast(focusPos, idealOffset, CharCache.rayParams)
        local targetDist = hit and math.max(2.2, (hit.Position - focusPos).Magnitude - 0.6) or CFG.SmoothCamDist
        CamCtrl.dist += (targetDist - CamCtrl.dist) * (1 - math.exp(-(targetDist < CamCtrl.dist and 20 or 7.5) * dt))

        local finalCamPos = focusPos + camRot:VectorToWorldSpace(Vector3.new(CamCtrl.side, 0, CamCtrl.dist))
        cc.Focus = CFrame.new(focusPos)
        cc.CFrame = CFrame.lookAt(finalCamPos, focusPos + camRot:VectorToWorldSpace(Vector3.new(CamCtrl.side, 0, 0)))
    end)
end

local function startRecordedCamera()
    local cam, h = initCamSession("Recorded")
    if not (cam and h) then return end

    local initYaw = ReplayState.targetCamYaw
    local initPitch = ReplayState.targetCamPitch
    local initDist = ReplayState.targetCamDist
    local initSide = ReplayState.targetCamSide or 0
    if initYaw == nil then
        initYaw, initPitch, initDist, initSide = extractSphericalCam(h.Position, cam.CFrame)
    end

    CamCtrl.yaw = initYaw
    CamCtrl.filtYaw = initYaw
    CamCtrl.pitch = initPitch
    CamCtrl.filtPitch = initPitch
    CamCtrl.dist = initDist
    CamCtrl.filtDist = initDist
    CamCtrl.side = initSide
    CamCtrl.filtSide = initSide
    CamCtrl.focusY = h.Position.Y + 1.65

    CamCtrl.conn = RunService.RenderStepped:Connect(function(dt)
        if not CamCtrl.active or CamCtrl.mode ~= "Recorded" or not State.playing or State.paused or CFG.PlaybackMode ~= "Sesuai Recordan" then
            return
        end
        local cc = CamCtrl.cam
        local hh = CharCache.hrp
        if not (cc and hh and hh.Parent) then return end

        dt = math.min(dt, 0.05)
        local rootPos = hh.Position
        local targetYaw = ReplayState.targetCamYaw
        local targetPitch = ReplayState.targetCamPitch
        local targetDist = ReplayState.targetCamDist
        local targetSide = ReplayState.targetCamSide or 0

        if targetYaw == nil then
            local look = hh.CFrame.LookVector
            targetYaw = math.atan2(-look.X, -look.Z)
            targetPitch = math.rad(-14)
            targetDist = CFG.SmoothCamDist
            targetSide = 0
        end

        if CamCtrl.manualHoldTimer > 0 then
            CamCtrl.manualHoldTimer = math.max(0, CamCtrl.manualHoldTimer - dt)
        elseif not CamCtrl.isDragging then
            local decay = 1 - math.exp(-2.8 * dt)
            CamCtrl.manualYawOffset *= (1 - decay)
            CamCtrl.manualPitchOffset *= (1 - decay)
        end

        local followRate = 3.8 + (CFG.SmoothCamSmooth * 1.45)
        local stage1Alpha = 1 - math.exp(-(followRate * 1.4) * dt)
        local stage2Alpha = 1 - math.exp(-followRate * dt)

        CamCtrl.filtYaw += normalizeAngleDelta(targetYaw, CamCtrl.filtYaw) * stage1Alpha
        CamCtrl.yaw += normalizeAngleDelta(CamCtrl.filtYaw, CamCtrl.yaw) * stage2Alpha

        CamCtrl.filtPitch += (targetPitch - CamCtrl.filtPitch) * stage1Alpha
        CamCtrl.pitch += (CamCtrl.filtPitch - CamCtrl.pitch) * stage2Alpha

        CamCtrl.filtDist += (targetDist - CamCtrl.filtDist) * stage1Alpha
        CamCtrl.dist += (CamCtrl.filtDist - CamCtrl.dist) * stage2Alpha

        CamCtrl.filtSide += (targetSide - CamCtrl.filtSide) * stage1Alpha
        CamCtrl.side += (CamCtrl.filtSide - CamCtrl.side) * stage2Alpha

        local rawFocus = rootPos + Vector3.new(0, 1.65, 0)
        local prevFocus = CamCtrl.focusPos or rawFocus
        local xzAlpha = 1 - math.exp(-26.0 * dt)
        local yAlpha = 1 - math.exp(-15.0 * dt)
        CamCtrl.focusPos = Vector3.new(
            prevFocus.X + (rawFocus.X - prevFocus.X) * xzAlpha,
            prevFocus.Y + (rawFocus.Y - prevFocus.Y) * yAlpha,
            prevFocus.Z + (rawFocus.Z - prevFocus.Z) * xzAlpha
        )

        local finalYaw = CamCtrl.yaw + CamCtrl.manualYawOffset
        local finalPitch = math.clamp(CamCtrl.pitch + CamCtrl.manualPitchOffset, -1.35, 1.15)
        local camRot = CFrame.fromEulerAnglesYXZ(finalPitch, finalYaw, 0)
        local pivotPos = CamCtrl.focusPos + camRot:VectorToWorldSpace(Vector3.new(CamCtrl.side, 0, 0))
        local finalCamPos = pivotPos + camRot:VectorToWorldSpace(Vector3.new(0, 0, CamCtrl.dist))

        cc.Focus = CFrame.new(pivotPos)
        cc.CFrame = CFrame.lookAt(finalCamPos, pivotPos)
    end)
end

local function startCinematicCamera()
    local cam, h = initCamSession("Cinematic")
    if not (cam and h) then return end

    local look = h.CFrame.LookVector
    local initYaw = math.atan2(-look.X, -look.Z) - 0.42
    CamCtrl.yaw = initYaw
    CamCtrl.filtYaw = initYaw
    CamCtrl.targetFollowYaw = initYaw
    CamCtrl.pitch = math.rad(-18)
    CamCtrl.filtPitch = CamCtrl.pitch
    CamCtrl.dist = math.max(CFG.SmoothCamDist, 16.0)
    CamCtrl.side = 2.2
    CamCtrl.focusY = h.Position.Y + 1.85

    CamCtrl.conn = RunService.RenderStepped:Connect(function(dt)
        if not CamCtrl.active or CamCtrl.mode ~= "Cinematic" or not State.playing or State.paused or CFG.PlaybackMode ~= "Cinematic" then
            return
        end
        local cc = CamCtrl.cam
        local hh = CharCache.hrp
        if not (cc and hh and hh.Parent) then return end

        dt = math.min(dt, 0.05)
        local rootCF = hh.CFrame
        local rootPos = rootCF.Position
        local charYaw = math.atan2(-rootCF.LookVector.X, -rootCF.LookVector.Z) - 0.35

        CamCtrl.targetFollowYaw += normalizeAngleDelta(charYaw, CamCtrl.targetFollowYaw) * (1 - math.exp(-1.8 * dt))

        local cinRate = 1.1 + (CFG.SmoothCamSmooth * 0.35)
        local a1 = 1 - math.exp(-(cinRate * 1.3) * dt)
        local a2 = 1 - math.exp(-cinRate * dt)

        CamCtrl.filtYaw += normalizeAngleDelta(CamCtrl.targetFollowYaw, CamCtrl.filtYaw) * a1
        CamCtrl.yaw += normalizeAngleDelta(CamCtrl.filtYaw, CamCtrl.yaw) * a2

        if CamCtrl.manualHoldTimer > 0 then
            CamCtrl.manualHoldTimer = math.max(0, CamCtrl.manualHoldTimer - dt)
        elseif not CamCtrl.isDragging then
            local decay = 1 - math.exp(-2.0 * dt)
            CamCtrl.manualYawOffset *= (1 - decay)
            CamCtrl.manualPitchOffset *= (1 - decay)
        end

        local targetY = rootPos.Y + 1.85
        CamCtrl.focusY = (CamCtrl.focusY or targetY) + (targetY - (CamCtrl.focusY or targetY)) * (1 - math.exp(-7.5 * dt))
        local rawFocus = Vector3.new(rootPos.X, CamCtrl.focusY, rootPos.Z)
        CamCtrl.focusPos = (CamCtrl.focusPos or rawFocus):Lerp(rawFocus, 1 - math.exp(-16.0 * dt))

        local finalYaw = CamCtrl.yaw + CamCtrl.manualYawOffset
        local finalPitch = math.clamp(CamCtrl.pitch + CamCtrl.manualPitchOffset, -1.1, 0.6)
        local camRot = CFrame.fromEulerAnglesYXZ(finalPitch, finalYaw, 0)
        local idealDist = math.max(CFG.SmoothCamDist, 16.0)
        local idealOffset = camRot:VectorToWorldSpace(Vector3.new(CamCtrl.side, 0, idealDist))

        local hit = workspace:Raycast(CamCtrl.focusPos, idealOffset, CharCache.rayParams)
        local targetDist = hit and math.max(3.0, (hit.Position - CamCtrl.focusPos).Magnitude - 0.7) or idealDist
        CamCtrl.dist += (targetDist - CamCtrl.dist) * (1 - math.exp(-6.0 * dt))

        local pivotPos = CamCtrl.focusPos + camRot:VectorToWorldSpace(Vector3.new(CamCtrl.side, 0, 0))
        local finalCamPos = CamCtrl.focusPos + camRot:VectorToWorldSpace(Vector3.new(CamCtrl.side, 0, CamCtrl.dist))
        cc.Focus = CFrame.new(pivotPos)
        cc.CFrame = CFrame.lookAt(finalCamPos, pivotPos)
    end)
end

function Core.applyPlaybackCameraMode()
    if CFG.PlaybackMode == "Smooth Follow" then
        startSmoothFollowCamera()
    elseif CFG.PlaybackMode == "Sesuai Recordan" then
        startRecordedCamera()
    elseif CFG.PlaybackMode == "Cinematic" then
        startCinematicCamera()
    else
        Core.stopCustomCamera()
    end
end

-- ==========================================
-- 12. SMART WALK-TO-NEAREST + ULTRA-SMOOTH 1:1 PLAYBACK ENGINE
-- ==========================================
local function computeSmartWaypoints(startPos, goalPos)
    local delta = goalPos - startPos
    local dist = delta.Magnitude
    if dist < 4.0 then
        return { { Position = goalPos, Action = Enum.PathWaypointAction.Walk } }
    end

    local origin = startPos + Vector3.new(0, 1.2, 0)
    local rayGoal = goalPos + Vector3.new(0, 1.2, 0)
    local rayVec = rayGoal - origin
    local hit = workspace:Raycast(origin, rayVec, CharCache.rayParams)
    if not hit and math.abs(delta.Y) <= 4.0 and dist <= 45.0 then
        return { { Position = goalPos, Action = Enum.PathWaypointAction.Walk } }
    end

    local ok, waypoints = pcall(function()
        local path = PathfindingService:CreatePath({
            AgentRadius = 2.0,
            AgentHeight = 5.0,
            AgentCanJump = true,
            WaypointSpacing = 4.5,
        })
        path:ComputeAsync(startPos, goalPos)
        if path.Status == Enum.PathStatus.Success or path.Status == Enum.PathStatus.ClosestNoPath then
            return path:GetWaypoints()
        end
        return nil
    end)

    if ok and type(waypoints) == "table" and #waypoints >= 2 then
        local out = {}
        for i = 2, #waypoints do
            out[#out + 1] = waypoints[i]
        end
        out[#out + 1] = { Position = goalPos, Action = Enum.PathWaypointAction.Walk }
        return out
    end

    return { { Position = goalPos, Action = Enum.PathWaypointAction.Walk } }
end

local function walkToNearest(idx, cb)
    State.approachId = (State.approachId or 0) + 1
    local myToken = State.approachId

    local c, h, m = char(), hrp(), hum()
    if not (c and h and m) then
        State.approaching = false
        PathSys.hideResumeTarget()
        Core.updateFloating()
        return
    end

    unsitCharacter()
    ensureAnimateActive()
    applyClimbingStateRule(m, true, true)
    controlsOff()

    local targetFrame = State.frames[idx]
    if not targetFrame then
        State.approaching = false
        PathSys.hideResumeTarget()
        controlsOn()
        Core.updateFloating()
        return
    end

    local targetPos = targetFrame.cf.Position
    State.approachTargetT = targetFrame.t or 0
    State.approachTargetIdx = idx
    State.approachDist = (targetPos - h.Position).Magnitude

    h.Anchored = false
    m.PlatformStand = false
    m.AutoRotate = true
    if not isAirborneNow() then
        m:ChangeState(Enum.HumanoidStateType.Running)
    end

    local injectedWS = injectRecordedSpeedAndTool(targetFrame)
    PathSys.showResumeTarget(h.Position, targetPos)

    State.approaching = true
    Core.updateFloating()

    task.spawn(function()
        local waypoints = computeSmartWaypoints(h.Position, targetPos)
        local wpIdx = 1

        local stuckTimer = 0
        local lastCheckPos = h.Position
        local lastCheckTick = os.clock()
        local lastJumpTime = 0
        local rerouteCount = 0

        while State.approachId == myToken and State.playing and not State.paused and not State.destroyed do
            RunService.Heartbeat:Wait()

            if State.approachId ~= myToken or not State.playing or State.paused or State.destroyed then
                break
            end

            local cc, hh, mm = char(), hrp(), hum()
            if not (cc and hh and mm) then break end

            if mm.Sit then unsitCharacter() end
            ensureAnimateActive()

            if CFG.SkipClimbing and mm:GetState() == Enum.HumanoidStateType.Climbing then
                mm:ChangeState(Enum.HumanoidStateType.Running)
            end

            if not Anim.controlsDisabled then
                controlsOff()
            end

            injectedWS = getRecordedTargetWalkSpeed(targetFrame)
            if math.abs(mm.WalkSpeed - injectedWS) > 0.25 then
                mm.WalkSpeed = injectedWS
                ReplayState.overwroteWalkSpeed = true
            end

            local curPos = hh.Position
            local finalDiff = targetPos - curPos
            local finalFlatDist = Vector3.new(finalDiff.X, 0, finalDiff.Z).Magnitude
            local finalVertDist = math.abs(finalDiff.Y)
            State.approachDist = finalFlatDist

            PathSys.showResumeTarget(curPos, targetPos)

            local arrivalRadius = math.clamp(1.8 + (injectedWS / 34.0), 1.8, 2.8)
            if finalFlatDist <= arrivalRadius and finalVertDist <= 3.5 then
                break
            end

            local curWp = waypoints[wpIdx] or { Position = targetPos, Action = Enum.PathWaypointAction.Walk }
            local wpPos = curWp.Position
            local wpDiff = wpPos - curPos
            local wpFlat = Vector3.new(wpDiff.X, 0, wpDiff.Z)
            local wpFlatDist = wpFlat.Magnitude

            if wpIdx < #waypoints and wpFlatDist <= 2.4 and math.abs(wpDiff.Y) <= 4.0 then
                wpIdx += 1
                curWp = waypoints[wpIdx]
                wpPos = curWp.Position
                wpDiff = wpPos - curPos
                wpFlat = Vector3.new(wpDiff.X, 0, wpDiff.Z)
                wpFlatDist = wpFlat.Magnitude
            end

            hh.Anchored = false
            mm.PlatformStand = false
            mm.AutoRotate = true

            if not isAirborneNow() and mm:GetState() ~= Enum.HumanoidStateType.Running then
                mm:ChangeState(Enum.HumanoidStateType.Running)
            end

            if wpFlatDist > 0.05 then
                local moveDir = wpFlat.Unit

                if stuckTimer > 0.45 then
                    local sideSign = (rerouteCount % 2 == 0) and 1 or -1
                    local sideVec = Vector3.new(-moveDir.Z * sideSign, 0, moveDir.X * sideSign)
                    moveDir = (moveDir + sideVec * 0.75).Unit
                end

                mm:Move(moveDir, false)

                local lowRay = workspace:Raycast(curPos - Vector3.new(0, 1.3, 0), moveDir * 3.0, CharCache.rayParams)
                local midRay = workspace:Raycast(curPos + Vector3.new(0, 0.25, 0), moveDir * 3.0, CharCache.rayParams)
                local needJump = (curWp.Action == Enum.PathWaypointAction.Jump)
                    or (lowRay ~= nil or midRay ~= nil)
                    or (wpDiff.Y > 1.4 and wpFlatDist < 8.5)

                if needJump and not isAirborneNow() and (os.clock() - lastJumpTime > 0.32) then
                    lastJumpTime = os.clock()
                    mm.Jump = true
                end
            else
                mm:Move(Vector3.zero, false)
                if wpDiff.Y > 1.4 and not isAirborneNow() and (os.clock() - lastJumpTime > 0.32) then
                    lastJumpTime = os.clock()
                    mm.Jump = true
                end
            end

            local now = os.clock()
            if now - lastCheckTick >= 0.35 then
                local movedDist = (curPos - lastCheckPos).Magnitude
                lastCheckPos = curPos
                lastCheckTick = now

                if movedDist < 0.35 then
                    stuckTimer += 0.35
                    if not isAirborneNow() and (now - lastJumpTime > 0.32) then
                        lastJumpTime = now
                        mm.Jump = true
                    end
                    if stuckTimer >= 1.05 then
                        stuckTimer = 0
                        rerouteCount += 1
                        if rerouteCount >= 6 then
                            break
                        end
                        if rerouteCount % 2 == 1 then
                            waypoints = computeSmartWaypoints(curPos, targetPos)
                            wpIdx = 1
                        elseif idx < #State.frames - 1 then
                            idx = math.min(#State.frames - 1, idx + 3)
                            targetFrame = State.frames[idx]
                            targetPos = targetFrame.cf.Position
                            State.approachTargetT = targetFrame.t or 0
                            State.approachTargetIdx = idx
                            waypoints = computeSmartWaypoints(curPos, targetPos)
                            wpIdx = 1
                        end
                    end
                else
                    stuckTimer = 0
                end
            end
        end

        PathSys.hideResumeTarget()
        if State.approachId ~= myToken then return end

        State.approaching = false
        Core.updateFloating()
        if State.approachId == myToken and State.playing and not State.paused and not State.destroyed then
            cb(idx)
        end
    end)
end

local function disconnectPlayLoops()
    if State.playConn then
        State.playConn:Disconnect()
        State.playConn = nil
    end
    if State.stepConn then
        State.stepConn:Disconnect()
        State.stepConn = nil
    end
    if State.renderConn then
        State.renderConn:Disconnect()
        State.renderConn = nil
    end
end

local function beginReplay(idx)
    local c, h, m = char(), hrp(), hum()
    if not (c and h and m) then
        State.playing = false
        Core.updateFloating()
        return
    end
    if not State.frames or #State.frames < 2 then
        State.playing = false
        Core.updateFloating()
        notify("Gagal Playback", "Jalur rekaman kosong atau terlalu pendek.", "alert-circle")
        return
    end

    idx = math.clamp(math.floor(idx or 1), 1, #State.frames)
    if idx >= #State.frames then
        idx = math.max(1, #State.frames - 1)
    end

    PathSys.hideResumeTarget()
    controlsOff()
    Core.equipRecordedTool()

    State.duration = math.max(State.frames[#State.frames].t, 0.05)
    State.playT = math.clamp(State.frames[idx].t, 0, math.max(0, State.duration - 0.05))
    State.lastInterpIdx = idx

    local startFrame = State.frames[idx]
    injectRecordedSpeedAndTool(startFrame)
    setReplayPhysics(true, startFrame)
    ReplayState.wasAir = startFrame.isAir == true
    ReplayState.lastJumpTick = 0
    ReplayState.lastStateEnum = nil
    ReplayState.currentTimeScale = 1.0

    Core.applyPlaybackCameraMode()
    disconnectPlayLoops()

    local lastRenderTick = os.clock()
    local curEng = CFG.ReplayEngine

    if curEng == "1. Direct CFrame (RenderStepped 100%)"
        or curEng == "3. Hybrid (Velocity Pos + CFrame Rot)"
        or curEng == "1:1 Exact Replay (Presisi)"
        or curEng == "Relative Surface-Lock"
        or isPhysicsConstraintEngine(curEng) then

        if curEng ~= "1:1 Exact Replay (Presisi)" then
            State.stepConn = RunService.Stepped:Connect(function()
                if not State.playing or State.paused or State.approaching then return end
                local hh = CharCache.hrp
                if hh and hh.Parent and ReplayState.targetCF then
                    hh.AssemblyAngularVelocity = Vector3.zero
                    if CFG.ReplayEngine == "3. Hybrid (Velocity Pos + CFrame Rot)" then
                        local rotOnly = ReplayState.targetCF - ReplayState.targetCF.Position
                        hh.CFrame = CFrame.new(hh.Position) * rotOnly
                    else
                        hh.CFrame = ReplayState.targetCF
                    end
                end
            end)
        end

        State.renderConn = RunService.RenderStepped:Connect(function()
            if not State.playing or State.paused or State.approaching then return end
            local hh = CharCache.hrp
            if hh and hh.Parent and ReplayState.targetCF then
                local now = os.clock()
                local subDt = math.max(now - lastRenderTick, 0)
                lastRenderTick = now
                local predT = math.min(State.duration, State.playT + subDt * ReplayState.currentTimeScale)
                local predF = interp(predT)
                local eng = CFG.ReplayEngine
                if eng == "3. Hybrid (Velocity Pos + CFrame Rot)" then
                    local refCF = predF and predF.cf or ReplayState.targetCF
                    local rotOnly = refCF - refCF.Position
                    hh.CFrame = CFrame.new(hh.Position) * rotOnly
                elseif predF and (eng == "1. Direct CFrame (RenderStepped 100%)" or eng == "1:1 Exact Replay (Presisi)" or isPhysicsConstraintEngine(eng)) then
                    hh.CFrame = predF.cf
                    if ReplayState.alignPosition and ReplayState.alignOrientation then
                        ReplayState.alignPosition.Position = predF.cf.Position
                        ReplayState.alignOrientation.CFrame = predF.cf
                    end
                else
                    hh.CFrame = ReplayState.targetCF
                end
            end
        end)
    end

    State.playConn = RunService.Heartbeat:Connect(function(rawDt)
        if not State.playing or State.paused or State.approaching then return end
        local cc, hh, mm = char(), hrp(), hum()
        if not (cc and hh and mm) then return end

        if mm.Sit then unsitCharacter() end
        ensureAnimateActive()
        if CFG.SkipClimbing and mm:GetState() == Enum.HumanoidStateType.Climbing then
            mm:ChangeState(Enum.HumanoidStateType.Running)
        end

        local curF = interp(State.playT)
        if not curF then return end

        -- Tanpa clamping yang menyebabkan slow-motion saat frame drop
        local effectiveDt = math.max(rawDt, 1 / 240)
        lastRenderTick = os.clock()

        local targetTimeScale = 1.0
        local recWS = math.max(curF.ws or 16, 8)
        if not curF.isAir and not curF.isClimb then
            if CFG.AccelMode == "Smooth Boost (1.20x)" then
                targetTimeScale = 1.20
            elseif CFG.AccelMode == "Custom Constant Speed" then
                local customSpd = math.max(CFG.StableTargetSpeed or 16.0, 10.0)
                targetTimeScale = math.clamp(customSpd / recWS, 0.75, 2.5)
            end
        end

        local timeScale = targetTimeScale
        ReplayState.currentTimeScale = timeScale

        State.playT += (effectiveDt * timeScale)

        if State.playT >= State.duration then
            State.playT = State.duration
            if State.loop then
                -- Loop boundary: teleport directly to the first recorded frame.
                -- Do not use walkToNearest here; it caused a slow walk-back
                -- (and could restart from an intermediate point) between loops.
                State.playT = 0
                State.lastInterpIdx = 1
                local firstF = State.frames[1]
                ReplayState.replayStartTick = os.clock()
                ReplayState.targetCF = firstF.cf
                ReplayState.targetCamYaw = firstF.camYaw
                ReplayState.targetCamPitch = firstF.camPitch
                ReplayState.targetCamDist = firstF.camDist
                ReplayState.targetCamSide = firstF.camSide
                ReplayState.lastPos = firstF.cf.Position
                ReplayState.smoothVel = Vector3.zero
                ReplayState.wasAir = false
                ReplayState.lastStateEnum = nil
                ReplayState.lastJumpTick = 0

                -- Apply the start transform for every replay engine, not only
                -- the physics-constraint engine, so the next Heartbeat begins
                -- from the actual route start.
                hh.AssemblyLinearVelocity = Vector3.zero
                hh.AssemblyAngularVelocity = Vector3.zero
                hh.CFrame = firstF.cf
                if ReplayState.alignPosition and ReplayState.alignOrientation then
                    ReplayState.alignPosition.Position = firstF.cf.Position
                    ReplayState.alignOrientation.CFrame = firstF.cf
                end
                Core.equipRecordedTool()
            else
                State.completedFlashUntil = os.clock() + 1.8
                Core.stopPlayback()
                return
            end
        end

        local f = interp(State.playT)
        if not f then return end

        local engine = CFG.ReplayEngine
        local exactCF = f.cf

        ReplayState.targetCF = exactCF
        ReplayState.targetCamYaw = f.camYaw
        ReplayState.targetCamPitch = f.camPitch
        ReplayState.targetCamDist = f.camDist
        ReplayState.targetCamSide = f.camSide

        local stateStr = f.state or ""
        local allowClimb = (not CFG.SkipClimbing) and (f.isClimb == true)
        local recordedWS = getRecordedTargetWalkSpeed(f)

        if not isPhysicsConstraintEngine(engine) and (ReplayState.alignPosition or ReplayState.alignOrientation) then
            cleanupPhysicsReplayObjects()
        end
        if engine ~= "TweenService Micro-Step" and ReplayState.activeTween then
            pcall(function() ReplayState.activeTween:Cancel() end)
            ReplayState.activeTween = nil
            ReplayState.lastTweenIdx = nil
        end

        local flatMove = Vector3.new(f.vel.X, 0, f.vel.Z)
        local flatSpd = flatMove.Magnitude

        -- ENGINE 1: Direct CFrame
        if engine == "1. Direct CFrame (RenderStepped 100%)" then
            mm.PlatformStand = false
            mm.AutoRotate = false
            hh.Anchored = false
            hh.AssemblyLinearVelocity = Vector3.zero
            hh.AssemblyAngularVelocity = Vector3.zero
            hh.CFrame = exactCF
            ReplayState.lastPos = exactCF.Position
            syncAvatarLocomotionAnim(mm, f, flatMove, math.max(flatSpd, recordedWS), allowClimb, stateStr)
            ReplayState.wasAir = f.isAir == true

        -- ENGINE 3: Hybrid (Velocity Pos + CFrame Rot)
        elseif engine == "3. Hybrid (Velocity Pos + CFrame Rot)" then
            mm.PlatformStand = false
            mm.AutoRotate = false
            hh.Anchored = false
            hh.AssemblyAngularVelocity = Vector3.zero

            local targetPos = exactCF.Position
            local rotOnly = exactCF - targetPos
            local posDiff = targetPos - hh.Position
            local stepVel = posDiff / effectiveDt
            if stepVel.Magnitude > 150 then
                hh.CFrame = exactCF
                stepVel = f.vel * timeScale
            else
                hh.CFrame = CFrame.new(hh.Position) * rotOnly
            end
            hh.AssemblyLinearVelocity = stepVel

            local stepFlat = Vector3.new(stepVel.X, 0, stepVel.Z)
            mm.WalkSpeed = math.clamp(math.max(stepFlat.Magnitude, recordedWS), 8, 140)
            ReplayState.overwroteWalkSpeed = true
            syncAvatarLocomotionAnim(mm, f, stepFlat, math.max(stepFlat.Magnitude, recordedWS), allowClimb, stateStr)
            ReplayState.lastPos = targetPos
            ReplayState.wasAir = f.isAir == true

        -- ENGINE 1:1 EXACT: RenderStepped is the sole CFrame writer; Heartbeat handles timing/animation only.
        elseif engine == "1:1 Exact Replay (Presisi)" then
            mm.PlatformStand = false
            mm.AutoRotate = false
            hh.Anchored = false
            hh.AssemblyLinearVelocity = Vector3.zero
            hh.AssemblyAngularVelocity = Vector3.zero
            mm.WalkSpeed = math.clamp(recordedWS, 8, 140)
            ReplayState.overwroteWalkSpeed = true
            syncAvatarLocomotionAnim(mm, f, flatMove, math.max(flatSpd, recordedWS), allowClimb, stateStr)
            ReplayState.lastPos = exactCF.Position
            ReplayState.wasAir = f.isAir == true

        -- ENGINE RELATIVE SURFACE-LOCK: preserve the known-good heartbeat/physics-follow behavior.
        elseif engine == "Relative Surface-Lock" then
            local exactPos = exactCF.Position
            local prevPos = ReplayState.lastPos or hh.Position
            local rawStepVel = (exactPos - prevPos) / effectiveDt
            if rawStepVel.Magnitude > 140 then
                rawStepVel = f.vel * timeScale
            end
            ReplayState.lastPos = exactPos
            ReplayState.smoothVel = rawStepVel

            local moveVec = Vector3.new(rawStepVel.X, 0, rawStepVel.Z)
            local moveSpd = moveVec.Magnitude

            mm.PlatformStand = false
            mm.AutoRotate = false
            mm.WalkSpeed = math.clamp(math.max(moveSpd, recordedWS), 8, 140)
            ReplayState.overwroteWalkSpeed = true
            syncAvatarLocomotionAnim(mm, f, moveVec, math.max(moveSpd, recordedWS), allowClimb, stateStr)
            ReplayState.wasAir = f.isAir == true

            hh.Anchored = false
            hh.AssemblyAngularVelocity = Vector3.zero
            hh.AssemblyLinearVelocity = rawStepVel
            hh.CFrame = exactCF

        -- ENGINE 2: Physics Constraint (AlignPosition + Rigid Align 100%)
        elseif isPhysicsConstraintEngine(engine) then
            local isRigidMode = (engine == "2. Physics Constraint (Rigid Align 100%)")
            if not (ReplayState.alignPosition and ReplayState.alignPosition.Parent) then
                setupPhysicsConstraintReplay(hh, exactCF, isRigidMode)
            end
            mm.PlatformStand = false
            mm.AutoRotate = false
            hh.Anchored = false
            hh.AssemblyAngularVelocity = Vector3.zero

            if ReplayState.alignPosition and ReplayState.alignOrientation then
                ReplayState.alignPosition.RigidityEnabled = isRigidMode
                ReplayState.alignPosition.MaxVelocity = math.huge
                ReplayState.alignPosition.Responsiveness = 200
                ReplayState.alignPosition.Position = exactCF.Position
                ReplayState.alignOrientation.RigidityEnabled = isRigidMode
                ReplayState.alignOrientation.CFrame = exactCF
                ReplayState.alignOrientation.Responsiveness = 200
            end

            mm.WalkSpeed = math.clamp(recordedWS, 8, 140)
            ReplayState.overwroteWalkSpeed = true
            syncAvatarLocomotionAnim(mm, f, flatMove, math.max(flatSpd, recordedWS), allowClimb, stateStr)
            ReplayState.wasAir = f.isAir == true

        -- ENGINE Velocity PD Controller
        elseif engine == "Velocity PD Controller (Anti-Cheat)" then
            mm.PlatformStand = false
            mm.AutoRotate = true
            hh.Anchored = false

            local curPos = hh.Position
            local goalPos = exactCF.Position
            local posErr = goalPos - curPos
            local flatErr = Vector3.new(posErr.X, 0, posErr.Z)
            local flatDist = flatErr.Magnitude

            local curVel = hh.AssemblyLinearVelocity
            local targetVel = f.vel * timeScale
            local kp, kd = 12.0, 0.35

            local desiredXZ = Vector3.new(posErr.X * kp + (targetVel.X - curVel.X) * kd, 0, posErr.Z * kp + (targetVel.Z - curVel.Z) * kd)
            local targetSpdFloor = recordedWS * timeScale
            local maxSpd = math.clamp(targetSpdFloor * 1.45, 16, 150)
            if desiredXZ.Magnitude > maxSpd then
                desiredXZ = desiredXZ.Unit * maxSpd
            elseif flatDist > 0.15 and desiredXZ.Magnitude < targetSpdFloor then
                desiredXZ = flatErr.Unit * targetSpdFloor
            end

            local isJumpFrame = (string.find(stateStr, "Jumping", 1, true) ~= nil) or (f.vel.Y > 6.5 and f.isAir)
            if isJumpFrame and not ReplayState.wasAir and os.clock() - ReplayState.lastJumpTick > 0.24 then
                ReplayState.lastJumpTick = os.clock()
                mm.Jump = true
                mm:ChangeState(Enum.HumanoidStateType.Jumping)
            end
            ReplayState.wasAir = f.isAir == true

            local nextY = curVel.Y
            if allowClimb or f.isAir then
                local rawNextY = posErr.Y * 7.5 + targetVel.Y * 0.75
                nextY = curVel.Y + (math.clamp(rawNextY, -65, 65) - curVel.Y) * math.clamp(effectiveDt * 18.0, 0.2, 0.85)
            end

            hh.AssemblyLinearVelocity = Vector3.new(desiredXZ.X, nextY, desiredXZ.Z)
            mm.WalkSpeed = math.clamp(recordedWS, 8, 140)
            ReplayState.overwroteWalkSpeed = true
            syncAvatarLocomotionAnim(mm, f, flatErr, math.max(desiredXZ.Magnitude, recordedWS), allowClimb, stateStr)

        -- ENGINE TweenService Micro-Step
        elseif engine == "TweenService Micro-Step" then
            mm.PlatformStand = false
            mm.AutoRotate = false
            hh.Anchored = false
            hh.AssemblyLinearVelocity = Vector3.zero
            hh.AssemblyAngularVelocity = Vector3.zero

            local curIdx = State.lastInterpIdx
            local nextF = State.frames[math.min(curIdx + 1, #State.frames)]
            if nextF and ReplayState.lastTweenIdx ~= curIdx then
                ReplayState.lastTweenIdx = curIdx
                if ReplayState.activeTween then
                    pcall(function() ReplayState.activeTween:Cancel() end)
                end
                local segSpan = math.max((nextF.t - State.playT) / math.max(timeScale, 0.25), 1 / 60)
                local twInfo = TweenInfo.new(segSpan, Enum.EasingStyle.Linear, Enum.EasingDirection.Out)
                local okTw, tw = pcall(function()
                    return TweenService:Create(hh, twInfo, { CFrame = nextF.cf })
                end)
                if okTw and tw then
                    ReplayState.activeTween = tw
                    tw:Play()
                end
            end

            mm.WalkSpeed = math.clamp(recordedWS, 8, 140)
            syncAvatarLocomotionAnim(mm, f, flatMove, recordedWS, allowClimb, stateStr)
            ReplayState.wasAir = f.isAir == true

        -- ENGINE Natural Humanoid
        else
            mm.PlatformStand = false
            mm.AutoRotate = true

            local curPos = hh.Position
            local goalPos = exactCF.Position
            local delta = goalPos - curPos
            local flatDelta = Vector3.new(delta.X, 0, delta.Z)
            local flatDist = flatDelta.Magnitude

            local isJumpFrame = (string.find(stateStr, "Jumping", 1, true) ~= nil) or (f.vel.Y > 6.5 and f.isAir)
            if isJumpFrame and not ReplayState.wasAir and os.clock() - ReplayState.lastJumpTick > 0.24 then
                ReplayState.lastJumpTick = os.clock()
                mm.Jump = true
                mm:ChangeState(Enum.HumanoidStateType.Jumping)
            end
            ReplayState.wasAir = f.isAir == true

            local baseWalk = recordedWS * timeScale
            if allowClimb then
                local moveDir = (flatDist > 0.05) and flatDelta.Unit or Vector3.new(exactCF.LookVector.X, 0, exactCF.LookVector.Z)
                mm:Move(moveDir, false)
                local curVel = hh.AssemblyLinearVelocity
                hh.AssemblyLinearVelocity = Vector3.new(curVel.X, math.clamp(delta.Y * 12, -24, 24), curVel.Z)
            else
                mm.WalkSpeed = math.clamp(baseWalk, 8, 140)
                ReplayState.overwroteWalkSpeed = true
                if flatDist > 0.12 then
                    local moveDir = flatDelta.Unit
                    mm:Move(moveDir, false)
                    local curVel = hh.AssemblyLinearVelocity
                    local curFlat = math.sqrt(curVel.X * curVel.X + curVel.Z * curVel.Z)
                    if curFlat < baseWalk * 0.98 then
                        hh.AssemblyLinearVelocity = Vector3.new(moveDir.X * baseWalk, curVel.Y, moveDir.Z * baseWalk)
                    end
                else
                    mm:Move(Vector3.zero, false)
                end
            end
            syncAvatarLocomotionAnim(mm, f, flatDelta, baseWalk, allowClimb, stateStr)
        end
    end)
    Core.updateFloating()
end

function Core.startPlayback()
    if State.recording then Core.stopRecording() end
    if not Core.ensureFramesLoaded() then
        notify("Belum Ada Route", "Rekam jalur terlebih dahulu sebelum memulai playback.", "alert-circle")
        if UI.dockPlaySub then
            UI.dockPlaySub.Text = "Kosong"
            task.delay(1.1, function() Core.updateFloating() end)
        end
        return
    end
    local c, h, m = char(), hrp(), hum()
    if not (c and h and m) then return end

    State.approachId = (State.approachId or 0) + 1
    disconnectPlayLoops()
    Core.stopCustomCamera()

    ensureAnimateActive()
    applyClimbingStateRule(m, true, true)
    State.playing = true
    State.paused = false
    State.approaching = false
    State.playT = 0
    State.lastInterpIdx = 1

    if CFG.ShowPath and PathSys.activeCyl == 0 and #getVisualFrames() >= 2 then
        PathSys.draw(getVisualFrames())
    end
    Core.updateFloating()

    local startDist = (State.frames[1].cf.Position - h.Position).Magnitude
    if startDist <= 6.0 then
        beginReplay(1)
    else
        walkToNearest(1, function(i)
            beginReplay(i)
        end)
    end
end

function Core.resumeNearest()
    if State.recording then Core.stopRecording() end
    if not Core.ensureFramesLoaded() then
        notify("Belum Ada Route", "Rekam jalur terlebih dahulu sebelum melakukan resume.", "alert-circle")
        if UI.dockResumeSub then
            UI.dockResumeSub.Text = "Kosong"
            task.delay(1.1, function() Core.updateFloating() end)
        end
        return
    end
    local c, h, m = char(), hrp(), hum()
    if not (c and h and m) then return end

    State.approachId = (State.approachId or 0) + 1
    disconnectPlayLoops()
    Core.stopCustomCamera()
    cleanupReplayState()

    ensureAnimateActive()
    applyClimbingStateRule(m, true, true)
    State.playing = true
    State.paused = false
    State.approaching = false

    if CFG.ShowPath and PathSys.activeCyl == 0 and #getVisualFrames() >= 2 then
        PathSys.draw(getVisualFrames())
    end
    Core.updateFloating()

    local idx = findResumeIndex(h.Position)
    local distToNearest = (State.frames[idx].cf.Position - h.Position).Magnitude
    if distToNearest <= 2.2 then
        beginReplay(idx)
    else
        walkToNearest(idx, function(i)
            beginReplay(i)
        end)
    end
end

function Core.pausePlayback()
    if not State.playing then return end
    if not State.paused then
        State.approachId = (State.approachId or 0) + 1
        State.paused = true
        State.approaching = false
        PathSys.hideResumeTarget()
        disconnectPlayLoops()
        Core.stopCustomCamera()
        setReplayPhysics(false)
        ensureAnimateActive()
        controlsOn()
        Core.updateFloating()
    else
        Core.resumeNearest()
    end
end

function Core.togglePlayPause()
    local now = os.clock()
    if now - State.lastToggleTick < 0.22 then return end
    State.lastToggleTick = now

    if State.playing then
        Core.pausePlayback()
    else
        Core.startPlayback()
    end
end

function Core.stopPlayback()
    State.approachId = (State.approachId or 0) + 1
    State.playing = false
    State.paused = false
    State.approaching = false
    State.lastInterpIdx = 1
    PathSys.hideResumeTarget()
    disconnectPlayLoops()
    Core.stopCustomCamera()
    setReplayPhysics(false)
    ensureAnimateActive()
    controlsOn()

    if CFG.ShowPath and not State.recording and PathSys.activeCyl == 0 and #State.frames >= 2 then
        PathSys.draw(getVisualFrames())
    end

    Core.updateFloating()
    if State.completedFlashUntil > os.clock() then
        task.delay(1.85, function()
            if not State.playing and not State.destroyed then
                State.playT = 0
                Core.updateFloating()
            end
        end)
    else
        State.playT = 0
        Core.updateFloating()
    end
end

-- ==========================================
-- 13. WINDUI WINDOW
-- ==========================================
local Window
do
    local cam = workspace.CurrentCamera
    local vp = cam and cam.ViewportSize or Vector2.new(800, 450)
    local winW = math.clamp(math.floor(vp.X - 40), 420, 540)
    local winH = math.clamp(math.floor(vp.Y - 48), 270, 390)

    Window = WindUI:CreateWindow({
        Title = "ELANG HUB",
        Author = "v2.8 • PlaceId: " .. tostring(game.PlaceId),
        Folder = "ElangHub",
        Size = UDim2.fromOffset(winW, winH),
        Theme = "Dark",
        Transparent = true,
        Resizable = true,
        HideSearchBar = true,
        SideBarWidth = 135,
    })
end

function Core.setMainWindowVisible(visible)
    if State.uiOpen == visible then return end
    State.uiOpen = visible
    pcall(function()
        if visible then
            if Window.Open then Window:Open() elseif Window.Toggle then Window:Toggle() end
        else
            if Window.Close then Window:Close() elseif Window.Toggle then Window:Toggle() end
        end
    end)
    Core.updateFloating()
end

function Core.toggleMainWindow()
    local now = os.clock()
    if now - State.lastUiToggleTick < 0.25 then return end
    State.lastUiToggleTick = now
    Core.setMainWindowVisible(not State.uiOpen)
end

-- ==========================================
-- 14. SQUARE TOP-LEFT DOCK & TRANSPARENT CIRCLE RECORD DOCK (NO MEMORY LEAK)
-- ==========================================
local DockGui = Instance.new("ScreenGui")
DockGui.Name = "ElangHubDock"
DockGui.ResetOnSpawn = false
DockGui.IgnoreGuiInset = true
DockGui.DisplayOrder = 999
DockGui.Enabled = CFG.ShowDock
safeParentGui(DockGui)

local DockFrame = Instance.new("Frame")
DockFrame.Name = "DockPanel"
DockFrame.Size = UDim2.fromOffset(176, 176)
DockFrame.Position = UDim2.new(0, 14, 0, 14)
DockFrame.BackgroundColor3 = Color3.fromRGB(14, 16, 22)
DockFrame.BackgroundTransparency = 0.08
DockFrame.BorderSizePixel = 0
DockFrame.Parent = DockGui

local DockCorner = Instance.new("UICorner")
DockCorner.CornerRadius = UDim.new(0, 12)
DockCorner.Parent = DockFrame

local DockStroke = Instance.new("UIStroke")
DockStroke.Color = Color3.fromRGB(62, 68, 86)
DockStroke.Thickness = 1.2
DockStroke.Parent = DockFrame

-- Fixed Drag Binder (Zero Memory Leak — single InputEnded connection)
local function bindDrag(targetFrame, handle)
    local dragging = false
    local dragInput, dragStart, startPos

    trackDockConn(handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = targetFrame.Position
        end
    end))

    trackDockConn(handle.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            dragInput = input
        end
    end))

    trackDockConn(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end))

    trackDockConn(UserInputService.InputChanged:Connect(function(input)
        if input == dragInput and dragging then
            local delta = input.Position - dragStart
            targetFrame.Position = UDim2.new(
                startPos.X.Scale,
                startPos.X.Offset + delta.X,
                startPos.Y.Scale,
                startPos.Y.Offset + delta.Y
            )
        end
    end))
end

local DragGrip = Instance.new("TextButton")
DragGrip.Name = "DragGrip"
DragGrip.Size = UDim2.new(1, -12, 0, 16)
DragGrip.Position = UDim2.new(0, 6, 0, 4)
DragGrip.BackgroundTransparency = 1
DragGrip.FontFace = FONTS.Bold
DragGrip.Text = "═══ ELANG ═══"
DragGrip.TextColor3 = Color3.fromRGB(145, 155, 178)
DragGrip.TextSize = 9
DragGrip.AutoButtonColor = false
DragGrip.Parent = DockFrame
bindDrag(DockFrame, DragGrip)

-- Speedometer & Telemetry Box
local SpeedBox = Instance.new("TextButton")
SpeedBox.Name = "SpeedometerBox"
SpeedBox.Size = UDim2.new(1, -16, 0, 40)
SpeedBox.Position = UDim2.new(0, 8, 0, 22)
SpeedBox.BackgroundColor3 = Color3.fromRGB(22, 25, 34)
SpeedBox.BorderSizePixel = 0
SpeedBox.Text = ""
SpeedBox.AutoButtonColor = false
SpeedBox.Active = true
SpeedBox.Parent = DockFrame
local SpeedBoxCorner = Instance.new("UICorner", SpeedBox)
SpeedBoxCorner.CornerRadius = UDim.new(0, 8)

local SpeedStroke = Instance.new("UIStroke")
SpeedStroke.Color = Color3.fromRGB(52, 58, 76)
SpeedStroke.Thickness = 1
SpeedStroke.Parent = SpeedBox

local SpeedValLbl = Instance.new("TextLabel")
SpeedValLbl.Name = "SpeedVal"
SpeedValLbl.Size = UDim2.new(1, -8, 0, 19)
SpeedValLbl.Position = UDim2.new(0, 4, 0, 3)
SpeedValLbl.BackgroundTransparency = 1
SpeedValLbl.FontFace = FONTS.ExtraBold
SpeedValLbl.Text = "0.0 SPD"
SpeedValLbl.TextColor3 = Color3.fromRGB(56, 189, 248)
SpeedValLbl.TextSize = 13
SpeedValLbl.TextXAlignment = Enum.TextXAlignment.Center
SpeedValLbl.Parent = SpeedBox

local TelemetryLbl = Instance.new("TextLabel")
TelemetryLbl.Name = "TelemetryVal"
TelemetryLbl.Size = UDim2.new(1, -8, 0, 14)
TelemetryLbl.Position = UDim2.new(0, 4, 0, 22)
TelemetryLbl.BackgroundTransparency = 1
TelemetryLbl.FontFace = FONTS.SemiBold
TelemetryLbl.Text = "0st • 0pts • 0.0s"
TelemetryLbl.TextColor3 = Color3.fromRGB(185, 194, 214)
TelemetryLbl.TextSize = 9
TelemetryLbl.TextXAlignment = Enum.TextXAlignment.Center
TelemetryLbl.Parent = SpeedBox

UI.dockSpeedLbl = SpeedValLbl
UI.dockTelemetryLbl = TelemetryLbl
UI.dockSpeedStroke = SpeedStroke

local function makeSquareDockBtn(name, x, y, w, h, bgCol, titleTxt, subTxt)
    local btn = Instance.new("TextButton")
    btn.Name = name
    btn.Size = UDim2.fromOffset(w, h)
    btn.Position = UDim2.fromOffset(x, y)
    btn.BackgroundColor3 = bgCol
    btn.BorderSizePixel = 0
    btn.Text = ""
    btn.AutoButtonColor = false
    btn.Parent = DockFrame

    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 8)
    c.Parent = btn

    local s = Instance.new("UIStroke")
    s.Color = Color3.fromRGB(255, 255, 255)
    s.Transparency = 0.86
    s.Thickness = 1
    s.Parent = btn

    local t1 = Instance.new("TextLabel")
    t1.Name = "Title"
    t1.Size = UDim2.new(1, -4, 0, 16)
    t1.Position = UDim2.new(0, 2, 0, 4)
    t1.BackgroundTransparency = 1
    t1.FontFace = FONTS.Bold
    t1.Text = titleTxt
    t1.TextColor3 = Color3.fromRGB(245, 247, 252)
    t1.TextSize = 10
    t1.Parent = btn

    local t2 = Instance.new("TextLabel")
    t2.Name = "Sub"
    t2.Size = UDim2.new(1, -4, 0, 12)
    t2.Position = UDim2.new(0, 2, 0, 19)
    t2.BackgroundTransparency = 1
    t2.FontFace = FONTS.SemiBold
    t2.Text = subTxt
    t2.TextColor3 = Color3.fromRGB(215, 222, 235)
    t2.TextSize = 8
    t2.Parent = btn

    return btn, t1, t2
end

local BtnPlay, LblPlayTitle, LblPlaySub       = makeSquareDockBtn("PlayBtn",   8,  68, 76, 36, Color3.fromRGB(34, 125, 72),  "PLAY (F)", "0.0s")
local BtnPause, LblPauseTitle, LblPauseSub    = makeSquareDockBtn("PauseBtn",  92, 68, 76, 36, Color3.fromRGB(185, 112, 24), "PAUSE",    "Jeda")
local BtnResume, LblResumeTitle, LblResumeSub = makeSquareDockBtn("ResumeBtn", 8, 110, 76, 36, Color3.fromRGB(24, 118, 175), "RES (H)",  "Dekat")
local BtnUi, LblUiTitle, LblUiSub             = makeSquareDockBtn("UiBtn",    92, 110, 76, 36, Color3.fromRGB(48, 52, 68),   "UI",       "On")

-- Bottom Row Record Button in Square Dock
local BtnRec = Instance.new("TextButton")
BtnRec.Name = "RecBtn"
BtnRec.Size = UDim2.new(1, -16, 0, 20)
BtnRec.Position = UDim2.fromOffset(8, 150)
BtnRec.BackgroundColor3 = Color3.fromRGB(165, 32, 48)
BtnRec.BorderSizePixel = 0
BtnRec.FontFace = FONTS.Bold
BtnRec.Text = "● REC (G)"
BtnRec.TextColor3 = Color3.fromRGB(255, 240, 242)
BtnRec.TextSize = 10
BtnRec.AutoButtonColor = false
BtnRec.Parent = DockFrame
Instance.new("UICorner", BtnRec).CornerRadius = UDim.new(0, 6)

local RecRingStroke = Instance.new("UIStroke")
RecRingStroke.Color = Color3.fromRGB(255, 120, 140)
RecRingStroke.Thickness = 1.0
RecRingStroke.Parent = BtnRec

-- Tombol rollback mobile: kecil, menempel di sisi kanan bulatan record.
-- Parent ke DockFrame agar ikut berpindah saat dock digeser.
local BtnMobileRollback = Instance.new("TextButton")
BtnMobileRollback.Name = "MobileRollbackBtn"
BtnMobileRollback.Size = UDim2.fromOffset(30, 30)
BtnMobileRollback.Position = UDim2.new(1, 6, 0.5, -15)
BtnMobileRollback.BackgroundColor3 = Color3.fromRGB(42, 55, 76)
BtnMobileRollback.BackgroundTransparency = 0.08
BtnMobileRollback.BorderSizePixel = 0
BtnMobileRollback.FontFace = FONTS.Bold
BtnMobileRollback.Text = "↶"
BtnMobileRollback.TextColor3 = Color3.fromRGB(235, 242, 255)
BtnMobileRollback.TextSize = 20
BtnMobileRollback.AutoButtonColor = true
BtnMobileRollback.Visible = false
BtnMobileRollback.ZIndex = 20
BtnMobileRollback.Parent = DockFrame
Instance.new("UICorner", BtnMobileRollback).CornerRadius = UDim.new(1, 0)

local MobileRollbackStroke = Instance.new("UIStroke")
MobileRollbackStroke.Color = Color3.fromRGB(105, 135, 180)
MobileRollbackStroke.Thickness = 1.1
MobileRollbackStroke.Parent = BtnMobileRollback

UI.dockRecBtn, UI.dockRecStroke                        = BtnRec, RecRingStroke
UI.dockPlayBtn, UI.dockPlayTitle, UI.dockPlaySub       = BtnPlay, LblPlayTitle, LblPlaySub
UI.dockPauseBtn, UI.dockPauseTitle, UI.dockPauseSub    = BtnPause, LblPauseTitle, LblPauseSub
UI.dockResumeBtn, UI.dockResumeTitle, UI.dockResumeSub = BtnResume, LblResumeTitle, LblResumeSub
UI.dockUiBtn, UI.dockUiTitle, UI.dockUiSub             = BtnUi, LblUiTitle, LblUiSub

local dockRecordingLayout = false
bindDrag(DockFrame, SpeedBox)

trackDockConn(SpeedBox.MouseButton1Click:Connect(function()
    if State.recording and dockRecordingLayout then
        Core.stopRecording()
    end
end))

local function setDockRecordingLayout(recording)
    recording = recording == true
    if dockRecordingLayout == recording then return end
    dockRecordingLayout = recording

    if recording then
        -- Bulat kecil TRANSPARAN di pojok kiri atas (Speedometer, Studs, Points)
        DockFrame.Size = UDim2.fromOffset(88, 88)
        DockFrame.Position = UDim2.new(0, 14, 0, 14)
        DockFrame.BackgroundColor3 = Color3.fromRGB(14, 16, 22)
        DockFrame.BackgroundTransparency = 0.62
        DockCorner.CornerRadius = UDim.new(1, 0)
        DockStroke.Color = Color3.fromRGB(255, 85, 115)
        DockStroke.Thickness = 1.4
        DragGrip.Visible = false
        BtnPlay.Visible, BtnPause.Visible, BtnResume.Visible = false, false, false
        BtnRec.Visible, BtnUi.Visible = false, false
        BtnMobileRollback.Visible = true

        SpeedBox.Visible = true
        SpeedBox.BackgroundTransparency = 1
        SpeedStroke.Enabled = false
        SpeedBox.Size = UDim2.fromOffset(80, 56)
        SpeedBox.Position = UDim2.new(0.5, -40, 0.5, -28)
        SpeedBoxCorner.CornerRadius = UDim.new(1, 0)

        SpeedValLbl.Size = UDim2.new(1, -4, 0, 22)
        SpeedValLbl.Position = UDim2.new(0, 2, 0, 4)
        SpeedValLbl.TextSize = 13
        SpeedValLbl.TextXAlignment = Enum.TextXAlignment.Center

        TelemetryLbl.Size = UDim2.new(1, -4, 0, 26)
        TelemetryLbl.Position = UDim2.new(0, 2, 0, 26)
        TelemetryLbl.TextSize = 9
        TelemetryLbl.TextWrapped = true
        TelemetryLbl.TextXAlignment = Enum.TextXAlignment.Center
    else
        -- Kotak Persegi di pojok kiri atas
        DockFrame.Size = UDim2.fromOffset(176, 176)
        DockFrame.Position = UDim2.new(0, 14, 0, 14)
        DockFrame.BackgroundColor3 = Color3.fromRGB(14, 16, 22)
        DockFrame.BackgroundTransparency = 0.08
        DockCorner.CornerRadius = UDim.new(0, 12)
        DockStroke.Color = Color3.fromRGB(62, 68, 86)
        DockStroke.Thickness = 1.2
        DragGrip.Visible = true
        BtnPlay.Visible, BtnPause.Visible, BtnResume.Visible = true, true, true
        BtnRec.Visible, BtnUi.Visible = true, true
        BtnMobileRollback.Visible = false

        SpeedBox.Visible = true
        SpeedBox.BackgroundTransparency = 0
        SpeedStroke.Enabled = true
        SpeedBox.Size = UDim2.new(1, -16, 0, 40)
        SpeedBox.Position = UDim2.new(0, 8, 0, 22)
        SpeedBoxCorner.CornerRadius = UDim.new(0, 8)

        SpeedValLbl.Size = UDim2.new(1, -8, 0, 19)
        SpeedValLbl.Position = UDim2.new(0, 4, 0, 3)
        SpeedValLbl.TextSize = 13
        SpeedValLbl.TextXAlignment = Enum.TextXAlignment.Center

        TelemetryLbl.Size = UDim2.new(1, -8, 0, 14)
        TelemetryLbl.Position = UDim2.new(0, 4, 0, 22)
        TelemetryLbl.TextSize = 9
        TelemetryLbl.TextWrapped = false
        TelemetryLbl.TextXAlignment = Enum.TextXAlignment.Center
    end
end

function Core.updateDockTimerOnly()
    local h = CharCache.hrp
    local liveSpd = 0
    if h and h.Parent then
        local v = h.AssemblyLinearVelocity
        liveSpd = math.sqrt(v.X * v.X + v.Z * v.Z)
    end

    -- Saat playback, HUD memakai kecepatan horizontal dari frame rekaman
    -- pada timestamp playback saat ini, bukan velocity fisika hasil koreksi engine.
    -- Saat recording/idle/approach, tetap tampilkan kecepatan aktual karakter.
    local displaySpd = liveSpd
    if State.playing and not State.approaching and #State.frames > 0 then
        local recordedFrame = interp(math.clamp(State.playT or 0, 0, State.duration or 0))
        if recordedFrame then
            local recordedSpeed = recordedFrame.hSpeed
            if type(recordedSpeed) == "number" and recordedSpeed == recordedSpeed then
                displaySpd = math.max(0, recordedSpeed)
            elseif recordedFrame.vel then
                local rv = recordedFrame.vel
                displaySpd = math.sqrt(rv.X * rv.X + rv.Z * rv.Z)
            end
        end
    end

    local totalDur = State.duration or 0
    local ptsCount = #State.frames
    local studsVal = math.floor((Rec.totalStuds > 0 and Rec.totalStuds or computeTotalStuds(State.frames)) + 0.5)

    if UI.dockSpeedLbl then
        UI.dockSpeedLbl.Text = string.format("%.1f SPD", displaySpd)
    end

    if State.recording then
        local tStr = formatDockTime(Rec.vTime)
        if UI.dockTelemetryLbl then
            UI.dockTelemetryLbl.Text = dockRecordingLayout
                and string.format("%d ST\n%d PTS", math.floor(Rec.totalStuds + 0.5), ptsCount)
                or string.format("%dst • %dpts • %s", math.floor(Rec.totalStuds + 0.5), ptsCount, tStr)
        end
        local blink = 0.5 + 0.5 * math.sin(os.clock() * 7.5)
        DockStroke.Color = Color3.fromRGB(255, math.floor(55 + 145 * blink), math.floor(85 + 145 * blink))
    elseif State.approaching then
        if UI.dockPlaySub then
            UI.dockPlaySub.Text = string.format("%.0fst", State.approachDist or 0)
        end
        if UI.dockResumeSub then
            UI.dockResumeSub.Text = formatDockTime(State.approachTargetT or 0)
        end
        if UI.dockTelemetryLbl then
            UI.dockTelemetryLbl.Text = string.format("%dst • %dpts • %s", studsVal, ptsCount, formatDockTime(State.approachTargetT or 0))
        end
    elseif State.playing then
        local curT = math.min(State.playT or 0, totalDur)
        if UI.dockPlaySub then
            UI.dockPlaySub.Text = formatDockTime(curT)
        end
        if UI.dockTelemetryLbl then
            UI.dockTelemetryLbl.Text = string.format("%dst • %dpts • %s", studsVal, ptsCount, formatDockTime(curT))
        end
    else
        if UI.dockTelemetryLbl then
            UI.dockTelemetryLbl.Text = string.format("%dst • %dpts • %s", studsVal, ptsCount, formatDockTime(totalDur))
        end
    end
end

function Core.updateFloating()
    setDockRecordingLayout(State.recording)
    if not UI.dockRecBtn then return end
    local totalDur = State.duration or 0
    local totalStr = formatDockTime(totalDur)

    if State.recording then
        UI.dockSpeedLbl.TextColor3 = Color3.fromRGB(255, 130, 148)
    else
        UI.dockSpeedLbl.TextColor3 = Color3.fromRGB(56, 189, 248)
    end

    if State.approaching then
        UI.dockPlayBtn.BackgroundColor3 = Color3.fromRGB(217, 119, 6)
        UI.dockPlayTitle.Text = "JALAN"
        UI.dockPlaySub.Text = string.format("%.0fst", State.approachDist or 0)
    elseif State.playing and not State.paused then
        UI.dockPlayBtn.BackgroundColor3 = Color3.fromRGB(220, 53, 69)
        UI.dockPlayTitle.Text = "STOP (F)"
        UI.dockPlaySub.Text = formatDockTime(State.playT or 0)
    elseif os.clock() < (State.completedFlashUntil or 0) then
        UI.dockPlayBtn.BackgroundColor3 = Color3.fromRGB(16, 185, 129)
        UI.dockPlayTitle.Text = "DONE"
        UI.dockPlaySub.Text = totalStr
    else
        UI.dockPlayBtn.BackgroundColor3 = Color3.fromRGB(34, 125, 72)
        UI.dockPlayTitle.Text = "PLAY (F)"
        UI.dockPlaySub.Text = totalStr
    end

    if State.playing and State.paused then
        UI.dockPauseBtn.BackgroundColor3 = Color3.fromRGB(234, 179, 8)
        UI.dockPauseTitle.Text = "PAUSED"
        UI.dockPauseSub.Text = formatDockTime(State.playT or 0)
    else
        UI.dockPauseBtn.BackgroundColor3 = Color3.fromRGB(185, 112, 24)
        UI.dockPauseTitle.Text = "PAUSE"
        UI.dockPauseSub.Text = "Jeda"
    end

    if State.approaching then
        UI.dockResumeBtn.BackgroundColor3 = Color3.fromRGB(14, 165, 233)
        UI.dockResumeTitle.Text = "MENUJU"
        UI.dockResumeSub.Text = formatDockTime(State.approachTargetT or 0)
    elseif State.paused then
        UI.dockResumeBtn.BackgroundColor3 = Color3.fromRGB(16, 185, 129)
        UI.dockResumeTitle.Text = "LANJUT"
        UI.dockResumeSub.Text = "Dekat"
    else
        UI.dockResumeBtn.BackgroundColor3 = Color3.fromRGB(24, 118, 175)
        UI.dockResumeTitle.Text = "RES (H)"
        UI.dockResumeSub.Text = "Dekat"
    end

    if State.uiOpen then
        UI.dockUiBtn.BackgroundColor3 = Color3.fromRGB(79, 70, 229)
        UI.dockUiTitle.Text = "UI"
        UI.dockUiSub.Text = "On"
    else
        UI.dockUiBtn.BackgroundColor3 = Color3.fromRGB(48, 52, 68)
        UI.dockUiTitle.Text = "UI"
        UI.dockUiSub.Text = "Off"
    end

    Core.updateDockTimerOnly()
end

trackDockConn(BtnRec.MouseButton1Click:Connect(function()
    if State.recording then
        Core.stopRecording()
    else
        Core.startRecording(false)
    end
end))

trackDockConn(BtnMobileRollback.Activated:Connect(function()
    if State.recording and not State.playing then
        Core.rollback()
    end
end))

trackDockConn(BtnPlay.MouseButton1Click:Connect(function()
    if State.playing then
        Core.stopPlayback()
    else
        Core.startPlayback()
    end
end))

trackDockConn(BtnPause.MouseButton1Click:Connect(function()
    if State.playing then
        Core.pausePlayback()
    end
end))

trackDockConn(BtnResume.MouseButton1Click:Connect(function()
    Core.resumeNearest()
end))

trackDockConn(BtnUi.MouseButton1Click:Connect(function()
    Core.toggleMainWindow()
end))

-- ==========================================
-- 15. WINDUI TABS
-- ==========================================
local TabRec      = Window:Tab({ Title = "Recorder",          Icon = "circle-dot" })
local TabPlay     = Window:Tab({ Title = "Playback & Merge",  Icon = "play" })
local TabVisual   = Window:Tab({ Title = "Visual & Kamera",   Icon = "eye" })
local TabRollback = Window:Tab({ Title = "Rollback & Anti",   Icon = "rotate-ccw" })
local TabMisc     = Window:Tab({ Title = "Misc & Booster",    Icon = "sparkles" })

-- ---------- TAB 1: RECORDER ----------
TabRec:Section({ Title = "Kontrol Rekaman (Wajib Skip Idle • Max 2 Skip Frame)" })

UI.SaveNameParagraph = TabRec:Paragraph({
    Title = "Route Aktif: " .. State.name,
    Desc = "Status: Draft (Belum Disimpan) • PlaceId: " .. tostring(game.PlaceId),
})

TabRec:Button({
    Title = "Mulai Rekam Baru (G)",
    Desc = "Otomatis memberi nama Route_1, Route_2, dst. lalu Auto-Save saat Stop",
    Callback = function() Core.startRecording(false) end
})

TabRec:Button({
    Title = "Lanjutkan Rekam (Continue)",
    Desc = "Menyambung rekaman dari titik terakhir tanpa menghapus rute saat ini",
    Callback = function() Core.startRecording(true) end
})

TabRec:Button({
    Title = "Stop & Simpan Otomatis (G)",
    Desc = "Menghentikan rekaman dan Auto-Save ke map ini",
    Callback = function() Core.stopRecording() end
})

TabRec:Button({
    Title = "Hapus Rekaman Aktif (Reset)",
    Desc = "Membersihkan rute aktif saat ini dari layar",
    Callback = function()
        if State.recording then Core.stopRecording() end
        if State.playing then Core.stopPlayback() end
        invalidateVisualCache()
        table.clear(State.frames)
        table.clear(State.rawFrames)
        table.clear(State.mergeJoints)
        State.isMerged = false
        State.isSaved = false
        State.duration = 0
        State.playT = 0
        State.recordedToolName = nil
        Rec.totalStuds = 0
        PathSys.clear()
        Core.updateToolStatusUI()
        Core.updateSaveNameUI()
        Core.updateFloating()
        notify("Route Direset", "Jalur aktif telah dibersihkan.", "trash-2")
    end
})

TabRec:Section({ Title = "Presisi Rekam & Anti-Nyangkut" })

TabRec:Dropdown({
    Title = "Target Sampling Rate (Hz)",
    Desc = "Target frekuensi rekam (mengikuti FPS device)",
    Values = {"30", "60", "120"},
    Value = tostring(CFG.SampleRateHz),
    Callback = function(v)
        local hz = tonumber(v)
        if hz and VALID_SAMPLE_RATES[hz] then
            CFG.SampleRateHz = hz
            CFG.SampleInterval = 1 / hz
            ConfigSys.scheduleSave()
        end
    end
})

TabRec:Toggle({
    Title = "Anti-Edge Grip (Licin Pinggir Part)",
    Desc = "Mencegah kaki/tangan tersangkut di tepi tangga atau balok",
    Value = CFG.AntiEdgeGrip,
    Callback = function(v)
        CFG.AntiEdgeGrip = v
        ConfigSys.scheduleSave()
    end
})

TabRec:Toggle({
    Title = "Micro Step-Up Assist",
    Desc = "Membantu karakter naik undakan kecil setinggi mata kaki dengan mulus",
    Value = CFG.MicroStepUpRecord,
    Callback = function(v)
        CFG.MicroStepUpRecord = v
        ConfigSys.scheduleSave()
    end
})

TabRec:Toggle({
    Title = "Skip Climbing (Abaikan Panjat)",
    Desc = "Mencegah karakter otomatis memanjat truss/tangga saat lewat",
    Value = CFG.SkipClimbing,
    Callback = function(v)
        CFG.SkipClimbing = v
        applyClimbingStateRule(hum(), State.recording or State.playing, true)
        ConfigSys.scheduleSave()
    end
})

-- ---------- TAB 2: PLAYBACK & MERGE ----------
TabPlay:Section({ Title = "Kontrol Playback (Animasi Bawaan Avatar)" })

TabPlay:Button({
    Title = "Play / Pause Toggle (F)",
    Desc = "Mulai dari awal atau jeda",
    Callback = function() Core.togglePlayPause() end
})

TabPlay:Button({
    Title = "Resume Titik Terdekat (H)",
    Desc = "Mencari titik terdekat yang aman lalu menyambung playback",
    Callback = function() Core.resumeNearest() end
})

TabPlay:Button({
    Title = "Stop Playback",
    Desc = "Menghentikan playback dan mengembalikan kontrol penuh",
    Callback = function() Core.stopPlayback() end
})

TabPlay:Button({
    Title = "Teleport ke Titik Awal (Start)",
    Desc = "Memindahkan karakter ke titik pertama rute aktif",
    Callback = function() Core.teleportToFrame("Start") end
})

TabPlay:Button({
    Title = "Teleport ke Titik Akhir (Finish)",
    Desc = "Memindahkan karakter ke titik terakhir rute aktif",
    Callback = function() Core.teleportToFrame("End") end
})

TabPlay:Toggle({
    Title = "Auto-Loop Route",
    Desc = "Otomatis mengulang jalur dari awal setelah mencapai finish",
    Value = CFG.Loop,
    Callback = function(v)
        CFG.Loop = v
        State.loop = v
        ConfigSys.scheduleSave()
    end
})

TabPlay:Section({ Title = "Engine & Kecepatan Playback" })

TabPlay:Dropdown({
    Title = "Metode Replay (Engine)",
    Desc = "Semua engine menggunakan animasi bawaan avatar",
    Values = {
        "Relative Surface-Lock",
        "1:1 Exact Replay (Presisi)"
    },
    Value = CFG.ReplayEngine,
    Callback = function(v)
        CFG.ReplayEngine = v
        ConfigSys.scheduleSave()
    end
})

TabPlay:Dropdown({
    Title = "Mode Kecepatan (Accel)",
    Desc = "1:1 Exact mempertahankan kecepatan asli tanpa berhenti",
    Values = {
        "Normal (1.0x Exact 1:1)",
        "Constant Stable (1:1 Konstan)",
        "Smart Adaptive (1:1 Anti-Stutter)",
        "Smooth Boost (1.20x)",
        "Custom Constant Speed"
    },
    Value = CFG.AccelMode,
    Callback = function(v)
        CFG.AccelMode = v
        ConfigSys.scheduleSave()
    end
})

TabPlay:Slider({
    Title = "Custom Target Speed (Studs/s)",
    Desc = "Berlaku saat memilih mode Custom Constant Speed",
    Step = 1,
    Value = { Min = 12, Max = 120, Default = CFG.StableTargetSpeed },
    Callback = function(v)
        CFG.StableTargetSpeed = v
        ConfigSys.scheduleSave()
    end
})

TabPlay:Toggle({
    Title = "Constant Speed Warp (Hapus Jeda Jalan)",
    Desc = "Kecepatan konstan tanpa jeda/berhenti",
    Value = CFG.ConstantSpeedWarp,
    Callback = function(v)
        CFG.ConstantSpeedWarp = v
        rebuildActivePlaybackRoute()
        ConfigSys.scheduleSave()
    end
})

UI.ToolStatusParagraph = TabPlay:Paragraph({
    Title = "Tool Tercatat: Tidak ada (Kosong)",
    Desc = "Auto-Equip: Aktif • Menggunakan animasi bawaan avatar saat playback",
})

TabPlay:Toggle({
    Title = "Auto-Equip Tool / Coil Saat Replay",
    Desc = "Otomatis memakai item/coil yang digunakan saat merekam",
    Value = CFG.AutoEquipTool,
    Callback = function(v)
        CFG.AutoEquipTool = v
        Core.updateToolStatusUI()
        ConfigSys.scheduleSave()
    end
})

TabPlay:Section({ Title = "Manajemen Route Map Ini & Smart Merge" })

local initialRouteLabels = {}
for _, r in ipairs(listRoutes()) do
    initialRouteLabels[#initialRouteLabels + 1] = r.label
end
if #initialRouteLabels == 0 then
    initialRouteLabels[1] = "Belum ada route tersimpan"
end

UI.RouteDropdown = TabPlay:Dropdown({
    Title = "Daftar Route Tersimpan (Multi-Pilih)",
    Desc = "Centang 1 route untuk Load/Delete, atau 2+ route untuk Smart Merge",
    Values = initialRouteLabels,
    Value = {},
    Multi = true,
    AllowNone = true,
    Callback = function(sel)
        State.selectedRoutes = sel
    end
})

function Core.refreshRouteDropdown()
    if not UI.RouteDropdown then return end
    local list = listRoutes()
    local labels = {}
    for _, r in ipairs(list) do
        labels[#labels + 1] = r.label
    end
    if #labels == 0 then
        labels[1] = "Belum ada route tersimpan"
    end
    pcall(function()
        if UI.RouteDropdown.Refresh then
            UI.RouteDropdown:Refresh(labels)
        elseif UI.RouteDropdown.SetValues then
            UI.RouteDropdown:SetValues(labels)
        end
    end)
end

TabPlay:Button({
    Title = "Load Route Terpilih",
    Desc = "Memuat route pertama yang dicentang ke memori aktif",
    Callback = function()
        local selectedList = normalizeSelectedLabels(State.selectedRoutes)
        local firstLabel = selectedList[1]
        local entry = firstLabel and RouteCache[firstLabel]
        if not entry then
            notify("Pilih Route", "Centang salah satu route valid pada dropdown.", "alert-circle")
            return
        end
        if State.recording then Core.stopRecording() end
        if State.playing then Core.stopPlayback() end

        local loaded = loadEntry(entry, false)
        if loaded and loaded.frames and #loaded.frames >= 2 then
            invalidateVisualCache()
            State.frames = loaded.frames
            State.rawFrames = loaded.rawFrames or cloneFrames(loaded.frames)
            State.name = loaded.name
            State.duration = loaded.duration
            State.playT = 0
            State.lastInterpIdx = 1
            State.isMerged = loaded.isMerged == true
            State.isSaved = true
            State.savePersistent = entry.file ~= nil
            State.recordedToolName = loaded.toolName
            State.mergedNames = loaded.mergedNames or {[loaded.name] = true}
            State.mergeJoints = loaded.mergeJoints or {}
            Rec.totalStuds = computeTotalStuds(State.rawFrames)

            Core.updateToolStatusUI()
            Core.updateSaveNameUI()
            PathSys.draw(getVisualFrames())
            Core.updateFloating()
            notify("Route Dimuat", string.format("%s (%d titik • %.1fs)", State.name, #State.frames, State.duration), "folder-open")
        else
            notify("Gagal Memuat", "File route rusak atau tidak sesuai dengan map ini.", "x-circle")
        end
    end
})

TabPlay:Button({
    Title = "Simpan Manual (Save Route)",
    Desc = "Menyimpan ulang route aktif ke penyimpanan permanen",
    Callback = function()
        if #State.frames < 2 then
            notify("Gagal Save", "Belum ada data rekaman yang valid.", "alert-circle")
            return
        end
        local ok, err, persistent = saveRoute(State.name, State.frames)
        if ok then
            State.isSaved = true
            State.savePersistent = persistent == true
            Core.updateSaveNameUI()
            Core.refreshRouteDropdown()
            notify("Route Tersimpan", State.name .. " berhasil disimpan.", "save")
        else
            notify("Gagal Save", tostring(err), "x-circle")
        end
    end
})

TabPlay:Button({
    Title = "Smart Merge Route Terpilih",
    Desc = "Menggabungkan & mengurutkan otomatis beberapa route yang dicentang",
    Callback = function() Core.mergeSelectedRoutes() end
})

UI.MergeRenameInput = TabPlay:Input({
    Title = "Nama Baru Hasil Merge",
    Desc = "Khusus mengubah nama route bertanda [MERGE]",
    Placeholder = "Contoh: Summit_Full_Route",
    Callback = function(txt) State.pendingMergeName = txt end
})

TabPlay:Button({
    Title = "Terapkan Nama Merge",
    Desc = "Menyimpan perubahan nama pada route hasil Merge",
    Callback = function() Core.renameMergedRoute(State.pendingMergeName) end
})

TabPlay:Button({
    Title = "Hapus Route Terpilih (Delete)",
    Desc = "Menghapus permanen semua route yang dicentang di dropdown",
    Callback = function()
        local selectedList = normalizeSelectedLabels(State.selectedRoutes)
        local deleted = 0
        for _, label in ipairs(selectedList) do
            local entry = RouteCache[label]
            if entry then
                deleteEntry(entry)
                deleted += 1
            end
        end
        if deleted > 0 then
            State.selectedRoutes = {}
            Core.refreshRouteDropdown()
            notify("Route Dihapus", string.format("%d route berhasil dihapus permanen.", deleted), "trash-2")
        else
            notify("Pilih Route", "Centang minimal 1 route yang ingin dihapus.", "alert-circle")
        end
    end
})

-- ---------- TAB 3: VISUAL JALUR 3D & KAMERA ----------
TabVisual:Section({ Title = "Visual Jalur 3D Neon & Floating Dock" })

TabVisual:Toggle({
    Title = "Tampilkan Garis Jalur 3D",
    Desc = "Menampilkan garis panduan neon di lantai sesuai rute",
    Value = CFG.ShowPath,
    Callback = function(v)
        CFG.ShowPath = v
        if v and not State.recording then
            PathSys.draw(getVisualFrames())
        else
            PathSys.clear()
        end
        ConfigSys.scheduleSave()
    end
})

TabVisual:Colorpicker({
    Title = "Warna Garis Jalur 3D",
    Desc = "Ubah warna neon jalur di dunia 3D",
    Default = CFG.PathColor,
    Callback = function(...)
        local col = resolveColor3(...)
        if col then
            CFG.PathColor = col
            PathSys.recolor()
            ConfigSys.scheduleSave()
        end
    end
})

TabVisual:Slider({
    Title = "Ketebalan Garis Jalur",
    Desc = "Atur diameter silinder neon (0.10 - 0.80)",
    Step = 0.05,
    Value = { Min = 0.10, Max = 0.80, Default = CFG.PathThickness },
    Callback = function(v)
        CFG.PathThickness = v
        if CFG.ShowPath and not State.recording then
            PathSys.draw(getVisualFrames())
        end
        ConfigSys.scheduleSave()
    end
})

TabVisual:Toggle({
    Title = "Tampilkan Floating Dock & Speedometer",
    Desc = "Menampilkan panel mini kontrol cepat di pojok kiri atas",
    Value = CFG.ShowDock,
    Callback = function(v)
        CFG.ShowDock = v
        DockGui.Enabled = v
        ConfigSys.scheduleSave()
    end
})

TabVisual:Section({ Title = "Mode Kamera Saat Playback" })

UI.ModeStatusParagraph = TabVisual:Paragraph({
    Title = "Mode Aktif: " .. CFG.PlaybackMode,
    Desc = "Kamera bebas standar saat memutar rekaman",
})

TabVisual:Dropdown({
    Title = "Mode Kamera Playback",
    Desc = "Pilih perilaku kamera otomatis saat replay berjalan",
    Values = {"Normal", "Smooth Follow", "Sesuai Recordan", "Cinematic"},
    Value = CFG.PlaybackMode,
    Callback = function(v)
        CFG.PlaybackMode = v
        Core.updateModeStatusUI()
        if State.playing and not State.paused then
            Core.applyPlaybackCameraMode()
        end
        ConfigSys.scheduleSave()
    end
})

TabVisual:Slider({
    Title = "Jarak Kamera (Zoom Distance)",
    Desc = "Jarak kamera dari karakter pada mode Follow/Cinematic",
    Step = 0.5,
    Value = { Min = 6, Max = 30, Default = CFG.SmoothCamDist },
    Callback = function(v)
        CFG.SmoothCamDist = v
        Core.updateModeStatusUI()
        ConfigSys.scheduleSave()
    end
})

TabVisual:Slider({
    Title = "Kehalusan Kamera (Damping)",
    Desc = "Semakin tinggi semakin lembut pergerakan kameranya",
    Step = 1,
    Value = { Min = 1, Max = 10, Default = CFG.SmoothCamSmooth },
    Callback = function(v)
        CFG.SmoothCamSmooth = v
        Core.updateModeStatusUI()
        ConfigSys.scheduleSave()
    end
})

TabVisual:Toggle({
    Title = "Izinkan Geser Kamera Manual",
    Desc = "Tetap bisa memutar kamera dengan sentuhan/klik kanan saat replay",
    Value = CFG.CamAllowManualLook,
    Callback = function(v)
        CFG.CamAllowManualLook = v
        if State.playing and not State.paused then
            Core.applyPlaybackCameraMode()
        end
        ConfigSys.scheduleSave()
    end
})

-- ---------- TAB 4: ROLLBACK & FILTER ----------
TabRollback:Section({ Title = "Smart Rollback (Keybind: R • Points ≥ 5)" })

TabRollback:Button({
    Title = "Jalankan Rollback Sekarang (R)",
    Desc = "Cari frame pijakan solid sebelumnya. Minimal 5 points, tanpa batas maksimum.",
    Callback = function() Core.rollback() end
})

TabRollback:Toggle({
    Title = "Filter Ancang-Ancang & Mondar-Mandir",
    Desc = "Menghapus gerakan maju-mundur ragu dalam radius 5 studs",
    Value = CFG.AntiHesitationEnabled,
    Callback = function(v)
        CFG.AntiHesitationEnabled = v
        rebuildActivePlaybackRoute()
        ConfigSys.scheduleSave()
    end
})

-- ---------- TAB 5: MISC, SKYBOX & GRAPHICS BOOSTER ----------
TabMisc:Section({ Title = "Optimasi FPS & Visibilitas" })

TabMisc:Toggle({
    Title = "Fullbright (Terang Maksimal)",
    Desc = "Menghilangkan kabut dan bayangan gelap di seluruh map",
    Value = CFG.Fullbright,
    Callback = function(v)
        setFullbright(v)
        ConfigSys.scheduleSave()
    end
})

TabMisc:Toggle({
    Title = "Ultra Anti-Lag (FPS Booster)",
    Desc = "Menurunkan efek partikel & tekstur berat untuk FPS maksimal",
    Value = CFG.AntiLag,
    Callback = function(v)
        applyAntiLag(v)
        ConfigSys.scheduleSave()
    end
})

TabMisc:Toggle({
    Title = "Anti-AFK (Anti Kick 20 Menit)",
    Desc = "Mencegah terputus dari server saat idle lama",
    Value = CFG.AntiAFK,
    Callback = function(v)
        setAntiAFK(v)
        ConfigSys.scheduleSave()
    end
})

TabMisc:Section({ Title = "Custom Skybox & Graphics Enhancer" })

UI.MiscSkyParagraph = TabMisc:Paragraph({
    Title = "Skybox Aktif: " .. CFG.SkyboxName,
    Desc = "Menggunakan Skybox bawaan map",
})

TabMisc:Dropdown({
    Title = "Pilih Tema Skybox",
    Desc = "Mengganti tampilan langit secara instan",
    Values = SkyboxNames,
    Value = CFG.SkyboxName,
    Callback = function(v)
        applySkyboxByName(v)
        ConfigSys.scheduleSave()
    end
})

TabMisc:Toggle({
    Title = "HD Graphics Mode (ShadowMap)",
    Desc = "Meningkatkan pencahayaan, saturasi, dan bayangan halus",
    Value = CFG.HDMode,
    Callback = function(v)
        if v and CFG.Mode4K then CFG.Mode4K = false end
        setHDMode(v)
        ConfigSys.scheduleSave()
    end
})

TabMisc:Toggle({
    Title = "4K Ultra Graphics (Future Lighting)",
    Desc = "Kualitas visual tertinggi dengan SunRays, Bloom & Atmosphere",
    Value = CFG.Mode4K,
    Callback = function(v)
        if v and CFG.HDMode then CFG.HDMode = false end
        set4KMode(v)
        ConfigSys.scheduleSave()
    end
})

TabMisc:Section({ Title = "Custom WalkSpeed & JumpPower Manual" })

TabMisc:Toggle({
    Title = "Aktifkan Custom Movement",
    Desc = "Menimpa kecepatan jalan & lompat karakter secara manual",
    Value = CFG.CustomMove,
    Callback = function(v)
        CFG.CustomMove = v
        local m = hum()
        if m then
            if v then
                m.WalkSpeed = CFG.WalkSpeed
                m.UseJumpPower = true
                m.JumpPower = CFG.JumpPower
            else
                m.WalkSpeed = State.origWalkSpeed or 16
                m.JumpPower = State.origJumpPower or 50
            end
        end
        ConfigSys.scheduleSave()
    end
})

TabMisc:Slider({
    Title = "WalkSpeed Manual",
    Desc = "Kecepatan jalan standar Roblox adalah 16",
    Step = 1,
    Value = { Min = 8, Max = 140, Default = CFG.WalkSpeed },
    Callback = function(v)
        CFG.WalkSpeed = v
        if CFG.CustomMove and hum() then
            hum().WalkSpeed = v
        end
        ConfigSys.scheduleSave()
    end
})

TabMisc:Slider({
    Title = "JumpPower Manual",
    Desc = "Tinggi lompatan standar Roblox adalah 50",
    Step = 1,
    Value = { Min = 20, Max = 200, Default = CFG.JumpPower },
    Callback = function(v)
        CFG.JumpPower = v
        if CFG.CustomMove and hum() then
            hum().UseJumpPower = true
            hum().JumpPower = v
        end
        ConfigSys.scheduleSave()
    end
})

-- ==========================================
-- 16. KEYBINDS (F PLAY/PAUSE • G RECORD • R ROLLBACK • H RESUME) & CLEANUP
-- ==========================================
trackConn(UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed then return end
    local kc = input.KeyCode
    if kc == Enum.KeyCode.G then
        if State.recording then
            Core.stopRecording()
        else
            Core.startRecording(false)
        end
    elseif kc == Enum.KeyCode.F then
        Core.togglePlayPause()
    elseif kc == Enum.KeyCode.H then
        Core.resumeNearest()
    elseif kc == Enum.KeyCode.R then
        Core.rollback()
    elseif kc == Enum.KeyCode.RightControl then
        Core.toggleMainWindow()
    end
end))

trackConn(LocalPlayer.CharacterAdded:Connect(function(newChar)
    task.wait(0.15)
    if State.destroyed then return end
    refreshCharCache(newChar)
    if State.playing then
        Core.stopPlayback()
    end
    if State.recording then
        -- CharacterAdded fires on death/respawn. Preserve the last recorded
        -- timestamp as a rollback anchor before stopRecording finalizes frames.
        if State.rawFrames and #State.rawFrames > 0 then
            State.rollbackBoundaryT = State.rawFrames[#State.rawFrames].t or Rec.lastSavedT
        end
        Core.stopRecording()
    end
    if CFG.CustomMove then
        local m = hum()
        if m then
            m.WalkSpeed = CFG.WalkSpeed
            m.UseJumpPower = true
            m.JumpPower = CFG.JumpPower
        end
    end
end))

local hudAccum = 0
State.hudConn = RunService.Heartbeat:Connect(function(dt)
    if State.destroyed then return end
    hudAccum += dt
    if hudAccum >= 0.08 then
        hudAccum = 0
        Core.updateDockTimerOnly()
    end
end)

-- Restore saved visual/booster states on startup
if CFG.Fullbright then setFullbright(true) end
if CFG.AntiLag then applyAntiLag(true) end
if CFG.AntiAFK then setAntiAFK(true) end
if CFG.SkyboxName and CFG.SkyboxName ~= "Default (Original Map)" then
    applySkyboxByName(CFG.SkyboxName)
end
if CFG.Mode4K then
    set4KMode(true)
elseif CFG.HDMode then
    setHDMode(true)
end

Core.updateModeStatusUI()
Core.ensureFramesLoaded()
Core.updateFloating()

_env.ElangHubCleanup = function()
    State.destroyed = true
    State.sessionGen += 1
    State.approachId += 1

    if State.recording then
        State.recording = false
        if State.recConn then State.recConn:Disconnect() end
    end
    if State.playing then
        State.playing = false
        disconnectPlayLoops()
    end
    if State.hudConn then
        State.hudConn:Disconnect()
        State.hudConn = nil
    end

    Core.stopCustomCamera()
    setReplayPhysics(false)
    controlsOn()
    PathSys.destroyAll()

    if fbConn then fbConn:Disconnect(); fbConn = nil end
    if idledConnection then idledConnection:Disconnect(); idledConnection = nil end

    for _, c in ipairs(State.conns) do
        if c and c.Connected then c:Disconnect() end
    end
    table.clear(State.conns)

    for _, c in ipairs(State.dockConns) do
        if c and c.Connected then c:Disconnect() end
    end
    table.clear(State.dockConns)

    if DockGui then pcall(function() DockGui:Destroy() end) end
    pcall(function()
        if Window and Window.Destroy then Window:Destroy() end
    end)
end

notify("ELANG HUB v2.9.4.1 Avatar Height Adaptive Siap", "F: Play/Pause • G: Record • R: Rollback • H: Resume", "bird")
