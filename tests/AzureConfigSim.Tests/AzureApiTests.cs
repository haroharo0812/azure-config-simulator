using System.IO.Compression;
using System.Net;
using System.Text;
using System.Text.Json;
using AzureConfigSim.Core.AzureApi;
using AzureConfigSim.Core.Models;

namespace AzureConfigSim.Tests;

/// <summary>機能 (3)：小売価格 API のクエリ組み立てと応答の解釈。</summary>
public class RetailPriceClientTests
{
    [Fact]
    public void リージョン指定のフィルターが組み立てられる()
    {
        var query = new RetailPriceQuery { ArmRegionName = "japaneast" };
        Assert.Equal("armRegionName eq 'japaneast'", query.BuildFilter());
    }

    [Fact]
    public void グローバル課金は空文字のリージョンで問い合わせる()
    {
        var region = new AzureRegion { ArmRegionName = "global" };
        Assert.Equal(string.Empty, region.ApiRegionName);

        var query = new RetailPriceQuery { ArmRegionName = region.ApiRegionName };
        Assert.Equal("armRegionName eq ''", query.BuildFilter());
    }

    [Fact]
    public void リージョンとサービス名を同時に指定できる()
    {
        var query = new RetailPriceQuery { ArmRegionName = "japaneast", ServiceName = "Virtual Machines" };
        Assert.Equal("armRegionName eq 'japaneast' and serviceName eq 'Virtual Machines'", query.BuildFilter());
    }

    [Fact]
    public void シングルクォートはODataの規則でエスケープされる()
    {
        var query = new RetailPriceQuery { ServiceName = "It's a service" };
        Assert.Equal("serviceName eq 'It''s a service'", query.BuildFilter());
    }

    [Fact]
    public void 条件が無ければフィルターは空になった上でURLにも出ない()
    {
        using var client = new RetailPriceClient();
        var url = client.BuildFirstPageUrl(new RetailPriceQuery { CurrencyCode = "JPY" });

        Assert.DoesNotContain("$filter", url);
        Assert.Contains("currencyCode=JPY", url);
        Assert.Contains("api-version=", url);
    }

    [Fact]
    public async Task 応答のページが解釈できる()
    {
        const string json = """
            {"BillingCurrency":"JPY","Count":1,"NextPageLink":null,"Items":[
              {"currencyCode":"JPY","retailPrice":15.932,"unitPrice":15.932,"armRegionName":"japaneast",
               "meterId":"m1","meterName":"D2s v5","skuName":"D2s v5","serviceName":"Virtual Machines",
               "serviceFamily":"Compute","unitOfMeasure":"1 Hour","type":"Consumption",
               "isPrimaryMeterRegion":true,"effectiveStartDate":"2026-09-01T00:00:00Z"}]}
            """;

        using var http = new HttpClient(new StubHandler(json));
        using var client = new RetailPriceClient(http: http);

        var page = await client.GetPageAsync("https://example.invalid/prices");

        Assert.Single(page.Items);
        var item = page.Items[0];
        Assert.Equal("Virtual Machines", item.ServiceName);
        Assert.Equal(15.932m, item.RetailPrice);
        Assert.Equal("1 Hour", item.UnitOfMeasure);
        Assert.True(item.IsPrimaryMeterRegion);
        Assert.Null(page.NextPageLink);
    }

    [Fact]
    public async Task ページが続く間は列挙が続く()
    {
        var page1 = JsonSerializer.Serialize(new
        {
            Items = new[] { new { serviceName = "A" } },
            NextPageLink = "https://example.invalid/page2",
        });
        var page2 = JsonSerializer.Serialize(new { Items = new[] { new { serviceName = "B" } }, NextPageLink = (string?)null });

        using var http = new HttpClient(new SequenceHandler(page1, page2));
        using var client = new RetailPriceClient(http: http);

        var names = new List<string?>();
        await foreach (var page in client.EnumeratePagesAsync(new RetailPriceQuery()))
            names.AddRange(page.Items.Select(i => i.ServiceName));

        Assert.Equal(new[] { "A", "B" }, names);
    }

    [Fact]
    public async Task ページ数の上限で列挙を打ち切れる()
    {
        var body = JsonSerializer.Serialize(new
        {
            Items = new[] { new { serviceName = "A" } },
            NextPageLink = "https://example.invalid/next",
        });

        using var http = new HttpClient(new StubHandler(body));
        using var client = new RetailPriceClient(http: http);

        var pages = 0;
        await foreach (var _ in client.EnumeratePagesAsync(new RetailPriceQuery { MaxPages = 3 })) pages++;

        Assert.Equal(3, pages);
    }

