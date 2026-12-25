# 学術認証テストフェデレーション IdP

[学認の構築手順](https://nii-auth.atlassian.net/wiki/spaces/GakuNinShibInstall/pages/44401848/IdPv5) と
[IdPv5 セッティング](https://nii-auth.atlassian.net/wiki/spaces/GakuNinShibInstall/pages/44401853/IdPv5)
を元に、Shibboleth IdP 5.3.0 を Docker Compose で起動します。Java 21 と Jetty 12.0 (EE10) を使用します。
対象は **テストフェデレーションの SAML 2.0** です。運用フェデレーションのメタデータは読み込みません。

## 初回起動前の設定

OpenLDAP はイメージ標準の起動処理を使用します。初期パスワードのハッシュと IdP の LDAP 接続情報は `.env` に設定します。`.env` は Git と Docker のビルド対象から除外しています。

[.env.example](.env.example) をコピーし、環境変数を設定します。既に `.env` がある場合は不足している項目だけを追加してください。

```sh
test -e .env || install -m 600 .env.example .env
chmod 600 .env
```

| 必須変数 | 設定する値 |
|---|---|
| `OPENLDAP_BOOTSTRAP_CONFIG_ROOT_PASSWORD_HASHED` | `cn=admin,cn=config` 用のハッシュ |
| `OPENLDAP_BOOTSTRAP_DATA_ROOT_PASSWORD_HASHED` | LDAP 管理者（LAM ログイン）用のハッシュ |
| `OPENLDAP_BOOTSTRAP_DATA_ADMIN_PASSWORD_HASHED` | ユーザーとグループを管理する追加管理者のハッシュ |
| `OPENLDAP_BOOTSTRAP_DATA_READONLY_PASSWORD_HASHED` | IdP 検索用アカウント `cn=readonly` のハッシュ |
| `IDP_LDAP_BIND_PASSWORD` | IdP の LDAP 検索用パスワード（平文、1 行） |
| `LAM_PASSWORD` | LAM 構成設定用のパスワード（平文、1 行） |

初回構築時に[追加の管理者](https://opensource.osixia.net/projects/container-images/openldap/bootstrap/access-control/) `cn=admin,ou=services,dc=test-idp,dc=monolithon,dc=net` を作成します。LAM のログイン先は引き続き `DATA_ROOT` です。

ハッシュは次のコマンドをアカウントごとに実行して作ります。入力は画面に表示されません。出力された `{ARGON2}` から始まる文字列全体をそれぞれの変数に設定します。元のパスワードはパスワードマネージャー等に保管してください。

```sh
docker run --rm -it --network none --entrypoint slappasswd \
  osixia/openldap:2.6.15 -o module-load=argon2 -h '{ARGON2}'
```

設定したハッシュをそのまま OpenLDAP に渡します。パスワードやハッシュの自動生成は行いません。`LAM_PASSWORD` は [Compose secrets](https://docs.docker.com/reference/compose-file/secrets/) で LAM のみに渡します。

`$` の展開を避けるため、[Compose の .env 形式](https://docs.docker.com/compose/how-tos/environment-variables/variable-interpolation/)に従い、値はテンプレートのシングルクォートの内側に貼り付けてください。`.env` やハッシュを含む `docker compose config` の出力は共有しないでください。設定の検証には `docker compose config -q` を使えます。

`IDP_HOSTNAME` と `IDP_SCOPE` は初回起動前に申請値に合わせてください。entityID は `https://<IDP_HOSTNAME>/idp/shibboleth` です。ホスト名、スコープ、IdP バージョンが既存ボリュームと異なる場合は停止します。

### IdP の LDAP 接続情報

Compose は次の4項目を IdP に渡します。同梱の OpenLDAP の既定構成を使う場合、パスワードだけ設定すれば動作します。

| 環境変数 | Compose の既定値 | IdP の設定項目 |
|---|---|---|
| `IDP_LDAP_URL` | `ldap://openldap:3890` | `idp.authn.LDAP.ldapURL` |
| `IDP_LDAP_BASE_DN` | `ou=users,dc=test-idp,dc=monolithon,dc=net` | `idp.authn.LDAP.baseDN` |
| `IDP_LDAP_BIND_DN` | `cn=readonly,dc=test-idp,dc=monolithon,dc=net` | `idp.authn.LDAP.bindDN` |
| `IDP_LDAP_BIND_PASSWORD_FILE` | `/run/secrets/IDP_LDAP_BIND_PASSWORD` | `idp.authn.LDAP.bindDNCredential` |

`IDP_LDAP_BIND_PASSWORD` には、既定の `cn=readonly` を使う場合、`OPENLDAP_BOOTSTRAP_DATA_READONLY_PASSWORD_HASHED` を作成したときの**元のパスワード**を設定します。4項目はすべて1行で指定します。Java properties 用のバックスラッシュのエスケープは起動処理が行います。

Compose は `.env` の `IDP_LDAP_BIND_PASSWORD` を IdP 専用の secret として渡します。コンテナの環境変数 `IDP_LDAP_BIND_PASSWORD_FILE` にはファイルのパスだけを設定します。起動のたびにこのファイルからパスワードを読み取り、`/run/gakunin/ldap.properties` を tmpfs に作成し、`credentials/gakunin.properties` から参照します。`.env` の変更は `docker compose up -d --no-deps --force-recreate idp` で反映します。

## 公開方法の切り替え

`compose.yml` は1つです。`.env` の `PUBLISH_MODE` で IdP と LAM の公開方法をまとめて選択します。未指定時は `local` です。[Compose の `!override`](https://docs.docker.com/reference/compose-file/merge/#replace-value) に対応した Docker Compose を使ってください（v5.7.0 で確認）。

| `PUBLISH_MODE` | Jetty（案内ページと IdP） | LAM | ホストのポート割り当て |
|---|---|---|---|
| `local` | `http://127.0.0.1:8080/` | `http://127.0.0.1:8081/lam/` | ループバックのみ。ポートは `IDP_HTTP_PORT` と `LAM_HTTP_PORT` で変更可能 |
| `proxy` | `https://test-idp.monolithon.net/` → `idp:8080` | `https://test-idp.monolithon.net/lam/` → `lam:80` | なし |

`local` では外部ネットワークは不要です。`proxy` では、事前にリバースプロキシが参加する外部 Docker ネットワーク `proxy` を用意してください。IdP と LAM に `VIRTUAL_HOST`、`VIRTUAL_PATH`、`VIRTUAL_PORT`、`ACME_HOST` が設定されます。プロキシ本体はこの Compose に含まれません。

**プロキシ側の設定**　パスの接頭辞を維持し、LAM の `/lam/` は管理者の接続元だけに制限してください。IdP の `/idp/status` と `/idp/profile/admin/` も外部に公開しないでください。

`proxy` では `IDP_BEHIND_PROXY=true` になり、Jetty は転送ヘッダーのうち `X-Forwarded-Proto` だけを読みます。プロキシは公開ホスト名を `Host` に保持し、HTTPS のリクエストには `X-Forwarded-Proto: https` を設定してください。従来の `Forwarded` だけを送る構成では、このヘッダーを追加してください。接続元 IP はプロキシのアドレスとして記録されます。

IdP の HTTP ポートには信頼できるコンテナだけが接続できるようにします。外部から直接 HTTPS を受ける nginx-proxy では、**nginx-proxy 側**に [`TRUST_DOWNSTREAM_PROXY=false`](https://github.com/nginx-proxy/nginx-proxy/blob/main/docs/README.md#trusting-downstream-proxy-headers) を設定し、クライアントからの転送ヘッダーを上書きしてください。さらに前段で TLS を終端する場合は、信頼できる前段プロキシが元のプロトコルを設定するようにします。

切り替えるときは `.env` を変更して下記の起動コマンドを再実行します。`docker compose down` は不要です。サービス名と既存のボリュームは共通です。`templates` プロファイルは設定の継承用なので、起動時に `--profile` を指定する必要はありません。

### トップページの編集

Jetty は [html/](html/) を `/var/lib/jetty/webapps/ROOT` に読み取り専用でマウントし、`/` で [index.html](html/index.html) を配信します。Shibboleth の URL は従来どおり `/idp/` 配下です。`proxy` では nginx-proxy が `/lam/` を優先して LAM に転送し、それ以外は Jetty に渡します。

初回は `docker compose up -d --no-deps --wait idp` で起動済みの構成にマウントとルーティングの変更を反映します。既存の nginx-proxy で `/idp/` 専用のアクセス制限を使っている場合は、`VIRTUAL_PATH` の変更に合わせて `/` 側でも制限が効くように移してください。

以後は [html/index.html](html/index.html) 内の本文や `<style>` を編集し、ブラウザーを再読み込みしてください。イメージの再ビルドは不要です。このディレクトリには公開用ファイルだけを配置してください。

## 起動方法

[compose.yml](compose.yml) で IdP、OpenLDAP、[LDAP Account Manager](https://github.com/LDAPAccountManager/docker)（LAM 9.8）を起動します。OpenLDAP のヘルスチェックは匿名で Root DSE の `namingContexts` を確認します。ユーザー情報の匿名検索は不要です。ヘルスチェック成功後、IdP と LAM が起動します。

```sh
docker compose up -d --build --wait
docker compose ps -a
docker compose exec idp curl -fsS http://127.0.0.1:8080/idp/status
```

メタデータの初回取得には外部への HTTPS 通信が必要です。状態表示の `metadata source: GakuNinTest` と `last successful refresh` を確認します。

### Hello World でログインを確認する

ローカル公開時はホスト上のブラウザーで [Hello World](http://localhost:8080/idp/profile/admin/hello) を開き、LAM で `ou=users` に作成した一般ユーザーの `uid` とパスワードでログインします。ポートを変更した場合は `IDP_HTTP_PORT` に合わせてください。IdP は Secure Cookie を使うため、HTTP でセッションが維持されない場合は信頼できる HTTPS 経由で開いてください。

[アクセス制御](gakunin/conf/access-control.xml) では、Hello World に限り、IdP で認証済みの全ユーザーが本人の認証情報と属性を確認できます。画面には SP 向けフィルターの適用前の属性が表示されます。テスト環境内で使用し、ほかの管理 URL と同様に外部公開は避けてください。

### ロゴとフッターを差し替える

ログイン画面と Hello World など、IdP 標準のメッセージを参照する画面に共通で反映されます。

1. [gakunin/branding/](gakunin/branding/) のサンプル画像を置き換えます。`logo.svg`、`logo.png`、`logo.jpg` のいずれか **1 ファイル** を置いてください。形式を変更する場合は元のファイルを削除します。
2. [messages.properties](gakunin/branding/messages.properties) の `idp.logo.alt-text` に代替テキスト、`idp.footer` にフッターの文言を UTF-8 で設定します。画像のパスは自動設定されます。
3. 次のコマンドで IdP を再ビルドします。既存の `idp-home` はそのまま使用できます。

```sh
docker compose up -d --build --no-deps --wait idp
```

### OpenLDAP の設定

| 項目 | 設定 |
|---|---|
| イメージ | `osixia/openldap:2.6.15` |
| 組織名（o） | `MONOLITHON` |
| ベース DN | `dc=test-idp,dc=monolithon,dc=net` |
| ユーザー検索ベース | `ou=users,dc=test-idp,dc=monolithon,dc=net` |
| IdP の検索用 DN | `cn=readonly,dc=test-idp,dc=monolithon,dc=net` |
| コンテナ間の接続先 | `ldap://openldap:3890` |
| ホストへの公開 | なし。ユーザーとグループは LAM から管理 |

OpenLDAP は両モードとも IdP および LAM と共有するプロジェクトの `default` ネットワークだけに接続します。StartTLS は無効です。LDAP 通信ではユーザーや読み取り専用アカウントのパスワードと属性値が平文で流れるため、信頼できるテスト環境で使用してください。

[イメージ同梱のスキーマ](https://opensource.osixia.net/projects/container-images/openldap/bootstrap/schemas/)から core、cosine、inetorgperson、rfc2307bis、eduperson を読み込みます。
[osixia の既定値](https://opensource.osixia.net/projects/container-images/openldap/environment-variables/)に従い、標準ツリーの `ou=users`、`ou=groups`、`ou=services` と読み取り専用アカウント `cn=readonly` を作成します。memberOf と refint は既定の無効のままです。

LDAP のベース DN と IdP の `IDP_SCOPE` は独立しています。eduPersonPrincipalName のドメイン部分には `IDP_SCOPE` が使われます。

### LDAP Account Manager でのユーザー管理

公開方法に応じて上記の LAM の URL を開き、ユーザ名 `admin` を選択します。これは OpenLDAP の `cn=admin,dc=test-idp,dc=monolithon,dc=net` です。

ログイン時には `OPENLDAP_BOOTSTRAP_DATA_ROOT_PASSWORD_HASHED` を生成したときに入力したパスワードを使います。

初期ユーザーは作成しません。LAM のグループ画面で UNIX グループを作成してから、ユーザー画面でアカウントを追加し、プライマリグループとパスワードを設定してください。ユーザーは `ou=users`、グループは `ou=groups` の配下に保存されます。IdP の認証と属性検索に使用する `uid` には、一意で再割り当てしない値を指定します。

最初の起動時に LAM のユーザー設定で `eduPerson` モジュールを有効にします。LDAP に登録した属性のうち、SP に送信するのは IdP の属性フィルターで許可したものだけです。

**LAM 構成設定**には `LAM_PASSWORD` を使用します。プロファイルは `lam-config` に永続化します。LAM は起動時に接続先、管理者 DN、検索ベース、言語、構成パスワードなどを再設定します。

### パスワードの変更と永続化

- [osixia の初期設定](https://opensource.osixia.net/projects/container-images/openldap/bootstrap/)は LDAP の設定とデータが空の初回だけ適用されます。**既存の LDAP パスワードは `.env` を変更して再起動しても変わりません。** 変更には LDAP 管理操作が必要です。初回起動後に `DATA_ADMIN` のハッシュを指定しても、管理者は追加されません。検索用パスワードを変更したら `.env` の `IDP_LDAP_BIND_PASSWORD` と初期化用のハッシュも更新してください。
- 旧構成から移行する場合は、以前の LDAP 接続情報を上の表に従って `.env` に移し、`docker compose up -d --build --wait idp` でイメージを更新してください。以前のファイルは参照されません。
- `LAM_PASSWORD` の変更は `docker compose up -d --no-deps --force-recreate lam` で反映します。
- 以前の TLS 設定が残るボリュームを移行した場合は `docker compose up -d --build --force-recreate --wait` で接続先と待受ポートを更新してください。既存の `cn=config` には TLS 設定が残り、サーバーが StartTLS を提供し続ける場合があります。IdP は StartTLS を要求しません。サーバー側でも無効にするには、設定をバックアップした上で旧構成の `olcTLSCertificateFile`、`olcTLSCertificateKeyFile`、`olcTLSCACertificateFile`、`olcTLSVerifyClient`、`olcTLSProtocolMin` を `cn=config` から削除し、OpenLDAP を再起動してください。設定が残った状態で証明書ファイルだけを削除すると起動に失敗することがあります。
- `openldap-conf`、`openldap-data`、`openldap-backups`、`lam-config` は名前付きボリュームです。特に設定・データ・秘密情報は一緒に保護、バックアップ、復元してください。`docker compose down -v` はこれらと IdP の鍵を削除します。

## ビルドに含めるもの

`Dockerfile` は `gakunin/` を `/opt/gakunin` に配置し、署名検証用証明書の SHA-256 を確認します。
Hello World の JavaScript 実行に必要な [Nashorn プラグイン](https://shibboleth.atlassian.net/wiki/spaces/IDPPLUGINS/pages/1374027996) 2.0.0 もビルド時に取得し、SHA-256 を検証します。起動時に IdP のプラグイン管理ツールで署名を検証してインストールし、プラグイン導入時とロゴの変更時に WAR を再構築します。
[学認の属性変換ルール](https://nii-auth.atlassian.net/wiki/spaces/GakuNinShibInstall/pages/44401199)は [gakunin/conf/attributes/custom/](gakunin/conf/attributes/custom/) に展開した状態で管理し、ビルド時にはダウンロードしません。
更新時は [gakunin-rules.tar.gz](https://meatwiki.nii.ac.jp/confluence/download/attachments/12158175/gakunin-rules.tar.gz) の内容と差分を確認し、同ディレクトリのファイルを更新して再ビルドしてください。
今回取り込んだアーカイブの SHA-256 は `b1c9eb94e49f1d9706a031f6f68f319c5fb7d75028d6975873136f5863c2b38a` です。

IdP 本体は起動時に永続ボリュームへインストールされるため、`configure.sh` が毎回 Jetty の起動前に設定を反映します。

| ファイル | 動作 |
|---|---|
| `conf/metadata-providers.xml` | [テスト用メタデータ](https://metadata.gakunin.nii.ac.jp/gakunin-test-metadata.xml)を自動更新。[公開証明書](https://metadata.gakunin.nii.ac.jp/gakunin-test-signer-2020.cer)で署名と有効期限（最大15日）を検証し、SP ロールのみ保持 |
| `idp.properties` | インストーラーが作る同名ファイルに設定を統合。自動生成メタデータの公開を停止するため `/idp/shibboleth` は 404 |
| `conf/ldap.properties` | LDAP 認証と属性検索の共通設定 |
| `conf/saml-nameid.properties` と `conf/attribute-resolver.xml` | uid とスコープから eduPersonPrincipalName、uid と秘密の salt 等から SP ごとの eduPersonTargetedID を生成 |
| `conf/attribute-filter.xml` | 学認の test-sp1 だけに上記 2 属性を許可。属性や SP を追加する場合は機関の方針と各 SP の要件を確認 |
| `conf/relying-party.xml` | SAML 2.0 ブラウザー SSO に属性送信同意を設定。起動時に idp.intercept.Consent モジュールを有効化 |

学認テンプレートで使われる `SAML2NameID` 型は IdP 5.3.0 で将来の削除候補という警告が出ます。更新時は eduPersonTargetedID の取扱いを確認してください。

## ビルド外の作業

- **秘密情報と永続化**　初回起動時に署名鍵、暗号化鍵、sealer、永続 ID 用の salt を作成します。LDAP 接続情報は起動時に環境変数と Compose secret から生成します。既存の `idp-home` を使う場合、適用前にバックアップしてください。初回適用時には元の conf と secrets.properties を `/opt/shibboleth-idp/.before-gakunin/` に退避します。以後の変更はリポジトリ側で行い再ビルドしてください。`docker compose down -v` は鍵や salt も削除します。
- **証明書と登録**　[テストフェデレーションの手順](https://nii-auth.atlassian.net/wiki/spaces/GakuNinShibInstall/pages/44401875/IdPv5)に従い、実際の entityID、スコープ、エンドポイント、公開証明書を申請システムに登録します。既定の SAML 証明書は `/opt/shibboleth-idp/credentials/idp-signing.crt` と `idp-encryption.crt` です。秘密鍵は登録しません。
- **HTTPS とネットワーク**　DNS、時刻同期、外部 HTTPS 終端と証明書チェーンはホスト側で用意します。転送ヘッダーと公開範囲は「公開方法の切り替え」を参照してください。SAML 1 用の 8443 バックチャネルは構成していません。
- **接続試験**　登録反映後、[学認の接続テスト](https://nii-auth.atlassian.net/wiki/spaces/GakuNinShibInstall/pages/44401562)でログイン、同意画面、送信属性を確認します。警告とエラーは `docker compose logs --tail 100 idp`、詳細は `docker compose exec -T idp tail -n 100 /opt/shibboleth-idp/logs/idp-process.log` で確認できます。`ReceivedEndpointSecurityHandler` で送信先が HTTPS、受信先が HTTP になる場合は、公開モードとプロキシの `X-Forwarded-Proto` を確認し、テスト SP からログインをやり直します。
