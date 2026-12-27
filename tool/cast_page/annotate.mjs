// Says to GitHub what has failed, which it shows beside the change and to everybody. Its logs are only for who is signed in.
const escape = (text) => text.replace(/%/g, '%25').replace(/\r/g, '%0D').replace(/\n/g, '%0A');
const escapeName = (text) => escape(text).replace(/:/g, '%3A').replace(/,/g, '%2C');
/** Nobody reads more of it there. */
const MOST = 1500;

export default async function* annotate(events) {
  for await (const { type, data } of events) {
    if (type !== 'test:fail' || data.details.type === 'suite') continue;
    const { error } = data.details;
    const { message = error } = error.cause || error;
    yield `::error title=${escapeName(data.name)}::${escape(String(message).slice(0, MOST))}\n`;
  }
}
