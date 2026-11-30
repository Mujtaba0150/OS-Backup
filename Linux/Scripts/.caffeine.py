
#!/usr/bin/env python3

import os
import sys
import signal
import subprocess
import tempfile
import shutil
from pathlib import Path

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")

from gi.repository import Gtk, Adw, GLib, GLibUnix


# Configuration
SCHEMA_DIR = str(
    Path.home() / ".local/share/gnome-shell/extensions/"
    "caffeine@patapon.info/schemas"
)

CAFFEINE_SCHEMA = "org.gnome.shell.extensions.caffeine"
CAFFEINE_KEY = "cli-toggle"

LOCK_SCHEMA = "org.gnome.desktop.screensaver"
LOCK_KEY = "lock-delay"

BLANK_SCHEMA = "org.gnome.desktop.session"
BLANK_KEY = "idle-delay"

MAX_DELAY = 864000
DEFAULT_DELAY = 120
DEFAULT_BLANK_DELAY = 60


class CaffeineWatcher:

    def __init__(self):
        self.monitor = None
        self.monitorBuffer = b""
        self.dialog = None
        self.parentWindow = Gtk.Window()
        self.loop = GLib.MainLoop()
        self.tmpDir = None

    # Logging
    def log(self, level, message):
        from datetime import datetime

        timestamp = datetime.now().strftime("%F %T")
        print(f"[{timestamp}] [{level}] {message}", flush=True)

    def info(self, message):
        self.log("INFO", message)

    def debug(self, message):
        self.log("DEBUG", message)

    def warn(self, message):
        self.log("WARN", message)

    def error(self, message):
        self.log("ERROR", message)

    # Execute GSettings commands
    def caffeineGsettings(self, *args):
        return self.runCommand(
            ["gsettings", "--schemadir", SCHEMA_DIR, *args]
        )

    def runCommand(self, command):
        return subprocess.run(
            command,
            capture_output=True,
            text=True,
            check=True
        ).stdout.strip()

    # Verify settings before starting
    def verifySettings(self):
        checks = [
            (
                "Caffeine schema",
                lambda: self.caffeineGsettings(
                    "list-keys", CAFFEINE_SCHEMA
                )
            ),
            (
                "Caffeine key",
                lambda: self.caffeineGsettings(
                    "range", CAFFEINE_SCHEMA, CAFFEINE_KEY
                )
            ),
            (
                "GNOME lock-delay setting",
                lambda: self.runCommand(
                    ["gsettings", "range", LOCK_SCHEMA, LOCK_KEY]
                )
            ),
            (
                "GNOME idle-delay setting",
                lambda: self.runCommand(
                    ["gsettings", "range", BLANK_SCHEMA, BLANK_KEY]
                )
            )
        ]

        for description, check in checks:
            try:
                check()
            except subprocess.CalledProcessError:
                self.error(f"{description} is unavailable")
                return False

        self.info("All GSettings schemas and keys verified")
        return True

    # Set delay and verify the result
    def applyDelay(self, schema, key, target, description):
        try:
            current = self.runCommand(
                ["gsettings", "get", schema, key]
            )

            self.debug(f"Current {description}: {current}")
            self.debug(f"Requested {description}: {target}")

            self.runCommand([
                "gsettings", "set", schema, key, str(target)
            ])

            current = self.runCommand(
                ["gsettings", "get", schema, key]
            )

            if current in (f"uint32 {target}", str(target)):
                self.info(f"SUCCESS: {description} is now {current}")
                return True

            self.error(
                f"Verification mismatch for {description}: "
                f"expected {target}, got {current}"
            )

        except subprocess.CalledProcessError as error:
            self.error(f"Failed to apply {description}: {error}")

        return False

    # Display native GTK 4 / Adwaita dialog
    def askScreenBlanking(self):
        if self.dialog is not None:
            self.debug("Screen blanking dialog is already open")
            return

        self.dialog = Adw.AlertDialog.new(
            "Caffeine",
            "Keep screen on while Caffeine is enabled?"
        )

        self.dialog.add_response("no", "No")
        self.dialog.add_response("yes", "Yes")

        self.dialog.set_close_response("no")
        self.dialog.set_default_response("yes")

        self.dialog.set_response_appearance(
            "no", Adw.ResponseAppearance.DESTRUCTIVE
        )

        self.dialog.set_response_appearance(
            "yes", Adw.ResponseAppearance.SUGGESTED
        )

        self.dialog.connect("response", self.onDialogResponse)
        self.dialog.present(self.parentWindow)

    def onDialogResponse(self, dialog, response):
        self.dialog = None
    
        if response == "no":
            target = DEFAULT_BLANK_DELAY
            self.info("User allowed screen blanking (60 seconds)")
        else:
            target = MAX_DELAY
            self.info("User disabled automatic screen blanking")
    
        self.applyDelay(
            BLANK_SCHEMA,
            BLANK_KEY,
            target,
            "Screen blank delay"
        )

    # Apply Caffeine state
    def applyState(self, state):
        if state == "true":
            target = MAX_DELAY

            self.info(
                "Caffeine is ON; setting maximum lock delay"
            )

            self.askScreenBlanking()

        elif state == "false":
            target = DEFAULT_DELAY

            self.info(
                "Caffeine is OFF; restoring 120-second lock delay"
            )

            if not self.applyDelay(
                BLANK_SCHEMA,
                BLANK_KEY,
                DEFAULT_BLANK_DELAY,
                "Screen blank delay"
            ):
                self.warn("Could not restore default screen blank delay")

        else:
            self.warn(f"Unexpected state '{state}'; ignoring")
            return False

        return self.applyDelay(
            LOCK_SCHEMA,
            LOCK_KEY,
            target,
            "Lock delay"
        )

    # Handle GSettings monitor output
    def onMonitorOutput(self, fd, condition):
        if condition & GLib.IO_IN:
            try:
                data = os.read(fd, 4096)

                if data:
                    self.monitorBuffer += data

                    while b"\n" in self.monitorBuffer:
                        rawLine, self.monitorBuffer = (
                            self.monitorBuffer.split(b"\n", 1)
                        )

                        line = rawLine.decode(
                            "utf-8", errors="replace"
                        ).strip()

                        if not line:
                            continue

                        self.debug(
                            f"Raw GSettings notification: {line}"
                        )

                        state = line.rsplit(": ", 1)[-1]

                        if state in ("true", "false"):
                            if not self.applyState(state):
                                self.warn(
                                    f"Failed to apply state: {state}"
                                )
                        else:
                            self.warn(
                                f"Could not parse notification: {line}"
                            )

                    return GLib.SOURCE_CONTINUE

            except OSError as error:
                self.error(f"Monitor read error: {error}")

        if condition & (GLib.IO_HUP | GLib.IO_ERR):
            self.error("GSettings monitor exited or closed its output")
            self.loop.quit()
            return GLib.SOURCE_REMOVE

        return GLib.SOURCE_CONTINUE

    # Start event-driven GSettings monitor
    def startMonitor(self):
        self.info("Caffeine lock-delay watcher starting")
        self.info(f"Caffeine setting: {CAFFEINE_SCHEMA} {CAFFEINE_KEY}")
        self.info(f"Lock setting: {LOCK_SCHEMA} {LOCK_KEY}")
        self.info(f"Screen blank setting: {BLANK_SCHEMA} {BLANK_KEY}")
        self.info(f"Enabled delay: {MAX_DELAY} seconds")
        self.info(f"Disabled lock delay: {DEFAULT_DELAY} seconds")
        self.info(
            f"Default screen blank delay: {DEFAULT_BLANK_DELAY} seconds"
        )

        self.debug("Starting event-driven GSettings monitor")

        self.monitor = subprocess.Popen(
            [
                "gsettings",
                "--schemadir",
                SCHEMA_DIR,
                "monitor",
                CAFFEINE_SCHEMA,
                CAFFEINE_KEY
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            bufsize=0
        )

        fd = self.monitor.stdout.fileno()
        os.set_blocking(fd, False)

        GLib.io_add_watch(
            fd,
            GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR,
            self.onMonitorOutput
        )

        self.info(f"Monitor started (PID {self.monitor.pid})")

        # Read initial state after subscribing to changes
        try:
            initialState = self.caffeineGsettings(
                "get", CAFFEINE_SCHEMA, CAFFEINE_KEY
            )

            self.debug(f"Initial Caffeine state: {initialState}")

            if not self.applyState(initialState):
                self.warn("Initial state application failed")

        except subprocess.CalledProcessError:
            self.error("Could not read initial Caffeine state")
            return False

        return True

    # Cleanup
    def cleanup(self):
        self.info("Shutting down watcher")

        if self.dialog is not None:
            self.dialog.destroy()
            self.dialog = None

        if self.monitor is not None:
            self.monitor.terminate()

            try:
                self.monitor.wait(timeout=3)
            except subprocess.TimeoutExpired:
                self.monitor.kill()
                self.monitor.wait()

            self.monitor.stdout.close()

        if self.tmpDir:
            shutil.rmtree(self.tmpDir, ignore_errors=True)

    def shutdown(self, *args):
        self.loop.quit()
        return GLib.SOURCE_REMOVE

    # Main entry point
    def run(self):
        if not self.verifySettings():
            return 1

        self.tmpDir = tempfile.mkdtemp(
            prefix="caffeine-watch-"
        )

        if not self.startMonitor():
            self.cleanup()
            return 1

        GLibUnix.signal_add(
            GLib.PRIORITY_DEFAULT,
            signal.SIGINT,
            self.shutdown
        )
        
        GLibUnix.signal_add(
            GLib.PRIORITY_DEFAULT,
            signal.SIGTERM,
            self.shutdown
        )

        try:
            self.loop.run()
        finally:
            self.cleanup()

        return 0


def main():
    Gtk.init()
    Adw.init()

    watcher = CaffeineWatcher()
    sys.exit(watcher.run())


if __name__ == "__main__":
    main()
