/* ============================================================
   AzureConfigSimDb : seed master data
   service_name values match the Azure Retail Prices API
   "serviceName" field so that the online update can match rows.
   ============================================================ */
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

USE [$(DbName)];
GO

SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

/* ---------- m_app_setting ---------- */
MERGE dbo.m_app_setting AS t
USING (VALUES
    (N'IconPackageBaseUrl', N'https://arch-center.azureedge.net/icons/Azure_Public_Service_Icons_V{0}.zip', N'公式アイコンZIPのURLテンプレート({0}=版数)'),
    (N'IconPackageProbeMax', N'40',        N'アイコン版数の探索上限'),
    (N'RetailPricesApiUrl',  N'https://prices.azure.com/api/retail/prices', N'Azure小売価格APIのエンドポイント'),
    (N'RetailPricesApiVersion', N'2023-01-01-preview', N'小売価格APIのapi-version'),
    (N'DefaultCurrency',     N'JPY',       N'既定の通貨コード'),
    (N'BaseCurrency',        N'USD',       N'併記する基準通貨(Azureの定価はUSD建て)'),
    (N'DefaultRegion',       N'japaneast', N'既定のリージョン'),
    (N'HoursPerMonth',       N'730',       N'月額換算に用いる時間数')
) AS s (setting_key, setting_value, remarks)
ON t.setting_key = s.setting_key
WHEN MATCHED THEN UPDATE SET t.setting_value = s.setting_value, t.remarks = s.remarks, t.updated_at = SYSDATETIME()
WHEN NOT MATCHED THEN INSERT (setting_key, setting_value, remarks) VALUES (s.setting_key, s.setting_value, s.remarks);
GO

/* ---------- m_service_category ----------
   layer_no drives the automatic diagram layout.
*/
MERGE dbo.m_service_category AS t
USING (VALUES
    (N'edge',        N'エッジ / コンテンツ配信',   N'networking',              0, 10),
    (N'network',     N'ネットワーク',              N'networking',              1, 20),
    (N'compute',     N'コンピューティング',        N'compute',                 2, 30),
    (N'container',   N'コンテナー',                N'containers',              2, 40),
    (N'web',         N'Web / アプリケーション',    N'web',                     2, 50),
    (N'database',    N'データベース',              N'databases',               3, 60),
    (N'storage',     N'ストレージ',                N'storage',                 3, 70),
    (N'analytics',   N'分析 / データ基盤',         N'analytics',               3, 80),
    (N'integration', N'統合 / メッセージング',     N'integration',             4, 90),
    (N'ai',          N'AI / 機械学習',             N'ai + machine learning',   4, 100),
    (N'iot',         N'IoT',                       N'iot',                     4, 110),
    (N'identity',    N'ID / アクセス管理',         N'identity',                5, 120),
    (N'security',    N'セキュリティ',              N'security',                5, 130),
    (N'management',  N'管理 / ガバナンス',         N'management + governance', 6, 140),
    (N'devops',      N'DevOps / 開発者ツール',     N'devops',                  6, 150),
    (N'hybrid',      N'ハイブリッド / 移行',       N'hybrid + multicloud',     6, 160),
    (N'other',       N'その他 (自動取り込み)',     N'general',                 2, 900)
) AS s (category_code, category_name, icon_folder, layer_no, display_order)
ON t.category_code = s.category_code
WHEN MATCHED THEN UPDATE SET t.category_name = s.category_name, t.icon_folder = s.icon_folder,
                             t.layer_no = s.layer_no, t.display_order = s.display_order, t.is_active = 1
WHEN NOT MATCHED THEN INSERT (category_code, category_name, icon_folder, layer_no, display_order)
                      VALUES (s.category_code, s.category_name, s.icon_folder, s.layer_no, s.display_order);
GO

/* ---------- m_region ----------
   'global' maps to the empty armRegionName used by the Retail API
   for globally billed services (Front Door / CDN / DNS).
*/
MERGE dbo.m_region AS t
USING (VALUES
    (N'japaneast',     N'東日本 (東京・埼玉)',      N'Japan',          10),
    (N'japanwest',     N'西日本 (大阪)',            N'Japan',          20),
    (N'koreacentral',  N'韓国中部 (ソウル)',        N'Korea',          30),
    (N'southeastasia', N'東南アジア (シンガポール)', N'Asia Pacific',   40),
    (N'eastus',        N'米国東部 (バージニア)',    N'United States',  50),
    (N'westus2',       N'米国西部 2 (ワシントン)',  N'United States',  60),
    (N'westeurope',    N'西ヨーロッパ (オランダ)',  N'Europe',         70),
    (N'australiaeast', N'オーストラリア東部',       N'Australia',      80),
    (N'global',        N'グローバル (地域非依存)',  N'Global',         90)
) AS s (arm_region_name, region_label, geography, display_order)
ON t.arm_region_name = s.arm_region_name
WHEN MATCHED THEN UPDATE SET t.region_label = s.region_label, t.geography = s.geography,
                             t.display_order = s.display_order, t.is_active = 1
WHEN NOT MATCHED THEN INSERT (arm_region_name, region_label, geography, display_order)
                      VALUES (s.arm_region_name, s.region_label, s.geography, s.display_order);
GO

/* ---------- m_service ---------- */
IF OBJECT_ID(N'tempdb..#seed_service') IS NOT NULL DROP TABLE #seed_service;
CREATE TABLE #seed_service
(
    service_code    NVARCHAR(160) NOT NULL PRIMARY KEY,
    service_name    NVARCHAR(200) NOT NULL,
    display_name_ja NVARCHAR(200) NOT NULL,
    category_code   NVARCHAR(60)  NOT NULL,
    service_family  NVARCHAR(100) NULL,
    summary         NVARCHAR(400) NOT NULL,
    description     NVARCHAR(MAX) NOT NULL,
    doc_url         NVARCHAR(400) NOT NULL,
    icon_key        NVARCHAR(200) NOT NULL,
    default_sku     NVARCHAR(200) NULL,
    default_unit    NVARCHAR(60)  NULL,
    default_monthly_units DECIMAL(18,4) NOT NULL
);
GO

INSERT INTO #seed_service
(service_code, service_name, display_name_ja, category_code, service_family, summary, description, doc_url, icon_key, default_sku, default_unit, default_monthly_units)
VALUES
/* === layer 0 : エッジ / コンテンツ配信 === */
(N'azure-front-door', N'Azure Front Door Service', N'Azure Front Door', N'edge', N'Networking',
 N'世界中のエッジ拠点で受け付け、WAF とグローバル負荷分散を行うアプリケーション配信サービス。',
 N'Microsoft のグローバルエッジネットワーク上でHTTP/HTTPSトラフィックを終端し、最も近い正常なバックエンドへルーティングする。TLSオフロード、URL書き換え、セッションアフィニティ、キャッシュ、WAF(Web Application Firewall)、L3/L4 DDoS 防御を1サービスで提供する。Standard/Premium の2SKUがあり、Premium ではマネージドWAFルールセットとPrivate Link 経由のオリジン接続が利用できる。インターネット公開するWebシステムの最前段に置く構成が一般的。',
 N'https://learn.microsoft.com/ja-jp/azure/frontdoor/', N'front-door-and-cdn-profiles', N'Standard', N'1/Month', 1),
