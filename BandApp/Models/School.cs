using System.Text.Json.Serialization;

namespace BandApp.Models;

/// <summary>Una scuola di musica che l'utente può aprire, anche se non fa parte della banda.</summary>
public class MySchool
{
    [JsonPropertyName("band_id")] public Guid BandId { get; set; }
    [JsonPropertyName("band_name")] public string BandName { get; set; } = "";
    [JsonPropertyName("logo_url")] public string? LogoUrl { get; set; }
    /// <summary>Fa parte anche della banda: usa lo stesso account per tutte e due.</summary>
    [JsonPropertyName("is_member")] public bool IsMember { get; set; }
    [JsonPropertyName("teacher_id")] public Guid? TeacherId { get; set; }
    [JsonPropertyName("student_id")] public Guid? StudentId { get; set; }
    [JsonPropertyName("student_name")] public string? StudentName { get; set; }
    /// <summary>Permesso "Scuola": 1 vede tutto, 2 organizza.</summary>
    [JsonPropertyName("level")] public int Level { get; set; }
    [JsonPropertyName("is_director")] public bool IsDirector { get; set; }
    [JsonPropertyName("needs_privacy")] public bool NeedsPrivacy { get; set; }

    [JsonIgnore] public bool IsStaff => Level >= 1;
    [JsonIgnore] public bool CanOrganize => Level >= 2;
    [JsonIgnore] public bool IsTeacher => TeacherId is not null;
    [JsonIgnore] public bool IsStudent => StudentId is not null;
    /// <summary>Segue le lezioni di qualcuno: tutte (direzione e segreteria) o le proprie (insegnante).</summary>
    [JsonIgnore] public bool Works => IsStaff || IsTeacher;
}

public class SchoolYear
{
    [JsonPropertyName("id")] public Guid Id { get; set; }
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("starts_on")] public DateOnly StartsOn { get; set; }
    [JsonPropertyName("ends_on")] public DateOnly EndsOn { get; set; }
}

public class SchoolCourse
{
    public const string Instrument = "instrument", Theory = "theory";

    [JsonPropertyName("id")] public Guid Id { get; set; }
    [JsonPropertyName("kind")] public string Kind { get; set; } = Instrument;
    [JsonPropertyName("instrument_id")] public Guid? InstrumentId { get; set; }
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("icon")] public string? Icon { get; set; }
}

public class SchoolClass
{
    [JsonPropertyName("id")] public Guid Id { get; set; }
    [JsonPropertyName("course_id")] public Guid CourseId { get; set; }
    [JsonPropertyName("teacher_id")] public Guid? TeacherId { get; set; }
    [JsonPropertyName("name")] public string Name { get; set; } = "";
}

/// <summary>Scheda di un allievo o di un insegnante. Senza account è "in attesa" e ha un codice d'invito.</summary>
public class SchoolPerson
{
    [JsonPropertyName("id")] public Guid Id { get; set; }
    [JsonPropertyName("full_name")] public string FullName { get; set; } = "";
    [JsonPropertyName("phone")] public string? Phone { get; set; }
    [JsonPropertyName("user_id")] public Guid? UserId { get; set; }
    [JsonPropertyName("invite_code")] public string? InviteCode { get; set; }
    [JsonPropertyName("course_year")] public int? CourseYear { get; set; }
    [JsonPropertyName("notes")] public string? Notes { get; set; }
}

public class SchoolEnrollment
{
    [JsonPropertyName("class_id")] public Guid ClassId { get; set; }
    [JsonPropertyName("student_id")] public Guid StudentId { get; set; }
}

public class SchoolBook
{
    [JsonPropertyName("id")] public Guid Id { get; set; }
    [JsonPropertyName("title")] public string Title { get; set; } = "";
    [JsonPropertyName("author")] public string? Author { get; set; }
    [JsonPropertyName("course_id")] public Guid? CourseId { get; set; }
    /// <summary>Nome del corso (solo nell'elenco dell'allievo).</summary>
    [JsonPropertyName("course")] public string? Course { get; set; }
}

public class SchoolBookAssignment
{
    [JsonPropertyName("book_id")] public Guid BookId { get; set; }
    [JsonPropertyName("class_id")] public Guid? ClassId { get; set; }
    [JsonPropertyName("student_id")] public Guid? StudentId { get; set; }
}

