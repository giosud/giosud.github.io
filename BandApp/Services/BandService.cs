using System.Text.Json;
using BandApp.Models;
using static Supabase.Postgrest.Constants;

namespace BandApp.Services;

/// <summary>Accesso ai dati di bande, membri, strumenti e permessi.</summary>
public class BandService
{
    private readonly Supabase.Client _db;

    public BandService(Supabase.Client db) => _db = db;

    public Guid? CurrentUserId =>
        Guid.TryParse(_db.Auth.CurrentUser?.Id, out var id) ? id : null;

    // ---------- Profilo ----------

    public async Task<Profile?> GetMyProfileAsync()
    {
        if (CurrentUserId is not { } uid) return null;
        var r = await _db.From<Profile>().Filter("id", Operator.Equals, uid.ToString()).Get();
        return r.Models.FirstOrDefault();
    }

    public Task SaveProfileAsync(Profile p) => _db.From<Profile>().Update(p);

    private const string AvatarBucket = "avatars";

    /// <summary>Carica la foto profilo (già ridimensionata) e la collega al profilo.</summary>
    public async Task<string> UploadAvatarAsync(Profile p, byte[] bytes, string contentType)
    {
        var path = $"{p.Id}/foto-{DateTime.UtcNow:yyyyMMddHHmmss}.png";
        var bucket = _db.Storage.From(AvatarBucket);
        await bucket.Upload(bytes, path, new Supabase.Storage.FileOptions { ContentType = contentType, Upsert = false });
        var oldPath = AvatarPath(p.AvatarUrl);
        p.AvatarUrl = bucket.GetPublicUrl(path).TrimEnd('?');
        await SaveProfileAsync(p);
        if (oldPath is not null) await TryRemoveAvatar(oldPath);
        return p.AvatarUrl;
    }

    public async Task RemoveAvatarAsync(Profile p)
    {
        var oldPath = AvatarPath(p.AvatarUrl);
        p.AvatarUrl = null;
        await SaveProfileAsync(p);
        if (oldPath is not null) await TryRemoveAvatar(oldPath);
    }

    /// <summary>
    /// Lancia un'eccezione con il motivo se l'account non si può eliminare (amministratore di una banda, oggetti in
    /// prestito). Va chiamato prima di disattivare le notifiche e togliere la foto, così un rifiuto non fa perdere nulla.
    /// </summary>
    public async Task EnsureCanDeleteAccountAsync()
    {
        var r = await _db.Rpc("account_deletion_blocker", new Dictionary<string, object?>());
        var reason = string.IsNullOrEmpty(r.Content) ? null : JsonSerializer.Deserialize<string?>(r.Content);
        if (!string.IsNullOrEmpty(reason)) throw new InvalidOperationException(reason);
    }

    /// <summary>
    /// Elimina l'account dell'utente collegato: toglie le sue foto profilo dallo storage, poi la funzione
    /// delete_my_account (script 11) cancella l'utente e, a cascata, profilo, iscrizioni, notifiche e push.
    /// Non è permesso a chi è amministratore di una banda o ha oggetti in prestito: lo blocca il database.
    /// </summary>
    public async Task DeleteMyAccountAsync()
    {
        if (CurrentUserId is not { } uid) return;
        await EnsureCanDeleteAccountAsync();
        try
        {
            var files = await _db.Storage.From(AvatarBucket).ListAsync(uid.ToString());
            var paths = files?.Where(f => !string.IsNullOrEmpty(f.Name)).Select(f => $"{uid}/{f.Name}").ToList();
            if (paths is { Count: > 0 }) await _db.Storage.From(AvatarBucket).RemoveAsync(paths, CancellationToken.None);
        }
        catch { /* se la foto non si toglie, la cancellazione dell'account va avanti lo stesso */ }
        await _db.Rpc("delete_my_account", new Dictionary<string, object?>());
    }

    private async Task TryRemoveAvatar(string path)
    {
        try { await _db.Storage.From(AvatarBucket).RemoveAsync(new List<string> { path }, CancellationToken.None); }
        catch { /* il vecchio file resta: non blocca l'utente */ }
    }

    private static string? AvatarPath(string? url)
    {
        const string marker = "/" + AvatarBucket + "/";
        var i = url?.IndexOf(marker, StringComparison.Ordinal) ?? -1;
        return i < 0 ? null : url![(i + marker.Length)..].Split('?')[0];
    }

    // ---------- Bande ----------

    public async Task<List<MyBand>> GetMyBandsAsync()
    {
        var r = await _db.From<MyBand>().Order("name", Ordering.Ascending).Get();
        return r.Models;
    }

    /// <summary>Ordine delle bande nel menu: prima quelle amministrate, poi le altre, ciascun gruppo per nome.</summary>
    public static List<MyBand> SortForMenu(IEnumerable<MyBand> bands) =>
        bands.OrderBy(b => b.Role == Roles.Admin ? 0 : 1).ThenBy(b => b.Name, StringComparer.CurrentCultureIgnoreCase).ToList();

    public async Task<Band?> GetBandAsync(Guid id)
    {
        var r = await _db.From<Band>().Filter("id", Operator.Equals, id.ToString()).Get();
        return r.Models.FirstOrDefault();
    }

    public async Task<Guid> CreateBandAsync(Band band)
    {
        var r = await _db.From<Band>().Insert(band);
        return r.Models.First().Id;
    }

    public Task UpdateBandAsync(Band band) => _db.From<Band>().Update(band);

    private const string LogoBucket = "band-logos";

    /// <summary>Carica il logo (immagine già ridimensionata) e lo collega alla banda.</summary>
    public async Task<string> UploadLogoAsync(Band band, byte[] bytes, string contentType)
    {
        var ext = contentType switch { "image/jpeg" => "jpg", "image/webp" => "webp", _ => "png" };
        var path = $"{band.Id}/logo-{DateTime.UtcNow:yyyyMMddHHmmss}.{ext}";
        var bucket = _db.Storage.From(LogoBucket);
        await bucket.Upload(bytes, path, new Supabase.Storage.FileOptions { ContentType = contentType, Upsert = false });
        var oldPath = LogoPath(band.LogoUrl);
        band.LogoUrl = bucket.GetPublicUrl(path).TrimEnd('?');
        await UpdateBandAsync(band);
        if (oldPath is not null) await TryRemove(oldPath);
        return band.LogoUrl;
    }

