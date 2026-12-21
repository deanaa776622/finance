import { chromium } from 'playwright-core';
import { mkdirSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
const SIZES = {
  '6.9-inch': [1320, 2868],
  '6.5-inch': [1284, 2778],
};
const NAMES = { 1: 'home', 2: 'trend', 3: 'target', 4: 'goal', 5: 'colors' };

const browser = await chromium.launch({ executablePath: process.env.CHROME ?? '/usr/local/bin/google-chrome' });
for (const [folder, [w, h]] of Object.entries(SIZES)) {
  const out = path.join(here, 'screenshots', folder);
  mkdirSync(out, { recursive: true });
  const page = await browser.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: 1 });
  for (const n of Object.keys(NAMES)) {
    await page.goto(`file://${here}/screens.html?n=${n}&w=${w}&h=${h}`);
    await page.waitForSelector('body[data-ready="1"]');
    const file = path.join(out, `0${n}-${NAMES[n]}.png`);
    await page.screenshot({ path: file });
    console.log(file);
  }
  await page.close();
}
await browser.close();
