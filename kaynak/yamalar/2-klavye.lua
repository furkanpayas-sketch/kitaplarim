-- Klavye: Türkçe Q (ğ ü ş i ö ç yerinde), telefondaki gibi davranır. Dünya tuşu İngilizceye geçirir.
-- Yazıya basılı tutunca imleç parmakla gider, büyüteç açılır; parmak kalkınca küçük menü gelir (Seç, Tümünü seç, Yapıştır).
-- Çift dokunuş kelimeyi seçer, uçlarından çekilir. Notlarda cümle başı büyük harf, iki boşluk nokta olur. Şifrelere karışılmaz.
-- Kapatmak için bu dosyayı silin.
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputText = require("ui/widget/inputtext")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VK = require("ui/widget/virtualkeyboard")
local Widget = require("ui/widget/widget")
local logger = require("logger")
local time = require("ui/time")
local Screen = Device.screen
local SIYAH, BEYAZ = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
local ZEMIN, KOYU = Blitbuffer.COLOR_GRAY_D, Blitbuffer.COLOR_GRAY_B
local function px(n) return Screen:scaleBySize(n) end
local function simdi() return time.to_ms(time.now()) end
local function dene(ad, is, ...)
    local ok, s = pcall(is, ...)
    if ok then return s end
    logger.warn("klavye,", ad, s)
end

