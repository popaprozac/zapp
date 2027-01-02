// Bytes as base64 text, which Z's standard library doesn't have yet.

const LETTERS: String = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
const PAD: u8 = 61;      // =
const NO_LETTER: u32 = 64;

internal function base64(in data: Array<u8>): String {
  const letters = copy LETTERS;
  let text = Array<u8>.withCapacity((data.length + 2) / 3 * 4);
  let at: usize = 0;
  while (at < data.length) {
    const left = data.length - at;
    const second: u32 = left > 1 ? u32(data[at + 1]) : 0;
    const third: u32 = left > 2 ? u32(data[at + 2]) : 0;
    const all = u32(data[at]) << 16 | second << 8 | third;
    text.push(letters.byteAt(usize(all >> 18)));
    text.push(letters.byteAt(usize(all >> 12 & 63)));
    text.push(left > 1 ? letters.byteAt(usize(all >> 6 & 63)) : PAD);
    text.push(left > 2 ? letters.byteAt(usize(all & 63)) : PAD);
    at = at + 3;
  }
  match (attempt String.fromBytes(text)) {
    success(whole) => return whole;
    failure(error) => return "";   // never: they're all letters
  }
}

// Up to the first byte that isn't base64, as the padding at the end.
internal function fromBase64(in text: String): Array<u8> {
  let data = Array<u8>.withCapacity(text.byteLength / 4 * 3);
  let held: u32 = 0;
  let bits: u32 = 0;
  let at: usize = 0;
  while (at < text.byteLength) {
    const value = valueOf(text.byteAt(at));
    if (value == NO_LETTER) return data;
    held = (held << 6 | value) & 16383;   // the 14 bits that may not be out yet
    bits = bits + 6;
    if (bits >= 8) {
      bits = bits - 8;
      data.push(u8(held >> bits & 255));
    }
    at = at + 1;
  }
  return data;
}

function valueOf(letter: u8): u32 {
  if (letter >= 65 && letter <= 90) return u32(letter) - 65;    // A to Z
  if (letter >= 97 && letter <= 122) return u32(letter) - 71;   // a to z
  if (letter >= 48 && letter <= 57) return u32(letter) + 4;     // 0 to 9
  if (letter == 43) return 62;                                  // +
  if (letter == 47) return 63;                                  // /
  return NO_LETTER;
}
