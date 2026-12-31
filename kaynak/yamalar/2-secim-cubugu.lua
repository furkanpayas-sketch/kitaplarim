-- Kobo'daki gibi: yazı seçilince iki uçta birer çubuk çıkar; parmakla çekince seçim uzar, kısalır.
-- Çekerken menü kaybolur, bırakınca seçimi örtmeyecek yerde yine açılır. Kapatmak için bu dosyayı silin.
local GIZLE = { ["09_view_html"] = true, ["12_generate_qr_code"] = true } -- menüde gösterilmeyenler
-- Yeni seçimin menüsü: sık kullanılanlar üstte, adlar ne yaptığını söylesin. Listede olmayan düğme (eklentilerin) sonlara gelir.
-- KOReader'ın "Seçin"i "Vurgula" ile aynı sanılıyordu: işi, seçimi sonraki sayfada sürdürmek
local SIRA = { "00_rm_tefsir", "02_highlight", "04_add_note", "03_copy", "06_dictionary", "12_search", "11_kitap_ara", "07_translate", "05_wikipedia" }
local AD = { ["01_select"] = "Sonraki sayfaya uzat", ["12_search"] = "Bu kitapta ara" }

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local ReaderHighlight = require("apps/reader/modules/readerhighlight")
local ReaderUI = require("apps/reader/readerui")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local Screen = Device.screen
local function px(n) return Screen:scaleBySize(n) end
local KALIN, TOP, YAKIN = px(3), px(8), px(30) -- çubuğun kalınlığı, topun yarıçapı, dokunma payı

-- Seçimin iki ucu: { x, y, h } (çizginin yeri) ve seçimin içinde kalan nokta { ix, iy }
local function uclar(h)
    local s = h.selected_text
    local kutular = s and s.sboxes
    if not kutular or #kutular == 0 then return end
    local doc = h.ui.document
    local ilk, son = kutular[1], kutular[1]
    for _, b in ipairs(kutular) do
        if b.y + b.h / 2 < ilk.y then ilk = b end
        if b.y > son.y + son.h / 2 then son = b end
    end
    local function uc(satir, xp, bas)
        -- Arapça sağdan sola: ucun hangi yanda olduğunu yazının kendi yeri söyler
        local ok, y, x = pcall(doc.getScreenPositionFromXPointer, doc, xp)
        local en, sec
        if ok and x and y and y >= satir.y - satir.h / 2 and y <= satir.y + satir.h then
            for _, b in ipairs(kutular) do
                if math.abs(b.y - satir.y) < satir.h / 2 then
                    for _, sag in ipairs({ false, true }) do
                        local u = math.abs((sag and b.x + b.w or b.x) - x)
                        if not en or u < en then en, sec = u, { b, sag } end
                    end
                end
            end
        end
        if not sec then
            local harf = bas and s.text:match("^[^\216-\219%w]*([\216-\219])") or not bas and s.text:match("([\216-\219])[\128-\191][^\216-\219%w]*$")
            local arap = harf ~= nil
            for _, b in ipairs(kutular) do
                if math.abs(b.y - satir.y) < satir.h / 2 then
                    local sag = arap == bas
                    if not sec or (sag and b.x + b.w > sec[1].x + sec[1].w) or (not sag and b.x < sec[1].x) then sec = { b, sag } end
                end
            end
        end
        local b, sag = sec[1], sec[2]
        local pay = math.min(3, b.w / 2)
        return { x = sag and b.x + b.w or b.x, y = b.y, h = b.h,
            ix = sag and b.x + b.w - pay or b.x + pay, iy = b.y + b.h / 2 }
    end
    return { uc(ilk, s.pos0, true), uc(son, s.pos1, false) }
end
local function top_yeri(i, u) return u.x, i == 1 and u.y - TOP or u.y + u.h + TOP end

local tutulan -- { uc = 1|2, dx, dy, sabit = {x,y}, cekildi }
local function uygun(h)
    return h.ui.rolling and h.hold_pos and not h.select_mode and h.selected_text and type(h.selected_text.pos0) == "string"
end

local Cizer = {}
Cizer.__index = Cizer
function Cizer:paintTo(bb, x, y)
    local h = self.h
    if not (h._rm_uclar and h.hold_pos) then return end
    local ok, hata = pcall(function()
        for i, u in ipairs(h._rm_uclar) do
            if u.y + u.h > 0 and u.y < Screen:getHeight() then
                bb:paintRect(math.floor(x + u.x - KALIN / 2), y + u.y, KALIN, u.h, Blitbuffer.COLOR_BLACK)
                local tx, ty = top_yeri(i, u)
                bb:paintCircle(math.floor(x + tx), math.floor(y + ty), TOP, Blitbuffer.COLOR_BLACK)
            end
        end
    end)
    if not ok then logger.warn("seçim çubuğu, çizim:", hata); h._rm_uclar = nil end
end

local function menu_dugmeleri(asil, index)
    local t, yer = {}, {}
    for i, ad in ipairs(SIRA) do yer[ad] = string.format("%02d_", i) end
    yer["01_select"] = "99_"
    for ad, f in pairs(asil) do
        if not GIZLE[ad] then
            if index then
                t[ad] = f
            else
                t[(yer[ad] or "50_") .. ad] = not AD[ad] and f or function(...)
                    local b = f(...)
                    b.text = AD[ad]
                    if ad == "01_select" then
                        local is = b.callback
                        b.callback = function(...)
                            is(...)
                            UIManager:show(require("ui/widget/notification"):new{ text = "Sayfayı çevir, bittiği yere basılı tut", timeout = 4 })
                        end
                    end
                    return b
                end
            end
        end
    end
    return t
end

