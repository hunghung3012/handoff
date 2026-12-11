FROM python:3.12-slim
ARG SERVICE
RUN pip install --no-cache-dir uv
WORKDIR /app
COPY data ./data
COPY services/${SERVICE} ./svc
WORKDIR /app/svc
RUN uv sync --no-dev
ENV SERVICE=${SERVICE}
CMD ["sh", "-c", "uv run uvicorn ${SERVICE}.main:app --host 0.0.0.0 --port $([ \"$SERVICE\" = estimator ] && echo 8001 || echo 8002)"]
