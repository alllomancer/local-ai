#!/usr/bin/env python3
"""Local code search for the agent: keyword + meaning (embedding) search over one repository.

    localcode index [path]            build or refresh the index (embeds changed chunks)
    localcode search "question" [-k N] [--path DIR]
    localcode search --status

Local only: the one network address this talks to is Ollama on 127.0.0.1:11434, and the index
is a SQLite file under ~/.local/share/localcode/index/. Nothing is uploaded anywhere.
Without an embedding model the search still works (keyword only); the embedding model adds
"find it by meaning" and is used automatically once `ollama pull nomic-embed-text` is done.
"""
import argparse, hashlib, json, math, os, re, sqlite3, struct, subprocess, sys, time
import urllib.error, urllib.request

OLLAMA = "http://127.0.0.1:11434"          # fixed on purpose: never sends code to another host
def _embed_model():
    if os.environ.get("LOCALCODE_EMBED_MODEL"):
        return os.environ["LOCALCODE_EMBED_MODEL"]
    try:   # written by the installer next to this file
        return open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "embed.model")).read().strip()
    except OSError:
        return "nomic-embed-text"


EMBED_MODEL = _embed_model()
HOME = os.environ.get("LOCALCODE_HOME", os.path.expanduser("~/.local/share/localcode"))
CHUNK_LINES, OVERLAP, MAX_CHARS = 40, 8, 2000
MAX_FILE_BYTES = 200_000
EMBED_BATCH = 16
QUERY_EMBED_BUDGET_S = 15                   # `search` embeds stale chunks for at most this long

# Never index what the agent is not allowed to read (mirrors the read denials in opencode.json).
SECRET_NAME = re.compile(
    r"(^|/)(\.env(\..*)?|\.netrc|\.npmrc|\.pypirc|id_(rsa|dsa|ecdsa|ed25519)(\.pub)?|"
    r"credentials(\.json)?|secrets?(\.\w+)?|.*\.(pem|key|p12|pfx|keystore|jks|tfstate)|.*\.tfvars)$", re.I)
SKIP_DIRS = {".git", "node_modules", ".venv", "venv", "__pycache__", "dist", "build", "target",
             ".next", ".terraform", ".gradle", ".idea", "vendor", ".cache"}
SKIP_EXT = {".png", ".jpg", ".jpeg", ".gif", ".ico", ".pdf", ".zip", ".gz", ".tar", ".jar", ".class",
            ".so", ".dylib", ".o", ".a", ".bin", ".lock", ".min.js", ".map", ".woff", ".woff2",
            ".ttf", ".mp4", ".mov", ".sqlite", ".db", ".pyc"}


def die(msg):
    print("localcode search: " + msg, file=sys.stderr)
    sys.exit(1)


def repo_root(start):
    try:
        out = subprocess.run(["git", "-C", start, "rev-parse", "--show-toplevel"],
                             capture_output=True, text=True, check=True).stdout.strip()
        return out or start
    except Exception:
        return os.path.abspath(start)


