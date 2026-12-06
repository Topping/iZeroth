-------------------------------------------------------------------------------
--  iZeroth Phone.lua - the phone itself and the app interface.
--  A dark bezel with rounded corners, a clipped screen, a dynamic island, a
--  status bar (server time, latency bars, a battery that is the average
--  durability of your gear), a home screen with one icon per registered app,
--  notifications (a banner on the phone, a toast where it lives when it is put
--  away). Apps come from iZeroth.RegisterApp (SDK.md); the phone only shows
--  them. /phone toggles it, /phone mode switches the phone on or off.
--  Nothing here is secure; every uncertain API goes through Z.Quiet.
-------------------------------------------------------------------------------
local Z = iZeroth
local Ph = Z                     -- the public API lives on the iZeroth table
local K = Z.Kit
local C, SIZE = K.C, K.SIZE
local Quiet, Num = Z.Quiet, Z.Num
local floor, max, min = math.floor, math.max, math.min

_G["BINDING_HEADER_IZEROTH"] = "iZeroth"
_G["BINDING_NAME_IZEROTH_PHONE"] = "Toggle phone"

-- The screen is a square-cornered clip rectangle. Its corner must lie inside the bezel's
-- 44 px rounding, or it pokes out: that needs a bezel of at least 44 * (1 - 0.707) = 12.9 px.
local PW, PH, BEZEL, SCREEN_R = 306, 626, 13, 31
local SW, SH = PW - 2 * BEZEL, PH - 2 * BEZEL        -- 280 x 600
local TOP, BOTTOM = 46, 24                           -- app body insets: status bar, home indicator
Ph.SW, Ph.SH, Ph.TOP, Ph.BOTTOM = SW, SH, TOP, BOTTOM
local SLIDE, OPEN, BANNER_FOR = 0.22, 0.16, 4
local function hex(s) return { tonumber(string.sub(s, 1, 2), 16) / 255, tonumber(string.sub(s, 3, 4), 16) / 255, tonumber(string.sub(s, 5, 6), 16) / 255 } end
local BEZEL_C, APP_BG, RED, BLUE = hex("0A0C10"), hex("0D1015"), hex("E5534B"), hex("4C8DF6")
Ph.APP_BG, Ph.RED, Ph.BLUE, Ph.GREY = APP_BG, RED, BLUE, hex("5B6470")
Ph.Rgb = hex

local frame, screen, chrome, bannerClip, banner, toast
local minimapBtn, pill
local status = {}
local islandAct                  -- { id, app, text, icon, color, payload, untilAt }
local pages, built = {}, {}
local apps, order = {}, {}       -- id -> app, and the apps in home-screen order
local current = "home"
local queue = {}                 -- functions run on the next frame
local modeListeners = {}
local layoutApps                 -- defined with the home screen
local unseenCount = 0
local PILL_W, PILL_BADGE_W, PILL_EXP_W, PILL_H = 56, 68, 228, 28
local syncLaunchers, showPillNotify, collapsePillNotify

local function now() return GetTime and GetTime() or 0 end
local function later(fn) queue[#queue + 1] = fn end
local function say(msg) Z.Print(msg) end
local function call(app, name, ...)
    local fn = app and app[name]
    if type(fn) ~= "function" then return nil end
    local ok, r = pcall(fn, ...)
    if not ok then
        local key = "app " .. tostring(app.id) .. " " .. name
        if not Z.failures[key] then Z.failures[key] = tostring(r); say("|cffff6060error|r in the " .. tostring(app.name or app.id) .. " app (" .. name .. "): " .. tostring(r)) end
        return nil
    end
    return r
end

-------------------------------------------------------------------------------
--  Mode and settings
-------------------------------------------------------------------------------
function Ph.ModeOn() return Z.DB().on ~= false end
function Ph.MinimapOn() return Z.DB().minimap ~= false end
function Ph.PillOn() return Z.DB().pill ~= false end
local function userScale()
    local s = Num(Z.DB().scale) or 1
    return max(0.8, min(1.3, s))
end
Ph.UserScale = userScale
-- fn(on) whenever the phone is switched on or off
function Ph.OnMode(fn) modeListeners[#modeListeners + 1] = fn end

-------------------------------------------------------------------------------
--  Placement: the centre in UIParent units (iZerothDB.ui.pos.phone / pill), clamped
-------------------------------------------------------------------------------
local function pillPoint(w)
    local W, H = UIParent:GetWidth() or 1024, UIParent:GetHeight() or 768
    local pw, ph = w or PILL_W, PILL_H
    local p = K.DB().pos and K.DB().pos.pill
    local cx, cy
    if p and Num(p.cx) and Num(p.cy) then cx, cy = p.cx, p.cy else cx, cy = W - 36 - pw / 2, 28 + ph / 2 end
    cx = max(pw / 2 + 4, min(W - pw / 2 - 4, cx))
    cy = max(ph / 2 + 4, min(H - ph / 2 - 4, cy))
    return cx, cy
end
local function restPoint()
    local W, H = UIParent:GetWidth() or 1024, UIParent:GetHeight() or 768
    local s = userScale()
    local w, h = PW * s, PH * s
    local cx, cy
    if frame and frame.__fromPill then
        cx, cy = pillPoint()
    else
        local p = K.DB().pos and K.DB().pos.phone
        if p and Num(p.cx) and Num(p.cy) then cx, cy = p.cx, p.cy else cx, cy = W - 36 - w / 2, 28 + h / 2 end
    end
    cx = max(w / 2, min(W - w / 2, cx))
    cy = max(h / 2, min(H - h / 2, cy))
    return cx, cy
end
-- v: 0 = put away (folded into pill, or below the screen edge at 94% size), 1 = in hand
local function anchor(v)
    if frame.__dragging then return end
    local base = userScale()
    local cx, cy = restPoint()
    if frame.__fromPill then
        local px, py = pillPoint()
        local s = base * (0.22 + 0.78 * v)
        local curX = px + (cx - px) * v
        local curY = py + (cy - py) * v
        frame:SetScale(s)
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", curX / s, curY / s)
        return
    end
    local s = base * (0.94 + 0.06 * v)
    frame:SetScale(s)
    local slide = (cy + PH * base / 2 + 16) * (1 - v)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx / s, (cy - slide) / s)
end
local function savePos()
    local okC, x, y = Quiet("phone GetCenter", frame.GetCenter, frame)
    local okS, s = Quiet("phone GetScale", frame.GetScale, frame)
    s = okS and Num(s) or userScale()
    if not (okC and Num(x) and Num(y)) then return end
    local d = K.DB()
    d.pos = d.pos or {}
    d.pos.phone = { cx = x * s, cy = y * s }
    frame.__fromPill = nil
    anchor(1)
end

-------------------------------------------------------------------------------
--  Status bar: time, signal (latency), battery (durability)
-------------------------------------------------------------------------------
local function serverTime()
    local ok, h, m = Quiet("GetGameTime", GetGameTime)
    if ok and Num(h) and Num(m) then return string.format("%02d:%02d", h, m) end
    local okD, s = Quiet("date", date, "%H:%M")
    if okD and type(s) == "string" then return s end
    return "--:--"
end
Ph.ServerTime = serverTime
-- world latency in ms -> 1..4 bars (nil when unknown)
local function signal()
    local ok, _, _, home, world = Quiet("GetNetStats", GetNetStats)
    local ms = ok and (Num(world) or Num(home)) or nil
    if not ms then return nil end
    if ms < 80 then return 4, ms elseif ms < 180 then return 3, ms elseif ms <= 400 then return 2, ms end
    return 1, ms
end
-- average durability of equipped items, 0..100 (100 when nothing can break)
local function battery()
    local sum, n = 0, 0
    for slot = 1, 19 do
        local ok, cur, mx = Quiet("GetInventoryItemDurability", GetInventoryItemDurability, slot)
        if not ok then break end
        if Num(cur) and Num(mx) and mx > 0 then sum, n = sum + cur / mx, n + 1 end
    end
    if n == 0 then return 100 end
    return floor(sum / n * 100 + 0.5)
end
Ph.Battery, Ph.Signal = battery, signal

local function paintStatus()
    if not status.time then return end
    status.time:SetText(serverTime())
    local sideAlpha = 1 - (status.islandExp or 0) * 0.88
    status.time:SetAlpha(sideAlpha)
    local bars = signal()
    for i, b in ipairs(status.bars) do b:SetAlpha(((bars == nil or i <= bars) and 1 or 0.28) * sideAlpha) end
    local pct = battery()
    status.pctValue = pct
    status.pct:SetText(pct .. "%")
    local col = (pct < 15 and RED) or (pct < 30 and C.amber) or C.white
    status.fill:SetWidth(max(1, 17.6 * pct / 100))
    K.Tint(status.fill, col, 1)
    K.Color(status.pct, pct < 30 and col or C.white)
    status.pct:SetAlpha(sideAlpha)
    status.battery:SetAlpha(0.55 * sideAlpha)
    status.fill:SetAlpha(sideAlpha)
end

local function applyIsland(v)
    status.islandExp = v
    if not status.island then return end
    local w = 72 + (176 - 72) * v
    status.island:SetWidth(w)
    if status.lens then status.lens:SetAlpha(max(0, 1 - v * 2.5)) end
    local ca = max(0, (v - 0.35) / 0.65)
    if status.islIcon then status.islIcon:SetAlpha(ca) end
    if status.islText then status.islText:SetAlpha(ca) end
    paintStatus()
end

-- Dynamic Island Live Activity: Z.SetIsland(id, { text, icon, color, duration, app, payload })
function Ph.SetIsland(id, opts)
    if type(id) == "table" then opts = id; id = opts.id or opts.app or "activity" end
    if type(opts) == "string" then opts = { text = opts } end
    if type(opts) ~= "table" or not Ph.ModeOn() then return end
    local a = apps[opts.app or id]
    local dur = opts.duration
    if dur == nil then dur = 3.5 end
    islandAct = {
        id = id,
        app = opts.app or (a and id) or nil,
        payload = opts.payload,
        text = tostring(opts.text or ""),
        icon = opts.icon or (a and a.glyph) or "check",
        color = opts.color or (a and a.color) or C.teal,
        untilAt = (dur and dur > 0) and (now() + dur) or nil,
    }
    if status.island then
        K.SetIcon(status.islIcon, islandAct.icon)
        K.Tint(status.islIcon, islandAct.color, 1)
        status.islText:SetText(islandAct.text)
        status.island:EnableMouse(islandAct.app ~= nil)
        K.Tween(status.island, "expand", status.islandExp or 0, 1, 0.18, applyIsland)
    end
end

function Ph.ClearIsland(id)
    if not islandAct then return end
    if id and islandAct.id ~= id then return end
    islandAct = nil
    if status.island then
        status.island:EnableMouse(false)
        K.Tween(status.island, "expand", status.islandExp or 1, 0, 0.16, applyIsland)
    end
end

-------------------------------------------------------------------------------
--  Pages and the parts apps build with
-------------------------------------------------------------------------------
local function page(name)
    local p = pages[name]
    if p then return p end
    p = CreateFrame("Frame", nil, screen)
    p:SetSize(SW, SH)
    p:SetPoint("CENTER", screen, "CENTER", 0, 0)
    p:Hide()
    if name ~= "home" then
        p.bg = K.Solid(p, "BACKGROUND", APP_BG, 1, -8)
        p.bg:SetAllPoints()
        p.body = CreateFrame("Frame", nil, p)
        p.body:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -TOP)
        p.body:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, BOTTOM)
    end
    pages[name] = p
    return p
