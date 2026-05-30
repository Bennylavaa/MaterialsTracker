local function PresentColorEditor(label, col, col_d)
    local changed = false
    local i =
    {
        bit.band(bit.rshift(col, 16), 0xFF),
        bit.band(bit.rshift(col, 8), 0xFF),
        bit.band(col, 0xFF),
        bit.band(bit.rshift(col, 24), 0xFF),
    }

    local ids = { "##X", "##Y", "##Z", "##W" }
    local fmt = { "R:%3.0f", "G:%3.0f", "B:%3.0f", "A:%3.0f" }

    imgui.BeginGroup()
    imgui.PushID(label)

    imgui.PushItemWidth(50)
    for n = 1, 4, 1 do
        local changedDragInt = false
        if n ~= 1 then
            imgui.SameLine(0, 5)
        end

        changedDragInt, i[n] = imgui.DragInt(ids[n], i[n], 1.0, 0, 255, fmt[n])
    end
    imgui.PopItemWidth()

    imgui.SameLine(0, 5)
    imgui.ColorButton(i[1] / 255, i[2] / 255, i[3] / 255, 1.0)
    if imgui.IsItemHovered() then
        imgui.SetTooltip(
            string.format(
                "Color:\n#%02X%02X%02X%02X",
                i[1], i[2], i[3], i[4]
            )
        )
    end

    imgui.SameLine(0, 5)
    imgui.Text(label)

    col = bit.lshift(i[4], 24) + bit.lshift(i[1], 16) +  bit.lshift(i[2], 8) +  i[3]

    imgui.SameLine(0, 5)
    if imgui.Button("Reset") then
        col = col_d
    end

    imgui.PopID()
    imgui.EndGroup()

    return col
end

local function ConfigurationWindow(configuration, customTheme)
    local this =
    {
        title = "Materials Tracker - Configuration",
        fontScale = 1.0,
        open = false,
        changed = false,
    }

    local _configuration = configuration

    local _showWindowSettings = function()
        local success
        local changedDragInt

        if imgui.Checkbox("Enable", _configuration.windowEnableWindow) then
            _configuration.windowEnableWindow = not _configuration.windowEnableWindow
            this.changed = true
        end

        if customTheme then
            if imgui.Checkbox("Use custom theme", _configuration.useCustomTheme) then
                _configuration.useCustomTheme = not _configuration.useCustomTheme
                this.changed = true
            end
        end

        if imgui.Checkbox("Hide when menus are open", _configuration.windowHideWhenMenu) then
            _configuration.windowHideWhenMenu = not _configuration.windowHideWhenMenu
            this.changed = true
        end
        
        if imgui.Checkbox("Hide when symbol chat/word select is open", _configuration.windowHideWhenSymbolChat) then
            _configuration.windowHideWhenSymbolChat = not _configuration.windowHideWhenSymbolChat
            this.changed = true
        end
        
        if imgui.Checkbox("Hide when the menu is unavailable", _configuration.windowHideWhenMenuUnavailable) then
            _configuration.windowHideWhenMenuUnavailable = not _configuration.windowHideWhenMenuUnavailable
            this.changed = true
        end

        if imgui.Checkbox("Hide when no material items in inventory", _configuration.windowHideWhenNoMats) then
            _configuration.windowHideWhenNoMats = not _configuration.windowHideWhenNoMats
            this.changed = true
        end

        if imgui.Checkbox("No title bar", _configuration.windowNoTitleBar == "NoTitleBar") then
            if _configuration.windowNoTitleBar == "NoTitleBar" then
                _configuration.windowNoTitleBar = ""
            else
                _configuration.windowNoTitleBar = "NoTitleBar"
            end
            this.changed = true
        end

        if imgui.Checkbox("No resize", _configuration.windowNoResize == "NoResize") then
            if _configuration.windowNoResize == "NoResize" then
                _configuration.windowNoResize = ""
            else
                _configuration.windowNoResize = "NoResize"
            end
            this.changed = true
        end
        
        if imgui.Checkbox("No Move", _configuration.windowNoMove == "NoMove") then
            if _configuration.windowNoMove == "NoMove" then
                _configuration.windowNoMove = ""
            else
                _configuration.windowNoMove = "NoMove"
            end
            this.changed = true
        end

        if imgui.Checkbox("Show Progress Bars", _configuration.showProgressBars) then
            _configuration.showProgressBars = not _configuration.showProgressBars
            this.changed = true
        end

        if imgui.Checkbox("Override background opacity", _configuration.overrideBackgroundAlpha) then
            _configuration.overrideBackgroundAlpha = not _configuration.overrideBackgroundAlpha
            this.changed = true
        end

        if _configuration.overrideBackgroundAlpha then
            imgui.PushItemWidth(150)
            local changedAlpha, newAlpha = imgui.DragInt(
                "##BgAlpha", _configuration.backgroundAlphaPct, 1.0, 0, 100, "Background opacity: %3.0f%%")
            imgui.PopItemWidth()
            if changedAlpha then
                _configuration.backgroundAlphaPct = math.max(0, math.min(100, math.floor(newAlpha + 0.5)))
                this.changed = true
            end
        end

        local oldTextColor = _configuration.textColor
        _configuration.textColor = PresentColorEditor("Text Color", _configuration.textColor, 0xFFFFFFFF)
        if oldTextColor ~= _configuration.textColor then
            this.changed = true
        end

        imgui.PushItemWidth(110)
        changedDragInt, _configuration.windowX = imgui.DragInt("##X", _configuration.windowX, 1.0, 0, 0, "X: %4.0f")
        if changedDragInt then
            this.changed = true
        end

        imgui.SameLine(0, 5)
        changedDragInt, _configuration.windowY = imgui.DragInt("##Y", _configuration.windowY, 1.0, 0, 0, "Y: %4.0f")
        if changedDragInt then
            this.changed = true
        end
        
        changedDragInt, _configuration.barWidth = imgui.DragInt("##BarWidth", _configuration.barWidth, 1.0, 50, 300, "Bar Width: %4.0f")
        if changedDragInt then
            this.changed = true
        end

        imgui.SameLine(0, 5)
        changedDragInt, _configuration.barHeight = imgui.DragInt("##BarHeight", _configuration.barHeight, 1.0, 5, 50, "Bar Height: %4.0f")
        if changedDragInt then
            this.changed = true
        end
        imgui.PopItemWidth()
    end

    this.Update = function()
        if this.open == false then
            return
        end

        local success

        imgui.SetNextWindowSize(500, 400, 'FirstUseEver')
        success, this.open = imgui.Begin(this.title, this.open)
        imgui.SetWindowFontScale(this.fontScale)

        _showWindowSettings()

        imgui.End()
    end

    return this
end

return
{
    ConfigurationWindow = ConfigurationWindow,
}