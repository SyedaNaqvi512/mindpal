using System.Security.Claims;
using MindPal.Api.Backup;

namespace MindPal.Api.Tests;

public class BackupServiceTests
{
    // An in-memory store that behaves like the database: the revision check and the
    // write happen together under one lock, so only one writer can win.
    private sealed class FakeStore : IBackupStore
    {
        private readonly object _gate = new();
        private readonly Dictionary<Guid, (int Rev, int Schema, byte[] Data, DateTime At)> _rows = new();

        public Task<BackupInfo?> GetInfoAsync(Guid userId, CancellationToken ct)
        {
            lock (_gate)
                return Task.FromResult(_rows.TryGetValue(userId, out var r)
                    ? new BackupInfo(r.Rev, r.Schema, r.Data.Length, r.At) : null);
        }

        public Task<BackupRecord?> GetAsync(Guid userId, CancellationToken ct)
        {
            lock (_gate)
                return Task.FromResult(_rows.TryGetValue(userId, out var r)
                    ? new BackupRecord(r.Rev, r.Schema, r.Data, r.At) : null);
        }

        public Task<PutOutcome> TryPutAsync(Guid userId, int expected, int schema, byte[] data,
            DateTime now, CancellationToken ct)
        {
            lock (_gate)
            {
                var current = _rows.TryGetValue(userId, out var r) ? r.Rev : 0;
                if (current != expected) return Task.FromResult(PutOutcome.Conflict(current));
                _rows[userId] = (current + 1, schema, data, now);
                return Task.FromResult(PutOutcome.Ok(current + 1, now));
            }
        }

        public Task<bool> DeleteAsync(Guid userId, CancellationToken ct)
        {
            lock (_gate) return Task.FromResult(_rows.Remove(userId));
        }
    }

    private static byte[] Bytes(int n, byte v = 7) => Enumerable.Repeat(v, n).ToArray();

    private static BackupService Service(FakeStore? store = null, BackupOptions? options = null) =>
        new(store ?? new FakeStore(), options ?? new BackupOptions(), TimeProvider.System);

    private static readonly Guid A = Guid.Parse("11111111-1111-1111-1111-111111111111");
    private static readonly Guid B = Guid.Parse("22222222-2222-2222-2222-222222222222");
    private static readonly CancellationToken Ct = CancellationToken.None;

    // ---------- first backup and normal updates ----------

    [Fact]
    public async Task FirstBackup_IsRevisionOne()
    {
        var r = await Service().UploadAsync(A, 0, 1, Bytes(200), Ct);
        Assert.Equal(UploadStatus.Stored, r.Status);
        Assert.Equal(1, r.Revision);
        Assert.Equal(200, r.SizeBytes);
    }

    [Fact]
    public async Task EachSaveAddsOneToTheRevision()
    {
        var s = Service();
        await s.UploadAsync(A, 0, 1, Bytes(100), Ct);
        var r2 = await s.UploadAsync(A, 1, 1, Bytes(120), Ct);
        var r3 = await s.UploadAsync(A, 2, 1, Bytes(140), Ct);
        Assert.Equal(2, r2.Revision);
        Assert.Equal(3, r3.Revision);
        var info = await s.InfoAsync(A, Ct);
        Assert.Equal(3, info!.Revision);
        Assert.Equal(140, info.SizeBytes);
    }

    [Fact]
    public async Task DownloadReturnsExactlyWhatWasStored()
    {
        var s = Service();
        var data = Enumerable.Range(0, 300).Select(i => (byte)(i % 251)).ToArray();
        await s.UploadAsync(A, 0, 1, data, Ct);
        var rec = await s.DownloadAsync(A, Ct);
        Assert.Equal(data, rec!.Data);
        Assert.Equal(1, rec.SchemaVersion);
    }

    [Fact]
    public async Task NoBackup_GivesNullInfoAndDownload()
    {
        var s = Service();
        Assert.Null(await s.InfoAsync(A, Ct));
        Assert.Null(await s.DownloadAsync(A, Ct));
    }

    // ---------- old backup must not overwrite a newer one ----------

    [Fact]
    public async Task StaleRevision_IsRejectedAndNothingChanges()
    {
        var s = Service();
        await s.UploadAsync(A, 0, 1, Bytes(100, 1), Ct);
        await s.UploadAsync(A, 1, 1, Bytes(100, 2), Ct);      // phone B saved revision 2

        var stale = await s.UploadAsync(A, 1, 1, Bytes(100, 9), Ct); // phone A still thinks 1

        Assert.Equal(UploadStatus.Conflict, stale.Status);
        Assert.Equal(2, stale.Revision);                       // tells the app the real revision
        Assert.Equal(2, (await s.DownloadAsync(A, Ct))!.Data[0]);
    }

