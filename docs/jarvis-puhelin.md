# Jarvis puhelimesta

"Hei Siri, Jarvis" → sanelet komennon → Jarvis tekee sen Macilla → puhelin lukee vastauksen ääneen. Kun komento tulee puhelimesta, Mac on hiljaa. Jos Jarvis tarvitsee luvan, kysymys tulee puhelimeen: valitse **Salli** tai **Kiellä**. Sama kysymys näkyy myös Macin saarekkeessa, ja kumpi tahansa vastaus kelpaa.

Puhelin pääsee Macille Tailscalen kautta. Yhtään porttia ei avata internetiin, ja Jarvis kuuntelee edelleen vain osoitetta `127.0.0.1`.

## 1. Tailscale

1. Asenna Tailscale Macille ja iPhonelle. Kirjaudu molemmilla samalla tilillä.
2. Avaa Tailscalen hallintapaneeli (DNS-sivu) ja laita päälle **MagicDNS** ja **HTTPS Certificates**.
3. Aja Macilla:

   ```sh
   tailscale serve --bg 8765
   ```

   App Storen Tailscalessa komento on `/Applications/Tailscale.app/Contents/MacOS/Tailscale`.
4. `tailscale serve status` näyttää osoitteen, esim. `https://oma-mac.tail1234.ts.net`. Tätä osoitetta käytetään alla nimellä `OSOITE`.

**Älä käytä komentoa `tailscale funnel`.** Se avaisi Jarvisin koko internetiin.

## 2. Testaa Macilla

```sh
KEY=$(defaults read fi.slemppa.TerminalHandler jarvisAPIKey)
curl -s OSOITE/jarvis/command \
  -H "Authorization: Bearer $KEY" -H 'Content-Type: application/json' \
  -d '{"text":"Paljonko levytilaa on jäljellä?"}'
```

Vastaus on JSON, ja Mac pysyy hiljaa. Jos `status` on `working`, kysy tilaa uudelleen samalla `id`:llä:

```sh
curl -s OSOITE/jarvis/status -H "Authorization: Bearer $KEY" \
  -H 'Content-Type: application/json' -d '{"id":"job-…"}'
```

## 3. Pikakomento "Jarvis" iPhonessa

Kopioi avain Macilta: saareke → oikea klikkaus → Jarvis → **Kopioi API-avain**. Siirrä se puhelimeen esim. Applen jaetulla leikepöydällä.

Kaikissa kolmessa *Hae URL:n sisältö* -toiminnossa on samat asetukset:
- Menetelmä **POST**
- Otsake `Authorization` = `Bearer <avain>`
- Pyynnön runko **JSON**

Toiminnot järjestyksessä:

1. **Sanele teksti**. Kieli: suomi. Lopeta kuuntelu: tauon jälkeen.
2. **Hae URL:n sisältö**: `OSOITE/jarvis/command`. JSON-runko: `text` = *Saneltu teksti*.
3. **Aseta muuttuja** `Vastaus` = *URL:n sisältö*.
4. **Toista** 40 kertaa:
   1. **Hae sanakirjan arvo** `status` muuttujasta `Vastaus`.
   2. **Jos** *Sanakirjan arvo* on `working`:
      - **Hae URL:n sisältö**: `OSOITE/jarvis/status`. JSON-runko: `id` = `Vastaus`:n `id`.
      - **Aseta muuttuja** `Vastaus` = *URL:n sisältö*.
   3. **Muuten**:
      - **Jos** *Sanakirjan arvo* on `prompt`:
        - **Puhu teksti**: `Vastaus`:n `say`.
        - **Valitse luettelosta**: `Vastaus`:n `options`. Kehote: `Vastaus`:n `question`.
        - **Hae URL:n sisältö**: `OSOITE/jarvis/answer`. JSON-runko: `id` = `Vastaus`:n `id`, `prompt_id` = `Vastaus`:n `prompt_id`, `choice` = *Valittu kohde*.
        - **Aseta muuttuja** `Vastaus` = *URL:n sisältö*.
      - **Muuten** (`done` tai `failed`):
        - **Puhu teksti**: `Vastaus`:n `say`.
        - **Lopeta pikakomento**.

Jokainen pyyntö odottaa korkeintaan 25 s. 40 kierrosta riittää siis noin 16 minuutin työhön.

