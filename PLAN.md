# SnapRebuild: byggplan

## Mål
En iPhone-app som läser Snapchats export-ZIP:ar, återskapar minnena med text, datum och plats, låter en bläddra i dem och sparar dem till Bilder eller en ny ZIP. Allt sker lokalt och minnena lämnar aldrig mobilen. Enda nätverkstrafiken är Apples karta när man själv fyller i en plats.

**v1 är bara foton. v2 lägger till video, inklusive hopslagning av delade klipp.** I v1 räknas videorna och visas som "kommer senare", så att inget ser ut att saknas.

## Ramar
- SwiftUI, iOS 18 eller senare. Bara iPhone, stående läge.
- Ett beroende: ZIPFoundation (MIT).
- Svenska och engelska i gränssnittet.
- Originalfilerna ändras aldrig.

## Struktur
```
snap-rebuild/
  SnapCore/          Swift-paket utan UI, testas direkt på Mac med `swift test`
  SnapRebuild/       appen (SwiftUI)
  SnapRebuildUITests/
  testdata/          generator och facit (klar)
  check.sh           kör alla tester
```

| Del i SnapCore | Ansvar |
|---|---|
| `ExportReader` | Öppnar alla ZIP:ar, läser JSON och listar media utan att packa upp |
| `MemoryMatcher` | Parar ihop media med rätt JSON-rad |
| `MediaExtractor` | Hämtar en enskild fil ur rätt ZIP |
| `PhotoRenderer` | Lägger texten på fotot, skriver datum och GPS |
| `VideoRenderer` (v2) | Samma sak för video |
| `ClipJoiner` (v2) | Hittar, ordnar och slår ihop delade klipp |
| `ZipExporter` | Skriver en ny ZIP |

I appen: `LibrarySaver` (Bilder), `ThumbnailStore` (miniatyrer med cache) och en vy per skärm.

## Matchning
1. Sortera JSON-raderna på tid.
2. Hitta den tidsförskjutning i hela timmar (-14 till +14) som ger flest träffar.
3. För varje fil: binärsök rader av samma mediatyp inom 2 sekunder.

| Resultat | Datum | Plats |
|---|---|---|
| En rad, eller flera med samma plats | Från närmaste rad | Från raden |
| Flera rader med olika platser | Från närmaste rad | Utelämnas, minnet märks |
| Ingen rad | Dagen i filnamnet | Utelämnas, minnet märks |

Märkta minnen hamnar i fliken Osäkert. Inget minne försvinner tyst.

## Rendering
- Foto utan text: originalets bildkvalitet behålls, bara metadata läggs till.
- Foto med text: texten skalas så den täcker fotot, centreras, sparas som JPEG i hög kvalitet.
- Video utan text (v2): kopieras utan omkodning, bara metadata läggs till.
- Video med text (v2): kodas om i högsta kvalitet, med hänsyn till rotation.
- Overlay läses utifrån innehåll, inte filändelse. Går den inte att läsa sparas minnet utan text och märks.
- Datum lagras som exakt tidpunkt. Tidszon i EXIF är mobilens, med rätt sommartid för datumet.

## Skärmar
1. **Start:** "Välj ZIP-filer" och "Så hämtar du dina filer".
2. **Guide:** se nedan.
3. **Rebuild:** förlopp, sedan summering: antal foton, osäkra och videor. Varnar om ZIP:en med JSON saknas eller om ett nummer i serien saknas.
4. **Album (flik):** rutnät grupperat per månad. Sidopanel till höger: dra för att hoppa, med bubbla som visar månad och år. Sortering: nyast eller äldst.
5. **Osäkert (flik):** minnen med oklart datum, oklar plats eller oläsbar text, med orsaken utskriven. Man kan välja bland förslag från JSON, eller fylla i datum och plats på karta. Ifyllda minnen flyttas till albumet. Ändringarna sparas i appen.
6. **Visning:** helskärm, svep mellan minnen, text av/på, datum och plats.
7. **Spara:** valda eller alla, till Bilder eller ny ZIP. Finns osäkra kvar frågar appen om de ska med. Visar om utrymmet räcker, förlopp och paus.

Minnen där Snapchat själv saknar plats räknas inte som osäkra.

## Guide: hämta filerna från Snapchat
Knapparnas namn är tagna från Snapchats svenska sida den 29 december 2026. Stegen ritas i appen.

1. Öppna accounts.snapchat.com, logga in och välj Mina data.
2. Slå på **Exportera dina Memories**. Låt resten vara av. JSON-reglaget behövs inte: Kaspers export gjordes utan det och datumfilen följde ändå med.
3. Låt **Vill du exportera data från ett specifikt datumintervall?** vara av, så att allt kommer med.
4. Bekräfta e-postadressen och tryck **Skicka in**.
5. Vänta på mejlet. Det kan ta timmar eller dagar. Status syns under **Dina exporter**.
6. Ladda ner **alla** ZIP-filer till Filer. Packa inte upp dem.
7. Välj alla på en gång i appen, eller en i taget med början på den utan nummer på slutet. Appen sparar datumfilen från den första.

## Slå ihop delade videor (v2)
Äldre videor kan komma som klipp på cirka 10 sekunder i slumpmässig ordning, utan nummer i filnamnet.

