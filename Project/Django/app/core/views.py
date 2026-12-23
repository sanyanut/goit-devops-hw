import logging

from django.db import connection
from django.http import HttpResponse

logger = logging.getLogger(__name__)


def index(request):
    try:
        with connection.cursor() as cursor:
            cursor.execute("SELECT version()")
            db_version = cursor.fetchone()[0]
        db_status = f"Connected to PostgreSQL: {db_version}"
        status = 200
    except Exception:  # noqa: BLE001
        # Деталі помилки (адреса БД, користувач) — лише в журнал, не на сторінку
        logger.exception("Database connection failed")
        db_status = "Database connection failed"
        status = 500

    html = (
        "<h1>Final project: Django on AWS EKS</h1>"
        f"<p>{db_status}</p>"
    )
    return HttpResponse(html, status=status)
