"""CharTracker Desktop.

  py main.py --wow "D:\\Games\\WoW"   first run, the path is remembered
  py main.py                          every next run
  CharTracker.exe --open              open the dashboard, start the app if needed
"""
import argparse
import logging
import os
import sys
import time
import webbrowser
from logging.handlers import RotatingFileHandler
from pathlib import Path
from urllib.request import ProxyHandler, build_opener

import config
from collector import Store, stamp
from server import APP_ID, Dashboard

log = logging.getLogger('chartracker')
# PyInstaller unpacks bundled files to sys._MEIPASS
BUNDLE = Path(getattr(sys, '_MEIPASS', Path(__file__).resolve().parent.parent))
PORTS = 10          # how many ports are tried, starting with the configured one


def setup_logging(folder):
    (folder / 'logs').mkdir(parents=True, exist_ok=True)
    handlers = [RotatingFileHandler(folder / 'logs/app.log', maxBytes=500_000, backupCount=2, encoding='utf-8')]
    if sys.stderr:                        # there is no console in a windowed exe
        handlers.append(logging.StreamHandler())
    logging.basicConfig(level=logging.INFO, format='%(asctime)s %(levelname)s %(message)s', handlers=handlers)


def url_of(port):
    return f'http://localhost:{port}'


def find_running(first):
    """Port of an already running CharTracker, or None."""
    opener = build_opener(ProxyHandler({}))      # never ask a proxy about localhost
    for port in range(first, first + PORTS):
        try:
            with opener.open(f'http://127.0.0.1:{port}/ping', timeout=0.5) as reply:
                if reply.read(64) == APP_ID:
                    return port
        except Exception:
            pass
    return None


def another_copy_exists():
    """Named mutex: exact even while the other copy is still starting up."""
    if os.name != 'nt':
        return None                        # unknown, ask the ports
    import ctypes
    global _mutex                          # held until the process ends
    kernel32 = ctypes.WinDLL('kernel32', use_last_error=True)
    _mutex = kernel32.CreateMutexW(None, False, 'Local\\CharTrackerDesktop')
    return ctypes.get_last_error() == 183  # ERROR_ALREADY_EXISTS


def wait_for_running(first, seconds=15):
    end = time.monotonic() + seconds
    while True:
        port = find_running(first)
        if port or time.monotonic() > end:
            return port
        time.sleep(0.5)


def start_server(first, template):
    for port in range(first, first + PORTS):
        try:
            return Dashboard(port, template)
        except OSError as e:
            log.warning('Port %s is not available: %s', port, e)
    return None


def fail(message, visible):
    """Logs the error. A user who clicked the shortcut also gets a message box."""
    log.error(message)
    if visible and os.name == 'nt':
        import ctypes
        ctypes.windll.user32.MessageBoxW(None, message, 'CharTracker', 0x10)
    return 1


def watch(store, server, wow, interval):
    done, previous = None, None
    while True:
        try:
            current = stamp(wow)
            # collect only after the files stayed unchanged for one interval
            if current != done and current == previous:
                server.publish(store.collect())
                done = current
            previous = current
        except Exception:
            log.exception('Collection failed, will retry')
        time.sleep(interval)


def run(args):
    settings = config.load(args.data_dir, args.wow)
    if args.setup:                        # used by the installer: save the path and exit
        return 0

    exists = another_copy_exists()
    if exists:
        running = wait_for_running(settings['port'])
        if not running:
            return fail('CharTracker is running but does not answer. Stop it and try again.', args.open)
    else:
        running = find_running(settings['port']) if exists is None else None
    if running:
        if args.open:
            webbrowser.open(url_of(running))
        log.info('Already running on port %s', running)
        return 0

    wow = Path(settings['wow_path'])
    if not settings['wow_path'] or not (wow / 'Interface').is_dir():
        return fail(f"WoW folder not found: {settings['wow_path']!r}\nRun the installer again.", args.open)
    template = BUNDLE / 'dashboard/CharTracker_template.html'
    if not template.is_file():
        return fail(f'Dashboard template not found: {template}', args.open)

    server = start_server(settings['port'], template)
    if not server:
        return fail(f"No free port starting from {settings['port']}", args.open)
    store = Store(args.data_dir, wow)
    try:
        server.publish(store.collect())
    except Exception:
        log.exception('First collection failed')
    server.start()
    url = url_of(server.server_address[1])
    log.info('Dashboard: %s', url)
    if args.open:
        webbrowser.open(url)
    watch(store, server, wow, settings['interval'])


def main():
    args = argparse.ArgumentParser(description='CharTracker Desktop')
    args.add_argument('--wow', help='World of Warcraft folder')
    args.add_argument('--data-dir', type=Path, default=config.data_dir(), help='where config, database and logs live')
    args.add_argument('--open', action='store_true', help='open the dashboard in the browser')
    args.add_argument('--setup', action='store_true', help='save settings and exit')
    args = args.parse_args()

    setup_logging(args.data_dir)
    try:
        return run(args)
    except KeyboardInterrupt:
        log.info('Stopped')
        return 0
    except SystemExit as e:               # the database refuses to load
        return fail(str(e), args.open)
    except Exception as e:                # without a console nothing else would show it
        log.exception('Crashed')
        return fail(f'CharTracker crashed: {e}\nSee logs in {args.data_dir}', args.open)


if __name__ == '__main__':
    sys.exit(main())
