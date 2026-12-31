-- Çizgi roman ve resim sayfalarını büyüterek okuma. Sağ alt köşedeki + büyütür, − küçültür; en küçükte − tam sayfaya döner.
-- Sayfaya basılı tutmak, iki parmakla açmak ve çubuktaki "Büyüt" de aynı işi yapar.
-- Büyükken dokunmak sıradaki bölüme, sayfa bitince sonraki sayfaya geçer; sürüklemek resmi kaydırır; ortaya dokununca sayfa çubuğu ve seçenekler çıkar (2-pencere.lua).
-- Kareleri ayrılabilen sayfada dokundukça tek tek kareler gelir; ayrılamayan sayfa parça parça okunur ("Kare kare" ile kapanır).
-- "Yan çevir": sayfa ekranın enine oturur, yazılar yaklaşık 1,4 kat büyür; dokundukça kare satırları kesilmeden aşağı inilir.
-- "Okuma ayarı": tutuş, okuma biçimi, yön, çizgiler. Tutuş, biçim ve çizgi ayarı bütün çizgi romanlarda ortaktır; yön kitaba özeldir.
-- Ekran yalnız resim penceresi açıkken döner, kapanınca kitap eski hâline döner.
-- KOReader'ın kendi resim ekranını kullanır. Kapatmak için bu dosyayı silin.
local BOYLAR = { 1.7, 2.1, 2.7 } -- sayfanın ekrana sığmış hâlinin kaç katı
local YAN_BOYLAR = { 1, 1.3, 1.7 } -- yan tutarken: sayfa eninin ekrana sığmış hâlinin kaç katı
local BELIRGIN = { { "Normal" }, { "Belirgin", 24, 232 }, { "Çok belirgin", 52, 205 } } -- bu tondan koyusu siyah, bu tondan açığı beyaz
local ORTA = { 0.3, 0.7, 0.25, 0.75 } -- seçenekleri açan bölge
local KARE_EN = 540 -- kareler sayfanın bu genişliğe küçültülmüş hâlinde aranır
local IPUCU = "Dokun: ilerle  ·  + büyütür  ·  − küçültür"

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Document = require("document/document")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local ImageViewer = require("ui/widget/imageviewer")
local Notification = require("ui/widget/notification")
local ReaderUI = require("apps/reader/readerui")
local RenderImage = require("ui/renderimage")
local Font = require("ui/font")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local Screen = Device.screen
local function px(n) return Screen:scaleBySize(n) end

-- Yan tutma. dik: ekran döndürülmeden önceki yönü ve ölçüsü; kitabın kendisi hep bu ölçüde kalır.
local dik
local function sayfa_eni() return dik and dik.w or Screen:getWidth() end
local function sayfa_boyu() return dik and dik.h or Screen:getHeight() end
local function yan_ayari() -- 1: yan, 3: ters yan, nil: dik
    local n = tonumber(G_reader_settings:readSetting("rm_buyut_yan"))
    return (n == 1 or n == 3) and n or nil
end
local function dike_don()
    if not dik then return end
    local d = dik
    dik = nil
    Device.orig_rotation_mode = nil
    Screen:setRotationMode(d.mod)
    return true
end
local function yana_don()
    local n = yan_ayari()
    if not n or dik or Screen:getWidth() > Screen:getHeight() then return end -- bütün cihaz zaten yansa dokunma
    local d = { mod = Screen:getRotationMode(), w = Screen:getWidth(), h = Screen:getHeight() }
    Screen:setRotationMode((d.mod + n) % 4)
    if Screen:getWidth() ~= d.h then -- dönmediyse dik okumaya devam
        Screen:setRotationMode(d.mod)
        return
    end
    dik = d
end
-- ekran yan dururken kitap kaydedilir ya da KOReader kapanırsa "yan" diye hatırlanmasın
local tamam_mi, hata_ = pcall(function()
    local V = require("apps/reader/modules/readerview")
    local kaydet = V.onSaveSettings
    function V:onSaveSettings(...)
        local s = kaydet(self, ...)
        if dik and self.document and self.document.configurable and self.document.configurable.rotation_mode then
            self.document.configurable.rotation_mode = dik.mod
        end
        return s
    end
    local cik = Device.exit
    function Device:exit(...)
        pcall(dike_don)
        return cik(self, ...)
    end
end)
if not tamam_mi then logger.warn("büyüt, yan tutma koruması:", hata_) end

-- sağ alt köşedeki yuvarlak + ve − (iki=false: yalnız +). Dokunma payı çizimden geniştir.
local CAP, PAY = px(19), px(14)
local function yerler(iki)
    local y, x = Screen:getHeight() - PAY - CAP - px(22), Screen:getWidth() - PAY - CAP -- alttaki bilgi satırının üstünde
    return { { x, y, 1 }, iki and { x - 2 * CAP - PAY, y, -1 } or nil }
end
local function dugmeleri_ciz(bb, iki)
    local k, u = math.max(2, px(1.6)), px(9)
    for _, d in ipairs(yerler(iki)) do
        bb:paintCircle(d[1], d[2], CAP, Blitbuffer.COLOR_BLACK)
        bb:paintCircle(d[1], d[2], CAP - math.max(1, px(1)), Blitbuffer.COLOR_WHITE)
        bb:paintRect(d[1] - u, d[2] - math.floor(k / 2), 2 * u, k, Blitbuffer.COLOR_BLACK)
        if d[3] > 0 then bb:paintRect(d[1] - math.floor(k / 2), d[2] - u, k, 2 * u, Blitbuffer.COLOR_BLACK) end
    end
end
local function dugme_bul(pos, iki) -- 1: +, -1: −
    for _, d in ipairs(yerler(iki)) do
        if math.abs(pos.x - d[1]) <= CAP + PAY / 2 and math.abs(pos.y - d[2]) <= CAP + PAY then return d[3] end
    end
end

