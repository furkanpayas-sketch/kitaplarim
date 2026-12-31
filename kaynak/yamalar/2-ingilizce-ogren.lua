-- İngilizce öğreniyorum: kısa dersler, her gün kısa tekrar, İngilizce kitap okurken sözlükte bakılan kelimeler.
-- Yeri: Listelerim'deki kart. Dersler: koreader/data/ingilizce_dersler.lua (yükleyici/ingilizce_ders.py üretir).
-- İlerleme: koreader/settings/ingilizce.lua. Kapatmak için bu dosyayı silin; kelimeleriniz kartta kalır.
local TEKRAR = 20                       -- bir oturumda sorulan en çok kelime
local YENI = 5                          -- okurken bakılanlardan her gün tekrara katılan en çok yeni kelime
local ARALIK = { 1, 3, 7, 16, 35, 90 }  -- bildikçe kaç gün sonra yeniden sorulur
local SOZLUK = "İngilizce - Türkçe Sözlük"

local Blitbuffer = require("ffi/blitbuffer")
local ButtonDialog = require("ui/widget/buttondialog")
local DataStorage = require("datastorage")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local LuaSettings = require("luasettings")
local ReaderDictionary = require("apps/reader/modules/readerdictionary")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local function px(n) return require("device").screen:scaleBySize(n) end
local SIYAH, BEYAZ = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
local KOYU = Blitbuffer.COLOR_GRAY_4 or SIYAH
local SOLUK = Blitbuffer.COLOR_GRAY_7 or SIYAH
local ACIK = Blitbuffer.COLOR_LIGHT_GRAY or Blitbuffer.COLOR_GRAY or SIYAH
local DERS = DataStorage:getDataDir() .. "/data/ingilizce_dersler.lua"
local function duz(boy) return Font:getFace("cfont", boy) end
local function K() return package.loaded["rm_kelimelerim"] end -- kart görünümü 2-kelimelerim.lua'da

-- 1) Kayıt: bitti[ders], sayfa[ders], gec[bölüm], gun["2026-12-24"], kel[ders kelimesi] = { k kutu, z ne zaman, m, o },
--    bakilan[kelime] = { a, o, m, c cümle, t çeviri, f biçimler, bi bakılan biçim, kc kitaptaki cümle, kitap, ilk, son, n, og, tekrar }
local defter
local function ac()
    defter = defter or LuaSettings:open(DataStorage:getSettingsDir() .. "/ingilizce.lua")
    return defter
end
local function al(ad) return ac():readSetting(ad, {}) end
local function yaz()
    for _, ad in ipairs({ "bitti", "sayfa", "gec", "gun", "kel", "bakilan", "ozet" }) do ac():saveSetting(ad, al(ad)) end
    defter:flush()
end
local function gun_basi(z, ekle)
    local t = os.date("*t", z)
    return os.time{ year = t.year, month = t.month, day = t.day + (ekle or 0), hour = 0 }
end
local function bugun_say() local g = os.date("%Y-%m-%d"); al("gun")[g] = (al("gun")[g] or 0) + 1 end

local dersler -- { bolumler, sira = { ders, … }, kelime = { [İngilizce] = öge } }
local function dersleri_al()
    if dersler then return dersler end
    local d = dofile(DERS)
    d.sira, d.kelime = {}, {}
    for i, b in ipairs(d.bolumler) do
        for _, x in ipairs(b.dersler) do
            x.bolum, x.bno = b.ad, i
            d.sira[#d.sira + 1] = x
            for _, o in ipairs(x.oge) do d.kelime[o.a] = o end
        end
    end
    dersler = d
    return d
end
local function siradaki()
    for _, d in ipairs(dersleri_al().sira) do
        if not al("bitti")[d.ad] and not al("gec")[d.bolum] then return d end
    end
end
local function ozetle()
    local o, n = al("ozet"), 0
    for _, d in ipairs(dersleri_al().sira) do if al("bitti")[d.ad] then n = n + 1 end end
    local s = siradaki()
    o.ders, o.sirada, o.hazir = n, s and s.ad or nil, true
end
local function say(t) local n = 0; for _ in pairs(t) do n = n + 1 end return n end

-- 2) Okurken bakılan kelimeler ----------------------------------------------------------------------------
local PTF, KA, KB = "\239\191\177", "\239\191\178", "\239\191\179" -- KOReader'ın düz yazıda kalın işaretleri
-- sözlük maddesi -> { a, o, m, c, t, f }; "went → go" yönlendirmesi izlenir
local function coz(r)
    local d = r.definition
    local hedef = d:match("^[^\n]- → [^\n]*\n\n(.*)$")
    if hedef then d = hedef end
    local a, o, m, kalan = d:match("^([^\n]-)  %(([^\n]-)%)\n([^\n]+)(.*)$")
    if a then
        local c, t = kalan:match("\n\n([^\n]+)\n([^\n]+)")
        return { a = a, o = o, m = m, c = c, t = t, f = kalan:match("^\nBiçimleri: ([^\n]+)") }, hedef ~= nil
    end
    if d:find("^%s*%(bak") then return end
    -- sözlük fiil anlamını isimden önce yazar: "diz ile vurmak — diz"; kısa anlamda isim öne geçer
    local bol = {}
    for b in (d .. "\n— \n"):gmatch("(.-)\n— ?\n") do
        local s = b:match("[^\n]+") or ""
        s = s:gsub("^%d+%.%s*", ""):gsub("%b()", ""):gsub("%s+", " "):gsub("^[%s,]+", "")
        s = s:match("^(.-)%. ") or s
        local p = {}
        for x in s:gmatch("[^,;]+") do
            x = x:gsub("^%s+", ""):gsub("[%s%.]+$", "")
            if x ~= "" and #p < 3 then p[#p + 1] = x end
        end
        if #p > 0 then bol[#bol + 1] = p end
    end
    if #bol == 0 then return end
    local m = #bol > 1 and table.concat(bol[2], ", ", 1, math.min(2, #bol[2])) .. "; " .. bol[1][1] or table.concat(bol[1], ", ")
    return { a = hedef and r.definition:match("→ ([^\n]-)\n") or r.word, o = "", m = m }, hedef ~= nil
