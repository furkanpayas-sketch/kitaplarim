-- Okurken ekranın ortasına ya da altına dokununca açılan pencere: üstte geri, ışık, Aa, istatistik, ayarlar; altta sayfa çubuğu, içindekiler, notlar, arama.
-- Görünüşü 2-pencere.lua'dan gelir; o dosya yoksa eski sade çubuk açılır.
-- Tekrar dokununca kaybolur. Sayfa çevirmek için sağa/sola dokunulur ya da kaydırılır. Kapatmak için bu dosyayı silin.
local ORTA = { ratio_x = 0.3, ratio_y = 0.25, ratio_w = 0.4, ratio_h = 0.5 } -- çubuğu açan bölge
local ARALIK = { { "Sık", 90 }, { "Normal", 100 }, { "Geniş", 120 } }
local KENAR = { { "Dar", 5 }, { "Normal", 10 }, { "Geniş", 20 } }
local KOYULUK = { { "Normal", 15 }, { "Koyu", 36 }, { "Çok koyu", 49 } } -- yalnız harfler koyulaşır, sayfa düzeni değişmez

local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Event = require("ui/event")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local LineWidget = require("ui/widget/linewidget")
local ReaderUI = require("apps/reader/readerui")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local logger = require("logger")
local Screen = Device.screen
local function px(n) return Screen:scaleBySize(n) end
local function notlarim(ui) -- 2-cizdiklerim.lua; yoksa KOReader'ın listesi
    local ac = package.loaded["rm_cizdiklerim"]
    if ac then ac(ui) else ui:handleEvent(Event:new("ShowBookmark")) end
end

-- alta yapışık pencere; dışına dokununca kapanır, kaydırma kitaba geçer
local Alt = InputContainer:extend{ name = "okuma_cubugu" }
function Alt:init()
    if not self.icerik then return end -- içerik sonra konur
    self[1] = FrameContainer:new{ padding = 0, margin = 0, bordersize = 0, background = Blitbuffer.COLOR_WHITE, self.icerik }
    local s = self[1]:getSize()
    self.dimen = Geom:new{ x = 0, y = Screen:getHeight() - s.h, w = s.w, h = s.h }
end
function Alt:ac() UIManager:show(self, "ui", self.dimen, 0, self.dimen.y) end
function Alt:kapat()
    if self.kapandi then return end
    self.kapandi = true
    UIManager:close(self, "ui", self.dimen)
end
function Alt:onCloseWidget() -- üstteki kitap bilgisi (2-kitap-adi.lua) çubukla birlikte kapanır
    local ust = self.ust
    self.ust = nil
    if ust then UIManager:close(ust, "ui", ust.dimen) end
end
function Alt:handleEvent(olay)
    local g = olay.handler == "onGesture" and olay.args and olay.args[1]
    if g then
        if g.ges == "tap" and g.pos and g.pos.y >= self.dimen.y then
            InputContainer.handleEvent(self, olay)
            return true
        end
        if g.ges == "touch" then return true end
        self:kapat()
        -- ortaya dokunmak yalnız kapatır; üst menü ve kaydırmalar kitapta sürer
        if g.ges == "tap" and g.pos and g.pos.y > Screen:getHeight() / 8 then return true end
        return self.ui:handleEvent(olay)
    end
    return InputContainer.handleEvent(self, olay)
end

