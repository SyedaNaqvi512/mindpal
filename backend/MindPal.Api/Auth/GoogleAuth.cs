using System.Security.Cryptography;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;
using MindPal.Api.Data;
using Npgsql;

namespace MindPal.Api.Auth;

// ---------- Settings ----------

/// <summary>
/// Google:ClientId is the OAuth client id of type "Web application". The phone
/// asks Google for a token for this id, so the token's audience must match it.
/// Several ids can be separated by commas.
/// </summary>
public class GoogleOptions
{
    public string ClientId { get; set; } = "";

    public string[] ClientIds =>
        ClientId.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);

    public bool Configured => ClientIds.Length > 0;
}

/// <summary>What the server learns from a verified Google ID token.</summary>
public record GoogleIdentity(string Subject, string Email, bool EmailVerified, string? Name);

// ---------- Google's public keys ----------

public interface IGoogleKeyProvider
{
    /// <summary>
    /// Google's current signing keys. Keys are cached; <paramref name="refresh"/>
    /// asks for a fresh copy (used when a token names a key we do not have).
    /// </summary>
    Task<IReadOnlyList<SecurityKey>> GetKeysAsync(bool refresh, CancellationToken ct);
}

public class HttpGoogleKeyProvider(IHttpClientFactory httpFactory, ILogger<HttpGoogleKeyProvider> log)
    : IGoogleKeyProvider
{
    private const string CertsUrl = "https://www.googleapis.com/oauth2/v3/certs";
    private static readonly TimeSpan Lifetime = TimeSpan.FromHours(6);
    private static readonly TimeSpan MinRefreshGap = TimeSpan.FromMinutes(1);

    private readonly SemaphoreSlim _gate = new(1, 1);
    private IReadOnlyList<SecurityKey> _keys = [];
    private DateTime _fetchedAt = DateTime.MinValue;

    public async Task<IReadOnlyList<SecurityKey>> GetKeysAsync(bool refresh, CancellationToken ct)
    {
        var now = DateTime.UtcNow;
        var fresh = _keys.Count > 0 && now - _fetchedAt < Lifetime;
        if (fresh && !(refresh && now - _fetchedAt > MinRefreshGap)) return _keys;

        await _gate.WaitAsync(ct);
        try
        {
            now = DateTime.UtcNow;
            fresh = _keys.Count > 0 && now - _fetchedAt < Lifetime;
            if (fresh && !(refresh && now - _fetchedAt > MinRefreshGap)) return _keys;

            try
            {
                var client = httpFactory.CreateClient();
                client.Timeout = TimeSpan.FromSeconds(10);
                var json = await client.GetStringAsync(CertsUrl, ct);
                var keys = new JsonWebKeySet(json).GetSigningKeys().ToList();
                if (keys.Count > 0)
                {
                    _keys = keys;
                    _fetchedAt = now;
                }
            }
            catch (Exception ex) when (ex is not OperationCanceledException)
            {
                // Keep the old keys if we have them; an empty list means every
                // token is refused, which is the safe result.
                log.LogWarning(ex, "Could not load Google's signing keys.");
            }
            return _keys;
        }
        finally
        {
            _gate.Release();
        }
    }
}

// ---------- Checking the token ----------

public interface IGoogleTokenVerifier
{
    /// <summary>The person the token is for, or null when the token is not valid.</summary>
    Task<GoogleIdentity?> VerifyAsync(string idToken, CancellationToken ct);
}

public class GoogleTokenVerifier(GoogleOptions options, IGoogleKeyProvider keys) : IGoogleTokenVerifier
{
    public const int MaxTokenLength = 4096;

    private static readonly string[] Issuers = ["https://accounts.google.com", "accounts.google.com"];

