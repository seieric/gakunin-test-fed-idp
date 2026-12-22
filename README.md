# 学術認証テストフェデレーション IdP

[学認の構築手順](https://nii-auth.atlassian.net/wiki/spaces/GakuNinShibInstall/pages/44401848/IdPv5) と
[IdPv5 セッティング](https://nii-auth.atlassian.net/wiki/spaces/GakuNinShibInstall/pages/44401853/IdPv5)
を元に、Shibboleth IdP 5.3.0 を Docker Compose で起動します。Java 21 と Jetty 12.0 (EE10) を使用します。
対象は **テストフェデレーションの SAML 2.0** です。運用フェデレーションのメタデータは読み込みません。

## 初回起動前の設定

`.env` に申請するホスト名とスコープを指定してください。省略時は以下の例の値です。
entityID は `https://<IDP_HOSTNAME>/idp/shibboleth` です。ホスト名、スコープ、IdP バージョンが既存ボリュームと異なる場合は停止します。
仮の値で起動確認する場合は、別の Compose プロジェクト名を使用してください。

```dotenv
IDP_HOSTNAME=idp.example.org
IDP_SCOPE=example.org
IDP_HTTP_PORT=8080
IDP_BEHIND_PROXY=false
```

### LDAP なしで起動確認する場合

```sh
docker compose -p idp-check up -d --build --wait
docker compose -p idp-check exec idp curl -fsS http://127.0.0.1:8080/idp/status
docker compose -p idp-check down
```

メタデータの初回取得には外部への HTTPS 通信が必要です。状態表示の `metadata source: GakuNinTest` と `last successful refresh` を確認します。
この構成では空の属性リゾルバーを使い、外部 LDAP に接続しません。ホストのポートが使用中の場合は `IDP_HTTP_PORT` を変更してください。

### 機関の LDAP を使う場合

1. `mkdir -p site` を実行し、`ldap.properties.example` を `site/ldap.properties` にコピーします。
2. LDAP URL、検索ベース、読み取り専用のバインド DN とパスワードを指定します。Java properties 形式なので、値の中のバックスラッシュは二重にします。
   既定は StartTLS です。LDAPS では `ldaps://...` と `gakunin.ldap.startTLS = false` を併用します。
   独自 CA なら PEM を `site/ldap-ca.pem` に置き、例の `gakunin.ldap.ca` を有効にします。
3. `site/` はコンテナの `/run/gakunin` に読み取り専用でマウントします。Jetty (UID/GID 999) が読めるよう、ホスト側でグループや ACL を設定してください。秘密を含むファイルは一般ユーザーに公開しないでください。
4. 以下のように **両方の Compose ファイル** を指定します。再ビルド時も同じ指定が必要です。

```sh
docker compose -f compose.yml -f compose.site.yml up -d --build --wait
docker compose -f compose.yml -f compose.site.yml exec idp curl -fsS http://127.0.0.1:8080/idp/status
```

認証と属性検索には同じバインドアカウントを使用します。ユーザーを `uid` で検索し、属性解決にも LDAP 上の `uid` を使います。
`uid` は一意かつ安定し、再割り当てしない値が前提です。LDAP サーバーの構築と[学認用スキーマ](https://nii-auth.atlassian.net/wiki/spaces/GakuNinShibInstall/pages/44401853/IdPv5)の適用は機関側で行います。

## ビルドに含めるもの

`Dockerfile` は `gakunin/` を `/opt/gakunin` に配置し、署名検証用証明書の SHA-256 を確認します。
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

- **秘密情報と永続化**　初回起動時に署名鍵、暗号化鍵、sealer、永続 ID 用の salt を作成します。LDAP パスワードはマウント先から参照します。既存の `idp-home` を使う場合、適用前にバックアップしてください。初回適用時には元の conf と secrets.properties を `/opt/shibboleth-idp/.before-gakunin/` に退避します。以後の変更はリポジトリ側で行い再ビルドしてください。`docker compose down -v` は鍵や salt も削除します。
- **証明書と登録**　[テストフェデレーションの手順](https://nii-auth.atlassian.net/wiki/spaces/GakuNinShibInstall/pages/44401875/IdPv5)に従い、実際の entityID、スコープ、エンドポイント、公開証明書を申請システムに登録します。既定の SAML 証明書は `/opt/shibboleth-idp/credentials/idp-signing.crt` と `idp-encryption.crt` です。機関のサーバー証明書を両用途に使うときは `site/server.crt` と `site/server.key` を配置して例の末尾 4 行を有効にします。秘密鍵は登録しません。
- **HTTPS とネットワーク**　DNS、時刻同期、外部 HTTPS 終端と証明書チェーンはホスト側で用意します。HTTP はホストのループバックだけに公開します。信頼できるプロキシだけが接続できる構成で `IDP_BEHIND_PROXY=true` を指定します。プロキシでは外部からの転送ヘッダーを破棄し、実際の接続元と公開ホスト名を使って `Forwarded: for=192.0.2.1;proto=https;host="idp.example.org:443"` の形式で再設定してください。Jetty はこの設定で RFC 7239 の Forwarded だけを使用します。`/idp/status`、`/idp/profile/admin/` などの管理用 URL は公開しないでください。SAML 1 用の 8443 バックチャネルは構成していません。
- **接続試験**　登録反映後、[学認の接続テスト](https://nii-auth.atlassian.net/wiki/spaces/GakuNinShibInstall/pages/44401562)でログイン、同意画面、送信属性を確認します。障害時は `docker compose logs idp` とコンテナ内の `/opt/shibboleth-idp/logs/idp-process.log` を確認してください。
