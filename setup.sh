#!/usr/bin/env bash
# Fedora setup script.
# Run from your normal user account with sudo:  sudo ./setup.sh
# Failures don't stop the script; they are logged to Errors.txt next to this file.

if [[ $EUID -ne 0 || -z "${SUDO_USER:-}" || "$SUDO_USER" == "root" ]]; then
    echo "[ERROR] Run this script with sudo from your normal user account: sudo ./setup.sh"
    exit 1
fi

shopt -s nullglob

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LINUX_DIR="$REPO_DIR/Linux"
COMMON_DIR="$REPO_DIR/Common"

USER_NAME="$SUDO_USER"
USER_ID="$(id -u "$USER_NAME")"
USER_HOME="$(getent passwd "$USER_NAME" | cut -d: -f6)"

ERROR_LOG="$REPO_DIR/Errors.txt"
echo "Setup run started $(date)" > "$ERROR_LOG"
chown "$USER_NAME": "$ERROR_LOG"
FAILED=0

# ---------------------------------------------------------------------
#  Helpers
# ---------------------------------------------------------------------

# Print an error and append it to Errors.txt
log_error() {
    echo "[ERROR] $1"
    echo "$1" >> "$ERROR_LOG"
    FAILED=$((FAILED + 1))
}

# Run a command; if it fails, log the given message and carry on
try() {
    local message="$1"
    shift
    if ! "$@"; then
        log_error "$message"
        return 1
    fi
}

# Run a command as the normal user (with access to their session bus,
# needed for systemctl --user, gsettings and dconf)
as_user() {
    sudo -u "$USER_NAME" env \
        HOME="$USER_HOME" \
        XDG_RUNTIME_DIR="/run/user/$USER_ID" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$USER_ID/bus" \
        "$@"
}

# Print the non-empty, non-comment lines of a list file
read_list() {
    sed -e 's/\r$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$1" | grep -v -e '^$' -e '^#'
}

# Copy the contents of a repo folder into a folder in the user's home
copy_to_home() {
    local src="$1" dest="$2"
    if [[ ! -d "$src" ]]; then
        log_error "[copy] Folder not found: $src"
        return
    fi
    echo "Copying $src -> $dest"
    if ! as_user mkdir -p "$dest"; then
        log_error "[copy] Could not create $dest"
        return
    fi
    try "[copy] Failed to copy $src to $dest" as_user cp -r "$src/." "$dest/"
}

# Copy a single repo file to a path in the user's home
copy_file_to_home() {
    local src="$1" dest="$2"
    if [[ ! -f "$src" ]]; then
        log_error "[copy] File not found: $src"
        return
    fi
    echo "Copying $src -> $dest"
    if ! as_user mkdir -p "$(dirname "$dest")"; then
        log_error "[copy] Could not create $(dirname "$dest")"
        return
    fi
    try "[copy] Failed to copy $src to $dest" as_user cp "$src" "$dest"
}

# =====================================================================
#  Step 1: Add repositories
# =====================================================================
echo
echo "===== Step 1/4: Adding repositories ====="

