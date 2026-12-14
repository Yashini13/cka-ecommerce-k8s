import os, json
from flask import Flask, jsonify
import psycopg2, redis

app = Flask(__name__)
VERSION = os.getenv("APP_VERSION", "v1")
POD = os.getenv("HOSTNAME", "unknown")
r = redis.Redis(host=os.getenv("REDIS_HOST", "redis"), port=6379, socket_timeout=2)


def db():
    return psycopg2.connect(
        host=os.getenv("DB_HOST", "postgres"),
        dbname=os.environ["POSTGRES_DB"],
        user=os.environ["POSTGRES_USER"],
        password=os.environ["POSTGRES_PASSWORD"],
        connect_timeout=3,
    )


@app.route("/healthz")
def healthz():
    return "ok"


@app.route("/ready")
def ready():
    try:
        db().close()
        return "ready"
    except Exception as e:
        return str(e), 503


@app.route("/api/version")
def version():
    return jsonify(version=VERSION, pod=POD)


@app.route("/api/products")
def products():
    try:
        cached = r.get("products")
    except Exception:
        cached = None
    if cached:
        return jsonify(source="cache", pod=POD, items=json.loads(cached))
    c = db()
    cur = c.cursor()
    cur.execute("SELECT id, name FROM products ORDER BY id")
    rows = [{"id": i, "name": n} for i, n in cur.fetchall()]
    c.close()
    try:
        r.setex("products", 30, json.dumps(rows))
    except Exception:
        pass
    return jsonify(source="db", pod=POD, items=rows)


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000)
