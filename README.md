# Dhaka Metro Ride

An unofficial Android app for people who ride Dhaka's MRT Line 6. It reads
your metro card, shows where trains probably are, and follows your ride.

**Dhaka Metro Ride is not an official app and is not affiliated with DTCA or
DMTCL.** Train positions and times are estimates from the published schedule,
not live data from the metro.

## Download

**[Download Dhaka Metro Ride (APK, 21 MB)](https://github.com/Farhan2580/metro-ride/raw/main/download/Dhaka-Metro-Ride.apk)** for almost every
Android phone from the last few years.

Older phone? [Download the version for old phones (19 MB)](https://github.com/Farhan2580/metro-ride/raw/main/download/Dhaka-Metro-Ride-old-phones.apk).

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

1. Download the APK with a link under **Download** above (the files are in
   the `download` folder): `Dhaka-Metro-Ride.apk` suits almost every phone
   from the last few years; `Dhaka-Metro-Ride-old-phones.apk` is for older
   ones.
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