    public async Task RemoveLogoAsync(Band band)
    {
        var oldPath = LogoPath(band.LogoUrl);
        band.LogoUrl = null;
        await UpdateBandAsync(band);
        if (oldPath is not null) await TryRemove(oldPath);
    }

    private async Task TryRemove(string path)
    {
        try { await _db.Storage.From(LogoBucket).RemoveAsync(new List<string> { path }, CancellationToken.None); }
        catch { /* il vecchio file resta: non blocca l'utente */ }
    }

    private static string? LogoPath(string? url)
    {
        const string marker = "/" + LogoBucket + "/";
        var i = url?.IndexOf(marker, StringComparison.Ordinal) ?? -1;
        return i < 0 ? null : url![(i + marker.Length)..].Split('?')[0];
    }

    public Task DeleteBandAsync(Guid id) =>
        _db.From<Band>().Filter("id", Operator.Equals, id.ToString()).Delete();

    public async Task<Guid> JoinBandAsync(string code)
    {
        var r = await _db.Rpc("join_band", new Dictionary<string, object?> { ["p_code"] = code });
        return JsonSerializer.Deserialize<Guid>(r.Content!);
    }

    public async Task<InviteInfo?> GetInviteInfoAsync(string code)
    {
        var r = await _db.Rpc("invite_info", new Dictionary<string, object?> { ["p_code"] = code });
        return string.IsNullOrEmpty(r.Content)
            ? null
            : JsonSerializer.Deserialize<List<InviteInfo>>(r.Content)?.FirstOrDefault();
    }

    public async Task<BandCodes?> GetBandCodesAsync(Guid bandId)
    {
        var r = await _db.From<BandCodes>().Filter("band_id", Operator.Equals, bandId.ToString()).Get();
        return r.Models.FirstOrDefault();
    }

    public Task RegenerateCodesAsync(Guid bandId) =>
        _db.Rpc("regenerate_band_codes", new Dictionary<string, object?> { ["p_band_id"] = bandId });

    // ---------- Permessi dell'utente corrente ----------

    public async Task<Dictionary<string, int>> GetMyPermissionsAsync(Guid bandId)
    {
        var r = await _db.Rpc("my_permissions", new Dictionary<string, object?> { ["p_band_id"] = bandId });
        return ToDictionary(r.Content);
    }

    public async Task<Dictionary<string, int>> GetEffectivePermissionsAsync(Guid memberId)
    {
        var r = await _db.Rpc("member_effective_permissions", new Dictionary<string, object?> { ["p_member_id"] = memberId });
        return ToDictionary(r.Content);
    }

    private static Dictionary<string, int> ToDictionary(string? json) =>
        string.IsNullOrEmpty(json)
            ? new()
            : (JsonSerializer.Deserialize<List<FeatureLevel>>(json) ?? new()).ToDictionary(x => x.Feature, x => x.Level);

    // ---------- Membri ----------

    public async Task<List<MemberDetail>> GetMembersAsync(Guid bandId)
    {
        var r = await _db.From<MemberDetail>()
            .Filter("band_id", Operator.Equals, bandId.ToString())
            .Order("full_name", Ordering.Ascending)
            .Get();
        return r.Models;
    }

    public async Task<MemberDetail?> GetMemberAsync(Guid memberId)
    {
        var r = await _db.From<MemberDetail>().Filter("id", Operator.Equals, memberId.ToString()).Get();
        return r.Models.FirstOrDefault();
    }

    public Task UpdateMemberAsync(Guid memberId, string role, string? section) =>
        _db.From<BandMember>()
            .Filter("id", Operator.Equals, memberId.ToString())
            .Set(m => m.Role, role)
            .Set(m => m.Section!, string.IsNullOrWhiteSpace(section) ? null! : section.Trim())
            .Update();

    /// <summary>Nomina amministratore un altro membro (script 13): chi lo nomina resta amministratore.</summary>
    public Task PromoteAdminAsync(Guid bandId, Guid memberId) =>
        _db.Rpc("promote_band_admin", new Dictionary<string, object?> { ["p_band_id"] = bandId, ["p_member_id"] = memberId });

    /// <summary>Toglie il ruolo a un altro amministratore, che resta nella banda come membro (script 13).</summary>
    public Task DemoteAdminAsync(Guid bandId, Guid memberId) =>
        _db.Rpc("demote_band_admin", new Dictionary<string, object?> { ["p_band_id"] = bandId, ["p_member_id"] = memberId });

    /// <summary>L'utente collegato lascia il ruolo di amministratore e diventa membro: serve un altro amministratore (script 13).</summary>
    public Task LeaveAdminAsync(Guid bandId) =>
        _db.Rpc("leave_band_admin", new Dictionary<string, object?> { ["p_band_id"] = bandId });

    public Task RemoveMemberAsync(Guid memberId) =>
        _db.From<BandMember>().Filter("id", Operator.Equals, memberId.ToString()).Delete();

    // ---------- Strumenti ----------

    public async Task<List<Instrument>> GetInstrumentsAsync(Guid bandId)
    {
        var r = await _db.From<Instrument>()
            .Filter("band_id", Operator.Equals, bandId.ToString())
            .Order("sort_order", Ordering.Ascending)
            .Order("name", Ordering.Ascending)
            .Get();
        return r.Models;
    }

    /// <summary>Strumenti della banda secondo l'opzione "Raggruppa le percussioni".</summary>
    public async Task<InstrumentSet> GetInstrumentSetAsync(Band band) =>
        new(await GetInstrumentsAsync(band.Id), band.GroupPercussion);

    /// <summary>Accende o spegne il raggruppamento delle percussioni (solo l'amministratore).</summary>
    public async Task SetGroupPercussionAsync(Band band, bool on)
    {
        await _db.Rpc("set_group_percussion", new Dictionary<string, object?> { ["p_band_id"] = band.Id, ["p_on"] = on });
        band.GroupPercussion = on;
    }

