#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin" "$tmp/toolchain/bin"
cat >"$tmp/bin/rustup" <<'EOF'
#!/bin/sh
set -eu
printf '%s\n' "$*" >>"$RUSTUP_LOG"
if [ "$#" -eq 4 ] && [ "$1" = which ] && [ "$2" = --toolchain ] && [ "$3" = 1.93.0 ] && [ "$4" = rustc ]; then
    printf '%s\n' "$RUSTC_PATH"
    exit 0
fi
exit 1
EOF
cat >"$tmp/bin/just" <<'EOF'
#!/bin/sh
{
    printf 'RUSTC=%s\n' "${RUSTC-unset}"
    printf 'RUSTC_WRAPPER=%s\n' "${RUSTC_WRAPPER-unset}"
    printf 'RUSTC_WORKSPACE_WRAPPER=%s\n' "${RUSTC_WORKSPACE_WRAPPER-unset}"
    printf 'CARGO=%s\n' "${CARGO-unset}"
    printf 'ARGS=%s\n' "$*"
} >>"$JUST_LOG"
EOF
chmod +x "$tmp/bin/rustup" "$tmp/bin/just"

export PATH="$tmp/bin:/usr/bin:/bin"
export RUSTUP_LOG="$tmp/rustup.log"
export RUSTC_PATH="$tmp/toolchain/bin/rustc"
export JUST_LOG="$tmp/just.log"

cd "$root"

vendor_tar_created=false
if [ ! -e vendor.tar ]; then
    : >vendor.tar
    vendor_tar_created=true
fi
trap 'rm -rf "$tmp"; if $vendor_tar_created; then rm -f "$root/vendor.tar"; fi' EXIT

db=$(env -u SUDO_USER -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER make -f debian/rules -pn 2>&1)
printf '%s\n' "$db" | grep -F 'RUST_TOOLCHAIN := 1.93.0' >/dev/null
printf '%s\n' "$db" | grep -F "RUSTC := $RUSTC_PATH" >/dev/null
printf '%s\n' "$db" | grep -F "CARGO := $tmp/bin/rustup run 1.93.0 cargo" >/dev/null
! printf '%s\n' "$db" | grep -E 'RUSTC_(WRAPPER|WORKSPACE_WRAPPER)|RUSTUP_TOOLCHAIN=' >/dev/null
grep -F -- 'which --toolchain 1.93.0 rustc' "$RUSTUP_LOG" >/dev/null

env -u SUDO_USER -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER make -f debian/rules \
    override_dh_auto_clean override_dh_auto_build override_dh_auto_install
grep -F "RUSTC=$RUSTC_PATH" "$JUST_LOG" >/dev/null
grep -F 'RUSTC_WRAPPER=unset' "$JUST_LOG" >/dev/null
grep -F 'RUSTC_WORKSPACE_WRAPPER=unset' "$JUST_LOG" >/dev/null
! grep -F '/bad/wrapper' "$JUST_LOG" >/dev/null
grep -F "ARGS=cargo=$tmp/bin/rustup run 1.93.0 cargo vendor" "$JUST_LOG" >/dev/null
grep -F "ARGS=cargo=$tmp/bin/rustup run 1.93.0 cargo build-vendored" "$JUST_LOG" >/dev/null
grep -F "ARGS=cargo=$tmp/bin/rustup run 1.93.0 cargo rootdir=debian/cosmic-session install" "$JUST_LOG" >/dev/null

explicit=$(env -u SUDO_USER -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER CARGO='custom-cargo' make -f debian/rules -pn 2>&1)
printf '%s\n' "$explicit" | grep -F 'CARGO = custom-cargo' >/dev/null
env -u SUDO_USER -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER CARGO='custom-cargo' \
    make -f debian/rules override_dh_auto_clean override_dh_auto_build override_dh_auto_install
grep -F 'ARGS=cargo=custom-cargo vendor' "$JUST_LOG" >/dev/null
grep -F 'ARGS=cargo=custom-cargo build-vendored' "$JUST_LOG" >/dev/null
grep -F 'ARGS=cargo=custom-cargo rootdir=debian/cosmic-session install' "$JUST_LOG" >/dev/null

cat >"$tmp/bin/rustup" <<'EOF'
#!/bin/sh
exit 1
EOF
fallback=$(env -u SUDO_USER -u RUSTC -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER make -f debian/rules -pn 2>&1)
printf '%s\n' "$fallback" | grep -F 'CARGO := cargo' >/dev/null
: >"$JUST_LOG"
env -u SUDO_USER -u RUSTC -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER make -f debian/rules \
    override_dh_auto_install >/dev/null
grep -F 'ARGS=cargo=cargo rootdir=debian/cosmic-session install' "$JUST_LOG" >/dev/null
grep -F 'RUSTC=unset' "$JUST_LOG" >/dev/null

command_line_rustc=$(env -u SUDO_USER -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER \
    RUSTC=/custom/compiler make -f debian/rules -pn 2>&1)
printf '%s\n' "$command_line_rustc" | grep -F 'CARGO := cargo' >/dev/null
printf '%s\n' "$command_line_rustc" | grep -F 'RUSTC = /custom/compiler' >/dev/null

echo 'packaging toolchain regression: PASS'
