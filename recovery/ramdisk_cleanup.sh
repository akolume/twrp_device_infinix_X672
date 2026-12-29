#!/usr/bin/env bash
# Trim parts of the recovery ramdisk that TWRP does not use on X672.
# Runs from BOARD_RECOVERY_IMAGE_PREPARE, after the baseline ramdisk and the
# device recovery/root overlay have been assembled but before mkbootfs/gzip.
set -euo pipefail

ROOT="${1:?usage: ramdisk_cleanup.sh <recovery-root>}"
if [ ! -d "$ROOT" ]; then
    echo "[ramdisk-cleanup] recovery root not found: $ROOT" >&2
    exit 1
fi

remove_path() {
    local path="$1"
    local size="0"
    if [ -L "$path" ]; then
        size="$(stat -c%s "$path")"
        echo "[ramdisk-cleanup] removing $(basename "$path") symlink ($size bytes)"
        rm -f "$path"
    elif [ -f "$path" ]; then
        size="$(stat -c%s "$path")"
        echo "[ramdisk-cleanup] removing ${path#"$ROOT"/} ($size bytes)"
        rm -f "$path"
    elif [ -d "$path" ]; then
        size="$(du -sb "$path" | awk '{print $1}')"
        echo "[ramdisk-cleanup] removing ${path#"$ROOT"/}/ ($size bytes raw)"
        rm -rf "$path"
    fi
}

echo "[ramdisk-cleanup] root: $ROOT"
echo "[ramdisk-cleanup] before: $(du -sb "$ROOT" | awk '{print $1}') bytes raw, $(find "$ROOT" -type f | wc -l) files"

# TWRP renders its UI from /twres. The AOSP /res images and generated
# recovery_text_res PNGs are large and only needed by AOSP ScreenRecoveryUI.
remove_path "$ROOT/res"

# Optional shell/editor extras excluded in BoardConfig. Keep cleanup here as a
# guard in case a build rule installs one of them unconditionally.
remove_path "$ROOT/system/etc/nano"
remove_path "$ROOT/system/etc/terminfo"
remove_path "$ROOT/system/etc/init/nano.rc"
remove_path "$ROOT/system/etc/bash"
remove_path "$ROOT/sbin/bash"
remove_path "$ROOT/system/bin/nano"
remove_path "$ROOT/system/bin/bash"
remove_path "$ROOT/system/etc/init/lpdumpd.rc"
remove_path "$ROOT/system/etc/init/logd.rc"
remove_path "$ROOT/init.recovery.logd.rc"
remove_path "$ROOT/system/bin/logcat"
remove_path "$ROOT/system/bin/logd"
remove_path "$ROOT/system/usr/share/zoneinfo"

# TWRP does not use UBSan instrumentation, libxml2, or ICU in recovery. The
# workflow also drops ICU from the recovery variants; remove leftovers here as
# a guard and validate below that nothing still links against them.
for lib in \
    libandroidicu.so \
    libicuuc.so \
    libicui18n.so \
    libicuuc_stubdata.so \
    libxml2.so \
    libclang_rt.ubsan_standalone-aarch64-android.so; do
    remove_path "$ROOT/system/lib64/$lib"
done

# Verify that the trimmed ramdisk is still self-consistent: no remaining ELF
# may depend on a missing or removed library or reference the UBSan runtime.
# Soong's PATH interposer blocks readelf inside the build, so invoke the host
# binary directly instead of relying on PATH.
READELF=""
for candidate in /usr/bin/readelf /bin/readelf /usr/local/bin/readelf; do
    if [ -x "$candidate" ] && "$candidate" --version >/dev/null 2>&1; then
        READELF="$candidate"
        break
    fi
done
if [ -z "$READELF" ]; then
    echo "[ramdisk-cleanup] ERROR: usable host readelf not found" >&2
    exit 1
fi

