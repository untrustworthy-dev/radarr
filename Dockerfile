ARG BASE_IMAGE=cgr.dev/chainguard/wolfi-base:latest

#=============#
# Build Stage #
#=============#
FROM ${BASE_IMAGE} AS build_radarr
LABEL stage=build

WORKDIR /build

RUN --mount=type=cache,target=/var/cache,sharing=locked apk upgrade && apk add bash ca-certificates curl jq

SHELL ["/bin/bash", "-c"]

# strip the built-in updater, use container updates
RUN --mount=type=bind,source=.github/dependency-versions.json,target=/build/dv.json \
    --mount=type=bind,source=scripts/fetch-dep.sh,target=/usr/local/bin/fetch-dep <<ENDRUN
set -uex
umask 0022
fetch-dep radarr radarr/bin
rm -rf radarr/bin/Radarr.Update
branch=$(jq -er '.radarr.url' dv.json | sed -nE 's#.*/Radarr\.([a-z]+)\.[0-9.]+\.linux-core-x64\.tar\.gz$#\1#p')
test -n "${branch}"
printf 'UpdateMethod=docker\nBranch=%s\nPackageAuthor=selfbuilt\n' "${branch}" > radarr/package_info
ENDRUN

#===============#
# Runtime Stage #
#===============#
FROM ${BASE_IMAGE} AS radarr
ARG SOURCE_DATE_EPOCH=0

RUN --mount=type=cache,target=/var/cache,sharing=locked \
    --mount=type=bind,from=build_radarr,source=/build/radarr,target=/mnt/radarr \
    --mount=type=bind,source=files,target=/mnt/files <<ENDRUN
set -uex
umask 0022
apk add --no-interactive ca-certificates-bundle curl libcurl-minimal libicu79 libstdc++ openssl-4.0-libssl tzdata
mkdir -p /opt/radarr
cp -a /mnt/radarr/. /opt/radarr
cp -a /mnt/files/. /
find /entry.d -type f -regex '.*\.\(sh\|envsh\)$' -print0 | xargs -r0 chmod +x
chmod +x /entry.sh
mkdir -p /config
chmod 700 /config
chown nonroot:nonroot /config
find / -xdev -exec touch -hd "@${SOURCE_DATE_EPOCH}" {} + || true
ENDRUN

ENV APP_BIN=Radarr \
    HOME=/config \
    XDG_CONFIG_HOME=/config \
    RADARR__LOG__ANALYTICSENABLED=False
EXPOSE 7878
HEALTHCHECK --interval=30s --timeout=5s --start-period=90s --retries=5 \
  CMD [ "curl", "-fsSg", "-o", "/dev/null", "--max-time", "2", "-K", "/tmp/healthcheck.curl" ]
VOLUME [ "/config", "/media", "/downloads" ]
USER nonroot
ENTRYPOINT [ "/entry.sh" ]
CMD [ "/opt/radarr/bin/Radarr", "-nobrowser", "-data=/config" ]
