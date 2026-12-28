#!/usr/bin/env python3
"""Runs the debug build against a stand-in for Discord. Usage: swift build && python3 Tests/fake_discord.py"""
import base64, glob, hashlib, json, os, re, socket, struct, subprocess, sys, tempfile, threading, time, traceback
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qsl

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
APP = os.environ.get("VOICEPLATES", ROOT + "/.build/debug/Voiceplates")
CLIENT = "123456789012345678"

def person(uid, nick, **voice):
    return {"nick": nick, "user": {"id": uid, "username": "u" + uid, "global_name": None, "avatar": None},
            "voice_state": {"mute": False, "self_mute": False, "suppress": False, **voice}}

class Fake:
    def __init__(self, token=None, login=False, deny=False, reject_refresh=False, bad_id=False, expire_auth=False, apps=None, own=None, everyone=False, short_noises=False):
        self.dir = tempfile.mkdtemp(prefix="vo", dir="/tmp" if len(tempfile.gettempdir()) > 70 else None)
        self.deny, self.reject_refresh, self.bad_id, self.expire_auth = deny, reject_refresh, bad_id, expire_auth
        self.calls, self.grants, self.lines, self.visible, self.menu, self.offered, self.drawn, self.subs = [], [], [], [], [], [], [], set()
        self.channel, self.challenge, self.conn, self.lock = None, None, None, threading.Lock()
        self.token_file = self.dir + "/token"
        if token: json.dump(token, open(self.token_file, "w"))
        fake = self
        class Tokens(BaseHTTPRequestHandler):
            def log_message(self, *a): pass
            def do_POST(self):
                form = dict(parse_qsl(self.rfile.read(int(self.headers["Content-Length"])).decode()))
                code, body = fake.grant(form)
                self.send_response(code); self.end_headers(); self.wfile.write(json.dumps(body).encode())
        self.http = HTTPServer(("127.0.0.1", 0), Tokens)
        threading.Thread(target=self.http.serve_forever, daemon=True).start()
        self.open()
        self.app = subprocess.Popen([APP, "-discordClientID", CLIENT, "-testSocketDirectory", self.dir, "-testTokenFile", self.token_file,
            "-testTokenURL", f"http://127.0.0.1:{self.http.server_port}/", "-testLogin", "YES" if login else "NO",
            "-onlyInSelectedApps", "YES" if apps else "NO", "-selectedApps", apps or "{}", "-showEveryone", "YES" if everyone else "NO",
            "-ignoreShortNoises", "NO" if short_noises else "YES", *(["-ownDisplay", own] if own else [])], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        threading.Thread(target=self.collect, daemon=True).start()

    def collect(self):
        for line in self.app.stdout: {"VISIBLE": self.visible, "MENU": self.menu, "OFFERED": self.offered, "DRAWN": self.drawn}.get(line.split()[0], self.lines).append(line.strip())

    def expect_visible(self, wanted):
        time.sleep(0.4); assert self.visible and self.visible[-1] == f"VISIBLE {str(wanted).lower()}", self.visible

    def grant(self, form):
        self.grants.append(form)
        assert form["client_id"] == CLIENT and "client_secret" not in form
        if form["grant_type"] == "refresh_token":
            if self.reject_refresh: return 400, {"error": "invalid_grant"}
        else:
            digest = base64.urlsafe_b64encode(hashlib.sha256(form["code_verifier"].encode()).digest()).decode().rstrip("=")
            if digest != self.challenge or form["redirect_uri"] != "http://127.0.0.1": return 400, {"error": "pkce"}
        return 200, {"access_token": "fresh", "refresh_token": "next", "expires_in": 604800}

    def open(self):
        self.server = socket.socket(socket.AF_UNIX); self.server.bind(self.dir + "/discord-ipc-0"); self.server.listen()
        threading.Thread(target=self.serve, args=(self.server,), daemon=True).start()

    def quit_discord(self):
        self.server.close(); os.unlink(self.dir + "/discord-ipc-0"); self.conn.shutdown(socket.SHUT_RDWR); self.subs.clear()

    def serve(self, server):
        while True:
            try: conn, _ = server.accept()
            except OSError: return
            self.conn = conn
            try:
                while True:
                    op, size = struct.unpack("<II", self.recv(conn, 8)); body = json.loads(self.recv(conn, size))
                    if op == 0:
                        assert body == {"v": 1, "client_id": CLIENT}
                        if self.bad_id: self.write({"code": 4000, "message": "Invalid Client ID"}, 2); conn.close(); break
                        self.write({"x": 1}, 3); self.event("READY", {"v": 1})
                    elif op == 4: self.calls.append("PONG")
                    else: self.command(body)
            except (EOFError, OSError): pass

    def recv(self, conn, n):
        data = b""
        while len(data) < n:
            part = conn.recv(n - len(data))
            if not part: raise EOFError
            data += part
        return data

    def write(self, body, op=1):
        raw = json.dumps(body).encode(); raw = struct.pack("<II", op, len(raw)) + raw
        with self.lock: self.conn.sendall(raw[:5]); time.sleep(0.002); self.conn.sendall(raw[5:])  # arrive in pieces

    def event(self, name, data): self.write({"cmd": "DISPATCH", "evt": name, "data": data, "nonce": None})

    def command(self, m):
        cmd, args = m["cmd"], m["args"]; self.calls.append(cmd); evt, data = None, {}
        if cmd == "AUTHORIZE":
            self.challenge = args["code_challenge"]; assert args["code_challenge_method"] == "S256"
            if self.deny: evt, data = "ERROR", {"code": 5000, "message": "denied"}
            else: data = {"code": "abc"}
        elif cmd == "AUTHENTICATE" and self.expire_auth and args["access_token"] != "fresh":
            evt, data = "ERROR", {"code": 4009, "message": "Invalid token"}
        elif cmd == "AUTHENTICATE": data = {"user": {"id": "me", "username": "me"}}
        elif cmd == "SUBSCRIBE": self.subs.add((m["evt"], args.get("channel_id")))
        elif cmd == "UNSUBSCRIBE": self.subs.remove((m["evt"], args.get("channel_id")))
        elif cmd == "GET_SELECTED_VOICE_CHANNEL": data = self.channel
        self.write({"cmd": cmd, "evt": evt, "data": data, "nonce": m["nonce"]})

    def join(self, cid, *people):
        self.channel = {"id": cid, "voice_states": list(people)} if cid else None
        self.event("VOICE_CHANNEL_SELECT", {"channel_id": cid, "guild_id": None})

    def expect(self, text, timeout=9):
        end = time.time() + timeout
        while time.time() < end:
            if self.lines and self.lines[-1] == "STATE " + text: return
            time.sleep(0.02)
        raise AssertionError(f"expected {text!r}, got {self.lines[-4:]}")

    def expect_drawn(self, text, timeout=9):
        end = time.time() + timeout
        while time.time() < end:
            if self.drawn and self.drawn[-1] == "DRAWN " + text: return
            time.sleep(0.02)
        raise AssertionError(f"expected {text!r}, got {self.drawn[-4:]}")

    def close(self): self.app.kill(); self.http.shutdown()

def token(days): return {"clientID": CLIENT, "accessToken": "old", "refreshToken": "r", "expires": time.time() - 978307200 + days * 86400}

def first_login():
    f = Fake(login=True); yield f
    f.expect("connected []")
    assert f.calls[:3] in (["PONG", "AUTHORIZE", "AUTHENTICATE"], ["AUTHORIZE", "PONG", "AUTHENTICATE"]), f.calls
    assert json.load(open(f.token_file))["accessToken"] == "fresh"

def follow_channels():
    f = Fake(token=token(6)); f.channel = {"id": "A", "voice_states": [person("1", "Anna"), person("2", None), person("3", "Mia", self_mute=True)]}; yield f
    f.expect("connected [Anna,u2,Mia-]"); assert "AUTHORIZE" not in f.calls and not f.grants
    f.event("SPEAKING_START", {"user_id": "1"}); f.expect("connected [Anna*,u2,Mia-]")
    f.event("SPEAKING_START", {"user_id": "99"}); f.event("SPEAKING_START", {"user_id": "2"}); f.expect("connected [Anna*,u2*,Mia-]")
    f.event("SPEAKING_STOP", {"user_id": "1"}); f.expect("connected [Anna,u2*,Mia-]")
    f.event("VOICE_STATE_CREATE", person("4", "Tom")); f.expect("connected [Anna,u2*,Mia-,Tom]")
    f.event("VOICE_STATE_UPDATE", person("2", None, self_mute=True)); f.expect("connected [Anna,u2-,Mia-,Tom]")
    f.event("VOICE_STATE_DELETE", person("1", "Anna")); f.expect("connected [u2-,Mia-,Tom]")
    f.join("B", person("7", "Neu")); f.expect("connected [Neu]")
    time.sleep(0.3); assert {c for _, c in f.subs} == {None, "B"}, f.subs
    f.event("VOICE_STATE_UPDATE", person("1", "Anna")); f.event("SPEAKING_START", {"user_id": "7"}); f.expect("connected [Neu*]")
    f.join(None); f.expect("connected []"); time.sleep(0.3); assert {c for _, c in f.subs} == {None}, f.subs

def discord_restart():
    f = Fake(token=token(6)); f.channel = {"id": "A", "voice_states": [person("1", "Anna")]}; yield f
    f.expect("connected [Anna]"); f.quit_discord(); f.expect("waitingForDiscord []")
    time.sleep(0.5); f.open(); f.expect("connected [Anna]"); assert "AUTHORIZE" not in f.calls

def renew_expired():
    f = Fake(token=token(-3)); yield f
    f.expect("connected []"); assert [g["grant_type"] for g in f.grants] == ["refresh_token"] and "AUTHORIZE" not in f.calls
    assert json.load(open(f.token_file))["refreshToken"] == "next"

def renew_revoked_access():
    f = Fake(token=token(6), expire_auth=True); yield f
    f.expect("connected []"); assert len(f.grants) == 1 and f.calls.count("AUTHENTICATE") == 2

def no_popup_in_game():
    f = Fake(token=token(-3), reject_refresh=True); yield f
    f.expect("needsLogin []"); time.sleep(6); assert "AUTHORIZE" not in f.calls

def user_declines():
    f = Fake(login=True, deny=True); yield f
    f.expect('failed("denied") []'); time.sleep(6); assert f.calls.count("AUTHORIZE") == 1

def shown_in_any_app():
    f = Fake(token=token(6)); yield f
    f.expect("connected []"); f.expect_visible(False)
    assert f.menu == ["MENU Not set up yet | Connect to Discord … | Move Overlay | Settings … | About Voiceplates | Quit"], f.menu
    assert "World of Warcraft" in f.offered[0] and "Finder" in f.offered[0], f.offered
    f.join("A", person("1", "Anna")); f.expect("connected [Anna]"); f.expect_visible(True)
    f.join(None); f.expect("connected []"); f.expect_visible(False)

def shown_with_selected_app():
    f = Fake(token=token(6), apps='{"com.apple.finder" = Finder; "no.such.app" = Other;}'); yield f
    f.expect("connected []"); f.expect_visible(True)
    assert "World of Warcraft" in f.offered[0] and "Finder" not in f.offered[0], f.offered

def hidden_without_selected_app():
    f = Fake(token=token(6), apps='{"no.such.app" = Other;}'); yield f
    f.expect("connected []"); f.join("A", person("1", "Anna")); f.expect("connected [Anna]"); f.expect_visible(False)

def own_microphone_always():
    f = Fake(token=token(6), own="always"); f.channel = {"id": "A", "voice_states": [person("1", "Anna"), person("me", "Ich")]}; yield f
    f.expect_drawn("idle []")
    f.event("SPEAKING_START", {"user_id": "me"}); f.expect_drawn("speaking []")
    f.event("SPEAKING_START", {"user_id": "1"}); f.expect_drawn("speaking [Anna]")
    f.event("SPEAKING_STOP", {"user_id": "me"}); f.expect_drawn("idle [Anna]")
    f.event("SPEAKING_START", {"user_id": "me"}); f.event("VOICE_STATE_UPDATE", person("me", "Ich", self_mute=True)); f.expect_drawn("muted [Anna]")
    f.event("VOICE_STATE_UPDATE", person("me", "Ich")); f.expect_drawn("idle [Anna]")
    f.event("VOICE_STATE_UPDATE", person("me", "Ich", self_deaf=True)); f.expect_drawn("muted [Anna]")
    f.join(None); f.expect_drawn("none []")
    f.join("B", person("me", "Ich", mute=True)); f.expect_drawn("muted []")

def own_microphone_while_speaking():
    f = Fake(token=token(6)); f.channel = {"id": "A", "voice_states": [person("me", "Ich")]}; yield f
    f.expect_drawn("hidden []")
    f.event("SPEAKING_START", {"user_id": "me"}); f.expect_drawn("speaking []")
    f.event("SPEAKING_STOP", {"user_id": "me"}); f.expect_drawn("hidden []")
    f.event("SPEAKING_START", {"user_id": "me"}); f.expect_drawn("speaking []")
    f.event("VOICE_STATE_UPDATE", person("me", "Ich", self_mute=True)); f.expect_drawn("hidden []")

def own_microphone_never():
    f = Fake(token=token(6), own="never"); f.channel = {"id": "A", "voice_states": [person("1", "Anna"), person("me", "Ich")]}; yield f
    f.expect("connected [Anna,Ich]")
    f.event("SPEAKING_START", {"user_id": "me"}); f.event("SPEAKING_START", {"user_id": "1"}); f.expect_drawn("none [Anna]")

def own_microphone_and_everyone():
    f = Fake(token=token(6), everyone=True); f.channel = {"id": "A", "voice_states": [person("me", "Ich")] + [person(str(n), f"P{n}") for n in range(1, 11)]}; yield f
    f.expect_drawn("hidden [" + ",".join(f"P{n}" for n in range(1, 10)) + "]")
    f.event("SPEAKING_START", {"user_id": "10"}); f.expect_drawn("hidden [" + ",".join(f"P{n}" for n in [*range(1, 9), 10]) + "]")

def short_noises_ignored():
    f = Fake(token=token(6)); f.channel = {"id": "A", "voice_states": [person("1", "Anna"), person("2", "Tom"), person("me", "Ich")]}; yield f
    start, stop = (lambda uid: f.event("SPEAKING_START", {"user_id": uid})), (lambda uid: f.event("SPEAKING_STOP", {"user_id": uid}))
    f.expect_drawn("hidden []"); before = len(f.lines)
    for _ in range(3): start("1"); time.sleep(0.15); stop("1"); time.sleep(0.15)  # coughs
    start("1"); time.sleep(0.15); f.event("VOICE_STATE_UPDATE", person("1", "Anna", self_mute=True))  # muted before it showed
    time.sleep(0.7); assert not any("Anna*" in l for l in f.lines[before:]), f.lines[before:]
    f.event("VOICE_STATE_UPDATE", person("1", "Anna"))
    began = time.time(); start("1"); time.sleep(0.3); start("1"); f.expect_drawn("hidden [Anna]"); took = time.time() - began
    assert 0.35 < took < 0.68, took  # a repeated start must not begin the wait anew
    before = len(f.drawn); stop("1"); time.sleep(0.15); start("1"); time.sleep(0.7)  # taking a breath
    assert not any(l.endswith("[]") for l in f.drawn[before:]) and f.drawn[-1] == "DRAWN hidden [Anna]", f.drawn[before:]
    stop("1"); f.expect_drawn("hidden []")
    began = time.time(); start("me"); f.expect_drawn("speaking []"); assert time.time() - began < 0.3, "own voice is delayed"
    start("2"); time.sleep(0.1); f.join("B", person("2", "Tom")); before = len(f.lines); time.sleep(0.7)
    assert not any("Tom*" in l for l in f.lines[before:]), "carried over into another channel"

def short_noises_shown():
    f = Fake(token=token(6), short_noises=True); f.channel = {"id": "A", "voice_states": [person("1", "Anna")]}; yield f
    f.expect("connected [Anna]"); began = time.time(); f.event("SPEAKING_START", {"user_id": "1"}); f.expect_drawn("none [Anna]"); assert time.time() - began < 0.3
    f.event("SPEAKING_STOP", {"user_id": "1"}); f.expect_drawn("none []", 0.3)

def wrong_id():
    f = Fake(login=True, bad_id=True); yield f
    f.expect('failed("Discord doesn’t know this Client ID.") []')

def translations():
    """Every text in the source has a German translation, and none is left over."""
    used = set()
    for path in glob.glob(ROOT + "/Sources/Voiceplates/*.swift"):
        used |= set(re.findall(r'\btr\("([^"]+)"', open(path).read()))
    known = set(re.findall(r'^"([^"]+)" = "[^"]+";$', open(ROOT + "/Resources/de.lproj/Localizable.strings").read(), re.M))
    assert used == known, used ^ known

translations()
results = {}
def run(test):
    gen = test(); f = next(gen)
    try: next(gen, None); results[test.__name__] = f.app.poll() is None or "app crashed"
    except Exception: results[test.__name__] = traceback.format_exc(limit=-1)
    finally: f.close()

tests = [first_login, follow_channels, discord_restart, renew_expired, renew_revoked_access, no_popup_in_game, user_declines, wrong_id,
         shown_in_any_app, shown_with_selected_app, hidden_without_selected_app,
         own_microphone_always, own_microphone_while_speaking, own_microphone_never, own_microphone_and_everyone,
         short_noises_ignored, short_noises_shown]
threads = [threading.Thread(target=run, args=(t,)) for t in tests]
[t.start() for t in threads]; [t.join() for t in threads]
for t in tests: print("OK  " if results[t.__name__] is True else "FAIL", t.__name__, "" if results[t.__name__] is True else results[t.__name__])
sys.exit(any(r is not True for r in results.values()))
