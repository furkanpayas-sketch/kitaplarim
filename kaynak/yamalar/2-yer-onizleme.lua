-- 1) Okurken alttaki ilerleme çubuğu sade: bölüm çizgileri yok, dolu kısım okuduğun yer.
-- 2) Çubuğa dokununca o yerin küçük sayfası açılır; yanlarda komşu sayfaların kenarı görünür; dokunarak ya da kaydırarak öteki sayfalara bakılır, "Buraya git" ile gidilir.
-- Kapatmak için bu dosyayı silin.
local BOLGE = { ratio_x = 0, ratio_y = 0.95, ratio_w = 1, ratio_h = 0.05 } -- dokunulan alt şerit
local YAKIN = 0.02 -- çubukta kaldığın yere bu kadar yakın dokununca bulunduğun sayfa açılır

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Event = require("ui/event")
local GestureRange = require("ui/gesturerange")
local IconWidget = require("ui/widget/iconwidget")
local ImageWidget = require("ui/widget/imagewidget")
local ReaderFooter = require("apps/reader/modules/readerfooter")
local ReaderUI = require("apps/reader/readerui")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local Screen = Device.screen
local function px(n) return Screen:scaleBySize(n) end
local SIYAH = Blitbuffer.COLOR_BLACK
local KOYU = Blitbuffer.COLOR_GRAY_4 or SIYAH
local SOLUK = Blitbuffer.COLOR_GRAY or SIYAH
local GOLGE = Blitbuffer.COLOR_LIGHT_GRAY or SOLUK

-- 1) sade çubuk (bir kez; sonradan KOReader menüsünden açılırsa öyle kalır)
local footer_init = ReaderFooter.init
function ReaderFooter:init(...)
    local r = footer_init(self, ...)
    if self.settings and not G_reader_settings:isTrue("rm_sade_cubuk") then
        self.settings.toc_markers = false
        if self.progress_bar then self.progress_bar.ticks = nil end
        G_reader_settings:saveSetting("rm_sade_cubuk", true)
    end
    return r
end

-- Küçük sayfa resmine okunan sayfanın bilgisi (sayfa numarası, bölüm, "Kaldığın yere dön") yazılmasın: resim çizilirken
-- "rm_kucuk_sayfa" açıktır; 2-kitap-adi.lua ve 2-kaldigim-yer.lua çizmez.
local okt, ReaderThumbnail = pcall(require, "apps/reader/modules/readerthumbnail")
if okt and type(ReaderThumbnail) == "table" and ReaderThumbnail._getPageImage then
    local resim = ReaderThumbnail._getPageImage
    function ReaderThumbnail:_getPageImage(...)
        package.loaded["rm_kucuk_sayfa"] = true
        local t = table.pack(pcall(resim, self, ...))
        package.loaded["rm_kucuk_sayfa"] = nil
        if not t[1] then error(t[2], 0) end
        return table.unpack(t, 2, t.n)
    end
end

