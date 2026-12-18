from django.urls import path

from health.views import health

urlpatterns = [
    path("health", health, name="health"),
    path("_internal/health", health, name="internal-health"),
]
