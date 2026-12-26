// Every sentence that somebody reads on the TV. A language that is not here gets the English one.
const languages = {
  en: {
    cannot_play: '{device} couldn’t play it',
    cannot_play_how: 'Try another version of it in Everyfin, or watch it on your phone.',
    ends_at: 'Ends at {time}',
    minutes: '{minutes} min',
    next_in: 'Up next in {time}',
    next_song: 'Next: {title}',
    not_allowed: 'You may not play this',
    not_allowed_how: 'Whoever runs your server can change that.',
    on_phone: 'On your phone',
    ready: '{device} is ready',
    ready_how: 'Choose something in Everyfin on your phone or computer.',
    season_episode: 'S{season} E{episode}',
    server_away: '{device} can’t reach your server at {address}',
    server_away_how: 'It starts by itself once the server is back. You can also watch it on your phone.',
    signed_out: '{device} isn’t signed in any more',
    signed_out_how: 'Choose it again in Everyfin on your phone or computer.',
    skip_commercial: 'Skip adverts',
    skip_intro: 'Skip intro',
    skip_outro: 'Skip credits',
    skip_preview: 'Skip preview',
    skip_recap: 'Skip recap',
    starting: 'Starting',
    starting_at: 'Starting at {time}',
    this_tv: 'This TV',
    waiting: 'Your server is still getting it ready',
  },
};

let spoken = languages.en;

/** The app says which language it has, such as `pt-BR`. */
export function speak(language) {
  spoken = Object.assign({}, languages.en, languages[String(language || 'en').split('-')[0]]);
}

export const t = (key, facts = {}) => spoken[key].replace(/\{(\w+)\}/g, (_, name) => facts[name]);
