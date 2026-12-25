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

# Generate the IdP's Java properties before installing or starting Jetty.
: "${IDP_LDAP_BIND_PASSWORD_FILE:?Set IDP_LDAP_BIND_PASSWORD_FILE to the LDAP bind password file}"
awk '
function property(key, name, value) {
    if (key == "bindDNCredential") {
        if ((getline value) != 1 || (getline extra) != 0) value = ""
    } else {
        value = ENVIRON[name]
    }
    if (value == "" || value ~ /[\r\n]/) {
        print name " must be set to a non-empty single line" > "/dev/stderr"
        exit 1
    }
    # Double literal backslashes and protect leading whitespace.
    gsub(/\\/, "&&", value)
    if (value ~ /^[ \t\f]/) value = "\\" value
    printf "idp.authn.LDAP.%s = %s\n", key, value
}
BEGIN {
    property("ldapURL", "IDP_LDAP_URL")
    property("baseDN", "IDP_LDAP_BASE_DN")
    property("bindDN", "IDP_LDAP_BIND_DN")
    property("bindDNCredential", "IDP_LDAP_BIND_PASSWORD_FILE")
}' < "$IDP_LDAP_BIND_PASSWORD_FILE" > /run/gakunin/ldap.properties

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
    # nginx-proxy preserves Host. Reset Jetty's forwarded headers, then
    # enable only the original scheme, leaving the client IP and host alone.
    set -- --module=forwarded \
        jetty.httpConfig.forwardedOnly=true \
        jetty.httpConfig.forwardedHeader= \
        jetty.httpConfig.forwardedProtoHeader=X-Forwarded-Proto
fi
exec java -Didp.home="$IDP_HOME" \
    -Dlogback.configurationFile=/opt/gakunin/logback-bootstrap.xml \
    -jar "$JETTY_HOME/start.jar" "$@"
