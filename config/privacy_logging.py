import logging


class PrivacyFormatter(logging.Formatter):
    """Avoid exposing sensitive request and exception details."""

    def format(self, record):
        return f"{record.levelname} {record.name}"