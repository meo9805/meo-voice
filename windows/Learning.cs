using System;
using System.Linq;
using System.Text.RegularExpressions;
using System.Collections.Generic;
using TinyPinyin;

sealed record AppRule(string name,string style="",string field="",bool localOnly=false);
sealed record MemoryItem(string id,string from,string to,int count,bool accepted=false,string tone="",bool opening=false)
{
    public bool active=>from.Length>0 && (accepted || count>=3 && tone!="存疑");
}

sealed class Preferences
{
    public bool byApp {get;set;}=true;
    public bool adapt {get;set;}=true;
    public bool semantic {get;set;}
    public bool mixed {get;set;}=true;
    public bool autoParagraphs {get;set;}=true;
    public int minutes {get;set;}=15;
    public List<string> fields {get;set;}=new();
    public List<string> jargon {get;set;}=new();
    public Dictionary<string,AppRule> rules {get;set;}=new();
}

static class Learning
{
    public const string Self="meovoice";
    public record Pack(string name,string text,params (string bad,string good)[] fixes);
    public static readonly Pack[] Packs={
        new("摄影修图","精修图 精修 重构图 底片 原片 原图 小样 样片 成片 调色 曝光 过曝 白平衡 高光 饱和度 蒙版 锐化 景深 人像 Lightroom Photoshop RAW 108MP",("暴光补偿","曝光补偿"),("白平横","白平衡"),("人像磨批","人像磨皮")),
        new("短视频直播","口播 分镜 运镜 混剪 场控 直播间 短剧 达人 投流 投产比 完播率 转化率 千川 星图 抖音 小红书 选题 脚本 起号 复盘 GMV ROI MCN",("完播绿","完播率"),("千穿投流","千川投流"),("口波稿","口播稿")),
        new("软件开发","Codex Claude DeepSeek GitHub SwiftUI TypeScript Python JavaScript WebView API JSON OAuth SQL 代码库 合并请求 回滚 重构 接口 前端 后端 缓存 提交 部署",("合并请球","合并请求"),("代码从构","代码重构"),("前端组建库","前端组件库")),
        new("产品设计","交互 动效 组件 线框图 原型 设计稿 图标 布局 验收 需求 文案 迭代 看板 用户体验 可用性 Figma UI UX PRD",("交互原形","交互原型"),("设计搞","设计稿")),
        new("销售运营","销售漏斗 线索 转化 复购 客单价 跟进 私域 企微 企业微信 回款 获客 成交 续费 售后 触达 留资 商机 客户关系管理 CRM SaaS",("客单架","客单价"),("获客成奔","获客成本")),
        new("招聘人事","入职 试用期 转正 社保 公积金 面试 岗位 职级 背调 薪酬 绩效 候选人 人事 招聘 离职 劳动合同 HRBP",("试用其","试用期"),("公积今","公积金")),
        new("财务商务","增值税 进项税 销项税 应收 应付 发票 税率 对账 结算 成本 毛利 报销 凭证 净利润 不含税 现金流 预算",("增值睡","增值税"),("进项睡","进项税")),
        new("教育培训","教研 课件 课程大纲 学员 讲义 课时 排课 班主任 公开课 直播课 课后作业 结课 培训 实训 招生 职业技能",("课程大刚","课程大纲"),("课后作页","课后作业")),
    };
    public static readonly string[] Styles={"自然口吻","聊天短句","分点记录","技术指令","商务沟通"};
    static bool Sensitive(string s)=>Regex.IsMatch(s,@"验证码|口令|密码|密钥|账号|银行|身份证|住址|地址|姓名|联系人|手机|电话|收款|转账|邮箱|订单号|患者|病历|token|secret|password|api\s*key|https?://|@|\d{5}|[\x60「」“”‘’《》""\\/] ",RegexOptions.IgnoreCase|RegexOptions.IgnorePatternWhitespace);
    static bool Risk(string s)=>Regex.IsMatch(s,@"[零〇两三四五六七八九十百千万亿年月日点时秒元块不没无未否别禁莫勿]|取消|拒绝|同意|批准|删除|支付|允许|必须|可以|应该|明天|今天|昨天|下周|上线|发送|公开|医院|学校|先生|女士|老师");
    static bool Han(string s)=>Regex.IsMatch(s,@"^[\u4e00-\u9fff]{2,36}$");
    static string Lexical(string text)=>string.Concat(text.Where(char.IsLetterOrDigit));
    public static bool Deleted(string before,string after) {
        var a=Lexical(before);var b=Lexical(after);
        if(a.Length<=b.Length)return false;
        int n=0;foreach(var c in a)if(n<b.Length && c==b[n])n++;
        return n==b.Length;
    }
    static string Sound(char ch) => Regex.Replace(Regex.Replace(PinyinHelper.GetPinyin(ch).ToLowerInvariant(),@"^([zcs])h","$1"),@"([aei]n)g$","$1");
    static bool Alike(char a,char b,bool company){
        if(a==b)return true;
        if("一零二两三四五六七八九十百千万亿东西南北大小他她它你我是否不没无有未".Contains(a)
            || "一零二两三四五六七八九十百千万亿东西南北大小他她它你我是否不没无有未".Contains(b))return false;
        var x=Sound(a);var y=Sound(b);
        return x==y || company && Math.Min(x.Length,y.Length)>=2 && (x+"n"==y||y+"n"==x);
    }
    static bool Eligible(string a,string b)=>a!=b && a.Length is >=3 and <=512 && b.Length is >=3 and <=512 && !Deleted(a,b)&& !Sensitive(a+b);