    [Fact]
    public async Task FirstBackupOnAnAccountThatAlreadyHasOne_IsAConflict()
    {
        var s = Service();
        await s.UploadAsync(A, 0, 1, Bytes(100), Ct);
        var again = await s.UploadAsync(A, 0, 1, Bytes(100), Ct);
        Assert.Equal(UploadStatus.Conflict, again.Status);
        Assert.Equal(1, again.Revision);
    }

    [Fact]
    public async Task RevisionFromTheFuture_IsAConflict()
    {
        var r = await Service().UploadAsync(A, 5, 1, Bytes(100), Ct);
        Assert.Equal(UploadStatus.Conflict, r.Status);
        Assert.Equal(0, r.Revision);
    }

    // ---------- two devices at the same moment ----------

    [Fact]
    public async Task TwentyDevicesCreatingTheFirstBackup_OnlyOneWins()
    {
        var s = Service();
        var results = await Task.WhenAll(Enumerable.Range(0, 20)
            .Select(i => Task.Run(() => s.UploadAsync(A, 0, 1, Bytes(100, (byte)i), Ct))));

        Assert.Equal(1, results.Count(r => r.Status == UploadStatus.Stored));
        Assert.Equal(19, results.Count(r => r.Status == UploadStatus.Conflict));
        Assert.Equal(1, (await s.InfoAsync(A, Ct))!.Revision);
    }

    [Fact]
    public async Task TwoDevicesSavingFromTheSameRevision_OnlyOneWins()
    {
        var s = Service();
        await s.UploadAsync(A, 0, 1, Bytes(100), Ct);
        await s.UploadAsync(A, 1, 1, Bytes(100), Ct);
        await s.UploadAsync(A, 2, 1, Bytes(100), Ct);          // revision 3 now

        for (var round = 0; round < 50; round++)
        {
            var current = (await s.InfoAsync(A, Ct))!.Revision;
            var pair = await Task.WhenAll(
                Task.Run(() => s.UploadAsync(A, current, 1, Bytes(100, 1), Ct)),
                Task.Run(() => s.UploadAsync(A, current, 1, Bytes(100, 2), Ct)));

            Assert.Equal(1, pair.Count(r => r.Status == UploadStatus.Stored));
            Assert.Equal(1, pair.Count(r => r.Status == UploadStatus.Conflict));
            Assert.Equal(current + 1, (await s.InfoAsync(A, Ct))!.Revision);
        }
    }

    // ---------- one account never sees another's backup ----------

    [Fact]
    public async Task AccountsAreSeparate()
    {
        var s = Service();
        await s.UploadAsync(A, 0, 1, Bytes(100, 1), Ct);
        await s.UploadAsync(B, 0, 1, Bytes(150, 2), Ct);

        Assert.Equal(1, (await s.DownloadAsync(A, Ct))!.Data[0]);
        Assert.Equal(2, (await s.DownloadAsync(B, Ct))!.Data[0]);
        Assert.Equal(100, (await s.InfoAsync(A, Ct))!.SizeBytes);
        Assert.Equal(150, (await s.InfoAsync(B, Ct))!.SizeBytes);
    }

    [Fact]
    public async Task AccountB_CanNotOverwriteOrDeleteAccountA()
    {
        var s = Service();
        await s.UploadAsync(A, 0, 1, Bytes(100, 1), Ct);

        // B has no backup, so B's revision 1 is not A's revision 1.
        var attack = await s.UploadAsync(B, 1, 1, Bytes(100, 9), Ct);
        Assert.Equal(UploadStatus.Conflict, attack.Status);

        Assert.False(await s.DeleteAsync(B, Ct));
        Assert.Equal(1, (await s.DownloadAsync(A, Ct))!.Data[0]);
    }

    [Fact]
    public async Task AccountWithoutBackup_SeesNothingOfOthers()
    {
        var s = Service();
        await s.UploadAsync(A, 0, 1, Bytes(100), Ct);
        Assert.Null(await s.DownloadAsync(B, Ct));
        Assert.Null(await s.InfoAsync(B, Ct));
    }

