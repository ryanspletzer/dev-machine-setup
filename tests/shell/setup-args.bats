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