end
local EK = { s = 1, es = 1, ed = 1, d = 1, r = 1, st = 1, ing = 1, er = 1, est = 1, y = 1, ly = 1, ies = 1, ied = 1, ier = 1, iest = 1, ily = 1, ["'s"] = 1, ness = 1, ment = 1 }
local function cekimi(w, h) -- "stopped" stop'un çekimi mi; benzer aramanın uzak sonucu alınmasın
    w, h = w:lower(), h:lower()
    if w == h then return true end
    if #h < 2 then return false end
    local w1, w2, h1, h2 = w:match("^(%a+)( .+)$"), w:match("( .+)$"), h:match("^(%a+) "), h:match("( .+)$")
    if w1 and h1 then return w2 == h2 and w1:sub(1, 1) == h1:sub(1, 1) end -- "gave up": give up
    if w:sub(1, #h) == h then
        local s = w:sub(#h + 1)
        return EK[s] ~= nil or s:sub(1, 1) == h:sub(-1) and EK[s:sub(2)] ~= nil
    end
    local g = h:match("^(.+)[ey]$")
    return g ~= nil and w:sub(1, #g) == g and EK[w:sub(#g + 1)] ~= nil
end
-- kelimenin kitapta geçtiği cümle
local function cumle(ui, w)
    if not (ui.highlight and ui.highlight.getSelectedWordContext) then return end
    local ok, a, b = pcall(ui.highlight.getSelectedWordContext, ui.highlight, 15)
    if not ok or type(a) ~= "string" or type(b) ~= "string" then return end
    a, b = a:gsub("%s+", " "), b:gsub("%s+", " ")
    local _, son = a:find(".*[%.!%?]['\"’”]* ")
    local bas = son and a:sub(son + 1) or "… " .. a:gsub("^ ", "")
    local i = b:find("[%.!%?]")
    local s = bas .. (bas:find("%s$") and "" or " ") .. w .. (b:find("^[%s%p]") and "" or " ") .. (i and b:sub(1, i) or b:gsub(" $", "") .. " …")
    return #s > #w + 8 and #s < 260 and s or nil
end
local bizden -- "Sözlükte aç" sayılmasın
local function kaydet(self, w, L)
    local ui = self.ui
    if bizden and os.time() - bizden < 10 then bizden = nil; return end
    if not (ui and ui.document and ui.doc_props) then return end
    local dil, turkce = ui.doc_props.language, package.loaded["rm_turkce_kitap"]
    if type(dil) ~= "string" or not dil:lower():match("^en") or turkce and turkce(ui.document.file) then return end
    for _, r in ipairs(L) do
        local x, yon = coz(r)
        if x and x.m ~= "" and cekimi(w, r.word or "") then
            local simdi, kel = os.time(), al("kel")[x.a]
            if kel then -- dersten bilinen kelimeye yeniden bakıldıysa unutulmuş demektir
                kel.k, kel.z = 0, simdi
                return yaz()
            end
            local H = al("bakilan")
            local e = H[x.a]
            if not e then
                e = { ilk = simdi, n = 1 }
                H[x.a] = e
            elseif simdi - e.son > 60 then
                e.n = e.n + 1
                e.og = nil
                if e.tekrar then e.tekrar.k, e.tekrar.z = 0, simdi end
            end
            for k, v in pairs(x) do e[k] = v end
            e.bi = (yon or w:lower() ~= x.a:lower()) and w:lower() or nil
            e.son, e.kitap, e.kc = simdi, ui.doc_props.display_title or e.kitap, cumle(ui, w) or e.kc
            return yaz()
        end
    end
end
local function bicimle(d)
    if d:sub(1, #PTF) == PTF then return d end
    local t, bas = {}, true
    for s in (d .. "\n"):gmatch("(.-)\n") do
        if s ~= "" and (bas or s == "Öteki anlamları" or s:find("kendi anlamları$")) then s = KA .. s .. KB end
        bas = bas and s == "" or s:find(" → ", 1, true) ~= nil or bas and s:find("  (", 1, true) ~= nil
        if s == "" and t[#t] and t[#t]:find(" → ", 1, true) then bas = true end
        t[#t + 1] = s
    end
    return PTF .. table.concat(t, "\n")
end
local startSdcv = ReaderDictionary.startSdcv
function ReaderDictionary:startSdcv(word, ...)
    local R = startSdcv(self, word, ...)
    if type(word) ~= "string" or type(R) ~= "table" or R.lookup_cancelled or not word:find("^[%a][%a' %-]*$") then return R end
    local L = {}
    for _, r in ipairs(R) do if r.dict == SOZLUK and type(r.definition) == "string" then L[#L + 1] = r end end
    if #L == 0 then return R end
    local ok, hata = pcall(kaydet, self, word, L)
    if not ok then logger.warn("ingilizce, kayıt:", hata) end
    for _, r in ipairs(L) do
        if not r.is_html and (r.definition:find("^[^\n]- → ") or r.definition:find("^[^\n]-  %([^\n]-%)\n") or r.definition:find("^[^\n]+\n\nÖteki anlamları\n")) then
            local iyi, d = pcall(bicimle, r.definition)
            if iyi then r.definition = d end
        end
    end
    return R
end

-- 3) Tekrar -------------------------------------------------------------------------------------------------
local function karta(o)
    return { a = o.a, o = o.o, m = o.m, ornek = o.c and o.c:gsub("%*", "") or nil, ornek_alt = o.t, iz = o.f }
end
local function bakilan_karta(e)
    local x = karta(e)
    if e.kc then x.ornek, x.ornek_alt = e.kc, e.kitap elseif e.kitap then x.iz = e.kitap end
    if e.bi then x.iz = "bakılan: " .. e.bi .. (x.iz and "  ·  " .. x.iz or "") end
    x.og = e.og
    return x
end
local function bekleyen()
    local t, simdi, yeni, bugun, kota = {}, os.time(), {}, gun_basi(os.time()), YENI
    for a, x in pairs(al("kel")) do if x.z <= simdi then t[#t + 1] = { a = a, m = x.m, o = x.o, kayit = x, z = x.z } end end
    for a, e in pairs(al("bakilan")) do
        if not e.og and not al("kel")[a] then
            if e.tekrar then
                if e.tekrar.z <= simdi then t[#t + 1] = { a = a, m = e.m, o = e.o, kayit = e.tekrar, bak = e, z = e.tekrar.z } end
                if (e.tekrar.ilk or 0) >= bugun then kota = kota - 1 end
            else yeni[#yeni + 1] = e end
        end
    end
    table.sort(yeni, function(p, q) if p.son ~= q.son then return p.son > q.son end return p.a < q.a end)
    for i = 1, math.min(math.max(0, kota), #yeni) do t[#t + 1] = { a = yeni[i].a, m = yeni[i].m, o = yeni[i].o, bak = yeni[i], z = simdi } end
    table.sort(t, function(p, q) if p.z ~= q.z then return p.z < q.z end return p.a < q.a end)
    return t
end
local function yarin_say()
    local n, son = 0, gun_basi(os.time(), 1)
    for _, x in pairs(al("kel")) do if x.z <= son then n = n + 1 end end
    for a, e in pairs(al("bakilan")) do if not e.og and not al("kel")[a] and e.tekrar and e.tekrar.z <= son then n = n + 1 end end
    return n
end
local function karistir(t)
    for i = #t, 2, -1 do local j = math.random(i); t[i], t[j] = t[j], t[i] end
    return t
end
local function sozlukte(_, e)
    local RU, FM = package.loaded["apps/reader/readerui"], package.loaded["apps/filemanager/filemanager"]
    local ui = RU and RU.instance or FM and FM.instance
    if not (ui and ui.dictionary) then return end
    bizden = os.time()
    ui.dictionary:onLookupWord(e.a, true)
end
local function tekrar_ac(bitince)
    local L, sira, cevaplandi = bekleyen(), {}, {}
    if #L == 0 then return end
    dersleri_al()
    for i = 1, math.min(TEKRAR, #L) do
        local b = L[i]
        local o = dersler.kelime[b.a]
        local e = b.bak and bakilan_karta(b.bak) or karta(o or b)
        e.og, e.sorulan, sira[i] = nil, b, e
    end
    UIManager:show(K().kart_sinifi():new{ sira = karistir(sira), no = 1, tekrar = {}, kapaninca = bitince,
        not_yaz = function()
            local n = #bekleyen()
            return n > 0 and n .. " kelime daha bekliyor" or "Bugünlük bu kadar"
        end,
        cevap = function(e, bildi)
            local b = e.sorulan
            if cevaplandi[b] then return end -- aynı oturumda ikinci soruluş sırayı değiştirmez
            cevaplandi[b] = true
            local x = b.kayit
            if not x then x = { k = 0, ilk = os.time() }; b.bak.tekrar = x end
            x.k = bildi and math.min((x.k or 0) + 1, #ARALIK) or 1
            x.z = gun_basi(os.time(), ARALIK[x.k])
            if b.bak and bildi and x.k == #ARALIK then b.bak.og = os.time(); b.bak.tekrar = nil end
            bugun_say()
            yaz()
        end,
    }, "partial")
end

-- 4) Ekranlar -----------------------------------------------------------------------------------------------
local Ana, Dersler, Ders, Bakilan
local function parcalar(m)
    local t = {}
    for p in m:gsub("%b()", ""):gmatch("[^,;]+") do t[(p:gsub("^%s+", ""):gsub("%s+$", ""))] = true end
    return t
end
local function ayni_anlam(x, y)
    local a = parcalar(x)
    for p in pairs(parcalar(y)) do if a[p] then return true end end
    return x == y
end
local function siniflar()
    if Ana then return true end
    local Ekran, Kart = package.loaded["rm_ekran"], K() and K().kart_sinifi()
    if not Ekran or not Kart then return false end
    local function kutu(m, boy, en, renk, satir, hiza)
        local yuz = duz(boy)
        return TextBoxWidget:new{ text = m, face = yuz, width = en, alignment = hiza or "left", fgcolor = renk or SIYAH, line_height = 0.25,
            height = math.floor(yuz.size * 1.3 * satir), height_adjust = true, height_overflow_show_ellipsis = true }
    end

    -- a) Ders: anlatım, kelimeler, sorular, sonuç
    Ders = Kart:extend{}
    Ders.sozlukte = sozlukte
    function Ders:orta(w, y) return self:koy(w, math.floor((self.dimen.w - w:getSize().w) / 2), y) end
    function Ders:kur()
        local kural = #self.d.kural > 0 and 1 or 0
        self.kacs = kural + #self.d.oge
        self.sayfa = math.max(1, math.min(self.sayfa, self.kacs))
        self:bosalt()
        self:geri()
        local W, H = self.dimen.w, self.dimen.h
        local x, en = px(36), W - 2 * px(36)
        local dy, dh, ara = H - px(100), px(60), px(16)
        local yarim = math.floor((en - ara) / 2)
        local top = self.kacs + (self.soru and #self.soru or #self.d.oge)
        local simdi = self.bitti and top or self.soru and self.kacs + self.no or self.sayfa
        self:cizgi(x, px(60), en, ACIK, px(4))
        self:cizgi(x, px(60), math.max(px(6), math.floor(en * simdi / top)), SIYAH, px(4))
        if self.bitti then return self:sonuc_ciz(x, en, dy, dh, ara, yarim) end
        if self.soru then return self:soru_ciz(x, en, dy, dh) end
        if self.sayfa <= kural then
            local y = px(84)
            y = y + self:koy(kutu(self.d.ad, 27, en, SIYAH, 2), x, y):getSize().h + px(16)
            for _, k in ipairs(self.d.kural) do y = y + self:koy(kutu(k, 20, en, SIYAH, 9), x, y):getSize().h + px(14) end
            y = y + px(8)
            y = y + self:yazi("BU DERSİN KELİMELERİ", x, y, 14, en, KOYU):getSize().h + px(6)
            local h = math.min(px(56), math.floor((dy - px(20) - y) / math.ceil(#self.d.oge / 2)))
            for i, o in ipairs(self.d.oge) do -- iki sütun
                local w = math.floor(en / 2)
                local cx, cy = x + ((i - 1) % 2) * w, y + math.floor((i - 1) / 2) * h
                self:yazi(o.a, cx, cy + math.floor((h - px(26)) / 2), 19, w - px(12))
                self:cizgi(cx, cy + h - math.max(1, px(0.5)), w - px(12))
            end
        else
            self:yuz(karta(self.d.oge[self.sayfa - kural]), x, px(84), en, dy - px(20) - px(84), true)
        end
        local ileri = self.sayfa == self.kacs and "Kendini dene" or "İleri"
        if self.sayfa > 1 then
            self:dugme(x, dy, yarim, dh, "Geri", false, function() self:cevir(-1) end)
            self:dugme(x + yarim + ara, dy, yarim, dh, ileri, true, function() self:ileri() end)
        else
            self:dugme(x, dy, en, dh, ileri, true, function() self:ileri() end)
        end
    end
    -- sorular: İngilizceden, Türkçeden, cümledeki boşluk
    function Ders:sorulari_yap()
        local L, t = karistir({ unpack(self.d.oge) }), {}
        for i, o in ipairs(L) do
            local s = { o = o, tur = ({ "en", "tr", "bosluk" })[(i - 1) % 3 + 1], sik = { o } }
            for _, h in ipairs(karistir({ unpack(self.d.oge) })) do
                local uygun = #s.sik < 4 and h.a ~= o.a
                for _, v in ipairs(s.sik) do if ayni_anlam(v.m, h.m) then uygun = false end end
                if uygun then s.sik[#s.sik + 1] = h end
            end
            karistir(s.sik)
            t[i] = s
        end
        return t
    end
    function Ders:soru_ciz(x, en, dy, dh)
        local s = self.soru[self.no]
        local y, kh = px(100), px(170)
        local soru = ({ en = "Ne demek?", tr = "İngilizcesi hangisi?", bosluk = "Boşluğa hangisi gelir?" })[s.tur]
        y = y + self:orta(TextWidget:new{ text = soru, face = duz(18), padding = 0, fgcolor = KOYU }, y):getSize().h + px(8)
        if s.tur == "bosluk" then
            local a = kutu((s.o.c:gsub("%*.-%*", self.secilen and s.o.c:match("%*(.-)%*") or "_____")), 25, en, SIYAH, 3, "center")
            local b = kutu(s.o.t, 18, en, KOYU, 2, "center")
            local yy = y + math.max(0, math.floor((kh - a:getSize().h - b:getSize().h - px(10)) / 2))
            self:orta(a, yy)
            self:orta(b, yy + a:getSize().h + px(10))
        else
            local w
            for _, boy in ipairs({ 48, 38, 30 }) do
                if w then w:free() end
                w = s.tur == "tr" and kutu(s.o.m, 32, en, SIYAH, 2, "center")
                    or TextWidget:new{ text = s.o.a, face = duz(boy), padding = 0, max_width = boy == 30 and en or nil }
                if w:getSize().w <= en then break end
            end
            self:orta(w, y + math.max(0, math.floor((kh - w:getSize().h) / 2)))
        end
        y = y + kh + px(10)
        local h = math.min(px(78), math.floor((dy - px(16) - y) / 4))
        for i, v in ipairs(s.sik) do
            local yy, w = y + (i - 1) * h, h - px(12)
            local dogru, secilen = self.secilen and v == s.o, self.secilen == v
            if dogru then self.dolgu[#self.dolgu + 1] = { x, yy, en, w, SIYAH, 10 } else self.cerceve[#self.cerceve + 1] = { x, yy, en, w, 10 } end
            local yz = TextWidget:new{ text = s.tur == "en" and v.m or v.a, face = duz(21), padding = 0, max_width = en - px(24),
                fgcolor = dogru and BEYAZ or self.secilen and SOLUK or SIYAH }
            local o = yz:getSize()
            self:koy(yz, x + math.floor((en - o.w) / 2), yy + math.floor((w - o.h) / 2))
            if secilen and not dogru then self:cizgi(x + math.floor((en - o.w) / 2) - px(6), yy + math.floor(w / 2), o.w + px(12), KOYU, px(2)) end
            if not self.secilen then self:yer(x, yy, en, h, function() self:sec(v) end) end
        end
        if self.secilen then
            local iyi = self.secilen == s.o
            self:dugme(x, dy, en, dh, iyi and "Doğru, devam" or "Devam", true, function() self:sonraki_soru() end)
            self:orta(TextWidget:new{ text = s.o.a .. " (" .. s.o.o .. "): " .. s.o.m .. (iyi and "" or "  ·  yeniden sorulacak"),
                face = duz(15), padding = 0, max_width = en, fgcolor = KOYU }, dy + dh + px(6))
        end
    end
    function Ders:sec(v)
        self.secilen = v
        local s = self.soru[self.no]
        if v ~= s.o then -- yanlış bilinen sona yeniden eklenir
            self.yanlis = (self.yanlis or 0) + 1
            table.insert(self.soru, { o = s.o, tur = s.tur, sik = karistir({ unpack(s.sik) }) })
        end
        self:tazele()
    end
    function Ders:sonraki_soru()
        self.secilen = nil
        if self.no >= #self.soru then self:bitir() else self.no = self.no + 1 end
        self:tazele("partial")
    end
    function Ders:ileri()
        if self.sayfa < self.kacs then return self:cevir(1) end
        self.soru, self.no = self:sorulari_yap(), 1
        self:tazele("partial")
    end
    function Ders:cevir(n)
        if self.soru or self.bitti then return end
        local s = math.max(1, math.min(self.kacs, self.sayfa + n))
        if s == self.sayfa then return end
        self.sayfa = s
        al("sayfa")[self.d.ad] = s
        self:tazele("partial")
    end
    function Ders:bitir()
        self.bitti, self.eklenen = true, 0
        local kel = al("kel")
        for _, o in ipairs(self.d.oge) do
            if not kel[o.a] then
                kel[o.a] = { k = 1, z = gun_basi(os.time(), 1), m = o.m, o = o.o }
                self.eklenen = self.eklenen + 1
            end
        end
        al("bitti")[self.d.ad] = al("bitti")[self.d.ad] or os.time()
        al("sayfa")[self.d.ad] = nil
        bugun_say()
        ozetle()
        yaz()
    end
    function Ders:sonuc_ciz(x, en, dy, dh, ara, yarim)
        local y = math.floor(self.dimen.h * 0.34)
        local function sat(m, boy, renk) y = y + self:orta(kutu(m, boy, en, renk, 2, "center"), y):getSize().h + px(12) end
        sat(self.yanlis and "Ders bitti" or "Maşallah, hepsi doğru", 28)
        if self.eklenen > 0 then sat(self.eklenen .. " kelime tekrarına eklendi, yarın sorulacak", 19, KOYU) end
        sat("Şimdiye dek " .. say(al("kel")) .. " kelime çalıştın", 19, KOYU)
        local s = siradaki()
        if not s then return self:dugme(x, dy, en, dh, "Bitti", true, function() self:kapat() end) end
        self:dugme(x, dy, yarim, dh, "Bitti", false, function() self:kapat() end)
        self:dugme(x + yarim + ara, dy, yarim, dh, "Sonraki ders", true, function()
            self.d, self.soru, self.no, self.bitti, self.yanlis, self.sayfa = s, nil, nil, nil, nil, al("sayfa")[s.ad] or 1
            self:tazele("partial")
        end)
    end
    local ders_init = Ders.init
    function Ders:init()
        ders_init(self)
        if self.baslangic and self.baslangic > 1 then self.sayfa = self.baslangic; self:kur() end
    end
    function Ders.goster(d, sahip)
        UIManager:show(Ders:new{ d = d, baslangic = al("sayfa")[d.ad], kapaninca = function()
            pcall(yaz)
            if sahip and not sahip.kapandi then sahip:tazele() end
        end }, "partial")
    end

    -- b) Bütün dersler
    Dersler = Ekran:extend{}
    function Dersler:kur()
        self:bosalt()
        local D, bitti, sir = dersleri_al(), al("bitti"), siradaki()
        self:ust("Dersler", (al("ozet").ders or 0) .. " / " .. #D.sira .. " bitti")
        local t, hedef, no = {}, nil, 0
        for _, b in ipairs(D.bolumler) do
            t[#t + 1] = self:ara_baslik(({ ["İlk adımlar"] = "İLK ADIMLAR", ["Günlük hayat"] = "GÜNLÜK HAYAT", ["Kitap okurken"] = "KİTAP OKURKEN" })[b.ad] or b.ad)
            for _, d in ipairs(b.dersler) do
                no = no + 1
                local o = {}
                for i = 1, 5 do o[i] = d.oge[i].a end
                t[#t + 1] = self:satir(no .. "  " .. d.ad, table.concat(o, "  ·  "), bitti[d.ad] and "✓" or d == sir and "Sıradaki" or al("sayfa")[d.ad] and "Yarım" or "",
                    function() Ders.goster(d, self) end, bitti[d.ad] ~= nil)
                if d == sir then hedef = #t end
            end
        end
        local gec = sir and sir.bno < #D.bolumler
        local y0, y1 = px(118), self.dimen.h - px(38) - (gec and px(70) or 0)
        if not self.acildi then -- ilk açılışta sıradaki dersin sayfası
            self.acildi = true
            local y, s = y0, 1
            for i, r in ipairs(t) do
                local gerek = r.h + (r.baslik and t[i + 1] and t[i + 1].h or 0)
                if y + gerek > y1 and y > y0 then s = s + 1; y = y0 end
                y = y + r.h
                if i == hedef then self.sayfa = s end
            end
        end
        self:sayfa_no(self:dok(t, y0, y1), not gec)
        if gec then self:alt{ { "Bunları biliyorum, “" .. D.bolumler[sir.bno + 1].ad .. "” bölümüne geç", function()
            al("gec")[sir.bolum] = true
            ozetle()
            yaz()
            self.acildi = nil
            self:tazele()
        end } } end
    end

    -- c) Okurken bakılanlar
    Bakilan = Ekran:extend{}
    function Bakilan:kur()
        self:bosalt()
        local a, b = {}, {}
        for _, e in pairs(al("bakilan")) do table.insert(e.og and b or a, e) end
        local function sirala(z) return function(x, y) if x[z] ~= y[z] then return x[z] > y[z] end return x.a < y.a end end
        table.sort(a, sirala("son")); table.sort(b, sirala("og"))
        self:ust("Baktığım kelimeler", #a + #b == 0 and "Boş" or #a .. " öğreniliyor" .. (#b > 0 and "  ·  " .. #b .. " öğrenildi" or ""))
        local t = {}
        local function ekle(e)
            local r = self:satir(e.a, e.m, e.og and "✓" or "", function() self:kart(e) end, e.og ~= nil)
            local ciz = r.ciz
            r.ciz = function(y) ciz(y); self:yer(0, y, self.dimen.w, r.h, nil, function() self:menu(e) end) end
            t[#t + 1] = r
        end
        for _, e in ipairs(a) do ekle(e) end
        if #b > 0 then t[#t + 1] = self:ara_baslik("ÖĞRENDİKLERİM"); for _, e in ipairs(b) do ekle(e) end end
        if #t == 0 then
            self:koy(kutu("İngilizce bir kitapta bir kelimeye basılı tutup anlamına bakınca, kelime geçtiği cümleyle birlikte buraya eklenir.", 18, self.dimen.w - 2 * px(18), KOYU, 5), px(18), px(134))
        end
        self:sayfa_no(self:dok(t, px(118), self.dimen.h - px(38)), true)
    end
    function Bakilan:kart(e)
        local x = bakilan_karta(e)
        local k = Kart:new{ sira = { x }, no = 1, acik = true, tek = true, tekrar = {}, sozlukte = sozlukte, kapaninca = function()
            if e.og ~= x.og then e.og = x.og; e.tekrar = nil; yaz() end
            if not self.kapandi then self:tazele() end
        end }
        UIManager:show(k, "partial")
    end
    function Bakilan:menu(e)
        local d
        d = ButtonDialog:new{ title = e.a .. "\n" .. e.m, title_align = "center", buttons = { { { text = "Listeden çıkar", callback = function()
            UIManager:close(d)
            al("bakilan")[e.a] = nil
            yaz()
            self:tazele()
        end } } } }
        UIManager:show(d)
    end

    -- d) Ana ekran
    Ana = Kart:extend{}
    function Ana:kur()
        self:bosalt()
        local D = dersleri_al()
        ozetle()
        local W, H, kac = self.dimen.w, self.dimen.h, say(al("kel"))
        self:ust("İngilizce öğreniyorum", kac == 0 and "Her gün birkaç dakika yeter" or kac .. " kelime çalıştın")
        local x, en, y = px(18), W - 2 * px(18), px(130)
        local n, sir = #bekleyen(), siradaki()
        local ust, ad, alt, dgm, f
        if n > 0 then
            local k = math.min(n, TEKRAR)
            ust, ad = "BUGÜN", "Tekrar"
            alt = k .. " kelime  ·  yaklaşık " .. math.max(1, math.ceil(k * 8 / 60)) .. " dakika"
            dgm, f = "Başla", function() tekrar_ac(function() if not self.kapandi then self:tazele() end end) end
        elseif sir then
            ust, ad = "SIRADAKİ DERS", sir.ad
            alt = sir.bolum .. (al("sayfa")[sir.ad] and "  ·  yarım kaldı" or "")
            dgm, f = al("sayfa")[sir.ad] and "Devam et" or "Derse başla", function() Ders.goster(sir, self) end
        else
            ust, ad, alt = "BUGÜN", "Hepsi tamam", "Tekrarların günü gelince burada görünür"
        end
        local kh = px(dgm and 232 or 140)
        self.cerceve[#self.cerceve + 1] = { x, y, en, kh, 14 }
        local ic, ie, yy = x + px(22), en - px(44), y + px(18)
        yy = yy + self:yazi(ust, ic, yy, 14, ie, KOYU):getSize().h + px(4)
        yy = yy + self:yazi(ad, ic, yy, 30, ie):getSize().h + px(2)
        self:yazi(alt, ic, yy, 17, ie, KOYU)
        if dgm then
            self:yer(x, y, en, kh, f)
            self:dugme(ic, y + kh - px(22) - px(60), ie, px(60), dgm, true, f)
        end
        y = y + kh + px(18)
        local function satir(a, b, sag, g)
            local r = self:satir(a, b, sag, g)
            self:cizgi(x, y, en)
            r.ciz(y)
            y = y + r.h
        end
        local function don() if not self.kapandi then self:tazele() end end
        if n > 0 and sir then satir("Sıradaki ders", sir.ad, "›", function() Ders.goster(sir, self) end) end
        satir("Dersler", "İlk adımlar, günlük hayat, kitap okurken", (al("ozet").ders or 0) .. " / " .. #D.sira, function()
            UIManager:show(Dersler:new{ kapaninca = don }, "partial")
        end)
        local b = say(al("bakilan"))
        satir("Baktığım kelimeler", "İngilizce kitap okurken sözlükte açtıkların", b == 0 and "Boş" or tostring(b), function()
            UIManager:show(Bakilan:new{ kapaninca = don }, "partial")
        end)
        local hy, w = H - px(104), math.floor(en / 7) -- bu hafta: çalışılan günler dolu
        local bugun = (tonumber(os.date("%w")) + 6) % 7
        for i = 0, y + px(4) < hy and 6 or -1 do -- yan tutarken yer kalmazsa çizilmez
            local r = px(24)
            local cx = x + i * w + math.floor((w - r) / 2)
            if al("gun")[os.date("%Y-%m-%d", gun_basi(os.time(), i - bugun) + 43200)] then self.dolgu[#self.dolgu + 1] = { cx, hy, r, r, SIYAH, 12 }
            else self.cerceve[#self.cerceve + 1] = { cx, hy, r, r, 12 } end
            local g = self:yazi(({ "Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz" })[i + 1], 0, hy + r + px(4), 14, w, i == bugun and SIYAH or SOLUK)
            self.parca[#self.parca].x = x + i * w + math.floor((w - g:getSize().w) / 2)
        end
        if n == 0 then
            local s = yarin_say()
            if s > 0 then self:yazi("Yarın " .. s .. " kelime sorulacak", x, hy - px(34), 15, en, KOYU) end
        end
    end
    function Ana:cevir() end
    return true
end

if lfs.attributes(DERS, "mode") == "file" then
    package.loaded["rm_ingilizce"] = {
        -- 2-listeler.lua: Listelerim'deki kart; ders dosyası açılmadan çizilir
        kart = function(self, x, y, kw, kh)
            self.cerceve[#self.cerceve + 1] = { x, y, kw, kh }
            local ic, en, L = x + px(15), kw - px(30), {}
            pcall(function() L = bekleyen() end)
            local yy = y + px(12)
            yy = yy + self:yazi("İngilizce öğreniyorum", ic, yy, 22, en):getSize().h
            local o = al("ozet")
            local alt = #L > 0 and "Bugün " .. math.min(#L, TEKRAR) .. " kelime tekrarı" or o.sirada and say(al("kel")) > 0 and "Sıradaki: " .. o.sirada
                or o.hazir and not o.sirada and "Bugünlük tamam" or "İlk derse başla"
            yy = yy + self:yazi(alt, ic, yy, 16, en, KOYU):getSize().h + px(8)
            self:cizgi(ic, yy, en)
            yy = yy + px(8)
            for _, e in ipairs(L) do
                if yy + px(34) > y + kh - px(4) then break end
                local m = self:yazi(e.m or "", 0, 0, 16, math.floor(en * 0.55), KOYU)
                local p, s = self.parca[#self.parca], m:getSize()
                p.x, p.y = ic + en - s.w, yy + math.floor((px(34) - s.h) / 2)
                self:yazi(e.a, ic, p.y, 16, en - s.w - px(10), KOYU)
                yy = yy + px(36)
            end
            self:yer(x, y, kw, kh, function()
                local ok, hata = pcall(function()
                    if not siniflar() then return end
                    UIManager:show(Ana:new{ kapaninca = function()
                        dersler = nil -- bellek
                        if not self.kapandi then self:tazele() end
                    end }, "partial")
                end)
                if not ok then logger.warn("ingilizce:", hata); UIManager:show(InfoMessage:new{ text = "İngilizce dersleri açılamadı." }) end
            end)
        end,
    }
end