-- 2) küçük sayfa
local Onizleme
local function sinif()
    if Onizleme then return Onizleme end
    local Ekran = package.loaded["rm_ekran"]
    if not Ekran then return end
    Onizleme = Ekran:extend{ name = "rm_onizleme" }
    -- ui, s = bakılan sayfa, bas = okunan sayfa, n = sayfa sayısı
    function Onizleme:init()
        self.istek = "rm_onizleme_" .. tostring(self)
        Ekran.init(self)
        self.ges_events.Cek = { GestureRange:new{ ges = "pan", range = self.dimen } }
        self.ges_events.Birak = { GestureRange:new{ ges = "pan_release", range = self.dimen } }
        -- parmak durup sonra çekerse
        self.ges_events.CekYavas = { GestureRange:new{ ges = "hold_pan", range = self.dimen } }
        self.ges_events.BirakYavas = { GestureRange:new{ ges = "hold_release", range = self.dimen } }
        self:getir()
    end
    function Onizleme:onCekYavas(a, ges) return self:onCek(a, ges) end
    function Onizleme:onBirakYavas() return self:onBirak() end
    function Onizleme:onBasiliTut(_, ges)
        if self:cubukta(ges.pos.y) then self.cekiliyor = true end
        return true
    end
    function Onizleme:kur()
        self:bosalt()
        local W, H, ui = self.dimen.w, self.dimen.h, self.ui
        self:geri()
        -- bölüm adı; yanındaki oklar önceki ve sonraki bölüm
        local ad = ui.toc and ui.toc:getTocTitleByPage(self.s) or ""
        if ad == "" then ad = ui.doc_props and ui.doc_props.display_title or "" end
        local bas_y, ok = px(56), px(26)
        local w = self:yazi(ad, 0, 0, 19, W - 2 * px(64))
        local p, o = self.parca[#self.parca], w:getSize()
        p.x, p.y = math.floor((W - o.w) / 2), bas_y + math.floor((px(44) - o.h) / 2)
        for _, y in ipairs({ -1, 1 }) do
            local h = self:bolum(y)
            if h then
                local x = y < 0 and px(18) or W - px(18) - ok
                self:koy(IconWidget:new{ icon = y < 0 and "chevron.first" or "chevron.last", width = ok, height = ok }, x, bas_y + math.floor((px(44) - ok) / 2))
                self:yer(y < 0 and 0 or W - px(64), bas_y, px(64), px(44), function() self:git(h) end)
            end
        end
        -- küçük sayfa
        local alt = H - px(70) - px(112)
        local ust = bas_y + px(52)
        local sh = alt - ust
        local sw = math.min(math.floor(sh * W / H), W - 2 * px(64))
        sh = math.floor(sw * H / W)
        local sx = math.floor((W - sw) / 2)
        self.boy = { sw, sh }
        self.dolgu[#self.dolgu + 1] = { sx + px(3), ust + px(3), sw, sh, GOLGE, 0 }
        self.dolgu[#self.dolgu + 1] = { sx, ust, sw, sh, Blitbuffer.COLOR_WHITE, 0 }
        local b = self.resimler and self.resimler[self.s]
        if b then
            self:koy(ImageWidget:new{ image = b, image_disposable = false }, sx + math.floor((sw - b:getWidth()) / 2), ust + math.floor((sh - b:getHeight()) / 2))
        else
            local t = self:yazi("…", 0, 0, 30, sw, KOYU)
            local tp, ts = self.parca[#self.parca], t:getSize()
            tp.x, tp.y = sx + math.floor((sw - ts.w) / 2), ust + math.floor((sh - ts.h) / 2)
        end
        local ci = math.max(1, px(1)) -- çerçeve resmin üstünde
        self:cizgi(sx, ust, sw, SIYAH, ci); self:cizgi(sx, ust + sh - ci, sw, SIYAH, ci)
        self:cizgi(sx, ust, ci, SIYAH, sh); self:cizgi(sx + sw - ci, ust, ci, SIYAH, sh)
        self:yer(sx, ust, sw, sh, function() self:tamam() end)
        -- yanlarda önceki ve sonraki sayfanın kenarı (Kobo'daki gibi); dokununca o sayfa ortaya gelir
        local kenar = sx - px(16)
        for _, y in ipairs({ -1, 1 }) do
            local no = self.s + y
            if no >= 1 and no <= self.n then
                local x = y < 0 and 0 or W - kenar
                local kb = self.resimler and self.resimler[no]
                if kb then
                    local en, boy = math.min(kenar, kb:getWidth()), math.min(sh, kb:getHeight())
                    self:koy(ImageWidget:new{ image = kb:viewport(y < 0 and kb:getWidth() - en or 0, 0, en, boy), image_disposable = false }, x, ust)
                end
                local i = math.max(1, px(1))
                self:cizgi(x, ust, kenar, SOLUK, i)
                self:cizgi(x, ust + sh - i, kenar, SOLUK, i)
                self:cizgi(y < 0 and kenar - i or x, ust, i, SOLUK, sh)
                self:yer(y < 0 and 0 or sx + sw, ust, sx, sh, function() self:git(no) end)
            end
        end
        -- yer yazısı ve çubuk
        local yuzde = math.floor(self.s / self.n * 100 + 0.5)
        local m = self:yazi("%" .. yuzde .. "   ·   " .. self.s .. " / " .. self.n, 0, 0, 17, W - px(40), KOYU)
        local mp, ms = self.parca[#self.parca], m:getSize()
        mp.x, mp.y = math.floor((W - ms.w) / 2), alt + px(16)
        local cy, kal = alt + px(76), px(5)
        for _, y in ipairs({ -1, 1 }) do -- yazının iki yanında oklar: bir sayfa geri, ileri
            if self.s + y >= 1 and self.s + y <= self.n then
                local x, o = math.floor(W / 2) + y * px(130), px(26)
                self:koy(IconWidget:new{ icon = y < 0 and "chevron.left" or "chevron.right", width = o, height = o }, x - math.floor(o / 2), mp.y + math.floor((ms.h - o) / 2))
                self:yer(x - px(40), alt, px(80), px(45), function() self:git(self.s + y) end)
            end
        end
        self.cx, self.cw = px(30), W - 2 * px(30)
        local kx = self.cx + math.floor(self.cw * self:oran(self.s))
        self.dolgu[#self.dolgu + 1] = { self.cx, cy - math.floor(kal / 2), self.cw, kal, SOLUK, 3 }
        self.dolgu[#self.dolgu + 1] = { self.cx, cy - math.floor(kal / 2), math.max(kal, kx - self.cx), kal, SIYAH, 3 }
        if self.s ~= self.bas then -- okuduğun yer: küçük dik çizgi
            local bx = self.cx + math.floor(self.cw * self:oran(self.bas))
            self:cizgi(bx - px(1), cy - px(11), px(2), SIYAH, px(22))
        end
        local r = px(10)
        self.dolgu[#self.dolgu + 1] = { kx - r, cy - r, 2 * r, 2 * r, SIYAH, 10 }
        self.cubuk_y = { cy - px(30), cy + px(34) }
        self:yer(0, self.cubuk_y[1], W, self.cubuk_y[2] - self.cubuk_y[1], function() end) -- yeri onDokun hesaplar
        self:alt{ { "Vazgeç", function() self:kapat() end }, { "Buraya git", function() self:tamam() end, dolu = true } }
    end
    function Onizleme:oran(s) return self.n > 1 and (s - 1) / (self.n - 1) or 0 end
    function Onizleme:bolum(y)
        local toc = self.ui.toc
        if not toc then return end
        local s = y < 0 and toc:getPreviousChapter(self.s) or y > 0 and toc:getNextChapter(self.s)
        return s and s ~= self.s and s >= 1 and s <= self.n and s or nil
    end
    function Onizleme:git(s)
        s = math.max(1, math.min(self.n, s))
        if s == self.s then return end
        self.s = s
        self:getir()
    end
    function Onizleme:birak(yakin) -- yakin: bakılan sayfa ve iki komşusu kalır
        for s, r in pairs(self.resimler or {}) do
            if not (yakin and math.abs(s - self.s) <= 1) then r:free(); self.resimler[s] = nil end
        end
    end
    function Onizleme:iptal()
        local t = self.ui.thumbnail
        if t and t.cancelPageThumbnailRequests then pcall(t.cancelPageThumbnailRequests, t, self.istek) end
    end
    function Onizleme:getir() -- bakılan sayfanın resmi, ardından yanlardaki komşuları; komşular birlikte çizilir
        self:iptal()
        local ui, s, w, h = self.ui, self.s, self.boy[1], self.boy[2]
        self.resimler = self.resimler or {}
        self:birak(true)
        local hazirda, sira = self.resimler[s] ~= nil, { s, s + 1, s - 1 }
        local kurulu = false
        local function iste(i)
            local no = sira[i]
            if self.kapandi or self.s ~= s then return end
            if not no then return self:tazele("ui") end
            if no < 1 or no > self.n or self.resimler[no] then return iste(i + 1) end
            local ok, hata = pcall(function()
                ui.thumbnail:getPageThumbnail(no, w, h, self.istek, function(tile)
                    if self.kapandi or self.s ~= s or self.resimler[no] then return end
                    if tile and tile.bb then self.resimler[no] = tile.bb:copy() end
                    if i == 1 and kurulu then self:tazele("ui") end
                    UIManager:nextTick(function() iste(i + 1) end)
                end)
            end)
            if not ok then logger.warn("yer önizleme, sayfa:", hata) end
        end
        iste(1)
        kurulu = true
        self:kur()
        UIManager:setDirty(self, (hazirda or self.resimler[s]) and "ui" or "fast")
    end
    function Onizleme:sayfa_x(x)
        return 1 + math.floor(math.max(0, math.min(1, (x - self.cx) / self.cw)) * (self.n - 1) + 0.5)
    end
    function Onizleme:cubukta(y) return y >= self.cubuk_y[1] and y < self.cubuk_y[2] end
    function Onizleme:onDokun(a, ges)
        if self:cubukta(ges.pos.y) then self:git(self:sayfa_x(ges.pos.x)); return true end
        return Ekran.onDokun(self, a, ges)
    end
    function Onizleme:onCek(_, ges) -- topu sürükleme: resim bırakınca gelir
        local ilk = ges.start_pos or ges.pos
        if not self.cekiliyor and not self:cubukta(ilk.y) then return true end
        self.cekiliyor = true
        local s = self:sayfa_x(ges.pos.x)
        if s ~= self.s then
            self.s = s
            self:kur()
            UIManager:setDirty(self, "fast")
        end
        return true
    end
    function Onizleme:onBirak()
        if self.cekiliyor then self.cekiliyor = nil; self:getir() end
        return true
    end
    function Onizleme:onKaydir(_, ges)
        local yon = ges.direction == "west" and 1 or ges.direction == "east" and -1
        if self.cekiliyor or self:cubukta(ges.pos.y) then -- çubukta hızlı sürükleme
            self.cekiliyor = nil
            if yon then self.s = self:sayfa_x(ges.pos.x - yon * (ges.distance or 0)) end
            self:getir()
        elseif yon then
            self:git(self.s + yon)
        end
        return true
    end
    function Onizleme:cevir(n) self:git(self.s + n) end
    function Onizleme:tamam()
        local ui, s, bas = self.ui, self.s, self.bas
        self:kapat()
        if s == bas or ReaderUI.instance ~= ui then return end
        if ui.link then ui.link:addCurrentLocationToStack() end
        ui:handleEvent(Event:new("GotoPage", s))
    end
    function Onizleme:onCloseWidget()
        self:iptal()
        Ekran.onCloseWidget(self)
        self:birak()
    end
    return Onizleme
end

local function ac(ui, x, sayfa) -- sayfa: okuma çubuğundan (2-okuma-cubugu.lua)
    local O = sinif()
    if not O or not ui.thumbnail or not ui.document then return false end
    local n, bas = ui.document:getPageCount(), ui:getCurrentPage()
    if not n or n < 2 or not bas then return false end
    local s, c = bas, ui.view.footer and ui.view.footer.progress_bar
    local d = c and c.dimen
    if x and d and d.w and d.w > 0 and x >= d.x and x <= d.x + d.w then
        local o = (x - d.x) / d.w
        if math.abs(o - bas / n) > YAKIN then s = math.max(1, math.min(n, math.floor(o * n + 0.5))) end
    end
    if sayfa then s = math.max(1, math.min(n, sayfa)) end
    UIManager:show(O:new{ ui = ui, s = s, bas = bas, n = n }, "ui")
    return true
end
package.loaded["rm_onizleme"] = ac

local init = ReaderUI.init
function ReaderUI:init(...)
    local sonuc = init(self, ...)
    local ok, hata = pcall(function()
        self:registerTouchZones({ {
            id = "rm_onizleme", ges = "tap", screen_zone = BOLGE,
            overrides = { "tap_forward", "tap_backward", "readerfooter_tap", "readerconfigmenu_tap", "readerconfigmenu_ext_tap" },
            handler = function(ges)
                if self.view and self.view.footer_visible == false then return false end -- çubuk gizliyse eskisi gibi
                local iyi, acildi = pcall(ac, self, ges.pos.x)
                if not iyi then logger.warn("yer önizleme:", acildi) end
                return iyi and acildi
            end,
        } })
        local dg = self.touch_zone_dg
        for _, ad in ipairs({ "tap_link", "readerhighlight_tap", "readerhighlight_tap_select_mode", "rm_kelime" }) do
            if dg:checkNode(ad) then dg:addNodeDep("rm_onizleme", ad) end
        end
        self:registerTouchZones({})
    end)
    if not ok then logger.warn("yer önizleme kurulamadı:", hata) end
    return sonuc
end
