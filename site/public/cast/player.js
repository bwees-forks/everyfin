// Google's player. What it does was tried with its real script, see docs/design.md.
import { keepContrast } from './abilities.js';
import { hideToken } from './server.js';

/** So long before the end the next film is fetched, so that it follows without a pause. */
const AHEAD = 30;

/**
 * [hear] gets what happens: `begins`, `plays`, `stands` (paused), `waits`, `lands` (after a jump), `ends`, `fails`, and
 * what others want: `stopped`, `steps`, and `pushed` when they have put something else in its place. Each comes with the key
 * of what it happens to.
 */
export function takePlayer(context, film, hear) {
  const { events, messages, LoggerLevel } = cast.framework;
  const { EventType, EndedReason } = events;
  const { MessageType } = messages;
  const player = context.getPlayerManager();
  /** What the player was given, by the names that it knows: what is on, and what comes next. */
  const given = {};
  let current = null;
  /** Whether the page itself puts something in the place of what was on. */
  let isLoading = false;
  let sign = () => {};

  // It writes down addresses, in a log that anybody can read who has the device in their network.
  context.setLoggerLevel(LoggerLevel.NONE);
  player.setMediaElement(film);

  const settings = new cast.framework.PlaybackConfig();
  settings.manifestRequestHandler = settings.segmentRequestHandler = (request) => sign(request);
  settings.manifestHandler = (list) => {
    // The page has its own small pictures to look for a place. The player would fetch them for nothing.
    const wanted = hideToken(list).replace(/^#EXT-X-IMAGE-STREAM-INF.*\n?/gm, '');
    return keepContrast(wanted, { isUnseen: !matchMedia('(dynamic-range: high)').matches });
  };

  // Every phone in the same network hears this. They get the name of what plays, and nothing about where it comes from.
  // The player goes on with the same objects, so they are copied.
  const cover = (media) => {
    const open = Object.assign({}, media);
    delete open.contentUrl;
    return open;
  };
  player.setMessageInterceptor(MessageType.MEDIA_STATUS, (status) => {
    if (status.media) status.media = cover(status.media);
    if (status.extendedStatus && status.extendedStatus.media) {
      status.extendedStatus = Object.assign({}, status.extendedStatus, { media: cover(status.extendedStatus.media) });
    }
    if (status.items) {
      status.items = status.items.map((item) => (item.media ? Object.assign({}, item, { media: cover(item.media) }) : item));
    }
    return status;
  });
  // Others in the network, such as the remote of the TV, may pause it and go on to the next. The page alone knows what may be
  // loaded, and nobody else knows where that comes from.
  const isOurs = ({ media }) => !!media && !!given[media.contentId] && given[media.contentId].url === media.contentUrl;
  player.setMessageInterceptor(MessageType.LOAD, (request) => (isOurs(request) ? request : null));
  player.setMessageInterceptor(MessageType.QUEUE_INSERT, (request) => (request.items.every(isOurs) ? request : null));
  player.setMessageInterceptor(MessageType.QUEUE_LOAD, () => null);
  player.setMessageInterceptor(MessageType.QUEUE_UPDATE, (request) => {
    if (request.jump) say('steps', { by: request.jump });
    return null;
  });

  const describe = ({ key, url, type, end, title, line, isSong }) => {
    const media = new messages.MediaInformation();
    const about = isSong ? new messages.MusicTrackMediaMetadata() : new messages.GenericMediaMetadata();
    Object.assign(about, { title }, isSong ? { artist: line } : { subtitle: line });
    const isInPieces = /mpegurl/i.test(type);
    return Object.assign(
      media,
      { contentId: key, contentUrl: url, contentType: type, streamType: messages.StreamType.BUFFERED, duration: end, metadata: about },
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

  return {
    settings,
    /** Plays [title] from a place, in place of whatever is on. */
    load(title, { at, sign: signNew }) {
      const { key } = title;
      Object.keys(given).forEach((old) => delete given[old]);
      given[key] = title;
      current = key;
      isLoading = true;
      sign = signNew;
      const request = new messages.LoadRequestData();
      Object.assign(request, { media: describe(title), autoplay: true, currentTime: at });
      // What comes of it is told by the events.
      Promise.resolve(player.load(request)).catch(() => {});
    },
    /** [title] follows by itself. Only films that come in pieces can wait beside another one. */
    lineUp(title) {
      if (given[title.key] || !/mpegurl/i.test(title.type)) return;
      given[title.key] = title;
      const item = new messages.QueueItem();
      Object.assign(item, { media: describe(title), autoplay: true, preloadTime: AHEAD, startTime: 0 });
      player.getQueueManager().insertItems([item]);
    },
    /** Takes back what was to follow. */
    forgetNext() {
      const queue = player.getQueueManager();
      const others = queue ? queue.getItems().filter(({ media }) => media.contentId !== current) : [];
      if (others.length) queue.removeItems(others.map(({ itemId }) => itemId));
      Object.keys(given).forEach((key) => key !== current && delete given[key]);
    },
    play: () => player.play(),
    pause: () => player.pause(),
    seek: (at) => player.seek(at),
    stop() {
      Object.keys(given).forEach((key) => delete given[key]);
      current = null;
      sign = () => {};
      player.stop();
    },
    get place() {
      return player.getCurrentTimeSec() || 0;
    },
  };
}
