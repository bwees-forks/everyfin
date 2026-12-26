// Subtitles that are drawn here. Nothing in this file touches the page.
const TICKS = 1e7;

/** Marks for a slant and the like are left out, and so is what a file says about places. */
const plain = (text) => text.replace(/\{\\[^}]*\}/g, '').replace(/<\/?[a-z][^>]*>/gi, '').replace(/\\N/g, '\n').trim();

const isOn = (field) => !['0', '', undefined].includes(field);

/** What the server makes of every file that is only text. */
export function readLines({ TrackEvents = [] }) {
  const lines = TrackEvents.map(({ Text, StartPositionTicks, EndPositionTicks }) => {
    const [, spot] = /\{\\an([1-9])\}/.exec(Text || '') || [];
    return { start: StartPositionTicks / TICKS, end: EndPositionTicks / TICKS, isTop: spot > 6, text: plain(Text || '') };
  });
  return { lines: lines.filter((line) => line.text && line.end > line.start) };
}

const seconds = (time) => time.trim().split(':').reduce((sum, part) => sum * 60 + Number(part), 0);

/** Splits what follows the name of a row. The last field may have commas of its own. */
function split(row, names) {
  const parts = row.split(',');
  const fields = {};
  names.forEach((name, at) => (fields[name] = (at === names.length - 1 ? parts.slice(at).join(',') : parts[at] || '').trim()));
  return fields;
}

/** The colours are written backwards, and with how much one sees through them. Older files have them as numbers. */
function readColour(text) {
  const [, hex] = /&H([0-9a-f]+)/i.exec(text || '') || [];
  const value = hex ? parseInt(hex, 16) : parseInt(text, 10);
  if (!Number.isFinite(value)) return null;
  const [red, green, blue, through] = [value & 255, (value >>> 8) & 255, (value >>> 16) & 255, (value >>> 24) & 255];
  return `rgba(${red},${green},${blue},${Math.round((1 - through / 255) * 100) / 100})`;
}

// Singing along, drawings, letters that turn or move, and edges that cut them off: the server draws these into the film.
const beyond = /\\(k[of]?\d|K\d|p[1-9]|i?clip|move|org|fr[xyz]?-?0*\.?0*[1-9]|fa[xy]-?0*\.?0*[1-9]|t\()/;

/** A file with styles (ASS and SSA). [isBeyond] says that it has something that is not drawn here. */
export function readStyled(text) {
  const sheet = { width: 384, height: 288, lines: [], isBeyond: false };
  const styles = {};
  let section = '';
  let names = [];
  for (const row of text.split(/\r?\n/)) {
    const [, name, rest] = /^\s*([^:;]+):\s*(.*)$/.exec(row) || [];
    if (/^\s*\[/.test(row)) section = row.trim().toLowerCase();
    else if (name === 'PlayResX') sheet.width = Number(rest) || sheet.width;
    else if (name === 'PlayResY') sheet.height = Number(rest) || sheet.height;
    else if (name === 'Format') names = rest.split(',').map((it) => it.trim());
    else if (name === 'Style') {
      const style = split(rest, names);
      styles[style.Name] = style;
    } else if (name === 'Dialogue' && section === '[events]') sheet.lines.push(split(rest, names));
  }
  const isOld = !Object.values(styles).some((style) => 'ScaleX' in style);
  sheet.isBeyond = sheet.lines.some((line) => beyond.test(line.Text)) || Object.values(styles).some(({ Angle }) => Number(Angle));
  sheet.lines = sheet.lines
    .map((line) => readStyledLine(line, styles[line.Style.replace(/^\*/, '')] || styles.Default || {}, sheet, isOld))
    .filter((line) => line.text && line.end > line.start)
    .sort((a, b) => a.layer - b.layer || a.start - b.start);
  return sheet;
}

/** A line in pieces, as slants, bold letters and colours can change in the middle of it. */
function readParts(text, style) {
  const own = { isSlanted: isOn(style.Italic), isBold: isOn(style.Bold), colour: readColour(style.PrimaryColour) || '#fff' };
  const parts = [];
  let look = own;
  for (const piece of text.split(/(\{[^}]*\})/)) {
    if (piece.startsWith('{')) {
      for (const [, name, value] of listTags(piece)) {
        if (name === 'r') look = own;
        else if (name === 'i') look = Object.assign({}, look, { isSlanted: isOn(value) });
        else if (name === 'b') look = Object.assign({}, look, { isBold: isOn(value) });
        else look = Object.assign({}, look, { colour: readColour(value) || own.colour });
      }
    } else if (piece) parts.push(Object.assign({ text: piece.replace(/\\N/g, '\n') }, look));
  }
  return parts;
}

/** Those that change letters from there on. Others only begin like them, such as `\\bord` and `\\blur`. */
function listTags(piece) {
  const pattern = /\\(?:(r)[^\\}]*|(i|b)(\d*)|(1?c)(&H[0-9a-f]+&?|))(?=[\\}\s])/gi;
  const found = [];
  for (let tag = pattern.exec(piece); tag; tag = pattern.exec(piece)) found.push([tag[0], tag[1] || tag[2] || 'c', tag[3] || tag[5]]);
  return found;
}

/** In old files 5 to 7 stand at the top and 9 to 11 in the middle, counted from the left. */
const oldSpots = [2, 1, 2, 3, 8, 7, 8, 9, 5, 4, 5, 6];

function readStyledLine(line, style, sheet, isOld) {
  const tags = (line.Text.match(/\{[^}]*\}/g) || []).join('');
  const get = (pattern) => (pattern.exec(tags) || []).slice(1);
  const [x, y] = get(/\\pos\(\s*(-?[\d.]+)\s*,\s*(-?[\d.]+)\s*\)/);
  const [spot] = get(/\\an([1-9])/);
  const [oldSpot] = get(/\\a(\d+)/);
  const [size] = get(/\\fs([\d.]+)/);
  const [edge] = get(/\\3c(&H[0-9a-f]+&?)/i);
  const [thick] = get(/\\bord([\d.]+)/);
  const [fadeIn, fadeOut] = get(/\\fad\(\s*(\d+)\s*,\s*(\d+)\s*\)/).map((ms) => ms / 1000);
  const margin = (name) => Number(line[name]) || Number(style[name]) || 0;
  const inOld = oldSpot || (isOld ? style.Alignment : undefined);
  return {
    layer: Number(line.Layer) || 0,
    start: seconds(line.Start),
    end: seconds(line.End),
    text: plain(line.Text),
    spot: Number(spot) || oldSpots[inOld] || Number(style.Alignment) || 2,
    place: x === undefined ? null : [Number(x), Number(y)],
    margins: [margin('MarginL'), margin('MarginR'), margin('MarginV')],
    size: Number(size) || Number(style.Fontsize) || sheet.height / 15,
    edge: readColour(edge) || readColour(style.OutlineColour) || '#000',
    thick: thick === undefined ? (style.Outline === undefined ? 2 : Number(style.Outline)) : Number(thick),
    parts: readParts(line.Text, style),
    fadeIn: fadeIn || 0,
    fadeOut: fadeOut || 0,
  };
}

/** Those that are to be read [at] a place. Most films have a thousand of them or two, so nothing needs to be faster. */
export const findLines = (lines, at) => lines.filter((line) => line.start <= at && at < line.end);

/** How much of a line is to be seen, from 0 to 1. */
export function findStrength({ start, end, fadeIn, fadeOut }, at) {
  const coming = fadeIn ? (at - start) / fadeIn : 1;
  const going = fadeOut ? (end - at) / fadeOut : 1;
  return Math.max(0, Math.min(1, coming, going));
}
