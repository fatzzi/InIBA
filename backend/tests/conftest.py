import os

# Tests always run against an in-memory SQLite database, never a real one.
os.environ["DATABASE_URL"] = "sqlite://"
os.environ["SMTP_HOST"] = ""  # tests must never send real email
os.environ["BREVO_API_KEY"] = ""
os.environ["FIREBASE_CREDENTIALS"] = ""  # tests must never send real pushes
os.environ["MOMENT_PUSH_INTERVAL_SECONDS"] = "0"  # no background checker in tests
os.environ["SIGHTENGINE_API_USER"] = ""    # tests must never call Sightengine
os.environ["SIGHTENGINE_API_SECRET"] = ""

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app.db import Base, get_db
from app.main import app


@pytest.fixture()
def db_session():
    engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
    Base.metadata.create_all(engine)
    Session = sessionmaker(bind=engine, expire_on_commit=False)
    with Session() as session:
        yield session
    engine.dispose()


@pytest.fixture()
def client(db_session):
    app.dependency_overrides[get_db] = lambda: db_session
    yield TestClient(app)
    app.dependency_overrides.clear()
