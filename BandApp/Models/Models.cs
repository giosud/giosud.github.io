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
    [Column("rehearsal_address")] public string? RehearsalAddress { get; set; }
    [Column("email")] public string? Email { get; set; }
    [Column("phone")] public string? Phone { get; set; }
    [Column("lock_member_instruments")] public bool LockMemberInstruments { get; set; }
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
    public const string Other = "altro";

    public static readonly (string Key, string Label)[] All =
    {
        (Woodwinds, "Legni"),
        (Brass, "Ottoni"),
        (Percussion, "Percussioni"),
        (Strings, "Archi"),
        (Other, "Tastiere e altri"),
    };

    public static string Label(string key) => All.FirstOrDefault(x => x.Key == key).Label ?? key;

    public static int Order(string key) => Array.FindIndex(All, x => x.Key == key) is var i and >= 0 ? i : All.Length;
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
    public static readonly (string Key, string Label)[] All =
    {
        ("flauto", "Flauto"), ("ottavino", "Ottavino"), ("oboe", "Oboe"), ("clarinetto", "Clarinetto"),
        ("clarinetto-basso", "Clarinetto basso"), ("fagotto", "Fagotto"), ("sax", "Sax"), ("sax-soprano", "Sax soprano"),
        ("tromba", "Tromba"), ("flicorno", "Flicorno"), ("corno", "Corno"), ("trombone", "Trombone"),
        ("euphonium", "Euphonium"), ("tuba", "Tuba"), ("contrabbasso", "Contrabbasso"), ("timpani", "Timpani"),
        ("tamburo", "Tamburo"), ("grancassa", "Grancassa"), ("piatti", "Piatti"), ("glockenspiel", "Glockenspiel"),
        ("arpa", "Arpa"), ("pianoforte", "Pianoforte"), ("chitarra", "Chitarra"), ("voce", "Voce"), ("bacchetta", "Bacchetta (direttore)"), ("generico", "Generico"),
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
    public const string Events = "events";
    public const string Attendance = "attendance";
    public const string Board = "board";
    public const string Repertoire = "repertoire";

    public static readonly (string Key, string Label)[] All =
    {
        (Band, "Scheda banda"),
        (Members, "Membri"),
        (Events, "Eventi"),
        (Attendance, "Presenze"),
        (Board, "Bacheca"),
        (Repertoire, "Repertorio"),
    };

    public static string LevelLabel(int level) => level switch
    {
        2 => "Gestione",
        1 => "Lettura",
        _ => "Nessuno"
    };
}
