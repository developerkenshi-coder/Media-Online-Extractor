using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using Microsoft.Win32;

namespace MediaOnlineExtractor
{
    /// <summary>Colori della finestra. Quelli chiari stanno in Finestra.xaml, così il file resta leggibile da solo.</summary>
    static class Tema
    {
        static readonly Dictionary<string, string> Scuri = new Dictionary<string, string> {
            { "Paper", "#1B2027" }, { "Field", "#232A32" }, { "FieldOff", "#1F252C" }, { "Ink", "#E8ECEF" }, { "Soft", "#A9B4BE" },
            { "Line", "#4A5662" }, { "Accent", "#0F7F76" }, { "AccentHover", "#12928A" }, { "AccentPress", "#0C6A63" }, { "AccentOff", "#3D5956" },
            { "LinkInk", "#63C9BF" }, { "Hover", "#27303A" }, { "Press", "#333F4A" }, { "Sel", "#223837" }, { "SelLine", "#35706A" },
            { "Track", "#37424D" }, { "SceneTop", "#2B343D" }, { "SceneBottom", "#1F262D" }, { "Cloud", "#46535F" }, { "WaveBack", "#2B6F69" },
            { "WaveFront", "#1F857C" }, { "Danger", "#FF9188" }, { "Attention", "#FFA050" } };
        static Dictionary<string, Color> chiari;

        static bool WindowsScuro()
        {
            return 0.Equals(Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1));
        }

        public static void Applica(Window w, string scelta)
        {
            if (chiari == null)
            {
                chiari = new Dictionary<string, Color>();
                foreach (var n in Scuri.Keys) chiari.Add(n, ((SolidColorBrush)w.Resources[n]).Color);
            }
            // con il contrasto elevato di Windows resta il tema chiaro, che ha i contrasti più alti
            bool scuro = scelta == "scuro" || (scelta != "chiaro" && !SystemParameters.HighContrast && WindowsScuro());
            foreach (var n in Scuri.Keys) w.Resources[n] = new SolidColorBrush(scuro ? (Color)ColorConverter.ConvertFromString(Scuri[n]) : chiari[n]);
            int si = scuro ? 1 : 0;
            DwmSetWindowAttribute(new WindowInteropHelper(w).EnsureHandle(), 20, ref si, 4); // barra del titolo; ignorato da Windows che non la prevede
        }

        [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int attributo, ref int valore, int lungo);
    }
}
