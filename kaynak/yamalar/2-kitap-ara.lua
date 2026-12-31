-- Ana sayfadaki büyüteç: tek "Ara" düğmesi. Önce adı ya da yazarı uyan kitaplar, altında sözcüğün geçtiği kitaplar çıkar; dokununca açılır.
-- Dizini Mac'te yükleyici/dizin.py üretir (kartta .adds/arama/kitaplar.sqlite). Kapatmak için bu dosyayı silin.
local DIZIN = "/mnt/onboard/.adds/arama/kitaplar.sqlite"
local EN_COK = 300 -- bir seferde listelenen yer sayısı

local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local Blitbuffer = require("ffi/blitbuffer")
local ConfirmBox = require("ui/widget/confirmbox")
local DocumentRegistry = require("document/documentregistry")
local Event = require("ui/event")
local FileManager = require("apps/filemanager/filemanager")
local FileSearcher = require("apps/filemanager/filemanagerfilesearcher")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local Screen = require("device").screen
local ReaderHighlight = require("apps/reader/modules/readerhighlight")
local ReaderSearch = require("apps/reader/modules/readersearch")
local ReaderUI = require("apps/reader/readerui")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local util = require("util")
local HARF_DESENI = "[%z\1-\127\194-\244][\128-\191]*"

local son = { soru = "", tam = false, yanyana = false, adlar = {} } -- son arama
local bekleyen -- açılmakta olan kitapta gidilecek yer
local harfler

local function bilgi(metin) UIManager:show(InfoMessage:new{ text = metin }) end

-- veritabanını açar, işi yapar, her durumda kapatır
local function dizinle(is)
    local db = require("lua-ljsqlite3/init").open(DIZIN, "ro")
    local ok, sonuc = pcall(function()
        if not harfler then
            local h, st = {}, db:prepare("SELECT k, v FROM harf;")
            local r = st:step()
            while r do h[r[1]] = r[2]; r = st:step() end
            st:close()
            harfler = h
        end
        return is(db)
    end)
    db:close()
    if not ok then error(sonuc, 0) end
    return sonuc
end

