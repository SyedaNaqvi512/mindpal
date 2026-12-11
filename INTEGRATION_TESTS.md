# Integration tests (Part 14c)

They start the real API against a real PostgreSQL server. Each test class gets
its own throwaway database, deleted at the end.

One-time setup:
    cd backend\MindPal.Api.Tests
    dotnet add package Microsoft.AspNetCore.Mvc.Testing --version 10.0.12

Run (PowerShell), using your local PostgreSQL user:
    $env:MINDPAL_TEST_DB = "Host=localhost;Username=postgres;Password=YOUR_PASSWORD;Database=postgres"
    dotnet test

Without MINDPAL_TEST_DB the integration tests are skipped and the unit tests still run.
In GitHub Actions the workflow starts a PostgreSQL service and sets the variable.
