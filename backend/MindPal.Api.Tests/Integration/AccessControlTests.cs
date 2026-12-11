using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;

namespace MindPal.Api.Tests.Integration;

[Collection("api")]
public class AccessControlTests(ApiFixture fx) : IClassFixture<ApiFixture>
{
    [DbFact]
    public async Task EveryProtectedRouteRefusesRequestsWithoutAToken()
    {
        var http = fx.Anonymous();
        var routes = new (HttpMethod Method, string Path)[]
        {
            (HttpMethod.Get, "/me"), (HttpMethod.Patch, "/me"), (HttpMethod.Post, "/me/password"),
            (HttpMethod.Post, "/me/delete"), (HttpMethod.Get, "/me/consents"),
            (HttpMethod.Get, "/backup/info"), (HttpMethod.Get, "/backup"),
            (HttpMethod.Put, "/backup"), (HttpMethod.Delete, "/backup"),
            (HttpMethod.Post, "/reflect"), (HttpMethod.Post, "/reflect/followup"),
            (HttpMethod.Post, "/telemetry/exercise"), (HttpMethod.Get, "/admin/overview"),
            (HttpMethod.Get, "/admin/users")
        };

        foreach (var (method, path) in routes)
        {
            var r = await http.SendAsync(new HttpRequestMessage(method, path));
            Assert.True(r.StatusCode == HttpStatusCode.Unauthorized, $"{method} {path} gave {(int)r.StatusCode}");
        }
    }

    [DbFact]
    public async Task ForgedAndExpiredTokensAreRefused()
    {
        var user = await fx.AddUser("forge@example.com");

        string Make(string key, DateTime expires) => new JsonWebTokenHandler().CreateToken(
            new SecurityTokenDescriptor
            {
                Issuer = "MindPal.Api",
                Audience = "MindPal.App",
                Subject = new System.Security.Claims.ClaimsIdentity(
                    [new System.Security.Claims.Claim("sub", user.Id.ToString())]),
                NotBefore = expires.AddHours(-1),
                Expires = expires,
                SigningCredentials = new SigningCredentials(
                    new SymmetricSecurityKey(Encoding.UTF8.GetBytes(key)), SecurityAlgorithms.HmacSha256)
            });

        var tokens = new[]
        {
            Make("another-key-another-key-another-key-123", DateTime.UtcNow.AddMinutes(10)), // wrong key
            Make(ApiFixture.JwtKey, DateTime.UtcNow.AddMinutes(-10)),                         // expired
            "not.a.token",
            fx.TokenFor(user) + "x"                                                           // tampered
        };

        foreach (var t in tokens)
        {
            var c = fx.Anonymous();
            c.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", t);
            Assert.Equal(HttpStatusCode.Unauthorized, (await c.GetAsync("/me")).StatusCode);
        }
    }

    [DbFact]
    public async Task ASuspendedAccountsExistingTokenStopsWorking()
    {
        var user = await fx.AddUser("later-suspended@example.com", status: "suspended");
        var r = await fx.ClientFor(user).GetAsync("/me");
        Assert.Equal(HttpStatusCode.Unauthorized, r.StatusCode);
    }

    [DbFact]
    public async Task OnlyAdminsReachTheAdminRoutes()
    {
        var normal = await fx.AddUser("normal@example.com");
        var admin = await fx.AddUser("admin@example.com", role: "admin");

        Assert.Equal(HttpStatusCode.Forbidden, (await fx.ClientFor(normal).GetAsync("/admin/overview")).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await fx.ClientFor(admin).GetAsync("/admin/overview")).StatusCode);
    }

    [DbFact]
    public async Task EveryReplyCarriesTheSecurityHeaders()
    {
        var r = await fx.Anonymous().GetAsync("/health");
        Assert.Equal(HttpStatusCode.OK, r.StatusCode);
        Assert.Equal("nosniff", r.Headers.GetValues("X-Content-Type-Options").Single());
        Assert.Equal("DENY", r.Headers.GetValues("X-Frame-Options").Single());
    }

    [DbFact]
    public async Task ErrorRepliesNeverShowAStackTrace()
    {
        var r = await fx.Anonymous().GetAsync("/no/such/route");
        var body = await r.Content.ReadAsStringAsync();
        Assert.DoesNotContain("   at ", body);
        Assert.DoesNotContain("Exception", body);
    }
}

