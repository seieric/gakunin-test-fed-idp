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

ldap_config=/run/gakunin/ldap.properties
if ! grep -Eq '^idp\.authn\.LDAP\.bindDNCredential[[:space:]]*=[[:space:]]*[^[:space:]]' "$ldap_config"; then
    echo "Set idp.authn.LDAP.bindDNCredential in site/ldap.properties" >&2
    exit 1
fi
ln -sf "$ldap_config" credentials/gakunin.properties
cp -R "$src/conf/." conf/

# Preserve the generated sealer passwords and any previously configured salt.
secrets=credentials/secrets.properties
sed -E '/^idp\.(authn|attribute\.resolver)\.LDAP\.bindDNCredential[[:space:]]*=/d' "$secrets" > "$secrets.tmp"
if ! grep -Eq '^idp\.persistentId\.salt[[:space:]]*=[[:space:]]*[^[:space:]]' "$secrets.tmp"; then
    salt=$(openssl rand -hex 32)
    printf '\nidp.persistentId.salt = %s\n' "$salt" >> "$secrets.tmp"
fi
mv "$secrets.tmp" "$secrets"

# Merge the image's overrides without duplicating keys on restart.
awk -F'[[:space:]]*=' 'NR==FNR {managed[$1]=1; next} !($1 in managed)' "$src/idp.properties" conf/idp.properties > conf/idp.properties.tmp
cat "$src/idp.properties" >> conf/idp.properties.tmp
mv conf/idp.properties.tmp conf/idp.properties

bin/module.sh -t idp.intercept.Consent || bin/module.sh -e idp.intercept.Consent
