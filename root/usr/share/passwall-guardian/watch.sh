#!/bin/sh
umask 077
while :; do
 delay=$(/usr/bin/lua /usr/share/passwall-guardian/tick.lua)
 case "$delay" in ''|*[!0-9]*) delay=15;; esac
 while [ "$delay" -gt 0 ];do
  sleep 2
  if [ -f /tmp/passwall-guardian/refresh ];then
   rm /tmp/passwall-guardian/refresh
   break
  fi
  delay=$((delay-2))
 done
done
