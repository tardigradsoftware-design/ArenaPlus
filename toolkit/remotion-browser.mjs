#!/usr/bin/env node
// Bir Remotion projesine yerel Chromium'u "indirilmiş tarayıcı" olarak tanıtır.
// Remotion Chrome'u remotion.media'dan indirmek istiyor (bu sandbox'ta engelli) ve
// tarayıcı yolu için ortam değişkeni okumuyor. Bu betik, projenin kendi
// @remotion/renderer sürümünün beklediği önbellek yoluna wrapper'ı bağlar.
//
//   node toolkit/remotion-browser.mjs <remotion-proje-klasörü> [...]
//
// Not: Remotion önbelleği çalışma dizinine (cwd) göre bulur. Node API kullanan
// betikleri (ör. claude-shorts render.mjs) proje klasörünün içinden çalıştır.
import fs from 'node:fs';
import path from 'node:path';
import {createRequire} from 'node:module';

const wrapper = process.env.CHROMIUM_HEADLESS_SHELL || '/home/user/video-tools/bin/chromium-headless-shell';
if (!fs.existsSync(wrapper)) {
  console.error(`chromium wrapper yok: ${wrapper} (önce toolkit/install.sh)`);
  process.exit(1);
}

const dirs = process.argv.slice(2);
if (!dirs.length) {
  console.error('kullanım: node toolkit/remotion-browser.mjs <proje> [...]');
  process.exit(2);
}

let failed = 0;
for (const d of dirs) {
  const dir = path.resolve(d);
  try {
    const req = createRequire(path.join(dir, 'package.json'));
    const fetcherPath = path.join(path.dirname(req.resolve('@remotion/renderer/package.json')), 'dist/browser/BrowserFetcher.js');
    process.chdir(dir); // önbellek yolu cwd'ye göre hesaplanıyor
    const bf = req(fetcherPath);
    // Remotion ≥4.0.54x: getRevisionInfo({chromeMode, version}); daha eski 4.0.x: getRevisionInfo(chromeMode)
    const modern = typeof bf.getPlatform === 'function';
    const revision = () => modern
      ? bf.getRevisionInfo({chromeMode: 'headless-shell', version: null})
      : bf.getRevisionInfo('headless-shell');
    const version = modern
      ? bf.getExpectedVersion({version: null, chromeMode: 'headless-shell', platform: bf.getPlatform()})
      : bf.TESTED_VERSION;
    const info = revision();
    const versionFolder = path.dirname(info.folderPath);
    fs.mkdirSync(path.dirname(info.executablePath), {recursive: true});
    try { fs.unlinkSync(info.executablePath); } catch {}
    fs.symlinkSync(wrapper, info.executablePath);
    fs.writeFileSync(path.join(versionFolder, 'VERSION'), version);
    const check = revision();
    console.log(`${check.local ? 'ok  ' : 'FAIL'} ${dir} -> ${info.executablePath}`);
    if (!check.local) failed++;
  } catch (e) {
    failed++;
    console.error(`FAIL ${dir}: ${e.message}`);
  }
}
process.exit(failed ? 1 : 0);
