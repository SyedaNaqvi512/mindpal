using System.Security.Claims;
using System.Security.Cryptography;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;
using MindPal.Api.Auth;
using MindPal.Api.Data;

namespace MindPal.Api.Tests;

public class GoogleSignInTests
{
    private const string ClientId = "web-client-1.apps.googleusercontent.com";

    private sealed class FakeKeys : IGoogleKeyProvider
    {
        private readonly SecurityKey[] _known;

        public FakeKeys(params SecurityKey[] known)
        {
            _known = known;
            AfterRefresh = known;
        }

        public int Refreshes;
        public SecurityKey[] AfterRefresh;
        public Task<IReadOnlyList<SecurityKey>> GetKeysAsync(bool refresh, CancellationToken ct)
        {
            if (refresh) { Refreshes++; return Task.FromResult<IReadOnlyList<SecurityKey>>(AfterRefresh); }
            return Task.FromResult<IReadOnlyList<SecurityKey>>(_known);
        }
    }

    private static RsaSecurityKey NewKey(string kid) =>
        new(RSA.Create(2048)) { KeyId = kid };

    private static string Token(
        RsaSecurityKey key,
        string issuer = "https://accounts.google.com",
        string audience = ClientId,
        int expiresInMinutes = 30,
        string sub = "1234567890",
        string email = "Ann@Example.com",
        string emailVerified = "true",
        string? name = "Ann Khan",
        string algorithm = SecurityAlgorithms.RsaSha256)
    {
        var claims = new List<Claim>
        {
            new("sub", sub), new("email", email), new("email_verified", emailVerified)
        };
        if (name is not null) claims.Add(new Claim("name", name));
        var now = DateTime.UtcNow;
        return new JsonWebTokenHandler().CreateToken(new SecurityTokenDescriptor
        {
            Issuer = issuer,
            Audience = audience,
            Subject = new ClaimsIdentity(claims),
            NotBefore = now.AddMinutes(expiresInMinutes < 0 ? expiresInMinutes - 20 : -1),
            IssuedAt = now.AddMinutes(expiresInMinutes < 0 ? expiresInMinutes - 20 : -1),
            Expires = now.AddMinutes(expiresInMinutes),
            SigningCredentials = new SigningCredentials(key, algorithm)
        });
    }

    private static GoogleTokenVerifier Verifier(IGoogleKeyProvider keys, string clientId = ClientId) =>
        new(new GoogleOptions { ClientId = clientId }, keys);

    // ---------- the token check ----------

    [Fact]
    public async Task ValidToken_GivesTheIdentity()
    {
        var key = NewKey("k1");
        var id = await Verifier(new FakeKeys(key)).VerifyAsync(Token(key), default);

        Assert.NotNull(id);
        Assert.Equal("1234567890", id!.Subject);
        Assert.Equal("Ann@Example.com", id.Email);
        Assert.True(id.EmailVerified);
        Assert.Equal("Ann Khan", id.Name);
    }

    [Fact]
    public async Task UnverifiedEmail_IsReportedAsUnverified()
    {
        var key = NewKey("k1");
        var id = await Verifier(new FakeKeys(key)).VerifyAsync(Token(key, emailVerified: "false"), default);
        Assert.NotNull(id);
        Assert.False(id!.EmailVerified);
    }

    [Fact]
    public async Task MissingEmailVerifiedClaim_CountsAsUnverified()
    {
        var key = NewKey("k1");
        var id = await Verifier(new FakeKeys(key)).VerifyAsync(Token(key, emailVerified: "maybe"), default);
        Assert.NotNull(id);
        Assert.False(id!.EmailVerified);
    }

    [Fact]
    public async Task WrongAudience_IsRefused()
    {
        var key = NewKey("k1");
        Assert.Null(await Verifier(new FakeKeys(key)).VerifyAsync(Token(key, audience: "someone-else"), default));
    }

    [Fact]
    public async Task WrongIssuer_IsRefused()
    {
        var key = NewKey("k1");
        Assert.Null(await Verifier(new FakeKeys(key)).VerifyAsync(Token(key, issuer: "https://evil.example.com"), default));
    }