/// <summary>Orario fisso settimanale. Senza allievo è una lezione di gruppo, per tutta la classe.</summary>
public class SchoolSlot
{
    [JsonPropertyName("id")] public Guid Id { get; set; }
    [JsonPropertyName("class_id")] public Guid ClassId { get; set; }
    [JsonPropertyName("student_id")] public Guid? StudentId { get; set; }
    [JsonPropertyName("weekday")] public int Weekday { get; set; }
    [JsonPropertyName("start_time")] public TimeOnly Start { get; set; }
    [JsonPropertyName("end_time")] public TimeOnly End { get; set; }
}

/// <summary>Organizzazione della scuola: solo ciò che l'utente può vedere.</summary>
public class SchoolData
{
    [JsonPropertyName("year")] public SchoolYear? Year { get; set; }
    [JsonPropertyName("courses")] public List<SchoolCourse> Courses { get; set; } = new();
    [JsonPropertyName("classes")] public List<SchoolClass> Classes { get; set; } = new();
    [JsonPropertyName("teachers")] public List<SchoolPerson> Teachers { get; set; } = new();
    [JsonPropertyName("students")] public List<SchoolPerson> Students { get; set; } = new();
    [JsonPropertyName("enrollments")] public List<SchoolEnrollment> Enrollments { get; set; } = new();
    [JsonPropertyName("books")] public List<SchoolBook> Books { get; set; } = new();
    [JsonPropertyName("assignments")] public List<SchoolBookAssignment> Assignments { get; set; } = new();
    [JsonPropertyName("slots")] public List<SchoolSlot> Slots { get; set; } = new();
    [JsonPropertyName("closures")] public List<SchoolClosure> Closures { get; set; } = new();
    /// <summary>Manca finché non si esegue 02_scuola_completa.sql: voti, chiusure e nuovo anno restano nascosti.</summary>
    [JsonPropertyName("settings")] public SchoolSettings? Settings { get; set; }
    [JsonPropertyName("next_year")] public SchoolYear? NextYear { get; set; }
    /// <summary>Legge i voti di tutta la scuola (l'insegnante legge comunque quelli delle sue classi).</summary>
    [JsonPropertyName("reads_grades")] public bool ReadsGrades { get; set; }
    /// <summary>Solo per l'anno in preparazione: allievi, insegnanti, corsi e testi che non continuano.</summary>
    [JsonPropertyName("dropped")] public HashSet<Guid> Dropped { get; set; } = new();

    [JsonIgnore] public bool HasPart2 => Settings is not null;

    public SchoolCourse? CourseOf(Guid classId) => Classes.FirstOrDefault(c => c.Id == classId) is { } k ? Courses.FirstOrDefault(c => c.Id == k.CourseId) : null;

    /// <summary>"Clarinetto · Classe 1"</summary>
    public string ClassLabel(Guid classId) =>
        Classes.FirstOrDefault(c => c.Id == classId) is { } k ? $"{CourseOf(classId)?.Name} · {k.Name}" : "—";

    public string TeacherOf(Guid classId) =>
        Classes.FirstOrDefault(c => c.Id == classId)?.TeacherId is { } t ? Teachers.FirstOrDefault(x => x.Id == t)?.FullName ?? "—" : "Senza insegnante";

    public string StudentName(Guid id) => Students.FirstOrDefault(s => s.Id == id)?.FullName ?? "—";

    public List<SchoolPerson> StudentsOf(Guid classId)
    {
        var ids = Enrollments.Where(e => e.ClassId == classId).Select(e => e.StudentId).ToHashSet();
        return Students.Where(s => ids.Contains(s.Id)).ToList();
    }

    public List<SchoolClass> ClassesOf(Guid studentId)
    {
        var ids = Enrollments.Where(e => e.StudentId == studentId).Select(e => e.ClassId).ToHashSet();
        return SortedClasses().Where(c => ids.Contains(c.Id)).ToList();
    }

    /// <summary>Le classi in ordine di corso e nome.</summary>
    public IEnumerable<SchoolClass> SortedClasses() =>
        Classes.OrderBy(c => ClassLabel(c.Id), Comparer<string>.Create(InstrumentSort.Compare));
}

/// <summary>Persona della banda che si può collegare a una scheda della scuola.</summary>
public class SchoolLinkable
{
    [JsonPropertyName("member_id")] public Guid MemberId { get; set; }
    [JsonPropertyName("full_name")] public string FullName { get; set; } = "";
    [JsonPropertyName("phone")] public string? Phone { get; set; }
    [JsonPropertyName("role")] public string Role { get; set; } = "";
    [JsonPropertyName("avatar_url")] public string? AvatarUrl { get; set; }
    [JsonPropertyName("is_student")] public bool IsStudent { get; set; }
    [JsonPropertyName("is_teacher")] public bool IsTeacher { get; set; }
}