-- dizindeki yazımla aynı sadeleştirme; ikinci sonuç her sade baytın asıl metindeki yeri
local function sade(s, yerli)
    local t, yer, n, bas = {}, yerli and {} or nil, 0, 1
    for c in s:gmatch(HARF_DESENI) do
        local v = harfler[c] or c
        t[#t + 1] = v
        if yer then for _ = 1, #v do n = n + 1; yer[n] = bas end end
        bas = bas + #c
    end
    return table.concat(t), yer
end
local function sozcukler(soru)
    local t = {}
    for w in sade(soru):gmatch("%S+") do t[#t + 1] = (w:gsub('"', "")) end
    return t
end
local function eslesme(ws)
    local y = son.tam and "" or "*"
    if son.yanyana then return '"' .. table.concat(ws, " ") .. '"' .. y end
    local t = {}
    for i, w in ipairs(ws) do t[i] = '"' .. w .. '"' .. y end
    return table.concat(t, " ")
end

-- bulunan sözcüğün çevresini kesip kalın yazar; ikinci sonuç kitaptaki yazımıyla sözcük
local function kesit(yazi, ws)
    local s, yer = sade(yazi, true)
    s = " " .. s .. " "
    local a, b
    for _, w in ipairs(ws) do
        local x, y = s:find(" " .. w .. (son.tam and " " or ""), 1, true)
        if x and (not a or x < a) then a, b = x, son.tam and y - 1 or y end
    end
    local bas = a and yer[a] or 1                -- s bir boşluk kaydırılmış: sözcük s[a+1] = sade[a]
    local bitis = a and yer[b - 1] or 1
    while a and s:sub(b + 1, b + 1) ~= " " and b < #s - 1 do b = b + 1; bitis = yer[b - 1] end
    if not a then return yazi:sub(1, 200):gsub("[\192-\255][\128-\191]*$", ""), nil end
    local son_bayt = bitis + #(yazi:sub(bitis):match("^" .. HARF_DESENI) or "") - 1
    local on = yazi:sub(1, bas - 1)
    if #on > 60 then on = "…" .. (on:sub(-50):match("%s(.*)$") or "") end
    local ard = yazi:sub(son_bayt + 1)
    if #ard > 230 then ard = (ard:sub(1, 220):match("^(.*)%s") or "") .. "…" end
    local sozcuk = yazi:sub(bas, son_bayt)
    return TextBoxWidget.PTF_HEADER .. on .. TextBoxWidget.PTF_BOLD_START .. sozcuk .. TextBoxWidget.PTF_BOLD_END .. ard, sozcuk
end

local function kitap_adi(ad, yol)
    if ad and #ad > 2 and not ad:find("\\", 1, true) then return ad end
    ad = yol:match("([^/]+)$"):gsub("%.kepub%.epub$", ""):gsub("%.epub$", ""):gsub("_", " ")
    return ad
end

-- açık kitapta bulunan yere gider
local function git(ui, h, dosya)
    if not ui.rolling then return end
    local doc = ui.document
    if ui.link then ui.link:addCurrentLocationToStack() end
    if dosya == h.acilan then
        local n, yol = h.yer:match("^(%d+)/?(.*)$")
        local bolum = "/body/DocFragment[" .. n .. "]"
        local xp = bolum .. "/body" .. (yol ~= "" and "/" .. yol or "")
        if not doc:isXPointerInDocument(xp) then xp = bolum end
        ui:handleEvent(Event:new("GotoXPointer", xp, xp))
    else -- işaretlemeniz olduğu için asıl kopya açıldı: yaklaşık yer
        ui:handleEvent(Event:new("GotoPercent", h.oran * 100))
    end
    if not h.sozcuk then return end
    UIManager:scheduleIn(0.5, function() pcall(function() -- önce sayfa görünsün
    if ReaderUI.instance ~= ui or ui.document ~= doc then return end
    -- sözcüğün kendisi: paragraf uzunsa sonraki sayfalarda olabilir
    local simdi = doc:getCurrentPage()
    local bulunan = doc:findText(h.sozcuk, 0, 0, true, simdi, false, 200)
    for _, r in ipairs(bulunan or {}) do
        local s = doc:getPageFromXPointer(r["start"])
        if s and s >= simdi then
            if s > simdi and s - simdi <= 30 then ui:handleEvent(Event:new("GotoXPointer", r["start"], r["start"])) end
            break
        end
    end
    UIManager:setDirty(ui.dialog, "partial")
    UIManager:scheduleIn(6, function()
        if ReaderUI.instance == ui and ui.document == doc then
            pcall(function() doc:clearSelection(); UIManager:setDirty(ui.dialog, "ui") end)
        end
    end)
    end) end)
end
local function guvenli_git(ui, h, dosya)
    local ok, hata = true, nil
    if not h.yalniz then ok, hata = pcall(git, ui, h, dosya) end -- yalniz: kitap adından açıldı, gidilecek yer yok
    if not ok then logger.warn("kitap arama, yere gitme:", hata) end
    if h.arama and ui.rm_kaldigim then -- 2-kaldigim-yer.lua: "Aramaya dön" düğmesi
        ok, hata = pcall(ui.rm_kaldigim.aramadan, ui.rm_kaldigim)
        if not ok then logger.warn("kitap arama, dönüş düğmesi:", hata) end
    end
end

local showReaderCoroutine = ReaderUI.showReaderCoroutine
function ReaderUI:showReaderCoroutine(file, ...)
    local h = bekleyen
    bekleyen = nil
    if h and (file == h.yol or file == h.acilan) then
        local once = self.after_open_callback
        self.after_open_callback = function(ui)
            if once then once(ui) end
            guvenli_git(ui, h, file)
        end
    end
    return showReaderCoroutine(self, file, ...)
end

local function ac(h)
    local ui = ReaderUI.instance
    local acik = ui and ui.document and ui.document.file
    if acik and (acik == h.yol or acik == h.acilan) then return guvenli_git(ui, h, acik) end
    if lfs.attributes(h.yol, "mode") ~= "file" then 
        local A = package.loaded["rm_aciliyor"] -- 2-aciliyor.lua
        return bilgi("Bu kitap kartta bulunamadı:\n" .. (A and A.ad_yazar(h.yol) or h.yol:match("([^/]+)$") or h.yol))
    end
    bekleyen = h
    local git_ = package.loaded["rm_kitaptan_git"] -- 2-kaldigim-yer.lua: bu kitaba geri dönülebilsin
    if ui and git_ then git_(ui, { h.yol, h.acilan }) end
    if ui then ui:switchDocument(h.yol) else ReaderUI:showReader(h.yol) end
end

package.loaded["rm_yere_ac"] = ac -- 2-tefsir.lua kullanır: {yol, acilan, yer, oran}

-- Sonuç pencereleri: ana sayfadaki pencereler gibi (2-pencere.lua), liste parmakla kayar
local function sigan(boy, ust) -- bu boydaki satırdan ekrana kaç tane sığar; ust: listenin dışında kalan yükseklik
    local P = package.loaded["rm_pencere"]
    return math.max(2, math.floor((Screen:getHeight() * 0.94 - P.px(ust)) / P.px(boy)))
end
local YER_BOY = 86
-- sözcüğün geçtiği yer: üç satır yazı, sözcük kalın, sağda kitabın yüzde kaçında olduğu
local Yer = InputContainer:extend{}
function Yer:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    self.ges_events = { Bas = { GestureRange:new{ ges = "tap", range = self.dimen } } }
end
function Yer:getSize() return self.dimen end
function Yer:onBas()
    local d, f, px = self.dimen, package.loaded["rm_bas"], package.loaded["rm_pencere"].px
    local birak = f and f(d.x - px(8), d.y, d.w + px(16), d.h - 1)
    local ok, hata = pcall(self.callback)
    if not ok then logger.warn("kitap arama, yer:", hata) end
    if birak then birak() end
    return true
end
function Yer:paintTo(bb, x, y)
    local P, d = package.loaded["rm_pencere"], self.dimen
    d.x, d.y = x, y
    local b = P.yazi(self.sag, 15, Blitbuffer.COLOR_GRAY_3)
    local a = TextBoxWidget:new{ text = self.text, face = Font:getFace("cfont", 16), width = d.w - P.px(52),
        height = d.h - P.px(12), height_adjust = true, height_overflow_show_ellipsis = true }
    a:paintTo(bb, x, y + math.floor((d.h - a:getSize().h) / 2))
    b:paintTo(bb, x + d.w - b:getSize().w, y + math.floor((d.h - b:getSize().h) / 2))
    a:free(); b:free()
    if not self.son then bb:paintRect(x, y + d.h - 1, d.w, 1, Blitbuffer.COLOR_LIGHT_GRAY) end
end

local Bolum = InputContainer:extend{} -- listenin içindeki küçük başlık
function Bolum:init() self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height } end
function Bolum:getSize() return self.dimen end
function Bolum:paintTo(bb, x, y)
    local P = package.loaded["rm_pencere"]
    self.dimen.x, self.dimen.y = x, y
    local a = P.yazi(self.text, 14, Blitbuffer.COLOR_GRAY_4, self.width, true)
    a:paintTo(bb, x, y + self.height - a:getSize().h - P.px(7)); a:free()
end

local yerleri_goster
yerleri_goster = function(ui, k, ust, atla, sayfa)
    atla = atla or 0
    local ok, liste = pcall(dizinle, function(db)
        local ws, t, taban = sozcukler(son.soru), {}, k.id * 1048576
        local st = db:prepare("SELECT m.id, m.yer, m.yazi FROM ara JOIN metin m ON m.id = ara.rowid " ..
            string.format("WHERE ara MATCH ? AND ara.rowid > %d AND ara.rowid < %d ORDER BY ara.rowid LIMIT %d OFFSET %d;",
                taban, taban + 1048576, EN_COK, atla)) -- sayılar metnin içinde: FTS5 aralığı ancak tam sayıyla kullanır
        st:bind(eslesme(ws))
        local r = st:step()
        while r do
            local yazi, sozcuk = kesit(r[3], ws)
            local oran = math.min(1, (tonumber(r[1]) - taban) / k.satir)
            t[#t + 1] = { text = yazi, mandatory = "%" .. math.floor(oran * 100),
                yer = r[2], sozcuk = sozcuk, oran = oran, yol = k.yol, acilan = k.acilan }
            r = st:step()
        end
        st:close()
        return t
    end)
    if not ok then logger.warn("kitap arama:", liste); return bilgi("Arama yapılamadı:\n" .. tostring(liste)) end
    if atla + #liste < k.sayi then
        liste[#liste + 1] = { text = "Sonraki yerler…", sonraki = atla + EN_COK }
    end
    son.kitap, son.atla, son.sayfa = k, atla, sayfa or 1
    local P = package.loaded["rm_pencere"]
    local en, p = P.en(), P.pencere{ ui = ui, name = "rm_arama_yer" }
    p:kur({ P.baslik(k.ad, "“" .. son.soru .. "”  ·  " .. k.sayi .. " yer", en, function() son.kitap = nil; p:kapat() end), P.bosluk(6),
        P.liste{ width = en, say = #liste, bir = sigan(YER_BOY, 110), boy = YER_BOY, sayfa = son.sayfa, degisti = function(n) son.sayfa = n end,
            satir = function(i, gen, sonuncu)
                local x = liste[i]
                if x.sonraki then
                    return P.satir{ text = x.text, width = gen, height = P.px(YER_BOY), son = sonuncu, secili = true,
                        callback = function() p:kapat(); yerleri_goster(ui, k, ust, x.sonraki) end }
                end
                return Yer:new{ text = x.text, sag = x.mandatory, width = gen, height = P.px(YER_BOY), son = sonuncu, callback = function()
                    p:kapat()
                    if ust then ust:kapat() end
                    x.arama = true
                    ac(x)
                end }
            end } })
    p:ac()
    return p
end

-- adı, yazarı ya da dosya adı uyan kitaplar
local function adinda(ws)
    local t, A = {}, package.loaded["rm_aciliyor"]
    local function gez(d, derin)
        local ok, it, o = pcall(lfs.dir, d)
        if not ok then return end
        for f in it, o do
            if f:sub(1, 1) ~= "." and not f:find("%.sdr$") then
                local yol = d .. "/" .. f
                local tur = lfs.attributes(yol, "mode")
                if tur == "directory" then
                    if derin < 8 then gez(yol, derin + 1) end
                elseif tur == "file" and DocumentRegistry:hasProvider(yol) then
                    local ad, yazar
                    if A then ad, yazar = A.ad_yazar(yol) end
                    ad = ad and ad ~= "" and ad or kitap_adi(nil, yol)
                    yazar = type(yazar) == "string" and yazar ~= "" and yazar or nil
                    local h = " " .. sade((ad .. " " .. (yazar or "") .. " " .. f):gsub("[_%-%.%(%)]", " "))
                    local uyar = true
                    for _, w in ipairs(ws) do if not h:find(" " .. w, 1, true) then uyar = false; break end end
                    if uyar then t[#t + 1] = { ac = yol, ad = ad, text = ad .. (yazar and "  ·  " .. yazar or ""), mandatory = "Kitabı aç", bold = true } end
                end
            end
        end
    end
    gez((G_reader_settings:readSetting("home_dir") or "/mnt/onboard"):gsub("/+$", "") .. "", 0)
    table.sort(t, function(x, y) return x.ad < y.ad end)
    return t
end

local ara, sor
local function kitaplari_goster(ui)
    local t = {}
    if #son.adlar > 0 then t[1] = { bolum = "ADI UYAN KİTAPLAR" } end -- kitap adı aramanın da buradan yapıldığı belli olsun
    for _, k in ipairs(son.adlar) do t[#t + 1] = k end
    if #son.adlar > 0 and #son.sonuc > 0 then t[#t + 1] = { bolum = "İÇİNDE GEÇENLER" } end
    for _, k in ipairs(son.sonuc) do t[#t + 1] = k end
    local alt = {}
    if #son.adlar > 0 then alt[1] = "Adında geçen " .. #son.adlar .. " kitap" end
    if #son.sonuc > 0 then alt[#alt + 1] = #son.sonuc .. " kitabın içinde " .. son.toplam .. " yer" end
    local P = package.loaded["rm_pencere"]
    local en, p, BOY = P.en(), P.pencere{ ui = ui, name = "rm_arama" }, 50
    local function secenek(yazi, alan) -- aramayı daraltma: dokununca hemen yeniden arar
        return { text = yazi, secili = function() return son[alan] end, callback = function()
            p:kapat()
            son[alan] = not son[alan]
            ara(ui, son.soru)
        end }
    end
    p:kur({ P.baslik("“" .. son.soru .. "”", table.concat(alt, "  ·  "), en), P.bosluk(6),
        P.liste{ width = en, say = #t, bir = sigan(BOY, 176), boy = BOY, sayfa = son.liste_sayfa, degisti = function(n) son.liste_sayfa = n end,
            satir = function(i, gen, sonuncu)
                local k = t[i]
                if k.bolum then return Bolum:new{ text = k.bolum, width = gen, height = P.px(BOY) } end
                return P.satir{ text = k.text, sag = k.mandatory, width = gen, height = P.px(BOY), son = sonuncu, secili = k.bold, callback = function()
                    if k.ac then
                        p:kapat()
                        son.kitap = nil
                        local harita = package.loaded["hafif_harita"]
                        local h = { yol = k.ac, acilan = type(harita) == "table" and harita[k.ac] or k.ac, yalniz = true, arama = true }
                        local acik = ui.document and ui.document.file
                        if acik and (acik == h.yol or acik == h.acilan) then return guvenli_git(ui, h, acik) end
                        bekleyen = h
                        filemanagerutil.openFile(ui, k.ac)
                    else yerleri_goster(ui, k, p) end -- liste altta açık kalır
                end }
            end },
        P.bosluk(12),
        P.dugmeler({ secenek("Yalnız tam sözcük", "tam"), secenek("Sözcükler yan yana", "yanyana") }, en, { tur = "zemin" }) })
    p:ac()
    return p
end

ara = function(ui, soru)
    local bekle = InfoMessage:new{ text = "“" .. soru .. "” aranıyor…" }
    UIManager:show(bekle)
    UIManager:forceRePaint()
    local kisa
    local dizin_var = lfs.attributes(DIZIN, "mode") == "file"
    son.soru, son.kitap, son.adlar, son.liste_sayfa = soru, nil, {}, 1
    local function adlari_bul(ws)
        local ok, t = pcall(adinda, ws)
        if ok then son.adlar = t else logger.warn("kitap arama, adlar:", t) end
    end
    local function icinde(db)
        local ws, t, say = sozcukler(soru), {}, {}
        local uzun = 0
        for _, w in ipairs(ws) do uzun = math.max(uzun, #w) end
        if uzun < 2 then kisa = true; return t end
        adlari_bul(ws)
        if not db then return t end
        local st = db:prepare("SELECT rowid >> 20, count(*) FROM ara WHERE ara MATCH ? GROUP BY 1;")
        st:bind(eslesme(ws))
        local r = st:step()
        while r do say[tonumber(r[1])] = tonumber(r[2]); r = st:step() end
        st:close()
        st = db:prepare("SELECT id, yol, acilan, ad, satir FROM kitap;")
        r = st:step()
        while r do
            local id = tonumber(r[1])
            if say[id] then
                t[#t + 1] = { id = id, yol = r[2], acilan = r[3], ad = kitap_adi(r[4], r[2]), satir = tonumber(r[5]), sayi = say[id] }
            end
            r = st:step()
        end
        st:close()
        return t
    end
    local ok, liste
    if dizin_var then ok, liste = pcall(dizinle, icinde)
    else
        harfler = nil
        local asil = soru
        soru = util.stringLower(soru)
        harfler = {}
        ok, liste = pcall(icinde)
        harfler, soru = nil, asil
    end
    UIManager:close(bekle)
    if not ok then
        logger.warn("kitap arama:", liste)
        if #son.adlar == 0 then return bilgi("Arama yapılamadı:\n" .. tostring(liste)) end
        liste = {}
    end
    if kisa then return sor(ui, soru, "En az iki harf yazın.") end
    table.sort(liste, function(a, b) if a.sayi ~= b.sayi then return a.sayi > b.sayi end return a.id < b.id end)
    son.toplam = 0
    for _, k in ipairs(liste) do
        k.text, k.mandatory = k.ad, k.sayi .. " yer"
        son.toplam = son.toplam + k.sayi
    end
    son.sonuc = liste
    if #liste == 0 and #son.adlar == 0 then
        son.sonuc = nil
        UIManager:show(ConfirmBox:new{
            text = "“" .. soru .. "” bulunamadı.\n\nKitap adlarına, yazarlara ve kitapların içine bakıldı.",
            ok_text = "Yeniden ara", cancel_text = "Kapat",
            ok_callback = function() UIManager:nextTick(function() sor(ui, soru) end) end,
        })
        return
    end
    kitaplari_goster(ui)
end

local function sonuclara_don(ui) -- son aramanın sonuçları, bakılan kitap ve sayfayla
    if not son.sonuc then return sor(ui) end
    local kitap, atla, sayfa = son.kitap, son.atla, son.sayfa
    local m = kitaplari_goster(ui)
    if kitap then yerleri_goster(ui, kitap, m, atla, sayfa) end
end
package.loaded["rm_aramaya_don"] = sonuclara_don -- 2-kaldigim-yer.lua

sor = function(ui, metin, uyari)
    local d
    local function kapat() UIManager:close(d) end
    local satirlar = { {
        { text = "Vazgeç", id = "close", callback = kapat },
        { text = "Ara", is_enter_default = true, callback = function()
            local s = (d:getInputText() or ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
            if s == "" then return bilgi("Önce aranacak sözcüğü yazın.") end
            son.tam, son.yanyana = false, false
            kapat()
            ara(ui, s)
        end },
    } }
    if son.sonuc then
        satirlar[2] = { { text = "Son arama: “" .. son.soru .. "”", callback = function()
            kapat()
            sonuclara_don(ui)
        end } }
    end
    d = InputDialog:new{ title = "Kitaplarda ara", input = metin or "", input_hint = "Kitap adı, yazar ya da sözcük", description = uyari, buttons = satirlar }
    UIManager:show(d)
    d:onShowKeyboard()
    return true
end

function FileSearcher:onShowFileSearch(s) return sor(self.ui, type(s) == "string" and s or nil) end -- eski klasör penceresi hiçbir yerden açılmasın
function FileManager:onKitapAra() return sor(self) end
function ReaderUI:onKitapAra(metin) return sor(self, type(metin) == "string" and metin ~= "" and metin or nil) end

-- menüler: arama sekmesine "Bütün kitaplarda ara"
for _, sinif in ipairs({ FileSearcher, ReaderSearch }) do
    local eski = sinif.addToMainMenu
    sinif.addToMainMenu = function(self, ogeler)
        eski(self, ogeler)
        if sinif == ReaderSearch or not self.ui.document then
            ogeler.kitap_ara = { text = "Bütün kitaplarda ara", sorting_hint = "search", callback = function() sor(self.ui) end }
        end
    end
end
-- okurken seçilen yazıyı bütün kitaplarda ara
local highlight_init = ReaderHighlight.init
function ReaderHighlight:init(...)
    highlight_init(self, ...)
    self:addToHighlightDialog("11_kitap_ara", function(this)
        return { text = "Bütün kitaplarda ara", callback = function()
            local s = this.selected_text.text:gsub("%s+", " ")
            local ui = this.ui
            this:onClose()
            sor(ui, s)
        end }
    end)
end
