using System;
using System.Collections.Generic;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;

namespace Atlas
{
    /// The frosted-glass look: soft wallpaper blobs behind milky, see-through panels.
    static class Theme
    {
        public static readonly string[] Wallpapers = { "wick", "flame", "live", "aurora", "dusk", "ember", "ocean", "forest", "sunset", "rose", "mint", "midnight", "black" };
        public static readonly Dictionary<string, string> Accents = new Dictionary<string, string>
        {
            ["blue"] = "#2F6BFF", ["purple"] = "#8B6CF6", ["green"] = "#23A64A", ["orange"] = "#F08C00", ["pink"] = "#F0365A", ["white"] = "#1D1F23"
        };

        // Each blob: x, y, radius x, radius y (fractions of the window), color. Same sets as every other Atlas.
        static readonly Dictionary<string, (string bg, (double x, double y, double rx, double ry, string c)[] blobs)> Sets =
            new Dictionary<string, (string, (double, double, double, double, string)[])>
        {
            ["wick"] = ("#0A0807", new[] { (.50, .10, .55, .40, "#6A3510"), (.88, .65, .40, .32, "#3A1D0C"), (.15, .95, .50, .35, "#2A160B") }),
            ["aurora"] = ("#DFE7EE", new[] { (.78, .08, .34, .26, "#FFFBE8"), (.10, .22, .42, .32, "#A7CBE8"), (.92, .55, .36, .30, "#86B38A"), (.08, .75, .40, .30, "#6F9F78"), (.60, 1.0, .50, .30, "#C9B49A") }),
            ["dusk"] = ("#D9D2EA", new[] { (.78, .14, .38, .28, "#FFD6A5"), (.18, .30, .45, .35, "#B8A9E0"), (.85, .70, .40, .32, "#E6A8C8"), (.25, 1.0, .55, .35, "#7D6BB3") }),
            ["ember"] = ("#EFD9C3", new[] { (.80, .12, .40, .30, "#FFF1C9"), (.15, .35, .45, .35, "#F2B880"), (.88, .72, .40, .32, "#E08E6D"), (.30, 1.0, .55, .35, "#B5714F") }),
            ["ocean"] = ("#CFE2F1", new[] { (.75, .10, .40, .30, "#FFFFFF"), (.15, .25, .45, .35, "#8FC3EA"), (.90, .65, .40, .32, "#5F9FD6"), (.30, 1.0, .55, .35, "#3F7FB8") }),
            ["forest"] = ("#D7E6D3", new[] { (.78, .10, .40, .30, "#FFFBE6"), (.12, .40, .42, .34, "#7FB07A"), (.90, .62, .38, .30, "#5E9A6B"), (.35, 1.0, .55, .38, "#3F7A4F") }),
            ["sunset"] = ("#F6D7C3", new[] { (.80, .10, .40, .30, "#FFE9A8"), (.15, .30, .45, .35, "#F59E8B"), (.90, .65, .40, .32, "#E2779A"), (.30, 1.0, .55, .35, "#8E6BBF") }),
            ["rose"] = ("#F3DCE3", new[] { (.80, .10, .40, .30, "#FFF4F6"), (.15, .30, .45, .35, "#F2B5C6"), (.90, .65, .40, .32, "#D98BA5"), (.30, 1.0, .55, .35, "#B76E8C") }),
            ["mint"] = ("#D9EFE8", new[] { (.80, .10, .40, .30, "#F7FFF9"), (.15, .30, .45, .35, "#9ED9C3"), (.90, .65, .40, .32, "#6CC2A8"), (.30, 1.0, .55, .35, "#3E9C86") }),
            ["midnight"] = ("#12172B", new[] { (.20, .15, .40, .30, "#3B4A8C"), (.85, .60, .35, .28, "#5B3F8C"), (.30, .95, .50, .35, "#1F5C7A") }),
            ["black"] = ("#1F2227", new[] { (.20, .15, .40, .30, "#6B7280"), (.85, .60, .35, .28, "#4B5563"), (.30, .95, .50, .35, "#374151") })
        };

        public static bool IsDark(string wp) => wp == "wick" || wp == "flame" || wp == "black" || wp == "midnight" || wp == "photo";

