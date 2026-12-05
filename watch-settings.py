"""Stream changes to Workspace Display settings without unbounded file reads."""

import json
import os
import stat
import sys
import time


def signature(info):
    return info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns, info.st_ctime_ns


def read_settings(path, limit):
    fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK | os.O_NOCTTY)
    try:
        before = os.fstat(fd)
        if not stat.S_ISREG(before.st_mode):
            return {"error": "Settings must be a regular file."}
        if before.st_size > limit:
            return {"error": "Settings exceed the 1 MiB limit."}
        with os.fdopen(fd, "rb", buffering=0, closefd=False) as source:
            data = source.read(limit + 1)
        if len(data) > limit:
            return {"error": "Settings exceed the 1 MiB limit."}
        if signature(before) != signature(os.fstat(fd)):
            return None
        return {"settings": data.decode("utf-8")}
    finally:
        os.close(fd)


def watch(path, limit):
    previous = None
    while True:
        try:
            current = signature(os.stat(path))
            if current == previous:
                time.sleep(1)
                continue
            message = read_settings(path, limit)
        except FileNotFoundError:
            current, message = "missing", {"settings": "{}"}
        except (OSError, UnicodeError):
            current = "unreadable"
            message = {"error": "Workspace settings could not be read as UTF-8."}
        if message is not None and current != previous:
            print(json.dumps(message, ensure_ascii=True), flush=True)
            previous = current
        time.sleep(1)


if __name__ == "__main__":
    watch(sys.argv[1], int(sys.argv[2]))