[Collection("api")]
public class BackupApiTests(ApiFixture fx) : IClassFixture<ApiFixture>
{
    private static ByteArrayContent Body(int size, byte fill = 7)
    {
        var bytes = new byte[size];
        Array.Fill(bytes, fill);
        return new ByteArrayContent(bytes);
    }

    private static async Task<HttpResponseMessage> Put(HttpClient c, int expected, byte[] data)
    {
        var req = new HttpRequestMessage(HttpMethod.Put, "/backup") { Content = new ByteArrayContent(data) };
        req.Headers.Add("X-Backup-Expected-Revision", expected.ToString());
        req.Headers.Add("X-Backup-Schema-Version", "1");
        return await c.SendAsync(req);
    }

    private static async Task<JsonElement> Json(HttpResponseMessage r) =>
        JsonDocument.Parse(await r.Content.ReadAsStringAsync()).RootElement.Clone();

    [DbFact]
    public async Task OneAccountNeverSeesAnotherAccountsBackup()
    {
        var a = fx.ClientFor(await fx.AddUser("a@example.com"));
        var b = fx.ClientFor(await fx.AddUser("b@example.com"));

        var data = RandomNumberGenerator.GetBytes(200);
        Assert.Equal(HttpStatusCode.OK, (await Put(a, 0, data)).StatusCode);

        // Account B has nothing, cannot download, and deleting does not touch A.
        Assert.False((await Json(await b.GetAsync("/backup/info"))).GetProperty("exists").GetBoolean());
        Assert.Equal(HttpStatusCode.NotFound, (await b.GetAsync("/backup")).StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await b.DeleteAsync("/backup")).StatusCode);

        var back = await a.GetAsync("/backup");
        Assert.Equal(HttpStatusCode.OK, back.StatusCode);
        Assert.Equal(data, await back.Content.ReadAsByteArrayAsync());
    }

    [DbFact]
    public async Task AStaleRevisionIsRefusedAndTheRightOneIsAccepted()
    {
        var c = fx.ClientFor(await fx.AddUser("rev@example.com"));
        var data = RandomNumberGenerator.GetBytes(120);

        Assert.Equal(HttpStatusCode.OK, (await Put(c, 0, data)).StatusCode);

        var stale = await Put(c, 0, data);
        Assert.Equal(HttpStatusCode.Conflict, stale.StatusCode);
        var body = await Json(stale);
        Assert.Equal("backup_conflict", body.GetProperty("code").GetString());
        Assert.Equal(1, body.GetProperty("currentRevision").GetInt32());

        var next = await Put(c, 1, data);
        Assert.Equal(HttpStatusCode.OK, next.StatusCode);
        Assert.Equal(2, (await Json(next)).GetProperty("revision").GetInt32());
    }

    [DbFact]
    public async Task TooLargeTooSmallAndMissingHeadersAreRefused()
    {
        var c = fx.ClientFor(await fx.AddUser("limits@example.com"));

        var huge = await Put(c, 0, new byte[9 * 1024 * 1024]);
        Assert.Equal(HttpStatusCode.RequestEntityTooLarge, huge.StatusCode);

        var tiny = await Put(c, 0, new byte[10]);
        Assert.Equal(HttpStatusCode.BadRequest, tiny.StatusCode);

        var noHeaders = await c.PutAsync("/backup", Body(200));
        Assert.Equal(HttpStatusCode.BadRequest, noHeaders.StatusCode);

        // Nothing was stored by the refused uploads.
        Assert.False((await Json(await c.GetAsync("/backup/info"))).GetProperty("exists").GetBoolean());
    }

    [DbFact]
    public async Task DeleteRemovesTheBackup()
    {
        var c = fx.ClientFor(await fx.AddUser("del@example.com"));
        Assert.Equal(HttpStatusCode.OK, (await Put(c, 0, RandomNumberGenerator.GetBytes(100))).StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await c.DeleteAsync("/backup")).StatusCode);
        Assert.False((await Json(await c.GetAsync("/backup/info"))).GetProperty("exists").GetBoolean());
    }
}