Nimeä pikakomento "Jarvis". Sen jälkeen "Hei Siri, Jarvis" käynnistää sen. Kun pikakomento ajetaan Sirin kautta, Siri lukee myös Salli/Kiellä-vaihtoehdot ja voit vastata äänellä.

## Juttele: ääneen ideointi

Jarvis-sovelluksen **Juttele**-napista (tai "Hei Siri, Jarvis, jutellaan") alkaa jatkuva keskustelu Clauden kanssa. Puhu, pidä tauko, niin Claude vastaa ääneen ja alkaa kuunnella uudelleen. Nappia ei tarvitse painaa välissä.

- Iso nappi: lähetä heti, keskeytä Claude tai jatka tauon jälkeen.
- "Lopeta juttelu" tai minuutin hiljaisuus sulkee mikrofonin. Sama keskustelu jatkuu napista.
- Valikossa (⋯) ovat ääni, miettimistauon pituus ja **Aloita alusta**.
- Näyttö pysyy päällä. Kun siirryt toiseen sovellukseen tai lukitset puhelimen, keskustelu menee tauolle.
- Claude vain ideoi: se ei tee Macilla mitään. Keskustelu tallentuu tiedostoon `~/Jarvis/loki/<päivä>.md`.

**Ääni.** Luonnollinen ääni tulee ElevenLabsista. Kopioi API-avain (ElevenLabs → Developers → API Keys) ja valitse Macilla saareke → oikea klikkaus → Jarvis → **Juttelun ääni (ElevenLabs)** → **Liitä API-avain leikepöydältä**. Mac kokeilee avainta ääneen ja tallentaa sen avainnippuun. Samasta valikosta vaihdetaan ääni. Ilman avainta, tai jos ElevenLabs ei vastaa, iPhone lukee vastauksen omalla äänellään.

Clauden vastausten teksti menee ElevenLabsiin. Kun juttelet asiakkaiden asioista, valitse ääneksi **iPhonen oma ääni**.

### Juttele Macilla

Sama keskustelu toimii Macin saarekkeessa: paina **⌃⌥J** tai saarekkeen **Juttele**-nappia. Ensimmäisellä kerralla macOS kysyy luvan mikrofoniin ja puheentunnistukseen.

- ⌃⌥J aloittaa, lähettää heti ja keskeyttää Clauden. Jos et ole vielä sanonut mitään, se sulkee mikrofonin.
- Esc lopettaa keskustelun, kun Claude puhuu. Muulloin Esc kuuluu muille sovelluksille.
- Viivanappi pienentää saarekkeen. Keskustelu jatkuu, ja pilleri näyttää, milloin mikrofoni on auki.
- Macin ja puhelimen keskustelut ovat erillisiä, mutta tallentuvat samaan lokiin.
- FluidVoicella saneltu Jarvis-komento pysäyttää juttelun. Puhelimesta annettu komento ei pysäytä sitä.
- Saman ElevenLabs-valikon **Macilla Macin oma ääni** pitää vastaukset poissa ElevenLabsista.

## Kaikkien sessioiden kysymykset puhelimessa

Jarvis-sovelluksen yläreunassa on lista **Odottaa sinua**. Siinä näkyy jokainen kysymys, jota saareke pitää auki: Jarviksen omat ja kaikkien Ghosttyn Claude-sessioiden lupakysymykset ja monivalinnat. Vastaa suoraan kortista (**Salli**, **Kiellä** tai vaihtoehto), tai saarekkeessa, kumpi tahansa ensin. Ruutunäkymässä odottavat kysymykset näkyvät oranssina merkkinä yläpalkissa.

Kortissa näkyvät:
- repo, branch ja commit
- kansio, jossa komento ajetaan
- koko komento ja Clauden oma kuvaus siitä
- Edit- ja Write-luvissa muutos itse (poistuvat rivit punaisella, uudet vihreällä)
- palvelimet, joihin komento yhdistää (esim. `curl`-osoite tai `git push`)

**Vastaus pätee vain siihen, mitä näit.** Kun kysymys tulee, Mac tallentaa repon branchin ja commitin. Jos ne muuttuvat ennen vastausta (vaihdat branchia tai joku committaa), kysymys palautetaan terminaalin omaan kehotteeseen, eikä puhelimen vastausta käytetä. Puhelin kertoo syyn.

