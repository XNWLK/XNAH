// Checks what tools/sync-accounts.js does with the files (how the data is joined: tools/tests-64-sync-history.lua):
// a second run changes nothing; a run that is cut off, fails or meets a damaged file leaves every account with its old
// file or its complete new one; old backups are deleted only when nothing in them can be missed. Works on small made-up
// accounts in a temporary folder, never on the game's.
//   node tools/check-sync.js
const fs = require('fs'), os = require('os'), path = require('path'), { spawnSync } = require('child_process');
const ROOT = path.join(__dirname, '..');
const RUNNER = [path.join(ROOT, 'node_modules'), path.join(__dirname, 'node_modules'),
  path.join(ROOT, '..', 'warlock-sim-addon', 'tools', 'node_modules')].find(d => fs.existsSync(path.join(d, 'fengari', 'package.json')));
if (!RUNNER) { console.log('SKIPPED: fengari not found'); process.exit(0); }
const stage = fs.mkdtempSync(path.join(os.tmpdir(), 'xnah-check-sync-'));
let passed = 0, failed = 0;
const ok = (title, cond, more) => { if (cond) passed++; else { failed++; console.log('FAIL ' + title + (more ? '\n  ' + more : '')); } };

// ---- the program as in the download, and three accounts
for (const f of ['tools/sync-accounts.js', 'tools/sync-accounts.lua', 'XNAH/SaveFormat.lua', 'XNAH/WorthRules.lua']) {
  fs.mkdirSync(path.dirname(path.join(stage, f)), { recursive: true });
  fs.copyFileSync(path.join(ROOT, f), path.join(stage, f));
}
fs.symlinkSync(RUNNER, path.join(stage, 'node_modules'), 'junction');
const NAMES = ['1#1', '1#2', 'BIG'], WTF = path.join(stage, 'WTF'), BACKUPS = path.join(stage, 'private', 'backups');
const file = n => path.join(WTF, 'Account', n, 'SavedVariables', 'XNAH.lua');
// (as the game writes them: Windows line ends; a byte that is no text, a text with quotes and a line end, odd numbers)
const save = (n, day, items) => Buffer.from(('\nXNAHDB = {\n["v"] = 2,\n["settings"] = {\n["note' + n + '"] = "a \\"b\\" \\\\ \\n \\195\\169 \xff",\n' +
  '["x"] = -79.999649047852,\n["e"] = 1e-05,\n["on"] = false,\n},\n["chars"] = {\n["Char ' + n + '"] = {\n["realm"] = "R",\n["at"] = ' + (1797000000 + n) +
  ',\n["money"] = ' + n + '0000,\n},\n},\n["realms"] = {\n["R"] = {\n["scans"] = {\n},\n["ledger"] = {\n["sales"] = {\n{\n["t"] = 1797000001.5,\n["name"] = "Cloth",\n' +
  '["char"] = "Char ' + n + '",\n["money"] = 5,\n["count"] = 1,\n}, -- [1]\n},\n},\n["items"] = {\n' + items.map(k => '["' + k + '"] = {\n"",\n"' +
    [day, day + n].map(d => d.toString(36) + ',a,b,c,1').join(';') + '",\n"Item ' + k + '",\n' + (day + n) * 86400 + ',\n5,\n1,\n},\n').join('') +
  '},\n},\n},\n}\n').replace(/\n/g, '\r\n'), 'latin1');
