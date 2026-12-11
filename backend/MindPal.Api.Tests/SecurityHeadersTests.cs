using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Http;
using MindPal.Api.Services;

namespace MindPal.Api.Tests;

public class SecurityHeadersTests
{
    private static async Task<IHeaderDictionary> Run(Action<HttpContext>? inner = null)
    {
        var app = new ApplicationBuilder(new EmptyServices());
        app.UseSecurityHeaders();
        app.Run(ctx =>
        {
            inner?.Invoke(ctx);
            return ctx.Response.WriteAsync("ok");
        });
        var ctx = new DefaultHttpContext();
        ctx.Response.Body = new MemoryStream();
        await app.Build()(ctx);
        await ctx.Response.CompleteAsync();
        return ctx.Response.Headers;
    }

    private sealed class EmptyServices : IServiceProvider
    {
        public object? GetService(Type serviceType) => null;
    }

    [Fact]
    public async Task EveryReplyCarriesTheDefensiveHeaders()
    {
        var h = await Run();
        Assert.Equal("nosniff", h["X-Content-Type-Options"]);
        Assert.Equal("DENY", h["X-Frame-Options"]);
        Assert.Equal("no-referrer", h["Referrer-Policy"]);
        Assert.Contains("default-src 'none'", h["Content-Security-Policy"].ToString());
        Assert.Equal("no-store", h["Cache-Control"]);
    }

    [Fact]
    public async Task ACacheControlSetByTheEndpointIsKept()
    {
        var h = await Run(c => c.Response.Headers["Cache-Control"] = "public, max-age=60");
        Assert.Equal("public, max-age=60", h["Cache-Control"]);
    }
}
