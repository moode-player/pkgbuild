#!/bin/bash
#########################################################################
#
# Build recipe for camillagui + camillagui-backend debian package
#
# (C) bitkeeper 2021 http://moodeaudio.org
# License: GPLv3
#
#########################################################################

. ../../scripts/rebuilder.lib.sh

PKG="camillagui_5.0.0-1moode1~dev5"

PKG_SOURCE_GIT="https://github.com/HEnquist/camillagui-backend.git"
PKG_SOURCE_GIT_TAG="v5.0.0-beta.3"


# gui is a react app normally below does the trick, but the we need a more recent version of npm
#rbl_check_build_dep npm
#!/bin/bash
set -e

CURRENT_MAJOR=$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)

if [ "$CURRENT_MAJOR" -lt 24 ]; then
    echo "Current Node.js: $(node --version 2>/dev/null || echo "not installed")"
    echo "Installing Node.js 24 LTS..."

    curl -fsSL https://deb.nodesource.com/setup_24.x | sudo -E bash -
    sudo apt-get install -y nodejs

    echo "Node.js: $(node --version)"
    echo "npm:      $(npm --version)"

    sudo npm install -g npm@latest
else
    echo "Node.js $(node --version) is already >= 24. No action required."
fi

# For packign fpm is used, which is created with Ruby
rbl_check_fpm

rbl_prepare_clone_from_git $PKG_SOURCE_GIT $PKG_SOURCE_GIT_TAG

# ------------------------------------------------------------
# Custom part of the packing

echo "build root : $BUILD_ROOT_DIR"
# ---------------------------------------------------------------
# A. camillagui
# ---------------------------------------------------------------

cd frontend
npm install
npx update-browserslist-db@latest

npm run-script build --force
if [[ ! $? -eq 0 ]];
then
    echo "${RED} Error: npm build  failed.${NORMAL}"
    cd ..
    exit 1
else
    echo "${GREEN} npm build is ok.${NORMAL}"
fi
cd ..

# ---------------------------------------------------------------
# B. camillagui-backend
# ---------------------------------------------------------------
# RUSTFLAGS='-C target-feature=+neon -C target-cpu=native' cargo build --release

cd api
RUSTFLAGS='-C target-cpu=cortex-a53' cargo build --release

cd ..

# ---------------------------------------------------------------
# C. packing
# ---------------------------------------------------------------

# Create the package
# setup a directory structure for the files which should end up in the deb file:
rm -rf package
mkdir -p package/opt/camillagui
mkdir -p package/etc/systemd/system

# copy the required files into the directory structure
cp -r frontend/build config LICENSE.txt api/target/release/camillagui README.md package/opt/camillagui
if [[ ! $? -eq 0 ]]
then
    echo "${RED} Error: Copy files failed.${NORMAL}"
    exit 1
else
    echo "${GREEN} Copy files is ok.${NORMAL}"
fi
cp $BASE_DIR/css-variables.css package/opt/camillagui/build
cp $BASE_DIR/camillagui.yml package/opt/camillagui/config
cp $BASE_DIR/gui-config.yml.expert package/opt/camillagui/config/
cp $BASE_DIR/gui-config.yml.basic package/opt/camillagui/config/
cp $BASE_DIR/camillagui.service package/etc/systemd/system

# build a deb files based on the directory structure
fpm -s dir -t deb -n $PKGNAME -v $PKGVERSION \
--license GPLv3 \
--category sound \
-S moode \
--iteration $DEBVER$DEBLOC \
-a all \
--deb-priority optional \
--url https://github.com/HEnquist/camilladsp \
-m moodeaudio.org \
--description 'CamillaGUI is a web-based GUI for CamillaDSP.' \
--pre-install $BASE_DIR/deb_preinstall.sh \
--before-remove $BASE_DIR/deb_beforeremove.sh \
--after-install $BASE_DIR/deb_postinstall.sh \
--deb-no-default-config-files \
package/opt/camillagui/.=/opt/camillagui \
package/etc/=/etc/.

if [[ $? -gt 0 ]]
then
    echo "${RED}Error: failure during fpm.${NORMAL}"
    exit 1
fi


# mv ${PKGNAME}_${FULL_VERSION}*.deb $BASE_DIR
#cd $BASE_DIR

#------------------------------------------------------------
#rbl_move_to_dist
#mv $BUILD_ROOT_DIR/*$PKGVERSION-$DEBVER$DEBLOC* $BASE_DIR/dist/binary > /dev/null 2>&1
mv -f $PKGNAME-$PKGVERSION-$DEBVER$DEBLOC*.deb $BASE_DIR/dist/binary > /dev/null 2>&1

echo "done"
