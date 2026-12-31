-- Hafıza ve pil: pile dokununca çıkan kutudan "Hafıza" ile açılır; kitaplıkta ışık penceresinin saatinden de.
-- Kapatmak için bu dosyayı silin.
local KART = "/mnt/onboard"
local DETAY = { -- ad, klasörler
    { "Kitaplar", { "Kitaplar" } },
    { "Tefsirlerin hızlı kopyaları", { ".adds/hafif" } },
    { "Sistem ve hazır düzenler", { ".adds/koreader" } },
    { "Kobo'nun kendi dosyaları", { ".kobo", ".kobo-images" } },
}

local DataStorage = require("datastorage")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local TextWidget = require("ui/widget/textwidget")
local VerticalGroup = require("ui/widget/verticalgroup")
local Widget = require("ui/widget/widget")
local ffiUtil = require("ffi/util")
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local util = require("util")
local Screen = Device.screen
local function px(n) return Screen:scaleBySize(n) end
local KOYU = Blitbuffer.COLOR_GRAY_4 or Blitbuffer.COLOR_BLACK

local function boyut(b)
    if b >= 1e9 then return (string.format("%.1f GB", b / 1e9):gsub("%.", ",")) end
    return math.floor(b / 1e6 + 0.5) .. " MB"
end
local function sure(sn)
    local saat = sn / 3600
    if saat >= 48 then return math.floor(saat / 24 + 0.5) .. " gün" end
    if saat >= 1 then return math.floor(saat + 0.5) .. " saat" end
    return math.max(1, math.floor(sn / 60 + 0.5)) .. " dakika"
end