(N'content-delivery-network', N'Content Delivery Network', N'Azure CDN', N'edge', N'Networking',
 N'静的コンテンツをエッジにキャッシュし、配信遅延と origin 負荷を下げる CDN。',
 N'画像・CSS・JavaScript・動画などの静的コンテンツを世界中のPOP(Point of Presence)にキャッシュし、利用者に最も近い拠点から配信する。転送量(GB)とリージョンゾーンで課金される。Azure Storage の静的Webサイトや App Service の前段に配置してオリジンへのリクエスト数を削減する。',
 N'https://learn.microsoft.com/ja-jp/azure/cdn/', N'cdn-profiles', N'Standard', N'1 GB', 1000),
(N'azure-dns', N'Azure DNS', N'Azure DNS', N'edge', N'Networking',
 N'Azure 基盤上でドメインの名前解決を提供するホスト型 DNS サービス。',
 N'パブリックDNSゾーンとプライベートDNSゾーンをホストする。Anycast ネットワークにより高速かつ高可用な名前解決を行い、SLA 100% が提示されている。ゾーン数とクエリ数で課金され、ARM テンプレートやAzure PolicyでのIaC管理、RBACによるレコード単位の権限制御に対応する。',
 N'https://learn.microsoft.com/ja-jp/azure/dns/', N'dns-zones', N'Public', N'1', 1),
(N'traffic-manager', N'Traffic Manager', N'Traffic Manager', N'edge', N'Networking',
 N'DNS レベルで複数リージョンへ振り分けるグローバルトラフィックルーティング。',
 N'DNS 応答を制御することで、優先順位・重み付け・パフォーマンス・地理・サブネット・マルチバリューの各ルーティング方式によりエンドポイントを選択する。エンドポイントのヘルスチェックを行い、障害時には自動的に別リージョンへフェールオーバーする。L7 でのプロキシは行わないため、トラフィック自体はTraffic Managerを経由しない。',
 N'https://learn.microsoft.com/ja-jp/azure/traffic-manager/', N'traffic-manager-profiles', NULL, N'1M', 10),

/* === layer 1 : ネットワーク === */
(N'virtual-network', N'Virtual Network', N'Virtual Network (VNet)', N'network', N'Networking',
 N'Azure 内にプライベートな IP アドレス空間を構成する仮想ネットワーク。',
 N'サブネット分割、ネットワークセキュリティグループ(NSG)による通信制御、ユーザー定義ルート(UDR)による経路制御、サービスエンドポイントとPrivate Endpoint によるPaaS への閉域接続を提供する。VNet 自体は無償で、VNetピアリングの転送量やPrivate Link の時間課金が費用として発生する。すべての IaaS 構成の土台となる。',
 N'https://learn.microsoft.com/ja-jp/azure/virtual-network/', N'virtual-networks', N'Intra-Region', N'1 GB', 100),
(N'application-gateway', N'Application Gateway', N'Application Gateway', N'network', N'Networking',
 N'リージョン内で動作する L7 ロードバランサー。WAF とSSL終端に対応。',
 N'URLパスベースルーティング、複数サイトホスティング、Cookieベースのセッションアフィニティ、SSL/TLS 終端と再暗号化、自動スケーリング(v2 SKU)を提供する。WAF_v2 SKU ではOWASP Core Rule Set によるマネージドWAF が利用でき、SQLインジェクションやXSS を遮断する。容量ユニット(CU)と固定の時間課金の組み合わせで課金される。',
 N'https://learn.microsoft.com/ja-jp/azure/application-gateway/', N'application-gateways', N'Standard', N'1 Hour', 730),
(N'load-balancer', N'Load Balancer', N'Load Balancer', N'network', N'Networking',
 N'L4 (TCP/UDP) で動作する高スループットなロードバランサー。',
 N'Standard SKU では可用性ゾーンをまたいだ冗長化、アウトバウンドルール、HA ポートに対応する。内部(Internal)と公開(Public)の2種類があり、内部LBは3層構成の中間層の分散に使われる。負荷分散規則数とデータ処理量(GB)で課金される。',
 N'https://learn.microsoft.com/ja-jp/azure/load-balancer/', N'load-balancers', N'Standard', N'1 Hour', 730),
(N'azure-firewall', N'Azure Firewall', N'Azure Firewall', N'network', N'Networking',
 N'ステートフルなマネージド型ネットワークファイアウォール。',
 N'FQDN タグ・アプリケーションルール・ネットワークルール・DNAT ルールにより送受信通信を制御する。Premium SKU ではTLS インスペクション、IDPS(侵入検知防御)、URL フィルタリング、Webカテゴリに対応する。ハブ&スポーク構成のハブVNet に配置し、全スポークの egress を集約する構成が標準的。デプロイ時間とデータ処理量で課金される。',
 N'https://learn.microsoft.com/ja-jp/azure/firewall/', N'firewalls', N'Standard', N'1 Hour', 730),
(N'azure-bastion', N'Azure Bastion', N'Azure Bastion', N'network', N'Networking',
 N'公開 IP を持たない VM へブラウザーから RDP/SSH 接続する踏み台サービス。',
 N'AzureBastionSubnet に配置され、TLS(443)上で RDP/SSH をトンネルする。VM 側に公開IPやNSG の 3389/22 開放が不要になるため、攻撃面を大きく削減できる。Standard SKU ではネイティブクライアント接続、IP ベース接続、スケールユニットによる同時接続数拡張に対応する。',
 N'https://learn.microsoft.com/ja-jp/azure/bastion/', N'bastions', N'Basic', N'1 Hour', 730),
(N'vpn-gateway', N'VPN Gateway', N'VPN Gateway', N'network', N'Networking',
 N'オンプレミスと Azure を IPsec/IKE で接続するサイト間 VPN ゲートウェイ。',
 N'サイト間(S2S)、ポイント対サイト(P2S)、VNet 間接続に対応する。VpnGw1〜VpnGw5 の各SKU で帯域(650Mbps〜10Gbps)とトンネル数が異なり、AZ 付きSKU ではゾーン冗長構成が取れる。ExpressRoute のバックアップ経路としても利用される。',
 N'https://learn.microsoft.com/ja-jp/azure/vpn-gateway/', N'virtual-network-gateways', N'VpnGw1', N'1 Hour', 730),
(N'expressroute', N'ExpressRoute', N'ExpressRoute', N'network', N'Networking',
 N'インターネットを経由せず専用線で Azure に接続する閉域接続サービス。',
 N'接続プロバイダーのネットワークを介してMicrosoft のエッジルーターとBGP ピアリングする。Private Peering で VNet へ、Microsoft Peering で Microsoft 365 などのPaaS へ到達する。50Mbps〜100Gbps の回線速度が選択でき、Local/Standard/Premium の各SKU で到達範囲が異なる。金融・製造など安定した帯域と低遅延が要件となる構成で採用される。',
 N'https://learn.microsoft.com/ja-jp/azure/expressroute/', N'expressroute-circuits', N'Standard', N'1 Hour', 730),
