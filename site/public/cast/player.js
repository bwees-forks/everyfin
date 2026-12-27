// Google's player. What it does was tried with its real script, see docs/design.md.
import { keepContrast } from './abilities.js';
import { hideToken } from './server.js';

/** So long before the end the next film is fetched, so that it follows without a pause. */
const AHEAD = 30;
/** A server can need so long for the first piece of a film in 4K. By itself the player gives up after ten seconds, twice. */
const PATIENCE = 60000;
/** What a film in pieces begins with, by its name at the server. */
const HEADER = /\/-1\.mp4(\?|$)/;
/** By then the player has asked for a piece as well, unless it wants the header first. */
const ASKS = 1000;
/** What the player is told to play while nobody knows yet where that comes from. */
const COMING = 'coming';

/**
 * [hear] gets what happens: `begins`, `plays`, `stands` (paused), `waits`, `jumps`, `lands` (after a jump), `ends`, `fails`,
 * `stopped`, and `pushed` when somebody has put something else in its place. Each comes with the key of what it happens to.
 * [asked] has an answer for everything that the player leaves to the page: `load` and `add`, which say whether somebody may,
 * `step` and `tracks`.
 */
export function takePlayer(context, film, hear, asked) {
  const { events, messages, LoggerLevel } = cast.framework;
  const { EventType, EndedReason } = events;
  const { ErrorType, MessageType } = messages;
  const player = context.getPlayerManager();
  /** What the player was given, by the names that it knows: what is on, and what comes next. */
  const given = {};
  let current = null;
  /** Whether the page itself puts something in the place of what was on. */
  let isLoading = false;
  /** Whether a phone has just asked for a title. The player waits for that already. */
  let isAsked = false;
  /** Whether the page has asked it to wait for one. */
  let isComing = false;
  /** The key of what the page itself is about to put in line. What others put there may have the name of something that is on. */
  let lined = null;
  /** Gives the player the title that it waits for. Null when it waits for none. */
  let answer = null;
  let sign = () => {};
  /** Whether the header has to wait for the first piece, whether that was asked for, and what ends the waiting. */
  let isHeld = false;
  let isPieceAsked = false;
  let release = () => {};

  // It writes down addresses, in a log that anybody can read who has the device in their network.
  context.setLoggerLevel(LoggerLevel.NONE);
  player.setMediaElement(film);

  const settings = new cast.framework.PlaybackConfig();
  settings.manifestRequestHandler = (request) => sign(request);
  // For the header alone the server converts a film from its beginning, only to throw that away and begin anew at the place.
  // With the first piece from there it has the header too. The player asks for both at once, so the header waits.
  const hold = (isOn) => {
    isHeld = isOn;
    isPieceAsked = false;
    release();
    release = () => {};
  };
  settings.segmentRequestHandler = (request) => {
    sign(request);
    const isHeader = HEADER.test(request.url);
    isPieceAsked = isPieceAsked || !isHeader;
    if (!isHeader || !isHeld) return undefined;
    return new Promise((done) => {
      const others = release;
      release = () => [others, done].forEach((go) => go());
      setTimeout(() => isPieceAsked || done(), ASKS);
    });
  };
  settings.segmentHandler = (piece) => {
    hold(false);
    return piece;
  };
  settings.shakaConfig = {
    // It would look for them in the first piece, wherever the film is to begin.
    manifest: { hls: { disableClosedCaptionsDetection: true } },
    streaming: { retryParameters: { connectionTimeout: PATIENCE, stallTimeout: PATIENCE, timeout: PATIENCE } },
  };
  settings.manifestHandler = (list) => {
    // The page has its own small pictures to look for a place. The player would fetch them for nothing.
    const wanted = hideToken(list).replace(/^#EXT-X-IMAGE-STREAM-INF.*\n?/gm, '');
    return keepContrast(wanted, { isUnseen: !matchMedia('(dynamic-range: high)').matches });
  };

  // Every phone in the same network hears this. They get the name of what plays, and nothing about where it comes from.
  // The player goes on with the same objects, so they are copied.
  const without = (all, ...names) => {
    const rest = Object.assign({}, all);
    names.forEach((name) => delete rest[name]);
    return rest;
  };
  const cover = (media) => without(media, 'contentUrl');
  player.setMessageInterceptor(MessageType.MEDIA_STATUS, (status) => {
    // What a phone has said along with an order. The player puts it into its list of titles as well.
    delete status.customData;
    if (status.media) status.media = cover(status.media);
    if (status.extendedStatus && status.extendedStatus.media) {
      status.extendedStatus = Object.assign({}, status.extendedStatus, { media: cover(status.extendedStatus.media) });
    }
    if (status.items) {
      status.items = status.items.map((item) => Object.assign(without(item, 'customData'), item.media ? { media: cover(item.media) } : {}));
    }
    return status;
  });
  // A phone that hands the film over to another device would get all that the player was given.
  player.setMessageInterceptor(MessageType.SESSION_STATE, (state) => {
    const { loadRequestData } = state;
    if (!loadRequestData) return state;
    const open = without(loadRequestData, 'credentials', 'customData');
    return Object.assign({}, state, { loadRequestData: Object.assign(open, { media: cover(open.media) }) });
  });

  // Others in the network, such as the remote of the TV, may pause it and go on to the next. The page alone knows what may be
  // loaded, and nobody else knows where that comes from.
  const isOurs = ({ media }) => !!media && !!given[media.contentId] && [undefined, given[media.contentId].url].includes(media.contentUrl);
  /** The list of the player has no addresses: anybody may ask for it, and the answer does not come past here. */
  const locate = (request) => Object.assign({}, request, { media: Object.assign({}, request.media, { contentUrl: given[request.media.contentId].url }) });
  const listItems = () => (player.getQueueManager() ? player.getQueueManager().getItems() : []);
  const refuse = (type) => Object.assign(new messages.ErrorData(type), { reason: messages.ErrorReason.NOT_SUPPORTED });
  player.setMessageInterceptor(MessageType.LOAD, (request) => {
    if (isOurs(request)) return locate(request);
    isAsked = true;
    const isTaken = request.media.contentId === COMING ? isComing : asked.load(request);
    isAsked = false;
    if (!isTaken) return refuse(ErrorType.LOAD_CANCELLED);
    // Until it has the title, the player keeps every other order, and does it after that.
    return new Promise((done) => {
      answer = (title) => {
        // What a phone has said along with its order stays in that list otherwise.
        listItems().forEach((item) => delete item.customData);
        done(title ? locate(put(title, request)) : refuse(ErrorType.LOAD_FAILED));
      };
    });
  });
  player.setMessageInterceptor(MessageType.PRELOAD, (request) => (isOurs(request) ? locate(request) : null));
  /** The page does it in place of the player, which has only to say so. Otherwise the phone would wait for an answer. */
  const settle = (request, isDone) => {
    if (!isDone) return refuse(ErrorType.INVALID_REQUEST);
    player.broadcastStatus(false, request.requestId);
    return null;
  };
  player.setMessageInterceptor(MessageType.QUEUE_LOAD, (request) => settle(request, false));
  player.setMessageInterceptor(MessageType.QUEUE_INSERT, (request) => {
    if (!lined || !request.items.every(({ media }) => media && media.contentId === lined)) return settle(request, asked.add(request));
    lined = null;
    return request;
  });
  player.setMessageInterceptor(MessageType.QUEUE_UPDATE, (request) => settle(request, !!request.jump && asked.step(request.jump)));
  player.setMessageInterceptor(MessageType.EDIT_TRACKS_INFO, (request) => settle(request, !!request.activeTrackIds && asked.tracks(request.activeTrackIds)));
  player.setMessageInterceptor(MessageType.SEEK, (request) => {
    const { currentTime, relativeTime } = request;
    say('jumps', { to: Number.isFinite(currentTime) ? currentTime : player.getCurrentTimeSec() + (relativeTime || 0) });
    return request;
  });

  /** The player takes an order for these only when it knows them. It is told of no place to get them from. */
  const listTracks = ({ MediaStreams = [] }) =>
    MediaStreams.filter(({ Type }) => /Audio|Subtitle/.test(Type)).map(({ Index, Type, Language, DisplayTitle }) =>
      Object.assign(new messages.Track(Index, Type === 'Audio' ? messages.TrackType.AUDIO : messages.TrackType.TEXT), {
        language: Language,
        name: DisplayTitle,
      }),
    );
  const describe = ({ key, type, end, title, line, isSong, source }) => {
    const media = new messages.MediaInformation();
    const about = isSong ? new messages.MusicTrackMediaMetadata() : new messages.GenericMediaMetadata();
    Object.assign(about, { title }, isSong ? { artist: line } : { subtitle: line });
    const isInPieces = /mpegurl/i.test(type);
    return Object.assign(
      media,
      { contentId: key, contentType: type, streamType: messages.StreamType.BUFFERED, duration: end, metadata: about, tracks: listTracks(source) },
      isInPieces ? { hlsSegmentFormat: messages.HlsSegmentFormat.FMP4, hlsVideoSegmentFormat: messages.HlsVideoSegmentFormat.FMP4 } : {},
    );
  };

  const on = (type, tell) => player.addEventListener(type, tell);
  const say = (what, more) => current && hear(what, Object.assign({ key: current }, more));
  on(EventType.PLAYER_LOADING, ({ media }) => {
    const key = media && media.contentId;
    isLoading = false;
    if (!given[key] || key === current) return;
    Object.keys(given).forEach((old) => old !== key && delete given[old]);
    current = key;
    say('begins');
  });
  on(EventType.PLAYING, () => say('plays'));
  on(EventType.PAUSE, () => {
    // It says so at the end as well.
    if (!film.ended) say('stands');
  });
  on(EventType.BUFFERING, ({ isBuffering }) => {
    if (isBuffering) say('waits');
    else if (film.currentTime && player.getPlayerState() === messages.PlayerState.PLAYING) say('plays');
  });
  on(EventType.SEEKED, () => say('lands'));
  on(EventType.ERROR, ({ detailedErrorCode }) => {
    // The second only says that there was a first.
    if (detailedErrorCode !== events.DetailedErrorCode.LOAD_FAILED) say('fails', { code: detailedErrorCode });
  });
  on(EventType.MEDIA_FINISHED, ({ endedReason }) => {
    if (endedReason === EndedReason.STOPPED) say('stopped');
    if (endedReason === EndedReason.INTERRUPTED && !isLoading) say('pushed');
    if (endedReason === EndedReason.END_OF_STREAM) say('ends', { isFollowed: Object.keys(given).length > 1 });
  });

  const forget = () => {
    Object.keys(given).forEach((key) => delete given[key]);
    current = null;
    isComing = false;
    sign = () => {};
    hold(false);
  };
  // What comes of it is told by the events.
  const load = (request) => void Promise.resolve(player.load(Object.assign(new messages.LoadRequestData(), request))).catch(() => {});
  /** What a phone has said along with its order goes no further. */
  const put = ({ media, at, isPaused }, request) => Object.assign(without(request, 'credentials', 'customData'), { media, autoplay: !isPaused, currentTime: at });

  return {
    settings,
    /** Ends what is on. A title follows, and until it is there the player keeps what anybody asks of it. */
    expect() {
      forget();
      answer = null;
      isLoading = true;
      isComing = !isAsked;
      if (isComing) load({ media: { contentId: COMING, contentType: 'video/mp4', streamType: messages.StreamType.BUFFERED } });
    },
    /** Plays [title] from a place, in place of whatever is on. */
    load(title, { at, isPaused = false, sign: signNew }) {
      const { key } = title;
      forget();
      given[key] = title;
      current = key;
      isLoading = true;
      sign = signNew;
      hold(at > 0);
      const wish = { media: describe(title), at, isPaused };
      if (answer) answer(wish);
      else load(put(wish, {}));
      answer = null;
    },
    /** [title] follows by itself. Only films that come in pieces can wait beside another one. */
    lineUp(title) {
      if (given[title.key] || !/mpegurl/i.test(title.type)) return;
      given[title.key] = title;
      lined = title.key;
      const item = new messages.QueueItem();
      Object.assign(item, { media: describe(title), autoplay: true, preloadTime: AHEAD, startTime: 0 });
      player.getQueueManager().insertItems([item]);
    },
    /** Takes back what was to follow. */
    forgetNext() {
      const others = listItems().filter(({ media: { contentId } }) => contentId !== current && given[contentId]);
      if (others.length) player.getQueueManager().removeItems(others.map(({ itemId }) => itemId));
      Object.keys(given).forEach((key) => key !== current && delete given[key]);
    },
    play: () => player.play(),
    pause: () => player.pause(),
    seek: (at) => player.seek(at),
    stop() {
      forget();
      if (answer) answer(null);
      else player.stop();
      answer = null;
    },
    /** It says nothing by itself about a film that is there and was not let go. */
    get isStill() {
      return player.getPlayerState() === messages.PlayerState.PAUSED;
    },
    get place() {
      return player.getCurrentTimeSec() || 0;
    },
  };
}
