using System.Text.Json.Serialization;

namespace AzureConfigSim.Core.AzureApi;

/// <summary>Azure 小売価格 API の 1 ページ分の応答。</summary>
public sealed class RetailPricePage
{
    [JsonPropertyName("BillingCurrency")]
    public string? BillingCurrency { get; set; }

    [JsonPropertyName("Items")]
    public List<RetailPriceItem> Items { get; set; } = new();

    [JsonPropertyName("NextPageLink")]
    public string? NextPageLink { get; set; }

    [JsonPropertyName("Count")]
    public int Count { get; set; }
}

/// <summary>小売価格 API の 1 メーター行。</summary>
public sealed class RetailPriceItem
{
    [JsonPropertyName("currencyCode")] public string? CurrencyCode { get; set; }
    [JsonPropertyName("tierMinimumUnits")] public decimal TierMinimumUnits { get; set; }
    [JsonPropertyName("retailPrice")] public decimal RetailPrice { get; set; }
    [JsonPropertyName("unitPrice")] public decimal UnitPrice { get; set; }
    [JsonPropertyName("armRegionName")] public string? ArmRegionName { get; set; }
    [JsonPropertyName("location")] public string? Location { get; set; }
    [JsonPropertyName("effectiveStartDate")] public DateTime? EffectiveStartDate { get; set; }
    [JsonPropertyName("meterId")] public string? MeterId { get; set; }
    [JsonPropertyName("meterName")] public string? MeterName { get; set; }
    [JsonPropertyName("productId")] public string? ProductId { get; set; }
    [JsonPropertyName("skuId")] public string? SkuId { get; set; }
    [JsonPropertyName("productName")] public string? ProductName { get; set; }
    [JsonPropertyName("skuName")] public string? SkuName { get; set; }
    [JsonPropertyName("serviceName")] public string? ServiceName { get; set; }
    [JsonPropertyName("serviceId")] public string? ServiceId { get; set; }
    [JsonPropertyName("serviceFamily")] public string? ServiceFamily { get; set; }
    [JsonPropertyName("unitOfMeasure")] public string? UnitOfMeasure { get; set; }
    [JsonPropertyName("type")] public string? Type { get; set; }
    [JsonPropertyName("isPrimaryMeterRegion")] public bool IsPrimaryMeterRegion { get; set; }
    [JsonPropertyName("armSkuName")] public string? ArmSkuName { get; set; }
    [JsonPropertyName("reservationTerm")] public string? ReservationTerm { get; set; }
}

/// <summary>小売価格 API への問い合わせ条件。</summary>
public sealed class RetailPriceQuery
{
    public string CurrencyCode { get; init; } = "JPY";

    /// <summary>armRegionName。グローバル課金のサービスを取るときは空文字を指定する。</summary>
    public string? ArmRegionName { get; init; }

    /// <summary>serviceName の完全一致。null なら全サービス。</summary>
    public string? ServiceName { get; init; }

    /// <summary>取得するページ数の上限。0 以下なら無制限。</summary>
    public int MaxPages { get; init; }

    public string BuildFilter()
    {
        var parts = new List<string>();
        if (ArmRegionName is not null)
            parts.Add($"armRegionName eq '{Escape(ArmRegionName)}'");
        if (!string.IsNullOrWhiteSpace(ServiceName))
            parts.Add($"serviceName eq '{Escape(ServiceName)}'");
        return string.Join(" and ", parts);
    }

    /// <summary>OData のリテラル内シングルクォートは 2 個重ねてエスケープする。</summary>
    private static string Escape(string s) => s.Replace("'", "''");
}

/// <summary>更新処理の進捗通知。</summary>
public sealed record UpdateProgress(string Phase, int Current, int Total, string? Detail = null)
{
    public int Percent => Total <= 0 ? 0 : (int)Math.Clamp(Current * 100L / Total, 0, 100);
}

/// <summary>更新処理の結果。</summary>
public sealed class UpdateResult
{
    public string Status { get; set; } = Models.UpdateStatuses.Success;
    public int Added { get; set; }
    public int Updated { get; set; }
    public int Skipped { get; set; }
    public int FetchedItems { get; set; }
    public int Pages { get; set; }
    public TimeSpan Elapsed { get; set; }
    public List<string> Notes { get; } = new();

    public string BuildMessage()
    {
        var head = $"取得 {FetchedItems:N0} 件 / {Pages} ページ、追加 {Added:N0}、更新 {Updated:N0}、スキップ {Skipped:N0}、所要 {Elapsed.TotalSeconds:N1} 秒";
        return Notes.Count == 0 ? head : head + Environment.NewLine + string.Join(Environment.NewLine, Notes);
    }
}
