#!/bin/bash
# Builds the preload-ng .deb for one architecture from an upstream commit.
#
# Upstream (firelzrd/preload-ng) publishes no releases, tags or binaries, so
# the daemon is compiled here, natively: amd64 on an amd64 host, arm64 on an
# arm64 host (GitHub's ubuntu-24.04-arm runner). The packages are weekly
# snapshots of upstream's master branch, versioned <cargo version>.<YYYYMMDD>.

preload_ng_VERSION=$1
BUILD_VERSION=$2
ARCH=${3:-amd64}
UPSTREAM_COMMIT=${4:-}

UPSTREAM_REPO="firelzrd/preload-ng"
UPSTREAM_BRANCH="master"

if [ -z "$preload_ng_VERSION" ] || [ -z "$BUILD_VERSION" ]; then
    echo "Usage: $0 <preload_ng_version> <build_version> [architecture] [upstream_commit]"
    echo "Example: $0 0.4.0.20261204 1 amd64 fde5832c1b89e7c2196322546c9d87236679e25b"
    echo "Supported architectures: amd64, arm64 (the host's own: the build is native)"
    echo "Without a commit, upstream's current ${UPSTREAM_BRANCH} is built."
    exit 1
fi

if ! [[ "$preload_ng_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]{8}$ ]]; then
    echo "❌ Version must be <cargo version>.<YYYYMMDD>, e.g. 0.4.0.20261204"
    exit 1
fi

# Runtime dependencies, measured on the built binary (readelf -d and
# --dyn-syms): glibc 2.34, libgcc_s; SQLite is linked in. Built on Ubuntu
# 22.04, so the floor stays at or below jammy's 2.35 and it runs on every
# suite. adduser: postinst creates the preload-ng group the unit runs with.
# procps: the unit reloads with /bin/kill, which minimal images lack.
PRELOAD_NG_DEPENDS="libc6 (>= 2.34), libgcc-s1, adduser, procps"

case "$ARCH" in
    amd64|arm64) ;;
    *)
        echo "❌ Unsupported architecture: $ARCH"
        echo "Supported architectures: amd64, arm64"
        exit 1
        ;;
esac

HOST_ARCH=$(dpkg --print-architecture 2>/dev/null || true)
if [ -z "$HOST_ARCH" ]; then
    case "$(uname -m)" in
        x86_64) HOST_ARCH=amd64 ;;
        aarch64) HOST_ARCH=arm64 ;;
        *) HOST_ARCH=$(uname -m) ;;
    esac
fi
if [ "$ARCH" != "$HOST_ARCH" ]; then
    echo "❌ $ARCH is compiled natively and this host is $HOST_ARCH"
    exit 1
fi

if [ -z "$UPSTREAM_COMMIT" ]; then
    UPSTREAM_COMMIT=$(git ls-remote "https://github.com/${UPSTREAM_REPO}.git" "refs/heads/${UPSTREAM_BRANCH}" | cut -f1)
fi
if ! [[ "$UPSTREAM_COMMIT" =~ ^[0-9a-f]{40}$ ]]; then
    echo "❌ Upstream commit must be a full 40-character sha, got '${UPSTREAM_COMMIT}'"
    exit 1
fi

SRC_DIR="preload-ng-src"
rm -rf "$SRC_DIR"
mkdir -p "$SRC_DIR"
if ! wget -q "https://github.com/${UPSTREAM_REPO}/archive/${UPSTREAM_COMMIT}.tar.gz" -O "$SRC_DIR.tar.gz"; then
    echo "❌ Failed to download upstream source at ${UPSTREAM_COMMIT}"
    exit 1
fi
tar -xzf "$SRC_DIR.tar.gz" -C "$SRC_DIR" --strip-components=1
rm -f "$SRC_DIR.tar.gz"
for f in Cargo.toml Cargo.lock LICENSE crates/cli/Cargo.toml .sqlx \
         packaging/preload-ng.service packaging/preload-ng@user.service docs/config.example.toml; do
    if [ ! -e "$SRC_DIR/$f" ]; then
        echo "❌ Unexpected source layout: $SRC_DIR/$f not found"
        exit 1
    fi
done
# The units are patched to /usr/bin below: fail loudly if that line moves
for f in packaging/preload-ng.service packaging/preload-ng@user.service; do
    if ! grep -q '^ExecStart=/usr/local/bin/preload-ng' "$SRC_DIR/$f"; then
        echo "❌ $f no longer starts /usr/local/bin/preload-ng; review the unit"
        exit 1
    fi
done

# The snapshot version starts with the daemon's own version at that commit,
# so preload-ng --version and the package agree.
CARGO_VERSION=$(sed -n 's/^version = "\(.*\)"$/\1/p' "$SRC_DIR/crates/cli/Cargo.toml" | head -1)
if [ "${preload_ng_VERSION%.*}" != "$CARGO_VERSION" ]; then
    echo "❌ Version $preload_ng_VERSION does not start with the daemon's version $CARGO_VERSION at ${UPSTREAM_COMMIT}"
    exit 1
fi

# One package for every suite, versioned <ver>-<build>~griffo: the ~ keeps it
# below a distro's own build of the same version.
FULL_VERSION="$preload_ng_VERSION-${BUILD_VERSION}~griffo_${ARCH}"
echo "🚀 Building preload-ng $FULL_VERSION from ${UPSTREAM_REPO}@${UPSTREAM_COMMIT}"

if ! docker build . -t "preload-ng-$ARCH" \
    --build-arg preload_ng_VERSION="$preload_ng_VERSION" \
    --build-arg BUILD_VERSION="$BUILD_VERSION" \
    --build-arg FULL_VERSION="$FULL_VERSION" \
    --build-arg ARCH="$ARCH" \
    --build-arg UPSTREAM_COMMIT="$UPSTREAM_COMMIT" \
    --build-arg PRELOAD_NG_SRC="$SRC_DIR" \
    --build-arg PRELOAD_NG_DEPENDS="$PRELOAD_NG_DEPENDS"; then
    echo "❌ Failed to build Docker image for $ARCH"
    exit 1
fi

id="$(docker create "preload-ng-$ARCH")"
if ! docker cp "$id:/preload-ng_$FULL_VERSION.deb" - > "./preload-ng_$FULL_VERSION.deb"; then
    echo "❌ Failed to extract .deb package for $ARCH"
    exit 1
fi
docker rm "$id" >/dev/null || true

if ! tar -xf "./preload-ng_$FULL_VERSION.deb"; then
    echo "❌ Failed to extract .deb contents for $ARCH"
    exit 1
fi

rm -rf "$SRC_DIR"
echo "✅ Successfully built preload-ng_$FULL_VERSION.deb"
