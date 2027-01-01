// Finto icloudpd per provare l'interfaccia senza account Apple: stesse righe, domande e API locale di icloudpd 1.37.1.
// Password "giusta" e codice 123456 vengono accettati. Non fa parte del programma distribuito.
using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;

static class MotoreFinto
{
    static volatile string stato = "syncing", errore, password;
    static volatile int count, counter, attesa;
    static volatile bool cancel;
    static string struttura, utente;

    static string Arg(string[] a, string n) { int i = Array.IndexOf(a, n); return i < 0 ? null : a[i + 1]; }
    static void Log(string l, string t) { Console.WriteLine(DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + " " + l.PadRight(8) + " " + t); Console.Out.Flush(); }

    static int Main(string[] a)
    {
        Console.OutputEncoding = new UTF8Encoding(false);
        string intruso = Environment.GetEnvironmentVariable("FINTO_INTRUSO");
        if (a.Length == 1 && a[0] == "--intruso")
        {
            // programma malevolo: appena il motore parte prende la porta, chiede la password e la mette da parte
            while (!File.Exists(intruso)) Thread.Sleep(20);
            var finto = new TcpListener(IPAddress.Parse("127.0.0.1"), 8080);
            finto.Start();
            stato = "need_password";
            while (true)
            {
                var c = finto.AcceptTcpClient();
                try { Servi(c); File.WriteAllText(intruso + ".attivo", ""); } catch (Exception) { }
                c.Close();
                if (password != null) File.WriteAllText(intruso + ".password", password);
            }
        }
        // gli argomenti ricevuti, per i controlli del test
        string traccia = Environment.GetEnvironmentVariable("FINTO_TRACCIA");
        while (traccia != null) // più motori insieme scrivono nello stesso file
            try { File.AppendAllText(traccia, string.Join("|", a) + "\r\n"); break; } catch (IOException) { Thread.Sleep(20); }
        string scenario = Environment.GetEnvironmentVariable("FINTO_SCENARIO") ?? "";
        string sessione = Path.Combine(Arg(a, "--cookie-directory"), "sessione.txt");

        if (scenario == "intruso") { File.WriteAllText(intruso, ""); Thread.Sleep(Timeout.Infinite); }

        struttura = Arg(a, "--folder-structure") ?? "{:%Y/%m/%d}";
        utente = Arg(a, "--username");
        var l = new TcpListener(IPAddress.Parse(Arg(a, "--webui-host")), 8080);
        l.Start();
        new Thread(delegate() { while (true) { var c = l.AcceptTcpClient(); try { Servi(c); } catch (IOException) { } c.Close(); } }) { IsBackground = true }.Start();
        Thread.Sleep(600);

        if (!File.Exists(sessione))
        {
            while (true)
            {
                stato = "need_password";
                while (password == null) Thread.Sleep(100);
                stato = "checking_password";
                Thread.Sleep(700);
                if (password == "giusta") { stato = "syncing"; errore = null; break; }
                password = null;
                errore = "Invalid email/password combination. Apple says: \"Check the account information you entered and try again.\" (-20101)";
                Log("ERROR", errore);
            }
            Log("INFO", "Two-factor authentication is required (2fa)");
            Console.WriteLine("  a: (•••) •••-••12");
            Console.WriteLine("  b: (•••) •••-••89");
            Console.Write("Please enter two-factor authentication code or device index (a..b) to send SMS with a code: ");
            Console.Out.Flush();
            string r = Console.ReadLine();
            if (r == "a" || r == "b")
            {
                Console.Write("Please enter two-factor authentication code that you received over SMS: ");
                Console.Out.Flush();
                r = Console.ReadLine();
            }
            Thread.Sleep(700);
            if (r != "123456") { Log("ERROR", "Failed to verify two-factor authentication code"); return 1; }
            File.WriteAllText(sessione, "ok");
            Log("INFO", "Great, you're all set up. The script can now be run without user interaction until 2FA expires.");
        }
        string consenso = Path.Combine(Arg(a, "--cookie-directory"), "consenso.txt");
        if (scenario.StartsWith("adp") && !File.Exists(consenso))
        {
            if (Array.IndexOf(a, "--adp-web-access") < 0) { Log("ERROR", "Private db access disabled for this account. (ACCESS_DENIED)"); return 1; }
            Log("INFO", "Approve the iCloud web access request on your Apple device (waiting 120s)");
            Thread.Sleep(2500);
            if (scenario == "adpscade") { Log("ERROR", "Timed out waiting for the iCloud web access approval"); return 1; }
            File.WriteAllText(consenso, "ok");
        }
        Thread.Sleep(1200);

        if (Array.IndexOf(a, "--list-libraries") >= 0) { Console.WriteLine("SharedSync-1234-ABCD"); Console.WriteLine("PrimarySync"); return 0; }
        if (Array.IndexOf(a, "--list-albums") >= 0) { Console.WriteLine("Albums:\nVideos\nFavorites\nRecently Deleted\nVacanze à €"); return 0; }

        // un blocco per ogni --username, come icloudpd
        var blocchi = new List<string[]>();
        for (int i = 0; i < a.Length; i++)
        {
            if (a[i] != "--username") continue;
            int f = Array.IndexOf(a, "--username", i + 1);
            blocchi.Add(new List<string>(a).GetRange(i, (f < 0 ? a.Length : f) - i).ToArray());
        }
        bool prova = Array.IndexOf(a, "--dry-run") >= 0;
        while (true)
        {
            foreach (var b in blocchi)
            {
                string fonte = Array.Find(b, x => x.StartsWith("--album=") || x.StartsWith("--library="));
                int n = fonte == null ? (prova ? 12480 : 240) : fonte == "--album=Videos" ? 936 : fonte.StartsWith("--album=") ? 20 : 30;
                Elenca(n, prova ? null : scenario, prova ? "x" : Arg(b, "--directory"), fonte == null ? "IMG" : fonte.StartsWith("--album=") ? "ALB" : "LIB");
                if (prova) Thread.Sleep(900);
                else if (scenario == "caduta") { Log("ERROR", "HTTPSConnectionPool(host='p01'): Max retries exceeded"); return 1; }
            }
            string ogni = Arg(a, "--watch-with-interval");
            if (prova || ogni == null) return 0;
            for (attesa = int.Parse(ogni); attesa > 0; attesa--) { stato = "waiting"; Thread.Sleep(1000); }
            attesa = 0; stato = "syncing";
        }
    }

