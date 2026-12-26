using System.Text.Json.Serialization;
using Supabase.Postgrest.Attributes;
using Supabase.Postgrest.Models;

namespace BandApp.Models;

[Table("profiles")]
public class Profile : BaseModel
{
    [PrimaryKey("id", true)] public Guid Id { get; set; }
    [Column("full_name")] public string FullName { get; set; } = "";
    [Column("phone")] public string? Phone { get; set; }
    [Column("avatar_url")] public string? AvatarUrl { get; set; }
}

[Table("bands")]
public class Band : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("name")] public string Name { get; set; } = "";
    [Column("logo_url")] public string? LogoUrl { get; set; }
    [Column("created_by", ignoreOnInsert: true, ignoreOnUpdate: true)] public Guid CreatedBy { get; set; }
    [Column("youtube_url")] public string? YoutubeUrl { get; set; }
    [Column("instagram_url")] public string? InstagramUrl { get; set; }
    [Column("facebook_url")] public string? FacebookUrl { get; set; }
    [Column("website_url")] public string? WebsiteUrl { get; set; }
    [Column("twitter_url")] public string? TwitterUrl { get; set; }
    [Column("description")] public string? Description { get; set; }
    [Column("address_lat")] public double? AddressLat { get; set; }
    [Column("address_lon")] public double? AddressLon { get; set; }
    [Column("rehearsal_address")] public string? RehearsalAddress { get; set; }
    [Column("email")] public string? Email { get; set; }
    [Column("phone")] public string? Phone { get; set; }
    [Column("lock_member_instruments")] public bool LockMemberInstruments { get; set; }
    /// <summary>I membri scelgono la sola voce "Percussioni". Si cambia con set_group_percussion, non salvando la banda.</summary>
    [Column("group_percussion", ignoreOnInsert: true, ignoreOnUpdate: true)] public bool GroupPercussion { get; set; }
}

[Table("band_codes")]
public class BandCodes : BaseModel
{
    [PrimaryKey("band_id", true)] public Guid BandId { get; set; }
    [Column("member_code")] public string MemberCode { get; set; } = "";
    [Column("reinforcement_code")] public string ReinforcementCode { get; set; } = "";
}

[Table("my_bands")]
public class MyBand : BaseModel
{
    [PrimaryKey("id", true)] public Guid Id { get; set; }
    [Column("name")] public string Name { get; set; } = "";
    [Column("logo_url")] public string? LogoUrl { get; set; }
    [Column("member_id")] public Guid MemberId { get; set; }
    [Column("role")] public string Role { get; set; } = "";
}

[Table("instruments")]
public class Instrument : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("band_id")] public Guid BandId { get; set; }
    [Column("name")] public string Name { get; set; } = "";
    [Column("aliases")] public List<string> Aliases { get; set; } = new();
    [Column("sort_order")] public int SortOrder { get; set; }
    [Column("icon")] public string? Icon { get; set; }
    [Column("parts")] public int Parts { get; set; } = 1;
    [Column("family")] public string Family { get; set; } = Families.Other;
    /// <summary>La voce unica "Percussioni": non è uno strumento vero e non ha mai pagine.</summary>
    [Column("is_group", ignoreOnInsert: true, ignoreOnUpdate: true)] public bool IsGroup { get; set; }
}

[Table("instrument_catalog")]
public class CatalogInstrument : BaseModel
{
    [PrimaryKey("name", true)] public string Name { get; set; } = "";
    [Column("family")] public string Family { get; set; } = "";
    [Column("aliases")] public List<string> Aliases { get; set; } = new();
    [Column("icon")] public string Icon { get; set; } = "generico";
    [Column("parts")] public int Parts { get; set; } = 1;
    [Column("sort_order")] public int SortOrder { get; set; }
}

public static class Families
{
    public const string Woodwinds = "legni";
    public const string Brass = "ottoni";
    public const string Percussion = "percussioni";
    public const string Strings = "archi";
    public const string Keyboards = "tastiere";
    public const string Other = "altro";

    /// <summary>Famiglie nell'ordine in cui compaiono in ogni elenco.</summary>
    public static readonly (string Key, string Label)[] All =
    {
        (Woodwinds, "Legni"),
        (Brass, "Ottoni"),
        (Percussion, "Percussioni"),
        (Strings, "Archi e corde"),
        (Keyboards, "Tastiere"),
        (Other, "Altri"),
    };