local function pil_bilgisi(fm)
    local pd = Device:getPowerDevice()
    local n = pd:getCapacity()
    local t = { yuzde = n }
    if pd:isCharged() then t.durum = "Şarj doldu"
    elseif pd:isCharging() then t.durum = "Şarj oluyor"
    else t.durum = "Pilde çalışıyor" end
    t.satir = {}
    local ok, hata = pcall(function() -- KOReader'ın pil istatistiği eklentisinden
        local s = fm and fm.batterystat and fm.batterystat:stat()
        if not s then return end
        s:accumulate()
        local time = require("ui/time")
        local function hiz(u) -- yeterince ölçüm yoksa tahmin yazma
            local sn = time.to_s(u.time)
            if u.percentage >= 3 and sn >= 1800 then return u.percentage / sn end
        end
        local sarjda = pd:isCharging() and not pd:isCharged()
        if sarjda then
            local h = hiz(s.charging)
            if h then t.satir[1] = { "Dolmasına", "yaklaşık " .. sure((100 - n) / h) } end
            return
        end
        if pd:isCharged() then return end
        local gecen = time.to_s(s.awake.time)
        if gecen >= 60 then t.satir[#t.satir + 1] = { "Şarjdan beri açık kaldığı süre", sure(gecen) } end
        local h, u = hiz(s.awake), hiz(s.sleeping)
        t.satir[#t.satir + 1] = { "Okuyarak kalan süre", h and "yaklaşık " .. sure(n / h) or "biraz kullanınca belli olur" }
        if u then t.satir[#t.satir + 1] = { "Uykuda bekleyerek", "yaklaşık " .. sure(n / u) } end
    end)
    if not ok then logger.warn("bilgi, pil:", hata) end
    return t
end

-- Klasör boyları arkada ölçülür (büyük kartta uzun sürebilir), son ölçüm saklanır: pencere hemen dolu açılır.
local OLCUM = DataStorage:getDataDir() .. "/cache/rm_hafiza.txt"
local function olcumu_oku() -- { ad, bayt }; hiç ölçülmediyse nil
    local f = io.open(OLCUM, "r")
    if not f then return end
    local t = {}
    for satir in f:lines() do
        local n, i = satir:match("^(%d+)\t(%d+)$")
        local x = i and DETAY[tonumber(i)]
        if x then t[#t + 1] = { x[1], tonumber(n) } end
    end
    f:close()
    return #t > 0 and t or nil
end
local function olc() -- ÇOCUK SÜREÇTE çalışır
    local t = {}
    for i, d in ipairs(DETAY) do
        local toplam
        for _, k in ipairs(d[2]) do
            local f = io.popen("du -sk " .. util.shell_escape({ KART .. "/" .. k }) .. " 2>/dev/null")
            local n = f and tonumber((f:read("*a") or ""):match("^(%d+)"))
            if f then f:close() end
            if n then toplam = (toplam or 0) + n * 1024 end
        end
        if toplam then t[#t + 1] = string.format("%.0f\t%d\n", toplam, i) end
    end
    local f = io.open(OLCUM .. ".yeni", "w")
    if f then
        f:write(table.concat(t))
        f:close()
        os.rename(OLCUM .. ".yeni", OLCUM)
    end
end
local olcen -- süren ölçümün süreci
local function arkada_olc(bitince)
    if olcen then return end
    local pid = ffiUtil.runInSubProcess(olc)
    if not pid then return end
    olcen = pid
    local function bak(kalan)
        if ffiUtil.isSubProcessDone(pid) then olcen = nil; bitince(); return end
        if kalan <= 0 then ffiUtil.terminateSubProcess(pid) end
        UIManager:scheduleIn(1, bak, kalan - 1)
    end
    UIManager:scheduleIn(0.5, bak, 180)
end

-- Tonlu tek çubuk: siyahtan griye kategoriler, boş yer beyaz
local TON = { Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_GRAY_5 or KOYU, Blitbuffer.COLOR_DARK_GRAY, Blitbuffer.COLOR_GRAY or KOYU, Blitbuffer.COLOR_LIGHT_GRAY or KOYU }
local Cubuk = Widget:extend{}
function Cubuk:init() self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = px(24) } end
function Cubuk:getSize() return self.dimen end
function Cubuk:paintTo(bb, x, y)
    local w, h, c, r = self.dimen.w, self.dimen.h, math.max(2, px(1.2)), px(7)
    self.dimen.x, self.dimen.y = x, y
    bb:paintRoundedRect(x, y, w, h, Blitbuffer.COLOR_BLACK, r)
    bb:paintRoundedRect(x + c, y + c, w - 2 * c, h - 2 * c, Blitbuffer.COLOR_WHITE, r - c)
    local pay, yol = c + px(3), nil
    yol = w - 2 * pay
    local once = 0
    for i, p in ipairs(self.paylar) do
        local son = math.min(yol, once + math.max(px(3), math.floor(yol * p + 0.5)))
        if son > once then bb:paintRect(x + pay + once, y + pay, math.max(1, son - once - px(1)), h - 2 * pay, TON[i]) end
        once = son
    end
end
-- renk kutucuğu, ad, sağda boyu
local Kalem = Widget:extend{ boy = 34 }
function Kalem:init() self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = px(self.boy) } end
function Kalem:getSize() return self.dimen end
function Kalem:paintTo(bb, x, y)
    local d, sol = self.dimen, x
    d.x, d.y = x, y
    local function yaz(t, boy, kalin, en) return TextWidget:new{ text = t, face = Font:getFace("cfont", boy), bold = kalin, padding = 0, max_width = en, fgcolor = kalin and Blitbuffer.COLOR_BLACK or KOYU } end
    if self.ton then
        local k = px(14)
        local ky = y + math.floor((d.h - k) / 2)
        bb:paintRoundedRect(x, ky, k, k, Blitbuffer.COLOR_BLACK, px(3))
        bb:paintRoundedRect(x + 2, ky + 2, k - 4, k - 4, self.ton, px(2))
        sol = x + k + px(10)
    end
    local b = yaz(self.sag or "", self.punto or 17, true)
    local bw = b:getSize().w
    local a = yaz(self.text, self.punto or 17, self.kalin, x + d.w - bw - px(10) - sol)
    a:paintTo(bb, sol, y + math.floor((d.h - a:getSize().h) / 2)); a:free()
    b:paintTo(bb, x + d.w - bw, y + math.floor((d.h - b:getSize().h) / 2)); b:free()
end

local function hafiza_kolu(P, en, disk, detay)
    local g = VerticalGroup:new{ align = "left" }
    if not (disk and disk.total and disk.available and disk.total > 0) then
        g[1] = Kalem:new{ width = en, text = "Hafıza bilgisi okunamadı" }
        return g
    end
    local dolu = disk.total - disk.available
    g[#g + 1] = Kalem:new{ width = en, boy = 36, punto = 20, kalin = true, text = "Hafıza", sag = boyut(disk.available) .. " boş" }
    g[#g + 1] = P.bosluk(4)
    local liste, toplam = {}, 0
    for _, x in ipairs(detay or {}) do liste[#liste + 1] = x; toplam = toplam + x[2] end
    if detay and dolu - toplam > 5e7 then liste[#liste + 1] = { "Diğer", dolu - toplam } end
    local paylar = {}
    for i, x in ipairs(liste) do paylar[i] = x[2] / disk.total end
    if not detay then paylar[1] = dolu / disk.total end
    g[#g + 1] = Cubuk:new{ width = en, paylar = paylar }
    g[#g + 1] = P.bosluk(6)
    for i, x in ipairs(liste) do g[#g + 1] = Kalem:new{ width = en, ton = TON[i], text = x[1], sag = boyut(x[2]) } end
    if not detay then g[#g + 1] = Kalem:new{ width = en, text = "Neyin ne kadar yer tuttuğu ölçülüyor…" } end
    g[#g + 1] = Kalem:new{ width = en, text = boyut(disk.total) .. " kartın " .. boyut(dolu) .. " kadarı dolu" }
    return g
end

package.loaded["rm_bilgi_ac"] = function(ui)
    local P = package.loaded["rm_pencere"] -- 2-pencere.lua
    if not P then return end
    local ok, disk = pcall(util.diskUsage, KART)
    disk = ok and disk or nil
    local pil, detay = pil_bilgisi(ui), olcumu_oku()
    local hazir
    local h = package.loaded["rm_hazirla"] -- 2-hazirla.lua
    if not (ui and ui.document) and type(h) == "table" and h.durum then
        local iyi, n, hepsi = pcall(h.durum)
        if iyi and n and hepsi > 0 then hazir = { n, hepsi } elseif not iyi then logger.warn("bilgi, hazırlık:", n) end
    end
    local p = P.pencere{ yer = "ust", ui = ui, name = "rm_hafiza" }
    local function doldur()
        local yan, ara = Screen:getWidth() > Screen:getHeight(), px(36) -- yan ekranda hafıza solda, pil sağda
        local en = yan and math.floor((P.en() - ara) / 2) or P.en()
        local g = VerticalGroup:new{ align = "left" }
        g[#g + 1] = Kalem:new{ width = en, boy = 36, punto = 20, kalin = true, text = "Pil", sag = "%" .. pil.yuzde }
        g[#g + 1] = Kalem:new{ width = en, text = pil.durum }
        for _, x in ipairs(pil.satir) do g[#g + 1] = Kalem:new{ width = en, text = x[1], sag = x[2] } end
        g[#g + 1] = P.bosluk(8)
        local l = {}
        if hazir then
            local bitti = hazir[1] >= hazir[2]
            l[#l + 1] = { "Hızlı açılan büyük kitaplar", bitti and "Hepsi hazır" or hazir[1] .. " / " .. hazir[2], function()
                if not bitti then p:kapat(); h.sor() end
            end }
        end
        local uyku = package.loaded["rm_uyku"] -- 2-uyku.lua
        if uyku then
            l[#l + 1] = { "Uyku ekranında bilgi", uyku.acik() and "Açık" or "Kapalı", function() uyku.degistir(); doldur(); p:yenile() end }
            local ayet = package.loaded["rm_gunun_ayeti"] -- 2-gunun-ayeti.lua
            if ayet and uyku.acik() then
                l[#l + 1] = { "Uykuda günün âyeti", ayet.ad(), function() ayet.degistir(); doldur(); p:yenile() end }
            end
            local soz = package.loaded["rm_notlar"] -- 2-notlar.lua
            if soz and uyku.acik() and not (ayet and ayet.ad() == "Her uykuda") then -- her uykuda âyet çıkıyorsa cümleye sıra gelmez
                l[#l + 1] = { "Uykuda altını çizdiklerin", soz.acik() and "Açık" or "Kapalı", function() soz.degistir(); doldur(); p:yenile() end }
            end
        end
        for i, x in ipairs(l) do g[#g + 1] = P.satir{ text = x[1], sag = x[2], width = en, height = px(42), son = i == #l, callback = x[3] } end
        local sol = hafiza_kolu(P, en, disk, detay)
        p:kur(yan and { HorizontalGroup:new{ align = "top", sol, HorizontalSpan:new{ width = ara }, g } } or { sol, P.bosluk(14), g })
    end
    doldur()
    p:ac()
    arkada_olc(function() -- ölçüm bitti: pencere hâlâ açıksa tazele
        local yeni = olcumu_oku()
        if p.kapandi or not yeni then return end
        local once = p.dimen
        detay = yeni
        doldur()
        if p.dimen.h < once.h then UIManager:setDirty("all", "ui", once) else p:yenile() end
    end)
end
package.loaded["rm_hafiza_bos"] = function() -- 2-okuma-cubugu.lua: pil kutusundaki satır
    local ok, d = pcall(util.diskUsage, KART)
    return ok and d and d.available and boyut(d.available) .. " boş" or nil
end
