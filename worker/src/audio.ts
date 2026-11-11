// Long recordings are cut into pieces before transcription: speech models slow down and time out on long audio,
// and one failed piece should not lose the rest. Only 16-bit PCM WAV is cut (what the Maatu apps send);
// any other format is passed through whole.

const SPLIT_ABOVE_SECONDS = 90;
const PIECE_SECONDS = 60;
// Each cut moves to the quietest moment within this many seconds of the target, to avoid cutting a word.
const SEARCH_SECONDS = 2;

export function splitWav(audio: ArrayBuffer): ArrayBuffer[] {
  const view = new DataView(audio);
  const tag = (offset: number) => String.fromCharCode(view.getUint8(offset), view.getUint8(offset + 1), view.getUint8(offset + 2), view.getUint8(offset + 3));
  if (audio.byteLength < 44 || tag(0) !== "RIFF" || tag(8) !== "WAVE") return [audio];

  // Walk the chunks: "fmt " describes the samples, "data" holds them.
  let offset = 12;
  let format: { channels: number; rate: number; bits: number } | undefined;
  let data: { start: number; length: number } | undefined;
  while (offset + 8 <= audio.byteLength && !data) {
    const size = view.getUint32(offset + 4, true);
    if (tag(offset) === "fmt ") {
      if (view.getUint16(offset + 8, true) !== 1) return [audio]; // not plain PCM
      format = { channels: view.getUint16(offset + 10, true), rate: view.getUint32(offset + 12, true), bits: view.getUint16(offset + 22, true) };
    } else if (tag(offset) === "data") {
      data = { start: offset + 8, length: Math.min(size, audio.byteLength - offset - 8) };
    }
    offset += 8 + size + (size % 2);
  }
  if (!format || !data || format.bits !== 16 || !format.rate || !format.channels) return [audio];

  const frameBytes = format.channels * 2;
  const frames = Math.floor(data.length / frameBytes);
  if (frames / format.rate <= SPLIT_ABOVE_SECONDS) return [audio];

  const energy = (frame: number, count: number) => {
    let sum = 0;
    for (let i = 0; i < count; i++) sum += Math.abs(view.getInt16(data.start + (frame + i) * frameBytes, true));
    return sum;
  };
  const window = Math.floor(format.rate / 10);
  const cuts = [0];
  for (let target = PIECE_SECONDS * format.rate; target < frames - 5 * format.rate; target += PIECE_SECONDS * format.rate) {
    let best = target;
    let quietest = Infinity;
    for (let frame = target - SEARCH_SECONDS * format.rate; frame <= target + SEARCH_SECONDS * format.rate; frame += window) {
      if (frame + window > frames) break;
      const level = energy(frame, window);
      if (level < quietest) [quietest, best] = [level, frame];
    }
    cuts.push(best);
  }
  cuts.push(frames);

  return cuts.slice(1).map((end, i) => {
    const bytes = (end - cuts[i]) * frameBytes;
    const piece = new ArrayBuffer(44 + bytes);
    const out = new DataView(piece);
    const put = (at: number, text: string) => [...text].forEach((c, j) => out.setUint8(at + j, c.charCodeAt(0)));
    put(0, "RIFF"); out.setUint32(4, 36 + bytes, true); put(8, "WAVEfmt ");
    out.setUint32(16, 16, true); out.setUint16(20, 1, true); out.setUint16(22, format.channels, true);
    out.setUint32(24, format.rate, true); out.setUint32(28, format.rate * frameBytes, true);
    out.setUint16(32, frameBytes, true); out.setUint16(34, 16, true);
    put(36, "data"); out.setUint32(40, bytes, true);
    new Uint8Array(piece, 44).set(new Uint8Array(audio, data.start + cuts[i] * frameBytes, bytes));
    return piece;
  });
}
