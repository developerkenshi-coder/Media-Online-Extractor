using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using System.Windows.Threading;

namespace MediaOnlineExtractor
{
    /// <summary>La nuvola che si riempie e le foto che cadono nella cartella.</summary>
    sealed class Scena
    {
        readonly TranslateTransform dondolio, livello, ondaA, ondaB;
        readonly ScaleTransform polso;
        readonly TextBlock percento;
        readonly Canvas cadute;
        readonly UIElement fatto;
        readonly DispatcherTimer timer = new DispatcherTimer();
        readonly Random caso = new Random();
        readonly bool animazioni = SystemParameters.ClientAreaAnimation;
        bool dondola;
        int variante;

        public Scena(Window w)
        {
            dondolio = (TranslateTransform)w.FindName("CloudBob");
            livello = (TranslateTransform)w.FindName("Level");
            ondaA = (TranslateTransform)w.FindName("WaveA");
            ondaB = (TranslateTransform)w.FindName("WaveB");
            polso = (ScaleTransform)w.FindName("FolderPulse");
            percento = (TextBlock)w.FindName("Percent");
            cadute = (Canvas)w.FindName("Falling");
            fatto = (UIElement)w.FindName("DoneBadge");
            timer.Interval = TimeSpan.FromMilliseconds(650);
            timer.Tick += delegate { Lascia(); };
            if (!animazioni) return;
            Ciclo(ondaA, 0, -260, 3.2);
            Ciclo(ondaB, -260, 0, 4.6);
        }

        static void Ciclo(TranslateTransform t, double da, double a, double secondi)
        {
            var d = new DoubleAnimation(da, a, TimeSpan.FromSeconds(secondi));
            d.RepeatBehavior = RepeatBehavior.Forever;
            t.BeginAnimation(TranslateTransform.XProperty, d);
        }

        void Dondola(bool si)
        {
            if (!animazioni || si == dondola) return;
            dondola = si;
            var d = si ? new DoubleAnimation(0, -10, TimeSpan.FromSeconds(1.1))
                       : new DoubleAnimation(0, TimeSpan.FromSeconds(0.4));
            if (si) { d.AutoReverse = true; d.RepeatBehavior = RepeatBehavior.Forever; }
            d.EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut };
            dondolio.BeginAnimation(TranslateTransform.YProperty, d);
        }

        /// <summary>Disegna lo stato dell'account; con "subito" il livello salta (cambio di account).</summary>
        public void Mostra(Account a, bool subito)
        {
            bool download = a.Passo == Passo.Download;
            bool finito = download && a.Percento == 100;
            int p = download ? a.Percento : 0;
            percento.Visibility = download ? Visibility.Visible : Visibility.Hidden;
            percento.Text = p + "%";
            double y = 186 - 200 * p / 100.0;
            if (subito || y != ultimoLivello)
                livello.BeginAnimation(TranslateTransform.YProperty,
                    new DoubleAnimation(y, TimeSpan.FromSeconds(animazioni && !subito ? 0.7 : 0)) { EasingFunction = new QuadraticEase() });
            ultimoLivello = y;
            Dondola(a.AttesaAccesso != null || (a.Passo == Passo.Riepilogo && a.Totale < 0));
            if (download && a.Esito == Esito.Attivo && !a.Completato && a.Contati > 0 && animazioni) timer.Start(); else timer.Stop();
            if (subito) cadute.Children.Clear();
            if (finito && fatto.Visibility != Visibility.Visible && !subito) Polso(1.10);
            fatto.Visibility = finito ? Visibility.Visible : Visibility.Hidden;
        }
        double ultimoLivello = double.NaN;
        void Polso(double quanto)
        {
            if (!animazioni) return;
            var d = new DoubleAnimation(1, quanto, TimeSpan.FromMilliseconds(130)) { AutoReverse = true };
            polso.BeginAnimation(ScaleTransform.ScaleYProperty, d);
        }

        void Lascia()
        {
            var foto = Foto(variante++ % 3);
            double x = 155 + caso.Next(-28, 29);
            var tt = new TranslateTransform(x, 196);
            var rt = new RotateTransform(caso.Next(-25, 26), 20, 22);
            var g = new TransformGroup();
            g.Children.Add(rt);
            g.Children.Add(tt);
            foto.RenderTransform = g;
            cadute.Children.Add(foto);

            var durata = TimeSpan.FromSeconds(1.7);
            var giu = new DoubleAnimation(196, 440, durata) { EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseIn } };
            giu.Completed += delegate { cadute.Children.Remove(foto); Polso(1.04); };
            tt.BeginAnimation(TranslateTransform.YProperty, giu);
            tt.BeginAnimation(TranslateTransform.XProperty, new DoubleAnimation(x, 155, durata));
            rt.BeginAnimation(RotateTransform.AngleProperty, new DoubleAnimation(caso.Next(-8, 9), durata));
        }

        static Canvas Foto(int v)
        {
            string[] cielo = { "#9AD0FF", "#FFC9A3", "#C9C4F5" };
            string[] monte = { "#3E9B6E", "#C2553F", "#4D4A9C" };
            var c = new Canvas { Width = 40, Height = 44 };
            c.Children.Add(new Rectangle { Width = 40, Height = 44, RadiusX = 3, RadiusY = 3, Fill = Brushes.White, Stroke = Pennello("#C5CBD3"), StrokeThickness = 1 });
            c.Children.Add(new Path { Fill = Pennello(cielo[v]), Data = Geometry.Parse("M4,4 H36 V33 H4 Z") });
            c.Children.Add(new Path { Fill = Pennello("#FFF3C4"), Data = Geometry.Parse("M24,12 A4,4 0 1 0 32,12 A4,4 0 1 0 24,12 Z") });
            c.Children.Add(new Path { Fill = Pennello(monte[v]), Data = Geometry.Parse("M4,33 V26 L14,15 L23,26 L28,21 L36,29 V33 Z") });
            return c;
        }

        static Brush Pennello(string s) { return (Brush)new BrushConverter().ConvertFromString(s); }
    }
}
