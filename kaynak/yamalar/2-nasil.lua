-- "Nasıl kullanılır?": her ekranda tek hareket, büyük bir çizim, kısa bir yazı. Yeri: Bütün ayarlar > Nasıl kullanılır?
-- İlk kurulumda kısa tanıtım, her sistem yeniliğinden sonra "Neler yeni" kitaplık açılınca bir kez kendiliğinden gelir.
-- YENİ SÜRÜM: SURUM'u bir artır, YENI'nin yazılarını ve kartlarını değiştir; yeni özelliğin kartını aşağıdaki KART'a ekle.
-- Çizimler: icons/rm.nasil-*.svg (tasarım/nasıl kullanılır çizimleri/ciz.py üretir). Kapatmak için bu dosyayı silin.
local SURUM = 10
local YENI = {
    yazi = {
        { "rm.yazi", "Klavye artık Türkçe. İngilizce için dünya tuşuna dokun. Harfe basılı tutunca â, î, û çıkar." },
        { "rm.dokun", "Yazıya basılı tut ve parmağını kaydır, imleç seninle gelir. Parmağını kaldırınca Seç ve Yapıştır açılır." },
        { "rm.not", "Not yazarken cümle başı kendiliğinden büyük harf olur. Yanlış sildiğini Geri al ile getirebilirsin." },
        { "rm.sozluk", "Osmanlıca sözlüğe bin yeni kelime eklendi." },
        { "rm.internet", "Wi-Fi'yi açınca ekran artık donmuyor." },
    },
    kart = { "klavye", "sec" },
}
local KART = {
    ac = { "Kitabı aç", "Bir kapağa dokun, kitap açılır. Basılı tutarsan kitabın seçenekleri çıkar." },
    konu = { "Konu ya da yazar seç", "Üstteki büyük başlığa dokun. Konular ve yazarlar açılır." },
    ara = { "Ara", "Büyütece dokun. Kitap adı, yazar ya da kitapların içinde geçen bir kelime yaz." },
    ust = { "Işık ve ayarlar", "Ana sayfada üst ortadaki siyah işarete dokun. Işık, internet ve ayarlar oradadır." },
    cevir = { "Sayfayı çevir", "Sağa dokun ya da parmağını sola kaydır, sonraki sayfa gelir. Sola dokununca önceki sayfaya döner." },
    menu = { "Okuma menüsü", "Sayfanın ortasına dokun. Yazı, içindekiler, notlar ve arama açılır." },
    ev = { "Ana sayfaya dön", "Parmağını ekranın altından yukarı kaydır ya da sol üst köşeye dokun. Kaldığın yer unutulmaz." },
    kivrik = { "Sayfayı işaretle", "Sağ üst köşeye dokun, sayfanın köşesi kıvrılır. Yeniden dokununca düzelir." },
    kelime = { "Kelimenin anlamı", "Arapça ve eski kelimelere bir kez dokun. Öbür kelimelere basılı tut, anlamı açılır." },
    kisi = { "Kişi kartları", "Tanınmış bir kişinin adına dokun, kim olduğunu anlatan kart açılır." },
    ciz = { "Altını çiz", "İlk kelimeye basılı tut, parmağını kaldırmadan son kelimeye çek. Çıkan pencerede Vurgula'ya dokun; istersen not da yaz. Sonradan üstüne dokununca değiştirebilirsin." },
    ["not"] = { "Notlarını bul", "Okurken ortaya dokun, Notlarım'ı aç. Bir satıra, sonra Kitapta göster'e dokununca o yere gidersin." },
    isik = { "Işığı parmağınla ayarla", "Okurken sol kenarda parmağını yukarı ya da aşağı kaydır, ışık değişir. Sağ kenarda ışığın rengi değişir." },
    yazi = { "Yazıyı büyüt", "Okurken ortaya dokun, sonra Yazı'ya dokun. Harfleri istediğin kadar büyüt." },
    buyut = { "Sayfayı büyüt", "Sağ alttaki + işaretine dokun ya da iki parmağını aç." },
    kare = { "Kare kare oku", "Büyüttükten sonra ekrana her dokunuşunda sıradaki kare gelir." },
    kapat = { "Pencereyi kapat", "Üstündeki kısa çizgiye ya da pencerenin dışına dokun." },
    gonder = { "Telefondan ya da bilgisayardan", "Ana sayfada üstteki Wi-Fi işaretine, sonra Kitap al'a dokun. İki cihaz da aynı Wi-Fi'de olsun." },
    notal = { "Notlarını telefona al", "Kitap al'ın telefonda açtığı sayfada Notlarım'a dokun. Kopyala, sonra telefonundaki notlara yapıştır." },
    klavye = { "İmleci parmağınla taşı", "Yazıya basılı tut, parmağını kaydır. Büyüteç nerede olduğunu gösterir." },
    sec = { "Yazıyı seç", "Bir kelimeye iki kez dokun. Uçlarından çekerek seçimi uzat, sonra Kes ya da Kopyala'ya dokun." },
    mail = { "Mail at", "Notunu ya da listeni aç, Mail at'a dokun ve kime gideceğini seç. İlk seferde Kobo için açtığın Gmail'i bir kez yazarsın." },
    yenilik = { "Sistemi güncelle", "Ana sayfada üstteki Wi-Fi işaretine, sonra Sistemi güncelle'ye dokun. Kobo'n Wi-Fi'ye bağlanıp gerisini kendisi yapar." },
    kablo = { "Kabloyla", "Kobo'yu bilgisayara bağla, Bağlan'a dokun ve kitabı Kobo'ya kopyala. Kabloyu çekmeden önce bilgisayardan çıkar." },
    uyut = { "Pil uzun gitsin", "Okumayı bırakınca Kobo'yu uyut. Wi-Fi yalnız gerektiğinde açık olsun, ışığı da kısabilirsin." },
}
local KONU = {
    { "Ana sayfa", "rm.ev", { "ac", "konu", "ara", "ust" } },
    { "Kitap okurken", "rm.dokun", { "cevir", "menu", "ev", "kivrik" } },
    { "Sözlük ve kişi kartları", "rm.sozluk", { "kelime", "kisi" } },
    { "Altını çizme ve notlar", "rm.not", { "ciz", "not", "klavye", "sec", "mail", "notal" } },
    { "Yazı, ışık ve pencereler", "rm.yazi", { "yazi", "isik", "kapat" } },
    { "Çizgi roman", "rm.kare", { "buyut", "kare" } },
    { "Kitap ekleme ve güncelleme", "rm.baglan", { "gonder", "kablo", "yenilik" } },
    { "Pil ve uyku", "rm.uyut", { "uyut" } },
}
local TUR = { "ac", "cevir", "menu", "ev", "ust", "kelime", "isik", "kapat" } -- ilk kurulumdaki kısa tanıtım

