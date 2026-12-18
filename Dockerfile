# Candidate: Alpine, Python 3.13, without package installation tools in runtime.
FROM python:3.13.18-alpine3.25 AS base
RUN apk upgrade --no-cache

FROM base AS builder
ENV PIP_DISABLE_PIP_VERSION_CHECK=1
WORKDIR /build
COPY requirements.txt .
RUN python -m venv /opt/venv \
    && /opt/venv/bin/pip install --no-cache-dir -r requirements.txt \
    && /opt/venv/bin/pip check \
    && /opt/venv/bin/python -m pip uninstall -y pip setuptools wheel

FROM base AS runtime
ENV PATH="/opt/venv/bin:$PATH" \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1
RUN addgroup -S -g 10001 app \
    && adduser -S -D -H -u 10001 -G app -s /sbin/nologin app
WORKDIR /app
RUN /usr/local/bin/python -m pip uninstall -y pip setuptools wheel \
    && rm -rf /usr/local/lib/python3.13/ensurepip
COPY --from=builder /opt/venv /opt/venv
COPY manage.py gunicorn.conf.py ./
COPY config ./config
COPY health ./health
USER 10001:10001
EXPOSE 8000
HEALTHCHECK --interval=15s --timeout=3s --start-period=10s --retries=3 \
    CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/_internal/health', timeout=2).close()"]
CMD ["gunicorn", "--config", "gunicorn.conf.py", "config.wsgi:application"]
