-- Bütün kitaplar için ortak yazı ayarı: Andika, Arapça için Scheherazade New.
-- Kitap içi çubukta "Yazı boyutu > Bütün kitaplarda kullan" boyutu, satır aralığını, kenarı ve koyuluğu da ortak yapar.
-- Sonradan tek bir kitapta değiştirilen ayar o kitapta kalır. Kapatmak için bu dosyayı silin.
local ANAHTAR = { "copt_font_size", "copt_line_spacing", "copt_h_page_margins", "copt_font_gamma", "font_face" }

local DataStorage = require("datastorage")
local InfoMessage = require("ui/widget/infomessage")
local DocSettings = require("docsettings")
local Event = require("ui/event")
local ReaderConfig = require("apps/reader/modules/readerconfig")
local ReaderUI = require("apps/reader/readerui")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local G = G_reader_settings
if not G:readSetting("rm_yazi_zaman") and lfs.attributes(DataStorage:getDataDir() .. "/fonts/kitap/Andika-Regular.ttf", "mode") == "file" then
    G:saveSetting("cre_font", "Andika")
    G:saveSetting("fallback_font", "Scheherazade New")
    G:saveSetting("rm_yazi_zaman", 1)
end

-- Ortak ayar değiştikten sonra ilk kez açılan kitap baştan dizilmesin: önce eski ayarıyla, hazır haliyle açılır;
-- yeni ayar açılınca uygulanır. KOReader o an yalnız okunan bölümü dizer, kitabın gerisini okurken arkada tamamlar.
local function ayni_mi(a, b)
    if type(a) == "table" and type(b) == "table" then return a[1] == b[1] and a[2] == b[2] end
    return a == b
end
-- Üst ve alt boşluk: okurken sûre/bölüm ve kitap adı iri yazılsın (2-kitap-adi.lua). Resimli kitaplarda (çizgi roman) açılmaz.
local UST, ALT, ESKI_BOSLUK, BOSLUK = 44, 36, 15, "rm_bosluk" -- BOSLUK: bu kitaba verildi işareti
if G:readSetting("copt_t_page_margin") ~= UST or G:readSetting("copt_b_page_margin") ~= ALT then
    G:saveSetting("copt_t_page_margin", UST)
    G:saveSetting("copt_b_page_margin", ALT)
end
local function resimli(ui)
    local f = package.loaded["rm_resimli"] -- 2-kitap-adi.lua: true, false; daha belli değilse nil
    return f and f(ui)
end
local function boslugu_yaz(ui, u, a)
    local c = ui.document.configurable
    if c.t_page_margin == u and c.b_page_margin == a then return end
    c.t_page_margin, c.b_page_margin = u, a
    ui:handleEvent(Event:new("SetPageTopAndBottomMargin", { u, a }))
end
local function boslugu_ver(ui)
    if ReaderUI.instance ~= ui or not ui.document or not ui.document.configurable then return end
    if resimli(ui) then boslugu_yaz(ui, ESKI_BOSLUK, ESKI_BOSLUK) else boslugu_yaz(ui, UST, ALT) end
    ui.doc_settings:saveSetting(BOSLUK, 1)
end
local function bosluk_ayari(ui, ayar) -- ayarlar okunmadan hemen önce
    if ayar:readSetting(BOSLUK) or not ui or not ui.document or ui.paging then return end
    local function koy(u, a) ayar:saveSetting("copt_t_page_margin", u); ayar:saveSetting("copt_b_page_margin", a) end
    -- Burada kitap daha yüklenmemiştir: yalnız klasöründen belli olan çizgi roman bilinir, gerisi açılınca (boslugu_ver)
    if resimli(ui) then koy(ESKI_BOSLUK, ESKI_BOSLUK); ayar:saveSetting(BOSLUK, 1); return end
    if package.loaded["rm_cocuk"] then koy(UST, ALT); return end
    local h = package.loaded["rm_hazirla"]
    local ok, t = pcall(function() return h and h.eski and h.eski(ui.document.file) end)
    if ok and t and t.copt_t_page_margin == UST and t.copt_b_page_margin == ALT then
        koy(UST, ALT) -- şarjda yeni boşlukla dizildi; eskisiyle açılırsa hazır düzen tutmaz, kitap baştan dizilir
    elseif not ayar:readSetting("copt_t_page_margin") then
        if ok and t then koy(t.copt_t_page_margin, t.copt_b_page_margin)
        elseif ayar:readSetting("copt_font_size") then koy(ESKI_BOSLUK, ESKI_BOSLUK)
        else koy(UST, ALT) end
    end
    if ui.registerPostReaderReadyCallback then
        ui:registerPostReaderReadyCallback(function()
            UIManager:scheduleIn(0.5, function()
                local ok, hata = pcall(boslugu_ver, ui)
                if not ok then logger.warn("okuma ayarı, boşluk:", hata) end
            end)
        end)
    end
