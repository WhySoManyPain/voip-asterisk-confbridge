# VoIP konferenční ústředna Asterisk (`ConfBridge` + `Music on Hold`)

Kompletní postup nasazení, konfigurace, ovládání a ověření funkčnosti VoIP ústředny **Asterisk PBX** v kontejneru Docker na systému **Fedora 44** se dvěma souběžně běžícími SIP klienty (**Linphone** a **Twinkle**).

## Cíl projektu a architektura

Projekt demonstruje konferenční místnost `ConfBridge` (místnost `1`) na klapce `8000` s hudbou při čekání (`music_on_hold_when_empty=yes`), dynamickým DTMF menu a automatickým nahráváním hovoru přímo do složky `evidence/`:
- **1 účastník v místnosti (`1001`):** Asterisk automaticky přehrává hudbu při čekání (*Music on Hold* – soubor `hudba1.wav`).
- **2 účastníci v místnosti (`1001` + `1002`):** Hudba při čekání se vypne a oba účastníci komunikují v konferenčním mostu se vzorkovací frekvencí `16000 Hz`.
- **DTMF ovládání během hovoru:** `*1` ztlumí/odtlumí mikrofon, `*2` odpojí účastníka z konference, `*3` zvýší a `*4` sníží hlasitost poslechu.
- **Odchod 2. účastníka (`1002`):** Prvnímu účastníkovi (`1001`) se opět automaticky spustí hudba při čekání.

| Komponenta | Role | SIP účet / Klapka | Lokální UDP port |
| :--- | :--- | :--- | :--- |
| **Asterisk PBX (Docker)** | VoIP ústředna (`network_mode: host`) | `8000` (ConfBridge `1`) | `5060` (RTP `10000–10020`) |
| **Linphone 6.2.5 (AppImage)** | Softphone 1 (hlavní účastník) | `1001` (heslo `voip1001`) | `5064` |
| **Twinkle 1.11.0** | Softphone 2 (druhý účastník) | `1002` (heslo `voip1002`) | `5062` |

---

## 1. Vytvoření struktury projektu a Docker kontejneru

Vytvoření pracovní složky projektu, adresářů pro konfiguraci a hudbu Asterisku a složky `evidence` s právy zápisu pro kontejner:

```bash
mkdir -p ~/voip-asterisk-confbridge/{asterisk/config,asterisk/moh,evidence}
chmod 777 ~/voip-asterisk-confbridge/evidence
cd ~/voip-asterisk-confbridge
```

Vytvoření souboru `docker-compose.yml` se síťovým režimem `network_mode: host`, mapováním konfiguračních souborů, hudby při čekání (`./asterisk/moh`) a složky pro nahrávky (`./evidence`):

```yaml
services:
  asterisk:
    image: andrius/asterisk:latest
    container_name: voip-asterisk
    network_mode: host
    ports:
      - "5060:5060/udp"
      - "5060:5060/tcp"
      - "10000-10020:10000-10020/udp"
    volumes:
      - ./asterisk/config/pjsip.conf:/etc/asterisk/pjsip.conf:z
      - ./asterisk/config/extensions.conf:/etc/asterisk/extensions.conf:z
      - ./asterisk/config/confbridge.conf:/etc/asterisk/confbridge.conf:z
      - ./asterisk/config/rtp.conf:/etc/asterisk/rtp.conf:z
      - ./asterisk/config/musiconhold.conf:/etc/asterisk/musiconhold.conf:z
      - ./asterisk/moh:/var/lib/asterisk/moh:z
      - ./evidence:/evidence:z
```

---

## 2. Konfigurační soubory ústředny Asterisk (`asterisk/config/`)

### `pjsip.conf` – SIP transport a registrace linek `1001` a `1002`
Definice UDP transportu a dvou koncových bodů (`1001`, `1002`) s kodeky `ulaw` a `alaw` a přenosem DTMF přes `rfc4733`:

```ini
[transport-udp]
type=transport
protocol=udp
bind=0.0.0.0

[endpoint-tpl](!)
type=endpoint
context=internal
disallow=all
allow=ulaw
allow=alaw
direct_media=no
dtmf_mode=rfc4733
rtp_symmetric=yes
force_rport=yes
rewrite_contact=yes

[auth-tpl](!)
type=auth
auth_type=userpass

[aor-tpl](!)
type=aor
max_contacts=1
remove_existing=yes

[1001](endpoint-tpl)
auth=auth1001
aors=1001
[auth1001](auth-tpl)
username=1001
password=voip1001
[1001](aor-tpl)

[1002](endpoint-tpl)
auth=auth1002
aors=1002
[auth1002](auth-tpl)
username=1002
password=voip1002
[1002](aor-tpl)
```

