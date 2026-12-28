#!/bin/bash
#########################################################################
#
# Build recipe for Headbox debian package
#
# (C) bitkeeper 2026 http://moodeaudio.org
# License: GPLv3
#
#########################################################################

. ../../scripts/rebuilder.lib.sh


PKG="headbox_0.7.4-1moode1"

PKG_SOURCE_GIT="https://github.com/bitkeeper/headbox.git"
PKG_SOURCE_GIT_TAG="v0.7.4"

rbl_check_build_dep python3-jsonpath-ng
rbl_check_build_dep python3-socketio

rbl_prepare_from_git_with_deb_repo

#------------------------------------------------------------
# Custom part of the packing

# Compare only the upstream part of the version, so a Debian revision (-1moode1) is allowed
rbl_patch $BASE_DIR/debian.rules.patch

# The moOde version has a Debian revision, which the native source format does not allow
echo "3.0 (quilt)" > debian/source/format

DEBFULLNAME=$DEBFULLNAME DEBEMAIL=$DEBEMAIL dch -b --newversion $FULL_VERSION "Rebuild for moOde."

#------------------------------------------------------------

rbl_build
echo "done"
