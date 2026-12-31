-- İnternet penceresi: Wi-Fi'yi açıp kapatır; "Mac'ten al" Mac'teki "Kobo'ya gidecekler" klasöründeki kitapları ve sistem yeniliklerini kablosuz getirir.
-- "Kitap al": telefon kare kodu okur, bilgisayar kısa adresi ve 4 haneli kodu yazar; tarayıcıda küçük bir sayfa açılır, seçilen kitap doğrudan Kobo'ya gelir.
-- 4 haneli kod her açılışta değişir; kare kodun adresi yarım saat içinde yeniden açılırsa aynı kalır (kalan kitaplar kendiliğinden gitsin). Yirmi dakika bir şey gelmezse kendisi kapanır.
-- Yalnız sen dokununca çalışır, Wi-Fi'yi kendi açtıysa iş bitince kapatır. Kartta zaten olan kitap yeniden indirilmez, üstüne yazılmaz.
-- Mac, sertifikasının izinden tanınır (settings/rm_kablosuz.lua; bu dosya yoksa "Mac'ten al" görünmez). Mac'teki karşılığı: yükleyici/kablosuz/gonderici.py
-- İndirme ayrı süreçte yapılır, ekran donmaz. Kapatmak için bu dosyayı silin.
local KOK = os.getenv("RM_KITAPLAR") or "/mnt/onboard/Kitaplar"
local ORTAK = "Kablosuz gelenler" -- koleksiyonu söylenmemiş kitabın klasörü
local YER_KALSIN = 200 * 1024 * 1024
-- 80: bilgisayarda adresin sonuna sayı yazılmasın diye. Açılamazsa sıradaki denenir
local TELEFON_KAPI, BEKLEME = os.getenv("RM_TELEFON_KAPI") and { tonumber(os.getenv("RM_TELEFON_KAPI")) } or { 80, 8080, 47814 }, tonumber(os.getenv("RM_BEKLEME")) or 1200 -- 20 dakika kitap gelmezse biter, Wi-Fi kapanır
local TURLER = { epub = "PK", cbz = "PK", pdf = "%PDF", cbr = true, mobi = true, fb2 = true, txt = true } -- değeri: dosyanın ilk harfleri
local BAGLANMA = 75 -- saniye; Wi-Fi bu sürede bağlanmazsa vazgeçilir

local Blitbuffer = require("ffi/blitbuffer")
local DataStorage = require("datastorage")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local JSON = require("json")
local PluginShare = require("pluginshare")
local ReadCollection = require("readcollection")
local UIManager = require("ui/uimanager")
local Widget = require("ui/widget/widget")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")

local ANA = ffiUtil.realpath(DataStorage:getDataDir()) or DataStorage:getDataDir()
local DURUM = (os.getenv("RM_TMP") or "/tmp") .. "/rm_kablosuz.json"
local GELEN = ANA .. "/cache/rm_gelen"
local KAYIT = ANA .. "/rm_kablosuz.log"

local function ayar()
    local ok, t = pcall(dofile, ANA .. "/settings/rm_kablosuz.lua")
    return ok and type(t) == "table" and t.anahtar and t.iz and t or nil
end
local function oku(yol)
    local f = io.open(yol, "rb")
    if not f then return end
    local s = f:read("*a"); f:close()
    return s
end
local function yaz(yol, s) -- önce yanına, sonra yerine: okuyan yarım dosya görmesin
    local f = io.open(yol .. ".y", "wb")
    if not f then return false end
    local ok = f:write(s) and f:flush()
    pcall(ffiUtil.fsyncOpenedFile, f)
    f:close()
    return ok and os.rename(yol .. ".y", yol)
end
local function kucuk(s) return (util.trim(s):gsub("İ", "i"):gsub("I", "ı"):gsub("Ç", "ç"):gsub("Ğ", "ğ"):gsub("Ö", "ö"):gsub("Ş", "ş"):gsub("Ü", "ü"):gsub("Â", "â"):gsub("[’`´]", "'"):lower()) end

local function kendi_adresim()
    if os.getenv("RM_ADRES") then return os.getenv("RM_ADRES") end
    local u = require("socket").udp()
    u:setpeername("10.255.255.255", 9) -- hiçbir şey gönderilmez, yalnız hangi adresten çıkılacağı öğrenilir
    local ip = u:getsockname()
    u:close()
    return ip and not ip:match("^0%.") and not ip:match("^127%.") and ip or nil
end