for repo in "$LINUX_DIR"/DNF/*.repo; do
    echo "Adding $(basename "$repo")"
    try "[repo] Failed to copy $(basename "$repo") to /etc/yum.repos.d/" \
        install -m 644 "$repo" /etc/yum.repos.d/
done

FEDORA_VERSION="$(rpm -E %fedora)"

echo "Adding RPM Fusion (free + nonfree)"
try "[repo] Failed to install RPM Fusion release packages" \
    dnf install -y \
    "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-$FEDORA_VERSION.noarch.rpm" \
    "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-$FEDORA_VERSION.noarch.rpm"

echo "Adding Terra"
try "[repo] Failed to install terra-release" \
    dnf install -y --nogpgcheck \
    --repofrompath "terra,https://repos.fyralabs.com/terra$FEDORA_VERSION" \
    terra-release

# =====================================================================
#  Step 2: Install packages
# =====================================================================
echo
echo "===== Step 2/4: Installing packages ====="

DNF_LIST="$LINUX_DIR/installedPrograms(dnf).txt"
if [[ -f "$DNF_LIST" ]]; then
    mapfile -t DNF_PACKAGES < <(read_list "$DNF_LIST")

    # Try everything in one go; if that fails, install one at a time so
    # each failing package is logged and the rest still get installed
    echo "Installing ${#DNF_PACKAGES[@]} packages (dnf)"
    if ! dnf install -y "${DNF_PACKAGES[@]}"; then
        echo
        echo "[WARN] Combined install failed. Installing packages one at a time..."
        for pkg in "${DNF_PACKAGES[@]}"; do
            echo
            echo "Installing $pkg (dnf)"
            try "[dnf] Failed to install $pkg" dnf install -y "$pkg"
        done
    fi
else
    log_error "[dnf] Package list not found: $DNF_LIST"
fi

FLATPAK_LIST="$LINUX_DIR/installedPrograms(flatpak).txt"
if [[ -f "$FLATPAK_LIST" ]]; then
    try "[flatpak] Failed to add the Flathub remote" \
        flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
    while IFS= read -r app; do
        echo
        echo "Installing $app (flatpak)"
        try "[flatpak] Failed to install $app" flatpak install -y --noninteractive flathub "$app"
    done < <(read_list "$FLATPAK_LIST")
else
    log_error "[flatpak] App list not found: $FLATPAK_LIST"
fi

# --- Kanata (latest GitHub release -> ~/.local/bin/kanata) ---
echo
echo "Installing kanata (latest release)"
KANATA_ZIP_URL="$(curl -fsSL https://api.github.com/repos/jtroo/kanata/releases/latest |
    python3 -c '
import json, sys
for asset in json.load(sys.stdin)["assets"]:
    if asset["name"] == "linux-binaries-x64.zip":
        print(asset["browser_download_url"])
' 2>/dev/null)"
if [[ -z "$KANATA_ZIP_URL" ]]; then
    log_error "[kanata] Could not find linux-binaries-x64.zip in the latest kanata release"
else
    kanata_zip="$(mktemp --suffix=.zip)"
    if curl -fsSL -o "$kanata_zip" "$KANATA_ZIP_URL"; then
        as_user mkdir -p "$USER_HOME/.local/bin"
        if python3 -c '
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z, open(sys.argv[2], "wb") as out:
    out.write(z.read("kanata_linux_x64"))
' "$kanata_zip" "$USER_HOME/.local/bin/kanata"; then
            chown "$USER_NAME": "$USER_HOME/.local/bin/kanata"
            chmod 755 "$USER_HOME/.local/bin/kanata"
            echo "Installed kanata from $KANATA_ZIP_URL"
        else
            log_error "[kanata] Failed to extract kanata_linux_x64 from $KANATA_ZIP_URL"
        fi
    else
        log_error "[kanata] Failed to download $KANATA_ZIP_URL"
    fi
    rm -f "$kanata_zip"
fi

# =====================================================================
#  Step 3: Copy files
# =====================================================================
echo
echo "===== Step 3/4: Copying files ====="

# --- Into your home folder ---
copy_to_home "$LINUX_DIR/Bash"     "$USER_HOME"
copy_to_home "$LINUX_DIR/Zsh"      "$USER_HOME"
copy_to_home "$LINUX_DIR/.config"  "$USER_HOME/.config"
copy_to_home "$LINUX_DIR/Scripts"  "$USER_HOME/Scripts"
copy_to_home "$LINUX_DIR/Services" "$USER_HOME/.config/systemd/user"

copy_file_to_home "$COMMON_DIR/kanata.kbd" "$USER_HOME/.config/kanata/kanata.kbd"
copy_file_to_home "$COMMON_DIR/custom.css" "$USER_HOME/.config/BeeperTexts/custom.css"
copy_file_to_home "$COMMON_DIR/vscode-settings.json"    "$USER_HOME/.config/Code - Insiders/User/settings.json"
copy_file_to_home "$COMMON_DIR/vscode-keybindings.json" "$USER_HOME/.config/Code - Insiders/User/keybindings.json"

# --- System files ---
GRUB_THEME_DIR="/usr/share/grub/themes/tela"
if [[ -d "$LINUX_DIR/GRUB" ]]; then
    echo "Copying $LINUX_DIR/GRUB -> $GRUB_THEME_DIR"
    if mkdir -p "$GRUB_THEME_DIR"; then
        try "[copy] Failed to copy GRUB theme to $GRUB_THEME_DIR" cp -r "$LINUX_DIR/GRUB/." "$GRUB_THEME_DIR/"
    else
        log_error "[copy] Could not create $GRUB_THEME_DIR"
    fi
else
    log_error "[copy] Folder not found: $LINUX_DIR/GRUB"
fi

KERNEL_HOOK="$LINUX_DIR/30-custom-title.install"
if [[ -f "$KERNEL_HOOK" ]]; then
    echo "Copying $KERNEL_HOOK -> /etc/kernel/install.d/"
    if mkdir -p /etc/kernel/install.d; then
        try "[copy] Failed to copy 30-custom-title.install to /etc/kernel/install.d/" \
            install -m 755 "$KERNEL_HOOK" /etc/kernel/install.d/
    else
        log_error "[copy] Could not create /etc/kernel/install.d"
    fi
else
    log_error "[copy] File not found: $KERNEL_HOOK"
fi

# --- uinput access for kanata ---
UINPUT_RULE="$LINUX_DIR/Kanata/99-uinput.rules"
UINPUT_MODULE="$LINUX_DIR/Kanata/uinput.conf"
if [[ -f "$UINPUT_RULE" ]]; then
    echo "Copying $UINPUT_RULE -> /etc/udev/rules.d/"
    try "[uinput] Failed to copy 99-uinput.rules to /etc/udev/rules.d/" \
        install -m 644 "$UINPUT_RULE" /etc/udev/rules.d/
else
    log_error "[uinput] File not found: $UINPUT_RULE"
fi
if [[ -f "$UINPUT_MODULE" ]]; then
    echo "Copying $UINPUT_MODULE -> /etc/modules-load.d/"
    try "[uinput] Failed to copy uinput.conf to /etc/modules-load.d/" \
        install -m 644 "$UINPUT_MODULE" /etc/modules-load.d/
else
    log_error "[uinput] File not found: $UINPUT_MODULE"
fi

echo "Adding $USER_NAME to the input and uinput groups"
try "[uinput] Failed to create the uinput group" groupadd -f -r uinput
try "[uinput] Failed to add $USER_NAME to the input and uinput groups" usermod -aG input,uinput "$USER_NAME"

# =====================================================================
#  Step 4: Apply settings
# =====================================================================
echo
echo "===== Step 4/4: Applying settings ====="

# --- VS Code extensions ---
echo
echo "--- VS Code extensions ---"
VSCODE_LIST="$COMMON_DIR/vscode-extensions.txt"
if ! command -v code-insiders >/dev/null 2>&1; then
    log_error "[vscode] code-insiders not found - VS Code extensions not installed"
elif [[ ! -f "$VSCODE_LIST" ]]; then
    log_error "[vscode] Extension list not found: $VSCODE_LIST"
else
    while IFS= read -r ext; do
        echo "Installing VS Code extension $ext"
        try "[vscode] Failed to install extension $ext" as_user code-insiders --install-extension "$ext"
    done < <(read_list "$VSCODE_LIST")
fi

# --- GNOME extensions: install, enable, load settings ---
echo
echo "--- GNOME extensions ---"
EXT_LIST="$LINUX_DIR/Extensions/enabled-extensions.txt"
if [[ -f "$EXT_LIST" ]]; then
    SHELL_VERSION="$(gnome-shell --version | grep -oE '[0-9]+' | head -n 1)"
    mapfile -t EXTENSIONS < <(read_list "$EXT_LIST")

    for uuid in "${EXTENSIONS[@]}"; do
        if [[ -d "$USER_HOME/.local/share/gnome-shell/extensions/$uuid" || -d "/usr/share/gnome-shell/extensions/$uuid" ]]; then
            echo "$uuid is already installed"
            continue
        fi

        echo "Installing GNOME extension $uuid"
        download_path="$(curl -fsSL "https://extensions.gnome.org/extension-info/?uuid=$uuid&shell_version=$SHELL_VERSION" |
            python3 -c 'import json, sys; print(json.load(sys.stdin)["download_url"])' 2>/dev/null)"
        if [[ -z "$download_path" ]]; then
            log_error "[gnome-ext] $uuid: no version found on extensions.gnome.org for GNOME Shell $SHELL_VERSION"
            continue
        fi

        zip_file="$(mktemp --suffix=.zip)"
        if curl -fsSL -o "$zip_file" "https://extensions.gnome.org$download_path"; then
            chown "$USER_NAME": "$zip_file"
            try "[gnome-ext] Failed to install $uuid" as_user gnome-extensions install --force "$zip_file"
        else
            log_error "[gnome-ext] Failed to download $uuid"
        fi
        rm -f "$zip_file"
    done

    # Add the extensions to GNOME's enabled list (takes effect after logging back in)
    current="$(as_user gsettings get org.gnome.shell enabled-extensions)"
    merged="$(python3 - "$current" "${EXTENSIONS[@]}" <<'EOF'
import ast, sys
current = sys.argv[1].removeprefix("@as").strip()
enabled = ast.literal_eval(current) if current else []
for uuid in sys.argv[2:]:
    if uuid not in enabled:
        enabled.append(uuid)
print(str(enabled))
EOF
)"
    if [[ -n "$merged" ]]; then
        echo "Enabling GNOME extensions"
        try "[gnome-ext] Failed to update the enabled-extensions list" \
            as_user gsettings set org.gnome.shell enabled-extensions "$merged"
    else
        log_error "[gnome-ext] Could not read the current enabled-extensions list"
    fi
else
    log_error "[gnome-ext] Extension list not found: $EXT_LIST"
fi

for conf in "$LINUX_DIR/Extensions/Extension Settings"/*.conf; do
    uuid="$(basename "$conf" .conf)"
    # The settings path is the part of the UUID before "@", except for these:
    case "$uuid" in
        just-perfection-desktop@just-perfection) name="just-perfection" ;;
        *) name="${uuid%%@*}" ;;
    esac
    echo "Loading settings for $uuid"
    try "[gnome-ext] Failed to load settings for $uuid" \
        as_user dconf load "/org/gnome/shell/extensions/$name/" < "$conf"
done

# --- Services ---
echo
echo "--- Services ---"
try "[service] systemctl --user daemon-reload failed" as_user systemctl --user daemon-reload
for unit in "$LINUX_DIR"/Services/*; do
    unit_name="$(basename "$unit")"
    # Started by BeeperReminders.timer only
    if [[ "$unit_name" == "BeeperReminders.service" ]]; then
        echo "Skipping $unit_name (runs via BeeperReminders.timer)"
        continue
    fi
    echo "Enabling $unit_name"
    try "[service] Failed to enable $unit_name" as_user systemctl --user enable "$unit_name"
done

# --- GRUB theme ---
echo
echo "--- GRUB theme ---"
GRUB_DEFAULTS="/etc/default/grub"
THEME_LINE="GRUB_THEME=\"$GRUB_THEME_DIR/theme.txt\""
if [[ -f "$GRUB_DEFAULTS" ]]; then
    if grep -q '^GRUB_THEME=' "$GRUB_DEFAULTS"; then
        sed -i "s|^GRUB_THEME=.*|$THEME_LINE|" "$GRUB_DEFAULTS"
    else
        echo "$THEME_LINE" >> "$GRUB_DEFAULTS"
    fi
    # Text-only output hides the theme, so comment it out
    sed -i 's/^GRUB_TERMINAL_OUTPUT=/#GRUB_TERMINAL_OUTPUT=/' "$GRUB_DEFAULTS"

    echo "Regenerating grub.cfg"
    try "[grub] grub2-mkconfig failed" grub2-mkconfig -o /boot/grub2/grub.cfg
else
    log_error "[grub] $GRUB_DEFAULTS not found"
fi

# =====================================================================
#  Done
# =====================================================================
echo
if [[ $FAILED -gt 0 ]]; then
    echo "[DONE] Setup finished with $FAILED error(s). See $ERROR_LOG"
else
    echo "[DONE] Setup finished with no errors."
fi

echo
read -r -p "A reboot is needed for some changes to take effect. Reboot now? [y/N] " answer
if [[ "$answer" =~ ^[Yy]$ ]]; then
    reboot
fi