    public static string Label(string key) => All.FirstOrDefault(x => x.Key == key).Label ?? key;

    public static int Order(string key) => Array.FindIndex(All, x => x.Key == key) is var i and >= 0 ? i : All.Length;
}

/// <summary>Ordine alfabetico dei nomi di strumento, con i numeri "naturali" (Clarinetto 2 prima di Clarinetto 10).</summary>
public static class InstrumentSort
{
    private static readonly System.Globalization.CultureInfo It = new("it-IT");

    public static (string Base, int Number) Key(string name)
    {
        var t = (name ?? "").Trim();
        var i = t.Length;
        while (i > 0 && char.IsDigit(t[i - 1])) i--;
        if (i < t.Length && i > 0 && t[i - 1] == ' ' && int.TryParse(t[i..], out var n))
            return (t[..(i - 1)].Trim(), n);
        return (t, 0);
    }

    public static int Compare(string? a, string? b)
    {
        var (ab, an) = Key(a ?? "");
        var (bb, bn) = Key(b ?? "");
        var c = string.Compare(ab, bb, It, System.Globalization.CompareOptions.IgnoreCase);
        return c != 0 ? c : an.CompareTo(bn);
    }

    /// <summary>Raggruppa per famiglia (nell'ordine delle famiglie) e ordina i nomi alfabeticamente in ciascun gruppo.</summary>
    public static List<(string Family, List<T> Items)> ByFamily<T>(IEnumerable<T> items, Func<T, string> family, Func<T, string> name) =>
        items.GroupBy(family)
             .OrderBy(g => Families.Order(g.Key))
             .Select(g => (g.Key, g.OrderBy(x => name(x), Comparer<string>.Create(Compare)).ToList()))
             .ToList();
}

[Table("pieces")]
public class Piece : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("band_id")] public Guid BandId { get; set; }
    [Column("title")] public string Title { get; set; } = "";
    [Column("composer")] public string? Composer { get; set; }
    [Column("tags")] public List<string> Tags { get; set; } = new();
    [Column("youtube_url")] public string? YoutubeUrl { get; set; }
    [Column("share_mode")] public string ShareMode { get; set; } = ShareModes.Events;
    [Column("created_at", ignoreOnInsert: true, ignoreOnUpdate: true)] public DateTime CreatedAt { get; set; }

    /// <summary>Identificativo del video, se l'indirizzo è un link YouTube riconoscibile.</summary>
    public static string? YoutubeId(string? url)
    {
        if (string.IsNullOrWhiteSpace(url)) return null;
        var t = url.Trim();
        if (!t.Contains("://")) t = "https://" + t;
        if (!Uri.TryCreate(t, UriKind.Absolute, out var u)) return null;
        var host = u.Host.ToLowerInvariant();
        string? id = null;
        if (host is "youtu.be" or "www.youtu.be") id = u.AbsolutePath.Trim('/').Split('/')[0];
        else if (host.EndsWith("youtube.com") || host.EndsWith("youtube-nocookie.com"))
        {
            var parts = u.AbsolutePath.Trim('/').Split('/');
            if (parts.Length >= 2 && parts[0] is "embed" or "shorts" or "live" or "v") id = parts[1];
            else
            {
                var q = System.Web.HttpUtility.ParseQueryString(u.Query);
                id = q["v"];
            }
        }
        return id is { Length: >= 6 and <= 20 } && id.All(c => char.IsLetterOrDigit(c) || c is '-' or '_') ? id : null;
    }

    // metodo e non proprietà: il client Supabase invierebbe una proprietà pubblica come colonna
    public string? GetThumbnail() => YoutubeId(YoutubeUrl) is { } id ? $"https://img.youtube.com/vi/{id}/mqdefault.jpg" : null;
}

public static class ShareModes
{
    public const string Events = "events";
    public const string All = "all";
    public const string None = "none";

    public static readonly (string Key, string Label)[] Options =
    {
        (Events, "Collegato a un evento (fino alla sua conclusione)"),
        (All, "Tutti i membri"),
        (None, "Solo chi gestisce il repertorio"),
    };
}

