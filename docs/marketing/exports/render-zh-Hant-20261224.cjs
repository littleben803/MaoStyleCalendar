// Rebuild the four-page campaigns and the two standalone App Store placements.
// The separate Topics source has its own renderer for all three languages.
const { chromium } = require(process.env.PLAYWRIGHT_PATH || 'playwright');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');

const sizes = {
  iphone: [1206, 2622], DUO: [2007, 2853], ipad: [2064, 2752],
  header: [3840, 1646], 'search-results': [3840, 2560]
};
const names = ['01-widgets', '02-today', '03-yearbook', '04-wallpaper'];

async function render(browser, device, root) {
  const [width, height] = sizes[device];
  const standalone = device === 'header' || device === 'search-results';
  const files = standalone
    ? ['AppStore-' + (device === 'header' ? 'header' : 'search') + '-zh-Hant-' + width + 'x' + height]
    : names.map(n => n + '-zh-Hant');
  const page = await browser.newPage({ viewport: { width: width * files.length, height }, deviceScaleFactor: 1 });
  const source = path.join(__dirname, device, 'source', '20261224-zh-Hant', 'layout.html');
  await page.goto(pathToFileURL(source).href);
  const checks = await page.evaluate(async () => {
    await document.fonts.ready;
    await Promise.all([...document.images].map(i => i.decode()));
    if ([...document.fonts].some(f => f.status !== 'loaded')) throw Error('Font failed to load');
    for (const e of document.querySelectorAll('h1,p')) {
      if (e.scrollWidth > e.clientWidth + 1) throw Error(e.innerText);
    }
    for (const section of document.querySelectorAll('section')) {
      const frame = section.getBoundingClientRect();
      const text = section.querySelector('header').getBoundingClientRect();
      const art = section.querySelector('.art').getBoundingClientRect();
      if (text.bottom > art.top || art.bottom > frame.bottom || art.left < frame.left || art.right > frame.right) {
        throw Error('Outside layout: ' + section.className);
      }
    }
    const copy = document.querySelector('[data-key]')?.getBoundingClientRect();
    if (copy && (copy.left < 836 || copy.top < 765 || copy.right > 3004 || copy.bottom > 1795)) {
      throw Error('Search copy outside safe area');
    }
    return [...document.querySelectorAll('h1')].map(e => e.innerText);
  });
  const dir = path.join(root, device, 'zh-Hant', '20261224');
  fs.mkdirSync(dir, { recursive: true });
  for (const [i, file] of files.entries()) {
    const png = await page.screenshot({ clip: { x: i * width, y: 0, width, height } });
    if (png.readUInt32BE(16) !== width || png.readUInt32BE(20) !== height ||
        png[24] !== 8 || png[25] !== 2) throw Error('Expected opaque RGB8 PNG');
    fs.writeFileSync(path.join(dir, file + '.png'), png, { flag: 'wx' });
  }
  console.log(device, width, height, checks);
  await page.close();
}

async function main(root, ...devices) {
  if (!root) throw Error('Usage: node render-zh-Hant-20261224.cjs <output-directory> [device ...]');
  const browser = await chromium.launch({
    executablePath: process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    args: ['--allow-file-access-from-files', '--disable-gpu', '--num-raster-threads=1']
  });
  try {
    for (const d of devices.length ? devices : Object.keys(sizes)) await render(browser, d, root);
  } finally { await browser.close(); }
}

main(...process.argv.slice(2)).catch(e => { console.error(e); process.exitCode = 1; });
