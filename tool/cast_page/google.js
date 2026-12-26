// Stands in for Google's script, for browsers that lack what films need, and where nothing may be fetched from Google. It
// does what the real one was seen to do, down to what is awkward about it: tool/test_cast_page.sh --google tries the same
// with that. Films in pieces are fetched piece by piece and not decoded, while a clock says where they are.
(() => {
  const SYSTEM = 'urn:x-cast:com.google.cast.system';
  const MEDIA = 'urn:x-cast:com.google.cast.media';
  const names = (list) => list.split(' ').reduce((all, name) => Object.assign(all, { [name]: name }), {});
  const plain = (list) => list.split(' ').reduce((all, name) => Object.assign(all, { [name]: class {} }), {});
  const EventType = names('PLAYER_LOADING PLAYER_PRELOADING PLAYING PAUSE BUFFERING SEEKING SEEKED ERROR MEDIA_FINISHED');
  const MessageType = names('MEDIA_STATUS LOAD QUEUE_LOAD QUEUE_INSERT QUEUE_UPDATE');
  const PlayerState = names('IDLE PLAYING PAUSED BUFFERING');
  const [FAILED, LOAD_FAILED, NOT_FOUND] = [999, 905, 311];
  const CLOCK = 100;
  /** So many seconds are fetched ahead of where it plays. */
  const AHEAD = 10;

  const listeners = {};
  const on = (type, hear) => (listeners[type] = listeners[type] || []).push(hear);
  const tell = (type, more) => (listeners[type] || []).forEach((hear) => hear(Object.assign({ type }, more)));

  let line = null;
  let facts = {};
  let options = {};
  // Before the device has said that it is there this throws, as with the real one.
  const write = (namespace, senderId, data) => line.send(JSON.stringify({ namespace, senderId, data: JSON.stringify(data) }));

  // ----- The player -----

  let film = null;
  const interceptors = {};
  /** What is on, and what follows it. */
  let items = [];
  let current = null;
  let state = PlayerState.IDLE;
  let place = 0;
  let turn = 0;
  /** Each film has its own number, and orders with another are not followed. */
  let session = 0;

  const intercept = async (type, data) => (interceptors[type] ? interceptors[type](data) : data);
  const config = () => options.playbackConfig || {};

  async function fetchPart(url, handler, as) {
    const request = { url, headers: {} };
    if (config()[handler]) config()[handler](request);
    const answer = await fetch(request.url, { headers: request.headers });
    if (!answer.ok) throw Object.assign(new Error(String(answer.status)), { code: NOT_FOUND });
    return answer[as]();
  }

  const canPlay = (codecs) => (facts.plays || ['avc1', 'mp4a', 'av01', 'vp09']).some((codec) => codecs.includes(codec));

  /** The pieces of a film, each with where it ends. */
  async function open({ contentUrl }) {
    const list = config().manifestHandler(await fetchPart(contentUrl, 'manifestRequestHandler', 'text')).split('\n');
    const streams = list
      .map((words, at) => ({ words, url: list[at + 1] }))
      .filter(({ words }) => words.startsWith('#EXT-X-STREAM-INF') && canPlay(words))
      // This one asks the browser about the screen, and leaves out what needs another.
      .filter(({ words }) => !/VIDEO-RANGE=(PQ|HLG)/.test(words) || matchMedia('(dynamic-range: high)').matches);
    // It asks for these at once, wanted or not, and in a way that nobody can say anything along with.
    const [, pictures] = list.join('\n').match(/#EXT-X-IMAGE-STREAM-INF.*URI="([^"]+)"/) || [];
    if (pictures) fetch(new URL(pictures, contentUrl).href).catch(() => {});
    if (!streams.length) throw Object.assign(new Error('Nothing in it can be played'), { code: 410 });
    const address = new URL(streams[0].url, contentUrl).href;
    let end = 0;
    let pieces = [];
    let length = 0;
    (await fetchPart(address, 'manifestRequestHandler', 'text')).split('\n').forEach((words) => {
      const [, time] = words.match(/^#EXTINF:([\d.]+)/) || [];
      if (time) length = Number(time);
      else if (words && !words.startsWith('#')) pieces.push({ url: new URL(words, address).href, start: end, end: (end += length) });
    });
    return { pieces, end, stream: streams[0].words };
  }

  function show(newState) {
    state = newState;
    broadcast();
  }

  /** Everybody in the network hears this, with all that the player knows. */
  async function broadcast() {
    const item = current && { itemId: current.itemId, media: current.media };
    const status = { mediaSessionId: session, playerState: state, currentTime: place, media: current ? current.media : undefined };
    Object.assign(status, { items: items.map(({ itemId, media }) => ({ itemId, media })), extendedStatus: item || undefined });
    write(MEDIA, '*:*', { type: 'MEDIA_STATUS', status: [await intercept(MessageType.MEDIA_STATUS, status)] });
  }

  function fail(code) {
    tell(EventType.ERROR, { detailedErrorCode: code });
    if (state === PlayerState.BUFFERING) tell(EventType.ERROR, { detailedErrorCode: LOAD_FAILED });
    const after = items[items.indexOf(current) + 1];
    end('ERROR');
    // It takes what comes next for as good as this.
    if (after) start(after, 0);
  }

  function end(endedReason) {
    if (!current) return;
    turn += 1;
    const { clock, media } = current;
    clearInterval(clock);
    film.onended = film.onerror = null;
    current = null;
    // By then it does not know any more where that was.
    place = 0;
    tell(EventType.MEDIA_FINISHED, { endedReason, media });
    show(PlayerState.IDLE);
  }

  async function start(item, from, { autoplay = true } = {}) {
    const wish = await intercept(MessageType.LOAD, { type: 'LOAD', media: item.media, currentTime: from, autoplay });
    if (!wish) return;
    end('INTERRUPTED');
    const mine = ++turn;
    session += 1;
    current = item;
    items = items.slice(items.indexOf(item));
    place = from;
    show(PlayerState.BUFFERING);
    tell(EventType.PLAYER_LOADING, { media: item.media });
    tell(EventType.BUFFERING, { isBuffering: true });
    try {
      if (/mpegurl/i.test(item.media.contentType)) await startPieces(item);
      else await startFile(item, from);
      if (mine !== turn) return;
      tell(EventType.BUFFERING, { isBuffering: false });
      show(PlayerState.PLAYING);
      tell(EventType.PLAYING);
    } catch (problem) {
      if (mine === turn) fail(problem.code || FAILED);
    }
  }

  const isFetched = ({ opened: { pieces } }) => pieces.every((piece) => piece.isThere || piece.start > place + AHEAD || piece.end <= place);

  async function fetchPieces(item) {
    if (item.isFetching) return;
    item.isFetching = true;
    try {
      const { pieces } = item.opened;
      const at = item === current ? place : 0;
      for (const piece of pieces.filter(({ isThere, start, end: over }) => !isThere && over > at && start <= at + AHEAD)) {
        await fetchPart(piece.url, 'segmentRequestHandler', 'arrayBuffer');
        piece.isThere = true;
      }
    } finally {
      item.isFetching = false;
    }
  }

  async function startPieces(item) {
    item.opened = item.opened || (await open(item.media));
    await fetchPieces(item);
    let last = Date.now();
    let misses = 0;
    item.clock = setInterval(() => {
      const passed = (Date.now() - last) / 1000;
      last = Date.now();
      if (item !== current) return clearInterval(item.clock);
      if (!isFetched(item)) {
        fetchPieces(item).then(() => (misses = 0), () => item === current && ++misses > 3 && fail(FAILED));
      }
      const isDry = item.opened.pieces.some((piece) => !piece.isThere && piece.start <= place && place < piece.end);
      if (state !== PlayerState.PLAYING || isDry) return;
      place += passed;
      const after = items[items.indexOf(item) + 1];
      if (after && item.opened.end - place <= after.preloadTime) prepare(after);
      if (place >= item.opened.end) finish();
    }, CLOCK);
  }

  function prepare(item) {
    if (item.isPrepared) return;
    item.isPrepared = true;
    tell(EventType.PLAYER_PRELOADING, { media: item.media });
    open(item.media).then((opened) => fetchPieces(Object.assign(item, { opened }))).catch(() => {});
  }

  function finish() {
    const after = items[items.indexOf(current) + 1];
    tell(EventType.PAUSE);
    end('END_OF_STREAM');
    if (after) start(after, 0);
  }

  function startFile(item, from) {
    return new Promise((done, stop) => {
      film.onerror = () => stop(Object.assign(new Error(film.error && film.error.message), { code: 104 }));
      film.onplaying = done;
      film.onended = finish;
      film.src = item.media.contentUrl;
      film.currentTime = from;
      film.play().catch(stop);
      item.clock = setInterval(() => item === current && (place = film.currentTime), CLOCK);
    });
  }

  const isFile = () => !!current && !current.opened;
  let count = 0;
  const player = {
    addEventListener: on,
    setMediaElement: (element) => (film = element),
    setMessageInterceptor: (type, change) => (interceptors[type] = change),
    getPlayerState: () => state,
    getCurrentTimeSec: () => place,
    load({ media, currentTime }) {
      const item = { itemId: ++count, media };
      items = [item];
      return start(item, currentTime || 0);
    },
    play() {
      if (!current || state !== PlayerState.PAUSED) return;
      if (isFile()) film.play();
      show(PlayerState.PLAYING);
      tell(EventType.PLAYING);
    },
    pause() {
      if (!current || state !== PlayerState.PLAYING) return;
      if (isFile()) film.pause();
      show(PlayerState.PAUSED);
      tell(EventType.PAUSE);
    },
    async seek(to) {
      if (!current) return;
      const item = current;
      place = to;
      tell(EventType.SEEKING);
      if (isFile()) film.currentTime = to;
      else await fetchPieces(item).catch(() => {});
      if (item === current) tell(EventType.SEEKED);
    },
    stop() {
      end('STOPPED');
      items = [];
    },
    getQueueManager: () => ({
      getItems: () => items.slice(),
      async insertItems(added) {
        // What the page puts in goes the same way as what others do.
        const wish = await intercept(MessageType.QUEUE_INSERT, { type: 'QUEUE_INSERT', items: added });
        if (wish) items.push(...wish.items.map((item) => Object.assign(item, { itemId: ++count })));
      },
      removeItems: (gone) => (items = items.filter(({ itemId }) => !gone.includes(itemId))),
    }),
  };

  // ----- The device -----

  const hearers = {};
  const orders = {
    PLAY: () => player.play(),
    PAUSE: () => player.pause(),
    STOP: () => player.stop(),
    SEEK: ({ currentTime }) => player.seek(currentTime),
    LOAD: async (request) => {
      // What was on is over by the time that somebody can say no.
      end('INTERRUPTED');
      if (await intercept(MessageType.LOAD, request)) player.load(request);
    },
    QUEUE_INSERT: ({ items: added }) => player.getQueueManager().insertItems(added),
    QUEUE_UPDATE: (request) => intercept(MessageType.QUEUE_UPDATE, request),
  };
  function hear({ namespace, senderId, data }) {
    const words = JSON.parse(data);
    if (namespace === SYSTEM && words.type === 'ready') {
      facts = words.deviceCapabilities;
      tell('READY');
    }
    if (namespace === SYSTEM && words.type === 'senderdisconnected') tell('SENDER_DISCONNECTED');
    const isMeant = words.type === 'LOAD' || words.mediaSessionId === session;
    if (namespace === MEDIA && isMeant && orders[words.type]) orders[words.type](words);
    if (hearers[namespace]) hearers[namespace]({ type: 'message', senderId, data: words });
  }

  const context = {
    addEventListener: on,
    setLoggerLevel() {},
    getPlayerManager: () => player,
    getDeviceCapabilities: () => facts,
    canDisplayType: (type, codecs) => (/^audio/.test(type) ? !codecs || !/ac-3|ec-3/.test(codecs) : canPlay(codecs || '')),
    addCustomMessageListener: (namespace, listener) => (hearers[namespace] = listener),
    sendCustomMessage: (namespace, senderId, data) => write(namespace, senderId || '*:*', data),
    start(wanted) {
      options = wanted;
      line = new WebSocket('ws://localhost:8008/v2/ipc');
      line.onmessage = ({ data }) => hear(JSON.parse(data));
      line.onopen = () => write(SYSTEM, 'SystemSender', { type: 'ready' });
      return context;
    },
  };
  const framework = {
    CastReceiverContext: { getInstance: () => context },
    CastReceiverOptions: class {},
    PlaybackConfig: class {},
    LoggerLevel: names('NONE'),
    system: { EventType: names('READY SHUTDOWN SENDER_DISCONNECTED'), MessageType: names('JSON') },
    events: { EventType, EndedReason: names('END_OF_STREAM STOPPED INTERRUPTED ERROR'), DetailedErrorCode: { LOAD_FAILED } },
    messages: Object.assign(plain('MediaInformation MusicTrackMediaMetadata GenericMediaMetadata LoadRequestData QueueItem'), {
      MessageType,
      PlayerState,
      StreamType: names('BUFFERED'),
      HlsSegmentFormat: names('FMP4'),
      HlsVideoSegmentFormat: names('FMP4'),
    }),
  };
  window.cast = { framework };
})();