end

-- large title at the top of an app body; returns the text and the y below it
function Ph.Title(parent, text)
    local t = K.Text(parent, 26, C.text, "medium")
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", 18, -4)
    t:SetText(text)
    return t, -42
end

-- a clipped, wheel-scrolled area in parent: returns view, content; content.SetContentHeight(h)
function Ph.Scroller(parent, top, bottom)
    local view = CreateFrame("Frame", nil, parent)
    view:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, top or 0)
    view:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, bottom or 0)
    Quiet("SetClipsChildren", view.SetClipsChildren, view, true)
    local content = CreateFrame("Frame", nil, view)
    content:SetSize(SW, 10)
    content.offset, content.height = 0, 0
    local function place()
        content:ClearAllPoints()
        content:SetPoint("TOPLEFT", view, "TOPLEFT", 0, content.offset)
    end
    function content.Scroll(dy)
        local okH, vh = Quiet("view GetHeight", view.GetHeight, view)
        vh = okH and Num(vh) or (SH - TOP - BOTTOM)
        local h = content.height
        if type(content.measure) == "function" then h = content.measure() or h end
        content.offset = max(0, min(max(0, h - vh + 12), content.offset + dy))
        place()
    end
    function content.Reset() content.offset = 0; place() end
    function content.SetContentHeight(h) content.height = h or 0; content:SetHeight(max(10, h or 0)) end
    Quiet("EnableMouseWheel", view.EnableMouseWheel, view, true)
    view:SetScript("OnMouseWheel", function(_, delta) content.Scroll(-(delta or 0) * 48) end)
    place()
    Ph.scrollers[#Ph.scrollers + 1] = { view = view, content = content, vel = 0 }   -- dragged by Gestures below
    return view, content
end

-------------------------------------------------------------------------------
--  Gestures: a press and drag with the left button, read as a finger.
--    drag up or down over a Scroller   scrolls it, and it coasts when let go
--    drag up from the home bar         goes home
--    drag right from the left edge     back (the app's OnBack, else home)
--    drag left or right elsewhere      the app's OnSwipe("left" | "right")
--  Looked at every frame while the phone is out. A drag that started on a
--  button must not also click it: the button's clicks are switched off until
--  the mouse is let go.
-------------------------------------------------------------------------------
Ph.scrollers = {}
local g = {}                     -- the press in progress
local coasting                   -- the scroller still moving after a flick
local abs = math.abs

local function cursor()
    local ok, x, y = Quiet("GetCursorPosition", GetCursorPosition)
    local okS, s = Quiet("phone GetEffectiveScale", frame.GetEffectiveScale, frame)
    if not (ok and Num(x) and Num(y) and okS and Num(s) and s > 0) then return nil end
    return x / s, y / s
end
local function over(f)
    if not f then return false end
    local okV, vis = pcall(f.IsVisible, f)
    if not (okV and vis) then return false end
    local ok, r = pcall(f.IsMouseOver, f)
    return ok and r and true or false
end
local function pressedButton()
    local f
    if type(GetMouseFoci) == "function" then
        local ok, list = pcall(GetMouseFoci)
        f = ok and type(list) == "table" and list[1] or nil
    elseif type(GetMouseFocus) == "function" then
        local ok, r = pcall(GetMouseFocus)
        f = ok and r or nil
    end
    if type(f) ~= "table" or type(f.RegisterForClicks) ~= "function" or type(f.IsObjectType) ~= "function" then return nil end
    local ok, isButton = pcall(f.IsObjectType, f, "Button")
    return ok and isButton and f or nil
end
local function mute()
    if g.button and not g.muted then
        g.muted = g.button
        pcall(g.button.RegisterForClicks, g.button)
    end
end
local function unmute()
    if g.muted then pcall(g.muted.RegisterForClicks, g.muted, "LeftButtonUp") end
    g.muted = nil
end

local function gestures(dt)
    local down = type(IsMouseButtonDown) == "function" and IsMouseButtonDown("LeftButton") and true or false
    if down and not g.state then
        g.state = "ignore"
        if frame.__dragging or (frame.__v or 1) < 1 then return end
        -- Shift and drag, anywhere on the phone, moves it
        if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
            if not over(frame) then return end
            g.state, g.button = "move", pressedButton()
            mute()
            coasting = nil
            frame.__dragging = true
            Quiet("SetClampedToScreen", frame.SetClampedToScreen, frame, true)
            Quiet("phone StartMoving", frame.StartMoving, frame)
            return
        end
        if not over(screen) then return end
        local x, y = cursor()
        if not x then return end
        g.state, g.x0, g.y0, g.ly, g.v = "press", x, y, y, 0
        g.button = pressedButton()
        g.scroll = nil
        for i = #Ph.scrollers, 1, -1 do
            if over(Ph.scrollers[i].view) then g.scroll = Ph.scrollers[i]; break end
        end
        g.home = over(status.homeButton)
        local okL, left = pcall(screen.GetLeft, screen)
        g.edge = current ~= "home" and okL and Num(left) and (x - left) < 18 or false
        coasting = nil                                   -- a touch stops the coast
    elseif down then
        if g.state == "ignore" or g.state == "done" or g.state == "move" then return end
        local x, y = cursor()
        if not x then return end
        local dx, dy = x - g.x0, y - g.y0
        if g.state == "press" then
            if g.home and dy > 30 then
                g.state = "done"; mute(); Ph.Home()
            elseif g.edge and dx > 50 and abs(dy) < 40 then
                g.state = "done"; mute(); Ph.Escape()
            elseif g.scroll and abs(dy) > 8 and abs(dy) > abs(dx) then
                g.state = "scroll"; mute()
            elseif abs(dx) > 60 and abs(dy) < 40 and apps[current] and apps[current].OnSwipe then
                g.state = "done"; mute()
                call(apps[current], "OnSwipe", dx > 0 and "right" or "left")
            end
        end
        if g.state == "scroll" then
            local step = y - g.ly
            g.scroll.content.Scroll(step)
            if dt > 0 then g.v = g.v * 0.6 + (step / dt) * 0.4 end
        end
        g.ly = y
    elseif g.state then
        if g.state == "move" then
            Quiet("phone StopMovingOrSizing", frame.StopMovingOrSizing, frame)
            frame.__dragging = nil
            Quiet("SetClampedToScreen", frame.SetClampedToScreen, frame, false)
            savePos()
        elseif g.state == "scroll" and abs(g.v) > 60 then
            g.scroll.vel = max(-3000, min(3000, g.v))
            coasting = g.scroll
        end
        unmute()
        g.state = nil
    end
    if coasting then
        local s = coasting
        local before = s.content.offset
        s.content.Scroll(s.vel * dt)
        s.vel = s.vel * math.exp(-4 * dt)
        if abs(s.vel) < 20 or s.content.offset == before then coasting = nil end
    end
end
Ph.Gestures = gestures

-- a grouped card (rounded, soft fill) at y in parent; returns the card
function Ph.Card(parent, y, h)
    local card = CreateFrame("Frame", nil, parent)
    card:SetSize(SW - 24, h)
    card:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, y)
    local f = K.Slice(card, "rr14", "BACKGROUND", 0); f:SetVertexColor(1, 1, 1, 0.05)
    return card
end

-- a small grey section label at y; returns the y below it
function Ph.Label(parent, y, text)
    local l = K.Text(parent, SIZE.label, C.text2, "medium")
    l:SetPoint("TOPLEFT", parent, "TOPLEFT", 26, y - 6)
    l:SetText(text)
    return y - 24
end

-- Sub-page navigation bar (40 px tall with a "< Back" pill, centred title, optional right button and divider).
-- opts: backLabel (default "Back"), onBack(), rightLabel, rightIcon, rightKind ("ghost"|"primary"), onRight()
function Ph.Header(parent, titleText, opts)
    opts = opts or {}
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    bar:SetHeight(40)

    local back = CreateFrame("Button", nil, bar)
    back:SetSize(74, 26)
    back:SetPoint("TOPLEFT", bar, "TOPLEFT", 12, -7)
    local bbg = K.PillShape(back, 26, "BACKGROUND", 0); bbg:SetVertexColor(1, 1, 1, K.A.soft)
    local bhl = K.PillShape(back, 26, "BACKGROUND", 1); bhl:SetVertexColor(1, 1, 1, 1)
    K.Hover(back, bhl, 0, 0.06)
    local bic = K.Icon(back, "chevron-down", 14, C.text)
    bic:SetPoint("LEFT", back, "LEFT", 7, 0)
    pcall(bic.SetRotation, bic, -math.pi / 2)
    local btx = K.Text(back, SIZE.small, C.text, "medium")
    btx:SetPoint("LEFT", bic, "RIGHT", 2, 0)
    btx:SetText(opts.backLabel or "Back")
    if opts.onBack then back:SetScript("OnClick", opts.onBack) end
    bar.back = back
    bar.backText = btx

    local title = K.Text(bar, SIZE.input, C.text, "medium", { justify = "CENTER" })
    title:SetPoint("CENTER", bar, "TOP", 0, -20)
    title:SetText(titleText or "")
    bar.title = title

    if opts.rightLabel or opts.rightIcon or opts.onRight then
        local rb = K.Button(bar, opts.rightLabel, opts.rightKind or "ghost", {
            icon = opts.rightIcon, height = 26, onClick = opts.onRight,
        })
        rb:SetWidth(opts.rightWidth or (opts.rightLabel and max(54, #opts.rightLabel * 8 + 18) or 30))
        rb:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -12, -7)
        bar.right = rb
    end

    local div = K.Divider(bar)
    div:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 12, 0)
    div:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -12, 0)
    bar.divider = div
    return bar, -41
end

local function syncBackChrome()
    if not status.back then return end
    if current == "home" then
        status.back:Hide()
        return
    end
    status.back:Show()
    local a = apps[current]
    local lbl = a and call(a, "BackLabel")
    local canBack = (type(lbl) == "string" and lbl ~= "") or (a and call(a, "CanBack") == true)
    if status.backText then
        status.backText:SetText((type(lbl) == "string" and lbl ~= "") and lbl or (canBack and "Back" or "Home"))
    end
end
Ph.SyncBack = syncBackChrome

-- a card of switches at y. defs: { { label, get(), set(value) }, ... }.
-- Returns the y below the card and the toggles (each has .Refresh()).
function Ph.Toggles(parent, y, defs)
    local card = Ph.Card(parent, y, #defs * 40 + 8)
    local list = {}
    for i, d in ipairs(defs) do
        local t = K.Toggle(card, d[1] or d.label, d[2] or d.get, d[3] or d.set, SW - 24 - 28)
        t:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -9 - (i - 1) * 40)
        if i > 1 then
            local div = K.Divider(card); div:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -4 - (i - 1) * 40); div:SetPoint("RIGHT", card, "RIGHT", 0, 0)
        end
        list[i] = t
    end
    return y - (#defs * 40 + 8) - 14, list, card
end

local function leaving(name)
    local app = apps[name]
    if app then call(app, "OnHide", pages[name]) end
end

local function buildApp(name)
    if built[name] then return end
    local app = apps[name]
    if not app then return end
    built[name] = true
    local p = page(name)
    call(app, "Build", p, p.body, SW, SH - TOP - BOTTOM)
end

-- switch the screen to page `name` with a quick zoom and fade
local function go(name, instant)
    if name ~= "home" and not apps[name] then return end
    buildApp(name)
    if name == current and pages[name]:IsShown() then return end
    local from, to = pages[current], pages[name]
    local fromName = current
    current = name
    if status.back then status.back:SetShown(name ~= "home") end
    if from and from ~= to then
        leaving(fromName)
        local zoomOut = name == "home"
        K.Tween(from, "open", 1, 0, instant and 0 or OPEN * 0.75, function(v)
            from:SetAlpha(v)
            from:SetScale(zoomOut and (0.9 + 0.1 * v) or (1.04 - 0.04 * v))
        end, function() if current ~= fromName then from:Hide(); from:SetScale(1); from:SetAlpha(1) end end)
    end
    to:Show()
    local zoomIn = name ~= "home"
    K.Tween(to, "open", 0, 1, instant and 0 or OPEN, function(v)
        to:SetAlpha(v)
        to:SetScale(zoomIn and (0.9 + 0.1 * v) or (1.04 - 0.04 * v))
    end)
    if apps[name] then
        call(apps[name], "OnShow", to)
        Ph.SetBadge(name, apps[name].keepBadge and apps[name].badge or nil)
    end
    syncBackChrome()
    if name == "home" and Ph.RefreshHome then Ph.RefreshHome() end
end

-------------------------------------------------------------------------------
--  Home screen
-------------------------------------------------------------------------------
local appButtons = {}
local home = {}

local function appIcon(parent, a)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(60, 74)
    local tile = CreateFrame("Frame", nil, b)
    tile:SetSize(52, 52)
    tile:SetPoint("CENTER", b, "TOP", 0, -28)
    b.tile = tile
    local shadow = K.Tex(tile, "squircle", "BACKGROUND", -1)
    shadow:SetSize(54, 54); shadow:SetPoint("CENTER", tile, "CENTER", 0, -2)
    shadow:SetVertexColor(0, 0, 0, 0.35)
    local bg = K.Tex(tile, "squircle", "ARTWORK", 0)
    bg:SetAllPoints(); K.Tint(bg, a.color or Ph.GREY, 1)
    local sheen = K.Tex(tile, "squircle-sheen", "ARTWORK", 1)
    sheen:SetAllPoints(); sheen:SetVertexColor(1, 1, 1, 0.22)
    local glyph
    if a.icon then                                   -- the app's own texture
        glyph = tile:CreateTexture(nil, "OVERLAY", nil, 1)
        glyph:SetTexture(a.icon)
    else                                             -- one of the kit's glyphs
        glyph = K.Tex(tile, "i-" .. (a.glyph or "check"), "OVERLAY", 1)
    end
    glyph:SetSize(30, 30); glyph:SetPoint("CENTER")
    K.Tint(glyph, a.ink or C.white, 1)
    local press = K.Tex(tile, "squircle", "OVERLAY", 2)
    press:SetAllPoints(); press:SetVertexColor(0, 0, 0, 1); press:SetAlpha(0)
    b.press = press
    b.label = K.Text(b, SIZE.label, C.white, "medium", { justify = "CENTER" })
    b.label:SetPoint("TOP", tile, "BOTTOM", 0, -6)
    b.label:SetText(a.name or a.id)
    b.badge = CreateFrame("Frame", nil, tile)
    b.badge:SetSize(18, 18); b.badge:SetPoint("CENTER", tile, "TOPRIGHT", -3, -3)
    local bb = K.Tex(b.badge, "circle", "OVERLAY", 3); bb:SetAllPoints(); K.Tint(bb, RED, 1)
    b.badge.text = K.Text(b.badge, 10, C.white, "medium", { justify = "CENTER" })
    b.badge.text:SetPoint("CENTER", 0, 0)
    b.badge:Hide()
    b:SetScript("OnMouseDown", function() K.Tween(tile, "press", nil, 0.92, 0.08, function(v) tile:SetScale(v); press:SetAlpha((1 - v) * 2.5) end) end)
    b:SetScript("OnMouseUp", function() K.Tween(tile, "press", nil, 1, 0.12, function(v) tile:SetScale(v); press:SetAlpha((1 - v) * 2.5) end) end)
    b:SetScript("OnClick", function() Ph.Open(a.id) end)
    return b
end

local function paintBadge(id)
    local b, a = appButtons[id], apps[id]
    if not (b and a) then return end
    local n = a.badge
    if n and n ~= 0 and n ~= "" then
        b.badge.text:SetText(type(n) == "number" and (n > 99 and "99+" or tostring(n)) or tostring(n))
        b.badge:Show()
    else
        b.badge:Hide()
    end
end

-- one icon per app, four to a row: the first row sits in the dock, the rest stack above it
layoutApps = function()
    if not home.page then return end
    local step = (SW - 20) / 4
    for i, a in ipairs(order) do
        local b = appButtons[a.id]
        if not b then
            b = appIcon(home.page, a)
            appButtons[a.id] = b
        end
        local row, col = floor((i - 1) / 4), (i - 1) % 4
        b:ClearAllPoints()
        b:SetPoint("TOP", home.dock, "TOPLEFT", step * (col + 0.5), -6 + row * 92)
        paintBadge(a.id)
    end
end

local function buildHome()
    local p = page("home")
    home.page = p
    local wall = K.Tex(p, "wallpaper", "BACKGROUND", -8)
    wall:SetAllPoints()
    -- lock-screen style clock and date
    home.clock = K.Text(p, 58, C.white, "medium", { justify = "CENTER" })
    home.clock:SetPoint("TOP", p, "TOP", 0, -78)
    home.date = K.Text(p, SIZE.body, C.white, "medium", { justify = "CENTER", alpha = 0.72 })
    home.date:SetPoint("TOP", p, "TOP", 0, -60)
    -- widget: whatever the first app with something to say offers
    local w = CreateFrame("Button", nil, p)
    w:SetSize(SW - 32, 86)
    w:SetPoint("TOP", p, "TOP", 0, -170)
    local wf = K.Slice(w, "rr14", "BACKGROUND", 0); wf:SetVertexColor(1, 1, 1, 0.09)
    local wb = K.Slice(w, "rr14b", "BACKGROUND", 1); wb:SetVertexColor(1, 1, 1, 0.12)
    local wh = K.Slice(w, "rr14", "BACKGROUND", 2); wh:SetVertexColor(1, 1, 1, 1)
    K.Hover(w, wh, 0, 0.04)
    home.wIcon = K.Icon(w, "check", 14, C.teal)
    home.wIcon:SetPoint("TOPLEFT", w, "TOPLEFT", 14, -13)
    home.wLabel = K.Text(w, SIZE.label, C.white, "medium", { alpha = 0.6 })
    home.wLabel:SetPoint("LEFT", home.wIcon, "RIGHT", 6, 0)
    home.wMain = K.Text(w, 17, C.white, "medium")
    home.wMain:SetPoint("TOPLEFT", w, "TOPLEFT", 14, -34); home.wMain:SetWidth(SW - 60)
    home.wSub = K.Text(w, SIZE.small, C.white, "regular", { alpha = 0.7 })
    home.wSub:SetPoint("TOPLEFT", w, "TOPLEFT", 14, -58); home.wSub:SetWidth(SW - 60)
    w:SetScript("OnClick", function() if home.wApp then Ph.Open(home.wApp, home.wPayload) end end)
    home.widget = w
    -- the dock: a frosted shelf with the first four apps
    local dock = CreateFrame("Frame", nil, p)
    dock:SetSize(SW - 20, 96)
    dock:SetPoint("BOTTOM", p, "BOTTOM", 0, 26)
    local df = K.Slice(dock, "rr14", "BACKGROUND", 0); df:SetVertexColor(1, 1, 1, 0.10)
    local db = K.Slice(dock, "rr14b", "BACKGROUND", 1); db:SetVertexColor(1, 1, 1, 0.08)
    home.dock = dock
    layoutApps()
end

function Ph.RefreshHome()
    if not home.clock then return end
    home.clock:SetText(serverTime())
    local okD, d = Quiet("date", date, "%A, %d %B")
    home.date:SetText((okD and type(d) == "string") and (string.gsub(d, " 0", " ")) or "Azeroth")
    -- the first app (in home-screen order) whose Widget() returns something owns the widget
    for _, a in ipairs(order) do
        local w = call(a, "Widget")
        if type(w) == "table" then
            home.wApp = w.app or a.id
            home.wPayload = w.payload
            K.SetIcon(home.wIcon, w.icon or a.glyph or "check"); K.Tint(home.wIcon, w.color or a.color or C.teal, 1)
            home.wLabel:SetText(string.upper(tostring(w.label or a.name or a.id)))
            home.wMain:SetText(tostring(w.title or ""))
            home.wSub:SetText(tostring(w.text or ""))
            return
        end
    end
    home.wApp, home.wPayload = nil, nil
    K.SetIcon(home.wIcon, "check"); K.Tint(home.wIcon, C.teal, 1)
    home.wLabel:SetText("IZEROTH")
    home.wMain:SetText(#order > 1 and "All quiet" or "No apps yet")
    home.wSub:SetText(#order > 1 and "Nothing needs you right now" or "Addons add apps to this phone")
end

-------------------------------------------------------------------------------
--  Notifications: a banner on the phone, a toast when it is put away
-------------------------------------------------------------------------------
local function buildBanner()
    banner = CreateFrame("Button", nil, bannerClip)
    banner:SetSize(SW - 16, 66)
    local f = K.Slice(banner, "rr14", "BACKGROUND", 0); f:SetVertexColor(0.13, 0.15, 0.18, 0.97)
    local b = K.Slice(banner, "rr14b", "BACKGROUND", 1); b:SetVertexColor(1, 1, 1, 0.10)
    local tile = K.Tex(banner, "squircle", "ARTWORK", 0)
    tile:SetSize(30, 30); tile:SetPoint("TOPLEFT", banner, "TOPLEFT", 12, -12); K.Tint(tile, C.teal, 1)
    banner.icon = K.Icon(banner, "check", 18, C.white, 1, "OVERLAY")
    banner.icon:SetPoint("CENTER", tile, "CENTER")
    banner.tile = tile
    banner.title = K.Text(banner, SIZE.small, C.text, "medium")
    banner.title:SetPoint("TOPLEFT", banner, "TOPLEFT", 52, -12)
    banner.when = K.Text(banner, SIZE.label, C.text2, "regular", { justify = "RIGHT" })
    banner.when:SetPoint("TOPRIGHT", banner, "TOPRIGHT", -12, -12)
    banner.when:SetText("now")
    banner.body = K.Text(banner, SIZE.small, C.text, "regular", { wrap = true, width = SW - 16 - 64 })
    banner.body:SetPoint("TOPLEFT", banner, "TOPLEFT", 52, -29)
    banner:Hide()
    banner:SetScript("OnClick", function()
        Ph.DismissBanner()
        if banner.app then Ph.Open(banner.app, banner.payload) end
    end)
end
local function placeBanner(v)
    banner:ClearAllPoints()
    banner:SetPoint("TOP", bannerClip, "TOP", 0, 74 - (74 + 44) * v)
end
function Ph.DismissBanner()
    if not (banner and banner:IsShown()) then return end
    K.Tween(banner, "drop", nil, 0, 0.2, placeBanner, function() banner:Hide() end)
end

local function buildToast()
    toast = CreateFrame("Button", "iZerothPhoneToast", UIParent)
    toast:SetFrameStrata("MEDIUM")
    toast:SetSize(272, 54)
    K.Panel(toast)
    local tile = K.Tex(toast, "squircle", "ARTWORK", 0)
    tile:SetSize(30, 30); tile:SetPoint("LEFT", toast, "LEFT", 12, 0); K.Tint(tile, C.teal, 1)
    toast.tile = tile
    toast.icon = K.Icon(toast, "check", 18, C.white, 1, "OVERLAY")
    toast.icon:SetPoint("CENTER", tile, "CENTER")
    toast.title = K.Text(toast, SIZE.small, C.text, "medium")
    toast.title:SetPoint("TOPLEFT", toast, "TOPLEFT", 52, -11)
    toast.body = K.Text(toast, SIZE.small, C.text2, "regular", { width = 272 - 64 })
    toast.body:SetPoint("TOPLEFT", toast, "TOPLEFT", 52, -29)
    toast:Hide()
    toast:SetScript("OnClick", function() toast:Hide(); Ph.Open(toast.app or "home", toast.payload) end)
end
local function placeToast(v)
    local cx = restPoint()
    toast:ClearAllPoints()
    toast:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", cx, -64 + (64 + 28) * v)
    toast:SetAlpha(min(1, v * 1.5))
end
local function dismissToast()
    if not (toast and toast:IsShown()) then return end
    K.Tween(toast, "rise", nil, 0, 0.2, placeToast, function() toast:Hide() end)
end

-- A notification from app `id`: title, text, optional kit glyph (default: the app's),
-- and optional `payload` passed to OnOpen(payload) when the banner or toast is clicked.
function Ph.Notify(id, title, text, glyph, payload)
    if not Ph.ModeOn() then return end
    if type(glyph) == "table" and payload == nil then payload = glyph.payload; glyph = glyph.glyph end
    local a = apps[id]
    local icon, tileC, ink = glyph or (a and a.glyph) or "check", (a and a.color) or C.teal, (a and a.ink) or C.white
    title = title or (a and a.name) or "iZeroth"
    Ph.last = { title = title, body = text, app = id, payload = payload, at = now() }
    if Ph.IsShown() then
        if not banner then return end
        banner.shownAt = now()
        banner:Show()
        K.Tween(banner, "drop", nil, 1, 0.26, placeBanner)
        banner.title:SetText(title)
        banner.body:SetText(text or "")
        K.SetIcon(banner.icon, icon); K.Tint(banner.icon, ink, 1)
        K.Tint(banner.tile, tileC, 1)
        banner.app = a and id or nil
        banner.payload = payload
    else
        unseenCount = unseenCount + 1
        syncLaunchers()
        if Ph.PillOn() and pill and pill:IsShown() then
            showPillNotify(title, text, icon, tileC, a and id or nil, payload)
        else
            if not toast then buildToast() end
            toast.shownAt = now()
            toast:Show()
            K.Tween(toast, "rise", nil, 1, SLIDE, placeToast)
            toast.title:SetText(title)
            toast.body:SetText(text or "")
            K.SetIcon(toast.icon, icon); K.Tint(toast.icon, ink, 1)
            K.Tint(toast.tile, tileC, 1)
            toast.app = a and id or nil
            toast.payload = payload
        end
    end
end

-- the red count on an app's icon: a number or short text; nil or 0 clears it
function Ph.SetBadge(id, n)
    local a = apps[id]
    if not a then return end
    a.badge = n
    paintBadge(id)
    syncLaunchers()
end

-------------------------------------------------------------------------------
--  Launchers: minimap button and movable collapsed pill
-------------------------------------------------------------------------------
local function unreadSummary()
    local n, hasText = 0, false
    for _, a in ipairs(order) do
        local b = a.badge
        if type(b) == "number" and b > 0 then n = n + b
        elseif type(b) == "string" and b ~= "" then hasText = true end
    end
    n = n + unseenCount
    if n > 0 then return n, n > 99 and "99+" or tostring(n) end
    if hasText then return 1, "!" end
    return 0, nil
end

local function uiCursor()
    local ok, x, y = Quiet("GetCursorPosition", GetCursorPosition)
    local okS, s = Quiet("UIParent GetEffectiveScale", UIParent.GetEffectiveScale, UIParent)
    if not (ok and Num(x) and Num(y) and okS and Num(s) and s > 0) then return nil end
    return x / s, y / s
end

local function showLauncherTip(owner, dragHint)
    if not GameTooltip then return end
    if not Quiet("GameTooltip SetOwner", GameTooltip.SetOwner, GameTooltip, owner, "ANCHOR_LEFT") then return end
    Quiet("GameTooltip AddLine", GameTooltip.AddLine, GameTooltip, "iZeroth", 0.62, 0.91, 1)
    local count = unreadSummary()
    if count > 0 then
        Quiet("GameTooltip AddLine", GameTooltip.AddLine, GameTooltip,
            count .. (count == 1 and " unread notification" or " unread notifications"), 0.94, 0.62, 0.15)
    end
    Quiet("GameTooltip AddLine", GameTooltip.AddLine, GameTooltip, "Left-click: Toggle phone", 0.85, 0.88, 0.92)
    Quiet("GameTooltip AddLine", GameTooltip.AddLine, GameTooltip, "Right-click: Settings", 0.85, 0.88, 0.92)
    Quiet("GameTooltip AddLine", GameTooltip.AddLine, GameTooltip, dragHint, 0.60, 0.64, 0.70)
    Quiet("GameTooltip Show", GameTooltip.Show, GameTooltip)
end

local function hideLauncherTip()
    if GameTooltip then Quiet("GameTooltip Hide", GameTooltip.Hide, GameTooltip) end
end

local function placeMinimap()
    if not (minimapBtn and Minimap) then return end
    local deg = Num(K.DB().minimapAngle) or 220
    local rad = math.rad(deg)
    local okW, mw = Quiet("Minimap GetWidth", Minimap.GetWidth, Minimap)
    local r = ((okW and Num(mw) or 140) / 2) + 6
    minimapBtn:ClearAllPoints()
    minimapBtn:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * r, math.sin(rad) * r)
end

local function buildMinimap()
    if minimapBtn or not Minimap then return end
    local mb = CreateFrame("Button", "iZerothMinimapButton", Minimap)
    mb:SetSize(31, 31)
    mb:SetFrameStrata("MEDIUM")
    Quiet("minimap SetFrameLevel", mb.SetFrameLevel, mb, 8)
    mb:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    mb:RegisterForDrag("LeftButton")

    local bg = K.Tex(mb, "circle", "BACKGROUND", 0)
    bg:SetSize(28, 28); bg:SetPoint("CENTER")
    K.Tint(bg, BEZEL_C, 0.96)
    local ring = K.Tex(mb, "ring", "BORDER", 0)
    ring:SetSize(30, 30); ring:SetPoint("CENTER")
    K.Tint(ring, C.white, 0.24)
    local hring = K.Tex(mb, "ring", "BORDER", 1)
    hring:SetSize(30, 30); hring:SetPoint("CENTER")
    K.Tint(hring, C.teal, 0)

    mb.icon = K.Icon(mb, "phone", 16, C.teal, 1, "ARTWORK")
    mb.icon:SetPoint("CENTER")

    mb.badge = CreateFrame("Frame", nil, mb)
    mb.badge:SetSize(14, 14)
    mb.badge:SetPoint("CENTER", mb, "TOPRIGHT", -3, -3)
    local bb = K.Tex(mb.badge, "circle", "OVERLAY", 3); bb:SetAllPoints(); K.Tint(bb, RED, 1)
    mb.badge.text = K.Text(mb.badge, 9, C.white, "medium", { justify = "CENTER" })
    mb.badge.text:SetPoint("CENTER", 0, 0)
    mb.badge:Hide()

    mb:SetScript("OnClick", function(_, btn)
        if btn == "RightButton" then
            if Ph.IsShown() and current == "settings" then Ph.Hide() else Ph.Open("settings") end
        else
            Ph.Toggle()
        end
    end)
    mb:SetScript("OnDragStart", function(self)
        hideLauncherTip()
        self:SetScript("OnUpdate", function()
            local okC, mx, my = Quiet("Minimap GetCenter", Minimap.GetCenter, Minimap)
            local okS, ms = Quiet("Minimap GetEffectiveScale", Minimap.GetEffectiveScale, Minimap)
            local okP, cx, cy = Quiet("GetCursorPosition", GetCursorPosition)
            if not (okC and Num(mx) and Num(my) and okS and Num(ms) and ms > 0 and okP and Num(cx) and Num(cy)) then return end
            local deg = math.deg(math.atan2(cy / ms - my, cx / ms - mx)) % 360
            K.DB().minimapAngle = floor(deg + 0.5)
            placeMinimap()
        end)
    end)
    mb:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    mb:SetScript("OnEnter", function(self) showLauncherTip(self, "Drag: Move around minimap") end)
    mb:SetScript("OnLeave", hideLauncherTip)
    K.Hover(mb, hring, 0, 0.75)

    minimapBtn = mb
    placeMinimap()
end

local function placePill(w)
    if not pill then return end
    local cx, cy = pillPoint(w or pill:GetWidth())
    pill:ClearAllPoints()
    pill:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx, cy)
end

local function applyPillExpand(v)
    if not pill then return end
    pill.exp = v
    local baseW = pill.hasUnread and PILL_BADGE_W or PILL_W
    local w = baseW + (PILL_EXP_W - baseW) * v
    pill:SetWidth(w)
    placePill(w)
    if pill.nText then pill.nText:SetAlpha(max(0, (v - 0.35) / 0.65)) end
    if pill.dot then pill.dot:SetAlpha(pill.hasUnread and 0 or max(0, 0.30 * (1 - v * 2.5))) end
    if v <= 0.01 and not pill.nShownAt then
        K.SetIcon(pill.icon, "phone")
        K.Tint(pill.icon, C.teal, 1)
    end
end

showPillNotify = function(title, text, icon, color, appId, payload)
    if not pill then return end
    pill.nApp = appId
    pill.nPayload = payload
    pill.nShownAt = now()
    K.SetIcon(pill.icon, icon or "check")
    K.Tint(pill.icon, color or C.teal, 1)
    local msg = (text and text ~= "") and (title .. ": " .. text) or title
    pill.nText:SetText(msg)
    K.Tween(pill, "expand", pill.exp or 0, 1, 0.22, applyPillExpand)
end

collapsePillNotify = function(instant)
    if not pill then return end
    pill.nShownAt = nil
    pill.nApp = nil
    pill.nPayload = nil
    K.Tween(pill, "expand", pill.exp or 0, 0, instant and 0 or 0.20, applyPillExpand)
end

local function buildPill()
    if pill then return end
    local p = CreateFrame("Button", "iZerothPill", UIParent)
    p:SetFrameStrata("MEDIUM")
    p:SetSize(PILL_W, PILL_H)
    p:EnableMouse(true)
    p:SetMovable(true)
    K.Panel(p, { pill = PILL_H })
    local edge = K.Mix(BEZEL_C, C.white, 0.18)
    p.bg.border:SetVertexColor(edge[1], edge[2], edge[3], 0.98)
    p.bg.fill:SetVertexColor(BEZEL_C[1], BEZEL_C[2], BEZEL_C[3], 1)

    local ph = K.PillShape(p, PILL_H, "BACKGROUND", -4, p, 1)
    ph:SetVertexColor(1, 1, 1, 1)

    p.icon = K.Icon(p, "phone", 14, C.teal, 1, "ARTWORK")
    p.icon:SetPoint("LEFT", p, "LEFT", 11, 0)

    p.dot = K.Tex(p, "circle", "ARTWORK", 1)
    p.dot:SetSize(6, 6)
    p.dot:SetPoint("RIGHT", p, "RIGHT", -11, 0)
    K.Tint(p.dot, C.white, 0.30)

    p.badge = CreateFrame("Frame", nil, p)
    p.badge:SetSize(18, 18)
    p.badge:SetPoint("RIGHT", p, "RIGHT", -6, 0)
    local pb = K.Tex(p.badge, "circle", "OVERLAY", 3); pb:SetAllPoints(); K.Tint(pb, RED, 1)
    p.badge.text = K.Text(p.badge, 10, C.white, "medium", { justify = "CENTER" })
    p.badge.text:SetPoint("CENTER", 0, 0)
    p.badge:Hide()

    p.nText = K.Text(p, SIZE.label, C.white, "medium", { alpha = 0, width = PILL_EXP_W - 62 })
    p.nText:SetPoint("LEFT", p.icon, "RIGHT", 7, 0)

    p.exp = 0
    p.hasUnread = false

    p:SetScript("OnMouseDown", function(self, btn)
        if btn ~= "LeftButton" then return end
        local ux, uy = uiCursor()
        if not ux then return end
        local cx, cy = pillPoint(self:GetWidth())
        self.__press = { sx = ux, sy = uy, ox = cx, oy = cy, dragged = false }
        self:SetScript("OnUpdate", function(f)
            local pr = f.__press
            if not pr then f:SetScript("OnUpdate", nil); return end
            local nx, ny = uiCursor()
            if not nx then return end
            if not pr.dragged and (abs(nx - pr.sx) > 4 or abs(ny - pr.sy) > 4) then
                pr.dragged = true
                hideLauncherTip()
            end
            if pr.dragged then
                local W, H = UIParent:GetWidth() or 1024, UIParent:GetHeight() or 768
                local w = f:GetWidth() or PILL_W
                local tx = max(w / 2 + 4, min(W - w / 2 - 4, pr.ox + nx - pr.sx))
                local ty = max(PILL_H / 2 + 4, min(H - PILL_H / 2 - 4, pr.oy + ny - pr.sy))
                local d = K.DB(); d.pos = d.pos or {}
                d.pos.pill = { cx = tx, cy = ty }
                placePill(w)
            end
        end)
    end)
    p:SetScript("OnMouseUp", function(self, btn)
        if btn == "RightButton" then
            if over(self) then Ph.Open("settings") end
            return
        end
        if btn ~= "LeftButton" then return end
        self:SetScript("OnUpdate", nil)
        local pr = self.__press
        self.__press = nil
        if pr and pr.dragged then return end
        if not over(self) then return end
        hideLauncherTip()
        local appId, payload = self.nApp, self.nPayload
        collapsePillNotify(true)
        if appId then Ph.Open(appId, payload) else Ph.Show() end
    end)
    p:SetScript("OnEnter", function(self)
        if not self.__press then showLauncherTip(self, "Drag: Move pill") end
    end)
    p:SetScript("OnLeave", hideLauncherTip)
    K.Hover(p, ph, 0, 0.08)

    pill = p
    placePill(PILL_W)
end

syncLaunchers = function()
    local on = Ph.ModeOn()
    local count, label = unreadSummary()

    if on and Ph.MinimapOn() then
        buildMinimap()
        if minimapBtn then
            minimapBtn:Show()
            if label then
                minimapBtn.badge.text:SetText(label)
                minimapBtn.badge:Show()
            else
                minimapBtn.badge:Hide()
            end
        end
    elseif minimapBtn then
        minimapBtn:Hide()
    end

    if on and Ph.PillOn() then
        buildPill()
        if pill then
            pill.hasUnread = label ~= nil
            if label then
                pill.badge.text:SetText(label)
                pill.badge:Show()
            else
                pill.badge:Hide()
            end
            applyPillExpand(pill.exp or 0)
            if not Ph.IsShown() and not (frame and frame.__closing) then
                pill:SetAlpha(1)
                pill:Show()
            end
        end
    elseif pill then
        collapsePillNotify(true)
        pill:Hide()
    end
end

-------------------------------------------------------------------------------
--  Build
-------------------------------------------------------------------------------
local function build()
    if frame then return end
    frame = CreateFrame("Frame", "iZerothPhone", UIParent)
    frame:SetFrameStrata("MEDIUM")
    Quiet("SetToplevel", frame.SetToplevel, frame, true)
    frame:SetSize(PW, PH)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    -- moved with Shift and drag (see gestures); clamped only while moved, since a
    -- clamped frame could not slide in from below the screen edge
    frame:Hide()
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "iZerothPhone") end

    -- the device: shadow, bezel, rims and side buttons
    local sh = CreateFrame("Frame", nil, frame)
    -- the shadow's core has small (14 px) corners: keep it well inside the bezel's 44 px ones,
    -- so only its soft falloff shows round the phone
    sh:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -18); sh:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -14, 10)
    local shadow = K.Slice(frame, "shadow", "BACKGROUND", -8, K.SHADOW_OUTSET - 2, sh)
    shadow:SetVertexColor(0, 0, 0, 0.6)
    local bez = K.Slice(frame, "rr44", "BACKGROUND", -6)
    bez:SetVertexColor(BEZEL_C[1], BEZEL_C[2], BEZEL_C[3], 1)
    local rim = K.Slice(frame, "rr44b", "BACKGROUND", -5)
    rim:SetVertexColor(1, 1, 1, 0.16)
    local rim2 = K.Slice(frame, "rr44b", "BACKGROUND", -4, -3)
    rim2:SetVertexColor(0, 0, 0, 0.8)
    for _, b in ipairs({ { "RIGHT", 1.5, 150, 66 }, { "LEFT", -1.5, 118, 40 }, { "LEFT", -1.5, 168, 40 } }) do
        local t = K.Solid(frame, "BACKGROUND", hex("1A1E25"), 1, -7)
        t:SetSize(3, b[4])
        t:SetPoint("TOP" .. b[1], frame, "TOP" .. b[1], b[2], -b[3])
    end

    -- the screen
    screen = CreateFrame("Frame", nil, frame)
    screen:SetPoint("TOPLEFT", frame, "TOPLEFT", BEZEL, -BEZEL)
    screen:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -BEZEL, BEZEL)
    Quiet("SetClipsChildren", screen.SetClipsChildren, screen, true)
    local black = K.Solid(screen, "BACKGROUND", C.black, 1, -8)
    black:SetAllPoints()
    local okL, lvl = Quiet("phone GetFrameLevel", frame.GetFrameLevel, frame)
    lvl = okL and Num(lvl) or 1

    -- banners drop inside the screen, under the chrome
    bannerClip = CreateFrame("Frame", nil, frame)
    bannerClip:SetAllPoints(screen)
    Quiet("SetClipsChildren", bannerClip.SetClipsChildren, bannerClip, true)
    Quiet("SetFrameLevel", bannerClip.SetFrameLevel, bannerClip, lvl + 60)
    buildBanner()

    -- chrome over the screen: rounded corners, island, status bar, home indicator
    chrome = CreateFrame("Frame", nil, frame)
    chrome:SetAllPoints(screen)
    Quiet("SetFrameLevel", chrome.SetFrameLevel, chrome, lvl + 70)
    local CORNERS = { { "TOPLEFT", 0, 1, 0, 1 }, { "TOPRIGHT", 1, 0, 0, 1 }, { "BOTTOMLEFT", 0, 1, 1, 0 }, { "BOTTOMRIGHT", 1, 0, 1, 0 } }
    for _, c in ipairs(CORNERS) do
        local t = K.Tex(chrome, "corner", "OVERLAY", 7)
        t:SetSize(SCREEN_R, SCREEN_R)
        t:SetTexCoord(c[2], c[3], c[4], c[5])
        t:SetPoint(c[1], screen, c[1], 0, 0)
        K.Tint(t, BEZEL_C, 1)
    end
    local island = CreateFrame("Button", nil, chrome)
    island:SetSize(72, 24)
    island:SetPoint("TOP", chrome, "TOP", 0, -9)
    island:EnableMouse(false)
    local isl = K.PillShape(island, 24, "OVERLAY", 5)
    isl:SetVertexColor(0, 0, 0, 1)
    local lens = K.Tex(island, "circle", "OVERLAY", 6)
    lens:SetSize(8, 8); lens:SetPoint("RIGHT", island, "RIGHT", -9, 0); lens:SetVertexColor(0.10, 0.13, 0.20, 1)
    local islIcon = K.Icon(island, "check", 13, C.teal, 0, "OVERLAY")
    islIcon:SetPoint("LEFT", island, "LEFT", 10, 0)
    local islText = K.Text(island, SIZE.label, C.white, "medium", { alpha = 0, width = 136 })
    islText:SetPoint("LEFT", islIcon, "RIGHT", 6, 0)
    island:SetScript("OnClick", function()
        if not islandAct then return end
        local app, payload = islandAct.app, islandAct.payload
        Ph.ClearIsland()
        if app then Ph.Open(app, payload) end
    end)
    status.island, status.lens, status.islIcon, status.islText = island, lens, islIcon, islText
    status.time = K.Text(chrome, 14, C.white, "medium", { justify = "CENTER" })
    status.time:SetPoint("CENTER", chrome, "TOPLEFT", 52, -21)
    status.battery = K.Tex(chrome, "battery", "OVERLAY", 3)
    status.battery:SetSize(26, 13)
    status.battery:SetPoint("RIGHT", chrome, "TOPRIGHT", -15, -21)
    status.battery:SetVertexColor(1, 1, 1, 0.55)
    status.fill = K.Solid(chrome, "OVERLAY", C.white, 1, 4)
    status.fill:SetHeight(6.5)
    status.fill:SetPoint("TOPLEFT", status.battery, "TOPLEFT", 2.5, -3.25)
    status.pct = K.Text(chrome, SIZE.label - 1, C.white, "medium", { justify = "RIGHT" })
    status.pct:SetPoint("RIGHT", status.battery, "LEFT", -3, 0)
    status.bars = {}
    for i = 1, 4 do
        local b = K.Solid(chrome, "OVERLAY", C.white, 1, 3)
        b:SetSize(2.5, 3 + i * 2)
        b:SetPoint("BOTTOMRIGHT", status.pct, "BOTTOMLEFT", -4 - (4 - i) * 4, 1)
        status.bars[i] = b
    end
    local hi = CreateFrame("Button", nil, chrome)
    hi:SetSize(150, 22)
    hi:SetPoint("BOTTOM", chrome, "BOTTOM", 0, 0)
    local bar = CreateFrame("Frame", nil, hi)
    bar:SetSize(108, 5); bar:SetPoint("BOTTOM", hi, "BOTTOM", 0, 8)
    status.homeBar = K.PillShape(bar, 5, "OVERLAY", 5)
    status.homeBar:SetVertexColor(1, 1, 1, 0.8)
    hi:SetScript("OnClick", function() Ph.Home() end)
    status.homeButton = hi
    -- an obvious way out of any app: "< Home" beside the home bar
    local back = CreateFrame("Button", nil, chrome)
    back:SetSize(62, 22)
    back:SetPoint("BOTTOMLEFT", chrome, "BOTTOMLEFT", 12, 1)
    local bbg = K.PillShape(back, 22, "BACKGROUND", 0); bbg:SetVertexColor(0.07, 0.09, 0.11, 0.9)
    local bic = K.Icon(back, "chevron-down", 14, C.white, 0.9)
    bic:SetPoint("LEFT", back, "LEFT", 5, 0)
    pcall(bic.SetRotation, bic, -math.pi / 2)
    local btx = K.Text(back, SIZE.label, C.white, "medium")
    btx:SetPoint("LEFT", bic, "RIGHT", 1, 0); btx:SetText("Home")
    back:SetScript("OnClick", function() Ph.Back() end)
    back:Hide()
    status.back, status.backText = back, btx

    buildHome()
    pages.home:Show()
    current = "home"

    local acc = 0
    frame:SetScript("OnUpdate", function(_, dt)
        local okG, errG = pcall(gestures, dt or 0)
        if not okG and not Z.failures["gestures"] then Z.failures["gestures"] = tostring(errG) end
        acc = acc + (dt or 0)
        if acc < 1 then return end
        acc = 0
        if current == "home" then Ph.RefreshHome() end
        if banner:IsShown() and banner.shownAt and now() - banner.shownAt > BANNER_FOR then banner.shownAt = nil; Ph.DismissBanner() end
        if islandAct and islandAct.untilAt and now() >= islandAct.untilAt then Ph.ClearIsland() end
        paintStatus()
    end)
    frame:SetScript("OnHide", function()
        if g.state == "move" then                             -- hidden in the middle of a move
            Quiet("phone StopMovingOrSizing", frame.StopMovingOrSizing, frame)
            frame.__dragging = nil
            Quiet("SetClampedToScreen", frame.SetClampedToScreen, frame, false)
            unmute()
            g.state = nil
        end
        if frame.__closing then return end
        local okV, vis = Quiet("UIParent IsVisible", UIParent.IsVisible, UIParent)
        if okV and vis == false then return end              -- the whole UI was hidden (Alt+Z, cinematics)
        -- closed from outside (Esc via UISpecialFrames): an app goes home, home slides away
        later(function() Ph.Escape(true) end)
    end)
    paintStatus()
