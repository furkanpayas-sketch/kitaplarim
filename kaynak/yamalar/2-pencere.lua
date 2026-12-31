-- Kendi pencerelerimiz: üstten açılan ışık penceresi, alttan açılan okuma ve yazı pencereleri, bizim çizdiğimiz ayarlar sayfası.
-- KOReader'ın kendi üst menüsü, alt ayar çubuğu ve ışık penceresi hiçbir yerden açılmaz; içlerindeki bütün ayarlar "Bütün ayarlar"da durur.
-- Alttaki pencerelerin içeriği 2-okuma-cubugu.lua'dadır. Kapatmak için bu dosyayı silin; KOReader'ın pencereleri geri gelir.
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Event = require("ui/event")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local TouchMenu = require("ui/widget/touchmenu")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local function getMenuText(o) -- KOReader'ın alt liste işareti (küçük üçgen) eklenmez: sağda zaten ok var
    if o.text_func then return o.text_func() end
    return o.text
end
local logger = require("logger")
local Screen = Device.screen
local function px(n) return Screen:scaleBySize(n) end

local SIYAH, BEYAZ = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
local ACIK = Blitbuffer.COLOR_GRAY_E or Blitbuffer.COLOR_LIGHT_GRAY -- düğmelerin zemini
local CIZGI = Blitbuffer.COLOR_LIGHT_GRAY or Blitbuffer.COLOR_GRAY
local KOYU = Blitbuffer.COLOR_GRAY_4 or SIYAH
local SOLUK = Blitbuffer.COLOR_DARK_GRAY
local KENAR, KOSE = 22, 16 -- pencerenin yan boşluğu ve köşe yuvarlağı

-- Soru ve bilgi pencereleri de yuvarlak köşeli olsun
Size.radius.window, Size.radius.button = px(14), px(12)

local P = {}
package.loaded["rm_pencere"] = P

local function yazi(t, boy, renk, en, kalin)
    return TextWidget:new{ text = t or "", face = Font:getFace("cfont", boy), fgcolor = renk or SIYAH, max_width = en, bold = kalin, padding = 0 }
end
local function cagir(ad, is, ...)
    local ok, hata = pcall(is, ...)
    if not ok then logger.warn("pencere,", ad, hata) end
    return ok
end

local function bas(...) -- 2-a-dokunma.lua: dokunulan yer bir an siyaha döner
    local f = package.loaded["rm_bas"]
    return f and f(...) or function() end
end

-- 1) Parçalar ------------------------------------------------------------------
-- Düğme: simge üstte yazı altta ya da yalnız yazı. tur: "zemin" (gri), "cerceve", "bos"
local Dugme = InputContainer:extend{ tur = "zemin", boy = 16 }
function Dugme:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    self.ges_events = { Bas = { GestureRange:new{ ges = "tap", range = self.dimen } }, Tut = self.tut and { GestureRange:new{ ges = "hold", range = self.dimen } } or nil }
end
function Dugme:getSize() return self.dimen end
function Dugme:onTut() cagir(self.text or "düğme", self.tut); return true end
function Dugme:onBas()
    local d = self.dimen
    local birak = bas(d.x, d.y, d.w, d.h)
    cagir(self.text or "düğme", self.callback)
    birak()
    return true
end
function Dugme:paintTo(bb, x, y)
    local d, k = self.dimen, px(12)
    d.x, d.y = x, y
    local secili = self.secili and self.secili()
    if self.al then self.text, self.yuz = self.al() end -- yazısı değişen düğme
    local renk = SIYAH
    if self.tur == "secenek" then
        if secili then bb:paintRoundedRect(x, y, d.w, d.h, SIYAH, k); renk = BEYAZ end
    elseif self.tur == "zemin" then
        bb:paintRoundedRect(x, y, d.w, d.h, secili and SIYAH or ACIK, k)
        if secili then
            local c = px(2)
            bb:paintRoundedRect(x + c, y + c, d.w - 2 * c, d.h - 2 * c, BEYAZ, k - c)
        end
    elseif self.tur == "dolu" then
        bb:paintRoundedRect(x, y, d.w, d.h, SIYAH, k); renk = BEYAZ
    elseif self.tur == "cerceve" then
        local c = math.max(1, px(1))
        bb:paintRoundedRect(x, y, d.w, d.h, SIYAH, k)
        bb:paintRoundedRect(x + c, y + c, d.w - 2 * c, d.h - 2 * c, BEYAZ, k - c)
    end
    local anahtar = tostring(renk) .. tostring(secili) .. (self.al and self.text or "")
    if self._anahtar ~= anahtar then
        self:free()
        self._anahtar = anahtar
        self._yazi = yazi(self.text, self.boy, renk, d.w - px(6), self.kalin or secili and self.tur == "zemin")
        local yuz = self.yuz and Font:getFace(self.yuz, self.boy) -- kendi yazı tipiyle yazılan seçenek
        if yuz then
            self._yazi:free()
            self._yazi = TextWidget:new{ text = self.text, face = yuz, fgcolor = renk, max_width = d.w - px(6), padding = 0 }
        end
        if self.icon then self._simge = IconWidget:new{ icon = self.icon, width = px(28), height = px(28), alpha = true } end
    end
    local t = self._yazi:getSize()
    local h = t.h + (self._simge and px(28) + px(3) or 0)
    local yy = y + math.floor((d.h - h) / 2)
    if self._simge then
        self._simge:paintTo(bb, x + math.floor((d.w - px(28)) / 2), yy)
        yy = yy + px(28) + px(3)
    end
    self._yazi:paintTo(bb, x + math.floor((d.w - t.w) / 2), yy)
end
function Dugme:free()
    if self._yazi then self._yazi:free() end
    if self._simge then self._simge:free() end
    self._yazi, self._simge, self._anahtar = nil, nil, nil
end

-- Yan yana düğmeler: { { icon=, text=, callback=, secili= }, ... }
function P.dugmeler(l, en, o)
    o = o or {}
    local ara = o.ara or px(9)
    local grup, kalan = HorizontalGroup:new{ align = "center" }, en - ara * (#l - 1)
    for i, x in ipairs(l) do
        if i > 1 and ara > 0 then table.insert(grup, HorizontalSpan:new{ width = ara }) end
        local w = math.floor(kalan * i / #l) - math.floor(kalan * (i - 1) / #l)
        table.insert(grup, Dugme:new{ icon = x.icon, text = x.text, callback = x.callback, tut = x.tut, secili = x.secili, width = w,
            yuz = x.yuz, al = x.al, height = o.height or px(x.icon and 74 or 46), tur = x.tur or o.tur or (x.icon and "zemin" or "cerceve"), boy = x.boy or o.boy or (x.icon and 15 or 17) })
    end
    return grup
end

-- Solda adı, sağda seçenekleri olan satır; seçili olan siyah
local Zemin = Widget:extend{}
function Zemin:getSize() return self.icerik:getSize() end
function Zemin:paintTo(bb, x, y)
    local s = self:getSize()
    bb:paintRoundedRect(x, y, s.w, s.h, ACIK, px(12))
    self.icerik:paintTo(bb, x, y)
end
function Zemin:handleEvent(e) return self.icerik:handleEvent(e) end
function Zemin:free() self.icerik:free() end
function P.zemin(w) return Zemin:new{ icerik = w } end
local Sol = Widget:extend{} -- yazıyı verilen genişlikte sola yaslar
function Sol:getSize() return Geom:new{ w = self.width, h = self.w:getSize().h } end
function Sol:paintTo(bb, x, y) self.w:paintTo(bb, x, y) end
function Sol:free() self.w:free() end
function P.secim(ad, l, en)
    local sol = math.floor(en * 0.3)
    return HorizontalGroup:new{ align = "center",
        Sol:new{ width = sol, w = yazi(ad, 17, SIYAH, sol - px(8)) },
        Zemin:new{ icerik = P.dugmeler(l, en - sol, { ara = 0, tur = "secenek", height = px(42), boy = 16 }) } }
end

-- Kaydırma çubuğu: simge + ad + değer ya da iki yanında küçük ve büyük A
local Kaydirac = Widget:extend{ oran = 0, kaydirac = true }
function Kaydirac:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = px(self.harf and 66 or 62) }
end
function Kaydirac:getSize() return self.dimen end
function Kaydirac:sinir() -- çizginin başı ve boyu
    local yan = self.icon and px(44) or self.harf and px(34) or px(12)
    local sag = self.harf and px(34) or px(12)
    return yan, self.width - yan - sag
end
function Kaydirac:kademe(x) -- iki uçtaki A'ya dokununca bir kademe küçülür, büyür
    if not (self.harf and self.adet) then return false end
    local bas, boy = self:sinir()
    x = x - self.dimen.x
    local yon = x < bas - px(9) and -1 or x > bas + boy + px(9) and 1
    if not yon then return false end
    self.oran = math.max(0, math.min(1, (math.floor(self.oran * self.adet + 0.5) + yon) / self.adet))
    if self.degisti then cagir("kademe", self.degisti, self.oran, true) end
    return true
end
function Kaydirac:tasi(x, bitti)
    local bas, boy = self:sinir()
    self.oran = math.max(0, math.min(1, (x - self.dimen.x - bas) / boy))
    if self.adim then self.oran = self.adim(self.oran) end
    if not bitti and self.son and math.abs(self.oran - self.son) < 0.01 then return end -- ışık her kıpırtıda ayarlanmasın
    self.son = not bitti and self.oran or nil
    if self.degisti then cagir("kaydırma", self.degisti, self.oran, bitti) end
end
function Kaydirac:paintTo(bb, x, y)
    local d = self.dimen
    d.x, d.y = x, y
    local bas, boy = self:sinir()
    local cy = y + d.h - px(self.harf and 23 or 17)
    local kalin, r = px(4), px(11)
    if self.adet then -- kademe çizgileri
        for i = 0, self.adet do
            bb:paintRect(x + bas + math.floor(boy * i / self.adet) - (i == self.adet and 1 or 0), cy - px(6), math.max(1, px(1)), px(12), CIZGI)
        end
    end
    bb:paintRoundedRect(x + bas, cy - math.floor(kalin / 2), boy, kalin, CIZGI, math.floor(kalin / 2))
    local dolu = math.floor(boy * self.oran + 0.5)
    if dolu > kalin then bb:paintRoundedRect(x + bas, cy - math.floor(kalin / 2), dolu, kalin, SIYAH, math.floor(kalin / 2)) end
    bb:paintRoundedRect(x + bas + dolu - r, cy - r, 2 * r, 2 * r, SIYAH, r)
    local ic = r - px(2)
    bb:paintRoundedRect(x + bas + dolu - ic, cy - ic, 2 * ic, 2 * ic, BEYAZ, ic)
    local function yaz(w, xx, yy) w:paintTo(bb, xx, yy); w:free() end
    if self.harf then
        local a, b = yazi("A", 16), yazi("A", 28)
        yaz(a, x, cy - math.floor(a:getSize().h / 2))
        yaz(b, x + d.w - b:getSize().w, cy - math.floor(b:getSize().h / 2))
        if self.sag then -- o anki boy, topun üstünde
            local s = yazi(self.sag(self.oran), 17, SIYAH, nil, true)
            local w = s:getSize().w
            yaz(s, math.max(x, math.min(x + d.w - w, x + bas + dolu - math.floor(w / 2))), y)
        end
        return
    end
    if self.icon then
        local s = IconWidget:new{ icon = self.icon, width = px(28), height = px(28), alpha = true }
        yaz(s, x, y + math.floor((d.h - px(28)) / 2))
    end
    if self.orta then -- yazı çubuğun üstünde, ortada
        local s = yazi(self.orta(self.oran), 19, SIYAH)
        yaz(s, x + math.floor((d.w - s:getSize().w) / 2), y - px(3))
        return
    end
    local sag = yazi(self.sag and self.sag(self.oran) or "", 16, KOYU)
    yaz(yazi(self.sol and self.sol(self.oran) or self.text, 16, SIYAH, boy - sag:getSize().w - px(10)), x + (self.icon and bas or 0), y + px(2))
    yaz(sag, x + d.w - (self.icon and px(12) or 0) - sag:getSize().w, y + px(2))
end
function P.kaydirac(o) return Kaydirac:new(o) end

-- Liste satırı: solda ad, sağda küçük yazı; seçili olan kalın
local Secmeli = InputContainer:extend{}
function Secmeli:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    self.ges_events = { Bas = { GestureRange:new{ ges = "tap", range = self.dimen } } }
end
function Secmeli:getSize() return self.dimen end
function Secmeli:onBas()
    local d = self.dimen
    local birak = bas(d.x - px(8), d.y, d.w + px(16), d.h - 1)
    cagir(self.text, self.callback)
    birak()
    return true
end
function Secmeli:paintTo(bb, x, y)
    local d = self.dimen
    d.x, d.y = x, y
    local b = yazi(self.sag or "", 15, KOYU)
    local secili = self.secili
    if type(secili) == "function" then secili = secili() end
    if self.isaretli and secili then b:free(); b = yazi("✓", 19, SIYAH) end
    local yuz = self.yuz and Font:getFace(self.yuz, 21)
    local a = yuz and TextWidget:new{ text = self.text, face = yuz, fgcolor = SIYAH, max_width = d.w - b:getSize().w - px(12), padding = 0 }
        or yazi(self.text, 19, SIYAH, d.w - b:getSize().w - px(12), secili)
    a:paintTo(bb, x, y + math.floor((d.h - a:getSize().h) / 2))
    b:paintTo(bb, x + d.w - b:getSize().w, y + math.floor((d.h - b:getSize().h) / 2))
    a:free(); b:free()
    if not self.son then bb:paintRect(x, y + d.h - 1, d.w, 1, CIZGI) end
end
function P.satir(o) return Secmeli:new(o) end

local Bosluk = function(n) return VerticalSpan:new{ width = px(n) } end
P.bosluk, P.yazi, P.px = Bosluk, yazi, px

-- Başlık ve altında küçük yazı; geri = önceki pencereye dönen ok
local Baslik = InputContainer:extend{}
function Baslik:init()
    local gen = self.width - (self.geri and px(34) or 0)
    self.a = yazi(self.text, 21, self.renk or SIYAH, gen, true)
    self.b = self.alt and self.alt ~= "" and yazi(self.alt, 15, KOYU, gen)
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.a:getSize().h + (self.b and self.b:getSize().h or 0) }
    self.ges_events = { Geri = { GestureRange:new{ ges = "tap", range = self.dimen } } }
