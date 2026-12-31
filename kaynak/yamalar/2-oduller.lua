-- Ödüllerim: okuma istatistiğinin içinde açılır (2-okuma-cubugu.lua). Dört madalya: sayfa, süre, üst üste gün, biten kitap;
-- her birinde beş yıldız. Hepsi KOReader'ın okuma kayıtlarından hesaplanır; kazanılan yıldız geri alınmaz (rm_odul).
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local TextWidget = require("ui/widget/textwidget")
local Widget = require("ui/widget/widget")
local logger = require("logger")
local Screen = Device.screen
local function px(n) return Screen:scaleBySize(n) end
local SIYAH, BEYAZ = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
local ACIK = Blitbuffer.COLOR_GRAY_E or Blitbuffer.COLOR_LIGHT_GRAY
local CIZGI = Blitbuffer.COLOR_LIGHT_GRAY or Blitbuffer.COLOR_GRAY
local KOYU = Blitbuffer.COLOR_GRAY_4 or SIYAH

local TUR = {
    { ad = "sayfa", baslik = "Okuduğun sayfa", birim = "sayfa", esik = { 100, 1000, 5000, 10000, 25000 } },
    { ad = "sure", baslik = "Okuma süren", birim = "saat", esik = { 1, 10, 50, 100, 250 } },
    { ad = "gun", baslik = "Üst üste gün", birim = "gün", esik = { 3, 7, 14, 30, 100 } },
    { ad = "kitap", baslik = "Bitirdiğin kitap", birim = "kitap", esik = { 1, 5, 10, 25, 50 } },
}
local UNVAN = { { 0, "Yeni okur" }, { 3, "Meraklı okur" }, { 7, "İstekli okur" }, { 11, "Usta okur" }, { 15, "Kitap kurdu" }, { 20, "Kütüphane ustası" } }

local function sayi(n) -- 12500 -> 12.500
    local s, k = tostring(math.floor(n)), nil
    repeat s, k = s:gsub("^(%d+)(%d%d%d)", "%1.%2") until k == 0
    return s
end

-- gunler: artan gün numaraları; en uzun dizi ve bugün ya da dün biten şimdiki dizi
local function diziler(gunler, bugun)
    local uzun, simdi, onceki = 0, 0, nil
    for _, g in ipairs(gunler) do
        simdi = onceki and g == onceki + 1 and simdi + 1 or 1
        if simdi > uzun then uzun = simdi end
        onceki = g
    end
    if not onceki or onceki < bugun - 1 then simdi = 0 end
    return uzun, simdi
end

local function oku() -- okuma kayıtları
    local yol = require("datastorage"):getSettingsDir() .. "/statistics.sqlite3"
    local db = require("lua-ljsqlite3/init").open(yol, "rw")
    local ok, t = pcall(function()
        local s, d = db:rowexec("SELECT count(*), sum(duration) FROM page_stat_data;")
        local g = db:exec("SELECT DISTINCT CAST(julianday(date(start_time, 'unixepoch', 'localtime')) AS INTEGER) FROM page_stat_data ORDER BY 1;")
        local bugun = db:rowexec("SELECT CAST(julianday(date('now', 'localtime')) AS INTEGER);")
        local gunler = {}
        for i, x in ipairs(g and g[1] or {}) do gunler[i] = tonumber(x) end
        local uzun, simdi = diziler(gunler, tonumber(bugun))
        return { sayfa = tonumber(s) or 0, sure = (tonumber(d) or 0) / 3600, gun = uzun, simdi = simdi }
    end)
    db:close()
    if not ok then error(t) end
    t.kitap = 0
    local BookList = require("ui/widget/booklist")
    for _, x in ipairs(require("readhistory").hist) do
        if not x.dim then
            local iyi, b = pcall(BookList.getBookInfo, x.file)
            if iyi and b and b.status == "complete" then t.kitap = t.kitap + 1 end
        end
    end
    return t
end

local function hesapla() -- her tür için değer, yıldız, yeni mi; toplam ve unvan
    local t = oku()
    local eski = G_reader_settings:readSetting("rm_odul") or {}
    local yazilan, sonuc, degisti = {}, { toplam = 0, yeni = 0, simdi = t.simdi }, false
    for i, x in ipairs(TUR) do
        local n = 0
        for _, e in ipairs(x.esik) do if t[x.ad] >= e then n = n + 1 end end
        local once = tonumber(eski[x.ad]) or 0
        if n < once then n = once end
        if n ~= tonumber(eski[x.ad]) then degisti = true end
        yazilan[x.ad] = n
        sonuc[i] = { tur = x, deger = t[x.ad], ilerleme = x.ad == "gun" and t.simdi or t[x.ad], -- gün dizisi kopunca baştan sayılır
             yildiz = n, yeni = n - once }
        sonuc.toplam, sonuc.yeni = sonuc.toplam + n, sonuc.yeni + n - once
    end
    for _, u in ipairs(UNVAN) do if sonuc.toplam >= u[1] then sonuc.unvan = u[2] end end
    sonuc.gorduldu = function() if degisti then G_reader_settings:saveSetting("rm_odul", yazilan) end end
    return sonuc
