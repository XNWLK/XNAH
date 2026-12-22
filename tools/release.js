// Makes the GitHub release for the newest version in CHANGELOG.md: the tag vX.Y.Z on the pushed commit, that
// version's notes as its text, XNAH-X.Y.Z.zip (the addon's two folders, XNAH and its companion XNAH_Backup, ready
// to unzip into the game's AddOns folder) and XNAH-Sync-X.Y.Z.zip (the "Sync accounts" program on its own, for anyone
// with Node.js: the program files, the Lua runner it needs and a READ ME.txt).
// Needs git and the GitHub command line tool (gh), signed in.
//   node tools/release.js --dry   shows the tag, the commit and the notes, builds XNAH-Sync-X.Y.Z.zip from the commit
//                                 into the temp folder (kept, to look at); changes nothing on GitHub
//   node tools/release.js         makes the release
//   node tools/release.js --sync-zip=<folder>   only builds XNAH-Sync-X.Y.Z.zip from the files as they are now (not
//                                 the commit) into that folder, for testing; no git checks, nothing on GitHub
// Run it AFTER `git push`: it refuses unless GitHub's main is the local HEAD, the addon's .toc carries that version, and
// the tag is still free (a push without a new "## vX.Y.Z" entry in CHANGELOG.md gets no release).
const fs = require('fs'), path = require('path'), os = require('os'), { execFileSync } = require('child_process');
const ROOT = path.join(__dirname, '..'), REPO = 'XNWLK/XNAH';
const dry = process.argv.includes('--dry');
const sh = (cmd, args) => execFileSync(cmd, args, { cwd: ROOT, encoding: 'utf8' }).trim();

const notes = fs.readFileSync(path.join(ROOT, 'CHANGELOG.md'), 'utf8').replace(/\r\n/g, '\n');
const m = /^## (v\d+\.\d+\.\d+)\n([\s\S]*?)(?=^## v\d+\.\d+\.\d+\n|(?![\s\S]))/m.exec(notes);
if (!m) throw new Error('No "## vX.Y.Z" entry found in CHANGELOG.md');
const tag = m[1], version = tag.slice(1);

// ---- the "Sync accounts" download ----
// The program files, as they lie in the repository (the .cmd runs tools\sync-accounts.js, which reads
// XNAH\SaveFormat.lua and XNAH\WorthRules.lua; its config and backups go to private\ inside the unzipped folder).
const SYNC_FILES = ['LICENSE', 'Sync accounts.cmd', 'tools/sync-accounts.js', 'tools/sync-accounts.lua', 'tools/sync-watch.js',
  'XNAH/SaveFormat.lua', 'XNAH/WorthRules.lua'];
