namespace MindPal.Api.Backup;

// Where encrypted backups are kept. One backup per account.
// Every method takes the account id; the callers get it from the signed-in token only.
public interface IBackupStore
{
    Task<BackupInfo?> GetInfoAsync(Guid userId, CancellationToken ct);
    Task<BackupRecord?> GetAsync(Guid userId, CancellationToken ct);

    // Stores the backup only if the server's revision is still expectedRevision
    // (0 means "this account has no backup yet"). The check and the write are one
    // atomic step, so two devices can never overwrite each other's newer backup.
    Task<PutOutcome> TryPutAsync(
        Guid userId, int expectedRevision, int schemaVersion, byte[] data,
        DateTime now, CancellationToken ct);

    Task<bool> DeleteAsync(Guid userId, CancellationToken ct);
}

// The rules around a backup upload. The data is an opaque, already-encrypted file.
public sealed class BackupService(IBackupStore store, BackupOptions options, TimeProvider clock)
{
    public Task<BackupInfo?> InfoAsync(Guid userId, CancellationToken ct) =>
        store.GetInfoAsync(userId, ct);

    public Task<BackupRecord?> DownloadAsync(Guid userId, CancellationToken ct) =>
        store.GetAsync(userId, ct);

    public Task<bool> DeleteAsync(Guid userId, CancellationToken ct) =>
        store.DeleteAsync(userId, ct);

    public async Task<UploadResult> UploadAsync(
        Guid userId, int? expectedRevision, int? schemaVersion, byte[] data, CancellationToken ct)
    {
        if (userId == Guid.Empty ||
            expectedRevision is null or < 0 ||
            schemaVersion is null or < 1 ||
            schemaVersion > options.MaxSchemaVersion)
            return new UploadResult(UploadStatus.BadRequest);

        if (data.Length > options.MaxBytes)
            return new UploadResult(UploadStatus.TooLarge);

        if (data.Length < options.MinBytes)
            return new UploadResult(UploadStatus.TooSmall);

        var outcome = await store.TryPutAsync(
            userId, expectedRevision.Value, schemaVersion.Value, data,
            clock.GetUtcNow().UtcDateTime, ct);

        return outcome.Stored
            ? new UploadResult(UploadStatus.Stored, outcome.Revision, outcome.UpdatedAt, data.Length)
            : new UploadResult(UploadStatus.Conflict, outcome.Revision);
    }
}
