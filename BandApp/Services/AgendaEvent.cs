using BandApp.Models;

namespace BandApp.Services;

/// <summary>Evento dell'agenda, con orari locali e il riepilogo delle risposte.</summary>
public record AgendaEvent(Guid Id, Guid BandId, string BandName, string Kind, string Title, DateTime Start, DateTime End,
                          string? Place, int Going, int Total, string? MyResponse, Guid? UniformId = null);
