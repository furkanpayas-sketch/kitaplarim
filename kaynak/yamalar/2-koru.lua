-- Büyük kitaplarda (6 Meal, tefsirler) hazır sayfa düzenini korur.
-- Kitap yan çevrilir ya da yazısı denenip geri alınırsa hazır düzen bozulur, sonraki açılış 5 dakika sürerdi.
-- Burada düzenin bir yedeği saklanır; ayarlar aynıysa baştan dizmek yerine yedek geri konur.
-- Büyük kitap yan kapatıldıysa yine dik açılır. Kapatmak için bu dosyayı silin; yedekler: koreader/duzen_yedek
local DataStorage = require("datastorage")
local DocSettings = require("docsettings")
local LuaSettings = require("luasettings")
local ReaderRolling = require("apps/reader/modules/readerrolling")
local ReaderUI = require("apps/reader/readerui")
local UIManager = require("ui/uimanager")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local YER = DataStorage:getDataDir() .. "/duzen_yedek"
local EN_AZ = 6000000 -- düzeni bundan küçük olan kitap zaten çabuk dizilir
local GEC = 25        -- saniye: yedekle bile bundan uzun sürdüyse yedek işe yaramıyordur

local defter
local function D()
    defter = defter or LuaSettings:open(DataStorage:getSettingsDir() .. "/duzen_yedek.lua")
    return defter
end
local function yaz(yol, k)
    if k then D():saveSetting(yol, k) else D():delSetting(yol) end
    D():flush()
