    #---------------------------------------------------------
    # stage 1: base
    # --------------------------------------------------------

    FROM python:3.12-slim-bookworm AS base

    # set build-time $ environment variables
    ENV PYTHONDONTWRITEBYTECODE=1 \
        PYTHONUNBUFFERED=1 \
        PIP_NO_CACHE_DIR=1 \
        PIP_DISABLE_PIP_VERSION_CHECK=1 \
        PIP_DEFAULT_TIMEOUT=100 \
        # App root
        APP_HOME=/App

    WORKDIR $APP_HOME

    # Install OS level dependency
    RUN apt-get update && apt-get install -y --no-install-recommends \
        libpq-dev \
        curl \
        netcat-traditional \
    && rm -rf /var/lib/apt/lists/*

    # --------------------------------------------------------
    # stage 2: builder    
    # --------------------------------------------------------     
    FROM base AS builder

    # Install build tools 
    RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential \
        gcc \
    && rm -rf /var/lib/apt/lists/*
    
    # create and activate a virtual environment inside the image
    ENV VIRTUAL_ENV=/venv
    RUN python -m venv $VIRTUAL_ENV 
    ENV PATH="/venv/bin:$PATH" 
    COPY requirements.txt /tmp/requirements.txt 
    RUN pip install --upgrade pip \
    # && if [ -f requirements.txt ]; then pip install -r /tmp/requirements.txt; fi
    && pip install -r /tmp/requirements.txt

    # --------------------------------------------------------
    # stage 3: Final Production Image
    # --------------------------------------------------------   
    FROM base AS production

    # create non root user $ group
    RUN groupadd --gid 10001 django \
    && useradd --uid 1001 --gid django --shell /bin/bash --create-home django

    # create the pre-built virtual environment from builder 
    COPY --from=builder /venv /venv

    ENV VIRTUAL_ENV=/venv \
        PATH="/venv/bin:$PATH"
        
    COPY --chown=django:django . $APP_HOME/

    # copy and set permission on entrypoint script
    COPY --chown=django:django entrypoint.sh /entrypoint.sh 
    RUN chmod +x /entrypoint.sh

    # Django_settings_module should point to your production settings module
    ARG DJANGO_SETTINGS_MODULE=student_management_system.settings
    ENV DJANGO_SETTINGS_MODULE=$DJANGO_SETTINGS_MODULE

    # RUN SECRET_KEY=build-time-placeholder \
    #     ALLOWED_HOSTS=* \
    #     python manage.py collectstatic --noinput --clear

    # Drop to non-root user
    USER django

    # Expose the application port
    EXPOSE 8000

    # Health check 
    HEALTHCHECK --interval=30s --timeout=10s --start-period=30s --retries=3 \
        CMD curl -f http://localhost:8000/health/ || exit 1

    # Entrypoint
    ENTRYPOINT ["/entrypoint.sh"]

    # Default command 
    # Tune workers: (2 * CPU_count) +1 is a common formula
    CMD ["gunicorn", \
        "student_management_system.wsgi:application", \
        "--bind", "0.0.0.0:8000", \
        "--workers", "2", \
        "--threads", "2", \
        "--worker-class", "gthread", \
        "--log-level", "info", \
        "--access-logfile", "-", \
        "--error-logfile", "-", \
        "--timeout", "60", \
        "--graceful-timeout", "30", \
        "--keep-alive", "5",]
