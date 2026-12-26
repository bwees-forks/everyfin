// Puts everything together: what phones say, what plays, and what the TV shows.
import { watchOffers } from './offers.js';
import { takePlayer } from './player.js';
import { reportTo } from './reports.js';
import { showOn } from './screen.js';
import { isServer, reach, Refused } from './server.js';
import { findNextTry, openTitle, rememberTracks } from './title.js';
import { speak } from './words.js';

/** The channel that this page and the app speak on. docs/design.md says what is said there. */
const LINE = 'urn:x-cast:org.everyfin.cast';
const VERSION = 1;
/** In bits per second, when nobody has said how much a title may have. */
const MOST = 1e8;
const REPORTS = 10000;
const TELLS = 5000;
/** So many seconds before the end the server hears of the next title, and may begin with what it has to do for it. */
const READY = 45;
const STILL_ENDS = 20 * 60000;
const TRIES_AGAIN = 10000;
/** A jump that has not landed by then is no reason any more to keep quiet about where it plays. */
const JUMPS = 10000;

const context = cast.framework.CastReceiverContext.getInstance();
const screen = showOn(document);
const player = takePlayer(context, document.getElementById('film'), hear);

// All that this page knows. It is gone with the page: nothing is written down on the device.
let server = null;
let reports = null;
let wishes = { skip: {} };
let limit = MOST;
/** Names what one phone has sent, so that it knows its own again. */
let run = null;
let queue = [];
let index = 0;
let title = null;
/** What comes after it, once that is known. */
let next = null;
let phase = 'ready';
let trouble = null;
let offers = null;
let offer = {};
let aim = null;
let jump = null;
let turn = 0;
let stillSince = 0;
let reportedAt = 0;
let toldAt = 0;
let told = '';
let retry = null;
/** Whether anything of what is on was there already, and where it was then. */
let hasMoved = false;
let reached = 0;
/** Where it is to go on, while nothing is on. */
let goal = 0;
/** How what is on was asked for. */
let wanted = {};
/** What was asked of a film that was still on its way. */
let later = {};
/** Whether the device has said that it is there. Nobody can be told anything before. */
let isUp = false;
let isPreparing = false;
let preparedAt = 0;
/** Whether the server knows of everything that is over here. */
let isSettled = true;

const now = () => Date.now();
const whereItIs = () => {
  if (jump && now() < jump.until) return jump.to;
  return (hasMoved && player.place) || reached;
};

// ----- What the phones hear -----

const pack = (stream) => {
  const { Index, Type, Codec, Language, DisplayTitle, Title, IsDefault, IsForced, IsExternal, IsTextSubtitleStream, Channels } = stream;
  return { Index, Type, Codec, Language, DisplayTitle, Title, IsDefault, IsForced, IsExternal, IsTextSubtitleStream, Channels };
};

/** Everything but the place, in as many words as fit into a message. No address and no token are in it. */
function describe(isWhole) {
  const state = { type: 'state', version: VERSION, run, phase, index, trouble, offer: offer.type || null, isTold: isSettled };
  if (title) {
    Object.assign(state, { item: title.id, source: title.source.Id, audio: title.audio, subtitle: title.subtitle, end: title.end });
  }
  if (isWhole) {
    state.items = queue;
    state.streams = title ? title.source.MediaStreams.filter(({ Type }) => /Audio|Subtitle/.test(Type)).slice(0, 100).map(pack) : [];
  }
  return state;
}

/** Says how things are, when that has changed or was asked for. */
function tell({ isAsked = false } = {}) {
  if (!isUp) return;
  const words = JSON.stringify(describe(false));
  const isDue = phase === 'playing' && now() - toldAt >= TELLS;
  if (!isAsked && !isDue && words === told) return;
  const isWhole = isAsked || !told || JSON.parse(told).item !== (title && title.id) || JSON.parse(told).run !== run;
  told = words;
  toldAt = now();
  context.sendCustomMessage(LINE, undefined, Object.assign(describe(isWhole), { at: title ? whereItIs() : goal }));
}

// ----- What the server hears -----

