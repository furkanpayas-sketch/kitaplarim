-- Kelimelerim: sözlükte bakılan Arapça kelimeler kendiliğinden toplanır. Yeri: Listelerim > Arapça öğreniyorum.
-- Kutuya dokununca "Öğrendiklerim"e iner; kelimeye dokununca kartı açılır; "Kendini sına" önce yalnız Arapçasını sorar.
-- Kayıt: koreader/settings/kelimelerim.lua. Ayetler: koreader/data/kuran_kelime.sqlite
-- (yükleyici/kelime_dizini.py üretir; yoksa sözlükteki örnek yazılır).
-- Kapatmak için bu dosyayı silin; kelimeleriniz kartta kalır.
local COK_GECEN = 150       -- Kur'an'da bundan çok geçenler (dedi, üzerine, ya da…) listeye girmez
local EN_COK_SECIM = 2      -- bir seferde bundan çok kelime seçilirse (ayet, cümle) toplanmaz
local AYET_KELIME = 14      -- karta sığan ayetin en çok kelimesi
local SINAMA = 20           -- bir sınamada sorulan en çok kelime
local ARAP_YAZI = "kitap/ScheherazadeNew-Medium.ttf"

local Blitbuffer = require("ffi/blitbuffer")
local ButtonDialog = require("ui/widget/buttondialog")
local DataStorage = require("datastorage")
local Device = require("device")
local Font = require("ui/font")
local IconWidget = require("ui/widget/iconwidget")
local InfoMessage = require("ui/widget/infomessage")
local LuaSettings = require("luasettings")
local DIZIN = DataStorage:getDataDir() .. "/data/kuran_kelime.sqlite"
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local Screen = Device.screen
local function px(n) return Screen:scaleBySize(n) end
local SIYAH, BEYAZ = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
local KOYU = Blitbuffer.COLOR_GRAY_4 or SIYAH
local SOLUK = Blitbuffer.COLOR_GRAY_7 or SIYAH
local GOLGE = Blitbuffer.COLOR_LIGHT_GRAY or Blitbuffer.COLOR_GRAY or SIYAH
local function arap_yuz(boy) return Font:getFace(ARAP_YAZI, boy) or Font:getFace("cfont", boy) end

-- Kur'an'daki yeri: bakılan biçimin geçtiği en kısa ayet. {yer, metin, karşılık, fiil mi} ya da nil
local lfs = require("libs/libkoreader-lfs")
local function sorgula(sql, ...)
    if lfs.attributes(DIZIN, "mode") ~= "file" then return end
    local deger = { ... }
    local ok, r = pcall(function()
        local db = require("lua-ljsqlite3/init").open(DIZIN, "ro")
        local iyi, t = pcall(function()
            local st = db:prepare(sql)
            local x = st:bind(unpack(deger)):step()
            local s = x and { x[1] .. " " .. tonumber(x[2]) .. ":" .. tonumber(x[3]), x[4], x[5], tonumber(x[6]) == 1 }
            st:close()
            return s
        end)
        db:close()
        if not iyi then error(t) end
        return t
    end)
    if ok then return r end
    logger.warn("kelimelerim, dizin:", r)
end
local SQL = "SELECT u.ad, k.s, k.a, y.t, k.m, k.f FROM kelime k JOIN ayet y ON y.s = k.s AND y.a = k.a JOIN sure u ON u.no = k.s WHERE k.l = ?"
local SIRA = " ORDER BY y.n, k.s, k.a LIMIT 1;"
local function yerini_bul(a, w)
    local yalin = package.loaded["rm_kelime_yalin"]
    return sorgula(SQL .. " AND k.y IN (?, ?)" .. SIRA, a, yalin(w, ""), yalin(w, "ا"))
end

-- 1) Kayıt ----------------------------------------------------------------------
-- kelimeler[madde] = { a = Arapça, o = okunuş, m = anlam, k = kök, y = { {yer, biçim, anlam}, … },
-- b = bakılan biçim, bm = o ayetteki karşılığı, by = ayetin yeri, bt = metni, ilk, son, n = kaç kez, kitap, og = öğrenildiği an }
local defter
local function ac()
    defter = defter or LuaSettings:open(DataStorage:getSettingsDir() .. "/kelimelerim.lua")
    return defter
