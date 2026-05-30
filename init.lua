-- Materials Usage Tracker
-- Reads the in-memory material usage counts and shows used/max/remaining
-- per stat plus a global total. Offsets confirmed via differential scanning.

local core_mainmenu = require("core_mainmenu")
local cfg = require("MaterialsTracker.configuration")
local lib_theme_loaded, lib_theme = pcall(require, "Theme Editor.theme")
local optionsLoaded, options = pcall(require, "MaterialsTracker.options")

local optionsFileName = "addons/MaterialsTracker/options.lua"

----------------------------------------------------------------------
-- Memory addresses
----------------------------------------------------------------------
local _PlayerArray   = 0x00A94254
local _PlayerMyIndex = 0x00A9C4F4

-- Material usage offsets within the player struct.
-- HP/TP are u16 storing count*2 (each mat adds +2 to the stat).
-- POW/MIND/EVADE/DEF/LUCK are u8 storing raw count.
local MATERIAL_OFFSETS = {
    HP      = 0x2C0,  -- u16, count = value / 2
    TP      = 0x2C2,  -- u16, count = value / 2
    POWER   = 0x384,  -- u8
    MIND    = 0x385,  -- u8
    EVADE   = 0x386,  -- u8
    DEFENSE = 0x387,  -- u8
    LUCK    = 0x388,  -- u8
}

-- Player metadata offsets (matches solylib.characters)
local OFF_NAME   = 0x428  -- wstring, 24 chars
local OFF_LEVEL  = 0xE44  -- u32, 0-indexed
local OFF_CLASS  = 0x961  -- u8
local OFF_EQFLAG = 0x964  -- u8 (bit 0x10 = cast/android)

----------------------------------------------------------------------
-- Class data
----------------------------------------------------------------------
local CLASS_NAMES = {
    [0]  = "HUmar",     [1]  = "HUnewearl", [2]  = "HUcast",
    [3]  = "RAmar",     [4]  = "RAcast",    [5]  = "RAcaseal",
    [6]  = "FOmarl",    [7]  = "FOnewm",    [8]  = "FOnewearl",
    [9]  = "HUcaseal",  [10] = "FOmar",     [11] = "RAmarl",
}
local CLASS_ORDER = { 0, 1, 9, 2,   3, 11, 4, 5,   10, 6, 7, 8 }

