-- "Kitap bilgisi" sayfası: kapak, ad, yazar, nerede kaldığın, okuma süresi, altı çizilenler, raflar ve kitap hakkında yazı.
-- Dosya bilgileri (tür, boy, tarih, klasör) sağ üstteki "Ayrıntılar"da, yine bizim sayfamızda. Orada başlığa basılı tutunca KOReader'ın düzenleme ekranı açılır. Kapatmak için bu dosyayı silin.
local Blitbuffer = require("ffi/blitbuffer")
local BookInfo = require("apps/filemanager/filemanagerbookinfo")
local BookList = require("ui/widget/booklist")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local ImageWidget = require("ui/widget/imagewidget")
local ReadCollection = require("readcollection")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local logger = require("logger")
local util = require("util")
local function px(n) return require("device").screen:scaleBySize(n) end
local SIYAH, BEYAZ = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
local KOYU = Blitbuffer.COLOR_GRAY_4 or SIYAH

local function sure(s) -- saniye -> "3 sa 20 dk"
    local dk = math.floor(s / 60 + 0.5)
    if dk < 60 then return dk .. " dk" end
    local sa = math.floor(dk / 60)
    dk = dk % 60
    if sa >= 10 then return (dk >= 30 and sa + 1 or sa) .. " saat" end -- uzun sürede dakika kalabalık eder
    return sa .. " sa" .. (dk > 0 and " " .. dk .. " dk" or "")
end
local function ne_zaman(t)
    local d = os.date("*t")
    local bugun = os.time{ year = d.year, month = d.month, day = d.day, hour = 0 }
    if t >= bugun then return "Bugün" end
    local gun = math.ceil((bugun - t) / 86400)
    if gun == 1 then return "Dün" end
    if gun < 60 then return gun .. " gün önce" end
    if gun < 730 then return math.floor(gun / 30.4) .. " ay önce" end
    return math.floor(gun / 365) .. " yıl önce"
end

local function esleri(yol) -- asıl kitap ve KOReader'ın açtığı hafif kopyası
    local harita = package.loaded["hafif_harita"] or {}
    if harita[yol] then return yol, harita[yol] end
    for asil, hafif in pairs(harita) do
        if hafif == yol then return asil, hafif end
    end
    return yol
end
local function sayac(ds) -- okuma süresi: KOReader'ın istatistik kaydından
    local md5 = ds:readSetting("partial_md5_checksum")
    if type(md5) ~= "string" or not md5:match("^%x+$") then return end
    local yol = require("datastorage"):getSettingsDir() .. "/statistics.sqlite3"
    if require("libs/libkoreader-lfs").attributes(yol, "mode") ~= "file" then return end
    local db = require("lua-ljsqlite3/init").open(yol, "ro")
    local ok, s, n = pcall(function()
        return db:rowexec("SELECT sum(total_read_time), sum(total_read_pages) FROM book WHERE md5 = '" .. md5 .. "'")
    end)
    db:close()
    if ok then return tonumber(s), tonumber(n) end
end

