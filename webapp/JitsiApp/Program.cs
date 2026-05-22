using JitsiApp.Services;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllersWithViews();
builder.Services.AddScoped<JitsiTokenService>();
builder.Services.AddSingleton<MeetingStore>();

// Read the Jitsi server origin from config so CORS works for both
// localhost and any LAN IP the user sets in appsettings.json / .env.
// Allow branding fetch from any Jitsi instance: localhost and configured LAN IP
var jitsiOrigin = builder.Configuration["Jitsi:Origin"] ?? "https://localhost:8443";
var jitsiPort   = builder.Configuration["Jitsi:Port"]   ?? "8443";
builder.Services.AddCors(o => o.AddPolicy("JitsiBranding", p =>
    p.SetIsOriginAllowed(origin =>
    {
        // Allow https://<any-host>:<jitsiPort>  e.g. localhost:8443 and 172.x.x.x:8443
        var uri = new Uri(origin);
        return uri.Scheme == "https" && uri.Port == int.Parse(jitsiPort);
    })
     .AllowAnyMethod()
     .AllowAnyHeader()));

var app = builder.Build();

if (!app.Environment.IsDevelopment())
{
    app.UseExceptionHandler("/Home/Error");
    app.UseHsts();
}

// Redirect LAN friends from HTTP → HTTPS so their browsers treat the page as
// a secure context and allow camera/microphone access.
// localhost stays on plain HTTP (no cert needed there, browsers treat it as secure).
app.Use(async (ctx, next) =>
{
    var host = ctx.Request.Host.Host;
    if (ctx.Request.Scheme == "http" && host != "localhost" && host != "127.0.0.1")
    {
        var httpsUrl = "https://" + host + ":5051" + ctx.Request.Path + ctx.Request.QueryString;
        ctx.Response.Redirect(httpsUrl, permanent: false);
        return;
    }
    await next();
});

app.UseCors("JitsiBranding");
app.UseRouting();
app.UseAuthorization();
app.MapStaticAssets();

app.MapControllerRoute(
    name: "default",
    pattern: "{controller=Meeting}/{action=Index}/{id?}")
    .WithStaticAssets();

app.Run();