end
Ph.Build = function() build() end

-------------------------------------------------------------------------------
--  Apps
-------------------------------------------------------------------------------
-- Adds an app to the phone (see SDK.md for every field). Returns the app, or
-- nil and a reason. Registering an id again replaces the earlier app's fields.
function Ph.RegisterApp(def)
    if type(def) ~= "table" or type(def.id) ~= "string" or def.id == "" or def.id == "home" then
        return nil, "an app needs a string id (not \"home\")"
    end
    local a = apps[def.id]
    if a then
        for k, v in pairs(def) do a[k] = v end
    else
        a = def
        apps[def.id] = a
        -- lower `order` first; apps without one keep the order they registered in
        local at = #order + 1
        if Num(a.order) then
            for i, o in ipairs(order) do
                if not Num(o.order) or o.order > a.order then at = i; break end
            end
        end
        table.insert(order, at, a)
    end
    if frame then layoutApps() end
    return a
end
function Ph.GetApp(id) return apps[id] end
function Ph.Apps() return order end
-- builds the app's page now (apps that host frames other code needs early)
function Ph.EnsureApp(id)
    if not Ph.ModeOn() or not apps[id] then return false end
    build()
    buildApp(id)
    return true
end

-------------------------------------------------------------------------------
--  Show, hide, open, back
-------------------------------------------------------------------------------
function Ph.IsShown() return frame ~= nil and frame:IsShown() and not frame.__closing end
function Ph.App() return current end

