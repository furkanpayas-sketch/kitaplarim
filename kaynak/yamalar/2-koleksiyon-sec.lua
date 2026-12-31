-- Kitabı koleksiyona koyma penceresi: dokununca tik gelir ya da kalkar, hemen kaydedilir. Açıldığı yerler: okurken "···" menüsü,
-- kitap sayfası, kitaba basılı tutunca çıkan menü. Kapatmak için bu dosyayı silin (KOReader'ın kendi listesi geri gelir).
local BOY = 46 -- satır
local FileManagerCollection = require("apps/filemanager/filemanagercollection")
local ReadCollection = require("readcollection")
local Screen = require("device").screen
local UIManager = require("ui/uimanager")
local logger = require("logger")

local function asil_yol(yol) -- hafif kopya okunuyorsa koleksiyona asıl kitap girer
    for asil, hafif in pairs(package.loaded["hafif_harita"] or {}) do if hafif == yol then return asil end end
    return yol
end
local function gorunen(ad) return ad == ReadCollection.default_collection_name and "Favoriler" or (ad:gsub("^%d+%.%s*", "")) end

local function ac(ui, yol, bitince)
    local P = package.loaded["rm_pencere"]
    yol = asil_yol(yol)
    local icinde, liste = ReadCollection:getCollectionsWithFile(yol), {}
    for ad in pairs(ReadCollection.coll) do liste[#liste + 1] = ad end
    table.sort(liste, function(a, b) -- kitabın zaten bulunduğu koleksiyonlar başta
        if (icinde[a] ~= nil) ~= (icinde[b] ~= nil) then return icinde[a] ~= nil end
        return (ReadCollection.coll_settings[a].order or 0) < (ReadCollection.coll_settings[b].order or 0)
    end)
    local en, sayfa = P.en(), 1
    local bir = math.max(3, math.min(9, math.floor((Screen:getHeight() * 0.82 - P.px(150)) / P.px(BOY))))
    local p = P.pencere{ ui = ui, name = "rm_koleksiyon_sec" }
    local kapat = p.kapat
    function p:kapat()
        local ilk = not self.kapandi
        kapat(self)
        if ilk and bitince then bitince() end
    end
    local function degistir(ad)
        if icinde[ad] then icinde[ad] = nil else icinde[ad] = true end
        ReadCollection:addRemoveItemMultiple(yol, icinde)
        ReadCollection:write({ [ad] = true })
        if ui.collections and ui.collections.updated_collections then ui.collections.updated_collections[ad] = true end
    end
    local kur
    local function goster() kur(); UIManager:setDirty(p, "ui", p.dimen) end
    local function yeni()
        package.loaded["rm_koleksiyon_ad"](nil, function(ad)
            table.insert(liste, 1, ad)
            sayfa = 1
            degistir(ad)
            goster()
        end)
    end
    kur = function()
        local A = package.loaded["rm_aciliyor"]
        local l = { P.baslik("Hangi koleksiyona?", A and A.ad_yazar(yol) or nil, en), P.bosluk(6) }
        l[#l + 1] = P.liste{ width = en, say = #liste, bir = bir, boy = BOY, sayfa = sayfa, degisti = function(n) sayfa = n end,
            satir = function(i, gen, son)
                local ad = liste[i]
                return P.satir{ text = gorunen(ad), width = gen, height = P.px(BOY), son = son, isaretli = true,
                    secili = function() return icinde[ad] ~= nil end, callback = function() degistir(ad); p:yenile() end }
            end }
        l[#l + 1] = P.bosluk(10)
        l[#l + 1] = P.dugmeler({ { text = "Yeni koleksiyon", callback = yeni }, { text = "Tamam", secili = function() return true end, callback = function() p:kapat() end } }, en, { height = P.px(50) })
        p:kur(l)
    end
    kur()
    p:ac()
end
local function guvenli(ui, yol, bitince)
    local ok, hata = pcall(ac, ui, yol, bitince)
    if not ok then logger.warn("koleksiyon seçme:", hata) end
    return ok
end
package.loaded["rm_koleksiyon_sec"] = guvenli -- 2-okuma-cubugu.lua

local eski = FileManagerCollection.genAddToCollectionButton
function FileManagerCollection:genAddToCollectionButton(dosya, once, sonra, kapali)
    local d = eski(self, dosya, once, sonra, kapali)
    if type(dosya) ~= "string" then return d end -- çok kitap seçiliyse KOReader'ın listesi
    local asil = d.callback
    d.callback = function()
        if not package.loaded["rm_pencere"] then return asil() end
        if once then once() end
        if not guvenli(self.ui, dosya, sonra) then
            once = nil
            eski(self, dosya, nil, sonra, kapali).callback()
        end
    end
    return d
end

-- Koleksiyonun içindeki "···" penceresinde, "Koleksiyonlar"ın yanında: Adını değiştir
local ButtonDialog = require("ui/widget/buttondialog")
local function ad_degistir(C, eski_ad)
    package.loaded["rm_koleksiyon_ad"](eski_ad, function(ad) -- 2-koleksiyon-duzen.lua
        if C.updated_collections then C.updated_collections[eski_ad] = nil; C.updated_collections[ad] = true end
        if C.booklist_menu then C.booklist_menu.close_callback() end
        C:onShowColl(ad)
    end)
end
local showCollDialog = FileManagerCollection.showCollDialog
function FileManagerCollection:showCollDialog(...)
    local ad = self.booklist_menu and self.booklist_menu.path
    if not ad or ad == ReadCollection.default_collection_name then return showCollDialog(self, ...) end -- Favoriler'in adı değişmez
    local yeni = rawget(ButtonDialog, "new")
    local asil = ButtonDialog.new
    ButtonDialog.new = function(sinif, o)
        ButtonDialog.new = yeni
        local ilk = o and o.buttons and o.buttons[1]
        if ilk and #ilk == 1 then
            local d
            ilk[2] = { text = "Adını değiştir", callback = function()
                UIManager:close(d)
                local ok, hata = pcall(ad_degistir, self, ad)
                if not ok then logger.warn("koleksiyon adı:", hata) end
            end }
            d = asil(sinif, o)
            return d
        end
        return asil(sinif, o)
    end
    local t = table.pack(pcall(showCollDialog, self, ...))
    ButtonDialog.new = yeni
    if not t[1] then error(t[2], 0) end
    return table.unpack(t, 2, t.n)
end
