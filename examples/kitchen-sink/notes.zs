// The notes in the Database topic, kept in notes.db in the app's own folder.
// The page reads and changes the same ones with SQL of its own.
@thread(main);

import { AsyncMemo } from "signals";
import console from "zapp/console";
import { Database, DatabaseError, openDatabase } from "zapp/database";

export struct Note {
  id: i64;
  title: String;
  done: boolean;
}

// The next version's step goes at the end; these have run on people's computers.
export function openNotes(): Database throws DatabaseError {
  return try openDatabase("notes", Array<String>(
    "create table notes (id integer primary key, title text not null check (title <> ''), done boolean not null default false)",
    "insert into notes (title) values ('Milk'), ('Call Ada')"
  ));
}

export function allNotes(db: Database): AsyncMemo<Array<Note>> {
  return db.live(move () => try db.query("select id, title, done from notes order by id desc").all<Note>());
}

export function openCount(db: Database): AsyncMemo<i32> {
  return db.live(move () => try db.query("select count(*) from notes where done = ?", false).value<i32>());
}

export function addNote(db: Database, title: String): void throws DatabaseError {
  try db.run("insert into notes (title) values (?)", title);
}

export function toggleNote(db: Database, id: i64): void throws DatabaseError {
  try db.run("update notes set done = not done where id = ?", id);
}

export function deleteNote(db: Database, id: i64): void throws DatabaseError {
  try db.run("delete from notes where id = ?", id);
}

// All three or none: a note needs a title, so `last` as "" undoes the others.
export function addThree(db: Database, last: String): void throws DatabaseError {
  try db.transaction(() => {
    try db.run("insert into notes (title) values (?)", "Bread");
    try db.run("insert into notes (title) values (?)", "Butter");
    try db.run("insert into notes (title) values (?)", copy last);
  });
}

// A query that takes a second or so, as one over a great many rows does.
export async function countSlowly(db: Database): i64 throws DatabaseError {
  return try await db
    .queryInBackground("with recursive n(x) as (select 1 union all select x + 1 from n where x < ?) select count(*) from n where x % 7 = 0", 10000000)
    .value<i64>();
}