(N'virtual-wan', N'Virtual WAN', N'Virtual WAN', N'network', N'Networking',
 N'拠点・VNet・リモートユーザーを集約するマネージド WAN ハブ。',
 N'Microsoft のバックボーンをハブとして、S2S VPN・P2S VPN・ExpressRoute・VNet 接続を1つの管理面で束ねる。Secure Virtual Hub では Azure Firewall を組み込み、分岐間・分岐-VNet 間の通信を検査できる。多拠点を持つ企業のネットワーク統合で採用される。',
 N'https://learn.microsoft.com/ja-jp/azure/virtual-wan/', N'virtual-wans', NULL, N'1 Hour', 730),
(N'azure-ddos-protection', N'Azure DDOS Protection', N'Azure DDoS Protection', N'network', N'Networking',
 N'L3/L4 の DDoS 攻撃を自動検知・緩和するネットワーク保護サービス。',
 N'Network Protection では VNet 単位、IP Protection では公開IP 単位で適用する。常時トラフィックを学習してベースラインを作り、逸脱を検知すると自動的に緩和を開始する。攻撃時のコスト保証とDDoS Rapid Response(DRR)チームへのアクセスが含まれる。',
 N'https://learn.microsoft.com/ja-jp/azure/ddos-protection/', N'ddos-protection-plans', N'Network Protection', N'1 Hour', 730),
(N'network-watcher', N'Network Watcher', N'Network Watcher', N'network', N'Networking',
 N'ネットワークの監視・診断・ログ取得を行う運用支援サービス。',
 N'接続モニター、IP フロー検証、次ホップ、NSG 診断、パケットキャプチャ、NSG フローログ/VNet フローログ を提供する。フローログはTraffic Analytics と組み合わせることで通信の可視化とセキュリティ分析に利用できる。',
 N'https://learn.microsoft.com/ja-jp/azure/network-watcher/', N'network-watcher', N'Standard', N'1 GB', 100),
(N'nat-gateway', N'NAT Gateway', N'NAT Gateway', N'network', N'Networking',
 N'サブネットからの送信通信に固定の送信元 IP を与えるマネージド NAT。',
 N'SNAT ポートの枯渇を避けつつ、送信元IP を公開IP/プレフィックスに固定する。外部SaaS のIP 許可リストに登録する必要がある構成で必須となる。ゾーン単位で構成し、リソース時間とデータ処理量で課金される。',
 N'https://learn.microsoft.com/ja-jp/azure/nat-gateway/', N'nat', N'Standard', N'1 Hour', 730),

/* === layer 2 : コンピューティング / コンテナー / Web === */
(N'virtual-machines', N'Virtual Machines', N'Virtual Machines', N'compute', N'Compute',
 N'Windows / Linux の仮想マシンを従量課金で利用する IaaS の中核。',
 N'汎用(D/B)・コンピューティング最適化(F)・メモリ最適化(E/M)・ストレージ最適化(L)・GPU(N)など多数のシリーズがあり、vCPU とメモリの組み合わせで選択する。可用性セット/可用性ゾーンによる冗長化、Azure Hybrid Benefit によるWindows ライセンス持ち込み、1年/3年の予約インスタンスやSavings Plan による割引、Spot VM による低価格利用に対応する。',
 N'https://learn.microsoft.com/ja-jp/azure/virtual-machines/', N'virtual-machine', N'D2s v4', N'1 Hour', 730),
(N'vm-scale-sets', N'Virtual Machines', N'Virtual Machine Scale Sets', N'compute', N'Compute',
 N'同一構成の VM 群を自動スケールさせるスケールセット。',
 N'メトリックやスケジュールに基づいてインスタンス数を増減する。Flexible オーケストレーションモードでは可用性ゾーンをまたいだ配置と異なるVMサイズの混在が可能。AKS のノードプールも内部的にスケールセットで構成される。課金は構成するVM の従量課金に準じる。',
 N'https://learn.microsoft.com/ja-jp/azure/virtual-machine-scale-sets/', N'vm-scale-sets', N'D2s v5', N'1 Hour', 730),
(N'azure-app-service', N'Azure App Service', N'App Service', N'web', N'Compute',
 N'Web アプリ / API をマネージド基盤で実行する PaaS。',
 N'.NET、Java、Node.js、Python、PHP、コンテナーに対応し、OS やミドルウェアの保守が不要。デプロイスロットによる無停止リリース、自動スケール、カスタムドメインとマネージド証明書、VNet 統合とPrivate Endpoint に対応する。App Service プラン(Basic/Standard/Premium v3/Isolated v2)の時間課金で、プラン上の複数アプリが同一コストを共有する。',
 N'https://learn.microsoft.com/ja-jp/azure/app-service/', N'app-services', N'B1', N'1 Hour', 730),
(N'functions', N'Functions', N'Azure Functions', N'compute', N'Compute',
 N'イベント駆動でコードを実行するサーバーレスコンピューティング。',
 N'HTTP、タイマー、キュー、Blob、Event Grid、Cosmos DB 変更フィードなど多様なトリガーとバインドを備える。従量課金プランでは実行回数とGB秒で課金され、月100万回/40万GB秒の無償枠がある。Premium プランではコールドスタート回避とVNet 統合、Flex Consumption では両者の中間的な特性が得られる。',
 N'https://learn.microsoft.com/ja-jp/azure/azure-functions/', N'function-apps', N'Always Ready', N'10', 100000),
(N'azure-kubernetes-service', N'Azure Kubernetes Service', N'Azure Kubernetes Service (AKS)', N'container', N'Compute',
 N'マネージドな Kubernetes コントロールプレーンを提供するコンテナーオーケストレーション。',
 N'コントロールプレーンはFree/Standard/Premium の各ティアがあり、Standard 以上で SLA が付く。ノードプールはVM スケールセットで構成され、クラスターオートスケーラーとノード自動アップグレードに対応する。Azure CNI / kubenet のネットワーク、Entra ID 連携RBAC、Azure Policy、Workload Identity、KEDA によるイベント駆動スケールを組み合わせて運用する。',
 N'https://learn.microsoft.com/ja-jp/azure/aks/', N'kubernetes-services', N'Standard', N'1 Hour', 730),
(N'azure-container-apps', N'Azure Container Apps', N'Azure Container Apps', N'container', N'Compute',
 N'Kubernetes を意識せずにコンテナーを実行するサーバーレスコンテナー基盤。',
 N'Dapr による分散アプリケーション機能、KEDA によるHTTP/イベント駆動スケール(ゼロスケール可)、Envoy によるリビジョン間トラフィック分割を内蔵する。Consumption プランではvCPU秒とGiB秒の従量課金で、アイドル時のコストを抑えられる。マイクロサービスやバッチ処理の実行基盤として使われる。',
 N'https://learn.microsoft.com/ja-jp/azure/container-apps/', N'kubernetes-hub', N'Standard', N'1 Second', 500000),
(N'container-instances', N'Container Instances', N'Container Instances', N'container', N'Containers',
 N'単一コンテナーを秒課金で即時起動する軽量コンテナー実行環境。',
 N'オーケストレーターを持たず、1つのコンテナーグループを直接起動する。CI/CD のビルドエージェント、短時間のバッチ処理、AKS の Virtual Kubelet バーストなどに向く。vCPU秒とメモリGB秒で課金される。',
 N'https://learn.microsoft.com/ja-jp/azure/container-instances/', N'container-instances', N'Standard', N'100 Seconds', 1000),