    [Fact]
    public async Task エラー応答は内容つきの例外になる()
    {
        using var http = new HttpClient(new StubHandler("Bad request detail", HttpStatusCode.BadRequest));
        using var client = new RetailPriceClient(http: http);

        var ex = await Assert.ThrowsAsync<HttpRequestException>(
            () => client.GetPageAsync("https://example.invalid/prices"));

        Assert.Contains("400", ex.Message);
        Assert.Contains("Bad request detail", ex.Message);
    }

    private sealed class StubHandler(string body, HttpStatusCode status = HttpStatusCode.OK) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct) =>
            Task.FromResult(new HttpResponseMessage(status)
            {
                Content = new StringContent(body, Encoding.UTF8, "application/json"),
            });
    }

    private sealed class SequenceHandler(params string[] bodies) : HttpMessageHandler
    {
        private int _index;

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
        {
            var body = _index < bodies.Length ? bodies[_index++] : """{"Items":[]}""";
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(body, Encoding.UTF8, "application/json"),
            });
        }
    }
}

/// <summary>機能 (3)：取り込み時のサービス名解決と重複除外。</summary>
public class ServiceCatalogUpdaterTests
{
    [Theory]
    [InlineData("Virtual Machines", "virtual-machines")]
    [InlineData("Azure Database for PostgreSQL", "azure-database-for-postgresql")]
    [InlineData("SQL Database", "sql-database")]
    [InlineData("Foundry Models", "foundry-models")]
    [InlineData("  Azure  App   Service  ", "azure-app-service")]
    [InlineData("A/B Testing", "a-b-testing")]
    public void サービス名からコードが作られる(string name, string expected) =>
        Assert.Equal(expected, ServiceCatalogUpdater.MakeCode(name));

    [Fact]
    public void 記号だけの名前でも空にならない() =>
        Assert.False(string.IsNullOrEmpty(ServiceCatalogUpdater.MakeCode("---")));

    [Fact]
    public void コードは150文字以内に収まる()
    {
        var code = ServiceCatalogUpdater.MakeCode(new string('a', 400));
        Assert.True(code.Length <= 150);
    }

    [Theory]
    [InlineData("Compute", "compute")]
    [InlineData("Networking", "network")]
    [InlineData("Databases", "database")]
    [InlineData("AI + Machine Learning", "ai")]
    [InlineData("Management and Governance", "management")]
    public void 提供カテゴリからアプリ内分類が決まる(string family, string expected) =>
        Assert.Equal(expected, ServiceCatalogUpdater.ResolveCategoryCode(family));

    [Fact]
    public void 未知の提供カテゴリはその他に落ちる()
    {
        Assert.Equal(ServiceCatalogUpdater.FallbackCategoryCode, ServiceCatalogUpdater.ResolveCategoryCode("Unknown Family"));
        Assert.Equal(ServiceCatalogUpdater.FallbackCategoryCode, ServiceCatalogUpdater.ResolveCategoryCode(null));
    }
}

/// <summary>機能 (4)：アイコンパッケージの解析。</summary>
public class IconPackageTests
{
    [Theory]
    [InlineData("Azure_Public_Service_Icons/Icons/app services/10035-icon-service-App-Services.svg",
                "app services", "10035", "app-services", "App Services")]
    [InlineData("Azure_Public_Service_Icons/Icons/compute/10021-icon-service-Virtual-Machine.svg",
                "compute", "10021", "virtual-machine", "Virtual Machine")]
    [InlineData("Azure_Public_Service_Icons/Icons/ai + machine learning/03438-icon-service-Azure-OpenAI.svg",
                "ai + machine learning", "03438", "azure-openai", "Azure OpenAI")]
    [InlineData("Azure_Public_Service_Icons/Icons/analytics/00030-icon-service-Machine-Learning-Studio-(Classic)-Web-Services.svg",
                "analytics", "00030", "machine-learning-studio-classic-web-services",
                "Machine Learning Studio (Classic) Web Services")]
    public void ファイル名から分類と番号とキーを取り出せる(
        string path, string folder, string number, string key, string title)
    {
        var parsed = IconPackageInstaller.ParseEntry(path);

        Assert.Equal(folder, parsed.Folder);
        Assert.Equal(number, parsed.Number);
        Assert.Equal(key, parsed.Key);
        Assert.Equal(title, parsed.Title);
    }

