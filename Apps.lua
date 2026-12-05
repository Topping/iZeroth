-------------------------------------------------------------------------------
--  iZeroth Apps.lua - the built-in Settings app. It is an ordinary app: it
--  uses only what SDK.md describes. Every app's `settings` switches show here
--  under the app's name, then the phone's own.
-------------------------------------------------------------------------------
local Z = iZeroth
local K = Z.Kit
local C, SIZE = K.C, K.SIZE
local floor = math.floor

local ui = { toggles = {} }

Z.RegisterApp({
    id = "settings", name = "Settings", glyph = "gear", color = Z.GREY, order = 1000,
    Build = function(page, body, width)
        local _, content = Z.Scroller(body, 0, 0)
        local _, y = Z.Title(content, "Settings")
        local function keep(list) for _, t in ipairs(list) do ui.toggles[#ui.toggles + 1] = t end end
        for _, a in ipairs(Z.Apps()) do
            if type(a.settings) == "table" and #a.settings > 0 then
                y = Z.Label(content, y, string.upper(a.name or a.id))
                local list
                y, list = Z.Toggles(content, y, a.settings)
                keep(list)
            end
        end
        y = Z.Label(content, y, "PHONE")
        local pc = Z.Card(content, y, 5 * 40 + 8)
        local mode = K.Toggle(pc, "Phone on", function() return Z.ModeOn() end, function(v) if not v then Z.SetMode(false) end end, width - 24 - 28)
        mode:SetPoint("TOPLEFT", pc, "TOPLEFT", 14, -9)
        local d1 = K.Divider(pc); d1:SetPoint("TOPLEFT", pc, "TOPLEFT", 14, -44); d1:SetPoint("RIGHT", pc, "RIGHT", 0, 0)
        local mini = K.Toggle(pc, "Minimap icon", function() return Z.MinimapOn() end, function(v) Z.SetMinimap(v) end, width - 24 - 28)
        mini:SetPoint("TOPLEFT", pc, "TOPLEFT", 14, -49)
        local d2 = K.Divider(pc); d2:SetPoint("TOPLEFT", pc, "TOPLEFT", 14, -84); d2:SetPoint("RIGHT", pc, "RIGHT", 0, 0)
        local pillT = K.Toggle(pc, "Floating pill", function() return Z.PillOn() end, function(v) Z.SetPill(v) end, width - 24 - 28)
        pillT:SetPoint("TOPLEFT", pc, "TOPLEFT", 14, -89)
        keep({ mode, mini, pillT })
        local d3 = K.Divider(pc); d3:SetPoint("TOPLEFT", pc, "TOPLEFT", 14, -124); d3:SetPoint("RIGHT", pc, "RIGHT", 0, 0)
        local size = K.Text(pc, SIZE.body, C.text, "regular")
        size:SetPoint("TOPLEFT", pc, "TOPLEFT", 14, -142)
        size:SetText("Size")
        ui.sizeValue = K.Text(pc, SIZE.body, C.text2, "medium", { justify = "CENTER", width = 48 })
        local plus = K.Button(pc, nil, "ghost", { icon = "plus", height = 26, onClick = function() Z.SetScale(Z.UserScale() + 0.05); ui.paint() end })
        plus:SetWidth(30); plus:SetPoint("TOPRIGHT", pc, "TOPRIGHT", -12, -134)
        ui.sizeValue:SetPoint("RIGHT", plus, "LEFT", -2, 0)
        local minus = K.Button(pc, nil, "ghost", { icon = "minus", height = 26, onClick = function() Z.SetScale(Z.UserScale() - 0.05); ui.paint() end })
        minus:SetWidth(30); minus:SetPoint("RIGHT", ui.sizeValue, "LEFT", -2, 0)
        local d4 = K.Divider(pc); d4:SetPoint("TOPLEFT", pc, "TOPLEFT", 14, -164); d4:SetPoint("RIGHT", pc, "RIGHT", 0, 0)
        local away = CreateFrame("Button", nil, pc)
        away:SetSize(width - 24, 40); away:SetPoint("TOPLEFT", pc, "TOPLEFT", 0, -166)
        local at = K.Text(away, SIZE.body, C.teal, "medium"); at:SetPoint("LEFT", away, "LEFT", 14, 0); at:SetText("Put phone away")
        away:SetScript("OnClick", function() Z.Hide() end)
        y = y - (5 * 40 + 8) - 14
        local hint = K.Text(content, SIZE.label, C.text2, "regular", { wrap = true, width = width - 52 })
        hint:SetPoint("TOPLEFT", content, "TOPLEFT", 26, y)
        hint:SetText("/phone, the minimap icon, or the floating pill opens the phone. Drag the bezel or pill to move; /phone reset puts them back.")
        content.SetContentHeight(-y + 60)
        ui.content = content
        function ui.paint()
            for _, t in ipairs(ui.toggles) do t.Refresh() end
            ui.sizeValue:SetText(floor(Z.UserScale() * 100 + 0.5) .. "%")
        end
    end,
    OnShow = function()
        if ui.content then ui.content.Reset() end
        if ui.paint then ui.paint() end
    end,
})
