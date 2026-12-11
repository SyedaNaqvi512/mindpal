namespace MindPal.Api.Services;

/// <summary>
/// Adds the standard defensive response headers to every reply (OWASP A05,
/// security misconfiguration). The API only returns JSON, so the content
/// security policy forbids everything. The headers are set before the request
/// continues, so an endpoint that needs something different (for example its
/// own Cache-Control) simply sets it again.
/// </summary>
public static class SecurityHeaders
{
    public static IApplicationBuilder UseSecurityHeaders(this IApplicationBuilder app) =>
        app.Use(async (ctx, next) =>
        {
            var h = ctx.Response.Headers;
            h["X-Content-Type-Options"] = "nosniff";
            h["X-Frame-Options"] = "DENY";
            h["Referrer-Policy"] = "no-referrer";
            h["Content-Security-Policy"] = "default-src 'none'; frame-ancestors 'none'";
            h["Permissions-Policy"] = "camera=(), microphone=(), geolocation=()";
            h["Cross-Origin-Resource-Policy"] = "same-origin";
            // Account data must never be stored by a shared cache or proxy.
            h["Cache-Control"] = "no-store";
            await next();
        });
}