const before = {};
const reset = () => NAMES.forEach((n, i) => {
  fs.rmSync(path.dirname(file(n)), { recursive: true, force: true });
  fs.mkdirSync(path.dirname(file(n)), { recursive: true });
  fs.writeFileSync(file(n), before[n] = save(i + 1, 20800 + i, ['100', '20' + i]));
});
fs.mkdirSync(path.join(WTF, 'Account', 'SavedVariables'), { recursive: true });
function sync(test, ...more) {
  const r = spawnSync(process.execPath, [path.join(stage, 'tools', 'sync-accounts.js'), '--wtf=' + WTF, ...more],
    { encoding: 'utf8', env: Object.assign({}, process.env, { XNAH_SYNC_TEST: test || '' }) });
  return { code: r.status, out: (r.stdout || '') + (r.stderr || '') };
}
const read = n => fs.readFileSync(file(n));
const isOld = n => read(n).equals(before[n]);
// a new file: whole, and with what all three had
const isNew = n => { const s = read(n).toString('latin1'); return /^\nXNAHDB = \{/.test(s) && s.endsWith('}\n') && [1, 2, 3].every(k => s.includes('"Char ' + k + '"')) && ['200', '201', '202'].every(k => s.includes('["' + k + '"]')); };
const leftovers = () => NAMES.filter(n => fs.readdirSync(path.dirname(file(n))).length !== 1);
const backups = () => fs.existsSync(BACKUPS) ? fs.readdirSync(BACKUPS) : [];
const noTimes = b => b.toString('latin1').replace(/\["(at|worthClean)"\] = [^\n]*17\d{8}[^\n]*/g, '["$1"]'); // (the time of the sync)

try {
  // ---- a dry run, a run, the same again
  reset();
  let r = sync('', '--dry');
  ok('dry run: nothing written', r.code === 0 && NAMES.every(isOld) && !backups().length && !leftovers().length, r.out);
  r = sync();
  ok('a run: every account has the joined data', r.code === 0 && /Done\. Backups/.test(r.out) && NAMES.every(isNew), r.out);
  ok('no other file left there', !leftovers().length, leftovers().join());
  const b = path.join(BACKUPS, backups()[0] || '');
  ok('the backup holds the old files exactly', NAMES.every(n => fs.readFileSync(path.join(b, n.replace('#', '_') + '.XNAH.lua')).equals(before[n])));
  ok('and says how to put one back', /copy a file back as XNAH\.lua/.test(fs.readFileSync(path.join(b, 'joined.txt'), 'utf8')));
  const own = read('1#1').toString('latin1');
  ok('settings, texts and numbers exactly as they were', own.includes('"a \\"b\\" \\\\ \\n \xc3\xa9 \xff"') && own.includes('-79.999649047852') &&
    /= (1e-05|0\.00001),/.test(own) && own.includes('["on"] = false') && own.includes('1797000001.5'), own.slice(own.indexOf('["settings"]')));
  ok('the days of all three for the item all know', ['g1s', 'g1t', 'g1u', 'g1v', 'g1x'].every(d => new RegExp('[";]' + d + ',').test(own)), own.match(/"[^"\n]*a,b,c[^"\n]*"/g).join(' '));
  const done = {}, times = {};
  NAMES.forEach(n => { done[n] = read(n); times[n] = fs.statSync(file(n)).mtimeMs; });
  r = sync();
  ok('the same again: says so, touches no file, makes no backup', r.code === 0 && /Nothing new/.test(r.out) && backups().length === 1 &&
    NAMES.every(n => read(n).equals(done[n]) && fs.statSync(file(n)).mtimeMs === times[n]), r.out);

  // ---- cut off at every step (as a power cut), then run again
  for (const step of ['backup', 'new1', 'new2', 'new3', 'put1', 'put2', 'put3']) {
    reset();
    r = sync(step);
    const put = /^put/.test(step) ? +step[3] : 0;
    ok('cut off at ' + step + ': each file is the old one or the complete new one', r.code !== 0 &&
      NAMES.every((n, i) => i < put ? isNew(n) : isOld(n)), r.out);
    r = sync();
    ok('... and the next run ends as if nothing happened', r.code === 0 && !leftovers().length &&
      NAMES.every(n => noTimes(read(n)) === noTimes(done[n])), r.out);
  }

  // ---- errors: everything as before
  for (const n of [1, 2, 3]) {
    reset();
    const had = backups().length;
    r = sync('fail' + n);
    ok('file ' + n + ' cannot be put in place: all old files back', r.code === 1 && /Nothing changed/.test(r.out) && NAMES.every(isOld) &&
      !leftovers().length && backups().length === had, r.out);
  }
  reset();
  r = sync('change');
  ok('the game saved meanwhile: its new file stays', r.code === 1 && /meanwhile/.test(r.out) && isOld('1#1') && isOld('BIG') &&
    read('1#2').equals(Buffer.concat([before['1#2'], Buffer.from('\n')])) && !leftovers().length, r.out);
  for (const [what, bytes] of [['cut off in the middle', before.BIG.subarray(0, 400)], ['empty name', Buffer.from('XNAHDB = {["a"] = b}')],
    ['a second table', Buffer.concat([before.BIG, Buffer.from('OTHER = 1\n')])], ['cut off in a text', Buffer.from('XNAHDB = {["a"] = "b')]]) {
    reset();
    fs.writeFileSync(file('BIG'), before.BIG = bytes);
    r = sync();
    ok('a damaged file (' + what + '): nothing changed anywhere', r.code === 1 && /damaged/.test(r.out) && /Nothing changed/.test(r.out) &&
      NAMES.every(isOld) && !leftovers().length, r.out);
  }

  // ---- kept backups: a folder in private/keep, once
  reset();
  const keep = path.join(stage, 'private', 'keep', 'sync-2026-12-01-00-00');
  fs.mkdirSync(keep, { recursive: true });
  fs.writeFileSync(path.join(keep, 'BIG.XNAH.lua'), save(3, 20700, ['100', '999']));
  const kept = fs.readFileSync(path.join(keep, 'BIG.XNAH.lua'));
  r = sync();
  ok('kept backup: its days come back to every account', r.code === 0 && /Brought back from the kept backup sync-2026-12-01-00-00: 2 day prices/.test(r.out) &&
    NAMES.every(n => /[";]fz0,/.test(read(n).toString('latin1')) && !read(n).toString('latin1').includes('"999"')), r.out);
  r = sync();
  ok('only once', r.code === 0 && /Nothing new/.test(r.out), r.out);
  fs.writeFileSync(path.join(keep, 'BIG.XNAH.lua'), 'broken');
  fs.renameSync(keep, keep + '-b');
  NAMES.forEach(n => { before[n] = read(n); });
  r = sync();
  ok('a damaged kept backup: said, nothing changed', r.code === 1 && /kept backup cannot be read/.test(r.out) && NAMES.every(isOld), r.out);
  ok('(the kept backup is never written)', kept.length > 0 && fs.readFileSync(path.join(keep + '-b', 'BIG.XNAH.lua'), 'utf8') === 'broken');
  fs.rmSync(path.join(stage, 'private', 'keep'), { recursive: true, force: true });

  // ---- old backups
  fs.rmSync(BACKUPS, { recursive: true, force: true });
  const name = days => 'sync-' + new Date(Date.now() - days * 864e5).toISOString().slice(0, 10) + '-05-00';
  for (let d = 1; d <= 120; d++) { const p = path.join(BACKUPS, name(d)); fs.mkdirSync(p, { recursive: true }); fs.writeFileSync(path.join(p, 'joined.txt'), ''); }
  for (const d of [130, 140, 150]) fs.mkdirSync(path.join(BACKUPS, name(d))); // made by an older version
  fs.mkdirSync(path.join(BACKUPS, 'install-2026-12-01-00-00'));
  reset();
  r = sync();
  const left = backups();
  ok('old backups: the last ones of every day stay', [1, 5, 9].every(d => left.includes(name(d))), left.join(' '));
  ok('one per week for 12 weeks', left.filter(n => fs.existsSync(path.join(BACKUPS, n, 'joined.txt'))).length <= 10 + 12 &&
    [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10].every(w => [0, 1, 2, 3, 4, 5, 6].some(d => left.includes(name(w * 7 + d + 1)))), left.join(' '));
  ok('older ones go', !left.includes(name(100)) && !left.includes(name(120)));
  ok('one of an older version (its prices may be nowhere else) and other folders stay', [130, 140, 150].every(d => left.includes(name(d))) &&
    left.includes('install-2026-12-01-00-00'), left.join(' '));
} finally {
  fs.unlinkSync(path.join(stage, 'node_modules')); // (the link only)
  fs.rmSync(stage, { recursive: true, force: true });
}
console.log((failed ? 'FAIL' : 'OK') + ': ' + passed + ' checks passed, ' + failed + ' failed (Sync accounts and its files)');
process.exit(failed ? 1 : 0);