    public async Task<GoogleIdentity?> VerifyAsync(string idToken, CancellationToken ct)
    {
        if (!options.Configured ||
            string.IsNullOrWhiteSpace(idToken) ||
            idToken.Length > MaxTokenLength)
        {
            return null;
        }

        var result = await ValidateAsync(idToken, await keys.GetKeysAsync(false, ct));

        // A token signed with a key we have not seen yet (Google rotates its keys):
        // load Google's keys again, once. The key provider limits how often it
        // really asks Google, so this cannot be used to flood Google or us.
        if (!result.IsValid && new JsonWebTokenHandler().CanReadToken(idToken))
            result = await ValidateAsync(idToken, await keys.GetKeysAsync(true, ct));

        if (!result.IsValid) return null;

        var claims = result.ClaimsIdentity;
        var sub = claims.FindFirst("sub")?.Value;
        var email = claims.FindFirst("email")?.Value;
        if (string.IsNullOrEmpty(sub) || sub.Length > 64 || string.IsNullOrEmpty(email))
            return null;

        var verified = bool.TryParse(claims.FindFirst("email_verified")?.Value, out var v) && v;
        return new GoogleIdentity(sub, email, verified, claims.FindFirst("name")?.Value);
    }

    private async Task<TokenValidationResult> ValidateAsync(string idToken, IReadOnlyList<SecurityKey> signingKeys)
    {
        var parameters = new TokenValidationParameters
        {
            ValidateIssuer = true,
            ValidIssuers = Issuers,
            ValidateAudience = true,
            ValidAudiences = options.ClientIds,
            ValidateLifetime = true,
            RequireExpirationTime = true,
            RequireSignedTokens = true,
            ValidateIssuerSigningKey = true,
            IssuerSigningKeys = signingKeys,
            ValidAlgorithms = [SecurityAlgorithms.RsaSha256],
            ClockSkew = TimeSpan.FromMinutes(2)
        };
        return await new JsonWebTokenHandler().ValidateTokenAsync(idToken, parameters);
    }
}

// ---------- What to do with a verified Google person ----------

public enum GoogleLinkAction
{
    /// <summary>Already linked: just sign in.</summary>
    SignIn,
    /// <summary>No account with this e-mail: create one.</summary>
    Create,
    /// <summary>An account with this verified e-mail exists: link Google to it.</summary>
    Link,
    /// <summary>
    /// The e-mail was never verified (someone may have registered it before the
    /// real owner): link, and also remove the old password and sessions.
    /// </summary>
    LinkAndReset,
    /// <summary>The account is already linked to a different Google person.</summary>
    Conflict
}

public static class GoogleAccountLinker
{
    public static GoogleLinkAction Decide(User? bySubject, User? byEmail, string subject)
    {
        if (bySubject is not null) return GoogleLinkAction.SignIn;
        if (byEmail is null) return GoogleLinkAction.Create;
        if (byEmail.GoogleSubject is not null && byEmail.GoogleSubject != subject)
            return GoogleLinkAction.Conflict;
        if (byEmail.GoogleSubject == subject) return GoogleLinkAction.SignIn;
        return byEmail.EmailVerified ? GoogleLinkAction.Link : GoogleLinkAction.LinkAndReset;
    }

    /// <summary>A display name of 1 to 40 characters from Google's name, or the start of the e-mail.</summary>
    public static string DisplayNameFor(string? name, string email)
    {
        static string Clean(string s) =>
            new string(s.Where(c => !char.IsControl(c)).ToArray()).Trim();

        var n = Clean(name ?? "");
        if (n.Length == 0)
        {
            var at = email.IndexOf('@');
            n = at > 0 ? Clean(email[..at]) : "";
        }
        if (n.Length == 0) n = "MindPal friend";
        if (n.Length > 40) n = n[..40].TrimEnd();
        return n;
    }
}

// ---------- POST /auth/google ----------

public static class GoogleAuthEndpoints
{
    public static void MapGoogleAuth(this IEndpointRouteBuilder app) =>
        app.MapPost("/auth/google", SignIn)
            .RequireRateLimiting("auth")
            .WithTags("Auth");

    private static string RandomUnknownPasswordHash() =>
        PasswordHasher.Hash(Convert.ToBase64String(RandomNumberGenerator.GetBytes(32)));