    [Fact]
    public async Task BothGoogleIssuerSpellings_AreAccepted()
    {
        var key = NewKey("k1");
        var v = Verifier(new FakeKeys(key));
        Assert.NotNull(await v.VerifyAsync(Token(key, issuer: "accounts.google.com"), default));
        Assert.NotNull(await v.VerifyAsync(Token(key, issuer: "https://accounts.google.com"), default));
    }

    [Fact]
    public async Task ExpiredToken_IsRefused()
    {
        var key = NewKey("k1");
        Assert.Null(await Verifier(new FakeKeys(key)).VerifyAsync(Token(key, expiresInMinutes: -30), default));
    }

    [Fact]
    public async Task TokenSignedWithAnotherKey_IsRefused()
    {
        var google = NewKey("k1");
        var attacker = NewKey("k1"); // same key id, different key
        var fake = new FakeKeys(google);
        Assert.Null(await Verifier(fake).VerifyAsync(Token(attacker), default));
    }

    [Fact]
    public async Task TokenSignedWithAnotherAlgorithm_IsRefused()
    {
        var key = NewKey("k1");
        var hmac = new SymmetricSecurityKey(RandomNumberGenerator.GetBytes(64)) { KeyId = "k1" };
        var token = new JsonWebTokenHandler().CreateToken(new SecurityTokenDescriptor
        {
            Issuer = "https://accounts.google.com",
            Audience = ClientId,
            Subject = new ClaimsIdentity([new Claim("sub", "1"), new Claim("email", "a@b.co")]),
            Expires = DateTime.UtcNow.AddMinutes(10),
            SigningCredentials = new SigningCredentials(hmac, SecurityAlgorithms.HmacSha256)
        });
        Assert.Null(await Verifier(new FakeKeys(key)).VerifyAsync(token, default));
    }

    [Fact]
    public async Task UnsignedToken_IsRefused()
    {
        var key = NewKey("k1");
        var token = new JsonWebTokenHandler().CreateToken(
            "{\"iss\":\"https://accounts.google.com\",\"aud\":\"" + ClientId +
            "\",\"sub\":\"1\",\"email\":\"a@b.co\",\"exp\":" +
            DateTimeOffset.UtcNow.AddMinutes(10).ToUnixTimeSeconds() + "}");
        Assert.Null(await Verifier(new FakeKeys(key)).VerifyAsync(token, default));
    }

    [Fact]
    public async Task NewGoogleKey_IsFoundByLoadingTheKeysAgain()
    {
        var oldKey = NewKey("old");
        var newKey = NewKey("new");
        var fake = new FakeKeys(oldKey) { AfterRefresh = new SecurityKey[] { oldKey, newKey } };
        var id = await Verifier(fake).VerifyAsync(Token(newKey), default);
        Assert.NotNull(id);
        Assert.Equal(1, fake.Refreshes);
    }

    [Fact]
    public async Task AnUnknownKey_IsStillRefusedAfterTheReload()
    {
        var known = NewKey("known");
        var fake = new FakeKeys(known);
        Assert.Null(await Verifier(fake).VerifyAsync(Token(NewKey("stranger")), default));
        Assert.Equal(1, fake.Refreshes);
    }

    [Fact]
    public async Task NotConfigured_RefusesEverything()
    {
        var key = NewKey("k1");
        Assert.Null(await Verifier(new FakeKeys(key), clientId: "").VerifyAsync(Token(key), default));
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData("not.a.token")]
    [InlineData("garbage")]
    public async Task NonsenseTokens_AreRefused(string token)
    {
        var key = NewKey("k1");
        Assert.Null(await Verifier(new FakeKeys(key)).VerifyAsync(token, default));
    }

    [Fact]
    public async Task VeryLongToken_IsRefusedWithoutWork()
    {
        var key = NewKey("k1");
        var fake = new FakeKeys(key);
        Assert.Null(await Verifier(fake).VerifyAsync(new string('a', GoogleTokenVerifier.MaxTokenLength + 1), default));
        Assert.Equal(0, fake.Refreshes);
    }

