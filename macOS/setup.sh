#!/usr/bin/env bash
# setup.sh
# Installs prerequisites and runs the Ansible playbook
#
# Usage: ./setup.sh [-v] [-e git_email] [-n git_name] [-p] [-c] [playbook_file]
#   -v              Enable verbose output (can be repeated for more verbosity)
#   -e git_email    Specify Git user email
#   -n git_name     Specify Git user name
#   -p              Install prerequisites only (Homebrew and Ansible), don't run Ansible playbook
#   -c              CI mode: skip interactive sudo prompts (assumes passwordless sudo)
#   playbook_file   Optional playbook file name (defaults to setup.yaml)

# Exit on error, on unset variables, and on failures anywhere in a pipeline
set -euo pipefail

# Initialize verbosity level as empty
VERBOSITY=""
GIT_EMAIL=""
GIT_NAME=""
PREREQS_ONLY=false
CI_MODE=false

# Parse command line arguments
while getopts "ve:n:pc" opt; do
  case $opt in
    v)
      # Count the number of 'v's to determine verbosity level
      if [[ -z "$VERBOSITY" ]]; then
        VERBOSITY="-v"
      elif [[ "$VERBOSITY" = "-v" ]]; then
        VERBOSITY="-vv"
      elif [[ "$VERBOSITY" = "-vv" ]]; then
        VERBOSITY="-vvv"
      fi
      ;;
    e)
      # Git email parameter
      GIT_EMAIL="$OPTARG"
      ;;
    n)
      # Git name parameter
      GIT_NAME="$OPTARG"
      ;;
    p)
      # Prerequisites only mode
      PREREQS_ONLY=true
      ;;
    c)
      # CI mode: skip interactive sudo prompts
      CI_MODE=true
      ;;
    \?)
      echo "Invalid option: -${OPTARG:-}" >&2
      exit 1
      ;;
  esac
done

# Reset argument pointer
shift $((OPTIND-1))

# Check for optional YAML file argument
PLAYBOOK_FILE=${1:-setup.yaml}

# Create a timestamp for the log file
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LOG_FILE="setup_${TIMESTAMP}.txt"

# Inform user about logging
echo "Logging all output to: $LOG_FILE"
echo "Setup started at $(date)" | tee -a "$LOG_FILE"

# Function to log commands and their output
run_and_log() {
  echo "$ $*" | tee -a "$LOG_FILE"
  "$@" 2>&1 | tee -a "$LOG_FILE"
  return "${PIPESTATUS[0]}"
}

# Where the sudo password is kept while the Homebrew casks install
KEYCHAIN_SERVICE="ansible-devmachinesetup-temp"
KEYCHAIN_ACCOUNT="sudo-password"

# Function to clean up before exit
cleanup() {
  # Keep going past a failed command (such as a log write after the terminal
  # has closed), and remove the password before anything else.
  set +e

  if [[ "$CI_MODE" != true ]]; then
    # The playbook has normally removed both of these already, after the casks
    if [[ -n "${ASKPASS_SCRIPT:-}" ]]; then
      rm -f "$ASKPASS_SCRIPT"
    fi
    if security find-generic-password -s "$KEYCHAIN_SERVICE" -a "$KEYCHAIN_ACCOUNT" >/dev/null 2>&1; then
      if security delete-generic-password -s "$KEYCHAIN_SERVICE" -a "$KEYCHAIN_ACCOUNT" >/dev/null 2>&1; then
        echo "Removed password from keychain" | tee -a "$LOG_FILE"
      else
        echo "Warning: Failed to remove password from keychain" | tee -a "$LOG_FILE"
      fi
    fi

    # Kill the sudo refresh process if it exists
    if [[ -n "${SUDO_KEEP_ALIVE_PID:-}" ]]; then
      kill "$SUDO_KEEP_ALIVE_PID" >/dev/null 2>&1
    fi
  fi

  echo "Cleanup complete." | tee -a "$LOG_FILE"
}

