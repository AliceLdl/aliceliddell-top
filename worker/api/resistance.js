const MIN_K = 4;
const MAX_K = 15;
const COUNT_K = MAX_K - MIN_K + 1;
const MAX_BODY = 100_000_000;
const MAX_DP_VALUES = 1_250_000;
const MAX_DP_PAIRS = 4_000_000;
const BASE = Array.from({ length: COUNT_K }, (_, i) => (1n << BigInt(i + MIN_K)) - 1n);
const baseFor = k => BASE[k - MIN_K];

function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' },
  });
}

function gcd(a, b) {
  a = a < 0n ? -a : a;
  b = b < 0n ? -b : b;
  while (b) [a, b] = [b, a % b];
  return a;
}

function frac(n, d = 1n) {
  if (d === 0n) throw new Error('分母不能为零');
  if (d < 0n) { n = -n; d = -d; }
  const g = gcd(n, d);
  return [n / g, d / g];
}
function add(x, y) { return frac(x[0] * y[1] + y[0] * x[1], x[1] * y[1]); }
function parallel(x, y) { return frac(x[0] * y[0], x[0] * y[1] + y[0] * x[1]); }
function key(x) { return `${x[0]}/${x[1]}`; }
function integerValue(s) {
  const [n, d] = s.split('/').map(BigInt);
  return d === undefined ? frac(n) : frac(n, d);
}

function parseResistors(raw, k) {
  if (typeof raw !== 'string' || raw.length > 4_000) throw new Error('电阻表格式无效或过长');
  const pieces = raw.split(/[\s,，;；]+/).filter(Boolean);
  if (pieces.length !== k) throw new Error(`k=${k} 需要恰好 ${k} 个阻值，当前为 ${pieces.length} 个`);
  return pieces.map((s, i) => {
    if (!/^\d+(?:\/\d+)?$/.test(s)) throw new Error(`第 ${i + 1} 个阻值格式无效：${s}`);
    const value = integerValue(s);
    if (value[0] <= 0n) throw new Error('电阻值必须为正有理数');
    if (value[0].toString().length > 100 || value[1].toString().length > 100) throw new Error('单个阻值最多支持 100 位整数');
    return value;
  });
}

function parseWitnesses(raw, resistors) {
  if (typeof raw !== 'string' || raw.length > MAX_BODY - 4_000) throw new Error('见证内容过长或格式无效');
  const lines = raw.split(/\r?\n/).map(x => x.trim()).filter(Boolean);
  if (!lines.length || lines.length > 100_000) throw new Error('见证行数无效');
  const parsed = new Map();
  for (let li = 0; li < lines.length; li++) {
    const m = lines[li].match(/^(\d+)\s*=\s*(.+)$/);
    if (!m) throw new Error(`第 ${li + 1} 行格式应为“整数 = 表达式”`);
    if (m[1].length > 100) throw new Error(`第 ${li + 1} 行目标整数过长`);
    const target = BigInt(m[1]);
    if (m[1].length > 2_000) throw new Error(`第 ${li + 1} 行表达式过长`);
    if (target < 1n) throw new Error('见证目标必须是正整数');
    if (parsed.has(target.toString())) throw new Error(`目标 ${target} 重复`);
    let pos = 0;
    const used = new Set();
    const src = m[2];
    function ws() { while (/\s/.test(src[pos] || '')) pos++; }
    function atom() {
      ws();
      if (src[pos] === '(') {
        pos++; const v = expr(); ws();
        if (src[pos] !== ')') throw new Error(`第 ${li + 1} 行括号不匹配`);
        pos++; return v;
      }
      const t = src.slice(pos).match(/^R(\d+)/i);
      if (!t) throw new Error(`第 ${li + 1} 行应使用 R1…R${resistors.length} 标记电阻`);
      pos += t[0].length;
      const i = Number(t[1]) - 1;
      if (i < 0 || i >= resistors.length) throw new Error(`第 ${li + 1} 行电阻编号越界：${t[0]}`);
      if (used.has(i)) throw new Error(`第 ${li + 1} 行重复使用了 R${i + 1}`);
      used.add(i); return resistors[i];
    }
    function expr() {
      let v = atom();
      while (true) {
        ws();
        if (src.startsWith('||', pos)) { pos += 2; v = parallel(v, atom()); }
        else if (src[pos] === '+') { pos++; v = add(v, atom()); }
        else break;
      }
      return v;
    }
    const value = expr(); ws();
    if (pos !== src.length) throw new Error(`第 ${li + 1} 行含无法识别的字符`);
    if (value[1] !== 1n || value[0] !== target) throw new Error(`第 ${li + 1} 行表达式值为 ${value[0]}/${value[1]}，应为 ${target}`);
    parsed.set(target.toString(), m[2]);
  }
  const best = BigInt(parsed.size);
  for (let n = 1n; n <= best; n++) if (!parsed.has(n.toString())) throw new Error(`见证缺少整数 ${n}`);
  return { best, witnesses: parsed.size };
}

