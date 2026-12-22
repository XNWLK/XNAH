// Joins the XNAH data of all your WoW accounts on this PC: every account then shows the characters of the others on
// the Wealth page (and their gold and items in "you own"), their sales in the ledger, the newest prices of any account
// and the price history of all of them. Run it while the game is CLOSED (the game writes its saved data when it closes and would undo the merge).
//   node tools/sync-accounts.js           merge now (stops if the game is running)
//   node tools/sync-accounts.js --wait    wait until every game window is closed, then merge
//   node tools/sync-accounts.js --dry     show what would happen, write no saved data (the game may run meanwhile)
//   node tools/sync-accounts.js --ask     ask for the WoW folder again (and remember the answer)
//   ... --wtf=<folder>  another WTF folder (a copy, for testing: then a running game does not matter)
//   ... --keep=<folder> another folder of kept backups (for testing; the usual one: private/keep)
// Optional private/sync-accounts.json: {"wtf": "path to the WTF folder", "labels": {"ACCOUNTFOLDER": "short name"}}.
// When the WoW folder is not at the usual place and neither --wtf=<folder> nor that file names one, it asks once and
// saves the answer there.
// Kept backups: a folder private/keep/<name>/ with old copies of saved files (*.XNAH.lua, as the backups are) has its
// price history joined in too, once (never sales, gold, characters or settings; the saved data remembers it).
// Safe: everything is read, joined, written as text, read back and compared before any file is touched; every file is
// backed up to private/backups/sync-<date>/; the new files are written next to the old ones and take their place only
// when all of them are complete, and only when the game did not change anything meanwhile. Stopped or failed at any
// point: each account has its old file or its complete new one, and running it again finishes the job.
const fs = require('fs'), path = require('path'), { execSync } = require('child_process');
const ROOT = path.join(__dirname, '..');
// the Lua runner: in the download it sits next to "Sync accounts.cmd" (node_modules\fengari); else beside this
// program; else Xn's own setup (the sim addon's copy)
const FENGARI = [path.join(ROOT, 'node_modules', 'fengari'), path.join(__dirname, 'node_modules', 'fengari'),
  path.join(ROOT, '..', 'warlock-sim-addon', 'tools', 'node_modules', 'fengari')]
  .find(p => fs.existsSync(path.join(p, 'package.json')));
if (!FENGARI) {
  console.log('A part of this program is missing: the folder "node_modules" should be next to "Sync accounts.cmd".\n' +
    'Download XNAH-Sync-x.y.z.zip again from the XNAH releases page and unzip ALL of it.\n' +
    'Nothing changed.');
  process.exit(1);
}
const { lua, lauxlib, lualib, to_luastring, to_jsstring } = require(FENGARI);
const args = process.argv.slice(2), dry = args.includes('--dry'), wait = args.includes('--wait');

let conf = {};
const confFile = path.join(ROOT, 'private', 'sync-accounts.json');
if (fs.existsSync(confFile)) conf = JSON.parse(fs.readFileSync(confFile, 'utf8'));
const wtfArg = (args.find(a => a.startsWith('--wtf=')) || '').slice(6);
const DEFAULT_WTF = 'C:\\Program Files (x86)\\World of Warcraft\\_forever_\\WTF';
let WTF = wtfArg || (!args.includes('--ask') && conf.wtf) || DEFAULT_WTF;
const labels = conf.labels || {};

function gameRunning() {
  try { return /Wow\.exe/i.test(execSync('tasklist /FI "IMAGENAME eq Wow.exe" /NH', { encoding: 'utf8' })); }
  catch (e) { return false; }
}
function sleep(ms) { Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms); }

