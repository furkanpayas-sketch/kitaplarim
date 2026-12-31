-- Kişiler ve terimler: okurken bir ada ya da terime basılı tutunca kısa tanıtım açılır (sözlük penceresinde, ilk sırada).
-- Kartlar: tefsir ve hadisteki kişiler, terimler; ayrıca dünyadan sanatçı, yazar, düşünür, bilim insanı, hükümdar (d = true, İngilizce kitapta da çıkar).
-- "İbn Abbâs"ta yalnız "Abbâs"a basılsa da yanındaki kelimelere bakıp bütün adı tanır. Hangisi olduğu belli olmayan adda birşey göstermez.
-- Veri: koreader/data/kisiler.lua (yükleyici/kisiler.py üretir). Kapatmak için bu dosyayı silin.
local YAN = 5 -- basılan kelimenin iki yanında bakılan kelime sayısı

local DataStorage = require("datastorage")
local ReaderDictionary = require("apps/reader/modules/readerdictionary")
local logger = require("logger")
local PTF, KA, KB = "\239\191\177", "\239\191\178", "\239\191\179" -- KOReader'ın düz yazıda kalın işaretleri

local KAT = { ["â"] = "a", ["Â"] = "a", ["ā"] = "a", ["î"] = "i", ["Î"] = "i", ["ī"] = "i", ["ı"] = "i", ["İ"] = "i", ["û"] = "u", ["Û"] = "u",
    ["ū"] = "u", ["ü"] = "u", ["Ü"] = "u", ["ö"] = "o", ["Ö"] = "o", ["ğ"] = "g", ["Ğ"] = "g", ["Ç"] = "ç", ["Ş"] = "ş", ["ç"] = "ç", ["ş"] = "ş" }
for a, l in pairs({ a = "áàäãåæÁÀÄÅ", e = "éèêëēěęÉÈÊË", i = "íìïÍÌÏ", o = "óòôõøōőÓÒÔØ", u = "úùūÚÙ", c = "ćčĆČ", n = "ñńňÑ", s = "šśŠŚ", z = "žźżŽŻ", l = "łŁ", y = "ýÿ", r = "řŘ" }) do -- Cézanne, Dalí
    for c in l:gmatch("[\194-\244][\128-\191]*") do KAT[c] = KAT[c] or a end
end
local function kat(s)
    return (s:gsub("[%z\1-\127\194-\244][\128-\191]*", function(c)
        if #c > 1 then return KAT[c] or "" end
        return c:lower():match("[a-z]") or ""
    end):gsub("ş", "s"):gsub("ç", "c"))
