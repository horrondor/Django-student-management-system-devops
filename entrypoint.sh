#!/bin/bash

set -euo pipefail

DB_HOST="${DATABASE_HOST:-localhost}"
DB_PORT="${DATABASE_PORT:-5432}"
MAX_RETRIES=30
RETRY_INTERVAL=2

# -1. wait for the database -------------
echo "[entrypoint] waiting for database at ${DB_HOST}:${DB_PORT}..."
retries=0
until nc -z "$DB_HOST" "$DB_PORT" 2>/dev/null
do
  ((retries++))
  if [[ "$retries" -ge "$MAX_RETRIES" ]]
  then
    echo "[entrypoint] ERROR: Database not reachable after ${MAX_RETRIES} attempts. Exiting."
    exit 1
  fi   
    echo "[entrypoint] Attempt ${retries}/${MAX_RETRIES} - retrying in ${RETRY_INTERVAL}s..."
    sleep "$RETRY_INTERVAL"
done
echo "[entrypoint] Database is ready."

# -2. Run migrations ------------------------
if [[ "${RUN_MIGRATIONS:-true}" != "false" ]]
then
  echo "[entrypoint] Running database migrations..."
  python manage.py migrate --noinput
  echo "[entrypoint] Migrations complete."
else
  echo "[entrypoint] Skipping migrations (RUN_MIGRATIONS=false)."  
fi


# -3. Optional: create superuser on first boot ----------
if [[ "${CREATE_SUPERUSER:-false}" = "true" ]]
then
  echo "[entrypoint] Creating superuser if it does not exist..."
  python manage.py shell -c "
from django.contrib.auth import get_user_model
User = get_user_model()
username = '${DJANGO_SUPERUSER_USERNAME:-admin}'
if not User.objects.filter(username=username).exists():
    User.objects.create_superuser(
      username=username,
      email='${DJANGO_SUPERUSER_EMAIL:-admin@gmail.com}',
      password='${DJANGO_SUPERUSER_PASSWORD:-admin}', 
    )
    print(f'Superuser \"{username}\" created.')
else:
  print(f'Superuser \"{username}\" already exists.')  
"         
fi

# -4. Hand off to the main process -------------------
echo "[entrypoint] Starting: $*"
exec "$@"