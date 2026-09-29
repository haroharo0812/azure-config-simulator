using System.Net;
using System.Text.Json;

namespace AzureConfigSim.Core.AzureApi;

/// <summary>
/// Azure 小売価格 API (https://prices.azure.com/api/retail/prices) のクライアント。
/// 認証不要の公開 API で、1 ページ 1,000 件・NextPageLink で継続する。
/// </summary>
public sealed class RetailPriceClient : IDisposable
{
    public const string DefaultEndpoint = "https://prices.azure.com/api/retail/prices";
    public const string DefaultApiVersion = "2023-01-01-preview";

    private readonly HttpClient _http;
    private readonly bool _ownsClient;

    public RetailPriceClient(string? endpoint = null, string? apiVersion = null, HttpClient? http = null)
    {
        Endpoint = string.IsNullOrWhiteSpace(endpoint) ? DefaultEndpoint : endpoint!;
        ApiVersion = string.IsNullOrWhiteSpace(apiVersion) ? DefaultApiVersion : apiVersion!;
        _ownsClient = http is null;
        _http = http ?? new HttpClient { Timeout = TimeSpan.FromSeconds(120) };
    }

    public string Endpoint { get; }
    public string ApiVersion { get; }

    /// <summary>1 回だけ呼んで疎通を確認する。</summary>
    public async Task<bool> PingAsync(CancellationToken ct = default)
    {
        try
        {
            var url = $"{Endpoint}?api-version={Uri.EscapeDataString(ApiVersion)}&$top=1";
            using var res = await _http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, ct).ConfigureAwait(false);
            return res.StatusCode == HttpStatusCode.OK;
        }
        catch (Exception) when (!ct.IsCancellationRequested)
        {
            return false;
        }
    }

    public string BuildFirstPageUrl(RetailPriceQuery query)
    {
        var url = $"{Endpoint}?api-version={Uri.EscapeDataString(ApiVersion)}" +
                  $"&currencyCode={Uri.EscapeDataString(query.CurrencyCode)}";
        var filter = query.BuildFilter();
        if (!string.IsNullOrEmpty(filter))
            url += "&$filter=" + Uri.EscapeDataString(filter);
        return url;
    }

    /// <summary>ページ単位で列挙する。呼び出し側はページごとに進捗を出せる。</summary>
    public async IAsyncEnumerable<RetailPricePage> EnumeratePagesAsync(
        RetailPriceQuery query,
        [System.Runtime.CompilerServices.EnumeratorCancellation] CancellationToken ct = default)
    {
        var url = BuildFirstPageUrl(query);
        var pageNo = 0;

        while (!string.IsNullOrEmpty(url))
        {
            ct.ThrowIfCancellationRequested();

            var page = await GetPageAsync(url!, ct).ConfigureAwait(false);
            pageNo++;
            yield return page;

            if (query.MaxPages > 0 && pageNo >= query.MaxPages) yield break;
            url = page.NextPageLink;
        }
    }

    public async Task<RetailPricePage> GetPageAsync(string url, CancellationToken ct = default)
    {
        using var res = await _http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, ct).ConfigureAwait(false);
        if (!res.IsSuccessStatusCode)
        {
            var body = await res.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
            throw new HttpRequestException(
                $"小売価格 API がエラーを返しました ({(int)res.StatusCode} {res.ReasonPhrase}): {Trim(body)}");
        }

        await using var stream = await res.Content.ReadAsStreamAsync(ct).ConfigureAwait(false);
        var page = await JsonSerializer.DeserializeAsync<RetailPricePage>(stream, JsonOptions, ct).ConfigureAwait(false);
        return page ?? new RetailPricePage();
    }

    internal static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNameCaseInsensitive = true,
        NumberHandling = System.Text.Json.Serialization.JsonNumberHandling.AllowReadingFromString,
    };

    private static string Trim(string s) => s.Length <= 300 ? s : s[..300] + "...";

    public void Dispose()
    {
        if (_ownsClient) _http.Dispose();
    }
}
