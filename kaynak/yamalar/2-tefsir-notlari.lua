-- Tefsir notlarım: tefsir ve meallerde altını çizdiklerin ve notların, sure sure ve âyet âyet bir arada. Yeri: Listelerim'deki kart
-- ve okurken "Tefsir" penceresi. Notların asıl yeri KOReader'ın kendi kaydıdır; buradaki dizin (koreader/settings/tefsir_notlari.lua)
-- kitap kapanırken yenilenir. Doğrudan âyete yazdıkların da aynı dosyadadır. Kapatmak için bu dosyayı silin.
local Blitbuffer = require("ffi/blitbuffer")
local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local DocSettings = require("docsettings")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local LuaSettings = require("luasettings")
local ReaderUI = require("apps/reader/readerui")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local function px(n) return require("device").screen:scaleBySize(n) end
local SIYAH = Blitbuffer.COLOR_BLACK
local KOYU = Blitbuffer.COLOR_GRAY_4 or SIYAH
local SOLUK = Blitbuffer.COLOR_GRAY_7 or SIYAH
local ARAP_YAZI = "kitap/ScheherazadeNew-Medium.ttf"
local KELIME = DataStorage:getDataDir() .. "/data/kuran_kelime.sqlite"
local AY = { "Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık" }

local function A() return package.loaded["rm_ayet"] end -- 2-tefsir.lua
local function var(yol) return yol and lfs.attributes(yol, "mode") == "file" end
local function kirp(s) return (s or ""):gsub("^%s+", ""):gsub("%s+$", "") .. "" end

-- 1) Kayıt ------------------------------------------------------------------------------------------
-- kitap[yol] = { { s sure, a âyet, b birlikte açıklananların sonuncusu, p yer, t çizilen yazı, n not, z "2026-12-24 21:10:05" }, … }; s yoksa âyeti henüz bilinmiyor
-- ozel = { { s, a, n, z }, … } doğrudan âyete yazılanlar
local defter
local function ac()
    defter = defter or LuaSettings:open(DataStorage:getSettingsDir() .. "/tefsir_notlari.lua")
    return defter
end
local function kitap_kaydi() return ac():readSetting("kitap", {}) end
local function ozel() return ac():readSetting("ozel", {}) end
local function yaz() ac():saveSetting("kitap", kitap_kaydi()); defter:saveSetting("ozel", ozel()); defter:flush() end

