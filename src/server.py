"""Local dashboard server, reachable from this computer only."""
import hashlib
import logging
import os
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

log = logging.getLogger('chartracker')
APP_ID = b'CharTracker'        # answer of /ping, tells a second copy who holds the port

# added to the page: reload when new data has been collected
RELOAD = """<script>
setInterval(async () => {
  try {
    const v = await (await fetch('/version', {cache: 'no-store'})).text();
    if (v !== '__VERSION__' && !window.ctBusy) location.reload();
  } catch (e) {}
}, 3000);
</script>
"""


class Dashboard(ThreadingHTTPServer):
    # on Windows address reuse would let a second copy take the same port
    allow_reuse_address = os.name != 'nt'
    daemon_threads = True

    def __init__(self, port, template):
        super().__init__(('127.0.0.1', port), Handler)
        self.template = template
        self.state = ('{}', '')

    def publish(self, dump):
        self.state = (dump, hashlib.sha1(dump.encode()).hexdigest())

    def start(self):
        threading.Thread(target=self.serve_forever, daemon=True).start()

    def handle_error(self, request, client_address):
        log.warning('Request failed', exc_info=True)


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        port = self.server.server_address[1]
        # blocks other websites that point their domain at 127.0.0.1
        if self.headers.get('Host') not in (f'localhost:{port}', f'127.0.0.1:{port}'):
            return self.send_error(403)
        dump, version = self.server.state
        path = self.path.split('?')[0]
        if path == '/':
            # read on every request, so template edits show up after F5
            page = self.server.template.read_text('utf-8')
            page = page.replace('__DATA__', dump.replace('<', '\\u003c'))
            self.reply('text/html', page + RELOAD.replace('__VERSION__', version))
        elif path == '/version':
            self.reply('text/plain', version)
        elif path == '/ping':
            self.reply('text/plain', APP_ID.decode())
        elif path == '/data.json':
            self.reply('application/json', dump)
        else:
            self.send_error(404)

    def reply(self, kind, text):
        body = text.encode('utf-8')
        self.send_response(200)
        self.send_header('Content-Type', kind + '; charset=utf-8')
        self.send_header('Content-Length', str(len(body)))
        self.send_header('Cache-Control', 'no-store')
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass
