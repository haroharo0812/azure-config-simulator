namespace AzureConfigSim.Core;
public static class SmokeProbe
{
    public static int Render()
    {
        const string svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"18\" height=\"18\" viewBox=\"0 0 18 18\"><defs><linearGradient id=\"g\" x1=\"0\" y1=\"0\" x2=\"0\" y2=\"1\"><stop offset=\"0\" stop-color=\"#5ea0ef\"/><stop offset=\"1\" stop-color=\"#0078d4\"/></linearGradient></defs><circle cx=\"9\" cy=\"9\" r=\"8\" fill=\"url(#g)\"/></svg>";
        var doc = Svg.SvgDocument.FromSvg<Svg.SvgDocument>(svg);
        using var bmp = doc.Draw(64, 64);
        return bmp.Width * 1000 + bmp.Height;
    }
}