public class SchoolInvite
{
    [JsonPropertyName("band_name")] public string BandName { get; set; } = "";
    [JsonPropertyName("kind")] public string Kind { get; set; } = "";
    [JsonPropertyName("full_name")] public string FullName { get; set; } = "";
}

/// <summary>Lezione in un elenco; i campi My... ci sono solo quando si chiedono le lezioni di un allievo.</summary>
public class SchoolLesson
{
    [JsonPropertyName("id")] public Guid Id { get; set; }
    [JsonPropertyName("lesson_date")] public DateOnly Date { get; set; }
    [JsonPropertyName("start_time")] public string Start { get; set; } = "";
    [JsonPropertyName("end_time")] public string End { get; set; } = "";
    [JsonPropertyName("status")] public string Status { get; set; } = "scheduled";
    [JsonPropertyName("moved")] public bool Moved { get; set; }
    /// <summary>Fuori dall'orario fisso (ad esempio un recupero).</summary>
    [JsonPropertyName("extra")] public bool Extra { get; set; }
    [JsonPropertyName("topic")] public string? Topic { get; set; }
    [JsonPropertyName("homework")] public string? Homework { get; set; }
    [JsonPropertyName("class_id")] public Guid ClassId { get; set; }
    [JsonPropertyName("class")] public string Class { get; set; } = "";
    [JsonPropertyName("course")] public string Course { get; set; } = "";
    [JsonPropertyName("teacher")] public string? Teacher { get; set; }
    [JsonPropertyName("student_id")] public Guid? StudentId { get; set; }
    [JsonPropertyName("student")] public string? Student { get; set; }
    [JsonPropertyName("marked")] public bool Marked { get; set; }
    [JsonPropertyName("class_size")] public int ClassSize { get; set; }
    [JsonPropertyName("my_status")] public string? MyStatus { get; set; }
    [JsonPropertyName("my_justified")] public bool MyJustified { get; set; }

    [JsonIgnore] public bool Cancelled => Status == "cancelled";
    [JsonIgnore] public DateTime Starts => Date.ToDateTime(TimeOnly.Parse(Start));
    [JsonIgnore] public DateTime Ends => Date.ToDateTime(TimeOnly.Parse(End));
    /// <summary>A chi è rivolta: il nome dell'allievo o "Classe 1 · 8 allievi".</summary>
    [JsonIgnore] public string Who => Student ?? $"{Class} · {(ClassSize == 1 ? "1 allievo" : $"{ClassSize} allievi")}";
}

/// <summary>Una propria lezione nell'agenda o nella Home: da allievo o, se Teaching, da insegnante.</summary>
public record OwnLesson(SchoolLesson Lesson, bool Teaching)
{
    public string Title => Teaching && Lesson.Student is { } s ? $"Lezione · {s}" : $"Lezione di {Lesson.Course}";
    public string Detail => string.Join(" · ", new[]
    {
        Teaching ? (Lesson.Student is null ? Lesson.Who : $"{Lesson.Course} {Lesson.Class}") : Lesson.StudentId is null ? "di gruppo" : null,
        Teaching ? null : Lesson.Teacher,
    }.Where(x => !string.IsNullOrEmpty(x)));
}

/// <summary>Una lezione aperta, con l'appello.</summary>
public class SchoolLessonDetail : SchoolLesson
{
    [JsonPropertyName("staff_view")] public bool StaffView { get; set; }
    [JsonPropertyName("can_mark")] public bool CanMark { get; set; }
    [JsonPropertyName("can_edit")] public bool CanEdit { get; set; }
    [JsonPropertyName("roster")] public List<SchoolRosterRow> Roster { get; set; } = new();
}

public class SchoolRosterRow
{
    [JsonPropertyName("student_id")] public Guid StudentId { get; set; }
    [JsonPropertyName("full_name")] public string FullName { get; set; } = "";
    [JsonPropertyName("status")] public string? Status { get; set; }
    [JsonPropertyName("justified")] public bool Justified { get; set; }
    [JsonPropertyName("reason")] public string? Reason { get; set; }
}

