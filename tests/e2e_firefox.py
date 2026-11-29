import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
from functools import partial
from pathlib import Path
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

REPO_ROOT = str(Path(__file__).resolve().parent.parent)


class MarionetteClient:
    def __init__(self, host="127.0.0.1", port=2828):
        self.sock = socket.create_connection((host, port), timeout=40)
        self.buf = b""
        self.msg_id = 0
        self._recv_packet()

    def _recv_packet(self):
        while b":" not in self.buf:
            chunk = self.sock.recv(4096)
            if not chunk:
                raise RuntimeError("Marionette closed")
            self.buf += chunk
        colon = self.buf.index(b":")
        length = int(self.buf[:colon].decode())
        rest = self.buf[colon + 1 :]
        while len(rest) < length:
            chunk = self.sock.recv(4096)
            if not chunk:
                raise RuntimeError("Marionette closed mid-packet")
            rest += chunk
        payload = rest[:length].decode("utf-8")
        self.buf = rest[length:]
        return json.loads(payload)

    def cmd(self, name, params=None):
        self.msg_id += 1
        mid = self.msg_id
        msg = json.dumps([0, mid, name, params or {}]).encode("utf-8")
        packet = f"{len(msg)}:".encode("utf-8") + msg
        self.sock.sendall(packet)
        while True:
            resp = self._recv_packet()
            if resp[0] == 1 and resp[1] == mid:
                if resp[2]:
                    raise RuntimeError(f"Marionette error on {name}: {resp[2]}")
                return resp[3]

    def execute(self, script, args=None):
        res = self.cmd(
            "WebDriver:ExecuteScript",
            {"script": script, "args": args or [], "newSandbox": False},
        )
        return res.get("value")

    def wait_for(self, condition_js, timeout=15.0):
        deadline = time.time() + timeout
        last_err = None
        while time.time() < deadline:
            try:
                if self.execute(f"return Boolean({condition_js});"):
                    return True
            except Exception as e:
                last_err = e
            time.sleep(0.15)
        raise AssertionError(f"Timed out waiting for: {condition_js} (last_err={last_err})")

    def wait_url_contains(self, substr, timeout=15.0):
        deadline = time.time() + timeout
        while time.time() < deadline:
            url = self.cmd("WebDriver:GetCurrentURL").get("value", "")
            if substr in url:
                return url
            time.sleep(0.15)
        raise AssertionError(f"Timed out waiting for URL {substr!r}, got {self.cmd('WebDriver:GetCurrentURL')}")

    def close(self):
        try:
            self.cmd("Marionette:Quit", {})
        except Exception:
            pass
        self.sock.close()


class QuietHandler(SimpleHTTPRequestHandler):
    def log_message(self, format, *args):
        pass


def sign_up_user(client, base_url, name, email, password, genres):
    client.cmd("WebDriver:Navigate", {"url": f"{base_url}/login/Login.html"})
    client.wait_for("window.__readscapeReady === true", timeout=20.0)
    client.execute(f"""
        document.getElementById('to-signup-btn').click();
        document.getElementById('signup-name').value = {json.dumps(name)};
        document.getElementById('signup-email').value = {json.dumps(email)};
        document.getElementById('signup-password').value = {json.dumps(password)};
        document.getElementById('signup-confirm').value = {json.dumps(password)};
        document.getElementById('signup-form').requestSubmit();
    """)
    client.wait_url_contains("/genre-onboarding/GenreOnboarding.html")
    client.wait_for("document.querySelectorAll('[data-genre-id]').length === 15")
    for gid in genres:
        client.execute(f"document.querySelector('[data-genre-id=\"{gid}\"]').click();")
    client.execute("document.getElementById('continue-btn').click();")
    client.wait_for("!document.getElementById('onboarding-complete-view').classList.contains('hidden')")
    client.execute("document.querySelector('#onboarding-complete-view a').click();")
    client.wait_url_contains("/recommendations/RecommendedForYou.html")


def sign_out(client):
    client.execute("document.getElementById('sign-out-btn').click();")
    client.wait_url_contains("/login/Login.html")
    client.wait_for("window.__readscapeReady === true", timeout=20.0)