[Table("piece_files")]
public class PieceFile : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("piece_id")] public Guid PieceId { get; set; }
    [Column("band_id", ignoreOnInsert: true, ignoreOnUpdate: true)] public Guid BandId { get; set; }
    [Column("name")] public string Name { get; set; } = "";
    [Column("storage_path")] public string StoragePath { get; set; } = "";
    [Column("size_bytes")] public long? SizeBytes { get; set; }
    /// <summary>Rotazione delle pagine in gradi orari (chiave = numero di pagina, da 1).</summary>
    [Column("page_rotations")] public Dictionary<string, int> PageRotations { get; set; } = new();

    public int RotationOf(int page) => PageRotations.TryGetValue(page.ToString(), out var d) ? d : 0;
}

[Table("piece_parts")]
public class PiecePart : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("piece_id")] public Guid PieceId { get; set; }
    [Column("band_id", ignoreOnInsert: true, ignoreOnUpdate: true)] public Guid BandId { get; set; }
    [Column("instrument_id")] public Guid InstrumentId { get; set; }
    [Column("file_id")] public Guid? FileId { get; set; }
    [Column("page_from")] public int? PageFrom { get; set; }
    [Column("page_to")] public int? PageTo { get; set; }
}

[Table("band_members")]
public class BandMember : BaseModel
{
    [PrimaryKey("id", true)] public Guid Id { get; set; }
    [Column("band_id", ignoreOnUpdate: true)] public Guid BandId { get; set; }
    [Column("user_id", ignoreOnUpdate: true)] public Guid UserId { get; set; }
    [Column("role")] public string Role { get; set; } = Roles.Member;
    [Column("section")] public string? Section { get; set; }
}

[Table("band_member_details")]
public class MemberDetail : BaseModel
{
    [PrimaryKey("id", true)] public Guid Id { get; set; }
    [Column("band_id")] public Guid BandId { get; set; }
    [Column("user_id")] public Guid UserId { get; set; }
    [Column("role")] public string Role { get; set; } = "";
    [Column("section")] public string? Section { get; set; }
    [Column("full_name")] public string FullName { get; set; } = "";
    [Column("phone")] public string? Phone { get; set; }
    [Column("primary_instrument")] public string? PrimaryInstrument { get; set; }
    [Column("instruments")] public string? Instruments { get; set; }
    [Column("primary_icon")] public string? PrimaryIcon { get; set; }
    [Column("avatar_url")] public string? AvatarUrl { get; set; }
}

[Table("member_instruments")]
public class MemberInstrument : BaseModel
{
    [PrimaryKey("member_id", true)] public Guid MemberId { get; set; }
    [PrimaryKey("instrument_id", true)] public Guid InstrumentId { get; set; }
    [Column("is_primary")] public bool IsPrimary { get; set; }
    [Column("part")] public int? Part { get; set; }
}

[Table("permission_profiles")]
public class PermissionProfile : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("band_id")] public Guid BandId { get; set; }
    [Column("name")] public string Name { get; set; } = "";
    [Column("description")] public string? Description { get; set; }
    [Column("default_for_role", ignoreOnInsert: true, ignoreOnUpdate: true)] public string? DefaultForRole { get; set; }
}

[Table("profile_permissions")]
public class ProfilePermission : BaseModel
{
    [PrimaryKey("profile_id", true)] public Guid ProfileId { get; set; }
    [PrimaryKey("feature", true)] public string Feature { get; set; } = "";
    [Column("level")] public int Level { get; set; }
}

[Table("member_profiles")]
public class MemberProfile : BaseModel
{
    [PrimaryKey("member_id", true)] public Guid MemberId { get; set; }
    [PrimaryKey("profile_id", true)] public Guid ProfileId { get; set; }
}

[Table("member_permissions")]
public class MemberPermission : BaseModel
{
    [PrimaryKey("member_id", true)] public Guid MemberId { get; set; }
    [PrimaryKey("feature", true)] public string Feature { get; set; } = "";
    [Column("level")] public int Level { get; set; }
}

/// <summary>Risposta di invite_info.</summary>
public class InviteInfo
{
    [JsonPropertyName("band_name")] public string BandName { get; set; } = "";
    [JsonPropertyName("role")] public string Role { get; set; } = "";
}

/// <summary>Strumento scelto da un membro, con la parte (1, 2, 3...) se lo strumento ne ha più di una.</summary>
public class InstrumentChoice
{
    [JsonPropertyName("instrument_id")] public Guid InstrumentId { get; set; }
    [JsonPropertyName("part")] public int? Part { get; set; }
}

