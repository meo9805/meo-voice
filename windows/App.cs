using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Diagnostics;
using System.Threading;
using System.Threading.Tasks;
using System.Reflection;
using System.Text.Json;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Controls;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Wpf;
using Microsoft.Web.WebView2.Core;
using NAudio.Wave;
using Forms = System.Windows.Forms;
using Color = System.Windows.Media.Color;

sealed partial class Studio : Window
{
    [STAThread]
    public static void Main(string[] args)
    {
        if(args.SequenceEqual(new[]{"--check-update"})){ProbeUpdate().GetAwaiter().GetResult();return;}
        if(args.Length==2&&args[0]=="--verify-update"&&File.Exists(Path.Combine(AppContext.BaseDirectory,"release.json"))){
            LocalEngine.Verify();File.WriteAllText(Path.Combine(AppContext.BaseDirectory,"updated.txt"),Updates.Current.ToString(4));return;
        }
        Updates.WaitForExit(args);
        if(args.Length==0&&Updates.Follow())return;
        using var mutex = new Mutex(true, @"Local\MeoVoiceDesktop12" + (args.Contains("--check") ? "QA" : ""), out bool owner);
        using var reopen=new EventWaitHandle(false,EventResetMode.AutoReset,@"Local\MeoVoiceReveal12"+(args.Contains("--check")?"QA":""));
        if (!owner) {reopen.Set();return;}
        var app = new Application();
        var w = new Studio(args.Contains("--check"));
        var wake=ThreadPool.RegisterWaitForSingleObject(reopen,(_,_)=>w.Dispatcher.BeginInvoke(w.Reveal),null,Timeout.Infinite,false);
        try {app.Run(w);} finally {wake.Unregister(null);}
    }
    readonly bool test;
    readonly Config cfg;
    readonly LocalEngine engine = new();
    readonly KeyboardHook keys;
    readonly WebView2 browser = new();
    readonly DispatcherTimer ticker = new() { Interval = TimeSpan.FromMilliseconds(55) };
    readonly Forms.NotifyIcon tray = new();
    readonly Window hud;
    readonly TextBlock status = new() { Foreground = Brushes.White, FontSize = 14, VerticalAlignment = VerticalAlignment.Center };
    readonly System.Windows.Shapes.Rectangle[] bars = new System.Windows.Shapes.Rectangle[23];
    string page = "听写", phase = "idle", preview = "", message = "", source = "";
    bool ready, connected, demo, enrolling, quitting, manual, setup, needsReview;
    string destinationName = "", purpose="",voiceHint="";
    readonly Dictionary<string,int> times=new();
    bool checkingVoice;
    readonly DispatcherTimer deviceTimer = new() { Interval = TimeSpan.FromSeconds(2) };
    record Device(string uid,string name,int index);
    Device[] devices = Array.Empty<Device>();
    int Input() => cfg.Mic.Length == 0 ? -1 : devices.Count(x=>x.uid==cfg.Mic)==1 ? devices.First(x=>x.uid==cfg.Mic).index : -2;
    void RefreshDevices()
    {
        if (wave != null) return;
        try {
            var list = Enumerable.Range(0,WaveIn.DeviceCount).Select(index => {
                var info=WaveIn.GetCapabilities(index);
                return new Device(info.NameGuid.ToString()+"-"+info.ProductName,info.ProductName,index);
            }).ToArray();
            if(!devices.SequenceEqual(list)) {devices=list;Push();}
        } catch {if(devices.Length>0){devices=Array.Empty<Device>();Push();}}
    }
    bool active => phase is "recording" or "finishing" or "polishing";
    long start, stamp;
    static long Now => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
    double progress;
    readonly double[] levels = new double[35];
    volatile float level;
    WaveInEvent? wave;
    System.Media.SoundPlayer? playback;
    readonly List<float> buffer = new();
    CancellationTokenSource? operation;
    Destination? target;
    IntPtr hwnd;
    string Base => AppContext.BaseDirectory;
    string FileAt(string file) => Path.Combine(Base, file);
    string title => phase switch { "recording" => "正在听", "polishing" => "正在整理", "finishing" => cfg.Guard ? "正在核验声纹" : "正在识别", _ => message };
    public Studio(bool testing)
    {
        test = testing;
        Title = "meo 语音输入"; Width = 972; Height = 715; MinWidth = 825; MinHeight = 615; WindowStartupLocation = WindowStartupLocation.CenterScreen; Content = browser;
        try { cfg = test ? new() : Config.Load(); } catch { MessageBox.Show("无法解密本机数据。请用原 Windows 账户启动，原配置未被覆盖。"); Environment.Exit(1); throw; }
        setup=!cfg.SetupComplete;
        keys = new(cfg, Press, Cancel, Notice);
        keys.InvokeAction=Quick;
        deviceTimer.Tick += (_,_) => RefreshDevices();
        hud = new Window { Width = 342, Height = 62, WindowStyle = WindowStyle.None, ShowActivated = false, ShowInTaskbar = false, ResizeMode = ResizeMode.NoResize, AllowsTransparency = true, Background = Brushes.Transparent, Topmost = true };
        var line = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        var strip = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(4, 0, 12, 0), VerticalAlignment = VerticalAlignment.Center };
        for (int i = 0; i < bars.Length; i++) { var r = new System.Windows.Shapes.Rectangle { Width = 2.6, Height = 3, RadiusX = 1.4, RadiusY = 1.4, Margin = new Thickness(1, 0, 1, 0), Fill = new SolidColorBrush(Color.FromRgb(255, 124, 89)) }; bars[i] = r; strip.Children.Add(r); }
        line.Children.Add(strip); line.Children.Add(status);
        var panel=new StackPanel{VerticalAlignment=VerticalAlignment.Center};panel.Children.Add(caption);panel.Children.Add(line);
        hud.Content = new Border { CornerRadius = new CornerRadius(25), Margin = new Thickness(4), Background = new SolidColorBrush(Color.FromArgb(248, 28, 29, 30)), Child = panel };
        ticker.Tick += (_, _) => Tick();
        Loaded += async (_, _) => { try { await Init(); } catch (Exception ex) { Error(ex); } };
        Closing += (_, e) => { if (!quitting && !test) { e.Cancel = true; Hide(); if (enrolling || manual) Cancel(); } };
        Closed += (_, _) => { closing.Cancel(); deviceTimer.Stop(); keys.Dispose(); tray.Dispose(); browser.Dispose(); StopMic(); hud.Close(); };
        Activated += (_, _) => { if (connected) Push(); };
        Deactivated += (_, _) => { if (keys.Capture) { keys.Capture = false; Push(); } };
    }
    void Error(Exception e)
    {
        if (test) File.WriteAllText(FileAt("failure.txt"), e.GetType().Name + " " + e.Message + "\n" + e.StackTrace);
        else MessageBox.Show("无法启动。请检查 models 目录与 Microsoft Edge WebView2 运行时。", "meo 语音输入");
        quitting = true; Application.Current.Shutdown(1);
    }
    async Task Init()
    {
        hwnd = new WindowInteropHelper(this).Handle; keys.Owner = hwnd;
        var profile = test ? FileAt("WebQA") : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "MeoVoice", "Web");
        var env = await CoreWebView2Environment.CreateAsync(null, profile);
        await browser.EnsureCoreWebView2Async(env);
        var web = browser.CoreWebView2;
        web.Settings.AreDevToolsEnabled = false; web.Settings.AreDefaultContextMenusEnabled = false; web.Settings.IsStatusBarEnabled = false;
        web.Settings.AreBrowserAcceleratorKeysEnabled = false; web.Settings.IsZoomControlEnabled = false;
        const string origin = "https://studio.meo.invalid/";
        byte[] html;
        using (var content = Assembly.GetExecutingAssembly().GetManifestResourceStream("studio")!) { using var data = new MemoryStream(); content.CopyTo(data); html = data.ToArray(); }
        web.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All);
        web.WebResourceRequested += (_, e) => { e.Response = e.Request.Uri == origin ? env.CreateWebResourceResponse(new MemoryStream(html), 200, "OK", "Content-Type: text/html; charset=utf-8\r\nCache-Control: no-store") : env.CreateWebResourceResponse(null, 403, "Blocked", ""); };
        web.NavigationStarting += (_, e) => { if (e.Uri != origin) e.Cancel = true; };
        web.NewWindowRequested += (_, e) => e.Handled = true;
        web.PermissionRequested += (_, e) => e.State = CoreWebView2PermissionState.Deny;
        web.WebMessageReceived += (_, e) => { if (e.Source != origin) return; try { using var data = JsonDocument.Parse(e.WebMessageAsJson); Handle(data.RootElement); } catch { Notice("操作未完成，请检查输入"); } };
        web.Navigate(origin);
        if (!test)
        {
            tray.Icon = System.Drawing.Icon.ExtractAssociatedIcon(Environment.ProcessPath!); tray.Text = Title; tray.Visible = true;
            var menu = new Forms.ContextMenuStrip();
            menu.Items.Add("打开 meo 语音输入", null, (_, _) => Reveal());
            menu.Items.Add("暂停 / 恢复听写键", null, (_, _) => { if (!active) keys.Paused = !keys.Paused; Push(); });
            menu.Items.Add("使用引导", null, (_, _) => { if (!active && !enrolling) {setup=true; Reveal(); Push();} });
            menu.Items.Add("检查更新",null,async (_,_)=>{Reveal();page="设置";setup=false;Push();Send(new{tabHint="关于"});await CheckUpdates();});
            checkTimer.Tick+=async (_,_)=>{if(cfg.UpdateChecks)await CheckUpdates(true);};
            checkTimer.Start();
            menu.Items.Add("退出", null, (_, _) => { quitting = true; Application.Current.Shutdown(); });
            tray.ContextMenuStrip = menu; tray.DoubleClick += (_, _) => Reveal();
        }
        RefreshDevices();deviceTimer.Start();
        await EnsureReady();
        if (test) await Check();else if(cfg.UpdateChecks) _=CheckUpdates(true);
    }
    void Reveal() { if(quitting)return;Show(); WindowState = WindowState.Normal; Activate(); }
    void Save() { if (!test) { try { cfg.Save(); } catch { Notify("未能保存到本机"); } } }
    void Send(object obj) { if (connected) browser.CoreWebView2.PostWebMessageAsJson(JsonSerializer.Serialize(obj)); }
    void Notify(string text) => Send(new { notice = text });
    void Notice(string text) { Save(); Push(); Notify(text); }
    void Push()
    {
        var selected=Input();
        var choices=devices.GroupBy(x=>x.uid).Where(g=>g.Count()==1).Select(g=>new {g.First().uid,g.First().name}).ToArray();
        Send(new { platform = "win", setup,preparing,modelPercent,modelError,version=Updates.Display,liveCaption=cfg.LiveCaption,updateChecks=cfg.UpdateChecks,checking,updateMessage,nextVersion=pending==null?"":Updates.Describe(pending),
            actions=cfg.Actions.ToDictionary(x=>x.Key,x=>KeyboardHook.Label(x.Value.Code,x.Value.Mods)),translation=cfg.Translation,capturingAction=keys.Capture?keys.ActionName:"",purpose,checkingVoice,voiceHint,profile=cfg.ProfileSettings,semantic=cfg.ProfileSettings.semantic,autoLearn=cfg.AutoLearn,
            appChoices=AppChoices(),fields=Learning.Packs.Select(x=>new{x.name,words=x.text.Split(' ')}),
            learnedIDs=cfg.Terms.Where(t=>t.learned).Select(t=>t.id),learnedWords=cfg.Terms.Where(t=>batch.Contains(t.id)).Select(t=>t.written),
            currentStyle=Learning.Style(cfg,appId),localOnly=LocalOnly,secondsLeft=Math.Max(0,cfg.ProfileSettings.minutes*60-(Now-start)/1000), needsReview, destinationName, micOptions=choices, micUID=cfg.Mic, micName=cfg.MicName, inputDevice=selected==-2 ? "未检测到输入设备" : selected==-1 ? "" : devices[selected].name, page, phase, active, start, preview, title, message, demo, enrolling, progress, ready, connected = keys.Ready, microphone = devices.Length > 0, @protected = cfg.Guard, strict = cfg.Strict, hasVoice = cfg.Profile != null, theme = cfg.Theme, lang = cfg.Language, modelReady = true, writing = cfg.Style, mode = cfg.Mode, remember = cfg.Remember, chime = cfg.Chime, saved = cfg.Token.Length > 0, terms = cfg.Terms, phrases = cfg.Phrases, entries = cfg.Entries, key = cfg.Key, gesture = cfg.Gesture, capturing = keys.Capture, paused = keys.Paused });
    }
    async void Quick(string action){
        if(test||keys.Paused||enrolling||keys.Capture)return;
        if(phase=="recording"&&action==purpose){Finish();return;}
        if(active)return;
        if(action=="粘贴上一条"){
            observation?.Cancel();
            var entry=cfg.Entries.FirstOrDefault();
            var dest=Destination.Read(hwnd);
            if(entry==null||dest==null){Reveal();Notify("请先听写并选中可编辑的输入框");return;}
            var sent=dest.Write(entry.text);
            await Task.Delay(160);
            if(!sent||!dest.Confirmed(entry.text)){Reveal();Notify("未确认写入，请先检查输入框");}
        }else if(action is "语音翻译" or "语音提问")Begin(false,false,false,action);
    }
    void Press(bool down)
    {
        if (enrolling || keys.Capture) return;
        if (down)
        {
            if (phase == "recording") { Finish(); stamp = 0; return; }
            if (active) return;
            if (test && (fixtureHandle == IntPtr.Zero || KeyboardHook.GetForegroundWindow() != fixtureHandle)) return;
            stamp = Environment.TickCount64; Begin(false, false, false);
        }
        else if (phase == "recording" && cfg.Gesture != "点按切换" && stamp != 0)
        {
            if (cfg.Gesture == "按住说话" || Environment.TickCount64 - stamp >= 310) Finish(); stamp = 0;
        }
    }
    void Begin(bool local, bool sample, bool enroll,string action="")
    {
        if (!ready || active || enrolling) return;
        RefreshDevices();
        if(!sample && !test && !local)setup=false;
        if (!test && !sample && Input()==-2) {page="听写";Fail("所选麦克风已断开或重名，请重新选择");Reveal();return;}
        if (!test && !sample && devices.Length == 0) { page = "听写"; Fail("未检测到麦克风，请连接输入设备"); Reveal(); return; }
        observation?.Cancel();review?.Cancel();
        target = local || enroll || sample ? null : Destination.Read(hwnd);
        appId=local||enroll||sample?Learning.Self:target?.AppId??"unknown";
        SetScope();
        if(action is "语音翻译" or "语音提问" && (cfg.Mode=="本机听写"||cfg.Token==""||LocalOnly)){
            Reveal();Notify("当前应用仅本机处理，或尚未启用 DeepSeek");return;
        }
        checkingVoice=action=="verify";purpose=enroll?"":action;
        needsReview=false;
        destinationName=local || enroll || sample ? "" : LabelFor(appId);
        manual = local; demo = sample; enrolling = enroll; progress = 0; preview = ""; source = ""; message = "";
        operation?.Cancel(); operation = new();
        times.Clear();start = Now; phase = enroll ? "idle" : "recording"; keys.Active = true;
        buffer.Clear(); Array.Clear(levels); level = 0;
        try
        {
            if (test || demo)
            {
                buffer.AddRange(LocalEngine.Read(FileAt("sample.wav")));
                if (!test) { playback = new System.Media.SoundPlayer(FileAt("sample.wav")); playback.Play(); }
            }
            else
            {
                var input = new WaveInEvent { DeviceNumber=Input(), WaveFormat = new WaveFormat(16000, 16, 1), BufferMilliseconds = 45, NumberOfBuffers = 4 };
                wave = input;
                input.DataAvailable += (_, e) =>
                {
                    var f = LocalEngine.Pcm(e.Buffer, e.BytesRecorded);
                    lock (buffer) { if (input != wave) return; buffer.AddRange(f); level = f.Length == 0 ? 0 : Math.Min(1, MathF.Sqrt(f.Sum(v => v * v) / f.Length) * 9); }
                };
                input.RecordingStopped += (_, e) => { Dispatcher.BeginInvoke(() => { if (input == wave) Fail("麦克风已断开"); }); };
                input.StartRecording();
            }
        }
        catch { Fail("无法开启麦克风，请检查系统权限和输入设备"); return; }
        if (!local && !enroll && !sample)
        {
            var area = SystemParameters.WorkArea;
            hud.Left = area.Left + (area.Width - hud.Width) / 2; hud.Top = area.Bottom - hud.Height - 22;
            hud.Show(); hud.BeginAnimation(OpacityProperty, new System.Windows.Media.Animation.DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(145)));
        }
        if (cfg.Chime && !test && !enroll) System.Media.SystemSounds.Asterisk.Play();
        ticker.Start(); Tick(); Push();
    }
    void Tick()
    {
        var elapsed = Now - start;
        if (test || demo)
        {
            var at = Math.Min(buffer.Count, (int)Math.Max(0, elapsed * 16)); float peak = 0;
            for (int i = Math.Max(0, at - 800); i < at; i++) peak = Math.Max(peak, Math.Abs(buffer[i]));
            level = Math.Min(1, peak * 2);
        }
        Array.Copy(levels, 1, levels, 0, levels.Length - 1); levels[^1] = level;
        for (int i = 0; i < bars.Length; i++) bars[i].Height = Math.Max(3, levels[i + 12] * 29);
        status.Text = "正在听   " + TimeSpan.FromMilliseconds(elapsed).ToString(@"mm\:ss");
        if (enrolling) { progress = Math.Min(1, elapsed / (checkingVoice?4500d:8000d)); Send(new { levels, progress }); } else Send(new { levels });
        MaybeCaption(elapsed);
        if (elapsed > cfg.ProfileSettings.minutes*60000L || enrolling && progress >= 1 || demo && elapsed >= buffer.Count / 16) Finish();
    }
    void StopMic()
    {
        ClearCaption();ticker.Stop(); playback?.Stop();playback?.Dispose();playback=null;
        var input = wave; wave = null;
        if (input != null) { try { input.StopRecording(); } finally { input.Dispose(); } }
    }
    void Cancel()
    {
        operation?.Cancel(); StopMic(); keys.Active = false; hud.Hide(); enrolling = false; progress = 0; phase = "idle"; message = ""; preview = ""; target = null;
        lock (buffer) buffer.Clear();
        Push();
    }
    void Fail(string error) { var external = hud.IsVisible; Cancel(); phase = "failure"; message = error; Push(); Notify(error); if (external) Feedback(error); }
    async void Feedback(string info)
    {
        var id = operation;
        foreach (var bar in bars) bar.Height = 3;
        status.Text = info; hud.Show(); await Task.Delay(1500); if (id == operation) hud.Hide();
    }
    async void Finish()
    {
        if (phase != "recording" && !enrolling) return;
        var watch = Stopwatch.StartNew(); StopMic();
        var token = operation!.Token;
        float[] pcm; lock (buffer) { pcm = buffer.ToArray(); buffer.Clear(); }
        var enrollment = enrolling; phase = "finishing"; status.Text = title; Push();
        try
        {
            if (enrollment)
            {
                if(checkingVoice && cfg.Profile!=null){
                    var f=await Task.Run(()=>engine.Filter(pcm,cfg.Profile,cfg.Strict,token));token.ThrowIfCancellationRequested();
                    voiceHint=f.audio.Length>0?"匹配通过 · 未更新声纹":"未听清你的声音，请重试";
                    Cancel();return;
                }
                var vector = await Task.Run(() => engine.Enroll(pcm, token)); token.ThrowIfCancellationRequested();
                voiceHint=""; cfg.Profile = vector; cfg.Guard = true; Cancel(); Notice("声纹已保存，过滤已开启"); return;
            }
            times["capture"]=(int)Math.Clamp(Now-start,0,int.MaxValue);
            int skipped=0,overlap=0;
            if (cfg.Guard && !demo)
            {
                if (cfg.Profile == null) {Fail("声纹不可用，请重新录入");return;}
                (pcm,skipped,overlap)=await Task.Run(()=>engine.Filter(pcm,cfg.Profile,cfg.Strict,token));
                if (pcm.Length==0) { token.ThrowIfCancellationRequested(); Fail("声纹未通过，未写入"); return; }
            }
            token.ThrowIfCancellationRequested();
            int asrStart=(int)watch.ElapsedMilliseconds;
            if(cfg.Guard&&!demo)times["gate"]=asrStart;
            var raw = await Task.Run(() => engine.Decode(pcm, token)); token.ThrowIfCancellationRequested();
            times["asr"]=(int)watch.ElapsedMilliseconds-asrStart;
            int cloudStart=(int)watch.ElapsedMilliseconds;
            if (string.IsNullOrWhiteSpace(raw)) { Fail("没听清，请再说一次"); return; }
            if(!SameSite()){
                sessionLocal=true;target=null;
                if(purpose!=""){Fail("网页或焦点已变化，未发送");return;}
            }
            if (!demo && !LocalOnly && cfg.Mode != "本机听写") { phase = "polishing"; Push(); }
            var r = demo ? (raw,"本机") : purpose!="" ? (await LocalEngine.ActionText(raw,cfg,purpose,token),purpose) : await LocalEngine.Format(raw,cfg,token,appId,localOnly:LocalOnly);
            if(purpose=="语音提问"){target=null;manual=true;hud.Hide();page="听写";Reveal();}
            token.ThrowIfCancellationRequested();
            source = r.Item2;preview = demo||purpose!=""||source=="快捷短语"?r.Item1:Learning.Apply(r.Item1,cfg,appId);
            int writeStart=(int)watch.ElapsedMilliseconds;
            int cloudTime=source is "本机" or "快捷短语"?-1:writeStart-cloudStart;
            bool inserted=false;
            var dest=target;
            if(dest!=null && SameSite() && dest.Write(preview)){
                foreach(int ms in new[]{45,90,180,300}){
                    await Task.Delay(ms,token);
                    if(dest.Confirmed(preview)){inserted=true;break;}
                }
            }
            needsReview=!manual&&!demo&&!inserted;
            phase = "complete"; keys.Active = false; message = demo ? "示例转写完成" : inserted ? "已输入" : manual ? "可复制到其他应用" : "未确认写入，请先检查输入框";
            if (!demo)
            {
                if(dest!=null)times["write"]=(int)watch.ElapsedMilliseconds-writeStart;
                cfg.Entries.Insert(0, new(Guid.NewGuid().ToString(), raw, preview, Now, source, watch.ElapsedMilliseconds, inserted?"已输入":manual?"仅预览":"待核对",cfg.Guard,skipped,overlap,appId,LabelFor(appId),LocalOnly,timing:new(times),cloudMS:cloudTime,browserID:browserId));
                if(inserted && purpose=="" && dest!=null && source!="快捷短语"){Learning.Spoken(cfg,cfg.Entries[0]); _=WatchEdit(dest,cfg.Entries[0]);}
                if (cfg.Entries.Count > 50) cfg.Entries.RemoveAt(50); if (cfg.Remember||cfg.Guard) Save();
            }
            Push();
            if (!manual && !demo) { if (inserted) Feedback(message); else { hud.Hide(); Reveal(); } }
            if (cfg.Chime && !test) System.Media.SystemSounds.Asterisk.Play();
        }
        catch (OperationCanceledException) { }
        catch (InvalidDataException) { if (!token.IsCancellationRequested) Fail("声音太短或不稳定，请重试"); }
        catch { if (!token.IsCancellationRequested) Fail("识别未完成，请重新听写"); }
    }
    void Handle(JsonElement request)
    {
        string a = request.GetProperty("action").GetString()!;
        var v = request.GetProperty("value");
        string val = v.ValueKind == JsonValueKind.String ? v.GetString()! : "";
        string Field(string n) => v.ValueKind == JsonValueKind.Object && v.TryGetProperty(n, out var o) ? o.ToString() : "";
        if (a == "ready") { connected = true; Push(); return; }
        if (a == "setup" && !active && !enrolling) {
            setup=val=="open";
            if(!setup){cfg.SetupComplete=true;page="听写";Save();}
            Push();return;
        }
        if (a == "page") { if(val=="快捷操作")val="设置";setup=false; keys.Capture = false; if (enrolling) Cancel(); page = val; Push(); return; }
        if (a == "cancel" || a == "abort") { Cancel(); return; }
        if (a == "finish") { Finish(); return; }
        if (a == "copy") { Clipboard.SetText(val); Notify("已复制"); return; }
        if (active || enrolling) return;
        var id = Field("id"); if (id == "") id = Guid.NewGuid().ToString();
        var x = Field("heard"); var y = Field("written");
        if(HandleLearning(a,v,id,y,val,Field))return;
        switch (a)
        {
            case "checkUpdate": _=CheckUpdates(); return;
            case "installUpdate": _=InstallUpdate(); return;
            case "updateChecks":cfg.UpdateChecks=v.ValueKind==JsonValueKind.True;break;
            case "start": Begin(true, false, false); return;
            case "demo": Begin(true, true, false); return;
            case "verifyVoice": if(cfg.Profile!=null)Begin(true,false,true,"verify");return;
            case "enroll": Begin(true, false, true); return;
            case "access": keys.Connect(); break;
            case "keyWebsite": Process.Start(new ProcessStartInfo("https://platform.deepseek.com/api_keys") { UseShellExecute=true });return;
            case "project": Process.Start(new ProcessStartInfo("https://github.com/meo9805/meo-voice") { UseShellExecute=true });return;
            case "sound": case "mic": Process.Start(new ProcessStartInfo(a=="sound" || devices.Length == 0 ? "ms-settings:sound" : "ms-settings:privacy-microphone") { UseShellExecute = true }); return;
            case "language": if(!ready && !preparing)_=EnsureReady(); return;
            case "pause": keys.Paused = !keys.Paused; break;
            case "capture": keys.ActionName=val is "粘贴上一条" or "语音翻译" or "语音提问"?val:"";keys.Capture = true; break;
            case "disableAction":cfg.Actions.Remove(val);break;
            case "cancelKey": keys.Capture = false; break;
            case "key": if(string.IsNullOrWhiteSpace(y)||y.Any(char.IsWhiteSpace)){Notify("请检查密钥");return;} cfg.Token = y; break;
            case "unkey": analysis?.Cancel();review?.Cancel();cfg.Token = ""; cfg.Mode = "本机听写"; break;
            case "clear": cfg.Entries.Clear(); preview = ""; phase = "idle"; break;
            case "forget": cfg.Remember = false; break;
            case "remove": cfg.Profile = null; cfg.Guard = false; break;
            case "term":
                if (x.Length > 0 && y.Length > 0) { cfg.Terms.RemoveAll(t => t.id == id || string.Equals(t.heard, x, StringComparison.OrdinalIgnoreCase)); cfg.Terms.Insert(0, new(id, x, y)); }
                break;
            case "phrase":
                if (LocalEngine.Trigger(x) == "" || cfg.Phrases.Any(t => t.id != id && LocalEngine.Trigger(t.heard) == LocalEngine.Trigger(x))) { Notify("口令重复或无效"); return; }
                cfg.Phrases.RemoveAll(t => t.id == id); cfg.Phrases.Insert(0, new(id, x, y)); break;
            case "delete":
                if (Field("target") == "edit") { if (cfg.Entries.FirstOrDefault()?.id == id) { phase = "idle"; preview = ""; } cfg.Entries.RemoveAll(t => t.id == id); }
                if (Field("target") == "term") cfg.Terms.RemoveAll(t => t.id == id);
                if (Field("target") == "phrase") cfg.Phrases.RemoveAll(t => t.id == id);
                break;
            case "edit":
                int j = cfg.Entries.FindIndex(t => t.id == id); if (j < 0||string.IsNullOrWhiteSpace(y)) return;
                var row=cfg.Entries[j];var selected=new List<Term>();
                if(v.TryGetProperty("learnPairs",out var pairs))selected=Learning.Corrections(row.text,y,cfg).Where(t=>pairs.EnumerateArray().Any(e=>e.GetProperty("heard").GetString()==t.heard&&e.GetProperty("written").GetString()==t.written)).ToList();
                if(selected.Count>0)cfg.Terms.InsertRange(0,selected);
                else if(Learning.Corrections(row.text,y,cfg).Count==0)Learn(j,y);
                cfg.Entries[j]=cfg.Entries[j] with {text=y,originalOutput=row.originalOutput??row.text}; if (j == 0 && !demo) preview = y; Clipboard.SetText(y); Notify("已保存并复制"); break;
            case "pref":
                string item = Field("value"); bool b = item == "True";
                switch (Field("field"))
                {
                    case "liveCaption":cfg.LiveCaption=b;break;
                    case "micUID":
                        RefreshDevices();
                        if(item.Length>0 && devices.Count(d=>d.uid==item)!=1){Notify("输入设备已变化，请重新选择");Push();return;}
                        cfg.Mic=item;cfg.MicName=devices.FirstOrDefault(d=>d.uid==item)?.name ?? ""; break;
                    case "translation":cfg.Translation=item;break;
                    case "key":
                        int keyCode=item switch {"左 Ctrl"=>162,"右 Ctrl"=>163,"右 Alt"=>165,_=>192};
                        if(cfg.Actions.Values.Contains(new Binding(keyCode,0))){Notify("快捷键已占用");return;}
                        cfg.Key=item;cfg.Code=keyCode;cfg.Modifiers=0;break;
                    case "gesture": cfg.Gesture = item; break;
                    case "theme": cfg.Theme = item; break;
                    case "lang": if(!ready||preparing)return;cfg.Language = item; ready = false; _ = PrepareLanguage(item); break;
                    case "mode": analysis?.Cancel();review?.Cancel();if (item != "本机听写" && cfg.Token == "") Notify("先在设置的「文字处理」里添加密钥"); else cfg.Mode = item; break;
                    case "writing": cfg.Style = item; break;
                    case "chime": cfg.Chime = b; break;
                    case "strict": cfg.Strict = b; break;
                    case "remember": cfg.Remember = b; break;
                    case "protected": cfg.Guard = b && cfg.Profile != null; break;
                }
                break;
            default: return;
        }
        Save(); Push();
    }
    async Task PrepareLanguage(string item)
    {
        try { await Task.Run(() => engine.Prepare(item)); if (cfg.Language == item) { ready = true; Push(); } } catch { Notice("语言切换失败"); }
    }
    IntPtr fixtureHandle;
    async Task Check()
    {
        for (int i = 0; i < 120 && !connected; i++) await Task.Delay(100);
        if (!connected) throw new Exception("bridge " + await browser.ExecuteScriptAsync("JSON.stringify([location.protocol, typeof window.receive,document.body?.innerText.length])"));
        await Task.Delay(450);
        async Task Shot(string name)
        {
            using var stream = File.Create(FileAt(name + ".png")); await browser.CoreWebView2.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Png, stream);
        }
        var result = new List<string>();
        async Task Click(string text)
        {
            var found=await browser.ExecuteScriptAsync("(()=>{let b=[...document.querySelectorAll('button')].find(x=>x.innerText.trim()==="+JsonSerializer.Serialize(text)+");if(!b||b.disabled)return false;b.click();return true})()");
            if(found!="true")throw new Exception("button unavailable: "+text);
            await Task.Delay(440);
        }
        await Shot("welcome");
        var originalDevices=devices;
        devices=new[]{new Device("A","Mic A",0),new Device("B","Mic B",1)};
        cfg.Mic="B";if(Input()!=1)throw new Exception("pinned input");
        devices=new[]{new Device("A","Mic A",0)};if(Input()!=-2)throw new Exception("input fallback");
        cfg.Mic="";devices=originalDevices;if(Input()!=-1)throw new Exception("system input");
        result.Add("device selection logic passed");

        await Click("继续");
        await Click("试听示例");
        for(int i=0;i<55 && active;i++)await Task.Delay(100);
        if(!demo||phase!="complete"||!preview.Contains("新版")||cfg.Entries.Count!=0)throw new Exception("demo");
        await Task.Delay(250);await Shot("example");
        await Click("继续");await Shot("setup-key");
        await Click("进入听写");
        if(!cfg.SetupComplete || setup || cfg.Token!="" || cfg.Mode!="本机听写")throw new Exception("first run");
        result.Add("guide, offline sample, no history, key optional passed");
        demo=false; Cancel();await Task.Delay(360);await Shot("empty");
        var samples = LocalEngine.Read(FileAt("sample.wav"));
        var word = await Task.Run(() => engine.Decode(samples, CancellationToken.None));
        if (!word.Contains("新版")) throw new Exception("synthetic-ASR:" + word);
        result.Add("ASR " + word);
        var v = await Task.Run(() => engine.Enroll(samples.Concat(samples).ToArray(), CancellationToken.None));
        if (!engine.Accept(samples, v, false, CancellationToken.None) || engine.Accept(samples, v.Select(n => -n).ToArray(), false, CancellationToken.None)) throw new Exception("speaker");
        result.Add("speaker positive and negative passed");
        if(File.Exists(FileAt("other.wav"))){
            var guest=LocalEngine.Read(FileAt("other.wav"));
            var gap=new float[6400];
            var input=samples.Concat(gap).Concat(guest).Concat(gap).Concat(samples).ToArray();
            var f=await Task.Run(()=>engine.Filter(input,v,false,CancellationToken.None));
            var line=engine.Decode(f.audio,CancellationToken.None);
            if(f.skipped==0 || f.audio.Length < samples.Length*1.5 || line.Contains("外卖") || line.Contains("前台") || !line.Contains("新版"))throw new Exception("speaker turns "+f.skipped+" "+line);
            var mix=samples.Zip(guest,(a,b)=>(a+b)/2).ToArray();
            var mixed=await Task.Run(()=>engine.Filter(mix,v,false,CancellationToken.None));
            result.Add("turns "+line+" skipped "+f.skipped+"; simultaneous ms "+mixed.overlap+" kept ms "+mixed.audio.Length/16);
            if(mixed.audio.Length!=0)throw new Exception("overlap not rejected");
        }
        result.Add("input devices "+devices.Length);
        setup=false;cfg.Guard = true; cfg.Profile = v; cfg.Theme = "深色"; page = "我的声纹"; Push(); await Task.Delay(550); await Shot("voice");
        await browser.ExecuteScriptAsync("document.querySelectorAll('.choices button')[1].click()");
        await Task.Delay(460); if (!cfg.Strict) throw new Exception("strict control");
        page = "设置"; Push(); await Task.Delay(510); await Shot("settings"); await Click("文字处理"); await Shot("deepseek");
        page = "听写"; cfg.Theme = "浅色"; Push(); await Task.Delay(450); await Shot("home");
        var field = new TextBox { FontSize = 20, Text = "QA " };
        var fixture = new Window { Title = "meo 语音输入 · 合成音频测试", Width = 470, Height = 125, Content = field, Topmost = true };
        fixture.Show(); await Task.Delay(220); fixture.Activate(); field.Focus(); field.CaretIndex = 3;
        fixtureHandle = new WindowInteropHelper(fixture).Handle; keys.Connect(); Push();
        for (int attempt = 0; attempt < 3 && KeyboardHook.GetForegroundWindow() != fixtureHandle; attempt++)
        {
            fixture.Activate(); field.Focus();
            try
            {
                var el = System.Windows.Automation.AutomationElement.FromHandle(fixtureHandle);
                var edit = el.FindFirst(System.Windows.Automation.TreeScope.Descendants, new System.Windows.Automation.PropertyCondition(System.Windows.Automation.AutomationElement.ControlTypeProperty, System.Windows.Automation.ControlType.Edit));
                edit?.SetFocus();
            }
            catch { }
            await Task.Delay(350);
        }
        await Task.Delay(500);
        if (!keys.Ready) throw new Exception("hook failed");
        if(!cfg.LiveCaption||KeyboardHook.GetForegroundWindow()!=fixtureHandle)throw new Exception("caption fixture missing");
        cfg.Guard=false;
        Begin(false,false,false);
        for(int i=0;i<32 && preview.Length==0;i++)await Task.Delay(90);
        if(preview.Length==0 || !hud.IsVisible || caption.Visibility!=Visibility.Visible || field.Text!="QA " || cfg.Entries.Count!=0)
            throw new Exception("caption preview failed");
        result.Add("live caption first "+times["firstCaption"]+"ms, preview only; no write or history");
        await Task.Delay(760);
        await Shot("caption");
        var image=new System.Windows.Media.Imaging.RenderTargetBitmap(860,228,192,192,PixelFormats.Pbgra32);
        image.Render((System.Windows.Media.Visual)hud.Content);
        var png=new System.Windows.Media.Imaging.PngBitmapEncoder();png.Frames.Add(System.Windows.Media.Imaging.BitmapFrame.Create(image));
        using(var output=File.Create(FileAt("hud.png")))png.Save(output);
        Cancel();await Task.Delay(270);
        if(preview!=""||caption.Text!="")throw new Exception("late caption after cancel");
        cfg.LiveCaption=false;Begin(false,false,false);await Task.Delay(1050);
        if(preview!=""||caption.Text!="")throw new Exception("caption switch");
        Cancel();cfg.LiveCaption=true;cfg.Guard=true;
        if(WebScope.Key("Docs.Example.com")!="web:docs.example.com"||WebScope.Key("bad/path.com")!=null||
           WebScope.Url("https://docs.example.com:8000/path?a=1")!="web:docs.example.com"||
           WebScope.Url("file:///t")!=null||WebScope.Url("https://other.example.com/")=="web:docs.example.com")
            throw new Exception("domain scope failed");
        var site="web:docs.example.com";
        Handle(JsonSerializer.SerializeToElement(new{action="addSite",value="docs.example.com"}));
        if(!cfg.ProfileSettings.rules.ContainsKey(site))throw new Exception("add site");
        Handle(JsonSerializer.SerializeToElement(new{action="appRule",value=new{app=site,style="技术指令",field="摄影修图",localOnly=true}}));
        if(!WebScope.Restricted(cfg,null)||WebScope.Resolve(cfg,"msedge","web:sub.docs.example.com")!="msedge"||
           Learning.Style(cfg,site)!="技术指令"||!Learning.Offline(cfg,site)||Learning.Normalize("白平横",cfg,site)!="白平衡")
            throw new Exception("site preferences");
        page="文风与行业";Push();await Task.Delay(400);Send(new{selectApp=site});await Task.Delay(490);await Shot("site");
        cfg.ProfileSettings.rules["msedge"]=new("Edge","","",true);
        cfg.ProfileSettings.rules[site]=new("docs.example.com");
        browserId="msedge";appId=site;
        if(!LocalOnly)throw new Exception("browser rule not inherited");
        browserId=null;appId=Learning.Self;
        Handle(JsonSerializer.SerializeToElement(new{action="removeSite",value=site}));
        if(cfg.ProfileSettings.rules.ContainsKey(site))throw new Exception("delete site");
        page="听写";Push();await Task.Delay(300);
        result.Add("caption off and cancel, site scope + style + industry + offline fallback + delete PASS");
        if (KeyboardHook.GetForegroundWindow()==fixtureHandle) {
            var original=Destination.Read(hwnd) ?? throw new Exception("test selection unavailable");
            field.CaretIndex=0;
            await Task.Delay(120);
            if(original.Write("not expected"))throw new Exception("moved caret accepted");
            field.CaretIndex=3;
            await Task.Delay(120);
            result.Add("changed caret blocked");
        }
        if (KeyboardHook.GetForegroundWindow() != fixtureHandle) throw new Exception("test window inactive " + fixture.IsActive + " focus " + field.IsKeyboardFocused);
        if (!Destination.TestTap(fixtureHandle)) throw new Exception("input failed");
        await Task.Delay(1400);
        if (phase != "recording") throw new Exception("first tap " + phase);
        if(preview!=""||caption.Text!=""||times.ContainsKey("firstCaption"))throw new Exception("guarded caption");
        await Shot("listening");
        if (!Destination.TestTap(fixtureHandle)) throw new Exception("focus changed");
        await Task.Delay(2200);
        if (cfg.Entries.FirstOrDefault()?.receipt!="已输入" || !field.Text.StartsWith("QA ") || !field.Text.Contains("新版") || field.Text.Contains((char)96)) throw new Exception("write " + message);
        result.Add("global toggle and insert passed " + cfg.Entries[0].ms + " ms");
        page="最近记录";Push();await Task.Delay(470);await Shot("history");
        cfg.Profile = File.Exists(FileAt("other.wav")) ? await Task.Run(() => { var other = LocalEngine.Read(FileAt("other.wav")); return engine.Enroll(other.Concat(other).ToArray(), CancellationToken.None); }) : v.Select(n => -n).ToArray();
        var prior = field.Text;
        if (!Destination.TestTap(fixtureHandle)) throw new Exception("focus changed");
        await Task.Delay(450); if (!Destination.TestTap(fixtureHandle)) throw new Exception("focus changed");
        await Task.Delay(1100);
        if (phase != "failure" || !message.Contains("声纹") || field.Text != prior || cfg.Entries.Count != 1) throw new Exception("speaker rejection");
        result.Add(File.Exists(FileAt("other.wav")) ? "second synthetic speaker rejected, no insertion or history" : "speaker rejection passed"); await TestLearning(field,fixtureHandle,result,Shot);
        fixture.Close();
        File.WriteAllLines(FileAt("passed.txt"), result); quitting = true; Application.Current.Shutdown();
    }
}