// a WTF folder holds Account\<account>\SavedVariables
function hasAccounts(wtf) {
  try {
    const acc = path.join(wtf, 'Account');
    return fs.readdirSync(acc).some(n => n !== 'SavedVariables' && fs.existsSync(path.join(acc, n, 'SavedVariables')));
  } catch (e) { return false; }
}
// the WTF folder from what was typed: the World of Warcraft folder, its _forever_ folder or the WTF folder itself
function wtfOf(text) {
  const p = path.resolve(text.trim().replace(/^"(.*)"$/, '$1').trim());
  const tries = [p, path.join(p, '_forever_', 'WTF'), path.join(p, 'WTF')];
  if (/^account$/i.test(path.basename(p))) tries.push(path.dirname(p));
  return tries.find(hasAccounts) || null;
}
// one line from the console (or from a pipe); null at the end of the input
function readLine() {
  const one = Buffer.alloc(1), bytes = [];
  for (;;) {
    let n;
    try { n = fs.readSync(0, one, 0, 1, null); }
    catch (e) { if (e.code === 'EAGAIN') { sleep(50); continue; } if (e.code === 'EOF') n = 0; else throw e; }
    if (n === 0) return bytes.length ? Buffer.from(bytes).toString('utf8') : null;
    if (one[0] === 10) return Buffer.from(bytes).toString('utf8').replace(/\r$/, '');
    bytes.push(one[0]);
  }
}
if (!wtfArg && (args.includes('--ask') || !hasAccounts(WTF))) {
  if (args.includes('--ask')) console.log('Which WoW folder should be synced?');
  else if (conf.wtf) console.log('The WoW folder saved in private\\sync-accounts.json has no account data (any more):\n  ' + conf.wtf);
  else console.log('Your WoW folder is not at the usual place:\n  ' + DEFAULT_WTF);
  let found = null;
  while (!found) {
    console.log('Type or paste the path of your World of Warcraft folder (or its _forever_ folder, or its WTF folder),\n' +
      'then press Enter. Enter alone = stop.');
    const line = readLine();
    if (line === null || !line.trim()) { console.log('No WoW folder given. Nothing changed.'); process.exit(1); }
    found = wtfOf(line);
    if (!found) console.log('No WoW account data found there (it is in WTF\\Account\\<your account>\\SavedVariables). Try again.');
  }
  WTF = conf.wtf = found;
  fs.mkdirSync(path.dirname(confFile), { recursive: true });
  fs.writeFileSync(confFile, JSON.stringify(conf, null, 2) + '\n');
  console.log('WoW folder: ' + WTF + '\n(remembered in private\\sync-accounts.json; to change it, delete that file or use --ask)');
}

if (!wtfArg && !dry && gameRunning()) {
  if (!wait) { console.log('The game is running: close every game window first (or use --wait). Nothing changed.'); process.exit(1); }
  console.log('Waiting for every game window to close ...');
  while (gameRunning()) sleep(5000);
  sleep(5000); // the game writes its files while closing
}

// accounts = folders with a SavedVariables folder (the "SavedVariables" folder next to them is not an account)
const ACC = path.join(WTF, 'Account');
const accounts = fs.readdirSync(ACC).filter(n => n !== 'SavedVariables' && fs.existsSync(path.join(ACC, n, 'SavedVariables')));
if (accounts.length < 2) { console.log('Only ' + accounts.length + ' account found in ' + ACC + ': nothing to join.'); process.exit(0); }

// a stop with a plain message: nothing was changed
function stop(text) { console.log(text); process.exit(1); }

const L = lauxlib.luaL_newstate();
lualib.luaL_openlibs(L);
function run(code, name) {
  if (lauxlib.luaL_loadbuffer(L, to_luastring(code), null, to_luastring(name)) !== lua.LUA_OK || lua.lua_pcall(L, 0, 1, 0) !== lua.LUA_OK) {
    const msg = to_jsstring(lua.lua_tostring(L, -1)); lua.lua_pop(L, 1); throw new Error(msg);
  }
  const v = lua.lua_isnil(L, -1) ? null : to_jsstring(lua.lua_tolstring(L, -1)); lua.lua_pop(L, 1); return v;
}
function setString(name, value) { lua.lua_pushstring(L, to_luastring(value)); lua.lua_setglobal(L, to_luastring(name)); }

