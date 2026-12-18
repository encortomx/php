# syntax=docker/dockerfile:1
# Hardened FrankenPHP + Laravel base image. See README.md.
ARG FRANKENPHP_IMAGE

# ---- builder: Debian with PHP, FrankenPHP, the base extensions and the build tools.
FROM ${FRANKENPHP_IMAGE} AS builder
# A new day reruns the upgrade instead of reusing yesterday's packages.
ARG BUILD_DATE=unset
RUN apt-get update \
 && apt-get -y upgrade \
 && apt-get install -y --no-install-recommends \
      curl procps sleepenh tini netbase media-types tzdata ca-certificates libcap2-bin \
 && rm -rf /var/lib/apt/lists/*
COPY --chmod=755 bin/pkg-closure /usr/local/bin/pkg-closure