const SYNC_TOP = 'XNAH-Sync';
// the Lua runner (fengari) and its dependencies are copied into node_modules\ at the top, where sync-accounts.js
// looks first; fengari's tests and pictures are left out
const RUNNER_SKIP = { fengari: ['test', 'logo.png', 'logo.sketch', 'eslint.config.mjs', '.github'] };
function runnerFolder() {
  const found = [path.join(ROOT, 'node_modules'), path.join(ROOT, 'tools', 'node_modules'),
    path.join(ROOT, '..', 'warlock-sim-addon', 'tools', 'node_modules')]
    .find(d => fs.existsSync(path.join(d, 'fengari', 'package.json')));
  if (!found) throw new Error('fengari not found (node_modules, tools/node_modules or ../warlock-sim-addon/tools/node_modules)');
  return found;
}
function readMe() {
  return [
    'XNAH - Sync accounts ' + version,
    '',
    'Joins the XNAH data of all your WoW accounts on this PC: every account then shows the characters of',
    'the others (Your gold, Characters), their sales, the newest prices of any account, the price history of',
    'all of them and your notes on graphs. Before it changes anything it backs up every file. When nothing is',
    'new since the last time, it says so and changes nothing.',
    '',
    'How to use it',
    '1. Install Node.js once (the LTS version). Nothing else is needed.',
    '2. Unzip this folder anywhere (for example into Documents). Keep everything in it together.',
    '3. Close the game, then double-click "Sync accounts.cmd". Leave the window open until it says',
    '   "Done" (or "Nothing new"), then press a key to close it.',
    '',
    'If the game is still running, it waits until every game window is closed and then does the work. Do not',
    'start the game before it has finished. If it is stopped in the middle, nothing is lost: run it again.',
    '',
    'Your WoW folder: it looks in C:\\Program Files (x86)\\World of Warcraft\\_forever_\\WTF. If your game',
    'is somewhere else, it asks once: type or paste the path of your World of Warcraft folder (or its',
    '_forever_ folder) and press Enter. The answer is kept in private\\sync-accounts.json in this folder.',
    '',
    'Backups: in this folder, under private\\backups, one folder per run (the last 10 are kept, and one per',
    'week for 12 weeks; those made by XNAH-Sync 0.23.2 and older are never deleted). Each file there is',
    'named after its account: to undo a sync, close the game and copy it back as XNAH.lua into',
    'WTF\\Account\\<that account>\\SavedVariables.',
    '',
    'Old price history: versions up to 0.23.2 could lose days of price history when they joined accounts. To get them',
    'back, make a folder "keep" inside "private" and copy the backup folders from before that into it (for',
    'example private\\keep\\sync-2026-12-12-03-25). The next run joins their prices in, once - only prices,',
    'never sales, gold, characters or settings.',
    '',
    'Run it again whenever you want the other accounts to be up to date (for example after playing on',
    'another account): close the game and double-click "Sync accounts.cmd" again.',
    '',
    'XNAH: https://github.com/' + REPO,
    ''
  ].join('\r\n');
}
// builds XNAH-Sync-<version>.zip into outDir; read(file) gives a repository file's bytes (from the commit or the disk)
function buildSyncZip(outDir, read) {
  const stage = fs.mkdtempSync(path.join(os.tmpdir(), 'xnah-sync-')), top = path.join(stage, SYNC_TOP);
  try {
    for (const f of SYNC_FILES) {
      let data = read(f);
      // the .cmd needs Windows line ends (cmd.exe misreads some lines without them)
      if (/\.cmd$/.test(f)) data = Buffer.from(data.toString('utf8').replace(/\r?\n/g, '\r\n'), 'utf8');
      fs.mkdirSync(path.dirname(path.join(top, f)), { recursive: true });
      fs.writeFileSync(path.join(top, f), data);
    }
    fs.writeFileSync(path.join(top, 'READ ME.txt'), readMe());
    // fengari and everything it needs (read from each package.json), each with its license
    const src = runnerFolder(), done = new Set(), todo = ['fengari'];
    while (todo.length) {
      const name = todo.shift();
      if (done.has(name)) continue;
      done.add(name);
      const from = path.join(src, name), pkg = path.join(from, 'package.json');
      if (!fs.existsSync(pkg)) throw new Error('fengari needs "' + name + '", not found in ' + src);
      const skip = RUNNER_SKIP[name] || [];
      fs.cpSync(from, path.join(top, 'node_modules', name), { recursive: true,
        filter: p => !skip.includes(path.relative(from, p).split(path.sep)[0]) });
      if (!fs.readdirSync(from).some(n => /^licen[cs]e/i.test(n))) throw new Error(name + ' has no license file');
      todo.push(...Object.keys(JSON.parse(fs.readFileSync(pkg, 'utf8')).dependencies || {}));
    }
    fs.mkdirSync(outDir, { recursive: true });
    const zip = path.join(outDir, 'XNAH-Sync-' + version + '.zip');
    if (fs.existsSync(zip)) fs.unlinkSync(zip);
    // .NET's zip writer (through PowerShell), file by file so the names inside use '/' (Windows PowerShell's own
    // Compress-Archive and CreateFromDirectory write '\', which some unzip programs do not take as folders);
    // one folder XNAH-Sync at the top
    execFileSync('powershell', ['-NoProfile', '-NonInteractive', '-Command',
      'Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem; ' +
      '$b = (Get-Item -LiteralPath $env:XNAH_SYNC_SRC).Parent.FullName; ' +
      '$z = [IO.Compression.ZipFile]::Open($env:XNAH_SYNC_ZIP, [IO.Compression.ZipArchiveMode]::Create); ' +
      'try { Get-ChildItem -LiteralPath $env:XNAH_SYNC_SRC -Recurse -File -Force | ForEach-Object { ' +
      '$n = $_.FullName.Substring($b.Length + 1).Replace([char]92, [char]47); ' +
      '[void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z, $_.FullName, $n, ' +
      '[IO.Compression.CompressionLevel]::Optimal) } } finally { $z.Dispose() }'],
      { env: Object.assign({}, process.env, { XNAH_SYNC_SRC: top, XNAH_SYNC_ZIP: zip }), stdio: 'inherit' });
    return zip;
  } finally { fs.rmSync(stage, { recursive: true, force: true }); }
}
const syncArg = process.argv.find(a => a.startsWith('--sync-zip='));
if (syncArg) {
  const zip = buildSyncZip(path.resolve(syncArg.slice(11)), f => fs.readFileSync(path.join(ROOT, f)));
  console.log('built ' + zip + ' (' + fs.statSync(zip).size + ' bytes, from the files on disk)');
  process.exit(0);
}

