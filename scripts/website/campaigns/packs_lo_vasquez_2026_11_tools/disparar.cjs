// Renders each background page at its size and density to PNG.
const { createRequire } = require('node:module');
const req = createRequire(process.cwd() + '/package.json');
const { chromium } = req('playwright-core');
const path = require('node:path');
const jobs = [
  ['hero-d', 1920, 440, 1.5],
  ['hero-m', 390, 380, 3],
  ['guia-packs', 390, 507, 1080 / 390],
  ['luz-ae0322', 240, 240, 2],
  ['check', 36, 36, 2, true],
];
(async () => {
  const dir = process.argv[2];
  const b = await chromium.launch({ executablePath: '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', headless: true });
  for (const [name, w, h, scale, clear] of jobs) {
    const p = await b.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: scale });
    await p.goto('file://' + path.resolve(dir, name + '.html'));
    await p.waitForLoadState('load');
    await p.waitForTimeout(400);
    await p.screenshot({ path: path.resolve(dir, name + '.png'), clip: { x: 0, y: 0, width: w, height: h }, omitBackground: !!clear });
    await p.close();
  }
  await b.close();
})();
