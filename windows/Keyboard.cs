using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Automation.Text;
using System.Windows.Input;
using System.Windows.Threading;
using System.Linq;

sealed class KeyboardHook : IDisposable
{
    delegate IntPtr Proc(int n, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] static extern IntPtr SetWindowsHookEx(int type, Proc fn, IntPtr module, int thread);
    [DllImport("user32.dll")] static extern bool UnhookWindowsHookEx(IntPtr hook);
    [DllImport("kernel32.dll")] static extern IntPtr GetModuleHandle(string? name);
    [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr h, int n, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int k);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    readonly Proc handler;
    readonly Config cfg;
    readonly Action<bool> press;
    readonly Action cancel;
    readonly Action<string> notice;
    readonly Dispatcher dispatcher = Dispatcher.CurrentDispatcher;
    IntPtr hook;
    public bool Ready => hook != IntPtr.Zero;
    public bool Paused, Active, Capture;
    public string ActionName="";
    public Action<string>? InvokeAction;
    int actionHeld;
    public IntPtr Owner;
    bool pressed, blocked;
    int consumed, pending;
    public KeyboardHook(Config c, Action<bool> p, Action e, Action<string> notify) { cfg = c; press = p; cancel = e; notice = notify; handler = KeyEvent; }
    public void Connect() { if (!Ready) hook = SetWindowsHookEx(13, handler, GetModuleHandle(null), 0); }
    static bool Down(int i) => (GetAsyncKeyState(i) & 0x8000) != 0;
    static int Mods() => (Down(17) ? 1 : 0) | (Down(18) ? 2 : 0) | (Down(16) ? 4 : 0) | (Down(91) || Down(92) ? 8 : 0);
    public static string Label(int code, int mods) => (mods % 2 == 1 ? "Ctrl + " : "") + ((mods & 2) > 0 ? "Alt + " : "") + ((mods & 4) > 0 ? "Shift + " : "") + (code switch { 192 => "·", 162 => "左 Ctrl", 163 => "右 Ctrl", 165 => "右 Alt", 164 => "左 Alt", _ => KeyInterop.KeyFromVirtualKey(code).ToString() });
    void Post(Action a) => dispatcher.BeginInvoke(a);
    void Choose(int k, int f)
    {
        Capture = false; pending = 0;
        var name=ActionName;ActionName="";
        Post(() => {
            if(cfg.Actions.Any(x=>x.Key!=name && x.Value==new Binding(k,f)) || name!="" && cfg.Code==k && cfg.Modifiers==f){notice("快捷键已占用");return;}
            if(name!=""){
                if(k>=162&&k<=165){notice("请使用组合键或功能键");return;}
                cfg.Actions[name]=new Binding(k,f);notice("快捷操作已更新");return;
            }
            cfg.Key = Label(k, f); cfg.Code = k; cfg.Modifiers = f; notice("听写键已更新");
        });
    }
    IntPtr KeyEvent(int n, IntPtr w, IntPtr l)
    {
        if (n >= 0)
        {
            int k = Marshal.ReadInt32(l), msg = w.ToInt32(); bool down = msg == 256 || msg == 260;
            if(actionHeld==k && k!=0){if(!down)actionHeld=0;return 1;}
            if(!Paused&&!Capture&&down&&cfg.Actions.Count>0){
                foreach(var entry in cfg.Actions)if(entry.Value.Code==k&&entry.Value.Mods==Mods()){
                    string name=entry.Key;actionHeld=k;Post(()=>InvokeAction?.Invoke(name));return 1;
                }
            }
            if (k == consumed) { if (!down) { consumed = 0; if (pressed) { pressed = false; Post(() => press(false)); } } return 1; }
            if (Capture && GetForegroundWindow() != Owner) { Capture = false; pending = 0; Post(() => notice("已取消录制")); }
            if (Capture)
            {
                if (k == 27) { Capture = false; pending = 0; Post(() => notice("已取消录制")); return 1; }
                if (k >= 162 && k <= 165) { if (down) pending = k; else if (pending == k) Choose(k, 0); }
                else if (down && k != 160 && k != 161 && k != 91 && k != 92)
                {
                    pending = 0; int f = Mods(); consumed = k;
                    if ((k == 192 || k >= 112 && k <= 123 || ((f & 3) != 0 && (k >= 48 && k <= 90 || k == 32))) && (f & 8) == 0 && !(f == 1 && new[] { 65, 67, 86, 88, 90 }.Contains(k))) Choose(k, f);
                    else Post(() => notice("请使用组合键、Ctrl、Alt、功能键或 ·"));
                    return 1;
                }
            }
            else if (Active && k == 27 && down) { Post(cancel); return 1; }
            else if (!Paused || Active)
            {
                if (cfg.Code >= 162 && cfg.Code <= 165)
                {
                    if (k == cfg.Code)
                    {
                        if (down && !pressed && !blocked && Mods() == 0) { pressed = true; if (cfg.Gesture != "点按切换") Post(() => press(true)); }
                        if (!down) { blocked = false; if (pressed) { pressed = false; Post(() => { if (cfg.Gesture == "点按切换") press(true); press(false); }); } }
                    }
                    else if (pressed && down) { pressed = false; blocked = true; if (cfg.Gesture != "点按切换") Post(cancel); }
                }
                else if (k == cfg.Code && down && Mods() == cfg.Modifiers)
                {
                    consumed = k; pressed = true; Post(() => press(true)); return 1;
                }
            }
        }
        return CallNextHookEx(hook, n, w, l);
    }
    public void Dispose() { if (Ready) UnhookWindowsHookEx(hook); hook = IntPtr.Zero; }
}