public static class InstrumentIcons
{
    /// <summary>Tutte le icone disponibili, in ordine alfabetico.</summary>
    public static readonly (string Key, string Label)[] All = new (string, string)[]
    {
        ("arpa", "Arpa"), ("armonica", "Armonica"), ("bacchetta", "Bacchetta (direttore)"), ("banjo", "Banjo"),
        ("basso-elettrico", "Basso elettrico"), ("batteria", "Batteria"), ("bongo", "Bongo"), ("campane", "Campane tubolari"),
        ("campanaccio", "Campanaccio"), ("castagnette", "Castagnette"), ("chitarra", "Chitarra"),
        ("chitarra-elettrica", "Chitarra elettrica"), ("claves", "Claves"), ("clarinetto", "Clarinetto"),
        ("clarinetto-basso", "Clarinetto basso"), ("contrabbasso", "Contrabbasso"), ("cornamusa", "Cornamusa"),
        ("corno", "Corno"), ("euphonium", "Euphonium"), ("fagotto", "Fagotto"), ("fisarmonica", "Fisarmonica"),
        ("flauto", "Flauto"), ("flauto-dolce", "Flauto dolce"), ("flicorno", "Flicorno"), ("glockenspiel", "Glockenspiel"),
        ("gong", "Gong"), ("grancassa", "Grancassa"), ("mandolino", "Mandolino"), ("maracas", "Maracas"),
        ("oboe", "Oboe"), ("organo", "Organo"), ("ottavino", "Ottavino"), ("pianoforte", "Pianoforte"), ("piatti", "Piatti"),
        ("sax", "Sax"), ("sax-soprano", "Sax soprano"), ("tamburello", "Tamburello"), ("tamburo", "Tamburo"),
        ("timpani", "Timpani"), ("triangolo", "Triangolo"), ("tromba", "Tromba"), ("trombone", "Trombone"),
        ("tuba", "Tuba"), ("vibrafono", "Vibrafono"), ("viola", "Viola"), ("violino", "Violino"),
        ("violoncello", "Violoncello"), ("voce", "Voce"), ("xilofono", "Xilofono"), ("generico", "Generico"),
    };

    public static string Url(string? key) =>
        $"img/strumenti/{(All.Any(x => x.Key == key) ? key : "generico")}.svg";
}

/// <summary>Riga restituita da my_permissions e member_effective_permissions.</summary>
public class FeatureLevel
{
    [JsonPropertyName("feature")] public string Feature { get; set; } = "";
    [JsonPropertyName("level")] public int Level { get; set; }
}

public static class Roles
{
    public const string Admin = "admin";
    public const string Member = "member";
    public const string Reinforcement = "reinforcement";

    public static string Label(string role) => role switch
    {
        Admin => "Amministratore",
        Member => "Membro",
        Reinforcement => "Rinforzo",
        _ => role
    };
}

public static class Features
{
    public const string Band = "band";
    public const string Members = "members";
    public const string Instruments = "instruments";
    public const string Events = "events";
    public const string Attendance = "attendance";
    public const string Board = "board";
    public const string Repertoire = "repertoire";
    public const string Uniforms = "uniforms";
    public const string Polls = "polls";
    public const string Inventory = "inventory";
    public const string School = "school";
    public const string Grades = "grades";

    /// <summary>Funzionalità dell'app, nell'ordine in cui compaiono nei permessi.</summary>
    public static readonly (string Key, string Label)[] All =
    {
        (Band, "Informazioni"),
        (Members, "Membri"),
        (Instruments, "Strumenti"),
        (Repertoire, "Repertorio"),
        (Events, "Eventi"),
        (Attendance, "Presenze"),
        (Board, "Bacheca"),
        (Uniforms, "Divise"),
        (Polls, "Sondaggi"),
        (Inventory, "Inventario"),
        (School, "Scuola"),
        (Grades, "Valutazioni"),
    };

    public static string LevelLabel(int level) => level switch
    {
        2 => "Gestione",
        1 => "Lettura",
        _ => "Nessuno"
    };
}

public static class EventKinds
{
    public const string Rehearsal = "rehearsal";
    public const string Concert = "concert";
    public const string Service = "service";

    public static readonly (string Key, string Label)[] All =
    {
        (Rehearsal, "Prova"),
        (Concert, "Concerto"),
        (Service, "Servizio"),
    };

    public static string Label(string kind) => All.FirstOrDefault(x => x.Key == kind).Label ?? kind;
}