def list_files(root):
    """Tracked + untracked-but-not-ignored files (so .gitignore is respected); walk if not a git repo."""
    files = []
    try:
        out = subprocess.run(["git", "-C", root, "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                             capture_output=True, check=True).stdout.decode("utf-8", "replace")
        files = [f for f in out.split("\0") if f]
    except Exception:
        for d, dirs, names in os.walk(root):
            dirs[:] = [x for x in dirs if x not in SKIP_DIRS and not x.startswith(".git")]
            files += [os.path.relpath(os.path.join(d, n), root) for n in names]
    keep = []
    for f in files:
        parts = f.split("/")
        if any(p in SKIP_DIRS for p in parts[:-1]) or SECRET_NAME.search(f):
            continue
        if os.path.splitext(f)[1].lower() in SKIP_EXT or f.endswith(".min.js"):
            continue
        keep.append(f)
    return sorted(keep)


def read_text(path):
    try:
        if os.path.getsize(path) > MAX_FILE_BYTES:
            return None
        with open(path, "rb") as fh:
            raw = fh.read()
    except OSError:
        return None
    if b"\0" in raw[:4096]:
        return None                          # binary
    return raw.decode("utf-8", "replace")


def chunks_of(text):
    lines = text.splitlines()
    step = CHUNK_LINES - OVERLAP
    for start in range(0, max(len(lines), 1), step):
        block = lines[start:start + CHUNK_LINES]
        body = "\n".join(block)[:MAX_CHARS]
        if body.strip():
            yield start + 1, start + len(block), body
        if start + CHUNK_LINES >= len(lines):
            break


STOP = set("the a an and or of to in is are was be do does did how what where which who why when it its this that "
           "for on with as by at from into i we you my our can use used using get set".split())


def tokens(s):
    """Words plus the pieces of camelCase / snake_case names, lowercased."""
    out = []
    for w in re.findall(r"[A-Za-z_][A-Za-z0-9_]{1,}", s):
        low = w.lower()
        if low in STOP:
            continue
        out.append(low)
        parts = re.findall(r"[A-Z]?[a-z]+|[A-Z]+(?![a-z])|\d+", w)
        if len(parts) > 1:
            out += [p.lower() for p in parts if len(p) > 1]
    return out


# ---------------------------------------------------------------- embeddings (Ollama, localhost)
def embed(texts, prefix):
    body = json.dumps({"model": EMBED_MODEL, "input": [prefix + t for t in texts], "keep_alive": "5m"}).encode()
    req = urllib.request.Request(OLLAMA + "/api/embed", body, {"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return json.load(r)["embeddings"]


def embed_available():
    try:
        embed(["ping"], "search_query: ")
        return True
    except (urllib.error.URLError, OSError, KeyError, ValueError):
        return False


def pack(v):
    n = math.sqrt(sum(x * x for x in v)) or 1.0
    return struct.pack(f"{len(v)}f", *[x / n for x in v])


def unpack(b):
    return struct.unpack(f"{len(b) // 4}f", b)


# ---------------------------------------------------------------- index
def open_db(root):
    d = os.path.join(HOME, "index")
    os.makedirs(d, exist_ok=True)
    name = hashlib.sha256(root.encode()).hexdigest()[:16]
    db = sqlite3.connect(os.path.join(d, name + ".sqlite"))
    db.executescript("""
      CREATE TABLE IF NOT EXISTS meta(k TEXT PRIMARY KEY, v TEXT);
      CREATE TABLE IF NOT EXISTS files(path TEXT PRIMARY KEY, sig TEXT);
      CREATE TABLE IF NOT EXISTS chunks(id INTEGER PRIMARY KEY, path TEXT, l1 INT, l2 INT, text TEXT, vec BLOB);
      CREATE INDEX IF NOT EXISTS chunks_path ON chunks(path);
    """)
    db.execute("INSERT OR REPLACE INTO meta VALUES('root', ?)", (root,))
    # A different embedding model gives incompatible vectors: drop them, keep the text.
    row = db.execute("SELECT v FROM meta WHERE k='embed_model'").fetchone()
    if row and row[0] != EMBED_MODEL:
        db.execute("UPDATE chunks SET vec=NULL")
    db.execute("INSERT OR REPLACE INTO meta VALUES('embed_model', ?)", (EMBED_MODEL,))
    db.commit()
    return db


def refresh_text(db, root):
    """Re-chunk files that changed (by size+mtime), drop deleted ones. Fast; no embedding here."""
    seen, changed = set(), 0
    for rel in list_files(root):
        full = os.path.join(root, rel)
        try:
            st = os.stat(full)
        except OSError:
            continue
        sig = f"{st.st_size}:{int(st.st_mtime)}"
        seen.add(rel)
        old = db.execute("SELECT sig FROM files WHERE path=?", (rel,)).fetchone()
        if old and old[0] == sig:
            continue
        text = read_text(full)
        db.execute("DELETE FROM chunks WHERE path=?", (rel,))
        if text is not None:
            db.executemany("INSERT INTO chunks(path,l1,l2,text) VALUES(?,?,?,?)",
                           [(rel, a, b, t) for a, b, t in chunks_of(text)])
        db.execute("INSERT OR REPLACE INTO files VALUES(?,?)", (rel, sig))
        changed += 1
    for (rel,) in db.execute("SELECT path FROM files").fetchall():
        if rel not in seen:
            db.execute("DELETE FROM chunks WHERE path=?", (rel,))
            db.execute("DELETE FROM files WHERE path=?", (rel,))
            changed += 1
    db.commit()
    return changed


def fill_vectors(db, budget_s=None):
    """Embed chunks that have no vector yet. Returns (done, remaining) or None if no embedding model."""
    todo = db.execute("SELECT id, path, text FROM chunks WHERE vec IS NULL ORDER BY id").fetchall()
    if not todo:
        return 0, 0
    if not embed_available():
        return None
    t0, done = time.time(), 0
    for i in range(0, len(todo), EMBED_BATCH):
        if budget_s is not None and time.time() - t0 > budget_s:
            break
        batch = todo[i:i + EMBED_BATCH]
        try:
            vecs = embed([f"{p}\n{t}" for _, p, t in batch], "search_document: ")
        except (urllib.error.URLError, OSError, KeyError, ValueError) as e:
            print(f"localcode search: embedding stopped ({e})", file=sys.stderr)
            break
        db.executemany("UPDATE chunks SET vec=? WHERE id=?", [(pack(v), c[0]) for v, c in zip(vecs, batch)])
        db.commit()
        done += len(batch)
        if budget_s is None:
            print(f"  embedded {done}/{len(todo)}", file=sys.stderr)
    return done, len(todo) - done


# ---------------------------------------------------------------- search
def lexical_rank(db, query):
    q = set(tokens(query))
    if not q:
        return []
    rows = db.execute("SELECT id, path, text FROM chunks").fetchall()
    n = len(rows) or 1
    df = {}
    docs = []
    for cid, path, text in rows:
        toks = tokens(path + " " + text)
        docs.append((cid, toks))
        for t in set(toks) & q:
            df[t] = df.get(t, 0) + 1
    scored = []
    for cid, toks in docs:
        if not toks:
            continue
        tf = {}
        for t in toks:
            if t in q:
                tf[t] = tf.get(t, 0) + 1
        s = sum((1 + math.log(c)) * math.log(1 + n / df[t]) for t, c in tf.items())
        if s > 0:
            scored.append((s / math.sqrt(len(toks)), cid))
    scored.sort(reverse=True)
    return [cid for _, cid in scored]


def vector_rank(db, query):
    try:
        qv = unpack(pack(embed([query], "search_query: ")[0]))
    except (urllib.error.URLError, OSError, KeyError, ValueError):
        return []
    scored = []
    for cid, blob in db.execute("SELECT id, vec FROM chunks WHERE vec IS NOT NULL"):
        v = unpack(blob)
        scored.append((sum(a * b for a, b in zip(qv, v)), cid))
    scored.sort(reverse=True)
    return [cid for _, cid in scored]


def fuse(*rankings, k=60):
    """Reciprocal rank fusion: a chunk near the top of either list floats up."""
    score = {}
    for ranking in rankings:
        for pos, cid in enumerate(ranking[:100]):
            score[cid] = score.get(cid, 0.0) + 1.0 / (k + pos + 1)
    return sorted(score, key=score.get, reverse=True)


def best_window(text, query, size):
    """The `size` consecutive lines of the chunk that contain the most query words."""
    lines = text.splitlines()
    if len(lines) <= size:
        return 0, lines
    q = set(tokens(query))
    hits = [len(q & set(tokens(ln))) for ln in lines]
    best, at = -1, 0
    for i in range(len(lines) - size + 1):
        h = sum(hits[i:i + size])
        if h > best:
            best, at = h, i
    return at, lines[at:at + size]


def cmd_index(args):
    root = repo_root(args.path)
    db = open_db(root)
    changed = refresh_text(db, root)
    total = db.execute("SELECT COUNT(*) FROM chunks").fetchone()[0]
    print(f"{root}: {total} chunks ({changed} files changed)")
    res = fill_vectors(db)
    if res is None:
        print(f"Embedding model '{EMBED_MODEL}' is not available; keyword search only. "
              f"Run: ollama pull {EMBED_MODEL}")
    else:
        print(f"Embedded {res[0]} new chunks with {EMBED_MODEL}.")


def cmd_search(args):
    root = repo_root(args.path)
    db = open_db(root)
    refresh_text(db, root)
    res = fill_vectors(db, QUERY_EMBED_BUDGET_S)
    total = db.execute("SELECT COUNT(*) FROM chunks").fetchone()[0]
    withvec = db.execute("SELECT COUNT(*) FROM chunks WHERE vec IS NOT NULL").fetchone()[0]
    if args.status:
        print(f"{root}\n  chunks: {total}, with embeddings: {withvec}, model: {EMBED_MODEL}"
              f"{'' if res is not None else ' (not installed)'}")
        return
    if not args.query:
        die("give a question, e.g.  localcode search \"where are permissions checked\"")
    q = " ".join(args.query)
    ranking = fuse(lexical_rank(db, q), vector_rank(db, q)) if withvec else lexical_rank(db, q)
    if not ranking:
        print("No matches.")
        return
    mode = "keyword + meaning" if withvec else "keyword only (run `localcode index` after `ollama pull %s`)" % EMBED_MODEL
    print(f"# {min(args.k, len(ranking))} best matches for: {q}   [{mode}]")
    seen = 0
    for cid in ranking:
        path, l1, l2, text = db.execute("SELECT path,l1,l2,text FROM chunks WHERE id=?", (cid,)).fetchone()
        a, shown = best_window(text, q, args.lines)
        print(f"\n## {path}:{l1 + a}-{l1 + a + len(shown) - 1}")
        print("\n".join(shown))
        seen += 1
        if seen >= args.k:
            break


def main():
    ap = argparse.ArgumentParser(prog="localcode search", description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd")
    ix = sub.add_parser("index")
    ix.add_argument("path", nargs="?", default=".")
    sr = sub.add_parser("search")
    sr.add_argument("query", nargs="*")
    sr.add_argument("-k", type=int, default=6)
    sr.add_argument("--lines", type=int, default=14, help="max lines shown per match")
    sr.add_argument("--path", default=".")
    sr.add_argument("--status", action="store_true")
    args = ap.parse_args()
    if args.cmd == "index":
        cmd_index(args)
    elif args.cmd == "search":
        cmd_search(args)
    else:
        ap.print_help()


if __name__ == "__main__":
    main()