declare -A have_libs=()
while IFS= read -r -d '' path; do
    have_libs["$(basename "$path")"]=1
done < <(find "$ROOT" \( -type f -o -type l \) -print0)

missing=0
missing_reported=0
forbidden=0
ubsan_refs=0
elf_count=0
while IFS= read -r -d '' file; do
    magic="$(od -An -tx1 -N4 "$file" | tr -d ' \n')"
    if [ "$magic" != "7f454c46" ]; then
        continue
    fi
    elf_count=$((elf_count + 1))
    if "$READELF" --dyn-syms -W "$file" 2>/dev/null | grep 'UND.*__ubsan_' >/dev/null; then
        echo "[ramdisk-cleanup] ERROR: ${file#"$ROOT"/} references __ubsan_* symbols" >&2
        ubsan_refs=$((ubsan_refs + 1))
    fi
    while IFS= read -r lib; do
        [ -n "$lib" ] || continue
        case "$lib" in
            libandroidicu.so|libicuuc.so|libicui18n.so|libicuuc_stubdata.so|libxml2.so|libclang_rt.ubsan_standalone-aarch64-android.so)
                echo "[ramdisk-cleanup] ERROR: ${file#"$ROOT"/} requires removed library $lib" >&2
                forbidden=$((forbidden + 1))
                ;;
            *)
                if [ -z "${have_libs[$lib]:-}" ]; then
                    missing=$((missing + 1))
                    if [ "$missing_reported" -lt 20 ]; then
                        echo "[ramdisk-cleanup] ERROR: ${file#"$ROOT"/} requires library not found in ramdisk: $lib" >&2
                        missing_reported=$((missing_reported + 1))
                    fi
                fi
                ;;
        esac
    done < <("$READELF" -d "$file" 2>/dev/null | sed -n 's/.*(NEEDED).*Shared library: \[\(.*\)\].*/\1/p')
done < <(find "$ROOT" -type f -print0)

if [ "$ubsan_refs" -ne 0 ] || [ "$forbidden" -ne 0 ] || [ "$missing" -ne 0 ]; then
    echo "[ramdisk-cleanup] ERROR: ELF dependency check failed (elf=$elf_count missing=$missing forbidden=$forbidden ubsan_refs=$ubsan_refs)" >&2
    exit 1
fi
echo "[ramdisk-cleanup] ELF dependency check passed for $elf_count ELF files"

# Keep TWRP repacker metadata in sync with the files that remain. TWRP's
# "install recovery ramdisk" path verifies ramdisk-files.sha256sum and feeds
# ramdisk-files.txt to cpio, so stale entries would break it.
LIST_TMP="$(mktemp)"
SUM_TMP="$(mktemp)"
trap 'rm -f "$LIST_TMP" "$SUM_TMP"' EXIT
touch "$ROOT/ramdisk-files.txt" "$ROOT/ramdisk-files.sha256sum"
(
    cd "$ROOT"
    find . | sed "s/.\///" | sed "/lib\/modules\//d" > "$LIST_TMP"
)
chmod 0644 "$LIST_TMP"
mv "$LIST_TMP" "$ROOT/ramdisk-files.txt"
(
    cd "$ROOT"
    find -type f | sed "s/.\/ramdisk-files.sha256sum//" | sed "/lib\/modules/d" | sed "/prop.default/d" | xargs sha256sum > "$SUM_TMP"
)
chmod 0644 "$SUM_TMP"
mv "$SUM_TMP" "$ROOT/ramdisk-files.sha256sum"
echo "[ramdisk-cleanup] refreshed ramdisk-files.txt and ramdisk-files.sha256sum"

echo "[ramdisk-cleanup] after: $(du -sb "$ROOT" | awk '{print $1}') bytes raw, $(find "$ROOT" -type f | wc -l) files"
echo "[ramdisk-cleanup] largest remaining files:"
find "$ROOT" -type f -printf '%s %P\n' | sort -nr | head -20 || true
