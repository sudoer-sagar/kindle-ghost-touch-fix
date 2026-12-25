"""Senders for the test transfer2.lua, against the transfer page of the emulator on this computer.
transfer-client.py CODE OUT_FOLDER"""
import socket, sys, threading, time
CODE, OUT = sys.argv[1], sys.argv[2]

def talk(name, code, file, size, rate=None, seconds=None, wait=0):
    """Sends `size` bytes (rate: bytes a second; seconds: then it goes silent) and writes down what came back."""
    time.sleep(wait)
    t, sent, answer = time.monotonic(), 0, b""
    s = socket.create_connection(("127.0.0.1", 8080)); s.settimeout(25)
    try:
        s.sendall(f"PUT /{code}/upload?name={file} HTTP/1.1\r\nHost: k\r\nContent-Length: {size}\r\n\r\n".encode())
        while sent < size and (seconds is None or time.monotonic() - t < seconds):
            n = min(size - sent, (rate or 10 ** 7) // 10)
            s.sendall(b"x" * n); sent += n
            if rate: time.sleep(0.1)
        if seconds is not None: time.sleep(20 - (time.monotonic() - t) % 20)
        while True:
            d = s.recv(4096)
            if not d: break
            answer += d
    except OSError as e: answer += f" ERROR {type(e).__name__}".encode()
    first = answer.decode(errors="replace").replace("\r\n", " | ")
    open(f"{OUT}/{name}", "w").write(f"{sent}/{size} after {time.monotonic() - t:.1f}s: {first}\n")

jobs = [
    ("slow-refused", CODE, "film.mkv", 1_300_000, 100_000),             # 13 seconds for a file that is refused at once
    ("wrong-code", "00000", "book.epub", 20_000_000),                    # a wrong address, with a big book behind it
    ("goes-silent", CODE, "silent.epub", 5_000_000, 100_000, 1.0, 0),    # leaves the Wi-Fi in the middle of a book
    ("comes-early", CODE, "early.epub", 50_000, None, None, 4),          # 3 seconds later: the place is still taken
    ("comes-later", CODE, "later.epub", 50_000, None, None, 13),         # 12 seconds later: the place is free
]
threads = [threading.Thread(target=talk, args=j) for j in jobs]
for t in threads: t.start()
for t in threads: t.join()
open(f"{OUT}/finished", "w").write("done")
