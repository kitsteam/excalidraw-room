ARG NODE_VERSION=24.22.3
ARG ALPINE_VERSION=3.24
ARG PNPM_VERSION=12.25.1

FROM node:${NODE_VERSION}-alpine${ALPINE_VERSION} AS development

ARG PNPM_VERSION

WORKDIR /home/node/app

RUN corepack enable \
 && corepack prepare pnpm@${PNPM_VERSION} --activate

COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
RUN pnpm install --frozen-lockfile

FROM node:${NODE_VERSION}-alpine${ALPINE_VERSION} AS production_buildstage

ARG PNPM_VERSION

WORKDIR /home/node/app

RUN corepack enable \
 && corepack prepare pnpm@${PNPM_VERSION} --activate

# The build needs the dev dependencies (tsc), so pnpm installs them although
# NODE_ENV is production.
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
RUN pnpm install --frozen-lockfile --prod=false

ENV NODE_ENV=production

COPY tsconfig.json ./
COPY src ./src
RUN pnpm build

# Drop the dev dependencies, so the image holds runtime packages only.
RUN pnpm prune --prod

FROM node:${NODE_VERSION}-alpine${ALPINE_VERSION} AS pm2_install

ARG PNPM_VERSION

ENV PNPM_HOME=/usr/local/share/pnpm
# pnpm 11 and later install global binaries into PNPM_HOME/bin.
ENV PATH=${PNPM_HOME}/bin:${PATH}

# Install pm2 here, so the production image needs no package manager.
RUN corepack enable \
 && corepack prepare pnpm@${PNPM_VERSION} --activate \
 && pnpm add --global pm2

# The production image starts from plain Alpine and receives only what the
# container runs. The official Node.js image also carries npm and yarn, which
# nothing in the container calls, and scanners report their CVEs for every release.
FROM alpine:${ALPINE_VERSION} AS production
ENV NODE_ENV=production
ENV PM2_HOME=/home/node/app-pm2/.pm2
ENV PNPM_HOME=/usr/local/share/pnpm
# pnpm 11 and later install global binaries into PNPM_HOME/bin.
ENV PATH=${PNPM_HOME}/bin:${PATH}

# libstdc++ is the C++ runtime the node binary links against. The upgrade
# installs the patched zlib, OpenSSL and BusyBox packages, because the base
# image still contains the releases before the security fixes.
RUN apk upgrade --no-cache zlib libssl3 libcrypto3 busybox busybox-binsh ssl_client \
 && apk add --no-cache libstdc++

# The binary the build stages ran, so NODE_VERSION sets the version once.
COPY --from=pm2_install /usr/local/bin/node /usr/local/bin/node
# The pnpm global directory holds pm2 and the pm2-runtime command shim.
COPY --from=pm2_install /usr/local/share/pnpm /usr/local/share/pnpm

# Create direcotry for pm2:
RUN mkdir -p /home/node/app-pm2/ && chown -R nobody:nobody /home/node/app-pm2/

# switch to app directory:
WORKDIR /home/node/app

# copy config and app:
COPY --chown=nobody:nobody pm2.production.json /home/node/app/
# The package.json names the app in the SBOM and sets "type": "module".
COPY --chown=nobody:nobody package.json /home/node/app/
COPY --chown=nobody:nobody --from=production_buildstage /home/node/app/dist /home/node/app/dist
COPY --chown=nobody:nobody --from=production_buildstage /home/node/app/node_modules /home/node/app/node_modules

USER nobody

CMD ["pm2-runtime", "/home/node/app/pm2.production.json"]
