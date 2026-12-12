using MindPal.Api.Services;
using Npgsql;

namespace MindPal.Api.Tests;

public class DatabaseUrlTests
{
    [Fact]
    public void AKeyValueStringIsReturnedUnchanged()
    {
        const string cs = "Host=localhost;Port=5432;Database=mindpal;Username=u;Password=p";
        Assert.Equal(cs, DatabaseUrl.ToNpgsql(cs));
    }

    [Fact]
    public void AHostedUrlBecomesAnEncryptedConnection()
    {
        var cs = new NpgsqlConnectionStringBuilder(
            DatabaseUrl.ToNpgsql("postgres://mindpal_user:s3cret@dpg-abc.oregon-postgres.render.com/mindpal_db"));
        Assert.Equal("dpg-abc.oregon-postgres.render.com", cs.Host);
        Assert.Equal(5432, cs.Port);
        Assert.Equal("mindpal_user", cs.Username);
        Assert.Equal("s3cret", cs.Password);
        Assert.Equal("mindpal_db", cs.Database);
        Assert.Equal(SslMode.Require, cs.SslMode);
    }

    [Fact]
    public void ThePortAndSpecialCharactersInThePasswordAreKept()
    {
        var cs = new NpgsqlConnectionStringBuilder(
            DatabaseUrl.ToNpgsql("postgresql://me:p%40ss%3Aw%2Frd@db.example.com:6543/app"));
        Assert.Equal(6543, cs.Port);
        Assert.Equal("p@ss:w/rd", cs.Password);
    }

    [Fact]
    public void ALocalUrlDoesNotForceEncryption()
    {
        var cs = new NpgsqlConnectionStringBuilder(
            DatabaseUrl.ToNpgsql("postgres://u:p@localhost/dev"));
        Assert.Equal(SslMode.Prefer, cs.SslMode);
    }

    [Fact]
    public void ABrokenUrlIsRefusedWithoutShowingItsContent()
    {
        var ex = Assert.Throws<InvalidOperationException>(() => DatabaseUrl.ToNpgsql("postgres://"));
        Assert.DoesNotContain("postgres://", ex.Message);
    }
}