        public static Color C(string hex) => (Color)ColorConverter.ConvertFromString(hex);
        public static SolidColorBrush B(string hex) { var b = new SolidColorBrush(C(hex)); b.Freeze(); return b; }

        /// Paints a wallpaper into a grid (bottom layer of the window). Drawn once and cached as a bitmap by WPF.
        public static void Paint(Grid host, string wp)
        {
            host.Children.Clear();
            if (wp == "photo" && File.Exists(Store.PhotoPath))
            {
                try
                {
                    var img = new BitmapImage();
                    img.BeginInit();
                    img.CacheOption = BitmapCacheOption.OnLoad;
                    img.DecodePixelWidth = 1920;
                    img.UriSource = new Uri(Store.PhotoPath);
                    img.EndInit(); img.Freeze();
                    host.Background = new ImageBrush(img) { Stretch = Stretch.UniformToFill };
                    host.Children.Add(new Rectangle { Fill = B("#2E000000") });
                    return;
                }
                catch { wp = "aurora"; }
            }
            if (wp == "live") { PaintLive(host); return; }
            if (wp == "flame") { PaintFlame(host); return; }
            if (!Sets.TryGetValue(wp, out var set)) set = Sets["aurora"];
            host.Background = B(set.bg);
            foreach (var (x, y, rx, ry, c) in set.blobs) host.Children.Add(new Rectangle { Fill = Blob(x, y, rx, ry, c) });
            host.CacheMode = new BitmapCache();
        }

        /// The animated wallpaper: aurora colors that slowly drift around (a few frames a second, so it costs almost nothing).
        static void PaintLive(Grid host)
        {
            host.CacheMode = null;
            host.Background = B("#DCE4F0");
            var blobs = new[] { (.78, .08, .38, .30, "#FFF4D6"), (.10, .22, .44, .34, "#A7C4F0"), (.92, .55, .38, .32, "#B49BE8"), (.08, .75, .42, .32, "#7FC8B4"), (.60, 1.0, .52, .32, "#F2A9C4") };
            var rnd = new Random(7);
            foreach (var (x, y, rx, ry, c) in blobs)
            {
                var col = C(c);
                var b = new RadialGradientBrush { Center = new Point(x, y), GradientOrigin = new Point(x, y), RadiusX = rx, RadiusY = ry };
                b.GradientStops.Add(new GradientStop(col, 0));
                b.GradientStops.Add(new GradientStop(Color.FromArgb(115, col.R, col.G, col.B), .4));
                b.GradientStops.Add(new GradientStop(Color.FromArgb(0, col.R, col.G, col.B), .7));
                var to = new Point(Math.Max(0, Math.Min(1, x + (rnd.NextDouble() - .5) * .5)), Math.Max(0, Math.Min(1, y + (rnd.NextDouble() - .5) * .4)));
                var secs = 14 + rnd.Next(10);
                foreach (var prop in new[] { RadialGradientBrush.CenterProperty, RadialGradientBrush.GradientOriginProperty })
                {
                    var a = new System.Windows.Media.Animation.PointAnimation(new Point(x, y), to, TimeSpan.FromSeconds(secs))
                    { AutoReverse = true, RepeatBehavior = System.Windows.Media.Animation.RepeatBehavior.Forever, EasingFunction = new System.Windows.Media.Animation.SineEase() };
                    System.Windows.Media.Animation.Timeline.SetDesiredFrameRate(a, 15);
                    b.BeginAnimation(prop, a);
                }
                host.Children.Add(new Rectangle { Fill = b });
            }
        }

