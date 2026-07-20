#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin" "$tmp/toolchain/bin"
mkdir -p "$tmp/cwd"
: >"$tmp/cwd/vendor.tar"
cat >"$tmp/bin/rustup" <<'EOF'
#!/bin/sh
set -eu
printf '%s\n' "$*" >>"$RUSTUP_LOG"
if [ "${EXPECT_RUSTUP_ENV-}" = 1 ]; then
    [ "${RUSTUP_HOME-}" = "$EXPECTED_RUSTUP_HOME" ]
    [ "${CARGO_HOME-}" = "$EXPECTED_CARGO_HOME" ]
fi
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
case "$*" in
    *build-vendored)
        if [ "${FAIL_VENDORED-}" = 1 ]; then
            exit 42
        fi
        ;;
esac
EOF
cat >"$tmp/bin/ischroot" <<'EOF'
#!/bin/sh
exit 1
EOF
chmod +x "$tmp/bin/rustup" "$tmp/bin/just" "$tmp/bin/ischroot"

export PATH="$tmp/bin:/usr/bin:/bin"
export RUSTUP_LOG="$tmp/rustup.log"
export RUSTC_PATH="$tmp/toolchain/bin/rustc"
export JUST_LOG="$tmp/just.log"

cd "$tmp/cwd"

db=$(env -u SUDO_USER -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER make -f "$root/debian/rules" -pn 2>&1)
printf '%s\n' "$db" | grep -Fx 'RUST_TOOLCHAIN := 1.93.0' >/dev/null
printf '%s\n' "$db" | grep -Fx "RUSTC := $RUSTC_PATH" >/dev/null
printf '%s\n' "$db" | grep -Fx "CARGO := $tmp/bin/rustup run 1.93.0 cargo" >/dev/null
! printf '%s\n' "$db" | grep -E 'RUSTC_(WRAPPER|WORKSPACE_WRAPPER)|RUSTUP_TOOLCHAIN=' >/dev/null
grep -Fx -- 'which --toolchain 1.93.0 rustc' "$RUSTUP_LOG" >/dev/null

mkdir -p "$tmp/sanitized-bin" "$tmp/build-user/.cargo/bin"
cp "$tmp/bin/rustup" "$tmp/build-user/.cargo/bin/rustup"
cp "$tmp/bin/just" "$tmp/sanitized-bin/just"
cat >"$tmp/sanitized-bin/getent" <<'EOF'
#!/bin/sh
set -eu
if [ "$#" -eq 2 ] && [ "$1" = passwd ] && [ "$2" = fixture-user ]; then
    printf 'fixture-user:x:1000:1000::%s:/bin/sh\n' "$SANITIZED_HOME"
    exit 0
fi
exit 2
EOF
chmod +x "$tmp/sanitized-bin/getent"
cat >"$tmp/sanitized-bin/id" <<'EOF'
#!/bin/sh
if [ "$#" -eq 1 ] && [ "$1" = -un ]; then
    printf 'root\n'
    exit 0
fi
exit 2
EOF
chmod +x "$tmp/sanitized-bin/id"
export SANITIZED_HOME="$tmp/build-user"
export EXPECTED_RUSTUP_HOME="$SANITIZED_HOME/.rustup"
export EXPECTED_CARGO_HOME="$SANITIZED_HOME/.cargo"
sanitized=$(env -u HOME -u RUSTC -u SUDO_USER -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER \
    SUDO_USER=fixture-user EXPECT_RUSTUP_ENV=1 PATH="$tmp/sanitized-bin:/usr/bin:/bin" \
    make -f "$root/debian/rules" -pn 2>&1)
printf '%s\n' "$sanitized" | grep -Fx "RUSTC := $RUSTC_PATH" >/dev/null
printf '%s\n' "$sanitized" | grep -Fx "CARGO := RUSTUP_HOME=$tmp/build-user/.rustup CARGO_HOME=$tmp/build-user/.cargo $tmp/build-user/.cargo/bin/rustup run 1.93.0 cargo" >/dev/null
grep -Fx -- 'which --toolchain 1.93.0 rustc' "$RUSTUP_LOG" >/dev/null

