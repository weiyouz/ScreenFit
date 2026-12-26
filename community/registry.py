"""Local, moderated exchange of ScreenFit display presets. Python 3.9+, standard library only."""
import hashlib
import json
from pathlib import Path
import secrets
import sqlite3
import time
from contextlib import closing

ROOT = Path(__file__).resolve().parents[1]
UI = ROOT / "Sources" / "UUDisplay" / "UI"
CATALOG = json.loads((UI / "catalog.json").read_text(encoding="utf-8"))
PANELS = {item["id"]: item for item in CATALOG["panels"]}
USES = ("fit", "reading", "workspace", "comfort")
VOTES = ("good", "smallText", "largeText", "topBars", "sideBars", "blur", "switchFailed", "restoreFailed")
FIELDS = {"schema", "panel", "orientation", "width", "height", "hiDPI", "margin", "usage"}


def require(valid, reason="invalid"):
    if not valid:
        raise ValueError(reason)


def unpack(data):
    def unique(pairs):
        result = dict(pairs)
        require(len(result) == len(pairs))
        return result

    require(0 < len(data) <= 4096)
    try:
        return json.loads(data.decode("utf-8"), object_pairs_hook=unique)
    except (UnicodeError, RecursionError, ValueError):
        raise ValueError("invalid") from None


def validate(profile):
    require(type(profile) is dict and profile.keys() == FIELDS)
    require(profile["schema"] == "screenfit.community/v1")
    require(profile["usage"] in USES and profile["orientation"] in ("landscape", "portrait"))
    require(isinstance(profile["panel"], str) and profile["panel"] in PANELS)
    require(type(profile["hiDPI"]) is bool)
    w, h, margin = profile["width"], profile["height"], profile["margin"]
    require(all(type(v) is int for v in (w, h, margin)))
    require(320 <= min(w, h) and max(w, h) <= 8192 and margin in (0, 3, 6, 8))
    require(not profile["hiDPI"] or (w % 2 == 0 and h % 2 == 0))
    panel = PANELS[profile["panel"]]
    x, y = panel["w"], panel["h"]
    if profile["orientation"] == "portrait":
        x, y = y, x
    require(abs(h - w * y / x * (1 - margin / 50)) <= 1.01 + y / x)
    return profile


def receipt_digest(value):
    return hashlib.sha256(value.encode("ascii")).hexdigest()