function report() {
  if (!title || phase === 'opening') return;
  reportedAt = now();
  reports.tell(title, { at: whereItIs(), isPaused: phase === 'paused', queue });
}

/** Ends what is on for the server as well, by itself where it is. */
function close(place = title ? whereItIs() : 0) {
  const [ending, waiting] = [title, next];
  title = next = offers = null;
  offer = {};
  jump = null;
  if (waiting) reports.stop(waiting, { at: 0 });
  if (!ending) return;
  isSettled = false;
  const mine = reports.stop(ending, { at: place });
  mine.then(() => {
    isSettled = true;
    tell();
  });
}

function onRefused(problem) {
  // Once nothing is on any more, whoever sent it may have ended the sign-in.
  if (title && problem instanceof Refused && problem.status === 401) fail('signedOut');
}

// ----- From one title to the next -----

const device = { can: (...kind) => context.canDisplayType(...kind) };

/** What is tried again after some trouble [isQuiet] until it comes to something, so that nothing goes back and forth. */
async function open(at, { from = 0, tracks, like, without, isQuiet, isPaused = false } = {}) {
  const mine = ++turn;
  clearTimeout(retry);
  close();
  player.stop();
  index = at;
  goal = from;
  wanted = { tracks, like, without };
  later = { isPaused };
  const show = () => {
    phase = 'opening';
    trouble = null;
    screen.open({ from });
    tell();
  };
  if (!isQuiet) show();
  const wish = { from, tracks, like, without, limit, device };
  try {
    const opened = await openTitle(server, queue[at], wish);
    if (mine !== turn) return reports.stop(opened, { at: 0 });
    if (isQuiet) show();
    begin(opened);
    player.load(opened, { at: from, sign: server.sign });
  } catch (problem) {
    if (mine === turn) onTrouble(problem, () => open(at, Object.assign({}, wish, { from: goal, isPaused: later.isPaused, isQuiet: true })));
  }
}

/** [opened] is what is on from now on, whether it moves already or not. */
function begin(opened) {
  title = opened;
  hasMoved = false;
  reached = later.at === undefined ? title.from : later.at;
  offers = watchOffers(title.segments, { actions: wishes.skip || {}, isEpisode: title.isEpisode });
  offer = {};
  screen.begin(title, { server });
  tell();
  if (opened.lateWords) opened.lateWords.then((words) => takeWords(opened, words));
}

/** Whether it is to stand once it is there again. */
const isStill = () => (phase === 'opening' ? later.isPaused : phase === 'paused');

/** Once a film is there, it does what was asked of it before. */
function catchUp() {
  const { at, isPaused } = later;
  later = {};
  if (at !== undefined) seek(at);
  if (isPaused) player.pause();
}

/** The film is on already by then. What cannot be drawn here needs another one from the server. */
function takeWords(to, words) {
  if (!words || title !== to) return;
  if (words.isBeyond) answers.tracks({});
  else to.words = words;
}

/** Finds out about the next title while there is time. Its film is fetched beside the one that plays, where that can be. */
async function prepare() {
  if (next || !title || isPreparing || index + 1 >= queue.length) return;
  isPreparing = true;
  const mine = turn;
  try {
    const opened = await openTitle(server, queue[index + 1], { like: rememberTracks(title), limit, device });
    if (mine !== turn || next) return void reports.stop(opened, { at: 0 });
    next = opened;
    screen.announce(next);
    player.lineUp(next);
  } catch (problem) {
    // Then it is opened when its turn comes, and that says what is wrong.
    preparedAt = now() + TRIES_AGAIN;
  } finally {
    isPreparing = false;
  }
}
function dropNext() {
  if (!next) return;
  reports.stop(next, { at: 0 });
  next = null;
  player.forgetNext();
  screen.announce(null);
}

/** What the next one is to sound like, also when this one was never there. */
const likeThis = () => (title ? rememberTracks(title) : wanted.like);

