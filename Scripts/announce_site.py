#!/usr/bin/env python3
"""Tells the search engines of IndexNow which pages of the site changed, once the site serves them.

    python3 Scripts/announce_site.py <before> <after>            the pages that differ between the two commits
    python3 Scripts/announce_site.py --dry-run <before> <after>  only says what would be sent

A page is an address of docs/sitemap.xml. One whose file changed is announced when the site answers with that very
file, and one that left the sitemap when the site answers that it is gone. The key that proves the site is ours is
the text file in docs/ named after what it holds. With no commit to start from, every page is announced.
"""
import json
import pathlib
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request

REPOSITORY = pathlib.Path(__file__).resolve().parent.parent
ENDPOINT = "https://api.indexnow.org/indexnow"
# What IndexNow takes as a key: 8 to 128 letters, digits and dashes.
KEY = re.compile(r"[A-Za-z0-9-]{8,128}")
# How long the site is given to serve a push, and how often it is asked, in seconds.
WAITS, EVERY = 900, 15


def git(*arguments):
    """What a git command prints, or None when it fails."""
    done = subprocess.run(["git", "-C", str(REPOSITORY), *arguments], capture_output=True)
    return done.stdout if done.returncode == 0 else None


def kept(commit, path):
    """A file of docs/ as a commit holds it, or None."""
    return git("show", f"{commit}:docs/{path}")


def pages(commit, host):
    """The addresses in the sitemap of a commit, each with the file the site answers it with."""
    start, found = f"https://{host}/", {}
    for address in re.findall(r"<loc>([^<]+)</loc>", (kept(commit, "sitemap.xml") or b"").decode()):
        if address.startswith(start):
            path = address[len(start):]
            found[address] = path + "index.html" if path == "" or path.endswith("/") else path
    return found


def answer(address):
    """The status the site answers with and its bytes; 0 when it cannot be reached."""
    try:
        with urllib.request.urlopen(address, timeout=20) as reply:
            return reply.status, reply.read()
    except urllib.error.HTTPError as error:
        return error.code, b""
    except OSError:
        return 0, b""


def main():
    arguments = [argument for argument in sys.argv[1:] if argument != "--dry-run"]
    if len(arguments) != 2:
        raise SystemExit(__doc__)
    before, after = arguments
    host = (kept(after, "CNAME") or b"").decode().strip()
    names = (git("ls-tree", "--name-only", f"{after}:docs") or b"").decode().splitlines()
    keys = [name[:-4] for name in names if name.endswith(".txt") and KEY.fullmatch(name[:-4])
            and kept(after, name) == name[:-4].encode()]
    if not host or len(keys) != 1:
        raise SystemExit(f"docs/ of {after} names the host {host!r} and holds {len(keys)} keys of IndexNow, not one")
    key = keys[0]
    proof = f"https://{host}/{key}.txt"

    now = pages(after, host)
    if before and git("cat-file", "-e", f"{before}^{{commit}}") is not None:
        changed = set(git("diff", "--name-only", before, after, "--", "docs").decode().splitlines())
        wanted = {address: kept(after, path) for address, path in now.items() if f"docs/{path}" in changed}
        wanted.update({address: None for address in pages(before, host) if address not in now})
    else:
        wanted = {address: kept(after, path) for address, path in now.items()}
    missing = [address for address in wanted if address in now and wanted[address] is None]
    if missing:
        raise SystemExit("The sitemap names pages docs/ does not hold:\n" + "\n".join(missing))
    if not wanted:
        print("No page of the site changed.")
        return
    said = {"host": host, "key": key, "keyLocation": proof, "urlList": list(wanted)}
    if "--dry-run" in sys.argv:
        print(json.dumps(said, indent=2))
        return

    # A page is announced once it is the one a search engine would read: the site may still be serving the push.
    waiting, until = {proof: key.encode(), **wanted}, time.monotonic() + WAITS
    while True:
        for address, file in list(waiting.items()):
            status, body = answer(address)
            if status in (404, 410) if file is None else status == 200 and body == file:
                del waiting[address]
        if not waiting:
            break
        if time.monotonic() > until:
            raise SystemExit("The site does not serve these yet:\n" + "\n".join(waiting))
        time.sleep(EVERY)

    request = urllib.request.Request(ENDPOINT, json.dumps(said).encode(),
                                     {"Content-Type": "application/json; charset=utf-8"})
    try:
        with urllib.request.urlopen(request, timeout=30) as reply:
            status = reply.status
    except urllib.error.HTTPError as error:
        wait = error.headers.get("Retry-After")
        raise SystemExit(f"IndexNow answered {error.code}{f', retry after {wait}' if wait else ''}: "
                         + error.read().decode(errors="replace")[:300]) from None
    # 202 is IndexNow still checking the key file.
    print(f"IndexNow answered {status} for:\n" + "\n".join(wanted))


if __name__ == "__main__":
    main()