end
function Baslik:getSize() return self.dimen end
function Baslik:onGeri()
    if self.geri then
        local d, h = self.dimen, self.a:getSize().h
        local birak = bas(d.x - px(10), d.y - px(5), px(30) + self.a:getSize().w + px(22), h + px(10))
        cagir("geri", self.geri)
        birak()
        return true
    end
    if self.dokun then self.dokun(); return true end
end
function Baslik:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    if self.geri then
        local s = IconWidget:new{ icon = "rm.geri", width = px(26), height = px(26), alpha = true }
        s:paintTo(bb, x - px(4), y + math.floor((self.a:getSize().h - px(26)) / 2)); s:free()
        x = x + px(30)
    end
    self.a:paintTo(bb, x, y)
    if self.b then self.b:paintTo(bb, x, y + self.a:getSize().h) end
    if self.sag and self.sag ~= "" then
        local pil = package.loaded["rm_pil"] -- 2-a-pil.lua
        local s = pil and pil(18) or yazi(self.sag, 18, self.renk or SIYAH)
        s:paintTo(bb, self.dimen.x + self.width - s:getSize().w, y + math.floor((self.a:getSize().h - s:getSize().h) / 2)); s:free()
    end
end
function Baslik:free() self.a:free(); if self.b then self.b:free() end end
function P.baslik(t, alt, en, geri) return Baslik:new{ text = t, alt = alt, width = en, geri = geri } end

-- Uzun liste: satırlar parmakla yukarı aşağı kayar, sağda ana sayfadaki çubuk (2-remarkable.lua, rm_kaydirma). Ok düğmesi yoktur.
-- o: say (kaç satır), bir (bir sayfada kaç), boy (satır boyu), sayfa, satir(i, en, son) -> P.satir, degisti(sayfa)
local Liste = InputContainer:extend{ rm_liste = true }
-- kay: "harfe git" ile istenen satır sayfanın tam başına gelsin diye sayfaların kaydırıldığı satır sayısı; ilk sayfada hep 0
function Liste:basla(i) -- i. satırı en üste alır
    i = math.max(1, math.min(i, self.say))
    self.kay = (1 - i) % self.bir
    self.page_num = math.max(1, math.ceil((self.say + self.kay) / self.bir))
    self.page = math.floor((i - 1 + self.kay) / self.bir) + 1
end
function Liste:ilk_satir() return math.max(1, (self.page - 1) * self.bir + 1 - (self.kay or 0)) end
function Liste:git(i)
    self:basla(i)
    if self.degisti then self.degisti(self.page) end
    self:diz()
    UIManager:setDirty(self.pencere, "ui", self.dimen)
end
function Liste:init()
    self.page_num = math.max(1, math.ceil(self.say / self.bir))
    self.page = math.max(1, math.min(self.sayfa or 1, self.page_num))
    if self.ilk and self.say > self.bir then self:basla(self.ilk) end
    local kac = self.page_num > 1 and self.bir or self.say
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width + px(KENAR), h = kac * px(self.boy) } -- çubuk ana sayfadaki gibi kenara yakın
    self.inner_dimen = self.dimen
    self:diz()
end
function Liste:diz()
    local g = VerticalGroup:new{ align = "left" }
    local en = self.page_num > 1 and self.dimen.w - px(38) or self.width
    local son = math.min(self.say, self.page * self.bir - (self.kay or 0))
    for i = self:ilk_satir(), son do table.insert(g, self.satir(i, en, i == son)) end
    self[1] = g
end
function Liste:getSize() return Geom:new{ w = self.width, h = self.dimen.h } end
function Liste:rm_cubuk_arasi() return px(4), self.dimen.h - px(4) end
function Liste:onGotoPage(n)
    n = math.max(1, math.min(n, self.page_num))
    if n == self.page then return end
    self.page = n
    if n == 1 and (self.kay or 0) > 0 then self.kay, self.page_num = 0, math.max(1, math.ceil(self.say / self.bir)) end
    if self.degisti then self.degisti(n) end
    self:diz()
    UIManager:setDirty(self.pencere, "ui", self.dimen)
end
function Liste:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    self[1]:paintTo(bb, x, y)
    local c = package.loaded["rm_kaydirma"]
    if c then c.ciz(self, bb, x, y) end
end
function Liste:hareket(g) -- pencereden gelir; true: iş görüldü
    if self.page_num < 2 then return end
    local c = package.loaded["rm_kaydirma"]
    if c and c.dokun(self, g) then return true end
    if g.ges ~= "swipe" or not g.pos or g.pos.y < self.dimen.y or g.pos.y >= self.dimen.y + self.dimen.h then return end
    local ileri = g.direction == "north" or g.direction == "west"
    if not ileri and g.direction ~= "south" and g.direction ~= "east" then return end
    if g.direction == "south" and self.page == 1 then return end -- ilk sayfada aşağı çekince pencere kapanır
    self:onGotoPage(self.page + (ileri and 1 or -1))
    return true
end
function P.liste(o) return Liste:new(o) end

-- 2) Pencere: ekranın üstüne ya da altına yaslı --------------------------------------
-- Dışına dokununca ya da geldiği yere doğru itince kapanır.
local Pencere = InputContainer:extend{ yer = "alt" }
-- Kitaplıkta pencerenin kenarı kapakları ortadan kesmesin: boyu, arkadaki kapak sırasının bittiği yere kadar uzar
local function hizala(h, yer)
    local f = package.loaded["rm_satirlar"] -- 2-remarkable.lua: sıraların bittiği yükseklikler, küçükten büyüğe
    local ok, l = pcall(function() return f and f() end)
    if not ok then logger.warn("pencere, hizalama:", l) end
    if not ok or not l then return h end
    local H = Screen:getHeight()
    if yer == "ust" then
        for _, y in ipairs(l) do if y >= h then return math.min(y, H) end end
        return h
    end
    local en
    for _, y in ipairs(l) do if y <= H - h then en = y end end
    return en and H - en or h
end
P.en = function() return Screen:getWidth() - 2 * px(KENAR) end
function Pencere:kur(icerik) -- icerik: VerticalGroup'a dizilecek parçalar
    local g = VerticalGroup:new{ align = "left" }
    for _, w in ipairs(icerik) do if w then table.insert(g, w) end end
    self[1] = g
    self.kaydiraclar, self.liste, self.rm_dikey = {}, nil, nil
    for _, w in ipairs(g) do -- rm_dikey: sağ kenar çubuğundur, ışık sıcaklığının değil (2-kenar-isik.lua)
        if w.rm_liste then w.pencere, self.liste, self.rm_dikey = self, w, w.page_num > 1 or nil end
    end
    local function topla(t)
        for _, w in ipairs(t) do
            if w.kaydirac then table.insert(self.kaydiraclar, w) elseif w.kaydiracli then topla(w) end
        end
    end
    topla(g)
    local h = g:getSize().h + px(self.yer == "alt" and 24 + 16 or 10 + 24)
    if self.ui and not self.ui.document then h = hizala(h, self.yer) end
    self.dimen = Geom:new{ x = 0, y = self.yer == "alt" and Screen:getHeight() - h or 0, w = Screen:getWidth(), h = h }
    return self