-- Per-class material plans. Each class has one or more plans (build targets).
-- Each plan: { name, hp, tp, pow, def, mind, evade, luck, mag, units, shield }
-- total_stat_cap applies to the class as a whole (250 humans/newmans, 150 androids).
local CLASS_PLANS = {
    [0] = {  -- HUmar
        total_stat_cap = 250,
        plans = {
            { name = "Important Stats (V101)",     hp=125, tp=125, pow=222, def=0,  mind=0,  evade=0,  luck=28,
              mag="5/147/48/0", units="V101",       shield="Red Ring" },
            { name = "Min-Max (V101, -3 EVP)",     hp=125, tp=125, pow=73,  def=69, mind=52, evade=28, luck=28,
              mag="5/147/48/0", units="V101",       shield="Red Ring" },
            { name = "Max Stats (V101+V801)",      hp=125, tp=125, pow=73,  def=69, mind=49, evade=30, luck=28,
              mag="5/147/48/0", units="V101,V801",  shield="Red Ring" },
            { name = "Important Stats (no V101)",  hp=125, tp=125, pow=215, def=0,  mind=0,  evade=0,  luck=35,
              mag="5/144/51/0", units="-",          shield="Red Ring" },
            { name = "Min-Max (no V101)",          hp=125, tp=125, pow=83,  def=76, mind=56, evade=0,  luck=35,
              mag="5/144/51/0", units="-",          shield="Red Ring" },
            { name = "Max Stats (Centurion/A)",    hp=125, tp=125, pow=62,  def=61, mind=44, evade=22, luck=20,
              mag="5/150/45/0", units="Centurion/Ability", shield="Red Ring" },
        },
    },
    [2] = {  -- HUcast  (android: 150 stat cap, no MIND, no TP)
        total_stat_cap = 150,
        plans = {
            { name = "Important Stats (V101)",            hp=125, tp=0, pow=122, def=0,  mind=0, evade=0,  luck=28,
              mag="5/133/62/0", units="V101",                  shield="Red Ring" },
            { name = "Min-Max (V101)",                    hp=125, tp=0, pow=106, def=16, mind=0, evade=0,  luck=28,
              mag="5/133/62/0", units="V101",                  shield="Red Ring" },
            { name = "Important Stats Barrier Swap (V101)", hp=125, tp=0, pow=112, def=0, mind=0, evade=0, luck=38,
              mag="5/133/62/0", units="V101",                  shield="-" },
            { name = "Min-Max Barrier Swap (V101)",       hp=125, tp=0, pow=106, def=6,  mind=0, evade=0,  luck=38,
              mag="5/133/62/0", units="V101",                  shield="-" },
            { name = "Max Stats (V101+C/A)",              hp=125, tp=0, pow=85,  def=25, mind=0, evade=15, luck=13,
              mag="5/139/56/0", units="V101,Centurion/Ability", shield="Red Ring" },
            { name = "Important Stats (-3 ATP, no V101)", hp=125, tp=0, pow=115, def=0,  mind=0, evade=0,  luck=35,
              mag="5/130/65/0", units="-",                     shield="Red Ring" },
        },
    },
    [1] = {  -- HUnewearl  (newman: 150 stat cap)
        total_stat_cap = 150,
        plans = {
            { name = "Important Stats (V101)",          hp=125, tp=125, pow=122, def=0,  mind=0,   evade=0,  luck=28,
              mag="5/95/100/0", units="V101",                                shield="Red Ring" },
            { name = "Min-Max (V101)",                  hp=125, tp=125, pow=99,  def=0,  mind=23,  evade=0,  luck=28,
              mag="5/95/100/0", units="V101",                                shield="Red Ring" },
            { name = "Min-Max Barrier Swap (V101)",     hp=125, tp=125, pow=99,  def=13, mind=0,   evade=0,  luck=38,
              mag="5/95/100/0", units="V101",                                shield="-" },
            { name = "Max Stats (V101+Adept+Adept+C/A)",hp=125, tp=125, pow=0,   def=0,  mind=104, evade=40, luck=3,
              mag="5/176/19/0", units="V101,Adept,Adept,Centurion/Ability",  shield="Red Ring" },
            { name = "Important Stats (no V101)",       hp=125, tp=125, pow=115, def=0,  mind=0,   evade=0,  luck=35,
              mag="5/92/103/0", units="-",                                   shield="Red Ring" },
            { name = "Min-Max (no V101)",               hp=125, tp=125, pow=109, def=0,  mind=6,   evade=0,  luck=35,
              mag="5/92/103/0", units="-",                                   shield="Red Ring" },
        },
    },
    [9] = {  -- HUcaseal  (android: 150 stat cap, no MIND, no TP)
        total_stat_cap = 150,
        plans = {
            { name = "Important Stats (V101)",            hp=125, tp=0, pow=122, def=0,  mind=0, evade=0,  luck=28,
              mag="5/131/64/0", units="V101",                  shield="Red Ring" },
            { name = "Min-Max (V101)",                    hp=125, tp=0, pow=62,  def=53, mind=0, evade=7,  luck=28,
              mag="5/131/64/0", units="V101",                  shield="Red Ring" },
            { name = "Max Stats (V101+C/A)",              hp=125, tp=0, pow=41,  def=38, mind=0, evade=28, luck=13,
              mag="5/137/58/0", units="V101,Centurion/Ability", shield="Red Ring" },
            { name = "Important Stats Barrier Swap (V101)", hp=125, tp=0, pow=112, def=0, mind=0, evade=0, luck=38,
              mag="5/131/64/0", units="V101",                  shield="Red Ring" },
            { name = "Min-Max Barrier Swap (V101)",       hp=125, tp=0, pow=62,  def=50, mind=0, evade=0,  luck=38,
              mag="5/131/64/0", units="V101",                  shield="Red Ring" },
            { name = "Min-Max EVP-focus (V101)",          hp=125, tp=0, pow=62,  def=10, mind=0, evade=50, luck=28,
              mag="5/131/64/0", units="V101",                  shield="Red Ring" },
            { name = "Important Stats (no V101)",         hp=125, tp=0, pow=115, def=0,  mind=0, evade=0,  luck=35,
              mag="5/128/67/0", units="-",                     shield="Red Ring" },
            { name = "Min-Max (no V101)",                 hp=125, tp=0, pow=72,  def=43, mind=0, evade=0,  luck=35,
              mag="5/128/67/0", units="-",                     shield="Red Ring" },
        },
    },
    [3] = {  -- RAmar  (human: 250 stat cap)
        total_stat_cap = 250,
        plans = {
            { name = "Important Stats (V101)",          hp=125, tp=125, pow=222, def=0,  mind=0,  evade=0,  luck=28,
              mag="5/160/35/0",  units="V101", shield="Red Ring" },
            { name = "Min-Max (V101, 3rd-evo mag)",     hp=125, tp=125, pow=60,  def=68, mind=63, evade=31, luck=28,
              mag="5/160/35/0",  units="V101", shield="Red Ring" },
            { name = "Min-Max (V101, 4th-evo mag)",     hp=125, tp=125, pow=75,  def=68, mind=48, evade=31, luck=28,
              mag="5/145/35/15", units="V101", shield="Red Ring" },
        },
    },
    [4] = {  -- RAcast  (android: 150 stat cap, no MIND, no TP)
        total_stat_cap = 150,
        plans = {
            { name = "Important Stats (V101)", hp=125, tp=0, pow=122, def=0,  mind=0, evade=0,  luck=28,
              mag="5/148/47/0", units="V101",                  shield="Red Ring" },
            { name = "Min-Max (V101)",         hp=125, tp=0, pow=90,  def=32, mind=0, evade=0,  luck=28,
              mag="5/148/47/0", units="V101",                  shield="Red Ring" },
            { name = "Max Stats (V101+C/A)",   hp=125, tp=0, pow=69,  def=26, mind=0, evade=14, luck=13,
              mag="5/154/41/0", units="V101,Centurion/Ability", shield="Red Ring" },
        },
    },
    [5] = {  -- RAcaseal  (android: 150 stat cap, no MIND, no TP)
        total_stat_cap = 150,
        plans = {
            { name = "Important Stats (V101)",        hp=125, tp=0, pow=122, def=0,  mind=0, evade=0,  luck=28,
              mag="5/152/43/0", units="V101",                  shield="Red Ring" },
            { name = "Min-Max (V101, 3rd-evo mag)",   hp=125, tp=0, pow=41,  def=53, mind=0, evade=28, luck=28,
              mag="5/152/43/0", units="V101",                  shield="Red Ring" },
            { name = "Min-Max (V101, 4th-evo mag)",   hp=125, tp=0, pow=43,  def=52, mind=0, evade=27, luck=28,
              mag="7/150/43/0", units="V101",                  shield="Red Ring" },
            { name = "Max Stats (V101+C/A)",          hp=125, tp=0, pow=20,  def=38, mind=0, evade=15, luck=13,
              mag="5/158/37/0", units="V101,Centurion/Ability", shield="Red Ring" },
        },
    },
    [11] = {  -- RAmarl  (human: 250 stat cap)
        total_stat_cap = 250,
        plans = {
            { name = "Budget Important Stats (Heavenly)", hp=125, tp=125, pow=222, def=0,  mind=0,   evade=0,  luck=28,
              mag="5/149/46/0", units="Heavenly/Battle,Heavenly/Ability", shield="Ranger Wall" },
            { name = "Important Stats (V101)",            hp=125, tp=125, pow=212, def=0,  mind=0,   evade=0,  luck=38,
              mag="5/149/46/0", units="V101",                              shield="Ranger Wall" },
            { name = "Clio at 180 (V101)",                hp=125, tp=125, pow=129, def=0,  mind=93,  evade=0,  luck=28,
              mag="5/149/46/0", units="V101",                              shield="Red Ring" },
            { name = "Min-Max (V101)",                    hp=125, tp=125, pow=45,  def=45, mind=132, evade=0,  luck=28,
              mag="5/149/46/0", units="V101",                              shield="Red Ring" },
            { name = "Max Stats (V101+C/A)",              hp=125, tp=125, pow=24,  def=51, mind=117, evade=29, luck=13,
              mag="5/155/40/0", units="V101,Centurion/Ability",            shield="Red Ring" },
        },
    },
    [7] = {  -- FOnewm  (newman: 150 stat cap)
        total_stat_cap = 150,
        plans = {
            { name = "Standard Leveling (Beginners)", hp=125, tp=125, pow=0,  def=0, mind=150, evade=0,  luck=0,
              mag="Any high MIND",   units="V801",                       shield="Rafoie/Gifoie Merge" },
            { name = "Melee Leveling",                hp=125, tp=125, pow=0,  def=0, mind=150, evade=0,  luck=0,
              mag="Any POW/DEX",     units="Heavenly/Battle,Smartlink,Heavenly/Arms x2", shield="Any" },
            { name = "Lv 200 General Use",            hp=125, tp=125, pow=0,  def=0, mind=140, evade=0,  luck=0,
              mag="5/88/61/46",      units="V101,V801(or V502),Adept,Smartlink", shield="Any" },
            { name = "Lv 200 Episode 2",              hp=125, tp=125, pow=0,  def=0, mind=140, evade=0,  luck=0,
              mag="5/93/101/1",      units="V101,V801,V502,Smartlink",   shield="Any" },
            { name = "Lv 200 Nuking (max DFP)",       hp=125, tp=125, pow=0,  def=0, mind=150, evade=0,  luck=0,
              mag="55/x/x/59",       units="V801",                       shield="Any" },
            { name = "Lv 200 Nuking (max ATA)",       hp=125, tp=125, pow=0,  def=0, mind=150, evade=0,  luck=0,
              mag="40/0/104/56",     units="V101,V801,Smartlink",        shield="Any" },
            { name = "Optimized Lv 146-170",          hp=125, tp=125, pow=0,  def=0, mind=150, evade=0,  luck=0,
              mag="5/0/45/150",      units="V101,V801,Adept,Heavenly/Mind", shield="Tech Merges" },
            { name = "Optimized Lv 171-181",          hp=125, tp=125, pow=0,  def=0, mind=150, evade=0,  luck=0,
              mag="5/11/73/111",     units="V101,V801,Adept,Smartlink",  shield="Tech Merges" },
            { name = "Optimized Lv 182+",             hp=125, tp=125, pow=0,  def=0, mind=150, evade=0,  luck=0,
              mag="5/0/109/86",      units="V101,V801,Smartlink",        shield="Tech Merges" },
            { name = "Max Stats",                     hp=125, tp=125, pow=62, def=0, mind=0,   evade=42, luck=13,
              mag="5/6/20/169",      units="V101,Adept,Adept,Centurion/Ability", shield="Red Ring" },
        },
    },
    [8] = {  -- FOnewearl  (newman: 150 stat cap)
        total_stat_cap = 150,
        plans = {
            { name = "Standard Leveling (Beginners)", hp=125, tp=125, pow=0, def=0, mind=150, evade=0,  luck=0,
              mag="Any high MIND", units="V801",                                shield="Rafoie/Gifoie Merge" },
            { name = "Melee Leveling",                hp=125, tp=125, pow=0, def=0, mind=150, evade=0,  luck=0,
              mag="Any POW/DEX",   units="Heavenly/Battle,Smartlink,Heavenly/Arms x2", shield="Any" },
            { name = "Lv 200 General Use",            hp=125, tp=125, pow=0, def=0, mind=150, evade=0,  luck=0,
              mag="5/36/62/97",    units="V101,V801(or V502),Adept,Smartlink",  shield="Tech Merges / Red Ring" },
            { name = "Lv 200 General Use (Ep2)",      hp=125, tp=125, pow=0, def=0, mind=150, evade=0,  luck=0,
              mag="5/43/102/50",   units="V101,V801,V502,Smartlink",            shield="Tech Merges / Red Ring" },
            { name = "Lv 200 Min-Max",                hp=125, tp=125, pow=0, def=2, mind=148, evade=0,  luck=0,
              mag="5/36/62/97",    units="V101,V801(or V502),Adept,Smartlink",  shield="Tech Merges / Red Ring" },
            { name = "Lv 200 Min-Max (Ep2)",          hp=125, tp=125, pow=0, def=2, mind=148, evade=0,  luck=0,
              mag="5/43/102/50",   units="V101,V801,V502,Smartlink",            shield="Tech Merges / Red Ring" },
            { name = "Lv 200 Nuking Only",            hp=125, tp=125, pow=0, def=0, mind=148, evade=0,  luck=0,
              mag="64/0/0/136",    units="V801",                                shield="Tech Merges" },
            { name = "Max Stats",                     hp=125, tp=125, pow=0, def=0, mind=82,  evade=42, luck=13,
              mag="5/18/16/161",   units="V101,Adept,Adept,Centurion/Ability",  shield="Red Ring" },
        },
    },
    [6] = {  -- FOmarl  (human: 250 stat cap)
        total_stat_cap = 250,
        plans = {
            { name = "Budget Important Stats",  hp=125, tp=125, pow=0, def=0,  mind=250, evade=0,  luck=0,
              mag="5/68+/48+/0", units="V101,V801", shield="-" },
            { name = "Important Stats",         hp=125, tp=125, pow=0, def=0,  mind=212, evade=0,  luck=38,
              mag="5/68+/48+/0", units="V101,V801", shield="-" },
            { name = "Min-Max",                 hp=125, tp=125, pow=0, def=71, mind=94,  evade=38, luck=38,
              mag="5/68/48/79",  units="V101,V801", shield="-" },
        },
    },
    [10] = {  -- FOmar  (human: 250 stat cap)
        total_stat_cap = 250,
        plans = {
            { name = "Budget Important Stats",      hp=125, tp=125, pow=0, def=0,  mind=250, evade=0,  luck=0,
              mag="5/117/46/0",  units="V101,V801",       shield="-" },
            { name = "Important Stats",             hp=125, tp=125, pow=0, def=0,  mind=212, evade=0,  luck=38,
              mag="5/117/46/0",  units="V101,V801",       shield="-" },
            { name = "Min-Max",                     hp=125, tp=125, pow=0, def=65, mind=133, evade=14, luck=38,
              mag="5/117/46/32", units="V101,V801",       shield="-" },
            { name = "Max Stats (V101+V801+Adept)", hp=125, tp=125, pow=0, def=60, mind=97,  evade=38, luck=33,
              mag="5/112/20/63", units="V101,V801,Adept", shield="-" },
        },
    },
    -- Other classes: fill in plans as data becomes available.
    -- Skeleton:
    --   [N] = { total_stat_cap = 250, plans = { { name="...", hp=..., tp=..., pow=..., def=..., mind=..., evade=..., luck=... } } },
}

