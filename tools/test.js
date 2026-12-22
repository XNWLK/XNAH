// Plays XNAH outside the game: tools/world.lua is a stand-in for the WoW: Forever client with an auction house server
// (auctions, full scans, searches), a merchant, profession windows, bags and tooltips; the addon runs in it from its
// .toc, then every tools/tests-*.lua scene runs. Needs fengari (a Lua VM in JavaScript, test tool only), taken from
// the Warlock Sim addon's tools folder next to this project.
//   node tools/test.js            all scenes
//   node tools/test.js scan       only scenes whose title contains "scan"
//   XNAH_PART=2/4 node tools/test.js  every 4th scene, starting with the second (check-all.js runs all the parts)
//   XNAH_TIMES=1 node tools/test.js   also how long each scene took (XNAH_TIMES=live: each scene printed as it ends)
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..');
const FENGARI = path.join(ROOT, '..', 'warlock-sim-addon', 'tools', 'node_modules', 'fengari');
if (!fs.existsSync(FENGARI)) { console.log('SKIPPED: fengari not found at ' + FENGARI); process.exit(0); }
const { lua, lauxlib, lualib, to_luastring, to_jsstring } = require(FENGARI);

const toc = fs.readFileSync(path.join(ROOT, 'XNAH', 'XNAH.toc'), 'utf8');
const files = toc.split(/\r?\n/).map(l => l.trim()).filter(l => l && !l.startsWith('#') && l.endsWith('.lua'));

const L = lauxlib.luaL_newstate();
lualib.luaL_openlibs(L);
function run(code, name) {
  if (lauxlib.luaL_loadbuffer(L, to_luastring(code), null, to_luastring(name)) !== lua.LUA_OK || lua.lua_pcall(L, 0, 1, 0) !== lua.LUA_OK) {
    const msg = to_jsstring(lua.lua_tostring(L, -1)); lua.lua_pop(L, 1); throw new Error(msg);
  }
  const v = lua.lua_isnil(L, -1) ? null : to_jsstring(lua.lua_tolstring(L, -1)); lua.lua_pop(L, 1); return v;
}
function setString(name, value) { lua.lua_pushstring(L, to_luastring(value)); lua.lua_setglobal(L, to_luastring(name)); }

// the game's Lua is 5.1: at most 60 upvalues per function (fengari does not enforce it). Counted after every scene by
// walking every function reachable from the addon table, its globals and its frames, and the upvalues of those.
run(`HOSTUP = {max = 0, where = ""}
function HOSTUP.walk()
  local seen = {}
  local function visit(v, depth)
    if depth > 12 or seen[v] then return end
    local kind = type(v)
    if kind == "table" then
      seen[v] = true
      for k, x in pairs(v) do visit(k, depth + 1) visit(x, depth + 1) end
    elseif kind == "function" then
      seen[v] = true
      local i = debug.getinfo(v, "uS")
      if i.what == "Lua" and i.source:sub(1, 1) == "@" and not i.source:find("world") and not i.source:find("tests") then
        if i.nups > HOSTUP.max then HOSTUP.max = i.nups HOSTUP.where = i.short_src .. ":" .. i.linedefined end
        for u = 1, i.nups do local _, x = debug.getupvalue(v, u) visit(x, depth + 1) end
      end
    end
  end
  if W.X then visit(W.X, 0) end
  if W.env then for k, v in pairs(W.env) do visit(v, 0) end end
  for _, f in ipairs(W.frames or {}) do visit(f.scripts, 0) end
end`, '=host');
run(fs.readFileSync(path.join(__dirname, 'world.lua'), 'utf8'), '@world.lua');
// extensions of the stand-in world, one per area (each adds game functions through W.onEnv / W.onReset)
for (const f of fs.readdirSync(__dirname).filter(f => /^world-.*.lua$/.test(f)).sort()) run(fs.readFileSync(path.join(__dirname, f), 'utf8'), '@' + f);
for (const f of files) {
  const p = path.join(ROOT, 'XNAH', f);
  setString('__src', fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '');
  run(`W.source(${JSON.stringify(f)}, __src)`, '=src');
}
run(`W.addonFiles({${files.map(f => JSON.stringify(f)).join(',')}})`, '=files');
// the companion addon XNAH_Backup (load on demand: its files run only when XNAH loads it, world.lua)
{
  const dir = path.join(ROOT, 'XNAH_Backup');
  const ctoc = fs.existsSync(path.join(dir, 'XNAH_Backup.toc')) ? fs.readFileSync(path.join(dir, 'XNAH_Backup.toc'), 'utf8') : '';
  const cfiles = ctoc.split(/\r?\n/).map(l => l.trim()).filter(l => l && !l.startsWith('#') && l.endsWith('.lua'));
  const parts = cfiles.map((f, i) => { setString('__c' + i, fs.readFileSync(path.join(dir, f), 'utf8')); return `{${JSON.stringify('XNAH_Backup/' + f)}, __c${i}}`; });
  run(`W.companionFiles({${parts.join(',')}})`, '=companion');
}
// the PC tools' Lua and the addon's saved file form, for scenes that run them (tests-60: the sync tool)
setString('__tool1', fs.readFileSync(path.join(__dirname, 'sync-accounts.lua'), 'utf8'));
setString('__tool2', fs.readFileSync(path.join(ROOT, 'XNAH', 'SaveFormat.lua'), 'utf8'));
setString('__tool3', fs.readFileSync(path.join(ROOT, 'XNAH', 'WorthRules.lua'), 'utf8'));
run('TOOL_SOURCES = {["sync-accounts.lua"] = __tool1, ["SaveFormat.lua"] = __tool2, ["WorthRules.lua"] = __tool3}', '=tools');
setString('FILTER', process.argv[2] || '');
setString('SHOW_TIMES', process.env.XNAH_TIMES ? (process.env.XNAH_TIMES === 'live' ? 'live' : '1') : '');
const part = /^(\d+)\/(\d+)$/.exec(process.env.XNAH_PART || '');
if (part) run('PART, PARTS = ' + part[1] + ', ' + part[2], '=part');
let crashed = null;
for (const f of fs.readdirSync(__dirname).filter(f => /^tests.*\.lua$/.test(f)).sort()) {
  try { run(fs.readFileSync(path.join(__dirname, f), 'utf8'), '@' + f); }
  catch (e) { crashed = (crashed ? crashed + '\n' : '') + f + ': ' + e.message; }
}
const out = run('return T.report()', '=report');
const notes = run('return T.notes and #T.notes > 0 and table.concat(T.notes, "\\n") or nil', '=notes'); // numbers a scene reports
if (notes) console.log(notes);
if (crashed) console.log('FAIL (a test file crashed): ' + crashed);
console.log(out);
run('HOSTUP.walk()', '=walk');
const ups = Number(run('return HOSTUP.max', '=up')), where = run('return HOSTUP.where', '=up');
// fengari counts the globals table (_ENV) as one upvalue; the game's Lua does not
console.log('Most upvalues in one function: ' + ups + ' (limit in the game: 60) at ' + where + (ups > 58 ? '  <-- TOO MANY' : ''));
process.exit(/FAIL/.test(out) || crashed || ups > 58 ? 1 : 0);