function exactCover(resistors) {
  const k = resistors.length;
  const full = (1 << k) - 1;
  const cache = new Array(full + 1);
  let totalValues = 0;
  let totalPairs = 0;
  function values(mask) {
    if (cache[mask]) return cache[mask];
    if ((mask & (mask - 1)) === 0) {
      const i = 31 - Math.clz32(mask);
      const one = new Map([[key(resistors[i]), resistors[i]]]);
      totalValues++;
      cache[mask] = one;
      return one;
    }
    const out = new Map();
    const lowBit = mask & -mask;
    for (let a = (mask - 1) & mask; a; a = (a - 1) & mask) {
      const b = mask ^ a;
      if (!b || !(a & lowBit)) continue; // unordered split only once
      const left = values(a), right = values(b);
      for (const x of left.values()) for (const y of right.values()) {
        if (++totalPairs > MAX_DP_PAIRS) throw new Error('该配置的精确枚举超过当前计算预算，暂未保存；请改用提交见证模式');
        const s = add(x, y), p = parallel(x, y);
        const ks = key(s), kp = key(p);
        if (!out.has(ks)) out.set(ks, s);
        if (!out.has(kp)) out.set(kp, p);
      }
      if (totalValues > MAX_DP_VALUES) throw new Error('该配置的精确枚举超过当前计算预算，暂未保存；请调整电阻或稍后重试');
    }
    totalValues += out.size;
    if (totalValues > MAX_DP_VALUES) throw new Error('该配置的精确枚举超过当前计算预算，暂未保存；请调整电阻或稍后重试');
    cache[mask] = out;
    return out;
  }
  const all = new Map();
  for (let mask = 1; mask <= full; mask++) {
    for (const [k0, v] of values(mask)) all.set(k0, v);
  }
  let n = 0n;
  while (all.has(`${n + 1n}/1`)) n++;
  return { best: n, distinct: all.size };
}

async function readState(db) {
  const rows = await db.prepare('SELECT k, best, author, resistors, method, exact, updated_at FROM resistance_records ORDER BY k').all();
  const records = Array.from({ length: COUNT_K }, (_, i) => ({
    k: i + MIN_K, best: BASE[i].toString(), author: '起始基准', resistors: '', updatedAt: null, baseline: true, exact: false,
  }));
  for (const row of rows.results || []) {
    const i = Number(row.k) - MIN_K;
    if (i >= 0 && i < COUNT_K && BigInt(row.best) > BigInt(records[i].best)) {
      records[i] = { k: Number(row.k), best: String(row.best), author: row.author, resistors: row.resistors, method: row.method, exact: Boolean(row.exact), updatedAt: row.updated_at, baseline: false };
    } else if (i >= 0 && i < COUNT_K && row.updated_at !== 'baseline') {
      records[i] = { k: Number(row.k), best: String(row.best), author: row.author, resistors: row.resistors, method: row.method, exact: Boolean(row.exact), updatedAt: row.updated_at, baseline: false };
    }
  }
  const recent = await db.prepare('SELECT k, best, author, resistors, exact, created_at FROM resistance_submissions WHERE accepted = 1 ORDER BY id DESC LIMIT 12').all();
  return { records, recent: (recent.results || []).map(x => ({ k: Number(x.k), best: String(x.best), author: x.author, resistors: x.resistors, exact: Boolean(x.exact), createdAt: x.created_at })) };
}

