<p align="center">
  <img src="docs/store/feature.png" width="100%" alt="Dhaka Metro Ride: card balance, trains on the map and your ride, for MRT Line 6">
</p>

<p align="center">
  <a href="https://github.com/Farhan2580/metro-ride/raw/main/download/Dhaka-Metro-Ride.apk"><img src="docs/store/download.png" height="64" alt="Download APK for Android, 21 MB"></a>
  &nbsp;&nbsp;
  <a href="https://github.com/Farhan2580/metro-ride/raw/main/download/Dhaka-Metro-Ride-old-phones.apk"><img src="docs/store/download-old.png" height="64" alt="Download for old phones, Android, 19 MB"></a>
</p>

<p align="center">
  <img src="docs/store/home.png" width="19%" alt="Home: hold your MRT Pass to the phone and see the balance">
  <img src="docs/store/card.png" width="19%" alt="Card: every trip and fare">
  <img src="docs/store/live.png" width="19%" alt="Live: Line 6 trains on a 3D map">
  <img src="docs/store/ride.png" width="19%" alt="Ride: your speed and the next stop">
  <img src="docs/store/journey.png" width="19%" alt="Journey: the fare for any trip">
</p>

# Dhaka Metro Ride

An unofficial Android app for people who ride Dhaka's MRT Line 6. It reads
your metro card, shows where trains probably are, and follows your ride.

**Dhaka Metro Ride is not an official app and is not affiliated with DTCA or
DMTCL.** Train positions and times are estimates from the published schedule,
not live data from the metro.

## What it does

- **Card:** hold your MRT Pass to the back of the phone (NFC) to see the
  balance and recent trips. The app keeps every trip it reads, makes a PDF
  statement, and backs up to a file. It only reads the card; it never
  changes it and never handles money.
- **Live:** a 3D map and a line view of Line 6 with the trains where the
  timetable puts them, and when the next train reaches your station.
- **Ride:** on the train, your speed, the next stop and how far it is, from
  the phone's GPS, with an alarm before your station.
- **Journey:** time and fare between two stations.
- **Recharge and Notices:** how to recharge, and metro service notices.

## Install

1. Tap **Download APK** at the top of this page. It suits almost every
   phone from the last few years; for an older phone, tap **Old phones**.
   (Both files are also in the `download` folder.)
2. Open it, and allow your browser or file manager to install apps when
   Android asks.
3. Reading the card needs a phone with NFC switched on. Ride needs location.

Android only. There is no iPhone version.

## Privacy

Your card's trips, balance and backups stay on your phone. Location is used
only while a ride is running, and never leaves the phone.

## Build it yourself

Needs Flutter 3.50 or newer and the Android SDK.

```
flutter pub get
flutter build apk --release --split-per-abi
```

The 3D page is built from `live3d/` (`npm install`, then `npm run build`),
which writes `assets/live3d/live3d.js`.

Release builds are signed with the app's own key, named in
`android/key.properties`. That file and the key are never in this
repository; without them a build is signed with the debug key and cannot
update a copy installed from the download links.

## Credits

- Line 6 track and stations: © OpenStreetMap contributors, Open Database
  License (ODbL).
- Map tiles: OpenFreeMap, with OpenMapTiles.
- 3D map: MapLibre GL JS and three.js.
- Font: Plus Jakarta Sans, SIL Open Font License.
