#!/usr/bin/env node
// Çevrimdışı Google Fonts aynası.
// fonts.gstatic.com ve fonts.googleapis.com bu sandbox'ta engelli; Remotion (@remotion/google-fonts),
// HyperFrames ve Playwright sayfaları fontları oradan ister. Bu sunucu aynı istekleri npm'deki
// @fontsource paketlerinden karşılar. Chromium wrapper'ı (bin/chromium-headless-shell) iki host'u
// --host-resolver-rules ile buraya yönlendirir ve sunucu kapalıysa kendisi başlatır.
//
//   node toolkit/gfonts-mirror.mjs serve              # 127.0.0.1:$GFONTS_PORT (varsayılan 47443)
//   node toolkit/gfonts-mirror.mjs prefetch <proje>   # projenin kullandığı aileleri önceden indir
import fs from 'node:fs';
import path from 'node:path';
import https from 'node:https';
import os from 'node:os';
import {execFileSync} from 'node:child_process';
import vm from 'node:vm';

const PORT = Number(process.env.GFONTS_PORT || 47443);
const ROOT = process.env.GFONTS_DIR || '/home/user/video-tools/gfonts';
const CACHE = path.join(ROOT, 'fontsource');
const PKG_ROOTS = [
  ...(process.env.GFONTS_PKG_ROOTS || '').split(':').filter(Boolean),
  '/home/user/video-tools/node/node_modules',
  '/home/user/video-tools/opus-motion-library/node_modules',
  '/home/user/ArenaPlus/remotion/node_modules',
  '/home/user/.claude/skills/shorts/remotion/node_modules',
];
const log = (...a) => console.log(new Date().toISOString().slice(11, 19), ...a);

// --- @remotion/google-fonts meta: URL segmenti (ör. "archivoblack") -> modül dosyaları
let famIndex;
function families() {
  if (famIndex) return famIndex;
  famIndex = new Map();
  for (const r of PKG_ROOTS) {
    const dir = path.join(r, '@remotion/google-fonts/dist/cjs');
    if (!fs.existsSync(dir)) continue;
    for (const f of fs.readdirSync(dir)) {
      if (!f.endsWith('.js') || ['base.js', 'index.js'].includes(f)) continue;
      const key = f.slice(0, -3).toLowerCase();
      if (!famIndex.has(key)) famIndex.set(key, []);
      famIndex.get(key).push(path.join(dir, f));
    }
  }
  return famIndex;
}
const infoCache = new Map();
function infosFor(key) {
  return (families().get(key.toLowerCase()) || []).map((p) => {
    if (!infoCache.has(p)) {
      // require() kullanma: farklı Remotion sürümleri aynı süreçte "Multiple versions" hatası veriyor.
      // getInfo() saf bir nesne literal'i; kaynaktan çıkarıp izole bağlamda değerlendir.
      try {
        const src = fs.readFileSync(p, 'utf8');
        const a = src.indexOf('const getInfo = () => (');
        const b = src.indexOf(');\nexports.getInfo', a);
        infoCache.set(p, a < 0 || b < 0 ? null : vm.runInNewContext('(' + src.slice(a + 'const getInfo = () => ('.length, b) + ')', {}, {timeout: 1000}));
      } catch { infoCache.set(p, null); }
    }
    return infoCache.get(p);
  }).filter(Boolean);
}