Kun olet koneella, kysymys terminaalista, jota katsot, menee suoraan sille terminaalille kuten ennenkin. Kahden minuutin jälkeen ilman näppäimistöä tai hiirtä, tai kun puhelin katsoo ruutua, kysymys jää saarekkeeseen ja puhelimeen.

Lista päivittyy, kun sovellus on auki. Sovelluksen ollessa taustalla ilmoituksia ei tule.

## Macin ruutu puhelimessa

Jarvis-sovelluksessa voit katsoa ja ohjata Macin näyttöä: napauta yläkulman näyttökuvaketta, sano "näytä ruutu" tai käske Siriä: "Jarvis, näytä ruutu". Erillistä VNC-sovellusta ei tarvita, eikä Macin Näytön jakamista tarvitse laittaa päälle. Yhteys kulkee samaa Tailscale-osoitetta pitkin ja samalla API-avaimella kuin komennot.

Ohjaus on oletuksena **pois päältä**, koska API-avain antaa sen jälkeen täyden hiiren ja näppäimistön hallinnan. Laita se päälle Macilla:

1. Saareke → oikea klikkaus → Jarvis → **Salli ruudun ohjaus puhelimesta**.
2. macOS kysyy kaksi lupaa Terminal Handlerille. Salli molemmat:
   - **Näytön ja järjestelmän äänen tallennus**: tarvitaan, jotta ruudusta saadaan kuva.
   - **Esteettömyys**: tarvitaan, jotta klikkaukset ja näppäimet menevät perille. Lupa on jo olemassa, jos FluidVoicen ikkunan sulkeminen toimii.
3. Käynnistä Terminal Handler uudelleen, jos macOS pyytää sitä Näytön tallennus -luvan jälkeen.

Kun puhelin katsoo ruutua, saarekkeessa näkyy punainen puhelinkuvake, macOS näyttää valikkorivillä oman tallennusmerkkinsä, ja ensimmäisestä kuvasta tulee ilmoitus. Ohjauksen saa pois samasta valikosta.

Puhelimessa:

| Ele | Macilla |
|---|---|
| Napautus | Klikkaus |
| Kaksi napautusta samaan kohtaan | Tuplaklikkaus |
| Pitkä painallus | Oikea klikkaus |
| Nipistys | Zoomaa kuvaa (vain puhelimessa) |
| Vieritä-tila, veto | Vieritys |
| Vedä-tila, veto | Hiiren veto, esim. ikkunan siirto tai tekstin valinta |
| Näppäimistönappi | iPhonen näppäimistö, sanelu mukaan lukien. Teksti menee Macille sellaisenaan, myös ä ja ö. |
| ⌘ ⇧ ⌥ ⌃ | Pidetään pohjassa seuraavan näppäimen tai kirjaimen ajan (⌘ ja sitten C = ⌘C) |
| ⌘-valikko | Valmiit pikanäppäimet: Spotlight, appien vaihto, kopioi, liitä… |

**Puhu ruutunäkymässä.** Alapalkin mikrofonista annat Jarvisille komennon ja näet samalla, mitä Macilla tapahtuu. Ruudun päällä oleva kortti näyttää, mitä Jarvis kuuli ja tekee, ja siinä ovat myös Salli ja Kiellä. Kortin rasti lopettaa kuuntelun tai puheen; jo lähetetty komento jatkuu Macilla. "Hei Siri, Jarvis" toimii myös ruudun ollessa auki.

Käännä puhelin vaakaan, niin ruutu on isompi. Vain ensisijainen näyttö näkyy.

## Rajapinta

Kaikki kutsut ovat POST-pyyntöjä, JSON-runkoisia ja vaativat `Authorization: Bearer <avain>` -otsakkeen. Avain vaaditaan aina, vaikka `jarvisRequireKey` olisi pois päältä.

