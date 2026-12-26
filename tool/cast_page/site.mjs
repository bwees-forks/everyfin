// Hands out the folder "site" as Cloudflare does, with what site/_headers says goes along.
import { existsSync, readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { createServer as createSafeServer } from 'node:https';

const site = new URL('../../site/', import.meta.url);
const types = { html: 'text/html', js: 'text/javascript', css: 'text/css', woff2: 'font/woff2', svg: 'image/svg+xml' };

/** What goes along with the file at [path]. A rule further down adds to those above it, and one with a ! takes away. */
export function findHeaders(path, rules = readFileSync(new URL('_headers', site), 'utf8')) {
  const headers = new Map();
  let isMeant = false;
  for (const line of rules.split('\n').filter((it) => it.trim() && !it.startsWith('#'))) {
    if (!line.startsWith(' ')) {
      const pattern = line.trim();
      isMeant = pattern.endsWith('*') ? path.startsWith(pattern.slice(0, -1)) : path === pattern;
    } else if (isMeant && line.trim().startsWith('!')) {
      headers.delete(line.trim().slice(1).trim());
    } else if (isMeant) {
      const [name, ...value] = line.trim().split(':');
      const own = value.join(':').trim();
      headers.set(name, headers.has(name) ? `${headers.get(name)}, ${own}` : own);
    }
  }
  return headers;
}

/**
 * [stand] is what comes in place of Google's script, or nothing where that is to come itself. That one needs [safety], a
 * key and a certificate, because it takes the rest of itself from where the page comes from: https or http.
 */
export function openSite(port, { stand, safety } = {}) {
  const answer = (request, response) => {
    const { pathname } = new URL(request.url, 'http://site');
    const isStand = stand && pathname === '/cast/google.js';
    const file = isStand ? stand : new URL(`public${pathname.endsWith('/') ? `${pathname}index.html` : pathname}`, site);
    if (!existsSync(file)) return response.writeHead(404).end();
    let body = readFileSync(file);
    if (stand && pathname === '/cast/') body = String(body).replace(/https:\/\/www\.gstatic\.com[^"]*/, 'google.js');
    response.setHeaders(findHeaders(pathname));
    response.setHeader('Content-Type', types[String(file).split('.').pop()] || 'application/octet-stream');
    response.setHeader('Cache-Control', 'no-store');
    return response.end(body);
  };
  const server = safety ? createSafeServer(safety, answer) : createServer(answer);
  const close = () => server.closeAllConnections() || server.close();
  return new Promise((done, fail) => server.once('error', fail).listen(port, '127.0.0.1', () => done({ close })));
}
