// build-api.mjs —— 把 worker/api/resistance.js 打包成可直接 PUT 的 Worker 模块（单文件，无 import）
// 用法: node scripts/build-api.mjs [输出路径]
// 默认输出: %TEMP%/resistance-worker.js
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const repo = path.dirname(here);
const srcPath = path.join(repo, 'worker', 'api', 'resistance.js');
const outPath = process.argv[2] || path.join(os.tmpdir(), 'resistance-worker.js');

let src = fs.readFileSync(srcPath, 'utf8');

const before = (src.match(/^export /gm) || []).length;
src = src
  .replace(/^export\s+(async\s+function\s+onRequestGet)/m, '$1')
  .replace(/^export\s+(async\s+function\s+onRequestPost)/m, '$1');
if ((src.match(/^export /gm) || []).length !== 0) {
  console.error('仍有未处理的 export，拒绝打包');
  process.exit(1);
}

const dispatcher = `
/* ---- Worker 入口：/api/resistance 映射到上面的两个处理函数 ---- */
function notFound() {
  return new Response('Not Found', { status: 404, headers: { 'content-type': 'text/plain; charset=utf-8' } });
}
function handlerCtx(request, env, ctx) {
  return { request, env, ctx, params: {}, data: {}, next: notFound, functionPath: '/api/resistance' };
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    let p = url.pathname.replace(/\\/+$/, '');
    if (!p) p = '/';
    if (p === '/api/resistance') {
      if (request.method === 'GET') return onRequestGet(handlerCtx(request, env, ctx));
      if (request.method === 'POST') return onRequestPost(handlerCtx(request, env, ctx));
      return new Response('Method Not Allowed', {
        status: 405,
        headers: { allow: 'GET, POST', 'content-type': 'text/plain; charset=utf-8' },
      });
    }
    if (p === '/api/resistance/health') {
      return new Response(JSON.stringify({ ok: true, db: env.RESISTANCE_DB ? 'bound' : 'missing' }), {
        headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' },
      });
    }
    return notFound();
  },
};
`;

fs.writeFileSync(outPath, src + dispatcher, 'utf8');
console.log('exports rewritten = ' + before + ' -> 0');
console.log('bundle = ' + outPath + '  (' + fs.statSync(outPath).size + ' bytes)');