end
local HARF = { el = 1, er = 1, es = 1, ["eş"] = 1, en = 1, et = 1, ez = 1, ed = 1, ["i"] = 1 } -- addaki takılar: er-Râzî, Hasan-ı Basrî
local BIR = { ibni = "ibn", ibnu = "ibn", ebi = "ebu", ebubekir = "ebu bekir", bin = "b" }
local EK = {}
for e in ([[larindan lerinden larinin lerinin larina lerine larini lerini larin lerin lardan lerden larda lerde lara lere lari leri lar ler
    sinin sunun sina sine suna sini sunu inin unun nin nun dan den tan ten da de ta te yi yu ya ye si su in un i u a e dir dur tir tur]]):gmatch("%S+") do EK[#EK + 1] = e end

-- yazıyı kelimelere böler: { k = yalın hâli, b = kesme işaretinden öncesi, buyuk, son = arkasında noktalama var }
local function bol(s, art) -- art: önceki parça "er-" ile bitti
    s = s:gsub("\226\128[\152\153\155]", "'"):gsub("\202[\188-\191]", "'"):gsub("\194\180", "'"):gsub("`", "'"):gsub("\194\160", " "):gsub("\194\173", "")
    local t = {}
    for on_tire, w, tire in s:gmatch("(%-?)([^%s%-]+)()") do
        tire = s:sub(tire, tire) == "-"
        local ilk = w:match("^[^%a\194-\244]*([%a\194-\244][\128-\191]*)")
        if ilk then
            local k = kat(w)
            local nokta = w:find("[%.,;:!%?%)\"]%]?$") ~= nil or w:find("\226\128[\156\157\166]$") ~= nil
            local kisa = k == "b" or k == "hz" or k == "bin" or (#k == 1 and w:find("^%S[\128-\191]*%.$") ~= nil) or k == "dr" or k == "st" or w:find("^[IVX]+%.$") ~= nil -- II. Dünya Savaşı
            if HARF[k] and (k == "i" and on_tire == "-" or k ~= "i" and (tire or k == "el")) then
                art = k ~= "i"
            elseif k ~= "" then
                local g = w:match("^(.+)'[^']*$")
                local buyuk = ilk:find("^[A-Z]") ~= nil or (#ilk > 1 and ("ÂÎÛİÜÖÇŞĞÉÈÁÀÄÅÓØŠČŽŁ"):find(ilk, 1, true) ~= nil)
                local on = w:find("^[%(%[\"]") ~= nil or w:find("^\226\128\156") ~= nil
                if on and #t > 0 then t[#t].son = true end
                if g and kat(g) == "ebubekir" then k = "ebubekir" elseif g and kat(g) == "ubeyd" then k = "ubeyd" end -- Ebubekir’in; Ubeyd’e (Ubeyde değil)
                k = BIR[k] or k
                local a, b = k:match("^(%S+) (%S+)$") -- Ebubekir
                if a then t[#t + 1] = { k = a, buyuk = buyuk, bas = true }; k = b end
                t[#t + 1] = { k = k, b = g and kat(g) or nil, buyuk = buyuk, son = nokta and not kisa, art = art, sapka = w:find("\195[\162\174\187\130\142\155]") ~= nil }
                art = nil
            end
        end
    end
    return t, art
end

local kartlar, ilk_kelime -- anahtarın her kelimesi -> { { kart, {kelimeler} }, … }
local function yukle()
    if kartlar then return end
    kartlar, ilk_kelime = dofile(DataStorage:getDataDir() .. "/data/kisiler.lua"), {}
    for _, x in ipairs(kartlar) do
        for _, a in ipairs(x.a) do
            local L = {}
            L.siki, L.cok = a:sub(-1) == "!", a:sub(-2) == "!!" -- başkasının da adı olabilen ad: Câbir, Mevlânâ; günlük kelimeye de benzeyen: Atâ
            for w in a:gsub("!", ""):gmatch("%S+") do if w ~= "i" then L[#L + 1] = w end end
            for _, w in ipairs(L) do
                ilk_kelime[w] = ilk_kelime[w] or {}
                table.insert(ilk_kelime[w], { x, L })
            end
        end
    end
end
local function yalinlar(x, terim) -- son kelime ek almış olabilir: Taberî'nin, zıhârın
    local t = { x.k }
    if x.b and x.b ~= "" then t[#t + 1] = x.b end
    if terim then
        for _, e in ipairs(EK) do if #x.k - #e >= 4 and x.k:sub(-#e) == e then t[#t + 1] = x.k:sub(1, -#e - 1) end end
    end
    return t
end
local function ekli(x, y) return y.t == "t" or y.t == "y" or (y.d and #x.k >= 7) end -- Platonun: kesmesiz yazılmış ek
local function ayni(x, w, sonda, terim)
    if x.k == w then return true end
    if not sonda then return false end
    for _, y in ipairs(yalinlar(x, terim)) do if y == w then return true end end
    return false
end
local SAN = {} -- adın önüne gelen sanlar, kitap adları
for w in ("imam allame hafiz seyh kadi muhaddis mufessir sahih sahihi sunen suneni musned tefsir tefsiri hz hazreti ustad merhum ve ile ise gibi"):gmatch("%S+") do SAN[w] = true end
local SAN_D = {} -- dünyadan adların önüne gelenler: Kral Darius, Aziz Augustinus, Dr. Freud
for w in ("kral kralice imparator imparatorice car sultan padisah halife baskan papa aziz azize saint st sir lord bay bayan dr prof profesor mosyo monsieur mr filozof ressam sair usta general albay prens prenses ey tanri tanrica kaptan"):gmatch("%S+") do SAN_D[w] = true end
local BAG = { b = true, ibn = true, ibnul = true, ebu = true, ebul = true, ummu = true, bint = true, bn = true }

-- T: kelimeler, bas..son: seçilen kelimelerin yeri. En uzun ad kazanır.
local function bul(T, bas, son, yalniz_dunya)
    local aday, gorulen = {}, {}
    for i = bas, son do
        for _, y in ipairs(yalinlar(T[i], true)) do
            for _, a in ipairs(ilk_kelime[y] or {}) do if not gorulen[a] then gorulen[a] = true; aday[#aday + 1] = a end end
        end
    end
    local en, boy
    for _, a in ipairs(aday) do
        local x, L = a[1], a[2]
        for i = math.max(1, son - #L + 1), math.min(bas, #T - #L + 1) do
            local uy = true
            for j = 1, #L do
                local t = T[i + j - 1]
                if not ayni(t, L[j], j == #L, ekli(t, x)) or (j < #L and t.son) or (x.t == "k" and j ~= 2 and not t.buyuk and not BAG[t.k]) then uy = false; break end
            end
            if uy and x.t == "k" then -- daha uzun, tanımadığımız bir adın parçasıysa sus: İkrime b. Ebû Cehil, Ebû Müslim
                local once, sonra = T[i - 1], T[i + #L]
                if once and (BAG[once.k] and not once.son or once.k == "mevlana" and not once.son or (once.k == "dr" or once.k == "prof") and not x.d) then uy = false end
                -- "Ebû Bekir er-Râzî", "Necmeddin Râzî": tek kelimelik ad başka birinin soyadı gibi duruyor
                if once and #L == 1 and not once.son and not once.b and once.buyuk and not SAN[once.k] and not (x.d and SAN_D[once.k]) and (x.d or #once.k > 1) then -- "M. Hamidullah" gösterilir
                    local bas = not T[i - 2] or T[i - 2].son -- cümle başındaki büyük harf ad sayılmaz
                    if T[i].art or not bas then uy = false end
                end
                if once and #L == 1 and once.buyuk and not once.son and once.k:sub(-2) == "ul" then uy = false end -- Dihyetü’l-Kelbî
                if sonra and not T[i + #L - 1].son and not T[i + #L - 1].b and (sonra.k == "b" or sonra.k == "ibn" or sonra.k == "ibnul") then uy = false end
                -- "Atâ el-Horasânî", "Mevlânâ Hâlid": arkasından gelen ad onu başka biri yapıyor
                if sonra and not T[i + #L - 1].son and not T[i + #L - 1].b and sonra.buyuk and (sonra.art or L.siki) then uy = false end
                if L.cok and not T[i].sapka then uy = false end
                if x.d and once and #L == 1 and #once.k == 1 and once.buyuk then uy = false end -- "A. Cengiz Büker": başka bir ön ad
            end
            if uy and x.t == "t" and T[i].buyuk and L.cok then uy = false end
            if uy and x.t == "t" and T[i].buyuk then -- "Ebû Tâlib el-Mekkî", "Hasen b. Ali": terim değil, birinin adı
                local once, sonra = T[i - 1], T[i + #L]
                if once and not once.son and (once.k == "b" or once.k == "ebu" or once.k == "ibn" or once.buyuk and (T[i].art or once.k:sub(-2) == "ul")) then uy = false end
                if sonra and not T[i + #L - 1].son and (sonra.k == "b" or sonra.k == "ibn" or sonra.buyuk and (L.siki or sonra.art and #L == 1)) then uy = false end
            end
            if uy and x.t == "y" then -- yer, olay, devlet, eser: ilk kelime büyük harfle; bir kişinin adının parçasıysa sus
                local once, sonra = T[i - 1], T[i + #L]
                local ayri = T[i + #L - 1].son or T[i + #L - 1].b -- noktalama ya da kesme işaretiyle bitti
                if not T[i].buyuk or once and not once.son and BAG[once.k] then uy = false end
                if sonra and not ayri and (sonra.k == "b" or sonra.k == "ibn" or L.siki and sonra.buyuk) then uy = false end
                if L.cok and once and once.buyuk and not once.son and T[i - 2] and not T[i - 2].son then uy = false end -- "Faruk Sümer"
            end
            if yalniz_dunya and not x.d then uy = false end
            if uy and (not boy or #L > boy) then en, boy = x, #L end
        end
    end
    return en
end

local function cevre(self, metin) -- basılan kelimenin iki yanı; arama kutusundan gelindiyse boş
    local h = self.ui and self.ui.highlight
    local s = h and h.selected_text
    if not s or not s.pos0 or not h.getSelectedWordContext or not self.ui.rolling then return "", "" end
    if type(s.text) ~= "string" or not kat(s.text):find(kat(metin), 1, true) then return "", "" end
    local ok, a, b = pcall(h.getSelectedWordContext, h, YAN)
    if not ok then return "", "" end
    return a or "", b or ""
end
local function ingilizce(ui)
    local dil = ui and ui.doc_props and ui.doc_props.language
    local turkce = package.loaded["rm_turkce_kitap"] -- 2-dil.lua
    if turkce and ui and ui.document and turkce(ui.document.file) then return false end
    return type(dil) == "string" and dil:lower():match("^en") ~= nil
end
local function kart(ui, metin, yanlar) -- yanlar(): metnin solundaki ve sağındaki kelimeler
    if #metin > 80 or metin:find("[\216-\219][\128-\191]") then return end
    yukle()
    local S, art = bol(metin)
    if #S == 0 or #S > 6 then return end
    local bilinen = false
    for _, x in ipairs(S) do
        for _, y in ipairs(yalinlar(x, true)) do bilinen = bilinen or ilk_kelime[y] ~= nil end
    end
    if not bilinen then return end -- çoğu kelime: sayfaya hiç bakılmaz
    local a, b = yanlar()
    local A, a_art = bol(a)
    local B = bol(b, art)
    if a_art then S[1].art = true end
    if #A > 0 and a:find("[%.,;:!%?%)]%s*$") and #A[#A].k > 1 and not BAG[A[#A].k] and A[#A].k ~= "hz" and A[#A].k ~= "dr" and A[#A].k ~= "st" then A[#A].son = true end
    if b:find("^%s*[%.,;:!%?%)%(%[]") and #S[#S].k > 1 and S[#S].k ~= "hz" and S[#S].k ~= "dr" and S[#S].k ~= "st" then S[#S].son = true end
    local ek = b:match("^'(%a+)") or b:match("^\226\128\153(%a+)") -- seçim kesme işaretinde bittiyse ek ayrı kelime sayılmasın
    if ek then table.remove(B, 1); S[#S].b = S[#S].b or S[#S].k end
    local T = {}
    for _, L in ipairs({ A, S, B }) do for _, x in ipairs(L) do T[#T + 1] = x end end
    return bul(T, #A + 1, #A + #S, ingilizce(ui))
end
-- Kartın altında: kütüphanede bu kişinin yazdığı ya da adı başlıkta geçen kitaplar (açık olan kitap yazılmaz)
local EN_COK = 4
local liste, liste_kitap -- { yol, ad, yazar, duz }; kitap değişince yeniden okunur
local function kitap_listesi(ui)
    local acik = ui and ui.document and ui.document.file or ""
    if liste and liste_kitap == acik then return liste end
    local L, yol = {}, DataStorage:getSettingsDir() .. "/bookinfo_cache.sqlite3"
    if require("libs/libkoreader-lfs").attributes(yol, "mode") == "file" then
        local db = require("lua-ljsqlite3/init").open(yol, "ro")
        local ok, hata = pcall(function()
            db:set_busy_timeout(500)
            local s = db:prepare("SELECT directory, filename, title, authors FROM bookinfo")
            local r = s:step()
            while r do
                local y = tostring(r[1] or "") .. tostring(r[2] or "")
                local ad, yazar = type(r[3]) == "string" and r[3] or "", type(r[4]) == "string" and r[4] or ""
                local duzgun = package.loaded["rm_duzgun_ad"] and package.loaded["rm_duzgun_ad"](y) -- 2-adlar.lua
                if duzgun and (ad == "" or ad:gsub("%s+", " ") == duzgun[1]) then ad, yazar = duzgun[2], duzgun[3] or "" end
                if ad ~= "" then L[#L + 1] = { yol = y, ad = ad, yazar = yazar, duz = kat(ad .. yazar) } end
                r = s:step()
            end
            s:close()
        end)
        db:close()
        if not ok then logger.warn("tanıt, kitaplar:", hata) end
    end
    liste, liste_kitap = L, acik
    return L
end
local function gecer(metin, x) -- bu yazıda kartın adı geçiyor mu
    for parca in metin:gmatch("[^\n,;&/]+") do
        local T = bol(parca)
        for i = 1, #T do if bul(T, i, i) == x then return true end end
    end
    return false
end
local function kitaplari(ui, x)
    local uc, var, R, n = {}, {}, {}, 0
    for _, a in ipairs(x.a) do uc[#uc + 1] = a:gsub("!", ""):match("(%S+)$") end
    local acik = ui and ui.document and ui.document.file
    local L = kitap_listesi(ui)
    for _, k in ipairs(L) do if k.yol == acik then var[(k.ad:gsub("%s+", " "))] = true end end
    for tur = 1, 2 do -- önce yazdıkları, sonra onu anlatanlar
        for _, k in ipairs(L) do
            local aday, d = false, (k.ad:gsub("%s+", " "))
            if not var[d] then for _, u in ipairs(uc) do if k.duz:find(u, 1, true) then aday = true; break end end end
            if aday and gecer(tur == 1 and k.yazar or k.ad, x) and require("libs/libkoreader-lfs").attributes(k.yol, "mode") == "file" then
                var[d] = true; n = n + 1
                if n <= EN_COK then R[n] = "“" .. d .. "”" end
            end
        end
    end
    if n == 0 then return "" end
    return "\n\n" .. KA .. "Kütüphanende" .. KB .. "\n" .. table.concat(R, "\n") .. (n > EN_COK and "\nve " .. n - EN_COK .. " kitap daha" or "")
end
local function tanit(self, metin)
    local x = kart(self.ui, metin, function() return cevre(self, metin) end)
    if not x then return end
    local kitap = ""
    if x.t ~= "t" then
        local ok, r = pcall(kitaplari, self.ui, x)
        if ok then kitap = r else logger.warn("tanıt, kitaplar:", r) end
    end
    return { dict = "Kişiler ve terimler", word = x.ad, definition = PTF .. KA .. x.ne .. KB .. "\n\n" .. x.yazi .. kitap }, x
end
-- 2-tek-dokunus.lua: dokunulan kelime (getWordFromPosition'ın verdiği) kartı olan bir kişinin, yerin ya da olayın adı mı
package.loaded["rm_kisi"] = function(ui, k)
    if not k.pos0 or not k.pos1 then return false end
    local x = kart(ui, k.word, function()
        local a, b = ui.document:getSelectedWordContext(k.word, YAN, k.pos0, k.pos1)
        return a or "", b or ""
    end)
    return x ~= nil and x.t ~= "t"
end
package.loaded["rm_tanit"] = tanit

local startSdcv = ReaderDictionary.startSdcv
function ReaderDictionary:startSdcv(word, ...)
    if type(word) ~= "string" or package.loaded["rm_yalniz_ingilizce"] then return startSdcv(self, word, ...) end
    local ok, r, x = pcall(tanit, self, word)
    if not ok then logger.warn("tanıt:", r); r = nil end
    if not r then return startSdcv(self, word, ...) end
    if x.t ~= "t" then return { r } end -- kişi adında sözlük karşılığı aranmaz
    local R = startSdcv(self, word, ...)
    if type(R) ~= "table" or R.lookup_cancelled or not R[1] or R[1].no_result then return { r } end
    table.insert(R, 1, r)
    return R
end