def sign_in(client, email, password):
    client.execute(f"""
        document.getElementById('login-email').value = {json.dumps(email)};
        document.getElementById('login-password').value = {json.dumps(password)};
        document.getElementById('login-form').requestSubmit();
    """)
    client.wait_url_contains("/my-library/MyLibrary.html")


def main():
    handler = partial(QuietHandler, directory=REPO_ROOT)
    server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
    port = server.server_address[1]
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base_url = f"http://127.0.0.1:{port}"

    profile_dir = tempfile.mkdtemp(prefix="rs_ff_")
    env = os.environ.copy()
    env["MOZ_DISABLE_CONTENT_SANDBOX"] = "1"
    ff = subprocess.Popen(
        ["firefox", "--headless", "--marionette", "--profile", profile_dir, "about:blank"],
        env=env,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )

    client = None
    for _ in range(40):
        time.sleep(0.25)
        try:
            client = MarionetteClient()
            break
        except Exception:
            pass
    assert client is not None, "Could not connect to Marionette"

    try:
        client.cmd("WebDriver:NewSession", {"capabilities": {}})
        client.cmd("WebDriver:SetTimeouts", {"script": 15000, "pageLoad": 25000})

        # 1. Force isolated localStorage adapter for E2E regression run, then Aria signs up
        client.cmd("WebDriver:Navigate", {"url": f"{base_url}/login/Login.html"})
        client.wait_for("document.readyState === 'complete'")
        client.execute("localStorage.setItem('readscape_force_local', '1');")
        client.cmd("WebDriver:Navigate", {"url": f"{base_url}/index.html"})
        client.wait_url_contains("/login/Login.html")
        sign_up_user(client, base_url, "Aria Reader", "aria@readscape.test", "secret123", ["fantasy", "romance", "history"])
        client.wait_for("document.querySelectorAll('[data-add-book]').length > 0")

        top_rec_subline = client.execute("""
            return document.querySelector('#recommendations-grid article span.text-label-sm').textContent.trim();
        """)
        assert "Romantasy" in top_rec_subline, f"Expected Romantasy combo first, got {top_rec_subline!r}"

        # Filter by sub-genre/trope 'Arranged Marriage'
        client.execute("""
            const sel = document.getElementById('rec-subgenre-filter');
            sel.value = 'Arranged Marriage';
            sel.dispatchEvent(new Event('change'));
        """)
        arranged_titles = client.execute("""
            return Array.from(document.querySelectorAll('#recommendations-grid article span.font-title')).map(e => e.textContent);
        """)
        assert "Radiance" in arranged_titles, f"Expected Radiance under Arranged Marriage, got {arranged_titles}"
        client.execute("""
            const sel = document.getElementById('rec-subgenre-filter');
            sel.value = '';
            sel.dispatchEvent(new Event('change'));
        """)
        client.execute("document.querySelector('[data-add-book=\"fourth-wing\"]').click();")
        client.wait_for("document.querySelector('[data-add-book=\"fourth-wing\"]').textContent.includes('Added')")
        client.execute("document.querySelector('a[href*=\"MyLibrary.html\"][data-component-id=\"button-primary\"]').click();")
        client.wait_url_contains("/my-library/MyLibrary.html")
        print("1. Signup + Romantasy combo + trope filter + RecommendedForYou -> MyLibrary OK")

        # 2. Verify MyLibrary has NO tag-creation UI and AddBook has 254 books + subgenre filter + Harry Potter / Percy Jackson
        assert client.execute("return document.getElementById('create-tag-btn') === null;") is True
        client.execute("document.querySelector('a[href*=\"AddBook.html\"]').click();")
        client.wait_url_contains("/add-book/AddBook.html")
        client.wait_for("document.querySelectorAll('[data-add-id]').length === 254")
        client.execute("""
            const inp = document.getElementById('add-book-search');
            inp.value = 'Rick Riordan';
            inp.dispatchEvent(new Event('input', { bubbles: true }));
        """)
        client.wait_for("document.querySelectorAll('[data-add-id]').length >= 20")
        client.execute("""
            const inp = document.getElementById('add-book-search');
            inp.value = '';
            inp.dispatchEvent(new Event('input', { bubbles: true }));
            const sg = document.getElementById('subgenre-filter');
            sg.value = 'Enemies to Lovers';
            sg.dispatchEvent(new Event('change'));
        """)
        client.wait_for("document.querySelectorAll('[data-add-id]').length >= 5 && document.querySelectorAll('[data-add-id]').length < 254")
        print("2. Expanded 254-book catalogue + Rick Riordan search + sub-genre filter + read-only tags verified")

        # 3. BookDetail: read-only tags, 1-2 line blurb, Wordle-style Copy Review, notes/quotes/rating
        client.cmd("WebDriver:Navigate", {"url": f"{base_url}/book-detail/BookDetail.html?book=fourth-wing"})
        client.wait_for("window.__readscapeReady === true", timeout=20.0)
        assert len(client.execute("return document.getElementById('book-description').textContent.trim();")) > 20
        assert client.execute("return document.getElementById('detail-tag-btn') === null;") is True
        assert client.execute("return Array.from(document.querySelectorAll('.star-btn')).map(b => b.textContent).join('');") == "☆☆☆☆☆"
        client.execute("""
            const status = document.getElementById('reading-status');
            status.value = 'Finished';
            status.dispatchEvent(new Event('change'));
            document.querySelector('.star-btn[data-star=\"5\"]').click();
            document.getElementById('favourite-btn').click();
            const notes = document.getElementById('book-notes');
            notes.value = 'Fast-paced romantasy with unforgettable dragon trials.';
            notes.dispatchEvent(new Event('input'));
            notes.dispatchEvent(new Event('blur'));
            document.getElementById('tab-quotes').click();
            document.getElementById('quote-text-input').value = 'A dragon without its rider is a tragedy.';
            document.getElementById('quote-page-input').value = '92';
            document.getElementById('add-quote-form').requestSubmit();
        """)
        client.wait_for("document.getElementById('quotes-list').textContent.includes('A dragon without its rider')")
        client.execute("document.getElementById('copy-review-btn').click();")
        client.wait_for("document.getElementById('copy-review-label').textContent.includes('Copied')")
        copied = client.execute("return window.__lastCopiedReview;")
        assert "ReadScape · Fourth Wing" in copied and "★★★★★ (5/5)" in copied and "Fast-paced romantasy" in copied, copied
        print("3. BookDetail read-only tags + Wordle-style Copy Review OK")

        # 4. Get Aria's Reader Code on Friends page, sign out, sign up Rowan, send Friend Request
        client.execute("document.querySelector('a[href*=\"Friends.html\"]').click();")
        client.wait_url_contains("/friends/Friends.html")
        client.wait_for("window.__readscapeReady === true")
        aria_code = client.execute("return document.getElementById('my-reader-code').textContent.trim();")
        assert aria_code.startswith("RS-"), aria_code
        sign_out(client)

        sign_up_user(client, base_url, "Rowan Friend", "rowan@readscape.test", "secret456", ["fantasy", "science-fiction", "philosophy"])
        client.execute("document.querySelector('a[href*=\"Friends.html\"]').click();")
        client.wait_url_contains("/friends/Friends.html")
        client.wait_for("window.__readscapeReady === true")
        client.execute(f"""
            document.getElementById('friend-identifier').value = {json.dumps(aria_code)};
            document.getElementById('friend-request-form').requestSubmit();
        """)
        client.wait_for("document.getElementById('friend-request-status').textContent.includes('Friend request sent')")
        sign_out(client)

        # 5. Aria accepts friend request, browses nothing yet -> creates Reading Room & invites Rowan
        sign_in(client, "aria@readscape.test", "secret123")
        client.execute("document.querySelector('a[href*=\"Friends.html\"]').click();")
        client.wait_url_contains("/friends/Friends.html")
        client.wait_for("document.querySelectorAll('[data-respond-id][data-action=\"accepted\"]').length === 1")
        client.execute("document.querySelector('[data-respond-id][data-action=\"accepted\"]').click();")
        client.wait_for("document.querySelectorAll('#friends-list a[href*=\"FriendLibrary.html\"]').length === 1")

        # Aria creates Reading Room for 'fourth-wing' using the search bar (not a dropdown) inviting Rowan
        client.execute("document.querySelector('a[href*=\"ReadingRooms.html\"]').click();")
        client.wait_url_contains("/reading-rooms/ReadingRooms.html")
        client.wait_for("window.__readscapeReady === true")
        client.execute("""
            document.getElementById('toggle-create-room-btn').click();
            document.getElementById('room-name').value = 'Dragon Riders Club';
            const rSearch = document.getElementById('room-book-search');
            rSearch.value = 'Fourth Wing';
            rSearch.dispatchEvent(new Event('input', { bubbles: true }));
        """)
        client.wait_for("document.querySelector('[data-pick-book=\"fourth-wing\"]')")
        client.execute("""
            document.querySelector('[data-pick-book=\"fourth-wing\"]').click();
            document.querySelectorAll('.invite-friend-cb').forEach(cb => cb.checked = true);
            document.getElementById('create-room-form').requestSubmit();
        """)
        client.wait_url_contains("/reading-rooms/ReadingRoomDetail.html?room=")
        client.wait_for("window.__readscapeReady === true")
        room_url = client.cmd("WebDriver:GetCurrentURL").get("value")

        # Aria marks Finished and posts a club review
        client.execute("""
            const st = document.getElementById('room-status-select');
            st.value = 'Finished';
            st.dispatchEvent(new Event('change'));
        """)
        client.wait_for("!document.getElementById('room-review-form').classList.contains('hidden')")
        client.execute("""
            document.querySelector('[data-club-star=\"5\"]').click();
            document.getElementById('room-review-text').value = 'Loved the dragon bonding arc!';
            document.getElementById('room-review-form').requestSubmit();
        """)
        client.wait_for("document.getElementById('room-reviews-list').textContent.includes('Loved the dragon bonding arc')")
        sign_out(client)
        print("4. Mutual Friends + Reading Room created & Aria review posted OK")

        # 6. Rowan views Aria's read-only Library & BookDetail, then joins Reading Room
        sign_in(client, "rowan@readscape.test", "secret456")
        client.execute("document.querySelector('a[href*=\"Friends.html\"]').click();")
        client.wait_url_contains("/friends/Friends.html")
        client.wait_for("document.querySelector('#friends-list a[href*=\"FriendLibrary.html\"]')")
        client.execute("document.querySelector('#friends-list a[href*=\"FriendLibrary.html\"]').click();")
        client.wait_url_contains("/friends/FriendLibrary.html?friend=")
        client.wait_for("window.__readscapeReady === true")
        assert client.execute("return document.querySelectorAll('#library-grid a').length === 1;") is True
        client.execute("document.querySelector('#library-grid a').click();")
        client.wait_url_contains("/book-detail/BookDetail.html?book=fourth-wing&friend=")
        client.wait_for("window.__readscapeReady === true")
        assert client.execute("return document.getElementById('reading-status').disabled === true && document.getElementById('book-notes').readOnly === true;") is True

        # Rowan opens Reading Room -> accepts invite -> reviews MUST BE LOCKED until Rowan marks Finished
        client.cmd("WebDriver:Navigate", {"url": room_url})
        client.wait_for("window.__readscapeReady === true")
        client.execute("document.getElementById('accept-invite-btn').click();")
        client.wait_for("!document.getElementById('my-progress-section').classList.contains('hidden')")
        assert client.execute("return document.getElementById('room-review-form').classList.contains('hidden');") is True
        assert "Loved the dragon bonding arc" not in client.execute("return document.getElementById('room-reviews-list').textContent;")

        # Now Rowan marks Finished -> Aria's review unlocks and Rowan shares a review!
        client.execute("""
            const st = document.getElementById('room-status-select');
            st.value = 'Finished';
            st.dispatchEvent(new Event('change'));
        """)
        client.wait_for("!document.getElementById('room-review-form').classList.contains('hidden')")
        client.wait_for("document.getElementById('room-reviews-list').textContent.includes('Loved the dragon bonding arc')")
        client.execute("""
            document.querySelector('[data-club-star=\"4\"]').click();
            document.getElementById('room-review-text').value = 'Great cliffhanger ending!';
            document.getElementById('room-review-form').requestSubmit();
        """)
        client.wait_for("document.getElementById('room-reviews-list').textContent.includes('Great cliffhanger ending')")
        print("5. Friend read-only library + Reading Room spoiler lock & unlock verified!")

        # 7. Responsive checks at 1280px, 768px, 390px across all pages
        routes = [
            "/my-library/MyLibrary.html",
            "/recommendations/RecommendedForYou.html",
            "/add-book/AddBook.html",
            "/book-detail/BookDetail.html?book=fourth-wing",
            "/friends/Friends.html",
            "/reading-rooms/ReadingRooms.html",
            room_url.replace(base_url, ""),
        ]
        for width, height, label in [(1280, 800, "desktop"), (768, 1024, "tablet"), (390, 844, "mobile-390")]:
            client.cmd("WebDriver:SetWindowRect", {"width": width, "height": height})
            for route in routes:
                client.cmd("WebDriver:Navigate", {"url": f"{base_url}{route}"})
                client.wait_for("document.readyState === 'complete'")
                time.sleep(0.25)
                overflow = client.execute("return document.documentElement.scrollWidth - document.documentElement.clientWidth;")
                assert overflow <= 1, f"Horizontal overflow {overflow}px on {route} at {label}"
        print("6. Responsive checks (1280px, 768px, 390px) across all 7 routes passed with zero overflow!")

        if "--world" in sys.argv:
            client.cmd("WebDriver:SetWindowRect", {"width": 1280, "height": 800})
            client.cmd("WebDriver:Navigate", {"url": f"{base_url}/add-book/AddBook.html"})
            client.wait_for("document.querySelectorAll('[data-add-id]').length >= 254", timeout=15.0)
            client.execute("""
                const inp = document.getElementById('add-book-search');
                inp.value = 'Pachinko Min Jin Lee';
                inp.dispatchEvent(new Event('input', { bubbles: true }));
            """)
            client.wait_for("document.querySelectorAll('[data-world-add-id]').length >= 1", timeout=20.0)
            world_id = client.execute("return document.querySelector('[data-world-add-id]').dataset.worldAddId;")
            assert world_id.startswith("ol-"), world_id
            client.execute("""
                document.querySelector('[data-world-add-id]').click();
            """)
            client.wait_for("document.querySelector('[data-world-add-id]').textContent.includes('Added')", timeout=15.0)
            client.cmd("WebDriver:Navigate", {"url": f"{base_url}/book-detail/BookDetail.html?book={world_id}"})
            client.wait_for("window.__readscapeReady === true", timeout=15.0)
            assert client.execute("return document.getElementById('detail-tag-btn') === null;") is True
            assert len(client.execute("return document.getElementById('book-description').textContent.trim();")) > 10

            client.cmd("WebDriver:Navigate", {"url": f"{base_url}/reading-rooms/ReadingRooms.html"})
            client.wait_for("window.__readscapeReady === true", timeout=15.0)
            client.execute("""
                document.getElementById('toggle-create-room-btn').click();
                const inp = document.getElementById('room-book-search');
                inp.value = 'Elantris Brandon Sanderson';
                inp.dispatchEvent(new Event('input', { bubbles: true }));
            """)
            client.wait_for("document.querySelectorAll('#room-book-results [data-pick-book^=\"ol-\"]').length >= 1", timeout=20.0)
            client.execute("""
                document.querySelector('#room-book-results [data-pick-book^=\"ol-\"]').click();
                document.getElementById('room-name').value = 'Worldwide Sanderson Club';
                document.getElementById('create-room-form').requestSubmit();
            """)
            client.wait_url_contains("/reading-rooms/ReadingRoomDetail.html", timeout=20.0)
            client.wait_for("window.__readscapeReady === true", timeout=15.0)
            print("7. Live Open Library worldwide search & import (AddBook + BookDetail + ReadingRooms) OK!")

            client.execute("localStorage.removeItem('readscape_force_local');")
            client.cmd("WebDriver:Navigate", {"url": f"{base_url}/login/Login.html"})
            client.wait_for("window.__readscapeReady === true", timeout=20.0)
            client.execute("""
                import('/js/dataService.js').then(m => m.getDataService()).then(ds => {
                    window.__supaMode = ds.mode;
                });
            """)
            client.wait_for("Boolean(window.__supaMode)", timeout=15.0)
            supa_mode = client.execute("return window.__supaMode;")
            assert supa_mode == "supabase", f"Expected supabase mode, got {supa_mode}"
            print("8. Live Supabase adapter initialized in Firefox with publishable key OK!")

    finally:
        if client:
            client.close()
        ff.terminate()
        try:
            ff.wait(timeout=5)
        except Exception:
            ff.kill()
        shutil.rmtree(profile_dir, ignore_errors=True)
        server.shutdown()


if __name__ == "__main__":
    main()
