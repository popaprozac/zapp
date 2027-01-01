// An open file's text. The page sends only what the user changed, and the bytes
// have a gap where the last change was, so the next one near it moves almost
// nothing, however long the file is.

// One change. Places are as CodeMirror counts them: in UTF-16 units, with a
// line break as one, also where the file has \r\n for it.
export struct Change {
  start: i32;
  end: i32;
  insert: String;
}

export struct Document {
  bytes: Array<u8>;   // UTF-8 as in the file, but for the gap
  gapStart: usize;
  gapEnd: usize;
  place: usize;       // where the gap is, as CodeMirror counts
  length: usize;      // of the text, counted the same way
  returns: boolean;   // its lines end with \r\n, as on Windows

  static function open(in file: Array<u8>): Document {
    const returns = endsWithReturns(file);
    return Document({ bytes: copy file, gapStart: 0, gapEnd: 0, place: 0, length: unitsIn(file, returns), returns: returns });
  }

  // Makes all the changes, or none and says false when one's place isn't in
  // the text. They're in order, with places in the text before any of them.
  function change(inout this, in changes: Array<Change>): boolean {
    let last: i32 = 0;
    for (const each of changes) {
      if (each.start < last || each.end < each.start || usize(each.end) > this.length) return false;
      if (!this.goTo(usize(each.start)) || !this.reaches(usize(each.end - each.start))) return false;
      last = each.end;
    }
    // The last first, so the places of the others stay right.
    let index = changes.length;
    while (index > 0) {
      index = index - 1;
      const start = usize(changes[index].start);
      const gone = usize(changes[index].end) - start;
      const there = this.goTo(start);
      this.gapEnd = this.gapEnd + (this.ahead(gone) ?? 0);
      this.length = this.length - gone;
      this.insert(changes[index].insert);
    }
    return true;
  }

  // The text as it goes in the file.
  function contents(): Array<u8> {
    let all = Array<u8>.withCapacity(this.size());
    all.append(this.bytes.slice(0, this.gapStart));
    all.append(this.bytes.slice(this.gapEnd, this.bytes.length));
    return all;
  }

  function size(): usize {
    return this.bytes.length - (this.gapEnd - this.gapStart);
  }

  function matches(in file: Array<u8>): boolean {
    if (file.length != this.size()) return false;
    const gap = this.gapEnd - this.gapStart;
    let at = file.length;
    // From the end, where a file being written differs first.
    while (at > 0) {
      at = at - 1;
      if (file[at] != this.bytes[at < this.gapStart ? at : at + gap]) return false;
    }
    return true;
  }

  // The text for the page, whose line breaks are all \n.
  function text(): String {
    const all = this.contents();
    let kept = Array<u8>.withCapacity(all.length);
    let index: usize = 0;
    while (index < all.length) {
      const dropped = this.returns && all[index] == carriage && index + 1 < all.length && all[index + 1] == newline;
      if (!dropped) kept.push(all[index]);
      index = index + 1;
    }
    match (attempt String.fromBytes(kept)) {
      success(text) => return text;
      failure(_) => return "";   // it's UTF-8 from the start, and changes keep it so
    }
  }

  // The one change that makes this text into another, so the page keeps its
  // cursor and its scrolling when another program has written the file.
  function changeTo(in other: Document): Change {
    const now = this.text();
    const next = other.text();
    const shorter = now.byteLength < next.byteLength ? now.byteLength : next.byteLength;
    let same: usize = 0;
    while (same < shorter && now.byteAt(same) == next.byteAt(same)) {
      same = same + 1;
    }
    while (splits(now, same) || splits(next, same)) {
      same = same - 1;
    }
    let after: usize = 0;
    while (after < shorter - same && now.byteAt(now.byteLength - after - 1) == next.byteAt(next.byteLength - after - 1)) {
      after = after + 1;
    }
    while (splits(now, now.byteLength - after) || splits(next, next.byteLength - after)) {
      after = after - 1;
    }
    const start = units(now, 0, same);
    const gone = units(now, same, now.byteLength - after);
    return Change({ start: i32(start), end: i32(start + gone), insert: next.copyBytes(same, next.byteLength - after) });
  }

