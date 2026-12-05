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
RUN yarn workspaces focus --production

FROM node:${NODE_VERSION}-alpine${ALPINE_VERSION} AS production
ENV NODE_ENV=production
ENV PM2_HOME=/home/node/app-pm2/.pm2
ENV PNPM_HOME=/usr/local/share/pnpm
# pnpm 11 and later install global binaries into PNPM_HOME/bin.
ENV PATH=${PNPM_HOME}/bin:${PATH}

ARG PNPM_VERSION

RUN corepack enable \
 && corepack prepare pnpm@${PNPM_VERSION} --activate

# install pm2:
RUN pnpm add --global pm2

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