local function topla(ui, yol)
    local asil, hafif = esleri(yol)
    local k = { yol = yol, asil = asil, okunan = yol }
    k.acik = ui.document and (ui.document.file == asil or ui.document.file == hafif) or false
    local ds
    if k.acik then
        ds, k.okunan = ui.doc_settings, ui.document.file
        k.sayfa, k.hepsi = ui:getCurrentPage(), ui.document:getPageCount()
        if type(k.sayfa) == "number" and k.hepsi and k.hepsi > 0 then k.oran = k.sayfa / k.hepsi end
    else
        for _, y in ipairs({ hafif or asil, asil }) do
            if BookList.hasBookBeenOpened(y) then ds, k.okunan = BookList.getDocSettings(y), y; break end
        end
        if ds then
            k.oran = tonumber(ds:readSetting("percent_finished"))
            k.hepsi = tonumber(ds:readSetting("doc_pages"))
            if k.oran and k.hepsi then k.sayfa = math.max(1, math.floor(k.oran * k.hepsi + 0.5)) end
        end
    end
    if ds then
        k.acildi = true
        k.durum = (ds:readSetting("summary") or {}).status
        k.son = tonumber(ds:readSetting("rm_son_okuma"))
        k.cizili = 0
        for _, a in ipairs(ds:readSetting("annotations") or {}) do if a.drawer then k.cizili = k.cizili + 1 end end
        if k.acik and ui.annotation and ui.annotation.annotations then
            k.cizili = 0
            for _, a in ipairs(ui.annotation.annotations) do if a.drawer then k.cizili = k.cizili + 1 end end
        end
        local ok, s, n = pcall(sayac, ds)
        if not ok then logger.warn("kitap sayfası, süre:", s)
        elseif s and s >= 60 then
            k.sure = s
            if s >= 900 and n and n >= 10 and k.sayfa and k.hepsi and k.oran > 0.03 and k.oran < 0.98 then
                k.kalan = s / n * (k.hepsi - k.sayfa)
            end
        end
    end
    if not k.son then
        for _, h in ipairs(require("readhistory").hist or {}) do
            if h.file == asil or h.file == hafif then k.son = math.max(k.son or 0, tonumber(h.time) or 0) end
        end
    end
    if k.son and k.son > 0 then k.acildi = true end
    k.raflar = {}
    for ad, raf in pairs(ReadCollection.coll or {}) do
        if raf[asil] or (hafif and raf[hafif]) then
            k.raflar[#k.raflar + 1] = ad == ReadCollection.default_collection_name and "Favoriler" or (ad:gsub("^%d+%.%s*", ""))
        end
    end
    table.sort(k.raflar)
    local A = package.loaded["rm_aciliyor"] -- 2-aciliyor.lua
    if A then k.ad, k.yazar = A.ad_yazar(asil) end
    if not k.ad or k.ad == "" then k.ad = asil:match("([^/]+)$") or asil end
    return k
end
local function kayit(k) -- kapak ve kitap hakkında yazı: ana sayfanın kayıtlarından, kapak yoksa dosyadan
    local kapak
    pcall(function()
        local b = require("bookinfomanager"):getBookInfo(k.asil, true)
        if b then kapak, k.hakkinda = b.cover_bb, b.description end
    end)
    if not kapak then
        local ok, bb = pcall(function() return (BookInfo:getCoverImage(nil, k.asil)) end)
        if ok then kapak = bb end
    end
    if type(k.hakkinda) == "string" then
        k.ham = k.hakkinda
        local ok, t = pcall(util.htmlToPlainTextIfHtml, k.hakkinda)
        t = ok and t or k.hakkinda
        k.hakkinda = t:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    end
    if not k.hakkinda or #k.hakkinda < 20 then k.hakkinda = nil end
    return kapak
end

-- "Ayrıntılar": yalnız bilinenler yazılır, "yok" diye satır açılmaz
local AYLAR = { "Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık" }
local DILLER = { tr = "Türkçe", en = "İngilizce", ar = "Arapça", lt = "Litvanca", uk = "Ukraynaca", ru = "Rusça", de = "Almanca", fr = "Fransızca", es = "İspanyolca",
    it = "İtalyanca", fa = "Farsça", ota = "Osmanlıca", ja = "Japonca", la = "Latince" }
local function boyut(b)
    if b >= 1e6 then return (string.format("%.1f MB", b / 1e6):gsub("%.", ",")) end
    return math.max(1, math.floor(b / 1e3 + 0.5)) .. " KB"
end
local function dolu(x) x = x and tostring(x):gsub("^%s+", ""):gsub("%s+$", ""); return x and x ~= "" and x or nil end
local function ayrintilar(k) -- { { ad, değer }, … }
    local b = {}
    pcall(function() b = require("bookinfomanager"):getBookInfo(k.asil, false) or {} end)
    local t = {}
    local function koy(ad, deger) deger = dolu(deger); if deger then t[#t + 1] = { ad, deger } end end
    koy("Kitap", k.ad)
    koy("Yazar", k.yazar and (k.yazar:gsub("\n", ", ")))
    if dolu(b.series) then
        local no = tonumber(b.series_index)
        koy("Dizi", b.series .. (no and ", " .. (no % 1 == 0 and math.floor(no) or no) .. ". kitap" or ""))
    end
    local dil = dolu(b.language)
    koy("Dil", dil and (DILLER[(dil:lower():match("^%a+"))] or dil))
    koy("Sayfa", k.hepsi or tonumber(b.pages))
    local klasor, dosya = k.asil:match("^(.*)/([^/]+)$")
    local a = require("libs/libkoreader-lfs").attributes(k.asil)
    local uc = (dosya or k.asil):lower()
    koy("Tür", uc:find("%.kepub%.epub$") and "Kobo kitabı (KEPUB)" or (uc:match("%.(%w+)$") or ""):upper())
    if a then
        koy("Boyut", boyut(a.size or 0))
        local g = a.modification and os.date("*t", a.modification)
        koy("Dosya tarihi", g and g.day .. " " .. AYLAR[g.month] .. " " .. g.year)
    end
    koy("Klasör", klasor and (klasor:gsub("^/mnt/onboard/?", ""):gsub("/", " › ")))
    koy("Dosya adı", dosya)
    return t
end

local Sayfa, Ayrinti
local function sinif()
    if Sayfa then return Sayfa end
    local Ekran = package.loaded["rm_ekran"] -- 2-listeler.lua
    if not Ekran then return end
    Sayfa = Ekran:extend{ name = "rm_kitap" }
    function Sayfa:kutu(t, x, y, boy, en, satir, renk, kalin)
        local function yap(h)
            return TextBoxWidget:new{ text = t, face = Font:getFace("cfont", boy), width = en, bold = kalin, fgcolor = renk or SIYAH, line_height = 0.25,
                height = h, height_adjust = h and true, height_overflow_show_ellipsis = h and true }
        end
        local w, ust = yap(), math.floor(px(boy) * 1.25) * satir + px(6)
        if w:getSize().h > ust then w:free(); w = yap(ust) end
        return self:koy(w, x, y)
    end
    function Sayfa:bilgi(y, ad, deger, dokun)
        local W, sol, h = self.dimen.w, px(24), px(40)
        local a = self:yazi(ad, sol, 0, 18, nil, KOYU)
        self.parca[#self.parca].y = y + math.floor((h - a:getSize().h) / 2)
        local d = self:yazi(deger .. (dokun and "  ›" or ""), 0, 0, 19, W - 2 * sol - a:getSize().w - px(20))
        local p, s = self.parca[#self.parca], d:getSize()
        p.x, p.y = W - sol - s.w, y + math.floor((h - s.h) / 2)
        self:cizgi(sol, y + h - 1, W - 2 * sol)
        if dokun then self:yer(0, y, W, h, dokun) end
        return y + h
    end
    function Sayfa:kur()
        self:bosalt()
        local k, ui = topla(self.ui, self.yol), self.ui
        self.k = k
        local kapak = kayit(k)
        local W, H, sol = self.dimen.w, self.dimen.h, px(24)
        local en = W - 2 * sol
        self:geri()
        local ay = self:yazi("Ayrıntılar ›", 0, 0, 17)
        local ap, as = self.parca[#self.parca], ay:getSize()
        ap.x, ap.y = W - sol - as.w, math.floor((px(52) - as.h) / 2)
        self:yer(ap.x - px(16), 0, W - ap.x + px(16), px(58), function() self:ayrinti_ac() end)
        -- kapak, yanında ad ve durum
        local y, kw = px(66), math.floor(en * 0.33)
        local kh = math.floor(kw * 1.5)
        if kapak then
            local b, c = kapak:getWidth(), kapak:getHeight()
            if b > 0 and c > 0 then kh = math.min(kh, math.floor(kw * c / b)) end
            self:koy(ImageWidget:new{ image = kapak, image_disposable = true, width = kw, height = kh, scale_factor = 0 }, sol, y)
            self:yer(sol, y, kw, kh, function() ui.bookinfo:onShowBookCover(k.asil) end)
        else
            self.cerceve[#self.cerceve + 1] = { sol, y, kw, kh }
        end
        local x = sol + kw + px(20)
        local yen, yy = W - sol - x, y
        yy = yy + self:kutu(k.ad, x, yy, 25, yen, 4, SIYAH, true):getSize().h + px(6)
        if k.yazar and k.yazar ~= "" then yy = yy + self:kutu(k.yazar, x, yy, 18, yen, 2, KOYU):getSize().h end
        local bitti = k.durum == "complete"
        local durum = bitti and "Okudun" or not k.acildi and "Henüz açmadın" or k.durum == "abandoned" and "Bekliyor" or "Okuyorsun"
        local yuzde = k.oran and math.floor(k.oran * 100 + 0.5)
        local alt = math.max(yy + px(12), y + kh - px(yuzde and not bitti and 62 or 26))
        self:yazi(durum .. (yuzde and not bitti and "  ·  %" .. yuzde or ""), x, alt, 18, yen)
        if yuzde and not bitti then
            self:cizgi(x, alt + px(32), yen, Blitbuffer.COLOR_GRAY_B or KOYU, px(5))
            self:cizgi(x, alt + px(32), math.max(px(5), math.floor(yen * math.min(1, k.oran))), SIYAH, px(5))
            if k.sayfa and k.hepsi then self:yazi(k.sayfa .. " / " .. k.hepsi .. " sayfa", x, alt + px(41), 15, yen, KOYU) end
        end
        y = math.max(y + kh, alt + px(yuzde and not bitti and 62 or 26)) + px(14)
        self:cizgi(sol, y, en, SIYAH, math.max(1, px(1)))
        -- bilgiler: yalnız olanlar
        if k.son and k.son > 0 and not k.acik then y = self:bilgi(y, "Son okuma", ne_zaman(k.son)) end
        if k.sure then
            y = self:bilgi(y, "Okuduğun süre", sure(k.sure) .. (k.kalan and not bitti and "  ·  kalan yaklaşık " .. sure(k.kalan) or ""))
        end
        if (k.cizili or 0) > 0 then
            y = self:bilgi(y, "Altını çizdiklerin", tostring(k.cizili), function()
                ui.collections:genBookmarkBrowserButton({ [k.okunan] = true }).callback()
            end)
        end
        y = self:bilgi(y, "Koleksiyon", #k.raflar > 0 and table.concat(k.raflar, ", ") or "Koleksiyona ekle", function()
            ui.collections:genAddToCollectionButton(k.asil, nil, function() if not self.kapandi then self:tazele() end end).callback()
        end)
        -- okuma düğmesi
        local dy = H - px(84)
        self.dolgu[#self.dolgu + 1] = { sol, dy, en, px(62), SIYAH, 31 }
        local d = self:koy(TextWidget:new{ text = k.acik and "Okumaya dön" or bitti and "Yeniden aç" or k.acildi and "Okumaya devam et" or "Okumaya başla",
            face = Font:getFace("cfont", 22), bold = true, padding = 0, fgcolor = BEYAZ }, 0, 0)
        local p, s = self.parca[#self.parca], d:getSize()
        p.x, p.y = math.floor((W - s.w) / 2), dy + math.floor((px(62) - s.h) / 2)
        self:yer(0, dy - px(8), W, px(84), function() self:ac() end)
        -- kitap hakkında: kalan yere sığdığı kadar, dokununca tamamı
        if k.hakkinda then
            y = y + px(14)
            local satir = math.floor((dy - px(26) - y - px(32)) / math.floor(px(18) * 1.25))
            if satir >= 2 then
                local ilk = y
                y = y + self:yazi("Kitap hakkında", sol, y, 17, en, KOYU):getSize().h + px(6)
                self:kutu(k.hakkinda, sol, y, 18, en, satir)
                self:yer(0, ilk, W, dy - px(10) - ilk, function() ui.bookinfo:onShowBookDescription(k.ham, k.asil) end)
            end
        end
    end
    function Sayfa:cevir() end
    function Sayfa:ayrinti_ac()
        local ok, hata = pcall(function() UIManager:show(Ayrinti:new{ ui = self.ui, k = self.k, sayfa_kitap = self }, "ui") end)
        if ok then return end
        logger.warn("kitap sayfası, ayrıntılar:", hata)
        self:kapat(); self.ayrinti()
    end
    Ayrinti = Ekran:extend{ name = "rm_ayrinti", kutu = Sayfa.kutu }
    function Ayrinti:kur()
        self:bosalt()
        local W, H, sol, ad_en = self.dimen.w, self.dimen.h, px(24), px(130)
        self:ust("Ayrıntılar", "", function() -- basılı tut: düzenleme
            local s = self.sayfa_kitap
            self:kapat(); s:kapat(); s.ayrinti()
        end)
        local y, l = px(92), ayrintilar(self.k)
        for i, x in ipairs(l) do
            local d = self:kutu(x[2], sol + ad_en, y + px(9), 19, W - 2 * sol - ad_en, 3)
            local h = d:getSize().h + px(18)
            if y + h > H then self.parca[#self.parca] = nil; d:free(); break end
            self:yazi(x[1], sol, y + px(10), 18, ad_en - px(8), KOYU)
            if i < #l then self:cizgi(sol, y + h - 1, W - 2 * sol) end
            y = y + h
        end
    end
    function Ayrinti:cevir() end
    function Ayrinti:kapat() UIManager:close(self, "flashui") end -- yazıların izi kitap sayfasına karışmasın: bir temiz yenileme
    function Ayrinti:onShow() -- sağ üstteki "Ayrıntılar ›" yazısının soluk izi kalmasın: yalnız o köşe temizlenir
        local g = Geom:new{ x = math.floor(self.dimen.w * 0.6), y = 0, w = math.ceil(self.dimen.w * 0.4), h = px(58) }
        UIManager:setDirty(self, "flashui", g)
        if Ekran.onShow then return Ekran.onShow(self) end
    end
    function Sayfa:ac()
        local ui, k = self.ui, self.k
        self:kapat()
        if k.acik then return end
        filemanagerutil.openFile(ui, k.yol, function() -- altta açık kalan raf, geçmiş ve arama listeleri kapansın
            for _, ad in ipairs({ "history", "collections", "filesearcher" }) do
                local m = ui[ad]
                for _i, l in ipairs({ "booklist_menu", "coll_list" }) do
                    local menu = m and m[l]
                    if menu and menu.close_callback then menu.close_callback(true) end
                end
            end
        end, true)
    end
    return Sayfa
end

local function goster(ui, yol, ayrinti)
    local ok, hata = pcall(function()
        local S = sinif()
        if not S or type(yol) ~= "string" then error("sayfa kurulamadı") end
        UIManager:show(S:new{ ui = ui, yol = yol, ayrinti = ayrinti }, "ui")
    end)
    if not ok then -- olmazsa KOReader'ın kendi sayfası
        logger.warn("kitap sayfası:", hata)
        ayrinti()
    end
end

local dugme = filemanagerutil.genBookInformationButton
if dugme then
    function filemanagerutil.genBookInformationButton(ds, bilgi, once, kapali)
        local d = dugme(ds, bilgi, function() end, kapali)
        local ayrinti = d.callback
        d.callback = function()
            if once then once() end
            local ui = require("apps/reader/readerui").instance or require("apps/filemanager/filemanager").instance
            goster(ui, type(ds) == "table" and ds:readSetting("doc_path") or ds, ayrinti)
        end
        return d
    end
end
local onShowBookInfo = BookInfo.onShowBookInfo
if onShowBookInfo then
    function BookInfo:onShowBookInfo(...)
        if not self.document then return onShowBookInfo(self, ...) end
        local a = table.pack(...)
        goster(self.ui, self.document.file, function() onShowBookInfo(self, table.unpack(a, 1, a.n)) end)
        return true
    end
end
