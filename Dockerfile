# Compiled on Ubuntu 22.04, the oldest suite served (glibc 2.35), so the one
# binary runs on every Debian and Ubuntu suite.
FROM ubuntu:22.04 AS build

ARG DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
    && apt-get install -y --no-install-recommends build-essential pkg-config curl ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# The workspace uses Rust edition 2024, newer than some suites' rustc
RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --no-modify-path --profile minimal --default-toolchain stable
ENV PATH=/root/.cargo/bin:$PATH
# Upstream's .cargo/config.toml builds for -C target-cpu=native, i.e. for the
# build machine's own CPU. RUSTFLAGS replaces that setting, so the binary runs
# on any CPU of the architecture.
ENV RUSTFLAGS="-C target-cpu=generic"
# sqlx checks its queries at compile time against the committed .sqlx/ data
ENV SQLX_OFFLINE=true

ARG PRELOAD_NG_SRC
COPY ${PRELOAD_NG_SRC} /src
WORKDIR /src
# Upstream has no releases and no CI on master: its own test suite is the gate
# for a weekly snapshot. Two tests need the host, not a container: the
# residency check needs cachestat(2), which Docker's seccomp profile blocks,
# and a container's PID namespace has no kernel threads to exclude.
RUN cargo test --release --locked --workspace --exclude xtask --no-fail-fast -- \
        --skip a_resident_map_skips_even_a_strategy_that_checks_itself \
        --skip kernel_threads_are_excluded_from_the_counts
RUN cargo build --release --locked -p cli \
    && ./target/release/cli --version

FROM ubuntu:22.04

ARG preload_ng_VERSION
ARG BUILD_VERSION
ARG FULL_VERSION
ARG ARCH
ARG UPSTREAM_COMMIT
ARG PRELOAD_NG_SRC
ARG PRELOAD_NG_DEPENDS

RUN mkdir -p /output/DEBIAN /output/usr/bin /output/usr/lib/systemd/system /output/usr/lib/systemd/user \
    /output/usr/share/doc/preload-ng/examples

COPY --from=build /src/target/release/cli /output/usr/bin/preload-ng
COPY ${PRELOAD_NG_SRC}/packaging/preload-ng.service /output/usr/lib/systemd/system/preload-ng.service
COPY ${PRELOAD_NG_SRC}/packaging/preload-ng@user.service /output/usr/lib/systemd/user/preload-ng.service
COPY ${PRELOAD_NG_SRC}/docs/config.example.toml /output/usr/share/doc/preload-ng/examples/config.example.toml

# Upstream's units, pointed at the packaged binary. postinst enables and
# starts the system one; the user one is shipped but never enabled.
# The system unit also gets CAP_SETUID/CAP_SETGID in AmbientCapabilities:
# upstream bounds them and documents them (`user =` on plugins) but leaves
# them out of the ambient set, so the daemon runs without CAP_SETUID and a
# plugin's setuid() fails with EPERM. Appended only if upstream lacks them.
RUN sed -i 's|^ExecStart=/usr/local/bin/preload-ng|ExecStart=/usr/bin/preload-ng|' \
        /output/usr/lib/systemd/system/preload-ng.service /output/usr/lib/systemd/user/preload-ng.service \
    && sed -i -e '/^AmbientCapabilities=/{/CAP_SETUID/!s/$/ CAP_SETUID/;/CAP_SETGID/!s/$/ CAP_SETGID/}' \
        /output/usr/lib/systemd/system/preload-ng.service \
    && grep -q '^AmbientCapabilities=.*CAP_SETUID' /output/usr/lib/systemd/system/preload-ng.service \
    && grep -q '^AmbientCapabilities=.*CAP_SETGID' /output/usr/lib/systemd/system/preload-ng.service \
    && grep -q '^ExecStart=/usr/bin/preload-ng ' /output/usr/lib/systemd/system/preload-ng.service \
    && grep -q '^ExecStart=/usr/bin/preload-ng$' /output/usr/lib/systemd/user/preload-ng.service

COPY output/DEBIAN/control /output/DEBIAN/
COPY output/DEBIAN/postinst output/DEBIAN/prerm output/DEBIAN/postrm /output/DEBIAN/
COPY output/copyright /output/usr/share/doc/preload-ng/
COPY output/changelog.Debian /output/usr/share/doc/preload-ng/
COPY output/README.md /output/usr/share/doc/preload-ng/

RUN sed -i "s/FULL_VERSION/$FULL_VERSION/" /output/usr/share/doc/preload-ng/changelog.Debian
RUN sed -i "s/UPSTREAM_COMMIT/$UPSTREAM_COMMIT/" /output/usr/share/doc/preload-ng/changelog.Debian
RUN sed -i "s/preload_ng_VERSION/$preload_ng_VERSION/" /output/DEBIAN/control
RUN sed -i "s/BUILD_VERSION/$BUILD_VERSION/" /output/DEBIAN/control
RUN sed -i "s/SUPPORTED_ARCHITECTURES/$ARCH/" /output/DEBIAN/control
RUN sed -i "s/PRELOAD_NG_DEPENDS/$PRELOAD_NG_DEPENDS/" /output/DEBIAN/control

# Normalise modes: COPY keeps the build host's (a 002 umask makes files group-writable)
RUN chmod -R u=rwX,go=rX /output \
    && chmod 755 /output/usr/bin/preload-ng /output/DEBIAN/postinst /output/DEBIAN/prerm /output/DEBIAN/postrm

RUN dpkg-deb -Zxz --build /output /preload-ng_${FULL_VERSION}.deb
