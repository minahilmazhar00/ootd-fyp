"""Test setup: use a throwaway SQLite database instead of the real PostgreSQL one.

DATABASE_URL must be set before app.database is imported, so it is done here
(pytest loads conftest.py before any test module).
"""
import os
import tempfile
from pathlib import Path

_TEST_DB = Path(tempfile.mkdtemp(prefix="ootd-test-")) / "test.db"
os.environ["DATABASE_URL"] = f"sqlite:///{_TEST_DB.as_posix()}"