function Ph.Show(app)
    if not Ph.ModeOn() then return end
    build()
    local wasHidden = not Ph.IsShown()
    if app and app ~= current then go(app, wasHidden)
    elseif wasHidden and apps[current] then
        call(apps[current], "OnShow", pages[current])
    end
    unseenCount = 0
    if not wasHidden then
        syncLaunchers()
        return
    end
    dismissToast()
    collapsePillNotify(true)
    frame.__closing = nil
    frame.__fromPill = Ph.PillOn()
    syncLaunchers()
    frame:Show()
    paintStatus()
    if current == "home" then Ph.RefreshHome() end
    K.Tween(frame, "slide", frame.__v or 0, 1, SLIDE, function(v)
        frame.__v = v
        anchor(v)
        frame:SetAlpha(frame.__fromPill and min(1, v * 1.4) or min(1, 0.2 + v))
        if frame.__fromPill and pill and pill:IsShown() then pill:SetAlpha(max(0, 1 - v * 2.5)) end
    end, function()
        if pill and Ph.IsShown() then pill:Hide() end
    end)
end
function Ph.Hide()
    if not Ph.IsShown() then return end
    frame.__closing = true
    leaving(current)
    if banner then banner:Hide() end
    frame.__fromPill = Ph.PillOn()
    if frame.__fromPill then
        buildPill()
        if pill then pill:SetAlpha(0); pill:Show() end
    end
    K.Tween(frame, "slide", frame.__v or 1, 0, SLIDE, function(v)
        frame.__v = v
        anchor(v)
        frame:SetAlpha(frame.__fromPill and min(1, v * 1.4) or min(1, 0.2 + v))
        if frame.__fromPill and pill then pill:SetAlpha(max(0, 1 - v * 2.5)) end
    end, function()
        if frame.__closing then
            frame:Hide()
            frame.__closing = nil
            syncLaunchers()
        end
    end)
