import os
import socket
import time

from flask import Flask, jsonify, render_template_string

app = Flask(__name__)

APP_VERSION = os.getenv("APP_VERSION", "v1.0.0")
APP_ENV = os.getenv("APP_ENV", "local")
APP_PORT = int(os.getenv("APP_PORT", "8080"))
STARTED_AT = time.time()

PAGE = """
<!DOCTYPE html>
<html>
<head>
  <title>Capstone Platform</title>
  <style>
    body { font-family: system-ui, sans-serif; margin: 3rem auto; max-width: 40rem; }
    .card { border: 1px solid #ddd; border-radius: 12px; padding: 1.5rem; }
    code { background: #f4f4f4; padding: .15rem .4rem; border-radius: 6px; }
    .host { font-size: 1.4rem; font-weight: 700; color: #0b6e4f; }
  </style>
</head>
<body>
  <div class="card">
    <h1>Loosely Coupled E-Commerce Platform — Demo Service</h1>
    <p>Served by host: <span class="host">{{ hostname }}</span></p>
    <p>Version: <code>{{ version }}</code> &nbsp; Environment: <code>{{ env }}</code></p>
    <p>Uptime: {{ uptime }}s</p>
    <p>Refresh the page a few times — the hostname should alternate between app servers,
       proving the Nginx load balancer is distributing traffic.</p>
  </div>
</body>
</html>
"""


@app.route("/")
def index():
    return render_template_string(
        PAGE,
        hostname=socket.gethostname(),
        version=APP_VERSION,
        env=APP_ENV,
        uptime=int(time.time() - STARTED_AT),
    )


@app.route("/health")
def health():
    return jsonify({"status": "healthy", "host": socket.gethostname()}), 200


@app.route("/ready")
def ready():
    return jsonify({"status": "ready"}), 200


@app.route("/api/info")
def info():
    return jsonify(
        {
            "host": socket.gethostname(),
            "version": APP_VERSION,
            "environment": APP_ENV,
            "port": APP_PORT,
            "uptime_seconds": int(time.time() - STARTED_AT),
        }
    ), 200


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=APP_PORT)