: >"$JUST_LOG"
env -u HOME -u RUSTC -u SUDO_USER -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER \
    SUDO_USER=fixture-user EXPECT_RUSTUP_ENV=1 PATH="$tmp/sanitized-bin:/usr/bin:/bin" \
    make -f "$root/debian/rules" override_dh_auto_install
grep -Fx "RUSTC=$RUSTC_PATH" "$JUST_LOG" >/dev/null
grep -Fx "ARGS=cargo=RUSTUP_HOME=$tmp/build-user/.rustup CARGO_HOME=$tmp/build-user/.cargo $tmp/build-user/.cargo/bin/rustup run 1.93.0 cargo rootdir=debian/cosmic-session install" "$JUST_LOG" >/dev/null

: >"$JUST_LOG"
empty_cargo=$(env -u HOME -u RUSTC -u SUDO_USER -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER \
    SUDO_USER=fixture-user EXPECT_RUSTUP_ENV=1 CARGO= PATH="$tmp/sanitized-bin:/usr/bin:/bin" \
    make -f "$root/debian/rules" -pn 2>&1)
printf '%s\n' "$empty_cargo" | grep -Fx "CARGO := RUSTUP_HOME=$tmp/build-user/.rustup CARGO_HOME=$tmp/build-user/.cargo $tmp/build-user/.cargo/bin/rustup run 1.93.0 cargo" >/dev/null
env -u HOME -u RUSTC -u SUDO_USER -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER \
    SUDO_USER=fixture-user EXPECT_RUSTUP_ENV=1 CARGO= PATH="$tmp/sanitized-bin:/usr/bin:/bin" \
    make -f "$root/debian/rules" override_dh_auto_install
grep -Fx "CARGO=RUSTUP_HOME=$tmp/build-user/.rustup CARGO_HOME=$tmp/build-user/.cargo $tmp/build-user/.cargo/bin/rustup run 1.93.0 cargo" "$JUST_LOG" >/dev/null
grep -Fx "ARGS=cargo=RUSTUP_HOME=$tmp/build-user/.rustup CARGO_HOME=$tmp/build-user/.cargo $tmp/build-user/.cargo/bin/rustup run 1.93.0 cargo rootdir=debian/cosmic-session install" "$JUST_LOG" >/dev/null

: >"$JUST_LOG"
env -u HOME -u SUDO_USER -u USER LOGNAME=fixture-user EXPECT_RUSTUP_ENV=1 \
    PATH="$tmp/sanitized-bin:/usr/bin:/bin" \
    make -f "$root/debian/rules" override_dh_auto_install
grep -Fx "RUSTC=$RUSTC_PATH" "$JUST_LOG" >/dev/null
grep -Fx "ARGS=cargo=RUSTUP_HOME=$tmp/build-user/.rustup CARGO_HOME=$tmp/build-user/.cargo $tmp/build-user/.cargo/bin/rustup run 1.93.0 cargo rootdir=debian/cosmic-session install" "$JUST_LOG" >/dev/null

: >"$JUST_LOG"
env -u SUDO_USER RUSTC_WRAPPER=/bad/wrapper RUSTC_WORKSPACE_WRAPPER=/bad/wrapper \
    make -f "$root/debian/rules" override_dh_auto_build
grep -Fx 'RUSTC_WRAPPER=unset' "$JUST_LOG" >/dev/null
grep -Fx 'RUSTC_WORKSPACE_WRAPPER=unset' "$JUST_LOG" >/dev/null
! grep -F '/bad/wrapper' "$JUST_LOG" >/dev/null

env -u SUDO_USER -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER make -f "$root/debian/rules" \
    override_dh_auto_clean override_dh_auto_build override_dh_auto_install
grep -Fx "RUSTC=$RUSTC_PATH" "$JUST_LOG" >/dev/null
grep -Fx 'RUSTC_WRAPPER=unset' "$JUST_LOG" >/dev/null
grep -Fx 'RUSTC_WORKSPACE_WRAPPER=unset' "$JUST_LOG" >/dev/null
grep -Fx "ARGS=cargo=$tmp/bin/rustup run 1.93.0 cargo vendor" "$JUST_LOG" >/dev/null
grep -Fx "ARGS=cargo=$tmp/bin/rustup run 1.93.0 cargo build-vendored" "$JUST_LOG" >/dev/null
grep -Fx "ARGS=cargo=$tmp/bin/rustup run 1.93.0 cargo rootdir=debian/cosmic-session install" "$JUST_LOG" >/dev/null

