// What the TV shows. Everything here is told what to show, and decides nothing.
import { findLines, findStrength } from './subtitles.js';
import { speak, t } from './words.js';

const TICKS = 1e7;
const LINGERS = 5000;
const LINGERS_STILL = 8000;
/** A picture that stands for longer is dimmed, for the sake of the screen. */
const DIMS = 3 * 60000;
const IS_LONG = 6000;
const WANDERS = 45000;
const signs = { pause: 'M6 5h4v14H6zM14 5h4v14h-4z', play: 'M8 5v14l11-7z' };
const troubles = { serverAway: 'server_away', signedOut: 'signed_out', notAllowed: 'not_allowed', cannotPlay: 'cannot_play' };

export function showOn(document) {
  const { body, documentElement: root } = document;
  const at = (id) => document.getElementById(id);
  const film = at('film');
  /** Only what has changed is written, as this happens four times a second. */
  const write = (id, text) => {
    const element = at(id);
    if (element.textContent !== (text || '')) element.textContent = text || '';
  };
  const flag = (name, isOn) => {
    if (isOn) body.dataset[name] = '';
    else delete body.dataset[name];
  };
  const turnTo = (page) => (body.dataset.on = page);
  const now = () => Date.now();

  let name = t('this_tv');
  let is24Hour = false;
  let isSmall = false;
  let server = null;
  let title = null;
  let next = null;
  let barUntil = 0;
  let openedAt = 0;
  let verse = -1;
  let sheet = null;
  let isAiming = false;

  // ----- Pictures -----

  /** Where a picture came from last, so that one that comes late does not cover a newer one. */
  const wanted = {};
  const urls = {};
  /** Fades in once it is there. Pictures come as they are asked for, and take the last one with them. */
  function draw(id, path, { isOpen = true } = {}) {
    if (wanted[id] === path) return;
    wanted[id] = path;
    const element = at(id);
    element.classList.remove('there');
    if (!path) return;
    server.draw(path, { isOpen }).then(
      (url) => {
        if (wanted[id] !== path) return URL.revokeObjectURL(url);
        if (urls[id]) URL.revokeObjectURL(urls[id]);
        urls[id] = url;
        if (element.tagName === 'IMG') element.src = url;
        else element.style.backgroundImage = `url("${url}")`;
        element.classList.add('there');
      },
      () => {},
    );
  }

  /** [kind] of [item], or of what it belongs to. Null when there is none. */
  function find(item, kind, width, more = '') {
    const path = (id, tag) => `/Items/${id}/Images/${kind}?maxWidth=${width}&quality=85${more}&tag=${tag}`;
    const own = kind === 'Backdrop' ? (item.BackdropImageTags || [])[0] : (item.ImageTags || {})[kind];
    if (own) return path(item.Id, own);
    if (kind === 'Backdrop' && item.ParentBackdropItemId) return path(item.ParentBackdropItemId, item.ParentBackdropImageTags[0]);
    if (kind === 'Logo' && item.ParentLogoItemId) return path(item.ParentLogoItemId, item.ParentLogoImageTag);
    if (kind === 'Primary' && item.AlbumPrimaryImageTag) return path(item.AlbumId, item.AlbumPrimaryImageTag);
    return null;
  }

  // ----- Words -----

  const two = (number) => (number < 10 ? '0' : '') + number;
  function length(seconds) {
    const all = Math.max(0, Math.floor(seconds || 0));
    const [hours, minutes, rest] = [Math.floor(all / 3600), Math.floor(all / 60) % 60, all % 60];
    return hours ? `${hours}:${two(minutes)}:${two(rest)}` : `${minutes}:${two(rest)}`;
  }
  function clock(date) {
    const [hours, minutes] = [date.getHours(), two(date.getMinutes())];
    return is24Hour ? `${two(hours)}:${minutes}` : `${hours % 12 || 12}:${minutes} ${hours < 12 ? 'am' : 'pm'}`;
  }
  const place = ({ SeriesName, ParentIndexNumber: season, IndexNumber: episode }) =>
    [SeriesName, season >= 0 && episode >= 0 ? t('season_episode', { season, episode }) : ''].filter(Boolean).join(' · ');
  const list = (facts) => facts.filter(Boolean).join('    ');
  const describeTracks = ({ source, audio, subtitle }) =>
    [audio, subtitle].map((index) => (source.MediaStreams.find((stream) => stream.Index === index) || {}).DisplayTitle);

  // ----- What was here before is gone -----

  function clear() {
    title = next = sheet = null;
    ['aim', 'bar', 'dim', 'offer', 'paused'].forEach((it) => flag(it, false));
    isAiming = false;
    write('words', '');
    at('signs').textContent = '';
  }

  const linger = (time) => (barUntil = now() + time);

  // ----- Subtitles -----

  function findPicture() {
    const [width, height] = [film.clientWidth, film.clientHeight];
    const scale = Math.min(width / (film.videoWidth || 16), height / (film.videoHeight || 9));
    const size = [(film.videoWidth || 16) * scale, (film.videoHeight || 9) * scale];
    return { left: (width - size[0]) / 2, top: (height - size[1]) / 2, width: size[0], height: size[1] };
  }

  function drawStyled(line, picture) {
    const { width, height } = title.words;
    const unit = picture.height / height;
    const [column, row] = [(line.spot - 1) % 3, Math.floor((line.spot - 1) / 3)];
    const [left, right, high] = line.margins;
    const across = picture.width / width;
    const x = line.place ? line.place[0] * across : [left * across, (width + left - right) / 2 * across, picture.width - right * across][column];
    const y = line.place ? line.place[1] * unit : [picture.height - high * unit, picture.height / 2, high * unit][row];
    const span = document.createElement('span');
    const thick = line.thick * unit;
    line.parts.forEach(({ text, isSlanted, isBold, colour }) => {
      const part = span.appendChild(document.createElement('i'));
      part.textContent = text;
      Object.assign(part.style, { fontStyle: isSlanted ? 'italic' : 'normal', fontWeight: isBold ? 700 : 500, color: colour });
    });
    Object.assign(span.style, {
      left: `${picture.left + x}px`,
      top: `${picture.top + y}px`,
      transform: `translate(${[0, -50, -100][column]}%, ${[-100, -50, 0][row]}%)`,
      textAlign: ['left', 'center', 'right'][column],
      maxWidth: `${line.place ? picture.width : Math.max(0, picture.width - (left + right) * across)}px`,
      // Its number is the height of a line, of which these letters have about four fifths.
      fontSize: `${line.size * unit * 0.8}px`,
      textShadow: thick ? [[1, 1], [-1, 1], [1, -1], [-1, -1]].map(([a, b]) => `${a * thick}px ${b * thick}px ${thick / 2}px ${line.edge}`).join(',') : '',
    });
    return span;
  }

  /** What is there is only made anew when other lines are due. Fading changes nothing but how strong they are. */
  function speakAt(now) {
    const { words } = title;
    const lines = words ? findLines(words.lines, now) : [];
    const isStyled = !!words && !!words.height;
    if (!sheet || lines.length !== sheet.lines.length || lines.some((line, i) => line !== sheet.lines[i])) {
      const box = at('signs');
      box.textContent = '';
      sheet = { lines, spans: [] };
      if (isStyled) {
        const picture = findPicture();
        sheet.spans = lines.map((line) => box.appendChild(drawStyled(line, picture)));
      }
      const isTop = !isStyled && lines.length > 0 && lines.every((line) => line.isTop);
      at('words').classList.toggle('top', isTop);
      write('words', isStyled ? '' : lines.map((line) => line.text).join('\n'));
    }
    sheet.spans.forEach((span, i) => (span.style.opacity = findStrength(sheet.lines[i], now)));
  }

  // ----- Songs -----

  function fillSong({ item, lyrics }) {
    draw('cover', find(item, 'Primary', 640));
    // So few of its dots, and softened by the server, that this costs nothing here.
    draw('glow', find(item, 'Primary', 32, '&blur=4'));
    write('songTitle', item.Name);
    write('songArtist', (item.Artists || []).join(', '));
    write('songAlbum', [item.Album, item.ProductionYear].filter(Boolean).join(' · '));
    const verses = at('verses');
    verses.textContent = '';
    lyrics.forEach(({ Text }) => {
      const line = document.createElement('p');
      line.textContent = Text || '\u00a0';
      verses.appendChild(line);
    });
    verse = -2;
  }

  function sing(now) {
    const { lyrics } = title;
    const isTimed = lyrics.some(({ Start }) => Start > 0);
    if (!isTimed) return;
    let found = -1;
    while (found + 1 < lyrics.length && (lyrics[found + 1].Start || 0) / TICKS <= now) found += 1;
    if (found === verse) return;
    verse = found;
    const lines = at('verses').children;
    for (let i = 0; i < lines.length; i += 1) lines[i].className = i === found ? 'now' : i < found ? 'sung' : '';
    // Three verses stay above the one that is sung, and the first in sight is always whole.
    at('verses').style.transform = `translateY(${-lines[Math.max(found - 3, 0)].offsetTop}px)`;
  }

  // ----- Looking for a place -----

  const unit = () => parseFloat(root.style.fontSize);

  function preview(seconds) {
    write('aimTime', length(seconds));
    const { previews } = title;
    // All pictures on one sheet are in memory at once, which the first Chromecasts do not have.
    flag('blind', !previews || isSmall);
    if (!previews || isSmall) return;
    const { Width, Height, TileWidth, TileHeight, Interval, ThumbnailCount } = previews;
    const number = Math.min(ThumbnailCount - 1, Math.floor((seconds * 1000) / Interval));
    const cell = number % (TileWidth * TileHeight);
    const scale = (unit() * 28.4) / Width;
    draw('aimPicture', `/Videos/${title.id}/Trickplay/${Width}/${Math.floor(number / (TileWidth * TileHeight))}.jpg?mediaSourceId=${title.source.Id}`, { isOpen: false });
    Object.assign(at('aimPicture').style, {
      height: `${Height * scale + 4}px`,
      backgroundSize: `${Width * TileWidth * scale}px auto`,
      backgroundPosition: `-${(cell % TileWidth) * Width * scale}px -${Math.floor(cell / TileWidth) * Height * scale}px`,
    });
  }

  function showOffer({ type }, left) {
    if (type === 'Next' && next) {
      draw('offerPicture', find(next.item, 'Primary', 400));
      write('offerLine', t('next_in', { time: length(left) }));
      write('offerTitle', next.item.Name);
    } else if (type && type !== 'Next') {
      write('offerTitle', t(`skip_${type.toLowerCase()}`));
      write('offerLine', t('on_phone'));
    }
    at('offer').classList.toggle('skip', type !== 'Next');
    flag('offer', !!type && (type !== 'Next' || !!next));
  }

  function followBar({ at: seconds, aim, isPaused }) {
    const { end } = title;
    const shown = aim === null ? seconds : aim;
    const share = end ? Math.min(1, shown / end) : 0;
    at('barSignPath').setAttribute('d', signs[isPaused ? 'pause' : 'play']);
    write('barFrom', length(shown));
    write('barTo', end ? `-${length(end - shown)}` : '');
    write('barClock', list([clock(new Date()), end ? t('ends_at', { time: clock(new Date(now() + (end - seconds) * 1000)) }) : '']));
    at('done').style.transform = `scaleX(${share})`;
    at('knob').style.left = `${100 * share}%`;
    if (aim !== null && end) {
      const half = 14.4 * unit();
      const wide = at('track').clientWidth;
      at('aim').style.left = `${Math.max(half, Math.min(wide - half, wide * share))}px`;
      preview(aim);
    }
  }

  const fitCanvas = () => (root.style.fontSize = `${Math.min(window.innerWidth / 1280, window.innerHeight / 720) * 10}px`);
  let corner = 0;
  fitCanvas();
  window.addEventListener('resize', fitCanvas);
  setInterval(() => {
    corner = (corner + 1) % 3;
    at('still').style.transform = `translate(${[0, 40, 90][corner]}rem, ${[0, -30, -12][corner]}rem)`;
    at('hello').style.transform = `translate(${[0, 3, 1][corner]}rem, ${[0, 6, -5][corner]}rem)`;
  }, WANDERS);

  return {
    fit({ hasTouch, hasPicture }) {
      isSmall = !!navigator.deviceMemory && navigator.deviceMemory < 1;
      root.classList.toggle('touch', hasTouch);
      root.classList.toggle('small', isSmall);
      root.classList.toggle('mute', !hasPicture);
    },
    /** Who has come, and how they like it. */
    meet({ name: device, wishes }) {
      name = device;
      is24Hour = wishes.is24Hour === true;
      speak(wishes.language);
    },
    ready() {
      clear();
      write('helloTitle', t('ready', { device: name }));
      write('helloText', t('ready_how'));
      turnTo('ready');
    },
    /** Something is on its way, and nobody knows yet what it looks like. */
    open({ from }) {
      const isSong = !!title && title.isSong;
      clear();
      openedAt = now();
      write('openingWait', from >= 1 ? t('starting_at', { time: length(from) }) : t('starting'));
      ['openingTitle', 'openingLine', 'openingFacts'].forEach((id) => write(id, ''));
      draw('openingBack', null);
      draw('openingLogo', null);
      // From song to song the page stays.
      if (!isSong) turnTo('opening');
    },
    begin(opened, { server: from }) {
      server = from;
      title = opened;
      next = sheet = null;
      const { item, isSong, isEpisode, line } = title;
      const logo = find(item, 'Logo', 600);
      if (isSong) {
        fillSong(title);
        turnTo('song');
      } else {
        draw('openingBack', find(item, 'Backdrop', 1280));
        draw('openingLogo', logo);
        write('openingTitle', isEpisode || !logo ? item.Name : '');
        write('openingLine', isEpisode ? place(item) : '');
        write('openingFacts', list([item.ProductionYear, item.RunTimeTicks && t('minutes', { minutes: Math.round(item.RunTimeTicks / TICKS / 60) }), item.OfficialRating]));
      }
      write('barTitle', item.Name);
      write('barLine', isEpisode ? place(item) : isSong ? line : '');
      write('barFacts', isSong ? '' : list(describeTracks(title)));
    },
    announce(coming) {
      next = coming;
      if (next && title && title.isSong) write('barFacts', t('next_song', { title: next.item.Name }));
    },
    play() {
      if (!title) return;
      turnTo(title.isSong ? 'song' : 'film');
      flag('paused', false);
      linger(LINGERS);
    },
    pause() {
      if (!title) return;
      turnTo(title.isSong ? 'song' : 'film');
      flag('paused', true);
      linger(LINGERS_STILL);
    },
    land: () => linger(LINGERS),
    aim(place) {
      isAiming = place !== null;
      linger(LINGERS);
    },
    fail(kind, from) {
      clear();
      const key = troubles[kind];
      write('troubleTitle', t(key, { device: name, address: from ? from.address : '' }));
      write('troubleText', t(`${key}_how`));
      turnTo('trouble');
    },
    /** Four times a second. */
    follow(state) {
      write('clock', clock(new Date()));
      const page = body.dataset.on;
      if (page === 'opening' && now() - openedAt >= IS_LONG) write('openingWait', t('waiting'));
      if (!title || (page !== 'film' && page !== 'song')) return;
      flag('bar', page === 'song' || isAiming || now() < barUntil);
      flag('aim', isAiming);
      flag('dim', state.isPaused && now() - state.stillSince >= DIMS);
      followBar(state);
      showOffer(state.offer, title.end - state.at);
      if (page === 'song') sing(state.at);
      else speakAt(state.at);
    },
  };
}