-- 1) Tuşlar ---------------------------------------------------------------------------------------------------------------
local BUYUT, KILIT, SIL, GEC, DUNYA = "\u{ED35}", "\u{EB8D}", "\u{E76D}", "⮠", "🌐" -- KOReader'ın simge harfleri
local function harfler(s) local L = {}; for h in s:gmatch("%S+") do L[#L + 1] = h end; return L end
-- basılı tutunca çıkan harfler: { üst, üst sağ, üst sol }
local EK = { a = { "â", "ä", "à" }, i = { "î", "ï", "í" }, u = { "û", "ú", "ù" }, o = { "ô", "ó", "ò" }, e = { "é", "ê", "è" }, n = { "ñ" }, s = { "ß" },
    A = { "Â", "Ä", "À" }, I = { "Î", "Ï", "Í" }, ["İ"] = { "Î", "Ï", "Í" }, U = { "Û", "Ú", "Ù" }, O = { "Ô", "Ó", "Ò" }, E = { "É", "Ê", "È" }, N = { "Ñ" } }
local function tus(h)
    local e = EK[h]
    return e and { h, north = e[1], northeast = e[2], northwest = e[3] } or h
end
local function duzen(ad, buyuk, kucuk, isaret, sayi)
    local satirlar = {}
    for i = 1, 3 do
        local B, K, I, N, satir = harfler(buyuk[i]), harfler(kucuk[i]), harfler(isaret[i]), harfler(sayi[i]), {}
        for j = 1, #K do satir[j] = { tus(B[j]), tus(K[j]), I[j], N[j] } end
        satirlar[i] = satir
    end
    local ust = #satirlar[1]
    local yan = (ust - #satirlar[3]) / 2
    table.insert(satirlar[3], 1, { { BUYUT, label = BUYUT }, { BUYUT, label = BUYUT }, { BUYUT, label = "123" }, { BUYUT, label = "#+=" }, width = yan })
    table.insert(satirlar[3], { label = SIL, width = yan })
    local a, b = { "abc", label = "ABC" }, { "123", label = "123" }
    satirlar[4] = { { b, b, a, a, width = 1.5 }, { label = DUNYA }, { ";", ",", ",", "," }, { label = ad, " ", " ", " ", " ", width = ust - 6.5 }, { ":", ".", ".", "." }, { label = GEC, "\n", "\n", "\n", "\n", width = 2 } }
    return { min_layer = 1, max_layer = 4, shiftmode_keys = { [BUYUT] = true }, symbolmode_keys = { ["123"] = true, ["ABC"] = true }, utf8mode_keys = { [DUNYA] = true }, keys = satirlar }
end
package.loaded["ui/data/keyboardlayouts/tr_keyboard"] = duzen("Türkçe",
    { "Q W E R T Y U I O P Ğ Ü", "A S D F G H J K L Ş İ", "Z X C V B N M Ö Ç" },
    { "q w e r t y u ı o p ğ ü", "a s d f g h j k l ş i", "z x c v b n m ö ç" },
    { "[ ] { } # % ^ * + = _ \\", "| ~ < > $ € £ • ° ` §", "« » “ ” ‘ ’ — × ÷" },
    { "1 2 3 4 5 6 7 8 9 0 - /", ": ; ( ) ₺ & @ \" ' + =", "? ! ’ … – * % # _" })
package.loaded["ui/data/keyboardlayouts/en_keyboard"] = duzen("English",
    { "Q W E R T Y U I O P", "A S D F G H J K L", "Z X C V B N M" },
    { "q w e r t y u i o p", "a s d f g h j k l", "z x c v b n m" },
    { "[ ] { } # % ^ * + =", "_ \\ | ~ < > $ € £", "` • ° « » — ×" },
    { "1 2 3 4 5 6 7 8 9 0", "- / : ; ( ) $ & @", "? ! ' \" … * %" })
if not G_reader_settings:readSetting("rm_klavye") then -- bir kez: Türkçe seçilir; sonra kullanıcının seçtiği kalır
    G_reader_settings:saveSetting("rm_klavye", 1)
    G_reader_settings:saveSetting("keyboard_layout", "tr")
    G_reader_settings:saveSetting("keyboard_layout_default", "tr")
end

-- 2) Yardımcılar ------------------------------------------------------------------------------------------------------------
local function kutu(ib) local t = ib.text_widget; return t and (t.text_widget or t) end -- asıl yazı kutusu
local function not_mu(ib) -- yalnız not yazılan, çok satırlı yerlerde kendiliğinden düzeltme yapılır
    return ib.parent and ib.parent.allow_newline == true and not ib.is_password_type and ib.text_type ~= "password" and ib.input_type ~= "number"
end
local KAPANIS = { ['"'] = true, ["'"] = true, [")"] = true, ["”"] = true, ["’"] = true, ["»"] = true }
local BITIS = { ["."] = true, ["!"] = true, ["?"] = true, ["…"] = true }
local function cumle_basi(ib)
    local c, i = ib.charlist, ib.charpos - 1
    if #c == 0 or i < 1 or c[i] == "\n" then return true end
    if c[i] ~= " " then return false end
    while i > 0 and c[i] == " " do i = i - 1 end
    while i > 0 and KAPANIS[c[i]] do i = i - 1 end
    return i < 1 or c[i] == "\n" or BITIS[c[i]] == true
end
local function ayrac(h) return not h or h:find("^[%s%.,;:!%?%(%)%[%]\"/]$") ~= nil or h == "…" or h == "–" or h == "—" or h == "“" or h == "”" or h == "«" or h == "»" end
local function kelime(ib, p) -- p'deki ya da ondan önceki kelimenin başı ve sonu
    local c = ib.charlist
    if ayrac(c[p]) then p = p - 1 end
    while p > 0 and ayrac(c[p]) do p = p - 1 end
    if p < 1 then return end
    local a, b = p, p
    while a > 1 and not ayrac(c[a - 1]) do a = a - 1 end
    while b < #c and not ayrac(c[b + 1]) do b = b + 1 end
    return a, b
end
local function yakin_yer(ib, x, y) -- parmağa en yakın harf arası; x, y ekranda
    local t = kutu(ib)
    if not (t and t.dimen and t.dimen.x) or #ib.charlist == 0 then return 1 end
    x, y = x - t.dimen.x, y - t.dimen.y
    y = math.max(-1, math.min(y, t.text_height)) -- kutunun dışına çıkınca satır satır kayar
    local p = t:getCharPosAtXY(x, y)
    if p <= #ib.charlist and ib.charlist[p] ~= "\n" then
        local x1, y1 = t:_getXYForCharPos(p)
        local x2, y2 = t:_getXYForCharPos(p + 1)
        if y1 == y2 and math.abs(x - x2) < math.abs(x - x1) then p = p + 1 end
    end
    return math.max(1, math.min(p, #ib.charlist + 1))
end
local function yeri(ib, p) -- harfin ekrandaki yeri
    local t = kutu(ib)
    if not (t and t.dimen and t.dimen.x) then return end
    local x, y = t:_getXYForCharPos(p)
    return t.dimen.x + x, t.dimen.y + y, t.line_height_px
end
local function goster_yazi(ib) -- yazı alanı ve seçimin uçları yeniden çizilir
    local t = kutu(ib)
    if not (t and t.dimen and t.dimen.x) then return end
    local u = px(12)
    UIManager:setDirty(ib.parent, "ui", Geom:new{ x = t.dimen.x - u, y = t.dimen.y - u, w = t.dimen.w + 2 * u, h = t.dimen.h + 2 * u })
end
local function pano() return Device:hasClipboard() and Device.input.getClipboardText() or "" end

-- 3) Küçük menü: imlecin üstünde ------------------------------------------------------------------------------------------------
local acik, kapanma -- ekrandaki menü; en son ne zaman kapandı
local Balon = Widget:extend{ name = "rm_balon", is_always_active = true, disable_double_tap = true, tap_interval_override = 0 }
function Balon:init()
    self.yazilar, self.enler = {}, {}
    local en, boy = 0, px(38)
    for i, o in ipairs(self.secenek) do
        self.yazilar[i] = TextWidget:new{ text = o[1], face = Font:getFace("cfont", 18), fgcolor = SIYAH, padding = 0 }
        self.enler[i] = self.yazilar[i]:getSize().w + px(26)
        en = en + self.enler[i]
    end
    local x = math.max(px(6), math.min(self.x - math.floor(en / 2), Screen:getWidth() - en - px(6)))
    local y = self.ust - boy - px(10)
    if y < px(4) then y = self.alt + px(14) end
    self.dimen = Geom:new{ x = x, y = y, w = en, h = boy }
end
function Balon:getSize() return self.dimen end
function Balon:paintTo(bb)
    local d = self.dimen
    bb:paintRoundedRect(d.x, d.y, d.w, d.h, BEYAZ, px(10))
    bb:paintBorder(d.x, d.y, d.w, d.h, px(1.5), SIYAH, px(10))
    local x = d.x
    for i, y in ipairs(self.yazilar) do
        local b = y:getSize()
        y:paintTo(bb, x + math.floor((self.enler[i] - b.w) / 2), d.y + math.floor((d.h - b.h) / 2))
        x = x + self.enler[i]
        if self.yazilar[i + 1] then bb:paintRect(x, d.y + px(8), px(1), d.h - 2 * px(8), KOYU) end
    end
end
function Balon:handleEvent(e)
    if e.handler == "onCloseWidget" then for _, y in ipairs(self.yazilar) do y:free() end; return end
    if e.handler ~= "onGesture" then return end
    local g = e.args[1]
    if not (g and g.pos) then return end
    if not g.pos:intersectWith(self.dimen) then
        if g.ges == "tap" or g.ges == "hold" or g.ges == "swipe" then self:kapat() end
        return -- dokunuş alttakine de gider
    end
    if g.ges == "tap" then
        local x = self.dimen.x
        for i, o in ipairs(self.secenek) do
            x = x + self.enler[i]
            if g.pos.x < x then self:kapat(); dene(o[1], o[2]); break end
        end
    end
    return true
end
function Balon:kapat()
    if acik == self then acik = nil end
    kapanma = simdi()
    UIManager:close(self, "ui", self.dimen)
end
local function balon_kapat() if acik then acik:kapat() end end

-- 4) Büyüteç: parmağın altında kalan yer imlecin üstünde görünür ------------------------------------------------------------------
local mercek
local Mercek = Widget:extend{ name = "rm_mercek", toast = true, disable_double_tap = true, tap_interval_override = 0 }
local KAT = 1.5
function Mercek:yerles()
    local x, y, h = yeri(self.ib, self.ib.charpos)
    if not x then return end
    local en, boy = px(150), math.floor(h * KAT) + px(8)
    local ust = y - boy - px(8)
    local c = self.ib.parent and self.ib.parent.dialog_frame
    if c and c.dimen then ust = math.max(ust, c.dimen.y + px(2)) end -- pencerenin dışına taşmaz
    self.satir_y, self.satir_h, self.imlec_x = y, h, x
    self.dimen = Geom:new{ x = math.max(px(4), math.min(x - math.floor(en / 2), Screen:getWidth() - en - px(4))), y = math.max(0, ust), w = en, h = boy }
end
function Mercek:getSize() return self.dimen end
function Mercek:handleEvent() end
function Mercek:paintTo(bb)
    local d, t = self.dimen, kutu(self.ib)
    if not (d and t and t._bb and t.dimen) then return end
    bb:paintRoundedRect(d.x, d.y, d.w, d.h, BEYAZ, px(10))
    local ic, k = d.w - px(16), t._bb
    local w = math.floor(ic / KAT)
    local kx = math.floor(self.imlec_x - t.dimen.x - w / 2)
    local ky = math.floor(self.satir_y - t.dimen.y)
    local sol = math.max(0, -kx) -- kutunun solunda kalan boşluk
    kx = kx + sol
    w = math.min(w - sol, k:getWidth() - kx)
    local h = math.min(self.satir_h, k:getHeight() - ky)
    if w > 0 and h > 0 and ky >= 0 then
        local buyuk = k:viewport(kx, ky, w, h):scale(math.floor(w * KAT), math.floor(h * KAT))
        bb:blitFrom(buyuk, d.x + px(8) + math.floor(sol * KAT), d.y + px(4), 0, 0, buyuk:getWidth(), buyuk:getHeight())
        buyuk:free()
    end
    bb:paintBorder(d.x, d.y, d.w, d.h, px(1.5), SIYAH, px(10))
end
local function mercek_goster(ib)
    local eski = mercek and mercek.dimen
    if not mercek then
        mercek = Mercek:new{ ib = ib }
        mercek:yerles()
        if not mercek.dimen then mercek = nil; return end
        UIManager:show(mercek, "ui", mercek.dimen)
        return
    end
    mercek:yerles()
    UIManager:setDirty(ib.parent, "ui", eski:combine(mercek.dimen))
end
local function mercek_kapat()
    if mercek then local m = mercek; mercek = nil; UIManager:close(m, "ui", m.dimen) end
end

-- 5) Seçim -------------------------------------------------------------------------------------------------------------------------
local function oto(kb) -- cümle başında büyük harf kendiliğinden açılır, sonra kapanır
    local ib = kb.inputbox
    if kb.symbolmode or not not_mu(ib) then return end
    local iste = cumle_basi(ib) and not ib.rm_sec
    if iste and not kb.shiftmode then
        kb.shiftmode, kb.release_shift, kb.rm_oto = true, true, true
    elseif not iste and kb.shiftmode and kb.rm_oto then
        kb.shiftmode, kb.rm_oto = false, nil
    else
        return
    end
    kb:initLayer()
    if kb.visible then kb:_refresh(false) end
