const { createRequire } = require('node:module');
const req = createRequire('/Users/Claudio/Dev/bikeshop-erp/package.json');
const { chromium } = req('playwright-core');
const path = require('node:path');
(async () => {
  const b = await chromium.launch({ executablePath: '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', headless: true, args: ['--allow-file-access-from-files'] });
  const p = await b.newPage({ viewport: { width: 1200, height: 630 }, deviceScaleFactor: 1 });
  await p.goto('file://' + path.resolve(process.argv[2] || '.', 'tarjeta.html'));
  await p.evaluate(() => document.fonts.ready);
  await p.waitForTimeout(400);
  await p.screenshot({ path: path.resolve(process.argv[2] || '.', 'tarjeta.jpg'), type: 'jpeg', quality: 86, clip: { x: 0, y: 0, width: 1200, height: 630 } });
  await b.close();
})();
