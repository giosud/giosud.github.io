using System.Text.Json.Serialization;
using Supabase.Postgrest.Attributes;
using Supabase.Postgrest.Models;

namespace BandApp.Models;

public static class PostKinds
{
    public const string Notice = "notice";
    public const string EventNew = "event_new";
    public const string EventUpdated = "event_updated";
    public const string PartAdded = "part_added";
    public const string PartRequestDone = "part_request_done";
    public const string Welcome = "welcome";
}

public static class Audiences
{
    public const string All = "all";
    public const string Event = "event";
    public const string Section = "section";
}

/// <summary>Avviso scritto da chi gestisce la bacheca (autore e data li imposta il database).</summary>
[Table("board_posts")]
public class BoardPost : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("band_id")] public Guid BandId { get; set; }
    [Column("kind")] public string Kind { get; set; } = PostKinds.Notice;
    [Column("body")] public string Body { get; set; } = "";
    [Column("event_id")] public Guid? EventId { get; set; }
    [Column("audience")] public string Audience { get; set; } = Audiences.All;
    [Column("audience_section")] public string? AudienceSection { get; set; }
    [Column("pinned_until")] public DateTimeOffset? PinnedUntil { get; set; }
    [Column("push")] public bool Push { get; set; }
}

/// <summary>Messaggio della bacheca come lo restituisce board_feed, con autore, evento, brano e letture.</summary>
public class BoardItem
{
    [JsonPropertyName("id")] public Guid Id { get; set; }
    [JsonPropertyName("band_id")] public Guid BandId { get; set; }
    [JsonPropertyName("kind")] public string Kind { get; set; } = PostKinds.Notice;
    [JsonPropertyName("title")] public string? Title { get; set; }
    [JsonPropertyName("body")] public string Body { get; set; } = "";
    [JsonPropertyName("created_at")] public DateTimeOffset CreatedAt { get; set; }
    [JsonPropertyName("pinned")] public bool Pinned { get; set; }
    [JsonPropertyName("pinned_until")] public DateTimeOffset? PinnedUntil { get; set; }
    [JsonPropertyName("push")] public bool Push { get; set; }
    [JsonPropertyName("audience")] public string Audience { get; set; } = Audiences.All;
    [JsonPropertyName("audience_section")] public string? AudienceSection { get; set; }
    [JsonPropertyName("author_name")] public string? AuthorName { get; set; }
    [JsonPropertyName("author_role")] public string? AuthorRole { get; set; }
    [JsonPropertyName("author_avatar")] public string? AuthorAvatar { get; set; }
    [JsonPropertyName("event_id")] public Guid? EventId { get; set; }
    [JsonPropertyName("event_title")] public string? EventTitle { get; set; }
    [JsonPropertyName("event_starts_at")] public DateTimeOffset? EventStartsAt { get; set; }
    [JsonPropertyName("event_location")] public string? EventLocation { get; set; }
    [JsonPropertyName("my_response")] public string? MyResponse { get; set; }
    [JsonPropertyName("piece_id")] public Guid? PieceId { get; set; }
    [JsonPropertyName("piece_title")] public string? PieceTitle { get; set; }
    [JsonPropertyName("instrument_name")] public string? InstrumentName { get; set; }
    [JsonPropertyName("is_read")] public bool IsRead { get; set; }
    /// <summary>A quante persone è rivolto e quante l'hanno visto (solo avvisi, solo per chi gestisce la bacheca).</summary>
    [JsonPropertyName("recipients")] public int? Recipients { get; set; }
    [JsonPropertyName("readers")] public int? Readers { get; set; }

    /// <summary>Inizio dell'evento nell'ora locale, calcolato dall'app.</summary>
    [JsonIgnore] public DateTime? EventStart { get; set; }
}

public class BoardReader
{
    [JsonPropertyName("member_id")] public Guid MemberId { get; set; }
    [JsonPropertyName("full_name")] public string? FullName { get; set; }
    [JsonPropertyName("avatar_url")] public string? AvatarUrl { get; set; }
    [JsonPropertyName("read_at")] public DateTimeOffset? ReadAt { get; set; }
}
