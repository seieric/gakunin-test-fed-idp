#!/bin/sh
set -eu
umask 077
host=${IDP_HOSTNAME:-idp.example.org}
scope=${IDP_SCOPE:-example.org}
for name in "$host" "$scope"; do
    case "$name" in
        -*|.*|*..*|*.|*[!a-zA-Z0-9.-]*) echo "Invalid DNS name: $name" >&2; exit 1 ;;
    esac
done

identity="5.3.0 $host $scope"
marker="$IDP_HOME/.installed"
if [ -f "$marker" ]; then
    if [ "$(cat "$marker")" != "$identity" ]; then
        echo "IdP version, hostname or scope differs from persisted installation" >&2
        exit 1
    fi
elif [ -n "$(ls -A "$IDP_HOME")" ]; then
    echo "Unrecognized or incomplete installation in $IDP_HOME" >&2
    exit 1
else
    /opt/idp-dist/bin/install.sh --noPrompt -t "$IDP_HOME" \
        -h "$host" -e "https://$host/idp/shibboleth" --scope "$scope" \
        -kp "$(openssl rand -hex 32)" -sp "$(openssl rand -hex 32)"
    test -s "$IDP_HOME/war/idp.war"
    echo "$identity" > "$marker"
fi
sh /opt/gakunin/configure.sh
set --
if [ "${IDP_BEHIND_PROXY:-false}" = true ]; then
    set -- --module=forwarded jetty.httpConfig.forwardedOnly=true
fi
exec java -Didp.home="$IDP_HOME" -jar "$JETTY_HOME/start.jar" "$@"