// --- @fontsource paketleri (npm) -> CACHE/<id>/files/*.woff2
const failedPkgs = new Set();
const fsId = (family) => family.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');
// @remotion/google-fonts bazı adlarda rakamı yazıyla veriyor ("Source Serif Four"); gerçek adı CSS URL'sinden al
const googleName = (info) => {
  try { return new URL(info.url).searchParams.get('family').split(':')[0]; } catch { return info.fontFamily; }
};
function ensurePackage(id, variable = false) {
  const dir = path.join(CACHE, variable ? `${id}@variable` : id);
  if (fs.existsSync(path.join(dir, 'files'))) return dir;
  if (failedPkgs.has(dir)) return null;
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'gf-'));
  try {
    for (const name of variable ? [`@fontsource-variable/${id}`] : [`@fontsource/${id}`, `@fontsource-variable/${id}`]) {
      try {
        const out = execFileSync('npm', ['pack', name, '--silent', '--pack-destination', tmp], {encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], timeout: 60000}).trim().split('\n').pop();
        fs.mkdirSync(dir, {recursive: true});
        execFileSync('tar', ['xzf', path.join(tmp, out), '-C', dir, '--strip-components=1']);
        log('indirildi', name);
        return dir;
      } catch {}
    }
    failedPkgs.add(dir);
    log('bulunamadı @fontsource', variable ? `${id} (variable)` : id);
    return null;
  } finally {
    fs.rmSync(tmp, {recursive: true, force: true});
  }
}
function fontFile(family, style, weight, subset, variable = false) {
  const id = fsId(family);
  const sub = String(subset).replace(/[[\]]/g, '');
  if (variable) {  // değişken font: önce @fontsource-variable (tüm eksenler 'full', yoksa 'wght')
    const vdir = ensurePackage(id, true);
    if (vdir) {
      const vf = fs.readdirSync(path.join(vdir, 'files')).filter((f) => f.endsWith('.woff2'));
      const hit = [`${id}-${sub}-full-${style}.woff2`, `${id}-${sub}-wght-${style}.woff2`].find((f) => vf.includes(f))
        || vf.find((f) => f.startsWith(`${id}-${sub}-`) && f.endsWith(`-${style}.woff2`));
      if (hit) return path.join(vdir, 'files', hit);
    }
    weight = '400';
  }
  const dir = ensurePackage(id);
  if (!dir) return null;
  const files = fs.readdirSync(path.join(dir, 'files')).filter((f) => f.endsWith('.woff2'));
  const want = [`${id}-${sub}-${weight}-${style}.woff2`, `${id}-${sub}-wght-${style}.woff2`, `${id}-latin-${weight}-${style}.woff2`];
  const hit = want.find((f) => files.includes(f))
    || files.find((f) => f.endsWith(`-${weight}-${style}.woff2`))
    || files.find((f) => f.endsWith(`-${style}.woff2`)) || files[0];
  return hit ? path.join(dir, 'files', hit) : null;
}

// fonts.gstatic.com/s/<aile>/<sürüm>/<hash>.woff2 -> {family, style, weight, subset}
function resolveGstatic(pathname) {
  const seg = pathname.split('/')[2] || '';
  const infos = infosFor(seg);
  for (const info of infos) {
    for (const [style, weights] of Object.entries(info.fonts)) {
      for (const [weight, subsets] of Object.entries(weights)) {
        for (const [subset, url] of Object.entries(subsets)) {
          if (new URL(url).pathname === pathname) return {family: googleName(info), style, weight, subset};
        }
      }
    }
  }
  for (const info of infos) {
    for (const ff of info.variable?.fontFaces || []) {
      if (new URL(ff.src).pathname === pathname) return {family: googleName(info), style: ff.style, weight: '400', subset: ff.subset, variable: true};
    }
  }
  return infos[0] ? {family: googleName(infos[0]), style: 'normal', weight: '400', subset: 'latin', approx: true} : null;
}

// fonts.googleapis.com/css2?family=Inter:ital,wght@0,400;1,700 (ve eski /css?family=Inter:400,700i|Roboto)
function css(url) {
  const blocks = [];
  const specs = url.pathname === '/css2'
    ? url.searchParams.getAll('family')
    : (url.searchParams.get('family') || '').split('|').filter(Boolean);
  for (const spec of specs) {
    const [rawName, axes = ''] = spec.split(':');
    const name = rawName.replace(/\+/g, ' ').trim();
    const info = infosFor(name.replace(/[^A-Za-z0-9]/g, ''))[0];
    if (!info) { blocks.push(`/* bilinmeyen aile: ${name} */`); continue; }
    const pairs = [];
    const allW = (style) => Object.keys(info.fonts[style] || {});
    if (url.pathname === '/css2' && axes.includes('@')) {
      const [names, tuples] = axes.split('@');
      const keys = names.split(',');
      for (const t of tuples.split(';')) {
        const vals = t.split(',');
        const style = keys.includes('ital') && vals[keys.indexOf('ital')] === '1' ? 'italic' : 'normal';
        const w = keys.includes('wght') ? vals[keys.indexOf('wght')] : '400';
        if (w.includes('..')) {
          const [a, b] = w.split('..').map(Number);
          for (const x of allW(style)) if (+x >= a && +x <= b) pairs.push([style, x]);
        } else pairs.push([style, w]);
      }
    } else if (axes) {
      for (const v of axes.split(',')) {
        const style = /i(talic)?$/.test(v) ? 'italic' : 'normal';
        const w = v.replace(/i(talic)?$/, '').replace('regular', '400').replace('bold', '700') || '400';
        pairs.push([style, w]);
      }
    } else pairs.push(['normal', info.fonts.normal?.['400'] ? '400' : allW('normal')[0]]);
    for (const [style, weight] of pairs) {
      for (const [subset, src] of Object.entries(info.fonts[style]?.[weight] || {})) {
        blocks.push(`/* ${subset} */\n@font-face {\n  font-family: '${name}';\n  font-style: ${style};\n  font-weight: ${weight};\n  font-display: swap;\n  src: url(${src}) format('woff2');\n${info.unicodeRanges[subset] ? `  unicode-range: ${info.unicodeRanges[subset]};\n` : ''}}`);
      }
    }
  }
  return blocks.join('\n');
}