    [Theory]
    [InlineData("App-Services", "app-services")]
    [InlineData("Azure Cosmos DB", "azure-cosmos-db")]
    [InlineData("SQL_Database", "sql-database")]
    [InlineData("Front-Door-and-CDN-Profiles", "front-door-and-cdn-profiles")]
    public void 照合キーの正規化(string name, string expected) =>
        Assert.Equal(expected, IconPackageInstaller.NormalizeKey(name));

    [Fact]
    public void シードのicon_keyとアイコン名の正規化規則は一致する()
    {
        // m_service.icon_key はアイコンのファイル名を正規化したものを手で入れている。
        var parsed = IconPackageInstaller.ParseEntry(
            "Azure_Public_Service_Icons/Icons/web/10035-icon-service-App-Services.svg");
        Assert.Equal(IconPackageInstaller.NormalizeKey("App-Services"), parsed.Key);
    }

    [Theory]
    [InlineData("a/b/c.svg", "a\\b\\c.svg")]
    [InlineData("../../evil.svg", "evil.svg")]
    [InlineData("a/../../b.svg", "a\\b.svg")]
    [InlineData("/abs/path.svg", "abs\\path.svg")]
    public void 展開先の外へ出るパスは取り除かれる(string entry, string expected) =>
        Assert.Equal(expected, IconPackageInstaller.SanitizeRelativePath(entry));

    [Fact]
    public void URLテンプレートから版数つきのURLが作られる()
    {
        using var client = new IconPackageClient();
        Assert.Equal(
            "https://arch-center.azureedge.net/icons/Azure_Public_Service_Icons_V24.zip",
            client.BuildUrl(24));
    }

    [Fact]
    public void ZIPを展開してアイコンを読み取れる()
    {
        var zipPath = Path.Combine(Path.GetTempPath(), $"acs-icons-{Guid.NewGuid():N}.zip");
        try
        {
            using (var zip = ZipFile.Open(zipPath, ZipArchiveMode.Create))
            {
                AddEntry(zip, "Azure_Public_Service_Icons/Icons/compute/10021-icon-service-Virtual-Machine.svg");
                AddEntry(zip, "Azure_Public_Service_Icons/Icons/web/10035-icon-service-App-Services.svg");
                AddEntry(zip, "Azure_Public_Service_Icons/Icons/readme.txt");   // SVG 以外は対象外
            }

            using var archive = ZipFile.OpenRead(zipPath);
            var svgEntries = archive.Entries
                .Where(e => e.FullName.EndsWith(".svg", StringComparison.OrdinalIgnoreCase))
                .Select(e => IconPackageInstaller.ParseEntry(e.FullName))
                .ToList();

            Assert.Equal(2, svgEntries.Count);
            Assert.Contains(svgEntries, x => x.Key == "virtual-machine");
            Assert.Contains(svgEntries, x => x.Key == "app-services");
        }
        finally
        {
            if (File.Exists(zipPath)) File.Delete(zipPath);
        }
    }

    private static void AddEntry(ZipArchive zip, string name)
    {
        var entry = zip.CreateEntry(name);
        using var s = new StreamWriter(entry.Open(), new UTF8Encoding(false));
        s.Write("""<svg xmlns="http://www.w3.org/2000/svg" width="18" height="18"><circle/></svg>""");
    }
}

/// <summary>更新結果の文言。</summary>
public class UpdateResultTests
{
    [Fact]
    public void 件数と所要時間が要約に入る()
    {
        var result = new UpdateResult
        {
            FetchedItems = 20695,
            Pages = 21,
            Added = 51,
            Updated = 2,
            Skipped = 65,
            Elapsed = TimeSpan.FromSeconds(11.14),
        };

        var message = result.BuildMessage();

        Assert.Contains("20,695", message);
        Assert.Contains("21 ページ", message);
        Assert.Contains("追加 51", message);
        Assert.Contains("11.1 秒", message);
    }

    [Fact]
    public void 補足があれば改行して続ける()
    {
        var result = new UpdateResult();
        result.Notes.Add("補足1");
        result.Notes.Add("補足2");

        var lines = result.BuildMessage().Split(Environment.NewLine);

        Assert.Equal(3, lines.Length);
        Assert.Equal("補足1", lines[1]);
        Assert.Equal("補足2", lines[2]);
    }

    [Theory]
    [InlineData(0, 0, 0)]
    [InlineData(50, 100, 50)]
    [InlineData(150, 100, 100)]
    public void 進捗の割合は0から100に収まる(int current, int total, int expected) =>
        Assert.Equal(expected, new UpdateProgress("取得", current, total).Percent);
}
