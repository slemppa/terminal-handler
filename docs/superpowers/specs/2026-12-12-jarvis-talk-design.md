# Juttele-tila: ääneen ideointi Clauden kanssa

**Miksi:** Sami haluaa pallotella ideoita ääneen puhelimella, ja Clauden pitää vastata kuin keskustelukumppani, ilman napin painamista joka vuorolla.

**Ei kuulu tähän:** komentojen ajaminen Macilla (sen tekee Jarvis), puheella keskeyttäminen (kaiku pitää testata puhelimella ensin), keskustelu puhelin lukittuna.

## Vaihtoehdot äänelle

| Ääni | Arvio |
|---|---|
| VoiceStudio | M1:llä 11,7 s laskentaa 3,5 sekunnin puheeseen. Liian hidas. |
| iPhonen suomiääni | Nopea ja ilmainen, robottimainen. Varaääni. |
| **ElevenLabs Flash v2.5** (valittu) | Luonnollinen, noin 0,04 $ / 1 000 merkkiä. Teksti kulkee pilven kautta. |

## Toteutus

- Puhelin tunnistaa puheen. 2,5 s tauko päättää vuoron (säädettävä). Vastauksen jälkeen kuuntelu jatkuu itsestään.
- `POST /jarvis/talk`: `{"text", "talk"?, "cut"?, "voice"?}`. Vastaus on SSE-virta: `started`, `sentence` (teksti ja mp3), `notice`, `done` tai `failed`.
- Mac pitää yhden `claude -p --input-format stream-json` -prosessin käynnissä keskustelun ajan, ilman työkaluja, hookeja ja MCP:itä. 15 minuutin hiljaisuus sulkee sen; `--resume` jatkaa.
- Teksti pilkotaan lauseiksi sitä mukaa kun sitä tulee, ja jokainen lause haetaan ElevenLabsista erikseen.
- Katkaistu yhteys keskeyttää Clauden. `cut` kertoo, mihin lauseeseen puhe katkesi.
- ElevenLabs-avain on Macin avainnipussa. Ilman avainta tai virheessä lause menee puhelimeen ilman ääntä, ja puhelin lukee sen itse.
- Keskustelu kirjataan Jarviksen lokiin. Pyyntölokiin ei kirjata tekstiä.
