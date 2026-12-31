-- Osmanlıca sözlük: okurken eski bir kelimeye (tecellî, mütemadiyen, vahdet-i vücûd) basılı tutunca
-- sade anlamı, eski yazısı ve aynı kökten gelen kelimeler açılır. Türkçe ekleri tanır: tecellîsinin, hükmeden, kastettiği.
-- Veri: koreader/data/osmanlica.sqlite (yükleyici/osmanlica.py üretir; kurallar iki dosyada aynıdır). Kapatmak için bu dosyayı silin.
local KOK_EN_COK = 14 -- aynı kökten gösterilen kelime sayısı
local KELIME_EN_COK = 5 -- seçimde bundan çok kelime varsa bakılmaz

local DataStorage = require("datastorage")
local ReaderDictionary = require("apps/reader/modules/readerdictionary")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local DIZIN = DataStorage:getDataDir() .. "/data/osmanlica.sqlite"
local PTF, KA, KB = "\239\191\177", "\239\191\178", "\239\191\179" -- KOReader'ın düz yazıda kalın işaretleri

local KUCUK = { ["Â"] = "â", ["Î"] = "î", ["Û"] = "û", ["Ā"] = "ā", ["Ī"] = "ī", ["Ū"] = "ū", ["İ"] = "i", ["Ü"] = "ü", ["Ö"] = "ö", ["Ğ"] = "ğ", ["Ç"] = "ç", ["Ş"] = "ş", ["Ê"] = "ê" }
local KAT = { ["â"] = "a", ["ā"] = "a", ["î"] = "i", ["ī"] = "i", ["ı"] = "i", ["û"] = "u", ["ū"] = "u", ["ü"] = "u", ["ö"] = "o", ["ğ"] = "g", ["ê"] = "e", ["ç"] = "C", ["ş"] = "S" }
local SAPKA = { ["â"] = "a", ["î"] = "i", ["û"] = "u", ["ā"] = "a", ["ī"] = "i", ["ū"] = "u" }
local SERT = { b = "p", d = "t", c = "C" }

local function duzle(s) -- kesme işaretleri ', bölme işareti yok
    return (s:gsub("\226\128[\152\153\155]", "'"):gsub("\202[\188-\191]", "'"):gsub("\194\180", "'"):gsub("`", "'"):gsub("\194\173", ""))