public static class EventResponses
{
    public const string Going = "going";
    public const string Declined = "declined";
}

[Table("events")]
public class BandEvent : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("band_id")] public Guid BandId { get; set; }
    [Column("kind")] public string Kind { get; set; } = EventKinds.Rehearsal;
    [Column("title")] public string Title { get; set; } = "";
    [Column("starts_at")] public DateTimeOffset StartsAt { get; set; }
    [Column("ends_at")] public DateTimeOffset EndsAt { get; set; }
    [Column("location")] public string? Location { get; set; }
    [Column("notes")] public string? Notes { get; set; }
    [Column("series_id")] public Guid? SeriesId { get; set; }
    /// <summary>Anticipi dei promemoria automatici, in minuti prima dell'inizio.</summary>
    [Column("reminders")] public List<int> Reminders { get; set; } = new();
    /// <summary>Divisa dell'evento (facoltativa, mai per le prove).</summary>
    [Column("uniform_id")] public Guid? UniformId { get; set; }
}

[Table("event_members")]
public class EventMember : BaseModel
{
    [PrimaryKey("event_id", true)] public Guid EventId { get; set; }
    [PrimaryKey("member_id", true)] public Guid MemberId { get; set; }
    [Column("band_id")] public Guid BandId { get; set; }
    [Column("response")] public string Response { get; set; } = EventResponses.Going;
    [Column("attended")] public bool? Attended { get; set; }
    [Column("attended_at")] public DateTimeOffset? AttendedAt { get; set; }
    [Column("check_in")] public string? CheckIn { get; set; }
    [Column("marked_by")] public Guid? MarkedBy { get; set; }
}

[Table("event_pieces")]
public class EventPiece : BaseModel
{
    [PrimaryKey("event_id", true)] public Guid EventId { get; set; }
    [PrimaryKey("piece_id", true)] public Guid PieceId { get; set; }
    [Column("band_id")] public Guid BandId { get; set; }
    [Column("position")] public int Position { get; set; }
}

[Table("event_notices")]
public class EventNotice : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("event_id")] public Guid EventId { get; set; }
    [Column("band_id")] public Guid BandId { get; set; }
    [Column("kind")] public string Kind { get; set; } = "updated";
    [Column("changes")] public string? Changes { get; set; }
    [Column("audience")] public string Audience { get; set; } = "all";
    [Column("target_members")] public List<Guid>? TargetMembers { get; set; }
}

[Table("event_series")]
public class EventSeries : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("band_id")] public Guid BandId { get; set; }
    [Column("kind")] public string Kind { get; set; } = EventKinds.Rehearsal;
    [Column("title")] public string Title { get; set; } = "";
    [Column("location")] public string? Location { get; set; }
    [Column("notes")] public string? Notes { get; set; }
    /// <summary>1 = lunedì ... 7 = domenica</summary>
    [Column("weekday")] public int Weekday { get; set; }
    /// <summary>Orario "HH:mm" o "HH:mm:ss", nel fuso della ricorrenza.</summary>
    [Column("start_time")] public string StartTime { get; set; } = "21:00";
    [Column("end_time")] public string EndTime { get; set; } = "23:00";
    [Column("tz")] public string Tz { get; set; } = "Europe/Rome";
    [Column("active")] public bool Active { get; set; } = true;
    [Column("reminders")] public List<int> Reminders { get; set; } = new();

    /// <summary>Orario da mostrare. È un metodo perché le proprietà dei modelli vengono inviate a Supabase come colonne.</summary>
    public string TimeRange() => $"{StartTime[..5]}–{EndTime[..5]}";
}

public class CheckInResult
{
    [System.Text.Json.Serialization.JsonPropertyName("event_id")] public Guid EventId { get; set; }
    [System.Text.Json.Serialization.JsonPropertyName("band_id")] public Guid BandId { get; set; }
    [System.Text.Json.Serialization.JsonPropertyName("title")] public string Title { get; set; } = "";
    [System.Text.Json.Serialization.JsonPropertyName("starts_at")] public DateTimeOffset StartsAt { get; set; }
}

