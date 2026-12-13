# hub-luci - immagine minima, utente non root. Il filesystem sara' read-only (vedi compose.yaml).
#
# Digest dell'indice OCI python:3.13-slim, letto da registry-1.docker.io il 2026-12-04
# (header Docker-Content-Digest, verificato come sha256 del manifest).
# Lo stesso valore e' usato in entrambi gli stage.
ARG PYTHON_IMAGE=python:3.13-slim@sha256:168d3a5d10f2152f8e8d77b6843ac82c22a846cfefeef7afdf9aa630404e82a7
FROM ${PYTHON_IMAGE} AS build
COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir --require-hashes --prefix=/install -r /tmp/requirements.txt

FROM ${PYTHON_IMAGE}
COPY --from=build /install /usr/local
COPY app/hubluci /app/hubluci
ENV PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1 PYTHONPATH=/app HUB_DATA=/data
WORKDIR /app
# Utente di runtime: [UTENTE] su [HOST_HUB] e' uid/gid 1001:1001.
# compose.yaml imposta user: ${HUB_UID}:${HUB_GID} (scritti da deploy/avvia.sh con id -u / id -g),
# cosi' i file in /srv/data/hub-luci restano accessibili. USER qui usa lo stesso 1001:1001,
# quindi l'immagine non parte come root nemmeno se viene avviata senza compose.
# Non usare un uid fittizio (es. 10001): sarebbe in contraddizione con compose e con i file sul disco.
USER 1001:1001
ENTRYPOINT ["python", "-m", "hubluci"]
CMD ["serve"]
