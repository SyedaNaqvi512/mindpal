# Builds the MindPal API for a host such as Render. Build context: the backend folder.
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY MindPal.Api/MindPal.Api.csproj MindPal.Api/
RUN dotnet restore MindPal.Api/MindPal.Api.csproj
COPY MindPal.Api/ MindPal.Api/
RUN dotnet publish MindPal.Api/MindPal.Api.csproj -c Release -o /app --no-restore

FROM mcr.microsoft.com/dotnet/aspnet:10.0
WORKDIR /app
COPY --from=build /app .
# Render sends traffic to port 10000 by default.
ENV ASPNETCORE_URLS=http://+:10000 \
    ASPNETCORE_ENVIRONMENT=Production \
    DOTNET_gcServer=0
EXPOSE 10000
USER app
ENTRYPOINT ["dotnet", "MindPal.Api.dll"]
