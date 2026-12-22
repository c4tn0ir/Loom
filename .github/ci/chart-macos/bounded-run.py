import os
import re
import select
import signal
import subprocess
import sys
import time

limit, label, *command = sys.argv[1:]
deadline = time.monotonic() + int(limit)
tail = bytearray()
max_tail = 12 * 1024
proc = subprocess.Popen(
    command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
    stderr=subprocess.STDOUT, start_new_session=True,
)

def stop(sig):
    try:
        os.killpg(proc.pid, sig)
    except ProcessLookupError:
        pass

def stop_and_wait():
    stop(signal.SIGTERM)
    try:
        proc.wait(timeout=2)
    except subprocess.TimeoutExpired:
        pass
    stop(signal.SIGKILL)
    proc.wait()

def on_signal(sig, _frame):
    stop_and_wait()
    sys.exit(128 + sig)

signal.signal(signal.SIGTERM, on_signal)
signal.signal(signal.SIGINT, on_signal)
try:
    while True:
        seconds = deadline - time.monotonic()
        if seconds <= 0 or not select.select([proc.stdout], [], [], max(0, seconds))[0]:
            raise subprocess.TimeoutExpired(command[0], limit)
        chunk = os.read(proc.stdout.fileno(), 8192)
        if not chunk:
            code = proc.wait(timeout=max(0, deadline - time.monotonic()))
            if code == 124:
                code = 125
            break
        tail.extend(chunk)
        if len(tail) > max_tail:
            del tail[:-max_tail]
except subprocess.TimeoutExpired:
    stop_and_wait()
    code = 124
finally:
    proc.stdout.close()

if code == 0:
    print(f"{label}: OK")
else:
    lines = tail.decode("utf-8", errors="replace").splitlines()[-36:]
    print(f"{label}: {'deadline exceeded' if code == 124 else f'exit {code}'}", file=sys.stderr)
    for line in lines:
        safe = re.sub(r"[\x00-\x1f\x7f]", "", line)
        print(f"  tail: {safe[:300]}", file=sys.stderr)
sys.exit(code if code >= 0 else 128 - code)