  private function goTo(inout this, place: usize): boolean {
    if (place >= this.place) {
      match (this.ahead(place - this.place)) {
        some(moved) => {
          this.bytes.copyWithin(this.gapStart, this.gapEnd, this.gapEnd + moved);
          this.gapStart = this.gapStart + moved;
          this.gapEnd = this.gapEnd + moved;
        }
        none => return false;
      }
    } else {
      match (this.behind(this.place - place)) {
        some(moved) => {
          this.bytes.copyWithin(this.gapEnd - moved, this.gapStart - moved, this.gapStart);
          this.gapStart = this.gapStart - moved;
          this.gapEnd = this.gapEnd - moved;
        }
        none => return false;
      }
    }
    this.place = place;
    return true;
  }

  private function reaches(units: usize): boolean {
    match (this.ahead(units)) {
      some(_) => return true;
      none => return false;
    }
  }

  // The bytes that hold the next `units` after the gap, or none when that ends
  // inside a character.
  private function ahead(units: usize): Option<usize> {
    let at = this.gapEnd;
    let left = units;
    while (left > 0) {
      if (at >= this.bytes.length) return Option<usize>.none;
      const byte = this.bytes[at];
      if (byte >= 240) {
        if (left == 1) return Option<usize>.none;   // half of a surrogate pair
        left = left - 1;
      }
      const pair = this.returns && byte == carriage && at + 1 < this.bytes.length && this.bytes[at + 1] == newline;
      at = at + (pair ? usize(2) : width(byte));
      left = left - 1;
    }
    return Option.some(at - this.gapEnd);
  }

  // The same for the `units` before the gap.
  private function behind(units: usize): Option<usize> {
    let at = this.gapStart;
    let left = units;
    while (left > 0) {
      if (at == 0) return Option<usize>.none;
      at = at - 1;
      while (at > 0 && follows(this.bytes[at])) {
        at = at - 1;
      }
      const byte = this.bytes[at];
      if (byte >= 240) {
        if (left == 1) return Option<usize>.none;
        left = left - 1;
      }
      if (this.returns && byte == newline && at > 0 && this.bytes[at - 1] == carriage) at = at - 1;
      left = left - 1;
    }
    return Option.some(this.gapStart - at);
  }

  private function insert(inout this, in text: String): void {
    let room = text.byteLength;
    if (this.returns) room = room * 2;   // each byte may be a line break
    if (this.gapEnd - this.gapStart < room) {
      const length = this.bytes.length;
      const more = room + length / 8 + 256;
      this.bytes.appendRepeated(0, more);
      this.bytes.copyWithin(this.gapEnd + more, this.gapEnd, length);
      this.gapEnd = this.gapEnd + more;
    }
    let units: usize = 0;
    let index: usize = 0;
    while (index < text.byteLength) {
      const byte = text.byteAt(index);
      if (this.returns && byte == newline) this.put(carriage);
      this.put(byte);
      if (!follows(byte)) units = units + (byte >= 240 ? 2 : 1);
      index = index + 1;
    }
    this.place = this.place + units;
    this.length = this.length + units;
  }

  private function put(inout this, byte: u8): void {
    this.bytes[this.gapStart] = byte;
    this.gapStart = this.gapStart + 1;
  }
}

const newline: u8 = 10;
const carriage: u8 = 13;

// Whether a place is inside a character.
function splits(in text: String, at: usize): boolean {
  return at < text.byteLength && follows(text.byteAt(at));
}

// A byte inside a character, after its first.
export function follows(byte: u8): boolean {
  return byte >= 128 && byte < 192;
}

function width(first: u8): usize {
  return first < 128 ? 1 : first < 224 ? 2 : first < 240 ? 3 : 4;
}

// Whether a byte begins what CodeMirror counts: a character or a line break.
function starts(byte: u8, before: u8, returns: boolean): boolean {
  return !follows(byte) && !(returns && byte == newline && before == carriage);
}

export function unitsIn(text: Slice<u8>, returns: boolean): usize {
  let units: usize = 0;
  let before: u8 = 0;
  for (const byte of text) {
    if (starts(byte, before, returns)) units = units + (byte >= 240 ? 2 : 1);
    before = byte;
  }
  return units;
}

function units(in text: String, start: usize, end: usize): usize {
  let all: usize = 0;
  let index = start;
  while (index < end) {
    const byte = text.byteAt(index);
    if (!follows(byte)) all = all + (byte >= 240 ? 2 : 1);
    index = index + 1;
  }
  return all;
}

// Only when every line does: a file with both kinds keeps each as it is, and
// its \r are characters like any other.
function endsWithReturns(text: Slice<u8>): boolean {
  let found = false;
  let before: u8 = 0;
  for (const byte of text) {
    if ((byte == newline) != (before == carriage)) return false;
    if (byte == newline) found = true;
    before = byte;
  }
  return found && before != carriage;
}