end
local function oto_yenile(ib) if ib.keyboard and ib.keyboard.layout then dene("büyük harf", oto, ib.keyboard) end end
local function kopya(L) local K = {}; for i = 1, #L do K[i] = L[i] end; return K end
local function sakla(ib) ib.rm_geri = { kopya(ib.charlist), ib.charpos } end
local function geri_al(ib)
    local g = ib.rm_geri
    if not g then return end
    sakla(ib) -- bir daha dokununca öteki hâline döner; hiçbir yazı kaybolmaz
    ib.rm_sec, ib.charlist, ib.charpos, ib.undo_charlist, ib.is_text_edited = nil, g[1], g[2], nil, true
    ib:initTextBox()
    oto_yenile(ib)
end
local function sec_sil(ib) -- seçili yazıyı siler; bir şey silindiyse true
    local s = ib.rm_sec
    if not s then return end
    ib.rm_sec = nil
    if ib.readonly or not ib:isTextEditable(true) then return end
    sakla(ib)
    ib:delSelection(s[1], s[2])
    return true
end
local function sec(ib, a, b)
    ib.rm_sec = { a, b }
    ib:moveCursorToCharPos(b + 1)
    goster_yazi(ib)
end
local balon_ac
local function yapistir(ib)
    local m = pano()
    if m == "" then return end
    if ib.rm_sec then sec_sil(ib) else sakla(ib) end
    ib:addChars(m)
    oto_yenile(ib)