-- Bu sayfa büyütülebilir mi: epub'da sayfanın çoğu resimse, cbz ve pdf'de her zaman
local function olur(ui)
    local doc = ui.document
    if not doc then return false end
    if ui.paging then return doc.configurable.text_wrap ~= 1 end
    if not ui.rolling or ui.view.view_mode ~= "page" then return false end
    local _, oran = doc:getDrawnImagesStatistics()
    return (oran or 0) >= 0.5
end
local function cizgi_dosyasi(ui) return ui.paging and (ui.document.file or ""):lower():match("%.cb%w$") ~= nil end

-- renkli resim siyah beyaz ekranda dört kat yer kaplamasın
local function grilestir(bb)
    local t = bb:getType()
    if Screen:isColorEnabled() or (t ~= Blitbuffer.TYPE_BBRGB32 and t ~= Blitbuffer.TYPE_BBRGB24) then return bb end
    local w, h = bb:getWidth(), bb:getHeight()
    local y = Blitbuffer.new(w, h, Blitbuffer.TYPE_BB8)
    y:fill(Blitbuffer.COLOR_WHITE)
    if t == Blitbuffer.TYPE_BBRGB32 then y:pmulalphablitFrom(bb, 0, 0, 0, 0, w, h) else y:blitFrom(bb, 0, 0, 0, 0, w, h) end
    bb:free()
    return y
end
-- büyümenin ölçüldüğü taban: dikte sayfayı ekrana sığdıran ölçek, yanda sayfanın enini. Yan yana iki sayfada tek sayfaya göre.
local function sigdir(w, h)
    if w > h * 1.1 then w = w / 2 end
    if dik then return Screen:getWidth() / w end
    return math.min(Screen:getWidth() / w, Screen:getHeight() / h)
end
-- gri tonları ve soluk yazıyı siyah beyaza yaklaştırır
local function belirgin(bb)
    local b = BELIRGIN[tonumber(G_reader_settings:readSetting("rm_buyut_belirgin")) or 1]
    if not b or not b[2] or bb:getType() ~= Blitbuffer.TYPE_BB8 then return bb end
    local iyi, hata = pcall(function()
        local ffi = require("ffi")
        local w, h, adim = tonumber(bb.w), tonumber(bb.h), tonumber(bb.stride)
        local T = ffi.new("uint8_t[256]")
        for i = 0, 255 do T[i] = math.max(0, math.min(255, math.floor((i - b[2]) * 255 / (b[3] - b[2]) + 0.5))) end
        local v = ffi.cast("uint8_t*", bb.data)
        for y = 0, h - 1 do
            local satir = v + y * adim
            for x = 0, w - 1 do satir[x] = T[satir[x]] end
        end
    end)
    if not iyi then logger.warn("büyüt, belirginlik:", hata) end
    return bb
end
local function sayfa_resmi(ui, no)
    local doc, bb = ui.document, nil
    if ui.paging then
        no = no or ui:getCurrentPage()
        local b = Document.getPageDimensions(doc, no, 1, 0)
        local en = b.w > b.h * 1.1 and b.w / 2 or b.w
        local kat = math.min(sayfa_eni() / en, sayfa_boyu() / b.h) * 2
        local alan = Geom:new{ x = 0, y = 0, w = b.w, h = b.h }
        alan.scaled_rect = doc:transformRect(alan, kat, 0)
        local r = Document.renderPage(doc, no, alan, kat, 0, 1.0, 1.0, true).bb -- önbelleğin malı, kopyası alınır
        local k
        if doc.configurable.trim_page == 1 then -- boş kenarlar büyütülmesin
            local iyi, q = pcall(doc.getPageBBox, doc, no)
            local pay = 0.01 * b.w
            if iyi and q and q.x1 - q.x0 > b.w * 0.5 and q.y1 - q.y0 > b.h * 0.5 then
                local x, y = math.max(0, q.x0 - pay), math.max(0, q.y0 - pay)
                k = { x = math.floor(x * kat), y = math.floor(y * kat) }
                k.w = math.min(r:getWidth() - k.x, math.floor((math.min(b.w, q.x1 + pay) - x) * kat))
                k.h = math.min(r:getHeight() - k.y, math.floor((math.min(b.h, q.y1 + pay) - y) * kat))
            end
        end
        if k and k.w > 0 and k.h > 0 then
            bb = Blitbuffer.new(k.w, k.h, r:getType())
            bb:blitFrom(r, 0, 0, k.x, k.y, k.w, k.h)
        else
            bb = r:copy()
        end
    else
        for _, o in ipairs({ { 0.5, 0.5 }, { 0.5, 0.25 }, { 0.5, 0.75 } }) do
            bb = doc:getImageFromPosition(Geom:new{ x = math.floor(sayfa_eni() * o[1]), y = math.floor(sayfa_boyu() * o[2]) }, false, false)
            if bb then break end
        end
        if bb and (bb:getWidth() < 300 or bb:getHeight() < 300) then bb:free(); bb = nil end -- süs, küçük çizim
    end
    return bb and belirgin(grilestir(bb))
end