end

local function yazi(t, boy, renk, en, kalin)
    return TextWidget:new{ text = t, face = Font:getFace("cfont", boy), fgcolor = renk or SIYAH, max_width = en, bold = kalin, padding = 0 }
end
local function koy(w, bb, x, y) w:paintTo(bb, x, y); w:free() end
local function simge(bb, ad, x, y, b) koy(IconWidget:new{ icon = ad, width = b, height = b, alpha = true }, bb, x, y) end

-- Bir madalyanın kartı
local Kart = Widget:extend{}
function Kart:init() self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = px(104) } end
function Kart:getSize() return self.dimen end
function Kart:paintTo(bb, x, y)
    local d, o = self.dimen, self.odul
    d.x, d.y = x, y
    local T, n = o.tur, o.yildiz
    bb:paintRoundedRect(x, y, d.w, d.h, ACIK, px(12))
    local m = px(72)
    simge(bb, "rm.odul-" .. T.ad .. (n == 0 and "-bos" or ""), x + px(12), y + math.floor((d.h - m) / 2), m)
    local sol, sag = x + px(12) + m + px(14), x + d.w - px(16)
    local deger = yazi(sayi(o.deger) .. " " .. T.birim, 18, SIYAH, nil, true)
    local dw = deger:getSize().w
    koy(yazi(T.baslik, 18, SIYAH, sag - sol - dw - px(10)), bb, sol, y + px(9))
    koy(deger, bb, sag - dw, y + px(9))
    local yb = px(20)
    for i = 1, #T.esik do simge(bb, i <= n and "rm.yildiz" or "rm.yildiz-bos", sol + (i - 1) * (yb + px(5)), y + px(38), yb) end
    if o.yeni > 0 then
        local w = yazi("Yeni yıldız!", 15, BEYAZ, nil, true)
        local s = w:getSize()
        local en = s.w + px(18)
        bb:paintRoundedRect(sag - en, y + px(36), en, px(24), SIYAH, px(12))
        koy(w, bb, sag - en + px(9), y + px(36) + math.floor((px(24) - s.h) / 2))
    end
    -- sıradaki yıldıza ne kadar kaldı
    local cy, ck, en, hedef = y + px(67), px(5), sag - sol, T.esik[n + 1]
    bb:paintRoundedRect(sol, cy, en, ck, CIZGI, math.floor(ck / 2))
    local dolu = hedef and math.floor(en * math.min(1, o.ilerleme / hedef)) or en
    if dolu >= ck then bb:paintRoundedRect(sol, cy, dolu, ck, SIYAH, math.floor(ck / 2)) end
    local alt = "Bütün yıldızlar senin"
    if hedef then alt = "Sıradaki yıldıza " .. sayi(math.max(1, math.ceil(hedef - o.ilerleme))) .. " " .. T.birim .. " kaldı" end
    koy(yazi(alt, 15, KOYU, en), bb, sol, y + px(77))
end

local M = {}
package.loaded["rm_oduller"] = M

-- İstatistik penceresindeki satır; hata olursa nil, istatistik ödülsüz açılır
function M.satir(P, en, dokun)
    local ok, o = pcall(hesapla)
    if not ok then logger.warn("ödüller:", o); return end
    local w = P.dugmeler({ { text = "Ödüllerim   ·   " .. o.toplam .. " / 20 yıldız" .. (o.yeni > 0 and "   ·   Yeni!" or "") .. "  ›", callback = function() dokun(o) end } },
        en, { tur = "dolu", height = px(50), boy = 18 })
    return w
end

function M.ac(ui, P, o, geri)
    local en, p = P.en(), P.pencere{ ui = ui, name = "okuma_oduller" }
    local alt = o.toplam .. " / 20 yıldız"
    if o.simdi > 1 then alt = alt .. "   ·   " .. o.simdi .. " gündür üst üste okuyorsun" end
    local l = { P.baslik(o.unvan, alt, en, function() p:kapat(); geri() end), P.bosluk(12) }
    for i, x in ipairs(o) do
        if i > 1 then l[#l + 1] = P.bosluk(9) end
        l[#l + 1] = Kart:new{ width = en, odul = x }
    end
    p:kur(l):ac()
    o.gorduldu()
end
M.diziler, M.sayi = diziler, sayi
