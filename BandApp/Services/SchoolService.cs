using System.Text.Json;
using BandApp.Models;
using static Supabase.Postgrest.Constants;

namespace BandApp.Services;

/// <summary>
/// Dati della scuola di musica. Chi può leggere e scrivere cosa lo decide il database
/// (supabase/migrations/scuola/01_scuola.sql): le funzioni restituiscono solo ciò che spetta all'utente.
/// </summary>
public class SchoolService
{
    private readonly Supabase.Client _db;

    public SchoolService(Supabase.Client db) => _db = db;

    /// <summary>I codici personali della scuola: S e 9 cifre esadecimali (quelli della banda ne hanno 8).</summary>
    public static bool IsSchoolCode(string? code) => code?.Trim() is { Length: 10 } c && c[0] is 'S' or 's' && c[1..].All(char.IsAsciiHexDigit);

    private async Task<T?> Read<T>(string function, Dictionary<string, object?> args)
    {
        var r = await _db.Rpc(function, args);
        return string.IsNullOrEmpty(r.Content) || r.Content == "null" ? default : JsonSerializer.Deserialize<T>(r.Content);
    }

    private Task Call(string function, Dictionary<string, object?> args) => _db.Rpc(function, args);

    private static string Iso(DateOnly d) => d.ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture);
    private static string Iso(TimeOnly t) => t.ToString("HH:mm", System.Globalization.CultureInfo.InvariantCulture);

    // ---------- Accesso ----------

    public async Task<List<MySchool>> GetMySchoolsAsync() => await Read<List<MySchool>>("my_schools", new()) ?? new();

    public Task AcceptPrivacyAsync(Guid bandId) => Call("school_accept_privacy", new() { ["p_band_id"] = bandId });

    public Task<SchoolInvite?> GetInviteAsync(string code) => Read<SchoolInvite>("school_invite_info", new() { ["p_code"] = code });

    public Task<Guid> JoinAsync(string code, bool acceptPrivacy) =>
        Read<Guid>("school_join", new() { ["p_code"] = code, ["p_accept_privacy"] = acceptPrivacy });

    public async Task<List<SchoolLinkable>> GetLinkableMembersAsync(Guid bandId) =>
        await Read<List<SchoolLinkable>>("school_linkable_members", new() { ["p_band_id"] = bandId }) ?? new();

    // ---------- Organizzazione ----------

    public async Task<SchoolData> GetDataAsync(Guid bandId) => await Read<SchoolData>("school_data", new() { ["p_band_id"] = bandId }) ?? new();

    public Task SaveYearAsync(Guid bandId, string name, DateOnly from, DateOnly to) =>
        Call("school_save_year", new() { ["p_band_id"] = bandId, ["p_name"] = name, ["p_starts_on"] = Iso(from), ["p_ends_on"] = Iso(to) });

    public Task<Guid> SaveCourseAsync(Guid bandId, Guid? id, string kind, Guid? instrumentId, string name) =>
        Read<Guid>("school_save_course", new() { ["p_id"] = id, ["p_band_id"] = bandId, ["p_kind"] = kind, ["p_instrument_id"] = instrumentId, ["p_name"] = name });

    public Task<Guid> SaveClassAsync(Guid bandId, Guid? id, Guid courseId, Guid? teacherId, string name, IEnumerable<Guid> studentIds) =>
        Read<Guid>("school_save_class", new() { ["p_id"] = id, ["p_band_id"] = bandId, ["p_course_id"] = courseId, ["p_teacher_id"] = teacherId, ["p_name"] = name, ["p_student_ids"] = studentIds.ToList() });

    /// <param name="memberId">La persona è già nella banda: la scheda usa il suo account, senza invito.</param>
    public Task<Guid> SaveStudentAsync(Guid bandId, SchoolPerson s, bool isNew, IEnumerable<Guid> classIds, Guid? memberId) =>
        Read<Guid>("school_save_student", new()
        {
            ["p_id"] = isNew ? null : s.Id, ["p_band_id"] = bandId, ["p_full_name"] = s.FullName, ["p_phone"] = s.Phone, ["p_course_year"] = s.CourseYear,
            ["p_notes"] = s.Notes, ["p_class_ids"] = classIds.ToList(), ["p_member_id"] = memberId,
        });

    public Task<Guid> SaveTeacherAsync(Guid bandId, SchoolPerson t, bool isNew, Guid? memberId) =>
        Read<Guid>("school_save_teacher", new() { ["p_id"] = isNew ? null : t.Id, ["p_band_id"] = bandId, ["p_full_name"] = t.FullName, ["p_phone"] = t.Phone, ["p_member_id"] = memberId });

    /// <summary>Scollega l'eventuale account e restituisce il nuovo codice d'invito della scheda.</summary>
    public async Task<string> ResetInviteAsync(bool student, Guid id) =>
        await Read<string>("school_reset_invite", new() { ["p_kind"] = student ? "student" : "teacher", ["p_id"] = id }) ?? "";

    public Task<Guid> SaveBookAsync(Guid bandId, Guid? id, string title, string? author, Guid? courseId, IEnumerable<Guid> classIds, IEnumerable<Guid> studentIds) =>
        Read<Guid>("school_save_book", new()
        {
            ["p_id"] = id, ["p_band_id"] = bandId, ["p_title"] = title, ["p_author"] = author, ["p_course_id"] = courseId,
            ["p_class_ids"] = classIds.ToList(), ["p_student_ids"] = studentIds.ToList(),
        });

    public async Task<List<SchoolBook>> GetStudentBooksAsync(Guid studentId) =>
        await Read<List<SchoolBook>>("school_student_books", new() { ["p_student_id"] = studentId }) ?? new();

    public Task DeleteCourseAsync(Guid id) => Delete<SchoolCourseRow>(id);
    public Task DeleteClassAsync(Guid id) => Delete<SchoolClassRow>(id);
    public Task DeleteStudentAsync(Guid id) => Delete<SchoolStudentRow>(id);
    public Task DeleteTeacherAsync(Guid id) => Delete<SchoolTeacherRow>(id);
    public Task DeleteBookAsync(Guid id) => Delete<SchoolBookRow>(id);
    public Task DeleteSlotAsync(Guid id) => Delete<SchoolSlotRow>(id);

    private Task Delete<T>(Guid id) where T : Supabase.Postgrest.Models.BaseModel, new() =>
        _db.From<T>().Filter("id", Operator.Equals, id.ToString()).Delete();

    // ---------- Orario e lezioni ----------

    public Task<Guid> SaveSlotAsync(Guid? id, Guid classId, Guid? studentId, int weekday, TimeOnly start, TimeOnly end, DateOnly? validFrom) =>
        Read<Guid>("school_save_slot", new()
        {
            ["p_id"] = id, ["p_class_id"] = classId, ["p_student_id"] = studentId, ["p_weekday"] = weekday,
            ["p_start"] = Iso(start), ["p_end"] = Iso(end), ["p_valid_from"] = validFrom is { } v ? Iso(v) : null,
        });

    /// <summary>Insegnante o allievi già occupati, per un orario fisso (giorno della settimana) o per una data precisa.</summary>
    public async Task<List<string>> GetConflictsAsync(Guid classId, Guid? studentId, TimeOnly start, TimeOnly end, int? weekday, DateOnly? date, Guid? excludeId) =>
        await Read<List<string>>("school_conflicts", new()
        {
            ["p_class_id"] = classId, ["p_student_id"] = studentId, ["p_start"] = Iso(start), ["p_end"] = Iso(end),
            ["p_weekday"] = weekday, ["p_date"] = date is { } d ? Iso(d) : null, ["p_exclude_id"] = excludeId,
        }) ?? new();

    public Task<Guid> AddLessonAsync(Guid classId, Guid? studentId, DateOnly date, TimeOnly start, TimeOnly end) =>
        Read<Guid>("school_add_lesson", new() { ["p_class_id"] = classId, ["p_student_id"] = studentId, ["p_date"] = Iso(date), ["p_start"] = Iso(start), ["p_end"] = Iso(end) });

    public Task MoveLessonAsync(Guid id, DateOnly date, TimeOnly start, TimeOnly end) =>
        Call("school_change_lesson", new() { ["p_lesson_id"] = id, ["p_action"] = "move", ["p_date"] = Iso(date), ["p_start"] = Iso(start), ["p_end"] = Iso(end) });

    /// <param name="action">cancel, restore o delete (solo per le lezioni fuori orario).</param>
    public Task ChangeLessonAsync(Guid id, string action) => Call("school_change_lesson", new() { ["p_lesson_id"] = id, ["p_action"] = action });

    /// <summary>Lezioni in ordine di data: con l'allievo solo le sue, altrimenti quelle che l'utente segue.</summary>
    public async Task<List<SchoolLesson>> GetLessonsAsync(Guid bandId, DateOnly from, DateOnly to, Guid? studentId = null) =>
        await Read<List<SchoolLesson>>("school_lesson_list", new() { ["p_band_id"] = bandId, ["p_from"] = Iso(from), ["p_to"] = Iso(to), ["p_student_id"] = studentId }) ?? new();

    /// <summary>Solo le proprie lezioni, da allievo e da insegnante. Direzione e segreteria, che possono leggerle tutte, qui non vedono quelle degli altri.</summary>
    public async Task<List<OwnLesson>> GetOwnLessonsAsync(MySchool me, DateOnly from, DateOnly to)
    {
        if (me.NeedsPrivacy) return new();   // prima va accettata l'informativa, dalla pagina della scuola
        var studying = me.StudentId is { } student ? GetLessonsAsync(me.BandId, from, to, student) : Task.FromResult(new List<SchoolLesson>());
        var teaching = new List<SchoolLesson>();
        if (me.TeacherId is { } teacher)
        {
            teaching = await GetLessonsAsync(me.BandId, from, to);
            if (me.IsStaff)
            {
                var mine = (await GetDataAsync(me.BandId)).Classes.Where(c => c.TeacherId == teacher).Select(c => c.Id).ToHashSet();
                teaching = teaching.Where(l => mine.Contains(l.ClassId)).ToList();
            }
        }
        return teaching.Select(l => new OwnLesson(l, true)).Concat((await studying).Select(l => new OwnLesson(l, false)))
            .DistinctBy(x => x.Lesson.Id).OrderBy(x => x.Lesson.Starts).ToList();
    }

    public Task<SchoolLessonDetail?> GetLessonAsync(Guid id) => Read<SchoolLessonDetail>("school_lesson", new() { ["p_lesson_id"] = id });

    public Task SaveRegisterAsync(Guid lessonId, string? topic, string? homework, IEnumerable<SchoolRosterRow> roster) =>
        Call("school_save_register", new()
        {
            ["p_lesson_id"] = lessonId, ["p_topic"] = topic, ["p_homework"] = homework,
            ["p_attendance"] = roster.Select(r => new Dictionary<string, object?> { ["student_id"] = r.StudentId, ["status"] = r.Status }).ToList(),
        });

    public Task JustifyAsync(Guid lessonId, Guid studentId, bool justified, string? reason) =>
        Call("school_justify", new() { ["p_lesson_id"] = lessonId, ["p_student_id"] = studentId, ["p_justified"] = justified, ["p_reason"] = reason });

    public async Task<List<SchoolReportRow>> GetReportAsync(Guid bandId, DateOnly from, DateOnly to, Guid? classId = null, Guid? studentId = null, bool unjustified = false) =>
        await Read<List<SchoolReportRow>>("school_report", new()
        {
            ["p_band_id"] = bandId, ["p_from"] = Iso(from), ["p_to"] = Iso(to), ["p_class_id"] = classId, ["p_student_id"] = studentId, ["p_unjustified"] = unjustified,
        }) ?? new();

    // ---------- Voti e andamento ----------

    public async Task<List<SchoolTrend>> GetTrendAsync(Guid bandId, Guid? classId = null, Guid? studentId = null) =>
        await Read<List<SchoolTrend>>("school_trend", new() { ["p_band_id"] = bandId, ["p_class_id"] = classId, ["p_student_id"] = studentId }) ?? new();

    /// <summary>I voti che l'insegnante ha reso visibili all'allievo che ha fatto l'accesso.</summary>
    public async Task<List<SchoolGrade>> GetMyGradesAsync(Guid bandId) => await Read<List<SchoolGrade>>("school_my_grades", new() { ["p_band_id"] = bandId }) ?? new();

    public Task SaveGradeAsync(SchoolGrade g, bool isNew) => Call("school_save_grade", new()
    {
        ["p_id"] = isNew ? null : g.Id, ["p_class_id"] = g.ClassId, ["p_student_id"] = g.StudentId, ["p_date"] = Iso(g.Date), ["p_value"] = g.Value,
        ["p_kind"] = g.Kind, ["p_comment"] = g.Comment, ["p_visible"] = g.Visible,
    });

    public Task SaveNoteAsync(Guid? id, Guid classId, Guid studentId, string body) =>
        Call("school_save_note", new() { ["p_id"] = id, ["p_class_id"] = classId, ["p_student_id"] = studentId, ["p_body"] = body });

    public Task DeleteGradeAsync(Guid id) => Delete<SchoolGradeRow>(id);
    public Task DeleteNoteAsync(Guid id) => Delete<SchoolNoteRow>(id);

    public Task SaveSettingsAsync(Guid bandId, SchoolSettings s) =>
        Call("school_save_settings", new() { ["p_band_id"] = bandId, ["p_min_average"] = s.MinAverage, ["p_drop_points"] = s.DropPoints, ["p_max_absence"] = s.MaxAbsence });

    // ---------- Chiusure ----------

    public Task SaveClosureAsync(Guid bandId, Guid? id, string name, DateOnly from, DateOnly to) =>
        Call("school_save_closure", new() { ["p_id"] = id, ["p_band_id"] = bandId, ["p_name"] = name, ["p_from"] = Iso(from), ["p_to"] = Iso(to) });

    public Task DeleteClosureAsync(Guid id) => Call("school_delete_closure", new() { ["p_id"] = id });

    // ---------- Nuovo anno ----------

    /// <summary>L'anno in preparazione, con le sue classi e il suo orario; null se non c'è.</summary>
    public Task<SchoolData?> GetNextAsync(Guid bandId) => Read<SchoolData>("school_next_data", new() { ["p_band_id"] = bandId });

    public Task PrepareYearAsync(Guid bandId, string name, DateOnly from, DateOnly to, bool students, bool teachers, bool courses, bool classes, bool books, bool schedule) =>
        Call("school_prepare_year", new()
        {
            ["p_band_id"] = bandId, ["p_name"] = name, ["p_from"] = Iso(from), ["p_to"] = Iso(to), ["p_students"] = students, ["p_teachers"] = teachers,
            ["p_courses"] = courses, ["p_classes"] = classes, ["p_books"] = books, ["p_schedule"] = schedule,
        });

    public Task UpdateNextAsync(Guid bandId, string name, DateOnly from, DateOnly to) =>
        Call("school_update_next", new() { ["p_band_id"] = bandId, ["p_name"] = name, ["p_from"] = Iso(from), ["p_to"] = Iso(to) });

    public Task SetNextPersonAsync(Guid bandId, bool student, Guid id, bool keep, int? courseYear) =>
        Call("school_next_person", new() { ["p_band_id"] = bandId, ["p_kind"] = student ? "student" : "teacher", ["p_id"] = id, ["p_keep"] = keep, ["p_course_year"] = courseYear });

    public Task AddNextClassAsync(Guid bandId, Guid courseId, Guid? teacherId, string name, IEnumerable<Guid> studentIds) =>
        Call("school_add_next_class", new() { ["p_band_id"] = bandId, ["p_course_id"] = courseId, ["p_teacher_id"] = teacherId, ["p_name"] = name, ["p_student_ids"] = studentIds.ToList() });

    public Task DiscardNextAsync(Guid bandId) => Call("school_discard_next", new() { ["p_band_id"] = bandId });

    /// <summary>Apre il nuovo anno e cancella per sempre i dati di quello in corso.</summary>
    public Task OpenYearAsync(Guid bandId) => Call("school_open_year", new() { ["p_band_id"] = bandId, ["p_confirm"] = true });

    // Solo per le eliminazioni: letture e scritture passano dalle funzioni
    [Supabase.Postgrest.Attributes.Table("school_courses")] public class SchoolCourseRow : Row { }
    [Supabase.Postgrest.Attributes.Table("school_classes")] public class SchoolClassRow : Row { }
    [Supabase.Postgrest.Attributes.Table("school_students")] public class SchoolStudentRow : Row { }
    [Supabase.Postgrest.Attributes.Table("school_teachers")] public class SchoolTeacherRow : Row { }
    [Supabase.Postgrest.Attributes.Table("school_books")] public class SchoolBookRow : Row { }
    [Supabase.Postgrest.Attributes.Table("school_slots")] public class SchoolSlotRow : Row { }
    [Supabase.Postgrest.Attributes.Table("school_grades")] public class SchoolGradeRow : Row { }
    [Supabase.Postgrest.Attributes.Table("school_private_notes")] public class SchoolNoteRow : Row { }
    public abstract class Row : Supabase.Postgrest.Models.BaseModel { [Supabase.Postgrest.Attributes.PrimaryKey("id", true)] public Guid Id { get; set; } }
}