end
local function harfler(s) -- harf harf: küçük, kesmesiz, yy -> y; ikinci değer anahtar (her harf tek bayt)
    local t, k = {}, {}
    for c in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        c = c == "I" and "ı" or KUCUK[c] or c:lower()
        local a = KAT[c] or c:match("^[a-z]$")
        if a and not (c == "y" and t[#t] == "y") then t[#t + 1] = c; k[#k + 1] = a end
    end
    return t, table.concat(k)
end
local function son(k) -- anahtarın sonu: sebeb = sebep, hakk = hak
    if #k > 3 and k:sub(-1) == k:sub(-2, -2) then k = k:sub(1, -2) end
    local s = SERT[k:sub(-1)]
    return s and k:sub(1, -2) .. s or k
end
local function uyar(H, n, V) -- ı/i hep, u/ü ve o/ö kısa kelimede ayrılır: sakın - sâkin, tür - tûr
    for i = 1, math.min(n, #V) do
        local a, b = SAPKA[H[i]] or H[i], SAPKA[V[i]] or V[i]
        if a ~= b then
            local x = a .. b
            if x == "ıi" or x == "iı" or (#V <= 5 and (x == "uü" or x == "üu" or x == "oö" or x == "öo")) then return false end
        end
    end
    return true
end

local genis = false -- true: günlük Türkçeyle karışan kelimeler de gösterilir (sözlük elle seçildiyse)
local function V(x) -- sözlükteki yazılışın harfleri; gerektikçe ayrılır
    if type(x[2]) == "string" then x[2] = harfler(x[2]) end
    return x[2]
end

local EKLER = {}
for e in ([[larindan lerinden larinin lerinin larina lerine larini lerini larin lerin lardan lerden larda lerde lara lere larla lerle lari leri lar ler
    sindan sinden sundan sinin sunun sinda sinde sunda sina sine suna sini sunu siyla suyla ndan nden inda inde unda undan indan inden dan den tan ten nda nde nin nun
    siyle iyle uyle ini unu ine ina una yla yle dir dur tir tur imiz umuz miz muz iniz unuz lik luk ligi lugu yi yu ya ye na ne da de ta te in un im um li lu siz suz si su la le i u a e
    yken ken ce ca]]):gmatch("%S+") do EKLER[#EKLER + 1] = e end
table.sort(EKLER, function(a, b) if #a ~= #b then return #a > #b end return a < b end)
local KISA = {} -- üç harfli köke ek eklenmişse (halı, kadın) çoğu kez başka kelimedir; yalnız bunlarda ek soyulur
for w in ("hak ilm akl emr din ruh nur rap cism ism bah cem fih fikr nas nef zat sir naz lut kab vec vac hac gam sec bab asr gayp seyr cehl zik hal men def ret his ref haz arz azl azm atf zan"):gmatch("%S+") do KISA[w] = true end
local EK = {}
for _, e in ipairs(EKLER) do EK[e] = true end
local AD = { ali = true, bey = true, cem = true, can = true, kemal = true, selim = true, sait = true } -- anahtar biçiminde
local FIIL = { "^etm", "^ett[iu]", "^etse", "^etsin", "^ede[rn]", "^edi[lypnSmC]", "^edere", "^olm", "^olu[npSyr]", "^ola[nrc]", "^oldu", "^olsa", "^eyle[mdrysn]", "^buyur", "^kil[midna]" }

-- K: anahtar -> { {madde, yazılış, aile} }, Y: anahtar -> { {tür, yazılış} } (tür 1: hiç gösterme, 2: yalnız şapkalıysa göster)
local function sapkali_mi(H)
    for _, c in ipairs(H) do if SAPKA[c] then return true end end
    return false
end
local function ozel(w) -- özel ad ya da saygıyla büyük yazılan: kesmeden sonrası ektir (Hakk'ın -> hak, Hasan'ın -> yok)
    w = w:gsub("^[%A]*", function(b) return b:match("[\195-\197][\128-\191].*$") or "" end)
    local c = w:match("^[%z\1-\127\194-\244][\128-\191]*")
    if not c or not (c:match("%u") or KUCUK[c]) then return w, false end
    local tam = false
    local g, e = w:match("^(.+)'(.*)$")
    if g then
        local H, k = harfler(e)
        if EK[k] and not sapkali_mi(H) then w, tam = g, true end
    end
    local H, k = harfler(w)
    if AD[son(k)] and not sapkali_mi(H) then return nil, true end
    return w, tam
end
local function tutar(r, H, n) -- kelimenin harfleri köktekiyle şapkasına kadar aynı mı (sâkîn- : sâkî, sâkin değil; hâli-nde : hâl, hâlî değil)
    for _, x in ipairs(r) do
        local v, ayni = V(x), true
        for i = 1, math.min(n, #v) do if H[i] ~= v[i] then ayni = false; break end end
        if ayni then return true end
    end
    return false
end
local function uzak(r, H, n) -- okunuş parçası (kalû, kanâ, dallû): ekte şapka var, kökün şapkaları da tutmuyor
    local ek = false
    for i = n + (H[n + 1] == "î" and 2 or 1), #H do ek = ek or SAPKA[H[i]] ~= nil end
    if not ek then return false end
    for _, x in ipairs(r) do
        local v, ayni = V(x), true
        for i = 1, math.min(n, #v) do
            if (SAPKA[H[i]] ~= nil) ~= (SAPKA[v[i]] ~= nil) and not (n > 3 and H[i] == "i" and v[i] == "î") then ayni = false; break end
        end
        if ayni then return false end
    end
    return true
end
local function adaylar(w, K, Y, tam)
    local H, k = harfler(w)
    local az = (SAPKA[H[1]] or SAPKA[H[2]]) and 2 or 3 -- âb, rû, mû: iki harfli kelime yalnız şapkasıyla
    if #H < az then return end
    local hat = genis or w:find("[%a\128-\255]'[%a\128-\255]") ~= nil
    local sap = sapkali_mi(H)
    hat = hat or sap
    local function bak(n) -- ilk n harf kök mü? tablo | false (gösterme) | nil
        local y = k:sub(1, n)
        local s = son(y)
        if n < 3 then
            local r = {}
            for _, x in ipairs(az == 2 and K[s] or {}) do
                local v = V(x)
                if #v == 2 and v[1] == H[1] and v[2] == H[2] then r[#r + 1] = x end
            end
            return #r > 0 and r or nil
        end
        if #s < 3 then return end
        if n < #k and #s < 4 and not hat and not KISA[s] then return end
        local h = hat or (#k > 3 and n == #k and k:sub(-1) == k:sub(-2, -2))
        for _, x in ipairs(Y[s] or {}) do
            if uyar(H, n, V(x)) then
                if x[1] == 1 then return false end
                if not h then return end
            end
        end
        local r = {}
        for _, x in ipairs(K[s] or {}) do if uyar(H, n, V(x)) then r[#r + 1] = x end end
        if #r > 0 then return r end
    end
    local r = bak(#k)
    if r ~= nil then return r, #k, H, k end
    if tam then return end
    local kat, gor = { #k }, { [#k] = true } -- kökler hep baştan: boyları yeter
    local ilk, ilk_n
    for _ = 1, 4 do
        local yeni = {}
        for _, n in ipairs(kat) do
            for _, e in ipairs(EKLER) do
                local m = n - #e
                if m >= 3 and not gor[m] and k:sub(m + 1, n) == e then gor[m] = true; yeni[#yeni + 1] = m end
            end
        end
        table.sort(yeni, function(a, b) return a > b end)
        local dip = ilk_n or 0 -- ilk bulunan şapkayı tutmazsa aynı turdaki kısa kök, sonraki turda daha uzun kök aranır (hadî > hadîs)
        for _, n in ipairs(yeni) do
            r = bak(n)
            if r == false and not ilk then return r, n, H, k end
            if r and n > dip and (not hat or tutar(r, H, n)) and (not ilk or sap or n >= ilk_n - 1 and (H[n + 1] == "i" or H[n + 1] == "ı")) then return r, n, H, k end -- yalnız kesmeliyse (va'dinden) bir harf geri: vâdî > va'd
            if r and not ilk then ilk, ilk_n = r, n end
        end
        kat = yeni
    end
    if ilk then
        if uzak(ilk, H, ilk_n) then return end
        return ilk, ilk_n, H, k
    end
    for p = 3, #k - 3 do -- kastettiği, hükmeden, zikrolunur
        local kuyruk = k:sub(p + 1)
        for _, f in ipairs(FIIL) do
            if kuyruk:find(f) then
                r = bak(p)
                if r ~= nil then return r, p, H, k end
                break
            end
        end
    end
end

local function bul(w, D) -- madde numaraları, en uygunu başta
    local tek
    if genis then w = w:gsub("'.*$", "") else w, tek = ozel(w) end
    if not w then return {} end
    local r, n, H, k = adaylar(w, D.K, D.Y, tek)
    if not r then return {} end
    local sapkali = false
    for i = 1, n do sapkali = sapkali or SAPKA[H[i]] ~= nil end
    local kalbi
    if n > 3 and H[n] == H[n - 1] then -- Hakk: hak, ama hâk değil
        local t = {}
        for _, x in ipairs(r) do local v = V(x); if v[#v] == v[#v - 1] then t[#t + 1] = x end end
        if #t > 0 then r = t end
    end
    if sapkali then -- şapkalı yazılmışsa tam o kelime: hâkim / hakîm
        local t = {}
        for _, x in ipairs(r) do
            local ayni = true
            for i = 1, math.min(n - 1, #x[2]) do if H[i] ~= x[2][i] then ayni = false; break end end
            if ayni then t[#t + 1] = x end
        end
        if #t > 0 then r = t end
    elseif n > 3 and (H[n] == "i" or H[n] == "ı") then -- kalbi, kalbine: önce kalb, sonra kalbî
        local t = {}
        for _, x in ipairs(r) do
            if x[2][#x[2]] == "î" and x[3] ~= 0 then
                for _, y in ipairs(D.K[son(k:sub(1, n - 1))] or {}) do
                    if y[3] == x[3] and uyar(H, n - 1, V(y)) then t[#t + 1] = y end
                end
            end
        end
        if #t > 0 then
            if n == #k then for _, x in ipairs(r) do t[#t + 1] = x end end
            r, kalbi = t, true
        end
    end
    if not kalbi then -- hal: önce hâl, sonra hall
        for i, x in ipairs(r) do
            x[4], x[5], x[6] = i, sapkali, sapkali and x[2][#x[2]] ~= H[n]
            if sapkali then
                x[5] = #x[2] ~= n -- harfi harfine aynı olan önce
                for j = 1, n do x[5] = x[5] or H[j] ~= x[2][j] end
            end
        end
        table.sort(r, function(a, b)
            if a[5] ~= b[5] then return b[5] end
            if a[6] ~= b[6] then return b[6] end
            local x, y = math.abs(#a[2] - n), math.abs(#b[2] - n)
            if x ~= y then return x < y end
            return a[4] < b[4]
        end)
    end
    local c, var = {}, {}
    for _, x in ipairs(r) do if not var[x[1]] then var[x[1]] = true; c[#c + 1] = x[1] end end
    return c
end

local function ac()
    if lfs.attributes(DIZIN, "mode") ~= "file" then return end
    local db = require("lua-ljsqlite3/init").open(DIZIN, "ro")
    local D = { db = db }
    function D.yukle(k) -- aynı üç harfle başlayan bütün anahtarlar tek sorguda
        local a = k:sub(1, 3)
        if D.bas == a then return end
        D.bas, D.K, D.Y = a, {}, {}
        local kosul = "k >= '" .. a .. "' AND k < '" .. a .. "~' OR k = '" .. son(a) .. "'" -- rabbin: anahtarı "rap"
        local r = db:exec("SELECT k.k, k.m, k.f, m.aile FROM k JOIN m ON m.id = k.m WHERE " .. kosul:gsub("k ([>=<])", "k.k %1") .. " ORDER BY k.m;")
        for i = 1, r and #r[1] or 0 do
            local s = r[1][i]
            D.K[s] = D.K[s] or {}
            table.insert(D.K[s], { tonumber(r[2][i]), r[3][i], tonumber(r[4][i]) })
        end
        if genis then return end
        r = db:exec("SELECT k, f, t FROM y WHERE " .. kosul .. ";")
        for i = 1, r and #r[1] or 0 do
            local s = r[1][i]
            D.Y[s] = D.Y[s] or {}
            table.insert(D.Y[s], { tonumber(r[3][i]), r[2][i] })
        end
    end
    function D.ara(w)
        local _, k = harfler(w)
        if #k < 2 then return {} end
        D.yukle(k)
        return bul(w, D)
    end
    function D.tamlama_mi(w) -- yazı bilinen bir tamlamayla mı başlıyor
        if not D.T then
            local r = db:exec("SELECT k FROM k JOIN m ON m.id = k.m WHERE m.yaz GLOB '*[ -]*';")
            D.T = r and r[1] or {}
        end
        local _, k = harfler(w)
        for _, t in ipairs(D.T) do if k:sub(1, #t - 1) == t:sub(1, -2) then return true end end
    end
    function D.gunluk(i) -- herkesin bildiği kelime: tek dokunuşta açılmaz
        local r = db:exec("SELECT m FROM g WHERE m = " .. i .. ";")
        return r ~= nil and r[1] ~= nil and r[1][1] ~= nil
    end
    function D.madde(i)
        local r = db:exec("SELECT yaz, eski, anlam, aile FROM m WHERE id = " .. i .. ";")
        if not r then return end
        local ok, d = pcall(db.exec, db, "SELECT b, t FROM d WHERE m = " .. i .. " ORDER BY rowid;") -- eski sözlükte bu tablo yok
        return { id = i, yaz = r[1][1], eski = r[2][1], anlam = r[3][1], aile = tonumber(r[4][1]), not_ = ok and d or nil }
    end
    function D.akraba(x)
        local t = {}
        if x.aile == 0 then return t end
        local r = db:exec("SELECT yaz, anlam FROM m WHERE aile = " .. x.aile .. " AND id <> " .. x.id .. " ORDER BY id LIMIT " .. KOK_EN_COK .. ";")
        for i = 1, r and #r[1] or 0 do t[i] = { r[1][i], r[2][i] } end
        return t
    end
    return D
end

local ON = { -- bî-çâre, nâ-ümîd: birleşik hâli sözlükte yoksa ön ekin anlamı da gösterilir
    bi = { "bî-", "بى", "…sız, olmayan" }, na = { "nâ-", "نا", "olmayan, …sız" }, la = { "lâ-", "لا", "yok, …sız" }, bila = { "bilâ-", "بلا", "…sız, olmadan" },
    ber = { "ber-", "بر", "üzerinde, üzere" }, pur = { "pür-", "پر", "dolu" }, hem = { "hem-", "هم", "aynı, birlikte" }, nev = { "nev-", "نو", "yeni" }, ser = { "ser-", "سر", "baş" },
}

-- Sözlükte bulunmayan türemiş kelime: ilâhiyye -> ilâhî, istikrâren -> istikrâr. Kök, tam bir madde olmalıdır.
local TUR = {
    { "iyet", { "î", "" }, "“%s” olma hâli" },
    { "at", { "e", "et", "iyye", "" }, "“%s” kelimesinin çoğulu", "â" }, { "ane", { "" }, "“%s” gibi, ona yakışır biçimde", "â" },
    { "i", { "", "e", "et" }, "“%s” ile ilgili", "î" }, { "en", { "" }, "“%s” bakımından, “%s” olarak" }, { "an", { "" }, "“%s” kelimesinin çoğulu", "â" }, { "an", { "" }, "“%s” bakımından, “%s” olarak" },
}
local function turet(w, D) -- w: harf dizisinden kelime; { asıl madde numarası, açıklama, görünen kelime }
    local H, k = harfler(w)
    if #H < 6 then return end
    local boy, gor = { #H }, {}
    for _, e in ipairs(EKLER) do if #H - #e >= 6 and k:sub(-#e) == e then boy[#boy + 1] = #H - #e end end
    for _, n in ipairs(boy) do
        if not gor[n] then
            gor[n] = true
            for _, t in ipairs(TUR) do
                local e = t[1]
                local kok = n - #e
                if kok >= 4 and k:sub(kok + 1, n) == e and (not t[4] or H[kok + 1] == t[4]) then
                    local g = table.concat(H, "", 1, kok)
                    if t[4] or (g:find("[\195\196][\162\170\174\187]") and H[kok + 1] ~= "â") then
                        for _, son_ in ipairs(t[2]) do
                            local b = g .. son_
                            local hb, kb = harfler(b)
                            D.yukle(kb)
                            for _, x in ipairs(D.K[son(kb)] or {}) do
                                local v = V(x)
                                local ayni = #v == #hb
                                for i = 1, ayni and #v or 0 do if v[i] ~= hb[i] and SAPKA[hb[i]] ~= v[i] and SAPKA[v[i]] ~= hb[i] then ayni = false end end
                                if ayni then return x[1], t[3], table.concat(H, "", 1, n) end
                            end
                        end
                    end
                end
            end
        end
    end
end

local function yazi(D, L) -- L: maddeler -> pencere yazısı
    local t, aile, var = { PTF }, {}, {}
    for i, x in ipairs(L) do
        t[#t + 1] = (i > 1 and "\n\n" or "") .. KA .. x.yaz .. KB .. "   " .. x.eski .. "\n" .. x.anlam 
        for j = 1, x.not_ and x.not_[1] and #x.not_[1] or 0 do t[#t] = t[#t] .. "\n" .. KA .. x.not_[1][j] .. KB .. "  " .. x.not_[2][j] end -- Divan şiirinde / Rubailerde
        if x.aile ~= 0 and not var[x.aile] then var[x.aile] = true; aile[#aile + 1] = x end
    end
    if #aile == 1 then -- farklı köklerden birkaç kelime varsa liste uzamasın
        local gorunen = {}
        for _, x in ipairs(L) do gorunen[x.yaz] = true end
        local A = {}
        for _, a in ipairs(D.akraba(aile[1])) do if not gorunen[a[1]] then A[#A + 1] = a end end
        if #A > 0 then
            t[#t + 1] = "\n\n" .. KA .. "Aynı kökten" .. KB
            for _, a in ipairs(A) do t[#t + 1] = "\n" .. a[1] .. ":  " .. a[2] end
        end
    end
    return table.concat(t)
end

local function kelimeler(s)
    local t = {}
    for w in duzle(s):gmatch("[^%s%-/\226]+") do
        if #(harfler(w)) > 0 then t[#t + 1] = w end
    end
    return t
end
local function cevre(self, metin) -- basılan kelimenin iki yanı; arama kutusundan gelindiyse boş
    local h = self.ui and self.ui.highlight
    local s = h and h.selected_text
    if not s or not s.pos0 or not h.getSelectedWordContext or not self.ui.rolling then return "", "" end
    if type(s.text) ~= "string" or not s.text:find(metin, 1, true) then return "", "" end
    local ok, a, b = pcall(h.getSelectedWordContext, h, 3)
    if not ok then return "", "" end
    return a or "", b or ""
end
local function tamlama(D, A, S, B) -- vahdet-i [vücûd]: yanındaki kelimelerle bir tamlama mı
    for boy = math.min(4, #A + #S + #B), 2, -1 do
        for sol = math.min(#A, boy - #S), 0, -1 do
            local sag = boy - #S - sol
            if sag >= 0 and sag <= #B then
                local t = {}
                for i = #A - sol + 1, #A do t[#t + 1] = A[i] end
                for _, w in ipairs(S) do t[#t + 1] = w end
                for i = 1, sag do t[#t + 1] = B[i] end
                local w = table.concat(t)
                for _, i in ipairs(D.tamlama_mi(w) and D.ara(w) or {}) do
                    local x = D.madde(i)
                    if x and x.yaz:find("[ %-]") then return x end
                end
            end
        end
    end
end

local IZAFET = { i = true, ["ı"] = true, u = true, ["ü"] = true, yi = true, ["yı"] = true, yu = true, ["yü"] = true }
local function osmanlica(self, metin, elle)
    if #metin > 80 or metin:find("[\216-\219][\128-\191]") or metin:find("[%d@]") then return end
    local dil = self.ui and self.ui.doc_props and self.ui.doc_props.language
    local turkce = package.loaded["rm_turkce_kitap"] -- 2-dil.lua
    if turkce and self.ui and self.ui.document and turkce(self.ui.document.file) then dil = "tr" end
    if not elle and type(dil) == "string" and dil:lower():match("^en") then return end
    local S = kelimeler(metin)
    if #S == 0 or #S > KELIME_EN_COK then return end
    local D = ac()
    if not D then return end
    local ok, r = pcall(function()
        local a, b = cevre(self, metin)
        if a:find("[%.,;:!%?%)]%s*$") then a = "" end
        if b:find("^%s*[%.,;:!%?%(]") then b = "" end
        b = duzle(b):gsub("^'%a*", "") -- seçim kesme işaretinde bittiyse ek ayrı kelime sayılmasın
        local L, var = {}, {}
        local function koy(x) if x and not var[x.id] then var[x.id] = true; L[#L + 1] = x end end
        koy(tamlama(D, kelimeler(a), S, kelimeler(b)))
        local on = #S == 2 and metin:find("%-") and ON[select(2, harfler(S[1]))]
        if #L == 0 and on then
            for _, i in ipairs(D.ara(S[1] .. S[2])) do koy(D.madde(i)) end
        end
        if #L == 0 and #S == 2 and metin:find("%-") and not IZAFET[S[2]] then -- dil-sûz: sözlükte bitişik yazılı
            local boy = #select(2, harfler(S[1]))
            for _, i in ipairs(D.ara(S[1] .. S[2])) do
                local x = D.madde(i)
                if x and #select(2, harfler(x.yaz)) > boy + 1 then koy(x) end
            end
        end
        if #L == 0 and on then L[1] = { id = 0, yaz = on[1], eski = on[2], anlam = on[3], aile = 0 } end
        for _, w in ipairs(#L > 0 and not (on and L[1].id == 0) and #S == 2 and not L[1].yaz:find("[ %-]") and {} or S) do
            if not (#S > 1 and L[1] and #L == 1 and L[1].yaz:find("[ %-]") and #S == #kelimeler(L[1].yaz)) then
                local r = D.ara(w)
                for _, i in ipairs(r) do koy(D.madde(i)) end
                if #r == 0 then
                    local i, ne, gorunen = turet(w, D)
                    if i then
                        local x = D.madde(i)
                        L[#L + 1] = { id = -i, yaz = gorunen, eski = "", anlam = ne:gsub("%%s", (x.yaz:gsub("%%", "%%%%"))), aile = 0 }
                        koy(x)
                    end
                end
            end
        end
        if #L == 0 or (#L == 1 and L[1].id == 0) then return end
        if (#S == 1 or #S == 2 and IZAFET[S[2]]) and not L[1].yaz:find("[ %-]") then -- kudret-i [ilâhiyye]: tamlamanın öteki kelimesi de
            local o, e = duzle(a):match("([^%s%-]+)%-(%S+)%s+$")
            if not (e and IZAFET[e]) then
                o = nil
                e = duzle(metin):match("%-([^%s%-]+)$")
                if e and IZAFET[e] then o = b:match("^%s+([^%s%-]+)")
                else
                    local e2, son_ = b:match("^%-(%S+)%s+([^%s%-]+)")
                    if e2 and IZAFET[e2] then o = son_ end
                end
            end
            if o then
                o = kelimeler(o)[1]
                local r = o and D.ara(o) or {}
                if r[1] then koy(D.madde(r[1])) end
            end
        end
        local yabanci = L[1].id > 0 and L[1].eski == "" -- eski yazısı yok: Batı dillerinden gelen kelime (9-yabanci.txt)
        return { dict = "Osmanlıca sözlük", rm_ad = yabanci and "Yabancı kelimeler" or nil, word = L[1].yaz, definition = yazi(D, L) }
    end)
    D.db:close()
    if not ok then error(r) end
    return r
end
local function elle_goster(self, metin) -- sözlük elle seçildi: önce her zamanki gibi, olmazsa geniş arama
    local r = osmanlica(self, metin, true)
    if r then return r end
    genis = true
    local ok, x = pcall(osmanlica, self, metin, true)
    genis = false
    if not ok then error(x) end
    return x
end
local function bilir(w) -- 2-tek-dokunus.lua: tek dokunuşta açılacak eski kelime mi
    local S = kelimeler(w)
    if #w > 60 or w:find("%d") or #S == 0 or #S > KELIME_EN_COK then return false end
    local D = ac()
    if not D then return false end
    local ok, r = pcall(function()
        for _, k in ipairs(S) do
            local i = D.ara(k)[1]
            if not i then
                if turet(k, D) then return true end
            elseif not D.gunluk(i) then return true end
        end
        return false
    end)
    D.db:close()
    if not ok then error(r) end
    return r
end
package.loaded["rm_osmanlica"] = { goster = osmanlica, elle = elle_goster, bilir = bilir, bul = bul, turet = turet }

local startSdcv = ReaderDictionary.startSdcv
function ReaderDictionary:startSdcv(word, ...)
    local R = startSdcv(self, word, ...)
    if type(word) ~= "string" or type(R) ~= "table" or R.lookup_cancelled or package.loaded["rm_yalniz_ingilizce"] then return R end
    local ok, r = pcall(osmanlica, self, word, R[1] ~= nil and R[1].no_result == true) -- öteki sözlüklerde yoksa kitabın diline bakılmaz
    if not ok then logger.warn("osmanlıca:", r); return R end
    if not r then return R end
    if not R[1] or R[1].no_result then return { r } end
    table.insert(R, 1, r)
    return R
end
