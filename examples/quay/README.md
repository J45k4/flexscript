# Laituri 09

Laituri 09 is a first-person game built with the retained Flexscript engine.
The five arenas, characters, weapons and sounds are generated in the example.
Use **Enter** for solo play, **K** to cycle maps, **T** to switch sides and
**N** to open multiplayer. The in-game menus and player guide are in Finnish.
See [Build from source](#build-from-source) for Windows, Linux and macOS.

## Pelaaminen

Harjoittele botteja vastaan tai pelaa kavereiden kanssa suoran verkkoyhteyden
kautta. Valitse kenttä hiirellä tai **K**-näppäimellä. Vartijat, DM, Pommi ja
Panttivangit pelataan Satamassa, Valimossa tai Kasvihuoneessa. Aim-kentät ovat
Halli ja Tutka. Molemmissa kaksintaistelijat aloittavat laatikoiden takana.

Jos käytät Windows-pakettia, pura ZIP-tiedosto samaan kansioon ja käynnistä
**laituri09.exe**. Pidä SDL2.dll ja SDL2_ttf.dll pelin vieressä.

Linux-paketin ohjelma on `laituri09-linux-x86_64`. Macilla valitse
`laituri09-macos-aarch64` (Apple Silicon) tai `laituri09-macos-x86_64`
(Intel). Asenna ensin [tarvittavat kirjastot](#build-from-source).

## Yksinpeli

Valitse päävalikosta pelimuoto, vaikeustaso ja ase. Aloita painamalla
**Enter**. Kaikki viisi pelimuotoa toimivat ilman verkkoyhteyttä.

| Pelimuoto | Ketä vastaan pelaat? |
| --- | --- |
| Vartijat | Pudota yksin viisi vartijaa 100 sekunnissa. Kolme erävoittoa ratkaisee ottelun. |
| DM | Sinä ja viisi bottia pelaatte kaikki kaikkia vastaan. |
| Pommi | Punainen asentaa pommin, sininen puolustaa ja purkaa. |
| Panttivangit | Sininen saattaa panttivangit turvaan, punainen estää pelastuksen. |
| Aim 1v1 | Kohtaat yhden botin Hallissa tai Tutkassa. |

Vaihda pelimuotoa nuolilla **← →** ja vaikeustasoa nuolilla **↑ ↓** tai
napsauta haluamaasi vaihtoehtoa. Pommi- ja panttivankipeleissä voit valita
joukkueen hiirellä tai **T**-näppäimellä. Säädä kummankin joukkueen bottimäärä
erikseen **−**- ja **+**-painikkeilla. Omalle puolelle saa 0–2 bottia ja
vastapuolelle 1–3. Botit myös asentavat ja purkavat
pommin ja saattavat panttivankeja turvaan. Pidä itse **E** pohjassa
kohteen vieressä. **Tab** näyttää tulostaulun.

Valitse **Helppo**, **Normaali** tai **Vaikea**. Vaikealla tasolla botit
reagoivat nopeammin, vaihtavat liikesuuntaa useammin ja ampuvat tarkempia
sarjoja. Boteilla on kaikilla tasoilla 100 terveyspistettä.

## Pelaaminen kavereiden kanssa

Käyttäkää samaa peliversiota. Yksi pelaajista toimii isäntänä.

1. Isäntä painaa päävalikossa **N** ja valitsee **Luo peli**. Valitse pelimuoto, kenttä
   ja oikealta **Yhdessä botteja vastaan** tai **Pelaajat**. Valitse yhteispelissä
   myös joukkue, bottimäärät ja vaikeustaso. Paina **Avaa aula**. Jätä koodi tyhjäksi,
   jos haluat pelin arpovan sen.
2. Isäntä kopioi kutsun aulassa painamalla **Ctrl+C** ja lähettää sen kavereille.
   Kutsussa on IPv4-osoite, portti ja kuusinumeroinen koodi, esimerkiksi
   `192.168.1.25:27019 123456`.
3. Muut pelaajat painavat **N**, valitsevat **Liity peliin**, liittävät kutsun
   osoitekenttään painamalla **Ctrl+V** ja painavat Enter.
4. Isäntä aloittaa ottelun painamalla **Enter**. Isännän poistuminen sulkee
   pelin kaikilta.

### Yhdessä botteja vastaan

Joukkueeseen mahtuu isäntä ja kaksi kaveria. Isäntä valitsee omalle puolelle
0–2 bottia ja vastapuolelle 1–3. Pelin voi aloittaa yksinkin. Kaikkiin neljään
pelimuotoon voi liittyä kesken ottelun. Kaveri saa ensin vapaan paikan.
Jos joukkue on täynnä, hän jatkaa botin paikalla samoilla terveyspisteillä,
ammuksilla ja tuloksella. Kaverin lähtiessä peli palauttaa botteja enintään
isännän valitseman määrän.

- **Tiimi-DM**. Ensimmäisenä kymmenen
  pudotusta kerännyt joukkue voittaa. Viiden minuutin kohdalla suurempi
  pistemäärä ratkaisee. Palaat peliin kolmen sekunnin kuluttua pudotuksesta.
- **Pommi** ja **Panttivangit**. Joukkueen valinta määrää tehtävän.
  Alla on molempien puolten ohjeet.
- **Aim** pelataan Hallissa tai Tutkassa. Pudottakaa koko
  vastustajajoukkue. Ensimmäinen kolme erää voittanut joukkue voittaa.

**Pelaajat**-valinnalla pelaatte keskenänne. Joukkueet jaetaan
automaattisesti ja isäntä aloittaa punaisessa joukkueessa. Tällöin vain
DM-peliin voi liittyä kesken ottelun.

### Yhteys

Kutsu ehdottaa isännän lähiverkon osoitetta. Samassa lähiverkossa se toimii,
kun isännän palomuuri sallii yhteyden pelin TCP-porttiin (oletus 27019).
Jos koneella on useita verkkosovittimia, tarkista osoite. Eri verkoista
pelatessa voitte käyttää yhteistä VPN-verkkoa ja vaihtaa kutsuun isännän
VPN-osoitteen. Suora internetyhteys vaatii tavoitettavan IPv4-osoitteen
ja reitittimestä riippuen porttiohjauksen.

Peli ei muuta palomuurin tai reitittimen asetuksia eikä käytä välityspalvelinta.
Yhteys on salaamaton. Pelikoodi rajaa liittymistä, joten jaa se vain kavereille.
Suosi luotettua lähiverkkoa tai VPN-verkkoa.

## Pelimuotojen säännöt

| Pelimuoto | Pelaajia keskenään | Tavoite |
| --- | --- | --- |
| DM | 2–6 | Kaikki kaikkia vastaan. Kymmenen pudotusta tai korkein pistemäärä viiden minuutin kohdalla voittaa. Palaat peliin kolmen sekunnin kuluttua pudotuksesta. |
| Pommi | 2–6 | Punainen pitää E:tä pohjassa A- tai B-alueella 2,5 sekuntia. Sininen voi purkaa pommin pitämällä E:tä pohjassa neljä sekuntia ennen 35 sekunnin ajastimen päättymistä. |
| Panttivangit | 2–6 | Sininen ottaa kaksi robottia mukaansa pitämällä E:tä pohjassa kummankin vieressä ja saattaa ne pelastusalueelle. Punainen puolustaa. |
| Aim 1v1 | 2 | Pudota vastustaja ennen ajan loppumista. |

Pommi-, panttivanki- ja Aim-otteluissa ensimmäinen kolme erää voittanut
joukkue voittaa. Erä kestää 100 sekuntia. Asennettu pommi pitää erän
käynnissä, kunnes se puretaan, ajastin päättyy tai kaikki puolustajat putoavat.
Joukkuetoverit eivät vahingoita toisiaan.

Kun kuolet, kamera laskeutuu hahmon mukana maahan. Jos erä jatkuu ilman
uudelleensyntymistä, siirryt noin sekunnin kuluttua seuraamaan elossa
olevaa joukkuetoveria. **Hiiren vasen painike** vaihtaa seurattavaa.
Seuraavan erän alussa näkymä palaa omaan hahmoosi.

## Ohjaus

| Näppäin | Toiminto |
| --- | --- |
| Enter | Aloita, jatka tai siirry seuraavaan erään |
| WASD ja hiiri | Liiku ja katso ympärillesi |
| Vasen hiiren painike | Ammu tai pidä pohjassa sarjatulta varten |
| Oikea hiiren painike | Tähtää pitämällä painike pohjassa |
| 1 tai 2 | Valitse AK-47 tai M4 |
| Hiiren rulla tai Q | Vaihda asetta |
| R | Lataa |
| Välilyönti | Hyppää |
| Ctrl tai C | Kyykisty |
| E pohjassa | Asenna, pura tai ota panttivanki mukaan |
| Tab pohjassa | Näytä tulostaulu DM-, Pommi-, Panttivangit- ja Aim-peleissä |
| N | Avaa moninpeli päävalikosta |
| F3 | Näytä tai piilota FPS-mittari |
| M | Äänet päälle tai pois |
| F11 | Vaihda koko näytön tilaan tai takaisin |
| Esc | Avaa valikko ja vapauta hiiri. Yksinpeli pysähtyy, verkko-ottelu jatkuu. Päävalikossa Esc sulkee pelin. |
| Askelpalautin | Palaa yksinpelin tauko- tai tulosruudusta päävalikkoon |

FPS-mittari näkyy pelin aikana alhaalla keskellä. Lukema päivittyy noin
puolen sekunnin välein ja kertoo, montako kuvaa peli piirsi sekunnissa
kyseisen jakson aikana.

Tutkassa näkyvät suojat, oma katselusuunta sekä hetkittäin ampuvat
vastustajat. AK-47 tekee enemmän vahinkoa osumaa kohti. M4 ampuu
nopeammin ja tähtäin nousee vähemmän. Molemmilla on omat lippaat ja
varapatruunat. Aseen vaihto keskeyttää latauksen. Laukausvana näyttää luodin
reitin ensimmäiseen osumaan asti. Myös muiden pelaajien ja bottien laukaukset
näkyvät.

## Build from source

Run these commands from the repository root with a compiler built from
this revision. On Windows x64, see [the bootstrap instructions](../../docs/windows.md).

```powershell
.\scripts\install-windows-graphics.ps1
.\build\flexscript.exe examples\quay\main.flex -o build\laituri09.exe
.\build\laituri09.exe
```

On Linux x86-64, install SDL2 (2.26+), SDL2_ttf (2.0.18+), FreeType,
Fontconfig and a sans-serif font. An OpenGL 4.5 driver with EGL is
recommended. The example falls back to software rendering.

```sh
build/stage2 examples/quay/main.flex -o build/laituri09
build/laituri09
```

For macOS, generate C++17 with the Linux or Windows compiler. Copy the
generated file and `platform/macos/runtime.hpp` to the Mac, keeping their
relative paths. Build with Apple Clang from the project root. The macOS
build uses the software renderer and system fonts.

To run the game, copy `SDL2.framework` and `SDL2_ttf.framework` from the
[SDL2](https://github.com/libsdl-org/SDL/releases/download/release-2.32.10/SDL2-2.32.10.dmg)
and [SDL2_ttf](https://github.com/libsdl-org/SDL_ttf/releases/download/release-2.24.0/SDL2_ttf-2.24.0.dmg)
disk images into a `Frameworks` directory beside the executable
(`build/Frameworks` for the commands below). The loader also checks
`/Library/Frameworks` and the default Homebrew library directories.

```sh
# On Linux (use build/flexscript.exe on Windows)
build/stage2 --target macos-cxx examples/quay/main.flex -o build/quay.cpp
# On macOS
clang++ -std=c++17 -iquote . -O2 -fno-fast-math -ffp-contract=off \
  -Wl,-rpath,@executable_path/Frameworks build/quay.cpp -o build/laituri09
build/laituri09
```

Use `--mute` to disable sound and `--field 0` through `--field 4` to
select Satama, Valimo, Kasvihuone, Halli or Tutka. Use `--capture` to
save a PNG without displaying a window. On headless systems set
`SDL_VIDEODRIVER=dummy`.

## Tarkistukset

```powershell
.\build\flexscript.exe tests\quay\match.flex -o build\quay-test.exe
.\build\quay-test.exe
.\build\flexscript.exe tests\quay\versus.flex -o build\quay-versus.exe
.\build\quay-versus.exe
.\build\flexscript.exe tests\quay\bots.flex -o build\quay-bots.exe
.\build\quay-bots.exe
.\build\flexscript.exe tests\quay\navigation.flex -o build\quay-navigation.exe
.\build\quay-navigation.exe
.\build\flexscript.exe tests\quay\fields.flex -o build\quay-fields.exe
.\build\quay-fields.exe
.\scripts\test-quay-network.ps1
.\build\laituri09.exe --capture build\quay.png
.\build\laituri09.exe --m4 --aim --capture build\quay-m4.png
.\build\laituri09.exe --benchmark
```

Verkkotesti käynnistää isännän ja vieraat eri prosesseissa samalla koneella.
Testi käyttää vain osoitetta `127.0.0.1` ja järjestelmän valitsemaa vapaata porttia.
