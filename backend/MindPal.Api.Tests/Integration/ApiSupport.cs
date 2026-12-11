using System.Collections.Concurrent;
using System.Net.Http.Headers;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Microsoft.Extensions.Hosting;
using MindPal.Api.Auth;
using MindPal.Api.Data;
using MindPal.Api.Email;
using Npgsql;

namespace MindPal.Api.Tests.Integration;

/// <summary>
/// Integration tests start the real API against a real PostgreSQL server.
/// Set MINDPAL_TEST_DB to a connection string for a server where the user may
/// create databases, for example:
///   Host=localhost;Username=postgres;Password=...;Database=postgres
/// Every test class gets its own throwaway database, which is deleted at the
/// end. Without the variable these tests are skipped (the unit tests still run).
/// </summary>
public static class TestDb
{
    public const string EnvVar = "MINDPAL_TEST_DB";
    public static string? ConnectionString => Environment.GetEnvironmentVariable(EnvVar);
    public static bool Available => !string.IsNullOrWhiteSpace(ConnectionString);
}

public sealed class DbFactAttribute : FactAttribute
{
    public DbFactAttribute()
    {
        if (!TestDb.Available)
            Skip = $"Set {TestDb.EnvVar} to run the integration tests.";
    }
}

/// <summary>All integration classes share one collection so they run one at a time.</summary>
[CollectionDefinition("api")]
public sealed class ApiCollection { }

public sealed class FakeEmailSender : IEmailSender
{
    public ConcurrentDictionary<string, string> VerificationCodes { get; } = new();

    public Task SendVerificationCodeAsync(string recipientEmail, string displayName, string code,
        CancellationToken cancellationToken = default)
    {
        VerificationCodes[recipientEmail] = code;
        return Task.CompletedTask;
    }

    public Task SendPasswordResetCodeAsync(string recipientEmail, string displayName, string code,
        CancellationToken cancellationToken = default) => Task.CompletedTask;
}

public sealed class ApiFactory : WebApplicationFactory<Program>
{
    public FakeEmailSender Email { get; } = new();

    protected override void ConfigureWebHost(Microsoft.AspNetCore.Hosting.IWebHostBuilder builder)
    {
        builder.ConfigureServices(services =>
        {
            // No background jobs and no real e-mail during tests.
            services.RemoveAll<IHostedService>();
            services.RemoveAll<IEmailSender>();
            services.AddSingleton<IEmailSender>(Email);
        });
    }
}

public sealed class ApiFixture : IAsyncLifetime
{
    public const string Password = "Passw0rd1";
    public const string JwtKey = "integration-test-key-with-at-least-32-bytes!";

    private ApiFactory? _factory;

    public ApiFactory Factory => _factory!;

    public async Task InitializeAsync()
    {
        if (!TestDb.Available) return;

        var cs = new NpgsqlConnectionStringBuilder(TestDb.ConnectionString)
        {
            Database = "mindpal_test_" + Guid.NewGuid().ToString("N")[..12]
        }.ConnectionString;

        // Program.cs reads these while it builds, so they are set before the host starts.
        Environment.SetEnvironmentVariable("ConnectionStrings__MindPal", cs);
        Environment.SetEnvironmentVariable("Jwt__Key", JwtKey);

        _factory = new ApiFactory();
        using var scope = _factory.Services.CreateScope();
        await scope.ServiceProvider.GetRequiredService<MindPalDbContext>().Database.MigrateAsync();
    }

    public async Task DisposeAsync()
    {
        if (_factory is null) return;
        try
        {
            using var scope = _factory.Services.CreateScope();
            await scope.ServiceProvider.GetRequiredService<MindPalDbContext>().Database.EnsureDeletedAsync();
        }
        catch { /* a leftover test database is harmless */ }
        _factory.Dispose();
    }

    public async Task<User> AddUser(string email, string role = "user", string status = "active",
        bool verified = true)
    {
        using var scope = Factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<MindPalDbContext>();
        var now = DateTime.UtcNow;
        var user = new User
        {
            DisplayName = "Test",
            Email = email,
            PasswordHash = PasswordHasher.Hash(Password),
            Role = role,
            Status = status,
            EmailVerified = verified,
            CreatedAt = now,
            UpdatedAt = now
        };
        db.Users.Add(user);
        await db.SaveChangesAsync();
        return user;
    }

    public string TokenFor(User user) =>
        Factory.Services.GetRequiredService<TokenService>().CreateAccessToken(user);

    public HttpClient Anonymous() => Factory.CreateClient();

    public HttpClient ClientFor(User user)
    {
        var c = Factory.CreateClient();
        c.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", TokenFor(user));
        return c;
    }
}