----------------------------------------------------------------------
-- Helpers
----------------------------------------------------------------------
local function _getMenuState()
    local offsets = { 0x00A98478, 0x00000010, 0x0000001E }
    local address = 0
    for _, v in ipairs(offsets) do
        if address ~= -1 then
            address = pso.read_u32(address + v)
            if address == 0 then address = -1 end
        end
    end
    if address == -1 then return -1 end
    return bit.band(address, 0xFFFF)
end

local function IsMenuOpen()            return _getMenuState() == 0x43 end
local function IsSymbolChatOpen()      return _getMenuState() == 0x40 end
local function IsMenuUnavailable()     return _getMenuState() == -1   end

-- Material item codes are 0x03 0x0B 0x00..0x06.
local _ITEM_CODE_OFFSET = 0xF2
local function HasMaterialItem()
    local idx = pso.read_u32(_PlayerMyIndex)
    local playerAddr = pso.read_u32(_PlayerArray + 4 * idx)
    if playerAddr == 0 then return false end
    local listPtr = pso.read_u32(playerAddr + 0xDF4)
    if listPtr == 0 then return false end
    local listAddr = pso.read_u32(listPtr + 0x1C4)
    if listAddr == 0 then return false end
    local node = pso.read_u32(listAddr + 0x18)
    while node ~= 0 do
        local itemAddr = pso.read_u32(node + 0x1C)
        if itemAddr ~= 0 then
            local c1 = pso.read_u8(itemAddr + _ITEM_CODE_OFFSET)
            local c2 = pso.read_u8(itemAddr + _ITEM_CODE_OFFSET + 1)
            if c1 == 0x03 and c2 == 0x0B then return true end
        end
        node = pso.read_u32(node + 0x10)
    end
    return false
