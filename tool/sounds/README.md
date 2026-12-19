# App sounds

The short sounds in `assets/sounds/` (a card read, a card that couldn't be
read, "I've paid", money landing on the card, and the station alarm) are soft
bells made from a few sine partials. `make_sounds.js` draws them and writes
the WAV files:

    node tool/sounds/make_sounds.js

Live's train sounds are made while the page runs, in `live3d/src/sound.js`.