        /// The live Wick wallpaper: the dark Wick glow, flickering softly like a candle while the side lights drift.
        static void PaintFlame(Grid host)
        {
            host.CacheMode = null;
            var set = Sets["wick"];
            host.Background = B(set.bg);
            var rnd = new Random(3);
            var first = true;
            foreach (var (x, y, rx, ry, c) in set.blobs)
            {
                var col = C(c);
                var b = new RadialGradientBrush { Center = new Point(x, y), GradientOrigin = new Point(x, y), RadiusX = rx, RadiusY = ry };
                b.GradientStops.Add(new GradientStop(col, 0));
                b.GradientStops.Add(new GradientStop(Color.FromArgb(115, col.R, col.G, col.B), .4));
                b.GradientStops.Add(new GradientStop(Color.FromArgb(0, col.R, col.G, col.B), .7));
                var rect = new Rectangle { Fill = b };
                if (first)
                {
                    // Uneven flicker: a few short animations with different lengths, so it never looks like a loop.
                    var flick = new System.Windows.Media.Animation.DoubleAnimationUsingKeyFrames { RepeatBehavior = System.Windows.Media.Animation.RepeatBehavior.Forever };
                    double t = 0; foreach (var (v, d) in new[] { (.86, .35), (1.0, .25), (.92, .4), (.98, .3), (.84, .45), (1.0, .3), (.9, .35), (.97, .4) })
                    { t += d; flick.KeyFrames.Add(new System.Windows.Media.Animation.EasingDoubleKeyFrame(v, System.Windows.Media.Animation.KeyTime.FromTimeSpan(TimeSpan.FromSeconds(t)), new System.Windows.Media.Animation.SineEase())); }
                    System.Windows.Media.Animation.Timeline.SetDesiredFrameRate(flick, 15);
                    rect.BeginAnimation(UIElement.OpacityProperty, flick);
                    var grow = new System.Windows.Media.Animation.DoubleAnimation(rx, rx * 1.06, TimeSpan.FromSeconds(1.7)) { AutoReverse = true, RepeatBehavior = System.Windows.Media.Animation.RepeatBehavior.Forever, EasingFunction = new System.Windows.Media.Animation.SineEase() };
                    System.Windows.Media.Animation.Timeline.SetDesiredFrameRate(grow, 15);
                    b.BeginAnimation(RadialGradientBrush.RadiusXProperty, grow);
                    first = false;
                }
                else
                {
                    var to = new Point(Math.Max(0, Math.Min(1, x + (rnd.NextDouble() - .5) * .2)), Math.Max(0, Math.Min(1, y + (rnd.NextDouble() - .5) * .15)));
                    foreach (var prop in new[] { RadialGradientBrush.CenterProperty, RadialGradientBrush.GradientOriginProperty })
                    {
                        var a = new System.Windows.Media.Animation.PointAnimation(new Point(x, y), to, TimeSpan.FromSeconds(16 + rnd.Next(8)))
                        { AutoReverse = true, RepeatBehavior = System.Windows.Media.Animation.RepeatBehavior.Forever, EasingFunction = new System.Windows.Media.Animation.SineEase() };
                        System.Windows.Media.Animation.Timeline.SetDesiredFrameRate(a, 15);
                        b.BeginAnimation(prop, a);
                    }
                }
                host.Children.Add(rect);
            }
        }

        public static Brush Swatch(string wp)
        {
            if (wp == "live") wp = "dusk";
            if (wp == "flame") wp = "wick";
            if (!Sets.TryGetValue(wp, out var set)) return B("#888888");
            var g = new DrawingGroup();
            g.Children.Add(new GeometryDrawing(B(set.bg), null, new RectangleGeometry(new Rect(0, 0, 1, 1))));
            foreach (var (x, y, rx, ry, c) in set.blobs) g.Children.Add(new GeometryDrawing(Blob(x, y, rx, ry, c), null, new RectangleGeometry(new Rect(0, 0, 1, 1))));
            var brush = new DrawingBrush(g) { Stretch = Stretch.Fill };
            brush.Freeze();
            return brush;
        }

        static Brush Blob(double x, double y, double rx, double ry, string c)
        {
            var col = C(c);
            var clear = Color.FromArgb(0, col.R, col.G, col.B);
            var b = new RadialGradientBrush { Center = new Point(x, y), GradientOrigin = new Point(x, y), RadiusX = rx, RadiusY = ry };
            b.GradientStops.Add(new GradientStop(col, 0));
            b.GradientStops.Add(new GradientStop(Color.FromArgb((byte)(col.A * .45), col.R, col.G, col.B), .4));
            b.GradientStops.Add(new GradientStop(clear, .7));
            b.Freeze();
            return b;
        }