function certs() {
  fs.mkdirSync(ROOT, {recursive: true});
  const key = path.join(ROOT, 'key.pem'), cert = path.join(ROOT, 'cert.pem');
  if (!fs.existsSync(key) || !fs.existsSync(cert)) {
    execFileSync('openssl', ['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-keyout', key, '-out', cert, '-days', '3650',
      '-subj', '/CN=fonts.gstatic.com', '-addext', 'subjectAltName=DNS:fonts.gstatic.com,DNS:fonts.googleapis.com'], {stdio: 'ignore'});
  }
  return {key: fs.readFileSync(key), cert: fs.readFileSync(cert)};
}

function serve() {
  https.createServer(certs(), (req, res) => {
    const host = (req.headers.host || '').split(':')[0];
    const url = new URL(req.url, `https://${host}`);
    const head = {'Access-Control-Allow-Origin': '*', 'Cache-Control': 'public, max-age=31536000'};
    try {
      if (host === 'fonts.googleapis.com' && ['/css', '/css2'].includes(url.pathname)) {
        res.writeHead(200, {...head, 'Content-Type': 'text/css; charset=utf-8'});
        return res.end(css(url));
      }
      if (host === 'fonts.gstatic.com' && url.pathname.startsWith('/s/')) {
        const r = resolveGstatic(url.pathname);
        const file = r && fontFile(r.family, r.style, r.weight, r.subset, r.variable);
        if (file) {
          if (r.approx) log('yaklaşık eşleşme', url.pathname, '->', path.basename(file));
          res.writeHead(200, {...head, 'Content-Type': 'font/woff2'});
          return fs.createReadStream(file).pipe(res);
        }
      }
      log('404', host + url.pathname);
      res.writeHead(404, head);
      res.end('not found');
    } catch (e) {
      log('500', host + url.pathname, e.message);
      res.writeHead(500, head);
      res.end(String(e.message));
    }
  }).listen(PORT, '127.0.0.1', () => log(`gfonts-mirror https://127.0.0.1:${PORT} (cache: ${CACHE})`));
}

function prefetch(dirs) {
  for (const d of dirs) {
    const src = fs.existsSync(path.join(d, 'src')) ? path.join(d, 'src') : d;
    const out = execFileSync('grep', ['-rhoE', '@remotion/google-fonts/[A-Za-z0-9]+', src, '--include=*.ts', '--include=*.tsx', '--include=*.js', '--include=*.jsx', '--include=*.mjs'], {encoding: 'utf8'}).split('\n');
    const names = [...new Set(out.filter(Boolean).map((s) => s.split('/').pop()))];
    let ok = 0;
    for (const n of names) {
      const info = infosFor(n)[0];
      if (info && ensurePackage(fsId(googleName(info)))) ok++;
      else console.log('eksik:', n);
    }
    console.log(`${d}: ${ok}/${names.length} aile hazır`);
  }
}

const [cmd, ...rest] = process.argv.slice(2);
if (cmd === 'serve') serve();
else if (cmd === 'prefetch' && rest.length) prefetch(rest);
else { console.error('kullanım: gfonts-mirror.mjs serve | prefetch <proje> [...]'); process.exit(2); }
