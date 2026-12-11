# MindPal security audit (Week 10)

Method: static review of the API source, dependency scans, automated tests.
Scope: backend/MindPal.Api (ASP.NET Core, .NET 10), Flutter app, admin portal.

| OWASP 2021 | What MindPal does | Status |
|---|---|---|
| A01 Broken access control | Every data route has `RequireAuthorization()`; admin routes use the `admin` role policy; backups are read and written by the `sub` claim of the token only; suspended or deleted accounts are rejected on every request (`OnTokenValidated`) | Pass |
| A02 Cryptographic failures | Passwords: bcrypt, work factor 12. Refresh tokens stored as hashes. Backups: AES-256-GCM, key never leaves the phone. JWT key must be 32+ bytes or the API refuses to start | Pass |
| A03 Injection | No raw SQL anywhere (`FromSql`/`ExecuteSql` not used); all queries go through EF Core parameters; request body limited to 20 KB; passwords and fields validated on the server | Pass |
| A04 Insecure design | Rate limits per IP or user on login, register, reflect, backup, admin; account lockout after 5 failures; code attempts capped; refresh-token rotation with reuse detection | Pass |
| A05 Security misconfiguration | Error replies carry no stack trace; OpenAPI only in Development; CORS limited to the admin portal. **Gap found: no security headers.** Fixed by `SecurityHeaders.cs` | Fixed |
| A06 Vulnerable components | `dotnet list package --vulnerable --include-transitive` and `flutter pub outdated` in CI and below | See scan results |
| A07 Authentication failures | Timing-safe login (dummy hash), generic "invalid credentials", email verification, 15 min lockout | Pass |
| A08 Integrity failures | Backup file is authenticated (GCM tag over header and data); restore rejects tampering; CI runs on every PR | Pass |
| A09 Logging and monitoring | Unhandled errors counted and logged; admin dashboard shows error rate and safety flags | Pass |
| A10 SSRF | The server only calls fixed hosts (Gemini, Google keys, Brevo); no user-supplied URLs | Pass |

## Known limits (honest)
- Endpoint code (`AuthEndpoints`, `Program.cs`) has no automated integration tests; it was checked by review and by the manual server checks of Part 13 (401, isolation, 409, 413, 429).
- `ForwardedHeaders` trusts the proxy header because the API runs behind Render. Only the last hop is used (`ForwardLimit` = 1), so a spoofed header does not change the client address.
- Access tokens cannot be revoked before they expire (short lifetime instead).
