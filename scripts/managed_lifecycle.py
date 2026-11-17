"""One shared owner for portable setup, update, removal and shutdown work."""
from __future__ import annotations

from contextlib import contextmanager
from functools import wraps
import threading


class ManagedLifecycle:
    def __init__(self):
        self._lock = threading.RLock()
        self._busy = False
        self._closed = False
        self._worker = None
        self._kind = None
        self.cancelled = threading.Event()

    def _claim(self, error_type):
        with self._lock:
            if self._closed:
                raise error_type("managed-session-closing")
            if self._busy:
                raise error_type("managed-operation-in-progress")
            self._busy = True
            self._kind = None

    @contextmanager
    def operation(self, error_type):
        self._claim(error_type)
        try:
            yield
        finally:
            with self._lock:
                self._busy = False

    def launch(self, error_type, target, args=(), *, kind="setup"):
        self._claim(error_type)
        def run():
            try:
                target(*args)
            finally:
                with self._lock:
                    self._busy = False
                    self._kind = None
        with self._lock:
            if self._closed:
                self._busy = False
                raise error_type("managed-session-closing")
            worker = threading.Thread(target=run, daemon=True)
            self._kind = kind
            self._worker = worker
            try:
                worker.start()
            except BaseException:
                self._worker = None
                self._busy = False
                raise
            return worker

    def cancel_setup(self, error_type, cancel, stop):
        with self._lock:
            if self._busy and self._kind != "setup":
                raise error_type("managed-operation-in-progress")
            cancel()
            return stop()

    def start_process(self, error_type, start, *args):
        # Closing and Popen cannot pass each other between a check and start.
        with self._lock:
            if self._closed or self.cancelled.is_set():
                raise error_type("managed-session-closing")
            return start(*args)

    def close(self, cancel, stop):
        with self._lock:
            self._closed = True
            self.cancelled.set()
            worker = self._worker
        cancel()
        stopped = stop()
        if worker is not None and worker is not threading.current_thread():
            worker.join(timeout=5)
        return stop() is not False and stopped is not False


def lifecycle_operation(error_type):
    def decorate(function):
        @wraps(function)
        def guarded(self, *args, **kwargs):
            with self.lifecycle.operation(error_type):
                return function(self, *args, **kwargs)
        return guarded
    return decorate