1. **Ta bort dubbletter:** samma storlek och CRC i ZIP:ens innehållslista. Kräver ingen uppackning.
2. **Gruppera:** samma dag i filnamnet, inspelningstider i filerna inom 3 sekunder från varandra, samma upplösning och rotation. Alla klipp utom det sista är 9,5 till 10,6 sekunder.
3. **Ordna:** jämför sista bildrutan i varje klipp med första bildrutan i de andra, förminskade till gråskala. Ett kortare klipp måste ligga sist. Prova möjliga ordningar och avbryt så fort en skarv inte passar.
4. **Besluta:** slå ihop automatiskt bara om exakt en ordning passar i alla skarvar. Inspelningstiden används inte ensam, eftersom den rapporteras vara fel i många exporter efter 2020.
5. **Slå ihop:** utan omkodning när klippen saknar text, annars kodas de om med texten på rätt klipp.
6. **Oklart:** gruppen hamnar i Osäkert som förslag. Man spelar upp, drar klippen i rätt ordning eller behåller dem separat.

Separata videor som råkar vara filmade direkt efter varandra skyddas av skarvkontrollen. Gränsvärdena ställs in mot testdata och provas sedan på riktig export.

*Kontroll:* testdata med klipp i blandad ordning, en dubblett, två separata videor i följd och en stillastående scen där ordningen inte går att avgöra.

## Spara utan dubbletter
- Sparas i albumet "Snapchat Memories" i Bilder, med exportens filnamn som originalnamn.
- Vid återstart läses albumet och redan sparade hoppas över. Kräver full åtkomst till Bilder.
- En fil i taget, temporära filer tas bort direkt.
- Skärmen hålls tänd. Om appen lämnas pausas sparandet och fortsätter när den öppnas.

## Byggordning
Varje steg är klart först när dess kontroll går igenom.

**v1: foton**
1. **Testdata:** uppdatera facit till matchningsreglerna ovan, lägg till fil utan JSON-rad och skur med olika platser. *Kontroll: `verify.py`.*
2. **Läsa och matcha.** *Kontroll: alla testfall rätt, även med förskjuten klocka och 2 000 minnen.*
3. **Rendering av foton.** *Kontroll: tester av datum, GPS, mått och textens position, plus att jag tittar på resultatet.*
4. **App: start, rebuild, album, sidopanel, Osäkert, visning.** *Kontroll: skärmbilder i simulatorn.*
5. **Första visning för Kasper.** Resten byggs medan du tittar.
6. **Spara till Bilder och ZIP.** *Kontroll: datum, plats och antal läses tillbaka; avbrott mitt i ger inga dubbletter.*
7. **Guide och översättning.**
8. **Prestanda och `check.sh`.** *Kontroll: 2 000 minnen är redo att bläddra i på under 5 sekunder i simulatorn, och minnesanvändningen växer inte med antalet.*
9. **På din iPhone** med riktig export. Du kör, jag ser inga bilder.

**v2: video**

10. **Visa, rendera och spara vanliga videor (klart).**
11. **Slå ihop delade klipp (klart, bara provat på testdata)** enligt avsnittet ovan.

## Risker
- **Formatet:** testdatan bygger på andras beskrivningar. Första provet på riktig export görs därför så tidigt som möjligt, efter steg 5. Appen visar bara antal och feltyper, som du kan skicka utan att visa bilder.
- **Sparfart för video med text:** omkodning tar tid och kan bara mätas på riktig iPhone.
- **7 dagar:** appen måste installeras om från Xcode när signeringen går ut.

**Tillagt efter första testet**

12. **Svajpa (klart):** höger behåller, vänster tar bort, uppåt lägger i Kanske (ligger kvar i albumet), med valfritt datumspann och ångra.
13. **Ta bort ZIP-filerna efter sparning (klart):** varnar för foton som inte är sparade. Osparade videor flyttas till appen först, en ZIP i taget. Allt under Borttagna försvinner.
14. **Hoppa över foton och videor som redan finns i Bilder (klart):** jämför själva bildinnehållet, för videor längd och fem bildrutor. Har minnet mer info (plats, text, rätt datum, högre upplösning) sparas det, och den gamla kopian kan tas bort efteråt.
15. **Rensa i Bilder (klart):** finns direkt på startskärmen, Swipe-sidan och vid nedladdning när utrymmet är knappt. Raderade foton hamnar i Senast borttagna.
16. **Rekommenderade foton att ta bort (klart):** suddiga, nästan enfärgade, nästan likadana (inom en minut), samma foto utan text när det även finns med text (inom ett dygn) och skärmbilder. Ligger överst på Swipe-sidan, även i Rensa i Bilder. Använder Apples inbyggda modeller i Vision: `CalculateImageAestheticsScoresRequest` (bra eller dålig bild) och `GenerateImageFeaturePrintRequest` (nästan likadana). Bara foton, inte videor. Allt sker på mobilen, och appen tar aldrig bort något själv.

17. **Hämta ZIP-filerna i appen (klart):** användaren loggar in på Snapchats riktiga sida i en webbvy. **Ladda ner alla** hittar filerna på sidan och hämtar dem en i taget med en ny länk till varje, med den utan nummer först. Det som inte får plats väntar tills de första är sparade och raderade. Filen som laddas fortsätter i bakgrunden, men nästa startar säkrast när appen är öppen. Notis och sammanfattning. Appen läser eller sparar aldrig lösenordet. Inloggningsnycklar fungerar inte i en webbvy.

18. **Säkerhetskopia som ZIP (klart):** bara Snapchat eller allt i Bilder, en ZIP med foton och en med videor per år, uppdelad vid 4 GB. Färdiga ZIP-filer hoppas över nästa gång.
19. **Senare: egen molntjänst** via WebDAV, med adress, användarnamn och applösenord i nyckelringen.
20. **Nytt namn, sedan GitHub och AltStore Classic.** Release som i EventHorizon: skyddad main, PR och CI, signerad fil med egen nyckel, SBOM och CRA.md. Allra sist en Ko-fi-länk.

## Inte planerat
Sparande i bakgrunden, chattmedia, iPad, App Store.
