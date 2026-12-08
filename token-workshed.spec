# -*- mode: python ; coding: utf-8 -*-
from pathlib import Path

from PyInstaller.utils.hooks import collect_data_files
from PyInstaller.utils.hooks import collect_submodules

_spec_file = globals().get("__file__", "")
ROOT_DIR = Path(_spec_file).resolve().parent if _spec_file else Path.cwd().resolve()
datas = []
hiddenimports = []
datas += collect_data_files('token_workshed_nextcore')
datas = [
    item for item in datas
    if 'ui_css_svg' not in Path(item[0]).parts
]
hiddenimports += collect_submodules('token_workshed_nextcore')
# SGLang and its backend dependencies live in the dedicated runtime venv. The
# desktop bundle must not package an independent MLX-LM inference path.
native_ui_binary = ROOT_DIR / 'native-ui' / 'target' / 'release' / 'token-workshed-native-ui'
if not native_ui_binary.exists():
    raise SystemExit(
        f'Missing native UI binary: {native_ui_binary}. '
        'Run `cd native-ui && cargo build --release` before building the app bundle.'
    )
binaries = [(str(native_ui_binary), '.')]


a = Analysis(
    ['scripts/token_workshed_app_entry.py'],
    pathex=[str(ROOT_DIR)],
    binaries=binaries,
    datas=datas,
    hiddenimports=hiddenimports,
    hookspath=[],
    hooksconfig={},
    runtime_hooks=[],
    excludes=[],
    noarchive=False,
    optimize=0,
)
pyz = PYZ(a.pure)

exe = EXE(
    pyz,
    a.scripts,
    [],
    exclude_binaries=True,
    name='workshed',
    debug=False,
    bootloader_ignore_signals=False,
    strip=False,
    upx=True,
    console=False,
    disable_windowed_traceback=False,
    argv_emulation=False,
    target_arch=None,
    codesign_identity=None,
    entitlements_file=None,
)
coll = COLLECT(
    exe,
    a.binaries,
    a.datas,
    strip=False,
    upx=True,
    upx_exclude=[],
    name='workshed',
)
app = BUNDLE(
    coll,
    name='Token Workshed 0.3.0.app',
    icon=None,
    bundle_identifier='com.taylorhe.tokenworkshed.workshed030',
    info_plist={
        'CFBundleName': 'Token Workshed 0.3.0',
        'CFBundleDisplayName': 'Token Workshed 0.3.0',
        'CFBundleShortVersionString': '0.3.0',
        'CFBundleVersion': '0.3.0',
        'LSMinimumSystemVersion': '14.0',
    },
)