(N'container-registry', N'Container Registry', N'Azure Container Registry', N'container', N'Containers',
 N'コンテナーイメージと Helm チャートを保管するプライベートレジストリ。',
 N'Basic/Standard/Premium の各ティアで含まれるストレージ容量と同時実行数が異なる。Premium ではジオレプリケーション、コンテンツ信頼、Private Link、イメージの脆弱性スキャン(Defender 連携)に対応する。ACR Tasks でイメージのビルドとベースイメージ更新の自動再ビルドが行える。',
 N'https://learn.microsoft.com/ja-jp/azure/container-registry/', N'container-registries', N'Standard', N'1/Day', 30),
(N'azure-spring-cloud', N'Azure Spring Cloud', N'Azure Spring Apps', N'web', N'Other',
 N'Spring Boot アプリを実行するマネージド Java アプリケーション基盤。',
 N'Spring Cloud のサービス検出、構成サーバー、分散トレースをマネージドで提供する。Standard/Enterprise プランがあり、Enterprise では VMware Tanzu のビルドサービスとAPI ポータルが含まれる。既存のSpring 資産をコード変更なしで移行する用途に使われる。',
 N'https://learn.microsoft.com/ja-jp/azure/spring-apps/', N'azure-spring-apps', N'Standard', N'1 Hour', 730),
(N'static-web-apps', N'Azure App Service', N'Static Web Apps', N'web', N'Compute',
 N'静的フロントエンドと API を GitHub 連携で配信するホスティングサービス。',
 N'React/Vue/Angular などのビルド成果物をグローバル配信し、Azure Functions によるAPI を統合する。プルリクエスト単位のプレビュー環境、組み込み認証(Entra ID/GitHub など)、カスタムドメインと無償の管理証明書を備える。Free プランと Standard プランがあり、Free では料金が発生しない。',
 N'https://learn.microsoft.com/ja-jp/azure/static-web-apps/', N'static-apps', N'Standard', N'1 Month', 1),
(N'windows-virtual-desktop', N'Windows Virtual Desktop', N'Azure Virtual Desktop', N'compute', N'Windows Virtual Desktop',
 N'Windows のデスクトップとアプリをクラウドから配信する VDI サービス。',
 N'Windows 11 Enterprise マルチセッションによる集約、FSLogix プロファイルコンテナー、ホストプールの自動スケーリング、RemoteApp によるアプリ単位配信に対応する。コントロールプレーンは無償で、セッションホストのVM・ストレージ・帯域と、対象ユーザーのWindows ライセンスが費用となる。',
 N'https://learn.microsoft.com/ja-jp/azure/virtual-desktop/', N'host-pools', N'Desktop & App Hosting', N'1/Month', 10),

/* === layer 3 : データベース / ストレージ / 分析 === */
(N'sql-database', N'SQL Database', N'Azure SQL Database', N'database', N'Databases',
 N'マネージドな SQL Server 互換のリレーショナルデータベース PaaS。',
 N'DTU ベースと vCore ベースの購入モデルがあり、vCore ではプロビジョニング済みとサーバーレスを選択できる。Hyperscale では最大100TB まで拡張でき、ストレージとコンピューティングが分離される。自動バックアップ(最大35日のPITR)、長期保有バックアップ、自動チューニング、Always Encrypted、監査、脅威検出に対応する。',
 N'https://learn.microsoft.com/ja-jp/azure/azure-sql/database/', N'sql-database', N'1 vCore', N'1 Hour', 730),
(N'sql-managed-instance', N'SQL Managed Instance', N'Azure SQL Managed Instance', N'database', N'Databases',
 N'SQL Server との互換性を最大化したマネージドインスタンス。',
 N'SQL Agent、データベース間クエリ、CLR、リンクサーバー、Service Broker など、SQL Database では使えない機能に対応する。VNet 内に専用サブネットを持ち、閉域で稼働する。オンプレミスSQL Server のリフト&シフト移行で第一候補となる。Azure Hybrid Benefit によるライセンス持ち込みが可能。',
 N'https://learn.microsoft.com/ja-jp/azure/azure-sql/managed-instance/', N'sql-managed-instance', N'1 vCore', N'1 Hour', 730),
(N'azure-cosmos-db', N'Azure Cosmos DB', N'Azure Cosmos DB', N'database', N'Databases',
 N'グローバル分散に対応したマルチモデルの NoSQL データベース。',
 N'NoSQL(コア)、MongoDB、Cassandra、Gremlin、Table の各API を提供する。1桁ミリ秒の読み取り待ち時間、5段階の整合性レベル、マルチリージョン書き込み、変更フィードを備える。課金はプロビジョニング済みスループット(RU/s)、オートスケール、サーバーレスの3モデルから選択する。',
 N'https://learn.microsoft.com/ja-jp/azure/cosmos-db/', N'azure-cosmos-db', N'RUs', N'1/Hour', 2920),
(N'azure-database-for-mysql', N'Azure Database for MySQL', N'Azure Database for MySQL', N'database', N'Databases',
 N'マネージドな MySQL 互換データベース (フレキシブルサーバー)。',
 N'フレキシブルサーバーではゾーン冗長 HA、メンテナンス期間の指定、停止/再開によるコスト削減に対応する。バースト可能(B)・汎用(D)・メモリ最適化(E)の各コンピューティング階層があり、ストレージとIOPS を個別に指定する。読み取りレプリカとPoint-in-Time リストアを備える。',
 N'https://learn.microsoft.com/ja-jp/azure/mysql/', N'azure-database-mysql-server', N'B2s', N'1 Hour', 730),
(N'azure-database-for-postgresql', N'Azure Database for PostgreSQL', N'Azure Database for PostgreSQL', N'database', N'Databases',
 N'マネージドな PostgreSQL 互換データベース (フレキシブルサーバー)。',
 N'拡張機能(pgvector、PostGIS、TimescaleDB など)をサポートし、生成AI のベクトル検索基盤としても利用される。ゾーン冗長 HA、読み取りレプリカ、インテリジェントチューニング、Entra ID 認証に対応する。Azure Cosmos DB for PostgreSQL では Citus による水平分散も選択できる。',
 N'https://learn.microsoft.com/ja-jp/azure/postgresql/', N'azure-database-postgresql-server', N'B2s', N'1 Hour', 730),
(N'redis-cache', N'Redis Cache', N'Azure Cache for Redis', N'database', N'Databases',
 N'インメモリキャッシュによりデータベース負荷と応答時間を下げる Redis サービス。',
 N'Basic/Standard/Premium/Enterprise の各ティアがあり、Premium 以上でクラスタリング、永続化、VNet 注入、ゾーン冗長に対応する。セッション状態、出力キャッシュ、分散ロック、Pub/Sub、レート制限などに利用される。Enterprise ティアではRediSearch や RedisJSON のモジュールが使える。',
 N'https://learn.microsoft.com/ja-jp/azure/azure-cache-for-redis/', N'cache-redis', N'C0', N'1 Hour', 730),
(N'storage', N'Storage', N'Azure Storage', N'storage', N'Storage',
 N'BLOB / ファイル / キュー / テーブルを提供するオブジェクトストレージ基盤。',
 N'BLOB はホット/クール/コールド/アーカイブのアクセス層により保管コストを最適化でき、ライフサイクル管理ポリシーで自動階層化できる。冗長性は LRS / ZRS / GRS / GZRS から選択する。Data Lake Storage Gen2 の階層型名前空間を有効にすると分析ワークロード向けのファイルシステム互換操作が利用できる。',
 N'https://learn.microsoft.com/ja-jp/azure/storage/', N'storage-accounts', N'Hot LRS', N'1 GB/Month', 1000),
