"""Settings and file locations."""
import json
import os
from pathlib import Path

DEFAULTS = {'wow_path': '', 'port': 8765, 'interval': 2}


def data_dir():
    base = os.environ.get('LOCALAPPDATA') or Path.home() / '.local/share'
    return Path(base) / 'CharTracker'


def load(folder, wow_path=None):
    """Reads config.json, fills in defaults and saves a new --wow path."""
    file = folder / 'config.json'
    saved = json.loads(file.read_text('utf-8-sig')) if file.exists() else {}
    config = {**DEFAULTS, **saved}
    if wow_path:
        config['wow_path'] = str(Path(wow_path).resolve())
    if config != saved:
        folder.mkdir(parents=True, exist_ok=True)
        file.write_text(json.dumps(config, ensure_ascii=False, indent=2), 'utf-8')
    return config