end
function Ph.Toggle(app)
    if not Ph.ModeOn() then say("the phone is switched off: /phone mode turns it on"); return end
    if Ph.IsShown() then Ph.Hide() elseif app then Ph.Open(app) else Ph.Show() end
end
-- open an app as if its icon was tapped; optional `payload` is forwarded to OnOpen(payload)
function Ph.Open(app, payload)
    if not Ph.ModeOn() then return end
    app = app or "home"
    if app ~= "home" and not apps[app] then return end
    Ph.Show(app)
    if apps[app] then call(apps[app], "OnOpen", payload) end
    syncBackChrome()
end
function Ph.Home() if frame and current ~= "home" then go("home") end end
-- Back: the app may handle it (OnBack returns true), else goes home
function Ph.Back()
    if not frame or current == "home" then return false end
    if call(apps[current], "OnBack") == true then
        syncBackChrome()
        return true
    end
    go("home")
    return true
end
-- Esc: the app may take it (OnBack returns true), else an app goes home; on the home screen the phone is put away
function Ph.Escape(fromHide)
    if not frame then return end
    if fromHide then
        frame.__closing = nil
        frame:Show()
    end
    if current ~= "home" then
        Ph.Back()
    else
        if fromHide then frame.__v = 1 end
        Ph.Hide()
    end
