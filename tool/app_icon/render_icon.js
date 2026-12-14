// node render_icon.js <resDir> : the station scene as the app icon, every density.
// Adaptive foreground: the whole 108dp canvas. Legacy icon: its middle 72dp,
// as a rounded square, for phones older than Android 8.
const fs = require('fs');
const path = require('path');
const puppeteer = require('puppeteer-core');
const svg = require('./scene.js').scene();
const uri = 'data:image/svg+xml;base64,' + Buffer.from(svg).toString('base64');
const dens = { mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 };
(async () => {
  const b = await puppeteer.launch({ executablePath: 'C:/Program Files/Google/Chrome/Application/chrome.exe', headless: 'new' });
  const p = await b.newPage();
  for (const [d, k] of Object.entries(dens)) {
    const dir = path.join(process.argv[2], `mipmap-${d}`);
    fs.mkdirSync(dir, { recursive: true });
    const fg = Math.round(108 * k), leg = Math.round(48 * k);
    await p.setViewport({ width: fg, height: fg, deviceScaleFactor: 1 });
    await p.setContent(`<html><body style="margin:0"><img src="${uri}" style="width:${fg}px;height:${fg}px;display:block"></body></html>`, { waitUntil: 'load' });
    await p.screenshot({ path: path.join(dir, 'ic_launcher_foreground.png'), clip: { x: 0, y: 0, width: fg, height: fg } });
    // Legacy: the visible middle, inset a little inside a rounded square.
    const inner = Math.round(leg * 0.92), off = (leg - inner) / 2;
    await p.setViewport({ width: leg, height: leg, deviceScaleFactor: 1 });
    await p.setContent(`<html><body style="margin:0;background:transparent"><div style="position:absolute;left:${off}px;top:${off}px;width:${inner}px;height:${inner}px;border-radius:22%;overflow:hidden">
      <img src="${uri}" style="width:${inner * 1.5}px;height:${inner * 1.5}px;margin:${-inner * 0.25}px"></div></body></html>`, { waitUntil: 'load' });
    await p.screenshot({ path: path.join(dir, 'ic_launcher.png'), omitBackground: true, clip: { x: 0, y: 0, width: leg, height: leg } });
  }
  await b.close();
})();
