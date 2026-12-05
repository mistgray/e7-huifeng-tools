"""Bound waits for short-lived helpers that may start other programs."""

import subprocess
from tempfile import TemporaryFile
from time import monotonic


class ProcessCancelled(Exception):
    """The task stopped waiting for its helper process."""


def run_captured(command, *, timeout, stop_event=None, on_poll=None, **options):
    if stop_event is not None and stop_event.is_set():
        raise ProcessCancelled
    deadline = monotonic() + timeout
    # An app launched by a helper may inherit stdout and keep a pipe open.
    with TemporaryFile() as output:
        with subprocess.Popen(command, stdout=output, **options) as process:
            try:
                while True:
                    if stop_event is not None and stop_event.is_set():
                        raise ProcessCancelled
                    remaining = deadline - monotonic()
                    if remaining <= 0:
                        raise subprocess.TimeoutExpired(command, timeout)
                    try:
                        interval = min(.25, remaining) if stop_event is not None or on_poll is not None else remaining
                        code = process.wait(timeout=interval)
                        break
                    except subprocess.TimeoutExpired:
                        if on_poll is not None:
                            on_poll()
            finally:
                if process.poll() is None:
                    process.kill()
        output.seek(0)
        return subprocess.CompletedProcess(command, code, output.read())
