using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text;

namespace MediaOnlineExtractor
{
    /// <summary>
    /// Legge gli zip di Takeout. Quello di .NET Framework non va oltre i 4 GB se l'indice riporta anche il numero
    /// del disco, come fa Google: le voci risultano tutte all'inizio 0xFFFFFFFF e nessuna si apre.
    /// </summary>
    sealed class ArchivioZip : IDisposable
    {
        const uint FineIndice = 0x06054b50, FineIndice64 = 0x06064b50, Rinvio64 = 0x07064b50, VoceIndice = 0x02014b50;

        readonly FileStream file;
        public readonly List<VoceZip> Voci = new List<VoceZip>();

        public ArchivioZip(string percorso)
        {
            file = new FileStream(percorso, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 16);
            try { LeggiIndice(new BinaryReader(file)); }
            catch (EndOfStreamException) { file.Dispose(); throw new InvalidDataException(); }
            catch (Exception) { file.Dispose(); throw; }
        }

        public void Dispose() { file.Dispose(); }

        void Vai(ulong dove)
        {
            if (dove > (ulong)file.Length) throw new InvalidDataException();
            file.Position = (long)dove;
        }

        void LeggiIndice(BinaryReader r)
        {
            // la fine dell'indice sta in fondo, prima di un commento di 64 KB al massimo
            int lungo = (int)Math.Min(file.Length, 22 + ushort.MaxValue);
            Vai((ulong)(file.Length - lungo));
            var coda = r.ReadBytes(lungo);
            int i = lungo - 22;
            while (i >= 0 && BitConverter.ToUInt32(coda, i) != FineIndice) i--;
            if (i < 0) throw new InvalidDataException();
            ulong quante = BitConverter.ToUInt16(coda, i + 10), inizio = BitConverter.ToUInt32(coda, i + 16);
            if (i >= 20 && BitConverter.ToUInt32(coda, i - 20) == Rinvio64)
            {
                Vai(BitConverter.ToUInt64(coda, i - 12));
                var fine = r.ReadBytes(56);
                if (fine.Length < 56 || BitConverter.ToUInt32(fine, 0) != FineIndice64) throw new InvalidDataException();
                quante = BitConverter.ToUInt64(fine, 32);
                inizio = BitConverter.ToUInt64(fine, 48);
            }
            Vai(inizio);
            for (ulong n = 0; n < quante; n++) Voci.Add(LeggiVoce(r));
        }

        VoceZip LeggiVoce(BinaryReader r)
        {
            var b = r.ReadBytes(46);
            if (b.Length < 46 || BitConverter.ToUInt32(b, 0) != VoceIndice) throw new InvalidDataException();
            var nome = r.ReadBytes(BitConverter.ToUInt16(b, 28));
            var extra = r.ReadBytes(BitConverter.ToUInt16(b, 30));
            r.ReadBytes(BitConverter.ToUInt16(b, 32)); // commento
            ulong compresso = BitConverter.ToUInt32(b, 20), lungo = BitConverter.ToUInt32(b, 24), inizio = BitConverter.ToUInt32(b, 42);
            for (int i = 0; i + 4 <= extra.Length; i += 4 + BitConverter.ToUInt16(extra, i + 2))
            {
                if (BitConverter.ToUInt16(extra, i) != 1) continue;
                // zip64: in quest'ordine, e solo i valori che non stavano in 32 bit
                int p = i + 4, fine = Math.Min(extra.Length, p + BitConverter.ToUInt16(extra, i + 2));
                Grande(extra, ref p, fine, ref lungo);
                Grande(extra, ref p, fine, ref compresso);
                Grande(extra, ref p, fine, ref inizio);
                break;
            }
            if (lungo > long.MaxValue || compresso > (ulong)file.Length || inizio > (ulong)file.Length) throw new InvalidDataException();
            return new VoceZip(file, Testo(nome), BitConverter.ToUInt16(b, 10), BitConverter.ToUInt32(b, 16), (long)lungo, (long)compresso, (long)inizio);
        }

        static void Grande(byte[] extra, ref int p, int fine, ref ulong valore)
        {
            if (valore != uint.MaxValue) return;
            if (p + 8 > fine) throw new InvalidDataException();
            valore = BitConverter.ToUInt64(extra, p);
            p += 8;
        }

        static string Testo(byte[] b)
        {
            try { return new UTF8Encoding(false, true).GetString(b); }
            catch (ArgumentException) { return Encoding.Default.GetString(b); }
        }
    }

    sealed class VoceZip
    {
        readonly FileStream file;
        readonly ushort metodo;
        readonly long compresso, inizio;
        public readonly string FullName;
        public readonly long Length;
        /// <summary>L'impronta che il contenuto deve avere.</summary>
        public readonly uint Crc;

        public VoceZip(FileStream f, string nome, ushort m, uint crc, long lungo, long lungoCompresso, long dove)
        {
            file = f;
            FullName = nome;
            metodo = m;
            Crc = crc;
            Length = lungo;
            compresso = lungoCompresso;
            inizio = dove;
        }

        /// <summary>Le voci di uno zip si leggono una alla volta: il file è condiviso.</summary>
        public Stream Open()
        {
            file.Position = inizio;
            var b = new BinaryReader(file).ReadBytes(30);
            if (b.Length < 30 || BitConverter.ToUInt32(b, 0) != 0x04034b50 || (metodo != 0 && metodo != 8)) throw new InvalidDataException(Testi.T("il file nello zip è danneggiato"));
            var tratto = new Tratto(file, inizio + 30 + BitConverter.ToUInt16(b, 26) + BitConverter.ToUInt16(b, 28), compresso);
            return metodo == 0 ? (Stream)tratto : new DeflateStream(tratto, CompressionMode.Decompress);
        }

        /// <summary>I byte compressi di una voce.</summary>
        sealed class Tratto : Stream
        {
            readonly FileStream file;
            readonly long fine;
            long posto;

            public Tratto(FileStream f, long inizio, long lungo) { file = f; posto = inizio; fine = inizio + lungo; }

            public override int Read(byte[] b, int da, int quanti)
            {
                file.Position = posto;
                int n = file.Read(b, da, (int)Math.Min(quanti, fine - posto));
                posto += n;
                return n;
            }

            public override bool CanRead { get { return true; } }
            public override bool CanSeek { get { return false; } }
            public override bool CanWrite { get { return false; } }
            public override long Length { get { throw new NotSupportedException(); } }
            public override long Position { get { throw new NotSupportedException(); } set { throw new NotSupportedException(); } }
            public override void Flush() { }
            public override long Seek(long a, SeekOrigin b) { throw new NotSupportedException(); }
            public override void SetLength(long a) { throw new NotSupportedException(); }
            public override void Write(byte[] a, int b, int c) { throw new NotSupportedException(); }
        }
    }
}