end
local function hepsi() return ac():readSetting("kelimeler", {}) end
local function yaz() ac():saveSetting("kelimeler", hepsi()); defter:flush() end

-- sözlük maddesini kısa kayda çevir; kök maddeleri ve anlamsızlar için nil
local function madde(d)
    if type(d) ~= "string" or d:find("\nKÖK") then return end
    local a, o = d:match("^%s*([^\n%(]-) %(([^\n%)]+)%)")
    if not a or not a:find("[\216-\219]") then return end
    local ozet = package.loaded["rm_sozluk_ozeti"]
    local m = ozet and ozet(d) or ""
    if m == "" then return end
    local y = {}
    for s in d:gmatch("[^\n]+") do
        if s:match("^[^\216-\219]- %d+:%d+ [\216-\219]") then
            for p in (s:gsub(" · ayrıca .*$", "") .. "; "):gmatch("(.-); ") do
                local yer, bicim, anlam = p:match("^(.- %d+:%d+) ([^%(]-) %([^%)]*%) (.+)$")
                if yer and #y < 6 then y[#y + 1] = { yer, bicim, anlam } end
            end
        end
    end
    return { a = a, o = o, m = m, k = d:match("\nKök: [^\n%(]*%(([^%)]+)%)"), y = y }
end
-- bakılan biçimi Kur'an'daki yerine bağla
local function bagla(x, w)
    local yalin = package.loaded["rm_kelime_yalin"]
    local r = yerini_bul(x.a, w)
    if r then
        x.b, x.by, x.bt, x.bm = w, r[1], r[2], r[3]
        local y, h = yalin(w, ""), yalin(x.a, "")
        -- fiilin kendisi (دَنَا) ya da "el-" almış yalın hâli (الْبَصَرُ) ise ayetteki karşılık daha doğrudur
        local otre = w:find("\217\143") and w:match("([\216-\219][\128-\191])$") == "\217\143"
        if r[4] and y == h and not otre or y == "ال" .. h and otre then x.m = r[3]:gsub("^ve ", "") end
    else
        r = sorgula(SQL .. SIRA, x.a) -- bu biçim geçmiyorsa kelimenin geçtiği en kısa ayet
        if r then x.by, x.bt, x.bm = r[1], r[2], r[3] end
    end
end
local function ekle(R, zaman, kitap, w)
    -- çok geçen bir kelimeye de uyuyorsa odur; benzeri olan seyrek kelimeyi yazma (قَالَ aranınca قَلَى)
    for _, r in ipairs(R or {}) do
        local d = r.definition or ""
        local kez = not d:find("\nKÖK") and (tonumber(d:match("^[^\n]*\n(%d+) kez")) or tonumber(d:match("— (%d+) kez")))
        if kez and kez > COK_GECEN then return end
    end
    for _, r in ipairs(R or {}) do
        local x = madde(r.definition)
        if x then
            bagla(x, w)
            local H = hepsi()
            local e = H[x.a]
            if not e then
                x.ilk, x.son, x.n, x.kitap = zaman, zaman, 1, kitap
                H[x.a] = x
            else
                if math.abs(zaman - e.son) > 60 then
                    e.n = e.n + 1
                    if e.og and zaman > e.og then e.og = nil end -- yeniden bakıldıysa unutulmuş demektir
                    if e.tekrar and zaman >= e.son then e.tekrar.k, e.tekrar.z = 0, zaman end
                end
                if zaman >= e.son then
                    for _, k in ipairs({ "o", "m", "k", "y", "b", "bm", "by", "bt" }) do e[k] = x[k] end
                    e.son, e.kitap = zaman, kitap or e.kitap end
            end
            return x.a
        end
    end
