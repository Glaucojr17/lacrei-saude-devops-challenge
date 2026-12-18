bind = "0.0.0.0:8000"
workers = 2
threads = 2
timeout = 30
graceful_timeout = 25

accesslog = "-"
errorlog = "-"

access_log_format = "ACCESS %(m)s %(s)s %(D)s"

worker_tmp_dir = "/tmp"

# Compatibilidade com filesystem somente leitura
control_socket_disable = True