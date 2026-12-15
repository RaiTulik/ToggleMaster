import os
import unittest
from unittest.mock import MagicMock, patch

# Configuracoes ficticias utilizadas apenas nos testes.
# Precisam existir antes do import, pois o app encerra sem elas.
os.environ.setdefault(
    "DATABASE_URL",
    "postgresql://teste:teste@127.0.0.1:1/teste_db",
)
os.environ.setdefault("AUTH_SERVICE_URL", "http://auth-teste:8001")

import app as flag_app


def resposta_auth(status_code):
    # requests.get e usado como context manager no require_auth.
    mock_resp = MagicMock()
    mock_resp.__enter__.return_value.status_code = status_code
    return mock_resp


class TestFlagService(unittest.TestCase):

    def setUp(self):
        self.client = flag_app.app.test_client()

    def test_health_retorna_200(self):
        resp = self.client.get("/health")
        self.assertEqual(resp.status_code, 200)
        self.assertEqual(resp.get_json(), {"status": "ok"})

    @patch.object(flag_app.requests, "get")
    def test_rota_protegida_sem_authorization_retorna_401(self, mock_get):
        resp = self.client.get("/flags")
        self.assertEqual(resp.status_code, 401)
        mock_get.assert_not_called()

    @patch.object(flag_app, "database_cursor")
    @patch.object(flag_app.requests, "get")
    def test_chave_invalida_retorna_401(self, mock_get, mock_db):
        mock_get.return_value = resposta_auth(401)

        resp = self.client.get(
            "/flags", headers={"Authorization": "Bearer invalida"}
        )

        self.assertEqual(resp.status_code, 401)
        mock_db.assert_not_called()

    @patch.object(flag_app, "database_cursor")
    @patch.object(flag_app.requests, "get")
    def test_post_sem_name_retorna_400(self, mock_get, mock_db):
        mock_get.return_value = resposta_auth(200)

        resp = self.client.post(
            "/flags",
            json={"description": "sem nome"},
            headers={"Authorization": "Bearer valida"},
        )

        self.assertEqual(resp.status_code, 400)
        mock_db.assert_not_called()


if __name__ == "__main__":
    unittest.main()