// [[ reading a saved file ]] straight into Lua tables. The game's saved files are only data (one name, then strings,
// numbers, true / false / nil and tables of them), so they need no compiler: that took most of the time and memory.
// Anything else in a file is an error (a file cut off in the middle, for example): then nothing is changed anywhere.
// readSaved(bytes) leaves the value of XNAHDB on the Lua stack.
const ESC = { 110: 10, 116: 9, 114: 13, 97: 7, 98: 8, 102: 12, 118: 11, 34: 34, 39: 39, 92: 92, 10: 10 };
function readSaved(buf) {
  let i = 0, end = buf.length;
  if (buf[0] === 0xEF && buf[1] === 0xBB && buf[2] === 0xBF) i = 3;
  const bad = what => { throw new Error('the saved file is damaged (' + what + ', byte ' + i + ' of ' + end + ')'); };
  const space = () => {
    for (;;) {
      const c = buf[i];
      if (c === 32 || (c >= 9 && c <= 13)) i++;
      else if (c === 45 && buf[i + 1] === 45) { if (buf[i + 2] === 91) bad('comment'); while (i < end && buf[i] !== 10) i++; }
      else return c;
    }
  };
  const string = () => {
    const from = ++i;
    let c;
    while ((c = buf[i]) !== 34 && c !== 92) { if (i >= end || c === 10) bad('text without an end'); i++; }
    if (c === 34) { lua.lua_pushlstring(L, buf.subarray(from, i), i - from); i++; return; }
    const out = [];
    for (let k = from; k < i; k++) out.push(buf[k]);
    while ((c = buf[i]) !== 34) {
      if (i >= end || c === 10) bad('text without an end');
      i++;
      if (c !== 92) { out.push(c); continue; }
      const e = buf[i];
      if (e >= 48 && e <= 57) {
        let v = 0;
        for (let k = 0; k < 3 && buf[i] >= 48 && buf[i] <= 57; k++) v = v * 10 + buf[i++] - 48;
        if (v > 255) bad('character number');
        out.push(v);
      } else {
        if (ESC[e] === undefined) bad('character');
        out.push(ESC[e]); i++;
      }
    }
    i++;
    lua.lua_pushlstring(L, Uint8Array.from(out), out.length);
  };
  // pushes one value; false when it is nil
  const value = depth => {
    const c = space();
    if (c === 34) { string(); return true; }
    if (c === 123) {
      if (depth > 60) bad('too deep');
      i++;
      lua.lua_createtable(L, 0, 0);
      lauxlib.luaL_checkstack(L, 4, null);
      for (let n = 0; ;) {
        let d = space();
        if (d === 125) { i++; return true; }
        if (d === 91) {
          i++;
          if (!value(depth + 1) || lua.lua_type(L, -1) === lua.LUA_TTABLE) bad('key');
          if (space() !== 93) bad('"]" missing'); i++;
          if (space() !== 61) bad('"=" missing'); i++;
          value(depth + 1);
          lua.lua_rawset(L, -3);
        } else { value(depth + 1); lua.lua_rawseti(L, -2, ++n); }
        d = space();
        if (d === 44 || d === 59) i++; else if (d !== 125) bad('"," missing');
      }
    }
    const from = i;
    while (i < end && ((c2 => (c2 >= 48 && c2 <= 57) || (c2 >= 97 && c2 <= 122) || (c2 >= 65 && c2 <= 90) || c2 === 45 || c2 === 43 || c2 === 46)(buf[i]))) i++;
    const word = buf.toString('latin1', from, i);
    if (word === 'true' || word === 'false') { lua.lua_pushboolean(L, word === 'true'); return true; }
    if (word === 'nil') { lua.lua_pushnil(L); return false; }
    // (Lua's own reading of numbers)
    if (!/^-?(\d+\.?\d*|\.\d+)(e[-+]?\d+)?$/i.test(word) || !lua.lua_stringtonumber(L, to_luastring(word))) { i = from; bad('value'); }
    return true;
  };
  let found = false;
  while (space() !== undefined) {
    const from = i;
    while (i < end && /\w/.test(String.fromCharCode(buf[i]))) i++;
    const name = buf.toString('latin1', from, i);
    if (name !== 'XNAHDB' || found) { i = from; bad('something else than XNAHDB'); }
    if (space() !== 61) bad('"=" missing'); i++;
    value(0);
    found = true;
  }
  if (!found) lua.lua_pushnil(L);
}

