# syntax=docker/dockerfile:1.7
# Minimal image. The Datadog tracer is injected at pod creation by Single Step
# Instrumentation (see helm/datadog-values.yaml -> apm.instrumentation.targets).

FROM mcr.microsoft.com/dotnet/sdk:8.0 AS build
WORKDIR /src
COPY DotnetApp.csproj ./
RUN dotnet restore
COPY . ./
RUN dotnet publish -c Release -o /app --no-restore /p:UseAppHost=false

FROM mcr.microsoft.com/dotnet/aspnet:8.0
WORKDIR /app
COPY --from=build /app ./
ENV ASPNETCORE_URLS=http://+:8080
EXPOSE 8080
# Built-in non-root user of the official .NET 8 images
USER app
ENTRYPOINT ["dotnet", "DotnetApp.dll"]
