-- KOReader'dan eski hâliyle kalan son pencereler de bizimkiler gibi: yazı yazılan pencereler, uzun yazı, listeler (içindekiler, arama
-- sonuçları), sıralama, Wi-Fi ağları, yazı tipi, kısa bildirim. İçeriğe ve düğmelerin işine dokunulmaz.
-- Kapatmak için bu dosyayı silin.
local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local Screen = require("device").screen
local TitleBar = require("ui/widget/titlebar")
local VerticalGroup = require("ui/widget/verticalgroup")
local logger = require("logger")
local SIYAH, BEYAZ = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
local function px(n) return Screen:scaleBySize(n) end
local _ = require("gettext")
local function P() return package.loaded["rm_pencere"] end -- 2-pencere.lua
local function susle(ad, is, ...) -- süs bozulursa pencere KOReader'ın hâliyle yine çalışsın
    local ok, hata = pcall(is, ...)
    if not ok then logger.warn("yazı pencereleri,", ad, hata) end
end
local function sinif(yol)
    local ok, S = pcall(require, yol)
    return ok and type(S) == "table" and S.init and S or nil
end

-- 1) Başlık çubukları: ekranı kaplayan sayfada solda geri oku, büyük başlık; küçük pencerede çizgisiz kalın başlık ------
package.loaded["rm_yazi_pencereleri"] = true -- 2-remarkable.lua eski iki katlı başlığı kurmasın
local tb_init, sol_simge = TitleBar.init, TitleBar.setLeftIcon
function TitleBar:init(...)
    if not self.rm_bakildi then -- kendini yeniden kurduğunda ikinci kez çevrilmesin
        self.rm_bakildi = true
        local tam = self.close_callback and (not self.width or self.width >= Screen:getWidth())
        if tam then
            local geri = self.close_callback
            self.rm_takas = true
            self.align, self.with_bottom_line = "left", false
            self.title_face = Font:getFace("tfont", 25)
            self.title_top_padding, self.button_padding, self.left_icon_size_ratio, self.right_icon_size_ratio = nil, nil, nil, nil -- ok ile başlık aynı hizada
            self.subtitle_fullwidth = false
            if self.subtitle == "" and not self.subtitle_truncate_left then self.subtitle = nil end
            if self.left_icon then
                self.right_icon, self.right_icon_tap_callback, self.right_icon_hold_callback = self.left_icon, self.left_icon_tap_callback, self.left_icon_hold_callback
            end
            self.close_callback, self.close_hold_callback = nil, nil
            self.left_icon, self.left_icon_tap_callback, self.left_icon_hold_callback = "chevron.left", geri, nil
        elseif self.with_bottom_line and self.align == "left" then
            self.with_bottom_line = false
            self.title_face = self.title_face or Font:getFace("tfont", 21)
        end
    end
    return tb_init(self, ...)
end
if sol_simge then
    function TitleBar:setLeftIcon(ad) -- sayfanın kendi simgesi sağa geçti; geri oku yerinde kalır
        if self.rm_takas then return self:setRightIcon(ad) end
        return sol_simge(self, ad)
    end
end

-- 2) Yazı yazılan pencereler: geniş, yuvarlak köşeli; düğmeler bizim düğmeler ----------------------------------------
local Yaz = sinif("ui/widget/inputdialog")
if Yaz then
    local init = Yaz.init
    function Yaz:init(...)
        if not self.fullscreen and P() then
            self.rm_yeni = true -- düğmeleri 2-pencere.lua boyar
            local dar = math.min(Screen:getWidth(), Screen:getHeight())
            if not self.width or self.width > dar * 0.6 then self.width = P().en() end -- hepsi aynı en; düğmeler çerçeveye tam oturur
            self.add_scroll_buttons = false -- yazı parmakla yukarı aşağı kayar, ok düğmeleri gerekmez
            local ALINTI = self.title == _("Edit note")
            for _i, sira in ipairs(type(self.buttons) == "table" and self.buttons or {}) do for _j, d in ipairs(sira) do
                if d.text == _("Cancel") then d.text = "Vazgeç"
                elseif d.text == "◁" then d.text = "Geriye" -- kitapta ara: bulunduğun yerden geriye, ileriye
                elseif d.text == "▷" then d.text = "İleriye"
                elseif ALINTI and d.text == _("Paste") then d.text = "Alıntıyı ekle" end -- kitapta seçilen cümleyi nota yazar
            end end
            if ALINTI then self.title = "Notun" end
            if type(self.description) == "string" then self.description = self.description:gsub("^%s+", "") end
        end
        init(self, ...)
        if self.rm_yeni then susle("yazı yazma", function()
            self.dialog_frame.radius = px(16)
            local k = self._input_widget and self._input_widget._frame_textwidget
            if k then k.radius = px(10) end
            local cer, klavye = self.dialog_frame, self.keyboard_visible and self._input_widget and self._input_widget:getKeyboardDimen().h or 0
            local boy = cer:getSize().h
            self.vgroup:resetLayout() -- sonradan kutucuk eklenebilir ("büyük küçük harf" gibi)
            if boy + px(8) <= Screen:getHeight() - klavye then -- düğmeler alt kenara yapışmasın
                cer.padding_bottom, cer._padding_bottom = px(8), px(8)
                if cer.dimen then cer.dimen = nil end
            end
        end) end
    end