-- 1a) ÇOCUK SÜREÇ, telefon: kare koddaki adreste sayfayı gösterir, gönderilen kitabı karta yazar ----------------------------
local SAYFA = [==[<!doctype html><html lang="tr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Kobo'ya kitap gönder</title><style>
*{box-sizing:border-box;margin:0}body{font-family:-apple-system,system-ui,sans-serif;background:#fff;color:#111;padding:36px 24px;max-width:560px;margin:auto;font-size:18px}
h1{font-size:27px;margin-bottom:6px}p{color:#555;line-height:1.4}label.f{display:flex;justify-content:space-between;align-items:center;gap:12px;border:1px solid #bbb;border-radius:14px;padding:8px 16px;margin-top:24px}
select{font:inherit;color:#111;border:0;background:#fff;text-align:right;min-height:40px;max-width:62%}
.b{display:block;width:100%;font:inherit;font-weight:600;border:1px solid #111;border-radius:14px;padding:17px;margin-top:16px;text-align:center;background:#fff;color:#111;cursor:pointer}.d{background:#111;color:#fff}
.y{display:block;width:100%;font:inherit;color:#111;background:#fff;border:1px solid #111;border-radius:14px;padding:16px;margin-top:12px}input[type=file]{position:absolute;opacity:0;width:1px;height:1px}input[type=file]:focus-visible+.b{outline:3px solid #888;outline-offset:3px}
ul{list-style:none;padding:0;margin-top:22px}li{border-bottom:1px solid #ddd;padding:14px 0}li div{display:flex;justify-content:space-between;gap:14px}li b{font-weight:500;overflow-wrap:anywhere}li i{font-style:normal;color:#555;flex:none;max-width:50%;text-align:right}
li s{display:block;height:6px;border-radius:3px;background:#ddd;margin-top:12px;text-decoration:none}li s u{display:block;height:6px;border-radius:3px;background:#111;width:0}[hidden]{display:none!important}.n{font-size:15px;margin-top:18px}.z{border:2px dashed #999;font-weight:400;color:#555;padding:34px 16px;line-height:1.5}.z u{color:#111}.z.u{border-color:#111;background:#f2f2f2}
.tb{display:flex;background:#ececec;border-radius:14px;padding:4px;margin-bottom:28px}.tb button{flex:1;font:inherit;color:#111;border:0;background:none;border-radius:11px;padding:11px;cursor:pointer}.tb .v{background:#111;color:#fff;font-weight:600}
.kt{display:flex;justify-content:space-between;gap:14px;width:100%;font:inherit;color:#111;text-align:left;border:0;border-bottom:1px solid #ddd;background:none;padding:16px 0;cursor:pointer}.kt i{font-style:normal;color:#555;flex:none}.gr{font:inherit;color:#111;background:none;border:0;padding:0 0 14px;cursor:pointer}
.c{border-left:4px solid #111;padding-left:14px;margin:22px 0;line-height:1.45;overflow-wrap:anywhere;user-select:text;-webkit-user-select:text}.c small{display:block;font-size:15px;color:#555;margin-top:4px}.al{position:sticky;bottom:0;background:#fff;padding:2px 0 14px}</style></head><body>
<div class="tb"><button id="t1" class="v" aria-pressed="true">Kitap gönder</button><button id="t2" aria-pressed="false">Notlarım</button></div><div id="N" hidden></div><div id="G">
<h1 id="h">Kobo'ya kitap gönder</h1><p id="a" role="status">Kitabı telefonunun dosyalarından seçersin. İndirdiğin kitap “Dosyalar” ya da “İndirilenler” bölümündedir.</p>
<label class="f" id="k">Koleksiyon <select id="s"><option value="">Yok</option></select></label>
<input class="y" id="y" type="text" maxlength="60" placeholder="Yeni koleksiyonun adı" aria-label="Yeni koleksiyonun adı" enterkeyhint="done" autocomplete="off" hidden>
<ul id="l"></ul><input type="file" id="d" multiple><label class="b d" for="d" id="e">Kitap seç</label><button class="b" id="t" hidden>Bitti</button>
<p class="n" id="n">WhatsApp’tan ya da postadan gelen kitabı önce dosyalarına kaydet. EPUB, PDF ve çizgi roman (CBZ, CBR) olur.</p></div><script>
const g=i=>document.getElementById(i),yol=location.pathname.replace(/\/$/,"");YENI="\n",yeniler=new Set,PC=matchMedia("(hover:hover) and (pointer:fine)").matches;let isler=[],mesgul=false,bitmis=false,koptu=false;const uyu=n=>new Promise(o=>setTimeout(o,n));
const T={vardi:"Zaten vardı",farkli:"Kobo'da başka hâli var, ona dokunulmadı",tur:"Bu tür kitap açılmaz",yer:"Kobo'da yer yetmiyor",bozuk:"Dosya bozuk görünüyor",koptu:"Gitmedi"};
fetch(yol+"/koleksiyonlar").then(r=>r.json()).then(l=>{l.forEach(x=>g("s").add(new Option(x,x)));g("s").add(new Option("+ Yeni koleksiyon",YENI))}).catch(()=>{});
g("s").onchange=()=>{const y=g("s").value==YENI;g("y").hidden=!y;if(y)g("y").focus()};
g("y").onkeydown=e=>{if(e.key=="Enter")g("y").blur()};
const yad=()=>g("y").value.normalize("NFC").replace(/\s+/g," ").trim();
g("e").onclick=e=>{if(g("s").value==YENI&&!yad()){e.preventDefault();g("a").textContent="Önce yeni koleksiyonun adını yaz.";g("y").focus()}};
function kol(){let v=g("s").value;if(v!=YENI)return[v,yeniler.has(v)];v=yad();const l=[...g("s").options].filter(o=>o.value!=YENI&&o.value),o=l.find(o=>o.value.toLocaleLowerCase("tr")==v.toLocaleLowerCase("tr"));
if(o)v=o.value;else if(v){yeniler.add(v);g("s").add(new Option(v,v),g("s").options.length-1)}g("s").value=v;g("y").value="";g("y").hidden=true;return[v,yeniler.has(v)]}
function yaz(h,a){g("h").textContent=h;g("a").textContent=a}
function satir(f){const li=document.createElement("li");li.innerHTML="<div><b></b><i></i></div><s><u></u></s>";li.querySelector("b").textContent=f.name.replace(/(\.kepub)?\.\w+$/i,"").replace(/_/g," ");li.querySelector("i").textContent="Bekliyor";g("l").append(li);
return{y:t=>li.querySelector("i").textContent=t,o:n=>li.querySelector("u").style.width=n+"%",s:()=>li.querySelector("s").remove()}}
function gonder(x,no,kac){return new Promise(ok=>{const q=new URLSearchParams({ad:x.f.name.normalize("NFC"),kol:x.k[0],yk:x.k[1]?1:0,boy:x.f.size,no,kac});
fetch(yol+"/bak?"+q).then(r=>{if(!r.ok)throw 0;return r.text()}).then(c=>{if(c!="yeni")return ok(c=="vardi"&&x.yarim?"yeni":c);x.yarim=true;const r=new XMLHttpRequest;r.open("PUT",yol+"/kitap?"+q);
r.upload.onprogress=e=>{const n=Math.floor(100*e.loaded/e.total);x.s.y(n<100?"%"+n:"Kaydediliyor");x.s.o(n)};r.onload=()=>ok(r.status==200?r.responseText:"koptu");r.onerror=r.ontimeout=()=>ok("koptu");r.send(x.f)}).catch(()=>ok("koptu"))})}
async function canli(){const c=new AbortController,z=setTimeout(()=>c.abort(),5000);try{return(await fetch(yol+"/canli",{signal:c.signal,cache:"no-store"})).ok}catch(e){return false}finally{clearTimeout(z)}}
function kopuk(){koptu=true;const v=isler.filter(x=>x.c=="yeni").length,k=isler.filter(x=>!x.c).length;isler.forEach(x=>{if(!x.c){x.s.y("Bekliyor");x.s.o(0)}});
yaz(k?(v?v+" kitap gitti, "+k+" kitap kaldı":"Kobo bağlantısı kapandı"):"Kobo bağlantıyı kapattı",k?"Kobo'da yeniden “Kitap al”a dokun. Bu sayfa açık kalsın, "+(k>1?"kalan kitaplar":"kitap")+" kendiliğinden gider. Gitmezse yeni kodu "+(PC?"yaz.":"okut."):(v?"Gönderdiğin "+(v>1?"kitaplar":"kitap")+" Kobo'nda. ":"")+"Bir kitap daha göndermek istersen Kobo'da yeniden “Kitap al”a dokun, bu sayfa açık kalsın.");
["e","k","y","t","n"].forEach(i=>g(i).hidden=true)}
function acik(){koptu=false;g("e").hidden=g("k").hidden=false;g("y").hidden=g("s").value!=YENI;if(isler.some(x=>!x.c))yurut();else yaz("Kobo yeniden bağlandı","Kitabını seçip gönderebilirsin.")}
async function yokla(){if(bitmis||mesgul||document.hidden)return;const o=await canli();if(bitmis||mesgul)return;if(o){if(koptu)acik()}else if(!koptu&&!await canli()&&!mesgul&&!bitmis)kopuk()}
(async()=>{for(;;){await uyu(koptu?3000:15000);await yokla()}})();document.addEventListener("visibilitychange",yokla);
async function yurut(){if(mesgul)return;mesgul=true;g("t").hidden=true;g("n").hidden=true;yaz("Gönderiliyor","Bu sayfayı kapatma, "+(PC?"bilgisayarın açık kalsın.":"telefonunun ekranı açık kalsın."));
for(let i=0;i<isler.length;i++){const x=isler[i];if(x.c)continue;let c;for(let n=0;n<3;n++){if(n){x.s.y("Yeniden deneniyor");x.s.o(0);await uyu(2000*n)}x.s.y("%0");c=await gonder(x,i+1,isler.length);if(c!="koptu")break}
if(c=="koptu"){mesgul=false;return kopuk()}x.c=c;x.s.y(c=="yeni"?"Kobo'da ✓":T[c]||T.koptu);x.s.s()}
mesgul=false;const n=isler.filter(x=>x.c=="yeni").length;
yaz(n?n+" kitap Kobo'nda":"Yeni kitap gitmedi",n?"Bir kitap daha gönderebilir ya da bitirebilirsin.":"Başka bir kitap seçebilirsin.");if(!PC)g("e").textContent="Bir kitap daha seç";g("e").classList.remove("d");g("t").classList.add("d");g("t").hidden=false}
function ekle(l){l=[...l];if(!l.length)return;const k=kol();for(const f of l)isler.push({f,k,s:satir(f)});yurut()}
g("d").onchange=e=>{ekle(e.target.files);e.target.value=""};
if(PC){g("a").textContent="Kitapların Kobo'ya bu sayfadan gider.";g("n").textContent="EPUB, PDF ve çizgi roman (CBZ, CBR) olur.";g("e").className="b z";g("e").innerHTML="Kitapları buraya sürükle<br>ya da <u>bilgisayarından seç</u>";g("y").after(g("d"),g("e"));
const isik=a=>g("e").classList.toggle("u",a);addEventListener("dragover",e=>{e.preventDefault();isik(true)});addEventListener("dragleave",e=>{if(!e.relatedTarget)isik(false)});
addEventListener("drop",e=>{e.preventDefault();isik(false);if(g("e").hidden)return;if(g("s").value==YENI&&!yad())return g("e").onclick(e);ekle(e.dataTransfer.files)})}
g("t").onclick=()=>{bitmis=true;fetch(yol+"/bitti",{keepalive:true,method:"POST"}).catch(()=>{});yaz("Tamam","Kitapların Kobo'nda. Bu sayfayı kapatabilirsin.");["k","y","e","t"].forEach(i=>g(i).hidden=true)};
addEventListener("beforeunload",e=>{if(mesgul)e.preventDefault()});
// Notlarım: altı çizili yerler Kobo'dan bir kez alınır; kopyalama ve dosya telefonda yapılır
let notlar=null;const el=(t,c,y)=>{const e=document.createElement(t);if(c)e.className=c;if(y!=null)e.textContent=y;return e};
const AYLAR="Ocak Şubat Mart Nisan Mayıs Haziran Temmuz Ağustos Eylül Ekim Kasım Aralık".split(" "),gun=z=>{const m=/^(\d+)-(\d+)-(\d+)/.exec(z||"");return m?+m[3]+" "+AYLAR[m[2]-1]+" "+m[1]:""},alt=x=>[x.b,gun(x.z)].filter(Boolean).join(" · ");
const metin=k=>k.ad+(k.yazar?"\n"+k.yazar:"")+"\n\n"+k.l.map(x=>(x.y?"“"+x.y+"”\n":"")+(x.n?"Notum: "+x.n+"\n":"")+alt(x)).join("\n\n").trim()+"\n";
async function kopyala(t){try{if(navigator.clipboard&&isSecureContext){await navigator.clipboard.writeText(t);return true}}catch(e){}
const a=el("textarea");a.value=t;a.readOnly=true;a.style.cssText="position:fixed;top:0;left:0;opacity:0;font-size:16px";document.body.append(a);a.focus({preventScroll:true});a.select();a.setSelectionRange(0,t.length);let o=false;try{o=document.execCommand("copy")}catch(e){}a.remove();return o}
function dugmeler(l,ad){const v=el("div","al"),b=el("button","b d",l.length>1?"Hepsini kopyala":"Kopyala"),i=el("button","b","Dosya olarak indir"),t=l.map(metin).join("\n\n");
b.onclick=async()=>{const o=await kopyala(t);b.textContent=o?"Kopyalandı ✓  Notlarına yapıştır":"Kopyalanamadı, dosya olarak indir";setTimeout(()=>b.textContent=l.length>1?"Hepsini kopyala":"Kopyala",4000)};
i.onclick=()=>{const a=el("a"),u=URL.createObjectURL(new Blob(["\ufeff"+t],{type:"text/plain;charset=utf-8"}));a.href=u;a.download=ad.replace(/[\/\\:*?"<>|]/g,"")+".txt";document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(u),6e4)};v.append(b,i);return v}
function liste(){const N=g("N");N.replaceChildren(el("h1","","Notlarım"));if(!notlar.length)return N.append(el("p","","Henüz altını çizdiğin bir yer yok. Okurken bir cümleyi seçip altını çizince burada görünür."));
N.append(el("p","","Kitabı seç, altını çizdiklerini telefonundaki ya da bilgisayarındaki notlara kopyala."));const u=el("div");u.style.marginTop="14px";for(const k of notlar){const b=el("button","kt");b.append(el("span","",k.ad),el("i","",k.l.length+" ›"));b.onclick=()=>kitap(k);u.append(b)}N.append(u,dugmeler(notlar,"Kobo notlarım"));scrollTo(0,0)}
function kitap(k){const N=g("N"),r=el("button","gr","‹ Kitaplar");r.onclick=liste;N.replaceChildren(r,el("h1","",k.ad),el("p","",k.yazar||""));for(const x of k.l){const c=el("div","c");if(x.y)c.append(el("div","",x.y));if(x.n)c.append(el("div","","Notum: "+x.n));const a=alt(x);if(a)c.append(el("small","",a));N.append(c)}N.append(dugmeler([k],k.ad));scrollTo(0,0)}
async function sekme(n){g("t1").className=n?"":"v";g("t2").className=n?"v":"";g("t1").ariaPressed=!n;g("t2").ariaPressed=!!n;g("G").hidden=n;g("N").hidden=!n;if(!n)return;if(notlar)return liste();
g("N").replaceChildren(el("h1","","Notlarım"),el("p","","Kobo'dan alınıyor…"));try{const r=await fetch(yol+"/notlar");if(!r.ok)throw 0;notlar=await r.json();if(!g("N").hidden)liste()}catch(e){g("N").replaceChildren(el("h1","","Notlarım"),el("p","","Kobo'ya ulaşılamadı. “Kitap al” ekranı açık mı, bir bak; sonra yeniden Notlarım'a dokun."))}}
g("t1").onclick=()=>sekme(false);g("t2").onclick=()=>sekme(true);
</script></body></html>]==]
-- Bilgisayar: kısa adres yazılınca önce bu açılır, doğru kod asıl sayfaya götürür
local GIRIS = [==[<!doctype html><html lang="tr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Kobo'ya kitap gönder</title><style>
*{box-sizing:border-box;margin:0}body{font-family:-apple-system,system-ui,sans-serif;background:#fff;color:#111;padding:36px 24px;max-width:460px;margin:auto;font-size:18px}h1{font-size:27px;margin-bottom:6px}p{color:#555;line-height:1.4}
input{display:block;width:100%;font:600 38px ui-monospace,Menlo,Consolas,monospace;letter-spacing:.45em;text-indent:.45em;text-align:center;color:#111;background:#fff;border:1px solid #111;border-radius:14px;padding:14px;margin-top:24px}
button{display:block;width:100%;font:inherit;font-weight:600;border:1px solid #111;border-radius:14px;padding:17px;margin-top:14px;background:#111;color:#fff;cursor:pointer}[hidden]{display:none!important}</style></head><body>
<h1>Kobo'ya kitap gönder</h1><p id="a" role="status">Kobo'nun ekranında yazan 4 haneli kodu gir.</p><form id="f"><input id="k" inputmode="numeric" maxlength="4" autocomplete="off" autofocus aria-label="4 haneli kod"><button>Devam</button></form><script>
const g=i=>document.getElementById(i);let is=false;async function gir(){const k=g("k").value;if(is)return;if(k.length!=4){g("a").textContent="Kod 4 rakamdır.";return}is=true;
try{const r=await fetch("/gir?k="+k,{method:"POST"}),c=await r.text();if(r.ok)return location.replace("/"+c);if(r.status==423){g("a").textContent="Kod 5 kez yanlış yazıldı. Kobo'da “Kitap al”ı kapatıp yeniden aç, sonra bu sayfayı yenile.";g("f").hidden=true}
else g("a").textContent="Kod yanlış, bir daha dene. Kalan hakkın: "+c}catch(e){g("a").textContent="Kobo'ya ulaşılamadı. “Kitap al” ekranı açık mı, bir bak."}is=false;g("k").value="";g("k").focus()}
g("k").oninput=()=>{g("k").value=g("k").value.replace(/\D/g,"");if(g("k").value.length==4)gir()};g("f").onsubmit=e=>{e.preventDefault();gir()};
</script></body></html>]==]
-- Ağda ad: bilgisayarda rakam yerine "kobo.local" yazılsın (mDNS; Mac, iPhone, Windows 10 ve sonrası bilir). Olmazsa rakamlı adres yeter.
-- Dönen: { ad, soket, isle = gelen sorulara cevap verir, birak = adı bırakır }; olmadıysa nil
local function agda_ad(ip)
    local socket, bit = require("socket"), require("bit")
    local ADRES, KAPI, KOKU = "224.0.0.251", 5353, os.getenv("RM_AD") or "kobo"
    local u = (socket.udp4 or socket.udp)()
    u:setoption("reuseaddr", true); pcall(u.setoption, u, "reuseport", true)
    local ok = u:setsockname("*", KAPI) and u:setoption("ip-add-membership", { multiaddr = ADRES, interface = ip }) and u:setoption("ip-multicast-if", ip)
    if not ok then u:close(); return end
    u:setoption("ip-multicast-ttl", 255); u:setoption("ip-multicast-loop", true); u:settimeout(0)
    local function iki(n) return string.char(bit.rshift(n, 8) % 256, n % 256) end
    local function kodla(ad) return (ad:gsub("([^.]+)%.?", function(x) return string.char(#x) .. x end)) .. "\0" end
    local function ad_oku(s, i) -- sıkıştırılmış adı da okur; dönen: ad, sonraki yer
        local t, son, adim = {}, nil, 0
        while true do
            local n = s:byte(i)
            adim = adim + 1
            if not n or adim > 40 then return end
            if n == 0 then return table.concat(t, "."):lower(), son or i + 1 end
            if n >= 192 then
                local b = s:byte(i + 1)
                if not b then return end
                son, i = son or i + 2, (n - 192) * 256 + b + 1
            else t[#t + 1] = s:sub(i + 1, i + n); i = i + 1 + n end
        end
    end
    local dort = ip:gsub("(%d+)%.?", function(x) return string.char(tonumber(x)) end)
    local function cevap(ad, omur, no, soru) -- soru: tek kişiye giden eski usul cevapta sorunun kendisi de yazılır
        local k = kodla(ad)
        local sinif = soru and "\0\1" or "\128\1"
        local z = "\0\0" .. iki(omur)
        return (no or "\0\0") .. "\132\0" .. iki(soru and 1 or 0) .. "\0\1\0\0\0\1" .. (soru or "")
            .. k .. "\0\1" .. sinif .. z .. "\0\4" .. dort
            .. k .. "\0\47" .. sinif .. z .. iki(#k + 3) .. k .. "\0\1\64" -- "başka tür adresim yok": tarayıcı boşuna beklemesin
    end
    local function sor(ad) u:sendto("\0\0\0\0\0\1\0\0\0\0\0\0" .. kodla(ad) .. "\0\1\0\1", ADRES, KAPI) end
    local function baskasinda(ad) -- ağda bu adı kullanan başka bir Kobo var mı
        for _ = 1, 3 do
            sor(ad)
            local bitis = socket.gettime() + 0.25
            while socket.gettime() < bitis do
                socket.select({ u }, nil, math.max(0, bitis - socket.gettime()))
                local s, nereden = u:receivefrom()
                if s and #s > 12 and s:byte(3) >= 128 and nereden ~= ip then
                    local i = 13
                    for _ = 1, s:byte(5) * 256 + s:byte(6) do local _, j = ad_oku(s, i); if not j then break end; i = j + 4 end
                    for _ = 1, s:byte(7) * 256 + s:byte(8) do
                        local a, j = ad_oku(s, i)
                        if not j or #s < j + 9 then break end
                        if a == ad and s:byte(j + 1) == 1 then return true end
                        i = j + 10 + s:byte(j + 8) * 256 + s:byte(j + 9)
                    end
                end
            end
        end
    end
    local ad
    for n = 1, 9 do
        ad = KOKU .. (n > 1 and n or "") .. ".local"
        if not baskasinda(ad) then break end
        if n == 9 then u:close(); return end
    end
    if not u:sendto(cevap(ad, 120), ADRES, KAPI) then u:close(); return end -- ağ buna izin vermiyor: yalnız rakamlı adres gösterilir
    u:sendto(cevap(ad, 120), ADRES, KAPI)
    return { ad = ad, soket = u, isle = function()
        for _ = 1, 20 do
            local s, kim, kapi = u:receivefrom()
            if not s then return end
            if #s > 12 and s:byte(3) < 128 then
                local i, bizim, soru = 13, false, nil
                for _ = 1, math.min(20, s:byte(5) * 256 + s:byte(6)) do
                    local a, j = ad_oku(s, i)
                    if not j or #s < j + 3 then break end
                    local tur = s:byte(j) * 256 + s:byte(j + 1)
                    if a == ad and (tur == 1 or tur == 28 or tur == 255) then bizim = true; soru = soru or kodla(ad) .. s:sub(j, j + 3) end
                    i = j + 4
                end
                if bizim and kapi == KAPI then u:sendto(cevap(ad, 120), ADRES, KAPI)
                elseif bizim then u:sendto(cevap(ad, 10, s:sub(1, 2), soru), kim, kapi) end
            end
        end
    end, birak = function() u:sendto(cevap(ad, 0), ADRES, KAPI); u:close() end }
end
local function telefon_cocuk(is)
    local socket = require("socket")
    local C = require("ffi").C
    pcall(function() require("ffi").cdef("int getppid(void);") end)
    local ust = C.getppid()
    local d, son = { asama = "bekliyor", gelen = {}, kip = "telefon" }, 0
    local function bildir(hemen)
        if not hemen and socket.gettime() - son < 1 then return end
        son = socket.gettime()
        if C.getppid() ~= ust then C._exit(0) end
        yaz(DURUM, JSON.encode(d))
    end
    local function kayda(...) -- ad ve adres yazılmaz
        local t = { os.date("%d.%m %H:%M:%S"), "telefon" }
        for _, x in ipairs({ ... }) do t[#t + 1] = tostring(x) end
        yaz(KAYIT, ((oku(KAYIT) or "") .. table.concat(t, " ") .. "\n"):sub(-20000))
    end
    local function bitir(hata) d.asama, d.hata = "bitti", hata; os.execute("sync"); kayda("bitti", #d.gelen, hata or ""); bildir(true) end
    lfs.mkdir(ANA .. "/cache"); lfs.mkdir(GELEN)
    for ad in lfs.dir(GELEN) do if ad ~= "." and ad ~= ".." then os.remove(GELEN .. "/" .. ad) end end

    local ip = kendi_adresim()
    if not ip then return bitir("ag") end
    local f = assert(io.open("/dev/urandom", "rb"))
    local kod = f:read(12):gsub(".", function(h) return string.format("%02x", h:byte()) end)
    kod = is.onceki or kod -- az önce kapandıysa aynı adres: telefonda açık duran sayfa kalan kitapları kendisi gönderir
    d.anahtar = kod
    local a1, a2, a3 = f:read(3):byte(1, 3)
    f:close()
    d.kod = string.format("%04d", (a1 * 65536 + a2 * 256 + a3) % 10000) -- bilgisayarda elle yazılan
    local hak, dinle, ok, neden, kapi = 5, nil, nil, nil, nil
    for tur = 1, 12 do -- pencere kapatılıp hemen açılınca önceki bağlantı birkaç saniye daha yeri tutabilir
        for _, k in ipairs(TELEFON_KAPI) do
            dinle = (socket.tcp4 or socket.tcp)() -- tcp() yeri bağlanınca açar, reuseaddr işlemez
            dinle:setoption("reuseaddr", true)
            ok, neden = dinle:bind(ip, k)
            if ok then ok, neden = dinle:listen(16) end
            if ok then kapi = k; break end
            dinle:close()
        end
        if ok or tur == 12 then break end
        socket.sleep(0.5)
    end
    if not ok then kayda("dinlenemedi", neden); return bitir("telefon") end
    dinle:settimeout(0)
    d.kisa = ip .. (kapi ~= 80 and ":" .. kapi or "")
    d.url = "http://" .. d.kisa .. "/" .. kod
    local iyi_ad, isim = pcall(agda_ad, ip)
    if not iyi_ad then kayda("ad alınamadı", isim); isim = nil end
    if isim then d.isim = isim.ad .. (kapi ~= 80 and ":" .. kapi or "") end
    bildir(true)

    local suren, tamam, hareket = nil, false, socket.gettime()
    local function coz(t) return (t:gsub("+", " "):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end
    local function temiz(ad)
        local iyi, n = pcall(function() return require("ffi/utf8proc").normalize_NFC(ad) end)
        ad = (iyi and n or ad):gsub("[/\\:*\"<>|%c]", "_"):gsub("?", ""):gsub("  +", " "):gsub("^[%s.]+", ""):gsub("%s+$", "")
        if #ad > 200 then -- kart en çok 255 harf alır; uzantı kalsın, harf ortadan bölünmesin
            local uz = ad:match("%.kepub%.%w+$") or ad:match("%.%w+$") or ""
            ad = require("util").fixUtf8(ad:sub(1, 200 - #uz), "") .. uz
        end
        return ad
    end
    local function karar(q) -- bu kitap alınır mı
        local ad = temiz(q.ad or "")
        local tur = (ad:match("%.(%w+)$") or ""):lower()
        local boy = tonumber(q.boy)
        if not TURLER[tur] or not ad:match("^.+%.%w+$") or not boy or boy < 1 or boy ~= math.floor(boy) then return "tur", ad end
        local var = is.kartta[ad]
        if var then return var.boy == boy and "vardi" or "farkli", ad, boy, tur, var.yol end
        local yer = util.diskUsage(ANA)
        if boy > 2 ^ 31 or yer and yer.available and yer.available < boy + YER_KALSIN then return "yer", ad end
        return "yeni", ad, boy, tur
    end
    local function islet(c) -- bir bağlantı; beklerken yield
        local tampon = ""
        local function al()
            local p, hata, yarim = c:receive(65536)
            p = p or yarim
            if p and #p > 0 then return p end
            if hata == "timeout" then coroutine.yield("oku"); return al() end
            return nil
        end
        local function cevap(no, govde, tur, ek)
            local s = "HTTP/1.1 " .. no .. " .\r\nContent-Type: " .. (tur or "text/plain") .. "; charset=utf-8\r\nContent-Length: " .. #govde
                .. "\r\nConnection: close\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY\r\n" .. (ek or "") .. "\r\n" .. govde
            local i = 1
            while i <= #s do
                local n, hata, yarim = c:send(s, i)
                i = (n or yarim or i - 1) + 1
                if not n and hata ~= "timeout" then return end
                if i <= #s then coroutine.yield("yaz") end
            end
        end
        while not tampon:find("\r\n\r\n", 1, true) do
            local p = al()
            if not p or #tampon > 16384 then return end
            tampon = tampon .. p
        end
        local bas, son_ = tampon:find("\r\n\r\n", 1, true)
        local ust_bilgi = tampon:sub(1, bas + 1)
        tampon = tampon:sub(son_ + 1)
        local is_, hedef = ust_bilgi:match("^(%u+) (%S+) HTTP/1")
        local kim = (ust_bilgi:lower():match("\r\nhost:%s*([^\r]+)") or ""):gsub("%s+$", "")
        local tanidik = kim == d.kisa or d.isim and kim == d.isim
        if hedef == "/" or (hedef or ""):match("^/gir%?") then
            if not tanidik then return cevap("404", "") end -- başka bir site üzerinden gelinmesin
            if hedef == "/" then
                if is_ == "GET" then hareket = socket.gettime(); return cevap("200", GIRIS, "text/html") end
                return cevap("404", "")
            end
            if is_ ~= "POST" then return cevap("404", "") end
            if hak < 1 then return cevap("423", "") end
            if hedef == "/gir?k=" .. d.kod then hareket = socket.gettime(); return cevap("200", kod) end
            hak = hak - 1
            if hak < 1 then d.kilit = true; kayda("kod kilitlendi"); bildir(true); return cevap("423", "") end
            return cevap("403", tostring(hak))
        end
        local k, y, sorgu = (hedef or ""):match("^/(%x+)(/?%w*)%??(.*)$")
        if k ~= kod and is_ == "GET" and tanidik and #(k or "") == 24 and y == "" then -- tarayıcı geçen seferki sayfayı hatırlamış: boş sayfa yerine kod sorulsun
            return cevap("302", "", nil, "Location: /\r\n")
        end
        if k ~= kod then return cevap("404", "") end -- kodu bilmeyen sayfayı da göremez
        if is_ == "GET" and y == "/canli" then return cevap("200", "") end -- sayfa "orada mısın" diye sorar; süreyi uzatmaz
        hareket = socket.gettime()
        local q = {}
        for a, b in sorgu:gmatch("([^&=]+)=([^&]*)") do q[a] = coz(b) end
        if q.kol then q.kol = util.trim(q.kol:gsub("%c", " ")); if #q.kol > 240 then q.kol, q.yk = "", nil end end
        if is_ == "GET" and (y == "" or y == "/") then return cevap("200", SAYFA, "text/html") end
        if is_ == "GET" and y == "/koleksiyonlar" then return cevap("200", #is.adlar > 0 and JSON.encode(is.adlar) or "[]", "application/json") end
        if is_ == "GET" and y == "/notlar" then -- altı çizili yerler (2-notlar.lua); ara kayıt burada yazılmaz, burası ayrı süreç
            local nt = package.loaded["rm_notlar"]
            local iyi, l = pcall(nt and nt.hepsi or function() return {} end, true)
            if not iyi then kayda("notlar", l); return cevap("500", "") end
            return cevap("200", #l > 0 and JSON.encode(l) or "[]", "application/json")
        end
        if is_ == "POST" and y == "/bitti" then cevap("200", ""); tamam = true; return end
        if is_ == "GET" and y == "/bak" then
            local s, ad, _, _, yol = karar(q)
            local listede = false
            for _, x in ipairs(d.gelen) do listede = listede or x.ad == ad end
            if (s == "vardi" or s == "farkli") and not listede then
                d.gelen[#d.gelen + 1] = { ad = ad, yol = s == "vardi" and yol or nil, kol = q.kol, yeni_kol = q.yk == "1" or nil, durum = s }
            end
            if s ~= "yeni" and (tonumber(q.no) or 1) >= (tonumber(q.kac) or 1) and not suren then d.asama = "bekliyor" end -- sıradaki sonuncusu gönderilmeyecek
            bildir(true)
            return cevap("200", s)
        end
        if is_ ~= "PUT" or y ~= "/kitap" then return cevap("404", "") end
        local s, ad, boy, tur = karar(q)
        if s ~= "yeni" then return cevap("200", s) end
        if tonumber(ust_bilgi:lower():match("\r\ncontent%-length:%s*(%d+)")) ~= boy then return cevap("400", "") end
        if suren then return cevap("409", "") end
        suren = c
        d.asama, d.ad, d.no, d.kac, d.toplam, d.alinan = "geliyor", ad, tonumber(q.no) or 1, tonumber(q.kac) or 1, boy, 0
        bildir(true)
        local gecici, t0 = GELEN .. "/telefon.part", socket.gettime()
        local f_ = io.open(gecici, "wb")
        local n, ilk, neden_ = 0, "", nil
        local p = tampon ~= "" and tampon or f_ and al()
        while f_ and p do
            p = p:sub(1, boy - n)
            if #ilk < 4 then ilk = ilk .. p:sub(1, 4) end
            if not f_:write(p) then neden_ = "yer"; break end
            n = n + #p
            d.alinan, hareket = n, socket.gettime()
            bildir()
            if n >= boy then break end
            p = al()
        end
        if f_ then f_:flush(); pcall(ffiUtil.fsyncOpenedFile, f_); f_:close() else neden_ = "yer" end
        suren = nil
        if not neden_ and n ~= boy then neden_ = "koptu" end
        if not neden_ and type(TURLER[tur]) == "string" and ilk:sub(1, #TURLER[tur]) ~= TURLER[tur] then neden_ = "bozuk" end
        if not neden_ then
            local klasor = is.klasor[kucuk(q.kol or "")] or KOK .. "/" .. ORTAK
            if lfs.attributes(klasor, "mode") ~= "directory" then lfs.mkdir(klasor) end
            local yol = klasor .. "/" .. ad
            if lfs.attributes(yol, "mode") or not os.rename(gecici, yol) then neden_ = "yer"
            else
                is.kartta[ad] = { yol = yol, boy = boy }
                d.gelen[#d.gelen + 1] = { ad = ad, yol = yol, kol = q.kol, yeni_kol = q.yk == "1" or nil, durum = "yeni" }
            end
        end
        if neden_ then os.remove(gecici) end
        kayda(neden_ or "geldi", n, "bayt", math.floor(socket.gettime() - t0), "sn")
        if d.no >= d.kac or neden_ == "koptu" then d.asama = "bekliyor" end
        bildir(true)
        cevap("200", neden_ or "yeni")
    end

    local isler = {} -- c -> { co, bekler, z }
    while not tamam do
        local okur, yazar = { dinle, isim and isim.soket or nil }, {}
        for c, i in pairs(isler) do if i.bekler == "yaz" then yazar[#yazar + 1] = c else okur[#okur + 1] = c end end
        local r, w = socket.select(okur, yazar, 1)
        local simdi = socket.gettime()
        local function surdur(c)
            local i = isler[c]
            i.z = simdi
            local iyi, x = coroutine.resume(i.co, c)
            if not iyi then kayda("hata", x) end
            if coroutine.status(i.co) == "dead" then
                if suren == c then suren = nil; d.asama = "bekliyor" end
                isler[c] = nil; c:close()
            else i.bekler = x end
        end
        for _, c in ipairs(r) do
            if isim and c == isim.soket then
                local iyi, hata = pcall(isim.isle)
                if not iyi then kayda("ad", hata); isim.soket:close(); isim = nil end
            elseif c == dinle then
                local y = dinle:accept()
                local say = 0
                for _ in pairs(isler) do say = say + 1 end
                if y and say >= 16 then y:close()
                elseif y then y:settimeout(0); isler[y] = { co = coroutine.create(islet), bekler = "oku", z = simdi } end
            elseif isler[c] then surdur(c) end
        end
        for _, c in ipairs(w) do if isler[c] then surdur(c) end end
        for c, i in pairs(isler) do
            if simdi - i.z > 25 then
                if suren == c then suren = nil; d.asama = "bekliyor"; os.remove(GELEN .. "/telefon.part"); kayda("koptu") end
                isler[c] = nil; c:close()
            end
        end
        if not suren and d.asama == "geliyor" and simdi - hareket > 20 then d.asama = "bekliyor" end -- telefon sıradakini göndermedi
        if not suren and simdi - hareket > BEKLEME then break end
        bildir()
    end
    dinle:close()
    if isim then pcall(isim.birak) end
    bitir()
end

-- 1b) ÇOCUK SÜREÇ, Mac: Mac'i bulur, indirir. Ekrana ve ayarlara dokunmaz; ne yaptığını DURUM dosyasına yazar ------------------------
local function cocuk(A, is)
    local socket, ssl = require("socket"), require("ssl")
    local ust
    pcall(function() require("ffi").cdef("int getppid(void);") end)
    local C = require("ffi").C
    ust = C.getppid()
    local d, kayit, son = { asama = "ariyor", gelen = {} }, {}, 0
    local function bildir(hemen)
        if not hemen and socket.gettime() - son < 1 then return end
        son = socket.gettime()
        if C.getppid() ~= ust then C._exit(0) end -- KOReader kapandı: karta yazmayı bırak
        yaz(DURUM, JSON.encode(d))
    end
    local function not_al(...)
        local t = { os.date("%d.%m %H:%M:%S") }
        for _, x in ipairs({ ... }) do t[#t + 1] = tostring(x) end
        kayit[#kayit + 1] = table.concat(t, " ")
    end
    local adres
    local function baglan(ip)
        local s = socket.tcp()
        s:settimeout(6)
        local ok, neden = s:connect(ip, A.kapi)
        if not ok then s:close(); return nil, neden end
        local c
        c, neden = ssl.wrap(s, { mode = "client", protocol = "any", options = { "all", "no_sslv2", "no_sslv3", "no_tlsv1", "no_tlsv1_1" }, verify = "none" })
        if not c then s:close(); return nil, neden end
        c:settimeout(15)
        ok, neden = c:dohandshake()
        if not ok then c:close(); return nil, neden end
        -- anahtar gönderilmeden önce: karşıdaki gerçekten bizim Mac mi (saat yanlış olsa da çalışsın diye tarihine bakılmaz)
        local k = c:getpeercertificate()
        if not k or k:digest("sha256"):lower() ~= A.iz then c:close(); return nil, "yabancı" end
        return c
    end
    local function iste(yol, govde, alici) -- alici: gelen parçaları alan işlev; yoksa cevap metin olarak döner
        local c, neden = baglan(adres)
        if not c then return nil, neden end
        c:send((govde and "POST " or "GET ") .. yol .. " HTTP/1.0\r\nX-Anahtar: " .. A.anahtar .. "\r\nContent-Length: " .. #(govde or "") .. "\r\n\r\n" .. (govde or ""))
        local ilk = c:receive("*l")
        local kod, boy = tonumber((ilk or ""):match("^HTTP/%S+ (%d+)")), nil
        while kod do
            local l = c:receive("*l")
            if not l then kod = nil; break end
            if l == "" then break end
            boy = tonumber(l:lower():match("^content%-length:%s*(%d+)")) or boy
        end
        if not kod or not boy then c:close(); return nil, "koptu" end
        if kod ~= 200 then c:close(); return nil, "kod " .. kod end
        local t, kalan = {}, boy
        while kalan > 0 do
            local p, hata, yarim = c:receive(math.min(65536, kalan))
            p = p or yarim
            if not p or p == "" then c:close(); return nil, hata or "koptu" end
            kalan = kalan - #p
            if alici then
                local ok, e = alici(p)
                if not ok then c:close(); return nil, e end
            else
                t[#t + 1] = p
            end
            if hata and kalan > 0 then c:close(); return nil, hata end
        end
        c:close()
        return alici and boy or table.concat(t)
    end
    local function bul() -- önce son bilinen adres, sonra ev ağındaki bu kapısı açık cihazlar
        local denenecek = {}
        if is.adres then denenecek[1] = is.adres end
        if A.adres then denenecek[#denenecek + 1] = A.adres end -- deneme
        local neden = "yok"
        local function dene(ip)
            local c, n = baglan(ip)
            if c then c:close(); adres = ip; return true end
            not_al("denendi", n) -- adres kayda geçmez
            if n == "yabancı" then neden = n end
        end
        for _, ip in ipairs(denenecek) do if dene(ip) then return true end end
        if A.adres then return false, neden end
        local ben = kendi_adresim()
        local on = ben and ben:match("^(%d+%.%d+%.%d+%.)%d+$")
        if not on then return false, "ağ yok" end
        for tur = 1, 3 do
            for bas = 1, 254, 64 do
                local bekleyen, ipler = {}, {}
                for i = bas, math.min(254, bas + 63) do
                    if on .. i ~= ben then
                        local s = socket.tcp()
                        s:settimeout(0)
                        s:connect(on .. i, A.kapi)
                        bekleyen[#bekleyen + 1], ipler[s] = s, on .. i
                    end
                end
                local bitis, acik = socket.gettime() + 0.4 + tur * 0.4, {}
                while #bekleyen > 0 and socket.gettime() < bitis do
                    local _, hazir = socket.select(nil, bekleyen, math.max(0, bitis - socket.gettime()))
                    if #hazir == 0 then break end
                    for _, s in ipairs(hazir) do
                        if s:getpeername() then acik[#acik + 1] = ipler[s] end
                        for k, b in ipairs(bekleyen) do if b == s then table.remove(bekleyen, k); break end end
                    end
                end
                for s in pairs(ipler) do s:close() end
                for _, ip in ipairs(acik) do if dene(ip) then return true end end
                bildir()
            end
        end
        return false, neden
    end
    local function indir(yol, hedef, boy, ilerledi)
        local f = io.open(hedef, "wb")
        if not f then return nil, "yazılamadı" end
        local n = 0
        local ok, neden = iste(yol, nil, function(p)
            if not f:write(p) then return nil, "yazılamadı" end
            n = n + #p
            ilerledi(#p)
            return true
        end)
        if ok then f:flush(); pcall(ffiUtil.fsyncOpenedFile, f) end
        f:close()
        if ok and (n ~= boy or lfs.attributes(hedef, "size") ~= boy) then ok, neden = nil, "eksik geldi" end
        if not ok then os.remove(hedef) end
        return ok, neden
    end
    local function bitir(hata)
        if hata then d.hata = hata; not_al("hata:", hata) end
        not_al("bitti, gelen", #d.gelen)
        local s = table.concat(kayit, "\n") .. "\n"
        local eski = oku(KAYIT) or ""
        if adres and iste("/kayit", eski .. s) then os.remove(KAYIT) -- kayıt Mac'e geçti
        else yaz(KAYIT, (eski .. s):sub(-20000)) end
        d.asama = "bitti"
        bildir(true)
    end

    lfs.mkdir(ANA .. "/cache"); lfs.mkdir(GELEN)
    for ad in lfs.dir(GELEN) do if ad ~= "." and ad ~= ".." then os.remove(GELEN .. "/" .. ad) end end
    bildir(true)
    local ok, neden = bul()
    if not ok then return bitir(neden == "yabancı" and "yabanci" or neden == "ağ yok" and "ag" or "mac_yok") end
    d.adres = adres
    local s
    s, neden = iste("/liste")
    if not s then return bitir(neden == "kod 403" and "yabanci" or "koptu") end
    local tamam, l = pcall(JSON.decode, s)
    if not tamam or type(l) ~= "table" or type(l.kitaplar) ~= "table" then return bitir("koptu") end

    -- sistem yenilikleri: yalnız farklı olan dosyalar
    local sha = require("ffi/sha2").sha256
    local sis, toplam = {}, 0
    for y, x in pairs(l.sistem or {}) do
        if not (y:match("^patches/[^/]+$") or y:match("^icons/[^/]+$") or y:match("^data/[^/]+$")) or y:find("..", 1, true) then return bitir("koptu") end
        if lfs.attributes(ANA .. "/" .. y, "size") ~= x[1] or sha(oku(ANA .. "/" .. y) or "") ~= x[2] then
            sis[#sis + 1] = { y = y, boy = x[1], ozet = x[2] }
            toplam = toplam + x[1]
        end
        bildir()
    end
    table.sort(sis, function(a, b) return a.y < b.y end)
    local al = {}
    for _, k in ipairs(l.kitaplar) do
        k.ad = tostring(k.ad):gsub("[/\\:*\"<>|?%c]", "_")
        local var = is.kartta[k.ad]
        if var then -- adı aynı: boyu da aynıysa zaten var; değilse eskisine dokunulmaz, kullanıcıya söylenir
            k.var, k.farkli = var.yol, var.boy ~= k.boy or nil
        else
            toplam = toplam + k.boy
        end
        al[#al + 1] = k
    end
    d.asama, d.kac, d.toplam, d.alinan, d.no = "geliyor", #al, toplam, 0, 0
    local yer = util.diskUsage(ANA)
    if yer and yer.available and yer.available < toplam + YER_KALSIN then return bitir("yer") end
    local function ilerledi(n) d.alinan = d.alinan + n; bildir() end

    for i, k in ipairs(al) do
        d.no, d.ad = i, k.ad
        bildir(true)
        local hedef, oldu = k.var, false
        if k.farkli then
            d.gelen[#d.gelen + 1] = { ad = k.ad, durum = "farkli" }
            not_al("kartta farklısı var")
        elseif k.var then
            oldu = true
        else
            local klasor = is.klasor[kucuk(k.koleksiyon or "")] or KOK .. "/" .. ORTAK
            if lfs.attributes(klasor, "mode") ~= "directory" then lfs.mkdir(klasor) end
            local gecici = GELEN .. "/" .. i .. ".part"
            local t0 = socket.gettime()
            local dolu = lfs.attributes(klasor .. "/" .. k.ad, "mode") ~= nil -- adı yalnız büyük küçük harfte ayrılan: kart ikisini aynı sayar
            if dolu then
                neden = "kod 404"
                d.gelen[#d.gelen + 1] = { ad = k.ad, durum = "farkli" }
            end
            for kez = 1, dolu and 0 or 3 do -- kısa kopmalarda baştan
                local bas = d.alinan
                oldu, neden = indir("/kitap/" .. k.id, gecici, k.boy, ilerledi)
                if oldu or neden == "yazılamadı" or neden == "kod 404" then break end
                d.alinan = bas
                not_al("yeniden", kez, neden)
                socket.sleep(2)
            end
            if oldu then
                hedef = klasor .. "/" .. k.ad
                oldu = os.rename(gecici, hedef)
                not_al("geldi", k.boy, "bayt", math.floor(socket.gettime() - t0), "sn", oldu)
                if not oldu then return bitir("yazilamadi") end
            elseif neden ~= "kod 404" then -- 404: kitap bu arada klasörden kaldırıldı, sıradakine geç
                return bitir(neden == "yazılamadı" and "yazilamadi" or "koptu")
            end
        end
        if oldu then
            d.gelen[#d.gelen + 1] = { ad = k.ad, yol = hedef, kol = k.koleksiyon, durum = k.var and "vardi" or "yeni" }
            bildir(true) -- önce bizde kayıtlı olsun, sonra Mac kaldırsın
            iste("/geldi/" .. k.id, "")
        end
    end

    -- hepsi eksiksiz inmeden tek dosya değişmez; eskileri rm_onceki'de durur
    if #sis > 0 then
        d.ad = "Sistem güncellemesi"
        bildir(true)
        for i, x in ipairs(sis) do
            local g = GELEN .. "/s" .. i
            ok, neden = indir("/sistem/" .. x.y, g, x.boy, ilerledi)
            if not ok then return bitir("koptu") end
            if sha(oku(g) or "") ~= x.ozet then return bitir("koptu") end
        end
        d.asama = "kuruyor"
        bildir(true)
        local yeniler = {}
        for i, x in ipairs(sis) do yeniler[i] = { y = x.y, kaynak = GELEN .. "/s" .. i } end
        local E = package.loaded["rm_emniyet"] -- 1-emniyet.lua: eskisini saklar, yarım kalırsa geri döner
        if not E or not E.kur(yeniler) then return bitir("yazilamadi") end
        d.yenilik = #sis
        not_al("yenilik", #sis)
    end
    os.execute("sync")
    bitir()
end

-- 2) Ekran -----------------------------------------------------------------------------------------------------------------
local is -- süren iş: { pid, d = son durum, pencere, wifi = biz açtık, ui }
local function P() return package.loaded["rm_pencere"] end
local function ag() return require("ui/network/manager") end
local function wifi_acik() local ok, a = pcall(function() return ag():isWifiOn() end); return ok and a end
local HATA = {
    wifi = { "Wi-Fi'ye bağlanamadı", "Ev internetin açık mı, Kobo ona yakın mı, bir bak." },
    ag = { "Wi-Fi'ye bağlanamadı", "Ev internetin açık mı, Kobo ona yakın mı, bir bak." },
    mac_yok = { "Mac bulunamadı", "Mac açık ve uyanık olsun, ikisi de aynı Wi-Fi'de olsun." },
    yabanci = { "Mac bu Kobo'yu tanımadı", "Bir kez kabloyla bağlayıp eşleştirmek gerekiyor." },
    koptu = { "Bağlantı koptu", "Gelenler duruyor. Yeniden denersen kaldığı kitaptan sürer." },
    telefon = { "Kitap almaya hazırlanamadı", "Kobo'yu kapatıp açtıktan sonra yeniden dene." },
    yer = { "Kobo'da yer yetmiyor", "Biraz yer açıp yeniden dene." },
    yazilamadi = { "Karta yazılamadı", "Kobo'yu kapatıp açtıktan sonra yeniden dene." },
}
local function sade_ad(ad) return (ad:gsub("%.kepub%.epub$", ""):gsub("%.%w+$", ""):gsub("_", " "):gsub("  +", " ")) end

local Gidis = Widget:extend{} -- başlık, kalan, çubuk, kitabın adı: her yenilemede o anki durumu çizer
function Gidis:getSize() return Geom:new{ w = self.width, h = P().px(112) } end
function Gidis:paintTo(bb, x, y)
    local p, d, px = P(), is and is.d or {}, P().px
    local bas, alt, oran, ad = "Wi-Fi'ye bağlanıyor", "Birkaç saniye sürer", 0, ""
    if d.asama == "ariyor" then bas, alt = "Mac aranıyor", "Mac açık ve aynı Wi-Fi'de olsun"
    elseif d.asama == "kuruyor" then bas, alt, oran, ad = "Sistem güncelleniyor", "Birkaç saniye sürer", 1, "Kobo'yu kapatma"
    elseif d.asama == "geliyor" then
        bas, ad = is.kip == "telefon" and "Kitap geliyor" or "Mac'ten geliyor", sade_ad(d.ad or "")
        oran = d.toplam > 0 and math.min(1, d.alinan / d.toplam) or 1
        alt = d.kac > 0 and math.max(1, d.no) .. " / " .. d.kac or ""
        local gecen = is.bas and os.time() - is.bas or 0
        if is.kip ~= "telefon" and gecen >= 5 and d.alinan > 0 and oran < 1 then
            local kalan = gecen * (1 - oran) / oran
            alt = alt .. (alt ~= "" and "  ·  " or "") .. (kalan < 60 and "bir dakikadan az kaldı" or "yaklaşık " .. math.ceil(kalan / 60) .. " dakika kaldı")
        end
    end
    local function s(t, boy, renk, yy, kalin) if t ~= "" then local w = p.yazi(t, boy, renk, self.width, kalin); w:paintTo(bb, x, y + yy); w:free() end end
    s(bas, 21, Blitbuffer.COLOR_BLACK, 0, true)
    s(alt, 15, Blitbuffer.COLOR_GRAY_4, px(31))
    local k = px(6)
    bb:paintRoundedRect(x, y + px(62), self.width, k, Blitbuffer.COLOR_LIGHT_GRAY, px(3))
    local dolu = math.floor(self.width * oran)
    if dolu > k then bb:paintRoundedRect(x, y + px(62), dolu, k, Blitbuffer.COLOR_BLACK, px(3)) end
    s(ad, 19, Blitbuffer.COLOR_BLACK, px(80))
end

local function durum_oku(i)
    local ok, d = pcall(function() return JSON.decode(oku(DURUM)) end)
    if ok and type(d) == "table" and d.asama then i.d = d end
end
local bak
local onceki -- son telefon oturumunun adresi; yarım saat içinde yeniden açılırsa aynısı kullanılır
local function birak() -- işin bütün izlerini kaldırır; her çıkış buradan geçer
    local i = is
    is = nil
    if not i then return end
    UIManager:unschedule(bak)
    if i.pid then
        durum_oku(i)
        for _ = 1, 60 do -- yenilikler tam yerine konurken kesilmez, birkaç saniye beklenir
            if i.d.asama ~= "kuruyor" or ffiUtil.isSubProcessDone(i.pid) then break end
            ffiUtil.usleep(250000)
            durum_oku(i)
        end
        ffiUtil.terminateSubProcess(i.pid)
        ffiUtil.isSubProcessDone(i.pid, true)
        durum_oku(i) -- son saniyede gelen kitap da sayılsın
    end
    if i.d.anahtar and not i.d.kilit then onceki = { kod = i.d.anahtar, z = os.time() } end
    PluginShare.pause_auto_suspend = i.uyku
    if i.pencere then i.pencere:kapat() end
    os.remove(DURUM)
    os.remove(GELEN .. "/telefon.part")
    if i.wifi then
        local ok, hata = pcall(function() ag():disableWifi(nil, true) end)
        if not ok then logger.warn("kablosuz, Wi-Fi kapanmadı:", hata) end
    end
    return i
end

-- gelenleri koleksiyona koy, ana sayfaya ekle. Koleksiyon adı bulunamazsa kitabı listede işaretler
local function yerlestir(gelen, sessiz)
    local adlar, degisen, yollar = {}, {}, {}
    for ad in pairs(ReadCollection.coll) do adlar[kucuk(ad)] = ad end
    for _, x in ipairs(gelen) do
        if x.yol then
            yollar[#yollar + 1] = { yol = x.yol }
            local k = x.kol and x.kol ~= "" and adlar[kucuk(x.kol)]
            if not k and x.yeni_kol and x.kol ~= "" then -- telefonda "Yeni koleksiyon" diye yazılan ad
                k = x.kol
                ReadCollection:addCollection(k)
                adlar[kucuk(k)], degisen[k] = k, true
            end
            if k then
                if not ReadCollection:isFileInCollection(x.yol, k) then ReadCollection:addItem(x.yol, k); degisen[k] = true end
                x.yazi = k
            elseif x.kol and x.kol ~= "" then
                x.yazi = "“" .. x.kol .. "” koleksiyonu yok"
            end
        end
    end
    if next(degisen) then ReadCollection:write(degisen) end
    local Y = package.loaded["rm_yeni"]
    if Y and #yollar > 0 then Y.bak(); Y.goruldu(yollar) end
    local fm = require("apps/filemanager/filemanager").instance
    if not sessiz and fm and fm.file_chooser and #yollar > 0 then fm.file_chooser:refreshPath() end
end

local al
local function sonuc(i)
    local d, p_ = i.d, P()
    local ok, hata = pcall(yerlestir, d.gelen or {})
    if not ok then logger.warn("kablosuz, yerleştirme:", hata) end
    local en, p = p_.en(), p_.pencere{ name = "rm_kablosuz_sonuc" }
    local yeni, l = 0, {}
    for _, x in ipairs(d.gelen or {}) do if x.durum == "yeni" then yeni = yeni + 1 end end
    local h = d.hata and (HATA[d.hata] or HATA.koptu)
    local bas = h and h[1] or yeni > 0 and yeni .. " kitap geldi" or d.yenilik and "Sistem güncellendi" or (#(d.gelen or {}) > 0 or i.kip) and "Yeni kitap gelmedi" or "Bekleyen kitap yok"
    local alt = h and h[2] or i.wifi and "Wi-Fi kapandı" or ""
    if not h and #(d.gelen or {}) == 0 and not d.yenilik and not i.kip then alt = "Mac'teki “Kobo'ya gidecekler” klasörü boş." end
    if h then l[1] = p_.baslik(bas, nil, en); l[2] = p_.yazi(alt, 16, Blitbuffer.COLOR_GRAY_4, en)
    else l[1] = p_.baslik(bas, alt, en) end
    l[#l + 1] = p_.bosluk(8)
    local G, tane = d.gelen or {}, #(d.gelen or {})
    if tane > 0 then
        l[#l + 1] = p_.liste{ width = en, say = tane, bir = 6, boy = 46, satir = function(n, gen, son)
            local x = G[n]
            return p_.satir{ text = sade_ad(x.ad), width = gen, height = p_.px(46), son = son,
                sag = x.durum == "farkli" and "Kobo'dakine dokunulmadı" or x.durum == "vardi" and "Zaten vardı" or x.yazi or "Yeni",
                callback = function()
                    if not x.yol then return end
                    p:kapat()
                    require("apps/filemanager/filemanagerutil").openFile(i.ui, x.yol)
                end }
        end }
        l[#l + 1] = p_.bosluk(10)
    end
    if h then
        l[#l + 1] = p_.dugmeler({ { text = "Yeniden dene", callback = function() p:kapat(); al(i.ui, i.kip) end }, { text = "Kapat", callback = function() p:kapat() end } }, en)
    elseif d.yenilik then
        l[#l + 1] = p_.yazi("Güncelleme için ekran bir kez kapanıp açılacak.", 16, Blitbuffer.COLOR_GRAY_4, en)
        l[#l + 1] = p_.bosluk(8)
        l[#l + 1] = p_.dugmeler({ { text = "Şimdi yenile", callback = function() p:kapat(); UIManager:broadcastEvent(Event:new("Restart")) end }, { text = "Sonra", callback = function() p:kapat() end } }, en)
    else
        l[#l + 1] = p_.dugmeler({ { text = "Tamam", callback = function() p:kapat() end } }, en)
    end
    p:kur(l):ac()
end

-- Kare kod: Telefonun okuyacağı adres
local Kod = Widget:extend{}
function Kod:init()
    local w = require("ui/widget/qrwidget"):new{ text = self.text, width = self.boy, height = self.boy }
    self.w = w.image and w or nil
end
function Kod:getSize() return Geom:new{ w = self.width, h = self.boy } end
function Kod:paintTo(bb, x, y)
    if not self.w then return end
    local s = self.w:getSize()
    local pay = P().px(12) -- kodun çevresi gece görünümünde de beyaz kalmalı, yoksa telefon okuyamaz
    local kx, ky = x + math.floor((self.width - s.w) / 2), y + math.floor((self.boy - s.h) / 2)
    if Device.screen.night_mode then bb:paintRect(kx - pay, ky - pay, s.w + 2 * pay, s.h + 2 * pay, Blitbuffer.COLOR_BLACK) end
    self.w:paintTo(bb, kx, ky)
end
function Kod:free() if self.w then self.w:free() end end
package.loaded["rm_kare_kod"] = Kod -- 2-mail.lua da kullanır
local Orta = Widget:extend{} -- ortalı satırlar: { yazı, punto, kalın, y } ; aynı y'dekiler yan yana
function Orta:getSize() return Geom:new{ w = self.width, h = self.boy } end
function Orta:paintTo(bb, x, y)
    local px, i = P().px, 1
    while i <= #self do
        local l, en = {}, 0
        repeat
            local a = self[i]
            local w = P().yazi(a[1], a[2], Blitbuffer.COLOR_BLACK, self.width - en, a[3])
            l[#l + 1] = { w, a[4] }; en = en + w:getSize().w; i = i + 1
        until not self[i] or self[i][4] ~= l[1][2]
        local xx = x + math.floor((self.width - en) / 2)
        for _, a in ipairs(l) do a[1]:paintTo(bb, xx, y + px(a[2])); xx = xx + a[1]:getSize().w; a[1]:free() end
    end
end
local function ag_adi()
    local ok, a = pcall(function() return ag():getCurrentNetwork() end)
    a = ok and type(a) == "table" and a.ssid
    return a and a ~= "" and a or nil
end
local bitti
local function kod_penceresi()
    local p_, d = P(), is.d
    local en, p = p_.en(), p_.pencere{ name = "rm_kablosuz_kod" }
    local n = 0
    for _, x in ipairs(d.gelen or {}) do if x.durum == "yeni" then n = n + 1 end end
    local kisa = Device.screen:getWidth() > Device.screen:getHeight()
    local boy = kisa and 150 or 210
    is.ag = is.ag or ag_adi() or false
    local function doldur()
        local pc = G_reader_settings:readSetting("rm_kitap_al") == "bilgisayar" -- en son kullanılan
        local function sec(ad, deger)
            return { text = ad, secili = function() return pc == deger end, callback = function()
                if pc == deger then return end
                G_reader_settings:saveSetting("rm_kitap_al", deger and "bilgisayar" or "telefon")
                doldur(); p:yenile()
            end }
        end
        local orta
        if not pc then
            orta = { Orta:new{ width = en, boy = p_.px(kisa and 32 or 38), { "Telefonunun kamerasını bu koda tut.", 18, false, 0 } }, Kod:new{ text = d.url, width = en, boy = p_.px(boy) } }
        elseif d.kilit then
            orta = { p_.bosluk(kisa and 32 or 38), Orta:new{ width = en, boy = p_.px(boy), { "Kod 5 kez yanlış yazıldı.", 20, true, 50 }, { "Bu pencereyi kapatıp yeniden aç, yeni kod çıkar.", 17, false, 84 } } }
        else
            local k = kisa and 0 or 8
            orta = { Orta:new{ width = en, boy = p_.px(boy + (kisa and 32 or 38)), { "Bilgisayarında internet tarayıcısına bunu yaz:", 18, false, k },
                { d.isim and d.isim .. "/" or d.kisa, 34, true, k + 23 }, d.isim and { "Açılmazsa: " .. d.kisa, 16, false, k + 66 } or { "", 16, false, k + 66 },
                { "Açılan sayfaya bu kodu gir:", 18, false, 2 * k + 98 }, { (d.kod:gsub("(%d)", "%1 "):gsub(" $", "")), 44, true, 2 * k + 119 } }, p_.bosluk(1) }
        end
        p:kur({ p_.baslik("Kitap al", n > 0 and n .. " kitap geldi. İstersen bir tane daha gönder." or nil, en), p_.bosluk(10),
            p_.zemin(p_.dugmeler({ sec("Telefon", false), sec("Bilgisayar", true) }, en, { ara = 0, tur = "secenek", height = p_.px(42), boy = 16 })), p_.bosluk(kisa and 8 or 16),
            orta[1], orta[2], p_.bosluk(kisa and 4 or 14),
            Orta:new{ width = en, boy = p_.px(24), { is.ag and "İkisi de aynı Wi-Fi'de olsun: " or "İkisi de aynı Wi-Fi ağına bağlı olsun.", 17, false, 0 }, is.ag and { is.ag, 17, true, 0 } or nil }, p_.bosluk(kisa and 6 or 12),
            p_.dugmeler({ { text = n > 0 and "Bitir" or "Kapat", callback = function() bitti() end } }, en) })
    end
    doldur()
    is.pencere = p
    p:ac()
end
bitti = function(hata)
    local i = is
    if not i then return end
    if hata then i.d.hata = hata end
    if i.d.adres then G_reader_settings:saveSetting("rm_kablosuz_adres", i.d.adres) end
    birak()
    if i.kip == "telefon" and not i.d.hata and #(i.d.gelen or {}) == 0 then return end -- hiçbir şey olmadıysa ikinci pencere çıkmasın
    local ok, e = pcall(sonuc, i)
    if not ok then logger.warn("kablosuz, sonuç:", e) end
end
local gidis_penceresi
local function telefon_ekrani(eski) -- kod ile ilerleme penceresi arasında geçer
    local yeni = is.d.asama == "bekliyor" and "kod" or "gidis"
    if yeni == is.ekran and #(is.d.gelen or {}) == eski and is.kilit == is.d.kilit then return end
    if yeni == "gidis" and is.ekran == "gidis" then return end
    is.ekran, is.kilit = yeni, is.d.kilit
    local once = is.pencere
    if yeni == "kod" then kod_penceresi() else gidis_penceresi() end
    if once then once:kapat() end
end
local function ciz() if is and is.pencere and not is.pencere.kapandi then is.pencere:yenile() end end
local indirmeye_basla
bak = function()
    if not is then return end
    if not is.pid then -- Wi-Fi bekleniyor; ağ seçme ya da parola penceresi açıkken süre işlemez
        local ustte = UIManager:getTopmostVisibleWidget()
        if ustte == is.pencere or is.pencere.kapandi then is.bekle = is.bekle + 1 end
        local ok, bagli, suruyor = pcall(function() return ag():isWifiOn() and ag():isConnected(), ag().pending_connection end)
        if ok then -- Kobo kendi kendine bağlanıyorsa bize haber gelmez; bağlanınca başla, vazgeçtiyse bekleme
            is.bagli = bagli and (is.bagli or 0) + 1 or 0
            is.yok = not bagli and not suruyor and (ustte == is.pencere or is.pencere.kapandi) and (is.yok or 0) + 1 or 0
            if is.bagli >= 3 then indirmeye_basla(); return is and UIManager:scheduleIn(1, bak) end
            if is.yok >= 6 then return bitti("wifi") end
        end
        if is.bekle > BAGLANMA then return bitti("wifi") end
        return UIManager:scheduleIn(1, bak)
    end
    local tamam = ffiUtil.isSubProcessDone(is.pid) -- önce buna bakılır: son durum dosyası kaçmasın
    local ok, d = pcall(function() return JSON.decode(oku(DURUM)) end)
    if ok and type(d) == "table" then
        if d.asama == "geliyor" and not is.bas then is.bas = os.time() end
        local fark = d.asama ~= is.d.asama or d.no ~= is.d.no or (d.alinan or 0) > (is.d.alinan or 0)
        local once = #(is.d.gelen or {})
        is.d = d
        if is.kip == "telefon" and d.asama ~= "bitti" then
            if is.ekran and is.pencere.kapandi and d.asama == "bekliyor" then return bitti() end -- pencereyi iterek kapattı
            telefon_ekrani(once)
        end
        is.say = (is.say or 0) + 1
        if fark and is.say % 2 == 0 or d.asama ~= is.cizilen then is.cizilen = d.asama; ciz() end
    end
    if tamam then
        is.pid = nil
        return bitti(is.d.asama ~= "bitti" and "koptu" or nil)
    end
    UIManager:scheduleIn(1, bak)
end
indirmeye_basla = function()
    if not is or is.pid then return end
    local telefon = is.kip == "telefon"
    local A = ayar()
    local kartta, klasor, say = {}, {}, {}
    for _, yol in ipairs(package.loaded["rm_yeni"] and package.loaded["rm_yeni"].kartta() or {}) do
        local ad = yol:match("([^/]+)$")
        local ok, n = pcall(function() return require("ffi/utf8proc").normalize_NFC(ad) end)
        kartta[ok and n or ad] = { yol = yol, boy = lfs.attributes(yol, "size") }
    end
    for ad, c in pairs(ReadCollection.coll) do -- koleksiyonun kitapları en çok hangi klasördeyse yenisi de oraya
        say, klasor[kucuk(ad)] = {}, nil
        local en = 0
        for yol in pairs(c) do
            local k = yol:match("^(.*)/")
            if k and k:sub(1, #KOK + 1) == KOK .. "/" then
                say[k] = (say[k] or 0) + 1
                if say[k] > en then en, klasor[kucuk(ad)] = say[k], k end
            end
        end
    end
    os.remove(DURUM)
    local gorev = { adres = G_reader_settings:readSetting("rm_kablosuz_adres"), kartta = kartta, klasor = klasor }
    if telefon then
        gorev.onceki = onceki and math.abs(os.time() - onceki.z) < 1800 and onceki.kod or nil
        gorev.adlar = {}
        for ad in pairs(ReadCollection.coll) do if ad ~= ReadCollection.default_collection_name then gorev.adlar[#gorev.adlar + 1] = ad end end
        table.sort(gorev.adlar, function(a, b) return ffiUtil.strcoll(a, b) end)
    end
    if not telefon then is.d = { asama = "ariyor" } end
    is.pid = ffiUtil.runInSubProcess(function()
        local ok, hata = pcall(function() if telefon then telefon_cocuk(gorev) else cocuk(A, gorev) end end)
        if not ok then
            yaz(KAYIT, (oku(KAYIT) or "") .. os.date("%d.%m %H:%M:%S ") .. "çöktü: " .. tostring(hata) .. "\n")
            yaz(DURUM, JSON.encode({ asama = "bitti", hata = "koptu", gelen = {} }))
        end
    end) or nil
    if not is.pid then return bitti("koptu") end
    ciz()
end
gidis_penceresi = function()
    local p_ = P()
    local en, p = p_.en(), p_.pencere{ name = "rm_kablosuz_gidis" }
    p:kur({ Gidis:new{ width = en }, p_.bosluk(10), p_.dugmeler({ { text = "Durdur", callback = function()
        if is and is.d.asama == "kuruyor" then return end -- birkaç saniyelik iş, yarıda kesilmez
        if is then
            is.d.hata = nil
            local i = birak()
            if #(i.d.gelen or {}) > 0 then i.d.yenilik = nil; sonuc(i) end -- o ana kadar gelenler yerine konsun
        else
            p:kapat()
        end
    end } }, en) })
    is.pencere = p
    p:ac()
end
al = function(ui, kip, biz_actik) -- kip: "telefon" ya da boş (Mac)
    if is then -- pencere kapatılmıştı, iş arkada sürüyor
        if is.pencere.kapandi then
            if is.pid and is.ekran == "kod" then kod_penceresi() else gidis_penceresi() end
        end
        return
    end
    local W, biz = package.loaded["rm_ag_sec"], biz_actik or not wifi_acik()
    if W and W.bagla and biz_actik == nil then -- önce bağlantı: ekran donmaz, tanımadığı evde ağ listesi gelir
        return W.bagla(function() al(ui, kip, biz) end, function() if biz then pcall(function() ag():disableWifi(nil, true) end) end end)
    end
    is = { ui = ui, kip = kip, d = {}, bekle = 0, uyku = PluginShare.pause_auto_suspend, wifi = biz }
    PluginShare.pause_auto_suspend = true
    gidis_penceresi()
    UIManager:forceRePaint()
    UIManager:scheduleIn(1, bak)
    UIManager:nextTick(function()
        if not is then return end
        local ok, r = pcall(function() return ag():turnOnWifiAndWaitForConnection(function() indirmeye_basla() end) end)
        if not ok then logger.warn("kablosuz, Wi-Fi:", r) end
        if is and not is.pid and (not ok or r == false) then bitti("wifi") end
    end)
end

local function pencere(ui, geri)
    if is then return al(ui) end
    local p_ = P()
    local function git(kip) return function(p) p:kapat(); UIManager:scheduleIn(0.1, function() al(ui, kip) end) end end
    local en, p, acik = p_.en(), p_.pencere{ name = "rm_internet" }, wifi_acik() and true or false
    local function sec(ad, deger)
        return { text = ad, secili = function() return acik == deger end, callback = function()
            p:kapat()
            if acik ~= deger then UIManager:scheduleIn(0.1, function() ui:handleEvent(Event:new("ToggleWifi")) end) end
        end }
    end
    local var, Y, A = ayar() ~= nil, package.loaded["rm_yenilik"], acik and package.loaded["rm_ag_sec"] -- 2-ag-sec.lua
    local ad = A and ag_adi()
    p:kur({ p_.baslik("İnternet", nil, en, geri and function() p:kapat(); geri() end), p_.bosluk(12),
        p_.secim("Wi-Fi", { sec("Açık", true), sec("Kapalı", false) }, en), p_.bosluk(10),
        A and p_.satir{ text = "Başka ağa geç", sag = ad and require("util").fixUtf8(ad, "?") or nil, width = en, height = p_.px(48), callback = function() p:kapat(); UIManager:scheduleIn(0.1, A.ac) end } or p_.bosluk(1),
        var and p_.satir{ text = "Mac'ten al", sag = "Kitaplar ve güncelleme", width = en, height = p_.px(48), callback = function() git()(p) end } or p_.bosluk(1),
        p_.satir{ text = "Kitap al", sag = "Telefondan, bilgisayardan", width = en, height = p_.px(48), son = not (Y and Y.var), callback = function() git("telefon")(p) end },
        Y and Y.var and p_.satir{ text = "Sistemi güncelle", sag = "İnternetten", width = en, height = p_.px(48), son = true, callback = function() p:kapat(); UIManager:scheduleIn(0.1, function() Y.al(ui) end) end } or p_.bosluk(1) }):ac()
end
package.loaded["rm_kablosuz"] = { pencere = pencere, al = al, suren = function() return is end }

-- KOReader kapanırken (kablo, yeniden başlatma, Kobo'nun ekranı) indirme sürmesin: kart o sırada Mac'e geçiyor olabilir
local function kes() -- gelenler yine de koleksiyonuna girsin; kalanlar bir dahaki sefere
    if not is then return end
    local ok, hata = pcall(function() yerlestir(birak().d.gelen or {}, true) end)
    if not ok then logger.warn("kablosuz, kesilirken:", hata) end
end
local quit = UIManager.quit
function UIManager:quit(...)
    kes()
    return quit(self, ...)
end
local uyu = Device._beforeSuspend -- uykuda Wi-Fi kapanır, indirme süremez
function Device:_beforeSuspend(...)
    kes()
    return uyu(self, ...)
end
