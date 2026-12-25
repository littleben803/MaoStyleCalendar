// Render into a new directory, never overwrite an archived PNG.
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { chromium } = require(process.env.PLAYWRIGHT_PATH || 'playwright');

const suffix = { 'zh-Hans': 'zh', 'zh-Hant': 'zh-Hant', en: 'en' };

async function render(locale, dir) {
  if (!Object.hasOwn(suffix, locale) || !dir) {
    throw Error('Usage: node render.cjs <zh-Hans|zh-Hant|en> <output-directory>');
  }
  fs.mkdirSync(dir, { recursive: true });
  const output = path.resolve(dir, '05-topics-' + suffix[locale] + '.png');
  const browser = await chromium.launch({
    executablePath: process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    args: ['--allow-file-access-from-files']
  });
  try {
    const page = await browser.newPage({ viewport: { width: 1206, height: 2622 }, deviceScaleFactor: 1 });
    await page.goto(pathToFileURL(path.join(__dirname, locale, 'layout.html')).href);
    const report = await page.evaluate(async () => {
      await document.fonts.ready;
      await Promise.all([...document.images].map(i => i.decode()));
      const boxes = [...document.querySelectorAll('h1,p,.art')].map(e => ({
        name: e.className || e.tagName, text: e.innerText, rect: e.getBoundingClientRect().toJSON(),
        fits: e.scrollWidth <= e.clientWidth
      }));
      return { boxes, fonts: [...document.fonts].map(f => f.status),
        source: [...document.images].map(i => [i.naturalWidth, i.naturalHeight]) };
    });
    if (report.fonts.some(f => f !== 'loaded') || report.boxes.some(({ fits, rect }) =>
        !fits || rect.bottom > 2622 || rect.right > 1206 || rect.left < 0 || rect.top < 0) ||
        report.boxes[1].rect.bottom >= report.boxes[2].rect.top) throw Error('Check layout or fonts');
    const png = await page.screenshot();
    if (png.readUInt32BE(16) !== 1206 || png.readUInt32BE(20) !== 2622 ||
        png[24] !== 8 || png[25] !== 2) throw Error('Expected 1206 × 2622 RGB8 PNG');
    fs.writeFileSync(output, png, { flag: 'wx' });
    console.log(JSON.stringify(report, null, 2));
  } finally {
    await browser.close();
  }
}

render(...process.argv.slice(2)).catch(e => { console.error(e); process.exitCode = 1; });
