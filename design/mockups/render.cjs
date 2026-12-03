// Renders a mock-up page to a PNG at twice real size, using the kit's tokens.
//   node design/mockups/render.cjs design/mockups/kit.html design/kit.png
// Needs Playwright with Chromium (npm install playwright).
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');
(async () => {
  const [, , html, out] = process.argv;
  const css = fs.readFileSync(path.join(__dirname, '..', 'tokens.css'), 'utf8');
  const vars = (block) => Object.fromEntries([...block.matchAll(/(--[\w-]+):\s*([^;]+);/g)].map((m) => [m[1], m[2].trim()]));
  const [rootPart, lightPart] = css.split('@media (prefers-color-scheme: light)');
  const KIT = { dark: vars(rootPart), light: vars(lightPart || '') };
  const browser = await chromium.launch();
  const page = await browser.newPage({ deviceScaleFactor: 2, viewport: { width: 2000, height: 1000 } });
  await page.addInitScript((k) => { window.KITVARS = k; }, KIT);
  await page.goto('file://' + path.resolve(html));
  await page.waitForTimeout(300);
  const box = await page.locator('.page').boundingBox();
  await page.screenshot({ path: out, clip: box, fullPage: true });
  await browser.close();
})();
