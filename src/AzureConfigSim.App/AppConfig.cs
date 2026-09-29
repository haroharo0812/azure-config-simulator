using System.Text.Json;

namespace AzureConfigSim.App;

/// <summary>appsettings.json の内容。実行ファイルと同じ場所に置く。</summary>
public sealed class AppConfig
{
    public string ConnectionString { get; set; } =
        @"Server=.\SQLEXPRESS;Database=AzureConfigSimDb;Integrated Security=true;TrustServerCertificate=true;";

    /// <summary>ZIP・アイコン・エクスポートの置き場。空なら LocalApplicationData 配下を使う。</summary>
    public string WorkRoot { get; set; } = string.Empty;

    public string DefaultRegion { get; set; } = "japaneast";
    public string DefaultCurrency { get; set; } = "JPY";

    public const string FileName = "appsettings.json";

    public static string ConfigPath => Path.Combine(AppContext.BaseDirectory, FileName);

    public static AppConfig Load()
    {
        var path = ConfigPath;
        if (!File.Exists(path)) return new AppConfig();

        try
        {
            var json = File.ReadAllText(path);
            return JsonSerializer.Deserialize<AppConfig>(json, Options) ?? new AppConfig();
        }
        catch (Exception ex)
        {
            throw new InvalidOperationException(
                $"設定ファイルを読み込めませんでした。{Environment.NewLine}{path}{Environment.NewLine}{ex.Message}", ex);
        }
    }

    public void Save()
    {
        var json = JsonSerializer.Serialize(this, new JsonSerializerOptions(Options) { WriteIndented = true });
        File.WriteAllText(ConfigPath, json);
    }

    /// <summary>WorkRoot が空のときの既定の置き場。</summary>
    public string ResolveWorkRoot() =>
        string.IsNullOrWhiteSpace(WorkRoot)
            ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "AzureConfigSim")
            : WorkRoot;

    private static readonly JsonSerializerOptions Options = new()
    {
        PropertyNameCaseInsensitive = true,
        ReadCommentHandling = JsonCommentHandling.Skip,
        AllowTrailingCommas = true,
    };
}