end

if Yaz and Yaz.addWidget then -- yatay ekranda ek kutucuklar düğmeleri klavyenin altına itmesin: sığmayan kutucuk gösterilmez
    local ekle, VerticalSpan = Yaz.addWidget, require("ui/widget/verticalspan")
    function Yaz:addWidget(w, ...)
        if self.rm_yeni and self.dialog_frame and self.keyboard_visible then
            local ok, sigar = pcall(function()
                self.vgroup:resetLayout()
                local boy = self.dialog_frame:getSize().h + w:getSize().h
                self.vgroup:resetLayout()
                return boy <= Screen:getHeight() - self._input_widget:getKeyboardDimen().h
            end)
            if ok and not sigar then w = VerticalSpan:new{ width = 0 } end
        end
        return ekle(self, w, ...)
    end
end

-- 3) Uzun yazı (notun tamamı, kitap hakkında): bütün ekran, solda geri oku ------------------------------------------------
local Uzun = sinif("ui/widget/textviewer")
if Uzun then
    local init = Uzun.init
    function Uzun:init(...)
        if P() and not self.width and not self.height then
            self.width, self.height, self.rm_tam = Screen:getWidth(), Screen:getHeight(), true
        end
        self.rm_yeni = P() and true or nil
        if type(self.title) == "string" then self.title = self.title:gsub(":%s*$", "") end
        init(self, ...)
        if self.rm_tam then susle("uzun yazı", function() self.frame.bordersize, self.frame.radius = 0, 0 end) end
    end
end

-- 4) Listelerin altı: "‹ 3 / 12 ›"; en başa ve en sona giden çift oklar yok ------------------------------------------------------
local function alt_satir(self, sayfa, hepsi)
    for _, ad in ipairs({ "first_chev", "last_chev" }) do local o = self["page_info_" .. ad] or self["footer_" .. ad]; if o then o:hide() end end
    if hepsi and hepsi > 1 then return end
    for _, ad in ipairs({ "left_chev", "right_chev" }) do local o = self["page_info_" .. ad]; if o then o:hide() end end
end
local Menu = sinif("ui/widget/menu")
local function liste_alti(S)
    if not (S and S.updatePageInfo) then return end
    local bilgi = S.updatePageInfo
    function S:updatePageInfo(...)
        bilgi(self, ...)
        if self.name == "filemanager" or self.name == "collections" or self.name == "history" then return end -- 2-remarkable.lua yazar
        susle("liste altı", function()
            if #(self.item_table or {}) == 0 or not self.page_info_text then return end
            self.page_info_text:setText(self.page_num > 1 and self.page .. " / " .. self.page_num or "")
            alt_satir(self, self.page, self.page_num)
        end)
    end
end
liste_alti(Menu)
local Secici = sinif("ui/widget/filechooser") -- klasör seçme; kendi kopyasını taşır
if Secici and rawget(Secici, "updatePageInfo") then liste_alti(Secici) end
local Anahtar = sinif("ui/widget/keyvaluepage")
if Anahtar and Anahtar._populateItems then
    local doldur = Anahtar._populateItems
    function Anahtar:_populateItems(...)
        local s = doldur(self, ...)
        susle("satırlar altı", function()
            if self.pages and self.pages > 1 and self.page_info_text then
                self.page_info_text:setText(self.show_page .. " / " .. self.pages)
                alt_satir(self, self.show_page, self.pages)
            end
        end)
        return s
    end
end

local Sira = sinif("ui/widget/sortwidget")
if Sira and Sira._populateItems then
    local doldur = Sira._populateItems
    function Sira:_populateItems(...)
        local s = doldur(self, ...)
        susle("sıralama altı", function()
            for _, ad in ipairs({ "footer_first_up", "footer_last_down" }) do if self[ad] and self[ad].hide then self[ad]:hide() end end
            if self.pages and self.pages < 2 then
                for _, ad in ipairs({ "footer_left", "footer_right" }) do if self[ad] and self[ad].hide then self[ad]:hide() end end
            end
        end)
        return s
    end
end

