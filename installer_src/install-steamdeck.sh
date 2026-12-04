#!/bin/sh
set -eu

# Am I Nima - Русификатор v1.10 (Steam Deck / Linux)
# Устанавливает NeoLoc.AmINima.dll и ресурсы русского перевода с безопасным откатом.

APP_ID="3224600"
GAME_EXE="Am I Nima.exe"
DATA_DIR="Am I Nima_Data"
DLL_NAME="NeoLoc.AmINima.dll"
ASM_NAME="NeoLoc.AmINima"
HOOK_NS="NeoLoc.AmINima"
HOOK_CLASS="RussianLocBootstrap"
HOOK_METHOD="Init"
LOC_SUBDIR="NeoLocRU"
BACKUP_DIR="ru_backup_orig"
MANIFEST_FILE="ru_manifest.json"
VERSION="1.10"

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
PAYLOAD_DIR="$SCRIPT_DIR/payload"

MODE="install"
GAME_DIR=""

usage() {
    cat <<EOF
Am I Nima - Русификатор v$VERSION (Steam Deck / Linux)

Использование:
  sh install-steamdeck.sh [путь_к_папке_игры]
  sh install-steamdeck.sh --uninstall [путь_к_папке_игры]
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --uninstall|-u)
            MODE="uninstall"
            shift
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            GAME_DIR="$1"
            shift
            ;;
    esac
done

is_valid_game_dir() {
    [ -n "$1" ] && [ -f "$1/$GAME_EXE" ] && [ -f "$1/$DATA_DIR/ScriptingAssemblies.json" ]
}