end
local bakilan -- "Sözlükte aç" ile bizim açtığımız kelime sayılmasın
package.loaded["rm_kelime_kaydi"] = function(sozluk, L, R) -- 2-arapca-sozluk.lua her aramada çağırır
    if #L > EN_COK_SECIM or bakilan and os.time() - bakilan < 10 then bakilan = nil; return end
    local ui, oldu = sozluk.ui, false
    if ac():hasNot("basladi") then defter:saveSetting("basladi", os.time()) end
    local kitap = ui and ui.document and ui.doc_props and ui.doc_props.display_title or nil
    for i = 1, #L do oldu = ekle(R[i], os.time(), kitap, L[i]) or oldu end
    if oldu then yaz() end
end

local function sozluk()
    local RU, FM = package.loaded["apps/reader/readerui"], package.loaded["apps/filemanager/filemanager"]
    local ui = RU and RU.instance or FM and FM.instance
    return ui and ui.dictionary
end
-- bu özellikten önce bakılan kelimeler, bir kez
local function eskileri_al()
    if ac():isTrue("eskiler_alindi") then return end
    local s, ham = sozluk(), package.loaded["rm_sozluk_ham"]
    if not s or not ham then return end
    local L, Z = {}, {}
    local ok, gecmis = pcall(function()
        return require("luadata"):open(DataStorage:getSettingsDir() .. "/lookup_history.lua", "LookupHistory"):readSetting("lookup_history")
    end)
    local bol, yeri = package.loaded["rm_kelime_bol"], {}
    local basladi = ac():readSetting("basladi") or math.huge -- sonrakiler zaten sayıldı
    for _, g in ipairs(ok and gecmis or {}) do
        local K = type(g.word) == "string" and bol(g.word) or {}
        if #K > 0 and #K <= EN_COK_SECIM and (g.time or 0) < basladi then
            for _, w in ipairs(K) do
                if not yeri[w] then L[#L + 1] = w; yeri[w] = #L; Z[#L] = {} end
                table.insert(Z[yeri[w]], g)
            end
        end
    end
    while #L > 150 do table.remove(L, 1); table.remove(Z, 1) end
    if #L > 0 then
        local m = InfoMessage:new{ text = "Daha önce baktığın kelimeler toplanıyor…" }
        UIManager:show(m)
        UIManager:forceRePaint()
        local iyi, R = pcall(ham, s, L)
        UIManager:close(m)
        if not iyi or not R then logger.warn("kelimelerim, eskiler:", R); return end
        for i = 1, #L do
            for _, g in ipairs(Z[i]) do ekle(R[i], g.time or os.time(), g.book_title, L[i]) end
        end
    end
    ac():saveSetting("eskiler_alindi", true)
    yaz()
end

-- bir ara anlam yerine kelimenin kendisi yazılmıştı ("وَحْى (vah)"); sözlükten yeniden alınır, bir kez
local function onar()
    if ac():isTrue("anlam_onarildi") then return end
    local s, ham, L = sozluk(), package.loaded["rm_sozluk_ham"], {}
    if not s or not ham then return end
    local function bozuk(e) return type(e.m) == "string" and type(e.a) == "string" and e.m:sub(1, #e.a + 2) == e.a .. " (" end
    for a, e in pairs(hepsi()) do if bozuk(e) then L[#L + 1] = a end end
    if #L > 0 then
        local iyi, R = pcall(ham, s, L)
        if not iyi or not R then logger.warn("kelimelerim, onarma:", R); return end
        for i, a in ipairs(L) do
            local e, x = hepsi()[a], nil
            for _, r in ipairs(R[i] or {}) do
                local y = madde(r.definition)
                if y and (not x or y.a == a and x.a ~= a) then x = y end
            end
            if x and not bozuk(x) then e.m = x.m elseif e.bm and e.bm ~= "" then e.m = e.bm end
        end
    end
    ac():saveSetting("anlam_onarildi", true)
    yaz()
end

local function ayir() -- öğrenilenler ayrı; her ikisi de en yeni önce
    local a, b = {}, {}
    for _, e in pairs(hepsi()) do table.insert(e.og and b or a, e) end
    local function sirala(t, z)
        table.sort(t, function(x, y) if x[z] ~= y[z] then return x[z] > y[z] end return x.a < y.a end)
    end
    sirala(a, "son"); sirala(b, "og")
    return a, b
end
local function gun_basi(z) local t = os.date("*t", z); return os.time{ year = t.year, month = t.month, day = t.day, hour = 0 } end
local function ne_zaman(z)
    local bugun = gun_basi(os.time())
    if z >= bugun then return "BUGÜN" end
    if z >= gun_basi(bugun - 43200) then return "DÜN" end
    if z >= bugun - 6 * 86400 then return "BU HAFTA" end
    return "DAHA ÖNCE"
end

-- karttaki ayet: metin, yeri ve kelimenin oradaki karşılığı; ayet uzunsa yalnız kelimenin kendisi
local function ayet(e)
    if e.ornek then return e.ornek, e.ornek_alt end -- 2-ingilizce-ogren.lua: örnek cümle ve çevirisi
    if e.bt then
        local _, n = e.bt:gsub("%S+", "")
        local alt = e.by .. "  ·  burada: " .. e.bm:gsub("^ve ", "")
        if n <= AYET_KELIME then return e.bt, alt end
        if e.b then return e.b, alt end
    end
    local y = e.y and e.y[1]
    if y then return y[2], y[1] .. "  ·  burada: " .. y[3] end
end

-- 2) Kart -------------------------------------------------------------------------
local Ekran -- 2-listeler.lua'nın ekranı; o dosya sonra yüklendiği için ilk kullanımda alınır
local Kart, Liste
local function siniflar()
    if Ekran then return true end
    Ekran = package.loaded["rm_ekran"]
    if not Ekran then return false end

    Kart = Ekran:extend{}
    -- sira = kelimeler, no = kaçıncı, acik = anlamı görünüyor, tek = listeden açıldı
    function Kart:dugme(x, y, w, h, t, dolu, f)
        if dolu then self.dolgu[#self.dolgu + 1] = { x, y, w, h, SIYAH, 10 } else self.cerceve[#self.cerceve + 1] = { x, y, w, h, 10 } end
        local b = self:yazi(t, 0, 0, 20, w - px(12), dolu and BEYAZ or SIYAH)
        local p, s = self.parca[#self.parca], b:getSize()
        p.x, p.y = x + math.floor((w - s.w) / 2), y + math.floor((h - s.h) / 2)
        self:yer(x, y, w, h, f)
    end
    -- kartın kendisi; 2-arapca-ogren.lua dersleri de bunu kullanır
    function Kart:yuz(e, kx, ky, kw, kh, acik)
        self.dolgu[#self.dolgu + 1] = { kx + px(3), ky + px(3), kw, kh, GOLGE, 14 }
        self.dolgu[#self.dolgu + 1] = { kx, ky, kw, kh, BEYAZ, 14 }
        self.cerceve[#self.cerceve + 1] = { kx, ky, kw, kh, 14 }

        -- bütün satırlar baştan ölçülür: anlam açılınca Arapçanın yeri oynamaz
        local en, t = kw - px(40), {}
        local function sat(w, ust, gizli) t[#t + 1] = { w = w, ust = ust, gizli = gizli } end
        local function duz(m, boy, renk, kalin)
            return TextWidget:new{ text = m, face = Font:getFace("cfont", boy), padding = 0, max_width = en, fgcolor = renk, bold = kalin }
        end
        local function kutu(m, yuz, renk, kalin, satir)
            return TextBoxWidget:new{ text = m, face = yuz, width = en, alignment = "center", fgcolor = renk, bold = kalin,
                line_height = satir == 3 and m:find("[\216-\219]") and 0.6 or 0.15, height = math.floor(yuz.size * 2 * satir), height_adjust = true, height_overflow_show_ellipsis = true }
        end
        local buyuk
        for _, b in ipairs({ 84, 66, 50, 38 }) do
            if buyuk then buyuk:free() end
            buyuk = TextWidget:new{ text = e.a, face = e.a:find("[\216-\219]") and arap_yuz(b) or Font:getFace("cfont", b - 14), padding = 0, max_width = b == 38 and en or nil }
            if buyuk:getSize().w <= en then break end
        end
        sat(buyuk, 0)
        sat(duz(e.o, 21, KOYU), px(4), true)
        local mw = duz(e.m, 33, SIYAH, true)
        if #e.m > 24 then mw:free(); mw = kutu(e.m, Font:getFace("cfont", 23), SIYAH, true, 3) end
        sat(mw, px(26), true)
        local metin, yer = ayet(e)
        if metin then
            sat(kutu(metin, metin:find("[\216-\219]") and arap_yuz(27) or Font:getFace("cfont", 22), SIYAH, false, 3), px(26), true)
            t[#t].ayet = true
            if e.cumle then sat(kutu(e.cumle, Font:getFace("cfont", 18), SIYAH, false, 3), px(4), true); t[#t].ayet = true end
            if yer then sat(e.ornek and kutu(yer, Font:getFace("cfont", 17), KOYU, false, 2) or duz(yer, 16, KOYU), px(4), true); t[#t].ayet = true end
        end
        local iz = {}
        if e.kitap then iz[1] = e.kitap end
        if e.iz then iz[#iz + 1] = e.iz elseif e.n then iz[#iz + 1] = e.n .. " kez baktın" end
        if e.k then iz[#iz + 1] = "kök " .. e.k end
        if #iz > 0 then sat(duz(table.concat(iz, "  ·  "), 14, SOLUK), px(24), true) end
        local top = 0
        for _, s in ipairs(t) do top = top + s.ust + s.w:getSize().h end
        -- sığmazsa önce ayet çıkar
        if top > kh - px(24) and metin then
            for i = #t, 1, -1 do
                if t[i].ayet then local s = table.remove(t, i); top = top - s.ust - s.w:getSize().h; s.w:free() end
            end
        end
        local y = ky + math.max(px(8), math.floor((kh - top) / 2))
        for _, s in ipairs(t) do
            y = y + s.ust
            local o = s.w:getSize()
            if s.gizli and not acik then s.w:free() else self:koy(s.w, kx + math.floor((kw - o.w) / 2), y) end
            y = y + o.h
        end
    end
    function Kart:kur()
        self:bosalt()
        local W, H = self.dimen.w, self.dimen.h
        self:geri()
        local kx, ky, kw = px(36), px(76), W - 2 * px(36)
        local dy = H - px(100)
        local dh, ara = px(60), px(16)
        local yarim = math.floor((kw - ara) / 2)
        if self.bitti then return self:sonuc(kx, kw, dy, dh, ara, yarim) end
        local e, kh = self.sira[self.no], dy - px(28) - ky
        if not self.tek then
            local s = self:yazi(self.no .. " / " .. #self.sira, 0, 0, 16, nil, KOYU)
            local p = self.parca[#self.parca]
            p.x, p.y = W - px(20) - s:getSize().w, math.floor((px(52) - s:getSize().h) / 2)
        end
        local kok = self.tek and package.loaded["rm_kok"] -- 2-kok.lua
        local kk, ko = nil, nil
        if kok then kk, ko = kok.bul(e.a, e.k) end
        if kk then -- sağ üstte: kökün geçtiği bütün âyetler
            local w = self:yazi("Kök: " .. ko .. "  ›", 0, 0, 18)
            local p, s = self.parca[#self.parca], w:getSize()
            p.x, p.y = W - px(20) - s.w, math.floor((px(52) - s.h) / 2)
            self:yer(p.x - px(12), 0, W - p.x + px(12), px(66), function() kok.ac(kk) end)
        end
        self:yuz(e, kx, ky, kw, kh, self.acik)
        if not self.acik then
            self:yer(kx, ky, kw, kh, function() self:goster() end)
            self:dugme(kx, dy, kw, dh, "Göster", true, function() self:goster() end)
        elseif self.tek then
            self:dugme(kx, dy, yarim, dh, "Sözlükte aç", false, function() self:sozlukte(e) end)
            self:dugme(kx + yarim + ara, dy, yarim, dh, e.og and "Yeniden öğren" or "Öğrendim", true, function()
                e.og = not e.og and os.time() or nil
                yaz()
                self:kapat()
            end)
        else
            local function cevap(bildi) -- self.cevap: günlük tekrar (2-arapca-ogren.lua)
                if not bildi then table.insert(self.tekrar, e) end
                if self.cevap then self.cevap(e, bildi) elseif bildi then e.og = os.time(); yaz() end
                self:sonraki()
            end
            self:dugme(kx, dy, yarim, dh, self.cevap and "Bilemedim" or "Tekrar sor", false, function() cevap(false) end)
            self:dugme(kx + yarim + ara, dy, yarim, dh, self.cevap and "Bildim" or "Öğrendim", true, function() cevap(true) end)
        end
    end
    function Kart:sonuc(kx, kw, dy, dh, ara, yarim)
        local kalan, n = #self.tekrar, #self.sira
        local y = math.floor(self.dimen.h * 0.36)
        local function orta(m, boy, renk)
            local w = self:yazi(m, 0, 0, boy, kw, renk)
            local p, s = self.parca[#self.parca], w:getSize()
            p.x, p.y = kx + math.floor((kw - s.w) / 2), y
            y = y + s.h + px(10)
        end
        orta(kalan == 0 and "Maşallah, hepsini bildin" or "Bu tur bitti", 28)
        orta(n .. " kelimeden " .. (n - kalan) .. " tanesini " .. (self.cevap and "bildin" or "öğrendin"), 19, KOYU)
        if self.not_yaz and kalan == 0 then orta(self.not_yaz(), 17, KOYU) end
        if kalan == 0 then
            self:dugme(kx, dy, kw, dh, "Bitti", true, function() self:kapat() end)
        else
            self:dugme(kx, dy, yarim, dh, "Bitti", false, function() self:kapat() end)
            self:dugme(kx + yarim + ara, dy, yarim, dh, "Kalanları sor", true, function()
                self.sira, self.tekrar, self.no, self.bitti, self.acik = self.tekrar, {}, 1, nil, nil
                self:tazele()
            end)
        end
    end
    function Kart:goster() self.acik = true; self:tazele() end
    function Kart:sonraki()
        self.acik = nil
        if self.no >= #self.sira then self.bitti = true else self.no = self.no + 1 end
        self:tazele("partial")
    end
    function Kart:cevir() end
    function Kart:sozlukte(e)
        local s = sozluk()
        if not s then return end
        bakilan = os.time()
        s:onLookupWord(e.a, true)
    end

    -- 3) Liste ------------------------------------------------------------------------
    Liste = Ekran:extend{}
    function Liste:satirlar(ogrenilecek, ogrenilen)
        local W, sol, t = self.dimen.w, px(18), {}
        local function baslik(m)
            t[#t + 1] = { h = px(36), baslik = true, ciz = function(y)
                local w = self:yazi(m, sol, 0, 14, nil, KOYU)
                self.parca[#self.parca].y = y + px(34) - w:getSize().h
            end }
        end
        local function kelime(e)
            local h = px(66)
            t[#t + 1] = { h = h, ciz = function(y)
                local renk = e.og and SOLUK or SIYAH
                local k = px(26)
                self:koy(IconWidget:new{ icon = e.og and "rm.kututik" or "rm.kutu", width = k, height = k }, sol, y + math.floor((h - k) / 2))
                local ar = self:koy(TextWidget:new{ text = e.a, face = arap_yuz(30), padding = 0, max_width = math.floor(W * 0.42), fgcolor = renk }, 0, 0)
                local p, s = self.parca[#self.parca], ar:getSize()
                p.x, p.y = W - sol - s.w, y + math.floor((h - s.h) / 2)
                local x = px(60)
                local en = p.x - x - px(12)
                local m = self:yazi(e.m, x, 0, 21, en, renk)
                local pm = self.parca[#self.parca]
                local o = self:yazi(e.o, x, 0, 15, en, e.og and SOLUK or KOYU)
                local po = self.parca[#self.parca]
                pm.y = y + math.floor((h - m:getSize().h - o:getSize().h) / 2)
                po.y = pm.y + m:getSize().h
                self:cizgi(sol, y + h - math.max(1, px(0.5)), W - 2 * sol)
                self:yer(0, y, W, h, function() self:kart_ac(e) end, function() self:menu(e) end)
                self:yer(0, y, x, h, function()
                    e.og = not e.og and os.time() or nil
                    yaz()
                    self:tazele()
                end)
            end }
        end
        local once
        for _, e in ipairs(ogrenilecek) do
            local z = ne_zaman(e.son)
            if z ~= once then baslik(z); once = z end
            kelime(e)
        end
        if #ogrenilen > 0 then
            baslik("ÖĞRENDİKLERİM")
            for _, e in ipairs(ogrenilen) do kelime(e) end
        end
        return t
    end
    function Liste:kur()
        self:bosalt()
        local a, b = ayir()
        self:ust("Kelimelerim", #a + #b == 0 and "Boş" or #a .. " öğreniliyor" .. (#b > 0 and "  ·  " .. #b .. " öğrenildi" or ""))
        local W, sol = self.dimen.w, px(18)
        if #a > 0 then
            local w, h = px(160), px(42)
            local x, y = W - sol - w, px(62)
            self.cerceve[#self.cerceve + 1] = { x, y, w, h, 21 }
            local d = self:yazi("Kendini sına", 0, 0, 17, w - px(10))
            local p, s = self.parca[#self.parca], d:getSize()
            p.x, p.y = x + math.floor((w - s.w) / 2), y + math.floor((h - s.h) / 2)
            self:yer(x - px(8), y - px(8), w + px(16), h + px(16), function() self:sina(a) end)
        end
        local y0, y1 = px(118), self.dimen.h - px(38)
        local sayfalar, y, t = { {} }, y0, self:satirlar(a, b)
        for i, s in ipairs(t) do
            local gerek = s.h + (s.baslik and t[i + 1] and t[i + 1].h or 0)
            if y + gerek > y1 and #sayfalar[#sayfalar] > 0 then sayfalar[#sayfalar + 1] = {}; y = y0 end
            s.y = y
            y = y + s.h
            table.insert(sayfalar[#sayfalar], s)
        end
        self.sayfa = math.max(1, math.min(self.sayfa, #sayfalar))
        for _, s in ipairs(sayfalar[self.sayfa]) do s.ciz(s.y) end
        if #t == 0 then
            self:yazi("Kitapta bir Arapça kelimeye dokunup anlamına bakınca buraya eklenir.", sol, y0 + px(16), 16, W - 2 * sol, KOYU)
        end
        self:sayfa_no(#sayfalar, true)
    end
    function Liste:kart_ac(e)
        UIManager:show(Kart:new{ sira = { e }, no = 1, acik = true, tek = true, tekrar = {}, kapaninca = function() self:tazele() end }, "partial")
    end
    function Liste:sina(a)
        local s = {}
        for i = 1, math.min(SINAMA, #a) do s[i] = a[i] end
        for i = #s, 2, -1 do local j = math.random(i); s[i], s[j] = s[j], s[i] end
        UIManager:show(Kart:new{ sira = s, no = 1, tekrar = {}, kapaninca = function() self:tazele() end }, "partial")
    end
    function Liste:menu(e)
        local d
        d = ButtonDialog:new{ title = e.a .. "\n" .. e.m, title_align = "center", buttons = {
            { { text = "Listeden çıkar", callback = function()
                UIManager:close(d)
                hepsi()[e.a] = nil
                yaz()
                self:tazele()
            end } },
        } }
        UIManager:show(d)
    end
    return true
end

package.loaded["rm_kelimelerim"] = { -- 2-listeler.lua: Listelerim'deki kart
    hazirla = function() eskileri_al(); onar() end,
    ayir = ayir,
    hepsi = hepsi, yaz = yaz,
    kart_sinifi = function() return siniflar() and Kart end,
    yuz = arap_yuz,
    ac = function(kapaninca)
        if siniflar() then UIManager:show(Liste:new{ kapaninca = kapaninca }, "partial") end
    end,
}
