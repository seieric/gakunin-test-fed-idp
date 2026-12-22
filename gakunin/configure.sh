#!/bin/sh
set -eu
umask 077
cd "$IDP_HOME"
src=/opt/gakunin
site=/run/gakunin

# Keep the installer-generated settings and the pre-migration policies on the volume.
if [ ! -d .before-gakunin ]; then
    backup=$(mktemp -d .backup.XXXXXXXX)
    cp -R conf "$backup/"
    cp credentials/secrets.properties "$backup/"
    mv "$backup" .before-gakunin
fi

if [ -d "$site" ]; then
    for field in url baseDN bindDN password; do
        grep -Eq "^gakunin\.ldap\.$field[[:space:]]*=[[:space:]]*[^[:space:]]" "$site/ldap.properties" ||
            { echo "Missing LDAP setting: $field" >&2; exit 1; }
    done
    ldap_config=$site/ldap.properties
else
    echo "No LDAP site configuration. Local startup check only." >&2
    ldap_config=$src/local.properties
fi
ln -sf "$ldap_config" credentials/gakunin.properties
cp -R "$src/conf/." conf/
if [ ! -d "$site" ]; then
    cp "$src/local-resolver.xml" conf/attribute-resolver.xml
fi

# Preserve the generated sealer passwords and any previously configured salt.
secrets=credentials/secrets.properties
sed -E 's/^idp\.authn\.LDAP\.bindDNCredential[[:space:]]*=.*/idp.authn.LDAP.bindDNCredential = %{gakunin.ldap.password}/' "$secrets" > "$secrets.tmp"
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