end

local function NotNilOrDefault(value, default)
    if value == nil then return default end
    return value
end

local function GetColorAsFloats(color)
    color = color or 0xFFFFFFFF
    local a = bit.band(bit.rshift(color, 24), 0xFF) / 255
    local r = bit.band(bit.rshift(color, 16), 0xFF) / 255
    local g = bit.band(bit.rshift(color, 8),  0xFF) / 255
    local b = bit.band(color, 0xFF) / 255
    return { r=r, g=g, b=b, a=a }
end

-- ARGB color lerp: green -> yellow -> red as ratio goes 0 -> 1.
local function ratioColor(ratio)
    ratio = math.max(0, math.min(1, ratio))
    local r, g
    if ratio < 0.5 then
        r = math.floor(0xFF * (ratio * 2))
        g = 0xFF
    else
        r = 0xFF
        g = math.floor(0xFF * (1 - (ratio - 0.5) * 2))
    end
    return 0xFF000000 + bit.lshift(r, 16) + bit.lshift(g, 8) + 0x30
end

----------------------------------------------------------------------
-- Options
----------------------------------------------------------------------
if optionsLoaded then
    options.configurationEnableWindow     = NotNilOrDefault(options.configurationEnableWindow, true)
    options.enable                        = NotNilOrDefault(options.enable, true)
    options.windowEnableWindow            = NotNilOrDefault(options.windowEnableWindow, true)
    options.windowHideWhenMenu            = NotNilOrDefault(options.windowHideWhenMenu, true)
    options.windowHideWhenSymbolChat      = NotNilOrDefault(options.windowHideWhenSymbolChat, true)
    options.windowHideWhenMenuUnavailable = NotNilOrDefault(options.windowHideWhenMenuUnavailable, true)
    options.windowHideWhenNoMats          = NotNilOrDefault(options.windowHideWhenNoMats, false)
    options.useCustomTheme                = NotNilOrDefault(options.useCustomTheme, false)
    options.overrideBackgroundAlpha       = NotNilOrDefault(options.overrideBackgroundAlpha, false)
    options.backgroundAlphaPct            = NotNilOrDefault(options.backgroundAlphaPct, 85)
    options.windowNoTitleBar              = NotNilOrDefault(options.windowNoTitleBar, "")
    options.windowNoResize                = NotNilOrDefault(options.windowNoResize, "NoResize")
    options.windowNoMove                  = NotNilOrDefault(options.windowNoMove, "")
    options.windowX                       = NotNilOrDefault(options.windowX, 50)
    options.windowY                       = NotNilOrDefault(options.windowY, 50)
    options.showProgressBars              = NotNilOrDefault(options.showProgressBars, true)
    options.textColor                     = NotNilOrDefault(options.textColor, 0xFFFFFFFF)
    options.barHeight                     = NotNilOrDefault(options.barHeight, 14)
    options.barWidth                      = NotNilOrDefault(options.barWidth, 180)
    options.showClassReference            = NotNilOrDefault(options.showClassReference, true)
    options.referenceClassIndex           = NotNilOrDefault(options.referenceClassIndex, 3)  -- default RAmar
    options.referencePlanIndex            = NotNilOrDefault(options.referencePlanIndex, 1)
    options.selectedPlanByClass           = NotNilOrDefault(options.selectedPlanByClass, {})
    options.manualClassOverride           = NotNilOrDefault(options.manualClassOverride, false)
    options.customPlanByClass             = NotNilOrDefault(options.customPlanByClass, {})
