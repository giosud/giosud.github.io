# Riconoscimento delle parti: ottimizzazione (20/12)

Prove fatte sui 6 PDF di Giorgio, con lo stesso motore OCR (Tesseract) e le stesse fasce di pagina dell'app.
"Chiamate OCR" = letture di una fascia di pagina: sul telefono ognuna costa alcuni secondi.

| PDF | Pagine | Chiamate OCR prima | Chiamate OCR ora | Cosa cambia nel risultato |
|---|---|---|---|---|
| Indiana Jones | 142 | 226 | 0 | Prima nessuna parte (simboli musicali scambiati per testo illeggibile, tutto all OCR); ora tutte le parti dal testo del PDF, partitura 1-28 al Direttore, numeri di pagina "2 Flute" non aprono più parti nuove |
| Superman | 116 | 190 | 140 | "Ist"/"1st & 2nd" letti bene (Corni 1-2, Sax 1, Tromboni), partitura 1-32 al Direttore |
| Memory | 113 | 81 | 41 | "1st & 2nd Horns" a entrambi i corni, "Clarinet in E~" al clarinetto piccolo, "Bass in Eb" al basso tuba, partitura 2-21 |
| Braveheart | 81 | 64 | 56 | La partitura (pag. 2-33) non viene più spezzata in "Corno" e "Oboe" dai nomi dei righi; pagine di traverso raddrizzate |
| Schindler's List | 45 | 93 | 75 | "FLUTE2", "FHORN 1&2", "FHORN 3&4" riconosciuti; partitura 36-45 al Direttore |
| Hallelujah | 40 | 60 | 47 | Partitura 1-12 al Direttore (prima pag. 3-12 finivano all'Oboe) |

## Modifiche
- Testo del PDF: i simboli dei font musicali (area privata Unicode) non contano più come testo.
- Rotazione: le pagine col testo del PDF di traverso ora vengono raddrizzate anche nell'editor (prima solo quelle lette con l'OCR); la rotazione si conferma con i righi del pentagramma.
- Righi del pentagramma: da un'immagine piccola si capisce se la pagina è dritta/capovolta o di lato, così si provano 2 rotazioni invece di 4.
- Numero di pagina accanto al nome ("2 Clarinetto basso", "Flute 3") non apre una parte nuova.
- Frontespizio: con il testo del PDF il titolo grande (prima pagina) si distingue dall'intestazione piccola delle pagine seguenti.
- Nomi dei righi della partitura scartati se lo strumento ha già la sua parte che inizia da un frontespizio; la partitura si estende fino alla prima parte.
- Nomi: "1st & 2nd", "Ist", "FLUTE2", "FHORN", bemolle letto come "~" o ">", "Bass Clarinet in Bb", "Sn. Dr.", "Bs. Dr.", "Bass".
- Telefono: si disegna solo la fascia che serve (non la pagina intera), le immagini si liberano subito, chi aspetta l'OCR non tiene immagini in memoria, 1-2 lettori OCR sul telefono (fino a 4 sul computer), lettori chiusi a fine riconoscimento, cache di pdf.js svuotata tra un gruppo di pagine e l'altro.

## Da provare sul telefono
1. Riconoscere Braveheart e Indiana Jones: controllare parti e rotazione delle pagine.
2. Guardare se il telefono resta reattivo durante il riconoscimento di Superman (116 pagine).

Limiti noti: "UTE 1" (Schindler pag. 7) è tagliato nella scansione; Arpa, Pianoforte, Cornette ecc. restano "non riconosciute" se la banda non ha quello strumento.

## Aggiornamento (22-24/12)
Stato attuale, versione 2026.12.25.1. La tabella qui sopra resta quella del 20/12.
- Componenti (pdf.js, Tesseract, lingue) ospitati sul sito dell'app in `wwwroot/ocr-lib`: si scaricano solo quando servono, circa 9 MB in tutto; se mancano si usa il CDN jsDelivr. Tolto l'avviso dei "15 MB".
- Lingue: italiano e inglese insieme, in versione "fast" (più leggera e veloce).
- Partitura: riconosciuta anche con "Full score" nascosto; le pagine dopo la copertina "Full score" restano al Direttore; l'elenco dei righi non la interrompe; "Dir" letto male.
- Percussioni: riconosciuto il frontespizio che ne elenca più di una; "PERCUSSION II" letto "11".
- Nomi: numero prima della tonalità ("1st Bb Trumpet"), "IstFLUTE", tuba con nome alternativo, "Contrabass", intestazioni rovinate.
- Rotazione: una lettura OCR rovinata non capovolge più la pagina.
- "no vib." (senza vibrato) non è più scambiato per il vibrafono.
- Test automatici: 71, tutti superati il 25/12.
