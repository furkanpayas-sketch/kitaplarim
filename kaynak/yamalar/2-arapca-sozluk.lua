-- Arapça sözlük araması: bir kelime, ayet ya da cümle seçilince her kelimeyi ayrı arar.
-- Bulunmayan kelimeyi harekesiz ve ön eksiz (ve-, fe-, bi-, ke-, li-, el-) yeniden dener. Kapatmak için bu dosyayı silin.
local logger = require("logger")
local ReaderDictionary = require("apps/reader/modules/readerdictionary")
local EN_COK = 60 -- bir seferde aranacak en çok kelime

local function harfler(s) -- UTF-8 karakterlerine böl: {karakter, kod}
    local t = {}
    for c in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local a, b, d = c:byte(1, 3)
        local k = a
        if #c == 2 then k = (a - 192) * 64 + b - 128
        elseif #c == 3 then k = (a - 224) * 4096 + (b - 128) * 64 + d - 128
        elseif #c == 4 then k = 0x10000 end
        t[#t + 1] = { c, k }
    end
    return t
end
local function harf(k) return (k >= 0x620 and k <= 0x64A and k ~= 0x640) or (k >= 0x671 and k <= 0x6D3) end
local function isaret(k) return (k >= 0x610 and k <= 0x61A) or k == 0x640 or (k >= 0x64B and k <= 0x65F) or k == 0x670 or (k >= 0x6D6 and k <= 0x6ED) end
local function durak(k) return (k >= 0x6D6 and k <= 0x6DE) or k == 0x6E9 end

local function kelimeler(s)
    local t, k, var = {}, {}, false
    local function bitir()
        if var then t[#t + 1] = table.concat(k) end
        k, var = {}, false
    end
    for _, x in ipairs(harfler(s)) do
        if harf(x[2]) then k[#k + 1] = x[1]; var = true
        elseif isaret(x[2]) then k[#k + 1] = x[1]
        elseif x[2] ~= 0x200C and x[2] ~= 0x200D and x[2] ~= 0x200E and x[2] ~= 0x200F then bitir() end
    end
    bitir()
    return t
end

local DUZ = { [0x623] = "ا", [0x625] = "ا", [0x622] = "ا", [0x671] = "ا", [0x649] = "ي", [0x6CC] = "ي", [0x6A9] = "ك" }
local function yalin(w, ust)
    local t = {}
    for _, x in ipairs(harfler(w)) do
        if x[2] == 0x670 then t[#t + 1] = ust
        elseif not isaret(x[2]) then t[#t + 1] = DUZ[x[2]] or x[1] end
    end
    return table.concat(t)
end
local function duraksiz(w)
    local t = {}
    for _, x in ipairs(harfler(w)) do if not durak(x[2]) then t[#t + 1] = x[1] end end
    return table.concat(t)
end

local EKLER = { "وال", "فال", "بال", "كال", "ولل", "لل", "ال", "و", "ف", "ب", "ك", "ل", "س" }
local function adaylar(w)
    local t, var = {}, { [w] = true }
    local function koy(x) if x ~= "" and not var[x] then var[x] = true; t[#t + 1] = x end end
    koy(duraksiz(w)); koy(yalin(w, "")); koy(yalin(w, "ا"))
    local y = yalin(w, "")
    for _, e in ipairs(EKLER) do
        if y:sub(1, #e) == e and #y - #e >= 6 then koy(y:sub(#e + 1)) end
    end
    return t
end

-- Maddenin kısa anlamı: ilk üç numaralı anlam ya da ilk anlam satırı
local function ozet(d)
    local t, tek, i = {}, nil, 0
    for s in (d:gsub("^%s+", "") .. "\n"):gmatch("(.-)\n") do -- madde boş satırla başlayabilir: ilk dolu satır kelimenin kendisidir
        i = i + 1
        if i > 1 then
            local no, a = s:match("^(%d+)%. (.+)$")
            if no and tonumber(no) == #t + 1 and #t < 3 then t[#t + 1] = (a:gsub(" — %d+ kez.*$", ""))
            elseif not tek and s ~= "" and not s:match("^%d+ kez") then tek = (s:gsub(" — %d+ kez.*$", "")) end
        end
    end
    if #t > 0 then return table.concat(t, " / ") end
    return tek or ""
end

-- Okunaklı görünüm: başlıklar kalın, bölümler arası boşluk, örnek ayetler alt alta.
-- \u{FFF1}-\u{FFF3}: KOReader'ın düz yazıda kalın işaretleri.
local PTF, KA, KB = "\239\191\177", "\239\191\178", "\239\191\179"
local function kalin(s) return KA .. s .. KB end
local BOLUM = { "Mealdeki öteki karşılıkları", "Eskilerin saydığı", "Kökün gizli yüzü", "Düşün:", "Kök:" }
local function bicimle(d)
    if d:sub(1, #PTF) == PTF then return d end
    local t, i, eskiler = {}, 0, false
    for s in (d:gsub("\n+$", "") .. "\n"):gmatch("(.-)\n") do
        i = i + 1
        local bas
        for _, b in ipairs(BOLUM) do if s:sub(1, #b) == b then bas = b end end
        local no, ad, kez = s:match("^(%d+%. )(.-)( — %d+ kez.*)$")
        if i == 1 then
            t[#t + 1] = kalin(s)
        elseif bas then
            t[#t + 1] = ""
            if bas:sub(-1) == ":" then t[#t + 1] = kalin(bas) .. s:sub(#bas + 1) else t[#t + 1] = kalin(s) end
        elseif no then
            t[#t + 1] = ""
            t[#t + 1] = kalin(no .. ad) .. kez
        elseif i == 2 or (i == 3 and t[#t]:match("^%d+ kez")) then
            local a, k = s:match("^(.-)( — %d+ kez.*)$")
            t[#t + 1] = s:match("^%d+ kez") and s or a and kalin(a) .. k or s:sub(1, 4) ~= "KÖK" and kalin(s) or s
        elseif eskiler and s:match("^1%) ") then
            t[#t + 1] = (s:gsub("; (%d+%) )", "\n%1"))
        elseif s:match("^[^\216-\219]- %d+:%d+ [\216-\219]") then -- örnek ayetler
            t[#t + 1] = "– " .. s:gsub("; (%S[^;\216-\219]- %d+:%d+ )", "\n– %1"):gsub(" · ayrıca ", "\n   ayrıca ")
        else
            t[#t + 1] = s
        end
        eskiler = bas == "Eskilerin saydığı"
    end
    return PTF .. table.concat(t, "\n")
end

-- her kelimenin ham sonuçları; bulunmayanlar için ikinci deneme
local function ham(self, L, sozlukler)
    local iptal, R = self:rawSdcv(L, sozlukler, false, self.lookup_progress_msg or false)
    if iptal or not R then return nil end
    local A, sahip = {}, {}
    for i, w in ipairs(L) do
        if not R[i] or #R[i] == 0 then
            for _, a in ipairs(adaylar(w)) do A[#A + 1] = a; sahip[#sahip + 1] = i end
        end
    end
    if #A > 0 then
        local iptal2, R2 = self:rawSdcv(A, sozlukler, false, self.lookup_progress_msg or false)
        if not iptal2 and R2 then
            for j, i in ipairs(sahip) do
                if (not R[i] or #R[i] == 0) and R2[j] and #R2[j] > 0 then R[i] = R2[j] end
            end
        end
    end
    return R
end
package.loaded["rm_sozluk_ozeti"], package.loaded["rm_kelime_bol"], package.loaded["rm_sozluk_ham"] = ozet, kelimeler, ham -- 2-kelimelerim.lua
package.loaded["rm_kelime_yalin"] = yalin

local function arapca_ara(self, metin, sozlukler)
    local L = kelimeler(metin)
    if #L == 0 then return nil end
    local kesildi = #L > EN_COK
    while #L > EN_COK do table.remove(L) end
    local R = ham(self, L, sozlukler)
    if not R then return nil end
    local kayit = package.loaded["rm_kelime_kaydi"]
    if kayit then
        local ok, hata = pcall(kayit, self, L, R)
        if not ok then logger.warn("kelimelerim, kayıt:", hata) end
    end
    local sonuc, gorulen, satir = {}, {}, {}
    for i, w in ipairs(L) do
        local bas = {}
        for _, r in ipairs(R[i] or {}) do
            local d = r.definition or ""
            if #bas < 2 and not d:match("\nKÖK") then
                bas[#bas + 1] = (d:match("^%s*([^\n]+)") or r.word) .. ": " .. ozet(d)
            end
            local h = (r.dict or "") .. (r.word or "") .. d
            if not gorulen[h] then gorulen[h] = true; sonuc[#sonuc + 1] = r end
        end
        satir[#satir + 1] = kalin("• " .. w) .. "\n   " .. (#bas > 0 and table.concat(bas, "\n   ") or "—")
    end
    if #sonuc == 0 then return nil end
    if #L > 1 then
        if kesildi then satir[#satir + 1] = "(ilk " .. EN_COK .. " kelime)" end
        table.insert(sonuc, 1, { dict = "Kelime kelime", word = metin, definition = PTF .. table.concat(satir, "\n") })
    end
    for _, r in ipairs(sonuc) do
        if not r.is_html and (r.word or ""):find("[\216-\219]") and r.dict ~= "Kelime kelime" and r.definition then
            local ok, d = pcall(bicimle, r.definition)
            if ok then r.definition = d else logger.warn("arapça sözlük, biçim:", d) end
        end
    end
    return sonuc
end

local startSdcv = ReaderDictionary.startSdcv
function ReaderDictionary:startSdcv(word, dict_names, fuzzy_search)
    if type(word) == "string" and word:find("[\216-\219][\128-\191]") then
        local ok, r = pcall(arapca_ara, self, word, dict_names)
        if ok and r then return r end
        if not ok then logger.warn("arapça sözlük yaması:", r) end
        fuzzy_search = false -- Arapçada benzer arama anlamsız sonuç veriyor
    end
    return startSdcv(self, word, dict_names, fuzzy_search)
end
