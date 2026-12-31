# macOS Development Machine Setup

This directory contains Ansible automation scripts to set up a consistent development environment on macOS.
The automation installs and configures common development tools, applications, and settings to create a ready-to-use
development environment.

## Features

- 🍺 **Homebrew Package Management**: Installs Homebrew taps, casks, and formulae
- 🔧 **PowerShell Module Installation**: Sets up PowerShell modules for development
- 📦 **Python Package Management**: Installs Python CLI tools via uv
- 🧩 **Node.js Package Management**: Installs npm packages globally
- ⚙️ **.NET Global Tools**: Installs .NET global tools (when .NET SDK is available)
- 💻 **VS Code Extensions**: Configures VS Code with essential development extensions
- 🔄 **Git Setup**: Configures Git with user information and LFS support
- ⚙️ **macOS System Preferences**: Applies recommended macOS system preferences
- 🚀 **Custom Script Support**: Allows for additional customization via custom scripts

## Prerequisites

- macOS (works on both Intel and Apple Silicon)
- Internet connection
- Administrator (sudo) privileges

## System Compatibility

This setup has been tested and confirmed to work on:

- macOS Sequoia (15.x)

Some applications may require Rosetta 2, which can be installed automatically by setting `install_rosetta: true` in
`vars.yaml`.

## Quick Start

1. Get the script:

    ```zsh
    # Clone the repository if you haven't already
    git clone https://github.com/ryanspletzer/dev-machine-setup.git
    cd dev-machine-setup/macOS

    # Or copy the contents of the macOS directory to a new folder like ~/dev-machine-setup if you don't have git installed yet
    # cd ~/dev-machine-setup

    # Allow the setup.sh script to run
    chmod 700 ./setup.sh
    ```

2. Run the setup script:

    ```zsh
    # Run the script
    ./setup.sh -e "your.email@example.com"
    ```

## Setup Options

The `setup.sh` script accepts several options:

```zsh
Usage: ./setup.sh [-v] [-e git_email] [-n git_name] [-p] [-c] [playbook_file]
  -v              Enable verbose output (can be repeated for more verbosity, e.g. -vv or -vvv)
  -e git_email    Specify Git user email
  -n git_name     Specify Git user name
  -p              Install prerequisites only (Homebrew and Ansible), don't run Ansible playbook
  -c              CI mode: skip interactive sudo prompts (assumes passwordless sudo)
  playbook_file   Optional playbook file name (defaults to setup.yaml)
```

### Examples

- Basic installation with Git email:

  ```zsh
  ./setup.sh -e "your.email@example.com"
  ```

- Install with verbose output and custom Git name:

  ```zsh
  ./setup.sh -v -e "your.email@example.com" -n "Your Name"
  ```

- Install prerequisites only (Homebrew and Ansible):

  ```zsh
  ./setup.sh -p
  ```

- Use a custom playbook file:

  ```zsh
  ./setup.sh -e "your.email@example.com" custom_playbook.yaml
  ```

## Customization

### Modifying Installed Packages

Edit `vars.yaml` to customize which packages get installed:

#### Homebrew Packages

```yaml
# Homebrew taps (repositories)
homebrew_taps:
  - azure/bicep
  - azure/functions
  - hashicorp/tap

# GUI applications
homebrew_casks:
  - visual-studio-code
  - docker-desktop
  - iterm2

# Command-line tools
homebrew_formulae:
  - git
  - docker
  - python
```

#### Development Tools

```yaml
# PowerShell modules
powershell_modules:
  - AWS.Tools.Common
  - Terminal-Icons

# Python packages via pipx (empty on macOS; uv is available via Homebrew)
pipx_packages:

# Python CLI tools via uv
uv_tools:
  - poetry
  - black

# Node.js global packages
npm_global_packages:
  - aws-cdk
  - npmrc

# pnpm global packages (installed only if pnpm is present)
pnpm_global_packages:
  - aws-cdk

# bun global packages (installed only if bun is present)
bun_global_packages:
  - aws-cdk

# .NET global tools (requires .NET SDK)
dotnet_tools:
  - Amazon.Lambda.Tools

# VS Code extensions
vscode_extensions:
  - ms-vscode.powershell
  - github.copilot-chat
```