local Blitbuffer = require("ffi/blitbuffer")
local FileManager = require("apps/filemanager/filemanager")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local Screen = require("device").screen
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local Sayfa = InputContainer:extend{ name = "rm_nasil", covers_fullscreen = true }
function Sayfa:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.ges_events = { Kaydir = { GestureRange:new{ ges = "swipe", range = self.dimen } } }
    self.no = 1
    self:kur()
end
function Sayfa:getSize() return self.dimen end
function Sayfa:birak()
    for _, p in ipairs(self.parca or {}) do if p[1].free then p[1]:free() end end
    self.parca = {}
end
function Sayfa:kur()
    self:birak()
    local P = package.loaded["rm_pencere"]
    local px, W, H = P.px, self.dimen.w, self.dimen.h
    local ken = math.floor((W - P.en()) / 2)
    local x = self.l[self.no]
    local son, tek = self.no == #self.l, #self.l == 1
    local function koy(w, sx, sy) self.parca[#self.parca + 1] = { w, sx, sy }; return w:getSize() end
    local function metin(t, boy, en, kalin, sol)
        return TextBoxWidget:new{ text = t, face = Font:getFace("cfont", boy), width = en, bold = kalin, alignment = sol and "left" or "center", line_height = 0.35 }
    end
    koy(P.baslik(self.baslik, nil, P.en(), function() self:kapat() end), ken, px(18))
    local geri = { text = self.no == 1 and "Kapat" or "Geri", callback = function() if self.no == 1 then self:kapat() else self:git(-1) end end }
    local ileri = { text = son and "Tamam" or "Sonraki", callback = function() if son then self:kapat() else self:git(1) end end }
    local d, ara = nil, px(10)
    if tek then d = P.dugmeler({ ileri }, P.en(), { tur = "dolu" })
    else
        local y = math.floor((P.en() - ara) / 2)
        d = HorizontalGroup:new{ P.dugmeler({ geri }, y), HorizontalSpan:new{ width = ara }, P.dugmeler({ ileri }, P.en() - y - ara, { tur = "dolu" }) }
    end
    local dy = H - px(20) - d:getSize().h
    koy(d, ken, dy)
    self[1], self[2] = self.parca[1][1], d -- dokunuşlar bunlara gider
    local ust, altta = px(66), dy - px(14)
    if not tek then
        local s = P.yazi(self.no .. " / " .. #self.l, 15, Blitbuffer.COLOR_GRAY_4)
        altta = altta - s:getSize().h
        koy(s, math.floor((W - s:getSize().w) / 2), altta)
        altta = altta - px(8)
    end
    if type(x) == "table" then -- neler yeni
        local y, gen = ust + px(10), P.en() - px(46)
        for _, a in ipairs(x) do
            local t = metin(a[2], 19, gen, false, true)
            local h = t:getSize().h
            koy(IconWidget:new{ icon = a[1], width = px(28), height = px(28), alpha = true }, ken, y + math.floor((math.min(h, px(30)) - px(28)) / 2))
            koy(t, ken + px(46), y)
            y = y + h + px(18)
        end
        return
    end
    local k, yan = KART[x], W > H
    local en = yan and math.floor(P.en() * 0.48) or P.en()
    local a, b = metin(k[1], 24, en, true), metin(k[2], 19, en)
    local yazi_h = a:getSize().h + px(8) + b:getSize().h
    local rw, rh = yan and P.en() - en - px(16) or P.en(), altta - ust - (yan and 0 or yazi_h + px(24))
    local o = math.min(rw / 496, rh / 440)
    rw, rh = math.floor(496 * o), math.floor(440 * o)
    local resim = IconWidget:new{ icon = "rm.nasil-" .. x, width = rw, height = rh, alpha = true }
    if yan then
        koy(resim, ken, ust + math.floor((altta - ust - rh) / 2))
        local ty = ust + math.floor((altta - ust - yazi_h) / 2)
        koy(a, W - ken - en, ty); koy(b, W - ken - en, ty + a:getSize().h + px(8))
    else
        local bos = math.max(0, altta - ust - rh - px(16) - yazi_h)
        local y = ust + math.floor(bos / 3)
        koy(resim, math.floor((W - rw) / 2), y)
        y = y + rh + px(16)
        koy(a, ken, y); koy(b, ken, y + a:getSize().h + px(8))
    end
end
function Sayfa:paintTo(bb)
    self.dimen.x, self.dimen.y = 0, 0
    bb:paintRect(0, 0, self.dimen.w, self.dimen.h, Blitbuffer.COLOR_WHITE)
    for _, p in ipairs(self.parca) do p[1]:paintTo(bb, p[2], p[3]) end
end
function Sayfa:git(n)
    local yeni = self.no + n
    if yeni < 1 or yeni > #self.l then return end
    self.no = yeni
    self:kur()
    UIManager:setDirty(self, "ui", self.dimen)
end
function Sayfa:onKaydir(_, g)
    if g.direction == "west" then self:git(1) elseif g.direction == "east" then self:git(-1) end
    return true
end
function Sayfa:kapat()
    if self.kapandi then return end
    self.kapandi = true
    UIManager:close(self, "ui")
end
function Sayfa:onCloseWidget() self:birak(); UIManager:setDirty(nil, "ui", self.dimen) end
function Sayfa:onSetRotationMode() self:kapat() end
function Sayfa:onSetDimensions() self:kapat() end
function Sayfa:onClose() self:kapat(); return true end

local function ac(baslik, l) UIManager:show(Sayfa:new{ baslik = baslik, l = l }, "ui") end
local function liste() -- Bütün ayarlar'daki satırın içi
    local t = { { text = "Kısa tanıtım", rm_simge = "rm.devam", keep_menu_open = true, callback = function() ac("Kısa tanıtım", TUR) end } }
    for _, k in ipairs(KONU) do
        t[#t + 1] = { text = k[1], rm_simge = k[2], keep_menu_open = true, callback = function() ac(k[1], k[3]) end }
    end
    t[#t + 1] = { text = "Neler yeni", rm_simge = "rm.yildiz", keep_menu_open = true, callback = function() ac("Neler yeni", { YENI.yazi, unpack(YENI.kart) }) end }
    return t
end
package.loaded["rm_nasil"] = { liste = liste, ac = ac, surum = SURUM, kart = KART, konu = KONU, tur = TUR, yeni = YENI }

-- Kendiliğinden: kitaplık açılınca, her sürümde bir kez. "Yeni kitap" ekranı bunun kapanmasını bekler (2-yeni-kitap.lua)
local bakildi, bekliyor = false, false
local function dene(kalan)
    bekliyor = false
    local fm = FileManager.instance
    if bakildi or not fm or not fm.file_chooser or not package.loaded["rm_pencere"] then return end
    if UIManager:getTopmostVisibleWidget() ~= fm then
        if kalan > 0 then bekliyor = true; UIManager:scheduleIn(5, function() dene(kalan - 1) end) end
        return
    end
    bakildi = true
    local once = G_reader_settings:readSetting("rm_nasil")
    local ok, hata = pcall(function()
        if not once and #require("readhistory").hist == 0 then ac("Hoş geldin", TUR)
        else ac("Neler yeni", { YENI.yazi, unpack(YENI.kart) }) end
    end)
    if not ok then logger.warn("nasıl kullanılır:", hata) end
    G_reader_settings:saveSetting("rm_nasil", SURUM) -- hata olsa da her açılışta yeniden denenmesin
    G_reader_settings:flush()
end
local init = FileManager.init
function FileManager:init(...)
    local r = init(self, ...)
    if not bakildi and not bekliyor and (tonumber(G_reader_settings:readSetting("rm_nasil")) or 0) < SURUM then
        bekliyor = true
        UIManager:scheduleIn(1, function() dene(24) end)
    end
    return r
end