end
balon_ac = function(ib)
    balon_kapat()
    local L, s, gizli = {}, ib.rm_sec, ib.text_type == "password" or ib.is_password_type
    local dolu = #ib.charlist > 0
    if s then
        if not gizli then
            local function al() Device.input.setClipboardText(table.concat(ib.charlist, "", s[1], s[2])) end
            L[#L + 1] = { "Kes", function() al(); sec_sil(ib); oto_yenile(ib) end }
            L[#L + 1] = { "Kopyala", function() al(); ib.rm_sec = nil; goster_yazi(ib) end }
        end
    elseif dolu then
        if not gizli and kelime(ib, ib.charpos) then L[#L + 1] = { "Seç", function() local a, b = kelime(ib, ib.charpos); if a then sec(ib, a, b); balon_ac(ib) end end } end
        L[#L + 1] = { "Tümünü seç", function() sec(ib, 1, #ib.charlist); balon_ac(ib) end }
    end
    if pano() ~= "" then L[#L + 1] = { "Yapıştır", function() yapistir(ib) end } end
    if ib.rm_geri and not s then L[#L + 1] = { "Geri al", function() geri_al(ib) end } end
    if #L == 0 then return end
    local x, y, h = yeri(ib, s and s[1] or ib.charpos)
    if not x then return end
    local t, alt = kutu(ib), y + h
    if s then
        local x2, y2 = yeri(ib, s[2] + 1)
        alt = math.min(y2 + h, t.dimen.y + t.dimen.h)
        x = y2 == y and math.floor((x + x2) / 2) or t.dimen.x + math.floor(t.dimen.w / 2)
        y = math.max(y, t.dimen.y)
    end
    acik = Balon:new{ secenek = L, x = x, ust = y, alt = alt, ib = ib }
    UIManager:show(acik, "ui", acik.dimen)
end

-- 6) Yazı kutusu: çizim ve dokunuşlar -------------------------------------------------------------------------------------------------
local BOY = function() return px(6) end -- seçim ucundaki top
function InputText:paintTo(bb, x, y)
    InputContainer.paintTo(self, bb, x, y)
    local s, t = self.rm_sec, kutu(self)
    if not (s and t and t.dimen and t.dimen.x and t.use_xtext) then return end
    dene("seçim", function()
        local ilk, son = t.virtual_line_num, math.min(t.virtual_line_num + t.lines_per_page - 1, #t.vertical_string_list)
        for _, r in ipairs(t:getXtextHighlightRects(s[1], s[2], ilk, son)) do
            bb:darkenRect(t.dimen.x + r.x, t.dimen.y + r.y, r.w, r.h, 0.25)
        end
        for i = 1, 2 do
            local ux, uy = t:_getXYForCharPos(i == 1 and s[1] or s[2] + 1)
            if uy >= 0 and uy < t.text_height then
                ux, uy = t.dimen.x + ux, t.dimen.y + uy
                bb:paintRect(ux - px(1), uy, px(2), t.line_height_px, SIYAH)
                bb:paintCircle(ux, i == 1 and uy or uy + t.line_height_px, BOY(), SIYAH)
            end
        end
    end)
end
local function uc_bul(ib, p) -- parmak seçimin hangi ucunda? 1 baş, 2 son
    local s = ib.rm_sec
    if not s then return end
    local en, bul = px(28), nil
    for i = 1, 2 do
        local x, y, h = yeri(ib, i == 1 and s[1] or s[2] + 1)
        if x then
            local uz = math.abs(p.x - x) + math.max(0, y - p.y, p.y - y - h)
            if uz < en then en, bul = uz, i end
        end
    end
    return bul
end
local function imlecte(ib, p) -- parmak imlecin üstünde mi?
    local x, y, h = yeri(ib, ib.charpos)
    return x and math.abs(p.x - x) < px(16) and p.y > y - px(8) and p.y < y + h + px(8)
end
local function oynat(ib, son) -- parmağın son yerine git
    local d = ib.rm_cek
    if not d then return end
    d.bekliyor = nil
    local p = d.yer
    if not p then return end
    local n = yakin_yer(ib, p.x, p.y)
    if d.tur == "uc" then
        local sabit = d.sabit -- seçimin yerinde duran ucu: harf arası
        if n ~= sabit and n ~= d.son then
            d.son = n
            ib.rm_sec = { math.min(n, sabit), math.max(n, sabit) - 1 }
            ib:moveCursorToCharPos(n)
            goster_yazi(ib)
        end
    elseif n ~= ib.charpos then
        ib:moveCursorToCharPos(n)
    elseif mercek or son then
        return
    end
    if d.tur ~= "bosluk" and not son then mercek_goster(ib) end
end
local function cek_basla(ib, tur, p, ek)
    balon_kapat()
    ib.rm_cek = { tur = tur, yer = p and Geom:new{ x = p.x, y = p.y, w = 0, h = 0 }, sabit = ek }
    if p then oynat(ib); if ib.rm_cek and #ib.charlist > 0 then mercek_goster(ib) end end
end
local function cek_bitir(ib, menu)
    local d = ib.rm_cek
    if not d then return end
    if d.bekliyor then UIManager:unschedule(d.bekliyor) end
    if d.tekrar then UIManager:unschedule(d.tekrar) end
    dene("son yer", oynat, ib, true)
    ib.rm_cek = nil
    mercek_kapat()
    oto_yenile(ib)
    if menu and (d.tur == "imlec" or d.tur == "uc") then dene("menü", balon_ac, ib) end
end
local function cekiliyor(ib, g) -- parmak ekrandayken gelen her şey buraya gelir; klavyenin üstünde kalksa da harf yazılmaz
    local d = ib.rm_cek
    if g.ges == "hold_pan" or g.ges == "pan" then
        if d.tur == "sil" then return true end
        local p = g.pos
        if d.tur == "bosluk" then -- boşluk tuşu dokunmatik yüzey gibi: parmak ne kadar giderse imleç o kadar
            if not d.bas then
                local x, y, h = yeri(ib, ib.charpos)
                if not x then return true end
                d.bas, d.ix, d.iy = { x = p.x, y = p.y }, x, y + h / 2
            end
            p = { x = d.ix + (p.x - d.bas.x) * 1.4, y = d.iy + (p.y - d.bas.y) }
        end
        d.yer = Geom:new{ x = p.x, y = p.y, w = 0, h = 0 }
        if not d.bekliyor then -- e-mürekkep yetişsin: saniyede en çok on iki kez
            d.bekliyor = function() dene("çekme", oynat, ib) end
            UIManager:scheduleIn(0.08, d.bekliyor)
        end
        return true
    end
    if g.ges == "swipe" and g.end_pos and d.tur ~= "sil" then d.yer = g.end_pos end
    if (g.ges == "hold_release" or g.ges == "pan_release") and g.pos and d.yer and d.tur ~= "bosluk" and d.tur ~= "sil" then d.yer = g.pos end
    cek_bitir(ib, g.ges == "hold_release" or g.ges == "pan_release" or g.ges == "swipe")
    return g.ges ~= "tap" and g.ges ~= "hold" and g.ges ~= "touch"
end
local ib_olay = InputText.handleEvent
function InputText:handleEvent(e)
    local g = e.handler == "onGesture" and e.args and e.args[1]
    if g and self.readonly ~= true then
        if self.rm_cek then return cekiliyor(self, g) end
        -- basılı tutmadan, doğrudan imleçten ya da seçimin ucundan çekmek
        if (g.ges == "pan" or g.ges == "swipe") and #self.charlist > 0 and self.focused then
            local bas = g.ges == "pan" and g.start_pos or g.pos
            if bas and self.dimen and self.dimen.x and bas:intersectWith(self.dimen) then
                local u = uc_bul(self, bas)
                if u then
                    local s = self.rm_sec
                    cek_basla(self, "uc", nil, u == 1 and s[2] + 1 or s[1])
                    return cekiliyor(self, g)
                elseif not self.rm_sec and g.ges == "pan" and imlecte(self, bas) then
                    cek_basla(self, "imlec")
                    return cekiliyor(self, g)
                end
            end
        end
    end
    return ib_olay(self, e)
end
function InputText:onHoldTextBox(_, g)
    if self.parent.onSwitchFocus then self.parent:onSwitchFocus(self); UIManager:forceRePaint() end -- kutu yeniden kurulur; yeri belli olsun
    if self.keyboard and not self:isKeyboardVisible() then self:onShowKeyboard() end
    local u = uc_bul(self, g.pos)
    if u then
        local s = self.rm_sec
        cek_basla(self, "uc", nil, u == 1 and s[2] + 1 or s[1])
    else
        if self.rm_sec then self.rm_sec = nil; goster_yazi(self) end
        cek_basla(self, "imlec", #self.charlist > 0 and g.pos or nil)
    end
    return true
end
function InputText:onHoldReleaseTextBox() return false end
local dokun = InputText.onTapTextBox
function InputText:onTapTextBox(a, g)
    local once, ne_zaman, vardi = self.charpos, simdi(), self.rm_sec
    local acikti, cift = self:isKeyboardVisible(), self.rm_dokunus and ne_zaman - self.rm_dokunus.t < 600
        and math.abs(g.pos.x - self.rm_dokunus.x) < px(20) and math.abs(g.pos.y - self.rm_dokunus.y) < px(20)
    local yeni_kapandi = kapanma and ne_zaman - kapanma < 400 and not cift
    self.rm_dokunus = not cift and { t = ne_zaman, x = g.pos.x, y = g.pos.y } or nil
    self.rm_sec = nil
    local s = dokun(self, a, g)
    if self.parent.onSwitchFocus then UIManager:forceRePaint() end
    if #self.charlist > 0 then self:moveCursorToCharPos(yakin_yer(self, g.pos.x, g.pos.y)) end
    if vardi then goster_yazi(self) end
    if cift and self.text_type ~= "password" and #self.charlist > 0 then -- çift dokunuş: kelime
        local b, c = kelime(self, self.charpos)
        if b then sec(self, b, c); balon_ac(self) end
    elseif acikti and not vardi and not yeni_kapandi and self.charpos == once then -- imlecin kendisine dokunuş: menü
        balon_ac(self)
    end
    oto_yenile(self)
    return s
end

local kutu_kur = InputText.initTextBox
function InputText:initTextBox(...) -- her harfte yeniden kurulur; köşeleri yuvarlak kalsın
    local r = self._frame_textwidget and self._frame_textwidget.radius
    kutu_kur(self, ...)
    if r then self._frame_textwidget.radius = r end
end

-- Yazınca seçilenin yerine geçer, silince seçilen silinir
for _, ad in ipairs({ "addChars", "delChar", "delNextChar", "delWord", "delToStartOfLine" }) do
    local asil = InputText[ad]
    InputText[ad] = function(self, ...)
        balon_kapat()
        if self.rm_sec and sec_sil(self) and ad ~= "addChars" then return end
        return asil(self, ...)
    end
end
for _, ad in ipairs({ "setText", "delAll", "undoLastDeletion", "onCloseWidget", "onCloseKeyboard" }) do
    local asil = InputText[ad]
    InputText[ad] = function(self, ...)
        balon_kapat()
        if self.rm_cek then cek_bitir(self) end
        self.rm_sec = nil
        return asil(self, ...)
    end
end

-- 7) Klavye ---------------------------------------------------------------------------------------------------------------------------
VK.key_padding, VK.padding = px(5), px(2)
local parmak_var = function() -- parmak ekranda mı? bilinmiyorsa var sayılır
    local d = Device.input and Device.input.gesture_detector
    return not (d and d.contact_count) or d.contact_count > 0
end
local function sil_basla(kb) -- basılı tuttukça kelime kelime siler; parmak kalkınca durur, "Geri al" hepsini getirir
    local ib = kb.inputbox
    if ib.rm_sec then ib:delChar(); return end
    if ib.charpos == 1 or ib.readonly then return end
    sakla(ib)
    local d, n = { tur = "sil" }, 0
    ib.rm_cek = d
    d.tekrar = function()
        if ib.rm_cek ~= d or n >= 60 or ib.charpos <= 1 or not parmak_var() then return end
        n = n + 1
        ib:delWord(true)
        UIManager:scheduleIn(0.35, d.tekrar)
    end
    d.tekrar()
end
local tuslar = VK.addKeys
function VK:addKeys()
    tuslar(self)
    dene("tuşlar", function()
        local cer = self[1][1]
        cer.background, cer.color = ZEMIN, KOYU
        for _, satir in ipairs(self.layout) do
            for _, t in ipairs(satir) do
                local c = t[1]
                c.radius, c.background = px(6), BEYAZ
                local gorev = t.key == BUYUT or t.label == BUYUT or t.label == KILIT or t.label == SIL or t.label == GEC or t.label == DUNYA or t.label == "123" or t.label == "ABC"
                if gorev then c.background = KOYU end
                if (t.key == BUYUT or t.label == BUYUT) and self.shiftmode and not self.symbolmode then
                    c.background = SIYAH
                    local y = c[1][1]
                    if y and y.text then y.fgcolor = BEYAZ end
                end
                if t.key == BUYUT or t.label == BUYUT then
                    local is = t.callback
                    t.callback = function() self.rm_dokundu = true; is(); self.rm_dokundu = nil end
                end
                if t.key == " " then
                    t.hold_callback = function() cek_basla(self.inputbox, "bosluk") end
                    t.hold_cb_is_popup, t.swipe_callback = true, nil
                elseif t.label == SIL then
                    t.hold_callback, t.hold_cb_is_popup = function() sil_basla(self) end, true
                end
            end
        end
    end)
end
local ekle = VK.addChar
function VK:addChar(h)
    local ib, bosluk = self.inputbox, self.rm_bosluk
    self.rm_bosluk = h == " " and simdi() or nil
    local c, p = ib.charlist, ib.charpos
    if h == " " and bosluk and simdi() - bosluk < 1200 and not ib.rm_sec and not_mu(ib) and c[p - 1] == " " and not ayrac(c[p - 2]) and c[p - 2] ~= "\n" then
        c[p - 1], self.rm_bosluk = ".", nil -- iki boşluk: nokta ve boşluk
    end
    local onceki = c[p - 1]
    self.rm_yut = nil
    ekle(self, h)
    if self.symbolmode and h == " " and ib.input_type ~= "number" and onceki and onceki ~= " " then self:setLayer("ABC") end -- işaretten sonra harflere döner
    if self.inputbox == ib and self.layout then
        local acik_mi = self.shiftmode
        dene("büyük harf", oto, self)
        self.rm_yut = self.shiftmode and not acik_mi or nil -- tuş, yazınca büyük harfi kapatır; yeni açılanı kapatmasın
    end
end
for _, ad in ipairs({ "delChar", "delWord" }) do
    local asil = VK[ad]
    VK[ad] = function(self, ...)
        self.rm_bosluk = nil
        asil(self, ...)
        dene("büyük harf", oto, self)
    end
end
local kat = VK.setLayer
function VK:setLayer(k)
    if k == "Shift" and self.rm_yut and not self.rm_dokundu then self.rm_yut = nil; return end
    if k == "Shift" and not self.symbolmode then
        local t = simdi()
        if self.rm_dokundu and self.rm_buyuk and t - self.rm_buyuk < 600 then -- iki kez dokununca kilitlenir
            self.rm_buyuk, self.rm_oto = nil, nil
            self.shiftmode, self.release_shift = true, false
            self:initLayer(); self:_refresh(false)
            return
        end
        self.rm_buyuk = self.rm_dokundu and t or nil
        self.rm_oto = nil
    elseif k ~= "Shift" then
        self.shiftmode, self.rm_oto = false, nil
    end
    kat(self, k)
    if k ~= "Shift" then oto(self) end
end
local vk_olay = VK.handleEvent
function VK:handleEvent(e)
    local g = e.handler == "onGesture" and e.args and e.args[1]
    if g and self.inputbox and self.inputbox.rm_cek then
        if cekiliyor(self.inputbox, g) then return true end
    end
    return vk_olay(self, e)
end
local ac = VK.onShow
function VK:onShow(...)
    dene("büyük harf", oto, self)
    return ac(self, ...)
end