/// <summary>Riga del report: la presenza di un allievo a una lezione svolta.</summary>
public class SchoolReportRow
{
    [JsonPropertyName("lesson_id")] public Guid LessonId { get; set; }
    [JsonPropertyName("lesson_date")] public DateOnly Date { get; set; }
    [JsonPropertyName("start_time")] public string Start { get; set; } = "";
    [JsonPropertyName("end_time")] public string End { get; set; } = "";
    [JsonPropertyName("class_id")] public Guid ClassId { get; set; }
    [JsonPropertyName("class")] public string Class { get; set; } = "";
    [JsonPropertyName("course")] public string Course { get; set; } = "";
    [JsonPropertyName("teacher")] public string? Teacher { get; set; }
    [JsonPropertyName("individual")] public bool Individual { get; set; }
    [JsonPropertyName("student_id")] public Guid StudentId { get; set; }
    [JsonPropertyName("student")] public string Student { get; set; } = "";
    [JsonPropertyName("status")] public string Status { get; set; } = "";
    [JsonPropertyName("justified")] public bool Justified { get; set; }
    [JsonPropertyName("reason")] public string? Reason { get; set; }
}

public static class Attendances
{
    public const string Present = "present", Late = "late", Absent = "absent";

    public static readonly (string Key, string Label)[] All = { (Present, "Presente"), (Late, "Ritardo"), (Absent, "Assente") };

    public static string Label(string? status, bool justified) => status switch
    {
        Present => "Presente",
        Late => "Ritardo",
        Absent => justified ? "Assente giustificato" : "Assente",
        _ => "",
    };

    /// <summary>Conteggi per il riepilogo: il ritardo vale come presenza, come nella percentuale di frequenza.</summary>
    public static (int Held, int Present, int Late, int Justified, int Unjustified, int Percent) Count(IEnumerable<(string Status, bool Justified)> rows)
    {
        var l = rows.ToList();
        var late = l.Count(r => r.Status == Late);
        var present = l.Count(r => r.Status == Present) + late;
        var just = l.Count(r => r.Status == Absent && r.Justified);
        return (l.Count, present, late, just, l.Count - present - just, l.Count == 0 ? 0 : (int)Math.Round(100.0 * present / l.Count));
    }
}

public static class Weekdays
{
    public static readonly string[] Names = { "Lunedì", "Martedì", "Mercoledì", "Giovedì", "Venerdì", "Sabato", "Domenica" };
    public static string Name(int isoDay) => Names[isoDay - 1];
    public static int Iso(DayOfWeek d) => d == DayOfWeek.Sunday ? 7 : (int)d;
}

// ---------- Voti e andamento, chiusure, nuovo anno (script 02_scuola_completa.sql) ----------

public class SchoolGrade
{
    [JsonPropertyName("id")] public Guid Id { get; set; }
    [JsonPropertyName("class_id")] public Guid ClassId { get; set; }
    [JsonPropertyName("student_id")] public Guid StudentId { get; set; }
    [JsonPropertyName("grade_date")] public DateOnly Date { get; set; }
    [JsonPropertyName("value")] public int Value { get; set; }
    [JsonPropertyName("kind")] public string Kind { get; set; } = "altro";
    [JsonPropertyName("comment")] public string? Comment { get; set; }
    /// <summary>L'allievo lo vede.</summary>
    [JsonPropertyName("visible")] public bool Visible { get; set; } = true;
    /// <summary>Nome del corso (solo nell'elenco dell'allievo).</summary>
    [JsonPropertyName("course")] public string? Course { get; set; }
}

/// <summary>Nota dell'insegnante: l'allievo non la vede mai e non entra nei report.</summary>
public class SchoolNote
{
    [JsonPropertyName("id")] public Guid Id { get; set; }
    [JsonPropertyName("body")] public string Body { get; set; } = "";
    [JsonPropertyName("created_at")] public DateTimeOffset CreatedAt { get; set; }
}

public class SchoolClosure
{
    [JsonPropertyName("id")] public Guid Id { get; set; }
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("starts_on")] public DateOnly StartsOn { get; set; }
    [JsonPropertyName("ends_on")] public DateOnly EndsOn { get; set; }

    /// <summary>"dal 23 dic al 6 gen" o "8 dicembre"</summary>
    [JsonIgnore] public string Period => StartsOn == EndsOn ? StartsOn.ToString("d MMMM", Services.Dates.It)
        : $"dal {StartsOn.ToString("d MMM", Services.Dates.It)} al {EndsOn.ToString("d MMM", Services.Dates.It)}";
}

/// <summary>Soglie delle situazioni critiche.</summary>
public class SchoolSettings
{
    [JsonPropertyName("min_average")] public decimal MinAverage { get; set; } = 6;
    [JsonPropertyName("drop_points")] public decimal DropPoints { get; set; } = 1;
    [JsonPropertyName("max_absence")] public int MaxAbsence { get; set; } = 25;
}