detect_game_dir() {
    if is_valid_game_dir "$GAME_DIR"; then
        printf "%s\n" "$GAME_DIR"
        return 0
    fi
    for cand in \
        "$HOME/.local/share/Steam/steamapps/common/Am I Nima" \
        "$HOME/.steam/steam/steamapps/common/Am I Nima" \
        "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/common/Am I Nima" \
        "/run/media/mmcblk0p1/steamapps/common/Am I Nima" \
        "$SCRIPT_DIR"
    do
        if is_valid_game_dir "$cand"; then
            printf "%s\n" "$cand"
            return 0
        fi
    done
    # Parse Steam libraryfolders.vdf
    for vdf in \
        "$HOME/.local/share/Steam/steamapps/libraryfolders.vdf" \
        "$HOME/.steam/steam/steamapps/libraryfolders.vdf" \
        "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/libraryfolders.vdf"
    do
        if [ -f "$vdf" ]; then
            paths="$(grep '"path"' "$vdf" 2>/dev/null | sed -E 's/.*"path"[[:space:]]+"([^"]+)".*/\1/' || true)"
            for lib in $paths; do
                cand="$lib/steamapps/common/Am I Nima"
                if is_valid_game_dir "$cand"; then
                    printf "%s\n" "$cand"
                    return 0
                fi
            done
        fi
    done
    return 1
}

RESOLVED_DIR="$(detect_game_dir || true)"
if ! is_valid_game_dir "$RESOLVED_DIR"; then
    echo "Ошибка: папка игры Am I Nima не найдена. Укажите путь аргументом: sh install-steamdeck.sh \"/путь/к/Am I Nima\"" >&2
    exit 1
fi

PYTHON_BIN=""
for p in python3 python; do
    if command -v "$p" >/dev/null 2>&1; then
        PYTHON_BIN="$p"
        break
    fi
done
if [ -z "$PYTHON_BIN" ]; then
    echo "Ошибка: требуется python3 (предустановлен на SteamOS и большинстве Linux)." >&2
    exit 1
fi

"$PYTHON_BIN" - "$MODE" "$RESOLVED_DIR" "$PAYLOAD_DIR" "$DATA_DIR" "$DLL_NAME" "$ASM_NAME" "$HOOK_NS" "$HOOK_CLASS" "$HOOK_METHOD" "$LOC_SUBDIR" "$BACKUP_DIR" "$MANIFEST_FILE" "$VERSION" <<'PY'
import hashlib, json, os, shutil, sys
from pathlib import Path

(
    _,
    mode,
    game_dir_s,
    payload_dir_s,
    data_dir_name,
    dll_name,
    asm_name,
    hook_ns,
    hook_class,
    hook_method,
    loc_subdir,
    backup_dir_name,
    manifest_name,
    version,
) = sys.argv

game_dir = Path(game_dir_s)
payload_dir = Path(payload_dir_s)
data_dir = game_dir / data_dir_name
backup_root = game_dir / backup_dir_name
manifest_path = backup_root / manifest_name

sa_rel = f"{data_dir_name}/ScriptingAssemblies.json"
ri_rel = f"{data_dir_name}/RuntimeInitializeOnLoads.json"
dll_rel = f"{data_dir_name}/Managed/{dll_name}"
loc_rel = f"{data_dir_name}/StreamingAssets/{loc_subdir}"


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def patch_sa(raw: str, add: bool) -> str:
    doc = json.loads(raw)
    names = list(doc.get("names", []))
    types = list(doc.get("types", []))
    out_n, out_t = [], []
    for n, t in zip(names, types):
        if n != dll_name:
            out_n.append(n)
            out_t.append(t)
    if add:
        out_n.append(dll_name)
        out_t.append(16)
    doc["names"] = out_n
    doc["types"] = out_t
    return json.dumps(doc, ensure_ascii=False, separators=(",", ":"))


def patch_ri(raw: str, add: bool) -> str:
    doc = json.loads(raw)
    root = [
        item for item in doc.get("root", [])
        if not (
            isinstance(item, dict)
            and item.get("assemblyName") == asm_name
            and item.get("className") == hook_class
            and item.get("methodName") == hook_method
        )
    ]
    if add:
        root.append({
            "assemblyName": asm_name,
            "nameSpace": hook_ns,
            "className": hook_class,
            "methodName": hook_method,
            "loadTypes": 0,
            "isUnityClass": False,
        })
    doc["root"] = root
    return json.dumps(doc, ensure_ascii=False, separators=(",", ":"))


def atomic_write(path: Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.parent / f".{path.name}.tmp"
    tmp.write_bytes(data)
    os.replace(tmp, path)


if mode == "install":
    thin_root = payload_dir / "files" / data_dir_name
    if (thin_root / "Managed" / dll_name).is_file() and (thin_root / "StreamingAssets" / loc_subdir).is_dir():
        src_dll = thin_root / "Managed" / dll_name
        src_loc = thin_root / "StreamingAssets" / loc_subdir
    else:
        src_dll = payload_dir / "Managed" / dll_name
        src_loc = payload_dir / "StreamingAssets" / loc_subdir
    if not src_dll.is_file() or not src_loc.is_dir():
        raise SystemExit(f"Ошибка: не найдена папка payload рядом со скриптом ({payload_dir}).")

    entries = {}
    if manifest_path.is_file():
        old = json.loads(manifest_path.read_text(encoding="utf-8"))
        entries = dict(old.get("entries", {}))

    backup_root.mkdir(parents=True, exist_ok=True)
    for rel, patcher in ((sa_rel, patch_sa), (ri_rel, patch_ri)):
        live_path = game_dir / rel
        bak_path = backup_root / rel
        live_bytes = live_path.read_bytes()
        live_sha = sha256_bytes(live_bytes)
        prev = entries.get(rel)
        if prev and bak_path.is_file() and live_sha == prev.get("patched_sha256"):
            # Re-install on our own patched file: keep original backup intact
            base_bytes = bak_path.read_bytes()
        else:
            # Fresh install OR Steam/other mod changed file: record clean pre-patch bytes (strip only our entry)
            stripped = patcher(live_bytes.decode("utf-8"), False).encode("utf-8")
            base_bytes = live_bytes if stripped == live_bytes else live_bytes
            atomic_write(bak_path, live_bytes)
        patched_bytes = patcher(live_bytes.decode("utf-8"), True).encode("utf-8")
        atomic_write(live_path, patched_bytes)
        entries[rel] = {
            "orig_sha256": sha256_bytes(bak_path.read_bytes()),
            "patched_sha256": sha256_bytes(patched_bytes),
        }

    dll_bytes = src_dll.read_bytes()
    atomic_write(game_dir / dll_rel, dll_bytes)
    dst_loc = game_dir / loc_rel
    if dst_loc.exists():
        shutil.rmtree(dst_loc)
    shutil.copytree(src_loc, dst_loc)

    manifest_doc = {
        "version": version,
        "dll": dll_rel,
        "loc_dir": loc_rel,
        "entries": entries,
    }
    atomic_write(manifest_path, json.dumps(manifest_doc, ensure_ascii=False, indent=2).encode("utf-8"))
    print(f"Готово: русификатор Am I Nima v{version} установлен в {game_dir}")
    print("")
    print("Страница игры, видео-демо и обновления: https://neoru-droid.github.io/games/am-i-nima/")
    print("Фиксы под патчи Steam:                  https://t.me/neoru_droid")

elif mode == "uninstall":
    if not manifest_path.is_file():
        raise SystemExit("Русификатор не установлен (резервная копия не найдена).")
    doc = json.loads(manifest_path.read_text(encoding="utf-8"))
    entries = doc.get("entries", {})
    for rel, patcher in ((sa_rel, patch_sa), (ri_rel, patch_ri)):
        live_path = game_dir / rel
        bak_path = backup_root / rel
        if not live_path.is_file():
            continue
        item = entries.get(rel, {})
        live_bytes = live_path.read_bytes()
        live_sha = sha256_bytes(live_bytes)
        if bak_path.is_file() and live_sha == item.get("patched_sha256"):
            bak_bytes = bak_path.read_bytes()
            if sha256_bytes(bak_bytes) == item.get("orig_sha256"):
                atomic_write(live_path, bak_bytes)
                continue
        # Anti-downgrade + coexistence: surgically strip ONLY our entry, preserving Steam patches or other mods!
        cleaned = patcher(live_bytes.decode("utf-8"), False).encode("utf-8")
        atomic_write(live_path, cleaned)

    dll_path = game_dir / dll_rel
    if dll_path.is_file():
        dll_path.unlink()
    loc_path = game_dir / loc_rel
    if loc_path.is_dir():
        shutil.rmtree(loc_path)
    shutil.rmtree(backup_root, ignore_errors=True)
    print(f"Готово: русификатор Am I Nima удалён из {game_dir}, оригинальные файлы восстановлены.")
PY
