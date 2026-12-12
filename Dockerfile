# syntax=docker/dockerfile:1.14


# BUILDER stage ----------------
FROM node:26.15.0-trixie@sha256:dbb2466ce9312874d6fb2e7424c0b85a11ba3da17d1c322d0760c78c47d031ff AS builder

ARG BUILD_PATH=/outline-app/build
WORKDIR $BUILD_PATH

COPY ./app .

# - install corepack (not in base image) + all deps, build, then prune to prod deps
RUN npm install -g corepack@0.37.0
RUN corepack enable
RUN yarn install --immutable
RUN yarn build
RUN yarn workspaces focus --production


# RUNTIME stage ----------------
FROM node:26.15.0-trixie-slim@sha256:d1bc497dd8ceb2b022365a924f667bca16d1cfe64079911ede70f426a8346818 AS runner

# - create non-root user with home dir + no login shell
RUN groupadd --gid 1001 app && \
    useradd --uid 1001 --gid 1001 --create-home --shell /usr/sbin/nologin app

# - rm npm/npx deps (not used at runtime). drops their bundled CVEs
RUN rm -rf /usr/local/lib/node_modules/npm \
    /usr/local/bin/npx \
    /usr/local/bin/npm

ARG RUN_PATH=/outline-app/run
WORKDIR $RUN_PATH

# - copy prod deps, built backend and frontend assets, runtime tools
COPY --from=builder --chmod=u=rwX,go=rX ./outline-app/build/node_modules ./node_modules
COPY --from=builder --chmod=u=rwX,go=rX ./outline-app/build/build ./build
COPY --from=builder --chmod=u=rwX,go=rX ./outline-app/build/public ./public
COPY --from=builder --chmod=u=rwX,go=rX ./outline-app/build/server ./server
COPY --from=builder --chmod=u=rwX,go=rX ./outline-app/build/package.json ./package.json
COPY --from=builder --chmod=u=rwX,go=rX ./outline-app/build/.sequelizerc ./.sequelizerc

ENV NODE_ENV=production

USER app

CMD ["node", "build/server/index.js"]