local goster = ReaderHighlight.onShowHighlightMenu
function ReaderHighlight:onShowHighlightMenu(index, ...)
    local asil = self._highlight_buttons
    self._rm_uclar = nil
    if not index and uygun(self) then
        local ok, u = pcall(uclar, self)
        if ok then self._rm_uclar = u else logger.warn("seçim çubuğu:", u) end
        if self._rm_uclar and not self.view.view_modules.rm_secim then
            self.view:registerViewModule("rm_secim", setmetatable({ h = self }, Cizer))
        end
    end
    self._highlight_buttons = menu_dugmeleri(asil, index)
    local ok, sonuc = pcall(goster, self, index, ...)
    self._highlight_buttons = asil
    if not ok then error(sonuc, 0) end
    local d = self.highlight_dialog
    if self._rm_uclar and d then
        local kapat = d.onCloseWidget
        d.onCloseWidget = function(pencere, ...)
            if not (tutulan and tutulan.cekildi) then self._rm_uclar = nil end -- iş bitti, çubuklar silinsin
            UIManager:setDirty(self.dialog, "ui")
            if kapat and not tutulan then return kapat(pencere, ...) end
        end
        UIManager:setDirty(self.dialog, "ui")
    end
    return sonuc
end

-- Menü seçimin ve çubukların altına, sığmazsa üstüne
local yer = ReaderHighlight._getDialogAnchor
function ReaderHighlight:_getDialogAnchor(pencere, index, ...)
    local u = not index and self._rm_uclar
    if not u then return yer(self, pencere, index, ...) end
    local pay = 2 * TOP + px(4)
    local ust, alt = u[1].y - pay, u[2].y + u[2].h + pay
    local boy, H = pencere:getContentSize().h, Screen:getHeight()
    if alt + boy <= H then return { y = alt }, true end
    if boy <= ust then return { y = ust } end
    if H - alt >= ust then return { y = H - px(4) } end
    return { y = px(4) }, true
end

local function yakin_uc(h, p)
    local en, sec
    for i, u in ipairs(h._rm_uclar) do
        local tx, ty = top_yeri(i, u)
        local a, b = math.min(ty, u.y), math.max(ty, u.y + u.h)
        local dx, dy = p.x - tx, p.y < a and a - p.y or p.y > b and p.y - b or 0
        -- üst üste binen uçlarda topa yakın olan
        local uzak = math.sqrt(dx * dx + dy * dy)
        local topa = math.sqrt(dx * dx + (p.y - ty) ^ 2)
        if uzak <= YAKIN and (not en or topa < en) then en, sec = topa, i end
    end
    return sec
end
local function cek(h, p)
    if not p then return end
    local t = tutulan
    if not t.cekildi then
        t.cekildi = true
        if h.highlight_dialog then UIManager:close(h.highlight_dialog); h.highlight_dialog = nil end
    end
    local H, W = Screen:getHeight(), Screen:getWidth()
    local n = { x = math.max(1, math.min(W - 2, p.x - t.dx)), y = math.max(1, math.min(H - 2, p.y - t.dy)) }
    local s = h.ui.document:getTextFromPositions(t.sabit, n)
    if not s or not s.text or s.text == "" or not s.sboxes or #s.sboxes == 0 then return end
    if s.pos0 == h.selected_text.pos0 and s.pos1 == h.selected_text.pos1 then return end
    h.selected_text, h.is_word_selection = s, false
    h._rm_uclar = uclar(h) or h._rm_uclar
    UIManager:setDirty(h.dialog, "ui")
end
local function birak(h)
    local cekildi = tutulan and tutulan.cekildi
    tutulan = nil
    if cekildi and h.hold_pos and h.selected_text then
        -- son hâli belgede de seçili kalsın
        h.ui.document:getTextFromXPointers(h.selected_text.pos0, h.selected_text.pos1, true)
        h:onShowHighlightMenu()
    end
end

-- hareket bizimse true
local function isle(g)
    local okur = ReaderUI.instance
    local h = okur and okur.highlight
    if not h or not h._rm_uclar then tutulan = nil; return false end
    if g.ges == "touch" then
        if tutulan then birak(h) end
        local ust = UIManager._window_stack[#UIManager._window_stack]
        if not g.pos or not ust or ust.widget ~= h.highlight_dialog then return false end
        local m = h.highlight_dialog.movable and h.highlight_dialog.movable.dimen
        if m and g.pos.x >= m.x and g.pos.x < m.x + m.w and g.pos.y >= m.y and g.pos.y < m.y + m.h then return false end -- menünün düğmesi
        local i = yakin_uc(h, g.pos)
        if not i then return false end
        local u, s = h._rm_uclar[i], h._rm_uclar[3 - i]
        tutulan = { dx = g.pos.x - u.ix, dy = g.pos.y - u.iy, sabit = { x = s.ix, y = s.iy } }
        return true
    end
    if not tutulan then return false end
    if g.ges == "pan" or g.ges == "hold_pan" then
        cek(h, g.pos)
    elseif g.ges == "swipe" or g.ges == "multiswipe" then
        if g.end_pos then cek(h, g.end_pos) end
        birak(h)
    elseif g.ges ~= "hold" then -- pan_release, hold_release, tap…
        birak(h)
    end
    return true
end
local sendEvent = UIManager.sendEvent
function UIManager:sendEvent(olay)
    if olay and olay.handler == "onGesture" and olay.args and olay.args[1] then
        local ok, bizim = pcall(isle, olay.args[1])
        if not ok then
            logger.warn("seçim çubuğu:", bizim)
            tutulan = nil
        elseif bizim then
            return true
        end
    end
    return sendEvent(self, olay)
end
