// 单元测试：非内置学生「资料更新」时必须保留头像（不执行 delete s.avatar）
const fs = require('fs');
const vm = require('vm');

const H = { 'User-Agent': 'Mozilla/5.0', 'Referer': 'https://www.gamekee.com/ba/second/23941', 'game-alias': 'ba' };

(async () => {
  const tree = await (await fetch('https://www.gamekee.com/v1/wiki/entry', { headers: H })).json();
  const g = tree.data.entry_list.find((e) => e.id === 23941);
  const all = g.child.find((c) => c.id === 49443).child.filter((c) => c.content_id);
  const updatedMap = {};
  all.forEach((c) => { updatedMap[c.id] = c.bind_updated; });

  // 目标学生：229076 学美（不在内置的 281 人里）
  const target = all.find((c) => c.id === 229076);
  if (!target) { console.log('找不到学美，跳过'); process.exit(1); }
  updatedMap[target.id] = (target.bind_updated || 0) - 100; // 让它被判定为「有改动」
  const ov0 = { __proto__: null };

  const b64 = (s) => Buffer.from(s).toString('base64');
  let store = JSON.stringify({
    version: 1,
    students: {
      '229076': { id: 229076, name: '学美', avatar: 'data:image/jpeg;base64,OLD', avatarRemote: '', isNew: true, syncedAt: Date.now(), contentId: target.content_id }
    },
    index: [{ id: 229076, name: '学美' }],
    stamps: { '229076': 1 }
  });

  const ctx = {
    console, Promise, setTimeout, clearTimeout, TextDecoder, Blob,
    atob: (s) => Buffer.from(s, 'base64').toString('binary'),
    btoa: (s) => Buffer.from(s, 'binary').toString('base64'),
    URL: { createObjectURL: () => 'blob:x', revokeObjectURL: () => {} },
    Image: class { set src(v) { setTimeout(() => this.onload && this.onload(), 0); } get naturalWidth() { return 100; } get naturalHeight() { return 100; } },
    document: { createElement: () => ({ getContext: () => ({ fillRect() {}, drawImage() {} }), toDataURL: () => 'data:image/jpeg;base64,FAKE' }) }
  };
  ctx.window = ctx; ctx.globalThis = ctx; ctx.self = ctx;

  vm.createContext(ctx);
  vm.runInContext(fs.readFileSync('web/data.js', 'utf8'), ctx);
  vm.runInContext(fs.readFileSync('web/parser-core.js', 'utf8'), ctx);
  vm.runInContext(fs.readFileSync('web/sync.js', 'utf8'), ctx);

  ctx.webkit = { messageHandlers: { ba: { postMessage(msg) { setTimeout(async () => {
    try {
      if (msg.op === 'store') {
        if (msg.action === 'save') { store = msg.value || ''; ctx.__baRPC(msg.id, 200, ''); }
        else ctx.__baRPC(msg.id, 200, b64(store));
        return;
      }
      if (msg.op === 'fetch') {
        if (/cdnimg-v2\.gamekee\.com/.test(msg.url)) { ctx.__baRPC(msg.id, process.env.FAILIMG ? 0 : 200, process.env.FAILIMG ? '' : b64('PNGDATA')); return; }
        const headers = Object.assign({ 'User-Agent': 'Mozilla/5.0' }, msg.headers || {});
        const r = await fetch(msg.url, { headers });
        const buf = Buffer.from(await r.arrayBuffer());
        ctx.__baRPC(msg.id, r.status, buf.toString('base64'));
        return;
      }
      ctx.__baRPC(msg.id, 0, '');
    } catch (e) { ctx.__baRPC(msg.id, 0, ''); }
  }, 0); } } } };

  const known = all.map((c) => c.id);
  const res = await ctx.BASync.check({ known, updated: updatedMap, force: true });
  console.log('check result:', JSON.stringify({ ok: res.ok, added: res.added, updated: res.updated, total: res.total, error: res.error, targetBind: target.bind_updated, targetId: target.id, upd: updatedMap[target.id] }));
  const ov = JSON.parse(store);
  const s = ov.students['229076'];
  console.log('229076 hasAvatar:', !!(s && s.avatar), '| avatar:', s && String(s.avatar).slice(0, 40));
  console.log('229076 isUpdated:', s && s.isUpdated, '| BUNDLED kept out:', !ctx.BA_STUDENTS['229076']);
  process.exit(0);
})();