[Table("notifications")]
public class AppNotification : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("band_id")] public Guid BandId { get; set; }
    [Column("event_id")] public Guid? EventId { get; set; }
    [Column("piece_id")] public Guid? PieceId { get; set; }
    /// <summary>Avviso della bacheca a cui si riferisce la notifica.</summary>
    [Column("post_id")] public Guid? PostId { get; set; }
    /// <summary>Sondaggio a cui si riferisce la notifica.</summary>
    [Column("poll_id")] public Guid? PollId { get; set; }
    /// <summary>Oggetto dell'inventario a cui si riferisce la notifica.</summary>
    [Column("inventory_item_id")] public Guid? InventoryItemId { get; set; }
    /// <summary>Notifica della scuola di musica, con la lezione se ce n'è una.</summary>
    [Column("is_school")] public bool IsSchool { get; set; }
    [Column("school_lesson_id")] public Guid? SchoolLessonId { get; set; }
    [Column("title")] public string Title { get; set; } = "";
    [Column("body")] public string? Body { get; set; }
    [Column("created_at")] public DateTimeOffset CreatedAt { get; set; }
    [Column("read_at")] public DateTimeOffset? ReadAt { get; set; }
}

[Table("push_subscriptions")]
public class PushSubscriptionRow : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("endpoint")] public string Endpoint { get; set; } = "";
}

[Table("part_requests")]
public class PartRequest : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("band_id", ignoreOnUpdate: true)] public Guid BandId { get; set; }
    [Column("piece_id", ignoreOnUpdate: true)] public Guid PieceId { get; set; }
    [Column("instrument_id", ignoreOnUpdate: true)] public Guid InstrumentId { get; set; }
    [Column("member_id", ignoreOnUpdate: true)] public Guid MemberId { get; set; }
    [Column("status")] public string Status { get; set; } = "open";
    [Column("created_at", ignoreOnInsert: true, ignoreOnUpdate: true)] public DateTimeOffset CreatedAt { get; set; }
}


/// <summary>Una parte della divisa (cappello, giacca...) con un'indicazione facoltativa.</summary>
public class UniformPart
{
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("detail")] public string? Detail { get; set; }
    /// <summary>Colore principale del capo, "#rrggbb" (facoltativo).</summary>
    [JsonPropertyName("color")] public string? Color { get; set; }
    /// <summary>Colore dei dettagli del capo, "#rrggbb" (facoltativo).</summary>
    [JsonPropertyName("accent")] public string? Accent { get; set; }

    /// <summary>Parti più comuni, proposte quando si compone una divisa.</summary>
    public static readonly string[] Suggestions =
    {
        "Cappello", "Giacca", "Giubbotto", "Camicia", "Polo", "Cravatta", "Pantaloni", "Tubolari", "Cintura", "Scarpe", "Calze", "Guanti",
        "Fascia", "Cordone", "Spilla o stemma", "Accessori",
    };
}

[Table("uniforms")]
public class Uniform : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("band_id")] public Guid BandId { get; set; }
    [Column("name")] public string Name { get; set; } = "";
    [Column("occasion")] public string? Occasion { get; set; }
    [Column("notes")] public string? Notes { get; set; }
    [Column("photo_url")] public string? PhotoUrl { get; set; }
    [Column("parts")] public List<UniformPart> Parts { get; set; } = new();

    /// <summary>Le prime parti, per le righe dell'elenco ("Cappello, giacca, camicia, +2").</summary>
    public string Summary(int max = 4)
    {
        var names = Parts.Select(p => p.Name).Where(n => !string.IsNullOrWhiteSpace(n)).ToList();
        if (names.Count == 0) return "Nessuna parte indicata";
        var shown = string.Join(", ", names.Take(max));
        return names.Count > max ? $"{shown}, +{names.Count - max}" : shown;
    }
}


[Table("polls")]
public class Poll : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("band_id")] public Guid BandId { get; set; }
    [Column("question")] public string Question { get; set; } = "";
    [Column("multiple")] public bool Multiple { get; set; }
    [Column("anonymous")] public bool Anonymous { get; set; }
    [Column("results_visible")] public bool ResultsVisible { get; set; }
    [Column("closes_at")] public DateTimeOffset? ClosesAt { get; set; }
    [Column("closed_at")] public DateTimeOffset? ClosedAt { get; set; }
    [Column("author_member_id")] public Guid? AuthorMemberId { get; set; }
    [Column("created_at", ignoreOnInsert: true, ignoreOnUpdate: true)] public DateTimeOffset CreatedAt { get; set; }

    /// <summary>Chiuso a mano o scaduto.</summary>
    public bool IsClosed(DateTimeOffset now) => ClosedAt is not null || (ClosesAt is { } c && c <= now);
}

