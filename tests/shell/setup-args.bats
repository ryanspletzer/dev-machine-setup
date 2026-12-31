#!/usr/bin/env bats
# Argument-handling tests for the four setup.sh entry points.
#
# Only code paths that exit before any system change are exercised:
# getopts validation (which runs before logging, sudo, or package
# installs), plus the pure json_escape helper extracted with sed so it
# can be tested without executing the rest of the script.

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
}

extract_json_escape() {
  sed -n '/^json_escape()/,/^}/p' "$REPO_ROOT/$1/setup.sh"
}

@test "macOS setup.sh rejects an invalid option" {
  run bash "$REPO_ROOT/macOS/setup.sh" -x
  [ "$status" -eq 1 ]
  [[ "$output" == *"Invalid option"* ]]
}

@test "ubuntu setup.sh rejects an invalid option" {
  run bash "$REPO_ROOT/ubuntu/setup.sh" -x
  [ "$status" -eq 1 ]
  [[ "$output" == *"Invalid option"* ]]
}

@test "debian setup.sh rejects an invalid option" {
  run bash "$REPO_ROOT/debian/setup.sh" -x
  [ "$status" -eq 1 ]
  [[ "$output" == *"Invalid option"* ]]
}

@test "fedora setup.sh rejects an invalid option" {
  run bash "$REPO_ROOT/fedora/setup.sh" -x
  [ "$status" -eq 1 ]
  [[ "$output" == *"Invalid option"* ]]
}

@test "every setup.sh fails when -e is missing its argument" {
  for platform in macOS ubuntu debian fedora; do
    run bash "$REPO_ROOT/$platform/setup.sh" -e
    [ "$status" -eq 1 ]
  done
}

@test "json_escape is defined identically on every platform" {
  extract_json_escape macOS > "$BATS_TEST_TMPDIR/macOS.sh"
  [ -s "$BATS_TEST_TMPDIR/macOS.sh" ]
  for platform in ubuntu debian fedora; do
    extract_json_escape "$platform" > "$BATS_TEST_TMPDIR/$platform.sh"
    diff "$BATS_TEST_TMPDIR/macOS.sh" "$BATS_TEST_TMPDIR/$platform.sh"
  done
}

@test "json_escape passes plain strings through unchanged" {
  source <(extract_json_escape ubuntu)
  [ "$(json_escape 'plain string')" = 'plain string' ]
  [ "$(json_escape "O'Brien")" = "O'Brien" ]
}

@test "json_escape escapes double quotes" {
  source <(extract_json_escape ubuntu)
  [ "$(json_escape 'CI "Test" User')" = 'CI \"Test\" User' ]
}

@test "json_escape escapes backslashes" {
  source <(extract_json_escape ubuntu)
  [ "$(json_escape 'a\b')" = 'a\\b' ]
}

@test "json_escape escapes backslashes before quotes (no double escaping)" {
  source <(extract_json_escape ubuntu)
  [ "$(json_escape '\"')" = '\\\"' ]
}

extract_configure_ansible() {
  sed -n '/^configure_ansible()/,/^}/p' "$REPO_ROOT/$1/setup.sh"
}

# Runs configure_ansible in a temp HOME and working directory, then prints the
# ANSIBLE_CONFIG that ansible-playbook would inherit.
run_configure_ansible() {
  cd "$BATS_TEST_TMPDIR" || return 1
  HOME="$BATS_TEST_TMPDIR" LOG_FILE="setup_test.txt" \
    bash -c 'source "$1"; configure_ansible >/dev/null; printenv ANSIBLE_CONFIG || true' \
    _ "$BATS_TEST_TMPDIR/configure.sh"
}

@test "configure_ansible is defined identically on every platform" {
  extract_configure_ansible macOS > "$BATS_TEST_TMPDIR/macOS.sh"
  [ -s "$BATS_TEST_TMPDIR/macOS.sh" ]
  for platform in ubuntu debian fedora; do
    extract_configure_ansible "$platform" > "$BATS_TEST_TMPDIR/$platform.sh"
    diff "$BATS_TEST_TMPDIR/macOS.sh" "$BATS_TEST_TMPDIR/$platform.sh"
  done
}

@test "configure_ansible exports ANSIBLE_CONFIG pointing at the file it writes" {
  extract_configure_ansible ubuntu > "$BATS_TEST_TMPDIR/configure.sh"
  unset ANSIBLE_CONFIG
  run run_configure_ansible
  [ "$status" -eq 0 ]
  [ "$output" = "$BATS_TEST_TMPDIR/.ansible/ansible.cfg" ]
  [ -f "$output" ]
}

@test "configure_ansible leaves a user's ANSIBLE_CONFIG alone" {
  extract_configure_ansible ubuntu > "$BATS_TEST_TMPDIR/configure.sh"
  export ANSIBLE_CONFIG="$BATS_TEST_TMPDIR/mine.cfg"
  run run_configure_ansible
  [ "$status" -eq 0 ]
  [ "$output" = "$BATS_TEST_TMPDIR/mine.cfg" ]
  [ ! -e "$BATS_TEST_TMPDIR/.ansible/ansible.cfg" ]
}

@test "configure_ansible defers to a user's ~/.ansible.cfg, even beside ./ansible.cfg" {
  extract_configure_ansible ubuntu > "$BATS_TEST_TMPDIR/configure.sh"
  unset ANSIBLE_CONFIG
  touch "$BATS_TEST_TMPDIR/.ansible.cfg" "$BATS_TEST_TMPDIR/ansible.cfg"
  run run_configure_ansible
  [ "$status" -eq 0 ]
  [ "$output" = "$BATS_TEST_TMPDIR/.ansible.cfg" ]
  [ ! -e "$BATS_TEST_TMPDIR/.ansible/ansible.cfg" ]
}

@test "configure_ansible ignores an ansible.cfg in the working directory" {
  extract_configure_ansible ubuntu > "$BATS_TEST_TMPDIR/configure.sh"
  unset ANSIBLE_CONFIG
  touch "$BATS_TEST_TMPDIR/ansible.cfg"
  run run_configure_ansible
  [ "$status" -eq 0 ]
  [ "$output" = "$BATS_TEST_TMPDIR/.ansible/ansible.cfg" ]
  [ -f "$output" ]
}

extract_run_playbook() {
  sed -n '/^run_playbook()/,/^}/p' "$REPO_ROOT/$1/setup.sh"
}

@test "run_playbook is defined identically on every Linux platform" {
  extract_run_playbook ubuntu > "$BATS_TEST_TMPDIR/ubuntu.sh"
  [ -s "$BATS_TEST_TMPDIR/ubuntu.sh" ]
  for platform in debian fedora; do
    extract_run_playbook "$platform" > "$BATS_TEST_TMPDIR/$platform.sh"
    diff "$BATS_TEST_TMPDIR/ubuntu.sh" "$BATS_TEST_TMPDIR/$platform.sh"
  done
}

@test "run_playbook passes the password on stdin only, and keeps the exit status" {
  source <(extract_run_playbook ubuntu)
  ansible-playbook() {
    echo "args: $*"
    echo "stdin: $(cat)"
    echo "in environment: $(env | grep -v '^GOOD=' | grep -cF "$GOOD")"
    return 4
  }
  CI_MODE=false
  export GOOD='p"a\s $x'
  SUDO_PASSWORD=$GOOD
  run run_playbook --extra-vars '{"a": "b c"}' setup.yaml
  [ "$status" -eq 4 ]
  [ "${lines[0]}" = 'args: --become-password-file - --extra-vars {"a": "b c"} setup.yaml' ]
  [ "${lines[1]}" = 'stdin: p"a\s $x' ]
  [ "${lines[2]}" = 'in environment: 0' ]
}

# Runs the part of macOS/setup.sh that takes, checks, and stores the password,
# then the commands in $2, with $1 typed at the prompt. sudo accepts only the
# password in $GOOD, and a directory stands in for the keychain.
run_macos_password_steps() {
  local stubs="$BATS_TEST_TMPDIR/stubs"
  mkdir -p "$stubs" "$BATS_TEST_TMPDIR/keychain" "$BATS_TEST_TMPDIR/tmp"
  cat > "$stubs/sudo" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  "-S -v") read -r typed; [ "$typed" = "$GOOD" ] ;;
esac
STUB
  cat > "$stubs/security" <<'STUB'
#!/usr/bin/env bash
item="$KEYCHAIN_DIR/item"
case "$1" in
  -i) # Take the quoted password and undo the backslash escapes, as security does
    read -r line; line=${line#*-w \"}
    printf '%s\n' "${line%\"}" | sed 's/\\\(.\)/\1/g' > "$item"; echo stored >> "$KEYCHAIN_DIR/log" ;;
  find-generic-password) [ -f "$item" ] || exit 44; [ "${!#}" != -w ] || cat "$item" ;;
  delete-generic-password) [ -f "$item" ] || exit 44; rm "$item" ;;
