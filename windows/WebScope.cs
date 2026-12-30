using System;
using System.Diagnostics;
using System.Linq;
using System.Text.RegularExpressions;
using System.Windows.Automation;

static class WebScope
{
    public static bool Browser(string id) => id is "msedge" or "chrome" or "brave" or "firefox" or "opera" or "vivaldi" or "chromium" or "arc";
    public static string? Key(string host){
        host=host.Trim().TrimEnd('.').ToLowerInvariant();
        if(host.Length>253||!host.Contains('.')||host.Split('.').Any(x=>x.Length is 0 or >63 ||
           x.StartsWith('-')||x.EndsWith('-')||!Regex.IsMatch(x,"^[a-z0-9-]+$")))return null;
        return "web:"+host;
    }
    public static string? Url(string? raw){
        if(raw==null || !Uri.TryCreate(raw,UriKind.Absolute,out var url) || url.Scheme is not ("http" or "https"))return null;
        try{return Key(url.IdnHost);}catch{return null;}
    }
    // Only invoked for configured browsers with site rules. Accept the read-only
    // top document URL, or an unfocused native browser toolbar. Keep only the host.
    public static string? ChromeHost(IntPtr window){
        try{
            var root=AutomationElement.FromHandle(window);
            var bar=root.FindFirst(TreeScope.Descendants,new AndCondition(
                new PropertyCondition(AutomationElement.ControlTypeProperty,ControlType.Edit),
                new PropertyCondition(AutomationElement.ClassNameProperty,"OmniboxViewViews")));
            if(bar==null||bar.Current.HasKeyboardFocus||bar.Current.IsOffscreen||bar.Current.IsPassword)return null;
            var parent=TreeWalker.RawViewWalker.GetParent(bar);
            bool trusted=false;
            for(int i=0;i<7&&parent!=null;i++){
                var type=parent.Current.ControlType;
                if(type==ControlType.Document)return null;
                if(type==ControlType.ToolBar)trusted=true;
                if(type==ControlType.Window)break;
                parent=TreeWalker.RawViewWalker.GetParent(parent);
            }
            if(!trusted||!bar.TryGetCurrentPattern(ValuePattern.Pattern,out var data))return null;
            var address=((ValuePattern)data).Current.Value.Trim();
            if(address.Length==0||address.Contains(' ')||address.Contains('@'))return null;
            if(!address.Contains("://"))address="https://"+address;
            return Url(address);
        }catch{return null;}
    }
    public static string? FromDocument(AutomationElement element){
        var watch=Stopwatch.StartNew();
        try {
            string? key=null;
            var node=element;
            for(int depth=0;node!=null && depth<40;depth++){
                if(watch.ElapsedMilliseconds>300)return null;
                var type=node.Current.ControlType;
                if(type==ControlType.Window || node.Equals(AutomationElement.RootElement))return key;
                if(depth>0 && type==ControlType.Document && node.TryGetCurrentPattern(ValuePattern.Pattern,out var pattern)){
                    var value=(ValuePattern)pattern;
                    key=value.Current.IsReadOnly ? Url(value.Current.Value) : null;
                }
                node=TreeWalker.RawViewWalker.GetParent(node);
            }
            return node==null ? key:null;
        }catch{return null;}
    }
    public static bool Configured(Config c)=>c.ProfileSettings.rules.Keys.Any(k=>k.StartsWith("web:",StringComparison.Ordinal));
    public static bool Restricted(Config c,string? host)=>host==null && c.ProfileSettings.rules.Any(p=>p.Key.StartsWith("web:",StringComparison.Ordinal)&&p.Value.localOnly);
    public static string Resolve(Config c,string app,string? host)=>host!=null && c.ProfileSettings.rules.ContainsKey(host)?host:app;
}
sealed partial class Studio
{
    string? browserId,siteKey;
    bool sessionLocal;
    bool LocalOnly=>sessionLocal||Learning.Offline(cfg,appId)||(browserId!=null&&Learning.Offline(cfg,browserId));
    void SetScope(){
        browserId=null;siteKey=null;sessionLocal=false;
        if(!WebScope.Browser(appId))return;
        browserId=appId;
        if(!WebScope.Configured(cfg))return;
        siteKey=target?.Website();
        sessionLocal=WebScope.Restricted(cfg,siteKey);
        appId=WebScope.Resolve(cfg,appId,siteKey);
    }
    bool SameSite()=>browserId==null||!WebScope.Configured(cfg)||(target?.SameField()==true&&target.Website()==siteKey);
    static bool NoteLocal(Config c,Note n)=>n.localOnly||Learning.Offline(c,n.appID)||(n.browserID!=null&&Learning.Offline(c,n.browserID));
}