[Table("poll_options")]
public class PollOption : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("poll_id")] public Guid PollId { get; set; }
    [Column("band_id")] public Guid BandId { get; set; }
    [Column("label")] public string Label { get; set; } = "";
    [Column("position")] public int Position { get; set; }
}

/// <summary>Una mia risposta (le altre persone non si leggono mai direttamente).</summary>
[Table("poll_votes")]
public class PollVote : BaseModel
{
    [PrimaryKey("option_id", true)] public Guid OptionId { get; set; }
    [PrimaryKey("member_id", true)] public Guid MemberId { get; set; }
    [Column("poll_id")] public Guid PollId { get; set; }
    [Column("band_id")] public Guid BandId { get; set; }
}

/// <summary>Riga di poll_results: voti per risposta e, se il sondaggio non è anonimo, i nomi.</summary>
public class PollResultRow
{
    [JsonPropertyName("option_id")] public Guid OptionId { get; set; }
    [JsonPropertyName("votes")] public int Votes { get; set; }
    [JsonPropertyName("voters")] public List<string>? Voters { get; set; }
}

/// <summary>Riga di poll_stats: quanti hanno risposto su quanti.</summary>
public class PollStat
{
    [JsonPropertyName("poll_id")] public Guid PollId { get; set; }
    [JsonPropertyName("eligible")] public int Eligible { get; set; }
    [JsonPropertyName("voted")] public int Voted { get; set; }
}

public class PollMissing
{
    [JsonPropertyName("member_id")] public Guid MemberId { get; set; }
    [JsonPropertyName("full_name")] public string FullName { get; set; } = "";
}


/// <summary>Un oggetto dell'inventario: singolo (assegnabile) o a quantità (solo conteggio).</summary>
[Table("inventory_items")]
public class InventoryItem : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("band_id")] public Guid BandId { get; set; }
    [Column("name")] public string Name { get; set; } = "";
    [Column("category")] public string Category { get; set; } = "altro";
    [Column("kind")] public string Kind { get; set; } = "single";
    [Column("quantity")] public int? Quantity { get; set; }
    [Column("serial")] public string? Serial { get; set; }
    [Column("condition")] public string Condition { get; set; } = "buono";
    [Column("location")] public string? Location { get; set; }
    [Column("notes")] public string? Notes { get; set; }
    [Column("photo_url")] public string? PhotoUrl { get; set; }
    [Column("holder_member_id")] public Guid? HolderMemberId { get; set; }
    [Column("loan_since")] public DateTime? LoanSince { get; set; }
    [Column("reminded_at", ignoreOnInsert: true, ignoreOnUpdate: true)] public DateTimeOffset? RemindedAt { get; set; }
    [Column("reminder_note", ignoreOnInsert: true, ignoreOnUpdate: true)] public string? ReminderNote { get; set; }
    [Column("created_at", ignoreOnInsert: true, ignoreOnUpdate: true)] public DateTimeOffset CreatedAt { get; set; }

    public bool IsQuantity => Kind == "quantity";
}

/// <summary>Storico dei prestiti di un oggetto (si compila da solo nel database).</summary>
[Table("inventory_loans")]
public class InventoryLoan : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("item_id")] public Guid ItemId { get; set; }
    [Column("member_name")] public string MemberName { get; set; } = "";
    [Column("start_date")] public DateTime StartDate { get; set; }
    [Column("end_date")] public DateTime? EndDate { get; set; }
}

public static class InventoryInfo
{
    public static readonly (string Key, string Label)[] Categories =
    {
        ("strumento", "Strumento"), ("percussioni", "Percussioni"), ("leggii", "Leggii"), ("altro", "Altro"),
    };

    public static readonly (string Key, string Label)[] Conditions =
    {
        ("ottimo", "Ottimo"), ("buono", "Buono"), ("da_riparare", "Da riparare"), ("in_riparazione", "In riparazione"), ("fuori_uso", "Fuori uso"),
    };

    public static string CategoryLabel(string key) => Categories.FirstOrDefault(c => c.Key == key).Label ?? key;
    public static string ConditionLabel(string key) => Conditions.FirstOrDefault(c => c.Key == key).Label ?? key;
    public static bool NeedsRepair(string key) => key is "da_riparare" or "in_riparazione";
}
