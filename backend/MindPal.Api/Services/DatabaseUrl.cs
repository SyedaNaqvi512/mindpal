using Npgsql;

namespace MindPal.Api.Services;

/// <summary>
/// Turns a database URL such as postgres://user:password@host:5432/name into the
/// key=value connection string that Npgsql needs. Text that is already a normal
/// connection string is returned unchanged.
/// </summary>
public static class DatabaseUrl
{
    public static string ToNpgsql(string value)
    {
        var text = value.Trim();
        if (!text.StartsWith("postgres://", StringComparison.OrdinalIgnoreCase) &&
            !text.StartsWith("postgresql://", StringComparison.OrdinalIgnoreCase))
            return value;

        if (!Uri.TryCreate(text, UriKind.Absolute, out var uri) || string.IsNullOrEmpty(uri.Host))
            throw new InvalidOperationException("The database URL is not valid.");

        var user = "";
        var password = "";
        if (!string.IsNullOrEmpty(uri.UserInfo))
        {
            var i = uri.UserInfo.IndexOf(':');
            user = Uri.UnescapeDataString(i < 0 ? uri.UserInfo : uri.UserInfo[..i]);
            password = i < 0 ? "" : Uri.UnescapeDataString(uri.UserInfo[(i + 1)..]);
        }

        var local = uri.Host is "localhost" or "127.0.0.1" or "::1";

        var b = new NpgsqlConnectionStringBuilder
        {
            Host = uri.Host,
            Port = uri.Port > 0 ? uri.Port : 5432,
            Username = user,
            Password = password,
            Database = Uri.UnescapeDataString(uri.AbsolutePath.Trim('/')),
            // A database on a host (not on this computer) must use an encrypted link.
            SslMode = local ? SslMode.Prefer : SslMode.Require
        };
        return b.ConnectionString;
    }
}
