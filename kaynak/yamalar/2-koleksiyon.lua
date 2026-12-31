-- Koleksiyon ekranı: her koleksiyonun adı bir çizginin üstünde, altında kitaplarının büyük kapakları.
-- Kapağa dokununca kitap, ada dokununca koleksiyonun tamamı açılır. Sağ üstteki üç nokta: KOReader'ın düzenleme listesi.
-- KOReader'ın çevirisindeki "derme" sözü de "koleksiyon" olur. Kapatmak için bu dosyayı silin.
local SATIR, SUTUN = 3, 4 -- bir ekranda koleksiyon, koleksiyonda kapak (yan ekranda 2 ve 6: Vitrin:olcu)
local AD_Y, KENAR = 40, 22

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local FileManagerCollection = require("apps/filemanager/filemanagercollection")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local IconWidget = require("ui/widget/iconwidget")
local ImageWidget = require("ui/widget/imagewidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local ReadCollection = require("readcollection")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local Screen = Device.screen
local function px(n) return Screen:scaleBySize(n) end
local SIYAH, KOYU = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_GRAY_4 or Blitbuffer.COLOR_BLACK

-- 1) "derme" -> "koleksiyon"
local EK = { -- uzun olan önce
    { "ermelerdeki", "oleksiyonlardaki" }, { "ermelere", "oleksiyonlara" }, { "ermeleri", "oleksiyonları" }, { "ermeler", "oleksiyonlar" },
    { "ermedeki", "oleksiyondaki" }, { "ermeden", "oleksiyondan" }, { "ermede", "oleksiyonda" }, { "ermeye", "oleksiyona" }, { "ermeyi", "oleksiyonu" }, { "erme", "oleksiyon" },
}
local function cevir(s)
    if type(s) ~= "string" or not s:find("[Dd]erme") then return s end
    s = " " .. s
    for _, x in ipairs(EK) do
        s = s:gsub("([^%w\128-\255])D" .. x[1] .. "%f[^%w\128-\255]", "%1K" .. x[2]):gsub("([^%w\128-\255])d" .. x[1] .. "%f[^%w\128-\255]", "%1k" .. x[2])
    end
    return s:sub(2)
end
local function tabloyu_cevir(t)
    for k, v in pairs(t or {}) do
        if type(v) == "string" then t[k] = cevir(v) elseif type(v) == "table" then tabloyu_cevir(v) end
    end
end
pcall(function()
    local g = require("gettext")
    tabloyu_cevir(g.translation)
    tabloyu_cevir(g.context)
end)
package.loaded["rm_derme"] = cevir -- deneme için

-- 2) Ekran
local Vitrin = InputContainer:extend{ name = "rm_koleksiyon", covers_fullscreen = true, rm_dikey = true }
function Vitrin:olcu() if self.dimen.w > self.dimen.h then SATIR, SUTUN = 2, 6 else SATIR, SUTUN = 3, 4 end end
function Vitrin:rm_dondu() -- ekran döndü (2-pencere.lua): aynı koleksiyonlar yeni ölçüyle
    local bas = (self.sayfa - 1) * (self.kitap_say or SATIR)
    self:bosalt()
    self.alt:free()
    self:init()
    self.sayfa = math.floor(bas / (self.kitap_say or SATIR)) + 1
    self:tazele()
