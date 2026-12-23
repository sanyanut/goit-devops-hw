FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1

WORKDIR /app

COPY app/requirements.txt .
RUN pip install -r requirements.txt

COPY app/ .
# Прибираємо CRLF на випадок клонування репозиторію у Windows
RUN sed -i 's/\r$//' entrypoint.sh \
    && chmod +x entrypoint.sh \
    && python manage.py collectstatic --noinput

# Застосунок працює без прав root
USER 10001

# 8000 — застосунок, 8001 — метрики Prometheus
EXPOSE 8000 8001

ENTRYPOINT ["./entrypoint.sh"]
# Один процес на под: django-prometheus тримає метрики в пам'яті процесу,
# а навантаження розподіляється між подами через HPA
CMD ["gunicorn", "config.wsgi:application", "--bind", "0.0.0.0:8000", "--workers", "1", "--threads", "4", "--access-logfile", "-"]