else
    options = {
        configurationEnableWindow = true,
        enable = true,
        windowEnableWindow = true,
        windowHideWhenMenu = false,
        windowHideWhenSymbolChat = false,
        windowHideWhenMenuUnavailable = false,
        windowHideWhenNoMats = false,
        useCustomTheme = false,
        overrideBackgroundAlpha = false,
        backgroundAlphaPct = 85,
        windowNoTitleBar = "",
        windowNoResize = "NoResize",
        windowNoMove = "",
        windowX = 50, windowY = 50,
        showProgressBars = true,
        textColor = 0xFFFFFFFF,
        barHeight = 14, barWidth = 180,
        showClassReference = true,
        referenceClassIndex = 3,
        referencePlanIndex = 1,
        selectedPlanByClass = {},
        manualClassOverride = false,
        customPlanByClass = {},
    }
end

local function SaveOptions(o)
    local file = io.open(optionsFileName, "w")
    if file == nil then return end
    io.output(file)
    io.write("return {\n")
    io.write(string.format("    configurationEnableWindow = %s,\n",     tostring(o.configurationEnableWindow)))
    io.write(string.format("    enable = %s,\n",                        tostring(o.enable)))
    io.write("\n")
    io.write(string.format("    windowEnableWindow = %s,\n",            tostring(o.windowEnableWindow)))
    io.write(string.format("    windowHideWhenMenu = %s,\n",            tostring(o.windowHideWhenMenu)))
    io.write(string.format("    windowHideWhenSymbolChat = %s,\n",      tostring(o.windowHideWhenSymbolChat)))
    io.write(string.format("    windowHideWhenMenuUnavailable = %s,\n", tostring(o.windowHideWhenMenuUnavailable)))
    io.write(string.format("    windowHideWhenNoMats = %s,\n",          tostring(o.windowHideWhenNoMats)))
    io.write(string.format("    useCustomTheme = %s,\n",                tostring(o.useCustomTheme)))
    io.write(string.format("    overrideBackgroundAlpha = %s,\n",       tostring(o.overrideBackgroundAlpha)))
    io.write(string.format("    backgroundAlphaPct = %d,\n",            o.backgroundAlphaPct))
    io.write(string.format("    windowNoTitleBar = \"%s\",\n",          o.windowNoTitleBar))
    io.write(string.format("    windowNoResize = \"%s\",\n",            o.windowNoResize))
    io.write(string.format("    windowNoMove = \"%s\",\n",              o.windowNoMove))
    io.write(string.format("    windowX = %f,\n",                       o.windowX))
    io.write(string.format("    windowY = %f,\n",                       o.windowY))
    io.write(string.format("    showProgressBars = %s,\n",              tostring(o.showProgressBars)))
    io.write(string.format("    textColor = 0x%08X,\n",                 o.textColor))
    io.write(string.format("    barHeight = %f,\n",                     o.barHeight))
    io.write(string.format("    barWidth = %f,\n",                      o.barWidth))
    io.write(string.format("    showClassReference = %s,\n",            tostring(o.showClassReference)))
    io.write(string.format("    referenceClassIndex = %d,\n",           o.referenceClassIndex))
    io.write(string.format("    referencePlanIndex = %d,\n",            o.referencePlanIndex))
    io.write("    selectedPlanByClass = {\n")
    for k, v in pairs(o.selectedPlanByClass) do
        io.write(string.format("        [%d] = %d,\n", tonumber(k) or 0, v))
    end
    io.write("    },\n")
    io.write(string.format("    manualClassOverride = %s,\n", tostring(o.manualClassOverride)))
    io.write("    customPlanByClass = {\n")
    for k, v in pairs(o.customPlanByClass) do
        io.write(string.format(
            "        [%d] = { hp=%d, tp=%d, pow=%d, def=%d, mind=%d, evade=%d, luck=%d },\n",
            tonumber(k) or 0,
            v.hp or 0, v.tp or 0, v.pow or 0, v.def or 0,
            v.mind or 0, v.evade or 0, v.luck or 0))
    end
    io.write("    },\n")
    io.write("}\n")
    io.close(file)