        /// Colors used everywhere through DynamicResource, so a wallpaper or accent change restyles instantly.
        public static void Apply(ResourceDictionary r, string wp, string accent)
        {
            var dark = IsDark(wp);
            r["Fg"] = B(dark ? "#FFFFFF" : "#1D1F23");
            r["Dim"] = B(dark ? "#CCFFFFFF" : "#5D636B");
            r["Frost"] = B(dark ? "#24FFFFFF" : "#2EFFFFFF");
            r["Frost2"] = B(dark ? "#3DFFFFFF" : "#66FFFFFF");
            r["Rim"] = B(dark ? "#40FFFFFF" : "#D9FFFFFF");
            r["Hover"] = B(dark ? "#1FFFFFFF" : "#14000000");
            r["Line"] = B(dark ? "#26FFFFFF" : "#1A000000");
            r["Solid"] = B(dark ? "#F2F4F6" : "#1D1F23");
            r["OnSolid"] = B(dark ? "#1D1F23" : "#FFFFFF");
            r["Accent"] = B(Accents.TryGetValue(accent ?? "", out var a) ? (accent == "white" && dark ? "#FFFFFF" : a) : Accents["orange"]);
        }

        public static ResourceDictionary Styles() => (ResourceDictionary)XamlReader.Parse(Xaml);

        const string Xaml = @"
<ResourceDictionary xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'>
  <FontFamily x:Key='Icons'>Segoe Fluent Icons, Segoe MDL2 Assets</FontFamily>

  <Style x:Key='Btn' TargetType='Button'>
    <Setter Property='Foreground' Value='{DynamicResource Fg}'/>
    <Setter Property='Background' Value='Transparent'/>
    <Setter Property='BorderBrush' Value='Transparent'/>
    <Setter Property='BorderThickness' Value='0'/>
    <Setter Property='Padding' Value='12,0'/>
    <Setter Property='MinHeight' Value='32'/>
    <Setter Property='MinWidth' Value='32'/>
    <Setter Property='FontSize' Value='13'/>
    <Setter Property='HorizontalContentAlignment' Value='Center'/>
    <Setter Property='Cursor' Value='Hand'/>
    <Setter Property='FocusVisualStyle' Value='{x:Null}'/>
    <Setter Property='Template'>
      <Setter.Value>
        <ControlTemplate TargetType='Button'>
          <Grid>
            <Border Background='{TemplateBinding Background}' BorderBrush='{TemplateBinding BorderBrush}' BorderThickness='{TemplateBinding BorderThickness}' CornerRadius='{Binding Tag, RelativeSource={RelativeSource TemplatedParent}, TargetNullValue=10, FallbackValue=10}'/>
            <Border x:Name='h' Background='{DynamicResource Hover}' Opacity='0' CornerRadius='{Binding Tag, RelativeSource={RelativeSource TemplatedParent}, TargetNullValue=10, FallbackValue=10}'/>
            <ContentPresenter Margin='{TemplateBinding Padding}' HorizontalAlignment='{TemplateBinding HorizontalContentAlignment}' VerticalAlignment='Center' RecognizesAccessKey='False'/>
          </Grid>
          <ControlTemplate.Triggers>
            <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='h' Property='Opacity' Value='1'/></Trigger>
            <Trigger Property='IsKeyboardFocused' Value='True'><Setter TargetName='h' Property='Opacity' Value='1'/></Trigger>
            <Trigger Property='IsPressed' Value='True'><Setter TargetName='h' Property='Opacity' Value='1'/><Setter Property='RenderTransformOrigin' Value='.5,.5'/><Setter Property='RenderTransform'><Setter.Value><ScaleTransform ScaleX='.97' ScaleY='.97'/></Setter.Value></Setter></Trigger>
            <Trigger Property='IsEnabled' Value='False'><Setter Property='Opacity' Value='.35'/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>

  <Style x:Key='Glass' TargetType='Button' BasedOn='{StaticResource Btn}'>
    <Setter Property='Background' Value='{DynamicResource Frost2}'/>
    <Setter Property='BorderBrush' Value='{DynamicResource Rim}'/>
    <Setter Property='BorderThickness' Value='1'/>
    <Setter Property='MinHeight' Value='44'/>
    <Setter Property='FontSize' Value='14'/>
    <Setter Property='FontWeight' Value='SemiBold'/>
    <Setter Property='Tag' Value='14'/>
  </Style>

