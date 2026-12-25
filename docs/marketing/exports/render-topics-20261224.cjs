// Duo and iPad, fifth App Store artwork. Render into a separate folder.
const { chromium } = require(process.env.PLAYWRIGHT_PATH || 'playwright');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');

const devices = { DUO: [2007, 2853], ipad: [2064, 2752] };
const locales = { 'zh-Hans': 'zh', 'zh-Hant': 'zh-Hant', en: 'en' };

async function render(browser, root, device, locale) {
  const [width, height] = devices[device];
  const source = path.join(__dirname, device, 'source', '20261224-topics', locale);
  const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 });
  await page.goto(pathToFileURL(path.join(source, 'layout.html')).href);
  await page.evaluate(async () => {
    await document.fonts.ready;
    await Promise.all([...document.images].map(image => image.decode()));
    if ([...document.fonts].some(font => font.status !== 'loaded')) throw Error('Font load failed');
    const art = document.querySelector('.art').getBoundingClientRect();
    const header = document.querySelector('header').getBoundingClientRect();
    if (header.bottom >= art.top || header.right > innerWidth || art.bottom > innerHeight ||
        art.left < 0 || art.right > innerWidth) throw Error('Check header and art bounds');
    for (const [selector, lines] of [['h1', 2], ['p', 1]]) {
      const el = document.querySelector(selector);
      const height = lines * parseFloat(getComputedStyle(el).lineHeight);
      if (el.scrollWidth > el.clientWidth || Math.abs(height - el.offsetHeight) > 1) {
        throw Error('Review wrapping in ' + el.innerText);
      }
    }
  });
  const png = await page.screenshot();
  if (png.readUInt32BE(16) !== width || png.readUInt32BE(20) !== height ||
      png[24] !== 8 || png[25] !== 2) throw Error('Expected correct dimensions and RGB8 PNG');
  const dir = path.join(root, device, locale, '20261224');
  fs.mkdirSync(dir, { recursive: true });
  const output = path.join(dir, '05-topics-' + locales[locale] + '.png');
  fs.writeFileSync(output, png, { flag: 'wx' });
  console.log(output, width, height);
  await page.close();
}

async function main(root, ...selected) {
  if (!root) throw Error('Usage: node render-topics-20261224.cjs <output-dir> [zh-Hans|zh-Hant|en ...]');
  const browser = await chromium.launch({
    executablePath: process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    args: ['--allow-file-access-from-files', '--disable-gpu', '--num-raster-threads=1']
  });
  try {
    for (const locale of selected.length ? selected : Object.keys(locales)) {
      if (!Object.hasOwn(locales, locale)) throw Error('Unknown locale');
      for (const device of Object.keys(devices)) await render(browser, root, device, locale);
    }
  } finally {
    await browser.close();
  }
}

main(...process.argv.slice(2)).catch(e => { console.error(e); process.exitCode = 1; });
