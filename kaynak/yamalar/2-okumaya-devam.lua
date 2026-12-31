-- "Okumaya devam et": Koleksiyon ekranının ilk sırasında başlanıp bitmemiş kitaplar, en son okunan önde. Kendiliğinden dolar.
-- Kapağın altındaki ince çubuk nerede kalındığını gösterir. Adına dokununca hepsi açılır; kapağa basılı tutunca listeden çıkarılabilir
-- (kitap silinmez, yeniden okununca geri gelir). Kapatmak için bu dosyayı silin.
local Blitbuffer = require("ffi/blitbuffer")
local BookList = require("ui/widget/booklist")
local Device = require("device")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local Screen = Device.screen
local function px(n) return Screen:scaleBySize(n) end
local AD, BASLIK, GIZLI = "\1rm_devam", "Okumaya devam et", "rm_devam_gizli"
local EN_COK, BAKILAN = 24, 60 -- listede en çok kitap; geçmişte bakılacak kayıt
local BITTI = 0.99
local KOYU, ACIK = Blitbuffer.COLOR_GRAY_4, Blitbuffer.COLOR_LIGHT_GRAY

local Vitrin = package.loaded["rm_vitrin"] -- 2-koleksiyon.lua
if not Vitrin then logger.warn("okumaya devam: koleksiyon ekranı yok"); return end

