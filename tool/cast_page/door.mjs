// Stands in front of a server: writes down what it is asked for, can add what a server has nothing of, and can be closed.
import { createServer, request as ask } from 'node:http';

const open = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': '*', 'Access-Control-Allow-Methods': '*' };

/** [address] is that of the server behind it. */
export async function openDoor(port, address) {
  const { hostname, port: behind } = new URL(address);
  const door = {
    /** The addresses that were asked for, what was said along with it, and whether it came with a name of who asks. */
    asked: [],
    /** What to answer in place of the server: a number, a text or what is to be JSON, or a promise of it. By the end of the place. */
    answers: new Map(),
    isClosed: false,
    /** For how many milliseconds the server is busy before it answers something. */
    delay: () => 0,
    /** How many have found it closed. */
    turnedAway: 0,
    address: `http://127.0.0.1:${port}`,
    close: () => server.closeAllConnections() || server.close(),
  };
  const server = createServer(async (request, response) => {
    if (door.isClosed) {
      door.turnedAway += 1;
      return request.socket.destroy();
    }
    const told = { method: request.method, url: request.url, isSigned: !!request.headers.authorization, body: '' };
    if (request.method !== 'OPTIONS') {
      door.asked.push(told);
      request.on('data', (data) => (told.body += data));
    }
    const { pathname } = new URL(request.url, door.address);
    const [, own] = [...door.answers].find(([end]) => pathname.endsWith(end)) || [];
    if (own !== undefined && request.method !== 'OPTIONS') {
      return void Promise.resolve(own).then((said) => {
        response.writeHead(typeof said === 'number' ? said : 200, { ...open, 'Content-Type': 'application/json' });
        response.end(typeof said === 'number' ? '' : typeof said === 'string' ? said : JSON.stringify(said));
      });
    }
    const { method, url: path, headers } = request;
    const wait = request.method === 'OPTIONS' ? 0 : door.delay(pathname);
    if (wait) await new Promise((done) => setTimeout(done, wait));
    const onward = ask({ hostname, port: behind, method, path, headers }, (answer) => {
      response.writeHead(answer.statusCode, answer.headers);
      answer.pipe(response);
    });
    onward.on('error', () => response.destroy());
    response.on('close', () => onward.destroy());
    // What was said along with it has come and gone during a delay.
    return wait ? onward.end(told.body) : request.pipe(onward);
  });
  await new Promise((done, fail) => server.once('error', fail).listen(port, '127.0.0.1', done));
  return door;
}