    public async Task<List<CatalogInstrument>> GetCatalogAsync()
    {
        var r = await _db.From<CatalogInstrument>().Order("sort_order", Ordering.Ascending).Get();
        return r.Models;
    }

    public Task AddInstrumentAsync(Instrument i) => _db.From<Instrument>().Insert(i);

    public Task UpdateInstrumentAsync(Instrument i) => _db.From<Instrument>().Update(i);

    public Task DeleteInstrumentAsync(Guid id) =>
        _db.From<Instrument>().Filter("id", Operator.Equals, id.ToString()).Delete();

    public async Task<List<MemberInstrument>> GetMemberInstrumentsAsync(Guid memberId)
    {
        var r = await _db.From<MemberInstrument>().Filter("member_id", Operator.Equals, memberId.ToString()).Get();
        return r.Models;
    }

    /// <summary>Quante persone della banda hanno ciascuno strumento associato.</summary>
    public async Task<Dictionary<Guid, int>> GetInstrumentMemberCountsAsync(InstrumentSet set)
    {
        var ids = set.All.Select(x => x.Id.ToString()).ToList();
        if (ids.Count == 0) return new();
        var r = await _db.From<MemberInstrument>().Filter("instrument_id", Operator.In, ids).Get();
        // con le percussioni raggruppate ogni percussione conta tutti i percussionisti, una volta sola
        var counts = r.Models.GroupBy(x => set.ChoiceOf(x.InstrumentId)).ToDictionary(g => g.Key, g => g.Select(x => x.MemberId).Distinct().Count());
        return set.All.Where(i => counts.ContainsKey(set.ChoiceOf(i.Id))).ToDictionary(i => i.Id, i => counts[set.ChoiceOf(i.Id)]);
    }

    public Task SetMemberInstrumentsAsync(Guid memberId, IEnumerable<InstrumentChoice> choices, Guid? primaryId) =>
        _db.Rpc("set_member_instruments", new Dictionary<string, object?>
        {
            ["p_member_id"] = memberId,
            ["p_items"] = choices.ToList(),
            ["p_primary_id"] = primaryId,
        });

    // ---------- Profili di permessi ----------

    public async Task<List<PermissionProfile>> GetPermissionProfilesAsync(Guid bandId)
    {
        var r = await _db.From<PermissionProfile>()
            .Filter("band_id", Operator.Equals, bandId.ToString())
            .Order("name", Ordering.Ascending)
            .Get();
        return r.Models;
    }

    public async Task<List<ProfilePermission>> GetProfilePermissionsAsync(IEnumerable<Guid> profileIds)
    {
        var ids = profileIds.Select(x => x.ToString()).ToList();
        if (ids.Count == 0) return new();
        var r = await _db.From<ProfilePermission>().Filter("profile_id", Operator.In, ids).Get();
        return r.Models;
    }

    public async Task<Guid> CreatePermissionProfileAsync(Guid bandId, string name, string? description)
    {
        var r = await _db.From<PermissionProfile>().Insert(new PermissionProfile
        {
            BandId = bandId,
            Name = name.Trim(),
            Description = description
        });
        return r.Models.First().Id;
    }

    public Task UpdatePermissionProfileAsync(PermissionProfile p) => _db.From<PermissionProfile>().Update(p);

    public Task DeletePermissionProfileAsync(Guid id) =>
        _db.From<PermissionProfile>().Filter("id", Operator.Equals, id.ToString()).Delete();

    public async Task SetProfilePermissionAsync(Guid profileId, string feature, int level)
    {
        await _db.From<ProfilePermission>()
            .Filter("profile_id", Operator.Equals, profileId.ToString())
            .Filter("feature", Operator.Equals, feature)
            .Delete();
        if (level > 0)
            await _db.From<ProfilePermission>().Insert(new ProfilePermission { ProfileId = profileId, Feature = feature, Level = level });
    }

    // ---------- Permessi del singolo membro ----------

    public async Task<List<MemberProfile>> GetMemberProfilesAsync(Guid memberId)
    {
        var r = await _db.From<MemberProfile>().Filter("member_id", Operator.Equals, memberId.ToString()).Get();
        return r.Models;
    }

    public async Task SetMemberProfileAsync(Guid memberId, Guid profileId, bool assigned)
    {
        if (assigned)
            await _db.From<MemberProfile>().Insert(new MemberProfile { MemberId = memberId, ProfileId = profileId });
        else
            await _db.From<MemberProfile>()
                .Filter("member_id", Operator.Equals, memberId.ToString())
                .Filter("profile_id", Operator.Equals, profileId.ToString())
                .Delete();
    }

    public async Task<List<MemberPermission>> GetMemberOverridesAsync(Guid memberId)
    {
        var r = await _db.From<MemberPermission>().Filter("member_id", Operator.Equals, memberId.ToString()).Get();
        return r.Models;
    }

    /// <summary>level null = nessuna eccezione (vale il risultato dei profili).</summary>
    public async Task SetMemberOverrideAsync(Guid memberId, string feature, int? level)
    {
        await _db.From<MemberPermission>()
            .Filter("member_id", Operator.Equals, memberId.ToString())
            .Filter("feature", Operator.Equals, feature)
            .Delete();
        if (level is { } l)
            await _db.From<MemberPermission>().Insert(new MemberPermission { MemberId = memberId, Feature = feature, Level = l });
    }

    // ---------- Utilità ----------

    /// <summary>Estrae un messaggio leggibile dagli errori di Supabase.</summary>
    // ---------- Eventi ----------

    public async Task<List<BandEvent>> GetEventsAsync(Guid bandId) =>
        (await _db.From<BandEvent>().Filter("band_id", Operator.Equals, bandId.ToString())
            .Order("starts_at", Ordering.Ascending).Get()).Models;

    public async Task<BandEvent?> GetEventAsync(Guid id) =>
        (await _db.From<BandEvent>().Filter("id", Operator.Equals, id.ToString()).Get()).Models.FirstOrDefault();