    private static async Task<IResult> SignIn(
        GoogleLoginRequest req,
        MindPalDbContext db,
        TokenService tokens,
        IGoogleTokenVerifier verifier,
        GoogleOptions options,
        CancellationToken ct)
    {
        if (!options.Configured)
        {
            return AuthEndpoints.Problem(
                503,
                "google_not_configured",
                "Sign in with Google is not available right now");
        }

        var identity = await verifier.VerifyAsync(req.IdToken ?? "", ct);
        if (identity is null)
        {
            return AuthEndpoints.Problem(
                401,
                "invalid_google_token",
                "Google sign-in could not be confirmed");
        }

        if (!identity.EmailVerified)
        {
            return AuthEndpoints.Problem(
                403,
                "google_email_not_verified",
                "The Google account's e-mail is not verified");
        }

        var email = identity.Email.Trim().ToLowerInvariant();
        if (email.Length is < 3 or > 254)
        {
            return AuthEndpoints.Problem(
                400,
                "validation_failed",
                "The Google account's e-mail is not valid");
        }

        var bySubject = await db.Users.FirstOrDefaultAsync(u => u.GoogleSubject == identity.Subject, ct);
        var byEmail = bySubject is null
            ? await db.Users.FirstOrDefaultAsync(u => u.Email == email, ct)
            : null;

        var action = GoogleAccountLinker.Decide(bySubject, byEmail, identity.Subject);
        if (action == GoogleLinkAction.Conflict)
        {
            return AuthEndpoints.Problem(
                409,
                "google_conflict",
                "This account is linked to a different Google account");
        }

        var user = bySubject ?? byEmail;
        var now = DateTime.UtcNow;

        // The same checks as a password sign-in.
        if (user is not null && user.Status == "suspended")
        {
            return AuthEndpoints.Problem(403, "account_suspended", "This account is suspended");
        }
        if (user is not null && user.Status == AccountDeletion.PendingStatus)
        {
            return AuthEndpoints.Problem(403, "account_pending_deletion", "This account is being deleted");
        }

        var resetSessions = false;

        switch (action)
        {
            case GoogleLinkAction.Create:
                user = new User
                {
                    DisplayName = GoogleAccountLinker.DisplayNameFor(identity.Name, email),
                    Email = email,
                    PasswordHash = RandomUnknownPasswordHash(),
                    HasPassword = false,
                    GoogleSubject = identity.Subject,
                    EmailVerified = true,
                    CreatedAt = now,
                    UpdatedAt = now
                };
                db.Users.Add(user);
                break;

            case GoogleLinkAction.Link:
                user!.GoogleSubject = identity.Subject;
                user.UpdatedAt = now;
                break;

            case GoogleLinkAction.LinkAndReset:
                user!.GoogleSubject = identity.Subject;
                user.EmailVerified = true;
                user.PasswordHash = RandomUnknownPasswordHash();
                user.HasPassword = false;
                user.FailedLoginCount = 0;
                user.LockedUntil = null;
                user.UpdatedAt = now;
                resetSessions = true;
                break;
        }

        if (action != GoogleLinkAction.SignIn)
        {
            try
            {
                await db.SaveChangesAsync(ct);
            }
            catch (DbUpdateException ex) when (ex.InnerException is PostgresException { SqlState: "23505" })
            {
                return AuthEndpoints.Problem(
                    409,
                    "google_conflict",
                    "Please try again in a moment");
            }
        }

        if (resetSessions)
        {
            await db.RefreshTokens
                .Where(t => t.UserId == user!.Id && t.RevokedAt == null)
                .ExecuteUpdateAsync(s => s.SetProperty(t => t.RevokedAt, now), ct);
            await db.OneTimeTokens
                .Where(t => t.UserId == user!.Id && t.UsedAt == null)
                .ExecuteUpdateAsync(s => s.SetProperty(t => t.UsedAt, now), ct);
        }

        await AuthEndpoints.MarkActive(user!.Id, db, ct);

        return Results.Ok(await AuthEndpoints.IssueTokens(user, db, tokens, ct));
    }
}