    [Fact]
    public async Task Delete_RemovesOnlyThatAccountsBackup()
    {
        var s = Service();
        await s.UploadAsync(A, 0, 1, Bytes(100), Ct);
        await s.UploadAsync(B, 0, 1, Bytes(100), Ct);

        Assert.True(await s.DeleteAsync(A, Ct));
        Assert.Null(await s.InfoAsync(A, Ct));
        Assert.NotNull(await s.InfoAsync(B, Ct));

        // After deleting, the next backup starts again at revision 1.
        var fresh = await s.UploadAsync(A, 0, 1, Bytes(100), Ct);
        Assert.Equal(UploadStatus.Stored, fresh.Status);
        Assert.Equal(1, fresh.Revision);
    }

    // ---------- the account id comes from the token only ----------

    [Fact]
    public void UserId_IsReadFromTheTokenSubject()
    {
        var p = new ClaimsPrincipal(new ClaimsIdentity([new Claim("sub", A.ToString())]));
        Assert.Equal(A, BackupEndpoints.UserIdOf(p));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("not-a-guid")]
    [InlineData("00000000-0000-0000-0000-000000000000")]
    public void UserId_IsNullWhenTheTokenHasNoValidSubject(string? sub)
    {
        Claim[] claims = sub is null ? [] : [new Claim("sub", sub)];
        var p = new ClaimsPrincipal(new ClaimsIdentity(claims));
        Assert.Null(BackupEndpoints.UserIdOf(p));
    }

    [Fact]
    public void UserId_IgnoresOtherClaimsThatLookLikeAnId()
    {
        var p = new ClaimsPrincipal(new ClaimsIdentity([
            new Claim("user_id", B.ToString()), new Claim("userId", B.ToString())]));
        Assert.Null(BackupEndpoints.UserIdOf(p));
    }

    // ---------- limits and bad input ----------

    [Fact]
    public async Task TooLarge_IsRejected()
    {
        var s = Service(options: new BackupOptions { MaxBytes = 1000 });
        var r = await s.UploadAsync(A, 0, 1, Bytes(1001), Ct);
        Assert.Equal(UploadStatus.TooLarge, r.Status);
        Assert.Null(await s.InfoAsync(A, Ct));
    }

    [Fact]
    public async Task ExactlyTheLimit_IsAccepted()
    {
        var s = Service(options: new BackupOptions { MaxBytes = 1000 });
        Assert.Equal(UploadStatus.Stored, (await s.UploadAsync(A, 0, 1, Bytes(1000), Ct)).Status);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(1)]
    [InlineData(63)]
    public async Task TooSmallToBeARealBackup_IsRejected(int size)
    {
        var r = await Service().UploadAsync(A, 0, 1, Bytes(size), Ct);
        Assert.Equal(UploadStatus.TooSmall, r.Status);
    }

    [Theory]
    [InlineData(-1, 1)]
    [InlineData(null, 1)]
    [InlineData(0, 0)]
    [InlineData(0, -3)]
    [InlineData(0, null)]
    [InlineData(0, 101)]
    public async Task BadHeaders_AreRejected(int? expected, int? schema)
    {
        var r = await Service().UploadAsync(A, expected, schema, Bytes(100), Ct);
        Assert.Equal(UploadStatus.BadRequest, r.Status);
    }

    [Fact]
    public async Task EmptyAccountId_IsRejected()
    {
        var r = await Service().UploadAsync(Guid.Empty, 0, 1, Bytes(100), Ct);
        Assert.Equal(UploadStatus.BadRequest, r.Status);
    }

    // ---------- reading an upload body safely ----------

    [Fact]
    public async Task ReadLimited_ReturnsTheBody()
    {
        var data = Bytes(40_000, 5);
        var got = await BackupEndpoints.ReadLimited(new MemoryStream(data), 50_000, Ct);
        Assert.Equal(data, got);
    }

    [Fact]
    public async Task ReadLimited_StopsWhenTheBodyIsTooLong()
    {
        await Assert.ThrowsAsync<InvalidDataException>(() =>
            BackupEndpoints.ReadLimited(new MemoryStream(Bytes(1001)), 1000, Ct));
    }

    [Fact]
    public async Task ReadLimited_AcceptsABodyExactlyAtTheLimit()
    {
        var got = await BackupEndpoints.ReadLimited(new MemoryStream(Bytes(1000)), 1000, Ct);
        Assert.Equal(1000, got.Length);
    }
}
