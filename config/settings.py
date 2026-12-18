import os

from django.core.exceptions import ImproperlyConfigured

APP_ENV = os.getenv("APP_ENV", "local")
if APP_ENV not in {"local", "test", "production"}:
    raise ImproperlyConfigured("APP_ENV inválido")
PRODUCTION = APP_ENV == "production"
SECRET_KEY = os.getenv("DJANGO_SECRET_KEY", "")
if len(SECRET_KEY) < 50 or len(set(SECRET_KEY)) < 10 or SECRET_KEY.startswith("REPLACE_"):
    raise ImproperlyConfigured("Defina DJANGO_SECRET_KEY com uma chave aleatória válida")
DEBUG = False
ALLOWED_HOSTS = [
    host.strip()
    for host in os.getenv("DJANGO_ALLOWED_HOSTS", "localhost,127.0.0.1,testserver").split(",")
    if host.strip()
]
if not ALLOWED_HOSTS or any("*" in host or host.startswith(".") for host in ALLOWED_HOSTS):
    raise ImproperlyConfigured("DJANGO_ALLOWED_HOSTS deve listar hosts explícitos")
if PRODUCTION and not os.getenv("DJANGO_ALLOWED_HOSTS"):
    raise ImproperlyConfigured("Defina os hosts de produção explicitamente")
ROOT_URLCONF = "config.urls"
WSGI_APPLICATION = "config.wsgi.application"
INSTALLED_APPS = ["health"]
MIDDLEWARE = [
    "django.middleware.security.SecurityMiddleware",
    "config.middleware.HostValidationMiddleware",
    "django.middleware.csrf.CsrfViewMiddleware",
    "django.middleware.clickjacking.XFrameOptionsMiddleware",
]
# API stateless: nenhuma persistência ou informação de pacientes.
DATABASES = {}
LANGUAGE_CODE = "pt-br"
TIME_ZONE = "UTC"
USE_TZ = True
SECURE_SSL_REDIRECT = PRODUCTION
# Apenas a sondagem interna do balanceador usa HTTP; bloquear no listener público.
SECURE_REDIRECT_EXEMPT = [r"^_internal/health$"]
if PRODUCTION:
    # Somente atrás de um proxy confiável, com acesso direto ao container bloqueado.
    SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https")
SECURE_HSTS_SECONDS = 31536000 if PRODUCTION else 0
SECURE_HSTS_INCLUDE_SUBDOMAINS = PRODUCTION
SECURE_HSTS_PRELOAD = PRODUCTION
SESSION_COOKIE_SECURE = PRODUCTION
CSRF_COOKIE_SECURE = PRODUCTION
SECURE_CONTENT_TYPE_NOSNIFF = True
X_FRAME_OPTIONS = "DENY"
LOGGING = {
    "version": 1,
    "disable_existing_loggers": False,
    "formatters": {
    "minimal": {
        "()": "config.privacy_logging.PrivacyFormatter",
    },
},
    "handlers": {
        "console": {
            "class": "logging.StreamHandler",
            "formatter": "minimal",
            "stream": "ext://sys.stdout",
        }
    },
    "loggers": {
        "django": {"handlers": ["console"], "level": "INFO", "propagate": False},
    },
}
