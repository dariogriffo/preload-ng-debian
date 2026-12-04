#!/bin/bash
set -euo pipefail

preload_ng_VERSION=${1:-}
BUILD_VERSION=${2:-}
UPSTREAM_COMMIT=${3:-}

UPSTREAM_REPO="firelzrd/preload-ng"

if [ -z "$preload_ng_VERSION" ] || [ -z "$BUILD_VERSION" ]; then
    echo "Usage: $0 <preload_ng_version> <build_version> [upstream_commit]"
    echo "Example: $0 0.4.0.20261204 1 fde5832c1b89e7c2196322546c9d87236679e25b"
    exit 1
fi

PACKAGE_NAME="preload-ng"
ORIG_TARBALL="${PACKAGE_NAME}_${preload_ng_VERSION}.orig.tar.gz"
BUILD_DIR="${PACKAGE_NAME}-${preload_ng_VERSION}"

echo "Creating the source package for preload-ng ${preload_ng_VERSION}-${BUILD_VERSION}..."

# A rebuild of a snapshot already released here (a +N build bump) must ship
# the very same orig tarball: the pool holds one per upstream version and
# reprepro refuses a different one, and nothing guarantees the archive
# download is byte-identical next time. Reuse the earlier release's copy.
if [ ! -f "$ORIG_TARBALL" ]; then
    for ((b = BUILD_VERSION - 1; b >= 1; b--)); do
        if wget -q "https://github.com/dariogriffo/preload-ng-debian/releases/download/${preload_ng_VERSION}%2B${b}/${ORIG_TARBALL}" -O "$ORIG_TARBALL"; then
            echo "  Reusing $ORIG_TARBALL from release ${preload_ng_VERSION}+${b}"
            break
        fi
        rm -f "$ORIG_TARBALL"
    done
fi

# Otherwise the orig tarball is upstream's source at the snapshot's commit
if [ ! -f "$ORIG_TARBALL" ]; then
    if [ -z "$UPSTREAM_COMMIT" ]; then
        UPSTREAM_COMMIT=$(git ls-remote "https://github.com/${UPSTREAM_REPO}.git" refs/heads/master | cut -f1)
    fi
    if ! [[ "$UPSTREAM_COMMIT" =~ ^[0-9a-f]{40}$ ]]; then
        echo "❌ Upstream commit must be a full 40-character sha, got '${UPSTREAM_COMMIT}'"
        exit 1
    fi
    echo "Downloading upstream source at ${UPSTREAM_COMMIT}..."
    wget -q "https://github.com/${UPSTREAM_REPO}/archive/${UPSTREAM_COMMIT}.tar.gz" -O "$ORIG_TARBALL"
    echo "  Downloaded $ORIG_TARBALL"
else
    echo "  Using existing $ORIG_TARBALL"
fi

build_source_package() {
    local FULL_VERSION="${preload_ng_VERSION}-${BUILD_VERSION}~griffo"
    local top

    echo "  Building source package ${FULL_VERSION}..."

    # GitHub archives extract as preload-ng-<sha>/; rename to BUILD_DIR
    # (the whole listing, not head -1: an early exit is SIGPIPE under pipefail)
    top=$(tar -tzf "$ORIG_TARBALL" | cut -d/ -f1 | sort -u)
    if [ -z "$top" ] || [ "$(printf '%s\n' "$top" | wc -l)" -ne 1 ]; then
        echo "❌ Unexpected orig tarball layout: top-level entries '${top}'"
        exit 1
    fi
    if [ -z "$UPSTREAM_COMMIT" ]; then
        UPSTREAM_COMMIT="${top#preload-ng-}"
    fi
    rm -rf "$BUILD_DIR" "$top"
    tar -xf "$ORIG_TARBALL"
    mv "$top" "$BUILD_DIR"

    # Copy Debian packaging directory
    cp -r debian "$BUILD_DIR/"

    # Generate the changelog (overwrites placeholder)
    cat > "$BUILD_DIR/debian/changelog" << EOF2
preload-ng (${FULL_VERSION}) stable; urgency=medium

  * Snapshot of ${UPSTREAM_REPO} at ${UPSTREAM_COMMIT}.

 -- Dario Griffo <dariogriffo@gmail.com>  $(date -R)
EOF2

    # Build source package (.dsc + .debian.tar.xz); reuses existing .orig.tar.gz
    dpkg-source -b "$BUILD_DIR"

    rm -rf "$BUILD_DIR"
    echo "    ${FULL_VERSION}"
}

echo ""
# One source package for every suite, as with the binaries (see build_debian.sh).
build_source_package

echo ""
echo "Source packages created successfully!"
echo ""
echo "Generated files:"
ls -la "${PACKAGE_NAME}_"*.dsc "${PACKAGE_NAME}_"*.orig.tar.gz "${PACKAGE_NAME}_"*.debian.tar.xz 2>/dev/null || true