end
-- Yazı tipi. Birçok kitap kendi yazı tipini dayatır; seçilen tip gerçekten görünsün diye o kitapta bu kapatılır.
-- Arapça etkilenmez: seçeneklerin hiçbirinde Arap harfi yok, hepsi Scheherazade New'e düşer. rm_yazi_tipi: bütün kitaplar için seçildi.
local SERBEST = "font_family_all_inherit" -- KOReader'ın "kitabın yazı tiplerini yok say" biçimi
local function tip_serbest(ui)
    local b = ui.styletweak
    return not b or not b.doc_tweaks or b:isTweakEnabled(SERBEST) and true or false
end
local function tip_ver(ui, yuz)
    if not yuz or not ui.font then return end
    if not tip_serbest(ui) then
        ui.styletweak.doc_tweaks[SERBEST] = true
        if ui.font.font_face ~= yuz then -- ikisi birden, kitap bir kez dizilsin
            ui.font.font_face = yuz
            ui.document:setFontFace(yuz)
        end
        ui.styletweak:updateCssText(true)
    elseif ui.font.font_face ~= yuz then
        ui:handleEvent(Event:new("SetFont", yuz))
    end
end
package.loaded["rm_yazi_tipi"] = tip_ver -- 2-okuma-cubugu.lua
-- Arapçanın yazı tipi ayrı seçilir: kitapta Arapça diye işaretli yerlere uygulanan küçük bir biçim. Türkçeye dokunmaz.
-- Kelime mealinde kutunun kendisi (div) de "Arapça" işaretlidir ve içinde Türkçe vardır; o yüzden div yazılmaz.
local ARAPCA = { -- ad, yazı tipi, dosya, anlatımı
    { "Scheherazade", "Scheherazade New", "kitap/ScheherazadeNew-Medium.ttf", "açık ve iri" },
    { "Amiri", "Amiri", "kitap/Amiri-Regular.ttf", "eski matbaa" },
    { "Amiri Kur’an", "Amiri Quran", "kitap/AmiriQuran-Regular.ttf", "mushaf" },
    { "Lateef", "Lateef", "kitap/Lateef-Regular.ttf", "küçük ve sık" },
    { "Harmattan", "Harmattan", "kitap/Harmattan-Regular.ttf", "düz ve kalın" },
    -- Eklenmedi: Noto Naskh (âyet halkası harfe biniyor), Aref Ruqaa (durak işaretleri yok)
}
local function arapca_id(yuz) return "rm_arapca_" .. yuz:gsub("%W", ""):lower() end
local function arapca_css(yuz)
    local t = {}
    for _, e in ipairs({ "span", "p", "td", "li", "h1", "h2", "h3", "h4" }) do t[#t + 1] = "html body " .. e .. '[lang="ar"][lang]' end
    for _, e in ipairs({ ".ar.ar", ".ark.ark", ".arb.arb", "p.ar.ar span", "p.arname.arname" }) do t[#t + 1] = "html body " .. e end
    return table.concat(t, ", ") .. ' { font-family: "' .. yuz .. '" !important; }'
end
local ReaderStyleTweak = require("apps/reader/modules/readerstyletweak")
local bicim_init = ReaderStyleTweak.init
function ReaderStyleTweak:init(...)
    local r = bicim_init(self, ...)
    if self.tweaks_by_id then
        for _, x in ipairs(ARAPCA) do
            local id = arapca_id(x[2])
            self.tweaks_by_id[id] = { id = id, title = "Arapça: " .. x[1], css = arapca_css(x[2]), priority = 20 }
        end
    end
    return r
end
local function arapca_oku(ui) -- seçili biçim; yoksa nil (kitabın kendi Arapçası)
    for ad, acik in pairs(ui.styletweak and ui.styletweak.doc_tweaks or {}) do
        if acik == true and ad:find("^rm_arapca_") then return ad end
    end
end
local function arapca_ver(ui, id)
    if id == "" then id = nil end
    local b = ui.styletweak
    if not b or not b.doc_tweaks or arapca_oku(ui) == id then return end
    local eski = {}
    for ad in pairs(b.doc_tweaks) do if ad:find("^rm_arapca_") then eski[#eski + 1] = ad end end
    for _, ad in ipairs(eski) do b.doc_tweaks[ad] = nil end
    if id then b.doc_tweaks[id] = true end
    b:updateCssText(true)
end
package.loaded["rm_arapca_tipi"] = { liste = ARAPCA, id = arapca_id, oku = arapca_oku, ver = arapca_ver } -- 2-okuma-cubugu.lua
local function yeni_ayari_ver(ui, z)
    if ReaderUI.instance ~= ui or not ui.document or not ui.document.configurable then return end
    local c = ui.document.configurable
    local yuz = G:readSetting("cre_font")
    if G:isTrue("rm_yazi_tipi") then tip_ver(ui, yuz)
    elseif yuz and ui.font and ui.font.font_face ~= yuz then ui:handleEvent(Event:new("SetFont", yuz)) end
    if G:readSetting("rm_arapca") then arapca_ver(ui, G:readSetting("rm_arapca")) end
    local kenar = G:readSetting("copt_h_page_margins")
    if kenar and not ayni_mi(kenar, c.h_page_margins) then
        c.h_page_margins = { kenar[1], kenar[2] }
        ui:handleEvent(Event:new("SetPageHorizMargins", { kenar[1], kenar[2] }))
    end
    for _, x in ipairs({ { "line_spacing", "SetLineSpace" }, { "font_gamma", "SetFontGamma" }, { "font_size", "SetFontSize" } }) do
        local v = G:readSetting("copt_" .. x[1])
        if v and v ~= c[x[1]] then ui:handleEvent(Event:new(x[2], v)) end
    end
    ui.doc_settings:saveSetting("rm_yazi_zaman", z)
end
local function ortak_yaz(ayar, z) -- kitabın kendi yazısını bırak, ortak yazıyı kullan
    for _, k in ipairs(ANAHTAR) do ayar:delSetting(k) end
    if G:isTrue("rm_yazi_tipi") then
        local b = ayar:readSetting("style_tweaks") or {}
        b[SERBEST] = true
        ayar:saveSetting("style_tweaks", b)
    end
    local arap = G:readSetting("rm_arapca")
    if arap then
        local b = {}
        for ad, acik in pairs(ayar:readSetting("style_tweaks") or {}) do if not ad:find("^rm_arapca_") then b[ad] = acik end end
        if arap ~= "" then b[arap] = true end
        ayar:saveSetting("style_tweaks", b)
    end
    ayar:saveSetting("rm_yazi_zaman", z)
end
-- Bu kitabın yazısı değiştirilip düzeni bitmeden kapatıldıysa: hazır düzenin ayarıyla aç, istenen ayarı açılınca ver
local HEDEF = "rm_hedef"
local function yenisiyle_ac(yol) -- ortak yazı değişti, kitap şarjda onunla hazırlandı: eski yazıya uğramadan aç
    local h, z = package.loaded["rm_hazirla"], G:readSetting("rm_yazi_zaman")
    if not z or not h or not h.yeni_mi or not DocSettings:hasSidecarFile(yol) or not h.yeni_mi(yol) then return end
    local ds = DocSettings:open(yol)
    if ds:readSetting("rm_yazi_zaman") == z then return end
    ds:delSetting(HEDEF)
    ortak_yaz(ds, z)
    ds:flush()
    logger.info("okuma ayarı: yeni yazıyla açılıyor", yol)
    return true
end
-- KARTTAKİ DÜZEN: her kitabın kaydında (rm_dizili) hazır düzenin hangi ayarla dizildiği durur. Kitap hep onunla açılır, istenen
-- yazı açılınca verilir. Yazı değişince KOReader eski düzeni kartta bırakır; yenisi bitmeden kapanan kitap da böylece beklemez.
local DIZILI = "rm_dizili"
local ETKISIZ = { copt_rotation_mode = true, copt_font_gamma = true, copt_nightmode_images = true } -- düzeni değiştirmez
local EK = { css = true, font_face = true, font_family_fonts = true, style_tweaks = true, text_lang = true, text_lang_embedded_langs = true,
    floating_punctuation = true, hyphenation = true, hyph_force_algorithmic = true, hyph_soft_hyphens_only = true, hyph_trust_soft_hyphens = true,
    cre_dom_version = true, book_style_tweak = true, book_style_tweak_enabled = true }
local VERILIR = { copt_font_size = true, copt_line_spacing = true, copt_h_page_margins = true, copt_t_page_margin = true,
    copt_b_page_margin = true, font_face = true, style_tweaks = true } -- hedefi_ver açılınca verebilir
local function duz(v)
    if type(v) ~= "table" then return tostring(v) end
    local t = {}
    for a, b in pairs(v) do t[#t + 1] = tostring(a) .. ":" .. duz(b) end
    table.sort(t)
    return "{" .. table.concat(t, ",") .. "}"
end
local function kopya(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for a, b in pairs(v) do t[a] = kopya(b) end
    return t
end
local function duzen_ayari(veri)
    local t = {}
    for k, v in pairs(veri) do
        if type(k) == "string" and not ETKISIZ[k] and (EK[k] or k:find("^copt_")) and not (type(v) == "table" and next(v) == nil) then t[k] = kopya(v) end
    end
    return t
end
local function dosya_izi(yer)
    local n = yer and lfs.attributes(yer, "mode") == "file" and lfs.attributes(yer, "size")
    if n then return { yer = yer, boy = n, zaman = lfs.attributes(yer, "modification") } end
end
local function iz_tutar(iz) -- dosya o günden beri başka bir iş tarafından yenilenmediyse; kart saati 2 saniyeye yuvarlar
    local y = iz and dosya_izi(iz.yer)
    return y and y.boy == iz.boy and math.abs((y.zaman or 0) - (iz.zaman or 0)) <= 3
end
local function bicim_kalan(b) -- yazı tipi ve Arapça seçimi dışındaki biçimler
    local c = {}
    for ad, acik in pairs(b or {}) do if ad ~= SERBEST and not ad:find("^rm_arapca_") then c[ad] = acik end end
    return duz(c)
end
local function dizili_ac(yol) -- true: karttaki düzen biliniyor, kitap onunla açılacak
    if not DocSettings:hasSidecarFile(yol) then return end
    local koru = package.loaded["rm_koru"] or {} -- 2-koru.lua
    if koru.koy_bekle then koru.koy_bekle(yol) end
    local ds = DocSettings:open(yol)
    local d = ds:readSetting(DIZILI)
    if type(d) ~= "table" or not d.ayar then d = nil end
    local tutar = d and iz_tutar(d.iz)
    local g = koru.var and koru.var(yol)
    local yer = d and d.iz and d.iz.yer or g and g.asil
    -- boyu aynı, yalnız tarihi başka (dosya geri konmuş, kart saati değişmiş): tanınmayıp kitap baştan dizilirdi; denetlenmiş kopyası konur
    local tarih = d and d.iz and not tutar and g and g.asil == yer and g.boy == d.iz.boy and lfs.attributes(yer, "size") == g.boy
    if yer and koru.saglam and (d and d.bozuk or tarih or not koru.saglam(yer)) then
        local ayar, asil = koru.koy(yol)
        if not ayar then return end
        d, tutar = { ayar = ayar, iz = dosya_izi(asil) }, true
        ds:saveSetting(DIZILI, d)
        ds:flush()
    end
    if not tutar or d.yan then return end
    local simdi, farkli = duzen_ayari(ds.data), {}
    for k, v in pairs(simdi) do if duz(v) ~= duz(d.ayar[k]) then farkli[k] = true end end
    for k in pairs(d.ayar) do if simdi[k] == nil then farkli[k] = true end end
    if not next(farkli) then
        if koru.bilinen then koru.bilinen[yol] = true end
        return true
    end
    for k in pairs(farkli) do if not VERILIR[k] then return end end
    local eb, yb = d.ayar.style_tweaks, simdi.style_tweaks
    if bicim_kalan(eb) ~= bicim_kalan(yb) or eb and eb[SERBEST] and not (yb and yb[SERBEST]) then return end
    local hedef = ds:readSetting(HEDEF)
    if not hedef then
        hedef = {}
        for k in pairs(VERILIR) do hedef[k] = kopya(ds:readSetting(k)) end
        ds:saveSetting(HEDEF, hedef)
    end
    for k in pairs(farkli) do
        if d.ayar[k] ~= nil then ds:saveSetting(k, kopya(d.ayar[k])) else ds:delSetting(k) end
    end
    ds:flush()
    if koru.bilinen then koru.bilinen[yol] = true end
    logger.info("okuma ayarı: karttaki düzenle açılıyor", yol)
    return true
end
local YAVAS = 4 -- saniye: bundan uzun süren açılışta dizilen düzen hemen karta yazılır
local yon_istek -- yatay açılması istenen kitap (aşağıda): dönmeden önce dikey düzeni karta yazılsın
local function yan_mi() local S = require("device").screen; return S:getWidth() > S:getHeight() end
local function acildi(ui, sure, yenileme) -- kitap az önce açıldı, daha hiçbir ayar verilmedi
    if not ui or not ui.rolling or not ui.document or not ui.document.isCacheFileStale then return end
    local ds, b = ui.doc_settings, ui.document
    ds:delSetting(DIZILI)
    if not b:hasCacheFile() then return end
    if b:isCacheFileStale() then -- baştan dizildi, düzen daha kartta değil; şimdi yazı değişirse hiç yazılmazdı
        if (sure >= YAVAS or yon_istek and yon_istek.yol == b.file) and not yenileme then
            UIManager:nextTick(function()
                if ReaderUI.instance ~= ui or not ui.document or ui.rolling.rendering_state then return end
                logger.info("okuma ayarı: yeni düzen karta yazılıyor", ui.document.file)
                ui:reloadDocument(nil, true)
            end)
        end
        return
    end
    local onceki = {}
    for k, v in pairs(ds.data) do onceki[k] = v end
    local ok = pcall(function() ui:handleEvent(Event:new("SaveSettings")) end) -- eksik ayarlar da yazılsın
    local ayar = ok and duzen_ayari(ds.data)
    for k in pairs(ds.data) do if onceki[k] == nil then ds.data[k] = nil end end
    for k, v in pairs(onceki) do ds.data[k] = v end
    if not ayar then return end
    local yer, yol = b:getCacheFilePath(), b.file
    ds:saveSetting(DIZILI, { ayar = ayar, iz = dosya_izi(yer), yan = yan_mi() or nil })
    local koru = package.loaded["rm_koru"]
    if koru and koru.al and not yan_mi() then
        UIManager:scheduleIn(0.2, function() if ReaderUI.instance == ui then pcall(koru.al, yol, yer, ayar) end end)
    end
end
local onClose = ReaderUI.onClose
function ReaderUI:onClose(...)
    local yol, yer, yarim, yan, geri, yazildi
    pcall(function()
        local r, b = self.rolling, self.document
        if not r or not b or not b.isCacheFileStale or not b:hasCacheFile() then return end
        local hal = r.rendering_state
        if hal and r.RENDERING_STATE and hal == r.RENDERING_STATE.DO_RELOAD_DOCUMENT then return end
        yol, yer, yarim, yan = b.file, b:getCacheFilePath(), hal ~= nil, yan_mi()
        if yarim then -- eski düzenle açılacak: KOReader yeni yazıya bakıp onu geçersiz saymasın
            local d = self.doc_settings:readSetting(DIZILI)
            if d and iz_tutar(d.iz) then b.isBuiltDomStale = function() return false end; geri = b end
            -- uzak bir sayfaya gidilince KOReader yarım yeni düzeni hazır düzenin üstüne yazar: hiç kaydedilmesin, yerine kopyası konur
            local koru = package.loaded["rm_koru"]
            if d and koru and koru.var and koru.var(yol) and (b:isCacheFileStale() or not iz_tutar(d.iz)) then
                yazildi = true
                b:invalidateCacheFile()
            end
        end
    end)
    local r = onClose(self, ...)
    if geri then geri.isBuiltDomStale = nil end
    if self._rm_yatay and not self._rm_yeniden and yol then self._rm_yatay(yol) end
    if yol then
        local ok, h = pcall(function()
            if not DocSettings:hasSidecarFile(yol) then return end
            local ds, iz = DocSettings:open(yol), dosya_izi(yer)
            local d = ds:readSetting(DIZILI)
            if yarim then
                if not d then return end
                local koru = package.loaded["rm_koru"]
                if yazildi or not iz_tutar(d.iz) and koru and koru.var and koru.var(yol) then
                    yazildi, d.bozuk = true, true
                elseif not iz or not iz_tutar(d.iz) then
                    d = nil
                else
                    d.iz = iz
                end
            else
                d = iz and { ayar = duzen_ayari(ds.data), iz = iz, yan = yan or nil }
            end
            if d then ds:saveSetting(DIZILI, d) else ds:delSetting(DIZILI) end
            ds:flush()
            local koru, h = package.loaded["rm_koru"], package.loaded["rm_hazirla"]
            if yan and yarim and d and h and h.birak and not ds:readSetting(HEDEF) and duz(duzen_ayari(ds.data)) == duz(d.ayar) then
                h.birak(yol) -- yalnız yatay okundu, yazı aynı: dikey düzen duruyor, yeniden dizme
            end
            if yarim and d and h and h.birak and not (koru and koru.var and koru.var(yol)) then h.birak(yol) end -- kopyası yokken arkada dizme
            if yazildi and d and not self.reloading then
                koru.koy_arkada(yol, function(ayar, asil)
                    local s = DocSettings:open(yol)
                    s:saveSetting(DIZILI, { ayar = ayar, iz = dosya_izi(asil) })
                    s:flush()
                end)
            end
        end)
        if not ok then logger.warn("okuma ayarı, kapanış:", h) end
    end
    return r
end
-- 2-hazirla.lua yeni yazının düzenini ana ekranda tamamladı: artık karttaki düzen odur
package.loaded["rm_dizili"] = { tamam = function(yol, yer)
    if not DocSettings:hasSidecarFile(yol) then return end
    local ds = DocSettings:open(yol)
    for k, v in pairs(ds:readSetting(HEDEF) or {}) do ds:saveSetting(k, v) end
    ds:delSetting(HEDEF)
    ds:saveSetting(DIZILI, { ayar = duzen_ayari(ds.data), iz = dosya_izi(yer) })
    ds:flush()
end }
local function hazirla_ac(yol)
    local tamam, bilinen = pcall(dizili_ac, yol)
    if not tamam then logger.warn("okuma ayarı, karttaki düzen:", bilinen) elseif bilinen then return end
    local ok, oldu = pcall(yenisiyle_ac, yol)
    if not ok then logger.warn("okuma ayarı, yenisiyle:", oldu) elseif oldu then return end
    local koru = package.loaded["rm_koru"] -- 2-koru.lua
    if not koru or not DocSettings:hasSidecarFile(yol) then return end
    local ds = DocSettings:open(yol)
    if ds:readSetting(HEDEF) then return end -- geçen sefer daha verilemeden kapanmış; ayar zaten hazır düzenin ayarı
    local t = koru.hazir_ayar(yol, ds)
    if not t then return end
    local hedef = {}
    for _, k in ipairs(koru.anahtar) do
        hedef[k] = ds:readSetting(k)
        if t[k] ~= nil then ds:saveSetting(k, t[k]) else ds:delSetting(k) end
    end
    ds:saveSetting(HEDEF, hedef)
    ds:flush()
    logger.info("okuma ayarı: hazır düzenle açılıyor", yol)
end
-- YATAY: ana sayfa yatayken açılan kitap da yatay görünür. Hazır düzen dikey sayfa için olduğundan kitap onunla (beklemeden)
-- açılır, ekrana çizilmeden yatay döndürülür. Kapanınca ana sayfa yine yataydır. ev_yon KOReader kapanınca unutulur.
local Ekr = require("device").screen
local ev_yon, oto_yon
local function yatay_hazirla(yol)
    local m = Ekr:getRotationMode()
    ev_yon, yon_istek, oto_yon = nil, nil, nil
    if G:isTrue("lock_rotation") then return end
    if m == 0 then -- ana sayfa dikse kitap da dik açılır (önceden yatay ya da ters okunmuş olsa bile)
        if yol:lower():match("%.epub$") and DocSettings:hasSidecarFile(yol) then
            local ds = DocSettings:open(yol)
            if (ds:readSetting("copt_rotation_mode") or 0) ~= 0 then ds:saveSetting("copt_rotation_mode", 0); ds:flush() end
        end
        return
    end
    ev_yon = m
    if not yol:lower():match("%.epub$") then return end -- çizgi roman ve PDF'in kendi yön ayarı var
    yon_istek = { yol = yol, m = m }
    if not DocSettings:hasSidecarFile(yol) then return end
    local ds = DocSettings:open(yol)
    local d = ds:readSetting(DIZILI)
    local yon = m == 2 and 2 or type(d) == "table" and d.yan and iz_tutar(d.iz) and m or 0 -- düzeni zaten yatay dizilmişse doğrudan yatay; ters duruşun ölçüsü dikle aynıdır
    if ds:readSetting("copt_rotation_mode") ~= yon then ds:saveSetting("copt_rotation_mode", yon); ds:flush() end
end
local function yatay_dondur(ui, yol, sure, seamless)
    local i = yon_istek
    if not i or i.yol ~= yol or not ui.rolling then return end
    if ui.document:hasCacheFile() and ui.document:isCacheFileStale() and not seamless then return end -- düzen önce karta yazılıyor, birazdan yeniden açılır
    yon_istek = nil
    if Ekr:getRotationMode() == i.m then return end
    UIManager:nextTick(function() -- KOReader'ın "yalnız bu bölümü diz" kipi de bir sonraki adımda açılıyor
        if ReaderUI.instance ~= ui or not ui.document then return end
        local ok, hata = pcall(function()
            local koru, d = package.loaded["rm_koru"], ui.doc_settings:readSetting(DIZILI)
            if koru and koru.al and d and d.iz and not d.yan then koru.al(yol, d.iz.yer, d.ayar); koru.var(yol) end -- dikey düzenin kopyası dönmeden alınsın
            oto_yon = { yol = yol, m = i.m }
            ui:handleEvent(Event:new("SetRotationMode", i.m))
        end)
        if not ok then logger.warn("okuma ayarı, yatay:", hata) end
    end)
end
function ReaderUI:_rm_yatay(yol) -- yönü biz çevirdiysek kitabın kendi ayarı olarak kalmasın
    local o = oto_yon
    oto_yon = nil
    if not o or o.yol ~= yol or Ekr:getRotationMode() ~= o.m or not DocSettings:hasSidecarFile(yol) then return end
    local ds = DocSettings:open(yol)
    ds:saveSetting("copt_rotation_mode", 0)
    ds:flush()
end
local reloadDocument = ReaderUI.reloadDocument
function ReaderUI:reloadDocument(...)
    self._rm_yeniden = true
    return reloadDocument(self, ...)
end
do
    local FileManager = require("apps/filemanager/filemanager")
    local yon_ver = FileManager.setRotationMode
    if yon_ver then
        function FileManager:setRotationMode(...)
            if ev_yon and not G:isTrue("lock_rotation") then return self:onSetRotationMode(ev_yon) end
            return yon_ver(self, ...)
        end
    end
end
local doShowReader = ReaderUI.doShowReader
function ReaderUI:doShowReader(yol, provider, seamless, ...)
    if not seamless and not self.reloading then
        if not package.loaded["rm_cocuk"] then
            local iyi, h = pcall(yatay_hazirla, yol)
            if not iyi then logger.warn("okuma ayarı, yatay:", h) end
        end
        local ok, hata = pcall(hazirla_ac, yol)
        if not ok then logger.warn("okuma ayarı:", hata) end
    end
    local t = os.time()
    local r = doShowReader(self, yol, provider, seamless, ...)
    local ui = ReaderUI.instance
    if ui and ui.document and ui.document.file == yol then
        local ok, hata = pcall(acildi, ui, os.time() - t, seamless)
        if not ok then logger.warn("okuma ayarı, açılış:", hata) end
        ok, hata = pcall(yatay_dondur, ui, yol, os.time() - t, seamless)
        if not ok then logger.warn("okuma ayarı, yatay:", hata) end
    end
    return r
end
local function hedefi_ver(ui, h)
    if ReaderUI.instance ~= ui or not ui.document or not ui.document.configurable then return end
    local c = ui.document.configurable
    if h.style_tweaks and h.style_tweaks[SERBEST] then tip_ver(ui, h.font_face or ui.font and ui.font.font_face)
    elseif h.font_face and ui.font and ui.font.font_face ~= h.font_face then ui:handleEvent(Event:new("SetFont", h.font_face)) end
    do
        local arap
        for ad, acik in pairs(h.style_tweaks or {}) do if acik == true and ad:find("^rm_arapca_") then arap = ad end end
        arapca_ver(ui, arap)
    end
    local kenar = h.copt_h_page_margins
    if kenar and not ayni_mi(kenar, c.h_page_margins) then
        c.h_page_margins = { kenar[1], kenar[2] }
        ui:handleEvent(Event:new("SetPageHorizMargins", { kenar[1], kenar[2] }))
    end
    if h.copt_line_spacing and h.copt_line_spacing ~= c.line_spacing then ui:handleEvent(Event:new("SetLineSpace", h.copt_line_spacing)) end
    if h.copt_font_size and h.copt_font_size ~= c.font_size then ui:handleEvent(Event:new("SetFontSize", h.copt_font_size)) end
    if h.copt_t_page_margin and h.copt_b_page_margin then boslugu_yaz(ui, h.copt_t_page_margin, h.copt_b_page_margin) end
    ui.doc_settings:delSetting(HEDEF)
end

local onReadSettings = ReaderConfig.onReadSettings
function ReaderConfig:onReadSettings(ayar, ...)
    local z = G:readSetting("rm_yazi_zaman")
    local h = self.options and self.options.prefix == "copt" and ayar:readSetting(HEDEF)
    if h and ayar:readSetting("rm_yazi_zaman") ~= z then -- arada ortak ayar değişmiş; aşağıda o verilir
        if h.copt_t_page_margin then ayar:delSetting(BOSLUK) end
        ayar:delSetting(HEDEF)
    elseif h and package.loaded["rm_cocuk"] then
        for k, v in pairs(h) do ayar:saveSetting(k, v) end
        ayar:delSetting(HEDEF)
    elseif h and self.ui and self.ui.registerPostReaderReadyCallback then
        local ui = self.ui
        ui:registerPostReaderReadyCallback(function()
            UIManager:scheduleIn(0.5, function()
                local ok, hata = pcall(hedefi_ver, ui, h)
                if not ok then logger.warn("okuma ayarı:", hata) end
            end)
        end)
    end
    if z and self.options and self.options.prefix == "copt" and ayar:readSetting("rm_yazi_zaman") ~= z then
        local ui, hazir = self.ui, false
        if ui and ui.document and ui.registerPostReaderReadyCallback and not package.loaded["rm_cocuk"] then
            if ayar:readSetting("copt_font_size") then
                hazir = true
            else
                local h = package.loaded["rm_hazirla"] -- 2-hazirla.lua
                local ok, t = pcall(function() return h and h.eski and h.eski(ui.document.file) end)
                if ok and t then
                    for k, v in pairs(t) do ayar:saveSetting(k, v) end
                    hazir = true
                end
            end
        end
        if hazir then
            ui:registerPostReaderReadyCallback(function()
                UIManager:scheduleIn(0.5, function()
                    local ok, hata = pcall(yeni_ayari_ver, ui, z)
                    if not ok then logger.warn("okuma ayarı:", hata) end
                end)
            end)
        else
            ortak_yaz(ayar, z)
        end
    end
    if self.options and self.options.prefix == "copt" then
        local ok, hata = pcall(bosluk_ayari, self.ui, ayar)
        if not ok then logger.warn("okuma ayarı, boşluk:", hata) end
    end
    return onReadSettings(self, ayar, ...)
end

package.loaded["rm_yazi_herkese"] = function(ui)
    local c, z = ui.document.configurable, os.time()
    -- koyuluk sayfa düzenini değiştirmez; yalnız o değiştiyse hazırlık geçerli kalır
    local e, y = G:readSetting("copt_h_page_margins"), c.h_page_margins
    local ayni = G:readSetting("copt_font_size") == c.font_size and G:readSetting("copt_line_spacing") == c.line_spacing
        and (not y or (e and e[1] == y[1] and e[2] == y[2]))
    local tip = ui.font and ui.font.font_face
    if tip then
        local serbest = ui.styletweak ~= nil and tip_serbest(ui)
        ayni = ayni and G:readSetting("cre_font") == tip and (not serbest or G:isTrue("rm_yazi_tipi"))
        G:saveSetting("cre_font", tip)
        if serbest then G:saveSetting("rm_yazi_tipi", true) end
    end
    local arap = arapca_oku(ui) or ""
    if arap ~= (G:readSetting("rm_arapca") or "") then ayni = false; G:saveSetting("rm_arapca", arap) end
    if c.font_gamma then G:saveSetting("copt_font_gamma", c.font_gamma) end
    G:saveSetting("copt_font_size", c.font_size)
    G:saveSetting("copt_line_spacing", c.line_spacing)
    if c.h_page_margins then G:saveSetting("copt_h_page_margins", { c.h_page_margins[1], c.h_page_margins[2] }) end
    G:saveSetting("rm_yazi_zaman", z)
    ui.doc_settings:saveSetting("rm_yazi_zaman", z)
    UIManager:show(InfoMessage:new{ text = "Bundan sonra bütün kitaplar bu ayarla açılacak."
        .. (ayni and "" or "\n\nBeklemen gerekmez: her kitap, sen açınca yeni yazıya geçer.") })
end
