#!/bin/bash
################################################################################
#
# Script for post processing afer moode-player package installation
#
# (C) bitkeeper 2022 http://moodeaudio.org
# License: GPLv3
#
################################################################################

ACTION=$1
VERSION=$2

# Version number is updated via sed upstream in build.sh
PKG_VERSION="x.x.x"

# SQL database path and PHP version
SQLDB=/var/local/www/db/moode-sqlite3.db
PHP_VER="8.4"
# Files marked as 'overwrite' in the source tree are stored here
SRC=/usr/share/moode-player

################################################################################
# Import radio stations
# TODO: Support mode [full|update], required when 1st update needs to be created
################################################################################
function import_stations() {
	mode=$1
	url=$2
	#url="https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-full_$PKG_VERSION.zip"
	if [ -z "$MOODE_STATIONS_URL" ]
	then
		MOODE_STATIONS_URL="$url"
	fi

	TMP_STATIONS_BACKUP="/tmp/"`basename $url`

	if [ -f $MOODE_STATIONS_URL ]
	then
		cp $MOODE_STATIONS_URL $TMP_STATIONS_BACKUP
	else
		#wget --no-verbose -O $TMP_STATIONS_BACKUP $MOODE_STATIONS_URL || true
		wget -q -O $TMP_STATIONS_BACKUP $MOODE_STATIONS_URL || true
	fi

	if [ -f $TMP_STATIONS_BACKUP ]
	then
		if [ "$mode" = "full" ]
		then
			/var/www/util/station_manager.py --scope moode --how clear --import $TMP_STATIONS_BACKUP > /dev/null
		else
			/var/www/util/station_manager.py --import --scope moode --how merge $TMP_STATIONS_BACKUP > /dev/null
		fi

		rm -f $TMP_STATIONS_BACKUP
	else
		echo "Couldn't import stations file from $MOODE_STATIONS_URL"
	fi
}

