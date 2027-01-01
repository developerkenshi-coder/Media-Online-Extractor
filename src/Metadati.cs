using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;

namespace MediaOnlineExtractor
{
    /// <summary>
    /// Data, posizione e descrizione dentro foto e video. Scrive solo nei JPEG e solo i dati che mancano:
    /// l'immagine non viene ricompressa e i dati già presenti, compresi quelli del produttore, non si spostano.
    /// </summary>
    public static class Metadati
    {
        const ushort TagDescrizione = 0x010E, TagExif = 0x8769, TagGps = 0x8825, TagScatto = 0x9003, TagDigitale = 0x9004, TagLatitudine = 2;
        static readonly byte[] Firma = { (byte)'E', (byte)'x', (byte)'i', (byte)'f', 0, 0 };

        public static bool Jpeg(string file)
        {
            string t = Path.GetExtension(file).ToLowerInvariant();
            return t == ".jpg" || t == ".jpeg" || t == ".jpe";
        }

        // ------------------------------------------------------------ lettura della data

        /// <summary>Data dello scatto scritta nel file, in UTC; null se non c'è.</summary>
        public static DateTime? Data(string file, string tipo)
        {
            try
            {
                using (var f = File.OpenRead(file))
                {
                    if (".mp4.mov.m4v.3gp.3g2.mp.".Contains(tipo.ToLowerInvariant() + ".")) return DataVideo(f);
                    var b = new byte[(int)Math.Min(f.Length, 1 << 20)];
                    Leggi(f, b, b.Length);
                    // JPEG, HEIC e AVIF contengono "Exif" e poi un blocco TIFF; i RAW più comuni sono TIFF dal primo byte
                    int inizio = Tiff.Valido(b, 0) ? 0 : Cerca(b);
                    return inizio < 0 ? null : new Tiff(b.Skip(inizio).ToArray()).Scatto();
                }
            }
            catch (Exception) { return null; } // file rovinato o formato non previsto: resta senza data
        }

        static int Cerca(byte[] b)
        {
            for (int i = 0; i + Firma.Length + 8 < b.Length; i++)
                if (b[i] == 'E' && b[i + 1] == 'x' && b[i + 2] == 'i' && b[i + 3] == 'f' && b[i + 4] == 0 && b[i + 5] == 0 && Tiff.Valido(b, i + 6)) return i + 6;
            return -1;
        }

