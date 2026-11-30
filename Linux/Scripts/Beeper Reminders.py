from beeper_desktop_api import BeeperDesktop
from datetime import datetime, timedelta
from pytz import UTC
import asyncio
from desktop_notifier import DesktopNotifier, Button, Icon
from pathlib import Path
from time import sleep
import signal

client = BeeperDesktop(
    access_token = "YOUR_BEEPER_ACCESS_TOKEN"
)

async def main():

    stop_event = asyncio.Event()
    notifier = DesktopNotifier(app_name="Beeper Reminder", app_icon = Icon(Path("/home/mujtaba0150/.local/share/icons/beeper.png")))
    page = client.chats.search(account_ids = ["whatsapp"] , type = "single", last_activity_before = (datetime.now(UTC) - timedelta(days = 3)).strftime("%Y-%m-%dT%H:%M:%SZ"), unread_only = True)

    if not page.items:
        await notifier.send(
                    title = "No Pending Messages",
                    message = f"You have no unread messages from the last 3 days.",
                    on_dismissed = lambda: stop_event.set(),
        )
        print("No unread messages found.")
        exit(0)

    # for item in page.items:
    #     print(f"{item.title} : {item.id}")
    #     chats = client.chats.retrieve(item.id)
    #     print(f"{chats.title} : {item.id}")
    #     exit(0)

    
    for item in page.items:
        await notifier.send(
            title = "Reminder",
            message = f"You have {item.unread_count} unread messages from {item.title}",
            on_dismissed = lambda: stop_event.set(),
            buttons = [
                Button (
                    title = "Open chat",
                    on_pressed = lambda chatID = item.id: client.focus(chat_id = chatID)
                ),
                Button (
                    title = "Mark as read",
                    on_pressed = lambda chatID = item.id: client.chats.mark_read(chat_id = chatID)
                )
            ]
        )

        sleep(1)

    loop = asyncio.get_running_loop()

    loop.add_signal_handler(signal.SIGINT, stop_event.set)
    loop.add_signal_handler(signal.SIGTERM, stop_event.set)

    await stop_event.wait()

if __name__ == "__main__":
    asyncio.run(main())