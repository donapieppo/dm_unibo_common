# syntax = docker/dockerfile:1
# check=error=true
#
# Common base image for all the Rails applications.
# Lives in https://github.com/donapieppo/dm_unibo_common
#
# Two targets are provided (build both from the same Dockerfile):
#
#   runtime : ruby + every shared library / font / tool needed to RUN the apps.
#             Use it as the "base" stage (and so for the final production image).
#   tooling : runtime + compilers, -dev headers, node and yarn.
#             Use it as the "tooling" stage (bundle install, yarn install,
#             assets:precompile, development image).
#
# Build:
#   docker build -f Dockerfile --target runtime -t ghcr.io/donapieppo/dm_unibo_common:3.4-runtime .
#   docker build -f Dockerfile --target tooling -t ghcr.io/donapieppo/dm_unibo_common:3.4-tooling .
#
# Use in an application Dockerfile:
#   FROM ghcr.io/donapieppo/dm_unibo_common:3.4-runtime AS base
#   FROM ghcr.io/donapieppo/dm_unibo_common:3.4-tooling AS tooling
#   ... (development / build / production stages as before)

ARG RUBY_VERSION=3.4
ARG NODE_VERSION=22.24.0

# NODE (only used as a source for node/npm/yarn binaries, not part of the final images)
FROM docker.io/library/node:${NODE_VERSION}-trixie-slim AS node_tools

# SHARED BASE
FROM docker.io/library/ruby:${RUBY_VERSION}-slim AS shared

LABEL org.opencontainers.image.authors="Pietro Donatini <pietro.donatini@unibo.it>"
LABEL org.opencontainers.image.source="https://github.com/donapieppo/dm_unibo_common"
LABEL org.opencontainers.image.description="Base image for dm_unibo_common Rails applications"

WORKDIR /rails

ENV LANG=C.UTF-8 \
    BUNDLE_PATH=/usr/local/bundle \
    BUNDLE_JOBS=4 \
    BUNDLE_RETRY=3

# Union of the runtime packages used by the applications:
#   libjemalloc2        memory allocator (preloaded below)
#   libmariadb3         mysql2 gem runtime library
RUN apt-get update -qq && \
    apt-get upgrade -y && \
    apt-get install --no-install-recommends -y \
      ca-certificates \
      libjemalloc2 \
      libmariadb3 && \
    ln -s /usr/lib/$(uname -m)-linux-gnu/libjemalloc.so.2 /usr/local/lib/libjemalloc.so && \
    rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*

ENV LD_PRELOAD="/usr/local/lib/libjemalloc.so"

# Non-root user the applications run as (uid/gid 1000)
RUN groupadd --system --gid 1000 rails && \
    useradd rails --uid 1000 --gid 1000 --create-home --shell /bin/bash

RUN echo 'alias ll="ls -l"' >> /home/rails/.bashrc
RUN echo 'PS1="DOCKER \w: "' >> /home/rails/.bashrc

# RUNTIME
FROM shared AS runtime

LABEL org.opencontainers.image.description="Base image (runtime) for dm_unibo_common Rails applications"

# Default for production images; development stages override CMD (./bin/dev)
EXPOSE 3000
CMD ["./bin/rails", "server"]

# TOOLING
FROM shared AS tooling

LABEL org.opencontainers.image.description="Base image (build/development tooling) for Rails applications"

# Packages needed to build gems and node modules
# bundle install need git, default-libmysqlclient-dev
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y \
      build-essential \
      libmariadb-dev \
      git \
      libyaml-dev \
      pkg-config \
      python-is-python3 && \
    rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*

# Node, npm and yarn copied from the official node image (same Debian release
# as the ruby image): nothing to compile.
COPY --from=node_tools /usr/local/bin/node /usr/local/bin/node
COPY --from=node_tools /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/npm
COPY --from=node_tools /opt/yarn-v1.22.22 /opt/yarn-v1.22.22
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm && \
    ln -s ../lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx && \
    ln -s /opt/yarn-v1.22.22/bin/yarn /usr/local/bin/yarn && \
    ln -s /opt/yarn-v1.22.22/bin/yarnpkg /usr/local/bin/yarnpkg

