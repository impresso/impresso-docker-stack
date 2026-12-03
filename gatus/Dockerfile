FROM python:3.13-alpine

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir --only-binary=:all: -r requirements.txt

COPY probes.py .
USER 65534:65534
CMD ["python", "-u", "probes.py"]