### `extensions.conf` – Číslovací plán (Dialplan)
Směrování klapky `8000` do konferenční místnosti `1` s profily `konference`, `uzivatel` a nabídkou `dtmf`:

```ini
[internal]
exten => 8000,1,Answer()
 same => n,ConfBridge(1,konference,uzivatel,dtmf)
 same => n,Hangup()
```

### `confbridge.conf` – Konferenční místnost, nahrávání, MoH a DTMF menu
Nastavení 16 kHz vzorkování (`internal_sample_rate=16000`), automatického nahrávání do `/evidence/konference_nahravka.sln16`, potlačení šumu (`denoise=yes`), hudby při čekání a DTMF menu:

```ini
[general]

[konference]
type=bridge
internal_sample_rate=16000
record_conference=yes
record_file=/evidence/konference_nahravka.sln16

[uzivatel]
type=user
music_on_hold_when_empty=yes
music_on_hold_class=default
announce_join_leave=no
denoise=yes
jitterbuffer=yes

[dtmf]
type=menu
*1=toggle_mute
*2=leave_conference
*3=increase_listening_volume
*4=decrease_listening_volume
```

### `musiconhold.conf` – Hudba při čekání (Music on Hold)
Nastavení adresáře `/var/lib/asterisk/moh/` obsahujícího zvukový soubor `hudba1.wav` (formát WAV, `8000 Hz`, 16-bit, mono PCM):

```ini
[default]
mode=files
directory=/var/lib/asterisk/moh/
```

### `rtp.conf` – Vymezení rozsahu mediálních portů
Vymezení rozsahu UDP portů `10000–10020` pro přenos hlasu (RTP):

```ini
[general]
rtpstart=10000
rtpend=10020
```

---

## 3. Pomocné skripty pro správu a diagnostiku

### `info.sh` – Výpis aktuálního stavu konference a připojených účastníků
Skript pro rychlou kontrolu běžící konferenční místnosti a připojených linek `1001` a `1002`:

```bash
#!/bin/bash

# Aktuální výpis konferencí
sudo docker exec voip-asterisk asterisk -rx "confbridge list"

# Výpis účastníků (1001 a 1002) v konferenci 1
sudo docker exec voip-asterisk asterisk -rx "confbridge list 1"
```

### `reload_script.sh` – Znovunačtení konfigurace Asterisku
Skript pro ukončení visících hovorů, opětovné načtení modulů PJSIP, dialplanu, RTP, Music on Hold, ConfBridge a ověření klapky `8000`:

```bash
#!/bin/bash

docker exec voip-asterisk asterisk -rx "pjsip reload"
docker exec voip-asterisk asterisk -rx "dialplan reload"
docker exec voip-asterisk asterisk -rx "module reload res_rtp_asterisk.so"
docker exec voip-asterisk asterisk -rx "moh reload"

docker exec voip-asterisk asterisk -rx "module reload app_confbridge.so"
sudo docker exec voip-asterisk asterisk -rx "channel request hangup all"
sudo docker exec voip-asterisk asterisk -rx "dialplan reload"
sudo docker exec voip-asterisk asterisk -rx "module reload app_confbridge.so"
sudo docker exec voip-asterisk asterisk -rx "dialplan show 8000@internal"

echo "aktualizace probehla"
```

Nastavení spustitelných práv pro oba skripty:

```bash
chmod +x info.sh reload_script.sh
```

---

## 4. Spuštění kontejneru a nastavení firewallu

Spuštění kontejneru na pozadí, načtení nahrávacího modulu `app_mixmonitor.so` a otevření SIP/RTP portů ve firewallu Fedory:

```bash
cd ~/voip-asterisk-confbridge
sudo docker compose up -d
sudo docker exec voip-asterisk asterisk -rx "module load app_mixmonitor.so" 2>/dev/null || true
sudo firewall-cmd --add-port=5060/udp --add-port=10000-10020/udp
```

Ověření běžícího kontejneru, obsazeného portu `5060`, registrovaných SIP linek a načtené hudby `hudba1`:

```bash
sudo docker ps --filter name=voip-asterisk
sudo ss -ulnp | grep 5060
sudo docker exec voip-asterisk asterisk -rx "pjsip show endpoints"
sudo docker exec voip-asterisk asterisk -rx "moh show files"
```

---

## 5. Nastavení dvou souběžných softphone klientů

Aby oba klienti běželi současně bez konfliktu o port `5060` (obsazený Asteriskem), používá každý klient vlastní lokální SIP port.

### Softphone 1: Linphone 6.2.5 AppImage (Linka `1001`, port `5064`)
Spuštění aplikace Linphone:

```bash
chmod +x ~/Downloads/Linphone-6.2.5-x86_64.AppImage
~/Downloads/Linphone-6.2.5-x86_64.AppImage
```

Nastavení v rozhraní Linphone:
1. **Přihlášení účtu:** Username `1001`, Password `voip1001`, Domain `127.0.0.1`, Transport `UDP`.
2. **Přenos DTMF:** V **Settings → Call** zapnout režim **RFC 2833**.

### Softphone 2: Twinkle (Linka `1002`, port `5062`)
Instalace a spuštění klienta Twinkle:

```bash
sudo dnf install -y twinkle
twinkle
```

Nastavení v rozhraní Twinkle:
1. V menu **File → Change user** aktivovat profil **`1002`** (heslo `voip1002`, doména `127.0.0.1`).
2. V **Edit → User profile → RTP audio** nastavit **DTMF transport** na **`RFC 2833`**.

---

## 6. Průběh testu, DTMF a diagnostika provozu

1. **Vstup 1. účastníka:** Z **Linphone (`1001`)** vytočit `8000` → ve sluchátkách se spustí hudba při čekání (`hudba1.wav`).
2. **Kontrola stavu:** Spuštěním `./info.sh` ověřit aktivní konferenční místnost `1` a připojený kanál `PJSIP/1001`.
3. **Vstup 2. účastníka:** Z **Twinkle (`1002`)** vytočit `8000` → hudba při čekání se zastaví a hlas z mikrofonu se přenáší do konference a ukládá do `evidence/konference_nahravka-<časové_razítko>.sln16`.
4. **Test DTMF funkcí:** Na číselníku aktivního hovoru zadat `*1` (ztlumení mikrofonu, ve výpisu `./info.sh` se zobrazí příznak `M`), `*3`/`*4` (změna hlasitosti) nebo `*2` (opuštění konference).
5. **Odchod 2. účastníka:** V **Twinkle (`1002`)** hovor zavěsit → v **Linphone (`1001`)** se hudba při čekání opět automaticky spustí.
6. **Ukončení testu:** V **Linphone (`1001`)** hovor zavěsit → Asterisk uzavře nahrávku ve složce `evidence/`.

Zachycení síťového provozu SIP a RTP ve Wiresharku na rozhraní `lo`:

```text
udp port 5060 or udp portrange 10000-10020
```

---

## 7. Převod nahrávky do WAV a nahrání na GitHub

Asterisk ukládá konferenční záznam přímo do složky `evidence/` ve formátu `.sln16` (16 kHz, 16-bit, mono PCM). Pomocí `ffmpeg` jej převedeme na standardní soubor `konference_final.wav` a ověříme přehratelnost přes PipeWire:

```bash
cd ~/voip-asterisk-confbridge
SOUBOR=$(ls -t evidence/konference_nahravka-*.sln16 | head -n 1)
ffmpeg -y -f s16le -ar 16000 -ac 1 -i "$SOUBOR" evidence/konference_final.wav
paplay evidence/konference_final.wav
```

Odeslání kompletní konfigurace, skriptů a důkazů do repozitáře na GitHubu:

```bash
cd ~/voip-asterisk-confbridge
git add README.md docker-compose.yml info.sh reload_script.sh asterisk/ evidence/konference_final.wav
git commit -m "Update Asterisk ConfBridge setup, helper scripts and evidence"
git push
```

---

## Důkazy funkčnosti (Evidence)

- **Zvuková nahrávka konference:** [evidence/konference_final.wav](evidence/konference_final.wav) – zachycuje hudbu při čekání prvního účastníka (`hudba1.wav`), hlasovou komunikaci obou účastníků v konferenci i opětovné spuštění hudby po odpojení druhého účastníka.
