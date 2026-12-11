using System.Net;
using System.Net.Http.Json;
using System.Text.Json;

namespace MindPal.Api.Tests.Integration;

[Collection("api")]
public class AuthApiTests(ApiFixture fx) : IClassFixture<ApiFixture>
{
    private static async Task<JsonElement> Json(HttpResponseMessage r) =>
        JsonDocument.Parse(await r.Content.ReadAsStringAsync()).RootElement.Clone();

    private static async Task<string?> Code(HttpResponseMessage r) =>
        (await Json(r)).TryGetProperty("code", out var c) ? c.GetString() : null;

    [DbFact]
    public async Task RegisterVerifyLoginRefreshAndReuseDetection()
    {
        var http = fx.Anonymous();
        const string email = "flow@example.com";

        var reg = await http.PostAsJsonAsync("/auth/register",
            new { displayName = "Flow", email, password = ApiFixture.Password });
        Assert.Equal(HttpStatusCode.Created, reg.StatusCode);
        var code = fx.Factory.Email.VerificationCodes[email];

        // Not verified yet: login is refused.
        var early = await http.PostAsJsonAsync("/auth/login", new { email, password = ApiFixture.Password });
        Assert.Equal(HttpStatusCode.Forbidden, early.StatusCode);
        Assert.Equal("email_not_verified", await Code(early));

        // A wrong code is refused, the right one is accepted.
        var wrong = await http.PostAsJsonAsync("/auth/verify-email",
            new { email, code = code == "000000" ? "111111" : "000000" });
        Assert.Equal(HttpStatusCode.BadRequest, wrong.StatusCode);
        var ok = await http.PostAsJsonAsync("/auth/verify-email", new { email, code });
        Assert.True(ok.IsSuccessStatusCode);

        var login = await http.PostAsJsonAsync("/auth/login", new { email, password = ApiFixture.Password });
        Assert.Equal(HttpStatusCode.OK, login.StatusCode);
        var first = await Json(login);
        var refresh1 = first.GetProperty("refreshToken").GetString();
        Assert.False(string.IsNullOrEmpty(first.GetProperty("accessToken").GetString()));

        // The access token works.
        var authed = fx.Anonymous();
        authed.DefaultRequestHeaders.Authorization =
            new("Bearer", first.GetProperty("accessToken").GetString());
        Assert.Equal(HttpStatusCode.OK, (await authed.GetAsync("/me")).StatusCode);

        // Refresh rotates the token.
        var rot = await http.PostAsJsonAsync("/auth/refresh", new { refreshToken = refresh1 });
        Assert.Equal(HttpStatusCode.OK, rot.StatusCode);
        var refresh2 = (await Json(rot)).GetProperty("refreshToken").GetString();
        Assert.NotEqual(refresh1, refresh2);

        // Using the old token again is refused and revokes the new one too.
        var reuse = await http.PostAsJsonAsync("/auth/refresh", new { refreshToken = refresh1 });
        Assert.Equal(HttpStatusCode.Unauthorized, reuse.StatusCode);
        var afterReuse = await http.PostAsJsonAsync("/auth/refresh", new { refreshToken = refresh2 });
        Assert.Equal(HttpStatusCode.Unauthorized, afterReuse.StatusCode);
    }

    [DbFact]
    public async Task RegisterRejectsBadInputWithFieldErrors()
    {
        var r = await fx.Anonymous().PostAsJsonAsync("/auth/register",
            new { displayName = "", email = "not-an-email", password = "short" });
        Assert.Equal(HttpStatusCode.BadRequest, r.StatusCode);
        var body = await Json(r);
        Assert.Equal("validation_failed", body.GetProperty("code").GetString());
        var errors = body.GetProperty("errors");
        Assert.True(errors.TryGetProperty("displayName", out _));
        Assert.True(errors.TryGetProperty("email", out _));
        Assert.True(errors.TryGetProperty("password", out _));
    }

    [DbFact]
    public async Task RegisteringTheSameEmailTwiceIsRefused()
    {
        await fx.AddUser("taken@example.com");
        var r = await fx.Anonymous().PostAsJsonAsync("/auth/register",
            new { displayName = "Again", email = "TAKEN@example.com", password = ApiFixture.Password });
        Assert.Equal(HttpStatusCode.Conflict, r.StatusCode);
        Assert.Equal("email_taken", await Code(r));
    }

    [DbFact]
    public async Task LoginWithUnknownEmailAndWrongPasswordLookTheSame()
    {
        await fx.AddUser("known@example.com");
        var http = fx.Anonymous();
        var unknown = await http.PostAsJsonAsync("/auth/login",
            new { email = "nobody@example.com", password = ApiFixture.Password });
        var wrong = await http.PostAsJsonAsync("/auth/login",
            new { email = "known@example.com", password = "WrongPass1" });
        Assert.Equal(HttpStatusCode.Unauthorized, unknown.StatusCode);
        Assert.Equal(unknown.StatusCode, wrong.StatusCode);
        Assert.Equal(await Code(unknown), await Code(wrong));
    }

    [DbFact]
    public async Task SqlInjectionTextInLoginFieldsIsJustAWrongLogin()
    {
        var r = await fx.Anonymous().PostAsJsonAsync("/auth/login",
            new { email = "' OR '1'='1' --", password = "x' OR '1'='1" });
        Assert.Equal(HttpStatusCode.Unauthorized, r.StatusCode);
        Assert.Equal("invalid_credentials", await Code(r));
    }
}

[Collection("api")]
public class LockoutTests(ApiFixture fx) : IClassFixture<ApiFixture>
{
    [DbFact]
    public async Task FiveWrongPasswordsLockTheAccountEvenForTheRightPassword()
    {
        await fx.AddUser("lock@example.com");
        var http = fx.Anonymous();

        for (var i = 0; i < 5; i++)
        {
            var bad = await http.PostAsJsonAsync("/auth/login",
                new { email = "lock@example.com", password = "WrongPass1" });
            Assert.Equal(HttpStatusCode.Unauthorized, bad.StatusCode);
        }

        var good = await http.PostAsJsonAsync("/auth/login",
            new { email = "lock@example.com", password = ApiFixture.Password });
        Assert.Equal(HttpStatusCode.Unauthorized, good.StatusCode);
    }

    [DbFact]
    public async Task SuspendedAccountsCannotSignIn()
    {
        await fx.AddUser("susp@example.com", status: "suspended");
        var r = await fx.Anonymous().PostAsJsonAsync("/auth/login",
            new { email = "susp@example.com", password = ApiFixture.Password });
        Assert.Equal(HttpStatusCode.Forbidden, r.StatusCode);
    }
}
