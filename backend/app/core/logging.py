import json
import logging
import sys
from datetime import UTC, datetime

SAFE_FIELDS = ("request_id", "method", "route", "status", "duration_ms", "exception_type")


class SafeJsonFormatter(logging.Formatter):
    def format(self, record: logging.LogRecord) -> str:
        # Message text and traceback are deliberately excluded from application logs.
        data = {
            "timestamp": datetime.now(UTC).isoformat(),
            "level": record.levelname,
            "event": getattr(record, "event", "application_event"),
        }
        for key in SAFE_FIELDS:
            if hasattr(record, key):
                data[key] = getattr(record, key)
        return json.dumps(data, ensure_ascii=False)


def configure_logging(level: str) -> None:
    logger = logging.getLogger("app")
    handler = logging.StreamHandler(sys.stdout)
    handler.setFormatter(SafeJsonFormatter())
    logger.handlers = [handler]
    logger.setLevel(level)
    logger.propagate = False
    # SQL text/parameters must never be emitted by dependency loggers.
    logging.getLogger("sqlalchemy.engine").setLevel(logging.CRITICAL)