local function liste()
    local asil, t, var = {}, {}, {}
    local harita = package.loaded["hafif_harita"] or {} -- 2-hafif.lua: asıl kitap -> hafif kopyası
    for a, h in pairs(harita) do asil[h] = a end
    local gizli = G_reader_settings:readSetting(GIZLI) or {}
    for i, x in ipairs(require("readhistory").hist or {}) do
        if #t >= EN_COK or i > BAKILAN then break end
        local yol = asil[x.file] or x.file
        if yol and not var[yol] and not (gizli[yol] and (x.time or 0) <= gizli[yol]) and lfs.attributes(yol, "mode") == "file" then
            var[yol] = true
            local b = BookList.getBookInfo(x.file) or {}
            local oran = tonumber(b.percent_finished)
            if b.been_opened and oran and oran < BITTI and b.status ~= "complete" and b.status ~= "abandoned" then
                t[#t + 1] = { yol = yol, oran = oran, zaman = x.time or 0, sira = #t }
            end
        end
    end
    return t
end
local function guvenli_liste()
    local ok, t = pcall(liste)
    if not ok then logger.warn("okumaya devam:", t); return {} end
    return t
end

-- 1) Koleksiyon ekranına ilk sıra
local oku = Vitrin.oku
function Vitrin:oku()
    oku(self)
    if self.name ~= "rm_koleksiyon" then return end
    local l = guvenli_liste()
    if #l == 0 then return end
    table.insert(self.liste, 1, { ad = AD, baslik = BASLIK, l = l, sira = -1 })
    self.kac = math.max(1, math.ceil(#self.liste / self:kac_satir()))
end
local kapak = Vitrin.kapak
function Vitrin:kapak(b, x, y, w, h, eksik)
    kapak(self, b, x, y, w, h, eksik)
    local r = self.yerler[#self.yerler]
    if r then r.yol = b.yol end
    if b.oran and self.cizgiler then
        local yy, k = y + h + px(5), math.max(2, px(3))
        self.cizgiler[#self.cizgiler + 1] = { x, yy, w, k, ACIK }
        self.cizgiler[#self.cizgiler + 1] = { x, yy, math.max(k, math.floor(w * b.oran)), k }
    end
end

-- 2) Adına dokununca: hepsi büyük kapaklarla
local Hepsi = Vitrin:extend{ name = "rm_devam" }
function Hepsi:alt_kur()
    return package.loaded["rm_alt_cubuk"](self.coll.ui, 2, function(i)
        self:kapat()
        if i == 2 then return true end
        if self.coll._rm_vitrin then self.coll._rm_vitrin:kapat() end
    end)
end
function Hepsi:olcu()
    if self.dimen.w > self.dimen.h then self.satir, self.sutun = 1, 5 else self.satir, self.sutun = 2, 3 end
    self.kitap_say = self.satir * self.sutun
end
function Hepsi:rm_satirlar() -- pencerenin kenarı kapakları kesmesin (2-pencere.lua)
    local bas, son = px(100), self.dimen.h - self.alt:getSize().h
    local t = { px(92) }
    for i = 1, self.satir do t[#t + 1] = bas + i * math.floor((son - bas) / self.satir) - px(4) end
    t[#t + 1] = son; t[#t + 1] = self.dimen.h
    return t
end
function Hepsi:oku()
    self.liste = guvenli_liste()
    self.kac = math.max(1, math.ceil(#self.liste / self.kitap_say))
end
local function adi(yol)
    local ok, o = pcall(function() return require("bookinfomanager"):getBookInfo(yol, false) end)
    if ok and o and o.title and o.title ~= "" then return o.title end
    return (yol:match("([^/]+)$"):gsub("%.kepub%.epub$", ""):gsub("%.%w+$", ""):gsub("_", " "))
end
function Hepsi:kur()
    self:bosalt()
    self.sayfa = math.max(1, math.min(self.sayfa, self.kac))
    self.page, self.page_num, self.inner_dimen = self.sayfa, self.kac, self.dimen
    local W, k = self.dimen.w, px(22)
    local sag = self.kac > 1 and package.loaded["rm_kaydirma"] and px(38) or k
    local bas, son = px(100), self.dimen.h - self.alt:getSize().h
    self:koy(require("ui/widget/iconwidget"):new{ icon = "rm.geri", width = px(28), height = px(28), alpha = true }, k - px(4), px(49))
    self:yazi(self.baslik or BASLIK, k + px(30), px(44), 28, W - 2 * k - px(120), nil, true)
    self:yer(0, px(36), math.floor(W * 0.6), bas - px(36), function() self:kapat() end)
    if self.kac > 1 then
        local n = self:yazi(self.sayfa .. " / " .. self.kac, 0, px(54), 16, nil, KOYU)
        self.parca[#self.parca].x = W - k - n:getSize().w
    end
    local h, en, n = math.floor((son - bas) / self.satir), W - k - sag, self.sutun
    local kh = h - px(68)
    local kw = math.floor(kh * 2 / 3)
    if kw * n + px(14) * (n - 1) > en then kw = math.floor((en - px(14) * (n - 1)) / n); kh = math.floor(kw * 3 / 2) end
    local ara, eksik = math.floor((en - kw * n) / (n - 1)), {}
    for i = 1, self.kitap_say do
        local b = self.liste[(self.sayfa - 1) * self.kitap_say + i]
        if not b then break end
        local x, y = k + (i - 1) % n * (kw + ara), bas + math.floor((i - 1) / n) * h
        self:kapak(b, x, y, kw, kh, eksik)
        self:yazi(adi(b.yol), x, y + kh + px(11), 16, kw)
        if b.oran then self:yazi("%" .. math.max(1, math.floor(b.oran * 100 + 0.5)), x, y + kh + px(34), 14, kw, KOYU) end
        self:yer(x, y + kh, kw, px(56), function() self:kitap(b.yol) end, true)
        self.yerler[#self.yerler].yol = b.yol
    end
    self:hazirlat(eksik)
end
local ac = Vitrin.ac
function Vitrin:ac(ad)
    if ad ~= AD then return ac(self, ad) end
    UIManager:show(Hepsi:new{ coll = self.coll }, "ui")
end

-- 3) Basılı tutunca
local function yenile(e)
    e:oku()
    if e.name == "rm_devam" then
        local v = e.coll._rm_vitrin
        if v and not v.kapandi then v:oku(); v:kur() end
        if #e.liste == 0 then return e:kapat() end
    end
    e:tazele()
end
local function kitap_penceresi(e, yol)
    local P = package.loaded["rm_pencere"]
    if not P then return end
    local en, p = P.en(), P.pencere{ ui = Screen:getWidth() < Screen:getHeight() and e.coll.ui or nil, name = "rm_devam_kitap" } -- yan ekranda bütün ekranı kaplamasın
    p:kur({ P.baslik(adi(yol), BASLIK, en), P.bosluk(14),
        P.dugmeler({ { text = "Kitabı aç", callback = function() p:kapat(); e:kitap(yol) end },
            { text = "Listeden çıkar", callback = function()
                p:kapat()
                local g = G_reader_settings:readSetting(GIZLI) or {}
                g[yol] = os.time()
                G_reader_settings:saveSetting(GIZLI, g)
                yenile(e)
            end } }, en, { height = px(50) }) })
    p:ac()
end
local onTut = Vitrin.onTut
function Vitrin:onTut(a, g)
    local y, bizim = g.pos.y, self.name == "rm_devam"
    if self.name ~= "rm_koleksiyon" and not bizim then return onTut(self, a, g) end
    for _, r in ipairs(self.satir_yer or {}) do if r.ad == AD and y >= r.y and y < r.y + r.h then bizim = true end end
    if not bizim then return onTut(self, a, g) end
    for i = #self.yerler, 1, -1 do
        local r = self.yerler[i]
        if r.yol and g.pos.x >= r.x and g.pos.x < r.x + r.w and y >= r.y and y < r.y + r.h then
            local ok, hata = pcall(kitap_penceresi, self, r.yol)
            if not ok then logger.warn("okumaya devam:", hata) end
            break
        end
    end
    return true
end
package.loaded["rm_devam"] = { liste = liste, ad = AD, Hepsi = Hepsi } -- Hepsi: 2-yazarlar.lua
