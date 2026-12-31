-- Kur'an ya da tefsir okurken bir kelimeyi veya ayeti seçince "Tefsir" düğmesi: aynı ayeti öteki tefsirlerde açar.
-- Dizin: .adds/arama/ayetler.sqlite (yükleyici/ayetler.py üretir). Kapatmak için bu dosyayı silin.
local DIZIN = "/mnt/onboard/.adds/arama/ayetler.sqlite"

local ButtonDialog = require("ui/widget/buttondialog")
local InfoMessage = require("ui/widget/infomessage")
local ReaderUI = require("apps/reader/readerui")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local gelinen -- tefsire geçmeden önceki kitap: {yol, ad}

local function sorgula(sql, ...)
    local db = require("lua-ljsqlite3/init").open(DIZIN, "ro")
    local deger = { ... }
    local ok, t = pcall(function()
        local st, t = db:prepare(sql), {}
        if #deger > 0 then st:bind(unpack(deger)) end
        local sutun = st:_ncol() -- #r güvenilmez: boş (NULL) alan satırı kısa gösterir
        local r = st:step()
        while r do
            local s = {}
            for i = 1, sutun do s[i] = type(r[i]) == "cdata" and tonumber(r[i]) or r[i] end
            t[#t + 1] = s
            r = st:step()
        end
        st:close()
        return t
    end)
    db:close()
    if not ok then error(t) end
    return t
end

local function xp(yer)
    local n, yol = yer:match("^(%d+)/?(.*)$")
    return "/body/DocFragment[" .. n .. "]/body" .. (yol ~= "" and "/" .. yol or "")
end

-- açık kitap dizinde mi: {id, ad}
local function kitap(ui)
    if ui._rm_ayet_kitabi == nil then
        ui._rm_ayet_kitabi = false
        if ui.rolling and lfs.attributes(DIZIN, "mode") == "file" then
            local r = sorgula("SELECT id, coalesce(kisa, ad) FROM kitap WHERE acilan = ?;", ui.document.file)[1]
            if r then ui._rm_ayet_kitabi = { id = r[1], ad = r[2] } end
        end
    end
    return ui._rm_ayet_kitabi
end

-- seçimin bulunduğu ayet: sure, ayet
local function ayet_bul(ui, k, secim)
    local doc, parca = ui.document, tonumber(secim:match("DocFragment%[(%d+)%]"))
    if not parca then return end
    local L = sorgula("SELECT yer, sure, ayet FROM isaret WHERE kitap = ? AND parca = ? ORDER BY no, sure, ayet;", k.id, parca)
    local S = {} -- aynı paragrafta başlayan ayetler bir arada
    for _, r in ipairs(L) do
        if #S == 0 or S[#S].yer ~= r[1] then S[#S + 1] = { yer = r[1] } end
        S[#S][#S[#S] + 1] = r
    end
    local a, b = 0, #S -- seçimden önceki son işaret
    while a < b do
        local o = math.ceil((a + b) / 2)
        local p = xp(S[o].yer)
        local s = doc:compareXPointers(p, secim)
        if s and s >= 0 or secim:sub(1, #p) == p and secim:sub(#p + 1, #p + 1):find("^[/.]") then a = o else b = o - 1 end
    end
    if a == 0 then
        local r = sorgula("SELECT sure, ayet FROM isaret WHERE kitap = ? AND parca < ? ORDER BY parca DESC, no DESC, ayet LIMIT 1;", k.id, parca)[1]
        if r then return r[1], r[2] end
        return
    end
    local g, sira = S[a], 1
    if #g > 1 then
        local p = xp(g.yer)
        if secim:sub(1, #p) == p and secim:sub(#p + 1, #p + 1):find("^[/.]") then -- paragrafın içinde: önce kaç ayet bitmiş
            local yazi = doc:getTextFromXPointers(p, secim) or ""
            local _, n = yazi:gsub("﴿", "")
            sira = math.min(#g, n + 1)
        end
    end
    return g[sira][2], g[sira][3]
end

package.loaded["rm_ayet"] = { dizin = DIZIN, sorgula = sorgula, kitap = kitap, bul = ayet_bul } -- 2-sure-takip.lua

local function secim_yeri(ui)
    local s = ui.highlight and ui.highlight.selected_text
    return s and type(s.pos0) == "string" and s.pos0 or nil
end

-- bir âyetin penceresi. o (2-kok.lua): ek = en üstteki düğme, once = başka ekrana geçmeden önce yapılacak iş; o varken açık kitap da listededir
local function pencere(ui, k, sure, ayet, o)
    local once = o and o.once or function() end
    local ad = sorgula("SELECT ad FROM sure WHERE no = ?;", sure)[1][1]
    local d
    local dugmeler, satir = { o and o.ek and { { text = o.ek.text, callback = function() UIManager:close(d); o.ek.callback() end } } or nil }, {}
    for _, t in ipairs(sorgula("SELECT id, kisa, acilan, yol, satir FROM kitap WHERE sira IS NOT NULL ORDER BY sira;")) do
        if (o or t[1] ~= k.id) and (lfs.attributes(t[3], "mode") == "file" or lfs.attributes(t[4], "mode") == "file") then
            local y = sorgula("SELECT yer, no, ayet FROM isaret WHERE kitap = ? AND sure = ? AND ayet <= ? ORDER BY ayet DESC, no LIMIT 1;", t[1], sure, ayet)[1]
            if y then
                satir[#satir + 1] = {
                    text = t[2] .. (y[3] ~= ayet and " (" .. y[3] .. ". âyet)" or ""),
                    callback = function()
                        UIManager:close(d)
                        if ui and k then gelinen = gelinen or { yol = ui.document.file, ad = k.ad } end
                        once()
                        package.loaded["rm_yere_ac"]({ yol = t[4], acilan = t[3], yer = y[1], oran = math.min(1, y[2] / t[5]) })
                    end,
                }
                if #satir == 2 then dugmeler[#dugmeler + 1] = satir; satir = {} end
            end
        end
    end
    if #satir > 0 then dugmeler[#dugmeler + 1] = satir end
    local hepsi = package.loaded["rm_tefsir_hepsi"] -- 2-tefsir-hepsi.lua
    if hepsi and hepsi.var() then
        table.insert(dugmeler, o and o.ek and 2 or 1, { { text = "Hepsini alt alta oku", callback = function()
            UIManager:close(d)
            hepsi.ac(sure, ayet, function(t, yer, no)
                if ui and k then gelinen = gelinen or { yol = ui.document.file, ad = k.ad } end
                once()
                package.loaded["rm_yere_ac"]({ yol = t.yol, acilan = t.acilan, yer = yer, oran = math.min(1, no / t.satir) })
            end)
        end } })
    end
    if ui and gelinen and gelinen.yol == ui.document.file then gelinen = nil end
    if ui and not o and gelinen and lfs.attributes(gelinen.yol, "mode") == "file" then
        local g = gelinen
        dugmeler[#dugmeler + 1] = { { text = "‹ Geri dön: " .. g.ad, callback = function()
            UIManager:close(d)
            gelinen = nil
            ui:switchDocument(g.yol)
        end } }
    end
    local takip = package.loaded["rm_sure_takip"]
    if takip then
        dugmeler[#dugmeler + 1] = { { text = "Bu surede nerede kaldım?", callback = function() UIManager:close(d); once(); takip.sure_ac(sure) end } }
    end
    local notlar = package.loaded["rm_tefsir_notlari"]
    if notlar then
        local n = notlar.say(sure)
        dugmeler[#dugmeler + 1] = {
            { text = n > 0 and "Notlarım (" .. n .. ")" or "Notlarım", callback = function() UIManager:close(d); once(); notlar.sure_ac(sure) end },
            { text = "Not yaz", callback = function() UIManager:close(d); notlar.yaz(sure, ayet) end },
        }
    end
    dugmeler[#dugmeler + 1] = { { text = "Kapat", id = "close", callback = function() UIManager:close(d) end } }
    d = ButtonDialog:new{ title = ad .. " Sûresi, " .. ayet .. ". âyet", title_align = "center", buttons = dugmeler }
    UIManager:show(d)
end
package.loaded["rm_ayet"].pencere = function(ui, sure, ayet, o) pencere(ui, ui and kitap(ui) or nil, sure, ayet, o) end -- 2-kok.lua

local function tefsir_sec(ui, secim)
    local k = kitap(ui)
    if not k or not secim then return end
    local sure, ayet = ayet_bul(ui, k, secim)
    if not sure then UIManager:show(InfoMessage:new{ text = "Bu yerin hangi ayete ait olduğu bulunamadı." }); return end
    pencere(ui, k, sure, ayet)
end
local function guvenli(ui, secim)
    local ok, hata = pcall(tefsir_sec, ui, secim)
    if not ok then
        logger.warn("tefsir:", hata)
        UIManager:show(InfoMessage:new{ text = "Tefsir açılamadı:\n" .. tostring(hata) })
    end
end
local function var(ui)
    local ok, k = pcall(kitap, ui)
    return ok and k and secim_yeri(ui) ~= nil and type(package.loaded["rm_yere_ac"]) == "function"
end

local init = ReaderUI.init
function ReaderUI:init(...)
    local sonuc = init(self, ...)
    local ok, hata = pcall(function()
        self.highlight:addToHighlightDialog("00_rm_tefsir", function(h)
            return {
                text = "Tefsir",
                show_in_highlight_dialog_func = function() return var(self) end,
                callback = function()
                    local yer = secim_yeri(self)
                    h:onClose()
                    guvenli(self, yer)
                end,
            }
        end)
        self.dictionary:addToDictButtons({
            id = "rm_tefsir", text = "Tefsir", conditional = true, row_group = "rm",
            show_func = function() return var(self) end,
            callback = function(pencere)
                local yer = secim_yeri(self)
                pencere:onClose()
                guvenli(self, yer)
            end,
        })
    end)
    if not ok then logger.warn("tefsir düğmesi kurulamadı:", hata) end
    return sonuc
end
