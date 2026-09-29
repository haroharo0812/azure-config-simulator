using AzureConfigSim.Core.AzureApi;
using AzureConfigSim.Core.Data;
using AzureConfigSim.Core.Models;
using AzureConfigSim.Core.Rendering;

namespace AzureConfigSim.Core;

/// <summary>
/// 画面から使う一式をまとめた入口。接続文字列 1 つで各リポジトリと更新処理を組み立てる。
/// </summary>
public sealed class SimulatorServices
{
    public SimulatorServices(string connectionString, string? workRoot = null)
    {
        Factory = new SqlConnectionFactory(connectionString);
        Master = new MasterRepository(Factory);
        Services = new ServiceRepository(Factory);
        Icons = new IconRepository(Factory);
        Architectures = new ArchitectureRepository(Factory);
        Logs = new UpdateLogRepository(Factory);
        IconSource = new DbIconSource(Icons);
        WorkRoot = workRoot ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "AzureConfigSim");
    }

    public SqlConnectionFactory Factory { get; }
    public MasterRepository Master { get; }
    public ServiceRepository Services { get; }
    public IconRepository Icons { get; }
    public ArchitectureRepository Architectures { get; }
    public UpdateLogRepository Logs { get; }
    public DbIconSource IconSource { get; }

    /// <summary>ZIP とアイコンの展開先。</summary>
    public string WorkRoot { get; }

    public string ExportRoot => Path.Combine(WorkRoot, "exports");

    private IReadOnlyDictionary<string, string?>? _settings;

    public IReadOnlyDictionary<string, string?> Settings => _settings ??= Master.GetSettings();

    public void ReloadSettings() => _settings = Master.GetSettings();

    public string GetSetting(string key, string fallback) =>
        Settings.TryGetValue(key, out var v) && !string.IsNullOrWhiteSpace(v) ? v! : fallback;

    public int GetIntSetting(string key, int fallback) =>
        int.TryParse(GetSetting(key, fallback.ToString()), out var v) ? v : fallback;

    public string DefaultCurrency => GetSetting("DefaultCurrency", "JPY");
    public string DefaultRegionName => GetSetting("DefaultRegion", "japaneast");
    public int HoursPerMonth => GetIntSetting("HoursPerMonth", 730);

    public RetailPriceClient CreatePriceClient() => new(
        GetSetting("RetailPricesApiUrl", RetailPriceClient.DefaultEndpoint),
        GetSetting("RetailPricesApiVersion", RetailPriceClient.DefaultApiVersion));

    public IconPackageClient CreateIconClient() => new(
        GetSetting("IconPackageBaseUrl", IconPackageClient.DefaultUrlTemplate));

    public ServiceCatalogUpdater CreateCatalogUpdater() => new(Factory, Logs);

    public IconPackageInstaller CreateIconInstaller() => new(Icons, Services, Logs);

    /// <summary>アイコン版数の探索起点。取り込み済みの版があればそれを使う。</summary>
    public int GetIconVersionHint()
    {
        var current = Icons.GetCurrentPackage();
        if (current is not null &&
            int.TryParse(current.VersionTag.TrimStart('V', 'v'), out var v) && v > 0)
            return v;
        return IconPackageClient.DefaultHintVersion;
    }

    public AzureRegion? FindRegion(string armRegionName) =>
        Master.GetRegions().FirstOrDefault(r =>
            string.Equals(r.ArmRegionName, armRegionName, StringComparison.OrdinalIgnoreCase));

    public AzureRegion DefaultRegion =>
        FindRegion(DefaultRegionName) ?? Master.GetRegions().First();
}
