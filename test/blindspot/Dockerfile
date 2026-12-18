# Negative control for the scanner: a runtime that gains libexpat1 as trixie
# shipped it (2.7.1-2), before its security updates, through pkg-closure.
# Trivy must flag it; if it does not, the dpkg metadata is not reaching it.
ARG RUNTIME
ARG BUILDER

FROM ${RUNTIME} AS runtime

FROM ${BUILDER} AS old
COPY --from=runtime /etc/image-build-id /tmp/runtime-build-id
COPY --from=runtime /var/lib/dpkg/status.d /tmp/runtime/var/lib/dpkg/status.d
RUN echo "deb [check-valid-until=no] https://snapshot.debian.org/archive/debian/20250810T000000Z trixie main" \
      > /etc/apt/sources.list.d/snapshot.list \
 && apt-get update -o Acquire::Check-Valid-Until=false \
 && apt-get install -y --no-install-recommends libexpat1=2.7.1-2 \
 && pkg-closure --base /tmp/runtime --runtime-build-id /tmp/runtime-build-id --out /out \
      "$(dpkg -L libexpat1 | grep -E '/libexpat\.so\.[0-9]+$' | head -n1)"

FROM ${RUNTIME}
COPY --from=old /out/ /