end
function Pencere:getSize() return self.dimen end
local function zemin_ciz(bb, d, alt, kapanmaz) -- kapanmaz: dokunarak kapatılamayan pencerede tutma çizgisi de çizilmez
    local r, c = px(KOSE), math.max(2, px(1.2))
    -- ekranın kenarına değen köşeler düz, öbür ikisi yuvarlak
    bb:paintRoundedRect(0, d.y, d.w, d.h, SIYAH, r)
    bb:paintRoundedRect(0, d.y + (alt and c or 0), d.w, d.h - c, BEYAZ, r)
    bb:paintRect(0, alt and d.y + d.h - r or 0, d.w, r, BEYAZ)
    if kapanmaz then return end
    local tw = px(42)
    bb:paintRoundedRect(math.floor((d.w - tw) / 2), alt and d.y + px(10) or d.h - px(13), tw, px(3), SOLUK, math.floor(px(3) / 2))
end
-- Tutma çizgisinin boş şeridi: dokununca pencere kapanır. bos: içeriğin bittiği yer, altı boşsa şerit oraya doğru biraz genişler
local function tutamakta(p, d, alt, bos)
    if not p or not d or p.x < d.x or p.x >= d.x + d.w then return false end
    if alt then return p.y >= d.y and p.y < d.y + px(24) end
    local ust = d.y + d.h - px(24)
    if bos and bos < ust then ust = math.max(bos, d.y + d.h - px(56)) end
    return p.y >= ust and p.y < d.y + d.h
end
-- KOReader'ın kendi penceresine giydirilen gövde: hep kendi yerine (yer) çizilir (2-sozluk-pencere.lua, 2-dipnot.lua)
local Govde = InputContainer:extend{ altta = true }
function Govde:init() self.dimen = self.yer end
function Govde:getSize() return self.yer end
function Govde:paintTo(bb)
    zemin_ciz(bb, self.yer, self.altta)
    self[1]:paintTo(bb, px(KENAR), self.yer.y + px(self.altta and 24 or 14))
end
P.govde = function(o) return Govde:new(o) end
function Pencere:paintTo(bb)
    local d, alt = self.dimen, self.yer == "alt"
    zemin_ciz(bb, d, alt, self.kapanmaz)
    self[1]:paintTo(bb, px(KENAR), d.y + (alt and px(24) or px(10)))
end
function Pencere:ac() UIManager:show(self, "ui", self.dimen) end
function Pencere:kapat()
    if self.kapandi then return end
    self.kapandi = true
    UIManager:close(self, "ui", self.dimen)
    if self.kapaninca and not self.donuyor then self.kapaninca() end -- nasıl kapanırsa kapansın: düğme, tutma çizgisi, dışına dokunma
end
function Pencere:yenile() UIManager:setDirty(self, "ui", self.dimen) end
function Pencere:kaydirac_bul(p)
    if not p then return end
    for _, k in ipairs(self.kaydiraclar or {}) do
        local d = k.dimen
        if p.x >= d.x and p.x < d.x + d.w and p.y >= d.y and p.y < d.y + d.h then return k end
    end
end
-- Parmak çekilirken yalnız çubuk çizilir, bütün pencere değil; ışık saniyede en çok 20, çizim 10 kez yenilenir.
-- Aradaki kıpırtılar birikmez: her adımda parmağın o anki yeri kullanılır.
function Pencere:cubuk_ciz(k)
    local d = k.dimen
    local yer = Geom:new{ x = d.x, y = d.y - px(3), w = d.w, h = d.h + px(3) }
    local y, ustte = UIManager._window_stack or {}, false
    for i = #y, 1, -1 do
        local w = y[i].widget
        if w == self then ustte = true; break end
        local e = w and w.dimen
        if not e or e.y < yer.y + yer.h and e.y + e.h > yer.y then break end -- çubuğun üstünde başka pencere var
    end
    if not ustte or not UIManager.widgetRepaint then return UIManager:setDirty(self, "fast", d) end
    Screen.bb:paintRect(yer.x, yer.y, yer.w, yer.h, BEYAZ)
    UIManager:widgetRepaint(k, d.x, d.y)
    UIManager:setDirty(nil, "fast", yer)
end
function Pencere:cek(k, x)
    self.son_x, k.hedef = x, x
    if self.tik then return end
    local say = 0
    self.tik = function()
        local t = self.tutulan
        if self.kapandi or not t or not (t.hedef or t.cizilecek) then self.tik = nil; return end
        if t.hedef then
            local h = t.hedef
            t.hedef, t.cizilecek = nil, true
            t:tasi(h, false)
        end
        if say % 2 == 0 then t.cizilecek = nil; self:cubuk_ciz(t) end
        say = say + 1
        UIManager:scheduleIn(0.05, self.tik)
    end
    self.tik()
end
function Pencere:birak(k, x)
    if self.tik then UIManager:unschedule(self.tik); self.tik = nil end
    k.hedef, k.cizilecek, self.tutulan = nil, nil, nil
    x = x or self.son_x
    self.son_x = nil
    if x then k:tasi(x, true) end
    UIManager:setDirty(self, "ui", k.dimen)
end
function Pencere:handleEvent(olay)
    local g = olay.handler == "onGesture" and olay.args and olay.args[1]
    if not g then
        if olay.handler == "onSetRotationMode" or olay.handler == "onSetDimensions" then
            if self.donunce and not self.kapandi then -- süren iş varsa pencere yeni yönde yeniden açılır
                self.donuyor = true
                UIManager:scheduleIn(0.3, self.donunce)
            end
            self:kapat()
        end
        return InputContainer.handleEvent(self, olay)
    end
    local ic = g.pos and g.pos.y >= self.dimen.y and g.pos.y < self.dimen.y + self.dimen.h
    if self.liste then
        local ok, bizim = pcall(self.liste.hareket, self.liste, g)
        if not ok then logger.warn("pencere, liste:", bizim) elseif bizim then return true end
    end
    if g.ges == "touch" then return true end
    -- kaydırma çubuğu: parmak çubuğun üstünde basıldıysa bırakana kadar onundur
    local k = self.tutulan
    if g.ges == "hold" and not k then -- parmak önce bekleyip sonra çekilirse de çubuk onu izlesin
        k = self:kaydirac_bul(g.pos)
        if k then self.tutulan = k; return true end
    elseif g.ges == "tap" then
        local a = self:kaydirac_bul(g.pos)
        if a and a:kademe(g.pos.x) then
            UIManager:setDirty(self, "ui", a.dimen)
            return true
        end
    end
    if not k and (g.ges == "pan" or g.ges == "swipe" or g.ges == "tap") then k = self:kaydirac_bul(g.ges == "pan" and g.start_pos or g.ges ~= "pan" and g.pos) end
    if k then
        if g.ges == "pan" or g.ges == "hold_pan" then
            self.tutulan = k
            if g.pos then self:cek(k, g.pos.x) end
        else -- parmak kalktı. İleri geri çekilince KOReader "multiswipe" der, yeri parmağın başladığı yerdir: son yer kullanılır
            local yer = g.ges == "swipe" and g.end_pos or (g.ges == "tap" or g.ges == "pan_release" or g.ges == "hold_release") and g.pos
            self:birak(k, yer and yer.x)
        end
        return true
    end
    if g.ges == "tap" or g.ges == "hold" then
        if g.ges == "tap" and tutamakta(g.pos, self.dimen, self.yer == "alt", self.dimen.y + px(10) + self[1]:getSize().h) then
            self:kapat()
        elseif ic then
            InputContainer.handleEvent(self, olay)
        elseif g.ges == "tap" then
            self:kapat()
        end
        return true
    end
    if g.ges == "swipe" then
        local kapanis = self.yer == "alt" and "south" or "north"
        if g.direction == kapanis then
            self:kapat()
        elseif not ic then -- okurken pencere açıkken de sayfa çevrilebilsin
            self:kapat()
            if self.ui and self.ui.document then return self.ui:handleEvent(olay) end
        end
    end
    return true
end
function P.pencere(o) return Pencere:new(o) end

