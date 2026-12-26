// What the device plays, in the words of Jellyfin. The device is asked for everything, because there are far too many
// kinds of them for a list. Only what it does not say comes from Google (developers.google.com/cast/docs/media).

const sizes = [[3840, 2160], [1920, 1080], [1280, 720]];
const levels = {
  h264: [[52, '34'], [51, '33'], [50, '32'], [42, '2A'], [41, '29'], [40, '28'], [31, '1F']],
  hevc: [[186, 'L186'], [183, 'L183'], [156, 'L156'], [153, 'L153'], [150, 'L150'], [123, 'L123'], [120, 'L120']],
};
const codecs = {
  h264: { type: 'video/mp4', write: (level) => `avc1.6400${level}`, profiles: 'high|main|baseline|constrained baseline' },
  hevc: { type: 'video/mp4', write: (level) => `hvc1.1.6.${level}.B0`, profiles: 'main' },
  av1: { type: 'video/mp4', write: () => 'av01.0.08M.08' },
  vp9: { type: 'video/mp4', write: () => 'vp09.00.41.08' },
  vp8: { type: 'video/webm', write: () => 'vp8' },
};
const deep = { hevc: (level) => `hvc1.2.4.${level}.B0`, av1: () => 'av01.0.12M.10', vp9: () => 'vp09.02.51.10' };
const sounds = { aac: 'mp4a.40.2', ac3: 'ac-3', eac3: 'ec-3', opus: 'opus', flac: 'flac', mp3: 'mp3' };
/** Google's player makes two channels out of what has more in these. The server does that better. */
const flat = ['aac', 'mp3', 'flac', 'vorbis'];
const files = { mp3: 'mp3', aac: 'm4a,m4b,mp4,aac', flac: 'flac', opus: 'ogg,opus,webm', vorbis: 'ogg,oga', wav: 'wav' };
const types = { mp3: ['audio/mpeg'], aac: ['audio/mp4', 'mp4a.40.2'], flac: ['audio/flac'], opus: ['audio/ogg', 'opus'], vorbis: ['audio/ogg', 'vorbis'], wav: ['audio/wav'] };

const condition = (Property, Condition, Value) => ({ Property, Condition, Value: String(Value), IsRequired: false });
const most = (property, value) => condition(property, 'LessThanEqual', value);

/** Which kinds of high contrast. Dolby Vision without another picture in it needs a device that knows it. */
function findRanges(can, facts, level) {
  if (!can('video/mp4', deep.hevc(level))) return [];
  const isLit = facts.is_hdr_supported === true || can('video/mp4', `${deep.hevc(level)}; eotf=smpte2084`, 3840, 2160);
  if (!isLit) return [];
  const own = facts.is_dv_supported ? ['DOVI', 'DOVIWithEL', 'DOVIWithELHDR10Plus'] : [];
  return ['HDR10', 'HDR10Plus', 'HLG', 'DOVIWithHDR10', 'DOVIWithHDR10Plus', 'DOVIWithHLG'].concat(own);
}

/**
 * [can] asks for a kind of film or sound, as `canDisplayType` does, and [facts] is what the device says of itself.
 * [without] has what did not work before: `file`, `hdr` or `copy`. [areWordsDrawn] leaves subtitles to the server.
 */
