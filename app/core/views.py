from django.db import connection
from django.http import HttpResponse


def index(request):
    try:
        with connection.cursor() as cursor:
            cursor.execute("SELECT version()")
            db_version = cursor.fetchone()[0]
        db_status = f"Connected to PostgreSQL: {db_version}"
        status = 200
    except Exception as exc:  # noqa: BLE001
        db_status = f"Database connection failed: {exc}"
        status = 500

    html = (
        "<h1>Django + PostgreSQL + Nginx in Docker</h1>"
        f"<p>{db_status}</p>"
    )
    return HttpResponse(html, status=status)