    /// <summary>Crea (alla creazione tutti i membri diventano partecipanti) o aggiorna l'evento; se richiesto registra l'avviso ai membri.</summary>
    public async Task<BandEvent> SaveEventAsync(BandEvent e, bool isNew, bool notify, string? changes = null)
    {
        var saved = isNew
            ? (await _db.From<BandEvent>().Insert(e)).Models.First()
            : (await _db.From<BandEvent>().Update(e)).Models.FirstOrDefault() ?? e;
        if (notify)
            await _db.From<EventNotice>().Insert(new EventNotice { EventId = saved.Id, BandId = saved.BandId, Kind = isNew ? "created" : "updated", Changes = changes });
        return saved;
    }

    /// <summary>Registra la richiesta di avvisare i membri dell'evento di una modifica.</summary>
    public async Task AddEventNoticeAsync(Guid eventId, Guid bandId, string? changes = null) =>
        await _db.From<EventNotice>().Insert(new EventNotice { EventId = eventId, BandId = bandId, Kind = "updated", Changes = changes });

    /// <summary>Avviso solo a chi è stato aggiunto ("added") o tolto ("removed") dai partecipanti.</summary>
    public async Task AddEventMemberNoticeAsync(Guid eventId, Guid bandId, string audience, List<Guid> memberIds) =>
        await _db.From<EventNotice>().Insert(new EventNotice { EventId = eventId, BandId = bandId, Kind = "updated", Audience = audience, TargetMembers = memberIds });

    // ---------- Sondaggi ----------

    public async Task<List<Poll>> GetPollsAsync(Guid bandId) =>
        (await _db.From<Poll>().Filter("band_id", Operator.Equals, bandId.ToString())
            .Order("created_at", Ordering.Descending).Get()).Models;

    public async Task<Poll?> GetPollAsync(Guid id) =>
        (await _db.From<Poll>().Filter("id", Operator.Equals, id.ToString()).Get()).Models.FirstOrDefault();

    public async Task<List<PollOption>> GetPollOptionsAsync(Guid pollId) =>
        (await _db.From<PollOption>().Filter("poll_id", Operator.Equals, pollId.ToString())
            .Order("position", Ordering.Ascending).Get()).Models;

    /// <summary>Le mie risposte a tutti i sondaggi della banda.</summary>
    public async Task<List<PollVote>> GetMyPollVotesAsync(Guid bandId) =>
        (await _db.From<PollVote>().Filter("band_id", Operator.Equals, bandId.ToString()).Get()).Models;

    /// <summary>Crea il sondaggio con le sue risposte e, se richiesto, avvisa la banda.</summary>
    public async Task<Poll> CreatePollAsync(Poll poll, IList<string> labels, bool notify)
    {
        var saved = (await _db.From<Poll>().Insert(poll)).Models.First();
        var options = labels.Select((l, i) => new PollOption { PollId = saved.Id, BandId = saved.BandId, Label = l, Position = i }).ToList();
        await _db.From<PollOption>().Insert(options);
        if (notify) await PollNotifyAsync(saved.Id, false);
        return saved;
    }

    public Task CastVoteAsync(Guid pollId, IEnumerable<Guid> optionIds) =>
        _db.Rpc("cast_vote", new Dictionary<string, object?> { ["p_poll_id"] = pollId, ["p_option_ids"] = optionIds.ToList() });

    public async Task<List<PollResultRow>> GetPollResultsAsync(Guid pollId) =>
        JsonSerializer.Deserialize<List<PollResultRow>>((await _db.Rpc("poll_results", new Dictionary<string, object?> { ["p_poll_id"] = pollId })).Content ?? "[]") ?? new();

    public async Task<List<PollStat>> GetPollStatsAsync(Guid bandId) =>
        JsonSerializer.Deserialize<List<PollStat>>((await _db.Rpc("poll_stats", new Dictionary<string, object?> { ["p_band_id"] = bandId })).Content ?? "[]") ?? new();

    public async Task<List<PollMissing>> GetPollMissingAsync(Guid pollId) =>
        JsonSerializer.Deserialize<List<PollMissing>>((await _db.Rpc("poll_missing", new Dictionary<string, object?> { ["p_poll_id"] = pollId })).Content ?? "[]") ?? new();

    /// <summary>Avvisa la banda del sondaggio, o ricorda solo a chi non ha risposto. Ritorna quante persone.</summary>
    public async Task<int> PollNotifyAsync(Guid pollId, bool onlyMissing) =>
        JsonSerializer.Deserialize<int>((await _db.Rpc("poll_notify", new Dictionary<string, object?> { ["p_poll_id"] = pollId, ["p_only_missing"] = onlyMissing })).Content ?? "0");

    public async Task ClosePollAsync(Guid pollId) =>
        await _db.From<Poll>().Filter("id", Operator.Equals, pollId.ToString()).Set(x => x.ClosedAt!, DateTimeOffset.UtcNow).Update();

    public Task DeletePollAsync(Guid pollId) =>
        _db.From<Poll>().Filter("id", Operator.Equals, pollId.ToString()).Delete();

    // ---------- Inventario ----------

    private const string InventoryBucket = "inventory-photos";

    /// <summary>Tutti gli oggetti (chi non ha il permesso riceve solo quelli che ha in prestito).</summary>
    public async Task<List<InventoryItem>> GetInventoryAsync(Guid bandId) =>
        (await _db.From<InventoryItem>().Filter("band_id", Operator.Equals, bandId.ToString())
            .Order("name", Ordering.Ascending).Get()).Models;

    public async Task<List<InventoryItem>> GetMyInventoryAsync(Guid bandId, Guid memberId) =>
        (await _db.From<InventoryItem>().Filter("band_id", Operator.Equals, bandId.ToString())
            .Filter("holder_member_id", Operator.Equals, memberId.ToString())
            .Order("name", Ordering.Ascending).Get()).Models;

    public async Task<List<InventoryLoan>> GetInventoryLoansAsync(Guid itemId) =>
        (await _db.From<InventoryLoan>().Filter("item_id", Operator.Equals, itemId.ToString())
            .Order("start_date", Ordering.Descending).Get()).Models;

    public async Task<InventoryItem> SaveInventoryItemAsync(InventoryItem item, bool isNew) =>
        isNew ? (await _db.From<InventoryItem>().Insert(item)).Models.First()
              : (await _db.From<InventoryItem>().Update(item)).Models.FirstOrDefault() ?? item;

