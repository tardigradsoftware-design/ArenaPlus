#!/usr/bin/env node
// Playwright'a yerel Chromium'u tanıtır (cdn.playwright.dev bu sandbox'ta engelli).
// Projedeki playwright-core sürümünün beklediği revizyon klasörlerine wrapper'ı bağlar.
//
//   node toolkit/playwright-browser.mjs <playwright-kurulu-klasör> [...]
//
// PLAYWRIGHT_BROWSERS_PATH (env.sh) altına yazar; aynı Playwright sürümü için bir kez yeterli.
import fs from 'node:fs';
import path from 'node:path';
import {createRequire} from 'node:module';

const wrapper = process.env.CHROMIUM_HEADLESS_SHELL || '/home/user/video-tools/bin/chromium-headless-shell';
const root = process.env.PLAYWRIGHT_BROWSERS_PATH || '/home/user/video-tools/ms-playwright';
const dirs = process.argv.slice(2);
if (!dirs.length) {
  console.error('kullanım: node toolkit/playwright-browser.mjs <klasör> [...]');
  process.exit(2);
}

const layout = {
  // Linux x64 düzeni (playwright-core registry): klasör adı -> çalıştırılabilir dosya
  'chromium': (rev) => [`chromium-${rev}`, 'chrome-linux64/chrome'],
  'chromium-headless-shell': (rev) => [`chromium_headless_shell-${rev}`, 'chrome-headless-shell-linux64/chrome-headless-shell'],
};

let failed = 0;
for (const d of dirs) {
  try {
    const req = createRequire(path.join(path.resolve(d), 'package.json'));
    const browsersJson = path.join(path.dirname(req.resolve('playwright-core/package.json')), 'browsers.json');
    const {browsers} = JSON.parse(fs.readFileSync(browsersJson, 'utf8'));
    for (const b of browsers) {
      if (!layout[b.name]) continue;
      const [folder, exe] = layout[b.name](b.revision);
      const target = path.join(root, folder, exe);
      fs.mkdirSync(path.dirname(target), {recursive: true});
      try { fs.unlinkSync(target); } catch {}
      fs.symlinkSync(wrapper, target);
      fs.writeFileSync(path.join(root, folder, 'INSTALLATION_COMPLETE'), '');
      console.log(`ok   ${b.name} r${b.revision} (beklenen Chrome ${b.browserVersion}) -> ${target}`);
    }
  } catch (e) {
    failed++;
    console.error(`FAIL ${d}: ${e.message}`);
  }
}
process.exit(failed ? 1 : 0);