: >"$JUST_LOG"
if env -u SUDO_USER -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER \
    FAIL_VENDORED=1 make -f "$root/debian/rules" override_dh_auto_build; then
    exit 1
fi
! grep -Fx "ARGS=cargo=$tmp/bin/rustup run 1.93.0 cargo" "$JUST_LOG" >/dev/null
grep -Fx "ARGS=cargo=$tmp/bin/rustup run 1.93.0 cargo build-vendored" "$JUST_LOG" >/dev/null

rm -f "$tmp/cwd/vendor.tar"
: >"$JUST_LOG"
env -u SUDO_USER -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER \
    make -f "$root/debian/rules" override_dh_auto_build
grep -Fx "ARGS=cargo=$tmp/bin/rustup run 1.93.0 cargo" "$JUST_LOG" >/dev/null
! grep -F 'build-vendored' "$JUST_LOG" >/dev/null
: >"$tmp/cwd/vendor.tar"

explicit=$(env -u SUDO_USER -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER \
    RUSTC=/custom/compiler make -f "$root/debian/rules" -pn 2>&1)
printf '%s\n' "$explicit" | grep -Fx "CARGO := $tmp/bin/rustup run 1.93.0 cargo" >/dev/null
printf '%s\n' "$explicit" | grep -Fx 'RUSTC = /custom/compiler' >/dev/null

: >"$JUST_LOG"
env -u SUDO_USER -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER \
    RUSTC=/custom/compiler make -f "$root/debian/rules" override_dh_auto_install
grep -Fx 'RUSTC=/custom/compiler' "$JUST_LOG" >/dev/null
grep -Fx "ARGS=cargo=$tmp/bin/rustup run 1.93.0 cargo rootdir=debian/cosmic-session install" "$JUST_LOG" >/dev/null

explicit_cargo=$(env -u SUDO_USER -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER \
    CARGO='custom-cargo' make -f "$root/debian/rules" -pn 2>&1)
printf '%s\n' "$explicit_cargo" | grep -Fx 'CARGO = custom-cargo' >/dev/null
env -u SUDO_USER -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER CARGO='custom-cargo' \
    make -f "$root/debian/rules" override_dh_auto_clean override_dh_auto_build override_dh_auto_install
grep -Fx 'ARGS=cargo=custom-cargo vendor' "$JUST_LOG" >/dev/null
grep -Fx 'ARGS=cargo=custom-cargo build-vendored' "$JUST_LOG" >/dev/null
grep -Fx 'ARGS=cargo=custom-cargo rootdir=debian/cosmic-session install' "$JUST_LOG" >/dev/null

cat >"$tmp/bin/rustup" <<'EOF'
#!/bin/sh
exit 1
EOF
fallback=$(env -u SUDO_USER -u RUSTC -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER make -f "$root/debian/rules" -pn 2>&1)
printf '%s\n' "$fallback" | grep -Fx 'CARGO := cargo' >/dev/null
: >"$JUST_LOG"
env -u SUDO_USER -u RUSTC -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER make -f "$root/debian/rules" \
    override_dh_auto_install >/dev/null
grep -Fx 'ARGS=cargo=cargo rootdir=debian/cosmic-session install' "$JUST_LOG" >/dev/null
grep -Fx 'RUSTC=unset' "$JUST_LOG" >/dev/null

command_line_rustc=$(env -u SUDO_USER -u RUSTC_WRAPPER -u RUSTC_WORKSPACE_WRAPPER \
    RUSTC=/custom/compiler make -f "$root/debian/rules" -pn 2>&1)
printf '%s\n' "$command_line_rustc" | grep -Fx 'CARGO := cargo' >/dev/null
printf '%s\n' "$command_line_rustc" | grep -Fx 'RUSTC = /custom/compiler' >/dev/null

echo 'packaging toolchain regression: PASS'
