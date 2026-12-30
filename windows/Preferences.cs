using System;
using System.Linq;
using System.IO;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using System.Collections.Generic;

sealed partial class Studio
{
    string appId=Learning.Self;
    CancellationTokenSource? observation, analysis, review;
    readonly HashSet<string> batch=new();
    static string LabelFor(string id)=>id switch{
        _ when id.StartsWith("web:")=>id[4..], Learning.Self=>"meo", "wechat" or "weixin"=>"微信","dingtalk"=>"钉钉","notepad"=>"记事本",
        "code"=>"VS Code","msedge"=>"Edge","chrome"=>"Chrome","outlook"=>"Outlook",_=>id
    };
    object[] AppChoices()=>new[]{"notepad","weixin","dingtalk","chrome","msedge","code","outlook",Learning.Self}
        .Concat(cfg.Entries.Select(n=>n.appID)).Concat(cfg.Habits.Keys).Concat(cfg.ProfileSettings.rules.Keys)
        .Distinct().Where(id=>!id.StartsWith("web:")||cfg.ProfileSettings.rules.ContainsKey(id)).Select(id=>{
            var learned=cfg.Habits.GetValueOrDefault(id)??new();
            return (object)new{id,name=LabelFor(id),effective=Learning.Style(cfg,id),learned,
                count=learned.Where(e=>e.from!="").Sum(e=>e.count),
                signals=learned.Count==0?Array.Empty<string>():new[]{learned.Count(e=>e.active)+" 条已沿用",learned.Count(e=>e.from=="")+" 条常说短语"}};
        }).ToArray();
    async Task TestLearning(System.Windows.Controls.TextBox field,IntPtr handle,List<string> result,Func<string,Task> shot){
        if(!test)throw new InvalidOperationException();
        var custom=new Config();
        custom.ProfileSettings.rules["notes"]=new("notes","技术指令","摄影修图",true);
        if(Learning.Style(custom,"notes")!="技术指令"||!Learning.Offline(custom,"notes")||Learning.Normalize("白平横",custom,"notes")!="白平衡"||Learning.Normalize("A P I",custom,"notes")!="API")throw new Exception("app prefs");
        if(Learning.Difference("密码是请帮我确认","密码是麻烦你确认")!=null)throw new Exception("sensitive input");
        result.Add("industry, mixed language, per-app offline and privacy PASS");
        cfg.AutoLearn=true;cfg.ProfileSettings.adapt=true;
        string bad="江城申峰设计咨询有限公司。",good="江城深峰设计咨询有限公司。";
        if(Learning.Corrections("今天去正州开会","今天去郑州开会",cfg).FirstOrDefault()?.written!="郑州"||
           Learning.Corrections(bad,good,cfg).SingleOrDefault()?.written!=good.TrimEnd('。')||
           Learning.Corrections("今天是三万","今天是四万",cfg).Count!=0||
           Learning.Difference("那个，麻烦你来一下","麻烦你来一下")!=null)throw new Exception("term boundary");
        field.Clear();field.Focus();await Task.Delay(150);
        var target=Destination.Read(hwnd)??throw new Exception("fixture");
        if(!target.Write(bad))throw new Exception("fixture write");
        await Task.Delay(260);
        if(!target.Confirmed(bad))throw new Exception("verify span");
        var row=new Note(Guid.NewGuid().ToString(),bad,bad,Now,"本机",0,"已输入",true,0,0,"notepad","记事本");
        cfg.Entries.Insert(0,row);int count=cfg.Terms.Count;
        _=WatchEdit(target,row);
        field.Select(2,1);field.SelectedText="";field.CaretIndex=2;
        await Task.Delay(1750);
        if(cfg.Terms.Count!=count||cfg.Habits.Count!=0)throw new Exception("learned deletion");
        field.Select(2,0);field.SelectedText="深";field.CaretIndex=3;
        await Task.Delay(2050);
        if(cfg.Terms.Count!=count+1||cfg.Entries[0].text!=good)throw new Exception("company learning failed: "+(target.CurrentSpan(bad.Length)??"null"));
        if((await LocalEngine.Format(bad,cfg,CancellationToken.None)).Item1!=good)throw new Exception("replay failed");
        page="个人词典";Push();await Task.Delay(520);await shot("learned");
        UndoLearn();if(cfg.Terms.Count!=count)throw new Exception("undo");
        result.Add("real UIA span: deletion ignored, replacement, full name, replay + undo PASS");
        foreach(string noun in new[]{"文档","封面","底图"}){
            cfg.Entries[0]=row with {text="帮我看一下"+noun,raw="帮我看一下"+noun};
            if(!Learn(0,"帮我瞧瞧"+noun))throw new Exception("style vote");
        }
        if(Learning.Apply("帮我看一下代码",cfg,"notepad")!="帮我瞧瞧代码"||Learning.Apply("帮我看一下代码",cfg,"other")!="帮我看一下代码")throw new Exception("style isolation");
        var copy=JsonSerializer.Deserialize<Config>(JsonSerializer.Serialize(cfg))!;
        if(Learning.Apply("帮我看一下代码",copy,"notepad")!="帮我瞧瞧代码")throw new Exception("reload");
        page="学习记录";Push();await Task.Delay(540);await shot("habits");
        Learning.Vote(cfg,"notepad","帮我瞧瞧代码","帮我看一下代码");
        if(Learning.Apply("帮我看一下代码",cfg,"notepad")!="帮我看一下代码")throw new Exception("reverse");
        result.Add("three changes, generalization, app isolation, reload + reverse PASS");
        page="设置"; Push();await Task.Delay(510);Send(new{tabHint="关于"});await Task.Delay(560);await shot("about");
        var auto=await browser.ExecuteScriptAsync("document.querySelector('[aria-label=自动检查更新]')?.getAttribute('aria-checked')");
        if(!auto.Contains("true"))throw new Exception("automatic status missing");
        result.Add("update controls bound PASS");
    }
    void UndoLearn(){
        cfg.Terms.RemoveAll(t=>t.learned&&batch.Contains(t.id));batch.Clear();
        Notice("已撤销学习，输入框不变");
    }
    async Task Analyze(string app,MemoryItem pair){
        if(test||!cfg.ProfileSettings.semantic||cfg.Mode=="本机听写"||cfg.Token==""||Learning.Offline(cfg,app)||
           pair.tone!=""||!Learning.CanSend(pair,cfg))return;
        analysis?.Cancel();var source=analysis=new();
        var tone=await LocalEngine.Classify(cfg.Token,pair,source.Token);
        if(tone==""||source.IsCancellationRequested||!cfg.ProfileSettings.semantic||Learning.Offline(cfg,app)||
           !cfg.Habits.TryGetValue(app,out var list))return;
        int index=list.IndexOf(pair);
        if(index>=0){list[index]=pair with {tone=tone};Save();Push();}
    }
    bool Learn(int index,string text){
        var row=cfg.Entries[index];
        if(!row.verified||row.learnedStyle||(row.source is "快捷短语" or "语音翻译" or "语音提问")||row.text==text||Learning.Deleted(row.text,text))return false;
        var corrections=Learning.Corrections(row.text,text,cfg);
        if(corrections.Count>0){
            if(!cfg.AutoLearn)return false;
            batch.Clear();foreach(var t in corrections)batch.Add(t.id);
            cfg.Terms.InsertRange(0,corrections);Notify("已学会「"+corrections[0].written+"」");
        } else {
            var item=Learning.Vote(cfg,row.appID,row.text,text);
            if(item==null)return false;
            if(!NoteLocal(cfg,row)&&row.text.Contains(item.from)&&text.Contains(item.to)&&row.text.Length>=item.from.Length+3&&text.Length>=item.to.Length+3)
                _=Analyze(row.appID,item);
        }
        cfg.Entries[index]=row with {text=text,originalOutput=row.originalOutput??row.text,learnedStyle=true};
        if(index==0)preview=text;
        Save();Push();return true;
    }
    async Task WatchEdit(Destination dest,Note row){
        observation?.Cancel();
        if(!row.verified||row.receipt!="已输入"||row.text.Length>512||row.source=="快捷短语"||(!cfg.AutoLearn&&!cfg.ProfileSettings.adapt))return;
        var source=observation=new CancellationTokenSource(TimeSpan.FromSeconds(30));
        string? previous=null;
        int steady=0;
        try{
            while(!source.IsCancellationRequested){
                await Task.Delay(300,source.Token);
                if(!dest.SameField()||active||enrolling||!cfg.Guard||keys.Paused||cfg.Entries.FirstOrDefault()!=row||(!cfg.AutoLearn&&!cfg.ProfileSettings.adapt))return;

                var value=dest.CurrentSpan(row.text.Length);
                steady=value==previous?steady+1:0;previous=value;
                if(value==null||steady!=3||value==row.text||Learning.Deleted(row.text,value))continue;
                if(!SameSite())return;
                if(Learn(0,value))return;
            }
        }catch(OperationCanceledException){}
    }
    async Task Recheck(Note row){
        if(NoteLocal(cfg,row)||cfg.Mode=="本机听写"||Learning.Offline(cfg,row.appID)||row.source=="快捷短语"||cfg.Token.Length==0){
            Send(new{reviewID=row.id,error="此记录仅在本机处理"});return;
        }
        review?.Cancel();var cts=review=new();long started=Now;
        try{
            var r=await LocalEngine.Format(row.raw,cfg,cts.Token,row.appID,true);
            if(cts.IsCancellationRequested)return;
            if(r.Item2=="智能整理")Send(new{reviewID=row.id,recheckText=Learning.Apply(r.Item1,cfg,row.appID),recheckMS=Now-started});
            else Send(new{reviewID=row.id,error="没有取得安全的校对结果，已保留原文"});
        }catch(OperationCanceledException){}
    }
    bool HandleLearning(string action,JsonElement value,string id,string text,string val,Func<string,string> field){
        var p=cfg.ProfileSettings;
        string app=field("app"),v=field("value");
        bool on=v=="True";
        var row=cfg.Entries.FirstOrDefault(x=>x.id==id);
        switch(action){
            case "undoLearn":UndoLearn();return true;
            case "suggest":
                if(row!=null)Send(new{forID=id,forText=text,suggestions=Learning.Corrections(row.text,text,cfg)});
                return true;
            case "cancelRecheck":review?.Cancel();return true;
            case "recheck":if(row!=null)_=Recheck(row);return true;
            case "forgetStyle":cfg.Habits.Remove(val);break;
            case "acceptExpression":case "forgetExpression":
                if(cfg.Habits.TryGetValue(app,out var items)){
                    int i=items.FindIndex(e=>e.id==id);
                    if(i>=0){
                        if(action=="forgetExpression")items.RemoveAt(i);
                        else if(p.adapt&&items[i].from!=""){
                            for(int j=0;j<items.Count;j++)if(j!=i&&items[j].from==items[i].from)items[j]=items[j] with {accepted=false,count=Math.Min(2,items[j].count)};
                            items[i]=items[i] with {accepted=true};
                        }
                    }
                }break;
            case "togglePack":if(Learning.Packs.Any(x=>x.name==val)&&!p.fields.Remove(val))p.fields.Add(val);break;
            case "jargon":
                var words=val.Split(new[]{',','，','、','；',';','\n'},StringSplitOptions.RemoveEmptyEntries|StringSplitOptions.TrimEntries).Distinct().ToList();
                if(words.Count>32||words.Any(x=>x.Length>40))return true;
                p.jargon=words;Notify("已保存专有词");break;
            case "addSite":
                if(WebScope.Key(val) is not {} site){Notify("请填写完整域名");return true;}
                p.rules.TryAdd(site,new(LabelFor(site)));Send(new{selectApp=site});break;
            case "removeSite":
                if(val.StartsWith("web:")){
                    review?.Cancel();analysis?.Cancel();p.rules.Remove(val);cfg.Habits.Remove(val);
                    Send(new{selectApp="notepad"});
                }break;
            case "pickApp":
                var dialog=new Microsoft.Win32.OpenFileDialog{Filter="Windows 应用|*.exe",CheckFileExists=true};
                if(dialog.ShowDialog(this)==true){
                    var key=Path.GetFileNameWithoutExtension(dialog.FileName).ToLowerInvariant();
                    p.rules.TryAdd(key,new(LabelFor(key)));Send(new{selectApp=key});
                }break;
            case "appRule":
                if(app.Length>0&&app.Length<=257&&(!app.StartsWith("web:")||p.rules.ContainsKey(app))){
                    var style=field("style");var domain=field("field");
                    if(!(style is "" or "全局"||Learning.Styles.Contains(style))||!(domain is "" or "无"||Learning.Packs.Any(x=>x.name==domain)))return true;
                    p.rules[app]=new(LabelFor(app),style,domain,field("localOnly")=="True");
                    if(Learning.Offline(cfg,app)){analysis?.Cancel();review?.Cancel();}
                }break;
            case "pref":
                switch(field("field")){
                    case "autoLearn":cfg.AutoLearn=on;break;
                    case "adapt":p.adapt=on;if(!on)analysis?.Cancel();break;
                    case "semantic":p.semantic=on;if(!on)analysis?.Cancel();break;
                    case "byApp":p.byApp=on;break;
                    case "mixed":p.mixed=on;break;
                    case "autoParagraphs":p.autoParagraphs=on;break;
                    case "minutes":if(int.TryParse(v,out int n)&&n is 5 or 10 or 15 or 25)p.minutes=n;break;
                    default:return false;
                }break;
            default:return false;
        }
        Save();Push();return true;
    }
}
