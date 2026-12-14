# App icon

The icon is a small 3D scene: a Line 6 train pulling into an arched station,
seen from the platform (after a photo of Agargaon). `scene.js` builds it in
metres and projects it through a pinhole camera, so it stays in true
perspective; `icon.svg` is its output.

To change it, edit `scene.js`, then write every size into the Android app:

```
npm install puppeteer-core          # once, anywhere on NODE_PATH
node tool/app_icon/render_icon.js android/app/src/main/res
```

It needs Google Chrome at `C:/Program Files/Google/Chrome/Application/chrome.exe`
(change the path in `render_icon.js` for another machine).