end
function Vitrin:rm_satirlar()
    local son = self.dimen.h - self.alt:getSize().h
    local t = { px(92) }
    for i = 1, SATIR do t[#t + 1] = px(92) + i * math.floor((son - px(92)) / SATIR) - px(4) end
    t[#t + 1] = son; t[#t + 1] = self.dimen.h
    return t
end
function Vitrin:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.ges_events = {
        Dokun = { GestureRange:new{ ges = "tap", range = self.dimen } },
        Tut = { GestureRange:new{ ges = "hold", range = self.dimen } },
        Kaydir = { GestureRange:new{ ges = "swipe", range = self.dimen } },
    }
    self:olcu()
    self.alt = self.alt_kur and self:alt_kur() or package.loaded["rm_alt_cubuk"](self.coll.ui, 2, function(i)
        if i == 2 then self:git(1); return true end
        self:kapat()
    end)
    self.sayfa = self.sayfa or 1
    self:oku()
    self:kur()
end
function Vitrin:oku() -- koleksiyonlar kendi sırasıyla; içinde son okunanlar önce
    local zaman = {}
    pcall(function()
        for _, x in ipairs(require("readhistory").hist or {}) do zaman[x.file] = math.max(zaman[x.file] or 0, x.time or 0) end
        for asil, hafif in pairs(package.loaded["hafif_harita"] or {}) do
            if zaman[hafif] then zaman[asil] = math.max(zaman[asil] or 0, zaman[hafif]) end
        end
    end)
    local t = {}
    for ad, kitaplar in pairs(ReadCollection.coll) do
        local l = {}
        for yol, o in pairs(kitaplar) do
            l[#l + 1] = { yol = o.file or yol, sira = o.order or 0, zaman = zaman[o.file or yol] or 0, ad = o.text }
        end
        if #l > 0 or ad ~= ReadCollection.default_collection_name then -- yeni açılan boş koleksiyon da görünür
            table.sort(l, function(a, b)
                if a.zaman ~= b.zaman then return a.zaman > b.zaman end
                if a.sira ~= b.sira then return a.sira < b.sira end
                return a.yol < b.yol
            end)
            t[#t + 1] = { ad = ad, baslik = self.coll:getCollectionTitle(ad), l = l, sira = (ReadCollection.coll_settings[ad] or {}).order or 0 }
        end
    end
    table.sort(t, function(a, b) if a.sira ~= b.sira then return a.sira < b.sira end return a.ad < b.ad end)
    self.liste, self.kac = t, math.max(1, math.ceil(#t / SATIR))
end
-- sağdaki kaydırma çubuğu ana sayfadakinin aynısı (2-remarkable.lua, rm_kaydirma); onun istediği alanlar:
function Vitrin:rm_cubuk_arasi() return px(100), self.dimen.h - self.alt:getSize().h - px(10) end
function Vitrin:onGotoPage(n) self:git(n) end
function Vitrin:koy(w, x, y) self.parca[#self.parca + 1] = { w = w, x = x, y = y }; return w end
function Vitrin:yer(x, y, w, h, is, kitap) self.yerler[#self.yerler + 1] = { x = x, y = y, w = w, h = h, is = is, kitap = kitap } end
function Vitrin:yazi(t, x, y, boy, en, renk, kalin)
    return self:koy(TextWidget:new{ text = t, face = Font:getFace("cfont", boy), padding = 0, max_width = en, fgcolor = renk or SIYAH, bold = kalin }, x, y)
end
function Vitrin:bosalt()
    for _, p in ipairs(self.parca or {}) do p.w:free() end
    self.parca, self.yerler, self.kapaklar, self.cizgiler, self.satir_yer = {}, {}, {}, {}, {}
end
function Vitrin:kur()
    self:bosalt()
    self.sayfa = math.max(1, math.min(self.sayfa, self.kac))
    self.page, self.page_num, self.inner_dimen = self.sayfa, self.kac, self.dimen
    local W, k = self.dimen.w, px(KENAR)
    local sag = self.kac > 1 and package.loaded["rm_kaydirma"] and px(38) or k -- çubuğa yer
    local bas, son = px(92), self.dimen.h - self.alt:getSize().h
    -- başlık
    self:koy(IconWidget:new{ icon = "rm.daha", width = px(30), height = px(30), alpha = true }, W - k - px(30), px(48))
    self:yer(W - px(66), px(36), px(66), bas - px(36), function() self:duzenle() end)
    local no = self:yazi(self.kac > 1 and self.sayfa .. " / " .. self.kac or "", 0, 0, 16, nil, KOYU)
    local s = no:getSize()
    self.parca[#self.parca].x, self.parca[#self.parca].y = W - k - px(30) - px(16) - s.w, px(63) - math.floor(s.h / 2)
    self:yazi("Koleksiyon", k, px(44), 28, W - 2 * k - px(130), nil, true)
    if #self.liste == 0 then
        self:yazi("Daha koleksiyon yok.", k, bas + px(30), 20, W - 2 * k, KOYU)
        return
    end
    local h = math.floor((son - bas) / SATIR)
    local kh = h - px(AD_Y) - px(20)
    local kw = math.floor(kh * 2 / 3)
    local en = W - k - sag
    if kw * SUTUN + px(10) * (SUTUN - 1) > en then kw = math.floor((en - px(10) * (SUTUN - 1)) / SUTUN); kh = math.floor(kw * 3 / 2) end
    local ara = math.floor((en - kw * SUTUN) / (SUTUN - 1))
    local eksik = {}
    for i = 1, SATIR do
        local c = self.liste[(self.sayfa - 1) * SATIR + i]
        if not c then break end
        local y = bas + (i - 1) * h
        local ok = self:koy(IconWidget:new{ icon = "rm.saga", width = px(18), height = px(18), alpha = true }, W - sag - px(16), y + px(11)):getSize()
        local n = self:yazi(tostring(#c.l), 0, 0, 16, nil, KOYU):getSize()
        self.parca[#self.parca].x, self.parca[#self.parca].y = W - sag - ok.w - n.w - px(2), y + px(20) - math.floor(n.h / 2)
        local a = self:yazi(c.baslik, k, 0, 20, en - n.w - px(50), nil, true)
        self.parca[#self.parca].y = y + px(20) - math.floor(a:getSize().h / 2)
        self.cizgiler[#self.cizgiler + 1] = { k, y + px(AD_Y) - px(2), en, math.max(1, px(0.8)) }
        self:yer(0, y, W, h, function() self:ac(c.ad) end) -- satırın boş yeri de koleksiyonu açar
        self.satir_yer[#self.satir_yer + 1] = { y = y, h = h, ad = c.ad }
        if #c.l == 0 then self:yazi("Daha kitap yok. Kitaba basılı tut, “Koleksiyona ekle” de.", k, y + px(AD_Y) + px(16), 16, en, KOYU) end
        for j = 1, math.min(SUTUN, #c.l) do
            self:kapak(c.l[j], k + (j - 1) * (kw + ara), y + px(AD_Y) + px(7), kw, kh, eksik)
        end
    end
    self:hazirlat(eksik)
end
function Vitrin:kapak(b, x, y, w, h, eksik)
    local ok, o = pcall(function() return require("bookinfomanager"):getBookInfo(b.yol, true) end)
    o = ok and o or nil
    local bb = o and o.cover_bb
    if bb and (not o.has_cover or o.ignore_cover) then bb:free(); bb = nil end
    if bb then
        local gw, gh = bb:getWidth(), bb:getHeight()
        local oran = math.min(w / gw, h / gh)
        local kw, kh = math.max(1, math.floor(gw * oran)), math.max(1, math.floor(gh * oran))
        local yy = y + h - kh -- altları aynı hizada
        local r = self:koy(ImageWidget:new{ image = bb, image_disposable = true, width = kw, height = kh, scale_factor = 0 }, x, yy)
        self.kapaklar[#self.kapaklar + 1] = { w = r, x = x, y = yy, w_ = kw, h_ = kh }
        self:yer(x, yy, kw, kh, function() self:kitap(b.yol) end, true)
        return
    end
    if not (o and o.cover_fetched) then eksik[#eksik + 1] = b.yol end
    self.kapaklar[#self.kapaklar + 1] = { x = x, y = y, w_ = w, h_ = h }
    local ad = o and o.title or (b.ad or b.yol:match("([^/]+)$") or ""):gsub("%.kepub%.epub$", ""):gsub("%.%w+$", "")
    self:koy(TextBoxWidget:new{ text = ad, face = Font:getFace("cfont", 14), width = w - px(16), height = h - px(20), height_overflow_show_ellipsis = true, alignment = "center" }, x + px(8), y + px(10))
    self:yer(x, y, w, h, function() self:kitap(b.yol) end, true)
end
function Vitrin:hazirlat(eksik) -- kapağı daha çıkarılmamış kitaplar arkada hazırlanır, bitince ekran bir kez yenilenir
    if self.bekle then UIManager:unschedule(self.bekle); self.bekle = nil end
    local t = {}
    self.denendi = self.denendi or {}
    for _, yol in ipairs(eksik) do
        if not self.denendi[yol] then
            self.denendi[yol] = true
            t[#t + 1] = { filepath = yol, cover_specs = { max_cover_w = math.floor(self.dimen.w / 3), max_cover_h = math.floor(self.dimen.h / 3) } }
        end
    end
    if #t == 0 then return end
    local ok, B = pcall(require, "bookinfomanager")
    if not ok or not B.extractInBackground then return end
    local iyi, hata = pcall(B.extractInBackground, B, t)
    if not iyi then logger.warn("koleksiyon, kapak hazırlama:", hata); return end
    self.bekle = function()
        self.bekle = nil
        if self.kapandi then return end
        if B:isExtractingInBackground() then
            if B.collectSubprocesses then pcall(B.collectSubprocesses, B) end
        end
        if B:isExtractingInBackground() then
            self.bekle = self.bekle_yine
            UIManager:scheduleIn(1, self.bekle)
        else
            self:tazele()
        end
    end
    self.bekle_yine = self.bekle
    UIManager:scheduleIn(1, self.bekle)
end
function Vitrin:tazele()
    self:kur()
    UIManager:setDirty(self, "ui")
    local t = package.loaded["rm_temizle"] -- 2-a-temizle.lua: önceki kapakların izi silinsin
    if t then t(self, px(92), self.alt:getSize().h) end
end
function Vitrin:git(n)
    n = math.max(1, math.min(self.kac, n))
    if n ~= self.sayfa then self.sayfa = n; self:tazele() end
end
function Vitrin:ac(ad) self.coll:onShowColl(ad) end
function Vitrin:kitap(yol)
    require("apps/filemanager/filemanagerutil").openFile(self.coll.ui, yol, function() self:kapat() end)
end
function Vitrin:kac_satir() return SATIR end
function Vitrin:duzenle(ad)
    local bizim = package.loaded["rm_koleksiyon_duzen"] -- 2-koleksiyon-duzen.lua
    if bizim and bizim(self, ad) then return end
    local coll = self.coll
    coll._rm_duzenle = true
    coll:onShowCollList()
    local l = coll.coll_list
    if not l then return end
    local kapat = l.close_callback
    l.close_callback = function(...)
        kapat(...)
        if not coll.coll_list and not self.kapandi then self:oku(); self:tazele() end
    end
end
function Vitrin:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local d, k = self.dimen, px(KENAR)
    bb:paintRect(x, y, d.w, d.h, Blitbuffer.COLOR_WHITE)
    -- saat, ada, pil: ana sayfadakiyle aynı yerde
    pcall(function()
        if package.loaded["rm_ada"] then package.loaded["rm_ada"](bb, x, y, d.w) end
        local t = package.loaded["rm_durum_yazisi"] and package.loaded["rm_durum_yazisi"]() or ""
        local saat = t:match("^%d+:%d+")
        if not saat then return end
        local a = TextWidget:new{ text = saat, face = Font:getFace("cfont", 16), bold = true, padding = 0, fgcolor = package.loaded["rm_ton"] or KOYU }
        a:paintTo(bb, x + k, y + px(7)); a:free()
        local pil = package.loaded["rm_pil"]
        if pil then local p = pil(16); p:paintTo(bb, x + d.w - k - p:getSize().w, y + px(7))
            if package.loaded["rm_wifi"] then package.loaded["rm_wifi"].ciz(bb, x + d.w - k - p:getSize().w, y + px(7), p:getSize().h) end
            p:free() end
    end)
    for _, c in ipairs(self.cizgiler) do bb:paintRect(x + c[1], y + c[2], c[3], c[4], c[5] or SIYAH) end
    for _, p in ipairs(self.parca) do p.w:paintTo(bb, x + p.x, y + p.y) end
    local sus = package.loaded["rm_kapak_susle"] -- 2-remarkable.lua: ana sayfadaki koyuluk, yuvarlak köşe, ince çerçeve
    for _, c in ipairs(self.kapaklar) do
        if sus then pcall(sus, bb, Geom:new{ x = x + c.x, y = y + c.y, w = c.w_, h = c.h_ }, c.w == nil) else bb:paintBorder(x + c.x, y + c.y, c.w_, c.h_, 1, KOYU) end
    end
    if package.loaded["rm_kaydirma"] then package.loaded["rm_kaydirma"].ciz(self, bb, x, y) end
    self.alt:paintTo(bb, x, y + d.h - self.alt:getSize().h)
end
local function guvenle(f)
    local ok, hata = pcall(f)
    if not ok then logger.warn("koleksiyon:", hata) end
end
function Vitrin:onDokun(_, g)
    local p = g.pos
    if p.y >= self.dimen.h - self.alt:getSize().h then return false end
    local wf = p.y <= px(36) and package.loaded["rm_wifi"] -- 2-a-wifi.lua
    if wf then
        local sol, sag = wf.yer(self.dimen.w, px(KENAR))
        if sol and p.x >= sol and p.x < sag then wf.ac(self.coll.ui); return true end
    end
    if p.y <= px(36) then -- saat ve ada ışık penceresini, pil kendi penceresini açar
        UIManager:nextTick(function() guvenle(function()
            local kutu, P = package.loaded["rm_pil_kutusu"], package.loaded["rm_pencere"]
            if p.x > self.dimen.w - px(110) and kutu and P then kutu(self.coll.ui, P, px(32)) else self.coll.ui.menu:onShowMenu() end
        end) end)
        return true
    end
    for i = #self.yerler, 1, -1 do
        local r = self.yerler[i]
        if p.x >= r.x and p.x < r.x + r.w and p.y >= r.y and p.y < r.y + r.h then
            local isaret = package.loaded["rm_bas"] -- 2-a-dokunma.lua
            local birak = isaret and not r.kitap and isaret(r.x, r.y, r.w, r.h)
            guvenle(r.is)
            if birak then birak() end
            return true
        end
    end
    return true
end
function Vitrin:onTut(_, g)
    if g.pos.y > px(36) and g.pos.y < self.dimen.h - self.alt:getSize().h then 
        guvenle(function()
            local ad
            for _, r in ipairs(self.satir_yer or {}) do if g.pos.y >= r.y and g.pos.y < r.y + r.h then ad = r.ad end end
            self:duzenle(ad)
        end)
    end
    return true
end
function Vitrin:onKaydir(_, g)
    local d = g.direction
    if d == "south" and g.pos and g.pos.y <= px(92) then guvenle(function() self.coll.ui.menu:onShowMenu() end)
    elseif d == "north" or d == "west" then self:git(self.sayfa + 1)
    elseif d == "south" then self:git(self.sayfa - 1)
    elseif d == "east" then if self.sayfa > 1 then self:git(self.sayfa - 1) else self:kapat() end end
    return true
end
function Vitrin:handleEvent(e) -- alt sekmeler
    if e.handler == "onGesture" and self.alt and self.alt:handleEvent(e) then return true end
    if e.handler == "onGesture" and package.loaded["rm_kaydirma"] and e.args and e.args[1] then
        local ok, bizim = pcall(package.loaded["rm_kaydirma"].dokun, self, e.args[1])
        if not ok then logger.warn("koleksiyon, kaydırma çubuğu:", bizim) elseif bizim then return true end
    end
    return InputContainer.handleEvent(self, e)
end
function Vitrin:onShowingReader() self:kapat() end
function Vitrin:onClose() self:kapat(); return true end
function Vitrin:kapat() if not self.kapandi then UIManager:close(self, "ui") end end
function Vitrin:onCloseWidget()
    self.kapandi = true
    if self.bekle then UIManager:unschedule(self.bekle); self.bekle = nil end
    if self.coll._rm_vitrin == self then self.coll._rm_vitrin = nil end
    self:bosalt()
    self.alt:free()
end

package.loaded["rm_vitrin"] = Vitrin -- 2-yeni-kitap.lua
local onShowCollList = FileManagerCollection.onShowCollList
function FileManagerCollection:onShowCollList(secilen, ...)
    local duzenle = self._rm_duzenle
    self._rm_duzenle = nil
    if secilen == nil and not duzenle and self.ui and self.ui.file_chooser and package.loaded["rm_alt_cubuk"]
        and not (ReadCollection.coll_default and not self.booklist_menu) then
        local ok, hata = pcall(function()
            self.selected_collections = nil
            if self._rm_vitrin then self._rm_vitrin:oku(); self._rm_vitrin:tazele(); return end -- koleksiyonun içinden dönüş
            local v = Vitrin:new{ coll = self }
            self._rm_vitrin = v
            UIManager:show(v, "ui")
        end)
        if ok then return true end
        logger.warn("koleksiyon ekranı:", hata)
        self._rm_vitrin = nil
    end
    return onShowCollList(self, secilen, ...)
end
