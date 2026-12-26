// The server that a phone has named, which is the only one that this page asks for anything.

/** The server said no, with one of the numbers that HTTP has for that. It is 0 when no answer came. */
export class Refused extends Error {
  constructor(status) {
    super(`The server says ${status}`);
    this.status = status;
  }
}

/** Whether a phone has said enough to get to a server. */
export const isServer = (it) => !!it && /^https?:\/\/[^/?#@]+(\/[^?#]*)?$/.test(it.address) && !!it.token && /^[\w-]+$/.test(it.user);

const PATIENCE = 30000;
/** The server writes the token into some of the addresses that it gives out, and into the lists of what a film is made of. */
export const hideToken = (text) => text.replace(/api_?key=[^&\s"]*&?/gi, '');
const media = /\.(m3u8|m4s|mp4|ts|aac)$/;

/**
 * [token] stays in here. It goes out in a header and never in an address, because addresses end up in the logs of servers
 * and in what Google's player tells every phone.
 */
export function reach({ address, user, token }, { name: device, id, version }) {
  const base = String(address).replace(/\/+$/, '');
  // Where the token is that of the person, the server names their own device after this one unless this word is in here.
  const CLIENT = 'Everyfin Chromecast';
  const field = (name, value) => `${name}="${encodeURIComponent(value)}"`;
  const names = [field('Client', CLIENT), field('Device', device), field('DeviceId', id), field('Version', version)];
  const headers = { Authorization: `MediaBrowser ${names.concat(field('Token', token)).join(', ')}` };

  /** [as] is what to make of the answer, which can still stop halfway. */
  async function get(path, as, { body, method = body ? 'POST' : 'GET', isOpen = false, patience = PATIENCE } = {}) {
    const ending = new AbortController();
    const end = setTimeout(() => ending.abort(), patience);
    try {
      const answer = await fetch(link(path), {
        method,
        headers: isOpen ? {} : Object.assign(body ? { 'Content-Type': 'application/json' } : {}, headers),
        body: body && JSON.stringify(body),
        credentials: 'omit',
        cache: isOpen ? 'default' : 'no-store',
        signal: ending.signal,
      });
      if (!answer.ok) throw new Refused(answer.status);
      return await answer[as]();
    } catch (problem) {
      throw problem instanceof Refused || problem instanceof SyntaxError ? problem : new Refused(0);
    } finally {
      clearTimeout(end);
    }
  }

  const link = (path) => base + hideToken(path);

  return {
    address: base,
    user,
    id,
    link,
    ask: (path, options) => get(path, 'json', options),
    /** The server has nothing to say to this. */
    tell: async (path, body, method) => void (await get(path, 'text', { body, method, patience: 10000 })),
    read: (path, options) => get(path, 'text', options),
    /** Pictures of titles are for everybody. The small ones to look for a place are not. */
    draw: async (path, { isOpen = true } = {}) => URL.createObjectURL(await get(path, 'blob', { isOpen })),
    /** Lets Google's player in, for pieces of films and nothing else. */
    sign(request) {
      if (request.url && request.url.startsWith(`${base}/`) && media.test(request.url.split('?')[0])) {
        request.url = hideToken(request.url);
        request.headers = Object.assign({}, request.headers, headers);
      }
    },
  };
}