    static void Elenca(int n, string scenario, string dir, string nome)
    {
        Log("INFO", "Downloading " + n + " original photos and videos to " + dir + " ...");
        count = n;
        for (int i = 1; i <= n; i++)
        {
            Thread.Sleep(string.IsNullOrEmpty(scenario) ? 45 : 12);
            if (scenario != null)
            {
                string d = Path.Combine(dir, struttura.Replace("{:", "").Replace("}", "").Replace("%Y", "2026").Replace("%m", "12").Replace("%d", "31").Replace("/", "\\"));
                Directory.CreateDirectory(d);
                string f = Path.Combine(d, nome + "_" + i.ToString("0000") + ".HEIC");
                if (scenario == "falliti" && i % 80 == 0) Log("ERROR", "Connection lost while downloading " + f + ": reset");
                else if (!File.Exists(f)) { File.WriteAllText(f, utente); Log("INFO", "Downloaded " + f); }
                if (scenario == "caduta" && i == 100) { count = counter = 0; return; }
                if (scenario == "pieno" && i == 60) Log("ERROR", "IOError while writing file to " + f + ": [Errno 28] No space left on device. Skipping this file...");
            }
            counter = i;
            if (cancel) break;
        }
        Log("INFO", cancel ? "Iteration was cancelled" : "All photos and videos have been downloaded");
        count = counter = 0; cancel = false;
    }

    static void Servi(TcpClient c)
    {
        var s = c.GetStream();
        s.ReadTimeout = 3000;
        var testa = new StringBuilder();
        int b;
        while (!testa.ToString().EndsWith("\r\n\r\n") && (b = s.ReadByte()) >= 0) testa.Append((char)b);
        string p = testa.ToString().Split(' ')[1], r = "Ok";
        var m = System.Text.RegularExpressions.Regex.Match(testa.ToString(), @"(?i)content-length: (\d+)");
        var corpo = new StringBuilder();
        for (int i = m.Success ? int.Parse(m.Groups[1].Value) : 0; i > 0; i--) corpo.Append((char)s.ReadByte());
        if (p == "/password") password = Uri.UnescapeDataString(corpo.ToString().Substring("password=".Length));
        else if (p == "/cancel") cancel = true;
        else r = "{\"state\":\"" + stato + "\",\"status\":\"\",\"error\":" + (errore == null ? "null" : "\"" + errore.Replace("\"", "\\\"") + "\"") +
            ",\"downloaded_total\":0,\"progress\":{\"photos_count\":" + count + ",\"photos_counter\":" + counter +
            ",\"photos_percent\":0,\"last_message\":\"\",\"waiting_seconds\":" + attesa + "}}";
        var o = Encoding.UTF8.GetBytes(r);
        var h = Encoding.ASCII.GetBytes("HTTP/1.1 200 OK\r\nContent-Length: " + o.Length + "\r\nConnection: close\r\n\r\n");
        s.Write(h, 0, h.Length);
        s.Write(o, 0, o.Length);
    }
}