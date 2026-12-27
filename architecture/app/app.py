"""Minimal Flask API for cloudops-platform.

Purpose: give the infrastructure something real to observe and break.
Endpoints are deliberately small and separated so a failure points at
one layer: the app itself, the instance, or the database.
"""

import json
import os
import time

import boto3
import pymysql
import requests
from flask import Flask, jsonify, request

app = Flask(__name__)

DB_HOST = os.environ["DB_HOST"]
DB_PORT = int(os.environ.get("DB_PORT", "3306"))
DB_NAME = os.environ.get("DB_NAME", "cloudops")
DB_SECRET_ARN = os.environ["DB_SECRET_ARN"]
AWS_REGION = os.environ.get("AWS_REGION", "us-east-1")

_secret_cache = None
_secret_cached_at = 0
SECRET_CACHE_TTL_SECONDS = 3600


def get_db_credentials(force_refresh=False):
    """Read the RDS credentials from Secrets Manager.

    Cached for one hour. RDS rotates the master password every
    7 days, so an endless cache would eventually hold a stale
    password; the TTL plus the auth-failure retry below cover it.
    """
    global _secret_cache, _secret_cached_at
    expired = time.time() - _secret_cached_at > SECRET_CACHE_TTL_SECONDS
    if _secret_cache is None or expired or force_refresh:
        client = boto3.client("secretsmanager", region_name=AWS_REGION)
        response = client.get_secret_value(SecretId=DB_SECRET_ARN)
        _secret_cache = json.loads(response["SecretString"])
        _secret_cached_at = time.time()
    return _secret_cache


def _connect(creds):
    return pymysql.connect(
        host=DB_HOST,
        port=DB_PORT,
        user=creds["username"],
        password=creds["password"],
        database=DB_NAME,
        connect_timeout=5,
        autocommit=True,
    )


def get_connection():
    try:
        return _connect(get_db_credentials())
    except pymysql.err.OperationalError as exc:
        # 1045 = access denied: the password may have just rotated.
        # Re-read the secret once and retry before giving up.
        if exc.args and exc.args[0] == 1045:
            return _connect(get_db_credentials(force_refresh=True))
        raise


def init_db():
    """Create the notes table if it does not exist yet."""
    with get_connection() as conn:
        with conn.cursor() as cursor:
            cursor.execute(
                """
                CREATE TABLE IF NOT EXISTS notes (
                    id INT AUTO_INCREMENT PRIMARY KEY,
                    body VARCHAR(255) NOT NULL,
                    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
                )
                """
            )


@app.get("/api/health")
def health():
    """App-only health: does not touch the database."""
    return jsonify(status="ok")


@app.get("/api/health/db")
def health_db():
    """Database health: a real round trip to RDS, with latency."""
    start = time.time()
    try:
        with get_connection() as conn:
            with conn.cursor() as cursor:
                cursor.execute("SELECT 1")
                cursor.fetchone()
    except Exception as exc:  # noqa: BLE001 - report any DB failure
        app.logger.error("DB health check failed: %s", exc)
        return jsonify(status="error", error=str(exc)), 503
    latency_ms = round((time.time() - start) * 1000, 1)
    return jsonify(status="ok", latency_ms=latency_ms)


@app.get("/api/instance")
def instance():
    """Which instance answered (via IMDSv2)."""
    token = requests.put(
        "http://169.254.169.254/latest/api/token",
        headers={"X-aws-ec2-metadata-token-ttl-seconds": "21600"},
        timeout=2,
    ).text
    headers = {"X-aws-ec2-metadata-token": token}
    base = "http://169.254.169.254/latest/meta-data"
    return jsonify(
        instance_id=requests.get(f"{base}/instance-id", headers=headers, timeout=2).text,
        availability_zone=requests.get(
            f"{base}/placement/availability-zone", headers=headers, timeout=2
        ).text,
        private_ip=requests.get(f"{base}/local-ipv4", headers=headers, timeout=2).text,
    )


@app.get("/api/notes")
def list_notes():
    try:
        with get_connection() as conn:
            with conn.cursor(pymysql.cursors.DictCursor) as cursor:
                cursor.execute(
                    "SELECT id, body, created_at FROM notes ORDER BY id DESC LIMIT 50"
                )
                notes = cursor.fetchall()
    except Exception as exc:  # noqa: BLE001
        app.logger.error("Listing notes failed: %s", exc)
        return jsonify(status="error", error=str(exc)), 503
    for note in notes:
        note["created_at"] = note["created_at"].isoformat()
    return jsonify(notes=notes)


@app.post("/api/notes")
def create_note():
    body = (request.get_json(silent=True) or {}).get("body", "").strip()
    if not body:
        return jsonify(status="error", error="body is required"), 400
    try:
        with get_connection() as conn:
            with conn.cursor() as cursor:
                cursor.execute("INSERT INTO notes (body) VALUES (%s)", (body,))
                note_id = cursor.lastrowid
    except Exception as exc:  # noqa: BLE001
        app.logger.error("Creating note failed: %s", exc)
        return jsonify(status="error", error=str(exc)), 503
    return jsonify(status="ok", id=note_id), 201


if __name__ == "__main__":
    init_db()
    app.run(host="127.0.0.1", port=5000)