(N'azure-netapp-files', N'Azure NetApp Files', N'Azure NetApp Files', N'storage', N'Storage',
 N'NetApp ONTAP ベースのエンタープライズ向け共有ファイルストレージ。',
 N'NFSv3/NFSv4.1/SMB3 に対応し、Standard/Premium/Ultra のサービスレベルで容量あたりのスループットが決まる。スナップショット、クロスリージョンレプリケーション、バックアップを備え、SAP HANA、HPC、EDA、VDI のプロファイル配置などレイテンシ要件が厳しい用途に使われる。容量プール単位(最小1TiB)の課金となる。',
 N'https://learn.microsoft.com/ja-jp/azure/azure-netapp-files/', N'azure-netapp-files', N'Premium', N'1 GiB/Hour', 1000),
(N'backup', N'Backup', N'Azure Backup', N'storage', N'Storage',
 N'VM / SQL / ファイル共有などを Recovery Services コンテナーへ保護するバックアップ。',
 N'Azure VM、SQL Server in VM、SAP HANA、Azure Files、Blob、オンプレミスのMARS エージェントに対応する。保護インスタンス数とバックアップストレージ容量で課金される。論理削除(soft delete)と不変コンテナーによりランサムウェア対策としても機能する。',
 N'https://learn.microsoft.com/ja-jp/azure/backup/', N'recovery-services-vaults', N'Azure VM', N'1/Month', 1),
(N'azure-synapse-analytics', N'Azure Synapse Analytics', N'Azure Synapse Analytics', N'analytics', N'Analytics',
 N'DWH・Spark・パイプラインを統合した分析プラットフォーム。',
 N'専用SQLプール(旧SQL DW)、サーバーレスSQLプール、Apache Spark プール、Synapse パイプライン、Synapse Link を1つのワークスペースで扱う。専用プールはDWU 単位、サーバーレスはスキャンTB 単位で課金される。',
 N'https://learn.microsoft.com/ja-jp/azure/synapse-analytics/', N'azure-synapse-analytics', N'DW100c', N'1 Hour', 730),
(N'azure-databricks', N'Azure Databricks', N'Azure Databricks', N'analytics', N'Analytics',
 N'Apache Spark ベースのデータ分析・機械学習プラットフォーム。',
 N'Delta Lake によるACID トランザクション、Unity Catalog によるデータガバナンス、MLflow による実験管理を備える。課金はDatabricks ユニット(DBU)と、基盤となるVM・ストレージの合算となる。All-Purpose と Jobs でDBU 単価が異なる。',
 N'https://learn.microsoft.com/ja-jp/azure/databricks/', N'azure-databricks', NULL, N'1 Hour', 500),
(N'azure-data-factory-v2', N'Azure Data Factory v2', N'Azure Data Factory', N'analytics', N'Analytics',
 N'100 種類以上のコネクタを持つサーバーレスなデータ統合サービス。',
 N'コピーアクティビティ、マッピングデータフロー(Spark ベース)、ディスパッチされるパイプラインオーケストレーションを提供する。セルフホステッド統合ランタイムによりオンプレミスのデータソースにも接続できる。アクティビティ実行数、データ移動のDIU 時間、データフローのvCore 時間で課金される。',
 N'https://learn.microsoft.com/ja-jp/azure/data-factory/', N'data-factories', N'Cloud', N'1 Hour', 100),
(N'azure-data-explorer', N'Azure Data Explorer', N'Azure Data Explorer', N'analytics', N'Analytics',
 N'ログ・テレメトリの高速探索に特化した時系列分析データベース。',
 N'KQL(Kusto Query Language)により大量の半構造化データを対話的に分析する。取り込みは一括/ストリーミングに対応し、ホットキャッシュ期間を指定して検索性能とコストを調整する。Log Analytics と Sentinel の内部エンジンでもある。',
 N'https://learn.microsoft.com/ja-jp/azure/data-explorer/', N'azure-data-explorer-clusters', N'Standard', N'1 Hour', 730),
(N'azure-cognitive-search', N'Azure Cognitive Search', N'Azure AI Search', N'analytics', N'Web',
 N'全文検索とベクトル検索を提供するマネージド検索サービス。',
 N'インデクサーによるデータソース取り込み、AI エンリッチメント(OCR・エンティティ抽出)、セマンティックランカー、ベクトル検索とハイブリッド検索に対応する。生成AI の RAG(検索拡張生成)構成における検索基盤として広く使われる。検索ユニット(レプリカ×パーティション)の時間課金。',
 N'https://learn.microsoft.com/ja-jp/azure/search/', N'cognitive-search', N'Standard S1', N'1 Hour', 730),
(N'power-bi-embedded', N'Power BI Embedded', N'Power BI Embedded', N'analytics', N'Analytics',
 N'自社アプリに Power BI のレポートを埋め込むための容量サービス。',
 N'A1〜A6 の容量SKU を時間課金で確保し、アプリ側のユーザーにPower BI ライセンスを持たせずにレポートを配信する。停止/再開ができるため、営業時間のみ稼働させてコストを抑える運用が可能。',
 N'https://learn.microsoft.com/ja-jp/power-bi/developer/embedded/', N'power-bi-embedded', N'A1', N'1 Hour', 730),
(N'hdinsight', N'HDInsight', N'Azure HDInsight', N'analytics', N'Analytics',
 N'Hadoop / Spark / Kafka / HBase をマネージドで実行するクラスターサービス。',
 N'OSS のビッグデータフレームワークをそのまま利用でき、既存のHadoop 資産の移行に向く。クラスターを構成するVM の時間課金に、HDInsight のサーフチャージが加算される。',
 N'https://learn.microsoft.com/ja-jp/azure/hdinsight/', N'hd-insight-clusters', NULL, N'1 Hour', 730),

/* === layer 4 : 統合 / AI / IoT === */
(N'api-management', N'API Management', N'API Management', N'integration', N'Developer Tools',
 N'API の公開・認証・スロットリング・開発者ポータルを担う API ゲートウェイ。',
 N'ポリシー(XML)によるレート制限、JWT 検証、リクエスト/レスポンス変換、キャッシュ、バックエンド分岐を宣言的に定義する。Consumption/Developer/Basic/Standard/Premium と、v2 SKU がある。Premium ではマルチリージョン展開とVNet 注入に対応する。',
 N'https://learn.microsoft.com/ja-jp/azure/api-management/', N'api-management-services', N'Developer', N'1 Hour', 730),
(N'logic-apps', N'Logic Apps', N'Azure Logic Apps', N'integration', N'Integration',
 N'1,400 以上のコネクタをノーコードで繋ぐワークフロー自動化サービス。',
 N'従量課金(Consumption)とStandard の2種類があり、Standard ではシングルテナントで実行しVNet 統合が可能。B2B/EDI シナリオでは統合アカウントによりAS2・X12・EDIFACT を扱える。SaaS 間連携や基幹システムとの非同期連携に使われる。',
 N'https://learn.microsoft.com/ja-jp/azure/logic-apps/', N'logic-apps', N'Consumption', N'1', 100000),
