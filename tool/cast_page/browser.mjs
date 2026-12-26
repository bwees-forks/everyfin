// Drives a browser over its own line for that, from Chromium 70 on.
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

export const sleep = (time) => new Promise((done) => setTimeout(done, time));
const flags = ['--headless', '--no-sandbox', '--mute-audio', '--disable-gpu', '--no-first-run', '--hide-scrollbars'];
const free = ['--autoplay-policy=no-user-gesture-required', '--ignore-certificate-errors', '--remote-debugging-port=0'];

/** Opens [url] in the browser at [path]. [early] runs before anything of the page does. */
export async function openBrowser(path, url, { width = 1920, height = 1080, early } = {}) {
  const home = mkdtempSync(join(tmpdir(), 'cast-page-'));
  const child = spawn(path, [...flags, ...free, `--window-size=${width},${height}`, `--user-data-dir=${home}`, 'about:blank'], {
    stdio: ['ignore', 'ignore', 'pipe'],
    // It puts a socket there, and the path of one may not be long.
    cwd: home,
    env: { ...process.env, TMPDIR: '.' },
  });
  const place = await new Promise((done, fail) => {
    let said = '';
    child.once('error', fail).once('exit', () => fail(new Error(`${path} has ended: ${said.slice(-300)}`)));
    child.stderr.on('data', (data) => {
      said += data;
      const [, found] = said.match(/listening on ws:\/\/([^/]+)/) || [];
      if (found) done(found);
    });
  });
  let tab;
  while (!tab) {
    await sleep(50);
    tab = (await (await fetch(`http://${place}/json`)).json()).find(({ type }) => type === 'page');
  }
  const line = new WebSocket(tab.webSocketDebuggerUrl);
  await new Promise((done) => line.addEventListener('open', done));

  /** What the page has asked for, what it has written into its log, and what went wrong in it. */
  const [asked, logged, problems] = [[], [], []];
  const answers = new Map();
  const events = {
    'Network.requestWillBeSent': ({ request }) => asked.push(request.url),
    'Log.entryAdded': ({ entry }) => logged.push(`${entry.text} ${entry.url || ''}`),
    'Runtime.consoleAPICalled': ({ args }) => logged.push(args.map(({ value, description }) => value || description).join(' ')),
    'Runtime.exceptionThrown': ({ exceptionDetails: { exception, text } }) => problems.push((exception && exception.description) || text),
  };
  line.addEventListener('message', ({ data }) => {
    const { id, method, params, result, error } = JSON.parse(data);
    if (events[method]) events[method](params);
    if (id) answers.get(id)(result || error);
    answers.delete(id);
  });
  let count = 0;
  const send = (method, params = {}) =>
    new Promise((done) => {
      answers.set(++count, done);
      line.send(JSON.stringify({ id: count, method, params }));
    });
  for (const part of ['Page', 'Runtime', 'Network', 'Log']) await send(`${part}.enable`);
  await send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: false });
  if (early) await send('Page.addScriptToEvaluateOnNewDocument', { source: early });
  await send('Page.navigate', { url });

  return {
    asked,
    logged,
    problems,
    async run(code) {
      const { result, exceptionDetails } = await send('Runtime.evaluate', { expression: code, awaitPromise: true, returnByValue: true });
      if (exceptionDetails) throw new Error(`${code}: ${JSON.stringify(exceptionDetails).slice(0, 300)}`);
      return result.value;
    },
    async shoot(file) {
      writeFileSync(file, Buffer.from((await send('Page.captureScreenshot', { format: 'png' })).data, 'base64'));
    },
    async close() {
      const ended = new Promise((done) => child.once('exit', done));
      child.kill('SIGKILL');
      await ended;
      rmSync(home, { recursive: true, force: true, maxRetries: 10, retryDelay: 100 });
    },
  };
}