end

function Ph.SetMode(on)
    on = on and true or false
    Z.DB().on = on
    if on then
        build()
        Ph.Show("home")
        say("phone on: /phone (or the key binding) pulls it out.")
    else
        if frame then frame.__closing = true; frame:Hide(); frame.__closing = nil end
        if toast then toast:Hide() end
        say("phone off.")
    end
    syncLaunchers()
    for _, fn in ipairs(modeListeners) do pcall(fn, on) end
end

function Ph.SetMinimap(on)
    Z.DB().minimap = on and true or false
    syncLaunchers()
end

function Ph.SetPill(on)
    on = on and true or false
    Z.DB().pill = on
    if not on and frame then frame.__fromPill = nil end
    syncLaunchers()
end

function Ph.SetScale(s)
    Z.DB().scale = max(0.8, min(1.3, floor(s * 20 + 0.5) / 20))
    if frame and Ph.IsShown() then anchor(1) end
end

-- for tests: what the phone shows
function Ph.State()
    local unread = unreadSummary()
    return { mode = Ph.ModeOn(), shown = Ph.IsShown(), app = current, time = status.time and status.time:GetText(),
        battery = status.pctValue, banner = banner and banner:IsShown() and { title = banner.title:GetText(), body = banner.body:GetText(), payload = banner.payload } or nil,
        toast = toast and toast:IsShown() and { title = toast.title:GetText(), body = toast.body:GetText(), payload = toast.payload } or nil,
        island = islandAct and { id = islandAct.id, text = islandAct.text, app = islandAct.app } or nil,
        backLabel = status.back and status.back:IsShown() and status.backText and status.backText:GetText() or nil,
        minimap = minimapBtn ~= nil and minimapBtn:IsShown(),
        pill = pill ~= nil and pill:IsShown(),
        unread = unread,
        last = Ph.last, widget = home.wMain and home.wMain:GetText() }
