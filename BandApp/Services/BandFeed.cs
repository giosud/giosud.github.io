using BandApp.Models;

namespace BandApp.Services;

/// <summary>Letture condivise da Home, Agenda e Bacheca, con gli orari già convertiti nell'ora locale.</summary>
public class BandFeed
{
    private readonly BandService _bands;
    private readonly BrowserTime _time;

    public BandFeed(BandService bands, BrowserTime time) => (_bands, _time) = (bands, time);

    /// <summary>Eventi della banda con il riepilogo delle risposte e la mia.</summary>
    public async Task<List<AgendaEvent>> AgendaAsync(Band band, Guid myMemberId)
    {
        var list = await _bands.GetEventsAsync(band.Id);
        var members = (await _bands.GetBandEventMembersAsync(band.Id)).ToLookup(x => x.EventId);
        var starts = await _time.ToLocalAsync(list.Select(e => e.StartsAt));
        var ends = await _time.ToLocalAsync(list.Select(e => e.EndsAt));
        return list.Select((e, i) =>
        {
            var m = members[e.Id].ToList();
            return new AgendaEvent(e.Id, e.BandId, band.Name, e.Kind, e.Title, starts[i], ends[i], e.Location,
                m.Count(x => x.Response == EventResponses.Going), m.Count,
                m.FirstOrDefault(x => x.MemberId == myMemberId)?.Response, e.UniformId);
        }).ToList();
    }

    public async Task<List<BoardItem>> BoardAsync(Guid bandId, int limit, int offset = 0) =>
        await LocalizeAsync(await _bands.GetBoardAsync(bandId, limit, offset));

    public async Task<BoardItem?> PostAsync(Guid bandId, Guid postId) =>
        await _bands.GetBoardItemAsync(bandId, postId) is { } p ? (await LocalizeAsync(new() { p }))[0] : null;

    private async Task<List<BoardItem>> LocalizeAsync(List<BoardItem> items)
    {
        var timed = items.Where(p => p.EventStartsAt is not null).ToList();
        var starts = await _time.ToLocalAsync(timed.Select(p => p.EventStartsAt!.Value));
        for (var i = 0; i < timed.Count; i++) timed[i].EventStart = starts[i];
        return items;
    }
}
