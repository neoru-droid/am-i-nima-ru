#!/bin/sh
set -eu

# Am I Nima - Русификатор v1.17 (Steam Deck / Linux)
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
VERSION="1.17"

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
from __future__ import annotations
import hashlib, json, os, sys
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

game_dir = Path(game_dir_s).resolve()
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


def _try_rmdir(folder: Path) -> None:
    try:
        if not folder.is_symlink():
            folder.rmdir()
    except OSError:
        pass


def _assert_not_symlink(path: Path, label: str) -> None:
    if path.is_symlink():
        raise SystemExit(f"Отказ: обнаружена символическая ссылка ({label}): {path}")


def _validate_rel(rel: str) -> str | None:
    norm = rel.replace("\\", "/")
    if not norm or norm.startswith("/") or "\0" in norm or ":" in norm:
        return None
    parts = norm.split("/")
    if any(not p or p in (".", "..") for p in parts):
        return None
    return norm


def _safe_child(root: Path, rel: str) -> Path | None:
    norm = _validate_rel(rel)
    if norm is None:
        return None
    if root.is_symlink() or not root.is_dir():
        return None
    cur = root
    for part in norm.split("/"):
        cur = cur / part
        if cur.is_symlink():
            return None
    try:
        cur.resolve(strict=False).relative_to(root.resolve(strict=False))
    except ValueError:
        return None
    return cur


def _assert_chain_no_symlink(root: Path, rel: str) -> Path:
    norm = _validate_rel(rel)
    if norm is None:
        raise SystemExit(f"Отказ: небезопасный путь в манифесте: {rel!r}")
    _assert_not_symlink(root, str(root))
    cur = root
    for part in norm.split("/"):
        cur = cur / part
        _assert_not_symlink(cur, rel)
    try:
        cur.resolve(strict=False).relative_to(root.resolve(strict=False))
    except ValueError:
        raise SystemExit(f"Отказ: выход за пределы каталога в манифесте: {rel!r}")
    return cur


def _remove_owned_files(root: Path, owned_files: list[Path]) -> None:
    dirs: set[Path] = set()
    for fpath in owned_files:
        if fpath.is_file() and not fpath.is_symlink():
            fpath.unlink(missing_ok=True)
        cur = fpath.parent
        while cur != root and cur != cur.parent:
            dirs.add(cur)
            cur = cur.parent
    for folder in sorted(dirs, key=lambda p: len(p.parts), reverse=True):
        _try_rmdir(folder)
    _try_rmdir(root)


def _sync_owned_tree(src_root: Path, dst_root: Path, prev_files: dict[str, str]) -> dict[str, str]:
    _assert_not_symlink(dst_root, "целевой каталог ресурсов")
    new_files: dict[str, str] = {}
    dst_root.mkdir(parents=True, exist_ok=True)
    for src in sorted(src_root.rglob("*")):
        if src.is_symlink() or not src.is_file():
            continue
        rel = src.relative_to(src_root).as_posix()
        dst = _assert_chain_no_symlink(dst_root, rel)
        data = src.read_bytes()
        atomic_write(dst, data)
        new_files[rel] = sha256_bytes(data)
    stale: list[Path] = []
    for rel, expected_sha in prev_files.items():
        if rel in new_files:
            continue
        old_file = _safe_child(dst_root, rel)
        if old_file is not None and old_file.is_file() and sha256_bytes(old_file.read_bytes()) == expected_sha:
            stale.append(old_file)
    if stale:
        _remove_owned_files(dst_root, stale)
    return new_files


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

    _assert_not_symlink(backup_root, "каталог резервных копий")
    _assert_not_symlink(manifest_path, "манифест")
    _assert_chain_no_symlink(game_dir, sa_rel)
    _assert_chain_no_symlink(game_dir, ri_rel)
    _assert_chain_no_symlink(game_dir, dll_rel)
    _assert_chain_no_symlink(game_dir, loc_rel)

    entries = {}
    prev_loc_files: dict[str, str] = {}
    if manifest_path.is_file():
        old = json.loads(manifest_path.read_text(encoding="utf-8"))
        if not isinstance(old, dict):
            raise SystemExit("Отказ: повреждён формат манифеста.")
        entries = dict(old.get("entries", {}))
        raw_loc = old.get("loc_files")
        if isinstance(raw_loc, dict):
            prev_loc_files = {str(k): str(v) for k, v in raw_loc.items()}

    backup_root.mkdir(parents=True, exist_ok=True)
    for rel, patcher in ((sa_rel, patch_sa), (ri_rel, patch_ri)):
        live_path = _assert_chain_no_symlink(game_dir, rel)
        bak_path = _assert_chain_no_symlink(backup_root, rel)
        live_bytes = live_path.read_bytes()
        live_sha = sha256_bytes(live_bytes)
        live_text = live_bytes.decode("utf-8")
        prev = entries.get(rel)
        keep_existing_bak = bool(prev) and bak_path.is_file() and live_sha == prev.get("patched_sha256")
        if not keep_existing_bak:
            # Never store our own entry in the backup (reinstall over other mods or after a crash)
            stripped_text = patcher(live_text, False)
            has_our_entry = json.loads(stripped_text) != json.loads(live_text)
            atomic_write(bak_path, stripped_text.encode("utf-8") if has_our_entry else live_bytes)
        patched_bytes = patcher(live_text, True).encode("utf-8")
        atomic_write(live_path, patched_bytes)
        entries[rel] = {
            "orig_sha256": sha256_bytes(bak_path.read_bytes()),
            "patched_sha256": sha256_bytes(patched_bytes),
        }

    dll_bytes = src_dll.read_bytes()
    atomic_write(_assert_chain_no_symlink(game_dir, dll_rel), dll_bytes)
    dst_loc = _assert_chain_no_symlink(game_dir, loc_rel)
    loc_files = _sync_owned_tree(src_loc, dst_loc, prev_loc_files)

    manifest_doc = {
        "version": version,
        "dll": dll_rel,
        "dll_sha256": sha256_bytes(dll_bytes),
        "loc_dir": loc_rel,
        "loc_files": loc_files,
        "entries": entries,
    }
    atomic_write(manifest_path, json.dumps(manifest_doc, ensure_ascii=False, indent=2).encode("utf-8"))
    print(f"Готово: русификатор Am I Nima v{version} установлен в {game_dir}")
    print("")
    print("Страница игры, видео-демо и обновления: https://neoru-droid.com/games/am-i-nima/")
    print("Фиксы под патчи Steam:                  https://t.me/neoru_droid")