    [Fact]
    public async Task SeveralClientIds_AreAllAccepted()
    {
        var key = NewKey("k1");
        var v = Verifier(new FakeKeys(key), clientId: "first.apps.googleusercontent.com, " + ClientId);
        Assert.NotNull(await v.VerifyAsync(Token(key), default));
        Assert.NotNull(await v.VerifyAsync(Token(key, audience: "first.apps.googleusercontent.com"), default));
        Assert.Null(await v.VerifyAsync(Token(key, audience: "third.apps.googleusercontent.com"), default));
    }

    [Fact]
    public void Options_ParseTheClientIds()
    {
        Assert.False(new GoogleOptions().Configured);
        Assert.False(new GoogleOptions { ClientId = " , " }.Configured);
        Assert.Equal(new[] { "a", "b" }, new GoogleOptions { ClientId = "a, b" }.ClientIds);
    }

    // ---------- linking accounts ----------

    private static User Existing(bool verified = true, string? subject = null) =>
        new() { Id = Guid.NewGuid(), Email = "ann@example.com", EmailVerified = verified, GoogleSubject = subject };

    [Fact]
    public void KnownGooglePerson_SignsIn()
    {
        var u = Existing(subject: "g1");
        Assert.Equal(GoogleLinkAction.SignIn, GoogleAccountLinker.Decide(u, null, "g1"));
    }

    [Fact]
    public void NewEmail_CreatesAnAccount()
    {
        Assert.Equal(GoogleLinkAction.Create, GoogleAccountLinker.Decide(null, null, "g1"));
    }

    [Fact]
    public void VerifiedPasswordAccount_IsLinked()
    {
        Assert.Equal(GoogleLinkAction.Link, GoogleAccountLinker.Decide(null, Existing(verified: true), "g1"));
    }

    [Fact]
    public void UnverifiedAccount_IsLinkedAndItsPasswordRemoved()
    {
        // Someone may have registered this e-mail without owning it.
        Assert.Equal(GoogleLinkAction.LinkAndReset, GoogleAccountLinker.Decide(null, Existing(verified: false), "g1"));
    }

    [Fact]
    public void AccountLinkedToAnotherGooglePerson_IsAConflict()
    {
        Assert.Equal(GoogleLinkAction.Conflict, GoogleAccountLinker.Decide(null, Existing(subject: "someone-else"), "g1"));
    }

    [Theory]
    [InlineData("Ann Khan", "a@b.co", "Ann Khan")]
    [InlineData("  Ann  ", "a@b.co", "Ann")]
    [InlineData(null, "ann.khan@example.com", "ann.khan")]
    [InlineData("", "ann@example.com", "ann")]
    [InlineData("\u0007\u0008", "bob@example.com", "bob")]
    public void DisplayName_IsCleanAndNotEmpty(string? name, string email, string expected)
    {
        Assert.Equal(expected, GoogleAccountLinker.DisplayNameFor(name, email));
    }

    [Fact]
    public void DisplayName_IsAtMostFortyCharacters()
    {
        var n = GoogleAccountLinker.DisplayNameFor(new string('x', 100), "a@b.co");
        Assert.Equal(40, n.Length);
    }

    [Fact]
    public void DisplayName_HasAFallback()
    {
        Assert.Equal("MindPal friend", GoogleAccountLinker.DisplayNameFor(null, "@"));
    }

    [Fact]
    public void NewUsers_HaveAPasswordByDefaultAndNoGoogleLink()
    {
        var u = new User();
        Assert.True(u.HasPassword);
        Assert.Null(u.GoogleSubject);
    }

    [Fact]
    public void UserDto_ReportsWhetherThereIsAPassword()
    {
        var dto = new UserDto(Guid.NewGuid(), "Ann", 1, "a@b.co", "user", true, "unspecified");
        Assert.True(dto.HasPassword);
        Assert.False(dto with { HasPassword = false } is { HasPassword: true });
    }
}