        /// <summary>Scorre i blocchi del file fino a moov/mvhd, che contiene i secondi dal 1904.</summary>
        static DateTime? DataVideo(FileStream f)
        {
            long fine = f.Length;
            var t = new byte[16];
            while (f.Position + 8 <= fine)
            {
                long inizio = f.Position;
                Leggi(f, t, 8);
                long lungo = Grande(t, 0, 4);
                string nome = Encoding.ASCII.GetString(t, 4, 4);
                if (lungo == 1) { Leggi(f, t, 8); lungo = Grande(t, 0, 8); }
                else if (lungo == 0) lungo = fine - inizio;
                if (lungo < 8) return null;
                if (nome == "moov") { fine = Math.Min(fine, inizio + lungo); continue; } // entra nel blocco
                if (nome == "mvhd")
                {
                    Leggi(f, t, 12);
                    long secondi = t[0] == 1 ? Grande(t, 4, 8) : Grande(t, 4, 4);
                    var d = new DateTime(1904, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddSeconds(secondi);
                    return d.Year < 1971 ? (DateTime?)null : d; // zero o data di fabbrica
                }
                f.Position = inizio + lungo;
            }
            return null;
        }

        static long Grande(byte[] b, int i, int n) { long v = 0; for (int k = 0; k < n; k++) v = v << 8 | b[i + k]; return v; }

        static void Leggi(Stream s, byte[] b, int quanti)
        {
            int n, fatti = 0;
            while (fatti < quanti && (n = s.Read(b, fatti, quanti - fatti)) > 0) fatti += n;
            if (fatti < quanti) throw new EndOfStreamException();
        }

        // ------------------------------------------------------------ JPEG

        /// <summary>Posizione del primo byte dell'immagine vera (marcatore SOS), dopo tutti i metadati; -1 se non è un JPEG.</summary>
        public static long InizioImmagine(Stream f)
        {
            int inizio, lungo;
            return Scorri(f, out inizio, out lungo);
        }

        static long Scorri(Stream f, out int exif, out int lungoExif)
        {
            exif = lungoExif = -1;
            f.Position = 0;
            if (f.ReadByte() != 0xFF || f.ReadByte() != 0xD8) return -1;
            var t = new byte[6];
            while (true)
            {
                long inizio = f.Position;
                if (f.ReadByte() != 0xFF) return -1;
                int m = f.ReadByte();
                while (m == 0xFF) { inizio++; m = f.ReadByte(); } // riempimento ammesso dal formato
                if (m == 0xDA) return inizio;
                int a = f.ReadByte(), b = f.ReadByte();
                if (m < 0 || b < 0) return -1;
                int lungo = a << 8 | b;
                if (lungo < 2) return -1;
                if (m == 0xE1 && exif < 0 && lungo >= 8 && f.Read(t, 0, 6) == 6 && t.SequenceEqual(Firma)) { exif = (int)inizio; lungoExif = lungo + 2; }
                f.Position = inizio + 2 + lungo;
            }
        }

        /// <summary>Aggiunge al JPEG i dati che mancano. Se il file è anomalo lo lascia com'è.</summary>
        public static void Completa(string file, DateTime? scatto, double? latitudine, double? longitudine, double? altitudine, string descrizione)
        {
            string nuovo = file + "2";
            try
            {
                using (var da = File.OpenRead(file))
                {
                    int inizio, lungo;
                    if (Scorri(da, out inizio, out lungo) < 0) return;
                    byte[] vecchio = null;
                    if (inizio >= 0)
                    {
                        vecchio = new byte[lungo - 10];
                        da.Position = inizio + 10;
                        Leggi(da, vecchio, vecchio.Length);
                        if (!Tiff.Valido(vecchio, 0)) return;
                    }
                    byte[] tiff = new Tiff(vecchio ?? new byte[] { (byte)'I', (byte)'I', 42, 0, 8, 0, 0, 0, 0, 0, 0, 0, 0, 0 })
                        .Completa(scatto, latitudine, longitudine, altitudine, descrizione);
                    if (tiff == null || tiff.Length + 8 > 65535) return; // niente da aggiungere, o non ci sta in un segmento
                    using (var a = File.Create(nuovo))
                    {
                        long taglio = inizio < 0 ? 2 : inizio;
                        Copia(da, a, 0, taglio);
                        int l = tiff.Length + 8;
                        a.Write(new byte[] { 0xFF, 0xE1, (byte)(l >> 8), (byte)l }, 0, 4);
                        a.Write(Firma, 0, 6);
                        a.Write(tiff, 0, tiff.Length);
                        Copia(da, a, inizio < 0 ? 2 : inizio + lungo, da.Length);
                    }
                }
                File.Delete(file);
                File.Move(nuovo, file);
            }
            catch (InvalidDataException) { } // EXIF rovinato: la foto resta quella originale
            catch (EndOfStreamException) { }
            catch (OverflowException) { }
            finally { File.Delete(nuovo); }
        }

        static void Copia(Stream da, Stream a, long inizio, long fine)
        {
            da.Position = inizio;
            var b = new byte[1 << 16];
            while (inizio < fine)
            {
                int n = da.Read(b, 0, (int)Math.Min(b.Length, fine - inizio));
                if (n <= 0) throw new EndOfStreamException();
                a.Write(b, 0, n);
                inizio += n;
            }
        }

        // ------------------------------------------------------------ blocco TIFF dell'EXIF

        /// <summary>
        /// Le tabelle nuove si aggiungono in fondo e cambia solo il puntatore iniziale:
        /// tutte le posizioni già scritte nel blocco restano valide.
        /// </summary>
        sealed class Tiff
        {
            sealed class Voce { public ushort Tag, Tipo; public uint Quanti; public byte[] Valore; }

            readonly List<byte> b;
            readonly bool intel;

            public static bool Valido(byte[] b, int i)
            {
                return i + 8 <= b.Length && ((b[i] == 'I' && b[i + 1] == 'I' && b[i + 2] == 42 && b[i + 3] == 0) || (b[i] == 'M' && b[i + 1] == 'M' && b[i + 2] == 0 && b[i + 3] == 42));
            }

            public Tiff(byte[] dati) { b = new List<byte>(dati); intel = dati[0] == 'I'; }

            uint Numero(int i, int n)
            {
                if (i < 0 || i + n > b.Count) throw new InvalidDataException("EXIF");
                uint v = 0;
                for (int k = 0; k < n; k++) v = v << 8 | b[intel ? i + n - 1 - k : i + k];
                return v;
            }

            byte[] Byte(uint v, int n)
            {
                var r = new byte[n];
                for (int k = 0; k < n; k++) r[intel ? k : n - 1 - k] = (byte)(v >> 8 * k);
                return r;
            }

            List<Voce> Tabella(uint dove, out uint seguente)
            {
                int i = checked((int)dove), n = (int)Numero(i, 2);
                var voci = new List<Voce>();
                for (int k = 0; k < n; k++)
                {
                    int p = i + 2 + 12 * k;
                    Numero(p + 8, 4); // controlla che la voce sia dentro il blocco
                    voci.Add(new Voce { Tag = (ushort)Numero(p, 2), Tipo = (ushort)Numero(p + 2, 2), Quanti = Numero(p + 4, 4), Valore = b.GetRange(p + 8, 4).ToArray() });
                }
                seguente = i + 2 + 12 * n + 4 <= b.Count ? Numero(i + 2 + 12 * n, 4) : 0;
                return voci;
            }

            uint Puntatore(Voce v) { return intel ? BitConverter.ToUInt32(v.Valore, 0) : (uint)Grande(v.Valore, 0, 4); }

            List<Voce> Sotto(List<Voce> radice, ushort tag)
            {
                uint _;
                var v = radice.FirstOrDefault(x => x.Tag == tag);
                return v == null ? new List<Voce>() : Tabella(Puntatore(v), out _);
            }

            public DateTime? Scatto()
            {
                uint _;
                var v = Sotto(Tabella(Numero(4, 4), out _), TagExif).FirstOrDefault(x => x.Tag == TagScatto);
                if (v == null || v.Quanti < 19) return null;
                int i = (int)Puntatore(v);
                if (i + 19 > b.Count) return null;
                DateTime d;
                // l'EXIF non ha il fuso: è l'ora del posto, come quella di questo computer
                return DateTime.TryParseExact(Encoding.ASCII.GetString(b.GetRange(i, 19).ToArray()), "yyyy:MM:dd HH:mm:ss", CultureInfo.InvariantCulture, DateTimeStyles.AssumeLocal | DateTimeStyles.AdjustToUniversal, out d) && d.Year > 1800 ? d : (DateTime?)null;
            }

            Voce Nuova(ushort tag, ushort tipo, uint quanti, byte[] dati)
            {
                var v = new Voce { Tag = tag, Tipo = tipo, Quanti = quanti, Valore = new byte[4] };
                if (dati.Length <= 4) dati.CopyTo(v.Valore, 0); else v.Valore = Byte(Aggiungi(dati), 4);
                return v;
            }

            uint Aggiungi(byte[] dati)
            {
                if (b.Count % 2 != 0) b.Add(0);
                uint dove = (uint)b.Count;
                b.AddRange(dati);
                return dove;
            }

            uint Scrivi(List<Voce> voci, uint seguente)
            {
                var t = new List<byte>(Byte((uint)voci.Count, 2));
                foreach (var v in voci.OrderBy(x => x.Tag))
                {
                    t.AddRange(Byte(v.Tag, 2)); t.AddRange(Byte(v.Tipo, 2)); t.AddRange(Byte(v.Quanti, 4)); t.AddRange(v.Valore);
                }
                t.AddRange(Byte(seguente, 4));
                return Aggiungi(t.ToArray());
            }

            Voce Testo(ushort tag, string s)
            {
                var d = Encoding.UTF8.GetBytes(s + "\0");
                return Nuova(tag, 2, (uint)d.Length, d);
            }

            Voce Frazioni(ushort tag, params double[] valori)
            {
                return Nuova(tag, 5, (uint)valori.Length, valori.SelectMany(v => Byte((uint)Math.Round(v * 10000), 4).Concat(Byte(10000, 4))).ToArray());
            }

            static double[] Gradi(double v)
            {
                v = Math.Abs(v);
                double g = Math.Floor(v), m = Math.Floor((v - g) * 60);
                return new[] { g, m, (v - g - m / 60) * 3600 };
            }

            void Cambia(List<Voce> radice, ushort tag, List<Voce> sotto)
            {
                radice.RemoveAll(v => v.Tag == tag);
                radice.Add(new Voce { Tag = tag, Tipo = 4, Quanti = 1, Valore = Byte(Scrivi(sotto, 0), 4) });
            }

            /// <summary>Null se non manca nulla.</summary>
            public byte[] Completa(DateTime? scatto, double? lat, double? lon, double? alt, string descrizione)
            {
                uint seguente;
                var radice = Tabella(Numero(4, 4), out seguente);
                var exif = Sotto(radice, TagExif);
                var gps = Sotto(radice, TagGps);
                bool cambiato = false;
                if (scatto != null && !exif.Any(v => v.Tag == TagScatto))
                {
                    string d = scatto.Value.ToLocalTime().ToString("yyyy:MM:dd HH:mm:ss", CultureInfo.InvariantCulture);
                    exif.RemoveAll(v => v.Tag == TagDigitale);
                    exif.Add(Testo(TagScatto, d));
                    exif.Add(Testo(TagDigitale, d));
                    Cambia(radice, TagExif, exif);
                    cambiato = true;
                }
                if (lat != null && lon != null && !gps.Any(v => v.Tag == TagLatitudine))
                {
                    gps.RemoveAll(v => v.Tag <= 6);
                    gps.Add(Nuova(0, 1, 4, new byte[] { 2, 3, 0, 0 }));
                    gps.Add(Testo(1, lat < 0 ? "S" : "N"));
                    gps.Add(Frazioni(2, Gradi(lat.Value)));
                    gps.Add(Testo(3, lon < 0 ? "W" : "E"));
                    gps.Add(Frazioni(4, Gradi(lon.Value)));
                    if (alt != null && alt != 0)
                    {
                        gps.Add(Nuova(5, 1, 1, new[] { (byte)(alt < 0 ? 1 : 0) }));
                        gps.Add(Frazioni(6, Math.Abs(alt.Value)));
                    }
                    Cambia(radice, TagGps, gps);
                    cambiato = true;
                }
                if (!string.IsNullOrWhiteSpace(descrizione) && !radice.Any(v => v.Tag == TagDescrizione))
                {
                    radice.Add(Testo(TagDescrizione, descrizione.Trim()));
                    cambiato = true;
                }
                if (!cambiato) return null;
                var dove = Byte(Scrivi(radice, seguente), 4);
                for (int k = 0; k < 4; k++) b[4 + k] = dove[k];
                return b.ToArray();
            }
        }
    }
}
