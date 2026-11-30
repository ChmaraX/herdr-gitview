# The herdr-gitview test box: the real Herdr app (the official Linux release)
# and herdr-core on a virtual X display, offline, with the Rust toolchain and
# every crate of Cargo.lock already built, git, nvim and Node (the mods' unit
# tests). Nothing in it reaches the person's screen, keyboard, pointer or
# files; a worktree is mounted read-only and copied in. See tests/box/README.md.
#
# Build with `tests/box/box build`: it passes the repo as the `src` context
# (only Cargo.toml and Cargo.lock are read from it).

# Cargo.toml/Cargo.lock with the crate's own version zeroed, so a release bump
# doesn't rebuild the (slow) crates layer below.
FROM debian:trixie-slim AS manifests
COPY --from=src Cargo.toml Cargo.lock /m/
RUN sed -i '0,/^version = .*/s//version = "0.0.0"/' /m/Cargo.toml \
 && awk '/^name = "herdr-gitview"$/{print; p=1; next} p && /^version = /{print "version = \"0.0.0\""; p=0; next} {p=0; print}' \
      /m/Cargo.lock >/m/Cargo.lock.n && mv /m/Cargo.lock.n /m/Cargo.lock

FROM rust:1.97-trixie
ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 LC_ALL=C.UTF-8
# Xvfb + xdotool + python3-xlib: the display and real X input (XTest). librsvg: the cursor
# SVGs (box scene). Mesa: software Vulkan/GL (the app renders on the CPU). ffmpeg: the clips.
# neovim: Enter's editor and tests/nvim_open.rs.
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl xz-utils git jq procps bash zsh lsof neovim \
      xvfb xauth x11-utils xdotool xclip python3 python3-xlib librsvg2-bin \
      mesa-vulkan-drivers libvulkan1 libegl1 libgl1-mesa-dri \
      libxcb1 libxkbcommon0 libxkbcommon-x11-0 libwayland-client0 libfontconfig1 libfreetype6 \
      fonts-dejavu-core fonts-noto-color-emoji ffmpeg imagemagick \
    && rm -rf /var/lib/apt/lists/* \
    && rustup component add rustfmt clippy
ARG HERDR_APP=0.1.18
ARG HERDR_CORE=0.1.22
ARG NODE=24.11.1
RUN set -e; arch=$(uname -m); case $arch in aarch64) a=aarch64 n=arm64 ;; x86_64) a=x86_64 n=x64 ;; *) exit 1 ;; esac; \
    mkdir -p /opt/herdr /opt/node; \
    curl -fsSL "https://releases.herdr.dev/app/${HERDR_APP}/herdr-app-linux-${a}.tar.gz" | tar xz -C /opt/herdr; \
    curl -fsSL "https://releases.herdr.dev/core/${HERDR_CORE}/herdr-core-linux-${a}.tar.gz" | tar xz -C /opt/herdr; \
    curl -fsSL "https://nodejs.org/dist/v${NODE}/node-v${NODE}-linux-${n}.tar.xz" | tar xJ -C /opt/node --strip-components=1; \
    ln -s /opt/herdr/herdr-app/herdr-app /usr/local/bin/herdr-app; \
    ln -s /opt/herdr/herdr-core /usr/local/bin/herdr-core; ln -s /opt/herdr/herdr-core /usr/local/bin/hc; \
    ln -s /opt/node/bin/node /usr/local/bin/node; \
    herdr-app --version; hc --version; node --version; nvim --version | head -1; git --version
# Links the app would open are logged, never opened.
RUN printf '#!/bin/sh\necho "$*" >> /tmp/opened.log\n' > /usr/local/bin/xdg-open && chmod +x /usr/local/bin/xdg-open
RUN useradd -m -u 1000 -s /bin/bash box && mkdir -p /cargo-target && chown -R box:box /usr/local/cargo /cargo-target
ENV CARGO_TARGET_DIR=/cargo-target CARGO_NET_OFFLINE=true
USER box
RUN printf '# test box\n' > /home/box/.zshrc && printf '# test box\n' > /home/box/.zprofile \
 && git config --global init.defaultBranch main
# Every crate of Cargo.lock fetched and built (debug for test and clippy, release for the app's
# binary) at the path the box builds from (~/src), so a run builds herdr-gitview itself only.
COPY --from=manifests --chown=box:box /m/Cargo.toml /m/Cargo.lock /home/box/src/
RUN cd /home/box/src && mkdir -p src examples && echo 'fn main() {}' >src/main.rs && : >src/lib.rs \
 && cp src/main.rs examples/bench_render.rs \
 && CARGO_NET_OFFLINE=false cargo fetch --locked \
 && cargo build --release --locked && cargo test --locked --no-run && cargo clippy --locked --all-targets \
 && rm -rf /cargo-target/*/herdr-gitview* /cargo-target/*/deps/*herdr_gitview* /cargo-target/*/.fingerprint/herdr-gitview-* \
      /cargo-target/*/examples /home/box/src && du -sh /cargo-target /usr/local/cargo/registry
USER root
COPY image/ /opt/box/
RUN chmod +x /opt/box/*.sh /opt/box/*.py
USER box
WORKDIR /home/box
ENTRYPOINT ["/opt/box/entry.sh"]