local function isaretler(L) -- KOReader kaydından yalnız altı çizilenler; sayfa işaretleri değil
    local t = {}
    for _, m in ipairs(type(L) == "table" and L or {}) do
        if m.drawer and type(m.pos0) == "string" then
            t[#t + 1] = { p = m.pos0, t = kirp(m.text), n = m.note and kirp(m.note) ~= "" and kirp(m.note) or nil, z = m.datetime or "" }
        end
    end
    return t
end
local function ayni(x, y)
    if #x ~= #y then return false end
    for i = 1, #x do
        for _, k in ipairs({ "p", "t", "n", "z", "s", "a", "b" }) do if x[i][k] ~= y[i][k] then return false end end
    end
    return true
end
-- açık kitabın dizinini yenile; âyet yalnız kitap açıkken kesin bulunur
local function esitle(ui)
    local a = A()
    if not a or not ui or not ui.document or not ui.rolling or not ui.annotation then return end
    local yol = ui.document.file
    local k = a.kitap(ui)
    if not k and #a.sorgula("SELECT id FROM kitap WHERE yol = ? OR acilan = ?;", yol, yol) == 0 then return end
    local K, yeni, bilinen = kitap_kaydi(), isaretler(ui.annotation.annotations), {}
    local eski = K[yol] or {}
    for _, e in ipairs(eski) do if e.s then bilinen[e.p] = e end end
    for _, y in ipairs(yeni) do
        local e = bilinen[y.p]
        if e then y.s, y.a, y.b = e.s, e.a, e.b
        elseif k then
            local ok, s, ayet = pcall(a.bul, ui, k, y.p)
            if ok then
                y.s, y.a = s, ayet
                -- tefsir birkaç âyeti birlikte açıklıyorsa ve çizilen yer o âyetlerin ardındaysa: son âyet
                local r = s and a.sorgula("SELECT no, yer FROM isaret WHERE kitap = ? AND parca = ? AND sure = ? AND ayet = ? ORDER BY no DESC LIMIT 1;",
                    k.id, tonumber(y.p:match("DocFragment%[(%d+)%]")) or 0, s, ayet)[1]
                local ic = r and "/body/DocFragment[" .. r[2]:gsub("/", "]/body/", 1)
                if r and not (y.p:sub(1, #ic) == ic and y.p:sub(#ic + 1, #ic + 1):find("^[/.]")) then
                    local son = a.sorgula("SELECT max(ayet) FROM isaret WHERE kitap = ? AND no = ? AND sure = ?;", k.id, r[1], s)[1]
                    if son and son[1] and son[1] > ayet then y.b = son[1] end
                end
            else logger.warn("tefsir notları, âyet:", s) end
        end
    end
    if K[yol] and ayni(eski, yeni) or not K[yol] and #yeni == 0 then return end
    K[yol] = yeni
    yaz()
end
local function guvenli_esitle(ui)
    local ok, hata = pcall(esitle, ui)
    if not ok then logger.warn("tefsir notları, eşitleme:", hata) end
end
local saveSettings = ReaderUI.saveSettings
function ReaderUI:saveSettings(...) -- kitap kapanırken ve uykuda
    guvenli_esitle(self)
    return saveSettings(self, ...)
end

-- 2) Kitaplar ve toplama ------------------------------------------------------------------------------
local kitaplar -- { {id, ad, asil yol, açılan yol, satir}, … }; aynı tefsirin iki sırası aynı adı taşır
local ORTAK = { { "Ibn_Kesir", "İbn Kesîr" }, { "Kessaf", "Keşşâf" }, { "6 Meal", "6 Meal" } }
local function kitaplari_al()
    if kitaplar then return kitaplar end
    local t = {}
    for _, r in ipairs(A().sorgula("SELECT id, ad, coalesce(kisa, ''), acilan, yol, satir FROM kitap ORDER BY sira IS NULL, sira, id;")) do
        local ad = r[3] ~= "" and r[3] or r[2]
        for _, o in ipairs(ORTAK) do if r[4]:find(o[1], 1, true) then ad = o[2] end end
        t[#t + 1] = { id = r[1], ad = ad:gsub(" %(.*$", "") .. "", acilan = r[4], yol = r[5], satir = r[6] }
    end
    kitaplar = t
    return t
end
-- bu özellikten önceki işaretler: kitabın kendi kaydından; âyeti, kitap bir kez açılıp kapanınca bulunur
local eskiler_alindi
local function eskileri_al()
    if eskiler_alindi then return end -- açılıştan sonra bir kez
    eskiler_alindi = true
    local K, degisti = kitap_kaydi(), false
    for _, k in ipairs(kitaplari_al()) do
        for _, yol in ipairs({ k.acilan, k.yol }) do
            if not K[yol] and var(yol) and DocSettings:hasSidecarFile(yol) then
                local ok, L = pcall(function() return isaretler(DocSettings:open(yol):readSetting("annotations")) end)
                if ok and #L > 0 then K[yol] = L; degisti = true end
                if not ok then logger.warn("tefsir notları, eski kayıt:", L) end
            end
        end
    end
    if degisti then yaz() end
end
-- bütün notlar: { s, a, ad, t, n, z, p, k, ozel }
local function topla(sure)
    local t, K, goruldu = {}, kitap_kaydi(), {}
    for _, k in ipairs(kitaplari_al()) do
        for _, yol in ipairs({ k.acilan, k.yol }) do
            if not goruldu[yol] then
                goruldu[yol] = true
                for _, e in ipairs(K[yol] or {}) do
                    if not sure or e.s == sure then t[#t + 1] = { s = e.s, a = e.a, b = e.b, p = e.p, t = e.t, n = e.n, z = e.z, k = k, dosya = yol, ad = k.ad } end
                end
            end
        end
    end
    for _, e in ipairs(ozel()) do
        if not sure or e.s == sure then t[#t + 1] = { s = e.s, a = e.a, n = e.n, z = e.z, ozel = e, ad = "Kendi notum" } end
    end
    return t
end
local sureler
local function sure_ad(no)
    if not sureler then
        sureler = {}
        for _, r in ipairs(A().sorgula("SELECT no, ad FROM sure ORDER BY no;")) do sureler[r[1]] = r[2] end
    end
    return sureler[no] or "?"
end
local function ayet_sayisi(no)
    local r = A().sorgula("SELECT max(ayet) FROM isaret WHERE kitap = (SELECT id FROM kitap WHERE sira = 1) AND sure = ?;", no)[1]
    return r and r[1] or 286
end
local function tarih(z)
    local ay, gun = (z or ""):match("^%d+%-(%d+)%-(%d+)")
    return ay and tonumber(gun) .. " " .. (AY[tonumber(ay)] or "") or ""
end
-- âyetin Arapçası ve senin sade cümlen
local function ayet_metni(L, sure)
    local t = {}
    if not var(KELIME) then return t end
    local ok, hata = pcall(function()
        local db = require("lua-ljsqlite3/init").open(KELIME, "ro")
        local iyi, h = pcall(function()
            local st = db:prepare("SELECT y.t, m.t FROM ayet y JOIN meal m ON m.s = y.s AND m.a = y.a WHERE y.s = ? AND y.a = ?;")
            for a in pairs(L) do
                local r = st:reset():bind(sure, a):step()
                if r then t[a] = { r[1], r[2] } end
            end
            st:close()
        end)
        db:close()
        if not iyi then error(h) end
    end)
    if not ok then logger.warn("tefsir notları, âyet metni:", hata) end
    return t
end

-- 3) Yazma ----------------------------------------------------------------------------------------------
local function not_yaz(sure, ayet, e, bitince)
    local d
    d = InputDialog:new{
        title = sure_ad(sure) .. " " .. ayet, input = e and e.n or "", input_hint = "Bu âyetten ne anladın?", allow_newline = true, text_height = px(170),
        buttons = { {
            { text = "Vazgeç", id = "close", callback = function() UIManager:close(d) end },
            { text = "Kaydet", is_enter_default = false, callback = function()
                local y = kirp(d:getInputText())
                if y == "" then return end
                if e then e.n = y else table.insert(ozel(), { s = sure, a = ayet, n = y, z = os.date("%Y-%m-%d %H:%M:%S") }) end
                yaz()
                UIManager:close(d)
                if bitince then bitince() else UIManager:show(InfoMessage:new{ text = "Not kaydedildi.", timeout = 2 }) end
            end },
        } },
    }
    UIManager:show(d)
    if d.onShowKeyboard then d:onShowKeyboard() end
end
local function ayet_sor(sure, bitince)
    local d
    d = InputDialog:new{
        title = sure_ad(sure) .. " Sûresi, kaçıncı âyet?", input_type = "number", input_hint = "1 - " .. ayet_sayisi(sure),
        buttons = { {
            { text = "Vazgeç", id = "close", callback = function() UIManager:close(d) end },
            { text = "Devam", is_enter_default = true, callback = function()
                local n = tonumber(d:getInputText())
                if not n or n < 1 or n > ayet_sayisi(sure) or n % 1 ~= 0 then return end
                UIManager:close(d)
                not_yaz(sure, n, nil, bitince)
            end },
        } },
    }
    UIManager:show(d)
    if d.onShowKeyboard then d:onShowKeyboard() end
end

-- 4) Ekranlar ---------------------------------------------------------------------------------------------
local acik = {}
local function hepsini_kapat()
    for i = #acik, 1, -1 do
        local w = acik[i]
        w.kapaninca = nil
        if not w.kapandi then w:kapat() end
    end
    acik = {}
end
local function kitapta_ac(m, ust)
    local yere_ac = package.loaded["rm_yere_ac"]
    if not yere_ac or not m.k then return end
    local no, alt = m.p:match("DocFragment%[(%d+)%]/body/?(.*)$")
    local yer = no and (no .. (alt ~= "" and "/" .. alt or "")) or "1"
    if not (var(m.k.yol) or var(m.k.acilan)) then UIManager:show(InfoMessage:new{ text = "Bu kitap kartta bulunamadı." }); return end
    hepsini_kapat()
    if ust and not ust.kapandi then ust.kapaninca = nil; ust:kapat() end
    local r = A().sorgula("SELECT no FROM isaret WHERE kitap = ? AND parca = ? LIMIT 1;", m.k.id, tonumber(no) or 1)[1]
    yere_ac({ yol = m.k.yol, acilan = m.dosya, yer = yer, oran = math.min(1, (r and r[1] or 0) / math.max(1, m.k.satir)) })
end

local Notlar, Sure
local function siniflar()
    if Notlar then return true end
    local Ekran = package.loaded["rm_ekran"]
    if not Ekran or not A() then return false end
    local SOL = 18

    local function kutu(m, yuz, en, renk, satir, hiza)
        return TextBoxWidget:new{ text = m, face = yuz, width = en, alignment = hiza or "left", fgcolor = renk, line_height = hiza == "right" and 0.6 or 0.25, -- harekeli Arapça satırlar birbirine değmesin
            height = math.floor(yuz.size * (hiza == "right" and 1.65 or 1.3) * satir), height_adjust = true, height_overflow_show_ellipsis = true }
    end
    -- bir not: üstte kitap ve gün, altında çizilen yazı, onun altında kendi notun (solunda çizgiyle)
    local function not_satiri(self, m)
        local en, ara, t = self.dimen.w - 2 * px(SOL), px(6), {}
        local h = px(12)
        local g = tarih(m.z)
        local w = require("ui/widget/textwidget"):new{ text = m.ad .. (m.b and "  ·  " .. m.a .. "-" .. m.b .. ". âyetler" or "") .. (g ~= "" and "  ·  " .. g or ""), face = Font:getFace("cfont", 14), padding = 0, max_width = en, fgcolor = KOYU }
        t[1] = { w, 0, h }
        h = h + w:getSize().h + ara
        if m.t and m.t ~= "" then
            local q = kutu(m.t, Font:getFace("cfont", 18), en, SIYAH, 4)
            t[#t + 1] = { q, 0, h }
            h = h + q:getSize().h + ara
        end
        local cizgi
        if m.n then
            local q = kutu(m.n, Font:getFace("cfont", 18), en - px(16), SIYAH, 5)
            t[#t + 1] = { q, px(16), h }
            cizgi = { h, q:getSize().h }
            h = h + q:getSize().h + ara
        end
        h = h + px(6)
        return { h = h, birak = function() for _, p in ipairs(t) do p[1]:free() end end, ciz = function(y)
            for _, p in ipairs(t) do self:koy(p[1], px(SOL) + p[2], y + p[3]) end
            if cizgi then self:cizgi(px(SOL), y + cizgi[1], px(4), SIYAH, cizgi[2]) end
            self:cizgi(px(SOL), y + h - math.max(1, px(0.5)), en)
            self:yer(0, y, self.dimen.w, h, function() self:ac(m) end, function() self:menu(m) end)
        end }
    end
    -- satırları sayfalara böler; çizilmeyen sayfaların yazıları bırakılır
    local function dok(self, t, y0, y1)
        local kac = Ekran.dok(self, t, y0, y1)
        local cizilen = {}
        for _, p in ipairs(self.parca) do cizilen[p.w] = true end
        for _, s in ipairs(t) do if s.birak and not s.gorundu then s.birak() end end
        return kac
    end
    local function say_gorunen(s) local ciz = s.ciz; if s.birak then s.ciz = function(y) s.gorundu = true; ciz(y) end end return s end

    local Ortak = Ekran:extend{}
    function Ortak:ac(m)
        if m.ozel then return not_yaz(m.s, m.a, m.ozel, function() self:tazele() end) end
        kitapta_ac(m, self.ustteki)
    end
    function Ortak:menu(m)
        local d
        local function dugme(ad, f) return { { text = ad, callback = function() UIManager:close(d); f() end } } end
        local b = { dugme("Tamamını oku", function()
            UIManager:show(require("ui/widget/textviewer"):new{ title = m.s and sure_ad(m.s) .. " " .. m.a .. "  ·  " .. m.ad or m.ad, text = (m.t and m.t ~= "" and m.t .. (m.n and "\n\n— " or "") or "") .. (m.n or "") })
        end) }
        if m.ozel then
            b[#b + 1] = dugme("Düzenle", function() self:ac(m) end)
            b[#b + 1] = dugme("Sil", function()
                UIManager:show(ConfirmBox:new{ text = "Bu not silinsin mi?", ok_text = "Sil", cancel_text = "Vazgeç", ok_callback = function()
                    for i, e in ipairs(ozel()) do if e == m.ozel then table.remove(ozel(), i); break end end
                    yaz()
                    self:tazele()
                end })
            end)
        else
            b[#b + 1] = dugme("Kitapta aç", function() self:ac(m) end)
        end
        d = ButtonDialog:new{ title = m.s and sure_ad(m.s) .. " " .. m.a or m.ad, title_align = "center", buttons = b }
        UIManager:show(d)
    end

    Notlar = Ortak:extend{}
    function Notlar:kur()
        self:bosalt()
        local L, S, yersiz = topla(), {}, {}
        for _, m in ipairs(L) do
            if m.s then S[m.s] = S[m.s] or {}; table.insert(S[m.s], m) else yersiz[#yersiz + 1] = m end
        end
        local n = 0
        for _ in pairs(S) do n = n + 1 end
        self:ust("Tefsir notlarım", #L == 0 and "Boş" or #L .. " not" .. (n > 0 and "  ·  " .. n .. " sure" or ""))
        local t = {}
        for no = 1, 114 do
            if S[no] then
                local say, sira, enson = {}, {}, ""
                for _, m in ipairs(S[no]) do
                    if not say[m.ad] then sira[#sira + 1] = m.ad end
                    say[m.ad] = (say[m.ad] or 0) + 1
                end
                for i, ad in ipairs(sira) do sira[i] = ad .. " " .. say[ad] end
                t[#t + 1] = self:satir(no .. "  " .. sure_ad(no), table.concat(sira, "  ·  "), #S[no] .. " not", function() Sure.goster(no, self) end)
            end
        end
        if #yersiz > 0 then
            t[#t + 1] = self:ara_baslik("ÂYETİ HENÜZ BELLİ OLMAYANLAR")
            for _, m in ipairs(yersiz) do t[#t + 1] = say_gorunen(not_satiri(self, m)) end
        end
        local kac = dok(self, t, px(118), self.dimen.h - px(38))
        if #t == 0 then
            self:koy(kutu("Tefsir okurken bir yerin altını çiz ya da not yaz; kitabı kapatınca burada, kendi âyetinin altında görünür.\n\nBir âyete doğrudan yazmak için kelimeye dokun, Tefsir'e bas, “Not yaz”ı seç.",
                Font:getFace("cfont", 18), self.dimen.w - 2 * px(SOL), KOYU, 8), px(SOL), px(134))
        end
        self:sayfa_no(kac, true)
    end

    Sure = Ortak:extend{}
    function Sure.goster(no, sahip)
        local w = Sure:new{ no = no, ustteki = sahip and sahip.ustteki, kapaninca = sahip and function() if not sahip.kapandi then sahip:tazele() end end }
        acik[#acik + 1] = w
        UIManager:show(w, "partial")
    end
    function Sure:kur()
        self:bosalt()
        local L = topla(self.no)
        table.sort(L, function(x, y) if x.a ~= y.a then return x.a < y.a end return (x.z or "") < (y.z or "") end)
        self:ust(sure_ad(self.no) .. " Sûresi", #L == 0 and "Henüz not yok" or #L .. " not")
        local ayetler = {}
        for _, m in ipairs(L) do ayetler[m.a] = true end
        local M = ayet_metni(ayetler, self.no)
        local t, once, en = {}, nil, self.dimen.w - 2 * px(SOL)
        for _, m in ipairs(L) do
            if m.a ~= once then -- âyetin kendisi: Arapçası ve sade cümlesi
                once = m.a
                t[#t + 1] = self:ara_baslik(m.a .. ". ÂYET")
                local x = M[m.a]
                if x then
                    local a = kutu(x[1], Font:getFace(ARAP_YAZI, 23) or Font:getFace("cfont", 23), en, SIYAH, 3, "right")
                    local c = kutu(x[2], Font:getFace("cfont", 17), en, KOYU, 3)
                    local h = a:getSize().h + px(4) + c:getSize().h + px(8)
                    t[#t + 1] = say_gorunen({ h = h, baslik = true, birak = function() a:free(); c:free() end, ciz = function(y)
                        self:koy(a, px(SOL), y)
                        self:koy(c, px(SOL), y + a:getSize().h + px(4))
                        self:cizgi(px(SOL), y + h - math.max(1, px(0.5)), en)
                    end })
                end
            end
            t[#t + 1] = say_gorunen(not_satiri(self, m))
        end
        self:sayfa_no(dok(self, t, px(118), self.dimen.h - px(70) - px(36)))
        self:alt{ { "＋  Bu sureye not yaz", function() ayet_sor(self.no, function() self:tazele() end) end } }
    end
    return true
end

local function hazir() return A() and var(A().dizin) and siniflar() end
local function dene(f)
    local ok, hata = pcall(f)
    if not ok then logger.warn("tefsir notları:", hata) end
    return ok
end

package.loaded["rm_tefsir_notlari"] = {
    yok = function() return not (A() and var(A().dizin)) end, -- karttaki tefsir dizini yoksa kart da görünmez
    -- 2-listeler.lua: Listelerim'deki kart
    kart = function(self, x, y, kw, kh)
        self.cerceve[#self.cerceve + 1] = { x, y, kw, kh }
        local ic, en, L = x + px(15), kw - px(30), {}
        if hazir() then dene(function() eskileri_al(); L = topla() end) end
        table.sort(L, function(p, q) return (p.z or "") > (q.z or "") end)
        local yy = y + px(12)
        yy = yy + self:yazi("Tefsir notlarım", ic, yy, 22, en):getSize().h
        yy = yy + self:yazi(#L == 0 and "Boş" or #L .. " not", ic, yy, 16, en, KOYU):getSize().h + px(8)
        self:cizgi(ic, yy, en)
        yy = yy + px(8)
        for _, m in ipairs(L) do
            if yy + px(28) > y + kh - px(4) then break end
            local yer = m.s and sure_ad(m.s) .. " " .. m.a or m.ad
            local s = self:yazi(yer, ic, yy, 16, math.floor(en * 0.5), KOYU):getSize().w
            self:yazi((m.n or m.t or ""):gsub("%s+", " ") .. "", ic + s + px(10), yy, 16, en - s - px(10), SOLUK)
            yy = yy + px(30)
        end
        self:yer(x, y, kw, kh, function()
            if not hazir() then return end
            acik = {}
            local w = Notlar:new{ ustteki = self, kapaninca = function() if not self.kapandi then self:tazele() end end }
            acik[1] = w
            UIManager:show(w, "partial")
        end)
    end,
    -- 2-tefsir.lua: okurken
    say = function(sure) local n = 0; dene(function() guvenli_esitle(ReaderUI.instance); n = #topla(sure) end); return n end,
    sure_ac = function(no)
        if not hazir() then return end
        dene(function() eskileri_al(); acik = {}; Sure.goster(no) end)
    end,
    yaz = function(sure, ayet) dene(function() not_yaz(sure, ayet) end) end,
}