const fileOf = acct => path.join(ACC, acct, 'SavedVariables', 'XNAH.lua');
const NEW = '.sync-new'; // the new files while they are written: XNAH.lua.sync-new
run('ACCTS = {}', '=init');
// (left over from a run that was cut off: never complete, never used)
if (!dry) accounts.forEach(acct => { try { fs.unlinkSync(fileOf(acct) + NEW); } catch (e) { } });
// what each file held when it was read (null: no file): it must still hold that when the new one takes its place
const was = accounts.map(acct => {
  const file = fileOf(acct), label = labels[acct] || acct;
  const bytes = fs.existsSync(file) ? fs.readFileSync(file) : null;
  setString('__label', label);
  try { if (bytes) readSaved(bytes); else lua.lua_pushnil(L); }
  catch (e) { stop(label + ': ' + e.message + '\n  ' + file + '\nNothing changed.'); }
  lua.lua_setglobal(L, to_luastring('__db'));
  run('ACCTS[#ACCTS + 1] = {label = __label, db = __db} __db = nil', '=load');
  console.log(label + (bytes ? ': XNAH data read (' + bytes.length + ' bytes)'
    : ': no XNAH data yet (it gets the other accounts\' characters now)'));
  return bytes;
});
run('NOW = ' + Math.floor(Date.now() / 1000), '=now');
// the addon's own reading and writing of its saved file's form (item records as lists, XNAH after v0.19.0)
setString('__fmt', fs.readFileSync(path.join(ROOT, 'XNAH', 'SaveFormat.lua'), 'utf8'));
run('SAVEFMT = {} assert(load(__fmt, "@SaveFormat.lua"))("XNAH", SAVEFMT)', '=format');
// the addon's net worth and sales rules (doubled sales, old net worth points, the total)
setString('__rules', fs.readFileSync(path.join(ROOT, 'XNAH', 'WorthRules.lua'), 'utf8'));
run('RULES = {} assert(load(__rules, "@WorthRules.lua"))("XNAH", RULES)', '=rules');
// kept backups (newest first), read one file at a time and only when sync-accounts.lua asks for it
const keepArg = (args.find(a => a.startsWith('--keep=')) || '').slice(7);
const KEEP = keepArg || path.join(ROOT, 'private', 'keep');
const kept = [];
if (fs.existsSync(KEEP)) {
  for (const name of fs.readdirSync(KEEP).sort().reverse()) {
    const dir = path.join(KEEP, name);
    if (!fs.statSync(dir).isDirectory()) continue;
    const files = fs.readdirSync(dir).filter(f => /\.XNAH\.lua$/i.test(f)).sort();
    if (files.length) kept.push({ name, files: files.map(f => path.join(dir, f)) });
  }
}
// what is no longer needed freed at once (else the memory grows to 3 GB before Node cleans up by itself)
let clean = () => { };
try { require('v8').setFlagsFromString('--expose_gc'); clean = require('vm').runInNewContext('gc'); } catch (e) { }
let badKept = null;
lua.lua_pushcfunction(L, () => {
  const file = kept[lua.lua_tointeger(L, 1) - 1].files[lua.lua_tointeger(L, 2) - 1];
  clean();
  try { readSaved(fs.readFileSync(file)); }
  catch (e) { badKept = file + '\n  ' + e.message; return lauxlib.luaL_error(L, to_luastring('kept backup')); }
  return 1;
});
lua.lua_setglobal(L, to_luastring('__keepload'));
run('KEEP = {}', '=keep');
kept.forEach((k, n) => {
  setString('__name', k.name);
  run('KEEP[' + (n + 1) + '] = {name = __name, files = ' + k.files.length + ', load = function(n) return __keepload(' + (n + 1) + ', n) end}', '=keep');
});
console.log('Joining ... (this can take a minute' + (kept.length ? ', the first time with a kept backup a few' : '') + ')');
clean();
try { run(fs.readFileSync(path.join(__dirname, 'sync-accounts.lua'), 'utf8'), '@sync-accounts.lua'); }
catch (e) {
  if (badKept) stop('A kept backup cannot be read (repair it, or move it out of that folder):\n  ' + badKept + '\nNothing changed.');
  throw e;
}
console.log(run('return table.concat(SYNC.report, "\\n")', '=report'));
if (run('return SYNC.same and "1" or nil', '=same')) { console.log('Nothing changed.'); process.exit(0); }

// [[ the new files ]] each text read back and compared with what it should hold, before anything is written
const news = accounts.map((acct, i) => {
  clean();
  lua.lua_getglobal(L, to_luastring('SYNC'));
  lua.lua_getfield(L, -1, to_luastring('out'));
  lua.lua_rawgeti(L, -1, i + 1);
  const bytes = Buffer.from(lua.lua_tolstring(L, -1));
  lua.lua_pop(L, 3);
  readSaved(bytes);
  lua.lua_setglobal(L, to_luastring('__chk'));
  run('assert(type(__chk) == "table" and SYNC.check(' + (i + 1) + ', __chk), "the new data of an account did not pass its check") ' +
    '__chk = nil SYNC.out[' + (i + 1) + '] = false SYNC.db[' + (i + 1) + '] = false', '=check');
  return bytes;
});
if (dry) { console.log('dry run: nothing written'); process.exit(0); }

