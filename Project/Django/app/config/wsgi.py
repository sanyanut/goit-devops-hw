import os

from django.core.wsgi import get_wsgi_application
from prometheus_client import start_http_server

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "config.settings")

application = get_wsgi_application()

# Метрики на окремому порту, якого немає в Service, тому з інтернету вони недоступні.
# Запускаємо тут, а не в settings, щоб порт займав лише gunicorn, а не команди manage.py
start_http_server(8001)