-- Sayfadaki kareleri bulur: sayfanın küçültülmüş hâlinde, kareler arasındaki boş şeritlerden böler.
-- Kareleri iç içe geçmiş sayfada birşey bulamaz; o sayfa eskisi gibi parça parça okunur. al(x, y): 0-255
local function kareleri_bul(al, w, h, manga)
    local v, say = {}, {}
    for i = 0, 255 do say[i] = 0 end
    for y = 0, h - 1 do
        local s = {}
        for x = 0, w - 1 do local p = al(x, y); s[x] = p; say[p] = say[p] + 1 end
        v[y] = s
    end
    local function dilim(oran) -- karanlıktan aydınlığa, sayfanın bu oranı hangi tonda
        local n = 0
        for i = 0, 255 do n = n + say[i]; if n >= oran * w * h then return i end end
        return 255
    end
    local G = math.max(2, math.floor(h * 0.006))
    local EN_W, EN_H = w * 0.16, h * 0.09
    local function dene(zemin, egim) -- egim: taramadaki hafif eğrilik (en boyunca kaç kat kayma)
        local T = { [0] = {} } -- T[y][x]: sol üst köşeye kadar dolu nokta sayısı
        for x = 0, w do T[0][x] = 0 end
        for y = 1, h do
            local s, u, r, n = { [0] = 0 }, T[y - 1], v[y - 1], 0
            if not egim then
                for x = 1, w do
                    if math.abs(r[x - 1] - zemin) > 48 then n = n + 1 end
                    s[x] = u[x] + n
                end
            else
                local yana = math.floor((h / 2 - y) * egim + 0.5)
                for x = 1, w do
                    local satir, xx = v[y - 1 + math.floor((x - w / 2) * egim + 0.5)], x - 1 + yana
                    if satir and xx >= 0 and xx < w and math.abs(satir[xx] - zemin) > 48 then n = n + 1 end
                    s[x] = u[x] + n
                end
            end
            T[y] = s
        end
        local function dolu(x0, y0, x1, y1) return T[y1][x1] - T[y0][x1] - T[y1][x0] + T[y0][x0] end
        local L = {}
        -- İnce ya da üstüne balon taşmış aralık: az kirli bir şerit, iki yanında da kare kenarının çizgisi varsa sayılır
        local function gevsek(a, b, sayi, uz)
            local P, bas, i = {}, a, a
            local az, cizgi, taban = uz * 0.1, uz * 0.72, uz * 0.45
            while i < b do
                if sayi(i) <= az then
                    local j = i
                    while j < b and sayi(j) <= az do j = j + 1 end
                    if i > a and j < b and j - i >= 2 and j - i <= h * 0.05 then
                        local o, s = 0, 0
                        for k = 1, 4 do
                            if i - k >= a then o = math.max(o, sayi(i - k)) end
                            if j - 1 + k < b then s = math.max(s, sayi(j - 1 + k)) end
                        end
                        if math.max(o, s) >= cizgi and math.min(o, s) >= taban then
                            P[#P + 1] = { bas, i }
                            bas = j
                        end
                    end
                    i = j
                else
                    i = i + 1
                end
            end
            P[#P + 1] = { bas, b }
            return P
        end
        local function dilimle(a, b, sayi, en_az, uz) -- boş şeritlerle bölünmüş parçalar: { baş, son }
            local P, bas, bos = {}, a, 0
            for i = a, b do
                if i < b and sayi(i) <= 1 then
                    bos = bos + 1
                else
                    if bos >= G and i < b then
                        P[#P + 1] = { bas, i - bos }
                        bas = i
                    end
                    bos = 0
                end
            end
            P[#P + 1] = { bas, b }
            if #P == 1 then P = gevsek(a, b, sayi, uz) end
            while #P > 1 do -- yazı satırı, sayfa no gibi küçük parçalar yakınındakine katılır
                local k, en = nil, en_az
                for i, p in ipairs(P) do if p[2] - p[1] < en then k, en = i, p[2] - p[1] end end
                if not k then break end
                local o = P[k - 1] and P[k][1] - P[k - 1][2] or math.huge
                local s = P[k + 1] and P[k + 1][1] - P[k][2] or math.huge
                local i = o <= s and k - 1 or k
                P[i][2] = P[i + 1][2]
                table.remove(P, i + 1)
            end
            return P
        end
        local function bol(x0, y0, x1, y1, derin)
            while y0 < y1 and dolu(x0, y0, x1, y0 + 1) <= 1 do y0 = y0 + 1 end
            while y1 > y0 and dolu(x0, y1 - 1, x1, y1) <= 1 do y1 = y1 - 1 end
            while x0 < x1 and dolu(x0, y0, x0 + 1, y1) <= 1 do x0 = x0 + 1 end
            while x1 > x0 and dolu(x1 - 1, y0, x1, y1) <= 1 do x1 = x1 - 1 end
            if x1 <= x0 or y1 <= y0 then return end
            if derin < 6 then
                local P = dilimle(y0, y1, function(y) return dolu(x0, y, x1, y + 1) end, EN_H, x1 - x0)
                if #P > 1 then
                    for _, p in ipairs(P) do bol(x0, p[1], x1, p[2], derin + 1) end
                    return
                end
                P = dilimle(x0, x1, function(x) return dolu(x, y0, x + 1, y1) end, EN_W, y1 - y0)
                if #P > 1 then
                    local ilk, S = #L, {}
                    for i = 1, #P do
                        local p, bas = P[manga and #P + 1 - i or i], #L
                        bol(p[1], y0, p[2], y1, derin + 1)
                        S[i] = {}
                        for k = bas + 1, #L do S[i][#S[i] + 1] = L[k] end
                    end
                    -- sütunların kareleri yan yana denk geliyorsa sütun sütun değil satır satır okunur
                    local denk = #S[1] > 1
                    for i = 2, #S do
                        denk = denk and #S[i] == #S[1]
                        for k = 1, denk and #S[1] or 0 do
                            local a, b = S[1][k], S[i][k]
                            local ortak = math.min(a.y + a.h, b.y + b.h) - math.max(a.y, b.y)
                            denk = denk and ortak > 0.7 * math.max(a.h, b.h)
                        end
                    end
                    if denk then
                        for k = 1, #S[1] do
                            for i = 1, #S do ilk = ilk + 1; L[ilk] = S[i][k] end
                        end
                    end
                    return
                end
            end
            L[#L + 1] = { x = math.max(0, x0 - 2) / w, y = math.max(0, y0 - 2) / h, w = (math.min(w, x1 + 2) - math.max(0, x0 - 2)) / w, h = (math.min(h, y1 + 2) - math.max(0, y0 - 2)) / h }
        end
        bol(0, 0, w, h, 0)
        return L
    end
    local ak, kara = dilim(0.95), dilim(0.03)
    local L = ak >= 150 and dene(ak) or {}
    if #L < 3 and kara <= 60 then -- kareler arası siyah da olabilir: hangisi daha çok kare bulursa
        local K = dene(kara)
        if #K > #L and #K <= 14 then L = K end
    end
    if #L < 3 and h > w then -- hâlâ bulunamadıysa sayfa hafif eğri taranmış olabilir
        for _, e in ipairs({ 0.006, -0.006, 0.013, -0.013 }) do
            local K = dene(ak >= 150 and ak or kara, e)
            local alan, kucuk = 0, false -- yazılı sayfada satır araları kare sanılmasın: kareler sayfayı örtmeli, ufak parça olmamalı
            for _, k in ipairs(K) do
                alan = alan + k.w * k.h
                kucuk = kucuk or k.w < 0.2 or k.h < 0.14
            end
            if #K >= 4 and #K > #L + 1 and #K <= 14 and alan > 0.68 and not kucuk then
                local pay = math.abs(e) * 0.5
                for _, k in ipairs(K) do -- kaydırılmış yerden asıl yere, köşeler dışarıda kalmasın
                    local mx, my = k.x + k.w / 2, k.y + k.h / 2
                    local dx, dy = (0.5 - my) * e * h / w, (mx - 0.5) * e * w / h
                    local x0, y0 = math.max(0, k.x + dx - pay * k.h * h / w), math.max(0, k.y + dy - pay * k.w * w / h)
                    k.w = math.min(1, k.x + k.w + dx + pay * k.h * h / w) - x0
                    k.h = math.min(1, k.y + k.h + dy + pay * k.w * w / h) - y0
                    k.x, k.y = x0, y0
                end
                L = K
                break
            end
        end
    end
    if #L < 2 or #L > 14 then return end
    return L
end
local function sayfanin_kareleri(bb, manga) -- ikinci sonuç: kareler tek tek gösterilince yeterince büyüyor mu
    local w, h = bb:getWidth(), bb:getHeight()
    if w > h * 1.1 or w < KARE_EN then return end -- yan yana iki sayfa, küçük resim
    local kw, kh = KARE_EN, math.floor(KARE_EN * h / w)
    local once = os.clock()
    local iyi, L = pcall(function()
        local k = RenderImage:scaleBlitBuffer(bb, kw, kh, false) -- false: asıl resim silinmesin, sayfa olarak kullanılıyor
        local oku = function(x, y) return k:getPixel(x, y):getColor8().a end
        pcall(function() -- gri resimde noktalar doğrudan okunur, çok daha hızlı
            if k:getType() ~= Blitbuffer.TYPE_BB8 or k:getRotation() ~= 0 or k:getInverse() ~= 0 then return end
            local d, adim = require("ffi").cast("uint8_t*", k.data), tonumber(k.stride)
            oku = function(x, y) return d[y * adim + x] end
        end)
        local tamam, L = pcall(kareleri_bul, oku, kw, kh, manga)
        if k ~= bb then k:free() end
        if not tamam then error(L, 0) end
        return L
    end)
    if not iyi then logger.warn("kare bulma:", L); return end
    logger.info("kare bulma:", L and #L or 0, "kare,", math.floor((os.clock() - once) * 1000), "ms")
    if not L then return end
    local f, sigan = sigdir(w, h), 0
    for _, k in ipairs(L) do
        k.x, k.y, k.w, k.h = math.floor(k.x * w), math.floor(k.y * h), math.floor(k.w * w), math.floor(k.h * h)
        k.uyan = math.min(Screen:getWidth() / k.w, Screen:getHeight() / k.h) * 0.98 / f -- ekrana sığınca sayfaya göre kaç kat
        if k.uyan >= (dik and YAN_BOYLAR or BOYLAR)[1] * (dik and 1.15 or 0.85) then sigan = sigan + 1 end
    end
    return L, sigan * 2 >= #L -- değilse kareler zaten sayfa eninde: parça parça okumak daha büyük gösterir
end
-- üst üste binen kareler aynı satırdadır: { baş, son }
local function satirlar_yap(L)
    if not L then return end
    local K, S = {}, {}
    for i, k in ipairs(L) do K[i] = { k.y, k.y + k.h } end
    table.sort(K, function(a, b) return a[1] < b[1] end)
    for _, k in ipairs(K) do
        local s = S[#S]
        if s and k[1] < s[2] - (s[2] - s[1]) * 0.08 then s[2] = math.max(s[2], k[2]) else S[#S + 1] = k end
    end
    return S
end

local Buyut = ImageViewer:extend{ name = "rm_buyut", fullscreen = true, with_title_bar = false, image_disposable = true }
local acik
function Buyut:onCloseWidget()
    if acik == self then acik = nil end
    if self._hazirla then UIManager:unschedule(self._hazirla) end
    if self.sonraki then self.sonraki.bb:free(); self.sonraki = nil end
    if self.tam then self.tam:free(); self.tam = nil end
    if self.sayac then self.sayac:free(); self.sayac = nil end
    local dondu = dike_don() -- alttaki kitap çizilmeden önce
    local s = ImageViewer.onCloseWidget(self)
    if dondu then
        self.main_frame.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
        UIManager:setDirty("all", "full")
    end
    return s
end
function Buyut:manga() return self.ui.doc_settings:isTrue("rm_manga") end

-- çizgi roman mu: cbz ya da bütün sayfaları resim olan epub (yazılı kitabın kapağı sayılmaz)
local function cizgi_roman(ui)
    if ui.paging then return cizgi_dosyasi(ui) end
    if ui._rm_cizgi == nil then
        if not ui.document._loaded then return false end -- yüklenmemiş kitabın içini okumak KOReader'ı çökertir
        local ok, t = pcall(function() return ui.document:getDocumentFileContent("OEBPS/content.opf") end)
        ui._rm_cizgi = ok and type(t) == "string" and t:find("pre-paginated", 1, true) ~= nil
    end
    return ui._rm_cizgi
end
local function buyuk_yaz(ui, acik_mi) -- yeni açılan çizgi roman da en son okunan biçimde açılsın
    ui.doc_settings:saveSetting("rm_buyuk", acik_mi)
    if cizgi_roman(ui) then G_reader_settings:saveSetting("rm_buyuk_son", acik_mi) end
end
-- kullanıcı tam sayfaya dönmek istedi: kitap bir daha açılınca da tam sayfa açılsın
function Buyut:tam_sayfa()
    buyuk_yaz(self.ui, false)
    return self:onClose()
end
-- cbz ve pdf: okurken sonraki sayfa arkada hazırlanır, geçerken beklenmez
function Buyut:hazirla()
    if not self.ui.paging then return end
    if self._hazirla then UIManager:unschedule(self._hazirla) end
    self._hazirla = function()
        local ui = self.ui
        if acik ~= self or ReaderUI.instance ~= ui then return end
        local no = ui:getCurrentPage() + 1
        if no > ui.document:getPageCount() or (self.sonraki and self.sonraki.no == no) then return end
        if self.sonraki then self.sonraki.bb:free(); self.sonraki = nil end
        local iyi, bb = pcall(sayfa_resmi, ui, no)
        if iyi and bb then self.sonraki = { no = no, bb = bb } end
    end
    UIManager:scheduleIn(0.7, self._hazirla)
end

-- Kare kare: ekrandaki resim (image) sayfadan kesilmiş tek karedir, sayfanın bütünü tam'da durur.
-- Dikte kare kare, yanda satır satır başlar; seçim ikisi için ayrı hatırlanır.
local function kare_acik()
    if dik then return G_reader_settings:isTrue("rm_yan_kare") end
    return not G_reader_settings:isTrue("rm_kare_kapali")
end
local function kare_sec(evet)
    if dik then G_reader_settings:saveSetting("rm_yan_kare", evet) else G_reader_settings:saveSetting("rm_kare_kapali", not evet) end
end
local function boylar() return dik and YAN_BOYLAR or BOYLAR end
local function kat_adi() return dik and "rm_buyut_kat_yan" or "rm_buyut_kat" end
local function kare_kes(tam, k)
    local y = Blitbuffer.new(k.w, k.h, tam:getType())
    y:blitFrom(tam, 0, 0, k.x, k.y, k.w, k.h)
    return y
end
function Buyut:kare_olcek(k) -- kare ekrana sığınca yazı yeterince büyüyorsa öyle, geniş karede seçilen boy
    local kat = k.uyan >= self.kat * 0.85 and math.min(k.uyan, 3) or self.kat
    return self.sigan * kat
end
function Buyut:resim_koy(bb, olcek)
    self:_clean_image_wg()
    if self.image ~= self.tam then self.image:free() end
    self.image = bb
    self._min_scale_factor, self._max_scale_factor = nil, nil
    self.scale_factor = olcek
    self:update()
end
function Buyut:kare_goster(no, yon)
    local k = self.kareler[no]
    self.kare = no
    self:resim_koy(kare_kes(self.tam, k), self:kare_olcek(k))
    local L = self:duraklar()
    self:git((yon or 1) > 0 and L[1] or L[#L])
end
function Buyut:kareleri_ayarla(bb) -- kare kare okunacaksa kareleri verir; yanda satırların yerini de saklar
    self.kareler, self.satirlar = nil, nil
    if not dik and not kare_acik() then return end
    local L, uygun = sayfanin_kareleri(bb, self:manga())
    if dik then self.satirlar = satirlar_yap(L) end
    if kare_acik() and uygun then self.kareler = L end
    return self.kareler
end
-- yeni sayfa: bb artık bu pencerenindir
function Buyut:sayfa_koy(bb, yon)
    local eski = self.tam
    self.sigan = sigdir(bb:getWidth(), bb:getHeight())
    self.butun = nil
    local L = self:kareleri_ayarla(bb)
    if L then
        self.tam = bb
        self:kare_goster(yon > 0 and 1 or #L, yon)
    else
        self.tam, self.kare = nil, nil
        self:resim_koy(bb, self.sigan * self.kat)
        local D = self:duraklar()
        self:git(yon > 0 and D[1] or D[#D])
    end
    if eski then eski:free() end
end
-- aynı sayfa, kareler açılıp kapanınca ya da okuma yönü değişince baştan
function Buyut:yeniden()
    local bb = self.tam
    if bb then
        self.tam = nil
    else
        bb = self.image:copy()
    end
    self:sayfa_koy(bb, 1)
end

-- büyütülmüş sayfada sırayla bakılacak yerler
function Buyut:duraklar()
    local r, L = self._image_wg, {}
    r:getSize() -- ölçüler ancak çizim hazırlanınca belli olur
    local W, H, w, h = r.width, r.height, r._bb_w, r._bb_h
    local function dizi(bas, boy, ekran, tam) -- bir yönde: aralarında az bir pay kalacak biçimde eşit adımlar
        if tam <= ekran then return { math.floor((tam - ekran) / 2) } end
        if boy <= ekran then return { math.max(0, math.min(tam - ekran, math.floor(bas + (boy - ekran) / 2))) } end
        local n = 1 + math.max(1, math.ceil((boy - ekran) / (ekran * 0.92) - 0.02))
        local t = {}
        for i = 0, n - 1 do t[#t + 1] = math.floor(bas + (boy - ekran) * i / (n - 1)) end
        return t
    end
    local yarimlar = not self.kareler and w > h * 1.1 and { { 0, w / 2 }, { w / 2, w / 2 } } or { { 0, w } }
    local ters = self:manga()
    local satirlar = dizi(0, h, H, h)
    if self.satirlar and not self.kareler and h > H then -- yanda: kare satırları ortadan kesilmesin
        local f, G = h / self.image:getHeight(), {}
        for _, k in ipairs(self.satirlar) do
            local a, b = k[1] * f, k[2] * f
            local g = G[#G]
            if g and b - g[1] <= H then g[2] = b else G[#G + 1] = { a, b } end
        end
        satirlar = {}
        for _, g in ipairs(G) do
            for _, y in ipairs(dizi(g[1], g[2] - g[1], H, h)) do
                if y ~= satirlar[#satirlar] then satirlar[#satirlar + 1] = y end
            end
        end
    end
    for i = 1, #yarimlar do
        local y = yarimlar[ters and #yarimlar + 1 - i or i]
        local sutunlar = dizi(y[1], y[2], W, w)
        for _, sy in ipairs(satirlar) do
            for j = 1, #sutunlar do
                L[#L + 1] = { sutunlar[ters and #sutunlar + 1 - j or j], sy }
            end
        end
    end
    return L
end
function Buyut:git(d)
    self:panBy(d[1] - self._image_wg._offset_x, d[2] - self._image_wg._offset_y)
end
function Buyut:ilerle(yon)
    local ui = self.ui
    if ReaderUI.instance ~= ui then return self:onClose() end
    local L, r, no, en = self:duraklar(), self._image_wg, 1, math.huge
    for i, d in ipairs(L) do
        local u = math.abs(d[1] - r._offset_x) + math.abs(d[2] - r._offset_y)
        if u < en then no, en = i, u end
    end
    if L[no + yon] then return self:git(L[no + yon]) end
    if self.kareler and self.kareler[self.kare + yon] then return self:kare_goster(self.kare + yon, yon) end
    -- sayfa bitti
    local hedef = ui:getCurrentPage() + yon
    if hedef < 1 then return end
    if hedef > ui.document:getPageCount() then
        self:onClose()
        ui:handleEvent(Event:new("GotoViewRel", 1)) -- kitap sonu, KOReader'ın kendi yolu
        return
    end
    self:sayfaya(hedef, yon)
end
function Buyut:sayfaya(hedef, yon)
    local ui, bb = self.ui, nil
    ui:handleEvent(Event:new("GotoPage", hedef))
    if self.sonraki and self.sonraki.no == hedef then
        bb, self.sonraki = self.sonraki.bb, nil
    else
        bb = sayfa_resmi(ui)
    end
    if not bb then return self:onClose() end -- yazı sayfası: olduğu gibi görünsün
    self:sayfa_koy(bb, yon)
    self:hazirla()
end

function Buyut:_applyNewScaleFactor(yeni)
    if yeni < self.sigan * (dik and 0.87 or 1.15) then return self:tam_sayfa() end -- iyice küçültmek tam sayfaya döner
    ImageViewer._applyNewScaleFactor(self, yeni)
    self.kat = self.scale_factor / self.sigan
    self.butun = nil
    G_reader_settings:saveSetting(kat_adi(), self.kat)
end
function Buyut:boy(yon)
    local yeni
    local simdi, BOYLAR = self.kat, boylar()
    if self.butun then -- bütün görünen kapaktan okumaya ya da tam sayfaya
        if yon > 0 then return self:yeniden() end
        return self:tam_sayfa()
    end
    if self.kareler and yon > 0 then simdi = self.scale_factor / self.sigan end -- karenin boyu seçilenden büyük olabilir
    for i = 1, #BOYLAR do
        local b = BOYLAR[yon > 0 and i or #BOYLAR + 1 - i]
        if (b - simdi) * yon > 0.05 then yeni = b; break end
    end
    if yeni and self.kareler and yon < 0 then
        self.kat = yeni
        G_reader_settings:saveSetting(kat_adi(), yeni)
        return self:kare_goster(self.kare)
    end
    if yeni then
        self:_applyNewScaleFactor(self.sigan * yeni)
    elseif yon < 0 then
        self:tam_sayfa() -- en küçükten sonrası tam sayfa
    end
end
function Buyut:paintTo(bb, x, y)
    ImageViewer.paintTo(self, bb, x, y)
    dugmeleri_ciz(bb, true)
    if self.kareler then -- kaçıncı kare: köşede küçük
        if self.sayac then self.sayac:free() end
        self.sayac = TextWidget:new{ text = self.kare .. " / " .. #self.kareler, face = Font:getFace("cfont", 14), padding = 0 }
        local b, p = self.sayac:getSize(), px(5)
        local sx, sy = px(12), Screen:getHeight() - px(12) - b.h - 2 * p
        bb:paintRoundedRect(sx, sy, b.w + 4 * p, b.h + 2 * p, Blitbuffer.COLOR_WHITE, px(8))
        self.sayac:paintTo(bb, sx + 2 * p, sy + p)
    end
end

-- ekranın ortası sayfanın neresinde (0-1): çevirince aynı yerden sürsün
function Buyut:nerede()
    local r = self._image_wg
    r:getSize()
    local x = (r._offset_x + math.min(r.width, r._bb_w) / 2) / r._bb_w
    local y = (r._offset_y + math.min(r.height, r._bb_h) / 2) / r._bb_h
    if self.kareler then
        local k = self.kareler[self.kare]
        x, y = (k.x + x * k.w) / self.tam:getWidth(), (k.y + y * k.h) / self.tam:getHeight()
    end
    return { x = math.max(0, math.min(1, x)), y = math.max(0, math.min(1, y)) }
end
local ac
function Buyut:yeniden_ac(degistir) -- ayar değişti: sayfa aynı yerinden yeni ayarla açılır
    local ui, yer = self.ui, self:nerede()
    self:onClose()
    degistir()
    if ReaderUI.instance ~= ui then return end
    local iyi, oldu = pcall(ac, ui, yer)
    if not iyi then logger.warn("büyüt, yeniden:", oldu); pcall(dike_don) end
end

-- "Okuma ayarı": hepsi tek yerde, seçili olan siyah
function Buyut:ayarlar()
    local P = package.loaded["rm_pencere"]
    if not P then return end
    local en, p = P.en(), P.pencere{ name = "rm_buyut_ayar" }
    local function sec(ad, secili, is)
        return { text = ad, secili = function() return secili end, callback = function()
            if secili then return end
            p:kapat()
            is()
            if acik then acik:ayarlar() end -- açık kalsın: birkaç ayar peş peşe denenebilsin
        end }
    end
    local simdi = dik and yan_ayari() or nil
    local function tut(n) return function() self:yeniden_ac(function() G_reader_settings:saveSetting("rm_buyut_yan", n or 0) end) end end
    local function bicim(evet) return function()
        kare_sec(evet)
        self:yeniden()
        if evet and not self.kareler then
            UIManager:show(Notification:new{ text = "Bu sayfada kareler ayrılmıyor; ayrılan sayfalarda kare kare sürer", timeout = 3 })
        end
    end end
    local function yone(manga) return function()
        self.ui.doc_settings:saveSetting("rm_manga", manga)
        self:yeniden()
    end end
    local belli, cizgi = tonumber(G_reader_settings:readSetting("rm_buyut_belirgin")) or 1, {}
    for i, b in ipairs(BELIRGIN) do
        cizgi[i] = sec(b[1], belli == i, function()
            self:yeniden_ac(function() G_reader_settings:saveSetting("rm_buyut_belirgin", i) end)
        end)
    end
    local cevrilir = dik or Screen:getWidth() < Screen:getHeight()
    p:kur({ P.baslik("Okuma ayarı", nil, en, function() p:kapat(); self:secenekler() end), P.bosluk(14),
        cevrilir and P.secim("Tutuş", { sec("Dik", not simdi, tut()), sec("Yan", simdi == 1, tut(1)), sec("Ters yan", simdi == 3, tut(3)) }, en) or P.bosluk(1), P.bosluk(cevrilir and 10 or 1),
        P.secim("Okuma", { sec("Kare kare", kare_acik(), bicim(true)), sec(dik and "Satır satır" or "Parça parça", not kare_acik(), bicim(false)) }, en), P.bosluk(10),
        P.secim("Yön", { sec("Soldan sağa", not self:manga(), yone(false)), sec("Sağdan sola", self:manga(), yone(true)) }, en), P.bosluk(10),
        P.secim("Çizgiler", cizgi, en) })
    p:ac()
end

-- ortaya dokununca: kaçıncı sayfa, parmakla çekilen sayfa çubuğu, altında düğmeler
function Buyut:secenekler()
    local P = package.loaded["rm_pencere"]
    if not P then return self:onClose() end
    local ui, en, p = self.ui, P.en(), P.pencere{ name = "rm_buyut_secenek" }
    local function k(is) return function() p:kapat(); is() end end
    local eve, t, l = package.loaded["rm_ana_sayfa"], {}, {} -- 2-ana-sayfa.lua
    local hepsi, sayfa = ui.document:getPageCount(), ui:getCurrentPage()
    if hepsi > 1 then
        local function no(o) return math.floor(1 + o * (hepsi - 1) + 0.5) end
        l[1] = P.kaydirac{ width = en, oran = (sayfa - 1) / (hepsi - 1),
            orta = function(o) return "Sayfa " .. no(o) .. " / " .. hepsi end,
            degisti = function(o, bitti)
                if not bitti then return end
                local hedef = no(o)
                p:kapat()
                if hedef == sayfa or ReaderUI.instance ~= ui then return end
                if ui.link then ui.link:addCurrentLocationToStack() end -- 2-kaldigim-yer.lua: geri dönülebilsin
                self:sayfaya(hedef, 1)
            end }
        l[2] = P.bosluk(14)
    end
    if eve then t[1] = { icon = "rm.ev", text = "Ana sayfa", callback = k(function() self:onClose(); eve(ui) end) } end
    -- cihaz zaten yan tutuluyorsa çevirecek bir şey yok
    if dik or Screen:getWidth() < Screen:getHeight() then t[#t + 1] = { icon = "rm.cevir", text = dik and "Dik çevir" or "Yan çevir", callback = k(function()
        local yeni = 0
        if not dik then yeni = tonumber(G_reader_settings:readSetting("rm_buyut_yan_son")) or 1 end
        if dik then G_reader_settings:saveSetting("rm_buyut_yan_son", yan_ayari() or 1) end
        self:yeniden_ac(function() G_reader_settings:saveSetting("rm_buyut_yan", yeni) end)
    end) } end
    t[#t + 1] = { icon = "rm.kare", text = "Okuma ayarı", callback = k(function() self:ayarlar() end) }
    t[#t + 1] = { icon = "rm.sayfa", text = "Tam sayfa", callback = k(function() self:tam_sayfa() end) }
    l[#l + 1] = P.dugmeler(t, en)
    p:kur(l):ac()
end
function Buyut:onTap(_, g)
    local b = dugme_bul(g.pos, true)
    if b then self:boy(b); return true end
    local x, y = g.pos.x / Screen:getWidth(), g.pos.y / Screen:getHeight()
    if x > ORTA[1] and x < ORTA[2] and y > ORTA[3] and y < ORTA[4] then
        self:secenekler()
    else
        local ileri = x >= ORTA[1]
        if self.ui.view.inverse_reading_order then ileri = x <= ORTA[2] end
        self:ilerle(ileri and 1 or -1)
    end
    return true
end
function Buyut:onSwipe(a, g)
    if not g.end_pos then return ImageViewer.onSwipe(self, a, g) end
    self:panBy(g.pos.x - g.end_pos.x, g.pos.y - g.end_pos.y)
    return true
end
function Buyut:onTapDiagonal() return true end -- iki parmak dokununca ekran resmi kaydetmesin

-- yer: sayfanın neresi büyüsün (0-1); butun: önce sayfanın tamamı görünsün (yeni açılan kitabın kapağı)
function ac(ui, yer, butun)
    if acik then return true end
    local bb = sayfa_resmi(ui)
    if not bb then return false end
    yana_don()
    local B = boylar()
    local kat = tonumber(G_reader_settings:readSetting(kat_adi())) or B[1]
    kat = math.max(dik and 0.9 or 1.2, math.min(4, kat))
    local w, h = bb:getWidth(), bb:getHeight()
    local f = sigdir(w, h)
    local olcek = butun and math.min(Screen:getWidth() / w, Screen:getHeight() / h) or f * kat
    local p = Buyut:new{ ui = ui, image = bb, kat = kat, sigan = f, scale_factor = olcek, butun = butun,
        _center_x_ratio = yer and yer.x or 0.5, _center_y_ratio = yer and yer.y or 0.5 }
    acik = p
    if not butun then
        local L = p:kareleri_ayarla(bb)
        if L then
            local no = 1
            if yer then -- parmağın altındaki, yoksa en yakın kare
                local x, y, en = yer.x * w, yer.y * h, math.huge
                for i, k in ipairs(L) do
                    local u = math.max(k.x - x, 0, x - k.x - k.w) + math.max(k.y - y, 0, y - k.y - k.h)
                    if u < en then no, en = i, u end
                end
            end
            p.tam = bb
            p:kare_goster(no)
        elseif not yer then
            p:git(p:duraklar()[1])
        elseif dik then
            local r, D, no, en = p._image_wg, p:duraklar(), 1, math.huge
            for i, d in ipairs(D) do
                local u = math.abs(d[2] + r.height / 2 - yer.y * r._bb_h) + math.abs(d[1] + r.width / 2 - yer.x * r._bb_w)
                if u < en then no, en = i, u end
            end
            p:git(D[no])
        end
    end
    UIManager:show(p)
    buyuk_yaz(ui, true)
    p:hazirla()
    local kez = tonumber(G_reader_settings:readSetting("rm_buyut_ipucu")) or 0
    if kez < 3 then
        G_reader_settings:saveSetting("rm_buyut_ipucu", kez + 1)
        UIManager:show(Notification:new{ text = IPUCU, timeout = 4 })
    end
    return true
end
local function guvenli(ui, pos, butun)
    local iyi, oldu = pcall(function()
        local yer
        if pos then -- ekrandaki nokta sayfanın neresinde
            local w, h = sayfa_eni(), sayfa_boyu()
            yer = { x = math.max(0, math.min(1, pos.x / w)), y = math.max(0, math.min(1, pos.y / h)) }
        end
        return ac(ui, yer, butun)
    end)
    if not iyi then
        logger.warn("büyüt:", oldu)
        if not acik then pcall(dike_don) end
    end
    return iyi and oldu
end
package.loaded["rm_buyut"] = { olur = olur, ac = guvenli, kareleri_bul = kareleri_bul } -- 2-okuma-cubugu.lua kullanır

local init = ReaderUI.init
function ReaderUI:init(...)
    local sonuc = init(self, ...)
    local iyi, hata = pcall(function()
        local hepsi = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1 }
        local function bolge(id, ges, ezdigi, sart)
            return { id = id, ges = ges, screen_zone = hepsi, overrides = ezdigi, handler = function(g)
                local ok, uygun = pcall(sart, self)
                return ok and uygun and guvenli(self, g.pos)
            end }
        end
        local function gorunur(ui) return ui.rolling and olur(ui) or cizgi_dosyasi(ui) end
        self.view:registerViewModule("rm_buyut", { paintTo = function(_, bb)
            local ok, var = pcall(gorunur, self)
            if ok and var then dugmeleri_ciz(bb, false) end
        end })
        local W, H, k = Screen:getWidth(), Screen:getHeight(), yerler(false)[1]
        local en, boy = CAP + PAY / 2, CAP + PAY
        self:registerTouchZones({
            { id = "rm_buyut_arti", ges = "tap",
                screen_zone = { ratio_x = (k[1] - en) / W, ratio_y = (k[2] - boy) / H, ratio_w = 2 * en / W, ratio_h = 2 * boy / H },
                overrides = { "tap_forward", "tap_backward", "tap_link", "rm_orta", "rm_kelime", "readerhighlight_tap", "readerfooter_tap",
                    "readerconfigmenu_tap", "readerconfigmenu_ext_tap", "readermenu_tap", "readermenu_ext_tap", "tap_right_bottom_corner" },
                handler = function()
                    local ok, var = pcall(gorunur, self)
                    return ok and var and guvenli(self)
                end },
            bolge("rm_buyut_ac", "spread", { "spread_gesture" }, olur),
            bolge("rm_buyut_tut", "hold", { "readerhighlight_hold" }, function(ui)
                return (ui.rolling and olur(ui) or cizgi_dosyasi(ui)) and not ui.highlight.select_mode
            end),
        })
    end)
    if not iyi then logger.warn("büyütme kurulamadı:", hata) end
    UIManager:scheduleIn(0.3, function() -- büyük okurken bırakılan kitap yine büyük açılır
        local ok, var, ilk = pcall(function()
            if ReaderUI.instance ~= self or not olur(self) then return false end
            if self.doc_settings:isTrue("rm_buyuk") then return true end
            -- hiç açılmamış çizgi roman: en son nasıl okunduysa öyle açılır, önce kapağın bütünü görünür
            if self.doc_settings:readSetting("rm_buyuk") ~= nil then return false end
            return G_reader_settings:isTrue("rm_buyuk_son") and cizgi_roman(self), self:getCurrentPage() == 1
        end)
        if ok and var then guvenli(self, nil, ilk or nil) end
    end)
    return sonuc
end