const sameNow = (file, bytes) => bytes ? fs.existsSync(file) && fs.readFileSync(file).equals(bytes) : !fs.existsSync(file);
// a whole file, on the disk before this returns
function writeAll(file, bytes) {
  const fd = fs.openSync(file, 'w');
  try { let n = 0; while (n < bytes.length) n += fs.writeSync(fd, bytes, n); fs.fsyncSync(fd); } finally { fs.closeSync(fd); }
  if (!fs.readFileSync(file).equals(bytes)) throw new Error('could not be written completely: ' + file);
}
// new file into the place of the old one, in one step (a virus scanner may hold a new file for a moment: tried again)
function takePlace(file) {
  for (let n = 0; ; n++) {
    try { return fs.renameSync(file + NEW, file); }
    catch (e) { if (n >= 20 || !/^(EPERM|EACCES|EBUSY)$/.test(e.code)) throw e; sleep(250); }
  }
}
// (XNAH_SYNC_TEST, for tools/check-sync.js: the name of a step = the program ends there, as in a power cut;
// "change" = the game saves something meanwhile; "fail2" = the second file cannot be put in place)
const TEST = process.env.XNAH_SYNC_TEST;
const step = name => {
  if (TEST === name) process.kill(process.pid, 'SIGKILL');
  if (TEST === 'change' && name === 'new1') fs.appendFileSync(fileOf(accounts[1]), '\n');
};
const BACKUPS = path.join(ROOT, 'private', 'backups');
const stamp = new Date().toISOString().replace(/[:T]/g, '-').slice(0, 16);
let backup = path.join(BACKUPS, 'sync-' + stamp);
for (let n = 2; fs.existsSync(backup); n++) backup = path.join(BACKUPS, 'sync-' + stamp + '-' + n);
const JOINED = 'joined.txt'; // in a backup made by this version: all its prices were in the new files
const put = []; // accounts whose new file is in place
try {
  fs.mkdirSync(backup, { recursive: true });
  accounts.forEach((acct, i) => {
    if (was[i]) writeAll(path.join(backup, acct.replace(/[^\w-]/g, '_') + '.XNAH.lua'), was[i]);
  });
  step('backup');
  accounts.forEach((acct, i) => { writeAll(fileOf(acct) + NEW, news[i]); step('new' + (i + 1)); });
  // the game may have been started (and closed again) since the files were read
  if (!wtfArg && gameRunning()) throw new Error('the game was started meanwhile: close it and run this again');
  accounts.forEach((acct, i) => {
    if (!sameNow(fileOf(acct), was[i])) throw new Error('the game saved new data meanwhile: run this again');
  });
  accounts.forEach((acct, i) => {
    if (TEST === 'fail' + (i + 1)) throw new Error('test');
    takePlace(fileOf(acct));
    put.push(i);
    step('put' + (i + 1));
  });
} catch (e) {
  // the old files back, the new ones away
  const stuck = [];
  for (const i of put) {
    const file = fileOf(accounts[i]);
    try { if (was[i]) { writeAll(file + NEW, was[i]); takePlace(file); } else fs.unlinkSync(file); }
    catch (e2) { stuck.push(file); }
  }
  accounts.forEach(acct => { try { fs.unlinkSync(fileOf(acct) + NEW); } catch (e2) { } });
  if (stuck.length) stop('Error: ' + e.message + '\nThese files hold the joined data (complete), the others are as before:\n  ' + stuck.join('\n  ') + '\nBackups: ' + backup);
  try { fs.rmSync(backup, { recursive: true, force: true }); } catch (e2) { }
  stop('Error: ' + e.message + '\nNothing changed: every account has its data as before.');
}
fs.writeFileSync(path.join(backup, JOINED), 'The saved XNAH data of each account, as it was before Sync accounts joined them.\r\n' +
  'All prices in here went into the new files too. To undo that sync: close the game and copy a file back as XNAH.lua\r\n' +
  'into WTF\\Account\\<that account>\\SavedVariables.\r\n');
// old backups: the last 10 stay, and the last one of each week for 12 weeks more. One without joined.txt was made by a
// version that did not join the price history: it may hold prices no file has any more, so it is never deleted.
const day = n => Date.UTC(+n.slice(5, 9), +n.slice(10, 12) - 1, +n.slice(13, 15)) / 864e5;
const all = fs.readdirSync(BACKUPS).filter(n => /^sync-\d{4}-\d\d-\d\d-\d\d-\d\d(-\d+)?$/.test(n))
  .filter(n => fs.existsSync(path.join(BACKUPS, n, JOINED))).sort();
const weeks = new Set(), today = Date.now() / 864e5;
all.reverse().forEach((n, i) => {
  const week = Math.floor((day(n) + 3) / 7), first = !weeks.has(week);
  weeks.add(week);
  if (i < 10 || (first && day(n) > today - 84)) return;
  fs.rmSync(path.join(BACKUPS, n), { recursive: true, force: true });
});
console.log('Done. Backups: ' + backup);
