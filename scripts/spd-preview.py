"""SPD preview only. Never remove unrelated files from the server."""
import json
import os
import secrets
import ssl
import sys
from ftplib import FTP_TLS, error_perm
from html.parser import HTMLParser
from http.client import HTTPSConnection
from io import BytesIO
from pathlib import Path

DOMAIN = "spdhesel.josuarahn.com"
ROOT = Path("dist")


class Robots(HTMLParser):
    def __init__(self):
        super().__init__()
        self.tags = []

    def handle_starttag(self, tag, attrs):
        values = dict(attrs)
        if tag == "meta" and values.get("name", "").lower() in ("robots", "googlebot", "bingbot"):
            self.tags.append((values["name"], values.get("content")))


def verify():
    files = []
    for path in ROOT.rglob("*"):
        if path.is_symlink() or any(c in str(path) for c in "\r\n"):
            raise SystemExit("Unsafe build path")
        if path.is_file():
            files.append(path)
    pages = [p for p in files if p.suffix == ".html"]
    routes = json.loads(Path("content/routes.json").read_text())
    if ROOT / "index.html" not in pages or len(pages) != len(routes):
        raise SystemExit("Missing pages")
    for page in pages:
        parser = Robots()
        parser.feed(page.read_text())
        if parser.tags != [("robots", "noindex, nofollow")]:
            raise SystemExit(f"Invalid robots directives in {page}")
    print(f"Verified {len(pages)} pages, {len(files)} files")
    return sorted(files, key=lambda p: (p.suffix == ".html", p == ROOT / "index.html"))


def get(host, path):
    conn = HTTPSConnection(host, timeout=20)
    try:
        conn.request("GET", "/" + path, headers={"Cache-Control": "no-cache"})
        reply = conn.getresponse()
        return reply.status, reply.read(2_000_000)
    finally:
        conn.close()


def deploy(mode):
    files = verify() if mode == "publish" else []
    env = os.environ
    missing = [k for k in ("FTP_SERVER", "FTP_USERNAME", "FTP_PASSWORD") if not env.get(k)]
    if missing:
        raise SystemExit("Missing secrets: " + ", ".join(missing))
    target = env.get("FTP_SERVER_DIR", "").strip() or "."
    if ".." in target.split("/") or any(c in target for c in "\r\n"):
        raise SystemExit("Invalid target directory")
    with FTP_TLS(context=ssl.create_default_context(), timeout=30) as ftp:
        ftp.connect(env["FTP_SERVER"], 21)
        ftp.login(env["FTP_USERNAME"], env["FTP_PASSWORD"])
        ftp.prot_p()
        if target != ".":
            ftp.cwd(target)
        print("FTPS login and directory access OK")
        if mode == "check-only":
            data = BytesIO()
            def collect(chunk):
                if data.tell() + len(chunk) > 2_000_000:
                    raise SystemExit("Index too large")
                data.write(chunk)
            try:
                ftp.retrbinary("RETR index.html", collect)
            except error_perm as exc:
                if not str(exc).startswith("550"):
                    raise
                print("No readable index.html. Target unconfirmed.")
                return
            status, body = get(DOMAIN, "")
            if status != 200 or not body or body != data.getvalue():
                raise SystemExit("Index differs from SPD website. Confirm FTP_SERVER_DIR.")
            print("Index matches. Shared placeholder pages can be identical.")
            return

        # A temporary random file proves the mapping even on identical parking pages.
        marker = "spd-preview-" + secrets.token_hex(16) + ".txt"
        token = secrets.token_bytes(32).hex().encode()
        ftp.storbinary("STOR " + marker, BytesIO(token))
        try:
            if get(DOMAIN, marker) != (200, token):
                raise SystemExit("Wrong FTP directory. No site uploaded.")
            for other in ("josuarahn.com", "new.josuarahn.com"):
                status, body = get(other, marker)
                if token in body or status >= 500:
                    raise SystemExit("Ambiguous directory. No site uploaded.")
        finally:
            ftp.delete(marker)
        created = set()
        for path in files:
            rel = path.relative_to(ROOT)
            for folder in reversed(rel.parents):
                if folder == Path(".") or folder in created:
                    continue
                try:
                    ftp.mkd(folder.as_posix())
                except error_perm as exc:
                    if not str(exc).startswith("550"):
                        raise
                created.add(folder)
            with path.open("rb") as stream:
                ftp.storbinary("STOR " + rel.as_posix(), stream)
        if get(DOMAIN, "?check=" + secrets.token_hex(8)) != (200, (ROOT / "index.html").read_bytes()):
            raise SystemExit("Upload finished, HTTPS verification failed")
        print("SPD preview verified over HTTPS")


if __name__ == "__main__":
    mode = sys.argv[1]
    if mode == "verify":
        verify()
    elif mode in ("check-only", "publish"):
        try:
            deploy(mode)
        except Exception as exc:
            raise SystemExit("FTPS/HTTPS failed: " + type(exc).__name__) from None
    else:
        raise SystemExit("Unknown mode")
