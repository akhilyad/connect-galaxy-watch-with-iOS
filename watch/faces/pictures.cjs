// Takes each face's picture. Run after changing a face: node watch/faces/pictures.cjs
const { chromium } = require('playwright'), { execFileSync } = require('child_process'), fs = require('fs'), path = require('path');
const run = (...a) => execFileSync('python3', [path.join(__dirname, 'faces.py'), ...a], { encoding: 'utf8' });
(async () => {
  const browser = await chromium.launch(), page = await browser.newPage({ viewport: { width: 450, height: 450 } });
  const assets = path.join(__dirname, '../../iphone/Onyx/Assets.xcassets');
  for (const line of run('list').trim().split('\n')) {
    const [face, colour] = line.split(' '), html = path.join(require('os').tmpdir(), 'face.html');
    fs.writeFileSync(html, run('page', face, colour));
    await page.goto('file://' + html);
    await page.evaluate(() => document.fonts.ready);
    const png = path.join(__dirname, 'previews', `${face}-${colour}.png`);
    await page.screenshot({ path: png, omitBackground: true });
    const set = path.join(assets, `face-${face}-${colour}.imageset`);
    fs.mkdirSync(set, { recursive: true });
    fs.copyFileSync(png, path.join(set, 'face.png'));
    fs.writeFileSync(path.join(set, 'Contents.json'), JSON.stringify({ images: [{ filename: 'face.png', idiom: 'universal' }], info: { author: 'xcode', version: 1 } }, null, 2) + '\n');
  }
  await browser.close();
})();
