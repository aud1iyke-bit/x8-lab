#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later

# Copies the iOS that iDroid has prepared on the phone into X8 Lab, so that nothing is
# downloaded again. iDroid's own files are only read. Both apps must be debuggable, installed
# and closed. ANDROID_SERIAL selects the device.
set -eu
FROM=dev.idroid.panel
TO=dev.x8lab.panel
fail() { echo "error: $*" >&2; exit 1; }
for p in $FROM $TO; do
  adb shell "run-as $p true" >/dev/null 2>&1 || fail "$p is not installed, or run-as cannot read it"
  [ -z "$(adb shell pidof $p || true)" ] || fail "$p is running: shut iOS down and close the app first"
done
adb shell "run-as $FROM test -e files/root/.system-volume" || fail "iDroid has no prepared iOS"
! adb shell "run-as $TO test -e files/root" || fail "X8 Lab already has an iOS: nothing was copied"
NEED=$(adb shell "run-as $FROM du -sk files/root" | awk '{print $1}')
FREE=$(adb shell "df -k /data" | awk 'END {print $4}')
[ "$FREE" -gt $((NEED + 5242880)) ] || fail "not enough free storage: $((NEED / 1048576)) GB and 5 GB spare needed"
echo "copying $((NEED / 1048576)) GB on the phone..."
# Into a directory of its own, renamed at the end: a copy cut short never looks complete.
# Runtime sockets are left out: iOS makes them again at every boot. The shader inputs
# (gpu/precompile) go too, so that X8 Lab compiles them before the screens that use them open.
adb shell "run-as $TO sh -c 'rm -rf files/import && mkdir -p files/import'"
adb shell "set -o pipefail; run-as $FROM tar cf - -C files \
    --exclude 'root/private/var/run/*' --exclude 'root/private/var/dirs_cleaner/*' \
    --exclude 'root/private/var/mobile/Media/iDroidInbox/.wake' \
    root firmware aks.key gpu/precompile | run-as $TO tar xf - -C files/import" \
  || fail "the copy did not finish; run this again"
# The disk iOS checks at boot (disks/disk0s1) lies beside the root: without it launchd restarts
# forever. It is 128 GB of holes around 4 MB, so it has to be copied as a sparse file.
adb shell "set -o pipefail; run-as $FROM tar cf - --sparse -C files disks | run-as $TO tar xf - -C files/import" \
  || fail "the disk was not copied; run this again"
DISK=$(adb shell "run-as $TO du -sk files/import/disks" | awk '{print $1}')
[ "$DISK" -lt 1048576 ] || { adb shell "run-as $TO rm -rf files/import"; fail "the disk's copy is not sparse"; }
COUNT='find root/System root/Applications root/usr | wc -l'
A=$(adb shell "run-as $FROM sh -c 'cd files && $COUNT'")
B=$(adb shell "run-as $TO sh -c 'cd files/import && $COUNT'")
[ "$A" = "$B" ] || fail "the copy is incomplete ($B of $A files)"
adb shell "run-as $TO sh -c 'cd files && mkdir -p gpu && rm -rf firmware gpu/precompile && \
  mv import/firmware firmware && mv import/aks.key aks.key && mv import/gpu/precompile gpu/precompile && \
  rm -rf disks && mv import/disks disks && \
  chmod 1777 import/root/Library/Caches && chmod 4755 import/root/bin/ps && chmod 1775 import/root/cores && \
  touch setup-by-script && mv import/root root && rm -rf import'"
echo "done: open X8 Lab"