    public async Task DeleteInventoryItemAsync(InventoryItem item)
    {
        await _db.From<InventoryItem>().Filter("id", Operator.Equals, item.Id.ToString()).Delete();
        if (PhotoPath(item.PhotoUrl, InventoryBucket) is { } old) await TryRemoveFrom(InventoryBucket, old);
    }

    public async Task UploadInventoryPhotoAsync(InventoryItem item, byte[] bytes, string contentType)
    {
        var ext = contentType switch { "image/png" => "png", "image/webp" => "webp", _ => "jpg" };
        var path = $"{item.BandId}/{item.Id}-{DateTime.UtcNow:yyyyMMddHHmmss}.{ext}";
        var bucket = _db.Storage.From(InventoryBucket);
        await bucket.Upload(bytes, path, new Supabase.Storage.FileOptions { ContentType = contentType, Upsert = false });
        var oldPath = PhotoPath(item.PhotoUrl, InventoryBucket);
        item.PhotoUrl = bucket.GetPublicUrl(path).TrimEnd('?');
        if (oldPath is not null) await TryRemoveFrom(InventoryBucket, oldPath);
    }

    public async Task RemoveInventoryPhotoAsync(InventoryItem item)
    {
        var oldPath = PhotoPath(item.PhotoUrl, InventoryBucket);
        item.PhotoUrl = null;
        if (oldPath is not null) await TryRemoveFrom(InventoryBucket, oldPath);
    }

    /// <summary>Chiede a chi ha l'oggetto di riportarlo (notifica con messaggio facoltativo).</summary>
    public Task RemindInventoryAsync(Guid itemId, string? note) =>
        _db.Rpc("inventory_remind", new Dictionary<string, object?> { ["p_item_id"] = itemId, ["p_note"] = note });

    /// <summary>Segnala un problema a chi gestisce l'inventario. Ritorna quante persone sono state avvisate.</summary>
    public async Task<int> ReportInventoryProblemAsync(Guid itemId, string note) =>
        JsonSerializer.Deserialize<int>((await _db.Rpc("inventory_report_problem", new Dictionary<string, object?> { ["p_item_id"] = itemId, ["p_note"] = note })).Content ?? "0");

    // ---------- Divise ----------

    private const string UniformBucket = "uniform-photos";

    public async Task<List<Uniform>> GetUniformsAsync(Guid bandId) =>
        (await _db.From<Uniform>().Filter("band_id", Operator.Equals, bandId.ToString())
            .Order("name", Ordering.Ascending).Get()).Models;

    public async Task<Uniform?> GetUniformAsync(Guid id) =>
        (await _db.From<Uniform>().Filter("id", Operator.Equals, id.ToString()).Get()).Models.FirstOrDefault();

    public async Task<Uniform> SaveUniformAsync(Uniform u, bool isNew) =>
        isNew ? (await _db.From<Uniform>().Insert(u)).Models.First()
              : (await _db.From<Uniform>().Update(u)).Models.FirstOrDefault() ?? u;

    /// <summary>Elimina la divisa e la sua foto; gli eventi che la usavano restano senza divisa.</summary>
    public async Task DeleteUniformAsync(Uniform u)
    {
        await _db.From<Uniform>().Filter("id", Operator.Equals, u.Id.ToString()).Delete();
        if (PhotoPath(u.PhotoUrl) is { } old) await TryRemoveFrom(UniformBucket, old);
    }

    /// <summary>Carica la foto (già ridimensionata) e la collega alla divisa, togliendo la precedente.</summary>
    public async Task<string> UploadUniformPhotoAsync(Uniform u, byte[] bytes, string contentType)
    {
        var ext = contentType switch { "image/png" => "png", "image/webp" => "webp", _ => "jpg" };
        var path = $"{u.BandId}/{u.Id}-{DateTime.UtcNow:yyyyMMddHHmmss}.{ext}";
        var bucket = _db.Storage.From(UniformBucket);
        await bucket.Upload(bytes, path, new Supabase.Storage.FileOptions { ContentType = contentType, Upsert = false });
        var oldPath = PhotoPath(u.PhotoUrl);
        u.PhotoUrl = bucket.GetPublicUrl(path).TrimEnd('?');
        if (oldPath is not null) await TryRemoveFrom(UniformBucket, oldPath);
        return u.PhotoUrl;
    }

    public async Task RemoveUniformPhotoAsync(Uniform u)
    {
        var oldPath = PhotoPath(u.PhotoUrl);
        u.PhotoUrl = null;
        if (oldPath is not null) await TryRemoveFrom(UniformBucket, oldPath);
    }

    private static string? PhotoPath(string? url, string bucket = UniformBucket)
    {
        var marker = "/" + bucket + "/";
        var i = url?.IndexOf(marker, StringComparison.Ordinal) ?? -1;
        return i < 0 ? null : url![(i + marker.Length)..].Split('?')[0];
    }

    private async Task TryRemoveFrom(string bucket, string path)
    {
        try { await _db.Storage.From(bucket).RemoveAsync(new List<string> { path }, CancellationToken.None); }
        catch { /* il vecchio file resta: non blocca l'utente */ }
    }

    public Task DeleteEventAsync(Guid id) =>
        _db.From<BandEvent>().Filter("id", Operator.Equals, id.ToString()).Delete();

    /// <summary>Partecipanti di tutti gli eventi della banda che l'utente può vedere (a blocchi: il server ne dà al massimo 1000 per volta).</summary>
    public async Task<List<EventMember>> GetBandEventMembersAsync(Guid bandId)
    {
        // CountType.Exact: con il conteggio stimato (predefinito della libreria) il server può rifiutare le pagine successive
        const int size = 1000;
        var all = new List<EventMember>();
        while (true)
        {
            var page = (await _db.From<EventMember>().Filter("band_id", Operator.Equals, bandId.ToString())
                .Order("event_id", Ordering.Ascending).Order("member_id", Ordering.Ascending)
                .Range(all.Count, all.Count + size - 1).Get(countType: CountType.Exact)).Models;
            all.AddRange(page);
            if (page.Count < size) return all;
        }
    }