end

----------------------------------------------------------------------
-- Drawing primitives
----------------------------------------------------------------------
local BAR_COLORS = {
    HP    = 0xFF40D040,
    TP    = 0xFF4080FF,
    POWER = 0xFFE04040,
    MIND  = 0xFF40D0E0,
    EVADE = 0xFFB060E0,
    DEF   = 0xFF90A0B0,
    LUCK  = 0xFFFFE040,
    TOTAL = 0xFFFFFFFF,
}

local function drawColoredBar(value, maxValue, color)
    local pct = 0
    if maxValue and maxValue > 0 then
        pct = math.min(1, value / maxValue)
    end
    if color == nil then color = ratioColor(pct) end
    local c = GetColorAsFloats(color)
    imgui.PushStyleColor("PlotHistogram", c.r, c.g, c.b, c.a)
    imgui.ProgressBar(pct, options.barWidth, options.barHeight, "")
    imgui.PopStyleColor()
end

-- Renders one material row: name | used / max | remaining | bar
local function drawMatRow(label, used, max, color)
    local remaining = math.max(0, (max or 0) - used)
    imgui.Text(string.format("%-7s", label))
    imgui.SameLine(70)
    if max and max > 0 then
        imgui.Text(string.format("%3d / %-3d", used, max))
    else
        imgui.Text(string.format("%3d / ?  ", used))
    end
    imgui.SameLine(140)
    imgui.Text(string.format("(%d left)", remaining))
    if options.showProgressBars then
        imgui.SameLine(220)
        drawColoredBar(used, max or 1, color)
    end
end

-- Editable row for the Custom plan. DragInt format must be "%.0f" —
-- PSOBB's binding treats the value as float.
local function drawMatRowEditable(label, used, plan, key, color)
    local max = plan[key] or 0
    local remaining = math.max(0, max - used)
    imgui.Text(string.format("%-7s", label))
    imgui.SameLine(70)
    imgui.Text(string.format("%3d /", used))
    imgui.SameLine(0, 4)
    imgui.PushItemWidth(40)
    local changed, newVal = imgui.DragInt("##custom_" .. key, max, 0.5, 0, 250, "%.0f")
    imgui.PopItemWidth()
    if changed then
        plan[key] = math.max(0, math.min(250, math.floor(newVal + 0.5)))
        SaveOptions(options)
    end
    imgui.SameLine(150)
    imgui.Text(string.format("(%d left)", remaining))
    if options.showProgressBars then
        imgui.SameLine(220)
        drawColoredBar(used, max > 0 and max or 1, color)
    end
end

local function renderError(msg)
    imgui.TextColored(1, 0.5, 0.5, 1, msg)
end

----------------------------------------------------------------------
-- Main panel
----------------------------------------------------------------------
local function readPlayerName(addr)
    local ok, s = pcall(pso.read_wstr, addr + OFF_NAME, 24)
    if not ok or s == nil then return "?" end
    if string.sub(s, 1, 1) == "\t" then
        s = string.sub(s, 3)
    end
    return s
end

-- nil means first frame after load (not a real character switch).
local _lastDetectedClass = nil

