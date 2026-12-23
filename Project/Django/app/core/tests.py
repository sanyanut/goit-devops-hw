from unittest.mock import patch

from django.test import SimpleTestCase


class IndexViewTests(SimpleTestCase):
    """Тести не потребують БД, тому їх можна запускати в Jenkins-агенті."""

    @patch("core.views.connection")
    def test_shows_database_version(self, connection):
        cursor = connection.cursor.return_value.__enter__.return_value
        cursor.fetchone.return_value = ("PostgreSQL 17.0",)

        response = self.client.get("/")

        self.assertContains(response, "Connected to PostgreSQL: PostgreSQL 17.0")

    @patch("core.views.connection")
    def test_hides_error_details_when_database_is_down(self, connection):
        connection.cursor.side_effect = RuntimeError("secret-host refused")

        with self.assertLogs("core.views", level="ERROR"):
            response = self.client.get("/")

        self.assertContains(response, "Database connection failed", status_code=500)
        self.assertNotContains(response, "secret-host", status_code=500)