/// <summary>Andamento di un allievo in una classe. Media e segnalazioni si calcolano qui, non si salvano mai.</summary>
public class SchoolTrend
{
    /// <summary>Sotto questi numeri i dati sono troppo pochi per segnalare qualcosa.</summary>
    private const int MinGrades = 2, MinLessons = 4;

    [JsonPropertyName("class_id")] public Guid ClassId { get; set; }
    [JsonPropertyName("class")] public string Class { get; set; } = "";
    [JsonPropertyName("course")] public string Course { get; set; } = "";
    [JsonPropertyName("teacher")] public string? Teacher { get; set; }
    [JsonPropertyName("student_id")] public Guid StudentId { get; set; }
    [JsonPropertyName("student")] public string Student { get; set; } = "";
    [JsonPropertyName("can_write")] public bool CanWrite { get; set; }
    [JsonPropertyName("enrolled")] public bool Enrolled { get; set; }
    [JsonPropertyName("held")] public int Held { get; set; }
    [JsonPropertyName("absent")] public int Absent { get; set; }
    [JsonPropertyName("grades")] public List<SchoolGrade> Grades { get; set; } = new();
    [JsonPropertyName("notes")] public List<SchoolNote> Notes { get; set; } = new();

    [JsonIgnore] public string ClassLabel => $"{Course} · {Class}";
    [JsonIgnore] public decimal? Average => Grades.Count == 0 ? null : Grades.Average(g => (decimal)g.Value);
    [JsonIgnore] public int? AbsencePercent => Held == 0 ? null : (int)Math.Round(100m * Absent / Held);

    /// <summary>Differenza tra la media degli ultimi 3 voti e quella dei precedenti; null se i voti non bastano.</summary>
    [JsonIgnore] public decimal? Change => Grades.Count < 4 ? null
        : Grades.TakeLast(3).Average(g => (decimal)g.Value) - Grades.SkipLast(3).Average(g => (decimal)g.Value);

    public string Tendency(SchoolSettings s) => Change switch { null => "—", var c when c <= -s.DropPoints => "in calo", var c when c >= s.DropPoints => "in crescita", _ => "stabile" };

    /// <summary>Motivi di attenzione: titolo breve e spiegazione.</summary>
    public List<(string Title, string Detail)> Alerts(SchoolSettings s)
    {
        var l = new List<(string, string)>();
        if (Grades.Count >= MinGrades && Average < s.MinAverage)
            l.Add(($"Media sotto {Judgements.Number(s.MinAverage)}", $"{Judgements.Number(Average!.Value)} · {Judgements.Of(Average.Value).ToLowerInvariant()}"));
        if (Change is { } c && c <= -s.DropPoints)
            l.Add(("Voti in calo", $"ultimi 3: media {Judgements.Number(Grades.TakeLast(3).Average(g => (decimal)g.Value))} · prima {Judgements.Number(Grades.SkipLast(3).Average(g => (decimal)g.Value))}"));
        if (Held >= MinLessons && 100m * Absent / Held > s.MaxAbsence)
            l.Add(($"Assenze {AbsencePercent}%", $"{Absent} assenze su {Held} lezioni"));
        return l;
    }
}

public static class Judgements
{
    public static readonly (string Key, string Label)[] Kinds =
        { ("scale", "Scale e tecnica"), ("brano", "Brano"), ("lettura", "Lettura"), ("teoria", "Teoria"), ("esame", "Esame"), ("altro", "Altro") };

    public static string Kind(string key) => Kinds.FirstOrDefault(k => k.Key == key).Label ?? key;

    public static string Of(int grade) => grade switch
    {
        <= 3 => "Insufficienza gravissima", 4 => "Gravemente insufficiente", 5 => "Insufficiente / mediocre", 6 => "Sufficiente",
        7 => "Discreto", 8 => "Buono", 9 => "Ottimo / distinto", _ => "Eccellente / ottimo",
    };

    /// <summary>Il giudizio di una media: vale il voto intero raggiunto (5,8 non è ancora sufficiente).</summary>
    public static string Of(decimal average) => Of((int)Math.Floor(average));

    /// <summary>Un decimale, con la virgola: "6,5". Troncato, così una media di 5,96 non appare come 6,0.</summary>
    public static string Number(decimal n) => (Math.Floor(n * 10) / 10).ToString("0.0", Services.Dates.It);
}
