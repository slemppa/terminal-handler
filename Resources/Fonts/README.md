# Fontit

Lähde: `mak8r-brand/fonts/ttf` ja `mak8r-brand/fonts/OFL.txt` (mak8r-brand @ bec88e4).
Geist ja Geist Mono, SIL Open Font License 1.1 (ks. OFL.txt).

- macOS: `scripts/bundle.sh` kopioi nämä sovelluksen `Contents/Resources`-kansioon,
  ja `Mak8rBrand.registerFonts()` rekisteröi ne käynnistyksessä.
- iOS: `iOS/project.yml` lisää ne Jarvis-kohteen resursseiksi.
