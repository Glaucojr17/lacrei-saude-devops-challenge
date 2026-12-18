import os
import secrets
from pathlib import Path

root = Path(__file__).resolve().parents[1]
path = root / ".env"
try:
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as file:
        file.write(
            "APP_ENV=local\n"
            f"DJANGO_SECRET_KEY={secrets.token_hex(32)}\n"
            "DJANGO_ALLOWED_HOSTS=localhost,127.0.0.1\n"
        )
    print(".env criado; nenhum segredo exibido.")
except FileExistsError:
    print(".env já existe; preservado.")
