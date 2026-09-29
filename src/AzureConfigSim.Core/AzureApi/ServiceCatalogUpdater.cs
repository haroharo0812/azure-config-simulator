using System.Data;
using System.Diagnostics;
using System.Text;
using AzureConfigSim.Core.Data;
using AzureConfigSim.Core.Models;
using Microsoft.Data.SqlClient;

namespace AzureConfigSim.Core.AzureApi;

/// <summary>
/// 機能 (3)：小売価格 API から最新のサービスと価格を取り込み、マスターを更新する。
/// 既存のシード行は日本語の機能概要を保持したまま、分類・提供元情報と価格だけを更新する。
/// </summary>
public sealed class ServiceCatalogUpdater
{
    private readonly SqlConnectionFactory _factory;
    private readonly UpdateLogRepository _logs;

    public ServiceCatalogUpdater(SqlConnectionFactory factory, UpdateLogRepository logs)
    {
        _factory = factory;
        _logs = logs;
    }

    /// <summary>serviceFamily からアプリ内カテゴリへの対応。未知の族は other に落とす。</summary>
    public static readonly IReadOnlyDictionary<string, string> FamilyToCategory =
        new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)
        {
            ["Compute"] = "compute",
            ["Containers"] = "container",
            ["Web"] = "web",
            ["Networking"] = "network",
            ["Storage"] = "storage",
            ["Databases"] = "database",
            ["Analytics"] = "analytics",
            ["Data"] = "analytics",
            ["AI + Machine Learning"] = "ai",
            ["Internet of Things"] = "iot",
            ["Integration"] = "integration",
            ["Developer Tools"] = "devops",
            ["Security"] = "security",
            ["Azure Security"] = "security",
            ["Management and Governance"] = "management",
            ["Azure Communication Services"] = "integration",
            ["Microsoft 365 Copilot"] = "ai",
            ["Windows Virtual Desktop"] = "compute",
            ["Windows 365"] = "compute",
            ["Mixed Reality"] = "ai",
            ["Gaming"] = "web",
            ["Blockchain"] = "other",
            ["Quantum Computing"] = "other",
            ["Microsoft Syntex"] = "ai",
            ["Other"] = "other",
        };

    public const string FallbackCategoryCode = "other";

    /// <summary>
    /// 指定リージョン・通貨の価格をすべて取得して取り込む。
    ///
    /// Front Door・CDN・DNS のようにリージョンを持たないサービスは、小売価格 API 上で
    /// armRegionName が空文字になっており、リージョン指定の問い合わせには出てこない。
    /// これらは構成図のどの構成でも使われるため、選択リージョンに加えて
    /// グローバル課金分もあわせて取り込む。
    /// </summary>
    public async Task<UpdateResult> UpdateAsync(
        AzureRegion region,
        string currencyCode,
        RetailPriceClient client,
        IProgress<UpdateProgress>? progress = null,
        int maxPages = 0,
        CancellationToken ct = default,
        string? baseCurrencyCode = null)
    {
        var sw = Stopwatch.StartNew();
        var result = new UpdateResult();
        var logId = _logs.Start(UpdateTypes.Price);

        try
        {
            using var cn = await _factory.CreateOpenAsync(ct).ConfigureAwait(false);
            var master = new MasterRepository(_factory);

            var regionTargets = new List<(string Label, string ApiRegion, int RegionId)>
            {
                (region.RegionLabel, region.ApiRegionName,
                 master.EnsureRegion(cn, null, region.ArmRegionName, region.RegionLabel)),
            };

            if (!string.IsNullOrEmpty(region.ApiRegionName))
            {
                // 地域を持たないサービスは API 上で 2 通りの表し方があり、両方を取りに行く必要がある。
                //   空文字 : Front Door / CDN / DNS
                //   Global : Load Balancer / NAT Gateway / Traffic Manager / Azure Arc / Azure DevOps
                var globalId = master.EnsureRegion(cn, null, AzureRegion.GlobalRegionName, "グローバル (地域非依存)");
                regionTargets.Add(("グローバル (地域非依存)", string.Empty, globalId));
                regionTargets.Add(("グローバル (Global 表記)", "Global", globalId));
            }

            // Azure の定価は USD 建てで、円は換算値にあたる。
            // 画面で両方を併記できるよう、表示通貨と基準通貨の両方を取り込む。
            var currencies = new List<string> { currencyCode };
            var baseCurrency = string.IsNullOrWhiteSpace(baseCurrencyCode) ? Currencies.Base : baseCurrencyCode!;
            if (!currencies.Contains(baseCurrency, StringComparer.OrdinalIgnoreCase))
                currencies.Add(baseCurrency);

            var targets = (from c in currencies
                           from t in regionTargets
                           select (Label: $"{t.Label} / {c}", t.ApiRegion, t.RegionId, Currency: c)).ToList();

            // ------ 1) 取得 ------
            var fetched = new List<(int RegionId, string Currency, List<RetailPriceItem> Items)>();
            foreach (var (label, apiRegion, regionId, currency) in targets)
            {
                var query = new RetailPriceQuery
                {
                    CurrencyCode = currency,
                    ArmRegionName = apiRegion,
                    MaxPages = maxPages,
                };

                var items = new List<RetailPriceItem>(capacity: 4096);
                await foreach (var page in client.EnumeratePagesAsync(query, ct).ConfigureAwait(false))
                {
                    result.Pages++;
                    items.AddRange(page.Items);
                    progress?.Report(new UpdateProgress(
                        "取得", result.Pages, 0, $"{label} — {result.Pages} ページ目 / 累計 {items.Count + result.FetchedItems:N0} 件"));
                    if (page.Items.Count == 0) break;
                }

                result.FetchedItems += items.Count;
                fetched.Add((regionId, currency, items));

                if (items.Count == 0)
                    result.Notes.Add($"{label} には該当する価格がありませんでした。");
            }

            if (result.FetchedItems == 0)
            {
                result.Notes.Add($"通貨 [{currencyCode}] で取得できた価格がありません。通貨コードを確認してください。");
                result.Status = UpdateStatuses.Partial;
                Finish(logId, result, sw);
                return result;
            }

            // ------ 2) サービスマスターの追記 ------
            progress?.Report(new UpdateProgress("サービス突合", 0, 2, "サービス一覧を突き合わせています"));

            var catalog = LoadServiceIndex(cn);
            var categories = LoadCategoryIndex(cn);

            var families = fetched
                .SelectMany(f => f.Items)
                .Where(i => !string.IsNullOrWhiteSpace(i.ServiceName))
                .GroupBy(i => i.ServiceName!, StringComparer.OrdinalIgnoreCase)
                .ToDictionary(
                    g => g.Key,
                    g => g.Select(x => x.ServiceFamily).FirstOrDefault(f => !string.IsNullOrWhiteSpace(f)),
                    StringComparer.OrdinalIgnoreCase);

            foreach (var (serviceName, family) in families)
            {
                ct.ThrowIfCancellationRequested();

                if (catalog.TryGetValue(serviceName, out var existing))
                {
                    if (!string.Equals(existing.ServiceFamily, family, StringComparison.OrdinalIgnoreCase))
                    {
                        UpdateFamily(cn, existing.ServiceId, family);
                        result.Updated++;
                    }
                    else
                    {
                        result.Skipped++;
                    }
                    continue;
                }

                var categoryCode = ResolveCategoryCode(family);
                if (!categories.TryGetValue(categoryCode, out var categoryId))
                    categoryId = categories[FallbackCategoryCode];

                var code = MakeUniqueCode(serviceName, catalog);
                var newId = InsertDiscoveredService(cn, code, serviceName, categoryId, family);
                catalog[serviceName] = new ServiceIndexEntry(newId, code, family);
                result.Added++;
            }

            // ------ 3) 価格の取り込み ------
            progress?.Report(new UpdateProgress("価格登録", 1, 2, $"{result.FetchedItems:N0} 件を登録しています"));

            var totalMerged = 0;
            var totalRows = 0;
            var totalUnmatched = 0;

            // グローバルは 2 通りの表記から取っているので、
            // 同じリージョン・同じ通貨ごとにまとめてから重複を落とす。
            foreach (var group in fetched.GroupBy(f => (f.RegionId, f.Currency)))
            {
                var items = group.SelectMany(g => g.Items).ToList();
                if (items.Count == 0) continue;

                var priceRows = BuildPriceRows(items, catalog, group.Key.RegionId, group.Key.Currency, out var unmatched);
                totalMerged += MergePrices(cn, priceRows, group.Key.RegionId, group.Key.Currency, ct);
                totalRows += priceRows.Rows.Count;
                totalUnmatched += unmatched;
            }

            if (currencies.Count > 1)
                result.Notes.Add($"通貨 {string.Join(" / ", currencies)} を取り込みました。");

            if (totalUnmatched > 0)
                result.Notes.Add($"サービス名が解決できなかった価格行を {totalUnmatched:N0} 件除外しました。");
            result.Notes.Add($"価格を {totalMerged:N0} 件登録・更新しました（重複除外後 {totalRows:N0} 行）。");

            progress?.Report(new UpdateProgress("完了", 2, 2, null));
            result.Status = UpdateStatuses.Success;
            Finish(logId, result, sw);
            return result;
        }
        catch (OperationCanceledException)
        {
            result.Status = UpdateStatuses.Canceled;
            result.Notes.Add("利用者の操作により中断しました。");
            Finish(logId, result, sw);
            throw;
        }
        catch (Exception ex)
        {
            result.Status = UpdateStatuses.Failed;
            result.Notes.Add(ex.Message);
            Finish(logId, result, sw);
            throw;
        }
    }

    private void Finish(long logId, UpdateResult result, Stopwatch sw)
    {
        result.Elapsed = sw.Elapsed;
        _logs.Finish(logId, result.Status, result.Added, result.Updated, result.Skipped, result.BuildMessage());
    }

    public static string ResolveCategoryCode(string? family) =>
        family is not null && FamilyToCategory.TryGetValue(family, out var code) ? code : FallbackCategoryCode;

    /// <summary>サービス名から service_code 用のスラグを作る。</summary>
    public static string MakeCode(string serviceName)
    {
        var sb = new StringBuilder(serviceName.Length);
        var lastDash = false;
        foreach (var ch in serviceName.Trim().ToLowerInvariant())
        {
            if (char.IsLetterOrDigit(ch) && ch < 128)
            {
                sb.Append(ch);
                lastDash = false;
            }
            else if (!lastDash && sb.Length > 0)
            {
                sb.Append('-');
                lastDash = true;
            }
        }
        var s = sb.ToString().Trim('-');
        if (s.Length == 0) s = "service";
        return s.Length <= 150 ? s : s[..150].Trim('-');
    }

    private static string MakeUniqueCode(string serviceName, IReadOnlyDictionary<string, ServiceIndexEntry> catalog)
    {
        var used = new HashSet<string>(catalog.Values.Select(v => v.ServiceCode), StringComparer.OrdinalIgnoreCase);
        var baseCode = MakeCode(serviceName);
        if (!used.Contains(baseCode)) return baseCode;

        for (var i = 2; i < 1000; i++)
        {
            var candidate = $"{baseCode}-{i}";
            if (!used.Contains(candidate)) return candidate;
        }
        return $"{baseCode}-{Guid.NewGuid():N}"[..150];
    }

    internal sealed record ServiceIndexEntry(int ServiceId, string ServiceCode, string? ServiceFamily);

    /// <summary>
    /// service_name をキーにした索引。シードでは同じ service_name を持つ行が複数あり得るため
    /// (例: Virtual Machines と Virtual Machine Scale Sets)、スラグが一致する行、
    /// それが無ければ service_id が最小の行を代表として採用する。
    /// </summary>
    private static Dictionary<string, ServiceIndexEntry> LoadServiceIndex(SqlConnection cn)
    {
        const string sql = """
            SET NOCOUNT ON;
            SELECT service_id, service_code, service_name, service_family FROM dbo.m_service;
            """;
        var all = new List<(int Id, string Code, string Name, string? Family)>();
        using (var cmd = new SqlCommand(sql, cn))
        using (var r = cmd.ExecuteReader())
        {
            while (r.Read())
                all.Add((r.GetInt32(0), r.GetString(1), r.GetString(2), r.IsDBNull(3) ? null : r.GetString(3)));
        }

        var index = new Dictionary<string, ServiceIndexEntry>(StringComparer.OrdinalIgnoreCase);
        foreach (var group in all.GroupBy(x => x.Name, StringComparer.OrdinalIgnoreCase))
        {
            var slug = MakeCode(group.Key);
            var chosen = group.FirstOrDefault(x => string.Equals(x.Code, slug, StringComparison.OrdinalIgnoreCase));
            if (chosen == default) chosen = group.OrderBy(x => x.Id).First();
            index[group.Key] = new ServiceIndexEntry(chosen.Id, chosen.Code, chosen.Family);
        }
        return index;
    }

    private static Dictionary<string, int> LoadCategoryIndex(SqlConnection cn)
    {
        const string sql = "SET NOCOUNT ON; SELECT category_code, category_id FROM dbo.m_service_category;";
        var map = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        using var cmd = new SqlCommand(sql, cn);
        using var r = cmd.ExecuteReader();
        while (r.Read()) map[r.GetString(0)] = r.GetInt32(1);
        return map;
    }

    private static void UpdateFamily(SqlConnection cn, int serviceId, string? family)
    {
        const string sql = """
            SET NOCOUNT ON;
            UPDATE dbo.m_service SET service_family = @f, updated_at = SYSDATETIME() WHERE service_id = @id;
            """;
        using var cmd = new SqlCommand(sql, cn);
        cmd.Parameters.AddWithValue("@id", serviceId);
        cmd.Parameters.AddWithValue("@f", (object?)family ?? DBNull.Value);
        cmd.ExecuteNonQuery();
    }

    private static int InsertDiscoveredService(SqlConnection cn, string code, string serviceName, int categoryId, string? family)
    {
        const string sql = """
            SET NOCOUNT ON;
            INSERT INTO dbo.m_service
                (service_code, service_name, display_name_ja, category_id, service_family, summary,
                 description, doc_url, icon_key, default_sku, default_unit, default_monthly_units, is_seed, is_active)
            VALUES (@code, @name, NULL, @cat, @family, NULL, NULL,
                    N'https://learn.microsoft.com/ja-jp/azure/', NULL, NULL, NULL, 1, 0, 1);
            SELECT CAST(SCOPE_IDENTITY() AS INT);
            """;
        using var cmd = new SqlCommand(sql, cn);
        cmd.Parameters.AddWithValue("@code", code);
        cmd.Parameters.AddWithValue("@name", serviceName);
        cmd.Parameters.AddWithValue("@cat", categoryId);
        cmd.Parameters.AddWithValue("@family", (object?)family ?? DBNull.Value);
        return Convert.ToInt32(cmd.ExecuteScalar());
    }

    /// <summary>重複判定でキー要素を区切る制御文字。</summary>
    private const char KeySeparator = (char)1;

    /// <summary>
    /// API の行を一時テーブル用の DataTable に変換する。
    /// uq_t_service_price と同じキーで重複を落としておかないと MERGE が失敗する。
    /// </summary>
    internal static PriceRowSet BuildPriceRows(
        IEnumerable<RetailPriceItem> items,
        IReadOnlyDictionary<string, ServiceIndexEntry> catalog,
        int regionId,
        string currencyCode,
        out int unmatched)
    {
        var set = new PriceRowSet();
        var seen = new HashSet<string>(StringComparer.Ordinal);
        var skipped = 0;

        foreach (var i in items)
        {
            if (string.IsNullOrWhiteSpace(i.ServiceName) ||
                !catalog.TryGetValue(i.ServiceName!, out var svc))
            {
                skipped++;
                continue;
            }

            var meterId = i.MeterId ?? string.Empty;
            var sku = i.SkuName ?? string.Empty;
            var type = string.IsNullOrWhiteSpace(i.Type) ? "Consumption" : i.Type!;
            var term = i.ReservationTerm ?? string.Empty;
            var currency = string.IsNullOrWhiteSpace(i.CurrencyCode) ? currencyCode : i.CurrencyCode!;

            var key = string.Join(KeySeparator, svc.ServiceId, regionId, meterId, sku, type, term, currency);
            if (!seen.Add(key)) continue;

            set.Rows.Add(new object?[]
            {
                svc.ServiceId, regionId, meterId, i.MeterName, sku, i.ProductName, i.ArmSkuName,
                type, term, i.UnitOfMeasure, i.RetailPrice, i.UnitPrice, currency,
                i.TierMinimumUnits, i.IsPrimaryMeterRegion,
                (object?)i.EffectiveStartDate ?? DBNull.Value, "retail-api",
            });
        }

        unmatched = skipped;
        return set;
    }

    /// <summary>一時テーブルへ一括投入し MERGE で反映する。戻り値は影響行数。</summary>
    private static int MergePrices(SqlConnection cn, PriceRowSet rows, int regionId, string currencyCode, CancellationToken ct)
    {
        if (rows.Rows.Count == 0) return 0;

        const string createTmp = """
            SET NOCOUNT ON;
            CREATE TABLE #price_stage
            (
                service_id INT NOT NULL, region_id INT NOT NULL, meter_id NVARCHAR(60) NOT NULL,
                meter_name NVARCHAR(200) NULL, sku_name NVARCHAR(200) NOT NULL, product_name NVARCHAR(300) NULL,
                arm_sku_name NVARCHAR(200) NULL, price_type NVARCHAR(40) NOT NULL, reservation_term NVARCHAR(40) NOT NULL,
                unit_of_measure NVARCHAR(60) NULL, retail_price DECIMAL(19,6) NOT NULL, unit_price DECIMAL(19,6) NOT NULL,
                currency_code NCHAR(3) NOT NULL, tier_minimum_units DECIMAL(19,6) NOT NULL,
                is_primary_region BIT NOT NULL, effective_start DATETIME2(0) NULL, source NVARCHAR(30) NOT NULL
            );
            """;

        using (var cmd = new SqlCommand(createTmp, cn)) cmd.ExecuteNonQuery();

        var table = rows.ToDataTable();
        using (var bulk = new SqlBulkCopy(cn) { DestinationTableName = "#price_stage", BulkCopyTimeout = 600 })
        {
            foreach (DataColumn c in table.Columns) bulk.ColumnMappings.Add(c.ColumnName, c.ColumnName);
            bulk.WriteToServer(table);
        }

        ct.ThrowIfCancellationRequested();

        const string mergeSql = """
            SET NOCOUNT ON;
            MERGE dbo.t_service_price AS t
            USING #price_stage AS s
            ON  t.service_id = s.service_id
            AND t.region_id = s.region_id
            AND t.meter_id = s.meter_id
            AND t.sku_name = s.sku_name
            AND t.price_type = s.price_type
            AND t.reservation_term = s.reservation_term
            AND t.currency_code = s.currency_code
            WHEN MATCHED THEN UPDATE SET
                t.meter_name = s.meter_name, t.product_name = s.product_name, t.arm_sku_name = s.arm_sku_name,
                t.unit_of_measure = s.unit_of_measure, t.retail_price = s.retail_price, t.unit_price = s.unit_price,
                t.tier_minimum_units = s.tier_minimum_units, t.is_primary_region = s.is_primary_region,
                t.effective_start = s.effective_start, t.source = s.source, t.fetched_at = SYSDATETIME()
            WHEN NOT MATCHED BY TARGET THEN INSERT
                (service_id, region_id, meter_id, meter_name, sku_name, product_name, arm_sku_name, price_type,
                 reservation_term, unit_of_measure, retail_price, unit_price, currency_code, tier_minimum_units,
                 is_primary_region, effective_start, source)
                VALUES
                (s.service_id, s.region_id, s.meter_id, s.meter_name, s.sku_name, s.product_name, s.arm_sku_name,
                 s.price_type, s.reservation_term, s.unit_of_measure, s.retail_price, s.unit_price, s.currency_code,
                 s.tier_minimum_units, s.is_primary_region, s.effective_start, s.source);
            SELECT @@ROWCOUNT;
            """;

        int affected;
        using (var cmd = new SqlCommand(mergeSql, cn) { CommandTimeout = 600 })
            affected = Convert.ToInt32(cmd.ExecuteScalar());

        using (var cmd = new SqlCommand("SET NOCOUNT ON; DROP TABLE #price_stage;", cn)) cmd.ExecuteNonQuery();

        return affected;
    }

    /// <summary>一時テーブルへ流し込む行の入れ物。</summary>
    internal sealed class PriceRowSet
    {
        public List<object?[]> Rows { get; } = new();

        public DataTable ToDataTable()
        {
            var t = new DataTable();
            t.Columns.Add("service_id", typeof(int));
            t.Columns.Add("region_id", typeof(int));
            t.Columns.Add("meter_id", typeof(string));
            t.Columns.Add("meter_name", typeof(string));
            t.Columns.Add("sku_name", typeof(string));
            t.Columns.Add("product_name", typeof(string));
            t.Columns.Add("arm_sku_name", typeof(string));
            t.Columns.Add("price_type", typeof(string));
            t.Columns.Add("reservation_term", typeof(string));
            t.Columns.Add("unit_of_measure", typeof(string));
            t.Columns.Add("retail_price", typeof(decimal));
            t.Columns.Add("unit_price", typeof(decimal));
            t.Columns.Add("currency_code", typeof(string));
            t.Columns.Add("tier_minimum_units", typeof(decimal));
            t.Columns.Add("is_primary_region", typeof(bool));
            t.Columns.Add("effective_start", typeof(DateTime));
            t.Columns.Add("source", typeof(string));

            foreach (var row in Rows) t.Rows.Add(row);
            return t;
        }
    }
}
