CREATE TABLE IF NOT EXISTS cards (
  slot TEXT NOT NULL,
  owner TEXT NOT NULL,
  until INTEGER NOT NULL,
  box TEXT NOT NULL,
  PRIMARY KEY (slot, owner)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS cards_of_a_phone ON cards (owner);
CREATE INDEX IF NOT EXISTS cards_that_end ON cards (until);
