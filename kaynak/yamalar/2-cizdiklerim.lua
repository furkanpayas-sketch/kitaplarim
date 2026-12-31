-- "Altını çizdiklerim": bir kitapta altını çizdiğin yerler, notların ve kıvırdığın sayfalar, bölüm bölüm. Okurken "Notlarım" da burasıdır. Dokununca not açılır:
-- mail at (2-mail.lua) ya da kitapta göster. Kıvrılan sayfa doğrudan kitapta açılır. KOReader'ın kendi listesi (arama, süzme) sağ üstteki "Diğer"de durur; birden çok kitap seçilince de o açılır.
-- Kapatmak için bu dosyayı silin.
local Blitbuffer = require("ffi/blitbuffer")
local BookList = require("ui/widget/booklist")
local Collection = require("apps/filemanager/filemanagercollection")
local Font = require("ui/font")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local function px(n) return require("device").screen:scaleBySize(n) end
local SIYAH = Blitbuffer.COLOR_BLACK
local KOYU = Blitbuffer.COLOR_GRAY_4 or SIYAH
local AY = { "Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık" }

local function duz(s) return type(s) == "string" and (s:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")) or "" end
local function tarih(z)
    local yil, ay, gun = (type(z) == "string" and z or ""):match("^(%d+)%-(%d+)%-(%d+)")
    if not ay or not AY[tonumber(ay)] then return "" end
    return tonumber(gun) .. " " .. AY[tonumber(ay)] .. (yil ~= os.date("%Y") and " " .. yil or "")
end
local function topla(ui, yol) -- kitaptaki sırasıyla: çizilenler, notlar, kıvrılan sayfalar (isaret)
    local L
    if ui.document and ui.document.file == yol then
        L = ui.annotation and ui.annotation.annotations
    elseif BookList.hasBookBeenOpened(yol) then
        L = BookList.getDocSettings(yol):readSetting("annotations")
    end
    local t = {}
    for _, a in ipairs(L or {}) do
        local yazi, notu = duz(a.text), duz(a.note)
        if a.drawer and (yazi ~= "" or notu ~= "") then
            t[#t + 1] = { a = a, yazi = yazi, notu = notu ~= "" and notu or nil, bolum = duz(a.chapter) }
        elseif not a.drawer and a.page then -- rm_yazi: sayfanın ilk sözleri (2-sayfa-isareti.lua)
            t[#t + 1] = { a = a, yazi = duz(a.rm_yazi), notu = notu ~= "" and notu or nil, bolum = duz(a.chapter), isaret = true }
        end
    end
    return t
end

local function pencereleri_kapat(ui) -- kitaba gidilirken altta sayfa, raf ya da geçmiş listesi kalmasın
    local t = {}
    for _, p in ipairs(UIManager._window_stack) do
        local ad = p.widget and p.widget.name
        if ad == "rm_kitap" or ad == "rm_cizdiklerim" then t[#t + 1] = p.widget end
    end
    for i = #t, 1, -1 do t[i]:kapat() end
    for _, ad in ipairs({ "history", "collections", "filesearcher" }) do
        for _i, l in ipairs({ "booklist_menu", "coll_list" }) do
            local m = ui[ad] and ui[ad][l]
            if m and m.close_callback then m.close_callback(true) end
        end
    end
end

-- Bir notun mail yazısı; okurken açılan pencere de kullanır (2-cizili.lua)
local function mektup(yol, m)
    local A = package.loaded["rm_aciliyor"]
    local kitap = A and A.ad_yazar(yol) or yol:match("([^/]+)$"):gsub("%.kepub%.epub$", ""):gsub("%.%w+$", "")
    local metin = (m.yazi ~= "" and "“" .. m.yazi .. "”" or "") .. (m.notu and (m.yazi ~= "" and "\n\n" or "") .. "Notum: " .. m.notu or "")
    local s = m.a.pageref or m.a.pageno
    return { konu = kitap, govde = metin .. "\n\n" .. kitap .. (m.bolum ~= "" and "\n" .. m.bolum or "") .. (s and "\nSayfa " .. s or "") .. "\n" }, metin, kitap, s
end
package.loaded["rm_not_mail"] = function(yol, a)
    local n = duz(a.note)
    return (mektup(yol, { a = a, yazi = duz(a.text), notu = n ~= "" and n or nil, bolum = duz(a.chapter) }))
end

local Sayfa
local function sinif()
    if Sayfa then return Sayfa end
    local Ekran = package.loaded["rm_ekran"] -- 2-listeler.lua
    if not Ekran then return end
    Sayfa = Ekran:extend{ name = "rm_cizdiklerim" }
    -- bir çizilen: yazı, altında notun (solunda çizgiyle), en altta sayfa ve gün
    function Sayfa:oge(m, bolum)
        local sol = px(24)
        local en, t, h = self.dimen.w - 2 * sol, {}, px(12)
        local function kutu(s, x, satir, boy, renk)
            local f = Font:getFace("cfont", boy)
            local function yap(y)
                return TextBoxWidget:new{ text = s, face = f, width = en - x, fgcolor = renk, line_height = 0.25,
                    height = y, height_adjust = y and true, height_overflow_show_ellipsis = y and true }
            end
            local w, ust = yap(), math.floor(px(boy) * 1.25) * satir + px(6)
            if w:getSize().h > ust then w:free(); w = yap(ust) end
            t[#t + 1] = { w, x, h }
            h = h + w:getSize().h + px(6)
            return w:getSize().h
        end
        local function tek(s, boy)
            local w = TextWidget:new{ text = s, face = Font:getFace("cfont", boy), padding = 0, max_width = en, fgcolor = KOYU }
            t[#t + 1] = { w, 0, h }
            h = h + w:getSize().h + px(6)
        end
        local bas = 0
        if bolum then tek(bolum, 16); bas = h end
        local s, g = m.a.pageref or m.a.pageno, tarih(m.a.datetime)
        if m.isaret and not s and self.ui.document and self.ui.document.file == self.yol then s = self.ui.bookmark:getBookmarkPageNumber(m.a) end
        if m.yazi ~= "" then kutu(m.yazi, 0, m.isaret and 2 or 5, 19, SIYAH) end
        if m.isaret and m.yazi == "" and s then kutu("Sayfa " .. s, 0, 1, 19, SIYAH); s = nil end -- resimli kitap: yazı yok
        local serit
        if m.notu then
            local y = h
            serit = { y, kutu(m.notu, px(16), 4, 18, KOYU) }
        end
        local alt = (m.isaret and "Kıvrılan sayfa  ·  " or "") .. (s and "sayfa " .. s or "") .. (s and g ~= "" and "  ·  " or "") .. g
        if alt ~= "" then tek(alt, 14) end
        h = h + px(6)
        return { h = h, birak = function() for _, p in ipairs(t) do p[1]:free() end end, ciz = function(y)
            for _, p in ipairs(t) do self:koy(p[1], sol + p[2], y + p[3]) end
            if serit then self:cizgi(sol, y + serit[1], px(4), SIYAH, serit[2]) end
            self:cizgi(sol, y + h - 1, en)
            self:yer(0, y + bas, self.dimen.w, h - bas, function() if m.isaret or not package.loaded["rm_mail"] then self:git(m) else self:oku(m) end end, function() self:oku(m) end)
        end }
    end
    function Sayfa:kur()
        self:bosalt()
        local L = topla(self.ui, self.yol)
        self.L = L
        self.baslar = self.baslar or { 1 } -- her sayfanın ilk çizileni; sayfa sayfa hesaplanır, uzun liste beklemesin
        local W, H = self.dimen.w, self.dimen.h
        local A = package.loaded["rm_aciliyor"]
        local ad = A and A.ad_yazar(self.yol) or self.yol:match("([^/]+)$")
        local isaretli = self.notlar
        for _, m in ipairs(L) do isaretli = isaretli or m.isaret end
        self:ust(isaretli and "Notlarım" or "Altını çizdiklerim", (#L > 0 and #L .. " yer  ·  " or "") .. ad)
        local d = self:yazi("Diğer ›", 0, 0, 17)
        local dp, ds = self.parca[#self.parca], d:getSize()
        dp.x, dp.y = W - px(18) - ds.w, px(42) + math.floor((px(36) - ds.h) / 2) -- başlıkla aynı hizada; pil göstergesine değmez
        self:yer(dp.x - px(16), px(36), W - dp.x + px(16), px(48), function() self:kapat(); self.ham() end)
        if #L == 0 then
            self:koy(TextBoxWidget:new{ text = "Bu kitapta henüz notun yok.\n\nOkurken bir yeri seçip altını çizince ya da sağ üst köşeye dokunup sayfayı kıvırınca burada görünür.",
                face = Font:getFace("cfont", 19), width = W - 2 * px(24), fgcolor = KOYU, line_height = 0.25 }, px(24), px(140))
            return
        end
        local dip = H - px(38)
        while self.sayfa > 1 and (self.baslar[self.sayfa] or #L + 1) > #L do self.sayfa = self.sayfa - 1 end
        local i, y = self.baslar[self.sayfa], px(118)
        local ilk = i
        while L[i] do
            local yeni = L[i].bolum ~= "" and (i == ilk or L[i].bolum ~= L[i - 1].bolum) and L[i].bolum
            local o = self:oge(L[i], yeni)
            if y + o.h > dip and i > ilk then o.birak(); break end
            o.ciz(y)
            y, i = y + o.h, i + 1
        end
        self.baslar[self.sayfa + 1] = i
        if ilk > 1 or i <= #L then
            local w = self:yazi((ilk == i - 1 and ilk or ilk .. "-" .. i - 1) .. " / " .. #L, 0, 0, 16)
            local p = self.parca[#self.parca]
            p.x, p.y = math.floor((W - w:getSize().w) / 2), H - px(31)
            self:yer(0, H - px(38), math.floor(W / 2), px(38), function() self:cevir(-1) end)
            self:yer(math.floor(W / 2), H - px(38), math.ceil(W / 2), px(38), function() self:cevir(1) end)
        end
    end
    function Sayfa:cevir(n)
        local s = self.sayfa + n
        if s < 1 or not self.baslar or (self.baslar[s] or #self.L + 1) > #self.L then return end
        self.sayfa = s
        self:tazele()
    end
    function Sayfa:oku(m)
        if m.yazi == "" and not m.notu then return self:git(m) end
        local posta, metin, kitap, s = mektup(self.yol, m)
        local function tamami() UIManager:show(require("ui/widget/textviewer"):new{ title = m.bolum ~= "" and m.bolum or "Notlarım", text = metin }) end
        local P, M = package.loaded["rm_pencere"], package.loaded["rm_mail"]
        if not P or not M then return tamami() end
        local en, p, yuz = P.en(), P.pencere{ name = "rm_not" }, Font:getFace("cfont", 19)
        local ust = math.floor(self.dimen.h * (self.dimen.w > self.dimen.h and 0.3 or 0.5))
        local w, uzun = TextBoxWidget:new{ text = metin, face = yuz, width = en, line_height = 0.25 }, false
        if w:getSize().h > ust then
            w:free(); uzun = true
            w = TextBoxWidget:new{ text = metin, face = yuz, width = en, line_height = 0.25, height = ust, height_adjust = true, height_overflow_show_ellipsis = true }
        end
        local yer = kitap .. (s and "  ·  sayfa " .. s or "")
        local function satir(ad, sag, son, f) return P.satir{ text = ad, sag = sag, width = en, height = px(48), son = son, callback = function() p:kapat(); f() end } end
        p:kur({ P.baslik(m.yazi ~= "" and not m.notu and "Altını çizdiğin" or "Not", nil, en), P.bosluk(8), w, P.bosluk(8), P.yazi(yer, 15, KOYU, en), P.bosluk(8),
            uzun and satir("Tamamını oku", nil, false, tamami) or P.bosluk(1),
            satir("Mail at", "Kendime ya da başkasına", false, function() M.at(posta) end),
            satir("Kitapta göster", nil, true, function() self:git(m) end) }):ac()
    end
    function Sayfa:git(m)
        local ui, yol = self.ui, self.yol
        pencereleri_kapat(ui)
        local function yerine(u)
            if u.link then u.link:addCurrentLocationToStack() end -- geri dönülebilsin
            u.bookmark:gotoBookmark(m.a.page, m.a.pos0)
        end
        if ui.document then
            if ui.document.file == yol then return yerine(ui) end
            local git_ = package.loaded["rm_kitaptan_git"] -- 2-kaldigim-yer.lua
            if git_ then git_(ui, { yol }) end
            ui:switchDocument(yol, nil, yerine)
        else
            ui:openFile(yol, nil, nil, nil, yerine)
        end
    end
    return Sayfa
end

package.loaded["rm_cizdiklerim"] = function(ui) -- okurken "Notlarım" (2-okuma-cubugu.lua)
    local function ham() ui:handleEvent(require("ui/event"):new("ShowBookmark")) end
    local ok, hata = pcall(function() UIManager:show(sinif():new{ ui = ui, yol = ui.document.file, ham = ham, notlar = true }, "ui") end)
    if not ok then logger.warn("notlarım:", hata); ham() end
end

local dugme = Collection.genBookmarkBrowserButton
if not dugme then logger.warn("altını çizdiklerim: düğme bulunamadı"); return end
function Collection:genBookmarkBrowserButton(kitaplar, once, ...)
    local d = dugme(self, kitaplar, nil, ...)
    local yol, ikinci
    if type(kitaplar) == "table" then yol = next(kitaplar); ikinci = yol and next(kitaplar, yol) end
    local ham = d.callback
    d.callback = function()
        if once then once() end
        if type(yol) ~= "string" or ikinci or yol:match("%.lua$") then return ham() end -- çok kitap ya da silinmiş kitabın kaydı
        local ok, hata = pcall(function()
            local S = sinif()
            if not S then error("sayfa kurulamadı") end
            UIManager:show(S:new{ ui = self.ui, yol = yol, ham = ham }, "ui")
        end)
        if not ok then logger.warn("altını çizdiklerim:", hata); ham() end
    end
    return d
end