  <Style x:Key='Primary' TargetType='Button' BasedOn='{StaticResource Glass}'>
    <Setter Property='Background' Value='{DynamicResource Solid}'/>
    <Setter Property='Foreground' Value='{DynamicResource OnSolid}'/>
    <Setter Property='BorderThickness' Value='0'/>
  </Style>

  <Style x:Key='Field' TargetType='TextBox'>
    <Setter Property='Foreground' Value='{DynamicResource Fg}'/>
    <Setter Property='CaretBrush' Value='{DynamicResource Fg}'/>
    <Setter Property='SelectionBrush' Value='{DynamicResource Accent}'/>
    <Setter Property='Background' Value='Transparent'/>
    <Setter Property='BorderThickness' Value='0'/>
    <Setter Property='FontSize' Value='14'/>
    <Setter Property='VerticalContentAlignment' Value='Center'/>
    <Setter Property='FocusVisualStyle' Value='{x:Null}'/>
    <Setter Property='Template'>
      <Setter.Value>
        <ControlTemplate TargetType='TextBox'>
          <ScrollViewer x:Name='PART_ContentHost' VerticalAlignment='Center' Focusable='False' HorizontalScrollBarVisibility='Hidden' VerticalScrollBarVisibility='Hidden'/>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>

  <Style x:Key='Pass' TargetType='PasswordBox'>
    <Setter Property='Foreground' Value='{DynamicResource Fg}'/>
    <Setter Property='CaretBrush' Value='{DynamicResource Fg}'/>
    <Setter Property='Background' Value='Transparent'/>
    <Setter Property='BorderThickness' Value='0'/>
    <Setter Property='FontSize' Value='14'/>
    <Setter Property='FocusVisualStyle' Value='{x:Null}'/>
    <Setter Property='Template'>
      <Setter.Value>
        <ControlTemplate TargetType='PasswordBox'>
          <ScrollViewer x:Name='PART_ContentHost' VerticalAlignment='Center' Focusable='False' HorizontalScrollBarVisibility='Hidden' VerticalScrollBarVisibility='Hidden'/>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>

  <Style x:Key='Switch' TargetType='CheckBox'>
    <Setter Property='Cursor' Value='Hand'/>
    <Setter Property='FocusVisualStyle' Value='{x:Null}'/>
    <Setter Property='Template'>
      <Setter.Value>
        <ControlTemplate TargetType='CheckBox'>
          <Border x:Name='t' Width='42' Height='24' CornerRadius='12' Background='{DynamicResource Line}'>
            <Ellipse x:Name='k' Width='18' Height='18' Margin='3,0' Fill='White' HorizontalAlignment='Left'/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property='IsChecked' Value='True'>
              <Setter TargetName='t' Property='Background' Value='{DynamicResource Accent}'/>
              <Setter TargetName='k' Property='HorizontalAlignment' Value='Right'/>
            </Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>

  <Style TargetType='ToolTip'>
    <Setter Property='Background' Value='#F21D1F23'/>
    <Setter Property='Foreground' Value='White'/>
    <Setter Property='BorderThickness' Value='0'/>
    <Setter Property='Padding' Value='8,4'/>
  </Style>

  <Style TargetType='ScrollBar'>
    <Setter Property='Width' Value='8'/>
    <Setter Property='MinWidth' Value='8'/>
    <Setter Property='Template'>
      <Setter.Value>
        <ControlTemplate TargetType='ScrollBar'>
          <Track x:Name='PART_Track' IsDirectionReversed='True'>
            <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType='Thumb'><Border CornerRadius='4' Background='{DynamicResource Line}' Margin='1'/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
          </Track>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
    <Style.Triggers>
      <Trigger Property='Orientation' Value='Horizontal'><Setter Property='Height' Value='0'/><Setter Property='MinHeight' Value='0'/></Trigger>
    </Style.Triggers>
  </Style>
</ResourceDictionary>";
    }
}