    public static List<Term> Corrections(string a,string b,Config c)
    {
        var result=new List<Term>();
        if(!Eligible(a,b)||a.Length!=b.Length)return result;
        var diff=Enumerable.Range(0,a.Length).Where(i=>a[i]!=b[i]).ToList();
        if(diff.Count>Math.Min(5,Math.Max(1,a.Length/3)))return result;
        string replay=a;
        foreach(int i in diff){
            if(replay[i]==b[i])continue;
            int left=i,right=i+1;
            while(left>0 && HanChar(b[left-1]))left--;
            while(right<b.Length && HanChar(b[right]))right++;
            var name=Regex.Match(b[left..right],@"^(?:请转给|请发给|公司名称是|公司全称是|公司是|发给|转给|来自|我在|叫做|联系)?([\u4e00-\u9fff]{2,32}?(?:有限责任公司|股份有限公司|有限公司|集团公司))");
            bool company=name.Success && left+name.Groups[1].Index<=i && i<left+name.Length;
            if(company){
                right=left+name.Length; left+=name.Groups[1].Index;
                if(diff.Count!=1||right-left<6)return new();
            } else {
                var known=c.ProfileSettings.jargon.Concat(c.Habits.Values.SelectMany(x=>x).Where(x=>x.from=="").Select(x=>x.to))
                    .Where(x=>Han(x)&&x.Length<=12).OrderByDescending(x=>x.Length)
                    .Select(x=>(x,at:b.IndexOf(x,StringComparison.Ordinal))).FirstOrDefault(k=>k.at>=0&&k.at<=i&&k.at+k.x.Length>i);
                if(known.x!=null){left=known.at;right=left+known.x.Length;}
                else {
                    left=i;right=i+1;
                    if(right<b.Length && HanChar(b[right]) && !"的了是和在有把给去就到将为对要".Contains(b[right]))right++;
                    else if(left>0)left--;
                    if(i>=2 && "馆院局园".Contains(b[i]) && HanChar(b[i-2])){left=i-2;right=i+1;}
                    if(i+1<b.Length&&b[i..(i+2)]=="精修"){
                        var tail=new[]{"重构图","照片","原图","图","人像","成片","底片"}.FirstOrDefault(x=>b[(i+2)..].StartsWith(x));
                        if(tail==null)return new();
                        right=i+2+tail.Length;
                    }
                }
            }
            var x=a[left..right];var y=b[left..right];
            if(!Han(x)||!Han(y)||(!company&&Risk(x+y))||!x.Zip(y,(u,v)=>Alike(u,v,company)).All(ok=>ok)
                ||c.Terms.Any(t=>t.heard==x||t.written==x)||result.Count>=3)return new();
            result.Add(new(Guid.NewGuid().ToString(),x,y,true));
            replay=replay.Replace(x,y,StringComparison.Ordinal);
        }
        return replay==b ? result : new();
    }
    static bool HanChar(char c)=>c>='\u4e00'&&c<='\u9fff';
    static bool Phrase(string x)=>x.Length<=12&&Han(x)&&!Risk(x)&&!Sensitive(x)&&!x.Contains("公司");
    static bool Generic(string s)=>Regex.Replace(s,"抽个空|为什么|麻烦|辛苦|请问|帮忙|帮助|咱们|我们|你们|大家|能否|不能|可否|能够|方便|如果|有空|抽空|劳烦|劳驾|尽快|赶紧|抓紧|马上|立刻|尽早|稍后|等会|晚点|回头|直接|简单|具体|详细|大概|大致|大约|认真|仔细|稍微|大体|马虎|重新|一下|一遍|一眼|一点|一会|一起|一块|一定|一个|说说|讲讲|瞧瞧|看看|查查|检查|查看|确认|核对|核实|复核|复查|校对|校验|审核|浏览|测试|验证|评估|试试|对齐|讨论|商量|聊聊|沟通|同步|交流|联系|对接|整理|归纳|总结|梳理|汇总|调整|修改|改改|优化|完善|处理|解决|跟进|落实|搞定|安排|回复|反馈|告诉|通知|说明|了解|补充|提供|谢谢|感谢|多谢|感激|好的|可以|收到|明白|清楚|知道|现在|目前|当前|这个|这边|为了|怎么|如何|什么|请|帮|替|给|让|我|你|您|能|再|先|来|去|都|也|下|遍|个|次|点|小|拿|做|弄|说|讲|瞧|看|查|读|过|跑|测|试|聊|改|回|发|传|好|行|把|将|在|和|跟|与|到|的|地|得|了|呢|呀|啊|啦|吧|哈|哦|吗|就|是|啥","").Length==0;
    public static bool CanSend(MemoryItem e,Config c)=>e.from.Length>0&&Generic(e.from)&&Generic(e.to)
        &&!c.Terms.Select(t=>t.written).Concat(c.ProfileSettings.jargon).Any(x=>e.from.Contains(x)||e.to.Contains(x));

