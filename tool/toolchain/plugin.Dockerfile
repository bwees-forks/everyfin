# What the plugin for Jellyfin is built and tested with: tool/setup.sh plugin. The packages from nuget.org that its lock
# files name are in here, so the rest needs no network. .NET 10 also builds for the older one that Jellyfin 10.11 runs on.
FROM mcr.microsoft.com/dotnet/sdk:10.0.405-alpine3.25@sha256:13358777d2b00b97ba6b357a97a16907f57a87c36755c8acc78870a0a12f367c
RUN apk add --no-cache zip
ENV NUGET_PACKAGES=/packages NUGET_XMLDOC_MODE=skip DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1 DOTNET_SKIP_WORKLOAD_INTEGRITY_CHECK=1
WORKDIR /plugin
COPY Directory.Build.props ./
COPY Everyfin/Everyfin.csproj Everyfin/packages.lock.json Everyfin/
COPY Everyfin.Tests/Everyfin.Tests.csproj Everyfin.Tests/packages.lock.json Everyfin.Tests/
RUN dotnet restore --locked-mode Everyfin.Tests && rm -r /plugin /root/.nuget