esac
STUB
  # Keeps the sudo refresh loop from holding the test open
  printf '#!/bin/sh\nexec /bin/sleep 0.1\n' > "$stubs/sleep"
  chmod +x "$stubs"/*
  {
    echo 'set -euo pipefail'
    sed -n '/^KEYCHAIN_SERVICE=/,/^# Install Homebrew if/p' "$REPO_ROOT/macOS/setup.sh"
    echo "$2"
  } > "$BATS_TEST_TMPDIR/steps.sh"
  printf '%s\n' "$1" | env -u SUDO_ASKPASS PATH="$stubs:$PATH" TMPDIR="$BATS_TEST_TMPDIR/tmp" \
    KEYCHAIN_DIR="$BATS_TEST_TMPDIR/keychain" CI_MODE=false LOG_FILE="$BATS_TEST_TMPDIR/log.txt" \
    bash "$BATS_TEST_TMPDIR/steps.sh"
}

assert_no_macos_password_left() {
  [ ! -e "$BATS_TEST_TMPDIR/keychain/item" ]
  [ -z "$(ls -A "$BATS_TEST_TMPDIR/tmp")" ]
}

@test "macOS never stores a password that sudo rejects" {
  export GOOD='right'
  run run_macos_password_steps 'wrong' 'echo "went on"'
  [ "$status" -eq 1 ]
  [[ "$output" == *"sudo did not accept the password"* ]]
  [[ "$output" != *"went on"* ]]
  [ ! -e "$BATS_TEST_TMPDIR/keychain/log" ]
  assert_no_macos_password_left
}

@test "macOS askpass helper returns the password, is not exported, and is removed on exit" {
  export GOOD='p"a\s $x'
  run run_macos_password_steps "$GOOD" \
    'echo "helper: $("$ASKPASS_SCRIPT")"; echo "exported: $(env | grep -c ASKPASS || true)"; exit 7'
  [ "$status" -eq 7 ]
  [[ "$output" == *'helper: p"a\s $x'* ]]
  [[ "$output" == *"exported: 0"* ]]
  assert_no_macos_password_left
}

@test "macOS removes the password and stops when the script is terminated" {
  export GOOD='right'
  run run_macos_password_steps 'right' 'kill -TERM $$; echo "went on"'
  [ "$status" -eq 143 ]
  [ -e "$BATS_TEST_TMPDIR/keychain/log" ]
  [[ "$output" != *"went on"* ]]
  assert_no_macos_password_left
}
