"""Reads SavedVariables of every account and merges them into one database."""
import json
import logging
import os
import re
import shutil
import time
from pathlib import Path

log = logging.getLogger('chartracker')

DB_VERSION = 2  # must match VERSION in CharTracker.lua
SAVED = 'WTF/Account/*/SavedVariables/CharTracker.lua'
TOKEN = re.compile(r'\s+|--[^\n]*|("(?:\\.|[^"\\])*")|(-?\d+(?:\.\d+)?(?:e[+-]?\d+)?)|([A-Za-z_]\w*)|(.)', re.S)


def parse_saved(text):
    tokens = [(m.lastindex, m.group(m.lastindex)) for m in TOKEN.finditer(text) if m.lastindex]
    pos = 0

    def take():
        nonlocal pos
        pos += 1
        return tokens[pos - 1]

    def value():
        kind, v = take()
        if kind == 1:
            return re.sub(r'\\(.)', lambda m: {'n': '\n', 'r': '\r'}.get(m[1], m[1]), v[1:-1], flags=re.S)
        if kind == 2:
            return float(v) if '.' in v or 'e' in v else int(v)
        if kind == 3:
            return {'true': True, 'false': False, 'nil': None}[v]
        if v != '{':
            raise ValueError('unexpected token ' + v)
        result, index = {}, 1
        while tokens[pos][1] != '}':
            if tokens[pos][1] == '[':
                take(); k = value(); take(); take()      # [key] =
                result[k] = value()
            else:
                result[index] = value()
                index += 1
            if tokens[pos][1] == ',':
                take()
        take()
        return result

    take(); take()                                       # CharTrackerDB =
    return value() or {}


def to_lua(v):
    if isinstance(v, bool):
        return 'true' if v else 'false'
    if isinstance(v, (int, float)):
        return str(v)
    if isinstance(v, str):
        return '"' + v.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n').replace('\r', '\\r') + '"'
    if isinstance(v, list):
        return '{' + ','.join(map(to_lua, v)) + '}'
    return '{' + ','.join(f'[{to_lua(k)}]={to_lua(x)}' for k, x in v.items()) + '}'


def write_atomic(path, text):
    """Never leaves a half written file behind."""
    temp = path.with_name(path.name + '.tmp')
    with open(temp, 'w', encoding='utf-8', newline='\n') as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    for attempt in range(5):
        try:
            return os.replace(temp, path)
        except PermissionError:          # WoW or an antivirus holds the target
            if attempt == 4:
                raise
            time.sleep(0.2)


def stamp(wow):
    result = []
    for path in wow.glob(SAVED):
        try:
            info = path.stat()
        except OSError:
            continue
        result.append((str(path), info.st_mtime_ns, info.st_size))
    return sorted(result)


class Store:
    """The unified database. Kept even if SavedVariables disappear."""

    def __init__(self, folder, wow):
        self.wow = wow
        self.file = folder / 'CharTracker_chars.json'
        self.backup = folder / 'CharTracker_chars.backup.json'
        folder.mkdir(parents=True, exist_ok=True)
        old = wow / 'CharTracker_chars.json'     # database of the old script
        if not self.file.exists() and not self.backup.exists() and old.exists():
            shutil.copy2(old, self.file)
            log.info('Imported the old database from %s', old)
        self.db = self._load()

    def _load(self):
        found = False
        for path in (self.file, self.backup):
            if not path.exists():
                continue
            found = True
            try:
                db = json.loads(path.read_text('utf-8-sig'))
                return {k: c for k, c in db.items() if c.get('v') == DB_VERSION}
            except (ValueError, AttributeError):
                log.error('Damaged database: %s', path)
        if found:    # do not overwrite data that could still be repaired
            raise SystemExit('Database and backup are both unreadable, fix or remove them.')
        return {}

    def collect(self):
        for file in self.wow.glob(SAVED):
            try:
                chars = parse_saved(file.read_text('utf-8-sig'))
                for key, c in chars.items():
                    self._merge(key, c, file.parts[-3])
            except Exception as e:
                log.warning('Skipped %s: %r', file, e)
        dump = json.dumps(self.db, ensure_ascii=False, indent=1)
        self._save(dump)
        self._write_addon_data()
        log.info('Characters: %d', len(self.db))
        return dump

    def _merge(self, key, c, account):
        if c.get('v') != DB_VERSION:
            log.warning('%s has data version %r, this app supports %d', key, c.get('v'), DB_VERSION)
            return
        if 'updated' not in c or (key in self.db and self.db[key]['updated'] > c['updated']):
            return
        c['account'] = account
        c['currency'] = {str(k): v for k, v in (c.get('currency') or {}).items()}
        c['icons'] = {str(k): v for k, v in (c.get('icons') or {}).items()}
        c['currencyNames'] = {str(k): v for k, v in (c.get('currencyNames') or {}).items()}
        c['raids'] = list((c.get('raids') or {}).values())
        self.db[key] = c

    def _save(self, dump):
        if self.file.exists():
            current = self.file.read_text('utf-8-sig')
            if current == dump:
                return
            try:
                json.loads(current)                  # back up only a valid file
                write_atomic(self.backup, current)
            except ValueError:
                pass
        write_atomic(self.file, dump)

    def _write_addon_data(self):
        addon = self.wow / 'Interface/AddOns/CharTracker'
        if not addon.is_dir():
            log.warning('Addon folder not found: %s', addon)
            return
        shared = {k: {f: v for f, v in c.items() if f not in ('bags', 'bank', 'icons', 'currencyNames')}
                  for k, c in self.db.items()}
        text = 'CharTrackerShared = ' + to_lua(shared) + '\n'
        target = addon / 'Data.lua'
        if not target.exists() or target.read_text('utf-8') != text:
            write_atomic(target, text)
