// dotnet-app — the last hop of the distributed trace chain:
//   csharp-app /chain/order/{id} -> python-app /api/dotnet -> dotnet-app /weatherforecast
// No tracing code here: the Datadog .NET tracer is injected by Single Step Instrumentation.
var builder = WebApplication.CreateBuilder(args);
var app = builder.Build();

var summaries = new[] { "Freezing", "Chilly", "Mild", "Warm", "Hot" };

app.MapGet("/", () => Results.Ok(new { service = "dotnet-app", status = "ok" }));

app.MapGet("/health", () => Results.Ok(new { status = "healthy" }));

app.MapGet("/weatherforecast", (ILogger<Program> logger) =>
{
    var forecast = Enumerable.Range(1, 5).Select(day => new
    {
        date = DateOnly.FromDateTime(DateTime.UtcNow.AddDays(day)),
        temperatureC = Random.Shared.Next(-10, 35),
        summary = summaries[Random.Shared.Next(summaries.Length)]
    }).ToArray();

    logger.LogInformation("Returning {Count} forecast entries", forecast.Length);
    return Results.Ok(forecast);
});

app.Run();