elif mode == "uninstall":
    _assert_not_symlink(backup_root, "каталог резервных копий")
    _assert_not_symlink(manifest_path, "манифест")
    dll_path = _assert_chain_no_symlink(game_dir, dll_rel)
    loc_path = _assert_chain_no_symlink(game_dir, loc_rel)

    if not manifest_path.is_file():
        if not dll_path.exists():
            print("Русификатор уже удалён (резервная копия не найдена).")
            raise SystemExit(0)
        raise SystemExit("Отказ: найден DLL без манифеста русификатора, удаление остановлено.")

    try:
        doc = json.loads(manifest_path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        raise SystemExit(f"Отказ: не удалось прочитать манифест ({exc}).")
    if not isinstance(doc, dict):
        raise SystemExit("Отказ: повреждён формат манифеста.")
    if doc.get("dll") != dll_rel or doc.get("loc_dir") != loc_rel:
        raise SystemExit("Отказ: несовпадение путей в манифесте.")
    entries = doc.get("entries")
    raw_loc = doc.get("loc_files")
    expected_dll_sha = str(doc.get("dll_sha256") or "").lower()
    if not isinstance(entries, dict) or not isinstance(raw_loc, dict) or not expected_dll_sha:
        raise SystemExit(
            "Отказ: манифест создан старой версией русификатора и не содержит контрольных сумм файлов. "
            f"Сначала выполните установку v{version} поверх (sh install-steamdeck.sh), затем повторите удаление. "
            "Никакие файлы не изменены."
        )

    # Preflight ALL owned paths, symlinks, and SHA-256 BEFORE modifying or deleting anything
    owned_baks: list[Path] = []
    restore_plan: list[tuple[Path, Path | None, dict, object]] = []
    for rel, patcher in ((sa_rel, patch_sa), (ri_rel, patch_ri)):
        live_path = _assert_chain_no_symlink(game_dir, rel)
        item = entries.get(rel)
        if not isinstance(item, dict) or not item.get("orig_sha256"):
            raise SystemExit(f"Отказ: в манифесте отсутствует запись для {rel}.")
        bak_path = _assert_chain_no_symlink(backup_root, rel) if backup_root.is_dir() else None
        if bak_path is not None and bak_path.exists():
            if not bak_path.is_file():
                raise SystemExit(f"Отказ: резервная копия не является обычным файлом: {rel}")
            if sha256_bytes(bak_path.read_bytes()) != str(item["orig_sha256"]).lower():
                raise SystemExit(f"Отказ: резервная копия изменена пользователем: {rel}")
            owned_baks.append(bak_path)
        restore_plan.append((live_path, bak_path, item, patcher))

    if dll_path.exists():
        if not dll_path.is_file():
            raise SystemExit("Отказ: DLL не является обычным файлом.")
        if sha256_bytes(dll_path.read_bytes()) != expected_dll_sha:
            raise SystemExit("Отказ: файл NeoLoc.AmINima.dll был изменён пользователем, удаление отменено.")

    owned_loc: list[Path] = []
    for rel_key, expected_sha in raw_loc.items():
        if not isinstance(expected_sha, str) or not expected_sha:
            raise SystemExit(f"Отказ: некорректная контрольная сумма для {rel_key!r}.")
        fp = _assert_chain_no_symlink(loc_path, str(rel_key)) if loc_path.exists() else None
        if fp is None and _validate_rel(str(rel_key)) is None:
            raise SystemExit(f"Отказ: небезопасный путь в манифесте: {rel_key!r}")
        if fp is not None and fp.exists():
            if not fp.is_file():
                raise SystemExit(f"Отказ: ресурс не является обычным файлом: {rel_key}")
            if sha256_bytes(fp.read_bytes()) != expected_sha.lower():
                raise SystemExit(f"Отказ: файл ресурса был изменён пользователем ({rel_key}), удаление отменено.")
            owned_loc.append(fp)

    # Apply restores and manifest-only deletions after full preflight succeeded
    for live_path, bak_path, item, patcher in restore_plan:
        if not live_path.is_file():
            continue
        live_bytes = live_path.read_bytes()
        live_sha = sha256_bytes(live_bytes)
        if bak_path is not None and bak_path.is_file() and live_sha == str(item.get("patched_sha256") or "").lower():
            atomic_write(live_path, bak_path.read_bytes())
            continue
        # Anti-downgrade + coexistence: surgically strip ONLY our entry, preserving Steam patches or other mods!
        cleaned = patcher(live_bytes.decode("utf-8"), False).encode("utf-8")
        atomic_write(live_path, cleaned)

    if dll_path.is_file():
        dll_path.unlink()

    if loc_path.is_dir():
        _remove_owned_files(loc_path, owned_loc)

    if backup_root.is_dir():
        owned_baks.append(manifest_path)
        _remove_owned_files(backup_root, owned_baks)
    print(f"Готово: русификатор Am I Nima удалён из {game_dir}, оригинальные файлы восстановлены.")
PY