export async function onRequestGet({ env }) {
  if (!env.RESISTANCE_DB) return json({ error: '纪录库尚未配置' }, 503);
  try { return json(await readState(env.RESISTANCE_DB)); }
  catch { return json({ error: '读取纪录失败' }, 500); }
}

export async function onRequestPost({ request, env }) {
  if (!env.RESISTANCE_DB) return json({ error: '纪录库尚未配置' }, 503);
  const contentLength = Number(request.headers.get('content-length') || 0);
  if (contentLength > MAX_BODY) return json({ error: '请求内容过大' }, 413);
  let body;
  try { body = await request.json(); } catch { return json({ error: '请求必须是 JSON' }, 400); }
  const k = Number(body.k);
  const author = typeof body.author === 'string' ? body.author.trim().slice(0, 48) : '';
  if (!Number.isInteger(k) || k < MIN_K || k > MAX_K) return json({ error: 'k 必须是 4 到 15 的整数' }, 400);
  if (!author) return json({ error: '请填写署名' }, 400);
  let resistors, result, method;
  try {
    resistors = parseResistors(body.resistors, k);
    method = body.mode === 'witness' ? 'witness' : 'auto';
    result = method === 'witness' ? parseWitnesses(body.witnesses, resistors) : exactCover(resistors);
  } catch (e) { return json({ error: e.message || '精确验证失败' }, 422); }
  const best = result.best;
  if (best < baseFor(k)) return json({ error: `该组合只证明覆盖 1..${best}，低于起始基准 1..${baseFor(k)}` }, 422);
  const canonical = resistors.map(x => `${x[0]}/${x[1]}`).join(',');
  const proof = method === 'witness' ? `逐整数见证通过：${result.witnesses} 项` : null;
  const now = new Date().toISOString();
  const db = env.RESISTANCE_DB;
  try {
    const old = await db.prepare('SELECT best FROM resistance_records WHERE k = ?').bind(k).first();
    const oldBest = old ? BigInt(old.best) : baseFor(k);
    const improved = best > oldBest;
    const accepted = best >= baseFor(k);
    await db.prepare(`INSERT INTO resistance_submissions (k, author, resistors, best, distinct_values, method, proof, exact, accepted, created_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`)
      .bind(k, author, canonical, best.toString(), result.distinct ?? null, method, proof, method === 'auto' ? 1 : 0, accepted ? 1 : 0, now).run();
    if (improved) {
      // Decimal TEXT comparison is performed in JavaScript as BigInt above; D1 stores exact decimal strings.
      await db.prepare(`INSERT INTO resistance_records (k, best, author, resistors, method, exact, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(k) DO UPDATE SET best=excluded.best, author=excluded.author, resistors=excluded.resistors,
          method=excluded.method, exact=excluded.exact, updated_at=excluded.updated_at
        WHERE length(excluded.best) > length(resistance_records.best)
          OR (length(excluded.best) = length(resistance_records.best) AND excluded.best > resistance_records.best)`)
        .bind(k, best.toString(), author, canonical, method, method === 'auto' ? 1 : 0, now).run();
    }
    return json({ best: best.toString(), method, exact: method === 'auto', improved, message: improved ? `见证通过并刷新纪录下界：1..${best}${method === 'auto' ? '（穷举确认上限）' : '（仅确认覆盖下界）'}` : `验证通过：1..${best}；当前纪录未被刷新` });
  } catch { return json({ error: '验证成功，但保存失败；请稍后重试' }, 500); }
}