class Registry:
    """Each request has its own connection. Only the local CLI can publish an entry."""
    def __init__(self, path):
        self.path = Path(path).expanduser().resolve()
        require(ROOT / "website" not in self.path.parents, "Database must stay outside website/")
        self.path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        with closing(self.connect()) as db, db:
            db.executescript("""
                CREATE TABLE IF NOT EXISTS entries (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    profile TEXT UNIQUE,
                    parent INTEGER REFERENCES entries(id) ON DELETE CASCADE,
                    vote TEXT,
                    submitted INTEGER NOT NULL,
                    reviewed INTEGER,
                    receipt TEXT NOT NULL UNIQUE,
                    CHECK ((profile IS NOT NULL AND parent IS NULL AND vote IS NULL)
                        OR (profile IS NULL AND parent IS NOT NULL AND vote IS NOT NULL))
                );
                CREATE INDEX IF NOT EXISTS parent_entries ON entries(parent);
                CREATE INDEX IF NOT EXISTS published_entries ON entries(reviewed);
            """)
        self.path.chmod(0o600)

    def connect(self):
        db = sqlite3.connect(self.path, timeout=5)
        db.row_factory = sqlite3.Row
        db.execute("PRAGMA foreign_keys=ON")
        return db

    def submit(self, value):
        require(type(value) is dict and value.keys() == {"profile", "consent"} and value["consent"] is True)
        canonical = json.dumps(validate(value["profile"]), sort_keys=True, separators=(",", ":"))
        receipt = secrets.token_urlsafe(24)
        with closing(self.connect()) as db, db:
            db.execute("BEGIN IMMEDIATE")
            old = db.execute("SELECT id, reviewed FROM entries WHERE profile=?", (canonical,)).fetchone()
            if old:
                return {"state": "duplicate", "id": old["id"] if old["reviewed"] else None}
            db.execute("INSERT INTO entries(profile, submitted, receipt) VALUES (?,?,?)",
                       (canonical, int(time.time()), receipt_digest(receipt)))
        return {"state": "pending", "receipt": receipt}

    def feedback(self, value):
        require(type(value) is dict and value.keys() == {"id", "vote", "consent"} and value["consent"] is True)
        require(type(value["id"]) is int and 0 < value["id"] < 2**53 and value["vote"] in VOTES)
        receipt = secrets.token_urlsafe(24)
        with closing(self.connect()) as db, db:
            db.execute("BEGIN IMMEDIATE")
            published = db.execute("SELECT id FROM entries WHERE profile IS NOT NULL AND reviewed IS NOT NULL AND id=?",
                                   (value["id"],)).fetchone()
            require(published is not None, "missing")
            db.execute("INSERT INTO entries(parent, vote, submitted, receipt) VALUES (?,?,?,?)",
                       (value["id"], value["vote"], int(time.time()), receipt_digest(receipt)))
        return {"state": "pending", "receipt": receipt}

    def withdraw(self, value):
        require(type(value) is dict and value.keys() == {"receipt"})
        code = value["receipt"]
        require(isinstance(code, str) and code.isascii() and len(code) == 32)
        with closing(self.connect()) as db, db:
            result = db.execute("DELETE FROM entries WHERE receipt=?", (receipt_digest(code),))
            require(result.rowcount == 1, "missing")
        return {"state": "withdrawn"}

    def entries(self, pending=False):
        sql = "SELECT id,profile,parent,vote,submitted,reviewed FROM entries"
        if pending:
            sql += " WHERE reviewed IS NULL"
        with closing(self.connect()) as db:
            return [dict(row) for row in db.execute(sql + " ORDER BY id")]

    def moderate(self, item, approve=False):
        with closing(self.connect()) as db, db:
            db.execute("BEGIN IMMEDIATE")
            row = db.execute("SELECT * FROM entries WHERE id=?", (item,)).fetchone()
            require(row is not None, "missing")
            if approve:
                require(row["reviewed"] is None, "already reviewed")
                if row["profile"] is not None:
                    validate(json.loads(row["profile"]))
                else:
                    require(row["vote"] in VOTES)
                db.execute("UPDATE entries SET reviewed=? WHERE id=?", (int(time.time()), item))
            else:
                db.execute("DELETE FROM entries WHERE id=?", (item,))

    def published(self):
        """No raw feedback, withdrawal codes, device names or other identifiers in this response."""
        output = []
        with closing(self.connect()) as db, db:
            db.execute("BEGIN")
            counts = {}
            for row in db.execute("""SELECT parent, vote, COUNT(*) AS n, MAX(reviewed) AS last
                                  FROM entries WHERE reviewed IS NOT NULL AND parent IS NOT NULL
                                  GROUP BY parent, vote"""):
                counts.setdefault(row["parent"], []).append(row)
            for row in db.execute("""SELECT id,profile,reviewed FROM entries
                                    WHERE reviewed IS NOT NULL AND profile IS NOT NULL ORDER BY id"""):
                profile = json.loads(row["profile"])
                try:
                    validate(profile)
                except ValueError:
                    continue  # A spec was retired or corrected since approval.
                stats = counts.get(row["id"], [])
                output.append({"id": row["id"], "profile": profile, "published": row["reviewed"],
                               "votes": {v["vote"]: v["n"] for v in stats if v["vote"] in VOTES},
                               "lastFeedback": max((v["last"] for v in stats), default=None)})
        return output