| Polku | Runko |
|---|---|
| `/jarvis/command` | `{"text": "…"}` |
| `/jarvis/status` | `{"id": "job-…"}` |
| `/jarvis/answer` | `{"id": "job-…", "prompt_id": "…", "choice": "Salli"}` |
| `/jarvis/talk` | `{"text": "…", "talk": "<uuid>", "cut": "…", "voice": "phone"}`, vain `text` on pakollinen. Vastaus on SSE-virta: `started` (`talk`-tunnus seuraavaan vuoroon), `sentence` (`text` ja `audio`, base64-mp3), `notice`, `done` tai `failed`. Yhteyden katkaisu keskeyttää Clauden. `cut` on lause, johon edellinen vastaus keskeytettiin. |
| `/jarvis/pending` | `{"after": 3}` (valinnainen). Odottaa enintään 25 s, että lista muuttuu versiosta 3, ja palauttaa `{"version": 4, "pending": [...]}`. Ilman `after`-kenttää vastaa heti. |
| `/jarvis/pending/answer` | `{"id": "<uuid>", "choice": "Salli"}` tai `{"id": "<uuid>", "answers": {"<kysymys>": "<vaihtoehto>"}}` (monivalinnassa useampi vaihtoehto pilkulla eroteltuna). 404, jos kysymykseen on jo vastattu; 409, jos repo muuttui kysymyksen jälkeen; 400, jos vastaus ei sovi kysymykseen. |
| `/jarvis/screen/frame` | `{"max_side": 1600, "quality": 0.5}`. Vastaus on JPEG, ja otsakkeet `X-Screen-Width` ja `X-Screen-Height` kertovat näytön koon pisteinä. |
| `/jarvis/screen/input` | Yksi näistä: `{"tap": [x, y], "clicks": 1, "button": "left"}`, `{"move": [x, y]}`, `{"drag": {"from": [x, y], "to": [x, y]}}`, `{"scroll": [x, y], "dx": 0, "dy": 120}`, `{"text": "…"}` tai `{"key": "c", "modifiers": ["command"]}` |

Ruudun koordinaatit ovat osuuksia näytöstä (0…1, origo vasemmassa yläkulmassa). Vierityksessä `dx` ja `dy` ovat pisteitä, ja sisältö liikkuu niiden suuntaan kuin sormella vetäessä. Ruutureitit vastaavat 403, kun ohjaus on pois päältä. Kirjoitettua tekstiä ei koskaan kirjata lokiin.

Vastauksen kentät:
- `id`
- `status`: `working`, `prompt`, `done` tai `failed`
- `say`: puhuttava teksti
- `reply`: koko vastaus
- `step`: mitä Jarvis tekee juuri nyt
- `question`, `options` ja `prompt_id`: vain kun `status` on `prompt`

Luvan antaa vain selvä kyllä: `Salli`, `kyllä`, `joo`, `allow` tai `yes`. Kaikki muu tulkitaan kielloksi.

## Asetukset

- `defaults write fi.slemppa.TerminalHandler jarvisRemoteEnabled -bool false` sulkee puhelinreitit.
- `defaults write fi.slemppa.TerminalHandler jarvisRemoteApprovals -bool false` näyttää puhelimessa vain Jarviksen omat kysymykset.
- `defaults write fi.slemppa.TerminalHandler jarvisScreenEnabled -bool true` on sama kuin valikon **Salli ruudun ohjaus puhelimesta**.
- `defaults write fi.slemppa.TerminalHandler jarvisRemoteHosts -array oma.nimi`: muut Host-nimet, jotka sallitaan `*.ts.net`-nimien lisäksi.
- `defaults write fi.slemppa.TerminalHandler jarvisTalkModel opus` vaihtaa juttelun mallin (oletus `sonnet`).
- `defaults write fi.slemppa.TerminalHandler jarvisTalkPause -float 3` muuttaa Macin miettimistauon (oletus 2,5 s).
- `defaults write fi.slemppa.TerminalHandler talkHotkeyKeyCode -int <koodi>` ja `talkHotkeyModifiers` vaihtavat Macin juttelun pikanäppäimen. Käynnistä sovellus uudelleen.
- `defaults write fi.slemppa.TerminalHandler jarvisVoiceID <id>` ja `jarvisVoiceModel <malli>`: mikä tahansa ElevenLabsin ääni ja malli (oletus `eleven_flash_v2_5`).
- Pyynnöt kirjataan tiedostoon `~/Library/Application Support/TerminalHandler/jarvis-requests.log`.