/** To the next title. The last one [isOver] when it has come to its end, and the player does not know by then where that was. */
function goOn({ isOver = false } = {}) {
  const like = likeThis();
  const opened = next;
  next = null;
  close(isOver ? title.end : undefined);
  if (index + 1 >= queue.length) return finish();
  if (!opened) return open(index + 1, { like });
  turn += 1;
  index += 1;
  wanted = { like };
  later = {};
  phase = 'opening';
  screen.open({ from: 0 });
  begin(opened);
  player.load(opened, { at: 0, sign: server.sign });
}

/** Nothing is left, or somebody has had enough. */
function finish() {
  turn += 1;
  clearTimeout(retry);
  close();
  player.stop();
  phase = 'ready';
  trouble = null;
  aim = null;
  goal = 0;
  screen.ready();
  tell();
}

// ----- What goes wrong -----

/** Says it in words, and tries [again] by itself where that may help. */
function fail(kind, again) {
  turn += 1;
  const mine = turn;
  if (title) goal = jump ? jump.to : reached;
  close();
  player.stop();
  phase = 'trouble';
  trouble = kind;
  screen.fail(kind, server);
  tell();
  clearTimeout(retry);
  if (again) retry = setTimeout(() => mine === turn && again(), TRIES_AGAIN);
}

function onTrouble(problem, again) {
  const { status } = problem;
  if (status === 401) return fail('signedOut');
  if (status === 403) return fail('notAllowed');
  // The last three come from what stands before a server that is not there.
  if ([0, 502, 503, 504].includes(status)) return fail('serverAway', again);
  return fail('cannotPlay');
}

/** The player has given up. It is asked for in another way, from where it was, as long as there is one. */
async function onFailed() {
  const mine = turn;
  const failed = title;
  const from = jump ? jump.to : reached;
  const tracks = { source: failed.source.Id, audio: failed.audio, subtitle: failed.subtitle };
  const isPaused = isStill();
  const again = (without, isQuiet) => open(index, { from, tracks, without, isQuiet, isPaused });
  try {
    await server.ask(`/Users/Me`);
  } catch (problem) {
    if (mine === turn) onTrouble(problem, () => again(failed.without, true));
    return;
  }
  if (mine !== turn) return;
  const without = findNextTry(failed);
  without ? again(without) : fail('cannotPlay');
}
// ----- What Google's player says -----

function hear(what, { key, isFollowed, by }) {
  if (next && key === next.key && what === 'begins') {
    // It has gone on by itself, with nothing in between.
    const opened = next;
    next = null;
    close(title.end);
    turn += 1;
    index += 1;
    begin(opened);
  }
  if (!title || key !== title.key) return;
  switch (what) {
    case 'plays':
      phase = 'playing';
      hasMoved = true;
      stillSince = 0;
      screen.play();
      report();
      catchUp();
      break;
    case 'stands':
      phase = 'paused';
      stillSince = now();
      screen.pause();
      report();
      break;
    case 'waits':
      if (phase === 'playing') phase = 'waiting';
      break;
    case 'lands':
      jump = null;
      aim = null;
      screen.land();
      report();
      break;
    case 'fails':
      return void onFailed();
    case 'steps':
      return by > 0 ? goOn() : answers.go({ index: index + by });
    case 'pushed':
      return answers.tracks({});
    case 'stopped':
      return finish();
    case 'ends':
      // The player goes on with what was lined up. When it does not, it is told to.
      if (isFollowed && next) return void setTimeout(((mine) => () => mine === turn && next && goOn({ isOver: true }))(turn), 2000);
      return goOn({ isOver: true });
  }
  tell();
}

// ----- What the phones say -----

function seek(to) {
  if (!Number.isFinite(to)) return;
  if (phase === 'opening') {
    later.at = goal = reached = Math.max(0, to);
    return;
  }
  if (!title) return;
  const place = Math.max(0, Math.min(to, title.end || to));
  offers.jump(whereItIs(), place);
  jump = { to: place, until: now() + JUMPS };
  aim = null;
  screen.aim(null);
  player.seek(place);
}

/** They become a part of addresses. */
const isTitle = (id) => typeof id === 'string' && /^[\w-]+$/.test(id);