export function describe({ can, facts = {}, limit, without = [], areWordsDrawn = false }) {
  const hasPicture = facts.display_supported !== false;
  const heard = Object.keys(files).filter((codec) => can(...types[codec]));
  const inFilms = Object.keys(sounds).filter((codec) => can('audio/mp4', sounds[codec]));
  const seen = [];
  const rules = [
    { Type: 'Audio', Codec: 'flac', Conditions: [most('AudioSampleRate', 96000), most('AudioBitDepth', 24)] },
    // Google's player has the first sound of a file, whatever is asked for.
    { Type: 'VideoAudio', Conditions: [condition('IsSecondaryAudio', 'Equals', 'false')] },
  ].concat(...['Audio', 'VideoAudio'].map((Type) => ({ Type, Codec: flat.join(','), Conditions: [most('AudioChannels', 2)] })));
  let hdr = [];

  for (const codec of hasPicture ? Object.keys(codecs) : []) {
    const { type, write, profiles } = codecs[codec];
    const [level, name] = (levels[codec] || [[]]).find(([, it]) => can(type, write(it))) || [];
    if (!can(type, write(name))) continue;
    const isDeep = !!deep[codec] && can('video/mp4', deep[codec](name));
    const ranges = codec === 'hevc' && !without.includes('hdr') ? findRanges(can, facts, name) : [];
    const [width, height] = sizes.find((size) => can(type, write(name), ...size, 30)) || sizes[2];
    hdr = hdr.concat(ranges);
    seen.push(codec);
    rules.push({
      Type: 'Video',
      Codec: codec,
      Conditions: [
        condition('IsAnamorphic', 'NotEquals', 'true'),
        condition('IsInterlaced', 'NotEquals', 'true'),
        most('Width', width),
        most('Height', height),
        most('VideoBitDepth', isDeep ? 10 : 8),
        condition('VideoRangeType', 'EqualsAny', ['SDR', 'DOVIWithSDR'].concat(ranges).join('|')),
      ].concat(
        level ? most('VideoLevel', level) : [],
        profiles ? condition('VideoProfile', 'EqualsAny', isDeep ? `${profiles}|main 10` : profiles) : [],
      ),
    });
    if (!can(type, write(name), width, height, 60)) {
      rules.push({
        Type: 'Video',
        Codec: codec,
        Conditions: [most('VideoFramerate', 30.5)],
        ApplyConditions: [condition('Width', 'GreaterThanEqual', width > 1280 ? 1281 : 1)],
      });
    }
  }

  const has = (list) => list.join(',');
  const inPieces = { Context: 'Streaming', Protocol: 'hls', Container: 'mp4', MinSegments: 1, BreakOnNonKeyFrames: false };
  const inWebm = seen.filter((codec) => /^vp|av1/.test(codec) && can('video/webm', codecs[codec].write()));
  const direct = heard.map((codec) => ({ Type: 'Audio', Container: files[codec], AudioCodec: codec }));
  // With the first of these the server makes sound with more than two channels, where the device takes that.
  const converted = without.includes('copy') ? ['aac'] : ['ac3', 'eac3', 'aac', 'opus', 'flac'].filter((codec) => inFilms.includes(codec));
  const pictures = without.includes('copy') ? ['h264'] : seen.filter((codec) => codec !== 'vp8');
  if (hasPicture) {
    direct.push({ Type: 'Video', Container: 'mp4,m4v', VideoCodec: has(seen.filter((codec) => codec !== 'vp8')), AudioCodec: has(inFilms) });
    if (inWebm.length) direct.push({ Type: 'Video', Container: 'webm', VideoCodec: has(inWebm), AudioCodec: 'opus,vorbis' });
  }
  return {
    hdr,
    profile: {
      MaxStreamingBitrate: limit,
      MaxStaticBitrate: limit,
      MusicStreamingTranscodingBitrate: 320000,
      DirectPlayProfiles: without.includes('file') ? [] : direct,
      TranscodingProfiles: [Object.assign({ Type: 'Audio', AudioCodec: 'aac', MaxAudioChannels: '2' }, inPieces)].concat(
        hasPicture
          ? Object.assign({ Type: 'Video', VideoCodec: has(pictures), AudioCodec: has(converted), MaxAudioChannels: converted[0] === 'aac' ? '2' : '6' }, inPieces)
          : [],
      ),
      ContainerProfiles: [],
      CodecProfiles: rules,
      SubtitleProfiles: areWordsDrawn ? [] : ['vtt', 'ass', 'ssa'].map((Format) => ({ Format, Method: 'External' })),
    },
  };
}

/**
 * The list of the streams that the server offers of a film, with nothing left in it but those in high contrast. The server
 * always adds one without for older players, and Google's takes that wherever the browser of a TV does not know about its
 * screen. [isUnseen] says that it does not, and then the list keeps quiet about it, or the player would take none at all.
 */
export function keepContrast(list, { isUnseen }) {
  const lines = list.split('\n');
  const isStream = (line) => line.startsWith('#EXT-X-STREAM-INF');
  const isLit = (line) => /VIDEO-RANGE=(PQ|HLG)/.test(line);
  if (!lines.some((line) => isStream(line) && isLit(line))) return list;
  const kept = lines.filter((line, at) => {
    const about = isStream(line) ? line : lines[at - 1] || '';
    return !isStream(about) || isLit(about);
  });
  return (isUnseen ? kept.map((line) => line.replace(/,?VIDEO-RANGE=\w+/, '')) : kept).join('\n');
}
