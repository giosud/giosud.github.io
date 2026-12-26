using BandApp;
using BandApp.Services;
using Microsoft.AspNetCore.Components.Authorization;
using Microsoft.AspNetCore.Components.Web;
using Microsoft.AspNetCore.Components.WebAssembly.Hosting;

var builder = WebAssemblyHostBuilder.CreateDefault(args);
builder.RootComponents.Add<App>("#app");
builder.RootComponents.Add<HeadOutlet>("head::after");

var supabaseUrl = builder.Configuration["Supabase:Url"]
    ?? throw new InvalidOperationException("Manca Supabase:Url in wwwroot/appsettings.json");
var supabaseKey = builder.Configuration["Supabase:PublishableKey"]
    ?? throw new InvalidOperationException("Manca Supabase:PublishableKey in wwwroot/appsettings.json");

builder.Services.AddSingleton<LocalStorageSessionHandler>();
builder.Services.AddSingleton(sp => new Supabase.Client(supabaseUrl, supabaseKey, new Supabase.SupabaseOptions
{
    AutoRefreshToken = true,
    AutoConnectRealtime = false,
    SessionHandler = sp.GetRequiredService<LocalStorageSessionHandler>(),
}));

builder.Services.AddAuthorizationCore();
builder.Services.AddCascadingAuthenticationState();
builder.Services.AddSingleton<SupabaseAuthStateProvider>();
builder.Services.AddSingleton<AuthenticationStateProvider>(sp => sp.GetRequiredService<SupabaseAuthStateProvider>());
builder.Services.AddScoped<BandService>();
builder.Services.AddScoped<SchoolService>();
builder.Services.AddScoped<BandContext>();
builder.Services.AddScoped<BandFeed>();
builder.Services.AddSingleton<PendingInvite>();
builder.Services.AddSingleton<PendingPdf>();
builder.Services.AddSingleton<PendingRecovery>();
builder.Services.AddScoped<PdfTools>();
builder.Services.AddScoped<OfflineParts>();
builder.Services.AddScoped<BrowserTime>();
builder.Services.AddScoped<PushService>();
builder.Services.AddScoped<NewsService>();

var host = builder.Build();

// Ripristina la sessione salvata (se presente) prima di mostrare l'app
var supabase = host.Services.GetRequiredService<Supabase.Client>();
// (con un limite di tempo: se la rete non risponde l'app parte comunque, senza sessione ripristinata)
try
{
    var init = supabase.InitializeAsync();
    if (await Task.WhenAny(init, Task.Delay(TimeSpan.FromSeconds(10))) == init) await init;
    else Console.WriteLine("Avvio Supabase: nessuna risposta entro 10 secondi, si prosegue.");
}
catch (Exception ex) { Console.WriteLine($"Avvio Supabase: {ex.Message}"); }

// Arrivo dal link di conferma email: la sessione è nel frammento dell'indirizzo (#access_token=...)
var js = (Microsoft.JSInterop.IJSInProcessRuntime)host.Services.GetRequiredService<Microsoft.JSInterop.IJSRuntime>();
var href = js.Invoke<string>("eval", "window.location.href");
if (href.Contains("access_token="))
{
    try { await supabase.Auth.GetSessionFromUrl(new Uri(href), true); }
    catch (Exception ex) { Console.WriteLine($"Conferma email: {ex.Message}"); }
    // link di recupero password: la pagina iniziale porta alla scelta della nuova password
    if (href.Contains("type=recovery")) host.Services.GetRequiredService<PendingRecovery>().Active = true;
    js.Invoke<object?>("history.replaceState", null, "", href.Split('#')[0]);
}
host.Services.GetRequiredService<SupabaseAuthStateProvider>();

await host.RunAsync();
