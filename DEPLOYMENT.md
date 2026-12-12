# MindPal deployment settings

Never put any of these values in the repository. Set them in the host's
"Environment" page. Names use two underscores where the code uses a colon.

| Setting | Value |
|---|---|
| ConnectionStrings__MindPal | the database URL from the host (internal URL if the API and database are in the same region) |
| Jwt__Key | a new random value of 32 or more characters (do not reuse the local one) |
| Database__MigrateOnStart | true (creates or updates the tables when the API starts) |
| Gemini__ApiKey | your Gemini key |
| Gemini__Model | same model as the local setting |
| Google__ClientId | the Web client id |
| Email__Provider | Brevo |
| Email__Brevo__ApiKey | your Brevo key |
| Email__Brevo__SenderEmail | the verified sender address |
| Admin__Email, Admin__Password | the first admin (a new strong password) |
| Cors__AdminOrigins | the portal address, for example https://mindpal-admin.vercel.app |
| ASPNETCORE_ENVIRONMENT | Production (already set by the Dockerfile) |

Optional: ForwardedHeaders__ForwardLimit (default 1). Raise it to 2 only if the
check in step "Rate limit address" shows every user sharing one address.

Check after deploying:
    curl.exe -i https://YOUR-API.onrender.com/health
    curl.exe -i https://YOUR-API.onrender.com/health/db
