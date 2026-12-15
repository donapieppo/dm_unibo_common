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

# SHARED BASE
# The floating 3.4 tag follows the newest Ruby 3.4 patch release. The slim
# variant is Debian based (not Ubuntu).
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
#   default-mysql-client mysql/mariadb command line client (pls)
#   ca-certificates     https
RUN apt-get update -qq && \
    apt-get upgrade -y && \
    apt-get install --no-install-recommends -y \
      ca-certificates \
      default-mysql-client \
      libjemalloc2 \
      libmariadb3 && \
    ln -s /usr/lib/$(uname -m)-linux-gnu/libjemalloc.so.2 /usr/local/lib/libjemalloc.so

ENV LD_PRELOAD="/usr/local/lib/libjemalloc.so"

# Non-root user the applications run as (uid/gid 1000)
RUN groupadd --system --gid 1000 rails && \
    useradd rails --uid 1000 --gid 1000 --create-home --shell /bin/bash

RUN echo 'alias ll="ls -l"' >> /home/rails/.bashrc
RUN echo 'PS1="DOCKER \w: "' >> /home/rails/.bashrc

# RUNTIME
FROM shared AS runtime

LABEL org.opencontainers.image.description="Base image (runtime) for dm_unibo_common Rails applications"

# Keep the runtime image lean. The shared parent retains apt metadata so the
# tooling branch can install its packages without another apt-get update.
RUN rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*

# Default for production images; development stages override CMD (./bin/dev)
EXPOSE 3000
CMD ["./bin/rails", "server"]

# TOOLING
FROM shared AS tooling

LABEL org.opencontainers.image.description="Base image (build/development tooling) for Rails applications"

# Packages needed to build gems and node modules
RUN apt-get install --no-install-recommends -y \
      build-essential \
      curl \
      default-libmysqlclient-dev \
      git \
      libyaml-dev \
      node-gyp \
      pkg-config \
      python-is-python3 \
      xz-utils && \
    rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*

# Node and yarn. Node is compiled from source by node-build, which is by far
# the slowest step of the application builds: doing it here once avoids it everywhere.
# Override at build time (--build-arg NODE_VERSION=...) for apps needing another version.
ARG NODE_VERSION=24.22.1
ARG NODE_BUILD_REF=v5.4.63
ARG YARN_VERSION=1.22.22
ENV PATH=/usr/local/node/bin:$PATH

RUN mkdir -p /tmp/node-build && \
    curl -fsSL "https://github.com/nodenv/node-build/archive/${NODE_BUILD_REF}.tar.gz" | tar xz -C /tmp/node-build --strip-components=1 && \
    /tmp/node-build/bin/node-build "${NODE_VERSION}" /usr/local/node && \
    npm install -g yarn@"${YARN_VERSION}" && \
    rm -rf /tmp/node-build /tmp/node-*