end
-- Kitabın önceki yazısıyla dizilmiş düzenleri de saklanır (en çok 2): yazı tipi ya da boy geri alınınca baştan dizilmez.
local ONCEKI, YER_KALSIN = 2, 3e9 -- YER_KALSIN: kartta bundan az boş yer varsa öncekiler tutulmaz
local function oncekine_al(yol) -- eldeki kaydı "önceki" yapar
    local k = D():readSetting(yol)
    if not k then return end
    local t = { }
    if k.imza and k.yedek then t[1] = { imza = k.imza, asil = k.asil, yedek = k.yedek, boy = k.boy } end
    for _, x in ipairs(k.onceki or {}) do
        if x.imza ~= k.imza then
            if #t < ONCEKI then t[#t + 1] = x else os.remove(x.yedek) end
        end
    end
    yaz(yol, #t > 0 and { onceki = t } or nil)
end
local function boy(p) return p and lfs.attributes(p, "mode") == "file" and lfs.attributes(p, "size") or nil end

-- sayfa düzenini belirleyen ayarlar; yön, koyuluk ve gece kipi düzeni değiştirmez
local ATLA = { copt_rotation_mode = true, copt_font_gamma = true, copt_nightmode_images = true }
local EK = { css = true, font_face = true, font_family_fonts = true, style_tweaks = true, text_lang = true,
    text_lang_embedded_langs = true, floating_punctuation = true, hyphenation = true, hyph_force_algorithmic = true,
    hyph_soft_hyphens_only = true, hyph_trust_soft_hyphens = true, cre_dom_version = true, book_style_tweak = true,
    book_style_tweak_enabled = true }
local function duz(v)
    if type(v) ~= "table" then return tostring(v) end
    local t = {}
    for a, b in pairs(v) do t[#t + 1] = tostring(a) .. ":" .. duz(b) end
    table.sort(t)
    return "{" .. table.concat(t, ",") .. "}"
end
local function imza(ds)
    local G = G_reader_settings -- kitap her zaman kendi kayıtlı ayarıyla açılır (2-okuma-ayari.lua yenisini sonra verir)
    local t = {}
    for k, v in pairs(ds.data) do
        if type(k) == "string" and not ATLA[k] and (EK[k] or k:find("^copt_")) then t[#t + 1] = k .. "=" .. duz(v) end
    end
    if #t < 5 then return end -- kitap daha hiç kaydedilmemiş
    table.sort(t)
    return table.concat(t, ";") .. ";G:" .. duz(G:readSetting("style_tweaks")) .. ";" .. tostring(G:readSetting("fallback_font"))
        .. (package.loaded["rm_yazi_imza"] and ";F:" .. package.loaded["rm_yazi_imza"]() or "") -- 2-bellek.lua
end

local function kopyala(a, b) -- yarım dosya kalmasın
    local gecici = b .. ".yarim"
    local hata = ffiUtil.copyFile(a, gecici)
    if hata or boy(gecici) ~= boy(a) then os.remove(gecici); return false end
    os.remove(b)
    return os.rename(gecici, b) and true or false
end

-- SAĞLAM KOPYA: KOReader büyük kitapta bellek yetmeyince hazır düzen dosyasını geçici depo gibi kullanır; o sırada yazı değişip
-- kitap kapanırsa dosya yarım kalır ve kitap baştan dizilirdi. Kitap okunurken düzenin denetlenmiş bir kopyası alınır, bozulursa geri konur.
local G_AZ = 1500000 -- bundan küçük düzen birkaç saniyede yeniden dizilir
local xx
local function saglam(yer) -- düzen dosyasının bütün parçaları tam mı (KOReader'ın açarken yaptığı denetimin aynısı)
    if xx == nil then
        local ok, l = pcall(function()
            local ffi = require("ffi")
            ffi.cdef("unsigned int XXH32(const void *, size_t, unsigned int);")
            local l = ffi.loadlib("xxhash", "0")
            return l.XXH32 and l
        end)
        xx = ok and l or false
    end
    local f = io.open(yer, "rb")
    if not f then return false end
    local ok, r = pcall(function()
        local ffi = require("ffi")
        local b = f:read(104)
        if not b or #b < 104 or b:sub(1, 12) ~= "CoolReader 3" then return false end
        local function oku(p, tur) return ffi.cast(tur .. " *", ffi.cast("const char *", p)) end
        local u = ffi.new("uint32_t[26]"); ffi.copy(u, b, 104)
        if u[10] ~= 0 then return false end -- yarım işaretli
        if not xx then return true end
        local function parca(yeri, n, ozet)
            if not f:seek("set", yeri) then return end
            local v = n > 0 and f:read(n) or ""
            return v and #v == n and tonumber(xx.XXH32(v, n, 0)) == ozet and v or nil
        end
        local dizin = parca(u[17], u[19], u[20])
        if not dizin or #dizin < 48 then return false end
        local n = math.floor(#dizin / 48)
        local p = oku(dizin, "const uint32_t")
        local tur0 = p and u[15] % 65536
        for i = 0, n - 1 do
            local a = i * 12
            if p[a + 1] ~= 0 and p[a + 1] % 65536 ~= tur0 and not parca(p[a + 3], p[a + 5], p[a + 8]) then return false end
        end
        return true
    end)
    f:close()
    if not ok then logger.warn("koru, denetim:", r); return true end
    return r
end
local g_defter
local function GD()
    g_defter = g_defter or LuaSettings:open(DataStorage:getSettingsDir() .. "/duzen_saglam.lua")
    return g_defter
end
local g_bitir -- süren kopya: g_bitir.yol, g_bitir.f(bekle)
local function g_oku(yol)
    if g_bitir and g_bitir.yol == yol then g_bitir.f(true) end
    local g = GD():readSetting(yol)
    if g and g.ayar and g.boy and boy(g.yedek) == g.boy then return g end
end
local g_pid
local function g_dur()
    if not g_pid then return end
    ffiUtil.terminateSubProcess(g_pid)
    local p = g_pid
    g_pid, g_bitir = nil, nil
    local function topla(n) if n > 0 and not ffiUtil.isSubProcessDone(p) then UIManager:scheduleIn(1, topla, n - 1) end end
    UIManager:scheduleIn(0.5, topla, 20)
end
local function g_al(yol, asil, ayar) -- açık kitabın kartta duran düzenini arkada kopyala
    local n = boy(asil)
    if not n or n < G_AZ or g_pid then return end
    local g = g_oku(yol)
    if g and g.asil == asil and g.boy == n and duz(g.ayar) == duz(ayar) then return end
    local ok, u = pcall(function() return require("util").diskUsage(DataStorage:getDataDir()).available end)
    if ok and u and u < 1e9 then return end
    if lfs.attributes(YER, "mode") ~= "directory" then lfs.mkdir(YER) end
    local ad = YER .. "/s_" .. asil:match("([^/]+)$")
    local yeni = g and g.yedek == ad .. ".a" and ad .. ".b" or ad .. ".a" -- eskisi, yenisi bitene kadar durur
    os.remove(yeni)
    g_pid = ffiUtil.runInSubProcess(function() if kopyala(asil, yeni) and not saglam(yeni) then os.remove(yeni) end end)
    if not g_pid then return end
    local p, bas = g_pid, os.time()
    local function bak(bekle)
        if g_pid ~= p then return end
        if bekle then -- kitap hemen yeniden açılıyor: kopya birkaç saniyede biter
            while not ffiUtil.isSubProcessDone(p) and os.time() - bas < 25 do ffiUtil.usleep(100000) end
        end
        if bekle or not ffiUtil.isSubProcessDone(p) then
            if bekle and boy(yeni) ~= n or os.time() - bas > 180 then return g_dur() end
            if not bekle then return UIManager:scheduleIn(2, bak) end
        end
        g_pid, g_bitir = nil, nil
        if boy(yeni) ~= n then os.remove(yeni); return end
        if g and g.yedek ~= yeni then os.remove(g.yedek) end
        GD():saveSetting(yol, { ayar = ayar, asil = asil, yedek = yeni, boy = n })
        GD():flush()
        logger.info("koru: sağlam kopya alındı,", os.time() - bas, "sn", yol)
    end
    g_bitir = { yol = yol, f = bak }
    UIManager:scheduleIn(2, bak)
end
local function g_koy(yol) -- bozulan düzenin yerine sağlam kopya; konduysa onun ayarı ve yeri
    local g = g_oku(yol)
    if not g then return end
    local t = os.time()
    os.remove((g.asil:gsub("%.keep$", "")))
    if not kopyala(g.yedek, g.asil) then return end
    logger.info("koru: bozulan düzenin yerine sağlamı kondu,", os.time() - t, "sn", yol)
    return g.ayar, g.asil
end
local k_pid, k_yol, k_bitir
local function koy_bekle(yol) if k_yol == yol and k_bitir then k_bitir(true) end end
local function g_koy_arkada(yol, bitince) -- kitap kapandı: okurken üstüne yazılan düzenin yerine arkada sağlamı konur
    local g = g_oku(yol)
    if not g or k_pid then return end
    os.remove((g.asil:gsub("%.keep$", "")))
    k_pid = ffiUtil.runInSubProcess(function() kopyala(g.yedek, g.asil) end)
    if not k_pid then return end
    local p, bas = k_pid, os.time()
    k_yol = yol
    k_bitir = function(bekle)
        if k_pid ~= p then return end
        while bekle and not ffiUtil.isSubProcessDone(p) and os.time() - bas < 40 do ffiUtil.usleep(100000) end
        if not bekle and not ffiUtil.isSubProcessDone(p) then return UIManager:scheduleIn(1, k_bitir) end
        k_pid, k_yol, k_bitir = nil, nil, nil
        if boy(g.asil) == g.boy and saglam(g.asil) then
            logger.info("koru: sağlam düzen arkada geri kondu,", os.time() - bas, "sn", yol)
            bitince(g.ayar, g.asil)
        end
    end
    UIManager:scheduleIn(1, k_bitir)
end
local bilinen = {} -- 2-okuma-ayari.lua: karttaki düzen sağlam ve ayarı biliniyor

-- açılmadan önce: gerekiyorsa yedeği geri koy
local function once(yol)
    local k = D():readSetting(yol)
    -- ağır kitapların hazır düzeni dik sayfa içindir; yan açılırsa hepsi baştan dizilir
    if not k and not yol:find("/.adds/hafif/", 1, true) or not DocSettings:hasSidecarFile(yol) then return end
    local ds = DocSettings:open(yol)
    local yon = ds:readSetting("copt_rotation_mode")
    if yon == 1 or yon == 3 then
        ds:saveSetting("copt_rotation_mode", 0)
        ds:flush()
    end
    if not k or bilinen[yol] then return end
    local im = imza(ds)
    if im and im ~= k.imza then
        for i, x in ipairs(k.onceki or {}) do
            if x.imza == im and boy(x.yedek) == x.boy then -- bu yazıyla daha önce dizilmişti
                table.remove(k.onceki, i)
                if k.imza and k.yedek then table.insert(k.onceki, 1, { imza = k.imza, asil = k.asil, yedek = k.yedek, boy = k.boy }) end
                k = { imza = x.imza, asil = x.asil, yedek = x.yedek, boy = x.boy, supheli = true, onceki = k.onceki }
                yaz(yol, k)
                break
            end
        end
    end
    if not im or im ~= k.imza then return end
    if not k.supheli and boy(k.asil) then return end
    if boy(k.yedek) ~= k.boy then yaz(yol, nil); return end
    local t = os.time()
    os.remove((k.asil:gsub("%.keep$", "")))
    if not kopyala(k.yedek, k.asil) then return end
    k.supheli = nil
    yaz(yol, k)
    logger.info("koru: hazır düzen geri kondu,", os.time() - t, "sn", yol)
    return true
end

local pid
local function durdur()
    if not pid then return end
    ffiUtil.terminateSubProcess(pid)
    local p = pid
    pid = nil
    local function topla(n) if n > 0 and not ffiUtil.isSubProcessDone(p) then UIManager:scheduleIn(1, topla, n - 1) end end
    UIManager:scheduleIn(0.5, topla, 20)
end

local doShowReader = ReaderUI.doShowReader
function ReaderUI:doShowReader(yol, provider, seamless, ...)
    pcall(durdur)
    local kondu
    if not seamless and not self.reloading then
        local ok, r = pcall(once, yol)
        if ok then kondu = r else logger.warn("koru:", r) end
        bilinen[yol] = nil
    end
    local t = os.time()
    local r = doShowReader(self, yol, provider, seamless, ...)
    if kondu and os.time() - t > GEC then
        logger.warn("koru: yedek işe yaramadı", yol)
        pcall(function()
            local k = D():readSetting(yol)
            if k and k.yedek then os.remove(k.yedek); k.imza, k.yedek = nil, nil; yaz(yol, k.onceki and { onceki = k.onceki } or nil) end
        end)
    end
    return r
end

-- okurken düzen değişti: eldeki hazır düzen artık güvenilmez
local eskiOlay = ReaderRolling.onDocumentPartiallyRerendered
function ReaderRolling:onDocumentPartiallyRerendered(...)
    self._rm_degisti = true
    pcall(function()
        local yol = self.ui.document.file
        local k = D():readSetting(yol)
        if k and not k.supheli then k.supheli = true; yaz(yol, k) end
    end)
    if eskiOlay then return eskiOlay(self, ...) end
end

-- temiz kapanan büyük kitabın düzenini arka planda yedekle
local bekleyen
local function yedekle()
    local b = bekleyen
    bekleyen = nil
    if not b or pid or ReaderUI.instance then return end
    local k = D():readSetting(b.yol)
    local ds = DocSettings:open(b.yol)
    local im = imza(ds)
    local n = boy(b.asil)
    if not im or not n or n < EN_AZ then return end
    if k and k.imza == im and k.asil == b.asil and boy(k.yedek) == k.boy then
        if k.supheli then k.supheli = nil; yaz(b.yol, k) end
        return
    end
    if lfs.attributes(YER, "mode") ~= "directory" then lfs.mkdir(YER) end
    oncekine_al(b.yol)
    k = D():readSetting(b.yol)
    local onceki = k and k.onceki or {}
    if #onceki > 0 then
        local ok, u = pcall(function() return require("util").diskUsage(YER).available end)
        if not ok or not u or u < YER_KALSIN then
            for _, x in ipairs(onceki) do os.remove(x.yedek) end
            onceki = {}
        end
    end
    yaz(b.yol, #onceki > 0 and { onceki = onceki } or nil) -- kopya bitmeden kapanırsa yarım yedek kullanılmasın
    local hedef, dolu = YER .. "/" .. b.asil:match("([^/]+)$"), {}
    for i = #onceki, 1, -1 do
        if onceki[i].imza == im then os.remove(onceki[i].yedek); table.remove(onceki, i) else dolu[onceki[i].yedek] = true end
    end
    local asil_hedef, n_ek = hedef, 0
    while dolu[hedef] do n_ek = n_ek + 1; hedef = asil_hedef .. "." .. n_ek end
    pid = ffiUtil.runInSubProcess(function() kopyala(b.asil, hedef) end)
    if not pid then return end
    local p, bas = pid, os.time()
    local function bak()
        if pid ~= p then return end
        if not ffiUtil.isSubProcessDone(p) then
            if os.time() - bas > 180 then return durdur() end
            return UIManager:scheduleIn(2, bak)
        end
        pid = nil
        if boy(hedef) == n and boy(b.asil) == n then
            yaz(b.yol, { imza = im, asil = b.asil, yedek = hedef, boy = n, onceki = #onceki > 0 and onceki or nil })
            logger.info("koru: düzen yedeklendi,", os.time() - bas, "sn", b.yol)
        end
    end
    UIManager:scheduleIn(2, bak)
end
local function yedekle_dene()
    local ok, h = pcall(yedekle)
    if not ok then logger.warn("koru:", h) end
end

local onClose = ReaderUI.onClose
function ReaderUI:onClose(...)
    local yol, asil, degisti
    pcall(function()
        if self.rolling and self.document and self.document.hasCacheFile and self.document:hasCacheFile() then
            local S = require("device").screen
            yol, asil = self.document.file, self.document:getCacheFilePath()
            degisti = self.rolling._rm_degisti or self.rolling.rendering_state or S:getWidth() > S:getHeight()
        end
    end)
    local r = onClose(self, ...)
    if yol and asil and not self.reloading then
        pcall(function()
            if degisti then -- yalnız yan çevrilip kapatıldıysa arkada 5 dakika baştan dizmeye gerek yok
                local k = D():readSetting(yol)
                if k and not k.supheli then k.supheli = true; yaz(yol, k) end
                local h = package.loaded["rm_hazirla"]
                local im = k and imza(DocSettings:open(yol))
                local var = im and im == k.imza and boy(k.yedek) == k.boy
                for _, x in ipairs(im and k.onceki or {}) do var = var or x.imza == im and boy(x.yedek) == x.boy end
                if var and h and h.birak then h.birak(yol) end
            else
                local k = D():readSetting(yol)
                if k and imza(DocSettings:open(yol)) ~= k.imza then oncekine_al(yol) end -- düzen tamamlandı; eski yedek geri konmasın
                bekleyen = { yol = yol, asil = asil }
                UIManager:unschedule(yedekle_dene)
                UIManager:scheduleIn(8, yedekle_dene)
            end
        end)
    end
    return r
end

-- 2-okuma-ayari.lua: yazısı değiştirilip düzeni bitmeden kapatılmış kitabın, yedeği duran hazır ayarı (yoksa nil)
local ANAHTAR = { "copt_font_size", "copt_line_spacing", "copt_h_page_margins", "copt_t_page_margin", "copt_b_page_margin", "font_face", "style_tweaks" }
local SERBEST = "font_family_all_inherit" -- 2-okuma-ayari.lua: yazı tipi seçilince açılır
local function hazir_ayar(yol, ds)
    local k = D():readSetting(yol)
    if not k or not k.imza or boy(k.yedek) ~= k.boy or imza(ds) == k.imza then return end
    local simdi = imza(ds)
    for _, x in ipairs(k.onceki or {}) do if x.imza == simdi then return end end -- bunun da hazır düzeni var (once geri koyar)
    local m, t, veri = ";" .. k.imza .. ";", {}, {}
    for _, a in ipairs(ANAHTAR) do
        local v = m:match(";" .. a .. "=([^;]*);")
        if v and a == "copt_h_page_margins" then
            local x, y = v:match("1:([%d.]+)"), v:match(",2:([%d.]+)")
            v = x and y and { tonumber(x), tonumber(y) }
        elseif v and a == "style_tweaks" then
            local b = {}
            for ad, d in v:gmatch("([^:,{}]+):(%a+)") do b[ad] = d == "true" end
            v = b
        elseif v and a ~= "font_face" then
            v = tonumber(v)
        end
        t[a] = v or nil
    end
    -- yalnız "yazı tipi seçildi" biçimi eklenmiş olabilir; kitabın öbür biçimleri farklıysa dokunma
    local function kalan(b)
        local c = {}
        for ad, d in pairs(b or {}) do if ad ~= SERBEST and not ad:find("^rm_arapca_") then c[ad] = d end end
        return duz(c)
    end
    local eb, yb = t.style_tweaks, ds:readSetting("style_tweaks")
    if kalan(eb) ~= kalan(yb) or eb and eb[SERBEST] and not (yb and yb[SERBEST]) then return end
    for a, b in pairs(ds.data) do veri[a] = b end
    for _, a in ipairs(ANAHTAR) do veri[a] = t[a] end
    if imza({ data = veri }) ~= k.imza then return end -- başka bir ayar da değişmiş
    return t
end
local function tazele(yol, asil) -- 2-hazirla.lua düzeni arkada tamamladı: eski yedek bırakılır, yenisi alınır
    oncekine_al(yol)
    local dz = package.loaded["rm_dizili"] -- 2-okuma-ayari.lua
    if dz then pcall(dz.tamam, yol, asil) end
    bekleyen = { yol = yol, asil = asil }
    UIManager:unschedule(yedekle_dene)
    UIManager:scheduleIn(3, yedekle_dene)
end
-- 2-bellek.lua: kitap açılırken çöktü. Önce yedek geri konur, yine olursa bütün hazır düzenleri bırakılır
local function onar(yol, hepsi)
    local k = D():readSetting(yol)
    if not k then return end
    if not hepsi then
        if k.imza and boy(k.yedek) == k.boy then k.supheli = true; yaz(yol, k) end
        return
    end
    for _, x in ipairs(k.onceki or {}) do if x.yedek then os.remove(x.yedek) end end
    if k.yedek then os.remove(k.yedek) end
    if k.asil then os.remove(k.asil) end
    yaz(yol, nil)
end
package.loaded["rm_koru"] = { onar = onar, hazir_ayar = hazir_ayar, tazele = tazele, anahtar = ANAHTAR,
    saglam = saglam, al = g_al, koy = g_koy, koy_arkada = g_koy_arkada, koy_bekle = koy_bekle, var = g_oku, bilinen = bilinen }

local quit = UIManager.quit
function UIManager:quit(...)
    UIManager:unschedule(yedekle_dene)
    pcall(durdur)
    pcall(g_dur)
    if k_pid then ffiUtil.terminateSubProcess(k_pid); k_pid, k_yol, k_bitir = nil, nil, nil end
    return quit(self, ...)
end