-- Yön seçimi: dört yön yan yana, dokununca doğrudan o yöne döner. Simgedeki çizgi "kobo" yazısının durduğu kenar.
-- 1 = cihaz saat yönünde (sağa) yatık, kobo yazısı solda; 3 = sola yatık, yazı sağda (dokunma çevirisi ve fotoğrafla doğrulandı)
local YON = { { "rm.yon-dik", "Dik", 0 }, { "rm.yon-sol", "Sola yatır", 3 }, { "rm.yon-sag", "Sağa yatır", 1 }, { "rm.yon-ters", "Ters", 2 } }
local function dondur(ui, mod)
    if mod == Screen:getRotationMode() then return end
    local y = UIManager._window_stack
    local ust = y[#y] and y[#y].widget
    if ust and ust._recreate_func and ust.onSetRotationMode then
        ust:onSetRotationMode(mod) -- koleksiyonun içi, son okunanlar: KOReader kapatıp yeniden kurar
    else
        ui:handleEvent(Event:new("SetRotationMode", mod))
    end
    for _, w in ipairs(UIManager._window_stack) do
        if w.widget.rm_dondu then cagir("döndürme", function() w.widget:rm_dondu() end) end
    end
end
-- Ekran nasıl dönerse dönsün, açık kalan sayfalar yeni ölçüyle yeniden kurulur; yazı penceresinde yazılan kaybolmaz.
do
    local function duzelt(w, oran)
        local W, H = Screen:getWidth(), Screen:getHeight()
        if w.reinit and w._input_widget and w.getInputText then -- klavyeli pencere
            if w.width then w.width = math.floor(w.width * oran) end
            if w.text_width then w.text_width = math.floor(w.text_width * oran) end
            w:reinit()
            if w._added_widgets then -- "büyük küçük harf" gibi kutucuklar da yeni ene uysun
                local function daralt(x)
                    if type(x) ~= "table" then return end
                    if x.dimen and x.dimen.w then x.dimen.w = math.floor(x.dimen.w * oran) end
                    for _, y in ipairs(x) do daralt(y) end
                end
                for _, kap in ipairs(w._added_widgets) do
                    local ic = kap[1]
                    if ic and ic.initCheckButton then ic:initCheckButton(ic.checked) else daralt(ic) end
                    kap.dimen.w = w.width
                    if ic then kap.dimen.h = ic:getSize().h end
                end
                w:reinit()
            end
            return
        end
        if w._recreate_func then return end
        local ui = package.loaded["apps/reader/readerui"]
        ui = ui and ui.instance
        local ic = ui and ui.toc and ui.toc.toc_menu
        if ic and w[1] == ic then -- İçindekiler
            ic.close_callback()
            ui.toc:onShowToc()
            return
        end
        if not (w.covers_fullscreen and w.dimen) or w.dimen.w == W and w.dimen.h == H then return end
        if w.rm_dondu then w:rm_dondu()
        elseif w.name == "rm_onizleme" then w:kapat() -- küçük sayfalar eski yöne göre çizilmişti
        elseif w.onSetRotationMode and w.kapat then w:kapat()
        elseif w.kur and w.bosalt and w.saat_yeri then -- 2-listeler.lua: Ekran
            w.dimen.w, w.dimen.h = W, H
            w:kur()
            if w.kac and w.sayfa and w.sayfa > w.kac then w.sayfa = w.kac; w:kur() end
            UIManager:setDirty(w, "ui")
        end
    end
    local son, bekliyor
    local yon_koy = Screen.setRotationMode
    if yon_koy then
        function Screen:setRotationMode(...)
            if not bekliyor then
                bekliyor, son = true, self:getWidth()
                UIManager:nextTick(function()
                    bekliyor = false
                    local W = Screen:getWidth()
                    if W == son then return end
                    local l, kok = {}, {}
                    for _, ad in ipairs{ "apps/filemanager/filemanager", "apps/reader/readerui" } do
                        local m = package.loaded[ad]
                        if m and m.instance then kok[m.instance] = true end
                    end
                    for _, x in ipairs(UIManager._window_stack) do if not kok[x.widget] then l[#l + 1] = x.widget end end
                    for _, w in ipairs(l) do cagir("ekran döndü", function() duzelt(w, W / son) end) end
                end)
            end
            return yon_koy(self, ...)
        end
    end
end
local function yon_penceresi(ui, menu)
    local en, p, l = P.en(), Pencere:new{ yer = "ust", ui = ui, name = "rm_yon" }, {}
    for i, x in ipairs(YON) do
        l[i] = { icon = x[1], text = x[2], secili = function() return Screen:getRotationMode() == x[3] end, callback = function()
            p:kapat()
            UIManager:scheduleIn(0.1, function() cagir("döndürme", function()
                local okur = package.loaded["apps/reader/readerui"] -- arada kitap açılmış ya da kapanmış olabilir: o an ekranda olan döner
                local ev = package.loaded["apps/filemanager/filemanager"]
                local u = okur and okur.instance or ev and ev.instance
                if u then dondur(u, x[3]) end
            end) end)
        end }
    end
    p:kur({ P.baslik("Hangi yöne dönsün?", nil, en, function() p:kapat(); menu:onShowMenu() end), Bosluk(12), P.dugmeler(l, en) }):ac()
end

-- 3) Üstten açılan pencere: ışık, sıcaklık, internet, gece, döndür, uyut --------------
local menu_ac = {} -- menü nesnesi -> KOReader'ın kendi açma işlevi (artık bizim ayarlar sayfasını açar)
local function ust_pencere(ui, menu)
    local en, icerik, pencere = P.en(), {}, Pencere:new{ yer = "ust", ui = ui, name = "rm_ust_pencere" }
    local function kapatip(is, bekle)
        return function()
            pencere:kapat()
            UIManager:scheduleIn(bekle or 0.1, function() cagir("üst pencere", is) end)
        end
    end
    local durum = package.loaded["rm_durum_yazisi"]
    local tamam, t = pcall(function() return durum and durum() or os.date("%H:%M") end)
    local bilgi = package.loaded["rm_bilgi_ac"] -- 2-bilgi.lua: pil ve hafıza, yalnız kitaplıkta
    if ui.document then bilgi = nil end
    if not tamam or t == "" then t = os.date("%H:%M") end
    local saat, sarj = t:match("^(%d+:%d+)%s*(.*)$") -- saat solda, şarj sağda
    table.insert(icerik, Baslik:new{ text = saat or t, renk = package.loaded["rm_ton"], sag = sarj, width = en, dokun = bilgi and kapatip(function() bilgi(ui) end) })
    table.insert(icerik, Bosluk(8))
    local pd = Device:getPowerDevice()
    local yan = Screen:getWidth() > Screen:getHeight() and Device:hasFrontlight() and Device:hasNaturalLight() -- yan ekranda ışık ve sıcaklık yan yana
    local isik
    local ken = yan and math.floor((en - px(28)) / 2) or en
    if Device:hasFrontlight() then
        local alt, ust = pd.fl_min, pd.fl_max
        isik = Kaydirac:new{ icon = "rm.gunes", text = "Işık", width = ken,
            oran = ust > alt and (pd:frontlightIntensity() - alt) / (ust - alt) or 0,
            sag = function(o) return o == 0 and "Kapalı" or "%" .. math.floor(o * 100 + 0.5) end,
            degisti = function(o, bitti)
                local n = math.floor(alt + o * (ust - alt) + 0.5)
                -- sıfırda ışık ağır ağır söner; parmak daha kalkmadıysa en kısık düzeyde bekle, geri çekince takılmasın
                if n > alt then pd:setIntensity(n) elseif bitti then pd:turnOffFrontlight() else pd:setIntensity(math.min(alt + 1, ust)) end
                if bitti then pd:updateResumeFrontlightState() end
            end }
        if not yan then
            table.insert(icerik, isik)
            table.insert(icerik, Bosluk(8))
        end
    end
    if Device:hasNaturalLight() then
        local isi = Kaydirac:new{ icon = "rm.isi", text = "Işık sıcaklığı", width = ken, oran = (pd:frontlightWarmth() or 0) / 100,
            sag = function(o) return "%" .. math.floor(o * 100 + 0.5) end,
            degisti = function(o, bitti)
                pd:setWarmth(math.floor(o * 100 + 0.5))
                if bitti and package.loaded["rm_aksam"] then package.loaded["rm_aksam"].ogren(o * 100) end
            end }
        table.insert(icerik, yan and HorizontalGroup:new{ kaydiracli = true, isik, HorizontalSpan:new{ width = en - 2 * ken }, isi } or isi)
        local aksam = package.loaded["rm_aksam"] -- 2-aksam-isigi.lua
        if aksam then
            table.insert(icerik, Secmeli:new{ text = "Akşam kendiliğinden sararsın", sag = aksam.durum() or "", width = en, height = px(38), son = true,
                callback = kapatip(function() aksam.ac(ui, function() menu:onShowMenu() end) end) })
        end
        table.insert(icerik, Bosluk(aksam and 4 or 14))
    end
    local function olay(ad) return function() ui:handleEvent(Event:new(ad)) end end
    local l = {}
    if not Device.hasWifiToggle or Device:hasWifiToggle() then
        l[#l + 1] = { icon = "rm.internet", text = "İnternet", callback = kapatip(function() -- 2-kablosuz.lua: açıp kapama ve "Mac'ten al"
            local K = package.loaded["rm_kablosuz"]
            if K then K.pencere(ui, function() menu:onShowMenu() end) else ui:handleEvent(Event:new("ToggleWifi")) end
        end), secili = function()
            local ok, acik = pcall(function() return require("ui/network/manager"):isWifiOn() end)
            return ok and acik
        end }
    end
    l[#l + 1] = { icon = "rm.gece", text = "Gece", callback = kapatip(olay("ToggleNightMode")),
        secili = function() return G_reader_settings:isTrue("night_mode") end }
    l[#l + 1] = { icon = "rm.cevir", text = "Döndür", callback = function() pencere:kapat(); yon_penceresi(ui, menu) end }
    l[#l + 1] = { icon = "rm.uyut", text = "Uyut", callback = kapatip(function() UIManager:suspend() end, 0.4) }
    table.insert(icerik, P.dugmeler(l, en))
    table.insert(icerik, Bosluk(12))
    table.insert(icerik, P.dugmeler({ { text = "Bütün ayarlar", callback = kapatip(function() menu_ac[menu](menu) end) } }, en))
    pencere:kur(icerik):ac()
    return true
end
P.ust = function(ui) return ui.menu:onShowMenu() end
P.ayarlar = function(ui) return ui.menu:rm_ayarlar() end -- Ayarlar sayfası doğrudan

-- 4) Ayarlar sayfası: KOReader menüsünün bütün içeriği, bizim çizimimizle ------------------
-- TouchMenu'den türer; seçme, basılı tutma ve arama davranışı KOReader'ınkiyle aynı kalır.
local AD = { ["appbar.filebrowser"] = "Kitaplık", ["appbar.settings"] = "Cihaz ve ekran", ["appbar.tools"] = "Araçlar", ["appbar.search"] = "Arama ve sözlük",
    ["appbar.menu"] = "Sistem", ["appbar.navigation"] = "Kitapta gezinme", ["appbar.typeset"] = "Yazı ve sayfa" }
local SATIR_Y = 56
local Satir = InputContainer:extend{}
function Satir:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = px(SATIR_Y) }
    self.ges_events = { Sec = { GestureRange:new{ ges = "tap", range = self.dimen } }, Tut = { GestureRange:new{ ges = "hold", range = self.dimen } } }
    local o = self.item
    self.acik = o.enabled ~= false
    if o.enabled_func then self.acik = o.enabled_func() and true or false end
    self.alt_liste = (o.sub_item_table or o.sub_item_table_func or o.rm_sekme) and true
    self.secilir = o.checked_func ~= nil or o.checked ~= nil
    self.isaret = o.checked
    if o.checked_func then self.isaret = o.checked_func() end
