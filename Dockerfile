# syntax=docker/dockerfile:1.14


# BUILDER stage
FROM node:26.13.0-trixie@sha256:438603bbb5cda404b9416f0b5c8026f61501ab911760d861ec28c36b5d675725 AS builder

ARG BUILD_PATH=/outline-app/build
WORKDIR $BUILD_PATH

COPY ./app .

RUN npm install -g corepack@0.37.0
RUN corepack enable
RUN yarn install --immutable
RUN yarn build
RUN yarn workspaces focus --production


# RUNTIME stage
FROM node:26.13.0-trixie-slim@sha256:5adad64f9a1fca2d51972caa65983634c8a774eb300d72b20f7f2a0f60368072 AS runner

RUN groupadd --gid 1001 app && \
    useradd --uid 1001 --gid 1001 --create-home --shell /usr/sbin/nologin app

ARG RUN_PATH=/outline-app/run
WORKDIR $RUN_PATH

COPY --from=builder --chmod=u=rwX,go=rX ./outline-app/build/node_modules ./node_modules
COPY --from=builder --chmod=u=rwX,go=rX ./outline-app/build/build ./build
COPY --from=builder --chmod=u=rwX,go=rX ./outline-app/build/public ./public
COPY --from=builder --chmod=u=rwX,go=rX ./outline-app/build/server ./server
COPY --from=builder --chmod=u=rwX,go=rX ./outline-app/build/package.json ./package.json
COPY --from=builder --chmod=u=rwX,go=rX ./outline-app/build/.sequelizerc ./.sequelizerc

ENV NODE_ENV=production

USER app

CMD ["node", "build/server/index.js"]

