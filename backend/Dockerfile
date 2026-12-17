FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY . .
# Render/Railway inject $PORT. Migrate, seed the preset zones and societies (SCRUM-18; sample accounts too
# when SEED_PASSWORD is set), then serve. A failed seed is logged but never stops the API from starting.
CMD ["sh", "-c", "alembic upgrade head && (python -m scripts.seed || echo 'Seed failed, starting anyway') && uvicorn app.main:app --host 0.0.0.0 --port ${PORT:-8000}"]
