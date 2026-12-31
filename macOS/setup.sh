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

if [[ "$CI_MODE" = true ]]; then
  echo "CI mode: using passwordless sudo" | tee -a "$LOG_FILE"
  SUDO_PASSWORD=""
else
  # Prompt for sudo password once and store it securely
  read -rs -p "Enter sudo password: " SUDO_PASSWORD
  echo

  # Store password in keychain with a unique service name
  KEYCHAIN_SERVICE="ansible-devmachinesetup-temp"
  KEYCHAIN_ACCOUNT="sudo-password"

  # Store password in keychain (overwrite if exists). Feed the command to
  # security's interactive mode over stdin: passing the password to -w as a
  # command-line argument would expose it to every local process (via ps)
  # while the command runs. security -i tokenizes like a shell, so escape
  # backslashes and double quotes to round-trip the password intact.
  security delete-generic-password -s "$KEYCHAIN_SERVICE" -a "$KEYCHAIN_ACCOUNT" >/dev/null 2>&1 || true
  printf 'add-generic-password -s "%s" -a "%s" -w "%s"\n' \
    "$KEYCHAIN_SERVICE" "$KEYCHAIN_ACCOUNT" \
    "$(printf '%s' "$SUDO_PASSWORD" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')" | security -i

  # Create a temporary askpass script that retrieves the password from keychain
  ASKPASS_SCRIPT=$(mktemp)
  chmod 700 "$ASKPASS_SCRIPT"
  cat > "$ASKPASS_SCRIPT" << EOF
#!/bin/sh
security find-generic-password -s "$KEYCHAIN_SERVICE" -a "$KEYCHAIN_ACCOUNT" -w
EOF

  # Set SUDO_ASKPASS and other environment variables
  export SUDO_ASKPASS="$ASKPASS_SCRIPT"

  # For Homebrew
  export HOMEBREW_SUDO_ASKPASS="$ASKPASS_SCRIPT"

  # sudo with password
  printf '%s\n' "$SUDO_PASSWORD" | sudo -S -v
  # Start background process to keep sudo alive and store its PID
  ( while true; do sudo -n true; sleep 15; done ) 2>/dev/null &
  SUDO_KEEP_ALIVE_PID=$!
fi

# Function to clean up before exit
cleanup() {
  echo "Performing cleanup..." | tee -a "$LOG_FILE"

  if [[ "$CI_MODE" != true ]]; then
    # Kill the sudo refresh process if it exists
    if [[ -n "${SUDO_KEEP_ALIVE_PID:-}" ]]; then
      echo "Killing sudo keep alive process (PID: $SUDO_KEEP_ALIVE_PID)" | tee -a "$LOG_FILE"
      kill "$SUDO_KEEP_ALIVE_PID" >/dev/null 2>&1 || true
    fi

    # Unset environment variables
    unset SUDO_ASKPASS
    unset HOMEBREW_SUDO_ASKPASS

    # Remove the temporary askpass script
    if [[ -n "${ASKPASS_SCRIPT:-}" ]] && [[ -f "$ASKPASS_SCRIPT" ]]; then
      echo "Removing temporary askpass script: $ASKPASS_SCRIPT" | tee -a "$LOG_FILE"
      rm -f "$ASKPASS_SCRIPT"
      if [[ -f "$ASKPASS_SCRIPT" ]]; then
        echo "Warning: Failed to remove askpass script: $ASKPASS_SCRIPT" | tee -a "$LOG_FILE"
      else
        echo "Successfully removed askpass script" | tee -a "$LOG_FILE"
      fi
    fi

    # Remove password from keychain
    if [[ -n "${KEYCHAIN_SERVICE:-}" ]] && [[ -n "${KEYCHAIN_ACCOUNT:-}" ]]; then
      echo "Removing password from keychain..." | tee -a "$LOG_FILE"
      if security delete-generic-password -s "$KEYCHAIN_SERVICE" -a "$KEYCHAIN_ACCOUNT" >/dev/null 2>&1; then
        echo "Successfully removed password from keychain" | tee -a "$LOG_FILE"
      else
        echo "Warning: Failed to remove password from keychain" | tee -a "$LOG_FILE"
      fi
    fi
  fi
}

# Set up trap to ensure cleanup on exit
trap cleanup EXIT INT TERM

# Install Homebrew if not already installed
if [[ -x "/opt/homebrew/bin/brew" ]]; then
  echo "Homebrew already installed." | tee -a "$LOG_FILE"
else
  echo "Installing Homebrew..." | tee -a "$LOG_FILE"
  # Use NONINTERACTIVE to avoid prompts during Homebrew installation
  NONINTERACTIVE=1 /bin/bash \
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
# is executable, so ansible-playbook runs it and uses its stdout
# (the password from the keychain) as the become password.
BECOME_ARGS=()
if [[ "$CI_MODE" != true ]]; then
  BECOME_ARGS=(--become-password-file "$ASKPASS_SCRIPT")
fi

if [[ -n "$EXTRA_VARS" ]]; then
  /opt/homebrew/bin/ansible-playbook $VERBOSITY ${BECOME_ARGS[@]+"${BECOME_ARGS[@]}"} \
    --extra-vars "{$EXTRA_VARS}" "$PLAYBOOK_FILE"
else
  /opt/homebrew/bin/ansible-playbook $VERBOSITY ${BECOME_ARGS[@]+"${BECOME_ARGS[@]}"} "$PLAYBOOK_FILE"
fi

echo "Setup complete." | tee -a "$LOG_FILE"
echo "Full log available at: $LOG_FILE" | tee -a "$LOG_FILE"
