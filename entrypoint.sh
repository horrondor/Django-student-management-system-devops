#!/bin/bash

set -euo pipefail

# Enable shell debugging in development if needed
set -x

# --------------------------------------------------
# Logging helper
# --------------------------------------------------
log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] [entrypoint] $*"
}

# --------------------------------------------------
# Required environment variables
# --------------------------------------------------
# : "${DATABASE_HOST:?DATABASE_HOST is required}"
# : "${DATABASE_PORT:?DATABASE_PORT is required}"
: "${POSTGRES_HOST:?POSTGRES_HOST is required}"
: "${POSTGRES_PORT:?POSTGRES_PORT is required}"

# DB_HOST="${DATABASE_HOST}"
# DB_PORT="${DATABASE_PORT}"
DB_HOST="${POSTGRES_HOST}"
DB_PORT="${POSTGRES_PORT}"

MAX_RETRIES="${DB_MAX_RETRIES:-30}"
RETRY_INTERVAL="${DB_RETRY_INTERVAL:-2}"

# --------------------------------------------------
# Graceful shutdown handling
# --------------------------------------------------
trap 'log "Received termination signal. Shutting down..."' SIGTERM SIGINT

# --------------------------------------------------
# Wait for database
# --------------------------------------------------
log "Waiting for database at ${DB_HOST}:${DB_PORT}..."

retries=0

until nc -z "$DB_HOST" "$DB_PORT" 2>/dev/null
do
  ((retries++))

  if [[ "$retries" -ge "$MAX_RETRIES" ]]
  then
    log "ERROR: Database not reachable after ${MAX_RETRIES} attempts."
    exit 1
  fi

  log "Attempt ${retries}/${MAX_RETRIES} failed. Retrying in ${RETRY_INTERVAL}s..."
  sleep "$RETRY_INTERVAL"
done

log "Database is ready."

# --------------------------------------------------
# Run Django system checks
# --------------------------------------------------
log "Running Django deployment checks..."

python manage.py check --deploy || {
  log "ERROR: Django deployment checks failed."
  exit 1
}

log "Django deployment checks passed."

# --------------------------------------------------
# Run database migrations
# --------------------------------------------------
if [[ "${RUN_MIGRATIONS:-true}" != "false" ]]
then
  log "Running database migrations..."

  python manage.py migrate --check || python manage.py migrate --noinput

  log "Database migrations completed."
else
  log "Skipping migrations (RUN_MIGRATIONS=false)."
fi

# --------------------------------------------------
# Collect static files
# --------------------------------------------------
if [[ "${COLLECT_STATIC:-true}" != "false" ]]
then
  log "Collecting static files..."

  python manage.py collectstatic --noinput

  log "Static files collected."
else
  log "Skipping collectstatic (COLLECT_STATIC=false)."
fi

# --------------------------------------------------
# Create superuser (optional)
# --------------------------------------------------
if [[ "${CREATE_SUPERUSER:-false}" = "true" ]]
then
  log "Checking superuser existence..."

  python manage.py shell <<EOF
from django.contrib.auth import get_user_model

User = get_user_model()

username = "${DJANGO_SUPERUSER_USERNAME:-admin}"
email = "${DJANGO_SUPERUSER_EMAIL:-admin@gmail.com}"
password = "${DJANGO_SUPERUSER_PASSWORD:-admin}"

if not User.objects.filter(username=username).exists():
    User.objects.create_superuser(
        username=username,
        email=email,
        password=password
    )
    print(f"Superuser '{username}' created.")
else:
    print(f"Superuser '{username}' already exists.")
EOF

  log "Superuser check completed."
fi

# --------------------------------------------------
# Start application
# --------------------------------------------------
log "Starting application: $*"

exec "$@"