# Store the sudo password in the keychain, and create the askpass helper that
# lets Homebrew casks read it
store_sudo_password() {
  # Overwrite any existing item. Feed the command to security's interactive
  # mode over stdin: passing the password to -w as a command-line argument
  # would expose it to every local process (via ps) while the command runs.
  # security -i tokenizes like a shell, so escape backslashes and double
  # quotes to round-trip the password intact.
  security delete-generic-password -s "$KEYCHAIN_SERVICE" -a "$KEYCHAIN_ACCOUNT" >/dev/null 2>&1 || true
  printf 'add-generic-password -s "%s" -a "%s" -w "%s"\n' \
    "$KEYCHAIN_SERVICE" "$KEYCHAIN_ACCOUNT" \
    "$(printf '%s' "$SUDO_PASSWORD" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')" | security -i

  # Do not export the path: it would let every child process of this script
  # get the password. The commands that need it are given it by name.
  ASKPASS_SCRIPT=$(mktemp)
  chmod 700 "$ASKPASS_SCRIPT"
  cat > "$ASKPASS_SCRIPT" << EOF
#!/bin/sh
security find-generic-password -s "$KEYCHAIN_SERVICE" -a "$KEYCHAIN_ACCOUNT" -w
EOF
}

if [[ "$CI_MODE" = true ]]; then
  echo "CI mode: using passwordless sudo" | tee -a "$LOG_FILE"
  SUDO_PASSWORD=""
else
  # Prompt for sudo password once
  read -rs -p "Enter sudo password: " SUDO_PASSWORD
  echo
fi

# Clean up on exit, before the password is stored anywhere. The signal traps
# exit, which runs the EXIT trap; without that the script would carry on.
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

if [[ "$CI_MODE" != true ]]; then
  # Check the password before storing it; sudo -k drops any cached
  # credentials, which would let a mistyped one pass
  sudo -k
  if ! printf '%s\n' "$SUDO_PASSWORD" | sudo -S -v; then
    echo "Error: sudo did not accept the password" | tee -a "$LOG_FILE" >&2
    exit 1
  fi
  store_sudo_password

  # Start background process to keep sudo alive and store its PID
  ( while true; do sudo -n true; sleep 15; done ) 2>/dev/null &
  SUDO_KEEP_ALIVE_PID=$!
fi

# Install Homebrew if not already installed
if [[ -x "/opt/homebrew/bin/brew" ]]; then
  echo "Homebrew already installed." | tee -a "$LOG_FILE"
else
  echo "Installing Homebrew..." | tee -a "$LOG_FILE"
  # Use NONINTERACTIVE to avoid prompts during Homebrew installation
  NONINTERACTIVE=1 SUDO_ASKPASS="${ASKPASS_SCRIPT:-}" /bin/bash \
    -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" 2>&1 | tee -a "$LOG_FILE"
  # shellcheck disable=SC2016
  (echo; echo 'eval "$(/opt/homebrew/bin/brew shellenv)"') >> ~/.zprofile
  # shellcheck disable=SC2016
  (echo; echo 'eval "$(/opt/homebrew/bin/brew shellenv)"') >> ~/.bash_profile
fi

# Ensure Homebrew is on the PATH
eval "$(/opt/homebrew/bin/brew shellenv)"

# Install Ansible using Homebrew
echo "Installing Ansible via Homebrew..." | tee -a "$LOG_FILE"
run_and_log brew install ansible

# Check if we're in "prereqs only" mode
if [[ "$PREREQS_ONLY" = true ]]; then
  echo "Prerequisites installation complete." | tee -a "$LOG_FILE"
  echo "Skipping Ansible playbook execution as requested (-p flag)." | tee -a "$LOG_FILE"
  exit 0
fi

# Write the Ansible config for this run and point Ansible at it. Ansible does
# not search ~/.ansible/ for a config, so ANSIBLE_CONFIG is what gets it read.
# It replaces other config files rather than merging with them, so a config you
# already have (ANSIBLE_CONFIG or ~/.ansible.cfg) is left in charge. Ansible
# would prefer ./ansible.cfg to ~/.ansible.cfg, so ANSIBLE_CONFIG is set either
# way: a config can run code with the sudo password, and other programs may save
# files to the working directory (~/Downloads, for one).
configure_ansible() {
  if [[ -n "${ANSIBLE_CONFIG:-}" || -f ~/.ansible.cfg ]]; then
    export ANSIBLE_CONFIG="${ANSIBLE_CONFIG:-$HOME/.ansible.cfg}"
    echo "Found your own Ansible config; using it instead of the setup defaults" | tee -a "$LOG_FILE"
    return
  fi

  # Create Ansible configuration directory if it doesn't exist
  mkdir -p ~/.ansible/

  # Configure Ansible logging and output
  cat > ~/.ansible/ansible.cfg << EOF
[defaults]
log_path = $PWD/$LOG_FILE
callback_result_format = yaml
display_skipped_hosts = True
display_ok_hosts = True
callbacks_enabled = profile_tasks
localhost_warning = False
deprecation_warnings = False

[callback_profile_tasks]
task_output_limit = 100
EOF
  export ANSIBLE_CONFIG="$HOME/.ansible/ansible.cfg"

  echo "Configured Ansible logging to: $LOG_FILE" | tee -a "$LOG_FILE"
}
configure_ansible

