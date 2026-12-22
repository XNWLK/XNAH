// Runs every check: Lua 5.1 syntax and upvalues, the Forever API lists, the sync tool's safety, and the scenes in the
// stand-in world. The checks do not depend on each other, so they run side by side, the scenes in parts, at the lowest
// priority (the PC stays usable, the game comes first).
//   node tools/check-all.js        4 parts at a time
//   node tools/check-all.js 2      2 parts at a time
const { spawn } = require('child_process'), path = require('path'), os = require('os');
const PARTS = Math.max(1, parseInt(process.argv[2], 10) || 4);
try { os.setPriority(os.constants.priority.PRIORITY_LOW); } catch (e) { }
const jobs = ['check-lua51.js', 'check-api.js', 'check-sync.js'].map(script => ({ script, name: script }));
for (let i = 1; i <= PARTS; i++) jobs.push({ script: 'test.js', name: 'test.js part ' + i + ' of ' + PARTS, part: i + '/' + PARTS });
const run = job => new Promise(done => {
  const env = Object.assign({}, process.env); delete env.XNAH_PART;
  if (job.part) env.XNAH_PART = job.part;
  const p = spawn(process.execPath, [path.join(__dirname, job.script)], { env, windowsHide: true });
  try { os.setPriority(p.pid, os.constants.priority.PRIORITY_LOW); } catch (e) { }
  let out = '';
  p.stdout.on('data', d => out += d); p.stderr.on('data', d => out += d);
  p.on('error', e => { out += e.message; });
  p.on('close', code => {
    out = out.trim();
    console.log('--- ' + job.name + '\n' + (code === 0 ? out.split('\n').slice(-2).join('\n') : out));
    const n = job.part && /(\d+) checks passed/.exec(out);
    done({ ok: code === 0 && (!job.part || !!n), checks: n ? Number(n[1]) : 0 });
  });
});
Promise.all(jobs.map(run)).then(all => {
  const failed = all.filter(r => !r.ok).length;
  console.log('scenes: ' + all.reduce((n, r) => n + r.checks, 0) + ' checks passed');
  console.log(failed ? 'FAIL: ' + failed + ' check(s) failed' : 'ALL OK');
  process.exit(failed ? 1 : 0);
});
