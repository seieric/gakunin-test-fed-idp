#!/bin/sh
set -eu
umask 077
cd "$IDP_HOME"
src=/opt/gakunin

# Keep the installer-generated settings and the pre-migration policies on the volume.
if [ ! -d .before-gakunin ]; then
    backup=$(mktemp -d .backup.XXXXXXXX)
    cp -R conf "$backup/"
    cp credentials/secrets.properties "$backup/"
    mv "$backup" .before-gakunin
fi

ln -sf /run/gakunin/ldap.properties credentials/gakunin.properties
cp -R "$src/conf/." conf/

# Retain the IdP file appenders and send WARN/ERROR to Docker as well.
if ! grep -q 'ref="GAKUNIN_CONSOLE"' conf/logback.xml; then
    sed -i '/^[[:space:]]*<root level=/i\    <include file="${idp.home}/conf/logback-console.xml" />
            /^[[:space:]]*<root level=/a\        <appender-ref ref="GAKUNIN_CONSOLE" />
    ' conf/logback.xml
fi

# Preserve the generated sealer passwords and any previously configured salt.
secrets=credentials/secrets.properties
sed -E '/^idp\.(authn|attribute\.resolver)\.LDAP\.bindDNCredential[[:space:]]*=/d' "$secrets" > "$secrets.tmp"
if ! grep -Eq '^idp\.persistentId\.salt[[:space:]]*=[[:space:]]*[^[:space:]]' "$secrets.tmp"; then
    salt=$(openssl rand -hex 32)
    printf '\nidp.persistentId.salt = %s\n' "$salt" >> "$secrets.tmp"
fi
mv "$secrets.tmp" "$secrets"

# Merge the image's overrides without duplicating keys on restart.
merge_properties() {
    awk -F'[[:space:]]*=' 'FILENAME==ARGV[1] {if (NF>1) managed[$1]=1; next} !($1 in managed)' "$1" "$2" > "$2.tmp"
    awk '1' "$1" >> "$2.tmp"
    mv "$2.tmp" "$2"
}
merge_properties "$src/idp.properties" conf/idp.properties

bin/module.sh -t idp.intercept.Consent || bin/module.sh -e idp.intercept.Consent
bin/module.sh -t idp.admin.Hello || bin/module.sh -e idp.admin.Hello

# The IdP serves images from the WAR, including on existing idp-home volumes.
set -- "$src"/branding/logo.*
if [ "$#" -ne 1 ] || [ ! -s "$1" ]; then
    echo "Provide exactly one logo.svg, logo.png or logo.jpg in gakunin/branding" >&2
    exit 1
fi
logo="/images/gakunin-${1##*/}"
if [ ! -f dist/plugin-webapp/WEB-INF/lib/idp-plugin-nashorn-jdk-impl-2.0.0.jar ]; then
    touch .rebuild-war
    bin/plugin.sh --noPrompt --noRebuild --truststore /opt/nashorn/nashorn.keys -i /opt/nashorn/nashorn.tar.gz
fi
if ! cmp -s "$1" "edit-webapp$logo"; then
    touch .rebuild-war
    rm -f edit-webapp/images/gakunin-logo.svg edit-webapp/images/gakunin-logo.png edit-webapp/images/gakunin-logo.jpg
    cp "$1" "edit-webapp$logo"
fi
if [ -f .rebuild-war ]; then
    bin/build.sh
    rm .rebuild-war
fi
awk '1' "$src/branding/messages.properties" > messages/branding.tmp
printf 'idp.logo = %s\n' "$logo" >> messages/branding.tmp
merge_properties messages/branding.tmp messages/messages.properties
rm messages/branding.tmp