(N'service-bus', N'Service Bus', N'Azure Service Bus', N'integration', N'Integration',
 N'キューとトピックによる信頼性の高いエンタープライズメッセージング。',
 N'FIFO、重複検出、デッドレターキュー、トランザクション、セッション、スケジュール配信に対応する。Basic/Standard/Premium があり、Premium では専有リソースによる予測可能な性能とJMS 2.0、VNet 統合が利用できる。システム間の疎結合化に用いる。',
 N'https://learn.microsoft.com/ja-jp/azure/service-bus-messaging/', N'azure-service-bus', N'Standard', N'1M', 10),
(N'event-grid', N'Event Grid', N'Azure Event Grid', N'integration', N'Internet of Things',
 N'Azure リソースのイベントを配信するサーバーレスなイベントルーティング。',
 N'Blob 作成、リソース変更、カスタムイベントなどをフィルタリングして複数のサブスクライバーへプッシュ配信する。配信保証とリトライ、デッドレターを備える。MQTT ブローカー機能によりIoT デバイスとのPub/Sub にも対応する。',
 N'https://learn.microsoft.com/ja-jp/azure/event-grid/', N'event-grid-topics', NULL, N'1M', 10),
(N'event-hubs', N'Event Hubs', N'Azure Event Hubs', N'integration', N'Internet of Things',
 N'毎秒数百万件のイベントを取り込むビッグデータストリーミング基盤。',
 N'パーティションによる並列処理、Capture によるBlob/Data Lake への自動保存、Kafka プロトコル互換エンドポイントを提供する。Basic/Standard/Premium/Dedicated があり、スループットユニット(TU)または処理ユニット(PU)で課金される。',
 N'https://learn.microsoft.com/ja-jp/azure/event-hubs/', N'event-hubs', N'Standard', N'1 Hour', 730),
(N'stream-analytics', N'Stream Analytics', N'Azure Stream Analytics', N'integration', N'Analytics',
 N'ストリーミングデータを SQL ライクなクエリでリアルタイム処理する。',
 N'Event Hubs や IoT Hub を入力に、ウィンドウ集計・結合・異常検知を行い、Power BI・SQL・Storage へ出力する。ストリーミングユニット(SU)の時間課金。設備の異常検知やリアルタイムダッシュボードに使われる。',
 N'https://learn.microsoft.com/ja-jp/azure/stream-analytics/', N'stream-analytics-jobs', N'Standard', N'1 Hour', 730),
(N'iot-hub', N'IoT Hub', N'Azure IoT Hub', N'iot', N'Internet of Things',
 N'デバイスとクラウド間の双方向通信を仲介する IoT ゲートウェイ。',
 N'デバイスID レジストリ、デバイスツイン、ダイレクトメソッド、ファイルアップロード、MQTT/AMQP/HTTPS に対応する。Free/B1-B3/S1-S3 のティアがあり、1日あたりのメッセージ数で選択する。Device Provisioning Service と組み合わせてゼロタッチ登録を実現する。',
 N'https://learn.microsoft.com/ja-jp/azure/iot-hub/', N'iot-hub', N'S1', N'1/Month', 1),
(N'digital-twins', N'Digital Twins', N'Azure Digital Twins', N'iot', N'Internet of Things',
 N'物理環境をグラフとしてモデル化するデジタルツインプラットフォーム。',
 N'DTDL でエンティティと関係を定義し、実世界のセンサー値を反映させる。建物・工場・都市インフラの可視化やシミュレーションに使われる。メッセージ数、操作数、クエリ単位で課金される。',
 N'https://learn.microsoft.com/ja-jp/azure/digital-twins/', N'digital-twins', N'Standard', N'1K', 10000),
(N'azure-maps', N'Azure Maps', N'Azure Maps', N'iot', N'Internet of Things',
 N'地図・ジオコーディング・ルート検索を提供する位置情報サービス。',
 N'レンダリング、検索、ルート、タイムゾーン、天候、ジオフェンシングの各API を持つ。配送計画、拠点検索、屋内マップなどに使われる。トランザクション数で課金される。',
 N'https://learn.microsoft.com/ja-jp/azure/azure-maps/', N'azure-maps-accounts', N'Standard', N'1K', 100),
(N'notification-hubs', N'Notification Hubs', N'Notification Hubs', N'iot', N'Internet of Things',
 N'iOS / Android / Windows へ横断的にプッシュ通知を配信する。',
 N'APNS・FCM・WNS の差異を吸収し、タグとテンプレートによるセグメント配信を行う。Free/Basic/Standard のティアがあり、プッシュ数とアクティブデバイス数で選択する。',
 N'https://learn.microsoft.com/ja-jp/azure/notification-hubs/', N'notification-hubs', N'Basic', N'1/Month', 1),
(N'signalr', N'SignalR', N'Azure SignalR Service', N'integration', N'Analytics',
 N'WebSocket による双方向リアルタイム通信をマネージドで提供する。',
 N'チャット、通知、ライブダッシュボード、協調編集などに使われる。Free/Standard/Premium があり、ユニット数(1ユニット=1,000同時接続)と送信メッセージ数で課金される。',
 N'https://learn.microsoft.com/ja-jp/azure/azure-signalr/', N'signalr', N'Standard', N'1/Day', 30),
(N'web-pubsub', N'Web PubSub', N'Azure Web PubSub', N'integration', N'Analytics',
 N'WebSocket ベースの Pub/Sub をプロトコル非依存で提供する。',
 N'SignalR のクライアントSDK に依存せず、素のWebSocket やMQTT で接続できる点が異なる。IoT ダッシュボードやクロスプラットフォームのリアルタイム配信に向く。',
 N'https://learn.microsoft.com/ja-jp/azure/azure-web-pubsub/', N'pubsub', N'Standard', N'1/Day', 30),
(N'foundry-models', N'Foundry Models', N'Azure AI Foundry Models (Azure OpenAI)', N'ai', N'AI + Machine Learning',
 N'GPT 系をはじめとする基盤モデルを API で利用する生成 AI サービス。',
 N'旧 Azure OpenAI Service を含む、Microsoft・OpenAI・各社の基盤モデルを統一エンドポイントで提供する。デプロイ方式は従量課金(Standard)、データゾーン、プロビジョニング済みスループット(PTU)から選択する。課金は入力/出力トークン単位。コンテンツフィルター、マネージドID、Private Endpoint に対応し、RAG 構成では Azure AI Search と組み合わせる。',
 N'https://learn.microsoft.com/ja-jp/azure/ai-foundry/', N'foundry-models', N'Standard', N'1K', 10000),
(N'foundry-tools', N'Foundry Tools', N'Azure AI Foundry Tools', N'ai', N'AI + Machine Learning',
 N'音声・言語・視覚・文書解析などの既製 AI 機能を API で提供する。',
 N'旧 Azure AI Services (Cognitive Services) に相当し、Speech、Language、Vision、Document Intelligence、Translator、Content Safety などを含む。学習済みモデルをそのまま呼び出せるため、機械学習の専門知識がなくても組み込める。',
 N'https://learn.microsoft.com/ja-jp/azure/ai-services/', N'cognitive-services', N'Standard', N'1K', 100),