    public async Task<List<EventMember>> GetEventMembersAsync(Guid eventId) =>
        (await _db.From<EventMember>().Filter("event_id", Operator.Equals, eventId.ToString()).Get()).Models;

    public Task AddEventMemberAsync(Guid eventId, Guid memberId) =>
        _db.From<EventMember>().Insert(new EventMember { EventId = eventId, MemberId = memberId });

    public Task RemoveEventMemberAsync(Guid eventId, Guid memberId) =>
        _db.From<EventMember>().Filter("event_id", Operator.Equals, eventId.ToString())
            .Filter("member_id", Operator.Equals, memberId.ToString()).Delete();

    public Task SetEventResponseAsync(Guid eventId, Guid memberId, string response) =>
        _db.From<EventMember>().Filter("event_id", Operator.Equals, eventId.ToString())
            .Filter("member_id", Operator.Equals, memberId.ToString())
            .Set(x => x.Response, response).Update();

    public async Task<List<EventPiece>> GetEventPiecesAsync(Guid eventId) =>
        (await _db.From<EventPiece>().Filter("event_id", Operator.Equals, eventId.ToString())
            .Order("position", Ordering.Ascending).Get()).Models;

    /// <summary>Eventi non ancora conclusi che hanno il brano in scaletta (quelli che l'utente può vedere).</summary>
    public async Task<List<BandEvent>> GetUpcomingEventsOfPieceAsync(Guid pieceId)
    {
        var links = (await _db.From<EventPiece>().Filter("piece_id", Operator.Equals, pieceId.ToString()).Get()).Models;
        var ids = links.Select(x => x.EventId.ToString()).ToList();
        if (ids.Count == 0) return new();
        var evs = (await _db.From<BandEvent>().Filter("id", Operator.In, ids).Get()).Models;
        var now = DateTimeOffset.UtcNow;
        return evs.Where(e => e.EndsAt > now).OrderBy(e => e.StartsAt).ToList();
    }

    public Task AddEventPieceAsync(Guid eventId, Guid pieceId, int position) =>
        _db.From<EventPiece>().Insert(new EventPiece { EventId = eventId, PieceId = pieceId, Position = position });

    public Task RemoveEventPieceAsync(Guid eventId, Guid pieceId) =>
        _db.From<EventPiece>().Filter("event_id", Operator.Equals, eventId.ToString())
            .Filter("piece_id", Operator.Equals, pieceId.ToString()).Delete();

    /// <summary>Salva l'ordine della scaletta (posizione = indice nell'elenco).</summary>
    public async Task SaveEventPieceOrderAsync(Guid eventId, IList<Guid> pieceIds)
    {
        for (var i = 0; i < pieceIds.Count; i++)
            await _db.From<EventPiece>().Filter("event_id", Operator.Equals, eventId.ToString())
                .Filter("piece_id", Operator.Equals, pieceIds[i].ToString())
                .Set(x => x.Position, i).Update();
    }

    // ---------- Notifiche nell'app ----------

    public async Task<List<AppNotification>> GetNotificationsAsync(int limit = 50) =>
        (await _db.From<AppNotification>().Order("created_at", Ordering.Descending).Limit(limit).Get()).Models;

    public async Task<int> CountUnreadNotificationsAsync() =>
        (await GetNotificationsAsync(100)).Count(n => n.ReadAt is null);

    public async Task MarkNotificationsReadAsync(IEnumerable<Guid> ids)
    {
        foreach (var id in ids)
            await _db.From<AppNotification>().Filter("id", Operator.Equals, id.ToString())
                .Set(x => x.ReadAt!, DateTimeOffset.UtcNow).Update();
    }

    public Task DeleteNotificationAsync(Guid id) =>
        _db.From<AppNotification>().Filter("id", Operator.Equals, id.ToString()).Delete();

    // ---------- Richieste di parti mancanti ----------

    public async Task<List<PartRequest>> GetPartRequestsAsync(Guid pieceId) =>
        (await _db.From<PartRequest>().Filter("piece_id", Operator.Equals, pieceId.ToString())
            .Order("created_at", Ordering.Ascending).Get()).Models;

    public async Task<List<PartRequest>> GetOpenPartRequestsAsync(Guid bandId) =>
        (await _db.From<PartRequest>().Filter("band_id", Operator.Equals, bandId.ToString())
            .Filter("status", Operator.Equals, "open").Get()).Models;

    /// <summary>Chiede la parte di uno strumento (banda e richiedente li imposta il database).</summary>
    public async Task RequestPartAsync(Guid pieceId, Guid instrumentId, Guid bandId) =>
        await _db.From<PartRequest>().Insert(new PartRequest { PieceId = pieceId, InstrumentId = instrumentId, BandId = bandId });

    public async Task ResolvePartRequestAsync(PartRequest r, string status)
    {
        r.Status = status;
        await _db.From<PartRequest>().Update(r);
    }

    // ---------- Notifiche push ----------

    public async Task SavePushSubscriptionAsync(string endpoint, string p256dh, string auth) =>
        await _db.Rpc("save_push_subscription", new Dictionary<string, object?> { ["p_endpoint"] = endpoint, ["p_p256dh"] = p256dh, ["p_auth"] = auth });

    public Task DeletePushSubscriptionAsync(string endpoint) =>
        _db.From<PushSubscriptionRow>().Filter("endpoint", Operator.Equals, endpoint).Delete();

    // ---------- Appello e presenze ----------

    /// <summary>Segna a mano la presenza (true), l'assenza (false) o toglie il segno (null).</summary>
    public async Task SetAttendanceAsync(Guid eventId, Guid memberId, bool? attended, Guid markerMemberId)
    {
        var row = (await _db.From<EventMember>().Filter("event_id", Operator.Equals, eventId.ToString())
            .Filter("member_id", Operator.Equals, memberId.ToString()).Get()).Models.First();
        row.Attended = attended;
        row.AttendedAt = attended is null ? null : DateTimeOffset.UtcNow;
        row.CheckIn = attended is null ? null : "manual";
        row.MarkedBy = attended is null ? null : markerMemberId;
        await _db.From<EventMember>().Update(row);
    }