end
function Ph.Frame() return frame end
function Ph.Screen() return screen end
function Ph.HomeButton() return status.homeButton end
function Ph.BackButton() return status.back end
function Ph.IslandButton() return status.island end
function Ph.MinimapButton() return minimapBtn end
function Ph.PillButton() return pill end
function Ph.AppButton(id) return appButtons[id] end
function Ph.Page(name) return pages[name] end

-------------------------------------------------------------------------------
--  Slash command, events, driver
-------------------------------------------------------------------------------
_G["SLASH_IZEROTH1"] = "/phone"
_G["SLASH_IZEROTH2"] = "/izeroth"
if not SlashCmdList then SlashCmdList = {} end
SlashCmdList.IZEROTH = function(msg)
    msg = string.lower(string.gsub(msg or "", "^%s*(.-)%s*$", "%1"))
    if msg == "mode" then Ph.SetMode(not Ph.ModeOn())
    elseif msg == "minimap" then
        Ph.SetMinimap(not Ph.MinimapOn())
        say(Ph.MinimapOn() and "minimap icon shown." or "minimap icon hidden.")
    elseif msg == "pill" then
        Ph.SetPill(not Ph.PillOn())
        say(Ph.PillOn() and "floating pill shown." or "floating pill hidden.")
    elseif msg == "reset" then
        local d = K.DB()
        if d.pos then d.pos.phone = nil; d.pos.pill = nil end
        d.minimapAngle = nil
        placeMinimap()
        if pill then placePill() end
        if frame and Ph.IsShown() then anchor(1) end
    elseif msg ~= "" and apps[msg] then Ph.Open(msg)
    else Ph.Toggle() end
end

local driver = CreateFrame("Frame")
local wacc = 0
driver:SetScript("OnUpdate", function(_, dt)
    if #queue > 0 then
        local q = queue
        queue = {}
        for _, fn in ipairs(q) do pcall(fn) end
    end
    wacc = wacc + (dt or 0)
    if wacc < 1 then return end
    wacc = 0
    if toast and toast:IsShown() and toast.shownAt and now() - toast.shownAt > BANNER_FOR then toast.shownAt = nil; dismissToast() end
    if pill and pill.nShownAt and now() - pill.nShownAt > BANNER_FOR then collapsePillNotify() end
end)
driver:RegisterEvent("PLAYER_LOGIN")
pcall(driver.RegisterEvent, driver, "UPDATE_INVENTORY_DURABILITY")
driver:SetScript("OnEvent", function(_, e)
    if e == "PLAYER_LOGIN" then
        if Ph.ModeOn() then
            local ok, err = pcall(build)
            if not ok then Z.failures["phone"] = tostring(err) end
            local okL, errL = pcall(syncLaunchers)
            if not okL then Z.failures["launchers"] = tostring(errL) end
        end
    elseif e == "UPDATE_INVENTORY_DURABILITY" then
        if frame then paintStatus() end
    end
end)
