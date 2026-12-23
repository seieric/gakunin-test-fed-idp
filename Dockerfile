FROM jetty:12.0-jdk21
USER root
ENV IDP_HOME=/opt/shibboleth-idp
RUN mkdir /opt/idp-dist && install -d -o jetty -g jetty -m 700 "$IDP_HOME" \
 && curl -fsSL --retry 3 https://shibboleth.net/downloads/identity-provider/5.3.0/shibboleth-identity-provider-5.3.0.tar.gz -o /tmp/idp.tar.gz \
 && echo 'ab24334cddbd155f72af1ec8d5285f9cdcf092da4228c46504a585759dea1468  /tmp/idp.tar.gz' | sha256sum -c - \
 && tar xzf /tmp/idp.tar.gz --strip-components=1 -C /opt/idp-dist \
 && rm /tmp/idp.tar.gz
# The Hello World flow runs a JavaScript action even without a custom script.
RUN mkdir /opt/nashorn && cd /opt/nashorn \
 && url=https://shibboleth.net/downloads/identity-provider/plugins/scripting/2.0.0/idp-plugin-nashorn-jdk-dist-2.0.0.tar.gz \
 && curl -fsSL --retry 3 "$url" -o nashorn.tar.gz \
 && curl -fsSL --retry 3 "$url.asc" -o nashorn.tar.gz.asc \
 && echo '95b470fced1b187fd86c5b1746aebec9706133a3fde4b7b5472a11d51b1c6624  nashorn.tar.gz' | sha256sum -c - \
 && tar xOf nashorn.tar.gz --wildcards '*/bootstrap/keys.txt' > nashorn.keys
RUN install -d -o jetty -g jetty -m 700 /run/gakunin
USER jetty
RUN java -jar "$JETTY_HOME/start.jar" --add-modules=ee10-deploy,ee10-jsp,ee10-jstl \
 && ln -s "$IDP_HOME/war/idp.war" webapps/idp.war
COPY gakunin/ /opt/gakunin/
RUN cd /opt/gakunin \
 && echo "d2604203141ef2fa463465d26ceff422db8870e0ba832b94a36efe0140fc31cd  gakunin-test-signer-2020.cer" | sha256sum -c -
COPY --chmod=755 start-idp.sh /usr/local/bin/
VOLUME /opt/shibboleth-idp
EXPOSE 8080
HEALTHCHECK --start-period=90s --interval=20s CMD curl -fsS http://127.0.0.1:8080/idp/status >/dev/null || exit 1
ENTRYPOINT ["/usr/local/bin/start-idp.sh"]