################################################################################
# No prior install exists
################################################################################
function on_install() {
	echo "Moode-player package postinstall started (full install)"

	# --------------------------------------------------------------------------
	# Initial configuration
	# --------------------------------------------------------------------------
	echo "** Basic optimizations"
	systemctl enable rpcbind > /dev/null 2>&1
	systemctl set-default multi-user.target > /dev/null 2>&1
	systemctl stop apt-daily.timer > /dev/null 2>&1
	systemctl disable apt-daily.timer > /dev/null 2>&1
	systemctl mask apt-daily.timer > /dev/null 2>&1
	systemctl stop apt-daily-upgrade.timer > /dev/null 2>&1
	systemctl disable apt-daily-upgrade.timer > /dev/null 2>&1
	systemctl mask apt-daily-upgrade.timer > /dev/null 2>&1
	systemctl disable ModemManager > /dev/null 2>&1
	systemctl daemon-reload > /dev/null 2>&1

	echo "** Disable systemd services managed by moOde"
	# These services are started on-demand or by moOde worker daemon (worker.php)
	disable_services=(
		bluetooth \
		bluealsa \
		bluealsa-aplay \
		bt-agent \
		hciuart \
		minidlna \
		mpd \
		mpd.service \
		mpd.socket \
		mpd2cdspvolume \
		mqtt-bridge \
		nfs-server \
		nmbd.service \
		nqptp \
		phpsessionclean.service \
		phpsessionclean.timer \
		shellinabox \
		smbd.service \
		shairport-sync \
		squeezelite \
		triggerhappy \
		udisks2 \
		upmpdcli \
		wsdd2.service)

	for service in "${disable_services[@]}"
	do
		systemctl stop "${service}" > /dev/null 2>&1
		systemctl disable "${service}" > /dev/null 2>&1
	done

	echo "** Copy .overwrite files to target dirs"
	cp -rf $SRC/etc/* /etc/
	cp -rf $SRC/lib/* /lib/ > /dev/null 2>&1
	cp -rf $SRC/usr/* /usr/ > /dev/null 2>&1
	cp -rf $SRC/var/lib /var/lib/ > /dev/null 2>&1

	echo "** Set permissions for etc files"
	chmod 0644 \
	/etc/bluealsaaplay.conf \
	/etc/machine-info \
	/etc/nftables.conf \
	/etc/squeezelite.conf
	echo "** Set permissions for systemd files"
	chmod 0644 \
	/etc/systemd/system/bluealsa-aplay@.service \
	/etc/systemd/system/bt-agent.service \
	/etc/systemd/system/mqtt-bridge.service \
	/etc/systemd/system/plexamp.service \
	/lib/systemd/system/bluetooth.service \
	/lib/systemd/system/rotenc.service \
	/lib/systemd/system/shellinabox.service \
	/lib/systemd/system/localdisplay.service \
	/lib/systemd/system/tmp.mount
	echo "** Set permissions for udev rules"
	chmod 0644 \
	/etc/udev/rules.d/10-a2dp-autoconnect.rules \
	/etc/udev/rules.d/90-moode-usb-audio.rules

	echo "** Set permissions for bluez-alsa D-Bus"
	usermod -a -G audio mpd

	echo "** Set permissions for triggerhappy to execute ALSA commands"
	usermod -a -G audio nobody

	echo "** Create MPD runtime environment"
	touch /var/lib/mpd/state

	echo "** Create MPD and NFS symlinks"
	[ ! -e /var/lib/mpd/music/NAS ] &&  ln -s /mnt/NAS /var/lib/mpd/music/NAS
	[ ! -e /var/lib/mpd/music/NVME ] &&  ln -s /mnt/NVME /var/lib/mpd/music/NVME
	[ ! -e /var/lib/mpd/music/SATA ] &&  ln -s /mnt/SATA /var/lib/mpd/music/SATA
	[ ! -e /var/lib/mpd/music/OSDISK ] && ln -s /mnt/OSDISK /var/lib/mpd/music/OSDISK
	[ ! -e /var/lib/mpd/music/USB ] && ln -s /media /var/lib/mpd/music/USB
	[ ! -e /srv/nfs ] && mkdir /srv/nfs
	[ ! -e /srv/nfs/usb ] && ln -s /media /srv/nfs/usb
	[ ! -e /srv/nfs/nvme ] && ln -s /mnt/NVME /srv/nfs/nvme
	[ ! -e /srv/nfs/sata ] && ln -s /mnt/SATA /srv/nfs/sata

	echo "** Create moode and PHP logfiles"
	touch /var/log/moode.log
	chmod 0666 /var/log/moode.log
	touch /var/log/php_errors.log
	chmod 0666 /var/log/php_errors.log

	echo "** Set permissions for homedir scripts"
	chmod 0755 /home/pi/*.sh

	echo "** Set permissions for www and camilladsp dirs"
	# Web dirs
	chmod -R 0755 /var/www
	chmod -R 0755 /var/local/www
	chmod -R 0777 /var/local/www/db
	chmod -R ug-s /var/local/www
	# CamillaDSP
	chmod -R a+rw /usr/share/camilladsp
	chown -R mpd /var/lib/cdsp

	echo "** Create moode-sqlite3.db database"
	if [ -f $SQLDB ]
	then
		rm $SQLDB
	fi
	# Strip creation of radio stations from the sql, stations are create by the station backup import
	cat $SQLDB".sql" | grep -v "INSERT INTO cfg_radio" | sqlite3 $SQLDB
	cat $SQLDB".sql" | grep "INSERT INTO cfg_radio" | grep "(499" | sqlite3 $SQLDB

	echo "** Set default accent color"
	sqlite3 $SQLDB "UPDATE cfg_system SET value='Carrot' WHERE param='accent_color'"

	echo "** Import radio stations"
	import_stations full "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-full_$PKG_VERSION.zip"

	echo "** Set permissions for currentsong.txt and playhistory.log"
	touch /var/log/moode_playhistory.log
	touch /var/local/www/currentsong.txt
	chmod 0777 /var/log/moode_playhistory.log
	chmod 0777 /var/local/www/currentsong.txt

	echo "** Set permissions for /var/local/www/db and /var/local/php dirs"
	chmod -R 0777 /var/local/www/db
	chown www-data:www-data /var/local/php

	echo "** Generate alsaequal binary"
	mkdir -p /opt/alsaequal/
	amixer -D alsaequal > /dev/null
	chmod 0755 /opt/alsaequal/alsaequal.bin
	chown mpd:audio /opt/alsaequal//alsaequal.bin

	echo "** Delete certain Linux default files"
	if [ -d "/var/www/html" ]
	then
		rm -rf /var/www/html
	fi
	rm -f /etc/update-motd.d/10-uname
	if [ -f /etc/motd ]
	then
		mv /etc/motd /etc/motd.default
	fi

	echo "** Set permissions for pam and sudoers drop files"
	chmod 0644 /etc/pam.d/sudo
	chmod 0440 /etc/sudoers.d/010_moode
	chmod 0440 /etc/sudoers.d/010_www-data-nopasswd

	# Logic to handle config.txt
	ischroot
	if [ $? -gt 0 ]; then
		# On >= Bookworm Lite (not running within imgbuild)
		echo "** Copy config.txt to /boot/firmware"
		cp -f $SRC/boot/firmware/config.txt /boot/firmware > /dev/null 2>&1
	else
		# Within imgbuild
		# NOTE: config.txt is installed during worker.php startup
		echo "** Skip copying config.txt to /boot/firmware"
	fi

	# --------------------------------------------------------------------------
	# Patch config files with sed
	# --------------------------------------------------------------------------
	echo "** Patch config files with sed"
	# From the root moode git repo find files to patch with sed:
	#  find . -name "*.sed*" |sort

	#
	# USER APPLICATIONS
	#

	# /etc/default/mpd
	# Uncomment # MPDCONF=/etc/mpd.conf
	sed -i "s/^#[ ]MPDCONF/MPDCONF/" /etc/default/mpd

	# /etc/bluetooth/main.conf
	# Name = Moode Bluetooth
	# Class = 0x20041C
	#   2  = Service Class: Audio
	#   c  = Rendering (Printing, Speaker) Capturing (Scanner, Microphone)
	#   04 = Major Device Class: Audio/Video
	#   1c = Minor Device Class: Portable Audio (Loudspeaker x14 + Headphones  x18)
	# DiscoverableTimeout = 0
	#   Stay discoverable forever
	# ControllerMode = dual
	#   Both BR/EDR and LE transports enabled (when supported by the HW)
	# JustWorksRepairing = always
	# TemporaryTimeout = 90
	#   How long to keep temporary devices around
	sed -i -e 's/[#]Name[ ]=[ ].*/Name = Moode Bluetooth/' \
		-e 's/[#]Class[ ]=[ ].*/Class = 0x2c041c/' \
		-e 's/#DiscoverableTimeout[ ]/DiscoverableTimeout /' \
		-e 's/[#]ControllerMode[ ]=[ ].*/ControllerMode = dual/' \
		-e 's/[#]JustWorksRepairing[ ]=[ ].*/JustWorksRepairing = always/' \
		-e 's/[#]TemporaryTimeout[ ]=[ ].*/TemporaryTimeout = 90/' \
		/etc/bluetooth/main.conf

	# /etc/shairport-sync.conf
	# General
	# interpolation = auto
	# disable_synchronization = no
	# disable_standby_mode = auto
	# cover_art_cache_directory = /var/local/www/imagesw/airplay-covers
	# Audio
	# audio_backend_latency_offset_in_seconds = 0.0
	# audio_backend_buffer_desired_length_in_seconds = 0.2
	# output_rate = auto
	# output_format = auto
	# output_channels = auto
	# eight_channel_mode = on
	# six_channel_mode = on
	# mixdown = auto
	# output_channel_mapping = auto
	# Session
	# run_this_before_entering_active_state = /var/local/www/commandw/spspre.sh
	# run_this_after_exiting_active_state = /var/local/www/commandw/spspost.sh
	# active_state_timeout = 10.0
	# wait_for_completion = yes
	# allow_session_interruption = no
	# session_timeout = 60
	# ignore_volume_control = no
	sed -i -e 's/\/\/.*\(service_type =\)/\1/' \
		-e 's/\/\/.*\(interpolation =\)/\1/' \
		-e 's/\/\/.*\(disable_synchronization =\)/\1/' \
		-e 's/\/\/.*\(disable_standby_mode =\)/\1/' \
		-e 's/\/\/.*\(cover_art_cache_directory\)[ ]=[ ]\".*\";[ ]\(.*\)/\1 = "\/var\/local\/www\/imagesw\/airplay-covers"; \2/' \
		-e 's/\/\/.*\(audio_backend_latency_offset_in_seconds =\)/\1/' \
		-e 's/\/\/.*\(audio_backend_buffer_desired_length_in_seconds =\)/\1/' \
		-e '0,/output_rate =/s/\/\/.*\(output_rate =\)/\1/' \
		-e '0,/output_format =/s/\/\/.*\(output_format =\)/\1/' \
		-e '0,/output_channels =/s/\/\/.*\(output_channels =\)/\1/' \
		-e 's/\/\/.*\(eight_channel_mode =\)/\1/' \
		-e 's/\/\/.*\(six_channel_mode =\)/\1/' \
		-e 's/\/\/.*\(mixdown =\)/\1/' \
		-e 's/\/\/.*\(output_channel_mapping =\)/\1/' \
		-e 's/\/\/.*\(run_this_before_entering_active_state\)[ ]=[ ]\".*\";[ ]\(.*\)/\1 = "\/var\/local\/www\/commandw\/spspre.sh"; \2/' \
		-e 's/\/\/.*\(run_this_after_exiting_active_state\)[ ]=[ ]\".*\";[ ]\(.*\)/\1 = "\/var\/local\/www\/commandw\/spspost.sh"; \2/' \
		-e 's/\/\/.*\(active_state_timeout =\)/\1/' \
		-e 's/\/\/.*\(wait_for_completion\)[ ]=[ ].*;\(.*\)/\1 = "yes"\2/' \
		-e 's/\/\/.*\(allow_session_interruption =\)/\1/' \
		-e 's/\/\/.*\(session_timeout =\)/\1/' \
		-e 's/\/\/.*\(ignore_volume_control =\)/\1/' \
		/etc/shairport-sync.conf

	# /etc/upmpdcli.conf
	# friendlyname = Moode UPNP
	# avfriendlyname = Moode UPNP
	# upnpav = 1
	# openhome = 0
	# checkcontentformat = 1
	# iconpath = /usr/share/upmpdcli/moode_audio.png
	# ohproductroom = Moode UPNP
	sed -i -e 's/[#]friendlyname[ ]=.*/friendlyname = Moode UPNP/' \
		-e 's/[#]avfriendlyname[ ]=.*/avfriendlyname = Moode UPNP/' \
		-e 's/[#]upnpav[ ]=.*/upnpav = 1/' \
		-e 's/[#]openhome[ ]=.*/openhome = 0/' \
		-e 's/[#]checkcontentformat[ ]=.*/checkcontentformat = 1/' \
		-e 's/[#]iconpath[ ]=.*/iconpath = \/usr\/share\/upmpdcli\/moode_audio.png/' \
		-e 's/[#]ohproductroom[ ]=.*/ohproductroom = Moode UPNP/' \
		/etc/upmpdcli.conf

	# /etc/minidlna.conf
	# media_dir=A,/var/lib/mpd/music
	# log_level=off
	# friendly_name=Moode DLNA
	# model_name=MiniDLNA
	# inotify=no
	# wide_links=yes
	sed -i -e '/^media_dir=.*/s/media_dir=.*/media_dir=A,\/var\/lib\/mpd\/music/' \
		-e 's/^[#]log_level=.*/log_level=off/' \
		-e 's/^[#]friendly_name=.*/friendly_name=Moode DLNA/' \
		-e 's/^[#]model_name=.*/model_name=MiniDLNA/' \
		-e 's/^[#]inotify=yes/inotify=no/' \
		-e 's/^[#]wide_links=no/wide_links=yes/' \
		/etc/minidlna.conf

	# /etc/peppymeter/config.txt
	# framebuffer.device = /dev/fb0
	# mouse.device = /dev/input/event0
	# mouse.enabled = False
	# pipe.name = /tmp/peppymeter
	# volume.gain.db.source = /tmp/peppy_gain_db
	# volume.curve = 0.0
	sed -i -e 's/^framebuffer.device.*/framebuffer.device = \/dev\/fb0/' \
		-e 's/^mouse.device.*/mouse.device = \/dev\/input\/event0/' \
		-e 's/^mouse.enabled.*/mouse.enabled = False/' \
		-e 's/^pipe.name.*/pipe.name = \/tmp\/peppymeter/' \
		-e 's/^volume.gain.db.source.*/volume.gain.db.source = \/tmp\/peppy_gain_db/' \
		-e 's/^volume.text.source.*/volume.text.source = \/tmp\/peppy_volume/' \
		-e 's/^text.source.*/text.source = \/tmp\/peppy_text/' \
		-e 's/^volume.curve.*/volume.curve = 0.0/' \
		/etc/peppymeter/config.txt

	# /etc/peppyspectrum/config.txt
	# framebuffer.device = /dev/fb0
	# mouse.device = /dev/input/event0
	# mouse.enabled = False
	# pipe.name = /tmp/peppyspectrum
	sed -i -e 's/^framebuffer.device.*/framebuffer.device = \/dev\/fb0/' \
		-e 's/^mouse.device.*/mouse.device = \/dev\/input\/event0/' \
		-e 's/^mouse.enabled.*/mouse.enabled = False/' \
		-e 's/^pipe.name.*/pipe.name = \/tmp\/peppyspectrum/' \
		/etc/peppyspectrum/config.txt

	#
	# SYSTEM SERVICES
	#

	# /etc/php/$PHP_VER/cli/php.ini
	sed -i -e "s/^post_max_size.*/post_max_size = 128M/" \
		-e "s/^upload_max_filesize.*/upload_max_filesize = 128M/" \
		-e "s/^;session.save_path.*/session.save_path = \"0;666;\/var\/local\/php\"/" \
		/etc/php/$PHP_VER/cli/php.ini

	# /etc/php/$PHP_VER/fpm/pool.d/www.conf
	# pm = ondemand
	# pm.max_children = 64
	#;pm.process_idle_timeout = 3s;
	sed -i -e "s/^pm = .*/pm = ondemand/" \
		-e "s/^pm[.]max_children.*/pm.max_children = 64/" \
		-e "s/^;pm.process_idle_timeout.*/pm.process_idle_timeout = 3s/" \
		/etc/php/$PHP_VER/fpm/pool.d/www.conf

	# /etc/php/$PHP_VER/fpm/php.ini
	# max_execution_time = 300
	# max_input_vars = 32768
	# memory_limit = -1
	# post_max_size = 75M
	# upload_max_filesize = 75M
	# session.save_path = "0;666;/var/local/php"
	sed -i -e "s/^;session.save_path.*/session.save_path = \"0;666;\/var\/local\/php\"/" \
		-e "s/^max_execution_time.*/max_execution_time = 300/" \
		-e "s/^max_input_time.*/max_input_time = -1/" \
		-e "s/^;max_input_vars.*/max_input_vars = 32768/" \
		-e "s/^memory_limit.*/memory_limit = -1/" \
		-e "s/^post_max_size.*/post_max_size = 128M/" \
		-e "s/^upload_max_filesize.*/upload_max_filesize = 128M/" \
		-e "s/^;defensive.*/defensive = 1/" \
		/etc/php/$PHP_VER/fpm/php.ini

	# /etc/modules
	# add line i2c-dev
	[[ -z $(grep "^i2c-dev" /etc/modules) ]] && sed -i '$a i2c-dev' /etc/modules

	# /etc/nsswitch.conf
	# passwd:		 compat
	# group:		  compat
	# shadow:		 compat
	# hosts:		  files mdns4_minimal [NOTFOUND=return] dns wins mdns4
	sed -i -e '/^passwd:/s/files/compat/' \
		-e '/^group:/s/files/compat/' \
		-e '/^shadow:/s/files/compat/' \
		-e 's/^hosts:.*/hosts:		  files mdns4_minimal [NOTFOUND=return] dns wins mdns4/' \
		-e '/^hosts/s/files.*/files mdns4_minimal [NOTFOUND=return] dns wins mdns4/' \
		/etc/nsswitch.conf

	# /etc/X11/Xwrapper.config
	# allowed_users=anybody
	# needs_root_rights=yes
	sed -i "s/^allowed_users.*/allowed_users=anybody\nneeds_root_rights=yes/" /etc/X11/Xwrapper.config

	# /etc/systemd/journald.conf
	# SystemMaxUse=20M
	# RuntimeMaxUse=20M
	sed -i -e "s/^#SystemMaxUse.*/SystemMaxUse=20M/" \
		-e "s/^#RuntimeMaxUse.*/RuntimeMaxUse=20M/" \
		/etc/systemd/journald.conf

	# /etc/log2ram.conf
	# SIZE=32M
	# NOTIFICATION=false
	sed -i -e "s/^SIZE.*/SIZE=32M/" \
		-e "s/^#NOTIFICATION=.*/NOTIFICATION=false/" \
		/etc/log2ram.conf
	# /usr/local/bin/log2ram
	# Add A (preserve ACL's) to rsync options
	# Note: Remove this when new version includes the patch
	sed -i "s/rsync -aXv/rsync -AaXv/" /usr/local/bin/log2ram

	# /etc/logrotate.d/
	chown root:root /etc/logrotate.d/log2ram
	sed -i 's/*.log/log/' /etc/logrotate.d/mpd

	# --------------------------------------------------------------------------
	# Install NGINX and MPD configs
	# --------------------------------------------------------------------------
	# NGINX config
	echo "** Install NGINX conf"
	cp -f $SRC/etc/nginx/nginx.conf /etc/nginx/nginx.conf
	rm -f /etc/nginx/sites-enabled/*
	sudo ln -s /etc/nginx/sites-available/moode-http.conf /etc/nginx/sites-enabled/moode-http.conf

	# MPD config
	echo "** Install MPD conf"
	touch /etc/mpd.conf
	chown mpd:audio /etc/mpd.conf
	chmod 0666 /etc/mpd.conf

	# In case any changes are made to systemd file reload config
	ischroot
	if [ $? -gt 0 ]; then
		# Not running within imgbuild
		echo "** Restart systemd (daemon-reload)"
		systemctl daemon-reload
	fi

	# --------------------------------------------------------------------------
	# Finish up
	# --------------------------------------------------------------------------
	# Don't now why there is a empty database dir instead of a database file
	if [ -d "/var/lib/mpd/database" ]
	then
		echo "** Delete /var/lib/mpd/database dir (it should be a file)"
		rmdir -rf /var/lib/mpd/database
	fi

	echo "** Sync changes to disk"
	sync

	echo "Moode-player package postinstall finished"
}

################################################################################
# Prior install exists
#
# Upgrades can come from any version:
# - Detect if a patch is needed to apply
# - Make the patches as fault tolerant as needed
#
################################################################################
function on_upgrade() {
	# --------------------------------------------------------------------------
	# Release 10 series (Trixie)
	# --------------------------------------------------------------------------
	echo "Moode-player package postinstall started (in-place update)"

	# Introduced in r1001
	dpkg --compare-versions $VERSION lt "10.0.1-1moode1"
	if [ $? -eq 0 ]; then
		#echo "There are no postinstall updates for 10.0.1"
		echo "** Apply postinstall updates for 10.0.1"
		# Hide feature Deezer Connect
		sqlite3 $SQLDB "UPDATE cfg_system SET value='228279' WHERE param='feat_bitmask'"
	fi

	# Introduced in r1002
	dpkg --compare-versions $VERSION lt "10.0.2-1moode1"
	if [ $? -eq 0 ]; then
		#echo "There are no postinstall updates for 10.0.2"
		echo "** Apply postinstall updates for 10.0.2"
		# Bump to v3-moode-meters
		sqlite3 $SQLDB "UPDATE cfg_plugin SET plugin='v3-moode-meters' WHERE component='peppydisplay' AND type='moode-meters'"
	fi

	# Introduced in r1003
	dpkg --compare-versions $VERSION lt "10.0.3-1moode1"
	if [ $? -eq 0 ]; then
		echo "There are no postinstall updates for 10.0.3"
	fi

	# Introduced in r1010
	dpkg --compare-versions $VERSION lt "10.1.0-1moode1"
	if [ $? -eq 0 ]; then
		#echo "There are no postinstall updates for 10.1.0"
		echo "** Apply postinstall updates for 10.1.0"
		# Add cfg_system params for Peppy "Display on play" feature
		sqlite3 $SQLDB "UPDATE cfg_system SET param='touchmon_svc', value='0' WHERE param='RESERVED_99'"
		sqlite3 $SQLDB "UPDATE cfg_system SET param='touchmon_timeout', value='15' WHERE param='invert_polarity'"
		# Update to v4-moode-meters
		sqlite3 $SQLDB "UPDATE cfg_plugin SET plugin='v4-moode-meters' WHERE component='peppydisplay' AND type='moode-meters'"
		# Add cfg_system param for engine-mpd socket timeout
		sqlite3 $SQLDB "UPDATE cfg_system SET param='empd_socket_timeout', value='default' WHERE param='gpio_svc'"
		# Add config.txt param for compute module external antenna
		sed -i -e '/# External antenna/d' \
			-e '/dtparam=ant2/d' \
			-e '/dtparam=fan_temp0/a # External antenna\n#dtparam=ant2' \
			 /boot/firmware/config.txt
	fi

	# Introduced in r1011
	dpkg --compare-versions $VERSION lt "10.1.1-1moode1"
	if [ $? -eq 0 ]; then
		#echo "There are no postinstall updates for 10.1.1"
		echo "** Apply postinstall updates for 10.1.1"
		# Add cfg_system param for radio track covers
		sqlite3 $SQLDB "UPDATE cfg_system SET param='radio_track_covers', value='Yes' WHERE param='mpdcrossfade'"
		# Add cfg_system param for moodefiles ignore
		sqlite3 $SQLDB "UPDATE cfg_system SET param='moodefiles_ignore', value='0' WHERE param='shellinabox'"
		# Update class names dashboard.txt
		if [ -f /var/local/www/dashboard.txt ]; then
			sed -i 's/checkbox-ctl/checkbox-ctl-dashboard/g' /var/local/www/dashboard.txt
		fi
	fi

	# Introduced in r1012
	dpkg --compare-versions $VERSION lt "10.1.2-1moode1"
	if [ $? -eq 0 ]; then
		#echo "There are no postinstall updates for 10.1.2"
		echo "** Apply postinstall updates for 10.1.2"
		# Disble samba wsdd2 systemd service file
		systemctl stop wsdd2
		systemctl disable wsdd2
	fi

	# Introduced in r1020
	dpkg --compare-versions $VERSION lt "10.2.0-1moode1"
	if [ $? -eq 0 ]; then
		#echo "There are no postinstall updates for 10.2.0"
		echo "** Apply postinstall updates for 10.2.0"
		# Delete hdonly.json (replaced by hires.json)
		rm /var/local/www/libcache_hdonly.json > /dev/null 2>&1
		# Delete metadata .txt files (replaced by .json)
		rm /var/local/www/aplmeta.txt > /dev/null 2>&1
		rm /var/local/www/deezmeta.txt > /dev/null 2>&1
		rm /var/local/www/spotmeta.txt > /dev/null 2>&1
		# Add col to v4 cfg_airplay for compatibility with new v5 config screen
		sqlite3 $SQLDB "UPDATE cfg_airplay SET param='active_state_timeout', value='10.0' WHERE param='airplayvol'"
		# Bump plugin sample configs to v4
		sqlite3 $SQLDB "UPDATE cfg_plugin SET plugin='v4-sample-configs' WHERE component='camilladsp' AND type='sample-configs'"
		# Add powersave=2 to WiFi nmconnect files
		sed -i '/mode=/a powersave=2' "/etc/NetworkManager/system-connections/Hotspot.nmconnection"
		SSID=$(sqlite3 $SQLDB "SELECT wlanssid FROM cfg_network WHERE id='2'")
		if [[ -n "$SSID" ]]; then
			sed -i '/mode=/a powersave=2' "/etc/NetworkManager/system-connections/$SSID.nmconnection"
		fi
		# Update cfg_plugin
		sqlite3 $SQLDB "DROP TABLE cfg_plugin"
		sqlite3 $SQLDB "CREATE TABLE cfg_plugin (id INTEGER PRIMARY KEY, component CHAR (32), type CHAR (32), plugin CHAR (32), version CHAR (32))"
		cat $SQLDB".sql" | grep "INSERT INTO cfg_plugin" | sqlite3 $SQLDB
		# Set fixed swap size
		mkdir /etc/rpi/swap.conf.d/
		cp -f $SRC/etc/rpi/swap.conf.d/fixedswapsize.conf /etc/rpi/swap.conf.d/
	fi

	# Introduced in r1021
	dpkg --compare-versions $VERSION lt "10.2.1-1moode1"
	if [ $? -eq 0 ]; then
		#echo "There are no postinstall updates for 10.2.1"
		echo "** Apply postinstall updates for 10.2.1"
		# Add itunes_query_timeout to cfg_system
		sqlite3 $SQLDB "UPDATE cfg_system SET param='itunes_query_timeout', value='3' WHERE param='extmeta'"
	fi

	# Introduced in r1022
	dpkg --compare-versions $VERSION lt "10.2.2-1moode1"
	if [ $? -eq 0 ]; then
		echo "There are no postinstall updates for 10.2.2"
		#echo "** Apply postinstall updates for 10.2.2"
	fi

	# Introduced in r1023
	dpkg --compare-versions $VERSION lt "10.2.3-1moode1"
	if [ $? -eq 0 ]; then
		echo "There are no postinstall updates for 10.2.3"
		#echo "** Apply postinstall updates for 10.2.3"
	fi

	# Introduced in r1024
	dpkg --compare-versions $VERSION lt "10.2.4-1moode1"
	if [ $? -eq 0 ]; then
		echo "There are no postinstall updates for 10.2.4"
		#echo "** Apply postinstall updates for 10.2.4"
	fi

	# Introduced in r1030
	dpkg --compare-versions $VERSION lt "10.3.0-1moode1"
	if [ $? -eq 0 ]; then
		#echo "There are no postinstall updates for 10.3.0"
		echo "** Apply postinstall updates for 10.3.0"
		# Update bluealsaaplay.conf
		sed -i 's/_audioout.conf/plug:_audioout.conf/' /etc/bluealsaaplay.conf
		# Remove renderer backdrop option
		sqlite3 $SQLDB "UPDATE cfg_system SET param='RESERVED_145', value='' WHERE param='renderer_backdrop'"
		# Remove old default cover image
		rm "/var/www/images/default-album-cover.png" >/dev/null 2>&1
		# Create cfg_rbgenres table
		sqlite3 $SQLDB "CREATE TABLE cfg_rbgenres (id INTEGER PRIMARY KEY, name CHAR (32), genre  CHAR (32))"
		cat $SQLDB".sql" | grep "INSERT INTO cfg_rbgenres" | sqlite3 $SQLDB
		# Update Radio Cover param
		sqlite3 $SQLDB "UPDATE cfg_system SET param='radio_covers', value='Radio Cover+' WHERE param='radio_track_covers'"
		# Create Radio Cover URL cache table
		sqlite3 $SQLDB "CREATE TABLE cfg_rcucache (id INTEGER PRIMARY KEY, title CHAR (32), cover_url CHAR (32))"
		# Remove test iTunes cover search utility
		if [ -f /var/www/util/trackcover-url.py ]; then
			rm /var/www/util/trackcover-url.py
		fi
		# Create /etc/radiocover-plus/config.txt
		[ -d "/etc/radiocover-plus/" ] || mkdir "/etc/radiocover-plus"
		cat <<- EOF > /etc/radiocover-plus/config.txt
		# Search providers
		iTunes=True
		Deezer=True
		MusicBrainz=True
		Spotify=False
		LastFM=False
		Discogs=False
		TheAudioDB=False
		# Access tokens
		SPOTIFY_CLIENT_ID=
		SPOTIFY_CLIENT_SECRET=
		LASTFM_API_KEY=
		DISCOGS_TOKEN=
		THEAUDIODB_API_KEY=
		# Search settings
		REQUEST_TIMEOUT=2.5
		MIN_SIMILARITY=0.75
		MIN_SIMILARITY_ITUNES=0.90
		FAST_DEADLINE_S=1.5
		TOTAL_DEADLINE_S=2.5
		EARLY_STOP_SCORE=5.0
		MAX_SIZE_PX=800
		COVER_QUALITY=85
		# Daemon mode settings (SSE server)
		DEBOUNCE_MS=1.0
		CACHE_ENABLED=True
		LAST_EVENT_SEND_DELAY=1.5
		HEALTH_CHECK_INTERVAL=300
		SEGMENT_COVER_METEO=https://raw.githubusercontent.com/frantale70-lgtm/moOde-radio-plus/main/covers/meteo.jpg
		SEGMENT_COVER_TRAFFIC=https://raw.githubusercontent.com/frantale70-lgtm/moOde-radio-plus/main/covers/traffic.jpg
		SEGMENT_COVER_NEWS=https://raw.githubusercontent.com/frantale70-lgtm/moOde-radio-plus/main/covers/news.jpg
		SEGMENT_COVER_ADVERTISING=https://raw.githubusercontent.com/frantale70-lgtm/moOde-radio-plus/main/covers/advertising.jpg
		# Logging
		LOG_LEVEL=INFO
		EOF
	fi

	# Introduced in r1031
	dpkg --compare-versions $VERSION lt "10.3.1-1moode1"
	if [ $? -eq 0 ]; then
		#echo "There are no postinstall updates for 10.3.1"
		echo "** Apply postinstall updates for 10.3.1"
		# Update comment (from PR #769 by @Gjuju)
		sed -i 's/# ALSA mixer.*/# ALSA control element (hardware mixer element or "PCM" if none)/' /etc/alsa/conf.d/peppy.*
		# Delete duplicate genre in cfg_rbgenres
		sqlite3 $SQLDB "DELETE FROM cfg_rbgenres WHERE id='131' AND name='Jazz - Bebop'"
		# Config updates for latest PeppyMeter 2026-07-20 and the Hardware volume tracker (PR #773 by @Gjuju)
		sed -i -e '/volume.max.in.pipe/a \volume.gain.db = 0\nvolume.gain.db.source = \/tmp\/peppy_gain_db' /etc/peppymeter/config.txt
	fi

	# Introduced in r1032
	dpkg --compare-versions $VERSION lt "10.3.2-1moode1"
	if [ $? -eq 0 ]; then
		#echo "There are no postinstall updates for 10.3.2"
		echo "** Apply postinstall updates for 10.3.2"
		# Update airplay plugin ver
		sqlite3 $SQLDB "UPDATE cfg_plugin SET version='5.2.1-1moode1' WHERE component='renderer' AND type='airplay'"
	fi

	# Introduced in r1033
	dpkg --compare-versions $VERSION lt "10.3.3-1moode1"
	if [ $? -eq 0 ]; then
		#echo "There are no postinstall updates for 10.3.3"
		echo "** Apply postinstall updates for 10.3.3"
		# Clear Radio Cover+ cache table (gets rid of duplicates)
		sqlite3 $SQLDB "DELETE FROM cfg_rcucache"
		# Add ignore_volume_control param to AirPlay config
		sqlite3 $SQLDB "INSERT INTO cfg_airplay (id, param, value) VALUES (20, 'ignore_volume_control', 'no')"
		if [ -f /etc/shairport-sync.conf ]; then
			sed -i -e 's/\/\/.*\(ignore_volume_control =\)/\1/' /etc/shairport-sync.conf
		fi
	fi

	# Introduced in r1034
	dpkg --compare-versions $VERSION lt "10.3.4-1moode1"
	if [ $? -eq 0 ]; then
		#echo "There are no postinstall updates for 10.3.4"
		echo "** Apply postinstall updates for 10.3.4"
		# Refactor Deezer framework to Qobuz
		# - Remove old deezer files
		sqlite3 $SQLDB "DROP TABLE cfg_deezer"
		if [ -f /var/log/moode_deezevent.log ]; then
			rm /var/log/moode_deezevent.log
		fi
		if [ -f /var/log/moode_pleezer.log ]; then
			rm /var/log/moode_pleezer.log
		fi
		# - Create cfg_qobuz table
		sqlite3 $SQLDB "CREATE TABLE cfg_qobuz (id INTEGER PRIMARY KEY, param CHAR (32), value CHAR (32))"
		cat $SQLDB".sql" | grep "INSERT INTO cfg_qobuz" | sqlite3 $SQLDB
		# - Update cfg_system params
		sqlite3 $SQLDB "UPDATE cfg_system SET value='228343' WHERE param='feat_bitmask'"
		TMP=$(sqlite3 $SQLDB "SELECT value FROM cfg_system WHERE param='deezername'")
		NAME=$(echo $TMP | sed 's/Deezer/Qobuz/')
		sqlite3 $SQLDB "UPDATE cfg_system SET param='qobuzname', value='$NAME' WHERE param='deezername'"
		sqlite3 $SQLDB "UPDATE cfg_system SET param='qobuzsvc', value='0' WHERE param='deezersvc'"
		sqlite3 $SQLDB "UPDATE cfg_system SET param='qbzactive', value='0' WHERE param='deezactive'"
		sqlite3 $SQLDB "UPDATE cfg_system SET param='rsmafterqbz', value='No' WHERE param='rsmafterdeez'"
		# - Update cfg_plugin
		sqlite3 $SQLDB "DELETE FROM cfg_plugin"
		cat $SQLDB".sql" | grep "INSERT INTO cfg_plugin" | sqlite3 $SQLDB
	fi

	# Introduced in r1035
	dpkg --compare-versions $VERSION lt "10.3.5-1moode1"
	if [ $? -eq 0 ]; then
		#echo "There are no postinstall updates for 10.3.5"
		echo "** Apply postinstall updates for 10.3.5"
		# Radio Cover+ logging and rcu cache
		sqlite3 $SQLDB "DELETE FROM cfg_rcucache"
		truncate /var/log/moode_radiocover_plus.log --size 0
		sed -i 's/^LOG_LEVEL=.*/LOG_LEVEL=ERROR/' /etc/radiocover-plus/config.txt
		# Qobuz updates
		# - Turn service off
		sqlite3 $SQLDB "UPDATE cfg_system SET value='0' WHERE param='qobuzsvc'"
		# - Reload cfg_qobuz
		sqlite3 $SQLDB "DELETE FROM cfg_qobuz"
		cat $SQLDB".sql" | grep "INSERT INTO cfg_qobuz" | sqlite3 $SQLDB
		# - Remove old qbzd files
		rm -f /var/log/moode_qbzd.log
		rm -rf /root/.config/qbzd
		rm -rf /root/.local/share/qbzd
		rm -rf /root/.cache/qbz
		rm -rf /root/.local/share/qbz
		# Remove deprecated MPD option "thesycon_dsd_workaround"
		sqlite3 $SQLDB "UPDATE cfg_mpd SET param='RESERVED_48', value='' WHERE param='thesycon_dsd_workaround'"
		# Update cfg_plugin for moode-meters, pibuz and shairport-sync version bumps
		sqlite3 $SQLDB "DELETE FROM cfg_plugin"
		cat $SQLDB".sql" | grep "INSERT INTO cfg_plugin" | sqlite3 $SQLDB
	fi

	# Introduced in r1036
	dpkg --compare-versions $VERSION lt "10.3.6-1moode1"
	if [ $? -eq 0 ]; then
		#echo "There are no postinstall updates for 10.3.6"
		echo "** Apply postinstall updates for 10.3.6"
		# Refactor Radio Cover feature
		# - Drop stand-alone iTunes search option
		sqlite3 $SQLDB "UPDATE cfg_system SET value='RESERVED_42' WHERE param='itunes_query_timeout'"
		VALUE=$(sqlite3 $SQLDB "SELECT value FROM cfg_system WHERE param='radio_covers'")
		if [ "$VALUE" != "No" ]; then
			sqlite3 $SQLDB "UPDATE cfg_system SET value='Yes' WHERE param='radio_covers'"
		fi
		# - Update settings
		truncate /etc/radiocover-plus/config.txt --size 0
		cat <<- EOF > /etc/radiocover-plus/config.txt
		# Search providers
		iTunes=True
		Deezer=True
		MusicBrainz=True
		Spotify=False
		LastFM=False
		Discogs=False
		TheAudioDB=False
		# Access tokens
		SPOTIFY_CLIENT_ID=
		SPOTIFY_CLIENT_SECRET=
		LASTFM_API_KEY=
		DISCOGS_TOKEN=
		THEAUDIODB_API_KEY=
		# Search settings
		MIN_SIMILARITY=0.75
		MIN_SIMILARITY_ITUNES=0.90
		FAST_DEADLINE_S=2.0
		TOTAL_DEADLINE_S=3.0
		REQUEST_TIMEOUT=3.0
		EARLY_STOP_SCORE=5.0
		MAX_SIZE_PX=2000
		MIN_SIZE_PX=100
		# Logging
		LOG_LEVEL=ERROR
		EOF
		# Refactor filename: bt-pairing-agent.py -> bt_pairing_agent.py
		rm /var/www/daemon/bt-pairing-agent.py
		sed -i 's/bt-pairing-agent.py/bt_pairing_agent.py/' /etc/systemd/system/bt-agent.service
	fi

	# Introduced in r1037
	dpkg --compare-versions $VERSION lt "10.3.7-1moode1"
	if [ $? -eq 0 ]; then
		echo "Apply postinstall updates for 10.3.7"
		# Bump renderer plugins: shairport-sync 5.6.2, nqptp 1.2.9, pibuz 2.7.1
		sqlite3 $SQLDB "DELETE FROM cfg_plugin"
		cat $SQLDB".sql" | grep "INSERT INTO cfg_plugin" | sqlite3 $SQLDB
		# Remove obsolete option from mpd.conf (missing in r1035 section)
		sed -i '/thesycon_dsd_workaround/d' /etc/mpd.conf
		# Remove old dashboard cache file (replaced by json file)
		rm /var/local/www/dashboard.txt
	fi

	# Introduced in r1038
	dpkg --compare-versions $VERSION lt "10.3.8-1moode1"
	if [ $? -eq 0 ]; then
		echo "Apply postinstall updates for 10.3.8"
		# Add USB hot-plug rule
		cp -f $SRC/etc/udev/rules.d/90-moode-usb-audio.rules /etc/udev/rules.d/
		# Spotify Soloist renderer
		# - Create conf files
		mkdir /etc/soloist
		cp -f $SRC/etc/soloist/*.conf /etc/soloist/
		# - Create cfg_soloist table
		sqlite3 $SQLDB "CREATE TABLE cfg_soloist (id INTEGER PRIMARY KEY, param CHAR (32), value CHAR (32))"
		cat $SQLDB".sql" | grep "INSERT INTO cfg_soloist" | sqlite3 $SQLDB
		# - Add cfg_system params
		sqlite3 $SQLDB "INSERT INTO cfg_system (id, param, value) VALUES (177, 'soloistsvc', '0')"
		sqlite3 $SQLDB "INSERT INTO cfg_system (id, param, value) VALUES (178, 'soloistname', 'Moode Soloist')"
		sqlite3 $SQLDB "INSERT INTO cfg_system (id, param, value) VALUES (179, 'solactive', '0')"
		sqlite3 $SQLDB "INSERT INTO cfg_system (id, param, value) VALUES (180, 'rsmaftersol', 'No')"
		# - Enable the feature (228343 + 262144 = 490487)
		sqlite3 $SQLDB "UPDATE cfg_system SET value='490487' WHERE param='feat_bitmask'"
		# - Update cfg_plugin
		sqlite3 $SQLDB "DELETE FROM cfg_plugin"
		cat $SQLDB".sql" | grep "INSERT INTO cfg_plugin" | sqlite3 $SQLDB
		# Peppymeter
		# - New config.txt params
		grep -q '^volume.text.source' /etc/peppymeter/config.txt || sed -i '/^volume.gain.db.source/a volume.text.source = \/tmp\/peppy_volume' /etc/peppymeter/config.txt
		grep -q '^text.source' /etc/peppymeter/config.txt || sed -i '/^volume.text.source/a text.source = \/tmp\/peppy_text' /etc/peppymeter/config.txt
		grep -q '^volume.curve' /etc/peppymeter/config.txt || sed -i '/^text.source/a volume.curve = 0.0' /etc/peppymeter/config.txt
		# - New cfg_system param
		sqlite3 $SQLDB "INSERT INTO cfg_system (id, param, value) VALUES (182, 'peppy_text', '');"
		# Move hdmi_cec from the session to cfg_system (id 42, keeps the current setting)
		VALUE=$(moodeutl -d -gv hdmi_cec 2>/dev/null)
		[ "$VALUE" != "on" ] && VALUE="off"
		sqlite3 $SQLDB "UPDATE cfg_system SET param='hdmi_cec', value='$VALUE' WHERE id=42"
		# Start PHP-FPM workers on demand
		sed -i "s/^pm = .*/pm = ondemand/" /etc/php/$PHP_VER/fpm/pool.d/www.conf
		# Add headphone jack enable
		# - Cmdline.txt
		COUNT=$(grep -c "snd_bcm2835.enable_headphones" /boot/firmware/cmdline.txt)
		if [ $COUNT = 0 ]; then
			sed -i 's/$/ snd_bcm2835.enable_headphones=1/' /boot/firmware/cmdline.txt
		fi
		# - Config.txt (uncomment, may have been commented out by now obsolete "Integrated audio" option)
		sed -i 's/^#dtoverlay=vc4-kms-v3d/dtoverlay=vc4-kms-v3d/' /boot/firmware/config.txt
		# Renderer controls on the overlays (Preferences)
		sqlite3 $SQLDB "UPDATE cfg_system SET param='renderer_controls', value='No' WHERE param='RESERVED_145'"
		# Reduce pm.process_idle_timeout from default 10s to 3s
		sed -i -e "s/^;pm.process_idle_timeout.*/pm.process_idle_timeout = 3s/" /etc/php/$PHP_VER/fpm/pool.d/www.conf
		# Remove radio logos and pls files orphaned from the @fdealexa station updates
		rm '/var/local/www/imagesw/radio-logos/Jazz de Ville'*
		rm '/var/local/www/imagesw/radio-logos/Radio Paradise - Main Mix'*
		rm '/var/local/www/imagesw/radio-logos/Radio Paradise - World'*
		rm '/var/local/www/imagesw/radio-logos/Venice Classic Radio Italia.jpg'
		rm '/var/local/www/imagesw/radio-logos/thumbs/Jazz de Ville'*
		rm '/var/local/www/imagesw/radio-logos/thumbs/Radio Paradise - Main Mix'*
		rm '/var/local/www/imagesw/radio-logos/thumbs/Radio Paradise - World'*
		rm '/var/local/www/imagesw/radio-logos/thumbs/Venice Classic Radio Italia_sm.jpg'
		rm '/var/lib/mpd/music/RADIO/Jazz de Ville'*
		rm '/var/lib/mpd/music/RADIO/Radio Paradise - Main Mix'*
		rm '/var/lib/mpd/music/RADIO/Radio Paradise - World'*
		rm '/var/lib/mpd/music/RADIO/Venice Classic Radio Italia.pls'
		# MQTT bridge
		sqlite3 $SQLDB "CREATE TABLE IF NOT EXISTS cfg_mqtt (id INTEGER PRIMARY KEY, param CHAR (32), value CHAR (32))"
		cat $SQLDB".sql" | grep "INSERT INTO cfg_mqtt" | sed 's/^INSERT INTO/INSERT OR IGNORE INTO/' | sqlite3 $SQLDB
		sqlite3 $SQLDB "INSERT OR IGNORE INTO cfg_system (id, param, value) VALUES (181, 'mqttsvc', '0')"
		# Update shairport-sync config for new integrated install
		if [[ -z $(grep "^service_type" /etc/shairport-sync.conf) ]]; then
			/var/www/util/sysutil.sh upd-shairport-sync-conf
			sqlite3 $SQLDB "DELETE FROM cfg_airplay"
			cat $SQLDB".sql" | grep "INSERT INTO cfg_airplay" | sed 's/^INSERT INTO/INSERT OR IGNORE INTO/' | sqlite3 $SQLDB
		fi
		# Remove Spotify Connect from feature bitmask (490487 - 2048 = 488439)
		sqlite3 $SQLDB "UPDATE cfg_system SET value='488439' WHERE param='feat_bitmask'"
	fi

	# Introduced in r1039
	dpkg --compare-versions $VERSION lt "10.3.9-1moode1"
	if [ $? -eq 0 ]; then
		echo "Apply postinstall updates for 10.3.9"
		# Update cfg_plugin
		sqlite3 $SQLDB "DELETE FROM cfg_plugin"
		cat $SQLDB".sql" | grep "INSERT INTO cfg_plugin" | sqlite3 $SQLDB
		# Remove headbox dpkg-old file
		if [ -f '/usr/share/camilladsp/configs/headbox.yml.dpkg-old' ]; then
			rm /usr/share/camilladsp/configs/headbox.yml.dpkg-old
		fi
	fi

	# Introduced in r1040
	dpkg --compare-versions $VERSION lt "10.4.0-1moode1"
	if [ $? -eq 0 ]; then
		echo "Apply postinstall updates for 10.4.0"
		# Remove old file (renamed to mqtt_bridge.py)
		if [ -f '/var/www/daemon/mqtt-bridge.py' ]; then
			rm /var/www/daemon/mqtt-bridge.py
		fi
		# Add format line to mpd.conf for Multiroom sender
		RESULT=$(sqlite3 $SQLDB "SELECT value FROM cfg_system WHERE param = 'multiroom_tx'")
		if [ "$VALUE" = "On" ]; then
			sed -i 's/^close_on_pause.*/&\nformat "48000:16:2"/' /etc/mpd.conf
		fi
		# Create the CamillaDSP Equalizer curves table with the factory curves
		sqlite3 $SQLDB "CREATE TABLE IF NOT EXISTS cfg_eq (id INTEGER PRIMARY KEY, curve_name CHAR (32), settings TEXT, active BOOLEAN)"
		cat $SQLDB".sql" | grep "INSERT INTO cfg_eq " | sed 's/^INSERT INTO/INSERT OR IGNORE INTO/' | sqlite3 $SQLDB
	fi

	# --------------------------------------------------------------------------
	# Any release
	# --------------------------------------------------------------------------

	echo "** Update radio stations"
	# Release 10.0.1
	dpkg --compare-versions $VERSION lt "10.0.1-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.0.1.zip"
	fi
	# Release 10.0.2
	dpkg --compare-versions $VERSION lt "10.0.2-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.0.2.zip"
	fi
	# Release 10.0.3
	dpkg --compare-versions $VERSION lt "10.0.3-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.0.3.zip"
	fi
	# Release 10.1.0
	dpkg --compare-versions $VERSION lt "10.1.0-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.1.0.zip"
	fi

	# Release 10.1.1
	dpkg --compare-versions $VERSION lt "10.1.1-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.1.1.zip"
	fi

	# Release 10.1.2
	dpkg --compare-versions $VERSION lt "10.1.2-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.1.2.zip"
	fi

	# Release 10.2.0
	dpkg --compare-versions $VERSION lt "10.2.0-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.2.0.zip"
	fi

	# Release 10.2.1
	dpkg --compare-versions $VERSION lt "10.2.1-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.2.1.zip"
	fi

	# Release 10.2.2
	dpkg --compare-versions $VERSION lt "10.2.2-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.2.2.zip"
	fi

	# Release 10.2.3
	dpkg --compare-versions $VERSION lt "10.2.3-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.2.3.zip"
	fi

	# Release 10.2.4
	dpkg --compare-versions $VERSION lt "10.2.4-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.2.4.zip"
	fi

	# Release 10.3.0
	dpkg --compare-versions $VERSION lt "10.3.0-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.3.0.zip"
	fi

	# Release 10.3.1
	dpkg --compare-versions $VERSION lt "10.3.1-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.3.1.zip"
	fi

	# Release 10.3.2
	dpkg --compare-versions $VERSION lt "10.3.2-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.3.2.zip"
	fi

	# Release 10.3.3
	dpkg --compare-versions $VERSION lt "10.3.3-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.3.3.zip"
	fi

	# Release 10.3.4
	dpkg --compare-versions $VERSION lt "10.3.4-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.3.4.zip"
	fi

	# Release 10.3.5
	dpkg --compare-versions $VERSION lt "10.3.5-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.3.5.zip"
	fi

	# Release 10.3.6
	dpkg --compare-versions $VERSION lt "10.3.6-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.3.6.zip"
	fi

	# Release 10.3.7
	dpkg --compare-versions $VERSION lt "10.3.7-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.3.7.zip"
	fi

	# Release 10.3.8
	dpkg --compare-versions $VERSION lt "10.3.8-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.3.8.zip"
	fi

	# Release 10.3.9
	dpkg --compare-versions $VERSION lt "10.3.9-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.3.9.zip"
	fi

	# Release 10.4.0
	dpkg --compare-versions $VERSION lt "10.4.0-1moode1"
	if [ $? -eq 0 ]; then
		import_stations update "https://dl.cloudsmith.io/public/moodeaudio/m8y/raw/files/moode-stations-update_10.4.0.zip"
	fi

	echo "** Install SSH header"
	cp -f $SRC/etc/update-motd.d/00-moodeos-header /etc/update-motd.d/

	echo "** Reset first use help"
	sqlite3 $SQLDB "UPDATE cfg_system SET value='n,n,y' WHERE param='first_use_help'"

	# Copy from on_install() section
	echo "** Set permissions for etc files"
	chmod 0644 \
	/etc/bluealsaaplay.conf \
	/etc/machine-info \
	/etc/nftables.conf \
	/etc/squeezelite.conf
	echo "** Set permissions for systemd files"
	chmod 0644 \
	/etc/systemd/system/bluealsa-aplay@.service \
	/etc/systemd/system/bt-agent.service \
	/etc/systemd/system/mqtt-bridge.service \
	/etc/systemd/system/plexamp.service \
	/lib/systemd/system/bluetooth.service \
	/lib/systemd/system/rotenc.service \
	/lib/systemd/system/shellinabox.service \
	/lib/systemd/system/localdisplay.service \
	/lib/systemd/system/tmp.mount
	echo "** Set permissions for udev rules"
	chmod 0644 \
	/etc/udev/rules.d/10-a2dp-autoconnect.rules \
	/etc/udev/rules.d/90-moode-usb-audio.rules

	# Update sample playlists
	# NOTE: Updates will be new image only
	#cp -rf $SRC/var/lib/mpd/playlists/* /var/lib/mpd/playlists/ > /dev/null 2>&1

	# --------------------------------------------------------------------------
	# Bring it alive ;-)
	# --------------------------------------------------------------------------
	echo "** Sync changes to disk"
	sync

	echo "Moode-player package postinstall finished"
}

################################################################################
#
# Main
#
################################################################################
if [ "$ACTION" = "configure" ] && [ -z $VERSION ] || [ "$ACTION" = "abort-remove" ]
then
	# --------------------------------------------------------------------------
	# Perform installation (no prior install exists)
	# --------------------------------------------------------------------------
	on_install
elif [ "$ACTION" = "configure" ] && [ -n $VERSION ]
then
	# --------------------------------------------------------------------------
	# Perform upgrade (prior install exists)
	# --------------------------------------------------------------------------
	on_upgrade
elif echo "${ACTION}" | grep -E -q "(abort|fail)"
then
	echo "Failed to install before the post-installation script was run." >&2
	exit 1
fi
