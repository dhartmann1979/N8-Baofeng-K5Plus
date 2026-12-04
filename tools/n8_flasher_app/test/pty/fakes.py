#!/usr/bin/env python3
"""Nachgebaute Geräte (N8-K5Plus, Werks-Firmware) an Pseudo-Terminals für test/serial_pty_test.dart."""
import os
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
sys.path[:0] = [str(ROOT / "tools/flasher"), str(ROOT / "tools")]
sys.argv = sys.argv[:1]
import test_flasher as T  # noqa: E402

K = T.K
werk = bytearray(b"\x00" * K.MEM_TOTAL)
werk[:K.CHAN_BYTES] = T._fake_channels(1)
m1, s1 = os.openpty()
T.FakeWerk(m1, werk).start()
m2, s2 = os.openpty()
T.FakeN8(m2, T._fake_channels(3) + bytearray(0x8000 - K.CHAN_BYTES)).start()
print(os.ttyname(s1), os.ttyname(s2), flush=True)
time.sleep(float(os.environ.get("N8_FAKE_SECONDS", "600")))