### macOS System Preferences

The setup automatically configures macOS with developer-friendly preferences:

- Show hidden files in Finder
- Enable path bar and status bar in Finder
- Disable warnings when changing file extensions
- Prevent .DS_Store file creation on network/USB volumes
- Set Finder to list view by default
- Configure Dock behavior (auto-hide, animation speed)
- Configure TextEdit to use plain text by default
- Configure trackpad settings

You can customize these settings by editing the `custom_commands_user` and `custom_commands_elevated` sections in
`vars.yaml`.

### Adding Custom Scripts

To add additional setup steps:

1. Create a custom script in the `examples/` directory or elsewhere
2. Set the `custom_script` variable in `vars.yaml` to point to your script
3. Make sure the script is executable (`chmod +x your_script.sh`)

## Components

- `setup.sh`: Main setup script that installs prerequisites and runs the Ansible playbook
- `setup.yaml`: Ansible playbook that performs the installation and configuration
- `vars.yaml`: Configuration variables defining what gets installed
- `examples/`: Directory containing example custom scripts

## 📚 Additional Resources

For comprehensive documentation and examples:

- [Complete Documentation](../docs/README.md) - Full project documentation
- [Design Principles](../docs/design-principles.md) - Understanding the philosophy
- [Troubleshooting Guide](../docs/troubleshooting.md) - Common issues and solutions
- [Architecture Overview](../docs/architecture.md) - How all the pieces fit together
- [Package Management Strategy](../docs/package-management.md) - Our approach to managing packages

## Notable Default Packages

The default setup includes a curated selection of popular development tools and applications:

### Developer Tools

- Docker
- Git and Git LFS
- Visual Studio Code
- .NET SDK
- Python, Node.js, Ruby, Go, Rust
- AWS CLI, Azure CLI, Terraform, Packer
- PowerShell
- Global npm packages (AWS CDK, npmrc)
- .NET global tools (Amazon Lambda Tools)

### Applications

- iTerm2
- git-credential-manager
- Docker Desktop

See `vars.yaml` for the complete list of installed packages.

## Ansible Tags

The playbook uses tags to allow selective execution of tasks:

- `system`: System-level tasks
  - `rosetta`: Rosetta 2 installation
- `homebrew`: All Homebrew-related tasks
  - `taps`: Only Homebrew taps
  - `casks`: Only Homebrew casks (applications)
  - `formulae`: Only Homebrew formulae (CLI tools)
- `powershell`: PowerShell module installation
- `pipx`: Python package installation via pipx
- `uv`: Python CLI tool installation via uv
- `npm`: Node.js package installation via npm
- `dotnet`: .NET global tools installation
- `vscode`: VS Code extension installation
- `cursor`: Cursor extension installation
- `git`: Git configuration tasks
- `macos`: macOS system preferences
  - `preferences`: macOS preference settings
  - `user-commands`: User-level commands
  - `elevated-commands`: Commands requiring sudo
- `custom`: Custom script execution

## Troubleshooting

- **Logs**: All installation logs are saved to a timestamped log file in the current directory.
  Ansible's playbook output goes there too, with results in YAML and a task timing summary.
  If you have your own Ansible config (`ANSIBLE_CONFIG` or `~/.ansible.cfg`),
  the script uses it instead, and those settings come from your file.
  An `ansible.cfg` in this directory is ignored unless you point `ANSIBLE_CONFIG` at it.
- **Verbosity**: Use the `-v` flag (can be repeated for more detail) to see more information during setup.
- **Failed Tasks**: You can safely rerun the setup script - it will skip already completed tasks.

## Security Notes

- The setup script keeps your sudo password in your login keychain while Homebrew casks install,
  so that they do not prompt for it.
  The playbook removes it right after the casks, and the script removes it on exit if the run stops earlier.
  Until then, other programs running as you can read it.
- After that, only Ansible holds the password, in memory.
  A custom command or script that installs a cask or calls `sudo` as you cannot get it from the script.
- The script only runs commands defined in the Ansible playbook or in your custom commands / custom script.

## Notes for Apple Silicon Macs

- Some applications require Rosetta 2. To install it, set `install_rosetta: true` in `vars.yaml`.
- Some Homebrew packages may have compatibility issues with Apple Silicon.