    public async Task<string> GetCheckinTokenAsync(Guid bandId) =>
        JsonSerializer.Deserialize<string>((await _db.Rpc("get_checkin_token", new Dictionary<string, object?> { ["p_band_id"] = bandId })).Content!)!;

    public async Task<string> RegenerateCheckinTokenAsync(Guid bandId) =>
        JsonSerializer.Deserialize<string>((await _db.Rpc("regenerate_checkin_token", new Dictionary<string, object?> { ["p_band_id"] = bandId })).Content!)!;

    /// <summary>Conferma con il QR la presenza all'evento più vicino.</summary>
    public async Task<CheckInResult> CheckInAsync(string token)
    {
        var r = await _db.Rpc("check_in", new Dictionary<string, object?> { ["p_token"] = token });
        return JsonSerializer.Deserialize<CheckInResult>(r.Content!)!;
    }

    // ---------- Bacheca ----------

    private async Task<List<T>> RpcList<T>(string function, Dictionary<string, object?> args)
    {
        var r = await _db.Rpc(function, args);
        return string.IsNullOrEmpty(r.Content) ? new() : JsonSerializer.Deserialize<List<T>>(r.Content) ?? new();
    }

    /// <summary>Messaggi della bacheca che l'utente può vedere: prima quelli in evidenza, poi i più recenti.</summary>
    public Task<List<BoardItem>> GetBoardAsync(Guid bandId, int limit, int offset = 0) =>
        RpcList<BoardItem>("board_feed", new() { ["p_band_id"] = bandId, ["p_limit"] = limit, ["p_offset"] = offset });

    public async Task<BoardItem?> GetBoardItemAsync(Guid bandId, Guid postId) =>
        (await RpcList<BoardItem>("board_feed", new() { ["p_band_id"] = bandId, ["p_limit"] = 1, ["p_offset"] = 0, ["p_post_id"] = postId })).FirstOrDefault();

    public Task MarkBoardReadAsync(IEnumerable<Guid> postIds) =>
        _db.Rpc("mark_board_read", new Dictionary<string, object?> { ["p_post_ids"] = postIds.ToArray() });

    /// <summary>Destinatari dell'avviso, con la data di lettura per chi l'ha visto.</summary>
    public Task<List<BoardReader>> GetBoardReadersAsync(Guid postId) =>
        RpcList<BoardReader>("board_post_readers", new() { ["p_post_id"] = postId });

    /// <summary>Nuova notifica a chi non ha ancora letto l'avviso; restituisce a quante persone.</summary>
    public async Task<int> RemindBoardPostAsync(Guid postId)
    {
        var r = await _db.Rpc("remind_board_post", new Dictionary<string, object?> { ["p_post_id"] = postId });
        return int.TryParse(r.Content, out var n) ? n : 0;
    }

    public async Task<BoardPost?> GetBoardPostAsync(Guid id) =>
        (await _db.From<BoardPost>().Filter("id", Operator.Equals, id.ToString()).Get()).Models.FirstOrDefault();

    public async Task AddBoardPostAsync(BoardPost p) => await _db.From<BoardPost>().Insert(p);

    public async Task UpdateBoardPostAsync(BoardPost p) => await _db.From<BoardPost>().Update(p);

    public Task DeleteBoardPostAsync(Guid id) =>
        _db.From<BoardPost>().Filter("id", Operator.Equals, id.ToString()).Delete();

    // ---------- Eventi ricorrenti ----------

    public async Task<List<EventSeries>> GetSeriesAsync(Guid bandId) =>
        (await _db.From<EventSeries>().Filter("band_id", Operator.Equals, bandId.ToString())
            .Order("weekday", Ordering.Ascending).Order("start_time", Ordering.Ascending).Get()).Models;

    public async Task<EventSeries> AddSeriesAsync(EventSeries s) => (await _db.From<EventSeries>().Insert(s)).Models.First();

    public Task SetSeriesActiveAsync(Guid id, bool active) =>
        _db.From<EventSeries>().Filter("id", Operator.Equals, id.ToString()).Set(x => x.Active, active).Update();

    /// <summary>Elimina la ricorrenza e i suoi eventi futuri (quelli passati restano nell'agenda).</summary>
    public async Task DeleteSeriesAsync(Guid id)
    {
        await _db.From<BandEvent>().Filter("series_id", Operator.Equals, id.ToString())
            .Filter("starts_at", Operator.GreaterThanOrEqual, DateTimeOffset.UtcNow.ToString("o")).Delete();
        await _db.From<EventSeries>().Filter("id", Operator.Equals, id.ToString()).Delete();
    }

    /// <summary>Crea gli eventi mancanti della ricorrenza (mese corrente e, a fine mese, il successivo); restituisce quanti ne ha creati.</summary>
    public async Task<int> GenerateSeriesEventsAsync(Guid seriesId)
    {
        var r = await _db.Rpc("generate_series_events", new Dictionary<string, object?> { ["p_series_id"] = seriesId });
        return int.TryParse(r.Content, out var n) ? n : 0;
    }

    public static string ErrorText(Exception ex)
    {
        var msg = ex.Message;
        try
        {
            using var doc = JsonDocument.Parse(msg);
            foreach (var key in new[] { "message", "msg", "error_description", "error" })
                if (doc.RootElement.TryGetProperty(key, out var v) && v.ValueKind == JsonValueKind.String)
                    return Translate(v.GetString()!);
        }
        catch (JsonException) { }
        return Translate(msg);
    }

    private static string Translate(string msg) => msg switch
    {
        var m when m.Contains("Invalid login credentials") => "Email o password non corretti.",
        var m when m.Contains("Email not confirmed") => "Devi prima confermare l'email: controlla la posta.",
        var m when m.Contains("User already registered") => "Esiste già un account con questa email.",
        var m when m.Contains("Password should be") => "La password deve avere almeno 6 caratteri.",
        var m when m.Contains("duplicate key") => "Esiste già un elemento con questo nome.",
        var m when m.Contains("Bucket not found") => "Manca lo spazio per i loghi: esegui lo script SQL 5 in Supabase.",
        var m when m.Contains("exceeded the maximum allowed size") || m.Contains("Payload too large") => "L'immagine è troppo grande (massimo 1 MB).",
        var m when m.Contains("row-level security") => "Non hai il permesso per questa operazione.",
        _ => msg
    };