sealed class Destination
{
    [StructLayout(LayoutKind.Explicit, Size = 40)]
    struct Input
    {
        [FieldOffset(0)] public uint Type;
        [FieldOffset(8)] public ushort Key;
        [FieldOffset(10)] public ushort Scan;
        [FieldOffset(12)] public uint Flags;
    }
    [DllImport("user32.dll")] static extern uint SendInput(uint n, Input[] keys, int size);
    readonly IntPtr window;
    readonly AutomationElement element;
    readonly TextPatternRange? selection;
    TextPatternRange? inserted;
    bool atEnd,atStart;
    public string AppId {get; private set;}="unknown";
    public string? Website(){
        if(!SameField()||!WebScope.Browser(AppId))return null;
        var host=WebScope.FromDocument(element);
        if(host==null && AppId!="firefox")host=WebScope.ChromeHost(window);
        return SameField()?host:null;
    }
    public bool SameField(){
        try{return KeyboardHook.GetForegroundWindow()==window && Automation.Compare(element,AutomationElement.FocusedElement) && !element.Current.IsPassword;}
        catch{return false;}
    }
    public string? CurrentSpan(int length)
    {
        try{
            if(inserted==null || length>512 || KeyboardHook.GetForegroundWindow()!=window ||
               !Automation.Compare(element,AutomationElement.FocusedElement) || element.Current.IsPassword ||
               Selected(element) is not {} caret || !element.TryGetCurrentPattern(TextPattern.Pattern,out var t))return null;
            var range=inserted.Clone();
            var doc=((TextPattern)t).DocumentRange;
            if(atStart)range.MoveEndpointByRange(TextPatternRangeEndpoint.Start,doc,TextPatternRangeEndpoint.Start);
            if(atEnd)range.MoveEndpointByRange(TextPatternRangeEndpoint.End,doc,TextPatternRangeEndpoint.End);
            if(caret.CompareEndpoints(TextPatternRangeEndpoint.Start,range,TextPatternRangeEndpoint.Start)<0 ||
               caret.CompareEndpoints(TextPatternRangeEndpoint.End,range,TextPatternRangeEndpoint.End)>0 ||
               caret.GetText(1).Length!=0)return null;
            var text=range.GetText(length+17);
            return atEnd ? (Math.Abs(text.Length-length)<=16 ? text:null) : (text.Length==length ? text:null);
        } catch{return null;}
    }
    static TextPatternRange? Selected(AutomationElement e) => e.TryGetCurrentPattern(TextPattern.Pattern, out var p) ? ((TextPattern)p).GetSelection().FirstOrDefault() : null;
    Destination(IntPtr w, AutomationElement e) { window = w; element = e; selection = Selected(e); }
    public static Destination? Read(IntPtr self)
    {
        try
        {
            var w = KeyboardHook.GetForegroundWindow();
            if (w == IntPtr.Zero || w == self) return null;
            var e = AutomationElement.FocusedElement;
            if (e == null || e.Current.IsPassword || !e.Current.IsEnabled) return null;
            if (e.Current.ControlType != ControlType.Edit && e.Current.ControlType != ControlType.Document && !e.TryGetCurrentPattern(TextPattern.Pattern, out _)) return null;
            if (e.TryGetCurrentPattern(ValuePattern.Pattern, out var v) && ((ValuePattern)v).Current.IsReadOnly) return null;
            var target=new Destination(w,e);
            try {using var proc=System.Diagnostics.Process.GetProcessById(e.Current.ProcessId);target.AppId=proc.ProcessName.ToLowerInvariant();} catch{}
            return target;
        }
        catch { return null; }
    }
    public bool Write(string text)
    {
        try
        {
            if (KeyboardHook.GetForegroundWindow() != window || !Automation.Compare(element, AutomationElement.FocusedElement) || element.Current.IsPassword) return false;
            if (selection != null && (Selected(element) is not { } now || !selection.Compare(now))) return false;
            var list = text.SelectMany(c => new[] { new Input { Type = 1, Scan = c, Flags = 4 }, new Input { Type = 1, Scan = c, Flags = 6 } }).ToArray();
            return list.Length > 0 && KeyboardHook.GetForegroundWindow() == window && SendInput((uint)list.Length, list, 40) == list.Length;
        }
        catch { return false; }
    }
    public bool Confirmed(string text)
    {
        try {
            if(KeyboardHook.GetForegroundWindow()!=window || !Automation.Compare(element,AutomationElement.FocusedElement)
               || element.Current.IsPassword || Selected(element) is not {} caret) return false;
            var span=caret.Clone();
            if(span.GetText(1).Length!=0)return false;
            span.MoveEndpointByUnit(TextPatternRangeEndpoint.Start,TextUnit.Character,-text.Length);
            if(span.GetText(text.Length+1)!=text)return false;
            if(element.TryGetCurrentPattern(TextPattern.Pattern,out var t)){
                var doc=((TextPattern)t).DocumentRange;
                atEnd=span.CompareEndpoints(TextPatternRangeEndpoint.End,doc,TextPatternRangeEndpoint.End)==0;
                atStart=span.CompareEndpoints(TextPatternRangeEndpoint.Start,doc,TextPatternRangeEndpoint.Start)==0;
                inserted=span;
            }
            return true;
        } catch {return false;}
    }
    public static bool TestTap(IntPtr target)
    {
        if (KeyboardHook.GetForegroundWindow() != target) return false;
        return SendInput(2, new[] { new Input { Type = 1, Key = 192 }, new Input { Type = 1, Key = 192, Flags = 2 } }, 40) == 2;
    }
}
