import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import pymysql
import redis
import requests
from celery import Celery


PROBE_TIMEOUT = 3
CELERY_WORKER = "celery@impresso-celery"
celery = Celery(
    broker="redis://dragonfly:6379/4",
    set_as_current=False,
    broker_connection_timeout=PROBE_TIMEOUT,
    broker_transport_options={
        "socket_connect_timeout": PROBE_TIMEOUT,
        "socket_timeout": PROBE_TIMEOUT,
    },
)


def check_dragonfly():
    with redis.Redis(
        host="dragonfly",
        socket_connect_timeout=PROBE_TIMEOUT,
        socket_timeout=PROBE_TIMEOUT,
    ) as client:
        return client.ping()


def check_celery():
    with celery.connection_for_write() as connection:
        connection.ensure_connection(max_retries=0)
        replies = celery.control.ping(
            connection=connection, destination=[CELERY_WORKER], timeout=PROBE_TIMEOUT
        )
    return any(reply.get(CELERY_WORKER) == {"ok": "pong"} for reply in replies)


def check_solr():
    url = os.environ["SOLR_BASE_URL"].rstrip("/")
    collection = os.environ["SOLR_CONTENT_ITEM_INDEX"]
    response = requests.get(
        f"{url}/{collection}/select",
        params={"q": "*:*", "rows": 0, "wt": "json"},
        auth=(os.environ["SOLR_READER_USERNAME"], os.environ["SOLR_READER_PASSWORD"]),
        timeout=PROBE_TIMEOUT,
        allow_redirects=False,
    )
    return response.status_code == 200 and response.json()["responseHeader"]["status"] == 0


def check_database():
    with pymysql.connect(
        host=os.environ["DB_HOSTNAME"],
        database=os.environ["DB_DATABASE"],
        user=os.environ["DB_USERNAME"],
        password=os.environ["DB_PASSWORD"],
        connect_timeout=PROBE_TIMEOUT,
        read_timeout=PROBE_TIMEOUT,
        write_timeout=PROBE_TIMEOUT,
    ) as connection:
        with connection.cursor() as cursor:
            cursor.execute("SELECT 1")
            return cursor.fetchone() == (1,)


CHECKS = {
    "/dragonfly": check_dragonfly,
    "/celery": check_celery,
    "/solr": check_solr,
    "/database": check_database,
}


class ProbeHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        check = CHECKS.get(self.path)
        if check is None:
            self.send_error(404)
            return

        try:
            healthy = check()
        except Exception as error:
            self.log_error("%s probe failed (%s)", self.path, type(error).__name__)
            healthy = False

        self.send_response(200 if healthy else 503)
        self.end_headers()

    def log_request(self, code="-", size="-"):
        pass


if __name__ == "__main__":
    with ThreadingHTTPServer(("0.0.0.0", 8080), ProbeHandler) as server:
        server.serve_forever()