    public static (string from,string to,bool opening)? Difference(string raw,string edited){
        if(!Eligible(raw,edited))return null;
        char[] punctuation=" \n\t。，,！!？?".ToCharArray();
        string a=raw.Trim(punctuation),b=edited.Trim(punctuation);
        int start=0,end=a.Length,other=b.Length;
        while(start<Math.Min(end,other)&&a[start]==b[start])start++;
        while(end>start && other>start && a[end-1]==b[other-1]){end--;other--;}
        if(start>=Math.Min(end,other))return null;
        if(Math.Min(end,other)-start<2){
            if(start>0)start--;
            if(Math.Min(end,other)-start<2&&end<a.Length){end++;other++;}
        }
        string x=a[start..end],y=b[start..other];
        if(start+a.Length-end<2||!Phrase(x)||!Phrase(y)||x==y||a.Split(x).Length!=2)return null;
        if(x.Length==y.Length && x.Zip(y,(u,v)=>Alike(u,v,false)).All(ok=>ok))return null;
        return (x,y,start==0);
    }
    public static MemoryItem? Vote(Config c,string app,string a,string b){
        if(!c.ProfileSettings.adapt||Difference(a,b) is not {} d)return null;
        if(!c.Habits.TryGetValue(app,out var list))c.Habits[app]=list=new();
        var reverse=list.FirstOrDefault(e=>e.from==d.to&&e.to==d.from);
        if(reverse!=null){
            list.Remove(reverse);
            if(reverse.count>1)list.Insert(0,reverse with {count=Math.Min(2,reverse.count-1),accepted=false,tone=""});
            return reverse;
        }
        var item=list.FirstOrDefault(e=>e.from==d.from&&e.to==d.to)??new(Guid.NewGuid().ToString(),d.from,d.to,0,false,"",d.opening);
        list.Remove(item);
        for(int i=0;i<list.Count;i++)if(list[i].from==d.from)list[i]=list[i] with {accepted=false,count=Math.Min(2,list[i].count)};
        item=item with {count=item.count+1,opening=item.opening&&d.opening};
        list.Insert(0,item);if(list.Count>120)list.RemoveRange(120,list.Count-120);
        return item;
    }
    public static void Spoken(Config c,Note entry){
        if(!entry.verified||!c.ProfileSettings.adapt||Sensitive(entry.text))return;
        var recent=c.Entries.Where(n=>n.verified&&n.appID==entry.appID&&!Sensitive(n.text)).Take(24).ToArray();
        if(recent.Length<3)return;
        if(!c.Habits.TryGetValue(entry.appID,out var list))c.Habits[entry.appID]=list=new();
        var line=entry.text[..Math.Min(240,entry.text.Length)];
        var hits=new HashSet<string>();
        for(int n=Math.Min(10,line.Length-1);n>=4&&hits.Count<3;n--)
        for(int i=0;i+n<=line.Length&&hits.Count<3;i++){
            var phrase=line.Substring(i,n);
            if(!Phrase(phrase)||hits.Any(x=>x.Contains(phrase))||"是在我的把请给去".Contains(phrase[0])||"了是的和在".Contains(phrase[^1]))continue;
            if(recent.Count(t=>t.text.Contains(phrase))>=3)hits.Add(phrase);
        }
        foreach(var x in hits){
            var old=list.FirstOrDefault(t=>t.from==""&&t.to==x);
            if(old!=null)list.Remove(old);
            list.Insert(0,new(old?.id??Guid.NewGuid().ToString(),"",x,(old?.count??2)+1));
        }
        if(list.Count>120)list.RemoveRange(120,list.Count-120);
    }
    public static string Style(Config c,string app){
        string chosen=c.ProfileSettings.rules.GetValueOrDefault(app)?.style??"";
        if(chosen=="全局")return c.Style;
        if(Styles.Contains(chosen))return chosen;
        if(!c.ProfileSettings.byApp||c.Style!="自然口吻")return c.Style;
        if(Regex.IsMatch(app,"^(wechat|weixin|dingtalk|qq|slack|teams|ms-teams)$"))return "聊天短句";
        if(Regex.IsMatch(app,"^(outlook|olk|thunderbird)$"))return "商务沟通";
        return Regex.IsMatch(app,"^(code|cursor|codex|windowsterminal)$")?"技术指令":c.Style;
    }
    public static bool Offline(Config c,string app)=>app=="unknown"||c.ProfileSettings.rules.GetValueOrDefault(app)?.localOnly==true;
    public static IEnumerable<Pack> Domains(Config c,string app){
        string field=c.ProfileSettings.rules.GetValueOrDefault(app)?.field??"";
        return Packs.Where(p=>field==""?c.ProfileSettings.fields.Contains(p.name):field==p.name);
    }
    public static string Normalize(string input,Config c,string app){
        var text=input;
        if(c.ProfileSettings.adapt&&c.Habits.TryGetValue(app,out var hints)&&!Sensitive(text)){
            var words=hints.Where(e=>e.from==""&&e.count>=3).Select(e=>e.to).Concat(c.ProfileSettings.jargon).Where(w=>w.Length>=4&&w.Length<=10&&Phrase(w)).Distinct().ToList();
            foreach(var w in words) {
                if(text.Contains(w))continue;
                for(int i=0;i+w.Length<=text.Length&&i<512;i++){
                    var x=text.Substring(i,w.Length);
                    if(!Han(x)||x.Zip(w,(a,b)=>a!=b).Count(d=>d)!=1||c.Terms.Any(t=>x.Contains(t.written)))continue;
                    if(!x.Zip(w,(a,b)=>Alike(a,b,false)).All(v=>v))continue;
                    if(words.Any(y=>y!=w&&x.Length==y.Length&&x.Zip(y,(a,b)=>Alike(a,b,false)).All(v=>v)))continue;
                    text=text[..i]+w+text[(i+w.Length)..];break;
                }
            }
        }
        foreach(var (bad,good) in Domains(c,app).SelectMany(p=>p.fixes))
            if(!c.Terms.Any(t=>t.heard==bad||t.written==bad))text=text.Replace(bad,good);
        if(c.ProfileSettings.mixed&&!Sensitive(text)){
            var forms=new[]{"DeepSeek","ChatGPT","GitHub","OpenAI","API","UI","UX","GPT","CRM","SQL","PDF","JSON","Windows","Codex","TypeScript","JavaScript"}
                .Concat(c.ProfileSettings.jargon).Concat(Domains(c,app).SelectMany(p=>p.text.Split(' ')));
            foreach(var word in forms.Distinct().Where(x=>Regex.IsMatch(x,@"^[a-zA-Z]{2,24}$")))
                text=Regex.Replace(text,@"(?<![a-zA-Z0-9_])"+string.Join(@"\s*",word.ToCharArray())+@"(?![a-zA-Z0-9_])",word,RegexOptions.IgnoreCase);
        }
        return text;
    }
    public static string Apply(string input,Config c,string app){
        var text=input;
        if(c.ProfileSettings.adapt&&c.Habits.TryGetValue(app,out var list)&&!Sensitive(input)&&!Regex.IsMatch(input,"不要|禁止|不能|无需|不得")){
            foreach(var rule in list.Where(e=>e.active).OrderByDescending(e=>e.from.Length)){
                int pos=input.IndexOf(rule.from,StringComparison.Ordinal);
                if(pos<0||(rule.opening&&pos!=0)||input.LastIndexOf(rule.from,StringComparison.Ordinal)!=pos)continue;
                var result=input[..pos]+rule.to+input[(pos+rule.from.Length)..];
                if(!c.Terms.Select(t=>t.written).Concat(c.ProfileSettings.jargon).Any(t=>input.Contains(t)&&!result.Contains(t)))text=result;
                break;
            }
        }
        if(c.ProfileSettings.autoParagraphs && text.Length>150 && !text.Contains('\n'))
            text=Regex.Replace(text,@"([。！？])(?=.)","$1\n\n");
        return text;
    }
}