# Run the playbook with increased verbosity for better progress tracking
echo "Running Ansible playbook: $PLAYBOOK_FILE" | tee -a "$LOG_FILE"
if [[ -n "$VERBOSITY" ]]; then
  echo "Using verbosity level: $VERBOSITY" | tee -a "$LOG_FILE"
fi

# Check vars.yaml for git_user_email if not provided via command line
if [[ -z "$GIT_EMAIL" ]]; then
  # Check if git_user_email is defined in vars.yaml
  if grep -q "^git_user_email:" vars.yaml; then
    # Check if git_user_email is empty in vars.yaml
    EMAIL_VALUE=$(grep "^git_user_email:" vars.yaml | awk -F': ' '{print $2}' | xargs)
    if [[ -z "$EMAIL_VALUE" ]] || [[ "$EMAIL_VALUE" = '""' ]] || [[ "$EMAIL_VALUE" = "''" ]]; then
      echo "Note: Git email is not provided via command line and is empty in vars.yaml" | tee -a "$LOG_FILE"
      echo "Git email configuration will be skipped during setup" | tee -a "$LOG_FILE"
    fi
  else
    echo "Note: Git email is not provided via command line and not found in vars.yaml" | tee -a "$LOG_FILE"
    echo "Git email configuration will be skipped during setup" | tee -a "$LOG_FILE"
  fi
fi

# Build extra vars as JSON so values with spaces or quotes survive parsing
json_escape() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

EXTRA_VARS=""
if [[ -n "$GIT_EMAIL" ]]; then
  echo "Using provided Git email: $GIT_EMAIL" | tee -a "$LOG_FILE"
  EXTRA_VARS="\"git_user_email\": \"$(json_escape "$GIT_EMAIL")\""
fi
if [[ -n "$GIT_NAME" ]]; then
  echo "Using provided Git name: $GIT_NAME" | tee -a "$LOG_FILE"
  EXTRA_VARS="${EXTRA_VARS:+$EXTRA_VARS, }\"git_user_name\": \"$(json_escape "$GIT_NAME")\""
fi

# Pass the become password via file instead of the environment so child
# processes spawned by the playbook never inherit it. The askpass script
# is executable, so ansible-playbook runs it once at startup and uses its
# stdout (the password from the keychain) as the become password. The
# playbook also gets what it needs to let casks use the script and to
# remove it, with the keychain item, once they are installed.
BECOME_ARGS=()
if [[ "$CI_MODE" != true ]]; then
  BECOME_ARGS=(--become-password-file "$ASKPASS_SCRIPT")
  EXTRA_VARS="${EXTRA_VARS:+$EXTRA_VARS, }\"sudo_askpass\": \"$(json_escape "$ASKPASS_SCRIPT")\""
  EXTRA_VARS="$EXTRA_VARS, \"sudo_keychain_service\": \"$KEYCHAIN_SERVICE\""
  EXTRA_VARS="$EXTRA_VARS, \"sudo_keychain_account\": \"$KEYCHAIN_ACCOUNT\""
fi

if [[ -n "$EXTRA_VARS" ]]; then
  /opt/homebrew/bin/ansible-playbook $VERBOSITY ${BECOME_ARGS[@]+"${BECOME_ARGS[@]}"} \
    --extra-vars "{$EXTRA_VARS}" "$PLAYBOOK_FILE"
else
  /opt/homebrew/bin/ansible-playbook $VERBOSITY ${BECOME_ARGS[@]+"${BECOME_ARGS[@]}"} "$PLAYBOOK_FILE"
fi

echo "Setup complete." | tee -a "$LOG_FILE"
echo "Full log available at: $LOG_FILE" | tee -a "$LOG_FILE"
