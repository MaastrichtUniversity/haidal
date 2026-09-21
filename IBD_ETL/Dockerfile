FROM python:3.11-slim

RUN apt-get update -qq \
    && apt-get install -y -qq curl \
    && rm -rf /var/lib/apt/lists/*

RUN pip install --no-cache-dir \
    pandas \
    openpyxl \
    requests \
    pyyaml \
    psycopg2-binary

WORKDIR /work/IBD_ETL