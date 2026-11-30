
#!/usr/bin/env python3

import re
import subprocess
from pathlib import Path
from gi.repository import Gio, GLib

# Configuration
HOME = Path.home()
KEY = HOME / ".config/gsconnect/private.pem"
BASE = HOME / "Documents/Phone Storage"

STORAGE_PATHS = {
    "Internal Storage": "/storage/emulated/0",
    "SD Card": "/storage/0099-0600",
}

UNMOUNT_DELAY_MS = 1000
RETRY_DELAY_MS = 1000
MAX_UNMOUNT_ATTEMPTS = 10

# Track mounts currently being processed and active SSHFS processes.
pending = set()
active = {}


def log(message):
    print(message, flush=True)


def parse_sftp_uri(uri):
    match = re.search(
        r"^sftp://(?:[^@/]+@)?(\d{1,3}(?:\.\d{1,3}){3}):(\d+)",
        uri,
        re.IGNORECASE,
    )
    return match.groups() if match else None


def start_sshfs(ip, port):
    device = (ip, port)

    # Avoid duplicate SSHFS processes for the same device.
    if device in active:
        processes = active[device]
        if any(p.poll() is None for p in processes):
            log(f"SSHFS already running for {ip}:{port}")
            return

    processes = []

    for name, remote_path in STORAGE_PATHS.items():
        local_path = BASE / name
        local_path.mkdir(parents=True, exist_ok=True)

        # Do not mount over an existing mount point.
        if subprocess.run(
            ["mountpoint", "-q", str(local_path)]
        ).returncode == 0:
            log(f"Already mounted: {local_path}")
            continue

        command = [
            "sshfs",
            "-p", port,
            f"kdeconnect@{ip}:{remote_path}",
            str(local_path),
            "-o", f"ssh_command=ssh -i {KEY} "
                  "-o IdentitiesOnly=yes "
                  "-o PubkeyAcceptedKeyTypes=+ssh-rsa",
            "-o", "reconnect",
        ]

        log(f"Mounting {name}: {ip}:{remote_path}")

        try:
            process = subprocess.Popen(command)
            processes.append(process)
        except OSError as exc:
            log(f"Failed to start SSHFS for {name}: {exc}")

    if processes:
        active[device] = processes


def unmount_then_mount(uri, ip, port, attempt=1):
    result = subprocess.run(
        ["gio", "mount", "-u", uri],
        capture_output=True,
        text=True,
    )

    if result.returncode == 0:
        log(f"GVFS mount unmounted: {uri}")
        pending.discard(uri)
        start_sshfs(ip, port)
        return GLib.SOURCE_REMOVE

    error = (result.stderr or result.stdout).strip()

    if attempt < MAX_UNMOUNT_ATTEMPTS:
        log(
            f"Unmount attempt {attempt}/{MAX_UNMOUNT_ATTEMPTS} "
            f"failed: {error}. Retrying..."
        )
        GLib.timeout_add(
            RETRY_DELAY_MS,
            lambda: unmount_then_mount(uri, ip, port, attempt + 1),
        )
        return GLib.SOURCE_REMOVE

    log(f"Giving up unmounting {uri}: {error}")
    pending.discard(uri)
    return GLib.SOURCE_REMOVE


def handle_mount_added(_monitor, mount):
    try:
        uri = mount.get_root().get_uri()
    except Exception:
        return

    if not uri or not uri.lower().startswith("sftp://"):
        return

    parsed = parse_sftp_uri(uri)
    if not parsed:
        return

    ip, port = parsed

    if uri in pending:
        return

    pending.add(uri)
    log(f"Detected GSConnect SFTP mount: {ip}:{port}")

    # Allow GSConnect/GVFS to finish opening the mount.
    GLib.timeout_add(
        UNMOUNT_DELAY_MS,
        lambda: unmount_then_mount(uri, ip, port),
    )


def handle_mount_removed(_monitor, mount):
    try:
        uri = mount.get_root().get_uri()
    except Exception:
        return

    log(f"GVFS mount removed: {uri}")


def main():
    if not KEY.is_file():
        log(f"Warning: SSH private key not found: {KEY}")

    monitor = Gio.VolumeMonitor.get()
    monitor.connect("mount-added", handle_mount_added)
    monitor.connect("mount-removed", handle_mount_removed)

    # Handle any SFTP mounts that already exist at startup.
    for mount in monitor.get_mounts():
        handle_mount_added(monitor, mount)

    log("Watching for GSConnect SFTP mount events...")
    GLib.MainLoop().run()


if __name__ == "__main__":
    main()
