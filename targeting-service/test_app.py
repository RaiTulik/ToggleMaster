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

import app as targeting_app


def resposta_auth(status_code):
    # requests.get e usado como context manager no require_auth.
    mock_resp = MagicMock()
    mock_resp.__enter__.return_value.status_code = status_code
    return mock_resp


class TestTargetingService(unittest.TestCase):

    def setUp(self):
        self.client = targeting_app.app.test_client()

    def test_health_retorna_200(self):
        resp = self.client.get("/health")
        self.assertEqual(resp.status_code, 200)
        self.assertEqual(resp.get_json(), {"status": "ok"})

    @patch.object(targeting_app.requests, "get")
    def test_rota_protegida_sem_authorization_retorna_401(self, mock_get):
        resp = self.client.get("/rules/flag-teste")
        self.assertEqual(resp.status_code, 401)
        mock_get.assert_not_called()

    @patch.object(targeting_app, "database_cursor")
    @patch.object(targeting_app.requests, "get")
    def test_chave_invalida_retorna_401(self, mock_get, mock_db):
        mock_get.return_value = resposta_auth(401)

        resp = self.client.get(
            "/rules/flag-teste",
            headers={"Authorization": "Bearer invalida"},
        )

        self.assertEqual(resp.status_code, 401)
        mock_db.assert_not_called()

    @patch.object(targeting_app, "database_cursor")
    @patch.object(targeting_app.requests, "get")
    def test_post_sem_campos_obrigatorios_retorna_400(self, mock_get, mock_db):
        mock_get.return_value = resposta_auth(200)

        resp = self.client.post(
            "/rules",
            json={"flag_name": "flag-teste"},
            headers={"Authorization": "Bearer valida"},
        )

        self.assertEqual(resp.status_code, 400)
        mock_db.assert_not_called()

    @patch.object(targeting_app, "database_cursor")
    @patch.object(targeting_app.requests, "get")
    def test_put_sem_campos_validos_retorna_400(self, mock_get, mock_db):
        mock_get.return_value = resposta_auth(200)

        resp = self.client.put(
            "/rules/flag-teste",
            json={"outro": 1},
            headers={"Authorization": "Bearer valida"},
        )

        self.assertEqual(resp.status_code, 400)
        mock_db.assert_not_called()


if __name__ == "__main__":
    unittest.main()
