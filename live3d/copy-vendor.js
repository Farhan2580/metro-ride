// Copies MapLibre GL JS (BSD-3-Clause) next to the bundle; three.js (MIT) is
// bundled into live3d.js.
const fs = require('fs');
const out = '../assets/live3d/';
for (const f of ['maplibre-gl.js', 'maplibre-gl.css']) fs.copyFileSync('node_modules/maplibre-gl/dist/' + f, out + f);
fs.copyFileSync('node_modules/maplibre-gl/LICENSE.txt', out + 'LICENSE-maplibre.txt');
fs.copyFileSync('node_modules/three/LICENSE', out + 'LICENSE-three.txt');
