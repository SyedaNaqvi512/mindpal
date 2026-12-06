using Microsoft.EntityFrameworkCore;
using MindPal.Api.Data;
using Npgsql;

namespace MindPal.Api.Backup;

// PostgreSQL storage. The revision check is part of the UPDATE statement itself
// (WHERE revision = expected), so the database decides the winner when two devices
// upload at the same moment. A first backup relies on the primary key instead.
public sealed class EfBackupStore(MindPalDbContext db) : IBackupStore
{
    public Task<BackupInfo?> GetInfoAsync(Guid userId, CancellationToken ct) =>
        db.UserBackups.AsNoTracking()
            .Where(b => b.UserId == userId)
            .Select(b => new BackupInfo(b.Revision, b.SchemaVersion, b.SizeBytes, b.UpdatedAt))
            .FirstOrDefaultAsync(ct);

    public Task<BackupRecord?> GetAsync(Guid userId, CancellationToken ct) =>
        db.UserBackups.AsNoTracking()
            .Where(b => b.UserId == userId)
            .Select(b => new BackupRecord(b.Revision, b.SchemaVersion, b.Data, b.UpdatedAt))
            .FirstOrDefaultAsync(ct);

    public async Task<PutOutcome> TryPutAsync(
        Guid userId, int expectedRevision, int schemaVersion, byte[] data,
        DateTime now, CancellationToken ct)
    {
        if (expectedRevision == 0)
        {
            try
            {
                db.UserBackups.Add(new UserBackup
                {
                    UserId = userId,
                    Revision = 1,
                    SchemaVersion = (short)schemaVersion,
                    Data = data,
                    SizeBytes = data.Length,
                    CreatedAt = now,
                    UpdatedAt = now
                });
                await db.SaveChangesAsync(ct);
                return PutOutcome.Ok(1, now);
            }
            catch (DbUpdateException ex) when (
                ex.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation })
            {
                db.ChangeTracker.Clear();
                return PutOutcome.Conflict(await CurrentRevision(userId, ct));
            }
        }

        var next = expectedRevision + 1;

        var rows = await db.UserBackups
            .Where(b => b.UserId == userId && b.Revision == expectedRevision)
            .ExecuteUpdateAsync(s => s
                .SetProperty(b => b.Revision, next)
                .SetProperty(b => b.SchemaVersion, (short)schemaVersion)
                .SetProperty(b => b.Data, data)
                .SetProperty(b => b.SizeBytes, data.Length)
                .SetProperty(b => b.UpdatedAt, now), ct);

        return rows == 1
            ? PutOutcome.Ok(next, now)
            : PutOutcome.Conflict(await CurrentRevision(userId, ct));
    }

    public async Task<bool> DeleteAsync(Guid userId, CancellationToken ct) =>
        await db.UserBackups.Where(b => b.UserId == userId).ExecuteDeleteAsync(ct) > 0;

    private async Task<int> CurrentRevision(Guid userId, CancellationToken ct) =>
        await db.UserBackups.AsNoTracking()
            .Where(b => b.UserId == userId)
            .Select(b => (int?)b.Revision)
            .FirstOrDefaultAsync(ct) ?? 0;
}
