// The end of a WebSocket that a Chromecast has open for the page on it. Text messages only, which is all that is said there.
import { createHash } from 'node:crypto';
import { createServer } from 'node:http';

const MAGIC = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11';

function write(text) {
  const body = Buffer.from(text);
  const head = Buffer.alloc(body.length < 126 ? 2 : body.length < 65536 ? 4 : 10);
  head[0] = 0x81;
  head[1] = Math.min(body.length, head.length === 2 ? 125 : head.length === 4 ? 126 : 127);
  if (head.length === 4) head.writeUInt16BE(body.length, 2);
  if (head.length === 10) head.writeBigUInt64BE(BigInt(body.length), 2);
  return Buffer.concat([head, body]);
}

/** Takes one frame from the start of [held]. Null while it is not all there. */
function readFrame(held) {
  if (held.length < 2) return null;
  const short = held[1] & 127;
  const at = short === 126 ? 4 : short === 127 ? 10 : 2;
  if (held.length < at) return null;
  const size = short === 126 ? held.readUInt16BE(2) : short === 127 ? Number(held.readBigUInt64BE(2)) : short;
  if (held.length < at + 4 + size) return null;
  const mask = held.subarray(at, at + 4);
  const body = Buffer.from(held.subarray(at + 4, at + 4 + size)).map((byte, place) => byte ^ mask[place & 3]);
  return { kind: held[0] & 15, isLast: (held[0] & 128) !== 0, body, rest: held.subarray(at + 4 + size) };
}

/** Waits on [port]. [onOpen] gets what to say something with, and returns what is to hear the answers. */
export function listen(port, onOpen) {
  const lines = new Set();
  const server = createServer((_, response) => response.writeHead(404).end());
  server.on('upgrade', (request, socket) => {
    const accept = createHash('sha1').update(request.headers['sec-websocket-key'] + MAGIC).digest('base64');
    socket.write(`HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\n\r\n`);
    lines.add(socket);
    const hear = onOpen((text) => socket.write(write(text)));
    let held = Buffer.alloc(0);
    let parts = [];
    socket.on('error', () => {});
    socket.on('close', () => lines.delete(socket));
    socket.on('data', (data) => {
      held = Buffer.concat([held, data]);
      for (let frame = readFrame(held); frame; frame = readFrame(held)) {
        held = frame.rest;
        if (frame.kind === 8) return socket.destroy();
        if (frame.kind > 2) continue;
        parts.push(frame.body);
        if (!frame.isLast) continue;
        hear(Buffer.concat(parts).toString());
        parts = [];
      }
    });
  });
  const close = () => {
    lines.forEach((socket) => socket.destroy());
    server.close();
  };
  return new Promise((done, fail) => server.once('error', fail).listen(port, '127.0.0.1', () => done({ close })));
}
