using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace MindPal.Api.Data.Migrations
{
    /// <inheritdoc />
    public partial class AddUserBackups : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "user_backups",
                columns: table => new
                {
                    user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    revision = table.Column<int>(type: "integer", nullable: false),
                    schema_version = table.Column<short>(type: "smallint", nullable: false),
                    data = table.Column<byte[]>(type: "bytea", nullable: false),
                    size_bytes = table.Column<int>(type: "integer", nullable: false),
                    created_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: false, defaultValueSql: "now()"),
                    updated_at = table.Column<DateTime>(type: "timestamp with time zone", nullable: false, defaultValueSql: "now()")
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_user_backups", x => x.user_id);
                    table.CheckConstraint("ck_user_backups_revision", "revision >= 1");
                    table.CheckConstraint("ck_user_backups_schema", "schema_version >= 1");
                    table.CheckConstraint("ck_user_backups_size", "size_bytes BETWEEN 1 AND 16777216");
                    table.ForeignKey(
                        name: "FK_user_backups_users_user_id",
                        column: x => x.user_id,
                        principalTable: "users",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "user_backups");
        }
    }
}