end
function Satir:getSize() return self.dimen end
function Satir:sag_en() return (self.alt_liste and px(28) or 0) + (self.secilir and px(50) or 0) end
function Satir:paintTo(bb, x, y)
    local d, o = self.dimen, self.item
    d.x, d.y = x, y
    local sol = o.rm_simge and px(42) or 0
    local yuz = o.font_func and o.font_func(19) -- yazı tipi listesinde her ad kendi yazısıyla
    local w = TextWidget:new{ text = getMenuText(o), face = yuz or Font:getFace("cfont", 19), fgcolor = self.acik and SIYAH or SOLUK,
        max_width = d.w - sol - self:sag_en() - px(8), padding = 0 }
    if o.rm_deger then -- sağda şimdiki seçim
        local ok, t = pcall(o.rm_deger)
        if ok and t then
            local s = yazi(t, 16, KOYU)
            s:paintTo(bb, x + d.w - self:sag_en() - s:getSize().w, y + math.floor((d.h - s:getSize().h) / 2)); s:free()
        end
    end
    self.kesik = w.isTruncated and w:isTruncated()
    w:paintTo(bb, x + sol, y + math.floor((d.h - w:getSize().h) / 2)); w:free()
    local sag, cy = x + d.w, y + math.floor(d.h / 2)
    if o.rm_simge then
        local s = IconWidget:new{ icon = o.rm_simge, width = px(28), height = px(28), alpha = true }
        s:paintTo(bb, x, cy - px(14)); s:free()
    end
    if o.rm_alt then
        local s = yazi(o.rm_alt, 15, KOYU)
        s:paintTo(bb, sag - s:getSize().w, cy - math.floor(s:getSize().h / 2)); s:free()
    end
    if self.alt_liste then
        local s = IconWidget:new{ icon = "chevron.right", width = px(22), height = px(22), alpha = true }
        s:paintTo(bb, sag - px(22), cy - px(11)); s:free()
        sag = sag - px(28)
    end
    if self.secilir and o.radio then -- tek seçimli liste: seçilende tik
        if self.isaret then
            local s = IconWidget:new{ icon = "check", width = px(24), height = px(24), alpha = true }
            s:paintTo(bb, sag - px(26), cy - px(12)); s:free()
        end
    elseif self.secilir then -- açık/kapalı anahtarı
        local ew, eh, c = px(42), px(24), px(2)
        local ex, ey, r = sag - ew, cy - math.floor(eh / 2), math.floor(eh / 2)
        bb:paintRoundedRect(ex, ey, ew, eh, self.acik and SIYAH or SOLUK, r)
        if not self.isaret then bb:paintRoundedRect(ex + c, ey + c, ew - 2 * c, eh - 2 * c, BEYAZ, r - c) end
        local t = eh - 2 * px(5)
        bb:paintRoundedRect(self.isaret and ex + ew - px(5) - t or ex + px(5), ey + px(5), t, t, self.isaret and BEYAZ or (self.acik and SIYAH or SOLUK), math.floor(t / 2))
    end
    if not self.son then bb:paintRect(x + sol, y + d.h - 1, d.w - sol, 1, CIZGI) end
end
function Satir:onSec(_, g)
    if not self.acik then return true end
    local isarette = self.secilir and g and g.pos and g.pos.x >= self.dimen.x + self.dimen.w - self:sag_en() - px(10)
    local d = self.dimen
    local birak = bas(d.x - px(8), d.y, d.w + px(16), d.h - 1)
    self.menu:onMenuSelect(self.item, isarette)
    birak()
    return true
end
function Satir:onTut()
    local o = self.item
    if not self.acik and not (o.help_text or o.help_text_func) then return true end
    if self.acik then self.menu:onMenuHold(o, self.kesik) else self.menu:onMenuHold({ help_text = o.help_text, help_text_func = o.help_text_func }) end
    return true
end

local Alttaki = InputContainer:extend{} -- "‹ 1 / 3 ›"
function Alttaki:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = px(50) }
    self.ges_events = { Cevir = { GestureRange:new{ ges = "tap", range = self.dimen } } }
end
function Alttaki:getSize() return self.dimen end
function Alttaki:onCevir(_, g)
    if self.menu.page_num > 1 then
        local d = self.dimen
        local orta, sol = d.x + math.floor(d.w / 2), g.pos.x < d.x + d.w / 2
        local birak = bas(orta + (sol and -px(70) - px(33) or px(63)), d.y + math.floor((d.h - px(40)) / 2), px(40), px(40))
        if sol then self.menu:onPrevPage() else self.menu:onNextPage() end
        birak()
    end
    return true
end
function Alttaki:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local m = self.menu
    if m.page_num < 2 then return end
    local w = yazi(m.page .. " / " .. m.page_num, 17, KOYU)
    local s, orta = w:getSize(), x + math.floor(self.dimen.w / 2)
    w:paintTo(bb, orta - math.floor(s.w / 2), y + math.floor((self.dimen.h - s.h) / 2)); w:free()
    for i, ad in ipairs({ "chevron.left", "chevron.right" }) do
        local k = IconWidget:new{ icon = ad, width = px(26), height = px(26), alpha = true }
        k:paintTo(bb, orta + (i == 1 and -px(70) - px(26) or px(70)), y + math.floor((self.dimen.h - px(26)) / 2)); k:free()
    end
end

local Kapat = InputContainer:extend{}
function Kapat:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = px(50), h = px(50) }
    self.ges_events = { Kapan = { GestureRange:new{ ges = "tap", range = self.dimen } } }
end
function Kapat:getSize() return self.dimen end
function Kapat:onKapan()
    local d = self.dimen
    local birak = bas(d.x + d.w - px(32), d.y - px(5), px(40), px(40))
    self.menu:closeMenu()
    birak()
    return true
end
function Kapat:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local s = IconWidget:new{ icon = "close", width = px(24), height = px(24), alpha = true }
    s:paintTo(bb, x + self.dimen.w - px(24), y + px(3)); s:free()
end