// GitHub shows every line break of a release text, so wrapped lines are joined to their bullet.
const body = m[2].trim().split('\n').reduce((out, line) => {
  if (/^\s+\S/.test(line) && out.length && !/^\s*[-*] /.test(line)) out[out.length - 1] += ' ' + line.trim(); else out.push(line);
  return out;
}, []).join('\n') +
  '\n\n**Install:** unzip `XNAH-' + version + '.zip` into `World of Warcraft\\_forever_\\Interface\\AddOns` (it holds two folders, `XNAH` and `XNAH_Backup`; over the old ones, if there are), restart the game, type `/xnah`.' +
  ' · [Full changelog](https://github.com/' + REPO + '/blob/main/CHANGELOG.md)\n' +
  '\n**Several WoW accounts:** `XNAH-Sync-' + version + '.zip` joins the XNAH data of all your accounts on one PC. Install Node.js (LTS) once, unzip it anywhere, close the game and double-click `Sync accounts.cmd` (more in its `READ ME.txt`).\n';

const head = sh('git', ['rev-parse', 'HEAD']);
const remote = sh('git', ['ls-remote', 'origin', 'refs/heads/main']).split(/\s+/)[0];
if (head !== remote) throw new Error('GitHub main (' + (remote || 'none').slice(0, 7) + ') is not the local HEAD (' + head.slice(0, 7) + '): push first.');
const toc = (sh('git', ['show', head + ':XNAH/XNAH.toc']).match(/^## Version:\s*(\S+)/m) || [])[1];
if (toc !== version) throw new Error('CHANGELOG.md says ' + version + ', the addon\'s .toc says ' + toc + '.');
const ctoc = (sh('git', ['show', head + ':XNAH_Backup/XNAH_Backup.toc']).match(/^## Version:\s*(\S+)/m) || [])[1];
if (ctoc !== version) throw new Error('CHANGELOG.md says ' + version + ', XNAH_Backup\'s .toc says ' + ctoc + ' (both .toc files carry the version).');
if (sh('git', ['ls-remote', '--tags', 'origin', 'refs/tags/' + tag])) throw new Error('Tag ' + tag + ' exists on GitHub already: nothing to do (a new release needs a new "## vX.Y.Z" entry in CHANGELOG.md).');

console.log('tag     ' + tag + '\ncommit  ' + head.slice(0, 7) + '\n--- notes ---\n' + body + '-------------');
// the sync download from the commit's files
const fromHead = f => execFileSync('git', ['show', head + ':' + f], { cwd: ROOT, maxBuffer: 64 << 20 });
const syncZip = buildSyncZip(os.tmpdir(), fromHead);
if (dry) {
  console.log('would upload: XNAH-' + version + '.zip (the addon) and ' + path.basename(syncZip) + ' (' +
    fs.statSync(syncZip).size + ' bytes, built: ' + syncZip + ')');
  console.log('dry run: nothing created');
  process.exit(0);
}
const zip = path.join(os.tmpdir(), 'XNAH-' + version + '.zip'), file = path.join(os.tmpdir(), 'xnah-release-notes.md');
// both folders at the top of the zip: XNAH/... and XNAH_Backup/...
sh('git', ['archive', '--format=zip', '-o', zip, head, 'XNAH', 'XNAH_Backup']);
fs.writeFileSync(file, body);
console.log(sh('gh', ['release', 'create', tag, zip, syncZip, '-R', REPO, '--target', head, '--title', 'XNAH ' + version, '--notes-file', file]));
console.log('with ' + path.basename(zip) + ' (' + fs.statSync(zip).size + ' bytes) and ' + path.basename(syncZip) + ' (' + fs.statSync(syncZip).size + ' bytes)');
fs.unlinkSync(file); fs.unlinkSync(zip); fs.unlinkSync(syncZip);
sh('git', ['fetch', '--tags', 'origin']);
console.log('local tag: ' + sh('git', ['tag', '--list', tag]));
