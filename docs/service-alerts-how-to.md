# Metro alert pathano: how-to

Metro bondho thakle, kono station bondho thakle, ba shomoy bodlale tumi Firebase
console theke ekta notice pathaba. Metro Sathi ache emon sob phone e sathe sathe
notification jabe, app bondho thakleo. App er Home, Notices ar Live o oita mene
cholbe: metro bondho thakle Live e kono train dekhabe na.

Pathano free. Kono server lagbe na.

## Ekbar setup (10 minute)

1. <https://console.firebase.google.com> e jao, nijer Google account diye.
2. **Create a project** dao. Naam: `Metro Sathi`. Google Analytics lagbe na, off
   kore dite paro.
3. Project khule **Add app** → **Android** icon.
   - **Android package name**: `com.example.metro_sathi` (thik ei ta, ekta
     okkhoro o jeno na bodlay)
   - App nickname: `Metro Sathi`
   - SHA-1 lagbe na, khali rakho.
   - **Register app**.
4. **Download google-services.json** dao. File ta ei jaygay rakho:

   ```
   metro_sathi/android/app/google-services.json
   ```

   Baki "Add Firebase SDK" step gula skip koro (**Next**, **Continue to
   console**). Oigula age thekei kora ache.
5. Notun kore build koro ar phone e install koro:

   ```
   flutter build apk --release
   ```

6. App ta ekbar kholo, internet on rekhe. Tokhon app nije `service-alerts`
   topic e join kore. Er por theke notice ashbe.

Pore jodi Play Store er jonno package name bodlao, Firebase e oi notun naam
diye arekta Android app add korte hobe, ar notun `google-services.json` ta ager
ta replace korbe.

`google-services.json` chara o app build hoy ar chole, shudhu notice ashe na.

## Ekta notice pathano

1. Firebase console → bam dike **Messaging** (kokhono **Run** ba **Engage** er
   niche thake).
2. **New campaign** → **Notifications**.
3. **Notification title**: notice er naam, choto kore. Eta e notification er
   title, ar Home e o eta dekhabe.
   **Notification text**: karon ta, ek line e.
4. **Next** → **Target** e **Topic** bechhe nao → `service-alerts` likho.
5. **Scheduling**: **Now**.
6. **Additional options** → **Custom data** e niche er table theke ja lage
   add koro (key ar value). Kichu na dileo notice jabe, tokhon app eta ke
   shadharon khobor (info) hishebe dhorbe.
7. **Review** → **Publish**.

### Custom data

Shob shomoy **Dhaka time**.

| key      | ki likhbe                                                            | na dile                          |
|----------|----------------------------------------------------------------------|----------------------------------|
| kind     | `closed` (metro bondho), `stations` (kichu station bondho), `hours` (shomoy bodlano), `delay` (deri), `info` (shadharon khobor), `normal` (abar cholche) | `info` |
| from     | kobe theke: `2027-03-10` ba `2027-03-10 06:40`                      | pathanor shomoy theke            |
| until    | kobe porjonto, same format. Shudhu tarikh dile oi din er shesh porjonto | `from` er din er shesh porjonto |
| stations | station er naam, comma diye: `Farmgate, Karwan Bazar` (app er moto banan, capital-small mile na gele o hobe) | kono station na |
| back     | train kobe phirbe, nijer bhashay: `Thursday 6:40 am`                | dekhabe na                       |

- `normal` pathale ekhon cholche emon sob notice shesh hoye jay. Metro abar
  chalu hole eta pathao.
- Kono field bhul likhle notice bad pore na. Oi field ta "na dile" er moto dhora
  hoy.
- Same notice duibar ashle phone e ekbar e thake.

### Teen ta udahoron

**1. Eid er din metro bondho** (tarikh DMTCL er ghoshona dekhe dibe):

- Title: `No metro on Eid day`
- Text: `Metro is closed for Eid-ul-Adha. It runs again the next morning.`
- Custom data:
  - `kind` = `closed`
  - `from` = `2027-05-17`
  - `until` = `2027-05-17`
  - `back` = `Tuesday 6:40 am`

Agei pathiye rakha jay. Phone e ager din raat 9 tay "Tomorrow: No metro on Eid
day" ar oi din shokal 6 tay "Today: No metro on Eid day" reminder ashbe. Oi din
Live e kono train dekhabe na.

**2. Duita station bondho, train na theme chole jacche:**

- Title: `Farmgate and Karwan Bazar closed`
- Text: `Trains pass without stopping there for a security check.`
- Custom data:
  - `kind` = `stations`
  - `stations` = `Farmgate, Karwan Bazar`
  - `until` = `2027-03-10 14:00`

Journey te keu Farmgate ba Karwan Bazar dile shotorko line dekhabe.

**3. Metro abar cholche:**

- Title: `Metro is running again`
- Text: `Trains are back on the usual timetable.`
- Custom data: `kind` = `normal`

## Phone e ki hoy

- **App khola thakle**: app nije notification dekhay.
- **App background e ba bondho thakle**: Android dekhay, "Metro service
  alerts" channel e. Tap korle Notices khule.
- **Home**: notice cholte thakle ba 2 diner moddhe shuru hole upore ekta card.
- **Notices**: "Metro service" e sob notice. Shesh howa notice 7 din "Earlier"
  e thake.
- **Live**: `closed` cholar shomoy kono train na. `stations` hole bondho station
  er naam.
- Keu Notices e **Metro alerts** off korle tar phone e notice ar reminder ashe
  na.
- Shukrobar bikal 3 tar age "No trains until about 3 pm (Friday)" app nije
  dekhay. Eta pathate hobe na.

## Jana shimabaddhota

- Notice pathanor **pore** jara app install kore, tara oi notice pay na.
- Settings theke app **Force stop** korle, abar na khola porjonto notice ashe
  na. Samsung e "Sleeping apps" e thakle deri hote pare.
- Phone e internet na thakle, net ashle notice ashe (Firebase 4 week porjonto
  rakhe).

## Prothom bar test

Firebase e notice pathiye tin bhabe dekho: app khola, app background e (home
button), ar app recent theke shoriye dewa. Tinbar e notification ashar kotha,
ar tap korle Notices khulbe.