local function kitapta_ara(ui) -- tek pencere, iki arama: bütün kitaplarda ya da bu kitabın içinde
    local d
    local function sozcuk() return ((d:getInputText() or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
    d = InputDialog:new{
        title = "Ara",
        input = ui.search.last_search_text or "",
        input_hint = "sözcük",
        buttons = {
            {
                { text = "Bütün kitaplarda ara", callback = function() -- yazılan sözcükle bizim büyük arama
                    local s = sozcuk()
                    UIManager:close(d)
                    if ui.onKitapAra then ui:onKitapAra(s) else ui.filesearcher:onShowFileSearch() end
                end },
                { text = "Kitabın içinde ara", is_enter_default = true, callback = function()
                    local s = sozcuk()
                    if s == "" then return end
                    UIManager:close(d)
                    ui.search:searchCallback(nil, s)
                end },
            },
            { { text = "Vazgeç", id = "close", callback = function() UIManager:close(d) end } },
        },
    }
    UIManager:show(d)
    d:onShowKeyboard()
end

local yazi_paneli
yazi_paneli = function(ui, boy, aralik, kenar, koyu)
    local ayar = ui.document.configurable
    boy, aralik = boy or ayar.font_size, aralik or ayar.line_spacing
    kenar = kenar or (ayar.h_page_margins or { 10 })[1]
    koyu = koyu or ayar.font_gamma or 15
    local panel
    local function uygula() -- peş peşe dokunuşlarda kitap bir kez düzenlensin
        if ReaderUI.instance ~= ui then return end
        if boy ~= ayar.font_size then ui:handleEvent(Event:new("SetFontSize", boy)) end
        if aralik ~= ayar.line_spacing then ui:handleEvent(Event:new("SetLineSpace", aralik)) end
        if kenar ~= (ayar.h_page_margins or { 10 })[1] then
            ayar.h_page_margins = { kenar, kenar }
            ui:handleEvent(Event:new("SetPageHorizMargins", { kenar, kenar }))
        end
        if koyu ~= (ayar.font_gamma or 15) then ui:handleEvent(Event:new("SetFontGamma", koyu)) end
    end
    local function yenile(b, a, k, g)
        if ui._rm_yazi_bekle then UIManager:unschedule(ui._rm_yazi_bekle) end
        panel:kapat()
        local p, yeni_uygula = yazi_paneli(ui, math.max(12, math.min(60, b)), a, k or kenar, g or koyu)
        ui._rm_yazi_bekle = yeni_uygula
        UIManager:scheduleIn(0.8, yeni_uygula)
        return p
    end
    local w = Screen:getWidth()
    local satir2 = {}
    for _, x in ipairs(ARALIK) do
        satir2[#satir2 + 1] = { text = (aralik == x[2] and "✓ " or "") .. x[1], callback = function() yenile(boy, x[2]) end }
    end
    local satir3 = {}
    for _, x in ipairs(KENAR) do
        satir3[#satir3 + 1] = { text = (kenar == x[2] and "✓ " or "") .. x[1], callback = function() yenile(boy, aralik, x[2]) end }
    end
    local satir5 = {}
    for _, x in ipairs(KOYULUK) do
        satir5[#satir5 + 1] = { text = (koyu == x[2] and "✓ " or "") .. x[1], callback = function() yenile(boy, aralik, kenar, x[2]) end }
    end
    local herkese = package.loaded["rm_yazi_herkese"] -- 2-okuma-ayari.lua
    local satir4 = { { text = "Bütün kitaplarda kullan", callback = function()
        if ui._rm_yazi_bekle then UIManager:unschedule(ui._rm_yazi_bekle) end
        panel:kapat()
        uygula()
        herkese(ui)
    end } }
    local function baslik(t)
        local y = TextWidget:new{ text = t, face = Font:getFace("cfont", 18), padding = 0 }
        return CenterContainer:new{ dimen = Geom:new{ w = w, h = y:getSize().h + px(12) }, y }
    end
    local sayi = math.floor(boy * 10 + 0.5) / 10
    panel = Alt:new{ ui = ui }
    panel.icerik = VerticalGroup:new{ align = "center",
        LineWidget:new{ dimen = Geom:new{ w = w, h = math.max(1, px(0.8)) }, background = Blitbuffer.COLOR_BLACK },
        baslik("Yazı boyutu: " .. sayi),
        ButtonTable:new{ width = w - px(40), show_parent = panel, zero_sep = true, buttons = {
            { { text = "A−", font_size = 22, callback = function() yenile(boy - 1, aralik) end },
              { text = "A+", font_size = 28, callback = function() yenile(boy + 1, aralik) end } } } },
        baslik("Satır aralığı"),
        ButtonTable:new{ width = w - px(40), show_parent = panel, zero_sep = true, buttons = { satir2 } },
        baslik("Kenar boşluğu"),
        ButtonTable:new{ width = w - px(40), show_parent = panel, zero_sep = true, buttons = { satir3 } },
        baslik("Yazı koyuluğu"),
        ButtonTable:new{ width = w - px(40), show_parent = panel, zero_sep = true, buttons = { satir5 } },
        herkese and ButtonTable:new{ width = w - px(40), show_parent = panel, zero_sep = true, buttons = { satir4 } }
            or VerticalSpan:new{ width = 0 },
        VerticalSpan:new{ width = px(10) },
    }
    panel:init()
    panel:ac()
    return panel, uygula
end

-- PDF: boş kenarları kırpma, sayfanın ekrana oturuşu, koyuluk. Her PDF kendi ayarını hatırlar.
local PDF_KOYU = { { "Normal", 1.0 }, { "Koyu", 1.5 }, { "Çok koyu", 2.0 } }
local function pdf_paneli(ui, buyut)
    local ayar, w = ui.document.configurable, Screen:getWidth()
    local kirp, kip = ayar.trim_page, ui.zooming.zoom_mode or "contentwidth"
    local enine = kip:find("width") ~= nil
    local panel
    local function ayarla(ad, deger) ui:handleEvent(Event:new("ConfigChange", ad, deger)) end
    local function otur(kirpik, en) -- kırpılmış sayfada "content…", bütün sayfada "page…"
        local yeni = (kirpik and "content" or "page") .. (en and "width" or "")
        if ui.zooming.zoom_mode == yeni then ui:handleEvent(Event:new("ReZoom")) else ui:handleEvent(Event:new("SetZoomMode", yeni)) end
        UIManager:setDirty(ui.dialog, "partial")
    end
    local function dugme(ad, secili, is)
        return { text = ((secili and not package.loaded["rm_pencere"]) and "✓ " or "") .. ad, secili = function() return secili end, callback = function() panel:kapat(); is() end }
    end
    local function tekrar() pdf_paneli(ui, buyut) end
    local kesik = kirp ~= 3 and not kip:find("^page")
    local satir1 = {
        dugme("Kendiliğinden", kesik and kirp == 1, function() ayarla("trim_page", 1); otur(true, enine); tekrar() end),
        dugme("Elle", kesik and kirp ~= 1, function()
            local c = ui.cropping -- vazgeçilirse önceki kırpma geri gelsin
            if c then
                local vazgec, tamam = c.onCancelPageCrop, c.onConfirmPageCrop
                local function birak() c.onCancelPageCrop, c.onConfirmPageCrop = nil, nil end
                function c.onCancelPageCrop(...) birak(); ayar.trim_page = kirp; return vazgec(...) end
                function c.onConfirmPageCrop(...) birak(); return tamam(...) end
            end
            ayarla("trim_page", 0)
            ui:handleEvent(Event:new("PageCrop", "manual"))
        end),
        dugme("Kapalı", not kesik, function() ayarla("trim_page", 3); otur(false, enine); tekrar() end),
    }
    local satir2 = {
        dugme("Bütün sayfa", not enine, function() otur(kesik, false); tekrar() end),
        dugme("Enine, büyük yazı", enine, function() otur(kesik, true); tekrar() end),
    }
    local satir3 = {}
    for _, x in ipairs(PDF_KOYU) do
        satir3[#satir3 + 1] = dugme(x[1], math.abs((ayar.contrast or 1) - x[2]) < 0.05, function()
            ayarla("contrast", x[2])
            ui:handleEvent(Event:new("GammaUpdate", x[2], true))
            UIManager:setDirty(ui.dialog, "partial")
            tekrar()
        end)
    end
    local P = package.loaded["rm_pencere"]
    if P then
        local en = P.en()
        panel = P.pencere{ ui = ui, name = "okuma_cubugu" }
        panel:kur{
            P.baslik("Görünüm", nil, en, function() panel:kapat(); package.loaded["rm_okuma_cubugu_ac"](ui) end), P.bosluk(12),
            P.secim("Kenarları kırp", satir1, en), P.bosluk(10),
            P.secim("Sayfa", satir2, en), P.bosluk(10),
            P.secim("Koyuluk", satir3, en), P.bosluk(14),
            P.dugmeler({ { text = "Büyüterek oku", callback = function() panel:kapat(); buyut.ac(ui) end } }, en),
        }
        panel:ac()
        return panel
    end
    local function baslik(t)
        local y = TextWidget:new{ text = t, face = Font:getFace("cfont", 18), padding = 0 }
        return CenterContainer:new{ dimen = Geom:new{ w = w, h = y:getSize().h + px(12) }, y }
    end
    panel = Alt:new{ ui = ui }
    local function tablo(s) return ButtonTable:new{ width = w - px(40), show_parent = panel, zero_sep = true, buttons = { s } } end
    panel.icerik = VerticalGroup:new{ align = "center",
        LineWidget:new{ dimen = Geom:new{ w = w, h = math.max(1, px(0.8)) }, background = Blitbuffer.COLOR_BLACK },
        baslik("Boş kenarları kırp"), tablo(satir1),
        baslik("Sayfa"), tablo(satir2),
        baslik("Yazı koyuluğu"), tablo(satir3),
        tablo({ dugme("Büyüterek oku", false, function() buyut.ac(ui) end) }),
        VerticalSpan:new{ width = px(10) },
    }
    panel:init()
    panel:ac()
    return panel
end

local function cubugu_ac(ui)
    local cubuk_yap = package.loaded["rm_cubuk"]
    if type(cubuk_yap) ~= "function" then return false end
    local cubuk
    local function d(simge, ad, is) return { simge, ad, function() cubuk:kapat(); is() end } end
    local t = {
        d("rm.liste", "İçindekiler", function() ui:handleEvent(Event:new("ShowToc")) end),
        d("rm.ara", "Kitapta ara", function() kitapta_ara(ui) end),
        d("rm.tumara", "Tüm kitaplar", function()
            if ui.onKitapAra then ui:onKitapAra() else ui.filesearcher:onShowFileSearch() end
        end),
        d("rm.not", "Notlarım", function() notlarim(ui) end),
    }
    local eve = package.loaded["rm_ana_sayfa"] -- 2-ana-sayfa.lua
    if eve then table.insert(t, 1, d("rm.ev", "Ana sayfa", function() eve(ui) end)) end
    local buyut = package.loaded["rm_buyut"] -- 2-buyut.lua: resim sayfasında "Yazı"nın işi yok, yerine "Büyüt"
    local iyi, olur = pcall(function() return buyut and buyut.olur(ui) end)
    local resimli = (ui.document.file or ""):lower():match("%.cb%w$")
    if iyi and olur and ui.paging and not resimli and ui.zooming then
        t[#t + 1] = d("rm.yazi", "Görünüm", function() pdf_paneli(ui, buyut) end)
    elseif iyi and olur then
        t[#t + 1] = d("rm.buyut", "Büyüt", function() buyut.ac(ui) end)
    elseif ui.rolling then
        t[#t + 1] = d("rm.yazi", "Yazı", function() yazi_paneli(ui) end)
    end
    cubuk = Alt:new{ ui = ui, icerik = cubuk_yap(t) }
    local yer = package.loaded["rm_kaldigim_yer"] -- 2-kaldigim-yer.lua: nota ya da başka kitaba gidildiyse çubuğun üstünde dönüş satırları
    local yer_ok, donus = pcall(function() return yer and yer(ui) or {} end)
    if not yer_ok then logger.warn("dönüş satırları:", donus) end
    if yer_ok and #donus > 0 then
        local w, satirlar = Screen:getWidth(), {}
        for i, L in ipairs(donus) do
            satirlar[i] = {}
            for j, x in ipairs(L) do
                satirlar[i][j] = { text = x[1], enabled = x[3], callback = function() cubuk:kapat(); x[2]() end }
            end
        end
        cubuk.icerik = VerticalGroup:new{ align = "center",
            LineWidget:new{ dimen = Geom:new{ w = w, h = math.max(1, px(0.8)) }, background = Blitbuffer.COLOR_BLACK },
            ButtonTable:new{ width = w - px(40), show_parent = cubuk, zero_sep = true, buttons = satirlar },
            cubuk.icerik,
        }
        cubuk:init()
    end
    local bilgi = package.loaded["rm_kitap_bilgisi"]
    if bilgi then
        local iyi, ust = pcall(bilgi, ui)
        if iyi then
            cubuk.ust = ust
            UIManager:show(ust, "ui", ust.dimen, 0, 0) -- önce bu, çubuk en üstte kalsın
        else
            logger.warn("kitap bilgisi:", ust)
        end
    end
    cubuk:ac()
    return true
end

-- Yeni pencereler (2-pencere.lua varsa) ----------------------------------------------
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local HARF_AZ, HARF_COK = 12, 40
-- Yazı tipleri: hepsinin Türkçesi tam, hiçbirinde Arap harfi yok (Arapça ayrı seçilir: 2-okuma-ayari.lua). Kobo'da olmayan listede çıkmaz.
local TIPLER = {
    { "Andika", "Andika", "kitap/Andika-Regular.ttf", "çok okunaklı" },
    { "Gentium", "Gentium Book Plus", "kitap/GentiumBookPlus-Regular.ttf", "klasik kitap" },
    { "Charis", "Charis SIL", "kitap/CharisSIL-Regular.ttf", "dolgun kitap" },
    { "Times", "Tinos", "kitap/Tinos-Regular.ttf", "alışılmış klasik" },
    { "Crimson", "Crimson Text", "kitap/CrimsonText-Regular.ttf", "zarif roman" },
    { "Old Standard", "Old Standard TT", "kitap/OldStandard-Regular.ttf", "eski baskı" },
    { "Spectral", "Spectral", "kitap/Spectral-Regular.ttf", "ince ve ferah" },
    { "PT Serif", "PT Serif", "kitap/PT_Serif-Web-Regular.ttf", "gazete, dergi" },
    { "Noto Serif", "Noto Serif", "noto/NotoSerif-Regular.ttf", "çağdaş kitap" },
    { "Noto Sans", "Noto Sans", "noto/NotoSans-Regular.ttf", "sade" },
    -- Eklenmedi: Cardo (Arap rakamları var, âyet numaralarını değiştirir), Atkinson Hyperlegible ("İ" harfi yok), FreeSerif (Arap harfleri var, Kur’an yazısını bozar), FreeSans (Arapça noktalama var, eğik ve kalını yok)
}
local EN_COK_TIP = 13
local function tip_listesi(simdiki) -- kullanıcının Kobo'nun "fonts" klasörüne attığı yazı tipleri de sona eklenir
    local var, kendi, t, eklendi = {}, {}, {}, {}
    pcall(function()
        for yol, l in pairs(require("fontlist").fontinfo or {}) do
            local f = l[1]
            if f and f.name then
                var[f.name] = true
                if yol:find("^/mnt/onboard/fonts/") and not f.bold and not f.italic then
                    local arap = f.name:find("Scheherazade") or f.name:find("Amiri") or f.name:find("Arab")
                    for a, b in pairs(f.scripts or {}) do arap = arap or a == "Arab" or b == "Arab" end
                    if not arap then kendi[#kendi + 1] = { f.name, f.name, yol:match("([^/]+)$"), "senin eklediğin" } end
                end
            end
        end
    end)
    for _, x in ipairs(TIPLER) do
        if var[x[2]] then t[#t + 1] = x; eklendi[x[2]] = true end
    end
    table.sort(kendi, function(a, b) return a[1] < b[1] end)
    for _, x in ipairs(kendi) do
        if not eklendi[x[2]] and #t < EN_COK_TIP then t[#t + 1] = x; eklendi[x[2]] = true end
    end
    if simdiki and not eklendi[simdiki] then table.insert(t, 1, { simdiki, simdiki, nil, "" }) end
    return t
end
-- Liste Aa gibi yukarıdan açılır, kitap altında görünür kalır: dokundukça sayfa o yazıyla değişir. Yalnız bu kitap yeniden dizilir.
local function tip_penceresi(ui, P, geri)
    local tip_ver, tip, en = package.loaded["rm_yazi_tipi"], ui.font.font_face, P.en()
    local p = P.pencere{ yer = "ust", ui = ui, name = "rm_yazi_tipleri" }
    local function uygula()
        ui._rm_yazi_bekle = nil
        if ReaderUI.instance == ui then tip_ver(ui, tip) end
    end
    local l = { P.baslik("Yazı tipi", nil, en, function() p:kapat(); geri() end), P.bosluk(4) }
    local liste = tip_listesi(tip)
    for i, x in ipairs(liste) do
        l[#l + 1] = P.satir{ text = x[1], yuz = x[3], sag = x[4], width = en, height = px(#liste > 8 and 39 or 44), son = i == #liste, isaretli = true,
            secili = function() return tip == x[2] end, callback = function()
                tip = x[2]
                if ui._rm_yazi_bekle then UIManager:unschedule(ui._rm_yazi_bekle) end
                ui._rm_yazi_bekle = uygula
                UIManager:scheduleIn(0.4, uygula)
                p:yenile()
            end }
    end
    p:kur(l):ac()
end
-- Arapça için aynı pencere: her satırda yazının kendi besmelesi
local BESMELE = "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ"
local function arapca_listesi(A)
    local var, t = {}, { { "Kitabınki" } }
    pcall(function()
        for _, l in pairs(require("fontlist").fontinfo or {}) do if l[1] and l[1].name then var[l[1].name] = true end end
    end)
    for _, x in ipairs(A.liste) do if var[x[2]] or x[2] == "Scheherazade New" then t[#t + 1] = { x[1], A.id(x[2]), x[3] } end end
    return t
end
local function arapca_penceresi(ui, P, geri)
    local A, en = package.loaded["rm_arapca_tipi"], P.en()
    local sec = A.oku(ui)
    local p = P.pencere{ yer = "ust", ui = ui, name = "rm_arapca_tipleri" }
    local function uygula()
        ui._rm_yazi_bekle = nil
        if ReaderUI.instance == ui then A.ver(ui, sec) end
    end
    local l = { P.baslik("Arapça yazı", nil, en, function() p:kapat(); geri() end), P.bosluk(4) }
    local liste = arapca_listesi(A)
    for i, x in ipairs(liste) do
        l[#l + 1] = P.satir{ text = x[3] and BESMELE or "Kitabın kendi Arapçası", yuz = x[3], sag = x[3] and x[1] or "", width = en, height = px(x[3] and 58 or 44), son = i == #liste, isaretli = true,
            secili = function() return sec == x[2] end, callback = function()
                sec = x[2]
                if ui._rm_yazi_bekle then UIManager:unschedule(ui._rm_yazi_bekle) end
                ui._rm_yazi_bekle = uygula
                UIManager:scheduleIn(0.4, uygula)
                p:yenile()
            end }
    end
    p:kur(l):ac()
end
local ust_satirlar -- okuma ekranının üst çubuğu (aşağıda)
local yeni_yazi
yeni_yazi = function(ui, P) -- üst çubuğun hemen altında açılır, kitabın yazısı altta görünür kalır; Aa yeniden basılınca kapanır
    local ayar, en = ui.document.configurable, P.en()
    local boy, aralik = ayar.font_size, ayar.line_spacing
    local kenar, koyu = (ayar.h_page_margins or { 10 })[1], ayar.font_gamma or 15
    local tip_ver, tip, tip_yeni = package.loaded["rm_yazi_tipi"], ui.font and ui.font.font_face -- 2-okuma-ayari.lua
    local A = package.loaded["rm_arapca_tipi"]
    if A and not (ui.styletweak and ui.styletweak.doc_tweaks) then A = nil end
    local arap, arap_yeni = A and A.oku(ui) or nil, nil
    local p = P.pencere{ yer = "ust", ui = ui, name = "okuma_cubugu" }
    local function uygula()
        ui._rm_yazi_bekle = nil
        if ReaderUI.instance ~= ui then return end
        if tip_yeni then tip_yeni = nil; tip_ver(ui, tip) end
        if arap_yeni then arap_yeni = nil; A.ver(ui, arap) end
        if boy ~= ayar.font_size then ui:handleEvent(Event:new("SetFontSize", boy)) end
        if aralik ~= ayar.line_spacing then ui:handleEvent(Event:new("SetLineSpace", aralik)) end
        if kenar ~= (ayar.h_page_margins or { 10 })[1] then
            ayar.h_page_margins = { kenar, kenar }
            ui:handleEvent(Event:new("SetPageHorizMargins", { kenar, kenar }))
        end
        if koyu ~= (ayar.font_gamma or 15) then ui:handleEvent(Event:new("SetFontGamma", koyu)) end
    end
    local function bekle() -- peş peşe dokunuşlarda kitap bir kez düzenlensin
        if ui._rm_yazi_bekle then UIManager:unschedule(ui._rm_yazi_bekle) end
        ui._rm_yazi_bekle = uygula
        UIManager:scheduleIn(0.8, uygula)
        p:yenile()
    end
    local function secenekler(l, oku, yaz)
        local t = {}
        for i, x in ipairs(l) do
            t[i] = { text = x[1], secili = function() return oku() == x[2] end, callback = function() yaz(x[2]); bekle() end }
        end
        return t
    end
    local herkese = package.loaded["rm_yazi_herkese"] -- 2-okuma-ayari.lua
    local tipler = {}
    if tip_ver and tip then
        local liste = tip_listesi(tip)
        local function sira() for i, x in ipairs(liste) do if x[2] == tip then return i end end return 1 end
        local function gec(yon)
            return function()
                tip, tip_yeni = liste[(sira() - 1 + yon) % #liste + 1][2], true
                bekle()
            end
        end
        tipler = { { text = "‹", boy = 30, callback = gec(-1) },
            { al = function() local x = liste[sira()]; return x[1], x[3] end, secili = function() return true end, callback = function()
                if ui._rm_yazi_bekle then UIManager:unschedule(ui._rm_yazi_bekle) end
                p:kapat()
                uygula()
                tip_penceresi(ui, P, function() yeni_yazi(ui, P) end)
            end },
            { text = "›", boy = 30, callback = gec(1) } }
    end
    local araplar = {}
    if A then
        local liste = arapca_listesi(A)
        local function sira() for i, x in ipairs(liste) do if x[2] == arap then return i end end return 1 end
        local function gec(yon)
            return function()
                arap, arap_yeni = liste[(sira() - 1 + yon) % #liste + 1][2], true
                bekle()
            end
        end
        araplar = { { text = "‹", boy = 30, callback = gec(-1) },
            { al = function() return liste[sira()][1] end, secili = function() return true end, callback = function()
                if ui._rm_yazi_bekle then UIManager:unschedule(ui._rm_yazi_bekle) end
                p:kapat()
                uygula()
                arapca_penceresi(ui, P, function() yeni_yazi(ui, P) end)
            end },
            { text = "›", boy = 30, callback = gec(1) } }
    end
    local harf = P.kaydirac{ harf = true, width = en, adet = HARF_COK - HARF_AZ,
        sag = function(o) return tostring(math.floor(HARF_AZ + o * (HARF_COK - HARF_AZ) + 0.5)) end, oran = (math.max(HARF_AZ, math.min(HARF_COK, boy)) - HARF_AZ) / (HARF_COK - HARF_AZ),
        adim = function(o) return math.floor(o * (HARF_COK - HARF_AZ) + 0.5) / (HARF_COK - HARF_AZ) end,
        degisti = function(o, bitti)
            if bitti then boy = math.floor(HARF_AZ + o * (HARF_COK - HARF_AZ) + 0.5); bekle() end
        end }
    local l = ust_satirlar(ui, P, function(is) return function() p:kapat(); is() end end, "yazi")
    for _, w in ipairs({
        P.bosluk(14), harf, P.bosluk(8),
        tip_ver and tip and P.secim("Yazı tipi", tipler, en) or P.bosluk(1), P.bosluk(tip_ver and tip and 10 or 1),
        A and P.secim("Arapça", araplar, en) or P.bosluk(1), P.bosluk(A and 10 or 1),
        P.secim("Satır arası", secenekler(ARALIK, function() return aralik end, function(v) aralik = v end), en), P.bosluk(10),
        P.secim("Kenar", secenekler(KENAR, function() return kenar end, function(v) kenar = v end), en), P.bosluk(10),
        P.secim("Koyuluk", secenekler(KOYULUK, function() return koyu end, function(v) koyu = v end), en), P.bosluk(14),
        herkese and P.dugmeler({ { text = "Bütün kitaplarda kullan", callback = function()
            if ui._rm_yazi_bekle then UIManager:unschedule(ui._rm_yazi_bekle) end
            p:kapat()
            uygula()
            herkese(ui)
        end } }, en) or P.bosluk(1),
    }) do l[#l + 1] = w end
    p:kur(l):ac()
    return p
end

-- Simge ya da kısa yazı; dokunma yeri çizilenden büyük. sol = sola yaslı, ad = simgenin yanındaki yazı
local function bos_is() end
local Simge = InputContainer:extend{ boy = 30, h = 52 }
function Simge:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = px(self.h) }
    self.ges_events = { Bas = { GestureRange:new{ ges = "tap", range = self.dimen } } }
end
function Simge:getSize() return self.dimen end
function Simge:onBas()
    local d, birak, isaret = self.dimen, nil, package.loaded["rm_bas"] -- 2-a-dokunma.lua
    if isaret and not self.isaretsiz and not self.ada and self.callback ~= bos_is then
        if self.yasla and not self.ic and self.cx and not self.orta_y then birak = isaret(self.cx - px(10), d.y, self.cen + px(20), d.h) -- yalnız yazının yeri
        elseif self.orta_y then birak = isaret(d.x, d.y + px(self.orta_y) - px(22), d.w, px(44))
        else birak = isaret(d.x, d.y, d.w, d.h) end
    end
    local ok, hata = pcall(self.callback)
    if not ok then logger.warn("okuma penceresi, düğme:", hata) end
    if birak then birak() end
    return true
end
function Simge:paintTo(bb, x, y)
    local d, b = self.dimen, px(self.boy)
    d.x, d.y = x, y
    if self.wifi then return self.wifi.ciz(bb, x + d.w, y + math.floor((d.h - self.pil_boy) / 2), self.pil_boy) end -- 2-a-wifi.lua
    if self.ada then return d.w > 0 and package.loaded["rm_ada"](bb, x, y - px(4), d.w) end
    local pil = self.pil and package.loaded["rm_pil"] -- 2-a-pil.lua
    if not self.w and pil then self.w = pil(self.punto) end
    if self.secili then bb:paintRoundedRect(x, y, d.w, d.h, Blitbuffer.COLOR_BLACK, px(12)) end
    if not self.w and self.text then
        self.w = TextWidget:new{ text = self.text, face = Font:getFace("cfont", self.punto or 20), bold = self.kalin, padding = 0,
            fgcolor = self.secili and Blitbuffer.COLOR_WHITE or self.renk or Blitbuffer.COLOR_BLACK, max_width = d.w - 2 * (self.ic or 0) - (self.icon and b + px(10) or 0) }
    end
    if not self.s and self.icon then self.s = IconWidget:new{ icon = self.icon, width = b, height = b, alpha = true } end
    local orta = y + (self.orta_y and px(self.orta_y) or math.floor(d.h / 2))
    local ws = self.w and self.w:getSize() or { w = 0, h = 0 }
    local en = (self.s and b or 0) + (self.s and self.w and px(10) or 0) + ws.w
    local xx = self.yasla == "sol" and x + (self.ic or 0) or self.yasla == "sag" and x + d.w - en or x + math.floor((d.w - en) / 2)
    if not self.tam then self.cx, self.cen = xx, en end
    if self.s then self.s:paintTo(bb, xx, orta - math.floor(b / 2)); xx = xx + b + px(10) end
    if self.w then self.w:paintTo(bb, xx, orta - math.floor(ws.h / 2)) end
end
function Simge:free()
    if self.w then self.w:free() end
    if self.s then self.s:free() end
    self.w, self.s = nil, nil
end

-- Okuma istatistiği: sade pencere; "Hepsini göster" KOReader'ın ayrıntılı sayfasıdır
local ISTATISTIK = { { 3, "Bugün okuduğun süre" }, { 4, "Bugün okuduğun sayfa" }, { 5, "Bu kitapta toplam" }, { 0, "Bölümün bitmesine kalan" }, { 7, "Kitabın bitmesine kalan" },
    { 8, "Kaç gün okudun" }, { 9, "Günde ortalama" } }
local function sure_yaz(v)
    v = tostring(v == nil and "" or v)
    local s, d = v:match("^(%d+):(%d+):%d+$")
    if s then
        s, d = tonumber(s), tonumber(d)
        if s > 0 then return s .. " sa " .. d .. " dk" end
        return d > 0 and d .. " dk" or "1 dakikadan az"
    end
    if v == "" or v:find("nan") or v:find("inf") or v:find("N/A", 1, true) then return "—" end
    return v
end
local function bolum_suresi(ui) -- bölümün bitmesine kalan süre; bu kitapta hızın belli olana kadar nil
    local ok, r = pcall(function()
        local st, kalan = ui.statistics, package.loaded["rm_bolum_kalan"]
        if not (kalan and st and st:isEnabled() and st.avg_time and (st.book_read_pages or 0) >= 5) then return end
        local n = kalan(ui)
        local dk = n and math.floor(n * st.avg_time / 60 + 0.5)
        if not dk then return end
        if dk < 1 then return "1 dakikadan az" end
        return dk < 60 and dk .. " dk" or math.floor(dk / 60) .. " sa " .. dk % 60 .. " dk"
    end)
    if ok then return r end
    logger.warn("bölüm süresi:", r)
end
local istatistik
istatistik = function(ui, P)
    local function hepsi() ui:handleEvent(Event:new("ShowBookStats")) end
    local st = ui.statistics
    if not (st and st.isEnabled and st:isEnabled()) then
        UIManager:show(require("ui/widget/infomessage"):new{ text = "Bu kitap için okuma istatistiği tutulmuyor." })
        return
    end
    local ok, t = pcall(function() return st:getCurrentStat() end)
    if not ok or type(t) ~= "table" or #t < 9 then
        if not ok then logger.warn("istatistik:", t) end
        return hepsi()
    end
    local en, p = P.en(), P.pencere{ ui = ui, name = "okuma_cubugu" }
    local l = { P.baslik("Okuma istatistiği", nil, en, function() p:kapat(); package.loaded["rm_okuma_cubugu_ac"](ui) end), P.bosluk(10) }
    local sol = math.floor(en * 0.6)
    for _, x in ipairs(ISTATISTIK) do
        l[#l + 1] = HorizontalGroup:new{ align = "center",
            Simge:new{ text = x[2], punto = 18, width = sol, h = 42, yasla = "sol", callback = bos_is },
            Simge:new{ text = x[1] == 0 and (bolum_suresi(ui) or "—") or sure_yaz(t[x[1]][2]), punto = 18, kalin = true, width = en - sol, h = 42, yasla = "sag", callback = bos_is } }
    end
    l[#l + 1] = P.bosluk(12)
    local odul = package.loaded["rm_oduller"] -- 2-oduller.lua
    local satir = odul and odul.satir(P, en, function(o) p:kapat(); odul.ac(ui, P, o, function() istatistik(ui, P) end) end)
    if satir then l[#l + 1] = satir; l[#l + 1] = P.bosluk(10) end
    l[#l + 1] = P.dugmeler({ { text = "Hepsini göster", callback = function() p:kapat(); hepsi() end } }, en)
    p:kur(l):ac()
end

-- Kitap bilgisi: ad, yazar, sayfa, yüzde ve varsa tanıtım yazısı
local function kitap_bilgisi(ui, P)
    local en, p = P.en(), P.pencere{ ui = ui, name = "okuma_cubugu" }
    local o, f = ui.doc_props or {}, ui.view.footer or {}
    local adi = package.loaded["rm_kitap_adi"]
    local l = { P.baslik(adi and adi(ui) or o.display_title or "", nil, en, function() p:kapat(); package.loaded["rm_okuma_cubugu_ac"](ui) end), P.bosluk(10) }
    local sol = math.floor(en * 0.3)
    local function satir(ad, v)
        if not v or v == "" or v == "Unknown" then return end
        l[#l + 1] = HorizontalGroup:new{ align = "center",
            Simge:new{ text = ad, punto = 18, width = sol, h = 42, yasla = "sol", callback = bos_is },
            Simge:new{ text = tostring(v):gsub("%s*\n%s*", ", ") .. "", punto = 18, kalin = true, width = en - sol, h = 42, yasla = "sag", callback = bos_is } }
    end
    satir("Yazar", o.authors)
    satir("Dizi", o.series)
    if f.pageno and f.pages and f.pages > 0 then
        satir("Sayfa", f.pageno .. " / " .. f.pages)
        satir("Okunan", "%" .. math.floor(f.pageno / f.pages * 100 + 0.5))
    end
    local t = type(o.description) == "string" and o.description:gsub("<[^>]*>", " "):gsub("&nbsp;", " "):gsub("&amp;", "&"):gsub("%s+", " "):gsub("^ ", "") or ""
    if t ~= "" then
        l[#l + 1] = P.bosluk(8)
        l[#l + 1] = require("ui/widget/textboxwidget"):new{ text = t, face = Font:getFace("cfont", 17), width = en, height = px(250),
            height_adjust = true, height_overflow_show_ellipsis = true }
    end
    l[#l + 1] = P.bosluk(8)
    p:kur(l):ac()
end

-- "…" simgesinin altında açılan küçük liste; dışına dokununca yalnız o kapanır
local Acilir = InputContainer:extend{ name = "okuma_acilir" }
function Acilir:init()
    local g, boy = VerticalGroup:new{ align = "left" }, px(50)
    for i, x in ipairs(self.liste) do
        if i > 1 then g[#g + 1] = LineWidget:new{ dimen = Geom:new{ w = self.width, h = math.max(1, px(0.6)) }, background = Blitbuffer.COLOR_GRAY } end
        g[#g + 1] = Simge:new{ tam = true, text = x[1], punto = 19, width = self.width, h = 50, yasla = "sol", callback = function()
            UIManager:close(self, "ui", self.dimen)
            x[2]()
        end }
    end
    self[1] = g
    self.pay = px(16)
    self.dimen = Geom:new{ x = self.sag - self.width - 2 * self.pay, y = self.y, w = self.width + 2 * self.pay, h = g:getSize().h + 2 * px(4) }
end
function Acilir:getSize() return self.dimen end
function Acilir:paintTo(bb)
    local d, c, r = self.dimen, math.max(2, px(1.2)), px(12)
    bb:paintRoundedRect(d.x, d.y, d.w, d.h, Blitbuffer.COLOR_BLACK, r)
    bb:paintRoundedRect(d.x + c, d.y + c, d.w - 2 * c, d.h - 2 * c, Blitbuffer.COLOR_WHITE, r - c)
    self[1]:paintTo(bb, d.x + self.pay, d.y + px(4))
end
function Acilir:handleEvent(olay)
    local g = olay.handler == "onGesture" and olay.args and olay.args[1]
    if not g then
        if olay.handler == "onSetRotationMode" or olay.handler == "onSetDimensions" then UIManager:close(self, "ui", self.dimen) end
        return InputContainer.handleEvent(self, olay)
    end
    if g.ges == "touch" or g.ges == "pan" or g.ges == "hold" then return true end
    local d, p = self.dimen, g.pos
    if g.ges == "tap" and p and p.x >= d.x and p.x < d.x + d.w and p.y >= d.y and p.y < d.y + d.h then
        InputContainer.handleEvent(self, olay)
    else
        UIManager:close(self, "ui", d)
    end
    return true
end

-- Pile dokununca altında açılan küçük kutu: şarj ve pil tasarrufu. k: seçince önce açık pencereyi kapatır
local UYKU = { { "5 dk", 300 }, { "15 dk", 900 }, { "30 dk", 1800 }, { "1 saat", 3600 } }
local function pil_tasarrufu(ui, P)
    local en, a = P.en(), ui.autosuspend -- KOReader'ın kendiliğinden uyuma eklentisi
    local p = P.pencere{ yer = "ust", ui = ui, name = "rm_pil_tasarrufu" }
    local uyku, l = {}, { P.baslik("Pil tasarrufu", "%" .. Device:getPowerDevice():getCapacity(), en, function() p:kapat() end), P.bosluk(10) }
    if a and a.auto_suspend_timeout_seconds then
        for i, x in ipairs(UYKU) do
            uyku[i] = { text = x[1], secili = function() return a.auto_suspend_timeout_seconds == x[2] end, callback = function()
                a.auto_suspend_timeout_seconds = x[2]
                G_reader_settings:saveSetting("auto_suspend_timeout_seconds", x[2])
                pcall(function() a:_unschedule(); a:_start() end)
                p:yenile()
            end }
        end
        l[#l + 1] = P.secim("Uykuya geç", uyku, en); l[#l + 1] = P.bosluk(10)
    end
    if not Device.hasWifiToggle or Device:hasWifiToggle() then
        local function acik()
            local ok, e = pcall(function() return require("ui/network/manager"):isWifiOn() end)
            return ok and e and true or false
        end
        local function sec(ad, istenen)
            return { text = ad, secili = function() return acik() == istenen end, callback = function()
                if acik() == istenen then return end
                p:kapat()
                ui:handleEvent(Event:new("ToggleWifi"))
            end }
        end
        l[#l + 1] = P.secim("İnternet", { sec("Kapalı", false), sec("Açık", true) }, en); l[#l + 1] = P.bosluk(10)
    end
    p:kur(l):ac()
end
local function pil_kutusu(ui, P, y, k)
    local pd = Device:getPowerDevice()
    local durum = pd:isCharged() and "  ·  doldu" or pd:isCharging() and "  ·  şarj oluyor" or ""
    k = k or function(is) return is end
    local ac = k(function() pil_tasarrufu(ui, P) end)
    local liste = { { "Pil: %" .. pd:getCapacity() .. durum, ac }, { "Pil tasarrufu", ac } }
    local genis
    local bilgi, bos = package.loaded["rm_bilgi_ac"], package.loaded["rm_hafiza_bos"] -- 2-bilgi.lua
    if bilgi then
        bos = bos and bos()
        liste[#liste + 1] = { "Hafıza" .. (bos and ": " .. bos or ""), k(function() bilgi(ui) end) }
    end
    local h = package.loaded["rm_hazirla"] -- 2-hazirla.lua: prizdeyken yapılan iş; kitap açıkken çalışmaz, hepsi hazırsa satır yok
    if h and h.durum and h.sor and ui.file_chooser then
        local ok, n, hepsi = pcall(h.durum)
        if ok and n and n < hepsi then
            genis = true
            liste[#liste + 1] = { "Kitapları hazırla  ·  " .. n .. " / " .. hepsi, k(function() h.sor() end) }
        end
    end
    UIManager:show(Acilir:new{ width = px(genis and 270 or 210), sag = Screen:getWidth() - px(10), y = y, liste = liste }, "ui")
end
package.loaded["rm_pil_kutusu"] = pil_kutusu -- 2-remarkable.lua

-- Üst çubuk: saat ve pil; altında geri, ışık, Aa, istatistik, ayarlar, "…". k: önce pencereyi kapatıp sonra işi yapar
ust_satirlar = function(ui, P, k, acik_olan)
    local en, belge = P.en(), ui.document
    local durum = package.loaded["rm_durum_yazisi"]
    local iyi, d = pcall(function() return durum and durum() or os.date("%H:%M") end)
    local saat, pil = (iyi and d or ""):match("^(%d+:%d+)%s*(.*)$")
    local ada = package.loaded["rm_ada"] and px(70) or 0
    local yarim = math.floor((en - ada) / 2)
    local wifi, rp, pw, ph = package.loaded["rm_wifi"], package.loaded["rm_pil"], 0, 0 -- pilin solunda Wi-Fi işareti; dokununca İnternet
    if wifi and wifi.var and wifi.var() and package.loaded["rm_kablosuz"] and rp and pil ~= "" then
        local o = rp(17); local b = o:getSize(); pw, ph = b.w, b.h; o:free()
    else wifi = nil end
    local sag_en = en - yarim - ada
    local wen = wifi and math.min(px(56), sag_en - pw) or 0
    local simgeler = {}
    local gen, daha = px(50), nil
    local function s(icon, yazi, is, acik, secili) -- acik: pencere kapanmadan
        local w = Simge:new{ icon = icon, text = yazi, punto = 24, width = gen, secili = secili, callback = acik and is or k(is) }
        simgeler[#simgeler + 1] = w
        return w
    end
    s("rm.gunes", nil, function() P.ust(ui) end)
    local buyut = package.loaded["rm_buyut"] -- resimli kitapta yazı yerine büyütme, PDF'te görünüm
    local tamam, olur = pcall(function() return buyut and buyut.olur(ui) end)
    olur = tamam and olur
    if olur and ui.paging and not (belge.file or ""):lower():match("%.cb%w$") and ui.zooming then
        s(nil, "Aa", function() pdf_paneli(ui, buyut) end)
    elseif olur then
        s("rm.buyut", nil, function() buyut.ac(ui) end)
    elseif ui.rolling then
        if acik_olan == "yazi" then s(nil, "Aa", function() package.loaded["rm_okuma_cubugu_ac"](ui) end, false, true)
        else s(nil, "Aa", function() yeni_yazi(ui, P) end) end
    end
    s("rm.istatistik", nil, function() istatistik(ui, P) end)
    s("rm.ayar", nil, function() P.ayarlar(ui) end)
    daha = s("rm.daha", nil, function()
        UIManager:show(Acilir:new{ width = px(190), sag = Screen:getWidth() - px(10), y = daha.dimen.y + daha.dimen.h + px(5), liste = {
            { "Koleksiyona ekle", k(function() ui.collections:genAddToCollectionButton(ui.document.file).callback() end) }, -- 2-koleksiyon-sec.lua
            { "Kitap bilgisi", k(function() kitap_bilgisi(ui, P) end) },
            { "Sözlük", k(function() ui.dictionary:onShowDictionaryLookup() end) },
        } }, "ui")
    end, true)
    local eve = package.loaded["rm_ana_sayfa"]
    local geri
    geri = Simge:new{ isaretsiz = true, icon = "rm.geri", boy = 26, text = "Kitaplarım", punto = 21, kalin = true, yasla = "sol", width = en - #simgeler * gen,
            callback = k(function() if eve then eve(ui, geri.dimen) else ui:handleEvent(Event:new("Home")) end end) }
    local sira = HorizontalGroup:new{ align = "center", geri }
    local grup = HorizontalGroup:new{ align = "center" } -- simgeler yumuşak gri tek bir zeminde
    for _, w in ipairs(simgeler) do table.insert(grup, w) end
    table.insert(sira, P.zemin(grup))
    return {
        saat and HorizontalGroup:new{ align = "center",
            Simge:new{ text = saat, renk = package.loaded["rm_ton"], punto = 17, kalin = true, width = yarim, h = 24, yasla = "sol", callback = bos_is },
            Simge:new{ ada = true, width = ada, h = 24, callback = k(function() P.ust(ui) end) },
            wifi and Simge:new{ width = sag_en - wen - pw, h = 24, callback = bos_is } or P.bosluk(0),
            wifi and Simge:new{ wifi = wifi, isaretsiz = true, pil_boy = ph, width = wen, h = 24, callback = k(function() wifi.ac(ui) end) } or P.bosluk(0),
            Simge:new{ text = pil, renk = package.loaded["rm_ton"], pil = pil ~= "", punto = 17, kalin = true, width = wifi and pw or sag_en, h = 24, yasla = "sag", callback = function() pil_kutusu(ui, P, px(34), k) end } } or P.bosluk(1),
        P.bosluk(12), sira }
end

-- Kobo'nun kendi okuma ekranı gibi iki parça. Üstte: geri, ışık, Aa, istatistik, ayarlar.
-- Altta: sayfa ve çubuk, içindekiler (bulunduğun bölümün adı), notlar, arama.
local function yeni_pencere(ui, P)
    local en, p = P.en(), P.pencere{ ui = ui, name = "okuma_cubugu" }
    local function k(is) return function() p:kapat(); is() end end
    local belge, f, t = ui.document, ui.view.footer or {}, nil
    local hepsi, sayfa = f.pages or belge:getPageCount(), f.pageno or 1

    local ust = P.pencere{ yer = "ust", ui = ui, name = "okuma_ust" }
    ust:kur(ust_satirlar(ui, P, k))
    function ust:kapat() p:kapat() end -- üstteki çizgiye dokununca ikisi birden kapanır

    -- alt
    local l, cubuk = {}, nil
    local yer = package.loaded["rm_kaldigim_yer"] -- 2-kaldigim-yer.lua: dönüş satırları
    local yer_ok, donus = pcall(function() return yer and yer(ui) or {} end)
    if not yer_ok then logger.warn("dönüş satırları:", donus); donus = {} end
    for _, L in ipairs(donus) do
        t = {}
        for _, x in ipairs(L) do
            if x[3] ~= false then t[#t + 1] = { text = x[1], callback = k(x[2]) } end
        end
        if #t > 0 then l[#l + 1] = P.dugmeler(t, en); l[#l + 1] = P.bosluk(12) end
    end
    local function git(no) -- "Kaldığın yere dön" düğmesi geri getirir
        if ui.link then ui.link:addCurrentLocationToStack() end
        ui:handleEvent(Event:new("GotoPage", no))
    end
    if hepsi and hepsi > 1 then
        local function no(o) return math.floor(1 + o * (hepsi - 1) + 0.5) end
        local function bolume(yon) -- önceki ya da sonraki bölümün başı; pencere yeni yerle açık kalır
            local ok, hedef = pcall(function()
                if yon > 0 then return ui.toc:getNextChapter(sayfa) end
                return ui.toc:getPreviousChapter(sayfa)
            end)
            hedef = ok and hedef or yon > 0 and hepsi or 1
            if hedef == sayfa then return end
            p:kapat()
            git(hedef)
            UIManager:nextTick(function() if ReaderUI.instance == ui then package.loaded["rm_okuma_cubugu_ac"](ui) end end)
        end
        local yan = px(50)
        local sure = bolum_suresi(ui)
        cubuk = P.kaydirac{ width = en - 2 * yan, oran = (sayfa - 1) / (hepsi - 1),
            orta = function(o) return "Sayfa " .. no(o) .. " / " .. hepsi .. "   ·   %" .. math.floor(no(o) / hepsi * 100 + 0.5) .. (sure and no(o) == sayfa and "   ·   bölüm sonuna " .. sure or "") end,
            degisti = function(o, bitti) -- parmak kalkınca sayfa küçülür, sağa sola bakılır, "Buraya git" ile gidilir (2-yer-onizleme.lua)
                if not bitti then return end
                local hedef, ac = no(o), package.loaded["rm_onizleme"]
                if math.abs(hedef - sayfa) / hepsi < 0.02 then hedef = sayfa end -- yuvarlağa dokunuldu
                p:kapat()
                local iyi, acildi = pcall(function() return ac and ac(ui, nil, hedef) end)
                if not iyi then logger.warn("okuma çubuğu, küçük sayfa:", acildi) end
                if not (iyi and acildi) and hedef ~= sayfa then git(hedef) end
            end }
        l[#l + 1] = HorizontalGroup:new{ align = "top",
            Simge:new{ icon = "rm.onceki", boy = 26, width = yan, h = 62, orta_y = 45, yasla = "sol", callback = function() bolume(-1) end },
            cubuk,
            Simge:new{ icon = "rm.sonraki", boy = 26, width = yan, h = 62, orta_y = 45, yasla = "sag", callback = function() bolume(1) end } }
        l[#l + 1] = P.bosluk(10)
    end
    local sure = package.loaded["rm_sure_adi"]
    local iyi2, bolum = pcall(function() return sure and sure(ui) or ui.toc:getTocTitleByPage(sayfa) end)
    bolum = iyi2 and bolum and bolum ~= "" and bolum:gsub("%s+", " ") or "İçindekiler"
    l[#l + 1] = HorizontalGroup:new{ align = "center",
        P.zemin(Simge:new{ icon = "rm.liste", text = bolum, punto = 20, kalin = true, yasla = "sol", ic = px(14), width = en - 2 * px(62 + 9),
            callback = k(function() ui:handleEvent(Event:new("ShowToc")) end) }),
        HorizontalSpan:new{ width = px(9) },
        P.zemin(Simge:new{ icon = "rm.not", width = px(62), callback = k(function() notlarim(ui) end) }),
        HorizontalSpan:new{ width = px(9) },
        P.zemin(Simge:new{ icon = "rm.ara", width = px(62), callback = k(function() kitapta_ara(ui) end) }) }
    p:kur(l)
    if cubuk then table.insert(p.kaydiraclar, cubuk) end

    -- ikisi tek pencere gibi: üsttekine dokunuş alttakinden geçer, alttaki kapanınca üstteki de kapanır
    local isle = p.handleEvent
    function p:handleEvent(olay)
        local g = olay.handler == "onGesture" and olay.args and olay.args[1]
        if g and (g.ges == "tap" or g.ges == "hold") and g.pos and g.pos.y < ust.dimen.h and not self.tutulan then
            ust:handleEvent(olay)
            return true
        end
        return isle(self, olay)
    end
    function p:onCloseWidget() UIManager:close(ust, "ui", ust.dimen) end
    UIManager:show(ust, "ui", ust.dimen)
    p:ac()
    return true
end

local eski_cubuk = cubugu_ac
cubugu_ac = function(ui)
    local P = package.loaded["rm_pencere"]
    if P then
        local ok, hata = pcall(yeni_pencere, ui, P)
        if ok then return true end
        logger.warn("okuma penceresi:", hata)
    end
    return eski_cubuk(ui)
end
package.loaded["rm_okuma_cubugu_ac"] = cubugu_ac -- 2-pencere.lua: KOReader'ın alt çubuğu yerine

local onClose = ReaderUI.onClose
function ReaderUI:onClose(...) -- kitap kapanırken ya da yenilenirken açık kalan çubuk altta kalmasın
    for _, ad in ipairs({ "okuma_cubugu", "okuma_ust" }) do
        for i = #UIManager._window_stack, 1, -1 do
            local x = UIManager._window_stack[i]
            if x and x.widget.name == ad then pcall(UIManager.close, UIManager, x.widget) end
        end
    end
    return onClose(self, ...)
end

local init = ReaderUI.init
function ReaderUI:init(...)
    local sonuc = init(self, ...)
    local ok, hata = pcall(function()
        self:registerTouchZones({ {
            id = "rm_orta", ges = "tap", screen_zone = ORTA,
            overrides = { "tap_forward", "tap_backward" },
            handler = function()
                local iyi, acildi = pcall(cubugu_ac, self)
                if not iyi then logger.warn("okuma çubuğu:", acildi) end
                return iyi and acildi
            end,
        } })
        -- bağlantı ve işaretli yazı dokunuşları önce gelir
        for _, ad in ipairs({ "tap_link", "readerhighlight_tap", "readerhighlight_tap_select_mode" }) do
            if self.touch_zone_dg:checkNode(ad) then self.touch_zone_dg:addNodeDep("rm_orta", ad) end
        end
        self:registerTouchZones({}) -- sırayı yenile
    end)
    if not ok then logger.warn("okuma çubuğu kurulamadı:", hata) end
    return sonuc
end