local DrawMaterialsInfo = function()
    local idx = pso.read_u32(_PlayerMyIndex)
    local addr = pso.read_u32(_PlayerArray + 4 * idx)
    if addr == 0 then
        renderError("No character loaded")
        return
    end

    local name        = readPlayerName(addr)
    local level       = pso.read_u32(addr + OFF_LEVEL) + 1
    local actualClass = pso.read_u8(addr + OFF_CLASS)
    local actualName  = CLASS_NAMES[actualClass] or string.format("Class %d", actualClass)

    local dirty = false

    if _lastDetectedClass ~= nil and _lastDetectedClass ~= actualClass then
        if options.manualClassOverride then
            options.manualClassOverride = false
            dirty = true
        end
    end
    _lastDetectedClass = actualClass

    if not options.manualClassOverride and options.referenceClassIndex ~= actualClass then
        options.referenceClassIndex = actualClass
        dirty = true
    end

    local savedPlanIdx = options.selectedPlanByClass[options.referenceClassIndex]
    if savedPlanIdx and options.referencePlanIndex ~= savedPlanIdx then
        options.referencePlanIndex = savedPlanIdx
    end

    -- Clamp plan index to [1, #plans + 1] (the +1 is the Custom slot).
    do
        local cd = CLASS_PLANS[options.referenceClassIndex]
        if cd and cd.plans then
            local maxIdx = #cd.plans + 1
            if options.referencePlanIndex < 1 or options.referencePlanIndex > maxIdx then
                options.referencePlanIndex = 1
            end
        end
    end

    if dirty then SaveOptions(options) end

    local mats = {
        HP    = math.floor(pso.read_u16(addr + MATERIAL_OFFSETS.HP) / 2),
        TP    = math.floor(pso.read_u16(addr + MATERIAL_OFFSETS.TP) / 2),
        POW   = pso.read_u8(addr + MATERIAL_OFFSETS.POWER),
        MIND  = pso.read_u8(addr + MATERIAL_OFFSETS.MIND),
        EVADE = pso.read_u8(addr + MATERIAL_OFFSETS.EVADE),
        DEF   = pso.read_u8(addr + MATERIAL_OFFSETS.DEFENSE),
        LUCK  = pso.read_u8(addr + MATERIAL_OFFSETS.LUCK),
    }
    local statTotal = mats.POW + mats.MIND + mats.EVADE + mats.DEF + mats.LUCK

    -- Header
    imgui.TextColored(0.7, 0.85, 1, 1, name)
    imgui.SameLine()
    imgui.TextColored(0.65, 0.65, 0.65, 1, string.format("- %s Lv %d", actualName, level))
    imgui.Spacing()

    -- Class dropdown
    local classLabels = {}
    for _, cid in ipairs(CLASS_ORDER) do
        table.insert(classLabels, CLASS_NAMES[cid])
    end
    -- PSOBB's imgui.Combo is 1-indexed (not 0-indexed like standard imgui)
    local classDropIdx = 1
    for i, cid in ipairs(CLASS_ORDER) do
        if cid == options.referenceClassIndex then classDropIdx = i; break end
    end

    imgui.PushItemWidth(140)
    local changedClass, newClassIdx = imgui.Combo("Class##class", classDropIdx, classLabels, #classLabels)
    imgui.PopItemWidth()
    if changedClass then
        options.referenceClassIndex = CLASS_ORDER[newClassIdx]
        options.referencePlanIndex = options.selectedPlanByClass[options.referenceClassIndex] or 1
        options.manualClassOverride = (options.referenceClassIndex ~= actualClass)
        SaveOptions(options)
    end

    -- Reset-to-actual-class button (only shows if currently browsing another class)
    if options.referenceClassIndex ~= actualClass then
        imgui.SameLine()
        if imgui.Button(string.format("Use %s", actualName)) then
            options.referenceClassIndex = actualClass
            options.referencePlanIndex = options.selectedPlanByClass[actualClass] or 1
            options.manualClassOverride = false
            SaveOptions(options)
        end
    end

    local classID   = options.referenceClassIndex
    local classData = CLASS_PLANS[classID]

    -- Plan dropdown (or warning if no plans defined)
    if classData and classData.plans and #classData.plans > 0 then
        local planLabels = {}
        for _, p in ipairs(classData.plans) do table.insert(planLabels, p.name) end
        table.insert(planLabels, "Custom")
        local customPlanIdx = #classData.plans + 1

        local planIdx = options.referencePlanIndex or 1
        if planIdx < 1 or planIdx > #planLabels then planIdx = 1 end

        imgui.SameLine()
        imgui.PushItemWidth(260)
        local changedPlan, newPlanIdx = imgui.Combo("Plan##plan", planIdx, planLabels, #planLabels)
        imgui.PopItemWidth()
        if changedPlan then
            -- Seed Custom from the previously-shown plan on first switch.
            if newPlanIdx == customPlanIdx
                and options.customPlanByClass[options.referenceClassIndex] == nil
            then
                local seed = classData.plans[planIdx]
                if seed == nil then seed = classData.plans[1] end
                options.customPlanByClass[options.referenceClassIndex] = {
                    hp    = seed.hp    or 0,
                    tp    = seed.tp    or 0,
                    pow   = seed.pow   or 0,
                    def   = seed.def   or 0,
                    mind  = seed.mind  or 0,
                    evade = seed.evade or 0,
                    luck  = seed.luck  or 0,
                }
            end
            options.referencePlanIndex = newPlanIdx
            options.selectedPlanByClass[options.referenceClassIndex] = newPlanIdx
            SaveOptions(options)
            planIdx = newPlanIdx
        end

        -- Hard re-clamp
        if planIdx < 1 or planIdx > #planLabels then
            planIdx = 1
            options.referencePlanIndex = 1
        end

        local isCustom = (planIdx == customPlanIdx)
        local plan
        if isCustom then
            plan = options.customPlanByClass[options.referenceClassIndex]
            if plan == nil then
                plan = { hp=0, tp=0, pow=0, def=0, mind=0, evade=0, luck=0 }
                options.customPlanByClass[options.referenceClassIndex] = plan
            end
        else
            plan = classData.plans[planIdx]
        end
        if plan == nil then
            imgui.TextColored(1, 0.4, 0.4, 1, "Plan index out of range; resetting")
            options.referencePlanIndex = 1
            return
        end

        -- Stat total bar
        imgui.Text(string.format("Stat total: %d / %d", statTotal, classData.total_stat_cap))
        imgui.SameLine(220)
        drawColoredBar(statTotal, classData.total_stat_cap, BAR_COLORS.TOTAL)

        imgui.Separator()

        if isCustom then
            drawMatRowEditable("HP",    mats.HP,    plan, "hp",    BAR_COLORS.HP)
            drawMatRowEditable("TP",    mats.TP,    plan, "tp",    BAR_COLORS.TP)
            drawMatRowEditable("Power", mats.POW,   plan, "pow",   BAR_COLORS.POWER)
            drawMatRowEditable("Mind",  mats.MIND,  plan, "mind",  BAR_COLORS.MIND)
            drawMatRowEditable("Evade", mats.EVADE, plan, "evade", BAR_COLORS.EVADE)
            drawMatRowEditable("Def",   mats.DEF,   plan, "def",   BAR_COLORS.DEF)
            drawMatRowEditable("Luck",  mats.LUCK,  plan, "luck",  BAR_COLORS.LUCK)
        else
            drawMatRow("HP",    mats.HP,    plan.hp,    BAR_COLORS.HP)
            drawMatRow("TP",    mats.TP,    plan.tp,    BAR_COLORS.TP)
            drawMatRow("Power", mats.POW,   plan.pow,   BAR_COLORS.POWER)
            drawMatRow("Mind",  mats.MIND,  plan.mind,  BAR_COLORS.MIND)
            drawMatRow("Evade", mats.EVADE, plan.evade, BAR_COLORS.EVADE)
            drawMatRow("Def",   mats.DEF,   plan.def,   BAR_COLORS.DEF)
            drawMatRow("Luck",  mats.LUCK,  plan.luck,  BAR_COLORS.LUCK)
        end

        if (not isCustom) and (plan.mag or plan.units or plan.shield) then
            imgui.Spacing()
            imgui.TextColored(0.6, 0.7, 0.85, 1, "Plan equipment:")
            if plan.mag    then imgui.Text("  Mag:    " .. plan.mag) end
            if plan.units  then imgui.Text("  Units:  " .. plan.units) end
            if plan.shield then imgui.Text("  Shield: " .. plan.shield) end
        end

        if isCustom then
            imgui.Spacing()
            imgui.TextColored(0.6, 0.7, 0.85, 1, "Edit targets above. Saved automatically.")
        end

        -- Warn if comparing against a different class than the player actually is
        if classID ~= actualClass then
            imgui.Spacing()
            imgui.TextColored(1, 0.7, 0.4, 1, string.format(
                "Comparing against %s plan (your class is %s)", classLabels[classDropIdx], actualName))
        end
    else
        imgui.TextColored(1, 0.6, 0.4, 1, "No plan data for this class yet.")
        imgui.Separator()
        drawMatRow("HP",    mats.HP,    nil, BAR_COLORS.HP)
        drawMatRow("TP",    mats.TP,    nil, BAR_COLORS.TP)
        drawMatRow("Power", mats.POW,   nil, BAR_COLORS.POWER)
        drawMatRow("Mind",  mats.MIND,  nil, BAR_COLORS.MIND)
        drawMatRow("Evade", mats.EVADE, nil, BAR_COLORS.EVADE)
        drawMatRow("Def",   mats.DEF,   nil, BAR_COLORS.DEF)
        drawMatRow("Luck",  mats.LUCK,  nil, BAR_COLORS.LUCK)
        imgui.Text(string.format("Stat total used: %d", statTotal))
    end
end

----------------------------------------------------------------------
-- Window / present
----------------------------------------------------------------------
-- Local upvalue to avoid the global-name collision with other addons.
local ConfigurationWindow

local function present()
    local changedOptions = false
    if options.configurationEnableWindow then
        ConfigurationWindow.open = true
        options.configurationEnableWindow = false
    end

    ConfigurationWindow.Update()
    if ConfigurationWindow.changed then
        changedOptions = true
        ConfigurationWindow.changed = false
        SaveOptions(options)
    end

    if options.enable == false then return end

    if options.windowEnableWindow
        and (options.windowHideWhenMenu == false or IsMenuOpen() == false)
        and (options.windowHideWhenSymbolChat == false or IsSymbolChatOpen() == false)
        and (options.windowHideWhenMenuUnavailable == false or IsMenuUnavailable() == false)
        and (options.windowHideWhenNoMats == false or HasMaterialItem() == true)
    then
        if lib_theme_loaded and options.useCustomTheme then
            lib_theme.Push()
        end

        if options.overrideBackgroundAlpha then
            local a = math.max(0, math.min(100, options.backgroundAlphaPct)) / 100
            imgui.PushStyleColor("WindowBg", 0.05, 0.05, 0.08, a)
        end

        if changedOptions then
            changedOptions = false
            imgui.SetNextWindowPos(options.windowX, options.windowY, "Always")
        end

        imgui.Begin("Materials Used", nil, {
            options.windowNoTitleBar,
            options.windowNoResize,
            options.windowNoMove,
            "AlwaysAutoResize",
        })

        DrawMaterialsInfo()
        imgui.End()

        if options.overrideBackgroundAlpha then
            imgui.PopStyleColor(1)
        end

        if lib_theme_loaded and options.useCustomTheme then
            lib_theme.Pop()
        end
    end
end

local function init()
    ConfigurationWindow = cfg.ConfigurationWindow(options, lib_theme_loaded)

    core_mainmenu.add_button("Mat Tracker", function()
        ConfigurationWindow.open = not ConfigurationWindow.open
    end)

    if lib_theme_loaded == false then
        print("Materials Tracker: lib_theme couldn't be loaded")
    end

    return {
        name = "Materials Usage Tracker",
        version = "2.0",
        author = "you",
        description = "Live material usage with per-class limits.",
        present = present,
    }
end

return { __addon = { init = init } }
