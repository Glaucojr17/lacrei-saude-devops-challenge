from django.test import SimpleTestCase, override_settings


@override_settings(ALLOWED_HOSTS=["testserver", "api.example.com"])
class HealthTests(SimpleTestCase):
    def test_health(self):
        response = self.client.get("/health")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), {"status": "ok"})
        self.assertIn("no-store", response.headers["Cache-Control"])

    def test_head(self):
        self.assertEqual(self.client.head("/health").status_code, 200)

    def test_post_not_allowed(self):
        self.assertEqual(self.client.post("/health").status_code, 405)

    def test_unknown_route(self):
        self.assertEqual(self.client.get("/missing").status_code, 404)

    def test_invalid_host(self):
        response = self.client.get("/health", headers={"host": "evil.example"})
        self.assertEqual(response.status_code, 400)

    def test_cors_not_granted(self):
        response = self.client.get("/health", headers={"origin": "https://evil.example"})
        self.assertNotIn("Access-Control-Allow-Origin", response.headers)

    def test_security_headers(self):
        response = self.client.get("/health")
        self.assertEqual(response.headers["X-Content-Type-Options"], "nosniff")
        self.assertEqual(response.headers["X-Frame-Options"], "DENY")

    @override_settings(
        SECURE_SSL_REDIRECT=True,
        SECURE_PROXY_SSL_HEADER=("HTTP_X_FORWARDED_PROTO", "https"),
        SECURE_HSTS_SECONDS=31536000,
    )
    def test_tls_and_internal_probe(self):
        response = self.client.get("/health", headers={"host": "api.example.com"})
        self.assertEqual(response.status_code, 301)
        self.assertEqual(response.url, "https://api.example.com/health")
        response = self.client.get(
            "/health", headers={"host": "api.example.com", "x-forwarded-proto": "https"}
        )
        self.assertEqual(response.status_code, 200)
        self.assertIn("Strict-Transport-Security", response.headers)
        response = self.client.get("/_internal/health", headers={"host": "10.0.1.42:8000"})
        self.assertEqual(response.status_code, 200)
