# syntax=docker/dockerfile:1
# z0 node image: z0d, z0-wallet, z0-wallet-rpc, pa2-prover and z0-explorer from the
# Linux release archive.
#
# The archive is taken from dist/ when one is there, otherwise downloaded from the z0 release
# page (Z0_VERSION, Z0_COMMIT) and checked against Z0_SHA256. The binaries need glibc 2.35 or
# newer; Debian 13 has 2.41.

ARG BASE=debian:13-slim

FROM ${BASE} AS release
ARG Z0_VERSION=2.0.0
ARG Z0_COMMIT=
ARG Z0_SHA256=
ARG Z0_URL=https://github.com/z0-Network/z0/releases/download/v${Z0_VERSION}/z0-${Z0_VERSION}-g${Z0_COMMIT}-x86_64-linux-gnu.tar.gz
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl \
 && rm -rf /var/lib/apt/lists/*
COPY dist/ /dist/
RUN set -eu; \
    archive=$(find /dist -maxdepth 1 -name "z0-*-x86_64-linux-gnu.tar.gz" | sort | tail -n 1); \
    if [ -z "$archive" ]; then \
        [ -n "$Z0_COMMIT" ] || { echo "Z0_COMMIT is required to download the archive" >&2; exit 1; }; \
        [ -n "$Z0_SHA256" ] || { echo "Z0_SHA256 is required to download $Z0_URL" >&2; exit 1; }; \
        archive=/dist/z0.tar.gz; \
        curl -fsSL --retry 3 -o "$archive" "$Z0_URL"; \
    fi; \
    if [ -n "$Z0_SHA256" ]; then echo "$Z0_SHA256  $archive" | sha256sum -c -; fi; \
    mkdir /z0; \
    tar -xzf "$archive" -C /z0 --strip-components=1; \
    cd /z0 && sha256sum -c --quiet SHA256SUMS

FROM ${BASE}
ARG Z0_VERSION=2.0.0
LABEL org.opencontainers.image.title="z0" \
      org.opencontainers.image.description="z0 node, wallet server and block explorer" \
      org.opencontainers.image.vendor="z0 Network" \
      org.opencontainers.image.version="${Z0_VERSION}" \
      org.opencontainers.image.source="https://github.com/z0-Network/z0-Docker" \
      org.opencontainers.image.licenses="MIT"
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl tini \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --system --uid 10001 --user-group --home-dir /data --shell /usr/sbin/nologin z0 \
 && mkdir -p /data \
 && chown z0:z0 /data
COPY --from=release /z0/bin/z0d /z0/bin/z0-wallet /z0/bin/z0-wallet-rpc /z0/bin/pa2-prover* /z0/bin/z0-explorer /usr/local/bin/
COPY --from=release /z0/network/ /opt/z0/network/
COPY --from=release /z0/examples/ /opt/z0/examples/
COPY --from=release /z0/LICENSE /z0/THIRD_PARTY_NOTICES.md /z0/BUILDINFO /opt/z0/
COPY --chmod=755 docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN z0d --version && z0d capabilities && grep -q "^Z0D_ARGS=.*--seed " /opt/z0/examples/main.env

ENV Z0_NETWORK=main
USER z0
WORKDIR /data
VOLUME /data
EXPOSE 9930 9931 9940 9950
STOPSIGNAL SIGTERM
ENTRYPOINT ["/usr/bin/tini", "--", "docker-entrypoint.sh"]
CMD ["node"]
