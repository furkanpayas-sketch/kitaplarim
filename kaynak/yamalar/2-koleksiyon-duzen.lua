-- Koleksiyon ekranındaki "···": Yeni koleksiyon ve koleksiyonların listesi. Bir koleksiyona dokununca (ya da ekranda adına, kapaklarına
-- basılı tutunca): adını değiştir, yukarı/aşağı taşı, sil. Her şey hemen kaydedilir; silinen koleksiyonun kitapları kartta kalır.
-- Kapatmak için bu dosyayı silin (KOReader'ın kendi düzenleme listesi geri gelir).
local BOY = 48 -- satır
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local ReadCollection = require("readcollection")
local Screen = require("device").screen
local UIManager = require("ui/uimanager")
local logger = require("logger")

local function gorunen(ad) return ad == ReadCollection.default_collection_name and "Favoriler" or ad end
local function sirali()
    local t = {}
    for ad in pairs(ReadCollection.coll) do t[#t + 1] = ad end
    local A = ReadCollection.coll_settings
    table.sort(t, function(a, b)
        local x, y = A[a] and A[a].order or 0, A[b] and A[b].order or 0
        if x ~= y then return x < y end
        return a < b
    end)
    return t
end
local function say(ad) local n = 0; for _ in pairs(ReadCollection.coll[ad] or {}) do n = n + 1 end return n end

-- ad penceresi: eski nil ise yeni koleksiyon. bitince(ad): kaydedildikten sonra
local function ad_sor(eski, bitince)
    local d
    d = InputDialog:new{ title = eski and "Koleksiyonun adı" or "Yeni koleksiyon", input = eski or "", input_hint = eski or "Koleksiyonun adı", buttons = { {
        { text = "Vazgeç", id = "close", callback = function() UIManager:close(d) end },
        { text = eski and "Kaydet" or "Oluştur", is_enter_default = true, callback = function()
            local ad = (d:getInputText() or ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
            if ad == "" then return end
            if ad ~= eski and (ReadCollection.coll[ad] or ad == "Favoriler") then
                return UIManager:show(InfoMessage:new{ text = "Bu adda bir koleksiyon zaten var." })
            end
            UIManager:close(d)
            if ad == eski then return end
            if eski then ReadCollection:renameCollection(eski, ad) else ReadCollection:addCollection(ad) end
            ReadCollection:write({ [ad] = true })
            bitince(ad)
        end },
    } } }
    UIManager:show(d)
    d:onShowKeyboard()
end
package.loaded["rm_koleksiyon_ad"] = ad_sor -- 2-koleksiyon-sec.lua

local function guvenli(ne, f, ...)
    local ok, hata = pcall(f, ...)
    if not ok then logger.warn("koleksiyon düzenleme,", ne, hata) end
    return ok
end
-- arkadaki ekran: goster verilirse o koleksiyonun olduğu sayfaya gider
local function yenile(v, ad)
    if v.kapandi then return end
    v:oku()
    for i, c in ipairs(v.liste) do if c.ad == ad then v.sayfa = math.ceil(i / v:kac_satir()) end end
    v:tazele()
end

local liste_ac
local function koleksiyon_ac(v, ad, listeden) -- tek koleksiyonun penceresi
    local P = package.loaded["rm_pencere"]
    local en, p = P.en(), P.pencere{ ui = v.coll.ui, name = "rm_koleksiyon_duzen" }
    local sabit = ad == ReadCollection.default_collection_name -- Favoriler'in adı değişmez, silinmez
    local function don(yeni) if listeden then liste_ac(v, yeni) end end
    local kur
    local function tasi(n)
        local t, yer = sirali(), nil
        for i, x in ipairs(t) do if x == ad then yer = i end end
        local h = yer and yer + n
        -- ekranda görünmeyen boş Favoriler'in üstünden atla
        while h and t[h] == ReadCollection.default_collection_name and say(t[h]) == 0 do h = h + n end
        if not h or h < 1 or h > #t then return end
        table.remove(t, yer)
        table.insert(t, h, ad)
        for i, x in ipairs(t) do ReadCollection.coll_settings[x].order = i end
        ReadCollection:write()
        yenile(v, ad)
        kur()
        UIManager:setDirty(p, "ui", p.dimen)
    end
    kur = function()
        local t, yer = sirali(), 1
        for i, x in ipairs(t) do if x == ad then yer = i end end
        local h = P.px(BOY)
        local l = { P.baslik(gorunen(ad), say(ad) .. " kitap", en, listeden and function() p:kapat(); don(ad) end or nil), P.bosluk(6) }
        if not sabit then
            l[#l + 1] = P.satir{ text = "Adını değiştir", width = en, height = h, callback = function()
                p:kapat()
                ad_sor(ad, function(yeni) yenile(v, yeni); don(yeni) end)
            end }
        end
        l[#l + 1] = P.satir{ text = "Yukarı taşı", sag = yer .. ". sırada", width = en, height = h, callback = function() tasi(-1) end }
        l[#l + 1] = P.satir{ text = "Aşağı taşı", width = en, height = h, son = sabit, callback = function() tasi(1) end }
        if not sabit then
            l[#l + 1] = P.satir{ text = "Koleksiyonu sil", sag = "kitaplar silinmez", width = en, height = h, son = true, callback = function()
                UIManager:show(ConfirmBox:new{
                    text = "“" .. ad .. "” koleksiyonu silinsin mi?\n\nİçindeki kitaplar silinmez, Kobo'da kalır.",
                    ok_text = "Sil", cancel_text = "Vazgeç",
                    ok_callback = function()
                        p:kapat()
                        ReadCollection:removeCollection(ad)
                        ReadCollection:write({})
                        yenile(v)
                        don()
                    end,
                })
            end }
        end
        p:kur(l)
    end
    kur()
    p:ac()
end

liste_ac = function(v, goster) -- bütün koleksiyonlar
    local P = package.loaded["rm_pencere"]
    local en, p = P.en(), P.pencere{ ui = v.coll.ui, name = "rm_koleksiyon_listesi" }
    local liste = sirali()
    local bir = math.max(3, math.min(9, math.floor((Screen:getHeight() * 0.82 - P.px(160)) / P.px(BOY))))
    local sayfa = 1
    for i, ad in ipairs(liste) do if ad == goster then sayfa = math.ceil(i / bir) end end
    local kur
    kur = function()
        local l = { P.baslik("Koleksiyonlar", "Düzenlemek için dokun", en), P.bosluk(6) }
        l[#l + 1] = P.liste{ width = en, say = #liste, bir = bir, boy = BOY, sayfa = sayfa,
            satir = function(i, gen, son)
                local ad = liste[i]
                return P.satir{ text = gorunen(ad), sag = tostring(say(ad)), width = gen, height = P.px(BOY), son = son, secili = ad == goster,
                    callback = function() p:kapat(); koleksiyon_ac(v, ad, true) end }
            end }
        l[#l + 1] = P.bosluk(10)
        l[#l + 1] = P.dugmeler({
            { text = "Yeni koleksiyon", callback = function() p:kapat(); ad_sor(nil, function(ad) yenile(v, ad) end) end },
            { text = "Tamam", secili = function() return true end, callback = function() p:kapat() end },
        }, en, { height = P.px(50) })
        p:kur(l)
    end
    kur()
    p:ac()
end

-- 2-koleksiyon.lua: v ekran, ad basılı tutulan koleksiyon (yoksa liste)
package.loaded["rm_koleksiyon_duzen"] = function(v, ad)
    if not package.loaded["rm_pencere"] then return false end
    if ad then return guvenli("koleksiyon", koleksiyon_ac, v, ad) end
    return guvenli("liste", liste_ac, v)
end
