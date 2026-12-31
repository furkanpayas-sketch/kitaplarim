-- Kitap açılırken dosya yolu yerine "Kitap açılıyor…", kitabın adı, yazarı ve ince bir ilerleme çizgisi görünür.
-- KOReader'ın sol üste çizdiği kalın çubuk çıkmaz; okurken sayfalar yeniden düzenlenirse en üstte ince bir çizgi uzar.
-- Kapatmak için bu dosyayı silin.
local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local ReaderUI = require("apps/reader/readerui")
local TextBoxWidget = require("ui/widget/textboxwidget")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local ReaderRolling = require("apps/reader/modules/readerrolling")
local Widget = require("ui/widget/widget")
local logger = require("logger")
local time = require("ui/time")
local Screen = require("device").screen
local function px(n) return Screen:scaleBySize(n) end
local YAZARSIZ = { ["kcc"] = true, ["bilinmiyor"] = true, ["unknown"] = true, ["dergi"] = true }

local function duz(s) return type(s) == "string" and (s:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")) or "" end
local function dosya_adi(yol) return yol:match("([^/]+)$") or yol end
local function kayit(yol) -- ana sayfanın kayıtları; düzgün adları 2-adlar.lua verir
    local ok, b = pcall(function() return require("bookinfomanager"):getBookInfo(yol, false) end)
    if ok and b and duz(b.title) ~= "" then return duz(b.title), type(b.authors) == "string" and b.authors or "" end
end
local function ad_yazar(yol)
    local ad, yazar = kayit(yol)
    if not ad then -- hafif kopyanın kaydı yoksa asıl kitabınki
        for asil, hafif in pairs(package.loaded["hafif_harita"] or {}) do
            if hafif == yol then ad, yazar = kayit(asil); break end
        end
    end
    if not ad then
        ad = duz((dosya_adi(yol):gsub("%.[^%.]+$", ""):gsub("%.kepub$", ""):gsub("_", " ")))
    end
    yazar = duz(((yazar or ""):gsub("\n+", ", ")))
    if YAZARSIZ[yazar:lower()] then yazar = "" end
    return ad, yazar
end
package.loaded["rm_aciliyor"] = { ad_yazar = ad_yazar }

local function kutu(t, boy, renk, kalin, en)
    local function yap(e, h)
        return TextBoxWidget:new{ text = t, face = Font:getFace("cfont", boy), width = e, alignment = "center", bold = kalin, fgcolor = renk,
            line_height = 0.2, height = h, height_adjust = h and true, height_overflow_show_ellipsis = h and true }
    end
    local w = yap(en)
    local ust = math.floor(px(boy) * 1.2) * 3 + px(4) -- en çok üç satır
    if w:getSize().h > ust then w:free(); w = yap(en, ust) end
    return w
end
-- karttaki çizgi: ince iz; dolan kısmı aşağıda ilerlet() doğrudan ekrana çizer
local acilis -- { x, y, w, son = çizilen oran, sonra = en erken yeni çizim }
local Iz = Widget:extend{}
function Iz:getSize() return { w = self.width, h = px(4) } end
function Iz:paintTo(bb, x, y)
    bb:paintRect(x, y + px(2), self.width, math.max(1, px(1)), Blitbuffer.COLOR_BLACK)
    acilis = { x = x, y = y, w = self.width, son = 0, yon = Screen.getRotationMode and Screen:getRotationMode() }
end
local function guzellestir(m, ad, yazar, ust, cizgi)
    local en = math.floor(Screen:getWidth() * 0.62)
    local koyu = Blitbuffer.COLOR_GRAY_4 or Blitbuffer.COLOR_BLACK
    local g = VerticalGroup:new{ align = "center" }
    local function ekle(w, bosluk)
        if #g > 0 then g[#g + 1] = VerticalSpan:new{ width = px(bosluk) } end
        g[#g + 1] = w
    end
    if ust then ekle(kutu(ust, 15, koyu, false, en), 0) end
    ekle(kutu(ad, 24, Blitbuffer.COLOR_BLACK, true, en), 10)
    if yazar ~= "" then ekle(kutu(yazar, 17, koyu, false, en), 8) end
    if cizgi then ekle(Iz:new{ width = math.floor(en * 0.7) }, 18) end
    local cerceve = m.movable[1]
    local eski = cerceve[1]
    cerceve.padding = px(22)
    for _, k in ipairs({ "padding_top", "padding_bottom", "padding_left", "padding_right" }) do cerceve[k] = nil end
    cerceve[1] = g
    if eski and eski.free then eski:free() end
end

local function ilerlet(ui_rolling, oran)
    local simdi = time.now()
    local k = acilis
    if k then
        if not oran or oran <= k.son or (k.sonra and simdi < k.sonra) then return end -- geri gitmez
        local w, h = math.floor(k.w * math.min(oran, 1)), px(4)
        if w < 1 then return end
        local yon = Screen.getRotationMode and Screen:getRotationMode() -- yatay ana sayfadan açılan kitap için ekran dikeye döner; kart eski yönde durur
        if yon ~= k.yon then Screen:setRotationMode(k.yon) end
        local iyi, hata = pcall(function()
            Screen.bb:paintRect(k.x, k.y, w, h, Blitbuffer.COLOR_BLACK)
            Screen:refreshFast(k.x, k.y, k.w, h)
        end)
        if yon ~= k.yon then Screen:setRotationMode(yon) end
        if not iyi then error(hata, 0) end
        k.son, k.sonra = oran, simdi + time.ms(400)
        return
    end
    if not oran then ui_rolling._rm_sonra, ui_rolling._rm_sus = nil, nil; return end
    if oran >= 1 then ui_rolling._rm_sus = true end -- düzenleme bitti; ardından gelen kayıt işi çizilmez
    if ui_rolling._rm_sus then return end
    if not ui_rolling._rm_sonra then ui_rolling._rm_sonra = simdi + time.s(2); return end -- kısa işte hiç görünmez
    if simdi < ui_rolling._rm_sonra then return end
    local y = ui_rolling.ui.document.been_rendered and ui_rolling.current_header_height or 0
    local W, h = Screen:getWidth(), px(3)
    local w = math.floor(W * math.min(oran, 1))
    Screen.bb:paintRect(0, y, W, h, Blitbuffer.COLOR_WHITE)
    Screen.bb:paintRect(0, y, w, h, Blitbuffer.COLOR_BLACK)
    Screen:refreshFast(0, y, W, h)
    ui_rolling._rm_sonra = simdi + time.ms(500)
end
function ReaderRolling:showEngineProgress(oran)
    if G_reader_settings and G_reader_settings:isFalse("cre_show_progress") then return end
    local ok, hata = pcall(ilerlet, self, oran)
    if not ok then logger.warn("ilerleme çizgisi:", hata) end
end
local doShowReader = ReaderUI.doShowReader
function ReaderUI:doShowReader(...) -- kitap açılınca karttaki çizginin işi biter
    local a = table.pack(pcall(doShowReader, self, ...))
    acilis = nil
    if not a[1] then error(a[2], 0) end
    return table.unpack(a, 2, a.n)
end

-- is() sürerken yolu gösteren mesajın yerine geçer; başka mesajlara dokunmaz
local function sarili(yol, is, yaz, ust, cizgi)
    local onceki = rawget(InfoMessage, "new")
    local yeni = InfoMessage.new
    InfoMessage.new = function(sinif, o)
        local ad, yazar
        if type(o) == "table" and type(o.text) == "string" and (o.timeout == 0 or o.text:find(dosya_adi(yol), 1, true)) then -- 2-sade-yazilar.lua adı sadeleştirir; açılış mesajı timeout = 0 ile gelir
            local ok, a, y = pcall(ad_yazar, yol)
            if ok and a ~= "" then ad, yazar = a, y; o.text = yaz(a); o.show_icon = false; o.rm_ozel = true end
        end
        local m = yeni(sinif, o)
        if ad then
            local ok, hata = pcall(guzellestir, m, yaz(ad), yazar, ust, cizgi)
            if not ok then logger.warn("açılıyor yazısı:", hata) end
        end
        return m
    end
    local t = table.pack(pcall(is))
    InfoMessage.new = onceki
    if not t[1] then error(t[2], 0) end
    return table.unpack(t, 2, t.n)
end

local showReaderCoroutine = ReaderUI.showReaderCoroutine
function ReaderUI:showReaderCoroutine(yol, ...)
    local a = table.pack(...)
    local motor = type(a[1]) == "table" and a[1].provider
    acilis = nil
    local h, uzun = package.loaded["rm_hazirla"], false -- 2-hazirla.lua
    if h and h.uzun then
        local iyi, r = pcall(h.uzun, yol)
        uzun = iyi and r
    end
    return sarili(yol, function() return showReaderCoroutine(self, yol, table.unpack(a, 1, a.n)) end, function(ad) return ad end,
        uzun and "İlk açılış: birkaç dakika sürebilir…" or "Kitap açılıyor…", motor == "crengine")
end
local showReader = ReaderUI.showReader
function ReaderUI:showReader(yol, ...)
    if type(yol) ~= "string" or require("libs/libkoreader-lfs").attributes(yol, "mode") == "file" then return showReader(self, yol, ...) end
    local a = table.pack(...)
    return sarili(yol, function() return showReader(self, yol, table.unpack(a, 1, a.n)) end, function(ad) return "“" .. ad .. "” kartta bulunamadı" end)
end
