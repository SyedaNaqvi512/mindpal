namespace MindPal.Api.Backup;

// Settings for the encrypted backup (section "Backup" in appsettings).
public sealed class BackupOptions
{
    // Largest backup the server accepts. Journal text is small; 8 MB is generous.
    public int MaxBytes { get; set; } = 8 * 1024 * 1024;

    // A real backup file always has a header, key slots and an authentication tag.
    public int MinBytes { get; set; } = 64;

    // The highest file-format version this server accepts.
    public int MaxSchemaVersion { get; set; } = 100;
}

// What the server knows about a backup. It never sees the contents.
public sealed record BackupInfo(int Revision, int SchemaVersion, int SizeBytes, DateTime UpdatedAt);

public sealed record BackupRecord(int Revision, int SchemaVersion, byte[] Data, DateTime UpdatedAt);

// Result of the atomic store step. When Stored is false, Revision is the revision
// the server holds now (0 when the account has no backup).
public sealed record PutOutcome(bool Stored, int Revision, DateTime UpdatedAt)
{
    public static PutOutcome Ok(int revision, DateTime at) => new(true, revision, at);
    public static PutOutcome Conflict(int currentRevision) => new(false, currentRevision, default);
}

public enum UploadStatus
{
    Stored,
    Conflict,       // another device saved a newer backup first
    TooLarge,
    TooSmall,
    BadRequest
}

public sealed record UploadResult(UploadStatus Status, int Revision = 0, DateTime UpdatedAt = default, int SizeBytes = 0);
