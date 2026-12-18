class HostValidationMiddleware:
    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        # ALB envia o IP privado do target como Host no health check.
        if request.path != "/_internal/health":
            request.get_host()
        return self.get_response(request)