-- 5) Wi-Fi ağları: altta bizim pencere, adlar alt alta ------------------------------------------------------------------------------
local Ag = sinif("ui/widget/networksetting")
if Ag then
    local init = Ag.init
    function Ag:init(...)
        if P() then
            self.width = P().en()
            local n = math.max(3, #(self.network_list or {}))
            self.height = math.min(math.floor(Screen:getHeight() * 0.6), n * px(44) + px(8))
        end
        init(self, ...)
        if not P() then return end
        susle("ağlar", function()
            local g = self.popup[1]
            for _, o in ipairs(g[2].items or {}) do
                o.background = BEYAZ
                if o[1] then o[1].background = BEYAZ end
            end
            local n = #(self.network_list or {})
            local ic = VerticalGroup:new{ align = "left", P().baslik("Wi-Fi ağları", n > 0 and "Bağlanmak istediğine dokun." or "Yakında ağ bulunamadı.", P().en()), P().bosluk(8), g[2] }
            self.popup.bordersize, self.popup.padding = 0, 0
            self.popup[1] = ic
            P().yaprak(self, self.popup)
        end)
    end
end

if Ag then -- kapanınca alttaki sayfa yarım kalmasın; liste gelirken biriken dokunuşlar onu hemen kapatmasın
    local kapandi, goster = Ag.onCloseWidget, Ag.onShow
    function Ag:onCloseWidget(...)
        local s = kapandi and kapandi(self, ...)
        require("ui/uimanager"):setDirty("all", "flashui")
        return s
    end
    function Ag:onShow(...)
        pcall(function() require("device").input:inhibitInputUntil(true) end)
        if goster then return goster(self, ...) end
    end
end

local Lv = sinif("ui/widget/listview")
if Lv and Lv.onSwipe then -- ağ listesi yalnız yana kayıyordu; yukarı-aşağı da kaysın
    local yana = Lv.onSwipe
    function Lv:onSwipe(arg, g)
        if g.direction == "north" then self:nextPage(); return true end
        if g.direction == "south" and (self.show_page or 1) > 1 then self:prevPage(); return true end
        return yana(self, arg, g)
    end
end

-- 6) Yazı tipi ve "neyle açılsın": geniş, yuvarlak köşeli --------------------------------------------------------------------------------
local Tip = sinif("ui/widget/fontchooser")
if Tip then
    local init = Tip.init
    function Tip:init(...)
        self.rm_yeni = P() and true or nil
        init(self, ...)
    end
end

-- 7) Kısa bildirim: yuvarlak köşeli ------------------------------------------------------------------------------------------------------------
local Bildirim = sinif("ui/widget/notification")
if Bildirim then
    local init = Bildirim.init
    function Bildirim:init(...)
        init(self, ...)
        susle("bildirim", function() if self.frame then self.frame.radius = px(12) end end)
    end
end

-- 8) "Kitap durumu" bizim kitap sayfamız, "Hızlı okuma" bizim sayfa çubuğumuz -----------------------------------------------
local okd, Durum = pcall(require, "apps/reader/modules/readerstatus")
if okd and type(Durum) == "table" and Durum.onShowBookStatus then
    local eski = Durum.onShowBookStatus
    function Durum:onShowBookStatus(once, ...)
        local b = self.ui and self.ui.bookinfo
        if not (b and b.onShowBookInfo and package.loaded["rm_ekran"]) then return eski(self, once, ...) end
        if type(once) == "function" then once() end
        b:onShowBookInfo()
        return true
    end
end
local okg, Git = pcall(require, "apps/reader/modules/readergoto")
if okg and type(Git) == "table" and Git.onShowSkimtoDialog then
    local eski = Git.onShowSkimtoDialog
    function Git:onShowSkimtoDialog(...)
        local c = self.ui and self.ui.config
        if not (P() and c and c.onShowConfigMenu) then return eski(self, ...) end
        c:onShowConfigMenu()
        return true
    end
end
local yazi = require("gettext").translation
if type(yazi) == "table" and yazi["Discard"] == "Yok say" then -- yalnız arayüz Türkçeyken
    for a, b in pairs({ ["disconnect"] = "Bağlantıyı kes", ["edit"] = "Düzenle", ["Bookmarks"] = "Yer imleri", ["Bookmarks (%1)"] = "Yer imleri (%1)",
        ["Skim document"] = "Sayfa çubuğu", ["Skim"] = "Sayfa çubuğu", ["Search results"] = "Arama sonuçları", ["Book status"] = "Kitap bilgisi", ["File browser"] = "Kitaplarım", ["Open next file"] = "Sonraki kitabı aç", ["Delete file"] = "Kitabı sil" }) do yazi[a] = b end
end

-- 8) Notun üstündeki tarih: "2026-12-31 13:34:43 • Sayfa 1303" yerine "31 Aralık 2026, 13:34  ·  Sayfa 1303" ---------------------------
local Isaret = sinif("apps/reader/modules/readerbookmark")
if Isaret and Isaret._getDialogHeader then
    local AY = { "Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık" }
    local bas = Isaret._getDialogHeader
    function Isaret:_getDialogHeader(...)
        local t = bas(self, ...)
        if type(t) ~= "string" then return t end
        return (t:gsub("(%d%d%d%d)%-(%d%d)%-(%d%d) (%d%d:%d%d):%d%d", function(y, a, g, s_)
            return tonumber(g) .. " " .. (AY[tonumber(a)] or a) .. " " .. y .. ", " .. s_
        end):gsub(" • ", "  ·  "))
    end
end