const answers = {
  /** Anybody may ask, and nothing changes. */
  hello() {},
  play(wish) {
    const { server: place, items, index: at = 0, at: from = 0, tracks } = wish;
    if (!isServer(place) || !Array.isArray(items) || !items.length || !items.every(isTitle)) return;
    close();
    server = reach(place, wish.device);
    reports = reportTo(server, onRefused);
    run = wish.run;
    wishes = wish.wishes || {};
    limit = wish.limit || MOST;
    queue = items.slice();
    speak(wishes.language);
    screen.meet({ name: wish.device.name, wishes });
    open(Math.min(at, queue.length - 1), { from, tracks });
  },
  add({ items = [], isNext }) {
    if (!server || !items.every(isTitle)) return;
    queue.splice(isNext ? index + 1 : queue.length, 0, ...items);
    if (isNext) dropNext();
    told = '';
    if (phase === 'ready') open(index + 1);
  },
  resume() {
    if (phase === 'opening') later.isPaused = false;
    else if (title) player.play();
  },
  pause() {
    if (phase === 'opening') later.isPaused = true;
    else if (title) player.pause();
  },
  stop() {
    finish();
  },
  seek({ at }) {
    seek(at);
  },
  /** Somebody holds the line of the film on a phone. Null when they have let go without a jump. */
  aim({ at }) {
    if (!title) return;
    aim = Number.isFinite(at) ? Math.max(0, Math.min(at, title.end)) : null;
    screen.aim(aim);
  },
  skip() {
    if (offer.type === 'Next') goOn();
    else if (offer.offered) seek(offer.offered);
  },
  go({ index: to }) {
    if (!server || !(to >= 0 && to < queue.length)) return;
    if (to === index + 1) goOn();
    else open(to, { like: likeThis() });
  },
  tracks({ audio, subtitle }) {
    if (!title && phase !== 'opening') return;
    const last = title ? { tracks: { source: title.source.Id, audio: title.audio, subtitle: title.subtitle }, without: title.without } : wanted;
    const tracks = Object.assign({}, last.tracks, audio === undefined ? {} : { audio }, subtitle === undefined ? {} : { subtitle });
    open(index, Object.assign({}, last, { from: title ? whereItIs() : goal, tracks, isPaused: isStill() }));
  },
};

context.addCustomMessageListener(LINE, ({ data }) => {
  const words = typeof data === 'string' ? JSON.parse(data) : data;
  if (!words || !Object.prototype.hasOwnProperty.call(answers, words.type)) return;
  answers[words.type](words);
  tell({ isAsked: words.type === 'hello' });
});

// ----- While it plays -----

function follow() {
  if (title && hasMoved && phase !== 'opening') {
    const at = whereItIs();
    reached = at;
    const { to, type, offered } = jump ? {} : offers.follow(at, { end: title.end, hasNext: index + 1 < queue.length && !title.isSong });
    if (to) seek(to);
    offer = type ? { type, offered } : {};
    if (title.end && title.end - at <= READY && now() > preparedAt) prepare();
    if (now() - reportedAt >= REPORTS) report();
    if (phase === 'paused' && now() - stillSince >= STILL_ENDS) finish();
  }
  screen.follow({ at: title ? whereItIs() : 0, aim, offer, isPaused: phase === 'paused', stillSince });
  tell();
}

context.addEventListener(cast.framework.system.EventType.READY, () => {
  isUp = true;
  const facts = context.getDeviceCapabilities() || {};
  device.facts = facts;
  screen.fit({ hasTouch: facts.touch_input_supported === true, hasPicture: facts.display_supported !== false });
  tell({ isAsked: true });
});
context.addEventListener(cast.framework.system.EventType.SHUTDOWN, () => close());
// A phone that is gone lets go of nothing any more.
context.addEventListener(cast.framework.system.EventType.SENDER_DISCONNECTED, () => answers.aim({ at: null }));

const options = new cast.framework.CastReceiverOptions();
Object.assign(options, {
  customNamespaces: { [LINE]: cast.framework.system.MessageType.JSON },
  playbackConfig: player.settings,
  // The other player that Google has for these films gets no repairs any more.
  useShakaForHls: true,
  skipMplLoad: true,
});
screen.ready();
setInterval(follow, 250);
context.start(options);