(N'azure-machine-learning', N'Azure Machine Learning', N'Azure Machine Learning', N'ai', N'AI + Machine Learning',
 N'機械学習モデルの開発・学習・デプロイ・監視を行う MLOps 基盤。',
 N'ノートブック、自動ML、デザイナー、パイプライン、モデルレジストリ、マネージドオンラインエンドポイントを備える。課金はコンピューティング(VM)時間が中心で、ワークスペース自体は無償。責任あるAI ダッシュボードによる公平性・説明可能性の評価に対応する。',
 N'https://learn.microsoft.com/ja-jp/azure/machine-learning/', N'azure-machine-learning', N'Standard', N'1 Hour', 200),

/* === layer 5 : ID / セキュリティ === */
(N'microsoft-entra-id', N'Microsoft Entra ID', N'Microsoft Entra ID', N'identity', N'Security',
 N'Azure と Microsoft 365 の認証基盤となるクラウド ID サービス。',
 N'シングルサインオン、多要素認証、条件付きアクセス、ID 保護、特権ID 管理(PIM)、エンタイトルメント管理を提供する。Free / P1 / P2 / Governance のライセンス階層があり、条件付きアクセスはP1 以上が必要。マネージドID によりアプリケーションからのシークレットレスなAzure リソースアクセスを実現する。ライセンス課金のため小売価格API には掲載されない。',
 N'https://learn.microsoft.com/ja-jp/entra/fundamentals/', N'entra-managed-identities', N'P1', N'1 User/Month', 100),
(N'azure-active-directory-for-external-identities', N'Azure Active Directory for External Identities', N'Microsoft Entra External ID', N'identity', N'Security',
 N'顧客・取引先向けの外部 ID を管理する CIAM サービス。',
 N'B2B コラボレーションによるゲスト招待と、B2C/External ID テナントによる顧客向けサインアップ/サインインを提供する。ソーシャルID 連携、カスタムユーザーフロー、独自ブランディングに対応する。月間アクティブユーザー(MAU)課金で、一定数まで無償枠がある。',
 N'https://learn.microsoft.com/ja-jp/entra/external-id/', N'external-identities', NULL, N'1/Month', 10000),
(N'microsoft-entra-domain-services', N'Microsoft Entra Domain Services', N'Microsoft Entra Domain Services', N'identity', N'Security',
 N'ドメインコントローラーを立てずに AD DS 互換機能を提供するマネージド ドメイン。',
 N'Kerberos/NTLM 認証、LDAP、グループポリシー、ドメイン参加に対応し、レガシーアプリケーションのリフト&シフトを支援する。Entra ID からユーザーとグループが一方向同期される。Standard/Enterprise/Premium のSKU があり時間課金となる。',
 N'https://learn.microsoft.com/ja-jp/entra/identity/domain-services/', N'entra-domain-services', N'Standard', N'1/Hour', 730),
(N'key-vault', N'Key Vault', N'Azure Key Vault', N'security', N'Security',
 N'キー・シークレット・証明書を安全に保管し、アクセスを制御する。',
 N'Standard(ソフトウェア保護)とPremium(HSM 保護)があり、Managed HSM では専有のFIPS 140-2 Level 3 HSM プールが使える。マネージドID と組み合わせることでアプリケーションに接続文字列を埋め込まずに済む。証明書の自動更新、論理削除と消去保護、アクセスログの監査に対応する。操作数で課金される。',
 N'https://learn.microsoft.com/ja-jp/azure/key-vault/', N'key-vaults', N'Standard', N'10K', 100),
(N'microsoft-defender-for-cloud', N'Microsoft Defender for Cloud', N'Microsoft Defender for Cloud', N'security', N'Security',
 N'クラウドのセキュリティ態勢管理 (CSPM) とワークロード保護 (CWPP)。',
 N'セキュアスコアによる態勢評価、規制コンプライアンスダッシュボード、サーバー/ストレージ/SQL/コンテナー/Key Vault など各プランのワークロード保護を提供する。AWS・GCP のマルチクラウドにも対応する。無償のCSPM と、有償のDefender プラン(リソース単位課金)に分かれる。',
 N'https://learn.microsoft.com/ja-jp/azure/defender-for-cloud/', N'microsoft-defender-for-cloud', N'Standard', N'1/Month', 10),
(N'sentinel', N'Sentinel', N'Microsoft Sentinel', N'security', N'Management and Governance',
 N'クラウドネイティブな SIEM / SOAR。ログを集約し脅威を検知・対処する。',
 N'Log Analytics ワークスペース上に構築され、データコネクタで各種ログを取り込み、分析ルールでインシデントを生成する。プレイブック(Logic Apps)による自動対応、UEBA、脅威ハンティング、ウォッチリストを備える。取り込みGB 課金とコミットメントティアがある。',
 N'https://learn.microsoft.com/ja-jp/azure/sentinel/', N'azure-sentinel', N'Pay-as-you-go', N'1 GB', 100),
(N'microsoft-purview', N'Microsoft Purview', N'Microsoft Purview', N'security', N'Security',
 N'データの検出・分類・系統管理を行う統合データガバナンス。',
 N'データマップによる自動スキャンとメタデータ収集、データカタログによる検索、リネージ(系統)の可視化、機微情報の分類を提供する。Azure、オンプレミス、他クラウド、SaaS を横断してデータ資産を把握する。キャパシティユニット時間とスキャンvCore 時間で課金される。',
 N'https://learn.microsoft.com/ja-jp/purview/', N'microsoft-purview', NULL, N'1 Hour', 730),
(N'azure-cloud-hsm', N'Azure Cloud HSM', N'Azure Cloud HSM', N'security', N'Azure Security',
 N'FIPS 140-3 Level 3 認証の専有ハードウェアセキュリティモジュール。',
 N'暗号鍵を専有HSM クラスター内で生成・保管し、鍵をクラウド事業者にも開示しない運用を可能にする。PKCS#11、JCE、CNG/KSP のインターフェイスに対応する。金融や公共など鍵管理の要件が厳しい構成で採用される。',
 N'https://learn.microsoft.com/ja-jp/azure/cloud-hsm/', N'key-vaults', N'Standard_B1', N'1 Hour', 730),

/* === layer 6 : 管理 / ガバナンス / DevOps === */
(N'azure-monitor', N'Azure Monitor', N'Azure Monitor', N'management', N'Management and Governance',
 N'メトリック・ログ・アラートを統合する Azure の監視基盤。',
 N'プラットフォームメトリック、診断設定によるリソースログ、アラートルール、アクショングループ、自動スケール、ブックによる可視化を提供する。プラットフォームメトリックの保持は無償で、ログの取り込みと保持、アラートルール数、通知が課金対象となる。',
 N'https://learn.microsoft.com/ja-jp/azure/azure-monitor/', N'monitor', N'Alerts', N'1/Month', 10),
(N'log-analytics', N'Log Analytics', N'Log Analytics', N'management', N'Management and Governance',
 N'KQL でログを横断分析するワークスペース。監視データの保管先。',
 N'診断設定、エージェント、データコレクションルール(DCR)経由でログを集約する。取り込みGB 課金と、31日を超える保持の従量課金がある。コミットメントティア(100GB/日〜)により単価を下げられる。Sentinel、Application Insights、Container Insights の基盤でもある。',
 N'https://learn.microsoft.com/ja-jp/azure/azure-monitor/logs/log-analytics-overview', N'log-analytics-workspaces', N'Analytics Logs', N'1 GB', 100),