-- Ayarların ilk sayfası: sık kullanılanlar konu konu ve sade adlarla. KOReader'ın geri kalan her şeyi "Bütün seçenekler"de durur.
-- { başlık, simge, { { kimlik, ad }, ... } }; kimlik KOReader'ın menü kimliğidir, o an olmayan satır görünmez.
local KONULAR = {
    { "Okuma", "rm.yazi", { { "rm_duzen" }, { "change_font", "Yazı tipi" }, { "typography", "Dil ve heceleme" }, { "style_tweaks", "Kitabın biçimi" }, { "page_turns", "Sayfa çevirme" },
        { "highlight_options", "Altını çizme" }, { "bookmarks_settings", "Yer imleri" }, { "status_bar", "Alttaki bilgi satırı" }, { "page_overlap", "Sayfa kaydırma payı" } } },
    { "Ekran ve ışık", "rm.gunes", { { "night_mode", "Gece görünümü" }, { "autowarmth", "Kendiliğinden ışık sıcaklığı" }, { "auto_frontlight", "Kendiliğinden ışık" }, { "screen_rotation", "Ekranı döndürme" },
        { "screensaver", "Uyku ekranı" }, { "rm_yenileme" }, { "screen_dpi", "Arayüz büyüklüğü" } } },
    { "Kitaplık", "rm.raf", { { "sort_by", "Sıralama" }, { "filemanager_display_mode", "Görünüm" }, { "kitap_hazirla", "Kitapları hızlı açılışa hazırla" }, { "document_end_action", "Kitap bitince" } } },
    { "Arama ve sözlük", "rm.sozluk", { { "kitap_ara", "Bütün kitaplarda ara" }, { "dictionary_lookup", "Kelimeye bak" }, { "dictionary_lookup_history", "Baktığım kelimeler" },
        { "vocabbuilder", "Kelime çalışması" }, { "dictionary_settings", "Sözlük ayarları" } } },
    { "Okuma istatistikleri", "rm.istatistik", { { "statistics" } } },
    { "Dokunma ve hareketler", "rm.dokun", { { "taps_and_gestures" } } },
    { "İnternet", "rm.internet", { { "network" } } },
    { "Pil ve uyku", "rm.uyut", { { "battery_statistics", "Pil kullanımı" }, { "autosuspend", "Kendiliğinden uyuma" }, { "autoshutdown", "Kendiliğinden kapanma" }, { "ignore_sleepcover", "Kapak kapanınca uyuma" },
        { "sleep", "Şimdi uyut" }, { "restart_koreader", "Yeniden başlat" }, { "poweroff", "Kapat" } } },
    { "Cihaz", "rm.cihaz", { { "time", "Saat ve tarih" }, { "language", "Dil" }, { "mass_storage_settings", "Bilgisayara bağlanma" }, { "ota_update", "Güncelleme" }, { "version", "Sürüm" } } },
}
function P.sade_menu(sekme_listesi, sekmeler)
    local yer = {}
    local function topla(t, derin)
        for _, o in ipairs(t) do
            if type(o) == "table" then
                if o.id and not yer[o.id] then yer[o.id] = o end
                if o.sub_item_table and derin < 5 then topla(o.sub_item_table, derin + 1) end
            end
        end
    end
    for _, t in ipairs(sekme_listesi) do topla(t, 1) end
    yer.rm_duzen = P.sayfa_ayarlari and P.sayfa_ayarlari()
    local okuma = package.loaded["rm_okuma_sayfasi"] -- 2-okuma-sayfasi.lua
    yer.rm_yenileme = okuma and okuma.yenileme() or yer.screen_eink_opt
    local function kopya(o, ad) -- KOReader'ın satırı bozulmasın diye kopyası adlandırılır
        local k = {}
        for a, b in pairs(o) do k[a] = b end
        if ad then k.text, k.text_func = ad, nil end
        k.separator, k.idx = nil, nil
        return k
    end
    local kok = {}
    for _, konu in ipairs(KONULAR) do
        local l = {}
        for _, x in ipairs(konu[3]) do
            local o = yer[x[1]]
            if o and (o.text or o.text_func) then l[#l + 1] = kopya(o, x[2]) end
        end
        if konu[1] == "Okuma" and okuma then -- kitap kapalıyken de görünür
            kok[#kok + 1] = { text = "Okuma ayarları", rm_simge = konu[2], sub_item_table = okuma.liste(l) }
        elseif #konu[3] == 1 then -- konunun kendisi KOReader'da zaten bir liste
            if l[1] then l[1].text, l[1].text_func, l[1].rm_simge = konu[1], nil, konu[2]; kok[#kok + 1] = l[1] end
        elseif #l > 0 then
            kok[#kok + 1] = { text = konu[1], rm_simge = konu[2], sub_item_table = l }
        end
    end
    if #kok == 0 then return sekmeler end
    local nasil = package.loaded["rm_nasil"] -- 2-nasil.lua
    if nasil then kok[#kok + 1] = { text = "Nasıl kullanılır?", rm_simge = "rm.nasil", sub_item_table = nasil.liste() } end
    kok[#kok + 1] = { text = "Bütün seçenekler", rm_simge = "rm.liste", sub_item_table = sekmeler }
    if yer.exit then -- en altta: KOReader'dan çıkış
        local cik = kopya(yer.exit, "Çıkış yap")
        cik.rm_simge, cik.rm_alt = "rm.cikis", "Kobo'nun kendi ekranına geçer"
        local cikis = cik.callback
        if cikis then
            cik.keep_menu_open = true
            cik.callback = function()
                UIManager:show(require("ui/widget/confirmbox"):new{ -- yanlışlıkla çıkılmasın
                    text = "Çıkış yapılsın mı?\n\nBu kitaplık kapanır, Kobo'nun kendi ekranı açılır. Kaldığın yer kaydedilir.",
                    ok_text = "Çıkış yap", cancel_text = "Vazgeç", ok_callback = cikis })
            end
        end
        kok[#kok + 1] = cik
    end
    return kok
end

local Ayarlar = TouchMenu:extend{ name = "rm_ayarlar" }
function Ayarlar:init()
    self.screen_size = Screen:getSize()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.show_parent = self.show_parent or self
    if not self.close_callback then self.close_callback = function() UIManager:close(self.show_parent) end end
    self.layout, self.basliklar = {}, {}
    self.ges_events = { Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } } }
    self.key_events = {}
    if Device:hasKeys() and Device.input and Device.input.group then -- Forma'nın yan tuşları sayfa çevirir
        local g = Device.input.group
        self.key_events = { NextPage = { { g.PgFwd } }, PrevPage = { { g.PgBack } }, Back = { { g.Back } } }
    end
    self.item_group = VerticalGroup:new{ align = "left" }
    self.bar = { icon_widgets = {}, switchToTab = function(_, i) self:switchMenuTab(i) end } -- KOReader'ın aradığı parça
    self.perpage = math.max(1, math.floor((self.dimen.h - px(12 + 56 + 50 + 6)) / px(SATIR_Y)))
    self.sekmeler = {}
    for i, t in ipairs(self.tab_item_table) do
        if not (t.callback and t.remember == false) then -- "dosyalara dön" sekmesi: çıkış zaten ev düğmesinde
            table.insert(self.sekmeler, { text = AD[t.icon] or "Diğer", rm_sekme = i })
        end
    end
    local ok, kok = pcall(P.sade_menu, self.tab_item_table, self.sekmeler)
    if not ok then logger.warn("pencere, sade menü:", kok) end
    self.kok = ok and kok or self.sekmeler
    self.item_table_stack, self.item_table, self.page = {}, self.kok, 1
    self:updateItems(1)
end
function Ayarlar:getSize() return self.dimen end
function Ayarlar:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = 0, 0
    bb:paintRect(0, 0, self.dimen.w, self.dimen.h, BEYAZ)
    local k = px(KENAR)
    self.ust_satir:paintTo(bb, k, px(12))
    self.item_group:paintTo(bb, k, px(12 + 56))
    self.alttaki:paintTo(bb, k, self.dimen.h - px(50 + 6))
end
function Ayarlar:updateItems(sayfa, hedef)
    local n = #self.item_table
    if n == 0 then return end
    self.page_num = math.ceil(n / self.perpage)
    if hedef ~= nil then
        for i, v in ipairs(self.item_table) do
            if v.menu_item_id == hedef then sayfa = math.floor((i - 1) / self.perpage) + 1; break end
        end
    end
    self.page = math.max(1, math.min(sayfa or self.page or 1, self.page_num))
    local en, derin = self.dimen.w - 2 * px(KENAR), #self.item_table_stack
    self.item_group:clear()
    for i = (self.page - 1) * self.perpage + 1, math.min(n, self.page * self.perpage) do
        self.item_table[i].idx = i
        table.insert(self.item_group, Satir:new{ item = self.item_table[i], menu = self, width = en, son = i == math.min(n, self.page * self.perpage) })
    end
    if self.ust_satir then self.ust_satir:free() end
    self.ust_satir = HorizontalGroup:new{ align = "top",
        Baslik:new{ text = derin > 0 and self.basliklar[derin] or "Ayarlar", width = en - px(50), geri = derin > 0 and function() self:backToUpperMenu() end or nil },
        Kapat:new{ menu = self } }
    self.alttaki = self.alttaki or Alttaki:new{ menu = self, width = en }
    self[1], self[2], self[3] = self.ust_satir, self.item_group, self.alttaki -- dokunuşlar bunlara dağılır
    if not self.not_shown then
        local ilk = self.is_fresh
        self.is_fresh = false
        UIManager:setDirty(self.show_parent, ilk and "flashui" or "ui", self.dimen)
    end
end
function Ayarlar:switchMenuTab(i)
    local t = self.tab_item_table[i]
    if t.remember ~= false then self.last_index = i end
    if self.touch_menu_callback then self.touch_menu_callback() end
    if t.callback then t.callback() end
    self.parent_id, self.cur_tab = nil, i
    if self.kok == self.sekmeler then
        self.item_table_stack, self.basliklar = { self.kok }, { AD[t.icon] or "Diğer" }
    else
        self.item_table_stack, self.basliklar = { self.kok, self.sekmeler }, { "Bütün seçenekler", AD[t.icon] or "Diğer" }
    end
    self.item_table = t
    self:updateItems(1)
end
function Ayarlar:onMenuSelect(o, isarette)
    if o.rm_sekme then self:switchMenuTab(o.rm_sekme); return true end
    self.basliklar[#self.item_table_stack + 1] = getMenuText(o)
    return TouchMenu.onMenuSelect(self, o, isarette)
end
function Ayarlar:onSwipe(_, g)
    if g.direction == "west" or g.direction == "north" then
        if self.page < self.page_num then self:onNextPage() end
    elseif g.direction == "east" or g.direction == "south" then
        if self.page > 1 then self:onPrevPage() elseif g.direction == "east" then self:backToUpperMenu(true) end
    end
    return true
end
function Ayarlar:openMenu(yol) -- ayar aramasında bulunan yere gider; yol "2.3.1"
    if self.not_shown then self.not_shown = nil; UIManager:show(self.show_parent) end
    local p = {}
    for s in tostring(yol):gmatch("%d+") do p[#p + 1] = tonumber(s) end
    self:switchMenuTab(p[1])
    for i = 2, #p - 1 do
        local o = self.item_table[p[i]]
        if not o or not (o.sub_item_table or o.sub_item_table_func) then return end
        self:onMenuSelect(o)
    end
    if p[#p] and #p > 1 then self:updateItems(math.floor((p[#p] - 1) / self.perpage) + 1) end
end
function Ayarlar:handleEvent(olay) -- sayfa bütün ekranı kaplar; dokunuş alttaki ekrana geçmesin
    local sonuc = TouchMenu.handleEvent(self, olay)
    return olay.handler == "onGesture" or sonuc
end
package.loaded["ui/widget/touchmenu"] = Ayarlar -- KOReader menüyü açarken artık bunu bulur

-- KOReader'ın alt çubuğundaki ayarlar (yalnız okurken): "Sayfa düzeni" başlığı altında, seçenekli listeler olarak
local function esit(a, b)
    if type(a) == "table" and type(b) == "table" then
        for i = 1, math.max(#a, #b) do if a[i] ~= b[i] then return false end end
        return true
    end
    return a == b or type(a) == "number" and type(b) == "number" and math.abs(a - b) < 0.001
end
local function degerli(v) return type(v) == "table" and table.concat(v, " / ") or tostring(v) end
local function secenek(ui, o)
    local ayar, belge = ui.document.configurable, ui.document
    local acik = o.show
    if o.show_func then acik = o.show_func(ayar, belge) end
    if acik == false or not o.name or o.name == "font_fine_tune" then return end
    local liste = o.values or o.args
    if type(liste) ~= "table" or #liste == 0 then return end
    local function simdiki()
        if o.current_func then return o.current_func() end
        return ayar[o.name]
    end
    local function etiket(i)
        local t = (o.toggle and o.toggle[i]) or (o.labels and o.labels[i])
        if t == nil then t = liste[i] end
        return degerli(t)
    end
    local ad = o.name_text or o.alt_name_text or o.name
    return { text_func = function()
            for i = 1, #liste do if esit(liste[i], simdiki()) then return ad .. ": " .. etiket(i) end end
            local s = simdiki()
            return s ~= nil and type(s) ~= "boolean" and ad .. ": " .. degerli(s) or ad
        end,
        help_text = o.help_text,
        enabled_func = o.enabled_func and function() return o.enabled_func(ayar, belge) and true or false end,
        sub_item_table_func = function()
            local t = {}
            for i = 1, #liste do
                t[i] = { text = etiket(i), radio = true, checked_func = function() return esit(liste[i], simdiki()) end, callback = function()
                    if o.values then ui:handleEvent(Event:new("ConfigChange", o.name, o.values[i])) end
                    if o.event then ui:handleEvent(Event:new(o.event, o.args and o.args[i])) end
                end }
            end
            return t
        end }
end
P.sayfa_ayarlari = function()
    local ui = require("apps/reader/readerui").instance
    if not (ui and ui.document and ui.config and ui.config.options) then return end
    return { text = "Sayfa düzeni", sub_item_table_func = function()
        local t = {}
        for _, bolum in ipairs(ui.config.options) do
            for _, o in ipairs(bolum.options or {}) do
                local ok, x = pcall(secenek, ui, o)
                if ok and x then t[#t + 1] = x elseif not ok then logger.warn("sayfa düzeni,", o.name, x) end
            end
        end
        return t
    end }
end

-- 5) KOReader'ın pencerelerini açan bütün yollar bizimkilere çıkar -------------------------
local function menuyu_bagla(Menu)
    local onShowMenu = Menu.onShowMenu
    Menu.rm_ayarlar = function(m) return onShowMenu(m) end
    function Menu:onShowMenu(sekme, gizli)
        menu_ac[self] = menu_ac[self] or function(m) return onShowMenu(m) end
        if gizli then return onShowMenu(self, sekme, gizli) end -- "Menüde ara"
        if cagir("üst pencere", ust_pencere, self.ui, self) then return true end
        return onShowMenu(self, sekme)
    end
end
setmetatable(menu_ac, { __mode = "k" }) -- kapanan kitabın menüsü bellekte kalmasın
menuyu_bagla(require("apps/filemanager/filemanagermenu"))
local ReaderMenu = require("apps/reader/modules/readermenu")
menuyu_bagla(ReaderMenu)
function ReaderMenu:onTapShowMenu() -- KOReader burada alt çubuğunu da açıyordu
    if self.activation_menu ~= "swipe" then return self:onShowMenu() end
end
function ReaderMenu:onSwipeShowMenu(g)
    if self.activation_menu ~= "tap" and g.direction == "south" then
        self:onShowMenu()
        self.ui:handleEvent(Event:new("HandledAsSwipe"))
        return true
    end
end
function ReaderMenu:onPressMenu() return self:onShowMenu() end

local ReaderConfig = require("apps/reader/modules/readerconfig")
function ReaderConfig:onShowConfigMenu()
    local ac = package.loaded["rm_okuma_cubugu_ac"] -- 2-okuma-cubugu.lua
    if ac then cagir("alt pencere", ac, self.ui) end
    self.ui:handleEvent(Event:new("HandledAsSwipe"))
    return true
end
local ok, DeviceListener = pcall(require, "device/devicelistener")
if ok and DeviceListener.onShowFlDialog then
    local eski = DeviceListener.onShowFlDialog
    function DeviceListener:onShowFlDialog()
        local ui = self.ui or require("apps/filemanager/filemanager").instance or require("apps/reader/readerui").instance
        if ui and ui.menu and cagir("ışık", function() ui.menu:onShowMenu() end) then return true end
        return eski(self)
    end
end

-- 6) Soru penceresi ("Bilgisayara bağlansın mı?", silme, çıkış…): alttan açılır, onay düğmesi dolu siyahtır ------------
-- Ölçü sığmazsa ya da bir şey uyuşmazsa KOReader'ın kendi kutusu çıkar.
local ConfirmBox = require("ui/widget/confirmbox")
local TextBoxWidget = require("ui/widget/textboxwidget")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Tabaka = WidgetContainer:extend{}
function Tabaka:getSize() return self.dimen end
Tabaka.paintTo = function(self, bb) Pencere.paintTo(self, bb) end
Tabaka.yer = "alt"
local function soru_kur(self)
    local W, H, en = Screen:getWidth(), Screen:getHeight(), P.en()
    local metin = tostring(self.text or "")
    local ilk, kalan = metin:match("^([^\n]+)\n+(.*)$")
    if not ilk then ilk, kalan = metin, "" end
    if #ilk > 110 then ilk, kalan = nil, metin end -- uzun açıklama başlık gibi kocaman yazılmasın
    self.text_widget_width = en
    self.text_group = VerticalGroup:new{ align = "left" }
    if self.rm_simge then
        table.insert(self.text_group, IconWidget:new{ icon = self.rm_simge, width = px(44), height = px(44), alpha = true })
        table.insert(self.text_group, Bosluk(8))
    end
    if ilk then table.insert(self.text_group, TextBoxWidget:new{ text = ilk, face = Font:getFace("cfont", 23), bold = true, width = en, line_height = 0.15 }) end
    if kalan ~= "" then
        if ilk then table.insert(self.text_group, Bosluk(5)) end
        table.insert(self.text_group, TextBoxWidget:new{ text = kalan, face = Font:getFace("cfont", 17), fgcolor = ilk and KOYU or SIYAH, width = en, line_height = 0.25 })
    end
    if self._added_widgets then
        table.insert(self.text_group, Bosluk(10))
        for _, w in ipairs(self._added_widgets) do table.insert(self.text_group, w) end
    end
    local g = VerticalGroup:new{ align = "left", Bosluk(6), self.text_group, Bosluk(20) }
    local function dugme(t, is, w, dolu)
        return Dugme:new{ text = t, callback = is, width = w, height = px(54), boy = 19, tur = dolu and "dolu" or "zemin", kalin = true }
    end
    local function sira(l) -- yan yana; yazı sığmazsa alt alta (onay üstte)
        local ara = px(10)
        local w = math.floor((en - ara * (#l - 1)) / #l)
        local sigar = true
        for _, x in ipairs(l) do
            local t = yazi(x[1], 19, SIYAH, nil, true)
            if t:getSize().w > w - px(12) then sigar = false end
            t:free()
        end
        if sigar then
            local h = HorizontalGroup:new{ align = "center" }
            for i, x in ipairs(l) do
                if i > 1 then table.insert(h, HorizontalSpan:new{ width = ara }) end
                table.insert(h, dugme(x[1], x[2], w, x[3]))
            end
            table.insert(g, h)
        else
            for i = #l, 1, -1 do
                table.insert(g, dugme(l[i][1], l[i][2], en, l[i][3]))
                if i > 1 then table.insert(g, Bosluk(8)) end
            end
        end
    end
    local ana = { { self.cancel_text, function() self.cancel_callback(); UIManager:close(self) end } }
    if not self.no_ok_button then
        ana[2] = { self.ok_text, function()
            self.ok_callback()
            if self.keep_dialog_open then return end
            UIManager:close(self)
        end, true }
    end
    local function obur()
        for _, satir in ipairs(self.other_buttons or {}) do
            local l = {}
            for _, b in ipairs(satir) do
                l[#l + 1] = { b.text, function()
                    if b.callback then b.callback() end
                    if self.keep_dialog_open then return end
                    UIManager:close(self)
                end }
            end
            if #l > 0 then sira(l); table.insert(g, Bosluk(8)) end
        end
    end
    if self.other_buttons_first then obur(); sira(ana)
    else
        sira(ana)
        if self.other_buttons then table.insert(g, Bosluk(8)); obur() end
    end
    local h = g:getSize().h + px(24 + 20)
    if h > H * 0.92 then g:free(); return false end
    self.movable = Tabaka:new{ kapanmaz = self.dismissable == false, dimen = Geom:new{ x = 0, y = H - h, w = W, h = h }, g }
    self[1] = self.movable
    return true
end
local soru_init = ConfirmBox.init
function ConfirmBox:init()
    if self.dismissable then
        if Device:isTouchDevice() then
            self.ges_events.TapClose = { GestureRange:new{ ges = "tap", range = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() } } }
        end
        if Device:hasKeys() then self.key_events.Close = { { Device.input.group.Back } } end
    end
    local ok, oldu = pcall(soru_kur, self)
    if ok and oldu then return end
    if not ok then logger.warn("pencere, soru:", oldu) end
    if self._added_widgets and self.text_group then pcall(self._preserveAddedWidgets, self) end
    self[1] = nil
    return soru_init(self)
end

-- 7) Bilgi kutusu, düğmeli menüler, sayı ve seçim pencereleri: KOReader'ın içeriği, bizim yaprağımızda ------------------
-- KOReader pencereyi kendisi kurar; biz sonra zemini, başlığı ve düğmeleri değiştirir, ekranın altına yaslarız.
local ButtonTable = require("ui/widget/buttontable")
local Alta = WidgetContainer:extend{}
function Alta:paintTo(bb) self[1]:paintTo(bb, 0, math.max(0, Screen:getHeight() - self.cerceve:getSize().h)) end
function Alta:getSize() return Screen:getSize() end
local UST_PAY, ALT_PAY = 24, 20
local function yaprak(self, cer) -- cer: KOReader'ın çerçevesi
    if cer.rm_yaprak then return end
    cer.rm_yaprak = true
    cer.getSize = function(c) return Geom:new{ w = Screen:getWidth(), h = c[1]:getSize().h + px(UST_PAY + ALT_PAY) } end
    cer.paintTo = function(c, bb, x, y)
        local s, ic = c:getSize(), c[1]:getSize()
        if c.dimen then c.dimen.x, c.dimen.y, c.dimen.w, c.dimen.h = x, y, s.w, s.h else c.dimen = Geom:new{ x = x, y = y, w = s.w, h = s.h } end
        zemin_ciz(bb, c.dimen, true, self.dismissable == false)
        c[1]:paintTo(bb, x + math.max(0, math.floor((s.w - ic.w) / 2)), y + px(UST_PAY))
    end
    local m = self.movable
    if m then
        m.anchor, m.alpha, m.key_events = nil, nil, {}
        m._moved_offset_x, m._moved_offset_y = 0, 0
        m.ges_events = { MovableSwipe = { GestureRange:new{ ges = "swipe", range = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() } } } }
        m.onMovableSwipe = function(_, _, g) -- aşağı itince kapanır
            if g.direction == "south" and self.dismissable ~= false then
                if self.onClose then self:onClose() elseif self.onTapClose then self:onTapClose() end
            end
            return true
        end
    end
    self[1] = Alta:new{ cerceve = cer, m or cer }
end
local function baslik_kur(self) -- KOReader'ın çizgili başlık çubuğu yerine kalın yazı
    local g = VerticalGroup:new{ align = "left", width = self.width }
    if self.title_text and self.title_text ~= "" then
        table.insert(g, TextBoxWidget:new{ text = self.title_text, face = Font:getFace("cfont", 21), bold = true, width = self.width, line_height = 0.15 })
    end
    if self.info_text and self.info_text ~= "" then
        table.insert(g, Bosluk(4))
        table.insert(g, TextBoxWidget:new{ text = self.info_text, face = Font:getFace("cfont", 16), fgcolor = KOYU, width = self.width, line_height = 0.2 })
    end
    return g
end
local function parla(b) -- dokununca ters döner; köşesi yuvarlak kalır
    local function cevir(s)
        local c = s[1]
        c.background = c.background:invert()
        if s.label_widget.fgcolor then s.label_widget.fgcolor = s.label_widget.fgcolor:invert() end
        if not c.dimen then return end -- daha ekrana çizilmemiş
        UIManager:widgetRepaint(c, c.dimen.x, c.dimen.y)
        UIManager:setDirty(nil, "fast", c.dimen)
    end
    b._doFeedbackHighlight, b._undoFeedbackHighlight = cevir, cevir
end
local function boya(b, zemin, yaz)
    b.background, b.frame.background, b.frame.color, b.frame.radius, b.frame.bordersize = zemin, zemin, zemin, px(12), 0
    local w = b.label_widget
    if yaz then
        w.fgcolor = yaz
        if w.update then w.bgcolor = zemin; w:update() end
    end
    parla(b)
end

local tablo_init = ButtonTable.init
function ButtonTable:init()
    local sahip = self.show_parent
    if not (sahip and sahip.rm_yeni) then return tablo_init(self) end
    local asil, en = self.buttons, P.en()
    self.shrink_unneeded_width = false
    if self.width and self.width < en and self.width > en - px(40) then self.width = en end
    self.sep_width = px(5)
    local l = {}
    for i, sira in ipairs(asil) do
        l[i] = {}
        for j, b in ipairs(sira) do
            l[i][j] = setmetatable({ background = b.background or b.text == "" and not b.icon and BEYAZ or ACIK, height = b.height or px(32), font_size = b.font_size or 18 }, { __index = b })
        end
    end
    self.buttons = l
    local ok, hata = pcall(tablo_init, self)
    self.buttons = asil
    if not ok then error(hata, 0) end
    for _, x in ipairs(self.container) do
        if x.dimen and x.background then x.background = BEYAZ end
        for _, y in ipairs(x) do if type(y) == "table" and y.dimen and y.background and not y.frame then y.background = BEYAZ end end
    end
    for _, sira in ipairs(self.buttons_layout) do
        for _, b in ipairs(sira) do
            if b.frame and b.frame.background then
                if sahip.rm_onay and b.enabled and b.text and b.text == sahip.ok_text then boya(b, SIYAH, BEYAZ) else parla(b) end
            end
        end
    end
end

-- KOReader yer hesabını kendi ince kenarıyla yapar; bizim boşluklar kadar kısa bir ekran görsün
-- Dikkat: gerçek Screen:scaleBySize() da getHeight()'i çağırır; içeride px() kullanmak sonsuz döngüdür.
local kisaldi = false
local function kisa_ekranda(is, ...)
    if kisaldi then return is(...) end -- pencere sığmayınca KOReader init'i yeniden çağırır; bir daha kısaltma
    local boy, olcek = rawget(Screen, "getHeight"), rawget(Screen, "scaleBySize")
    local asil_olcek, tam = Screen.scaleBySize, Screen:getHeight()
    local kisa = tam - px(UST_PAY + ALT_PAY)
    local function kisa_boy() return kisa end
    kisaldi = true
    rawset(Screen, "scaleBySize", function(s, n) -- yazı ve düğme boyları tam ekrana göre kalsın
        rawset(Screen, "getHeight", boy)
        local r = asil_olcek(s, n)
        rawset(Screen, "getHeight", kisa_boy)
        return r
    end)
    rawset(Screen, "getHeight", kisa_boy)
    local t = table.pack(pcall(is, ...))
    rawset(Screen, "getHeight", boy)
    rawset(Screen, "scaleBySize", olcek)
    kisaldi = false
    if not t[1] then error(t[2], 0) end
end
local function tam_dokunma(self)
    local t = self.ges_events and self.ges_events.TapClose
    if t and t[1] and t[1].range then t[1].range.h = Screen:getHeight() end
end
-- Bizim süs bozulursa pencere KOReader'ın haliyle yine çalışsın
local function susle(ad, is, ...)
    local ok, hata = pcall(is, ...)
    if not ok then logger.warn("pencere,", ad, hata) end
end

P.yaprak, P.kisa_ekranda = yaprak, kisa_ekranda -- 2-yazi-pencereleri.lua
local InfoMessage = require("ui/widget/infomessage")
local bilgi_init = InfoMessage.init
function InfoMessage:init()
    if self.rm_ozel then return bilgi_init(self) end -- 2-aciliyor.lua kendi çizer
    if not self.image then self.show_icon = false end
    self.width = P.en()
    if not self.face and not self.monospace_font then self.face = Font:getFace("cfont", 19) end
    kisa_ekranda(bilgi_init, self)
    tam_dokunma(self)
    susle("bilgi", function() yaprak(self, self.movable[1]) end)
end

local ButtonDialog = require("ui/widget/buttondialog")
local menu_init = ButtonDialog.init
function ButtonDialog:init()
    self.rm_yeni = true
    local asil = self.title
    if type(asil) == "string" and asil ~= "" and TextBoxWidget.PTF_HEADER and not asil:find(TextBoxWidget.PTF_HEADER, 1, true) then
        local ilk, kalan = asil:match("^([^\n]+)(.*)$")
        if ilk and #ilk < 110 then self.title = TextBoxWidget.PTF_HEADER .. TextBoxWidget.PTF_BOLD_START .. ilk .. TextBoxWidget.PTF_BOLD_END .. kalan end
    end
    self.title_align = "left"
    if self.anchor then -- bir yazının ya da düğmenin yanında açılan küçük menü yerinde kalır
        menu_init(self)
        self.title = asil
        return
    end
    self.width, self.shrink_unneeded_width, self.alpha = P.en() + 2 * Size.border.window + 2 * Size.padding.button, false, nil
    self.use_info_style = true
    if rawget(self, "info_face") == nil then self.info_face = Font:getFace("cfont", 19) end
    self.info_padding, self.info_margin = 0, 0
    kisa_ekranda(menu_init, self)
    self.title = asil
    tam_dokunma(self)
    susle("düğmeli", function()
        local cer = self.movable[1]
        local g = cer[1]
        if g[2] and g[2].background then g[2] = Bosluk(12); g:resetLayout() end
        yaprak(self, cer)
    end)
end

local Sayi = require("ui/widget/numberpickerwidget")
local sayi_init = Sayi.init
function Sayi:init()
    local sahip = self.show_parent
    if not (sahip and sahip.rm_yeni) then return sayi_init(self) end
    if sahip.rm_tek then
        self.width = math.floor(P.en() / 3) - px(8)
        self.spinner_face = Font:getFace("cfont", 34)
    end
    sayi_init(self)
    susle("sayı", function()
        local g = self.frame[1][1]
        local arti, eksi = g[1], g[5]
        for _, b in ipairs({ arti, eksi }) do
            b:setText(b == arti and "+" or "−", b.width)
            boya(b, ACIK)
            b.frame.margin, b.frame.padding_top, b.frame.padding_bottom = 0, px(8), px(8)
            local s = b.frame:getSize()
            b.dimen.w, b.dimen.h = s.w, s.h -- dokunma alanı aynı nesneyi kullanır
        end
        if sahip.rm_tek then -- eksi solda, artı sağda, sayı ortada kocaman
            self.frame[1] = HorizontalGroup:new{ align = "center", eksi, self.text_value, arti }
            self.frame.padding = 0
            self.dimen = self.frame:getSize()
        end
    end)
end

-- Başlığı title_text, onayı ok_text olan pencereler: sayı, iki sayı, tek seçim, tarih/saat
local function sar(yol, cerceve_adi, islev, tek)
    local ok, Sinif = pcall(require, yol)
    if not ok or type(Sinif) ~= "table" or not Sinif[islev] then return end
    local init, kur = Sinif.init, Sinif[islev]
    Sinif.init = function(self, ...)
        self.rm_yeni, self.rm_onay, self.rm_tek, self.width = true, true, tek, P.en()
        return init(self, ...)
    end
    Sinif[islev] = function(self, ...)
        kur(self, ...)
        susle(yol, function()
            local cer = self[cerceve_adi]
            local g = cer[1]
            if not cer.rm_yaprak and g[1] then
                local eski = g[1]
                g[1] = baslik_kur(self)
                if eski.free then eski:free() end
                g:resetLayout()
            end
            yaprak(self, cer)
        end)
    end
end
sar("ui/widget/spinwidget", "spin_frame", "update", true)
sar("ui/widget/doublespinwidget", "widget_frame", "update")
sar("ui/widget/radiobuttonwidget", "widget_frame", "update")
sar("ui/widget/datetimewidget", "date_frame", "createLayout")

-- Tutma çizgisi KOReader'ın pencerelerinde de aynı işi görsün: dokununca ya da geldiği yere itince kapanır
local function tutamakli(yol, kutu, soru) -- kutu(pencere) -> yeri, altta mı; bizim süsümüz yoksa nil. soru: neresinden itilirse itilsin
    local ok, Sinif = pcall(require, yol)
    if not ok or type(Sinif) ~= "table" or not Sinif.onClose then return end
    local asil = Sinif.handleEvent
    Sinif.handleEvent = function(self, olay)
        local g = olay.handler == "onGesture" and olay.args and olay.args[1]
        if g and self.dismissable ~= false and (g.ges == "tap" or g.ges == "swipe") then
            local d, alt = kutu(self)
            if d and (g.ges == "tap" and tutamakta(g.pos, d, alt)
                or g.ges == "swipe" and g.direction == (alt and "south" or "north") and (soru and g.pos:intersectWith(d) or tutamakta(g.pos, d, alt))) then
                self:onClose()
                return true
            end
        end
        return asil(self, olay)
    end
end
local function yaprak_yeri(ad)
    return function(p)
        local c = p[ad]
        if ad == "movable" then
            if c and c.yer == "alt" and c.dimen then return c.dimen, true end -- soru penceresi
            c = c and c[1]
        end
        if c and c.rm_yaprak and c.dimen then return c.dimen, true end
    end
end
tutamakli("ui/widget/confirmbox", yaprak_yeri("movable"), true)
tutamakli("ui/widget/multiconfirmbox", yaprak_yeri("movable"), true)
tutamakli("ui/widget/buttondialog", yaprak_yeri("movable"))
tutamakli("ui/widget/spinwidget", yaprak_yeri("spin_frame"))
for _, ad in ipairs({ "doublespinwidget", "radiobuttonwidget" }) do tutamakli("ui/widget/" .. ad, yaprak_yeri("widget_frame")) end
tutamakli("ui/widget/datetimewidget", yaprak_yeri("date_frame"))
tutamakli("ui/widget/dictquicklookup", function(p) if p.rm_sade and p.region then return p.region, p.dict_frame.altta end end) -- 2-sozluk-pencere.lua
tutamakli("ui/widget/footnotewidget", function(p) local c = p.container; if c and c.yer and c.altta ~= nil then return c.yer, c.altta end end) -- 2-dipnot.lua

-- İki seçenekli soru: soru penceremizin aynısı, seçenekler üstte
local okm, Iki = pcall(require, "ui/widget/multiconfirmbox")
if okm and type(Iki) == "table" and Iki.init then
    local iki_init, show, close, tap = Iki.init, Iki.onShow, Iki.onCloseWidget, Iki.onTapClose
    function Iki:init()
        iki_init(self)
        local eski = self[1]
        local function sec(n)
            local f = self["choice" .. n .. "_text_func"]
            if not self["choice" .. n .. "_enabled"] then return end
            return { text = f and f() or self["choice" .. n .. "_text"], callback = function() self["choice" .. n .. "_callback"]() end }
        end
        self.other_buttons, self.other_buttons_first, self.no_ok_button = { {} }, true, true
        for n = 1, 2 do table.insert(self.other_buttons[1], sec(n)) end
        local ok, oldu = pcall(soru_kur, self)
        if not (ok and oldu) then
            if not ok then logger.warn("pencere, iki seçenek:", oldu) end
            self.movable, self[1] = nil, eski
        end
    end
    function Iki:onShow()
        if not self.movable then return show(self) end
        UIManager:setDirty(self, function() return "ui", self.movable.dimen end)
    end
    function Iki:onCloseWidget()
        if not self.movable then return close(self) end
        UIManager:setDirty(nil, function() return "ui", self.movable.dimen end)
    end
    function Iki:onTapClose(a, g)
        if not self.movable then return tap(self, a, g) end
        if g.pos:notIntersectWith(self.movable.dimen) then self:onClose() end
        return true
    end
end
