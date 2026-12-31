-- Uyarı ve menülerde dosya yolu, dosya adı ve teknik cümle yerine kitabın güzel adı ve sade Türkçe.
-- Yalnız ekrana yazılanı değiştirir; dosyalara dokunmaz. 2-aciliyor.lua ile çalışır. Kapatmak için bu dosyayı silin.
local BD = require("ui/bidi")
local KITAP = { epub = true, pdf = true, cbz = true, cbr = true, cbt = true, cb7 = true, fb2 = true, mobi = true, azw = true, azw3 = true,
    djvu = true, txt = true, doc = true, docx = true, rtf = true, html = true, htm = true }

local function kitap_mi(s) return KITAP[(s:match("%.(%w+)$") or ""):lower()] end
local yollar -- dosya adı -> yol: bütün kitaplar raflarda kayıtlı
local function yolu(ad)
    if not yollar then
        yollar = {}
        for _, raf in pairs(require("readcollection").coll or {}) do
            for yol in pairs(raf) do yollar[yol:match("([^/]+)$") or yol] = yol end
        end
        for asil, hafif in pairs(package.loaded["hafif_harita"] or {}) do yollar[hafif:match("([^/]+)$") or hafif] = asil end
    end
    return yollar[ad]
end
local function guzel(s) -- kitabın adı; kitap değilse nil
    if type(s) ~= "string" or not kitap_mi(s) then return end
    local A = package.loaded["rm_aciliyor"]
    if not A then return end
    local ad = s:match("([^/]+)$") or s
    local g = A.ad_yazar(s:sub(1, 1) == "/" and s or yolu(ad) or s)
    return g ~= "" and g or nil
end
local function klasor(s)
    if type(s) ~= "string" then return s end
    s = s:gsub("^/mnt/onboard/%.adds/hafif", "/mnt/onboard/Kitaplar"):gsub("^/mnt/onboard/", "")
    return (("/" .. s):gsub("/%d%d ", "/"):sub(2))
end

local gercek = false -- "Kitap bilgisi" sayfasında dosyanın gerçek adı kalsın
local function sar()
    local filename, filepath, dirpath = BD.filename, BD.filepath, BD.dirpath
    local function dene(is, asil, s, ...)
        if not gercek then
            local ok, y = pcall(is, s)
            if ok and y then return y end
        end
        return asil(s, ...)
    end
    BD.filename = function(s, ...) return dene(guzel, filename, s, ...) end
    BD.filepath = function(s, ...)
        return dene(function(x) return guzel(x) or x:match("([^/]+)$") end, filepath, s, ...)
    end
    BD.dirpath = function(s, ...) return dirpath(gercek and s or klasor(s), ...) end
end
sar()
local setup = BD.setup
if setup then
    function BD.setup(...) -- dil değişince KOReader bu işlevleri yeniden kurar
        local a = setup(...)
        sar()
        return a
    end
end
local BookInfo = require("apps/filemanager/filemanagerbookinfo")
local show = BookInfo.show
if show then
    function BookInfo:show(...)
        gercek = true
        local t = table.pack(pcall(show, self, ...))
        gercek = false
        if not t[1] then error(t[2], 0) end
        return table.unpack(t, 2, t.n)
    end
end

local ceviri = require("gettext").translation
if type(ceviri) == "table" and ceviri["Discard"] == "Yok say" then -- yalnız arayüz Türkçeyken
    for a, b in pairs({
        ["File '%1' does not exist."] = "“%1” kartta bulunamadı.",
        ["File '%1' is not supported."] = "“%1” bu cihazda açılamıyor.",
        ["File not found"] = "Kitap bulunamadı",
        ["File not found:\n%1"] = "Bulunamadı:\n%1",
        ["No reader engine for this file or invalid file."] = "Bu kitap açılamadı.\nDosyası bozuk olabilir.",
        ["Failed recognizing or parsing this file: unsupported or invalid document.\nKOReader will exit now."] = "Bu kitap açılamadı.\nUygulama şimdi kapanacak.",
        ["High memory usage!\n\nKOReader is restarting…"] = "Bellek doldu.\nHemen yeniden açılıyor…",
        ["High memory usage: %1 MB\n\nRestart KOReader?"] = "Bellek doldu (%1 MB).\nYeniden başlatılsın mı?",
        ["Screenshot saved to:"] = "Ekran görüntüsü kaydedildi",
        ["Searching… (tap to cancel)"] = "Aranıyor…\nVazgeçmek için dokun",
        ["Searching next file…"] = "Sıradaki kitap aranıyor…",
        ["Upgrading and reloading book…"] = "Kitap yenileniyor…",
        ["Do you want to open %1?"] = "“%1” açılsın mı?",
        ["Would you like to open the last document: %1?"] = "Son kitap açılsın mı?\n\n%1",
        ["Would you like to open the previous document: %1?"] = "Önceki kitap açılsın mı?\n\n%1",
        ["Would you like to read this local document?\n\n%1\n"] = "Bu kitap açılsın mı?\n\n%1\n",
        ["Delete file permanently?"] = "Kalıcı olarak silinsin mi?",
        ["This is the first file in the folder. No previous file to open."] = "Bu klasördeki ilk kitap bu.",
        ["This is the last file in the folder. No next file to open."] = "Bu klasördeki son kitap bu.",
        ["Last book is the first file in the folder. No previous file to open."] = "Bu klasördeki ilk kitap bu.",
        ["Last book is the last file in the folder. No next file to open."] = "Bu klasördeki son kitap bu.",
        ["No results in the document"] = "Bu kitapta bulunamadı",
        ["No results in table of contents"] = "İçindekilerde bulunamadı",
        ["Reading progress is not available.\nThere is no data for the last week."] = "Geçen hafta için okuma kaydı yok.",
        ["This book was previously opened on this device.\nWould you like to restore its metadata from the archive?\nDiscarded metadata will be removed from the archive."] = "Bu kitabı daha önce okumuştun.\nKaldığın yer ve işaretlerin geri gelsin mi?\n\n“Yok say” dersen eski kayıt silinir.",
        ["You've reached the end of the document.\nThe current book has been marked as finished."] = "Kitap bitti.\nOkundu olarak işaretlendi.",
        ["You've reached the end of the document.\nWhat would you like to do?"] = "Kitap bitti.\nNe yapmak istersin?",
        ["Start-up of background extraction job failed.\nPlease restart KOReader or your device."] = "Kapaklar şu an hazırlanamadı.\nCihazı yeniden başlatınca düzelir.",
        ["Pruning cache of removed books…"] = "Silinen kitapların kayıtları temizleniyor…",
        ["Looking for books to index…"] = "Kitaplara bakılıyor…",
        ["Found %1 books.\nLooking for those not already present in the cache database…"] = "%1 kitap bulundu.\nYeni olanlara bakılıyor…",
        ["No books were found that need to be indexed."] = "Bütün kitaplar hazır.",
        ["Indexing %1 / %2…\n\n%3"] = "Kapaklar hazırlanıyor\n%1 / %2\n\n%3",
        ["Processed %1 / %2 books."] = "%1 / %2 kitap hazırlandı.",
        ["Book info cache database updated."] = "Kitap kayıtları güncellendi.",
        ["Statistics database updated."] = "Okuma kayıtları güncellendi.",
        ["Syncing book statistics…"] = "Okuma kayıtları eşitleniyor…",
        ["This will take effect on next restart."] = "Yeniden başlatınca geçerli olacak.",
    }) do
        if type(ceviri[a]) ~= "table" then ceviri[a] = b end
    end
end
