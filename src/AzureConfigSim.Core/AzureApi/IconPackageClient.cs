using System.Net;

namespace AzureConfigSim.Core.AzureApi;

/// <summary>公式アイコン ZIP の所在。</summary>
public sealed record IconPackageLocation(string VersionTag, int VersionNumber, string Url, long ContentLength)
{
    public override string ToString() => $"{VersionTag} ({ContentLength / 1024.0 / 1024.0:N2} MB)";
}

/// <summary>
/// 機能 (4)：Microsoft が公開している Azure アーキテクチャアイコンの ZIP を探して取得する。
/// 公開 URL は .../Azure_Public_Service_Icons_V{版数}.zip という形なので、
/// 版数を上下に探索して最新版を特定する。
/// </summary>
public sealed class IconPackageClient : IDisposable
{
    public const string DefaultUrlTemplate =
        "https://arch-center.azureedge.net/icons/Azure_Public_Service_Icons_V{0}.zip";

    /// <summary>探索の起点。実在が確認できている版数を初期値に置く。</summary>
    public const int DefaultHintVersion = 24;

    private readonly HttpClient _http;
    private readonly bool _ownsClient;

    public IconPackageClient(string? urlTemplate = null, HttpClient? http = null)
    {
        UrlTemplate = string.IsNullOrWhiteSpace(urlTemplate) ? DefaultUrlTemplate : urlTemplate!;
        _ownsClient = http is null;
        _http = http ?? new HttpClient { Timeout = TimeSpan.FromMinutes(5) };
    }

    public string UrlTemplate { get; }

    public string BuildUrl(int version) => string.Format(UrlTemplate, version);

    /// <summary>
    /// 最新版を探す。hint が存在すれば上へ、存在しなければ下へ辿る。
    /// 見つからなければ null を返す。
    /// </summary>
    public async Task<IconPackageLocation?> FindLatestAsync(
        int hintVersion = DefaultHintVersion,
        int maxVersion = 40,
        IProgress<UpdateProgress>? progress = null,
        CancellationToken ct = default)
    {
        if (hintVersion < 1) hintVersion = 1;
        if (maxVersion < hintVersion) maxVersion = hintVersion;

        var probed = 0;
        var hit = await ProbeAsync(hintVersion, ct).ConfigureAwait(false);
        progress?.Report(new UpdateProgress("版数探索", ++probed, 0, $"V{hintVersion} を確認"));

        if (hit is not null)
        {
            // 上へ辿って、存在する最大の版数を採る。
            var best = hit;
            for (var v = hintVersion + 1; v <= maxVersion; v++)
            {
                ct.ThrowIfCancellationRequested();
                var next = await ProbeAsync(v, ct).ConfigureAwait(false);
                progress?.Report(new UpdateProgress("版数探索", ++probed, 0, $"V{v} を確認"));
                if (next is null) break;
                best = next;
            }
            return best;
        }

        // hint が無い場合は下へ辿る。
        for (var v = hintVersion - 1; v >= 1; v--)
        {
            ct.ThrowIfCancellationRequested();
            var found = await ProbeAsync(v, ct).ConfigureAwait(false);
            progress?.Report(new UpdateProgress("版数探索", ++probed, 0, $"V{v} を確認"));
            if (found is not null) return found;
        }

        return null;
    }

    /// <summary>
    /// 1 版数の存在確認。CDN が HEAD を受け付けないことがあるため、
    /// 先頭 1 バイトだけを要求する Range 付き GET で確かめる。
    /// </summary>
    public async Task<IconPackageLocation?> ProbeAsync(int version, CancellationToken ct = default)
    {
        var url = BuildUrl(version);
        using var req = new HttpRequestMessage(HttpMethod.Get, url);
        req.Headers.Range = new System.Net.Http.Headers.RangeHeaderValue(0, 0);

        using var res = await _http.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, ct).ConfigureAwait(false);
        if (res.StatusCode is not (HttpStatusCode.OK or HttpStatusCode.PartialContent)) return null;

        var total = res.Content.Headers.ContentRange?.Length
                    ?? res.Content.Headers.ContentLength
                    ?? 0;
        return new IconPackageLocation($"V{version}", version, url, total);
    }

    /// <summary>ZIP をローカルに保存する。進捗はバイト数で通知する。</summary>
    public async Task<long> DownloadAsync(
        IconPackageLocation location,
        string destinationPath,
        IProgress<UpdateProgress>? progress = null,
        CancellationToken ct = default)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(destinationPath)!);

        using var res = await _http.GetAsync(location.Url, HttpCompletionOption.ResponseHeadersRead, ct)
                                   .ConfigureAwait(false);
        res.EnsureSuccessStatusCode();

        var total = res.Content.Headers.ContentLength ?? location.ContentLength;
        await using var src = await res.Content.ReadAsStreamAsync(ct).ConfigureAwait(false);
        await using var dst = File.Create(destinationPath);

        var buffer = new byte[81920];
        long written = 0;
        int read;
        var lastReport = 0L;

        while ((read = await src.ReadAsync(buffer, ct).ConfigureAwait(false)) > 0)
        {
            await dst.WriteAsync(buffer.AsMemory(0, read), ct).ConfigureAwait(false);
            written += read;

            if (written - lastReport >= 64 * 1024)
            {
                lastReport = written;
                progress?.Report(new UpdateProgress("ダウンロード", (int)(written / 1024), (int)(total / 1024),
                    $"{written / 1024.0 / 1024.0:N2} MB / {total / 1024.0 / 1024.0:N2} MB"));
            }
        }

        progress?.Report(new UpdateProgress("ダウンロード", (int)(written / 1024), (int)(total / 1024), "完了"));
        return written;
    }

    public void Dispose()
    {
        if (_ownsClient) _http.Dispose();
    }
}
