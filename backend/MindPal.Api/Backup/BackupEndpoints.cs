using System.Security.Claims;
using Microsoft.AspNetCore.Http.Features;

namespace MindPal.Api.Backup;

// Encrypted backup of one account's private data (Part 13).
//   GET    /backup/info  what the server holds: revision, size, time (no contents)
//   GET    /backup       the encrypted file; header X-Backup-Revision
//   PUT    /backup       store a new version. Headers: X-Backup-Expected-Revision
//                        (0 for the first backup), X-Backup-Schema-Version.
//                        409 backup_conflict if another device saved first.
//   DELETE /backup       remove the backup
// The account is always the one in the signed-in token. The app can not name another.
public static class BackupEndpoints
{
    public const string ExpectedRevisionHeader = "X-Backup-Expected-Revision";
    public const string SchemaVersionHeader = "X-Backup-Schema-Version";
    public const string RevisionHeader = "X-Backup-Revision";
    public const string SchemaHeader = "X-Backup-Schema";

    public static void MapBackup(this IEndpointRouteBuilder app)
    {
        var g = app.MapGroup("/backup")
            .RequireAuthorization()
            .RequireRateLimiting("backup")
            .WithTags("Backup");

        g.MapGet("/info", Info);
        g.MapGet("", Download);
        g.MapPut("", Upload);
        g.MapDelete("", Remove);
    }

    // The account id comes from the token only.
    public static Guid? UserIdOf(ClaimsPrincipal principal) =>
        Guid.TryParse(principal.FindFirstValue("sub"), out var id) && id != Guid.Empty ? id : null;

    private static IResult Problem(int status, string code, string title, string? detail = null,
        Dictionary<string, object?>? extra = null)
    {
        var ext = new Dictionary<string, object?> { ["code"] = code };
        if (extra is not null) foreach (var kv in extra) ext[kv.Key] = kv.Value;
        return Results.Problem(statusCode: status, title: title, detail: detail, extensions: ext);
    }

    private static async Task<IResult> Info(
        ClaimsPrincipal principal, BackupService service, CancellationToken ct)
    {
        if (UserIdOf(principal) is not { } id)
            return Problem(401, "invalid_token", "Token is invalid");

        var info = await service.InfoAsync(id, ct);

        return Results.Ok(info is null
            ? new { exists = false, revision = 0, schemaVersion = 0, sizeBytes = 0, updatedAt = (DateTime?)null }
            : new { exists = true, revision = info.Revision, schemaVersion = info.SchemaVersion,
                    sizeBytes = info.SizeBytes, updatedAt = (DateTime?)info.UpdatedAt });
    }

    private static async Task<IResult> Download(
        ClaimsPrincipal principal, HttpResponse response, BackupService service, CancellationToken ct)
    {
        if (UserIdOf(principal) is not { } id)
            return Problem(401, "invalid_token", "Token is invalid");

        var rec = await service.DownloadAsync(id, ct);
        if (rec is null)
            return Problem(404, "backup_not_found", "There is no backup for this account.");

        response.Headers[RevisionHeader] = rec.Revision.ToString();
        response.Headers[SchemaHeader] = rec.SchemaVersion.ToString();
        response.Headers.CacheControl = "no-store";

        return Results.File(rec.Data, "application/octet-stream");
    }

    private static async Task<IResult> Upload(
        HttpContext http, ClaimsPrincipal principal, BackupService service,
        BackupOptions options, CancellationToken ct)
    {
        if (UserIdOf(principal) is not { } id)
            return Problem(401, "invalid_token", "Token is invalid");

        var req = http.Request;

        if (!int.TryParse(req.Headers[ExpectedRevisionHeader], out var expected) || expected < 0 ||
            !int.TryParse(req.Headers[SchemaVersionHeader], out var schema))
        {
            return Problem(400, "validation_failed", "Validation failed",
                $"Send the headers {ExpectedRevisionHeader} and {SchemaVersionHeader}.");
        }

        // The server-wide body limit is small (20 KB). Raise it for this one request,
        // and still stop reading at the backup limit.
        var feature = http.Features.Get<IHttpMaxRequestBodySizeFeature>();
        if (feature is { IsReadOnly: false })
            feature.MaxRequestBodySize = options.MaxBytes + 1;

        if (req.ContentLength is { } declared && declared > options.MaxBytes)
            return Problem(413, "backup_too_large", "The backup is too large.");

        byte[] data;
        try
        {
            data = await ReadLimited(req.Body, options.MaxBytes, ct);
        }
        catch (InvalidDataException)
        {
            return Problem(413, "backup_too_large", "The backup is too large.");
        }
        catch (BadHttpRequestException)
        {
            return Problem(413, "backup_too_large", "The backup is too large.");
        }

        var result = await service.UploadAsync(id, expected, schema, data, ct);

        return result.Status switch
        {
            UploadStatus.Stored => Results.Ok(new
            {
                revision = result.Revision,
                sizeBytes = result.SizeBytes,
                updatedAt = result.UpdatedAt
            }),
            UploadStatus.Conflict => Problem(409, "backup_conflict",
                "A newer backup already exists.",
                "Another device saved a backup after the one this phone knows about.",
                new() { ["currentRevision"] = result.Revision }),
            UploadStatus.TooLarge => Problem(413, "backup_too_large", "The backup is too large."),
            UploadStatus.TooSmall => Problem(400, "backup_invalid", "The backup file is not valid."),
            _ => Problem(400, "validation_failed", "Validation failed")
        };
    }

    private static async Task<IResult> Remove(
        ClaimsPrincipal principal, BackupService service, CancellationToken ct)
    {
        if (UserIdOf(principal) is not { } id)
            return Problem(401, "invalid_token", "Token is invalid");

        await service.DeleteAsync(id, ct);
        return Results.NoContent();
    }

    // Reads at most limit bytes; throws InvalidDataException when the body is longer.
    public static async Task<byte[]> ReadLimited(Stream body, int limit, CancellationToken ct)
    {
        using var ms = new MemoryStream();
        var buffer = new byte[16 * 1024];
        int read;
        while ((read = await body.ReadAsync(buffer, ct)) > 0)
        {
            if (ms.Length + read > limit)
                throw new InvalidDataException("Body is larger than the limit.");
            ms.Write(buffer, 0, read);
        }
        return ms.ToArray();
    }
}