    // ---------- Repertorio ----------

    private const string ScoresBucket = "scores";

    public async Task<List<Piece>> GetPiecesAsync(Guid bandId) =>
        (await _db.From<Piece>().Filter("band_id", Operator.Equals, bandId.ToString()).Get()).Models;

    public async Task<Piece?> GetPieceAsync(Guid id) =>
        (await _db.From<Piece>().Filter("id", Operator.Equals, id.ToString()).Get()).Models.FirstOrDefault();

    public async Task<Piece> AddPieceAsync(Piece p) => (await _db.From<Piece>().Insert(p)).Models.First();

    public Task UpdatePieceAsync(Piece p) => _db.From<Piece>().Update(p);

    public async Task DeletePieceAsync(Piece p)
    {
        var files = await GetPieceFilesAsync(p.Id);
        await _db.From<Piece>().Filter("id", Operator.Equals, p.Id.ToString()).Delete();
        foreach (var f in files) await TryRemoveScore(f.StoragePath);
    }

    public async Task<List<PieceFile>> GetPieceFilesAsync(Guid pieceId) =>
        (await _db.From<PieceFile>().Filter("piece_id", Operator.Equals, pieceId.ToString())
            .Order("created_at", Ordering.Ascending).Get()).Models;

    public async Task<List<PiecePart>> GetPiecePartsAsync(Guid pieceId) =>
        (await _db.From<PiecePart>().Filter("piece_id", Operator.Equals, pieceId.ToString()).Get()).Models;

    /// <summary>Brani, file e parti di una scaletta, con una lettura per tabella invece di una per brano.</summary>
    public async Task<(List<Piece> Pieces, List<PieceFile> Files, List<PiecePart> Parts)> GetSetlistContentAsync(IEnumerable<EventPiece> setlist)
    {
        var ids = setlist.Select(s => s.PieceId.ToString()).ToList();
        if (ids.Count == 0) return (new(), new(), new());
        return (await PagesAsync<Piece>("id", ids), await PagesAsync<PieceFile>("piece_id", ids), await PagesAsync<PiecePart>("piece_id", ids));
    }

    /// <summary>Tutte le righe con la colonna tra i valori dati (a blocchi: il server ne dà al massimo 1000 per volta).</summary>
    private async Task<List<T>> PagesAsync<T>(string column, List<string> values) where T : Supabase.Postgrest.Models.BaseModel, new()
    {
        const int size = 1000;
        var all = new List<T>();
        while (true)
        {
            // Exact: con il conteggio stimato (predefinito della libreria) il server può rifiutare le pagine successive
            var page = (await _db.From<T>().Filter(column, Operator.In, values)
                .Order("id", Ordering.Ascending).Range(all.Count, all.Count + size - 1).Get(countType: CountType.Exact)).Models;
            all.AddRange(page);
            if (page.Count < size) return all;
        }
    }

    /// <summary>Strumento e pagine delle parti di tutti i brani della banda visibili all'utente (a blocchi: il server ne dà al massimo 1000 per volta).</summary>
    public async Task<List<PiecePart>> GetBandPartsAsync(Guid bandId)
    {
        const int size = 1000;
        var all = new List<PiecePart>();
        while (true)
        {
            // Exact: con il conteggio stimato (predefinito della libreria) il server può rifiutare le pagine successive
            var page = (await _db.From<PiecePart>().Filter("band_id", Operator.Equals, bandId.ToString())
                .Order("id", Ordering.Ascending).Range(all.Count, all.Count + size - 1).Get(countType: CountType.Exact)).Models;
            all.AddRange(page);
            if (page.Count < size) return all;
        }
    }

    /// <summary>Carica un PDF nello Storage (cartella banda/brano) e lo collega al brano.</summary>
    public async Task<PieceFile> UploadPieceFileAsync(Piece piece, string fileName, byte[] bytes)
    {
        var path = $"{piece.BandId}/{piece.Id}/{Guid.NewGuid():N}.pdf";
        await _db.Storage.From(ScoresBucket).Upload(bytes, path,
            new Supabase.Storage.FileOptions { ContentType = "application/pdf", Upsert = false });
        try
        {
            var r = await _db.From<PieceFile>().Insert(new PieceFile
            {
                PieceId = piece.Id, Name = fileName, StoragePath = path, SizeBytes = bytes.LongLength,
            });
            return r.Models.First();
        }
        catch
        {
            await TryRemoveScore(path);
            throw;
        }
    }

    public async Task DeletePieceFileAsync(PieceFile f)
    {
        await _db.From<PieceFile>().Filter("id", Operator.Equals, f.Id.ToString()).Delete();
        await TryRemoveScore(f.StoragePath);
    }

    /// <summary>Indirizzo temporaneo (un'ora) per aprire un PDF privato.</summary>
    public Task<byte[]> GetPieceFileBytesAsync(PieceFile f) =>
        _db.Storage.From(ScoresBucket).Download(f.StoragePath, (Supabase.Storage.TransformOptions?)null);

    public Task UpdatePieceFileAsync(PieceFile f) => _db.From<PieceFile>().Update(f);

    public Task<string> GetPieceFileUrlAsync(PieceFile f) =>
        _db.Storage.From(ScoresBucket).CreateSignedUrlAsync(f.StoragePath, 3600);

    public async Task<PiecePart> AddPiecePartAsync(PiecePart p) => (await _db.From<PiecePart>().Insert(p)).Models.First();

    public Task UpdatePiecePartAsync(PiecePart p) => _db.From<PiecePart>().Update(p);

    public Task DeletePiecePartAsync(Guid id) =>
        _db.From<PiecePart>().Filter("id", Operator.Equals, id.ToString()).Delete();

    private async Task TryRemoveScore(string path)
    {
        try { await _db.Storage.From(ScoresBucket).RemoveAsync(new List<string> { path }, CancellationToken.None); }
        catch { /* il file resta nello Storage: non blocca l'utente */ }
    }
}