(N'application-insights', N'Application Insights', N'Application Insights', N'management', N'Management and Governance',
 N'アプリケーションの性能・例外・依存関係を追跡する APM。',
 N'分散トレース、アプリケーションマップ、ライブメトリック、可用性テスト、スナップショットデバッガーを提供する。SDK または自動インストルメンテーションで計測し、サンプリングにより取り込み量を制御する。Log Analytics ワークスペースベースのリソースとして取り込みGB 課金となる。',
 N'https://learn.microsoft.com/ja-jp/azure/azure-monitor/app/app-insights-overview', N'application-insights', N'Enterprise', N'1 GB', 50),
(N'automation', N'Automation', N'Azure Automation', N'management', N'Management and Governance',
 N'Runbook による運用自動化と構成管理、更新管理を提供する。',
 N'PowerShell / Python の Runbook をスケジュールまたはWebhook で実行する。Hybrid Runbook Worker によりオンプレミスのサーバーも操作できる。VM の起動/停止による夜間コスト削減、証明書更新、定型運用の自動化に使われる。ジョブ実行時間(分)で課金され、月500分の無償枠がある。',
 N'https://learn.microsoft.com/ja-jp/azure/automation/', N'automation-accounts', NULL, N'1 Minute', 500),
(N'azure-site-recovery', N'Azure Site Recovery', N'Azure Site Recovery', N'management', N'Management and Governance',
 N'VM を別リージョンへ継続レプリケーションする災害対策サービス。',
 N'Azure VM 間、オンプレミスHyper-V/VMware からAzure へのレプリケーションに対応する。復旧計画(Recovery Plan)により起動順序とスクリプトを定義し、テストフェールオーバーで本番に影響を与えずに訓練できる。保護インスタンス単位の月額課金と、レプリカのストレージ費用が発生する。',
 N'https://learn.microsoft.com/ja-jp/azure/site-recovery/', N'recovery-services-vaults', N'Azure', N'1/Month', 1),
(N'app-configuration', N'App Configuration', N'Azure App Configuration', N'devops', N'Developer Tools',
 N'アプリの構成値と機能フラグを一元管理するサービス。',
 N'キー/値のラベルによる環境別管理、スナップショットによる構成のバージョン固定、機能フラグによるフィーチャートグルを提供する。Key Vault 参照によりシークレットを分離できる。Free と Standard のティアがある。',
 N'https://learn.microsoft.com/ja-jp/azure/azure-app-configuration/', N'app-configuration', N'Standard', N'1/Day', 30),
(N'azure-grafana-service', N'Azure Grafana Service', N'Azure Managed Grafana', N'management', N'Developer Tools',
 N'Grafana のダッシュボードをマネージドで運用する可視化サービス。',
 N'Azure Monitor、Prometheus、Data Explorer など複数データソースを1つのダッシュボードに統合する。Entra ID 認証とRBAC、既存Grafana ダッシュボードのインポートに対応する。インスタンス時間とアクティブユーザー数で課金される。',
 N'https://learn.microsoft.com/ja-jp/azure/managed-grafana/', N'azure-workbooks', N'Standard', N'1/Hour', 730),
(N'azure-devops', N'Azure DevOps', N'Azure DevOps', N'devops', N'Developer Tools',
 N'Boards / Repos / Pipelines / Test Plans / Artifacts を束ねる開発基盤。',
 N'CI/CD パイプライン、Git リポジトリ、作業項目管理、パッケージフィードを提供する。Microsoft ホステッドエージェントの並列ジョブ、Basic ユーザーライセンス、Artifacts のストレージが課金対象となる。5ユーザーまでの無償枠がある。',
 N'https://learn.microsoft.com/ja-jp/azure/devops/', N'devops-starter', N'Basic', N'1/Month', 10),
(N'azure-chaos-studio', N'Azure Chaos Studio', N'Azure Chaos Studio', N'devops', N'Management and Governance',
 N'意図的に障害を注入して回復性を検証するカオスエンジニアリング。',
 N'VM のシャットダウン、ネットワーク遅延、CPU 負荷、AKS の Pod 障害などのフォールトを実験として定義し、システムの想定どおりの縮退と回復を確認する。実験の実行時間(エージェント分)で課金される。',
 N'https://learn.microsoft.com/ja-jp/azure/chaos-studio/', N'azure-chaos-studio', N'Essential', N'1', 1),
(N'azure-arc', N'Azure Arc', N'Azure Arc', N'hybrid', N'Management and Governance',
 N'オンプレミスや他クラウドのリソースを Azure の管理面に取り込む。',
 N'Arc 対応サーバー、Kubernetes、データサービス、SQL Server を Azure リソースとして登録し、Azure Policy、Defender for Cloud、Monitor、タグ、RBAC を一貫して適用する。サーバーの接続自体は無償で、適用するAzure サービス側が課金される。',
 N'https://learn.microsoft.com/ja-jp/azure/azure-arc/', N'azure-arc', NULL, N'1 Hour', 730),
(N'azure-database-migration-service', N'Azure Database Migration Service', N'Azure Database Migration Service', N'hybrid', N'Databases',
 N'オンプレミス DB を Azure へ移行するマネージド移行サービス。',
 N'SQL Server、MySQL、PostgreSQL、Oracle、MongoDB からの移行に対応し、オフライン移行とオンライン(最小ダウンタイム)移行を選択できる。Standard 価格レベルは無償で、Premium では継続的なオンライン移行が可能。Azure Migrate と併用して評価から移行までを実施する。',
 N'https://learn.microsoft.com/ja-jp/azure/dms/', N'azure-database-migration-services', N'1 vCore', N'1 Hour', 730);
GO

/* upsert into m_service (seed rows keep their curated Japanese text) */
MERGE dbo.m_service AS t
USING (
    SELECT s.*, c.category_id
    FROM #seed_service AS s
    INNER JOIN dbo.m_service_category AS c ON c.category_code = s.category_code
) AS src
ON t.service_code = src.service_code
WHEN MATCHED THEN UPDATE SET
    t.service_name    = src.service_name,
    t.display_name_ja = src.display_name_ja,
    t.category_id     = src.category_id,
    t.service_family  = src.service_family,
    t.summary         = src.summary,
    t.description     = src.description,
    t.doc_url         = src.doc_url,
    t.icon_key        = src.icon_key,
    t.default_sku     = src.default_sku,
    t.default_unit    = src.default_unit,
    t.default_monthly_units = src.default_monthly_units,
    t.is_seed         = 1,
    t.is_active       = 1,
    t.updated_at      = SYSDATETIME()
WHEN NOT MATCHED THEN INSERT
    (service_code, service_name, display_name_ja, category_id, service_family, summary, description,
     doc_url, icon_key, default_sku, default_unit, default_monthly_units, is_seed, is_active)
    VALUES
    (src.service_code, src.service_name, src.display_name_ja, src.category_id, src.service_family,
     src.summary, src.description, src.doc_url, src.icon_key, src.default_sku, src.default_unit,
     src.default_monthly_units, 1, 1);
GO

DROP TABLE #seed_service;
GO

DECLARE @cnt INT = (SELECT COUNT(*) FROM dbo.m_service);
PRINT N'seed completed : m_service = ' + CAST(@cnt AS NVARCHAR(10));
GO
